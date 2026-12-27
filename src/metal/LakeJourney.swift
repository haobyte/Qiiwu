import Foundation
import simd

private func journeyEase(_ t:Float,_ start:Float,_ end:Float)->Float {
    let x=min(1,max(0,(t-start)/(end-start)))
    return x*x*(3-2*x)
}

struct JourneyFrame {
    var pose: PatrolPose
    let model: simd_float4x4
    let world: Bool
    let ridge: Float
    fileprivate let projection:simd_float4x4
    fileprivate let viewport:SIMD2<Float>
    fileprivate var home:WadePose?
    fileprivate var returnWeight:Float=0
    fileprivate var waterWeight:Float=0
    fileprivate var plate:SIMD3<Float> = .zero

    func target(foot:SIMD3<Float>,hip:SIMD3<Float>,phase:Float,reach:Float)->SIMD3<Float>? {
        let p=pose,clock=p.steps/0.35+phase
        let fraction=clock-floor(clock)
        let swing=max(0,(fraction-0.565)/0.435)
        let lift=sin(Float.pi*swing)*p.walk
        var point=foot
        point.x+=(hip.x-foot.x)*0.12
        point.z+=(hip.z-foot.z)*0.07
        let planted=0.2825-fraction
        let advance=0.565*(journeyEase(swing,0,1)-0.5)
        point.x+=(fraction<0.565 ? planted : advance)*0.35*p.walk
        point.y = -0.282+0.018*waterWeight+0.12*lift
        if ridge>0 {
            // The torso follows the broad grade. Individual claws pick up
            // smaller changes in the trail that the body should not follow.
            let x=point.x*cos(p.roll)-point.y*sin(p.roll)
            let grade=(plate.x-plate.z)*x + (plate.y-plate.z)*abs(x)
            point.y+=max(-0.054,min(0.055,grade-sin(p.roll)*point.x))*ridge
        }
        if let home,returnWeight>0 {
            let q=home.target(foot:foot,hip:hip,phase:phase)
            point+=(q-point)*returnWeight
        }
        let view=projection*model
        let clip=view*SIMD4(point,1)
        let xy=SIMD2(clip.x,-clip.y)/clip.w
        let px=(xy+1)*viewport/2
        let delta=simd_clamp(px,.init(repeating:5),viewport-5)-px
        if delta != .zero {
            let correction=SIMD2(delta.x,-delta.y)*2/viewport
            let safe=view.inverse*(clip+SIMD4(correction.x*clip.w,correction.y*clip.w,0,0))
            point=SIMD3(safe.x,safe.y,safe.z)/safe.w
        }
        if reach>0 {
            let span=simd_distance(hip,point)
            if span>0.965*reach { point=hip+(point-hip)*(0.965*reach/span) }
        }
        return point
    }
}

// The first 24 seconds belong to the world-space walking loop. Both ends
// of the remaining excursion share that loop's starting transform and feet.
final class LakeJourney {
    private typealias V=SIMD3<Float>
    private typealias P=SIMD2<Float>
    private typealias Q=simd_quatf
    private static let half=Float.pi/2
    private var elapsed:Double=0
    private let home=LakeWalk()
    func reset(){elapsed=0}

    // Knots are in the original lake photograph, measured from the top left.
    // Invert LakeWater's direction mapping once, then project through the
    // current lens so the skyline stays registered while the camera moves.
    private static let skyline: [SIMD4<Float>] = {
        let knots:[P]=[
            P(-300,310),P(0,310),P(30,307),P(72,317),P(102,311),P(157,323),P(190,325),
            P(227,319),P(262,331),P(307,339),P(327,338),P(370,349),P(399,352),P(431,347),
            P(455,354),P(474,351),P(492,354),P(513,351),P(549,352),P(583,348),P(619,353),
            P(658,354),P(701,357),P(734,353),P(764,357),P(804,364),P(834,363),P(876,371),
            P(944,374),P(982,370),P(1000,372),P(1065,364),P(1110,383),P(1140,391),P(1184,376),
            P(1213,369),P(1255,354),P(1295,345),P(1323,352),P(1363,337),P(1390,335),
            P(1434,320),P(1490,306),P(1540,325),P(1580,317),P(1624,299),P(1672,284),P(1972,284)]
        return knots.map { p in
            let h=(0.5-p.y/941)/1.12302
            return SIMD4((p.x/1672-0.5)/0.63199,0.999124*h-0.041837,-0.999124-0.041837*h,0)
        }
    }()

