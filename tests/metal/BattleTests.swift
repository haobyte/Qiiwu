import Foundation
import simd

@main
struct BattleTests {
    static let setup=PatrolPose(x:88,y:42,size:58,yaw:-.pi,roll:0,steps:0,walk:1,look:0,zone:"notch")
    static let screen=CGSize(width:1728,height:1117)
    static let hand=CGPoint(x:580,y:630)
    static func entrance(_ lake:Bool=false,_ notch:Bool=false)->MetalShow {
        MetalShow(kind:.entrance,screen:screen,start:setup,lake:lake,palm:true,notchOnly:notch)
    }

    static func latch() {
        for (name,branch) in [("left",BattleDirection.left),("right",.right),("down",.down),
                              ("center",.center),("perfect",.perfect)] {
            let show=entrance(true)
            let ready=show.advance(dt:8,hand:hand,direction:"left")
            precondition(!ready.fired && ready.shield>0 && !ready.releasePalm)
            let released=show.advance(dt:2.48,hand:hand,direction:name)
            precondition(released.fired && released.releasePalm && released.direction==branch)
            let contact=show.advance(dt:0.30,hand:CGPoint(x:900,y:150),direction:"right")
            precondition(!contact.releasePalm && contact.hand==hand && contact.direction==branch)
            precondition(abs(contact.wave-1)<0.0001 && contact.white==0)
            let hold=show.advance(dt:0.54)
            if branch == .perfect {
                precondition(abs(hold.time-10.84333)<0.0001 && hold.wave==1 && hold.shield>0)
            }
            let rebound=show.advance(dt:1)
            precondition(rebound.shield==0 && rebound.direction==branch)
            if branch.redirected {
                let safe=show.advance(dt:1.3)
                precondition(safe.visible && safe.burst<0 && safe.hit<0 && !safe.born && safe.diverted)
                precondition(show.advance(dt:0.4).finished)
            } else {
                let broken=show.advance(dt:2)
                precondition(broken.burst>0 && broken.fade==1 && !broken.visible && broken.overload==0)
                let clear=show.advance(dt:4.1)
                precondition(!clear.visible && clear.fade==0 && !clear.born)
                let born=show.advance(dt:2.9)
                precondition(born.visible && born.born && born.pose.zone=="right")
                let back=show.advance(dt:4.6)
                precondition(back.finished && back.worldReturn==1 && back.world != nil)
            }
        }
    }
    static func miss() {
        let show=entrance()
        _=show.advance(dt:9.9,hand:hand)
        let released=show.advance(dt:0.69)
        precondition(released.direction == .miss && released.releasePalm && released.shield==0)
        let glass=show.advance(dt:2.3,hand:hand,direction:"perfect")
        precondition(glass.direction == .miss && glass.peek==1 && glass.white==0 && glass.visible)
        precondition(show.advance(dt:2.9).finished)
        let noPalm=MetalShow(kind:.entrance,screen:screen,start:setup)
        let white=noPalm.advance(dt:10.8,hand:hand)
        precondition(white.white==1 && !white.releasePalm && white.direction == .none)
        precondition(noPalm.advance(dt:0.8).restore)
        let notch=entrance(true,true)
        _=notch.advance(dt:10.5,hand:hand)
        let top=notch.advance(dt:12)
        precondition(top.born && top.visible && top.pose.zone=="notch" && top.world == nil)
    }
    static func otherActions(){
        let aim=MetalShow(kind:.aim,screen:screen,start:setup)
        _=aim.advance(dt:0.8,cursor:CGPoint(x:840,y:700))
        _=aim.advance(dt:2.4,cursor:hand)
        let shot=aim.advance(dt:0.34,cursor:.zero)
        precondition(shot.target == hand && shot.beamPower>0 && shot.fired)
        precondition(aim.advance(dt:2.02).finished)
        let plain=MetalShow(kind:.aim,screen:screen,start:setup,beam:false)
        let ping=plain.advance(dt:1.7,cursor:hand)
        precondition(!ping.beam && ping.fired && ping.beamPower==0 && ping.charge>0.85)
        precondition(plain.advance(dt:1.5).finished)
        let model=MetalShow(kind:.model,screen:screen,start:setup,beam:false)
        precondition(model.advance(dt:3).pose.size>setup.size)
        let face=model.advance(dt:5.4)
        precondition(face.pose.size>Float(screen.height)*0.68 && face.visible)
        precondition(model.advance(dt:5.61).finished)
        for fps in [8,24,30,60] {
            let bird=MetalShow(kind:.bird,screen:screen,start:setup)
            var n=0
            for _ in 0..<(8*fps) {
                let f=bird.advance(dt:1/Double(fps))
                if f.peckIndex>0 { n+=1;precondition(f.peckIndex==n && f.peck==1) }
                if f.finished {
                    precondition(abs(f.pose.x-setup.x)<0.001 && abs(f.pose.y-setup.y)<0.001)
                    break
                }
            }
            precondition(n==3)
        }
    }
    static func motion(){
        let hip=SIMD3<Float>(0.17,-0.12,0.07),toe=SIMD3<Float>(0.4,-0.282,0.21)
        for size in [screen,CGSize(width:900,height:1440),CGSize(width:3440,height:1440)] {
            let show=MetalShow(kind:.entrance,screen:size,start:setup)
            var prior:SIMD2<Float>?
            for _ in 0..<900 {
                let f=show.advance(dt:1/120)
                let p=f.pose
                let point=f.entranceTarget(foot:toe,hip:hip,phase:0,reach:0.44)!
                let body=simd_quatf(angle:p.roll,axis:SIMD3(0,0,1))*simd_quatf(angle:p.yaw,axis:SIMD3(0,1,0))
                let axis=body.act(point)*p.size
                let q=SIMD2(p.x+axis.x,p.y-axis.y)
                if p.steps-floor(p.steps)<0.56 {
                    if let prior { precondition(simd_distance(q,prior)<0.001) }
                    prior=q
                } else { prior=nil }
            }
        }
        let lake=entrance(true)
        var left=false,right=false
        for _ in 0..<14*30 {
            let f=lake.advance(dt:1/30)
            let target=f.entranceTarget(foot:toe,hip:hip,phase:0,reach:0.44)!
            precondition(simd_distance(hip,target)<0.44)
            if f.pose.look < -0.8 { left=true }
            if f.pose.look > 1.0 { right=true }
        }
        precondition(left && right)
    }
    static func main(){
        latch()
        miss()
        otherActions()
        motion()
        print("Battle: pose continuity, planted toes, parry latch, glass, time stop, respawn and bird contacts passed")
    }
}
