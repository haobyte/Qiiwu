import Foundation
import simd

enum BattleKind { case aim, entrance, bird, model }
enum BattleDirection: String {
    case none, center, left, right, down, perfect, miss
    var redirected:Bool { self == .left || self == .right || self == .down }
    var direct:Bool { self == .center || self == .perfect }
}

struct BattleWorld {
    var position: SIMD3<Float>
    var size, yaw, look, steps, walk: Float
}

// All time values are seconds. elapsed is wall time; time is the animation
// clock. All drawing points use the top-left origin of the selected display.
struct BattleFrame {
    let kind:BattleKind
    let screen:CGSize
    var pose:PatrolPose
    var lake=false, palm=false, beam=true
    var world:BattleWorld?
    var eye=CGPoint.zero, target=CGPoint.zero, redirectTarget=CGPoint.zero
    var hand:CGPoint?
    var direction:BattleDirection = .none
    var diverted:Bool { direction.redirected }
    var visible=true, finished=false, releasePalm=false, fired=false
    var born=false, restore=false
    var time:Float=0, elapsed:Float=0, attackTime:Float = -1, age:Float = -1
    var hit:Float = -1, burst:Float = -1, contactTime:Float = -1
    var musicGain:Float=0, sfxGain:Float=0, charge:Float=0, flash:Float=0
    var beamPower:Float=0, impact:Float=0, recoil:Float=0, brace:Float=0
    var white:Float=0, shield:Float=0, wave:Float=0, overload:Float=0, fade:Float=1
    var glassAge:Float = -1, peck:Float=0, fly:Float=0, startle:Float=0, wind:Float=0
    var pulse:Float=0, pitch:Float=0, blink:Float=0, focusDrop:Float=0
    var peek:Float=0, glance:Float=0
    var peckIndex=0
    var worldReturn:Float=0
    var returning:Bool { born && world != nil }
    fileprivate var guide:EdgeGuide?
    fileprivate var priorWater:WadePose?

    // The host owns the rig. Return a replacement local foot target only for
    // a path with a support surface, leaving unrelated poses untouched.
    func entranceTarget(foot:SIMD3<Float>,hip:SIMD3<Float>,phase:Float,reach:Float)->SIMD3<Float>? {
        if let guide {
            return guide.target(pose:pose,foot:foot,hip:hip,phase:phase,reach:reach)
        }
        if let priorWater {
            let water=priorWater.target(foot:foot,hip:hip,phase:phase)
            if returning && worldReturn<1 {
                let beat=pose.steps/0.35+phase
                let fraction=beat-floor(beat),swing=unit((fraction-0.565)/0.435)
                var claw=foot+(hip-foot)*0.1
                let step=fraction<0.565 ? 0.2825-fraction : 0.565*(ease(swing)-0.5)
                claw.x+=0.35*step*pose.walk
                claw.y = -0.282+0.116*sin(.pi*swing)*pose.walk
                return claw+(water-claw)*ramp(worldReturn,0.67,1)
            }
            return water
        }
        if let world, kind == .entrance {
            return SearchRun.foot(world:world,time:time,foot:foot,hip:hip,phase:phase,reach:reach)
        }
        return nil
    }
}

private func unit(_ value:Float)->Float { min(1,max(0,value)) }
private func ease(_ value:Float)->Float {
    let u=unit(value)
    return u*u*(3-2*u)
}
private func ramp(_ t:Float,_ from:Float,_ to:Float)->Float { ease((t-from)/(to-from)) }
private func mix(_ a:Float,_ b:Float,_ u:Float)->Float { a+u*(b-a) }
private func dash(_ t:Float,_ start:Float,_ end:Float,_ edge:Float=0.18)->Float {
    let u=unit((t-start)/(end-start))
    if u<edge { return u*u/(2*edge*(1-edge)) }
    if u>1-edge { return 1-(1-u)*(1-u)/(2*edge*(1-edge)) }
    return (u-edge*0.5)/(1-edge)
}

