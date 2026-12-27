import CoreGraphics
import Foundation

// Panel-local points from the top left. The model faces +X with its feet on
// local -Y. Rotate about Y first, then roll the whole rig about the screen Z.
struct PatrolPose {
    var x, y, size, yaw, roll, steps, walk, look: Float
    var zone: String
}

final class MetalPatrol {
    private static let contact = 0.282
    private static let radius = 0.82
    private static let pace = 0.84  // model lengths per second

    private static func smooth(_ u: Double) -> Double {
        let t = max(0, min(1, u))
        return t * t * (3 - 2 * t)
    }

    // A pair of tangent arcs enters and leaves the lip of the notch. The
    // argument is distance along the glass, including both curved portions.
    private struct Roof {
        let lead, lip, width, height, radius, arc: Double
        var extra: Double { 2 * (arc - width) }

        init(width: Double, height: Double, lead: Double, lip: Double) {
            self.lead = lead
            self.lip = lip
            self.width = width
            self.height = height
            radius = (width * width + height * height) / (4 * height)
            arc = 4 * radius * atan(height / width)
        }

        func at(_ distance: Double) -> (x: Double, y: Double, tilt: Double) {
            let d = distance - lead
            if d <= 0 { return (distance, 0, 0) }
            if d >= 2 * arc + lip { return (distance - extra, 0, 0) }
            if d >= arc && d <= arc + lip { return (distance - arc + width, height, 0) }
            let descending = d < arc
            let s = descending ? d : 2 * arc + lip - d
            let angle = min(s, arc - s) / radius
            let x = radius * sin(angle), y = radius * (1 - cos(angle))
            let u = s < arc / 2 ? x : width - x
            return (lead + (descending ? u : 2 * width + lip - u),
                    s < arc / 2 ? y : height - y, descending ? angle : -angle)
        }
    }

    // All distances except the model size are in model-space units. Corner
    // travel follows the contact radius, so the gait doesn't slip on a turn.
    private struct Track {
        let size, pad, top, vertical, horizontal: Double
        let roof: Roof?
        let corner = (radius + contact) * Double.pi / 2
        var upper: Double { horizontal + (roof?.extra ?? 0) }
        var lap: Double { 2 * vertical + horizontal + upper + 4 * corner }

        init(_ screen: CGSize, _ cutout: CGRect?) {
            let w = Double(screen.width), h = Double(screen.height)
            let s = min(144, max(76, min(w, h) * 0.119), min(w, h) * 0.25)
            size = s
            pad = contact + min(3 / s, 0.04)
            horizontal = w / s - 2 * (pad + radius)
            var ceiling = pad
            if let cutout {
                let drop = Double(cutout.maxY) / s
                let edge = pad + radius + 0.62
                let width = min(1.52, Double(min(cutout.minX, screen.width - cutout.maxX)) / s - edge)
                if width >= max(0.8, drop * 2) {
                    roof = Roof(width: width, height: drop, lead: Double(cutout.minX) / s - edge - width,
                                lip: Double(cutout.width) / s + 1.24)
                } else {
                    // Too little clearance for a turn beside this cutout.
                    roof = nil
                    ceiling += drop
                }
            } else { roof = nil }
            top = ceiling
            vertical = h / s - top - pad - 2 * radius
        }
    }

    private struct Glance {
        let at, brake, hold, first, second: Double
    }
    private var screen: CGSize = .zero
    private var cutout: CGRect?
    private var notchOnly = false
    private var track: Track?
    private var elapsed = 0.0, completed = 0.0
    private var lap = 0
    private var glances: [Glance] = []
    private var linger = 0.0, turnLook = 0.0
    private var seed: UInt64

    convenience init() { self.init(seed: UInt64.random(in: .min ... .max)) }
    init(seed: UInt64) { self.seed = seed }

    private func random() -> Double {
        seed = seed &* 6364136223846793005 &+ 1442695040888963407
        return Double(seed >> 11) / 9007199254740992
    }

