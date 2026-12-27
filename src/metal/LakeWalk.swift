import Foundation
import simd

// Right-handed coordinates in metres. The y = 0 surface sits just above the
// submerged shelf. Tangents and foot anchors both use the same distance clock.
private enum Channel {
    typealias Point = SIMD2<Float> // x, z
    static let beats: Float = 48
    static let resolution = 576

    struct Station {
        let center: Point
        let yaw: Float
    }

    // A periodic cubic spline around the centre boulder, between the left
    // outcrop and the reef. Spend more steps per metre on tight bends so
    // the outer tripod can stay planted without overextending its knees.
    static let stations: [Station] = {
        let controls: [Point] = [
            Point(0.0,1.22), Point(-1.22,0.78), Point(-0.86,-1.70),
            Point(-1.95,-3.55), Point(-2.50,-5.68), Point(-1.04,-7.52),
            Point(0.45,-7.95), Point(2.84,-7.72), Point(3.63,-5.34),
            Point(3.17,-3.32), Point(1.75,-1.56), Point(1.36,0.52)
        ]
        let n = controls.count, subdivisions = 32
        var raw = [Station](), distance = [Float]()
        var heading: Float = -.pi, total: Float = 0
        for index in 0...(n * subdivisions) {
            let i = index / subdivisions
            let a = controls[(i + n - 1) % n], b = controls[i % n]
            let c = controls[(i + 1) % n], d = controls[(i + 2) % n]
            let t = Float(index % subdivisions) / Float(subdivisions)
            let start = (a + 4*b + c) / 6
            let linear = (c - a) * 0.5
            let square = (a - 2*b + c) * 0.5
            let cubic = ((d - a) + 3*(b - c)) / 6
            let p = start + t * (linear + t * (square + t * cubic))
            let tangent = linear + t * (2*square + 3*t*cubic)
            let turn = -atan2(tangent.y,tangent.x) - heading
            heading += atan2(sin(turn),cos(turn))
            if let last = raw.last {
                total += simd_distance(last.center,p) + 0.54 * abs(heading - last.yaw)
            }
            distance.append(total)
            raw.append(Station(center:p,yaw:heading))
        }
        var samples = [Station]()
        samples.reserveCapacity(resolution + 1)
        var segment = 0
        for i in 0...resolution {
            let x = Float(i) / Float(resolution) * total
            while segment + 2 < raw.count && distance[segment+1] < x { segment += 1 }
            let u = (x-distance[segment]) / (distance[segment+1]-distance[segment])
            samples.append(interpolate(raw[segment],raw[segment+1],u))
        }
        return samples
    }()

    static func interpolate(_ a: Station, _ b: Station, _ u: Float) -> Station {
        Station(center:a.center + (b.center-a.center)*u, yaw:a.yaw+(b.yaw-a.yaw)*u)
    }

    static func sample(_ beat: Float) -> Station {
        let turns = floor(beat / beats)
        let index = max(0,(beat-turns*beats)*Float(resolution)/beats)
        let i = min(resolution-1,Int(index))
        let s = interpolate(stations[i],stations[i+1],index-Float(i))
        return Station(center:s.center,yaw:s.yaw-turns*2*Float.pi)
    }

    static func depth(_ p: Point) -> Float {
        -0.122 + 0.016*sin(0.82*p.x+0.6*p.y) + 0.009*sin(2.1*p.x-1.2*p.y)
    }
}

struct WadePose {
    let position: SIMD3<Float>
    let size, yaw, look, steps, walk: Float
    fileprivate let beat: Float

    func target(foot: SIMD3<Float>, hip: SIMD3<Float>, phase: Float) -> SIMD3<Float> {
        // Fix the world-space support at mid-stance. During the swing use a
        // smooth arc to the next contact, sampling bed height only at its ends.
        let stance: Float = 0.575
        let clock = beat + phase
        let t = clock - floor(clock)
        let station = floor(clock) - phase + stance/2
        let dx = (foot.x + 0.16*(hip.x-foot.x))*size
        let dz = (foot.z + 0.08*(hip.z-foot.z))*size
        func anchor(_ cycle:Float) -> SIMD3<Float> {
            let a = Channel.sample(cycle)
            let c = cos(a.yaw), s = sin(a.yaw)
            let point = a.center + SIMD2(c*dx+s*dz,c*dz-s*dx)
            return SIMD3(point.x,Channel.depth(point),point.y)
        }
        var end = anchor(station)
        if t > stance {
            let next = anchor(station+1)
            let u = (t-stance)/(1-stance)
            let rise = pow(max(0,sin(.pi*u)),1.4)
            let stride = min(1,simd_distance(end,next))
            end += (next-end)*(u*u*(3-2*u))
            end.y += rise*(0.225+0.108*stride)
        }
        let v = (end-position)/size
        let c = cos(yaw), s = sin(yaw)
        return SIMD3(c*v.x-s*v.z,v.y,s*v.x+c*v.z)
    }
}

final class LakeWalk {
    private var elapsed: Double = 0
    func reset() { elapsed = 0 }

    func advance(dt:Double, aspect:Float) -> WadePose {
        // Complete the first 42 cycles, look over the near bank, then
        // finish the lap. The stop is at a phase with all six feet down.
        if dt.isFinite && dt > 0 { elapsed = (elapsed + dt).truncatingRemainder(dividingBy:24) }
        let t = Float(elapsed)
        let brake: Float = 0.75, hold: Float = 1.5
        let rate = Channel.beats/(24-hold-brake)
        let stop = 42/rate + brake/2, start = stop + hold
        let walk: Float, beat: Float
        if t < stop-brake {
            walk = 1; beat = t*rate
        } else if t < stop {
            let u = (stop-t)/brake
            walk = u; beat = 42 - 0.5*rate*brake*u*u
        } else if t < start {
            walk = 0; beat = 42
        } else if t < start+brake {
            let u = (t-start)/brake
            walk = u; beat = 42 + 0.5*rate*brake*u*u
        } else {
            walk = 1; beat = Channel.beats - (24-t)*rate
        }
        let point = Channel.sample(beat)
        let size = 1.74 + 0.46*min(1,max(0,(aspect-0.58)/0.56))
        let y = Channel.depth(point.center) + size*(0.264+0.004*sin(4 * .pi * beat)*walk)
        let sweep = 0.42*sin(t*Float.pi/3)+0.21*sin(t*Float.pi*0.75)
        let pause = (1-walk) * (1.1*sin((t-stop)*3.2)+0.24)
        return WadePose(position:SIMD3(point.center.x,y,point.center.y),size:size,
                        yaw:point.yaw,look:sweep+pause,steps:beat*0.35,walk:walk,beat:beat)
    }
}
