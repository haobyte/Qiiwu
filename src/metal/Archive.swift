import Foundation
import zlib

enum MetalAssetError: Error {
    case limit, archive, manifest, model, texture, skeleton, external
}

// Read only the requested member ranges. In particular, listing packs never
// needs to read the mesh, the soundtrack or the other effects.
final class MetalFile {
    private let file: FileHandle
    let size: Int

    init(_ url: URL, limit: Int) throws {
        guard url.isFileURL else { throw MetalAssetError.limit }
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true else { throw MetalAssetError.limit }
        file = try FileHandle(forReadingFrom: url)
        let end = try file.seekToEnd()
        guard end > 0, end <= limit else { throw MetalAssetError.limit }
        size = Int(end)
    }
    deinit { try? file.close() }

    func read(_ offset: Int, _ count: Int) throws -> Data {
        guard offset >= 0, offset <= size, count >= 0, count <= size - offset else { throw MetalAssetError.limit }
        try file.seek(toOffset: UInt64(offset))
        guard let bytes = try file.read(upToCount: count), bytes.count == count else { throw MetalAssetError.limit }
        return bytes
    }
}

extension Data {
    // Only called within a previously bounds-checked fixed-size header.
    fileprivate func zip16(_ offset: Int) -> Int {
        withUnsafeBytes { Int(UInt16(littleEndian: $0.loadUnaligned(fromByteOffset: offset, as: UInt16.self))) }
    }
    func metalUInt32(_ offset: Int) -> Int {
        withUnsafeBytes { Int(UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self))) }
    }
}

// A Qiiwu archive is a flat, small ZIP32 directory. No paths are extracted.
struct MetalArchive {
    private struct Entry {
        let offset, flags, method, crc, compressed, size: Int
    }
    private let file: MetalFile
    private let directory: Int
    private var entries: [String: Entry] = [:]

    init(_ url: URL) throws {
        file = try MetalFile(url, limit: 50 << 20)
        guard file.size >= 22 else { throw MetalAssetError.archive }
        // Standard packs have no archive comment. Only widen the search
        // beyond the end record when a ZIP writer added one.
        var tail = try file.read(file.size-22, 22)
        if tail.metalUInt32(0) != 0x06054b50 || tail.zip16(20) != 0 {
            let scan = min(file.size, 65535+22)
            tail = try file.read(file.size-scan, scan)
        }
        let length = tail.count
        guard let end = stride(from: length-22, through: 0, by: -1).first(where: {
            tail.metalUInt32($0) == 0x06054b50 && $0 + 22 + tail.zip16($0+20) == length
        }) else { throw MetalAssetError.archive }
        let count = tail.zip16(end+10), bytes = tail.metalUInt32(end+12)
        directory = tail.metalUInt32(end+16)
        guard tail.metalUInt32(end+4) == 0, tail.zip16(end+8) == count, (1...8).contains(count),
              bytes >= count*46, bytes <= 1 << 20, directory+bytes == file.size-length+end else {
            throw MetalAssetError.archive
        }
        let table = try file.read(directory, bytes)
        var pos = 0, total = 0
        for _ in 0..<count {
            guard pos+46 <= bytes, table.metalUInt32(pos) == 0x02014b50 else { throw MetalAssetError.archive }
            let nameLength = table.zip16(pos+28)
            let next = pos+46+nameLength+table.zip16(pos+30)+table.zip16(pos+32)
            let entry = Entry(offset: table.metalUInt32(pos+42), flags: table.zip16(pos+8),
                              method: table.zip16(pos+10), crc: table.metalUInt32(pos+16),
                              compressed: table.metalUInt32(pos+20), size: table.metalUInt32(pos+24))
            guard next <= bytes, (1...255).contains(nameLength), table.zip16(pos+34) == 0,
                  let name = String(data: table[(pos+46)..<(pos+46+nameLength)], encoding: .ascii),
                  name.range(of: #"^[A-Za-z0-9_-]+\.(json|glb|mp3|wav|m4a|png|jpg|webp)\z"#, options: .regularExpression) != nil,
                  entries[name] == nil, entry.offset+30+nameLength+entry.compressed <= directory,
                  entry.flags & ~0x080e == 0, entry.method == 0 || entry.method == 8 else {
                throw MetalAssetError.archive
            }
            total += entry.size
            guard total <= 48 << 20, !name.hasSuffix(".json") || entry.size <= 65536 else {
                throw MetalAssetError.limit
            }
            entries[name] = entry
            pos = next
        }
        guard pos == bytes else { throw MetalAssetError.archive }
    }

    func contains(_ name: String) -> Bool { entries[name] != nil }

    func read(_ name: String, limit: Int) throws -> Data {
        guard let e = entries[name], e.size > 0, e.size <= limit, e.compressed > 0,
              e.compressed <= limit+65536 else { throw MetalAssetError.limit }
        let header = try file.read(e.offset, 30)
        let length = header.zip16(26), start = e.offset+30+length+header.zip16(28)
        guard header.metalUInt32(0) == 0x04034b50, header.zip16(6) == e.flags, header.zip16(8) == e.method,
              length == name.utf8.count, start+e.compressed <= directory,
              try file.read(e.offset+30, length).elementsEqual(name.utf8),
              e.flags & 8 != 0 || (header.metalUInt32(14) == e.crc && header.metalUInt32(18) == e.compressed
                                    && header.metalUInt32(22) == e.size) else { throw MetalAssetError.archive }
        let compressed = try file.read(start, e.compressed)
        let data = e.method == 0 ? compressed : try Self.inflateRaw(compressed, size: e.size)
        let crc = data.withUnsafeBytes { crc32(0, $0.bindMemory(to: Bytef.self).baseAddress, uInt(data.count)) }
        guard data.count == e.size, crc == e.crc else { throw MetalAssetError.archive }
        return data
    }

    private static func inflateRaw(_ input: Data, size: Int) throws -> Data {
        var stream = z_stream()
        guard inflateInit2_(&stream, -MAX_WBITS, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else {
            throw MetalAssetError.archive
        }
        defer { inflateEnd(&stream) }
        var output = Data(count: size)
        let status = input.withUnsafeBytes { src in
            output.withUnsafeMutableBytes { dst in
                stream.next_in = UnsafeMutablePointer(mutating: src.bindMemory(to: Bytef.self).baseAddress)
                stream.avail_in = uInt(src.count)
                stream.next_out = dst.bindMemory(to: Bytef.self).baseAddress
                stream.avail_out = uInt(dst.count)
                return inflate(&stream, Z_FINISH)
            }
        }
        guard status == Z_STREAM_END, stream.total_out == size, stream.total_in == input.count else {
            throw MetalAssetError.archive
        }
        return output
    }
}
