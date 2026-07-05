import AppKit
import SwiftUI
import IslandCore

/// Design tokens for the Dynamic Island pill + detail card.
///
/// Inspired by DynamicNotchKit's `NotchAnimations.balanced`. The half-screen
/// canvas pattern means the panel rectangle stays constant — SwiftUI renders
/// the actual pill silhouette via a `NotchShape` mask, and the only animated
/// dimensions are corner radii, frame sizes, and the content inside the
/// shape mask.
enum Theme {

    // MARK: - Geometry

    /// Maximum expanded card height. Content can be shorter; we cap it
    /// here so the card never exceeds the half-screen canvas.
    static let expandedMaxHeight: CGFloat = 260

    /// Maximum expanded card width — fits comfortably on every MBP / Studio
    /// Display and still leaves room for the menu bar.
    static let expandedCardWidth: CGFloat = 340

    /// Inner padding inside the expanded card.
    static let expandedSafeAreaInset: CGFloat = 14

    // MARK: - Corner Radii (animated via NotchShape's AnimatablePair)

    /// Top corner radius when the pill is nestled under the camera bezel.
    /// Mirrors DynamicNotchKit: 6pt.
    static let compactTopRadius: CGFloat = 6

    /// Bottom corner radius when slim — pill silhouette.
    static let compactBottomRadius: CGFloat = 14

    /// Top corner radius when expanded — card morphs away from the bezel.
    static let expandedTopRadius: CGFloat = 15

    /// Bottom corner radius when expanded — card silhouette.
    static let expandedBottomRadius: CGFloat = 20

    // MARK: - Animations

    /// State spring — used for visibility / hover changes.
    static let stateSpring = Animation.spring(duration: 0.4, bounce: 0.10)

    // MARK: - Visibility Timings

    /// How long the panel stays revealed after a scroll event ends.
    static let scrollRevealDuration: TimeInterval = 1.6

    /// How long the panel stays revealed after a force-expand from the
    /// plugin (e.g. a permission ask).
    static let forceRevealDuration: TimeInterval = 4.0

    /// Grace period for hover-collapse (avoid flicker when the mouse
    /// briefly leaves the pill on its way to a button).
    static let hoverCollapseDelay: TimeInterval = 0.35

    // MARK: - Hover Behavior

    static let hoverKeepVisible: Bool = true
    static let hoverHapticFeedback: Bool = true

    // MARK: - Tool labels / symbols / colors

    // Permission button tints — forced semantic colors, regardless of the
    // pill's state tint. Apple-style: red for deny, green for allow,
    // purple for "always".
    static let permissionDenyTint:   NSColor = .systemRed
    static let permissionAllowTint:  NSColor = .systemGreen
    static let permissionAlwaysTint: NSColor = .systemIndigo

    /// Tool name → SF Symbol for the pill icon.
    static func toolSymbol(_ tool: String) -> String {
        let key = tool.lowercased()
        switch key {
        case "edit", "edit_file", "edit-notebook", "patch":  return "pencil"
        case "write":                  return "square.and.pencil"
        case "read":                   return "doc.text"
        case "glob":                   return "magnifyingglass"
        case "grep":                   return "text.magnifyingglass"
        case "bash", "shell", "exec":  return "terminal"
        case "fetch", "webfetch":      return "globe"
        case "task":                   return "person.crop.circle.badge.checkmark"
        case "permission":             return "hand.raised.fill"
        default:                       return "hammer"
        }
    }

    /// Tool name → accent color.
    /// Returns white by default so the dot is always visible on the black
    /// pill, regardless of system appearance.
    static func toolColor(_ tool: String, state: IslandState) -> NSColor {
        if state == .waiting { return NSColor.systemOrange }
        if state == .error   { return NSColor.systemRed }
        if state == .done    { return NSColor.systemGreen }
        if tool.lowercased() == "permission" { return NSColor.systemOrange }
        return NSColor.white
    }
}
