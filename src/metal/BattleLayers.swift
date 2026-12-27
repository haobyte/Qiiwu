import Foundation
import simd

extension BattleFX {
    func source(_ f:BattleFrame,eye:Point) {
        let target=point(f.target),t=f.attackTime,c=f.charge
        if !f.beam {
            glow(eye,(19+42*c)*unit,amber,c)
            if f.age>=0 && f.age<1.5 {
                let radius=unit*(17+132*f.age)
                ring(target,radius,gold,1-ease(f.age/1.5),2)
                sparks(target,time:f.age,count:24,spread:unit*115,life:0.86,color:gold)
            }
            return
        }
        guard t>=0 else { return }
        if f.kind == .aim && f.age<0 {
            line(eye,target,red,4,0.23)
            line(eye,target,red,1.1,0.86)
            let progress=frac(t*(1.8+c*6))
            ring(target,(12+12*(1-progress))*unit,red,1-progress,1.5)
            ring(target,unit*9,red,0.94,1.3)
            for i in 0..<4 {
                let dir=axis(Float(i)*1.570796)*unit
                line(target+dir*6,target+dir*17,red,1.5,0.97)
            }
            glow(target,14*unit,red,0.44)
        }
        if c>0 && f.age<0 {
            let r=(27+44*c)*unit
            let beat=0.84+0.16*sin(t*(12+c*28))
            glow(eye,r*1.54,blue,(0.24+c*0.62)*beat)
            ring(eye,r,blue,(0.31+0.69*c)*beat,2,phase:t)
            ring(eye,r*0.63,ice,c*beat,1.4,phase:-t)
            for i in 0..<8 {
                let a=Float(i)*0.785398+sin(t+Float(i))*0.24
                let q=frac(t*(0.55+c*0.7)+Float(i)*0.17)
                let start=eye+axis(a)*(r*(2.75-q*1.45))
                let bend=eye+axis(a+0.78)*(r*0.83)
                var prior=start
                for j in 1...10 {
                    let l=Float(j)*0.1
                    let next=start*((1-l)*(1-l))+bend*(2*(1-l)*l)+eye*(l*l)
                    line(prior,next,j<6 ? blue:ice,0.7+l*1.45,c*(0.25+0.75*sin(q*Float.pi))*l)
                    prior=next
                }
            }
            glow(eye,(10+19*c)*unit,ice,0.45+c*0.53)
        }
        if f.flash>0 && (f.age<0 || f.kind == .aim) {
            glow(eye,unit*(50+64*f.flash),ice,f.flash)
            for dir:Point in [[136,0],[0,72]] {
                let delta=dir*(unit*f.flash)
                line(eye-delta,eye+delta,ice,4.5,f.flash,beam:true)
            }
        }
        if f.kind == .aim && f.beamPower>0 {
            let d=target-eye, tip=eye+d*ease(f.age/0.065)
            let angle=atan2(d.y,d.x)
            line(eye,tip,blue,67,f.beamPower*0.37,beam:true)
            line(eye,tip,blue,35,f.beamPower,beam:true)
            line(eye,tip,ice,12,f.beamPower,beam:true)
            for i in 0..<4 {
                let u=frac(f.age*4.5+Float(i)*0.25)
                if u<=ease(f.age/0.065) {
                    ring(eye+d*u,(22-u*8)*unit,ice,f.beamPower*0.75,1.2,phase:t,angle:angle,ratio:0.26)
                }
            }
        }
        if f.kind == .aim && f.impact>0 {
            let age=max(0,f.age-0.06)
            glow(target,(65+age*72)*unit,blue,f.impact)
            ring(target,(7+age*95)*unit,ice,f.impact,2.6)
            sparks(target,time:age,count:27,spread:152*unit,life:0.83,color:ice)
        }
    }

