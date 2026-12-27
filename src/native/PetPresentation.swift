import AppKit

extension AppDelegate {
    var supportsPatrolRange: Bool { pack?.driver == "six-leg" }
    func notchPreference(_ key: String) -> Bool {
        UserDefaults.standard.bool(forKey: "notchOnly." + key)
    }
    var notchOnly: Bool {
        guard supportsPatrolRange, let pack else { return false }
        return notchPreference(pack.key)
    }
    func setNotchOnly(_ enabled: Bool) {
        guard started, !busy, supportsPatrolRange, let pack, enabled != notchOnly else { return }
        endDetection()
        UserDefaults.standard.set(enabled, forKey: "notchOnly." + pack.key)
        stage.setRange(enabled)
        refreshControls()
    }

    var edgeMode: Bool { supportsPatrolRange && !wallpaper.isRunning }
    var notchCutout: CGRect? { stage?.cutout }
    var notchMode: Bool { !wallpaper.isRunning && !edgeMode && notchCutout != nil }
    var offersFlip: Bool { actions.contains(.flip) && (edgeMode || notchMode) && !eyeEnabled }

    func updatePetVisibility() {
        if let stage {
            let hidden = manuallyHidden || (eyeEnabled && !attacking)
            if hidden != stage.hidden { stage.toggleHidden() }
        }
        refreshControls()
    }

    func setPetHidden(_ hidden: Bool) {
        guard hasModel, actions.contains(.hide) else { return }
        if hidden || eyeEnabled { endDetection() }
        manuallyHidden = hidden
        if hidden { cancel() }
        updatePetVisibility()
    }

    func togglePetVisibility() { setPetHidden(!manuallyHidden && !eyeEnabled) }

    func flipNotch() {
        guard offersFlip, canPerform else { return }
        stage.flip()
    }
}
