import Foundation
import CoreGraphics

let wrist = CGPoint(x: 210, y: 120)
let size = CGSize(width:640,height:480)
let fingers = [180,200,220,240].map { x in
    PalmGate.Finger(base:CGPoint(x:x,y:200), middle:CGPoint(x:x,y:234), tip:CGPoint(x:x,y:271))
}
func hand(_ f:[PalmGate.Finger], mirrored: Bool=false) -> CGPoint? {
    PalmGate.center(wrist:wrist, fingers:f, size:size, mirrored:mirrored)
}
let a = hand(fingers)!, b = hand(fingers,mirrored:true)!
precondition(a.x > 0.5 && abs(a.x + b.x - 1) < 0.001 && abs(a.y - 2.0/3) < 0.001)
precondition(hand(Array(fingers.prefix(3))) == nil)
var partial = fingers
partial[0] = PalmGate.Finger(base:fingers[0].base,middle:fingers[0].middle,tip:wrist)
precondition(hand(partial) == nil)
precondition(hand(Array(repeating: fingers[1], count: 4)) == nil)
var gate=PalmGate()
precondition(gate.update(a,at:0)==nil)
precondition(gate.update(a,at:0.06)==a)
precondition(gate.update(b,at:0.12)==nil)
precondition(gate.update(b,at:0.5)==nil)
precondition(gate.update(nil,at:0.54)==nil)
precondition(gate.update(b,at:0.59)==nil)
precondition(gate.update(b,at:0.65)==b)
print("Palm: open, curled, partial, narrow, mirror, filter, dropout and hand switch passed")

// Rotate the same synthetic open hand about its palm center. Positive tilt
// points right in the source image. A positive drop moves down the display.
func pose(_ tilt: CGFloat = 0, mirrored: Bool = true, x: CGFloat = 320, drop: CGFloat = 0,
          scale: CGFloat = 1, spread: CGFloat = 1) -> PalmGate.Sample {
    let radians = tilt * .pi / 180
    func move(_ point: CGPoint) -> CGPoint {
        let dx = (point.x - 210) * scale * spread
        let dy = (point.y - 160) * scale
        return CGPoint(x: x + dx * cos(radians) + dy * sin(radians),
                       y: 240 - drop + dy * cos(radians) - dx * sin(radians))
    }
    let moved = fingers.map { PalmGate.Finger(base: move($0.base), middle: move($0.middle), tip: move($0.tip)) }
    return PalmGate.sample(wrist: move(wrist), fingers: moved, size: size, mirrored: mirrored)!
}

func gestures(_ poses: [PalmGate.Sample?], interval: Double = 0.06) -> [PalmGate.Gesture?] {
    var gate = PalmGate()
    return poses.enumerated().map { i, hand in gate.track(hand, at: Double(i)*interval)?.gesture }
}

for mirrored in [true, false] {
    let left: PalmGate.Gesture = mirrored ? .left : .right
    let right: PalmGate.Gesture = mirrored ? .right : .left
    let hands = [-32,-30,-34,-21,-14,32,32,32,8].map { pose(CGFloat($0), mirrored: mirrored) }
    precondition(gestures(hands) == [nil,.center,left,left,.center,.center,.center,right,.center])
}
let jitter = [0,15,-13,27,23,26,12,-30,16,0].map { pose(CGFloat($0), x: 175) }
precondition(gestures(jitter).compactMap { $0 }.allSatisfy { $0 == .center })
precondition(gestures([pose(31),pose(31),nil,pose(31),pose(31)]) == [nil,.center,nil,nil,.center])
precondition(gestures([pose(-35),pose(-35),pose(-35),pose(x: 490),pose(x: 490)]) ==
             [nil,.center,.left,nil,.center])

let drop = [0,0,18,45,74,72,75].map { pose(drop: CGFloat($0)) }
precondition(gestures(drop) == [nil,.center,.center,.center,.center,.center,.down])
precondition(gestures(drop + Array(repeating: pose(drop: 75), count: 10)).last == .center)
let drifting = [0,2,17,34,47,68,89,122].map { pose(drop: CGFloat($0)) }
precondition(gestures(drifting).compactMap { $0 }.allSatisfy { $0 == .center })
precondition(gestures(Array(repeating: pose(drop: 90), count: 9)).last == .center)

let push = [1.0,1.01,1.05,1.13,1.20,1.24].map { pose(scale: $0) }
precondition(gestures(push) == [nil,.center,.center,.center,.center,.perfect])
let close = pose(scale: 1.24)
let held = gestures(push + Array(repeating: close, count: 15))
precondition(held[8] == .perfect && held[11...].allSatisfy { $0 == .center })
precondition(gestures(push + [nil, close, close]).suffix(3) == [nil,nil,.center])
let slow = (0...16).map { pose(scale: 1 + CGFloat($0)*0.02) }
let turn = [1.0,1.0,1.1,1.26,1.4,1.45].map { pose(spread: $0) }
for motion in [slow, turn, [pose(),pose(),pose(),close,pose(),pose()]] {
    precondition(gestures(motion).compactMap { $0 }.allSatisfy { $0 == .center })
}
var reacquire = PalmGate()
for (i, hand) in push.enumerated() { _ = reacquire.track(hand, at: Double(i) * 0.06) }
precondition(reacquire.track(close, at: 0.50) == nil)
precondition(reacquire.track(close, at: 0.56)?.gesture == .center)
print("Palm gestures: tilt, mirror, jitter, lowered hold, short push and reacquisition passed")