    func reset() {
        track = nil
        elapsed = 0
        completed = 0
        lap = 0
        glances.removeAll(keepingCapacity: true)
    }

    private func plan(_ path: Track) {
        if notchOnly {
            linger = 1.35 + random() * 1.25
            turnLook = random() < 0.38 ? 1.78 : -0.73
            return
        }
        glances.removeAll(keepingCapacity: true)
        let bottom = path.vertical + path.corner
        let left = bottom + path.horizontal + path.corner
        let upper = left + path.vertical + path.corner
        func stop(_ distance: Double) {
            let back = random() < 0.38
            let side = back || random() < 0.5 ? 1.0 : -1.0
            glances.append(Glance(at: distance / Self.pace, brake: 0.4 + 0.16 * random(),
                                  hold: 1.45 + 0.85 * random(), first: side * (0.48 + 0.31 * random()),
                                  second: side * (back ? 1.75 + 0.26 * random() : -0.58 - 0.37 * random())))
        }
        // One or two glances per lap. Keep the initial descent and the
        // corners uninterrupted, and don't pause directly under a cutout.
        let pick = random()
        if pick < 0.72 { stop(bottom + path.horizontal * (0.21 + 0.55 * random())) }
        if pick > 0.33 && path.vertical > 1.5 { stop(left + path.vertical * (0.23 + 0.44 * random())) }
        if glances.isEmpty || (glances.count == 1 && random() < 0.55) {
            let f = 0.12 + 0.13 * random()
            stop(upper + path.upper * (random() < 0.5 ? f : 1 - f))
        }
    }

    func advance(dt: Double, screen: CGSize, cutout: CGRect?, notchOnly: Bool) -> PatrolPose {
        guard screen.width.isFinite, screen.height.isFinite, min(screen.width, screen.height) > 0 else {
            return PatrolPose(x: 0, y: 0, size: 0, yaw: 0, roll: 0, steps: 0, walk: 0, look: 0, zone: "notch")
        }
        let bounds = CGRect(origin: .zero, size: screen)
        let notch = cutout.flatMap { box -> CGRect? in
            let clipped = bounds.intersection(box)
            return !clipped.isEmpty && clipped.maxY <= screen.height * 0.2 ? clipped : nil
        }
        if track == nil || self.screen != screen || self.cutout != notch || self.notchOnly != notchOnly {
            reset()
            self.screen = screen
            self.cutout = notch
            self.notchOnly = notchOnly
            let path = Track(screen, notch)
            track = path
            plan(path)
        }
        // A suspended renderer must not replay hours of missed laps on wake.
        if dt.isFinite && dt > 0 { elapsed += min(dt, 120) }
        return notchOnly ? atNotch() : onEdges(track!)
    }

    private func atNotch() -> PatrolPose {
        let w = Double(screen.width), h = Double(screen.height)
        let center = cutout.map { Double($0.midX) } ?? w / 2
        let r = Double(cutout?.width ?? 0) / 2
        let size = cutout.map { min(56, Double($0.height) * 1.34) }
            ?? min(74, max(52, h * 0.061), w * 0.18, h * 0.16)
        let y = cutout.map { Double($0.maxY) - size * Self.contact - min(3, size * 0.07) }
            ?? min(h / 2, 26 + size * 0.43)
        let span = min(w * 0.19, r + (r > 0 ? 1.12 : 1.22) * size, max(0, min(center, w - center) - size * 0.65))
        while elapsed >= 10.6 + linger {
            elapsed -= 10.6 + linger
            completed += 2 * span / size + 0.7
            lap += 1
            plan(track!)
        }
        let side = lap.isMultiple(of: 2) ? 1.0 : -1.0
        let u = Self.smooth((elapsed - 0.6) / 8)
        let hidden = max(0, min(r, span) - size * 0.7)
        let travel = 2 * ((span - hidden) * u + hidden * Self.smooth((u - 0.46) / 0.08))
        let hold = (elapsed - 8.6) / linger
        let pivot = Self.smooth((elapsed - 8.6 - linger) / 2)
        let yaw = -Double.pi / 2 * (1 + side * cos(.pi * pivot))
        let look = side * turnLook * Self.smooth(hold / 0.45) * Self.smooth((1 - hold) / 0.4)
        let walk = Self.smooth((elapsed - 0.6) / 0.85) * Self.smooth((8.6 - elapsed) / 0.85)
        return PatrolPose(x: Float(center + side * (span - travel)), y: Float(y), size: Float(size),
                          yaw: Float(yaw), roll: 0, steps: Float(completed + travel / size + 0.7 * pivot),
                          walk: Float(walk + 0.66 * sin(.pi * pivot)), look: Float(look), zone: "notch")
    }