// Each show owns its own latch. Camera frames may arrive after the firing
// crossing but can never change the trajectory or rearm the camera.
final class MetalShow {
    let kind:BattleKind, screen:CGSize, start:PatrolPose
    let lake:Bool, palm:Bool, beam:Bool, apple:CGPoint
    let hits:[Float], reach:Float, notchOnly:Bool
    let startWorld:WadePose?, cutout:CGRect?
    let reentryRoute=MetalPatrol()
    private var clock:Double=0
    private var handAt:Float?
    private var released=false, lockedHand:CGPoint?
    private var locked:BattleDirection = .none
    private var pointer:CGPoint
    private var nextPeck=0
    private var reentryTime:Float=0

    init(kind:BattleKind, screen:CGSize, start:PatrolPose, lake:Bool=false, palm:Bool=false,
         beam:Bool=true, apple:CGPoint?=nil, hits:[Float]=[3.15,3.92,5.12], reach:Float=0.54,
         notchOnly:Bool=false, startWorld:WadePose?=nil, cutout:CGRect?=nil) {
        self.kind=kind; self.screen=screen; self.start=start; self.lake=lake
        self.palm=palm && kind == .entrance
        self.beam=(beam || kind == .entrance) && kind != .bird
        self.apple=apple ?? CGPoint(x:25,y:16)
        self.notchOnly=notchOnly; self.startWorld=startWorld; self.cutout=cutout
        self.hits=hits.count == 3 && hits[0]>0 && hits[1]>hits[0] && hits[2]>hits[1] && hits[2]<12
            ? hits : [3.15,3.92,5.12]
        self.reach=reach.isFinite ? min(0.8,max(0.05,reach)) : 0.54
        pointer=CGPoint(x:screen.width*0.5,y:screen.height*0.5)
    }

    var duration:Float {
        switch kind {
        case .bird: return hits[2]+2.74
        case .aim: return beam ? 5.55 : 3.2
        case .model: return 14
        case .entrance:
            switch locked {
            case .miss: return 15.67
            case .perfect: return 25.66
            case .center: return 25
            default: return 14
            }
        }
    }

    private func point(_ p:CGPoint?) -> CGPoint? {
        guard let p,p.x.isFinite,p.y.isFinite else { return nil }
        return CGPoint(x:max(0,min(screen.width,p.x)),y:max(0,min(screen.height,p.y)))
    }

    private func direction(_ raw:String?,hand:CGPoint?)->BattleDirection {
        guard hand != nil else { return .none }
        let value=raw.flatMap(BattleDirection.init(rawValue:)) ?? .center
        return value.redirected || value == .perfect ? value : .center
    }

    func advance(dt:Double,cursor:CGPoint?=nil,hand:CGPoint?=nil,direction:String?=nil)->BattleFrame {
        let first=clock==0
        if dt.isFinite { clock=min(30,clock+max(0,dt)) }
        let elapsed=Float(clock)
        var frame=BattleFrame(kind:kind,screen:screen,pose:start,lake:lake,palm:palm,beam:beam)
        frame.elapsed=elapsed
        frame.time=elapsed
        frame.eye=CGPoint(x:CGFloat(start.x),y:CGFloat(start.y))
        if kind == .bird {
            bird(at:elapsed,into:&frame)
        } else {
            let fire:Float=kind == .aim ? (beam ? 3.48 : 1.66) : (beam ? 10.48 : 10.5)
            frame.fired=elapsed>=fire
            if palm && elapsed>=7 {
                let current=point(hand)
                if !released {
                    if current == nil { handAt=nil }
                    else if handAt == nil { handAt=elapsed }
                    if frame.fired {
                        lockedHand=current
                        locked=current == nil ? .miss : self.direction(direction,hand:current)
                        released=true
                        frame.releasePalm=true
                    }
                }
                frame.hand=released ? lockedHand : current
                frame.direction=released ? locked : self.direction(direction,hand:current)
                if frame.direction == .perfect {
                    let hold=min(0.72,max(0,elapsed-10.80))
                    frame.time=elapsed-hold*(11/12)
                }
            }
            frame.age=frame.time-fire
            frame.contactTime=elapsed-fire-0.30
            frame.attackTime=frame.time-(kind == .aim ? 0 : 7)
            if kind == .aim {
                let cutoff:Float=beam ? 3.30 : fire
                if elapsed < cutoff || first,let p=point(cursor) { pointer=p }
            }
            frame.target=pointer
            effects(&frame)
            if kind == .aim { aim(&frame) }
            else if kind == .model { model(&frame) }
            else { entrance(&frame) }
        }
        frame.finished=elapsed>=duration
        return frame
    }

