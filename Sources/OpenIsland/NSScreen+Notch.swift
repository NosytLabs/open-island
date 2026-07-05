import AppKit

/// NSScreen extensions — mirrors DynamicNotchKit's `NSScreen+Extensions`.
extension NSScreen {
    /// The screen we anchor the island to: prefer the one with a hardware
    /// notch, otherwise the main screen (where the menu bar lives).
    static var islandScreen: NSScreen? {
        NSScreen.screens.first(where: { $0.hasNotch }) ?? .main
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

    /// Menu bar height for this screen.
    var menubarHeight: CGFloat {
        frame.maxY - visibleFrame.maxY
    }

    /// The notch frame, falling back to a menubar-sized rectangle on
    /// non-notched displays. This is what DynamicNotchKit uses to size
    /// the pill.
    var notchFrameWithMenubarAsBackup: NSRect {
        if let notchFrame {
            return notchFrame
        }
        let w: CGFloat = 300
        let h = menubarHeight
        return NSRect(
            x: frame.midX - w / 2,
            y: frame.maxY - h,
            width: w,
            height: h
        )
    }

    private var notchFrame: NSRect? {
        guard let notchSize else { return nil }
        return NSRect(
            x: frame.midX - notchSize.width / 2,
            y: frame.maxY - notchSize.height,
            width: notchSize.width,
            height: notchSize.height
        )
    }

    /// Half-screen canvas — DynamicNotchKit pattern.
    /// Width = screen/2, Height = screen/2, anchored at top center.
    func halfScreenCanvas() -> NSRect {
        let size = NSSize(
            width: frame.width / 2,
            height: frame.height / 2
        )
        let origin = NSPoint(
            x: frame.midX - size.width / 2,
            y: frame.maxY - size.height
        )
        return NSRect(origin: origin, size: size)
    }
}
