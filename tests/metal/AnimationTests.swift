import Foundation
import simd

@main
struct AnimationTests {
    // A sparse two-primitive morph. The same animated weight drives both
    // primitives but only their middle vertices need GPU delta storage.
    static func morph(_ mode:String,index:UInt8=1) throws -> MetalAsset {
        var bin=Data()
        var views=[[String:Int]]()
        func append<T>(_ array:[T]) {
            let bytes=array.withUnsafeBytes { Data($0) }
            views.append(["buffer":0,"byteOffset":bin.count,"byteLength":bytes.count])
            bin.append(bytes)
            while !bin.count.isMultiple(of:4) {bin.append(0)}
        }
        append([Float(0),0,0, 1,0,0, 0,1,0])
        append([index])
        append([Float(0),0.25,0])
        append([Float(0),0.5,1])
        let cubic=mode=="CUBICSPLINE"
        append(cubic ? [Float(0),0,0, 0,1,0, 0,0,0] : [Float(0),1,0])
        let primitive:[String:Any]=["attributes":["POSITION":0],"targets":[["POSITION":1]]]
        let sparse:[String:Any]=["count":1,"indices":["bufferView":1,"componentType":5121],"values":["bufferView":2]]
        let animation:[String:Any]=["channels":[["sampler":0,"target":["node":0,"path":"weights"]]],
                                    "samplers":[["input":2,"output":3,"interpolation":mode]]]
        let header:[String:Any]=[
            "asset":["version":"2.0"],"scene":0,"scenes":[["nodes":[0]]],"nodes":[["mesh":0]],
            "meshes":[["primitives":[primitive,primitive],"weights":[0.2],"extras":["targetNames":["Blink"]]]],
            "buffers":[["byteLength":bin.count]],"bufferViews":views,
            "accessors":[["bufferView":0,"type":"VEC3","componentType":5126,"count":3],
                         ["type":"VEC3","componentType":5126,"count":3,"sparse":sparse],
                         ["bufferView":3,"type":"SCALAR","componentType":5126,"count":3],
                         ["bufferView":4,"type":"SCALAR","componentType":5126,"count":cubic ? 9:3]],
            "animations":[animation]
        ]
        var encoded=try JSONSerialization.data(withJSONObject:header)
        while !encoded.count.isMultiple(of:4){encoded.append(32)}
        var file=Data()
        func word(_ n:Int){ file.append(withUnsafeBytes(of:UInt32(n).littleEndian){Data($0)}) }
        word(0x46546c67);word(2);word(28+encoded.count+bin.count)
        word(encoded.count);word(0x4e4f534a);file.append(encoded)
        word(bin.count);word(0x004e4942);file.append(bin)
        return try MetalAsset.model(file)
    }

    static func checkFit(_ asset:MetalAsset) throws {
        let motion=try PetMotion(asset),mesh=asset.mesh
        var lo=SIMD3<Float>(repeating:.infinity),hi=SIMD3<Float>(repeating:-.infinity)
        for i in mesh.positions.indices {
            var p=SIMD4<Float>.zero
            for j in 0..<4 where mesh.weights[i][j]>0 {
                let skin=motion.bones[Int(mesh.joints[i][j])]
                p += (skin*SIMD4(mesh.positions[i],1))*mesh.weights[i][j]
            }
            let v=SIMD3(p.x,p.y,p.z)
            lo=simd_min(v,lo);hi=simd_max(v,hi)
        }
        let extent=hi-lo
        precondition(abs(lo.y+0.282)<1e-4 && abs(lo.x+hi.x)<1e-4 && abs(lo.z+hi.z)<1e-4)
        precondition(extent.y<=0.6201 && max(extent.x,extent.z)<=0.8401)
        print("Fitted skinned bounds",extent)
    }