    private func effects(_ f:inout BattleFrame) {
        let t=f.time,a=f.attackTime,age=f.age
        let attack=a>=0 && a<5.55
        if beam && attack {
            f.charge=unit((a-0.75)/2.55)
            f.brace=ramp(a,0,0.4)*(1-ramp(a,4.35,5.55))
            f.flash=age<0 ? ramp(a,3.30,3.42) : exp(-age*20)
            if age>=0 && age<0.30 {
                f.beamPower=min(1,age/0.035)*pow(1-unit(age/0.30),0.45)
            }
            if age>=0.06 && a<4.35 { f.impact=exp(-(age-0.06)*3.2) }
            if age>=0 { f.recoil=sin(min(1,age/0.15) * .pi/2)*exp(-age*7) }
            let strength=0.2+0.28*f.charge
            f.pulse=strength+(0.16+0.36*f.charge)*(0.5+0.5*sin(t*(4+12*f.charge)))
        } else {
            f.pulse=0.18+0.08*sin(t*1.8)
        }
        if !beam {
            f.charge=ramp(age,kind == .aim ? -1.5 : -3,0)*(1-ramp(age,0,0.37))
            f.pulse+=0.7*f.charge
        }
        if kind == .aim {
            f.sfxGain=(0.14+0.72*ramp(a,0,3.48))*(1-ramp(a,4.2,5.55))
            return
        }
        f.musicGain=(0.025+0.46*ramp(t,0,7)+0.18*ramp(t,7,10.3))*(1-ramp(age,0,2.4))
        f.sfxGain=(0.18+0.68*ramp(t,0,10.48))*(1-ramp(t,11.4,14))
        if beam && !palm {
            f.white=ramp(age,0,0.2)*(1-ramp(t,11.05,13))
            f.restore=t>=11.4
        }
        if f.hand != nil {
            let raised=handAt ?? t
            f.shield=max(ramp(t-raised,-0.04,0.17),ramp(age,0,0.30))*(1-ramp(age,0.39,0.70))
            if age>=0 && age<=0.73 {
                let progress:Float=age<=0.30 ? age/0.30 : age<0.39 ? 1 : (0.73-age)/0.34
                f.wave=progress/(1+1.8*(1-progress))
            }
            f.sfxGain*=1-ramp(age,0.07,0.19)
            f.musicGain*=1-ramp(age,0.10,0.67)
        }
        let w=screen.width,h=screen.height
        switch f.direction {
        case .left: f.redirectTarget=lake ? CGPoint(x:0.19*w,y:0.55*h) : CGPoint(x:12,y:h*0.42)
        case .right: f.redirectTarget=lake ? CGPoint(x:w*0.63,y:h*0.66) : CGPoint(x:w-12,y:h*0.42)
        case .down: f.redirectTarget=CGPoint(x:w*0.5,y:lake ? h*0.84 : h-12)
        case .miss:
            let b=t-10.67
            f.glassAge=b
            f.peek=ramp(b,0.47,1.56)*(1-ramp(b,3.33,4.60))
            f.glance=ramp(b,1.56,1.97)-2*ramp(b,2.13,2.71)+ramp(b,2.95,3.39)
            f.blink=sin(.pi*ramp(b,2.72,2.88))
        case .center,.perfect:
            f.hit=t-11.21
            f.burst=t-13.37
            f.overload=ramp(f.hit,0.43,1.85)*(1-ramp(f.burst,0,0.09))
            f.fade=1-ramp(f.hit,5.18,6.18)
            f.born=t>=19.89
            f.visible=f.burst<0 || f.born
            if !f.born { f.pulse*=1-ramp(f.hit,0.18,1.08) }
        case .none: break
        }
    }

    private func aim(_ f:inout BattleFrame) {
        f.pose.walk=0
        if let water=startWorld, lake {
            f.world=BattleWorld(position:water.position,size:water.size,yaw:water.yaw,look:0,steps:water.steps,walk:0)
            f.priorWater=water
        }
        let dx=Float(pointer.x)-start.x,dy=start.y-Float(pointer.y)
        let c=cos(start.roll),s=sin(start.roll)
        let front=max(12,start.size*0.24)
        let targetYaw=atan2(-front,c*dx+s*dy)-start.yaw
        let tracking=ramp(f.time,0,0.28)*(1-ramp(f.time,beam ? 4.35 : 2.30,duration))
        f.pose.look=start.look+atan2(sin(targetYaw-start.look),cos(targetYaw-start.look))*tracking
        f.pitch=max(-0.16,min(0.16,atan2(c*dy-s*dx,hypot(c*dx+s*dy,front))))*tracking+0.08*f.recoil
    }

