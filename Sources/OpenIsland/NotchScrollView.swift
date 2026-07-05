import AppKit
import SwiftUI

/// Protocol the hosting view talks to. Implementations forward UI events
/// to the `AppController` so visibility / scroll / hover live in one place.
@MainActor
protocol NotchHitDelegate: AnyObject {
    /// Scroll wheel began over the pill area (debounced).
    func hostingScrollWheelBegan()
    /// Mouse entered the pill's hit-test region.
    func hostingMouseEntered()
    /// Mouse left the pill's hit-test region.
    func hostingMouseExited()
}

/// `NSHostingView` subclass that bridges NSView events into `AppController`.
///
/// ## Why this exists
///
/// We use a **half-screen canvas panel** (DynamicNotchKit pattern). The
/// panel rect is half the screen's width and height; the SwiftUI pill is
/// rendered inside that canvas via a `NotchShape` mask. Without help, the
/// half-screen rectangle would block all clicks to the menu bar / desktop
/// in that region.
///
/// This view fixes that with three overrides:
///
/// 1. **`hitTest(_:)`** — returns `nil` for points outside the pill's
///    bounding rect (with a small forgiving inset). Clicks on the pill
///    still hit-test normally through SwiftUI's gesture modifiers.
///
/// 2. **`scrollWheel(_:)`** — fires whenever the user scrolls anywhere
///    in the half-screen canvas, and forwards the signal to the controller
///    (debounced so trackpads don't fire 60×/sec).
///
/// 3. **`updateTrackingAreas()`** — installs a single `NSTrackingArea`
///    whose rect **exactly matches the pill rect** (recomputed every time
///    the pill state changes). `mouseEntered` / `mouseExited` fire when
///    the cursor enters / exits the pill, regardless of canvas size.
///
/// Together this gives us: scroll over the upper half of the screen
/// expands the pill; hover on the pill area shows hover state; clicks
/// outside the pill (anywhere in the half-screen canvas) pass through
/// to the menu bar / desktop.
final class NotchHostingView<Content: View>: NSHostingView<Content> {
    weak var notcher: NotchHitDelegate?

    // MARK: - Public state

    /// The pill's bounding rect in **view coordinates** (top-left origin,
    /// matching AppKit). Updated whenever the pill state changes.
    /// Setting this rebinds the `NSTrackingArea` so `mouseEntered` /
    /// `mouseExited` fire at the right edges.
    private(set) var pillRect: NSRect = .zero

    /// Update the pill rect. Triggers a tracking-area refresh.
    func setPillRect(_ rect: NSRect) {
        guard pillRect != rect else { return }
        pillRect = rect
        updateTrackingAreas()
    }

    // MARK: - Scroll debounce

    private var lastScrollAt: CFTimeInterval = 0
    private let scrollCooldown: CFTimeInterval = 0.15

    // MARK: - First responder

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: - NSView lifecycle

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        // Disable NSHostingView's auto-resizing so it doesn't fight the
        // panel frame the controller sets.
        if #available(macOS 13.0, *) {
            sizingOptions = []
        }
    }

    // MARK: - Click-through outside the pill

    /// Returns `nil` (click passthrough) for points outside the pill rect.
    /// A small inset (6pt) forgives near-edge clicks without leaking too
    /// much click area to the desktop.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard pillRect.width > 0, pillRect.height > 0 else {
            return super.hitTest(point)
        }
        let forgiving = pillRect.insetBy(dx: -6, dy: -6)
        return forgiving.contains(point) ? super.hitTest(point) : nil
    }

    // MARK: - Scroll interception

    /// Capture scroll wheel events anywhere in the half-screen canvas.
    /// We deliberately don't call `super` so the event doesn't propagate
    /// to other windows or scroll the desktop.
    override func scrollWheel(with event: NSEvent) {
        // Skip pure momentum / .ended events — only react to live gestures.
        let isLivePhase = event.phase != .ended && event.momentumPhase.rawValue == 0
        guard isLivePhase else { return }

        let now = CACurrentMediaTime()
        guard now - lastScrollAt >= scrollCooldown else { return }
        lastScrollAt = now

        notcher?.hostingScrollWheelBegan()
    }

    // MARK: - Mouse tracking (for hover state)

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        notcher?.hostingMouseEntered()
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        notcher?.hostingMouseExited()
    }

    /// Install / refresh the tracking area so its rect always matches
    /// the current pill rect. Called automatically on layout changes
    /// (via `updateTrackingAreas`) and explicitly when `setPillRect` is
    /// called.
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas { removeTrackingArea(area) }
        guard pillRect.width > 0, pillRect.height > 0 else { return }
        let opts: NSTrackingArea.Options = [
            .mouseEnteredAndExited,
            .activeInActiveApp
        ]
        let area = NSTrackingArea(
            rect: pillRect,
            options: opts,
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
    }
}
