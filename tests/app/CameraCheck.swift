import AppKit

@MainActor
extension AppDelegate {
    // Uses only the QA detector and a synthetic pack. The renderer accepts a
    // show but deliberately sends no shot or completion event on its own.
    func checkCameraLifecycle(check: (Bool, String) throws -> Void) async throws {
        func wait(_ seconds: Double) async throws {
            try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
        }
        popover.performClose(nil)
        if !muted { toggleMute() }
        let folder = Bundle.main.bundleURL.deletingLastPathComponent()
        let executable = folder.appendingPathComponent("sample-executable")
        let moved = folder.appendingPathComponent("moved-" + UUID().uuidString)
        try Data([1]).write(to: executable)
        let location = LaunchExecutable(url: executable)
        try check(location.isCurrent, "Launch path matches the executable")
        try FileManager.default.moveItem(at: executable, to: moved)
        try check(!location.isCurrent, "Moving a running app requires a relaunch")
        try Data([2]).write(to: executable)
        try check(!location.isCurrent, "A replacement at the original path is a different app")
        try FileManager.default.removeItem(at: moved)
        try FileManager.default.removeItem(at: executable)

        let lake = folder.appendingPathComponent("Lake.zip")
        await choosePack(lake.lastPathComponent, external: lake)
        try check(pack?.lake == true && !eyeEnabled && !palmEnabled, "Camera QA loaded its synthetic scene")
        pack = CharacterPack(actions: [.entrance], key: lake.lastPathComponent, name: "Test",
                             scene: "lake", backdrop: "Lake", driver: "six-leg", hasTrack: true, eyeSummon: true)
        CameraAccess.status = .notDetermined
        setPalmDetection(true)
        queueShow()
        try check(requestingCamera == .palm && !attacking && !palmEnabled &&
                  CameraAccess.requests.count == 1 && EyeDetector.starts == 0,
                  "Palm switch requests permission without starting capture or an entrance")
        let obsolete = CameraAccess.requests.removeFirst()
        setPalmDetection(false)
        setPalmDetection(true)
        CameraAccess.status = .authorized
        obsolete()
        try check(requestingCamera == .palm && !palmEnabled, "Late response cannot approve the next request")
        CameraAccess.requests.removeFirst()()
        try check(palmEnabled && canPerform && EyeDetector.starts == 0, "Permission alone only arms parry")

        CameraAccess.status = .denied
        queueShow()
        try check(!attacking && !palmEnabled && eyeMessage == .settings && EyeDetector.starts == 0,
                  "Permission revoked before entrance disarms parry")
        CameraAccess.status = .restricted
        setEyeDetection(true)
        try check(!eyeEnabled && eyeMessage == .cameraRestricted && CameraAccess.requests.isEmpty,
                  "Restricted permission is distinct from denial")
        CameraAccess.status = .notDetermined
        setEyeDetection(true)
        displaySleep()
        CameraAccess.status = .authorized
        CameraAccess.requests.removeFirst()()
        displayWake()
        try check(!eyeEnabled && !eyeRunning && EyeDetector.starts == 0, "Permission after sleep cannot start capture")
        CameraAccess.status = .notDetermined
        setEyeDetection(true)
        CameraAccess.status = .denied
        CameraAccess.requests.removeFirst()()
        try check(!eyeEnabled && eyeMessage == .settings && canPerform, "Denied request returns to a usable menu")

        CameraAccess.status = .authorized
        setPalmDetection(true)
        queueShow()
        guard let first = EyeDetector.last, let oldID = first.palmSession else {
            try check(false, "Missing palm session")
            return
        }
        first.onState?(.init(message: .palmReady, running: true, failed: false))
        try await wait(0.3)
        cancel()
        try check(!eyeRunning && first.palmSession == nil && EyeDetector.stops == 1, "Cancel closes a palm-only camera")
        queueShow()
        let second = EyeDetector.last!
        second.onState?(.init(message: .palmReady, running: true, failed: false))
        first.onState?(.init(message: .cameraFailed, running: false, failed: true))
        testEvent(id:oldID,finished:false)
        testEvent(id:oldID,finished:true)
        try await wait(0.2)
        try check(eyeRunning && second.palmSession != nil && attacking, "Old shot and completion cannot stop a new scan")
        // The same condition that stops tick() from advancing must not block the deadline.
        stage.stoppedForTest = true
        try await wait(13.3)
        stage.stoppedForTest = false
        try check(attacking && second.palmSession == nil && !eyeRunning && EyeDetector.stops == 2 &&
                  eyeMessage == .palmTimeout, "Native deadline releases the camera without renderer callbacks")
        cancel()
        try check(EyeDetector.stops == 2, "Cancelling after the deadline does not stop twice")

        setEyeDetection(true)
        let shared = EyeDetector.last!
        shared.onState?(.init(message: .calibrating, running: true, failed: false))
        queueShow()
        guard let currentID = shared.palmSession else {
            try check(false, "Missing shared session")
            return
        }
        testEvent(id:currentID,finished:false)
        try await wait(0.2)
        try check(shared.palmSession == nil && eyeRunning && eyeEnabled && EyeDetector.stops == 2,
                  "Firing releases only the hand scan when eye detection is enabled")
        cancel()
        shared.onState?(.init(message: .cameraFailed, running: false, failed: true))
        shared.onClosed?()
        try check(!eyeEnabled && !palmEnabled && !eyeRunning && !attacking &&
                  EyeDetector.stops == EyeDetector.starts && eyeMessage == .cameraFailed,
                  "Camera interruption stops both features and ignores a late eye event")
    }
}
