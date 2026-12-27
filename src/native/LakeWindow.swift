import AppKit

// The same panel and Metal surface move between the desktop and pet modes.
final class LakeWindow {
    private(set) var isRunning = false
    var systemSleeping = false
    var displaySleeping = false
    var suspended: Bool {systemSleeping || displaySleeping}
    private var mouseMonitor: Any?
    private var localMonitor: Any?
    var monitorsInstalled: Bool { mouseMonitor != nil || localMonitor != nil }
    private var savedAnimation: NSWindow.AnimationBehavior = .default
    static let level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 2)

    func enter(_ panel: PetPanel, screen: NSScreen, onWaterClick: @escaping (NSPoint) -> Void) {
        guard !isRunning else { return }
        isRunning = true
        savedAnimation = panel.animationBehavior
        panel.animationBehavior = .none
        panel.allowsTopEdge = true
        panel.ignoresMouseEvents = true
        panel.isOpaque = true
        panel.backgroundColor = NSColor(calibratedRed:0.28,green:0.41,blue:0.43,alpha:1)
        panel.level = Self.level
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.setFrame(screen.frame, display: true)

        let handle: (NSEvent) -> Void = { [weak self, weak panel] event in
            guard let self, self.isRunning, !self.suspended, let panel,
                  let primary = NSScreen.screens.first, let quartzPoint = event.cgEvent?.location else { return }
            let point = CGPoint(x: quartzPoint.x, y: primary.frame.maxY - quartzPoint.y)
            let frame = panel.frame
            guard frame.contains(point) else { return }
            guard Self.isExposedDesktop(quartzPoint, above: CGWindowID(panel.windowNumber)) else { return }
            onWaterClick(NSPoint(x: (point.x-frame.minX)/frame.width, y: (frame.maxY-point.y)/frame.height))
        }
        mouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown, handler: handle)
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { event in handle(event); return event }
    }

    static func isExposedDesktop(_ point: CGPoint, above wallpaper: CGWindowID) -> Bool {
        guard let windows = CGWindowListCopyWindowInfo([.optionOnScreenAboveWindow], wallpaper) as? [[String:Any]] else { return false }
        return !windows.contains { window in
            guard let level = window[kCGWindowLayer as String] as? Int, level >= 0,
                  (window[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let bounds = window[kCGWindowBounds as String] as? [String:CGFloat],
                  let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary) else { return false }
            return rect.contains(point)
        }
    }

    func leave(_ panel: PetPanel) {
        guard isRunning else { return }
        isRunning = false
        panel.animationBehavior = savedAnimation
        panel.isOpaque = false
        panel.backgroundColor = .clear
        if let monitor = mouseMonitor { NSEvent.removeMonitor(monitor) }
        if let monitor = localMonitor { NSEvent.removeMonitor(monitor) }
        mouseMonitor = nil
        localMonitor = nil
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    }
}
