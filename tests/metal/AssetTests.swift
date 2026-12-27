import Foundation
import simd
import zlib

private extension Data {
    mutating func le(_ number: Int, bytes: Int = 4) {
        for i in 0..<bytes { append(UInt8(truncatingIfNeeded: number >> (i*8))) }
    }
}

@main
struct AssetTests {
    // Three vertices, a single joint and an embedded 1x1 PNG. Tests need no
    // imported character, texture download or user library.
    static func model(replace: (String,String)? = nil, edit: (inout Data) -> Void = { _ in }) -> Data {
        var bin = Data()
        let floats: [Float] = [0,0,0, 1,0,0, 0,1,0, 0,0,1, 0,0,1, 0,0,1, 0,0, 1,0, 0,1]
        bin.append(floats.withUnsafeBytes { Data($0) })
        bin.append(Data(count: 12))
        for _ in 0..<3 { bin.le(Int(Float(1).bitPattern)); bin.append(Data(count: 12)) }
        for value in [0,1,2,0] { bin.le(value, bytes: 2) }
        bin.append(withUnsafeBytes(of: matrix_identity_float4x4) { Data($0) })
        let image = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+ip1sAAAAASUVORK5CYII=")!
        bin.append(image)
        let views = [(0,36),(36,36),(72,24),(96,12),(108,48),(156,6),(164,64),(228,image.count)]
        let table = views.map { #"{"buffer":0,"byteOffset":\#($0.0),"byteLength":\#($0.1)}"# }.joined(separator: ",")
        var json = #"""
        {"asset":{"version":"2.0"},"scenes":[{"nodes":[0]}],
         "nodes":[{"mesh":0,"skin":0,"children":[1]},{"name":"joint"}],
         "skins":[{"joints":[1],"inverseBindMatrices":6}],
         "meshes":[{"primitives":[{"attributes":{"POSITION":0,"NORMAL":1,"TEXCOORD_0":2,
             "JOINTS_0":3,"WEIGHTS_0":4},"indices":5,"material":0}]}],
         "materials":[{"pbrMetallicRoughness":{"baseColorTexture":{"index":0}}}],
         "textures":[{"source":0}],"images":[{"bufferView":7,"mimeType":"image/png"}],
         "buffers":[{"byteLength":\#(bin.count)}],"bufferViews":[\#(table)],
         "accessors":[
           {"bufferView":0,"type":"VEC3","componentType":5126,"count":3},
           {"bufferView":1,"type":"VEC3","componentType":5126,"count":3},
           {"bufferView":2,"type":"VEC2","componentType":5126,"count":3},
           {"bufferView":3,"type":"VEC4","componentType":5121,"count":3},
           {"bufferView":4,"type":"VEC4","componentType":5126,"count":3},
           {"bufferView":5,"type":"SCALAR","componentType":5123,"count":3},
           {"bufferView":6,"type":"MAT4","componentType":5126,"count":1}]}
        """#
        if let (old,new) = replace {
            precondition(json.contains(old))
            json = json.replacingOccurrences(of: old, with: new)
        }
        edit(&bin)
        while bin.count % 4 != 0 { bin.append(0) }
        while json.utf8.count % 4 != 0 { json += " " }
        var bytes = Data()
        bytes.le(0x46546c67); bytes.le(2); bytes.le(28+json.utf8.count+bin.count)
        bytes.le(json.utf8.count); bytes.le(0x4e4f534a); bytes.append(Data(json.utf8))
        bytes.le(bin.count); bytes.le(0x004e4942); bytes.append(bin)
        return bytes
    }

    // Exercise both ZIP methods. The mesh uses one literal DEFLATE block.
    static func archive(_ entries: [(String,Data)], corrupt: Set<String> = []) -> Data {
        var bytes = Data(), table = Data()
        for (name,body) in entries {
            let offset = bytes.count
            let value = body.withUnsafeBytes { crc32(0,$0.bindMemory(to: Bytef.self).baseAddress,uInt(body.count)) }
            let deflate = name == "pet.glb"
            var payload = Data()
            if deflate {
                precondition(body.count <= 65535)
                payload.append(1); payload.le(body.count, bytes: 2); payload.le(~body.count, bytes: 2)
            }
            payload.append(body)
            var header = Data()
            header.le(20); header.le(deflate ? 8 : 0, bytes: 2); header.le(0)
            header.le(Int(value) ^ (corrupt.contains(name) ? 1 : 0))
            header.le(payload.count); header.le(body.count); header.le(name.utf8.count, bytes: 2); header.le(0, bytes: 2)
            bytes.le(0x04034b50); bytes.append(header); bytes.append(Data(name.utf8)); bytes.append(payload)
            table.le(0x02014b50); table.le(20, bytes: 2); table.append(header)
            table.append(Data(count: 10)); table.le(offset); table.append(Data(name.utf8))
        }
        let directory = bytes.count
        bytes.append(table); bytes.le(0x06054b50); bytes.le(0)
        bytes.le(entries.count, bytes: 2); bytes.le(entries.count, bytes: 2)
        bytes.le(table.count); bytes.le(directory); bytes.le(0, bytes: 2)
        return bytes
    }

    static func synthetic() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".noindex")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let glb = folder.appendingPathComponent("triangle.glb"), zip = folder.appendingPathComponent("sample.zip")
        func reject(_ bytes: Data, file: URL) throws {
            try bytes.write(to: file)
            do { _ = try MetalAsset.load(file); preconditionFailure("Unexpectedly accepted invalid model") }
            catch { return }
        }
        let bytes = model()
        try bytes.write(to: glb)
        let asset = try MetalAsset.load(glb)
        precondition(asset.skeleton.parents == [-1,0] && asset.skeleton.jointNodes == [1])
        precondition(asset.mesh.positions[1] == SIMD3(1,0,0) && asset.mesh.indices == [0,1,2])
        for change in [
            (#""bufferView":7"#,#""bufferView":7,"uri":"external.png""#),
            (#""bufferView":7"#,#""bufferView":-1"#),
            (#""byteOffset":96"#,#""byteOffset":9223372036854775807"#),
            (#""bufferView":1"#,#""bufferView":1,"byteOffset":8"#),
            (#""count":3"#,#""count":2000000000"#),
            (#""children":[1]"#,#""children":[2]"#),
            (#""children":[1]"#,#""children":[1,1]"#),
            (#""joints":[1]"#,#""joints":[-1]"#),
            (#""indices":5"#,#""indices":999"#),
            (#""NORMAL":1"#,#""NORMAL":-1"#)
        ] { try reject(model(replace: change), file: glb) }
        for index in [96,156,228+16] { try reject(model { $0[index] = 9 }, file: glb) }
        try reject(bytes.dropLast(), file: glb)
        // A named buffer or image can never resolve a neighbouring file.
        do {
            _ = try MetalAsset.model(model(replace:(#""bufferView":7,"mimeType":"image/png""#, #""uri":"remote.png""#)))
            preconditionFailure("Accepted an external image")
        } catch MetalAssetError.external {}
        for bundled in BundledPet.allCases {
            guard let url=bundled.archive else { throw MetalAssetError.archive }
            let pet=try MetalAsset.load(MetalArchive(url),bundled:bundled)
            precondition(!pet.mesh.image.isEmpty && pet.mesh.parts.count==1 && pet.mesh.indices.count>500)
            precondition(pet.skeleton.jointNodes.count == (bundled == .cat ? 23 : 12))
            precondition(pet.mesh.joints.allSatisfy { $0.max() < pet.skeleton.jointNodes.count })
            let old=##"{"version":1,"name":"Legacy","driver":"\##(bundled.driver)","colors":["#000000","#112233","#445566","#ffffff"]}"##
            try archive([("manifest.json",Data(old.utf8))]).write(to:zip)
            let external=try MetalAsset.load(zip)
            precondition(external.name=="Legacy" && external.driver==pet.driver)
            precondition(external.mesh.image==pet.mesh.image && external.mesh.positions==pet.mesh.positions)
            do {
                _=try MetalAsset.load(MetalArchive(zip),bundled:bundled)
                preconditionFailure("A bundled pack must include its own GLB")
            } catch MetalAssetError.manifest {}
        }
        for invalid in [
            #"{"version":1,"name":"x","driver":"avian","colors":[]}"#,
            #"{"version":1,"name":"x","driver":"cat","skin":"qiiwu-v1"}"#,
            #"{"version":1,"name":"x","driver":"cat","model":"missing.glb","skin":"qiiwu-v1"}"#,
            #"{"version":1,"name":"x","driver":"glb"}"#
        ] { try reject(archive([("manifest.json",Data(invalid.utf8))]),file:zip) }
        for driver in ["cat","avian","glb"] {
            let m = #"{"version":1,"name":"x","driver":"\#(driver)","model":"pet.glb","skin":"qiiwu-v1"}"#
            try archive([("manifest.json",Data(m.utf8)),("pet.glb",bytes)]).write(to:zip)
            let pet=try MetalAsset.load(zip)
            precondition(pet.driver==driver && pet.rig==nil)
        }
        let manifest = Data(#"{"version":1,"name":"test","driver":"six-leg","model":"pet.glb","rig":"rig.json","shield":"shield.glb","music":"track.wav"}"#.utf8)
        let files = [("manifest.json",manifest),("rig.json",Data("{}".utf8)),("pet.glb",bytes),
                     ("shield.glb",Data([0])),("track.wav",Data([0]))]
        try archive(files, corrupt:["shield.glb","track.wav"]).write(to: zip)
        let packed = try MetalAsset.load(zip)
        precondition(packed.name == "test" && packed.mesh.indices == [0,1,2])
        try reject(archive(files, corrupt:["pet.glb"]), file: zip)
        let label = try MetalAsset.packName(zip)
        precondition(label == "test", "Scanning must only inflate and checksum the manifest")
        try reject(archive(files, corrupt:["manifest.json"]), file: zip)
        try reject(archive(files+[files[0]]), file: zip)
        try reject(archive(files+[("../extra.json",Data([0]))]), file: zip)
        try reject(archive(files).dropLast(), file: zip)
        print("Embedded mesh, index bounds, texture limits, ZIP selection and checksums passed")
    }

    static func main() throws {
        try synthetic()
        for path in CommandLine.arguments.dropFirst() {
            let url = URL(fileURLWithPath: path)
            let start = Date()
            let asset = try MetalAsset.load(url)
            let elapsed = -start.timeIntervalSinceNow
            let mesh = asset.mesh, rig = asset.skeleton
            if url.pathExtension.lowercased() == "glb" {
                precondition(asset.rig == nil)
            } else {
                let label = try MetalAsset.packName(url)
                precondition(asset.name == label && (asset.driver=="six-leg") == (asset.rig != nil))
            }
            precondition(mesh.indices.allSatisfy { $0 < mesh.positions.count })
            precondition(mesh.joints.allSatisfy { $0.max() < rig.jointNodes.count })
            precondition(mesh.weights.allSatisfy { abs($0.sum()-1) < 1e-5 })
            precondition(!mesh.image.isEmpty && rig.inverseBind.count == rig.jointNodes.count)
            print("Loaded", mesh.positions.count, "vertices,", mesh.indices.count/3, "triangles,",
                  rig.jointNodes.count, "joints in", Int(elapsed*1000), "ms")
        }
    }
}
