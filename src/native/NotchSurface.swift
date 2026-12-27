import AppKit

final class PetPanel: NSPanel {
    var allowsTopEdge = false
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        allowsTopEdge ? frameRect : super.constrainFrameRect(frameRect, to: screen)
    }
}