    private func model(_ f:inout BattleFrame) {
        if f.restore { return }
        let t=f.time
        let near=ramp(t,beam ? 1.6 : 0.4,6.8)*(1-ramp(t,12,14))
        let w=Float(screen.width),h=Float(screen.height)
        f.pose.x=mix(start.x,w*0.5,near)+w*0.059*sin(1.35*t)*near*(1-ramp(t,8,10))
        f.pose.y=mix(start.y,h*0.53,near)
        f.pose.size=mix(start.size,min(h*0.85,w*0.78),near)
        f.pose.yaw=mix(start.yaw,-.pi/2,near)
        f.pose.roll=start.roll*(1-near)
        f.pose.walk=1-ramp(t,6.2,6.8)
        f.pose.look=0.36*sin(2.2*t)*(1-ramp(t,2.0,4.3))
        f.pose.zone="model"
    }

    private func entrance(_ f:inout BattleFrame) {
        let t=f.time
        if lake {
            let end:Float=f.direction.direct ? 22.84 : f.direction == .miss ? 14.1 : 11.4
            f.focusDrop=0.64*ramp(t,1.6,6.0)*(1-ramp(t,end,end+1.5))
        }
        if f.born { reentry(&f);return }
        if f.restore {
            if let water=startWorld,lake {
                f.priorWater=water
                f.world=BattleWorld(position:water.position,size:water.size,yaw:water.yaw,
                                    look:water.look,steps:water.steps,walk:0)
            }
            return
        }
        if lake {
            let world=SearchRun.body(t)
            f.world=world
            f.pose.look=world.look
            f.pose.steps=world.steps
            f.pose.walk=world.walk
            f.pose.yaw=world.yaw
            f.pose.roll=0
            f.pose.zone="channel"
            f.visible=f.visible && t>=0.08
        } else {
            let guide=EdgeGuide(screen)
            f.guide=guide
            f.pose=guide.body(t)
        }
        f.pitch=0.08*f.recoil
        if f.direction == .miss {
            f.pose.look+=0.13*f.glance
            f.pitch+=0.045*sin(f.glassAge*4.6)*f.peek
            f.pulse*=1-f.blink
        } else if f.diverted {
            let follow=ramp(f.age,0.4,0.86)*(1-ramp(f.age,2.35,3.22))
            f.pose.look+=(f.direction == .left ? -0.78 : f.direction == .right ? 0.94 : 0)*follow
            if f.direction == .down { f.pitch-=0.32*follow }
        }
    }

    private func reentry(_ f:inout BattleFrame) {
        let age=f.time-19.89
        let stage=lake && !notchOnly ? min(age,2.7)*1.9 : age
        let dt=Double(max(0,stage-reentryTime))
        reentryTime=stage
        f.pose=reentryRoute.advance(dt:dt,screen:screen,cutout:cutout,notchOnly:notchOnly)
        if !notchOnly {
            let size=f.pose.size
            f.pose.y=mix(-0.5*size,f.pose.y,ramp(age,0,1.18))
        } else if lake {
            if let cutout {
                let x=Float(cutout.midX)
                f.pose.x=x+(f.pose.x-x)*0.53
                f.pose.size=min(72,f.pose.size*1.5)
                f.pose.y=Float(cutout.maxY)+f.pose.size*0.282+4
                f.pose.yaw = -.pi-f.pose.yaw
                f.pose.roll = .pi
                f.pose.look = -f.pose.look
            }
        }
        f.pose.look+=0.25*sin(age*2.3)
        if lake && !notchOnly && age>=2.7 {
            let first=LakeWalk().advance(dt:0,aspect:Float(screen.width/screen.height))
            f.worldReturn=ramp(age,2.7,5.11)
            f.pose.steps+=(age-2.7)*0.76
            f.pose.walk*=1-ramp(age,4.7,5.11)
            f.pose.look=mix(f.pose.look,first.look,f.worldReturn)
            f.world=BattleWorld(position:first.position,size:first.size,yaw:first.yaw,
                                look:first.look,steps:first.steps,walk:first.walk)
            f.priorWater=first
        }
    }

