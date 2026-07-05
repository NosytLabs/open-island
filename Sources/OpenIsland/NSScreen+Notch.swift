import AppKit

/// NSScreen extensions for notch detection + screen-anchoring.
///
/// Mirrors DynamicNotchKit's `NSScreen+Extensions` and `screenWithMouse`.
extension NSScreen {
    /// The screen we anchor the island to: prefer the one with a hardware
    /// notch, otherwise the main screen (where the menu bar lives).
    static var islandScreen: NSScreen? {
        NSScreen.screens.first(where: { $0.hasNotch }) ?? .main
    }

    /// The screen the mouse is currently on. Lets us re-anchor the island
    /// when the user moves the cursor to an external display (DynamicNotchKit).
    static var screenWithMouse: NSScreen? {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) }
            ?? .main
    }

    /// Whether this screen has a hardware notch.
    var hasNotch: Bool {
        auxiliaryTopLeftArea?.width != nil && auxiliaryTopRightArea?.width != nil
    }

    /// The exact notch size in points. `nil` on non-notched displays.
    var notchSize: NSSize? {
        guard
            let leftPad = auxiliaryTopLeftArea?.width,
            let rightPad = auxiliaryTopRightArea?.width
        else { return nil }
        return NSSize(
            width: frame.width - leftPad - rightPad,
            height: safeAreaInsets.top
        )
    }

    /// The exact notch rectangle in screen coordinates. `nil` if no notch.
    var notchFrame: NSRect? {
        guard let size = notchSize else { return nil }
        return NSRect(
            x: frame.midX - size.width / 2,
            y: frame.maxY - size.height,
            width: size.width,
            height: size.height
        )
    }

    /// Notch frame with a fallback for notchless displays
    /// (iMac / Mac Mini / external displays).
    var notchFrameWithMenubarAsBackup: NSRect {
        if let frame = notchFrame { return frame }
        let w: CGFloat = 300
        let h = menubarHeight
        return NSRect(
            x: frame.midX - w / 2,
            y: frame.maxY - h,
            width: w,
            height: h
        )
    }

    /// Menu bar height for this screen.
    var menubarHeight: CGFloat {
        frame.maxY - visibleFrame.maxY
    }

    /// Top safe-area inset — equal to notch height on notched screens,
    /// menu bar height on notchless ones.
    var topInset: CGFloat {
        hasNotch ? safeAreaInsets.top : menubarHeight
    }

    /// Half-screen canvas for the floating island panel — DynamicNotchKit
    /// pattern. Centered horizontally, anchored at the screen's max Y so the
    /// top edge of the panel sits flush with the menu bar boundary.
    func halfScreenCanvas() -> NSRect {
        let w = frame.width / 2
        let h = frame.height / 2
        return NSRect(
            x: frame.midX - w / 2,
            y: frame.maxY - h,
            width: w,
            height: h
        )
    }
}
