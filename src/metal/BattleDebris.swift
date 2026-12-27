import Metal
import simd

// Partition original triangles by their dominant joint. All indices and UVs
// continue to reference the live mesh. Nothing replaces the player's atlas.
@MainActor
final class BattleDebris {
    struct Segment {
        let center:SIMD3<Float>
        let offset,count:Int
        let axis:SIMD3<Float>
        let direction:SIMD2<Float>
        let height, flight,spin,size:Float
    }
    let indices:MTLBuffer
    let segments:[Segment]

    init?(device:MTLDevice,assets:MetalRenderer.Assets) {
        typealias Vertex = MetalRenderer.Vertex
        let n=assets.vertices.length/MemoryLayout<Vertex>.stride
        let v=assets.vertices.contents().bindMemory(to:Vertex.self,capacity:n)
        let id=assets.indices.contents().bindMemory(to:UInt32.self,capacity:assets.count)
        var owners=Array(repeating:0,count:n)
        let split=assets.joints
        for i in 0..<n {
            let vertex=v[i]
            var best=0
            for j in 1..<4 where vertex.weights[j]>vertex.weights[best] { best=j }
            let joint=Int(vertex.joints[best])
            if joint==0 {
                let p=vertex.position
                let sector=(Float.pi+atan2(p.z,p.x))*(3/Float.pi)
                owners[i]=split+max(0,Int(sector))%6
            } else { owners[i]=joint }
        }
        var piles=Array(repeating:[UInt32](),count:split+6)
        for i in stride(from:0,to:assets.count,by:3) {
            let a=owners[Int(id[i])],b=owners[Int(id[i+1])],c=owners[Int(id[i+2])]
            let group=b==c ? b:a
            piles[group].append(id[i]);piles[group].append(id[i+1]);piles[group].append(id[i+2])
        }
        guard let sorted=device.makeBuffer(length:assets.count*4,options:.storageModeShared) else { return nil }
        var list=[Segment](),cursor=0
        for (i,pile) in piles.enumerated() where !pile.isEmpty {
            var lo=SIMD3<Float>(repeating:.greatestFiniteMagnitude),hi = -lo
            for j in pile {
                let p=v[Int(j)].position
                lo=simd_min(lo,p);hi=simd_max(hi,p)
            }
            let center=(hi+lo)*0.5
            let size=min(0.17,max(0.03,(hi-lo).min()*0.38))
            let a=Float(i)*2.39996
            let jitter=Float(i*31%17)/17
            let axis=simd_normalize(SIMD3<Float>(sin(a*1.6),cos(a),0.37))
            let direction=SIMD2<Float>(cos(a),sin(a))*(0.64+0.34*jitter)
            let flight=0.62+0.62*Float(i*7%13)/13
            let piece=Segment(center:center,offset:cursor,count:pile.count,axis:axis,direction:direction,
                              height:flight*flight*0.31,flight:flight,spin:5.6+11.8*jitter,size:size)
            list.append(piece)
            pile.withUnsafeBytes{buf in
                sorted.contents().advanced(by:cursor).copyMemory(from:buf.baseAddress!,byteCount:buf.count)
                cursor+=buf.count
            }
        }
        indices=sorted;segments=list
    }

    func transform(_ piece:Segment,time:Float,model:simd_float4x4,lake:Bool) -> simd_float4x4 {
        let origin=model*SIMD4<Float>(piece.center,1)
        let c=SIMD3(origin.x,origin.y,origin.z)
        let scale=simd_length(model.columns.0)
        let radius:Float=lake ? 0.91 : 0.59
        let t=max(0,time),u=min(1,t/piece.flight)
        let rest=max(0,t-piece.flight)
        let b=min(1,rest/(piece.flight*0.29))
        let across=piece.direction.x*radius
        let front=piece.direction.y*(lake ? 0.59:0.25)
        let floor:Float=lake ? -0.032:model.columns.3.y-scale*0.30
        let weight:Float=lake ? 0.87:0.59
        var dest=SIMD3<Float>(model.columns.3.x+scale*across,floor+piece.size*scale*weight,model.columns.3.z+scale*front)
        dest=simd_mix(c,dest,SIMD3(repeating:u*(1.58-0.58*u)))
        let bounce=4*b*(1-b)*0.108
        dest.y+=scale*piece.height*(4*u*(1-u)+bounce)
        dest.x+=scale*0.059*piece.direction.x*b
        let angle=piece.spin*(u*piece.flight+b*0.09)
        let shrink=1-(1-weight)*u
        var m=simd_float4x4(simd_quatf(angle:angle,axis:piece.axis))*model
        m.columns.0*=shrink
        m.columns.1*=shrink
        m.columns.2*=shrink
        m.columns.3=SIMD4<Float>(dest,1)-m*SIMD4<Float>(piece.center,0)
        return m
    }
}
