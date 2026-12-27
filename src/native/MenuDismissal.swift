import AppKit

/// Observe only mouse-down events while the menu is visible. Never consume
/// the click intended for Finder, a different app, or the desktop wallpaper.
final class MenuDismissal: NSObject, NSPopoverDelegate {
    private var global: Any?
    private var local: Any?
    private weak var menu: NSPopover?
    private weak var anchor: NSWindow?
    var observing: Bool { global != nil && local != nil }

    func watch(_ menu: NSPopover, anchor: NSWindow) {
        stop()
        guard menu.isShown else { return }
        self.menu = menu
        self.anchor = anchor
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        global = NSEvent.addGlobalMonitorForEvents(matching: clicks) { [weak self] _ in
            #if APP_CHECK
            print("Received outside mouse down"); fflush(stdout)
            #endif
            self?.outsideClick()
        }
        local = NSEvent.addLocalMonitorForEvents(matching: clicks.union(.keyDown)) { [weak self] event in
            if event.type == .keyDown {
                if event.keyCode == 53 { self?.outsideClick(); return nil }
            } else { self?.localClick(in: event.window) }
            return event
        }
    }

    func localClick(in window: NSWindow?) {
        // Menu tracking uses its own windows. Keep submenus and child
        // windows open so a selection can finish before the popover closes.
        guard let window else { outsideClick(); return }
        guard window !== anchor, window.level < .popUpMenu else { return }
        var current: NSWindow? = window
        while let candidate = current {
            if candidate === menu?.contentViewController?.view.window { return }
            current = candidate.parent
        }
        outsideClick()
    }

    func outsideClick() {
        if let menu, menu.isShown { menu.performClose(nil) }
        stop()
    }

    func popoverDidClose(_ notification: Notification) { stop() }
    func stop() {
        if let global { NSEvent.removeMonitor(global) }
        if let local { NSEvent.removeMonitor(local) }
        global = nil
        local = nil
        menu = nil
        anchor = nil
    }
}
