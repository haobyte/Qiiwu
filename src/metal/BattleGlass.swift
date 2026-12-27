import Foundation
import simd

extension BattleFX {
    // A deterministic network of branching seams. Leave the central aperture
    // completely unpainted so the 3D eye can approach from the other side.
    func glass(_ p:Point,age:Float,bird:Bool) {
        let end:Float=bird ? 2.6:4.95
        if age<0 || age>=end { return }
        let u=min(0.86,age,max(0,(end-age)*(bird ? 1.16:0.69)))
        let limit=simd_length(screen)*ease(u/(bird ? 0.42:0.48))
        let opacity=ease(u/0.11), radius=unit*(bird ? 5:94)
        let count=bird ? 12:23
        func split(_ a:Point,_ b:Point,_ width:Float,_ index:Int) {
            let length=simd_distance(a,b)
            if length<0.8 { return }
            let d=(b-a)/length
            let n=Point(-d.y,d.x)
            let parts=min(14,max(3,Int(length/(16*unit))))
            var previous=a
            for i in 1...parts {
                let q=Float(i)/Float(parts)
                let shift=i==parts ? 0:(seed(index*73+i*21)-0.5)*unit*9
                let v=a+(b-a)*q+n*shift
                let alpha=opacity*(1-ease((simd_distance(v,p)-limit)/(18*unit)))
                if alpha>0 {
                    line(previous,v,ink,width+1.5,alpha*0.88)
                    line(previous+n*(unit*0.82),v+n*(unit*0.82),ice,width,alpha)
                }
                previous=v
            }
        }
        func endPoint(_ index:Int,_ band:Int)->Point {
            let j=index%count
            let a=(Float(j)+(seed(j*19+7)-0.5)*0.51)/Float(count)
            let theta=a*(bird ? 2.28:2*Float.pi)+(bird ? -0.31:0)+(seed(j+band*61)-0.5)*0.106
            let r=radius*(bird ? pow(2.5,Float(band)):pow(1.48,Float(band)))
            return p+axis(theta)*(r*(0.89+0.22*seed(j*13+band*31)))
        }
        for i in 0..<count {
            let a=endPoint(i,0),b=endPoint(i+1,0)
            if !bird || i<count-1 {
                split(a,b,2.8,32+i)
                let center=(a+b)*0.5
                let radial=simd_normalize(center-p)
                let tip=center+radial*(unit*(8+27*seed(i*7)))
                facet(a,b,tip,ice,opacity*0.68)
                facet(a,b,center-radial*(unit*(3+9*seed(i*29))),.one,opacity*0.53)
                if !bird {
                    facet(a,tip,endPoint(i,2),ice,opacity*0.35)
                    facet(tip,b,endPoint(i+1,1),ink,opacity*0.32)
                }
            }
            let extent=bird ? 6:i%3==0 ? 7:3+Int(3*seed(i+6))
            for j in 0..<extent {
                let start=endPoint(i,j)
                if simd_distance(start,p)>limit+20*unit { break }
                let stop=endPoint(i,j+1)
                split(start,stop,j<2 ? 1.55:0.86,i*11+j)
                let rand=seed(i*47+j*71)
                if j>0 && rand<0.64 && (!bird || i<count-1) {
                    split(start,endPoint(i+1,j),0.84,i*43+j)
                }
                if rand>0.24 {
                    let angle=atan2(stop.y-p.y,stop.x-p.x)+0.3+rand*0.64
                    let fork=(start+stop)*0.5
                    split(fork,fork+axis(angle)*(unit*(22+64*rand)),0.69,i*23+j)
                }
            }
            for k in 0..<(bird ? 1:3) {
                let j=i*3+k
                let v=max(0,u-0.05-seed(j*13+7)*0.19)
                let velocity=simd_normalize(a-p)*unit*(168+442*seed(j+3))
                let chip=a+velocity*v+Point(0,unit*1020*v*v)
                let r=unit*(3+seed(j*47+1)*(bird ? 4 : k==0 ? 21:8))
                sprite(chip,Point(r,r*0.66),ice,opacity*0.76,7,angle:Float(j)+v*19)
            }
        }
        if age<0.15 { glow(p,unit*232,.one,1-ease(age/0.15)) }
    }
}
