import Foundation

/// Input points are in image pixels with the origin at bottom left (Vision).
struct PalmGate {
    struct Finger {
        let base: CGPoint
        let middle: CGPoint
        let tip: CGPoint

        var extended: Bool {
            let a = CGPoint(x: middle.x-base.x, y: middle.y-base.y)
            let b = CGPoint(x: tip.x-middle.x, y: tip.y-middle.y)
            let length = hypot(a.x,a.y) * hypot(b.x,b.y)
            return length > 0 && a.x*b.x + a.y*b.y > 0.55 * length
        }
    }

    enum Gesture: String { case center, left, right, down, perfect }

    // Retain only normalized measurements, never the Vision observations or joints.
    struct Sample {
        let center: CGPoint
        let width, length, tiltDegrees: CGFloat
    }

    static func center(wrist: CGPoint, fingers: [Finger], size: CGSize, mirrored: Bool) -> CGPoint? {
        sample(wrist: wrist, fingers: fingers, size: size, mirrored: mirrored)?.center
    }

    static func sample(wrist: CGPoint, fingers: [Finger], size: CGSize, mirrored: Bool) -> Sample? {
        guard fingers.count == 4, size.width > 0, size.height > 0 else { return nil }
        let bases = fingers.map(\.base)
        let knuckle = CGPoint(x: bases.map(\.x).reduce(0,+)/4, y: bases.map(\.y).reduce(0,+)/4)
        func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x-b.x, a.y-b.y) }
        let length = distance(wrist, knuckle)
        let width = distance(bases[0], bases[3])
        // Reject tiny hands, an edge-on hand, and curled fingers (even a straight, folded finger).
        guard length > size.height * 0.065, width > length * 0.43,
              fingers.allSatisfy({ $0.extended && distance($0.tip,wrist) > distance($0.base,wrist)+length*0.38 })
        else { return nil }
        let x = (knuckle.x+wrist.x) / (2*size.width)
        let y = (knuckle.y+wrist.y) / (2*size.height)
        guard (0...1).contains(x), (0...1).contains(y) else { return nil }
        let center = CGPoint(x: mirrored ? x : 1-x, y: 1-y)
        // Measure the angle in pixels, before the frame aspect ratio can skew it.
        let dx = fingers.reduce(CGFloat.zero) { $0 + $1.tip.x } / 4 - wrist.x
        let dy = fingers.reduce(CGFloat.zero) { $0 + $1.tip.y } / 4 - wrist.y
        let tilt = atan2(mirrored ? dx : -dx, dy) * 180 / .pi
        return Sample(center: center, width: width/size.height, length: length/size.height, tiltDegrees: tilt)
    }

    private var last: CGPoint?
    private var lastTime = -Double.infinity
    mutating func update(_ point: CGPoint?, at now: Double) -> CGPoint? {
        defer { lastTime = now }
        guard let point else { last = nil; return nil }
        guard let old = last, now > lastTime, now-lastTime <= 0.18,
              hypot(point.x-old.x,point.y-old.y) < 0.22 else {
            last = point
            return nil
        }
        let filtered = CGPoint(x: old.x + 0.55*(point.x-old.x), y: old.y + 0.55*(point.y-old.y))
        last = filtered
        return filtered
    }

    private var history: [(time: Double, hand: Sample)] = []
    private var lastGesture = Gesture.center
    private var pushedAt = -Double.infinity

    mutating func track(_ hand: Sample?, at now: Double) -> (center: CGPoint, gesture: Gesture)? {
        let center = update(hand?.center, at: now)
        if center == nil {
            // Missing hand, long interval or a different hand. Reacquire from scratch.
            history.removeAll(keepingCapacity: true)
            lastGesture = .center
            pushedAt = -.infinity
        }
        guard let hand else { return nil }
        history.removeAll { now - $0.time > 0.75 }
        history.append((now, hand))
        guard let center else { return nil }
        lastGesture = classify(hand, at: now)
        return (center, lastGesture)
    }

    private mutating func classify(_ hand: Sample, at now: Double) -> Gesture {
        let recent = history.suffix(3)
        guard recent.count == 3, let first = recent.first, now - first.time >= 0.08 else { return .center }

        // Width alone increases when a hand turns toward the camera. Require
        // sustained growth in both palm dimensions, without a large sideways move.
        if now - pushedAt >= 0.65 {
            let previous = history[history.count - 2].hand
            let width = min(hand.width, previous.width)
            let length = min(hand.length, previous.length)
            let smaller = history.filter { time, before in
                (0.15...0.40).contains(now - time) &&
                hypot(before.center.x - hand.center.x, before.center.y - hand.center.y) < 0.12 &&
                width >= before.width * 1.15 && length >= before.length * 1.10 &&
                width * length >= before.width * before.length * 1.36
            }
            if smaller.count >= 2 { pushedAt = now }
        }
        if now - pushedAt < 0.30 { return .perfect }

        // Require a deliberate tilt to enter. Let a held tilt relax a little.
        let side: Gesture = hand.tiltDegrees < 0 ? .left : .right
        let threshold: CGFloat = lastGesture == side ? 19 : 25
        if recent.allSatisfy({ frame in
            let angle = frame.hand.tiltDegrees * (side == .left ? -1 : 1)
            return (threshold...80).contains(angle)
        }) { return side }

        // An upright palm must move down and settle. A stationary hand near
        // the bottom of the image, or a hand leaving the frame, is not a swipe.
        let settled = recent.allSatisfy { frame in
            abs(frame.hand.tiltDegrees) < 19 &&
            hypot(frame.hand.center.x - hand.center.x, frame.hand.center.y - hand.center.y) <= 0.025
        }
        if settled {
            let higher = history.filter { time, before in
                now - time >= 0.18 && hand.center.y - before.center.y >= 0.12 &&
                abs(before.center.x - hand.center.x) <= 0.09
            }
            if higher.count >= 2 { return .down }
        }
        return .center
    }
}