    func parry(_ f:BattleFrame,eye:Point,pose:BattleShield.Pose) {
        let age=f.age,center=pose.center,r=pose.radius
        if age<0 {
            if f.diverted && pose.opacity>0.35 {
                let dir:Point=f.direction == .left ? [-1,0]:f.direction == .down ? [0,1]:[1,0]
                let side=Point(-dir.y,dir.x)
                for i in 0..<2 {
                    let tip=center+dir*(r+Float(i)*12*unit)
                    for sign:Float in [-1,1] {
                        line(tip-dir*unit*11+side*unit*sign*13,tip,ice,3.4,pose.opacity)
                    }
                }
            }
            return
        }
        if age<=0.73 && (!f.diverted || age<0.39) {
            let front=eye+(screen*0.5-eye)*f.wave
            let radius=unit*(26+191*f.wave)
            let color=age>=0.39 ? aqua:blue
            for i in 0..<3 {
                let k=1-0.26*Float(i)
                ring(eye+(front-eye)*k,radius*k,color,k,2.9+f.wave*2,phase:age*2+Float(i))
            }
            for i in 0..<32 {
                let len=radius*(0.73+0.56*abs(sin(Float(i)*5+age*18)))
                let tip=front+axis(Float(i)*2.39996)*len
                line(eye+(tip-eye)*0.64,tip,ice,0.85+2*seed(i),0.37+0.47*f.wave)
            }
            glow(front,radius*1.24,color,0.58)
            ring(front,radius*0.60,ice,0.92,3.5)
            glow(front,radius*0.52,ice,0.84)
        }
        let t=pose.impact
        if t>=0 && t<0.54 {
            sparks(center,time:t,count:46,spread:r*1.68,life:0.55,color:ice)
            ring(center,r*(0.18+3.6*t),ice,pow(1-t/0.55,2),3)
            glow(center,r*0.8,aqua,pose.flash*0.8)
        }
        if f.diverted { deflection(f);return }
        if f.direction == .perfect && f.contactTime>=0 && f.contactTime<1.2 {
            let wall=f.contactTime
            let strength=ease(wall/0.08)*(1-ease((wall-0.73)/0.46))
            let slow=min(0.74,wall)/12+max(0,wall-0.74)
            let k=r*(1.06+slow*0.62)
            ring(center,k,gold,strength,3,phase:age)
            ring(center,k*1.05,amber,strength*0.6,1.3)
            for i in 0..<82 {
                let dir=axis(Float(i)*2.39996+slow*0.34)
                let tip=center+dir*(k*(0.71+0.65*seed(i*9)+slow*(0.6+2.8*seed(i*5))))
                let size=unit*(1+6*seed(i+13))
                if i%3==0 {
                    sprite(tip,Point(repeating:size),gold,strength,8)
                } else {
                    line(tip,tip+dir*(size*3.7),i%4==0 ? ice:amber,2.1,strength)
                }
            }
        }
        guard f.hit>=0 && !f.born else { return }
        let core=eye+Point(0,33*unit)
        if f.hit<0.65 {
            sparks(eye,time:f.hit,count:48,spread:240*unit,life:0.65,color:aqua)
            glow(eye,unit*148,aqua,exp(-f.hit*6))
        }
        if f.overload>0 {
            let load=f.overload
            glow(core,unit*160,blue,0.62*load)
            for i in 0..<19 {
                let angle=Float(i)*2.39996+f.hit*0.42
                let radius=unit*load*(51+336*seed(i*13))*(0.8+0.16*sin(f.time*19+angle))
                line(core,core+axis(angle)*radius,blue,10+18*seed(i),load*0.39,beam:true)
                line(core,core+axis(angle)*radius,ice,3,load*0.83,beam:true)
            }
            glow(core,unit*64,ice,load)
        }
        if f.burst>=0 && f.burst<2.68 { explosion(core,time:f.burst) }
    }

    private func explosion(_ p:Point,time t:Float) {
        let flash=1-ease(t/0.21)
        if t<1.24 {
            ring(p,(21+643*t)*unit,gold,0.87*(1-ease(t/1.24)),4,phase:0.4,angle:1.57,ratio:0.45)
        }
        for i in 0..<35 {
            let a=seed(i*7+13),b=seed(i+47),c=seed(i*11+1)
            let u=(t-0.26-0.43*b)/(1.75+0.36*a)
            if u<0 || u>1 { continue }
            let pos=p+axis(Float(i)*2.39996)*((60+119*a)*unit*(0.5+u))+Point(53,-182)*(unit*u)
            let r=(36+95*c)*(0.67+u)*unit
            let opacity=0.66*ease(u*7)*(1-ease((u-0.33)/0.67))
            sprite(pos,Point(repeating:r),RGB(repeating:0.11+0.17*b),opacity,6,
                   angle:Float(i)+u,control:SIMD4(a*18,t*0.55+c*7,0,0))
        }
        for i in 0..<25 {
            let a=seed(13*i+12),b=seed(i*5+101)
            let u=(t-0.14*a)/(0.67+0.53*b)
            if u<0 || u>1 { continue }
            let pos=p+axis(Float(i)*2.39996)*(unit*(31+a*144)*(1-exp(-6*u)))+Point(0,-103*unit*u)
            let size=(54+107*b)*(0.22+0.84*ease(u*4))*unit
            let opacity=(1-ease((u-0.3)/0.7))*0.93
            sprite(pos,Point(size,size*1.21),RGB(0.72,0.13,0.02),opacity,5,
                   angle:Float(i)*1.3+u,control:SIMD4(a*7,t*1.2+b*16,0,0))
        }
        for i in 0..<107 {
            let life=0.52+1.08*seed(i*7+2)
            if t>life { continue }
            let dir=axis(Float(i)*2.39996)
            let v=unit*(113+413*seed(i+4))
            let tip=p+dir*(v*(1-exp(-3.3*t)))+Point(0,193*t*t*unit)
            line(tip-dir*(v*0.19*exp(-3.9*t)),tip,i%3==0 ? gold:amber,1.2+3*seed(i),1-ease(t/life))
        }
        if flash>0 {
            glow(p,unit*545,amber,flash)
            glow(p,unit*234,.one,flash)
        }
    }

