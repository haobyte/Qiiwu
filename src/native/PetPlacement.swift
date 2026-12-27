import Foundation
import CoreGraphics

enum PetPlacement {
    static let notchSize = CGSize(width: 60, height: 44)

    static func hardwareNotch(screen: CGRect, safeTop: CGFloat,
                              notchCenter: CGFloat, notchWidth: CGFloat) -> CGRect? {
        guard safeTop > 0, notchWidth > 0 else { return nil }
        return CGRect(x: notchCenter-notchWidth/2, y: screen.maxY-safeTop,
                      width: notchWidth, height: safeTop)
    }

    static func notchLane(screen: CGRect, visible: CGRect, safeTop: CGFloat,
                          notchCenter: CGFloat? = nil, notchWidth: CGFloat = 0) -> CGRect {
        guard safeTop > 0, notchWidth > 0 else {
            // Keep the pet just under the menu bar on displays without a cutout.
            let width = min(visible.width, 4 * notchSize.width)
            return CGRect(x: visible.midX - width/2, y: visible.maxY - notchSize.height,
                          width: width, height: notchSize.height)
        }
        let width = min(screen.width, notchWidth + 2 * (notchSize.width + 4))
        let center = notchCenter ?? screen.midX
        let x = min(max(center-width/2,screen.minX),screen.maxX-width)
        return CGRect(x:x, y:screen.maxY-safeTop, width:width, height:safeTop)
    }
}
