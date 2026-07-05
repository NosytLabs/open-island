import AppKit

/// Floating, focus-less, always-on-top notch panel.
///
/// Mirrors DynamicNotchKit's `DynamicNotchPanel` exactly:
///   - `level = .screenSaver` — sits ABOVE the menu bar so the pill
///     actually shows in the notch area.
///   - `backgroundColor = .clear` — SwiftUI draws the actual content.
///   - `.nonactivatingPanel` — clicking the panel doesn't steal focus.
///   - `.canJoinAllSpaces` + `.stationary` — visible on all Spaces.
///   - `hasShadow = false` — SwiftUI renders its own shadow.
///
/// The panel is sized to a **half-screen canvas** (DynamicNotchKit pattern).
/// The visible pill/card is the SwiftUI content masked to a `NotchShape`.
/// Clicks outside the pill pass through to whatever is behind.
final class NotchPanel: NSPanel {
    override init(
        contentRect: NSRect,
        styleMask style: NSWindow.StyleMask,
        backing backingStoreType: NSWindow.BackingStoreType,
        defer flag: Bool
    ) {
        super.init(
            contentRect: contentRect,
            styleMask: style,
            backing: backingStoreType,
            defer: flag
        )
        hasShadow = false
        backgroundColor = .clear
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .stationary]
    }

    /// Allow the panel to become key window (needed for button interactions).
    override var canBecomeKey: Bool { true }
    /// Don't become main window — keeps the user's focused app focused.
    override var canBecomeMain: Bool { false }
}
