import Foundation
import CoreGraphics

var checks: [String: Bool] = [:]
let display = CGRect(x: 0, y: 0, width: 1512, height: 982)
let visible = CGRect(x: 0, y: 40, width: 1512, height: 904)
let lane = PetPlacement.notchLane(screen: display, visible: visible, safeTop: 38, notchCenter: 756, notchWidth: 180)
checks["transparent_window_matches_cutout_height"] = lane.maxY == display.maxY && lane.height == 38
checks["centered_under_notch"] = lane.midX == 756
let cutout = PetPlacement.hardwareNotch(screen: display, safeTop: 38, notchCenter: 756, notchWidth: 180)!
checks["hardware_notch_is_not_enlarged"] = cutout.width == 180 && cutout.height == 38 && lane.contains(cutout)
checks["no_fake_notch_on_external_display"] = PetPlacement.hardwareNotch(screen: display, safeTop: 0, notchCenter: 756, notchWidth: 0) == nil
let external = CGRect(x: -1920, y: -120, width: 1920, height: 1080)
let fallback = PetPlacement.notchLane(screen: external, visible: external.insetBy(dx: 0, dy: 25), safeTop: 0)
checks["no_notch_negative_coordinates"] = external.contains(fallback) && fallback.midX == external.midX
checks["fallback_stays_below_menu_bar"] = fallback.maxY == external.maxY - 25
checks["fallback_has_room_to_move"] = fallback.width >= 2 * PetPlacement.notchSize.width && fallback.height == PetPlacement.notchSize.height
checks["cutout_keeps_both_sides_clear"] = cutout.minX - lane.minX >= PetPlacement.notchSize.width && lane.maxX - cutout.maxX >= PetPlacement.notchSize.width
print(String(data: try JSONSerialization.data(withJSONObject: checks, options: [.sortedKeys]), encoding: .utf8)!)
precondition(checks.values.allSatisfy { $0 })
