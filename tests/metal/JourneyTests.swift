import Foundation
import simd

@main
struct JourneyTests {
    typealias V=SIMD3<Float>
    static func camera(_ aspect:Float,_ t:Float)->(V,simd_float4x4){
        let depth:Float=6.68+0.18*sin(t*0.047)+max(0,1.28-aspect)*6.8+max(0,aspect-1.9)*2.8+max(0,0.82-aspect)*12
        let eye=V(0.67*sin(t*0.056),1.72+0.028*sin(t*0.073),depth)
        let front=simd_normalize(V(0.03,1.25,-3.68)-eye)
        let right=simd_normalize(simd_cross(front,V(0,1,0))),up=simd_cross(right,front)
        let view=simd_float4x4(rows:[SIMD4(right,-simd_dot(right,eye)),SIMD4(up,-simd_dot(up,eye)),
                                     SIMD4(-front,simd_dot(front,eye)),SIMD4(0,0,0,1)])
        let f=1/min(tan(Float(0.38)),0.735/aspect),z:Float=185/(0.04-185)
        let lens=simd_float4x4(columns:(SIMD4(f/aspect,0,0,0),SIMD4(0,f,0,0),SIMD4(0,0,z,-1),SIMD4(0,0,0.04*z,0)))
        return (eye,lens*view)
    }
    static func check(_ w:Int,_ h:Int){
        let aspect=Float(w)/Float(h),size=CGSize(width:w,height:h)
        let cut=CGRect(x:w/2-80,y:0,width:160,height:34)
        let journey=LakeJourney()
        let initial=LakeWalk().advance(dt:0,aspect:aspect)
        let first=SIMD4(initial.position,1)
        var previous:SIMD2<Float>?,before=Array<SIMD2<Float>?>(repeating:nil,count:6)
        var edges=Set<String>()
        var maxStep:Float=0,maxFoot:Float=0,maxClip:Float=0,tClip:Float=0,tStep:Float=0,tFoot:Float=0
        for frame in 0...98*30 {
            let time=Float(frame)/30
            let (eye,view)=camera(aspect,time)
            let p=journey.advance(dt:frame==0 ? 0:1.0/30,screen:size,cutout:cut,camera:eye,projection:view)
            if time<24 {precondition(p==nil)}
            if time>24 && time<98 {precondition(p != nil)}
            if let pose=p {
                edges.insert(pose.pose.zone)
                if time>35 && time<52 {precondition(pose.ridge==1)}
            }
            let position=p?.model.columns.3 ?? first
            let q=view*position,xy=SIMD2(q.x,-q.y)/q.w
            if let previous {
                let move=simd_distance(previous,xy)
                if move>maxStep{maxStep=move;tStep=time}
            }
            previous=xy
            if time<23 {continue}
            for i in 0..<6 {
                let a=(Float(i)+0.5)*Float.pi/3,phase:Float=i%2==0 ? 0:0.5
                let foot=V(0.435*cos(a),-0.282,0.435*sin(a))
                let hip=V(0.17*cos(a),-0.12,0.17*sin(a))
                let q:SIMD4<Float>
                if let p {
                    let toe=p.target(foot:foot,hip:hip,phase:phase,reach:0.42)!
                    let world=p.model*SIMD4(toe,1)
                    precondition(p.world || world.y>0)
                    q=view*world
                }else {
                    let toe=initial.target(foot:foot,hip:hip,phase:phase)
                    let rotated=simd_quatf(angle:initial.yaw,axis:V(0,1,0)).act(toe)
                    q=view*SIMD4(initial.position+rotated*initial.size,1)
                }
                let xy=SIMD2(q.x,-q.y)/q.w
                precondition(xy.x.isFinite && xy.y.isFinite)
                if let prior=before[i] {
                    let d=simd_distance(xy,prior)
                    if d>maxFoot {maxFoot=d;tFoot=time}
                }
                before[i]=xy
                if max(abs(xy.x),abs(xy.y))>maxClip {maxClip=max(abs(xy.x),abs(xy.y));tClip=time}
            }
        }
        precondition(maxStep<0.04,"Body jump at \(tStep)")
        precondition(maxFoot<0.08,"Foot jump at \(tFoot)")
        precondition(maxClip<=1,"Toe outside screen at \(tClip)")
        precondition(edges.isSuperset(of:["bank","corner","left","right","top","bottom","ridge"]))
    }
    static func main(){
        for (w,h) in [(1728,1117),(1920,1080),(3440,1440),(900,1440)] {check(w,h)}
        print("Lake journey: both bank joins, six-foot continuity, ridge and four screen edges passed")
    }
}
