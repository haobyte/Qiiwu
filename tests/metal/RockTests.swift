import MetalKit
import simd

// Run next to boulder_01 and namaqualand_boulder_04 (.bin and _diff.webp).
// No window, camera permissions or external character pack are needed.
@main struct RockTests {
    @MainActor static func main() throws {
        guard let device = MTLCreateSystemDefaultDevice() else {
            throw NSError(domain:"RockTests",code:1,userInfo:[NSLocalizedDescriptionKey:"Metal device unavailable"])
        }
        let rocks = try LakeRocks(device:device)
        let eye = SIMD3<Float>(0,1.72,6.68)
        precondition(LakeRocks.shadowFootprints.count == 14)
        for rock in LakeRocks.shadowFootprints {
            precondition(rocks.contains(x:rock.x,z:rock.z))
            precondition(rocks.intersects(from:eye,to:SIMD3(rock.x,0,rock.z)))
        }
        // The water behind the central boulder is wet, but the camera's
        // line of sight reaches a triangle first. Open water in front is clear.
        let behind = SIMD3<Float>(0.65,0,-8)
        precondition(!rocks.contains(x:behind.x,z:behind.z))
        precondition(rocks.intersects(from:eye,to:behind))
        precondition(!rocks.contains(x:0,z:0))
        precondition(!rocks.intersects(from:eye,to:.zero))
        precondition(!rocks.intersects(from:SIMD3(0,1,0),to:.zero))
        print("Scanned rock footprints, camera occlusion, dry clicks and open water passed")
    }
}
