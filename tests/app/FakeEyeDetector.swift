import Foundation
// Linked in place of AVFoundation for the interactive QA executable only.
final class EyeDetector {
    struct State {
        let message: Phrase
        let running: Bool
        let failed: Bool
    }
    var onState: ((State) -> Void)?
    var onClosed: (() -> Void)?
    var onPalm: ((Int, CGPoint, Double) -> Void)?
    var onGesture: ((Int, String, Double) -> Void)?
    var palmSession: Int?
    static var starts = 0
    static var stops = 0
    static var last: EyeDetector?
    func start() { Self.starts += 1; Self.last = self }
    func stop() { palmSession = nil; Self.stops += 1 }
    func recalibrate() {}
    func setSuppressed(_ value: Bool, palm: Int? = nil) { palmSession = palm }
}

extension CameraAccess {
    static var status: CameraAccess = .authorized
    static var requests: [@MainActor () -> Void] = []

    static func request(_ completion: @escaping @MainActor () -> Void) {
        requests.append(completion)
    }
}
