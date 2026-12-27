import Foundation
import simd

enum BundledPet: String, CaseIterable {
    case cat = "@cat", bird = "@bird"

    var resource: String { self == .cat ? "Ginger" : "Kingfisher" }
    var driver: String { self == .cat ? "cat" : "avian" }
    var archive: URL? { Bundle.main.url(forResource: resource, withExtension: "zip") }
}

struct MetalPart {
    let firstIndex, indexCount: Int
    let image: Data?
    let color: SIMD4<Float>
    let doubleSided: Bool
}

// Intervals are in the merged mesh's vertex coordinates. Trim the zero
// fringe on import, and keep the source data out of the pose controller.
struct MetalMorph {
    let startVertex:Int
    let offsets:[SIMD3<Float>]
    let normals:[SIMD3<Float>]
    let weight:Float
    let name:String
    let node:Int
    let slot:Int
}

struct MetalMesh {
    let positions, normals: [SIMD3<Float>]
    let uv: [SIMD2<Float>]
    let joints: [SIMD4<UInt16>]
    let weights: [SIMD4<Float>]
    let indices: [UInt32]
    let image: Data
    var parts: [MetalPart] = []
    var morphs: [MetalMorph] = []
}

// The pose controller retains only this value, never the mesh, atlas or ZIP.
struct MetalSkeleton {
    let names: [String]
    let parents: [Int]
    let translations: [SIMD3<Float>]
    let rotations: [simd_quatf]
    let scales: [SIMD3<Float>]
    let jointNodes: [Int]
    let inverseBind: [simd_float4x4]
}

struct MetalClip {
    enum Channel: String, Decodable { case translation, rotation, scale, weights }
    enum Interpolation: String, Decodable { case linear = "LINEAR", step = "STEP", cubic = "CUBICSPLINE" }
    struct Track {
        let node: Int
        let channel: Channel
        let mode: Interpolation
        let times: [Float]
        let values: [SIMD4<Float>]
        var slot:Int = 0
    }
    let duration: Float
    let tracks: [Track]
}

struct MetalAsset {
    let mesh: MetalMesh
    let skeleton: MetalSkeleton
    var rig: Data?
    let name: String
    var driver = "glb"
    var clip: MetalClip?
    var idleClip, flightClip: MetalClip?
    var animated: Bool { clip != nil || idleClip != nil || flightClip != nil || driver != "glb" }
    var placement = matrix_identity_float4x4
    var contacts: [(node: Int, local: SIMD3<Float>)] = []
    var speed: Float?

    private struct Manifest: Decodable {
        let version: Int
        let name, driver: String
        let model, rig, shield, skin, music: String?
        let colors: [String]?
        let animations: [String:String]?
    }

    private static func manifest(_ zip: MetalArchive) throws -> Manifest {
        let bytes = try zip.read("manifest.json", limit: 65536)
        let entry = try JSONDecoder().decode(Manifest.self, from: bytes)
        guard entry.version == 1, entry.name.utf16.count <= 32,
              !entry.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              ["glb","cat","avian","six-leg"].contains(entry.driver)
        else { throw MetalAssetError.manifest }
        let character = entry.driver == "cat" || entry.driver == "avian"
        if let model = entry.model {
            guard model.hasSuffix(".glb"), zip.contains(model), model != entry.shield,
                  !character || entry.skin == "qiiwu-v1" else { throw MetalAssetError.manifest }
        } else {
            guard character, entry.skin == nil else { throw MetalAssetError.manifest }
            if entry.driver == "avian" {
                guard let colors=entry.colors, colors.count==4,
                      colors.allSatisfy({ $0.utf8.count==7 && $0.first=="#" && $0.dropFirst().allSatisfy(\.isHexDigit) })
                else { throw MetalAssetError.manifest }
            }
        }
        if entry.driver == "six-leg" {
            guard let rig=entry.rig,rig.hasSuffix(".json"),rig != "manifest.json",zip.contains(rig)
            else { throw MetalAssetError.manifest }
        }
        if let shield = entry.shield {
            guard entry.driver == "six-leg",zip.contains(shield),
                  [".glb",".png",".webp"].contains(where:shield.hasSuffix)
            else { throw MetalAssetError.manifest }
        }
        if entry.driver != "cat", let audio=entry.music {
            guard zip.contains(audio),[".wav",".mp3",".m4a"].contains(where:audio.hasSuffix)
            else { throw MetalAssetError.manifest }
        }
        return entry
    }

    static func packName(_ url: URL) throws -> String {
        try manifest(MetalArchive(url)).name
    }

    static func model(_ data: Data, name: String = "GLB") throws -> MetalAsset {
        try NativeGLB(data).load(name:name)
    }

    static func shield(_ data: Data) throws -> MetalMesh {
        try NativeGLB(data).load(name:"Shield", shield:true).mesh
    }

    static func load(_ url: URL) throws -> MetalAsset {
        if url.pathExtension.lowercased() == "glb" {
            let file = try MetalFile(url,limit:30 << 20)
            return try model(file.read(0,file.size),name:url.deletingPathExtension().lastPathComponent)
        }
        return try load(MetalArchive(url))
    }

    static func load(_ zip: MetalArchive, bundled: BundledPet? = nil) throws -> MetalAsset {
        let entry = try manifest(zip)
        if let bundled {
            guard entry.driver == bundled.driver, entry.model == "pet.glb" else { throw MetalAssetError.manifest }
        }
        let bytes: Data
        if let file=entry.model {
            bytes=try zip.read(file,limit:30 << 20)
        } else {
            // Legacy external packs specified only the species (and bird colours).
            // Keep their name and scene, but always use the bundled mesh and texture.
            guard let pet=BundledPet.allCases.first(where: { $0.driver == entry.driver }),
                  let url=pet.archive else { throw MetalAssetError.manifest }
            let source=try MetalArchive(url), skin=try manifest(source)
            guard skin.driver == entry.driver, skin.model == "pet.glb" else { throw MetalAssetError.manifest }
            bytes=try source.read("pet.glb",limit:30 << 20)
        }
        var result = try NativeGLB(bytes).load(name:entry.name,driver:entry.driver,bindings:entry.animations ?? [:])
        if entry.driver == "six-leg", let key = entry.rig {
            result.rig=try zip.read(key,limit:65536)
        }
        return result
    }
}