    private struct Lens {
        let camera:V,projection:simd_float4x4,screen:P
        let center:V,right:V,up:V
        let rotation:Q
        init(_ eye:V,_ m:simd_float4x4,_ s:P){
            camera=eye; projection=m; screen=s
            let inverse=m.inverse
            func ray(_ x:Float,_ y:Float)->V{
                let p=inverse*SIMD4(x,y,0.5,1)
                return V(p.x,p.y,p.z)/p.w-eye
            }
            let mid=ray(0,0),len=simd_length(mid)
            center=mid/len
            right=(ray(1,0)-mid)/len
            up=(ray(0,1)-mid)/len
            rotation=Q(simd_float3x3(columns:(simd_normalize(right),simd_normalize(up),-center)))
        }
        func sample(_ x:Float)->Float{
            let knots=LakeJourney.skyline
            func project(_ n:Int)->P {
                let c=projection*knots[n]
                return (SIMD2(c.x,-c.y)/c.w+1)*screen/2
            }
            var lo=0,hi=knots.count-1
            while hi-lo>1 {
                let mid=(lo+hi)/2
                if project(mid).x<x {lo=mid} else {hi=mid}
            }
            let a=project(lo),b=project(hi)
            let u=min(1,max(0,(x-a.x)/max(0.001,b.x-a.x)))
            return a.y+(b.y-a.y)*u
        }
        func pose(_ p:PatrolPose,depth:Float=1.7)->(V,Q,Float){
            let u=2*p.x/screen.x-1,v=1-2*p.y/screen.y
            let position=camera+depth*(center+u*right+v*up)
            let orientation=rotation*Q(angle:p.roll,axis:V(0,0,1))*Q(angle:p.yaw,axis:V(0,1,0))
            let scale=2*depth*simd_length(up)*p.size/screen.y
            return (position,orientation,scale)
        }
        func model(_ position:V,_ orientation:Q,_ scale:Float)->simd_float4x4 {
            var m=simd_float4x4(orientation)
            for i in 0..<3 { m[i]*=scale }
            m[3]=SIMD4(position,1)
            return m
        }
    }

