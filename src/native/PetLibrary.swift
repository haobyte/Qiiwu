import Foundation
import CryptoKit

struct InstalledPet: Codable, Identifiable {
    let id: String
    let name: String
    let thumbnail: Data
    let animated: Bool
    let added: Date
    var turn: Int

    static func identifier(for bytes: Data) -> String {
        SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    }
}

// Keep each pet self-contained. Enumerating the library reads small preview
// records only. The renderer loads the GLB for the selected pet on demand.
struct PetLibrary {
    let folder: URL
    private var pets: URL { folder.appendingPathComponent("Pets", isDirectory: true) }
    private let files = FileManager.default

    init() {
        #if APP_CHECK
        folder = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("test-library")
        #else
        folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(Bundle.main.bundleIdentifier!, isDirectory: true)
        #endif
    }

    var legacyModel: URL { folder.appendingPathComponent("model.plist") }
    var music: URL { folder.appendingPathComponent("music.plist") }

    private func directory(_ pet: InstalledPet) -> URL {
        pets.appendingPathComponent(pet.id, isDirectory: true)
    }

    func model(_ pet: InstalledPet) -> URL {
        directory(pet).appendingPathComponent("model.glb")
    }

    func list() throws -> [InstalledPet] {
        guard files.fileExists(atPath: pets.path) else { return [] }
        let entries = try files.contentsOfDirectory(at: pets, includingPropertiesForKeys: [.isSymbolicLinkKey],
                                                    options: .skipsHiddenFiles)
        return entries.compactMap { url -> InstalledPet? in
            let id = url.lastPathComponent
            guard id.count == 64, id.allSatisfy(\.isHexDigit),
                  (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false,
                  let data = try? Data(contentsOf: url.appendingPathComponent("info.plist")),
                  let pet = try? PropertyListDecoder().decode(InstalledPet.self, from: data),
                  pet.id == id else { return nil }
            return pet
        }.sorted { $0.added < $1.added }
    }

    private func ensureFolder(_ url: URL) throws {
        try files.createDirectory(at: url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }

    func saveMusic(_ file: LocalAsset) throws {
        try ensureFolder(folder)
        try PropertyListEncoder().encode(file).write(to: music, options: .atomic)
    }

    func add(_ pet: InstalledPet, bytes: Data) throws {
        // A cancelled or failed import cannot leave a half-installed card.
        let staging = pets.appendingPathComponent("." + UUID().uuidString)
        try ensureFolder(staging)
        defer { try? files.removeItem(at: staging) }
        try bytes.write(to: staging.appendingPathComponent("model.glb"))
        try PropertyListEncoder().encode(pet).write(to: staging.appendingPathComponent("info.plist"))
        try files.moveItem(at: staging, to: directory(pet))
    }

    func repair(_ pet: InstalledPet, bytes: Data) throws {
        let url = model(pet)
        if (try? LocalAsset.read(url, kind: .model).bytes) != bytes {
            try bytes.write(to: url, options: .atomic)
        }
    }

    func update(_ pet: InstalledPet) throws {
        try PropertyListEncoder().encode(pet).write(to: directory(pet).appendingPathComponent("info.plist"), options: .atomic)
    }

    func remove(_ pet: InstalledPet) throws {
        let url = directory(pet)
        if files.fileExists(atPath: url.path) { try files.removeItem(at: url) }
    }
}
