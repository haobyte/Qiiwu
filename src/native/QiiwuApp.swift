import AppKit
import Combine
import SwiftUI
import MetalKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, @preconcurrency ObservableObject {
    let objectWillChange = ObservableObjectPublisher()
    private let inactiveWallpaper = LakeWindow()
    var wallpaper: LakeWindow { stage?.wallpaper ?? inactiveWallpaper }
    var stage: DesktopPet!
    var stagedModel: MetalAsset?
    var sceneSpec: GroveSpec?
    var showHits:[Float]=[3.15,3.92,5.12]
    var showReach:Float=0.54
    var fullTexture:Bool { UserDefaults.standard.bool(forKey:"originalTexture") }
    let score = Score()
    let popover = NSPopover()
    let dismissal = MenuDismissal()
    var packIcons: [String:NSImage] = [:]
    var selectedKey: String? { pack?.key ?? selectedID }
    var actions: Set<PetAction> {
        if let pack { return pack.actions }
        guard let pet = activePet else { return [] }
        var result: Set<PetAction> = []
        if pet.animated { result.formUnion([.pause, .hide, .entrance]) }
        if hasBeam { result.formUnion([.aim, .entrance]) }
        return result
    }
    var hasShow: Bool { actions.contains(.entrance) || actions.contains(.peck) }
    var supportsEyes: Bool { pack?.eyeSummon == true }
    var supportsWallpaper: Bool { pack.map { $0.scene != "none" } ?? false }
    var showPreferences = false
    func showSettings(_ value: Bool) {
        showPreferences = value
        refreshControls()
    }
    var panel: PetPanel { stage.panel }
    var item: NSStatusItem!
    var frameRate:Int { stage?.rate ?? 0 }
    private(set) var language = InterfaceLanguage()
    private(set) var languageInUse = InterfaceLanguage().resolved()

    func text(_ key: Phrase) -> String { key.text(languageInUse) }

    func setLanguage(_ choice: InterfaceLanguage) {
        language = choice
        choice.save()
        updateLanguage()
    }

    @objc private func updateLanguage() {
        languageInUse = language.resolved()
        refreshControls()
    }

    var loadIssue: Phrase?
    var started = false
    var paused = false, manuallyHidden = false, muted = false
    var attacking = false, cinematic = false
    var pendingAttack: DispatchWorkItem?
    var importing = false
    let library = PetLibrary()
    var pets: [InstalledPet] = []
    var selectedID: String?
    var activePet: InstalledPet? { pets.first { $0.id == selectedID } }
    var musicName: String?
    var hasBeam = false
    var effectFolder: URL { library.folder.appendingPathComponent("Effects/beam", isDirectory: true) }
    var importMessages: [Phrase] = []
    var importNote: String? {
        importMessages.isEmpty ? nil : importMessages.map(text).joined(separator: " ")
    }
    var performing: Bool { attacking || pendingAttack != nil }
    var busy: Bool { performing || importing }
    var pack: CharacterPack?
    var packFiles: [URL] = []
    var hasModel: Bool { selectedID != nil || pack != nil }
    var canPerform: Bool { started && hasModel && !busy && !manuallyHidden && cameraRequest == nil }
    private let launchExecutable = LaunchExecutable()
    private var cameraRequest: (id: UUID, feature: CameraFeature)?
    var requestingCamera: CameraFeature? { cameraRequest?.feature }
    private var palmDeadline: DispatchWorkItem?
    private var eyeDetector: EyeDetector?
    var eyeEnabled = false, eyeRunning = false
    var eyeMessage: Phrase?
    var palmEnabled = false
    private var showID = 0
    private var scanningPalm = false
    private var lastPalm: (center: CGPoint, time: Double)?
    private var lastGesture: (name: String, time: Double)?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        #if APP_CHECK
        if CommandLine.arguments.contains("--initial-language-test") {
            InterfaceLanguage.system.save()
            language = .system
            languageInUse = language.resolved()
        }
        #endif
        muted = UserDefaults.standard.bool(forKey: "muted")
        do {
            guard let device=MTLCreateSystemDefaultDevice() else { throw PoseError.invalidRig }
            stage=try DesktopPet(device:device)
            panel.title="Qiiwu"
            stage.input={ [weak self] in self?.showInput() ?? ShowInput() }
            stage.onFrame={ [weak self] frame in
                guard let self, self.attacking else { return }
                if frame.releasePalm { self.stopPalmScan() }
                self.score.update(frame:frame,muted:self.muted)
            }
            stage.onFinish={ [weak self] in self?.finishAttack() }
            stage.onFailure={ [weak self] in self?.fallBackFromWallpaper() }
        } catch {
            #if APP_CHECK
            print(error);exit(1)
            #else
            let alert=NSAlert()
            alert.messageText=text(.startFailed)
            alert.informativeText=text(Phrase("需要支持 Metal 的 Mac。","A Metal-capable Mac is required."))
            alert.runModal()
            NSApp.terminate(nil)
            return
            #endif
        }
        #if APP_CHECK
        panel.alphaValue = 0
        if CommandLine.arguments.contains("--initial-language-test") {
            UserDefaults.standard.removeObject(forKey:"selectedPack")
            UserDefaults.standard.removeObject(forKey:"originalTexture")
            for key in UserDefaults.standard.dictionaryRepresentation().keys
                where key.hasPrefix("wallpaper.") || key.hasPrefix("notchOnly.") {
                UserDefaults.standard.removeObject(forKey:key)
            }
        }
        #endif

        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(self, selector: #selector(wallpaperSleep), name: NSWorkspace.willSleepNotification, object: nil)
        workspace.addObserver(self, selector: #selector(wallpaperWake), name: NSWorkspace.didWakeNotification, object: nil)
        workspace.addObserver(self, selector: #selector(displaySleep), name: NSWorkspace.screensDidSleepNotification, object: nil)
        workspace.addObserver(self, selector: #selector(displayWake), name: NSWorkspace.screensDidWakeNotification, object: nil)
        workspace.addObserver(self, selector: #selector(endDetection), name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let icon = Bundle.main.url(forResource: "Qiiwu", withExtension: "icns")
            .flatMap { NSImage(contentsOf: $0) } ?? NSApp.applicationIconImage!
        NSApp.applicationIconImage = icon
        let menuIcon = icon.copy() as! NSImage
        let size = min(22, NSStatusBar.system.thickness - 1)
        menuIcon.size = NSSize(width: size, height: size)
        menuIcon.isTemplate = false
        item.button?.image = menuIcon
        item.button?.target = self
        item.button?.action = #selector(toggleControls)
        NotificationCenter.default.addObserver(self, selector: #selector(updateLanguage),
            name:NSLocale.currentLocaleDidChangeNotification, object:nil)
        popover.behavior = .transient
        popover.animates = false
        popover.delegate = dismissal
        importing=true
        started=true
        refreshControls()
        Task { @MainActor in
            previewBuiltins()
            await restoreLibrary()
            if !hasModel && !popover.isShown { toggleControls() }
            #if APP_CHECK
            await checkApp()
            #endif
        }
    }

    @objc func toggleControls() {
        if popover.isShown { popover.performClose(nil) }
        else { showControls() }
    }

    private func showControls(retries: Int = 40) {
        guard !popover.isShown, let button = item.button else { return }
        // On a cold start the status item can still have a zero-height window
        // at the desktop origin. Wait for AppKit to assign its menu bar frame.
        guard let anchor = button.window, !anchor.frame.isEmpty, let screen = anchor.screen else {
            if retries > 0 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
                    self?.showControls(retries: retries - 1)
                }
            }
            return
        }

        scanPacks()
        showPreferences = false
        if language == .system { updateLanguage() }
        // AppKit positions the popover before SwiftUI's first layout. Measure
        // first so content can't grow upward from the default 320 pt frame.
        let limit = max(1, screen.visibleFrame.height - 40) // Space for the popover border and arrow.
        let host = NSHostingController(rootView: Controls(app: self, maximumHeight: limit))
        popover.contentViewController = host
        let size = host.sizeThatFits(in: NSSize(width: Controls.width, height: limit))
        popover.contentSize = NSSize(width: Controls.width, height: min(limit, ceil(size.height)))
        // An accessory app can show a non-key popover while Finder remains
        // active. In that state an outside click might not change focus.
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
        dismissal.watch(popover, anchor: anchor)
    }

    func refreshControls() {
        let label = loadIssue.map(text) ?? (eyeEnabled ? text(.eyeOn) : "Qiiwu")
        item.button?.toolTip = label
        item.button?.setAccessibilityLabel(label)
        objectWillChange.send()
        guard popover.isShown else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.popover.isShown,
                  let host = self.popover.contentViewController as? NSHostingController<Controls>,
                  let limit = host.rootView.maximumHeight else { return }
            let fit = host.sizeThatFits(in: NSSize(width: Controls.width, height: limit))
            let size = NSSize(width: Controls.width, height: min(limit, ceil(fit.height)))
            if self.popover.contentSize != size { self.popover.contentSize = size }
        }
    }

    func applicationDidResignActive(_ notification: Notification) {
        if popover.isShown { dismissal.outsideClick() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !popover.isShown { toggleControls() }
        return true
    }

    func setWallpaper(_ enabled: Bool) {
        guard supportsWallpaper, enabled != wallpaper.isRunning, !busy else { return }
        loadIssue = nil
        switchWindow(enabled)
    }

    private func fallBackFromWallpaper() {
        guard wallpaper.isRunning else { return }
        if performing { cancel() }
        loadIssue = .lakeFallback
        switchWindow(false)
    }

    // Only the selected pack may own a desktop. Ordinary GLBs never acquire
    // the previous character’s wallpaper or its camera session.
    func restorePetSettings() {
        manuallyHidden=false
        paused=false
        if supportsWallpaper, let key=pack?.key,wallpaperPreference(key) { switchWindow(true) }
        else { updatePetVisibility() }
    }

    func wallpaperPreference(_ key: String) -> Bool {
        UserDefaults.standard.bool(forKey:"wallpaper." + key)
    }

    private func switchWindow(_ enabled: Bool) {
        endDetection()
        guard let pack else { return }
        do {
            if enabled {
                if let sceneSpec { try stage.setGrove(sceneSpec) }
                else { try stage.setLake(true) }
            } else { stage.disableWallpaper() }
            UserDefaults.standard.set(enabled, forKey:"wallpaper." + pack.key)
        } catch {
            stage.disableWallpaper()
            loadIssue = .lakeFallback
        }
        updatePetVisibility()
    }

    func toggleTexture() {
        Task { await switchTextureQuality() }
    }

    // A texture change keeps the active patrol, wallpaper, audio and settings.
    // Commit the preference only after Metal has a renderable replacement.
    func switchTextureQuality() async {
        guard started, !busy, let pack else { return }
        let key=pack.key, url=packURL(for:key), next = !fullTexture
        importing=true
        refreshControls()
        defer { importing=false; refreshControls() }
        do {
            let model=try await Task.detached {
                try autoreleasepool {
                    guard let url else { throw ImportIssue.format }
                    return try MetalAsset.load(MetalArchive(url),bundled:BundledPet(rawValue:key))
                }
            }.value
            guard self.pack?.key==key, model.driver==pack.driver else { throw ImportIssue.format }
            try stage.load(model,restricted:stage.notchOnly,fullTexture:next,preservePose:true)
            UserDefaults.standard.set(next,forKey:"originalTexture")
            importMessages=[]
        } catch {
            importMessages=[.packFailed]
        }
    }

    // Ask on explicit opt-in, before the show clock starts. A palm-only
    // permission grant arms the feature without constructing a capture session.
    func setEyeDetection(_ enabled: Bool) { setDetection(.eye, enabled) }
    func setPalmDetection(_ enabled: Bool) { setDetection(.palm, enabled) }

    private func setDetection(_ feature: CameraFeature, _ enabled: Bool) {
        if !enabled && requestingCamera == feature { return endDetection() }
        guard enabled != (feature == .eye ? eyeEnabled : palmEnabled) else { return }
        if enabled {
            guard supportsEyes && canPerform && !wallpaper.suspended else { return }
            guard launchExecutable.isCurrent else { return resetDetection(message: .cameraRelaunch) }
            if CameraAccess.status == .notDetermined {
                let id = UUID()
                cameraRequest = (id, feature)
                eyeMessage = .allowCamera
                refreshControls()
                CameraAccess.request { [weak self] in
                    guard let self, self.cameraRequest?.id == id else { return }
                    self.cameraRequest = nil
                    self.eyeMessage = nil
                    guard self.supportsEyes && self.canPerform && !self.wallpaper.suspended else {
                        self.refreshControls()
                        return
                    }
                    self.enableAuthorized(feature)
                }
            } else {
                enableAuthorized(feature)
            }
        } else if feature == .eye {
            eyeEnabled = false
            syncCamera()
            updatePetVisibility()
        } else {
            palmEnabled = false
            if scanningPalm { stopPalmScan() }
            else {
                if !eyeEnabled { eyeMessage = nil }
                refreshControls()
            }
        }
    }

    private func cameraAvailable() -> Bool {
        guard launchExecutable.isCurrent else {
            resetDetection(message: .cameraRelaunch)
            return false
        }
        if let problem = CameraAccess.status.problem {
            resetDetection(message: problem)
            return false
        }
        return true
    }

    private func enableAuthorized(_ feature: CameraFeature) {
        guard cameraAvailable() else { return }
        if feature == .eye {
            eyeEnabled = true
            syncCamera()
            updatePetVisibility()
        } else {
            palmEnabled = true
            if !eyeEnabled { eyeMessage = nil }
            refreshControls()
        }
    }

    // Firing is normally reported at 10.48 s. Neither a stalled render
    // callback nor a frozen audio clock may keep the palm session alive.
    private func schedulePalmDeadline() {
        palmDeadline?.cancel()
        let id = showID
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.scanningPalm, self.showID == id else { return }
            self.stopPalmScan(timedOut: true)
        }
        palmDeadline = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 13, execute: work)
    }

    private func clearPalmSession() {
        palmDeadline?.cancel()
        palmDeadline = nil
        scanningPalm = false
        lastPalm = nil
        lastGesture = nil
    }

    private func stopPalmScan(timedOut: Bool = false) {
        clearPalmSession()
        syncCamera()
        if timedOut && !eyeEnabled { eyeMessage = .palmTimeout }
        refreshControls()
    }

    private func syncCamera() {
        guard eyeEnabled || scanningPalm else {
            eyeDetector?.stop()
            eyeDetector = nil
            eyeRunning = false
            eyeMessage = nil
            return
        }
        let token = scanningPalm ? showID : nil
        if let detector = eyeDetector {
            detector.setSuppressed(attacking, palm: token)
            return
        }
        let detector = EyeDetector()
        eyeDetector = detector
        detector.onState = { [weak self, weak detector] state in
            guard let self, let detector, detector === self.eyeDetector else { return }
            if state.failed {
                self.resetDetection(message: self.launchExecutable.isCurrent ? state.message : .cameraRelaunch)
                return
            }
            self.eyeMessage = state.message
            self.eyeRunning = state.running
            self.updatePetVisibility()
        }
        detector.onClosed = { [weak self, weak detector] in
            guard let self, let detector, detector === self.eyeDetector else { return }
            self.eyesClosed()
        }
        detector.onGesture = { [weak self, weak detector] id, gesture, time in
            guard let self, let detector, detector === self.eyeDetector,
                  self.scanningPalm, self.showID == id else { return }
            self.lastGesture = (gesture,time)
        }
        detector.onPalm = { [weak self, weak detector] id, center, time in
            guard let self, let detector, detector === self.eyeDetector,
                  self.scanningPalm, self.showID == id else { return }
            self.lastPalm = (center, time)
        }
        eyeMessage = .startingCamera
        detector.setSuppressed(attacking, palm: token)
        detector.start()
    }

    @objc func endDetection() { resetDetection(message: nil) }

    private func resetDetection(message: Phrase?) {
        let wasWatchingEyes = eyeEnabled
        cameraRequest = nil
        palmEnabled = false
        eyeEnabled = false
        clearPalmSession()
        syncCamera()
        eyeMessage = message
        if wasWatchingEyes { updatePetVisibility() }
        else { refreshControls() }
    }
    func recalibrateEyes() { if eyeRunning { eyeDetector?.recalibrate() } }

    func eyesClosed() {
        guard supportsEyes, eyeEnabled, canPerform, !wallpaper.suspended else { return }
        beginShow(fromNotch: notchMode)
    }

    @objc func wallpaperSleep() { wallpaper.systemSleeping = true; if performing { cancel() }; endDetection() }
    @objc func wallpaperWake() { wallpaper.systemSleeping = false; refreshOnWake() }
    @objc func displaySleep() { wallpaper.displaySleeping = true; if performing { cancel() }; endDetection() }
    @objc func displayWake() { wallpaper.displaySleeping = false; refreshOnWake() }
    private func refreshOnWake() {
        if started && !wallpaper.suspended { stage.refreshAfterWake() }
        refreshControls()
    }

    func queueAttack() {
        guard actions.contains(.aim), canPerform else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.pendingAttack = nil
            self.beginAttack()
        }
        pendingAttack = work
        popover.performClose(nil)
        refreshControls()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
    }

    func queueShow() {
        guard hasShow, canPerform else { return }
        beginShow(fromNotch: notchMode)
    }

    func beginShow(fromNotch: Bool = false) {
        guard hasShow, canPerform else { return }
        if eyeEnabled || palmEnabled {
            guard !wallpaper.suspended, cameraAvailable() else { return }
        }
        popover.performClose(nil)
        perform(pack?.bird==true ? .bird : supportsPatrolRange ? .entrance : .model)
    }

    func beginAttack() {
        guard actions.contains(.aim), canPerform else { return }
        perform(.aim)
    }

    private func showInput() -> ShowInput {
        guard let screen=stage.selectedDisplay else { return ShowInput() }
        let frame=screen.frame
        #if APP_CHECK
        let mouse=CGPoint(x:frame.width*0.68,y:frame.height*0.58)
        #else
        let point=NSEvent.mouseLocation
        let mouse=CGPoint(x:point.x-frame.minX,y:frame.maxY-point.y)
        #endif
        var sample=ShowInput(cursor:mouse)
        let now=ProcessInfo.processInfo.systemUptime
        if scanningPalm,let palm=lastPalm,(0...0.22).contains(now-palm.time) {
            sample.hand=CGPoint(x:palm.center.x*frame.width,y:palm.center.y*frame.height)
            if let gesture=lastGesture, gesture.time==palm.time { sample.direction=gesture.name }
        }
        return sample
    }

    private func perform(_ kind:BattleKind) {
        showID+=1
        attacking=true
        cinematic=kind != .aim
        scanningPalm=cinematic && supportsEyes && palmEnabled
        if scanningPalm { schedulePalmDeadline() }
        if scanningPalm || eyeEnabled { syncCamera() }
        guard stage.startShow(kind,palm:scanningPalm,beam:hasBeam,hits:showHits,reach:showReach) else {
            finishAttack()
            return
        }
        do {
            try score.begin(kind:kind,muted:muted,effects:hasBeam && pack == nil ? effectFolder : nil)
        } catch { importMessages=[.playbackFailed] }
        updatePetVisibility()
    }

    func finishAttack() {
        guard attacking else { return }
        score.stop()
        attacking=false
        cinematic=false
        if scanningPalm || eyeEnabled { stopPalmScan() }
        updatePetVisibility()
    }

    func cancel() {
        pendingAttack?.cancel()
        pendingAttack=nil
        if attacking { stage.cancelShow(); finishAttack() }
        else { refreshControls() }
    }

    func toggleMute() {
        muted.toggle()
        UserDefaults.standard.set(muted,forKey:"muted")
        score.setMuted(muted)
        refreshControls()
    }

    func togglePause() {
        guard actions.contains(.pause),canPerform else { return }
        stage.togglePause()
        paused=stage.paused
        refreshControls()
    }

    #if APP_CHECK
    func testEvent(id:Int,finished:Bool) {
        guard id==showID,attacking else { return }
        if finished { cancel() } else { stopPalmScan() }
    }
    #endif

    func quitApp() { NSApp.terminate(nil) }
    func applicationWillTerminate(_ notification: Notification) {
        cameraRequest = nil
        clearPalmSession()
        dismissal.stop()
        started = false
        stage?.stop()
        score.stop()
        pendingAttack?.cancel()
        eyeDetector?.stop()
        eyeDetector = nil
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }
}

@main struct QiiwuLauncher {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }
}
