import Foundation
#if !APP_CHECK
import AVFoundation
#endif

// macOS can keep the launch path for privacy checks after a running app is
// moved. Compare the original file identity as a replacement can reuse its path.
struct LaunchExecutable {
    private let path: String
    private let identity: Identity?

    private struct Identity: Equatable {
        let volume, file: UInt64

        init?(_ path: String) {
            guard let attrs = try? FileManager.default.attributesOfItem(atPath: path),
                  let volume = attrs[.systemNumber] as? NSNumber,
                  let file = attrs[.systemFileNumber] as? NSNumber else { return nil }
            self.volume = volume.uint64Value
            self.file = file.uint64Value
        }
    }

    init(url: URL? = Bundle.main.executableURL) {
        path = url?.path ?? ""
        identity = Identity(path)
    }

    var isCurrent: Bool { identity != nil && identity == Identity(path) }
}

enum CameraFeature { case eye, palm }

@MainActor
enum CameraAccess {
    case authorized, notDetermined, denied, restricted, unavailable

    var problem: Phrase? {
        switch self {
        case .authorized: return nil
        case .denied: return .settings
        case .restricted: return .cameraRestricted
        case .notDetermined, .unavailable: return .cameraFailed
        }
    }

    // The QA target provides a controllable permission response instead.
    #if !APP_CHECK
    static var status: Self {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: return .authorized
        case .notDetermined: return .notDetermined
        case .denied: return .denied
        case .restricted: return .restricted
        @unknown default: return .unavailable
        }
    }

    static func request(_ completion: @escaping @MainActor () -> Void) {
        AVCaptureDevice.requestAccess(for: .video) { _ in
            DispatchQueue.main.async { completion() }
        }
    }
    #endif
}