    static func main() throws {
        let screen=CGSize(width:1600,height:900)
        let pose=PatrolPose(x:800,y:450,size:100,yaw:0,roll:0,steps:0.2,walk:1,look:0,zone:"bottom")
        for mode in ["STEP","LINEAR","CUBICSPLINE"] {
            let asset=try morph(mode),actor=try PetMotion(asset)
            precondition(asset.mesh.parts.count==2 && asset.animated)
            precondition(asset.mesh.morphs.map(\.startVertex)==[1,4])
            precondition(actor.morphWeights==[0.2,0.2])
            actor.animate(pose,time:0.25,bob:0,tuck:0,screen:screen)
            let expected:Float=mode=="STEP" ? 0:0.5
            precondition(actor.morphWeights==[expected,expected])
            actor.animate(pose,time:0.5,bob:0,tuck:0,screen:screen)
            precondition(actor.morphWeights==[1,1])
            actor.animate(pose,time:1,bob:0,tuck:0,screen:screen)
            precondition(actor.morphWeights==[0,0])
        }
        do { _=try morph("LINEAR",index:3);preconditionFailure("Invalid sparse index") }
        catch MetalAssetError.model {}
        print("Sparse morph intervals, shared weights, step, linear and cubic interpolation passed")
        for bundled in BundledPet.allCases {
            guard let url=bundled.archive else { throw MetalAssetError.archive }
            let actor=try PetMotion(MetalAsset.load(MetalArchive(url),bundled:bundled))
            precondition(actor.species == (bundled == .cat ? .cat : .bird))
            let a=actor.eye
            actor.animate(pose,time:0.13,bob:0,tuck:0,screen:screen,fly:1,peck:1)
            precondition(simd_distance(actor.eye,a) > 1e-4)
            precondition(actor.point(.zero,on:"Absent")==nil)
            for matrix in actor.bones {
                precondition((0...3).allSatisfy { matrix[$0].sum().isFinite })
            }
        }
        for path in CommandLine.arguments.dropFirst() {
            let url=URL(fileURLWithPath:path)
            if url.lastPathComponent=="external.glb" {
                do { _=try MetalAsset.load(url);preconditionFailure("Expected external resource rejection") }
                catch MetalAssetError.external {}
                continue
            }
            let asset=try MetalAsset.load(url)
            let actor=try PetMotion(asset)
            if url.pathExtension.lowercased()=="glb" {
                try checkFit(MetalAsset.model(Data(contentsOf:url)))
            }
            switch actor.species {
            case .generic:
                let a=actor.joint("Pivot")
                actor.animate(pose,time:0.5,bob:0,tuck:0,screen:screen)
                if asset.animated,let a {
                    let b=actor.joint("Pivot")!
                    precondition(b.y>a.y && simd_distance(b,actor.eye)<1e-6)
                    actor.animate(pose,time:1,bob:0,tuck:0,screen:screen)
                    precondition(simd_distance(actor.joint("Pivot")!,a)<1e-5)
                }
                if let p=actor.point(SIMD3(0.3,0.05,0),on:"Pivot") {
                    actor.turn(1)
                    precondition(simd_distance(p,actor.point(SIMD3(0.3,0.05,0),on:"Pivot")!)>0.01)
                    actor.aimJoint="Pivot"
                    let target=SIMD2<Float>(0.65,0.11)
                    actor.animate(pose,time:0,bob:0,tuck:0,screen:screen,aim:target)
                    let pivot=actor.joint("Pivot")!
                    let origin=actor.point(SIMD3(1,0,0),on:"Pivot")!
                    let axis=simd_normalize(origin-pivot)
                    precondition(abs(atan2(-axis.z,axis.x)-target.x)<1e-5 && abs(asin(axis.y)-target.y)<1e-5)
                    actor.turn(0)
                    actor.animate(pose,time:0,bob:0,tuck:0,screen:screen)
                    precondition(simd_distance(actor.point(SIMD3(0.3,0.05,0),on:"Pivot")!,p)<1e-5)
                }
            case .guardian:
                let before=actor.eye
                actor.animate(pose,time:0,bob:0,tuck:0,screen:screen,aim:SIMD2(0.7,0.1),target:{foot,_,_,_ in foot})
                precondition(actor.feet.count==6 && simd_distance(actor.eye,before)>0.01)
                let archive=try MetalArchive(url)
                let info=try JSONSerialization.jsonObject(with:archive.read("manifest.json",limit:65536)) as! [String:Any]
                try checkFit(MetalAsset.model(archive.read(info["model"] as! String,limit:30<<20)))
                if archive.contains("shield.glb") {
                    let shield=try MetalAsset.shield(archive.read("shield.glb",limit:30<<20))
                    let count=shield.parts.reduce(0){$0+$1.indexCount}
                    precondition(count==shield.indices.count && count>0)
                    precondition(shield.positions.allSatisfy{ abs($0.x)<=0.501 && abs($0.y)<=0.501 })
                    print("Shield triangles",count/3,"materials",shield.parts.count)
                }
            case .bird,.cat:
                actor.animate(pose,time:2,bob:0,tuck:0,screen:screen,fly:0.6,peck:0.8)
                precondition(actor.eye.sum().isFinite)
                if !asset.mesh.morphs.isEmpty {
                    actor.animate(pose,time:0,bob:0,tuck:0,screen:screen,blink:1)
                    precondition(actor.morphWeights.first==1)
                    actor.animate(pose,time:0,bob:0,tuck:0,screen:screen)
                    precondition(actor.morphWeights.first==0)
                    print("Active Blink interval",asset.mesh.morphs[0].offsets.count)
                }
            }
            print("Rig",actor.species,"joints",actor.bones.count,"clip",asset.animated)
        }
    }
}
