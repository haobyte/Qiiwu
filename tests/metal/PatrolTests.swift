import CoreGraphics
import Foundation

@main
struct PatrolTests {
    static func close(_ a: Float, _ b: Float, tolerance: Float = 0.001) {
        precondition(abs(a - b) <= tolerance, "Expected \(a) close to \(b)")
    }

    static func checkPose(_ p: PatrolPose, screen: CGSize) {
        precondition([p.x, p.y, p.size, p.yaw, p.roll, p.steps, p.walk, p.look].allSatisfy(\.isFinite))
        precondition(p.x > 0 && p.x < Float(screen.width) && p.y > 0 && p.y < Float(screen.height))
        precondition(p.size > 0 && p.steps >= 0 && p.walk >= 0 && p.walk <= 1 && abs(p.look) <= 2.02)
    }

    static func checkEdges(_ screen: CGSize, _ cutout: CGRect?) {
        let route = MetalPatrol(seed: 62)
        func step(_ dt: Double) -> PatrolPose {
            route.advance(dt: dt, screen: screen, cutout: cutout, notchOnly: false)
        }
        let first = step(0)
        var last = first, zones = Set<String>()
        var stopped = 0, fullLook = false, clear = false, beneath = false
        for _ in 1...12_000 {
            let p = step(1.0 / 60)
            checkPose(p, screen: screen)
            zones.insert(p.zone)
            precondition(p.steps >= last.steps && p.steps - last.steps <= 0.0141)
            precondition(hypot(p.x-last.x, p.y-last.y) <= p.size * 0.0141)
            precondition(abs(p.roll-last.roll) < 0.04)
            close(p.yaw, -.pi)
            switch p.zone {
            case "right": close(sin(p.roll), 1)
            case "bottom": close(cos(p.roll), 1)
            case "left": close(sin(p.roll), -1)
            case "corner": precondition(p.walk == 1)
            case "top":
                precondition(cos(p.roll) < -0.75)
                if p.y - p.size * 0.282 < 4 { clear = true }
                if let cutout {
                    for toe: Float in [-0.49, 0, 0.49] {
                        let x = p.x + p.size * (0.282 * sin(p.roll) - toe * cos(p.roll))
                        let y = p.y + p.size * (0.282 * cos(p.roll) + toe * sin(p.roll))
                        if x >= Float(cutout.minX) && x <= Float(cutout.maxX) {
                            precondition(y > Float(cutout.maxY))
                            beneath = true
                        }
                    }
                } else { close(p.y - p.size * 0.282, 3, tolerance: 0.05) }
            default: preconditionFailure("Unknown edge")
            }
            if p.walk == 0 && last.walk == 0 {
                close(p.steps, last.steps)
                close(p.x, last.x)
                close(p.y, last.y)
                stopped += 1
                if abs(p.look) > 0.58 { fullLook = true }
            }
            last = p
        }
        precondition(zones == ["right","bottom","left","top","corner"])
        precondition(clear && beneath == (cutout != nil))
        precondition(stopped > 70 && fullLook)
        route.reset()
        let reset = step(0)
        close(reset.steps, 0)
        close(reset.x, first.x)
        close(reset.y, first.y)
    }

    static func checkNotch(_ screen: CGSize, _ cutout: CGRect?) {
        let route = MetalPatrol(seed: 2)
        var last = route.advance(dt: 0, screen: screen, cutout: cutout, notchOnly: true)
        let center = Float(cutout?.midX ?? screen.width / 2)
        var left = false, right = false, turning = false
        for _ in 1...3600 {
            let p = route.advance(dt: 1.0 / 60, screen: screen, cutout: cutout, notchOnly: true)
            checkPose(p, screen: screen)
            precondition(p.zone == "notch" && p.roll == 0)
            precondition(p.steps >= last.steps && abs(p.yaw-last.yaw) < 0.075)
            precondition(abs(p.x-center) <= Float(screen.width)*0.191)
            if let cutout {
                precondition(p.y < Float(cutout.maxY))
                left = left || p.x < Float(cutout.minX)
                right = right || p.x > Float(cutout.maxX)
            } else {
                precondition(p.y > 24 && p.y < 70 && abs(p.x-center) < 1.23*p.size)
                left = left || p.x < center - p.size
                right = right || p.x > center + p.size
            }
            if abs(p.yaw + .pi/2) < 0.12 { turning = true }
            last = p
        }
        precondition(left && right && turning)
        let changed = route.advance(dt: 0, screen: screen, cutout: cutout, notchOnly: false)
        precondition(changed.zone == "right" && changed.steps == 0)
    }