    private func bird(at time:Float,into f:inout BattleFrame) {
        var t=time
        if nextPeck<3 && t>=hits[nextPeck] {
            t=hits[nextPeck]
            nextPeck+=1
            f.peckIndex=nextPeck
        }
        let age=t-hits[2],out=ramp(t,0.24,2.49),back=ramp(age,0.38,2.60)
        let shock=ramp(age,0,0.18)*(1-ramp(age,0.22,0.95))
        let arc=sin(.pi*out),rise=sin(.pi*back)
        let h=Float(screen.height),w=Float(screen.width)
        f.time=t
        f.target=apple
        f.glassAge=age
        f.startle=shock
        f.musicGain=0.35
        for (index,hit) in hits.enumerated() {
            let d=t-hit
            f.peck+=ramp(d,-0.15,0)*(1-ramp(d,0.032,0.212))
            f.wind+=(index==2 ? 1.65 : 1)*ramp(d,-0.48,-0.23)*(1-ramp(d,-0.20,-0.03))
        }
        f.fly=ramp(t,0.13,0.38)*(1-ramp(t,2.1,2.45)) + ramp(age,0,0.18)*(1-ramp(age,2.27,2.63))
        f.pose.size=mix(start.size,80,out*(1-back))+min(145,w*0.14)*(arc+0.82*rise)+58*shock
        f.pose.x=mix(start.x,Float(apple.x)+58,out*(1-back))+shock*68+f.wind*14
        let height=min(h*reach,h*0.92-start.y)
        f.pose.y=mix(start.y,Float(apple.y)+28,out*(1-back))+height*(arc+0.62*rise)+shock*53+f.wind*9
        let depart=atan2(sin(Float.pi-start.yaw),cos(Float.pi-start.yaw))
        let flightYaw=start.yaw+depart*ramp(t,0,0.42)+0.24*out-Float.pi*ramp(age,0.09,0.64)+Float.pi*0.05*rise
        let turnHome=atan2(sin(start.yaw-flightYaw),cos(start.yaw-flightYaw))
        f.pose.yaw=flightYaw+turnHome*ramp(age,1.92,2.60)
        f.pose.roll=start.roll*(1-ramp(t,0,0.45)+ramp(age,2.0,2.60))
        f.pose.roll+=0.36*f.peck-0.28*f.wind-0.36*sin(2 * .pi * out)+0.46*sin(2 * .pi * back)
        f.pose.look=0.45*sin(6*t)*(1-f.fly)*(1-f.peck)
        f.pose.zone="flight"
    }
}

private struct EdgeGuide {
    let small, large, radius, right, begin, side, bend, travel:Float
    let down, across, ratio:Float
    private let stance:Float=0.565
    init(_ screen:CGSize) {
        let w=max(1,Float(screen.width)),h=max(1,Float(screen.height))
        small=min(0.247*h,0.30*w)
        large=min(1.10*h,0.96*w)
        right=w-0.032*small-1;radius=0.72*small
        begin = -0.55*small
        side=0.87*h-radius
        bend=side+radius*Float.pi/2
        travel=max(0.0001,right-radius-w/2)
        ratio=log(large/small)
        down=ceil((bend-begin)/small/0.41)
        across=ceil(((travel/(large-small)+0.46)*ratio+0.23*Float.pi)/0.41)
    }

    private func rail(_ distance:Float) -> (point:SIMD2<Float>,normal:SIMD2<Float>,angle:Float) {
        let a=min(.pi/2,max(0,(distance-side)/radius))
        let n=SIMD2(cos(a),sin(a))
        let x=right-radius*(1-n.x)-max(0,distance-bend)
        return (SIMD2(x,side+radius*n.y+min(0,distance-side)),n,a)
    }

    private func placement(_ cycle:Float) -> (distance:Float,size:Float,yaw:Float) {
        let growth=unit((cycle-down)/across)
        let size=small*exp(ratio*growth)
        let s=mix(begin,bend,unit(cycle/down))+travel*(size-small)/(large-small)
        return (s,size,-.pi+0.5*Float.pi*growth)
    }

