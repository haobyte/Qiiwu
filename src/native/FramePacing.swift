import Foundation

// One clock drives the host and the renderer. A visible wallpaper has an
// independent water/foliage animation, even if the pet itself is paused.
enum FramePacing {
    static func rate(visible: Bool, suspended: Bool, covered: Bool, wallpaper: Bool,
                     performing: Bool, trick: Bool, paused: Bool, small: Bool) -> Int {
        guard visible, !suspended else { return 0 }
        if performing { return 30 }
        if covered { return 0 }
        if trick { return 30 }
        if wallpaper { return paused ? 18 : 24 }
        if paused { return 0 }
        return small ? 18 : 24
    }
}
