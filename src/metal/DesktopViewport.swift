import CoreGraphics

// AppKit coordinates in points. Keep the entire previous tight viewport
// visible, including where the display clips it at the edges of the screen.
enum DesktopViewport {
    static func diameter(for size: CGFloat) -> CGFloat { ceil(size * 0.81 + 6) * 2 }

    static func frame(center: CGPoint, size: CGFloat, notch: Bool,
                      screen: CGRect, current: CGRect) -> CGRect {
        let diameter = diameter(for:size)
        // About ten frames at normal walking speed. Along the menu bar
        // only flips need vertical headroom, especially on external screens.
        let width = min(screen.width, diameter + 48)
        let height = min(screen.height, diameter + (notch ? 16 : 48))
        let reuse = current.size == CGSize(width:width, height:height)
        func axis(_ position: CGFloat, _ old: CGFloat, _ start: CGFloat,
                  _ end: CGFloat, _ length: CGFloat) -> CGFloat {
            let tight = min(diameter, length)
            let extra = length - tight
            let leading = max(start, min(end - tight, (position - tight / 2).rounded()))
            let low = max(start, leading - extra)
            let high = min(end - length, leading)
            if reuse && old >= low && old <= high { return old }
            // Leave most of the spare room ahead, keeping a small margin
            // behind to avoid bouncing back and forth on a change of heading.
            let margin = min(4, floor(extra / 2))
            if !reuse { return min(high, max(low, leading - floor(extra / 2))) }
            return old < low ? max(low, high - margin) : min(high, low + margin)
        }
        return CGRect(x:axis(center.x,current.minX,screen.minX,screen.maxX,width),
                      y:axis(center.y,current.minY,screen.minY,screen.maxY,height),
                      width:width,height:height)
    }
}
