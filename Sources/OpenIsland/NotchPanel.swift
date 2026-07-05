import AppKit
import SwiftUI

/// Floating, focus-less, always-on-top notch panel.
///
/// Mirrors DynamicNotchKit's `DynamicNotchPanel` exactly:
///   - `level = .screenSaver` — sits ABOVE the menu bar so the pill
///     actually shows in the notch area (not buried under the menu bar).
///   - `backgroundColor = .clear` — SwiftUI draws the actual content.
///   - `.nonactivatingPanel` — clicking the panel doesn't steal focus from
///     the terminal (critical for the opencode workflow).
///   - `.canJoinAllSpaces` + `.stationary` — visible on all Spaces,
///     doesn't move with Mission Control / Expose.
///   - `.fullScreenAuxiliary` — visible even when apps are fullscreen.
///   - `.ignoresCycle` — invisible to Cmd+Tab.
///   - `hasShadow = false` — we render our own shadow in SwiftUI.
///   - `isMovable = false` — panel stays anchored to the notch.
///   - `isReleasedWhenClosed = false` — we reuse the panel.
///   - `hidesOnDeactivate = false` — stays visible when app is backgrounded.
///
/// The panel is sized to a **half-screen canvas** (DynamicNotchKit pattern).
/// The visible pill/card is the SwiftUI content masked to a `NotchShape`.
/// Hits outside the pill pass through to whatever is behind (menu bar,
/// desktop, etc.) via the `NotchHostingView` `hitTest` override.
final class NotchPanel: NSPanel {
    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        isFloatingPanel = true
        level = .screenSaver
        collectionBehavior = [
            .canJoinAllSpaces,
            .stationary,
            .fullScreenAuxiliary,
            .ignoresCycle
        ]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        isMovable = false
        hidesOnDeactivate = false
        isExcludedFromWindowsMenu = true
        isReleasedWhenClosed = false
        animationBehavior = .none
    }

    /// Allow the panel to become key window (needed for global hotkeys).
    override var canBecomeKey: Bool { true }
    /// Don't become main window — keeps the user's focused app focused.
    override var canBecomeMain: Bool { false }
}