    func body(_ t:Float)->PatrolPose {
        let u=ramp(t,4.48,6.8)
        let growth=u>=1 ? 1 : (u+log1p((large-small)*u/small)/ratio)/2
        let steps=down*dash(t,0,4.48,0.14)+across*growth
        let (s,size,yaw)=placement(steps)
        let (p,n,a)=rail(s)
        let walk=ramp(t,0,0.35)*ease(abs(t-4.48)/0.3)*ease((6.8-t)/0.45)
        let center=p-n*(size*(0.282+0.004*walk*sin(4 * .pi * steps)))
        return PatrolPose(x:center.x,y:center.y,size:size,yaw:yaw,roll:.pi/2-a,steps:steps,
                          walk:walk,look:0.34*sin(2.5*t)*(1-u),zone:"entry")
    }

    func target(pose p:PatrolPose,foot:SIMD3<Float>,hip:SIMD3<Float>,phase:Float,reach:Float)->SIMD3<Float>{
        func anchor(_ cycle:Float)->SIMD2<Float>{
            let (s,size,yaw)=placement(cycle+stance/2)
            let toe=foot+0.15*(hip-foot)
            let at=s-size*(cos(yaw)*toe.x+sin(yaw)*toe.z)
            var point=rail(at).point
            if s>bend && at<bend {
                let flat=SIMD2(right-radius+bend-at,side+radius)
                point+=(flat-point)*ease((s-bend)/travel)
            }
            return point
        }
        let cycle=floor(p.steps+phase)-phase
        let u=unit((p.steps-cycle-stance)/(1-stance))
        var point=anchor(cycle)
        if u>0 { point+=(anchor(cycle+1)-point)*ease(u) }
        // Invert the current pose around the stationary contact, including
        // the approach zoom. Depth remains free under orthographic projection.
        let dx=(point.x-p.x)/p.size,dy=(p.y-point.y)/p.size
        let c=cos(p.roll),s=sin(p.roll),cy=cos(p.yaw),sy=sin(p.yaw)
        let y=c*dy-s*dx+0.084*sin(.pi*u)*p.walk
        let across=c*dx+s*dy-cy*hip.x-sy*hip.z
        let depth=cy*(foot.z-hip.z)-sy*(foot.x-hip.x)
        let limit=sqrt(max(0,(reach-0.003)*(reach-0.003)-across*across-(y-hip.y)*(y-hip.y)))
        let z=max(-limit,min(limit,depth))
        return SIMD3(hip.x+cy*across-sy*z,y,hip.z+sy*across+cy*z)
    }
}

private enum SearchRun {
    typealias Point=SIMD2<Float>
    static let path:[Point]=[Point(0.48,-6.85),Point(-0.72,-6.12),Point(-1.32,-5.12),
                             Point(-1.32,-4),Point(-0.56,-2.53),Point(-0.68,-1.39),Point(-1.19,-0.45)]
    static let bearings:[Point]=[
        Point(0,0.2),Point(0.42,0.2),Point(0.69,1.32),Point(1.04,1.32),Point(1.4,-0.89),
        Point(1.72,-0.89),Point(1.98,0.43),Point(2.44,0.43),Point(2.73,1.14),Point(3.08,1.14),
        Point(3.44,-0.28),Point(3.9,-0.28),Point(4.18,-1.18),Point(4.54,-1.18),Point(4.86,0.32),
        Point(5.18,0.32),Point(5.48,0.91),Point(5.75,0.91),Point(6.04,-0.26),Point(6.29,0.11),Point(6.52,0)]
    static func scan(_ t:Float)->Float {
        for i in 1..<bearings.count where t<=bearings[i].x {
            let a=bearings[i-1],b=bearings[i]
            return mix(a.y,b.y,ramp(t,a.x,b.x))
        }
        return 0
    }
    static func route(_ t:Float)->(Point,Float) {
        let u=dash(t,0,2.87)*Float(path.count-1)
        let i=min(path.count-2,Int(u)),v=u-Float(i)
        let a=path[max(0,i-1)],b=path[i],c=path[i+1],d=path[min(path.count-1,i+2)]
        let cubic=(d-a)+3*(b-c)
        let square=(2*a-5*b)+(4*c-d)
        var p=b+0.5*v*((c-a)+v*(square+v*cubic))
        let right=dash(t,2.97,4.19),left=dash(t,4.36,5.55),center=dash(t,5.65,6.73)
        p.x+=2.32*right-2.02*left+0.99*center
        p.y+=1.08*right+0.62*left+0.71*center
        let a0 = -Float.pi/2-0.65*(1-ramp(t,0.35,1.1))
        let a1 = a0+0.41*(ramp(t,1.18,1.72)-ramp(t,2.03,2.6))
        let a2 = a1+0.32*(ramp(t,2.72,3.35)-ramp(t,3.9,4.4))
        return (p,a2-0.32*(ramp(t,4.12,4.72)-ramp(t,5.29,5.92)))
    }