    private func deflection(_ f:BattleFrame) {
        let t=f.age-0.82
        guard f.age>=0.39,t<2.46 else { return }
        let origin=screen*0.5, target=point(f.redirectTarget), delta=target-origin
        if t<=0.16 {
            func progress(_ dx:Float)->Float {
                let u=min(1,max(0,1+dx/0.43))
                return 2*u/(1+u)
            }
            let head=progress(t),scale=1-0.64*head,alpha=1-ease(t/0.16)
            let a=origin+delta*progress(t-0.26),b=origin+delta*head
            line(a,b,blue,49*scale,alpha*0.54,beam:true)
            line(a,b,aqua,21*scale,alpha,beam:true)
            line(a,b,ice,6*scale,alpha)
            for i in 0..<3 {
                let u=progress(t-Float(i)*0.055)
                let radius=(1-0.64*u)*(39+12*Float(i))*unit
                ring(origin+delta*u,radius,aqua,(0.94-0.32*Float(i))*alpha,2,angle:atan2(delta.y,delta.x),ratio:0.32)
            }
            glow(b,unit*93*scale,ice,alpha)
        }
        if t<0 { return }
        sparks(target,time:t,count:33,spread:223*unit,life:0.69,color:ice)
        if !f.lake { return }
        if f.direction == .left {
            for i in 0..<47 {
                let a=seed(i+25),b=seed(i*53+51),c=seed(i*13+7)
                let speed=125+340*a,land=speed/399,extra=max(0,t-land)
                if extra>0.48 { continue }
                let lift=min(land,t)*(speed-399*min(land,t))+max(0,extra*(0.24*speed-399*extra))
                let x=cos(Float(i)*2.39996)*(min(t,land)+0.33*extra)*(82+228*b)
                let v=Point(x-21*t,-lift+24*sin(Float(i)*1.3))*unit
                let stone=Point(2+10*c,3+6*b)*unit
                sprite(target+v,stone,RGB(repeating:0.2+0.39*b),1-ease(extra/0.48),7,angle:Float(i)+t*(a-0.5)*28)
            }
            return
        }
        let right=f.direction == .right
        let span=max(0,min(screen.min()*0.34,(screen.x-target.x)*0.85))
        for j in 0..<(right ? 6:1) {
            let age=t-Float(j)*0.09
            if age<0 || age>1.9 { continue }
            let dx=Float(j)*span/5
            let p=target+Point(dx,-0.16*dx)
            let height:Float=right ? 85:318
            let width:Float=right ? 57:147
            let life=age/(right ? 0.86:1.44)
            let opacity=1-ease(life)
            let rise=height*unit*4*life*(1-life)
            let ribbons=right ? 8:19
            for i in 0..<ribbons where life<1 {
                let x=2*Float(i)/Float(ribbons-1)-1,b=seed(79*i+7)
                let drift=right ? life*88:life*16
                let base=p+Point(x*width*0.27,0)*unit
                let peak=p+Point(x*width*(0.43+life)+drift,0)*unit-Point(0,rise*(0.66+0.31*b)*(1-0.39*x*x))
                let offset=(peak.x-base.x)*0.5, breadth=unit*(right ? 17:36)*(0.71+0.46*b)
                let span=abs(offset)+breadth
                let info=SIMD4(age,Float(i)*5+Float(j),offset/span,breadth/span)
                sprite((peak+base)*0.5,Point(span,max(1,(base.y-peak.y)*0.5)),ice,min(1,opacity*1.35),10,control:info)
                let radius=unit*(9+12*b)
                sprite(peak,Point(repeating:radius),ice,opacity*0.65,6,angle:x,control:SIMD4(b*13,age,0,0))
            }
            for i in 0..<(right ? 28:118) {
                let a=seed(i+19),b=seed(i*103+7),c=seed(i*41+23)
                let u=life/(0.63+0.66*a)
                if u>1 { continue }
                let x=(b-0.5)*width*(0.32+2*u)+(right ? u*97:0)
                let dy=height*4*u*(1-u)*(0.22+0.91*c)
                let size=(0.8+3.3*a)*unit
                sprite(p+Point(x,-dy)*unit,Point(size,size*1.6),ice,1-ease(u),8,angle:b-0.5)
            }
            // The lake already owns propagation. Leave sparse broken glints
            // rather than painting a second set of circular white contours.
            for i in 0..<(right ? 9:19) {
                let radius=unit*(16+age*(77+100*seed(i*7+1)))
                let q=axis(Float(i)*2.39996+age*0.35)
                let tip=p+q*Point(radius,radius*0.21)
                let offset=Point(-q.y,q.x*0.21)*(unit*(3+7*seed(i*27+4)))
                line(tip-offset,tip+offset,ice,1.1,opacity*0.54)
            }
        }
    }
}