    private func onEdges(_ path: Track) -> PatrolPose {
        let duration = path.lap / Self.pace + glances.reduce(0) { $0 + $1.brake + $1.hold }
        if elapsed >= duration {
            elapsed -= duration
            completed += path.lap
            lap += 1
            plan(path)
            return onEdges(path)
        }
        var clock = elapsed, walk = 1.0, look = 0.0
        // Integrate the braking curve so low refresh rates, skips and pauses
        // produce the same planted contacts as a continuous run.
        func integral(_ t: Double) -> Double { t * t * t * (1 - 0.5 * t) }
        for stop in glances {
            let age = clock - stop.at
            if age < 0 { break }
            let release = stop.brake + stop.hold
            if age >= release + stop.brake { clock -= release; continue }
            let brake = min(1, age / stop.brake)
            let start = max(0, (age - release) / stop.brake)
            walk = 1 - Self.smooth(brake) + Self.smooth(start)
            clock = stop.at + min(age, stop.brake) + stop.brake * (integral(start) - integral(brake))
            let sweep = Self.smooth((age - stop.brake - 0.21 * stop.hold) / (0.42 * stop.hold))
            look = (stop.first + (stop.second - stop.first) * sweep) * (1 - walk)
            break
        }
        let distance = clock * Self.pace
        let base = -2 * Double.pi * Double(lap)
        let s = path.size, r = Self.radius, half = Double.pi / 2
        let left = path.pad, right = Double(screen.width) / s - left
        let top = path.top, bottom = Double(screen.height) / s - left
        func pose(_ zone: String, _ x: Double, _ y: Double, _ roll: Double) -> PatrolPose {
            PatrolPose(x: Float(x * s), y: Float(y * s), size: Float(s), yaw: -.pi,
                       roll: Float(base + roll), steps: Float(completed + distance),
                       walk: Float(walk), look: Float(look), zone: zone)
        }
        var d = distance
        func corner(_ x: Double, _ y: Double, _ a: Double) -> PatrolPose {
            let angle = a + half * d / path.corner
            return pose("corner", x + r * cos(angle), y + r * sin(angle), half - angle)
        }
        if d < path.vertical { return pose("right", right, top + r + d, half) }
        d -= path.vertical
        if d < path.corner { return corner(right - r, bottom - r, 0) }
        d -= path.corner
        if d < path.horizontal { return pose("bottom", right - r - d, bottom, 0) }
        d -= path.horizontal
        if d < path.corner { return corner(left + r, bottom - r, half) }
        d -= path.corner
        if d < path.vertical { return pose("left", left, bottom - r - d, -half) }
        d -= path.vertical
        if d < path.corner { return corner(left + r, top + r, .pi) }
        d -= path.corner
        if d < path.upper {
            let (x, y, tilt) = path.roof?.at(d) ?? (d, 0.0, 0.0)
            return pose("top", left + r + x, top + y, -.pi - tilt)
        }
        d -= path.upper
        return corner(right - r, top + r, .pi + half)
    }
}
