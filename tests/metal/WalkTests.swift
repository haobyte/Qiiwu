import Foundation
import simd

@main
struct WalkTests {
    private typealias Point = SIMD3<Float>

    // Synthetic alternating tripods, independent of any local model.
    private static let feet:[Point]=(0..<6).map {
        let angle=(Float($0)+0.5)*Float.pi/3
        return Point(0.443*cos(angle),-0.28,0.443*sin(angle))
    }

    private static func foot(_ p:WadePose,_ i:Int) -> Point {
        let rest=feet[i]
        let hip=Point(rest.x*0.42,-0.13,rest.z*0.42)
        let local=p.target(foot:rest,hip:hip,phase:offset(i))
        precondition(simd_distance(local,hip)<0.421,"Target exceeds leg reach")
        return p.position + simd_quatf(angle:p.yaw,axis:Point(0,1,0)).act(local)*p.size
    }

    private static func offset(_ i:Int) -> Float {
        (i.isMultiple(of:2) ? 0 : 0.5) + 0.018*Float(i%3)
    }

    private static func planted(_ p:WadePose,_ i:Int) -> Bool {
        let x=p.steps/0.35+offset(i)
        return x-floor(x)<0.57
    }

    private static func checkLoop(_ aspect:Float,_ fps:Int) {
        let walk=LakeWalk()
        let start=walk.advance(dt:0,aspect:aspect)
        var prior=start, hits=Array(repeating:0,count:6)
        var minimum=start.position,maximum=start.position, stopped=0
        var stillLook:Float=0
        for _ in 1...(fps*24) {
            let p=walk.advance(dt:1/Double(fps),aspect:aspect)
            minimum=simd_min(minimum,p.position)
            maximum=simd_max(maximum,p.position)
            precondition(simd_distance(p.position,prior.position)<1.6/Float(fps))
            precondition(abs(sin(p.yaw-prior.yaw))<1.65/Float(fps))
            precondition(p.walk>=0 && p.walk<=1 && abs(p.look)<=1.96)
            var count=0
            for i in feet.indices {
                let a=foot(prior,i), b=foot(p,i)
                precondition(simd_distance(a,b)<7.5/Float(fps),"Jump between consecutive steps")
                if a.y>0 && b.y<=0 { hits[i]+=1 }
                if planted(p,i) {
                    precondition(b.y<0)
                    count+=1
                    if planted(prior,i) {
                        precondition(simd_distance(a,b)<0.00002,"Sliding planted toe")
                    }
                }
            }
            precondition(count>=3)
            if p.walk==0 && prior.walk==0 {
                precondition(p.position==prior.position && count==6)
                stopped+=1
                stillLook+=abs(p.look-prior.look)
            }
            prior=p
        }
        precondition(hits.allSatisfy { $0==48 })
        precondition(stopped>=fps && stillLook>1)
        precondition(minimum.x < -1.9 && maximum.x>3 && minimum.z < -7 && maximum.z>0.9)
        precondition(simd_distance(start.position,prior.position)<0.0001)
        walk.reset()
        let again=walk.advance(dt:.nan,aspect:aspect)
        precondition(start.position==again.position && start.steps==again.steps)
    }

    static func main() {
        for aspect:Float in [0.5625,0.75,1.55,1.78,2.39] {
            for fps in [18,24,30,60] { checkLoop(aspect,fps) }
        }
        print("Lake walk: loop, six grounded contacts, step continuity, 288 entries and stopped scan passed")
    }
}