    static func checkViewport(_ screen: CGRect, _ cutout: CGRect?, notch: Bool) {
        let route=MetalPatrol(seed:42)
        var frame=screen
        var moves=0, tightMoves=0
        var last=CGRect.zero
        for i in 0..<2400 {
            let p=route.advance(dt:1.0/24,screen:screen.size,cutout:cutout,notchOnly:notch)
            let arc=sin(min(1,Double(i%180)/24) * .pi)
            let x=screen.minX+CGFloat(p.x)-arc*0.34*Double(p.size)*sin(Double(p.roll))
            let y=screen.maxY-CGFloat(p.y)-arc*0.34*Double(p.size)*cos(Double(p.roll))
            let point=CGPoint(x:x,y:y)
            let side=ceil(CGFloat(p.size)*0.81+6)*2
            let tight=CGRect(x:max(screen.minX,min(screen.maxX-side,(x-side/2).rounded())),
                             y:max(screen.minY,min(screen.maxY-side,(y-side/2).rounded())),
                             width:side,height:side)
            let next=DesktopViewport.frame(center:point,size:CGFloat(p.size),notch:notch,
                                           screen:screen,current:frame)
            precondition(screen.contains(next) && next.contains(tight))
            precondition(next.width<=side+48 && next.height<=side+48)
            if notch { precondition(next.height<=side+16) }
            if i>0 {
                precondition(next.size==frame.size)
                if frame.contains(tight) { precondition(next==frame) }
                if next != frame { moves+=1 }
                if tight != last { tightMoves+=1 }
            }
            last=tight
            frame=next
        }
        precondition(moves>0 && moves*4<tightMoves,"Expected fewer window moves at constant animation speed")
    }

    static func checkClock() {
        let screen = CGSize(width: 1728, height: 1117)
        for only in [true, false] {
            let full = MetalPatrol(seed: 9), slow = MetalPatrol(seed: 9), other = MetalPatrol(seed: 134)
            func run(_ route: MetalPatrol, _ dt: Double) -> PatrolPose {
                route.advance(dt: dt, screen: screen, cutout: nil, notchOnly: only)
            }
            var different = false
            for _ in 1...500 {
                for _ in 0..<11 { _ = run(full,1.0/60) }
                let a = run(full,1.0/60), b = run(slow,0.2)
                close(a.steps,b.steps); close(a.x,b.x); close(a.y,b.y)
                close(a.walk,b.walk); close(a.look,b.look)
                close(a.steps,run(full,0).steps)
                close(a.steps,run(full,.nan).steps)
                if abs(a.steps-run(other,0.2).steps) > 0.05 { different = true }
            }
            precondition(different)
        }
    }

    static func main() {
        for (w,h) in [(1728,1117),(1440,900),(3440,1440),(900,1440),(1280,720)] {
            let screen = CGSize(width:w,height:h)
            let notch = CGRect(x:w/2-84,y:0,width:168,height:35)
            for cutout: CGRect? in [nil, notch] {
                checkEdges(screen,cutout)
                checkNotch(screen,cutout)
                let display=CGRect(origin:CGPoint(x:-w,y:-137),size:screen)
                checkViewport(display,cutout,notch:true)
                checkViewport(display,cutout,notch:false)
            }
        }
        checkClock()
        print("Metal patrol: edges, notch, flips, viewport coverage, window movement and frame pacing passed")
    }
}