    func advance(dt:Double,screen:CGSize,cutout:CGRect?,camera:SIMD3<Float>,projection:simd_float4x4)->JourneyFrame?{
        if dt.isFinite && dt>0 {elapsed=(elapsed+dt).truncatingRemainder(dividingBy:98)}
        guard screen.width>0,screen.height>0,elapsed>24 else {return nil}
        let t=Float(elapsed),w=Float(screen.width),h=Float(screen.height)
        let viewport=P(w,h),lens=Lens(camera,projection,viewport)
        let pi=Float.pi,half=Self.half
        let size=min(144,max(76,min(w,h)*0.119),min(w,h)*0.23)
        let margin=size*0.282+5
        let left=margin,right=w-margin,top=margin,bottom=h-margin,r=0.82*size
        let bank=h*0.665
        func u(_ a:Float,_ b:Float)->Float { journeyEase(t,a,b) }
        func mix(_ a:Float,_ b:Float,_ q:Float)->Float { a+(b-a)*q }
        func pose(_ zone:String,_ x:Float,_ y:Float,_ yaw:Float,_ roll:Float,_ steps:Float,_ walk:Float=1)->PatrolPose {
            PatrolPose(x:x,y:y,size:size,yaw:yaw,roll:roll,steps:steps,walk:walk,
                       look:0.34*sin(t*1.28)-0.32*cos(t*0.71),zone:zone)
        }
        func frame(_ p:PatrolPose,_ ridge:Float=0)->JourneyFrame {
            let (position,orientation,scale)=lens.pose(p,depth:1.7+ridge*2.1)
            return JourneyFrame(pose:p,model:lens.model(position,orientation,scale),world:false,ridge:ridge,
                                projection:projection,viewport:viewport)
        }

        if t<31 || t>=95 {
            let departing=t<31
            let weight=departing ? 1-u(28,31) : u(95,96.6)
            let pivot=departing ? 1-u(28.55,31) : u(95,96.33)
            let join=departing ? 1-u(24,28) : u(96.6,98)
            let ref=home.advance(dt:0,aspect:w/h)
            let x=mix(departing ? -1.83 : 1.72,ref.position.x,join)
            let z=mix(0.82,ref.position.z,join)
            let shore=V(x,ref.position.y,z)
            let bearing = -pi+atan2(sin(ref.yaw+pi),cos(ref.yaw+pi))*join
            let time=departing ? t-24 : t-98
            var p=pose("bank",departing ? left : right,bank,-pi,departing ? -half : half,
                       time*0.54,0.75*(departing ? 1-u(30.62,31):u(95,95.3)))
            p.look=mix(p.look,ref.look,join)
            p.x+=(departing ? 1 : -1)*size*0.32*sin(pi*journeyEase(weight,0,0.55))
            let waterDepth=simd_dot(lens.center,shore-camera)
            let depth=mix(1.7,waterDepth,journeyEase(weight,0,0.48))
            let (origin,q,scale)=lens.pose(p,depth:depth)
            let progress=(weight*depth)/max(0.01,mix(waterDepth,depth,weight))
            var pos=origin+(shore-origin)*progress
            let height=mix(scale,ref.size,progress)
            let load=journeyEase(weight,0.24,0.52)*(1-journeyEase(weight,0.52,1.0))
            pos.y=mix(pos.y,height*0.282-0.02,load*0.73)
            let turn=simd_slerp(q,Q(angle:bearing,axis:V(0,1,0)),pivot)
            let model=lens.model(pos,turn,height)
            let xy=projection*model.columns.3
            p.x=(1+xy.x/xy.w)*w/2
            p.y=(1-xy.y/xy.w)*h/2
            p.size=height*h/(2*simd_length(lens.up)*xy.w)
            return JourneyFrame(pose:p,model:model,world:weight>0.03,ridge:0,projection:projection,
                                viewport:viewport,home:ref,returnWeight:journeyEase(join,0.74,1),waterWeight:weight)
        }
        if t<56 {
            let a=left+size*0.53,b=right-size*0.53
            let x=mix(a,b,u(35,52))
            let depth=sin(pi*x/w)
            let span=size*(0.78-0.26*depth)
            let d=max(0.24*span,0.009*w)
            let l=lens.sample(x-d),c=lens.sample(x),rr=lens.sample(x+d)
            let floor=(l+c*2+rr)*0.25
            let slope=(rr-l)/(2*d)
            let roll = -atan(0.39*tanh(slope/0.39))
            let height=floor-span*0.282/cos(roll)
            let ridge=u(33.35,35)*(1-u(52,53.65))
            let enter=t<35
            let y=enter ? mix(bank,height,u(31,35)) : mix(height,top+r,u(52,56))
            let side=enter ? left : right
            let edgeQ=enter ? -half : half
            let px=mix(side,x,ridge)+(enter ? 1 : -1)*size*0.09*sin(pi*ridge)
            let zone=ridge==1 ? "ridge" : enter ? "left" : "right"
            let stride=(bank-y)/size+(x-a)/(size*0.67)
            var p=pose(zone,px,mix(y,height,ridge),enter ? -pi*(1-ridge) : 0,mix(edgeQ,roll,ridge),
                       stride,u(31,31.35)*(1-u(55.65,56)))
            p.size=mix(size,span,ridge)
            var result=frame(p,ridge)
            result.plate=V((l-rr)/(2*d),(2*c-l-rr)/(2*d),0)
            return result
        }

        let across=(right-left-2*r)/size,down=(bottom-top-2*r)/size
        let arc=(r/size+0.282)*half
        let tl=arc+across,bl=tl+arc+down,br=bl+arc+across
        func corner(_ x:Float,_ y:Float,_ start:Float,_ f:Float,_ base:Float,_ speed:Float=1)->JourneyFrame {
            let angle=start-f*half
            return frame(pose("corner",x+r*cos(angle),y+r*sin(angle),0,half-angle,base+f*arc,speed))
        }
        if t<57 {return corner(right-r,top+r,0,t-56,0,u(56,56.2))}
        if t<70 {
            let x=mix(right-r,left+r,(t-57)/13)
            func offset(_ x:Float)->Float {
                guard let cutout else {return 0}
                let gap=max(0,Float(cutout.minX)-x,x-Float(cutout.maxX))
                return Float(cutout.maxY)*(1-journeyEase(gap,size*0.5,size*1.8))
            }
            let slope=(offset(x+0.28*size)-offset(x-0.28*size))/(0.56*size)
            return frame(pose("top",x,top+offset(x),0,pi-atan(slope),arc+(right-r-x)/size))
        }
        if t<71 {return corner(left+r,top+r,-half,t-70,tl)}
        if t<78 {
            let y=mix(top+r,bottom-r,(t-71)/7)
            return frame(pose("left",left,y,0,-half,tl+arc+(y-top-r)/size))
        }
        if t<79 {return corner(left+r,bottom-r,-pi,t-78,bl)}
        if t<91 {
            let x=mix(left+r,right-r,(t-79)/12)
            return frame(pose("bottom",x,bottom,0,0,bl+arc+(x-left-r)/size))
        }
        if t<92 {return corner(right-r,bottom-r,-pi-half,t-91,br)}
        let y=mix(bottom-r,bank,u(92,94))
        return frame(pose("right",right,y,-pi*u(94,95),half,br+arc+(bottom-r-y)/size,1-u(93.75,94)))
    }
}