    static func body(_ t:Float)->BattleWorld {
        let (p,yaw)=route(t)
        let speed=simd_distance(route(t-0.025).0,route(t+0.025).0)*20
        return BattleWorld(position:SIMD3(p.x,0.459,p.y),size:2.2,yaw:yaw,
                           look:scan(t),steps:t/0.32*0.35,walk:unit(speed/1.65))
    }

    static func foot(world:BattleWorld,time:Float,foot:SIMD3<Float>,hip:SIMD3<Float>,phase:Float,
                     reach:Float)->SIMD3<Float>{
        let period:Float=0.32, stance:Float=0.51
        let cycle=time/period+phase
        let plant=(floor(cycle)-phase+stance*0.5)*period
        func anchor(_ t:Float)->Point {
            let (p,yaw)=route(t)
            let c=cos(yaw),s=sin(yaw)
            return p+Point(c*foot.x+s*foot.z,c*foot.z-s*foot.x)*(world.size*mix(0.915,1,ramp(t,2.35,2.96)))
        }
        var p=anchor(plant),y:Float = -0.122
        let u=unit((cycle-floor(cycle)-stance)/(1-stance))
        if u>0 {
            let next=anchor(plant+period)
            y+=0.29*sin(.pi*u)*ease(simd_distance(p,next)/0.45)
            p+=(next-p)*ease(u)
        }
        let c=cos(world.yaw),s=sin(world.yaw)
        let delta=p-Point(world.position.x,world.position.z)
        let v=SIMD3(c*delta.x-s*delta.y,y-world.position.y,s*delta.x+c*delta.y)/world.size
        let length=simd_distance(v,hip),limit=reach*0.86
        if length<=limit || reach<=0 { return v }
        let margin=0.105*reach
        return hip+(v-hip)*((limit+margin*tanh((length-limit)/margin))/length)
    }
}

extension BattleFrame {
    // Blend from the edge in the actual lake lens. Unproject at the target
    // depth so perspective and orthographic silhouettes agree at hand-off.
    func blendReturn(camera:SIMD3<Float>, projection:simd_float4x4)->simd_float4x4? {
        guard returning,let world else {return nil}
        let u=worldReturn
        let projected=projection*SIMD4(world.position,1)
        let inverse=projection.inverse
        let w=Float(screen.width),h=Float(screen.height)
        func lift(_ x:Float,_ y:Float)->SIMD3<Float> {
            let a=inverse*SIMD4(x*2/w-1,1-y*2/h,projected.z/projected.w,1)
            return SIMD3(a.x,a.y,a.z)/a.w
        }
        let start=lift(pose.x,pose.y)
        let size=mix(simd_distance(start,lift(pose.x,pose.y-pose.size)),world.size,u)
        let z=simd_normalize(camera-start)
        let x=simd_normalize(simd_cross(SIMD3<Float>(0,1,0),z))
        let facing=simd_quatf(simd_float3x3(columns:(x,simd_cross(z,x),z)))
        let previous=facing*simd_quatf(angle:pose.roll,axis:SIMD3(0,0,1))*simd_quatf(angle:pose.yaw,axis:SIMD3(0,1,0))
        let next=simd_quatf(angle:world.yaw,axis:SIMD3(0,1,0))
        var model=simd_float4x4(simd_slerp(previous,next,ease(u/0.72)))
        for i in 0..<3 { model[i] *= size }
        model.columns.3=SIMD4(start+(world.position-start)*u,1)
        return model
    }
}
