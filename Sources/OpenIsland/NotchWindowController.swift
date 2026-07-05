import AppKit
import SwiftUI
import IslandCore
import Combine

/// Owns the panel + hosting-view lifecycle.
///
/// ## Layout (DynamicNotchKit pattern — half-screen canvas)
///
/// DNK positions the panel as the **upper half** of the screen, centered
/// horizontally. The panel rect never resizes — SwiftUI morphs the visible
/// pill/card silhouette inside it via a `NotchShape` mask, and the
/// hosting view's `hitTest` clips clicks to the visible pill shape.
///
/// Consequences:
/// - Clicks anywhere in the half-screen canvas OUTSIDE the pill pass
///   through to the menu bar / desktop.
/// - Scrolling anywhere in the half-screen canvas expands the pill
///   (because the panel rect catches `scrollWheel`).
/// - The pill silhouette always visually anchors at the top-center of the
///   screen — flush with the menu bar.
@MainActor
final class NotchWindowController: NotchHitDelegate {
    let model: IslandModel
    private weak var appController: AppController?

    private var panel: NotchPanel?
    private var hosting: NotchHostingView<IslandRootView>?
    private var combineCancellables: Set<AnyCancellable> = []

    init(model: IslandModel, appController: AppController) {
        self.model = model
        self.appController = appController
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    // MARK: - Lifecycle

    func install() {
        guard panel == nil else { return }
        guard let screen = NSScreen.islandScreen else { return }

        // Push notch geometry into the model so SwiftUI sizes itself.
        model.notchSize = screen.notchSize ?? NSSize(
            width: 300,
            height: screen.menubarHeight
        )

        // Build hosting view with the root SwiftUI content.
        let root = IslandRootView(model: model)
        let hosting = NotchHostingView(rootView: root)
        hosting.notcher = self
        self.hosting = hosting

        // Half-screen canvas (DynamicNotchKit layout).
        let canvas = screen.halfScreenCanvas()
        let panel = NotchPanel(contentRect: .zero)
        panel.contentView = hosting
        panel.setFrame(canvas, display: false)
        hosting.frame = NSRect(origin: .zero, size: canvas.size)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        self.panel = panel

        // Initial pill rect for hitTest + tracking area.
        recomputePillRect()

        // Recompute pill rect any time the model fields that affect it
        // change. Note: `setPillRect` is idempotent (only updates when
        // the rect actually changes) and rebinds the tracking area.
        model.$visibility
            .combineLatest(model.$notchSize, model.$config)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.recomputePillRect() }
            .store(in: &combineCancellables)

        // Pill needs to know about state changes (todo / permission /
        // history) too — they drive the card's height. Re-tick on every
        // state change.
        model.$state
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.recomputePillRect() }
            .store(in: &combineCancellables)

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.15
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
        }
    }

    func tearDown() {
        combineCancellables.removeAll()
        NotificationCenter.default.removeObserver(self)
        guard let p = panel else {
            panel = nil; hosting = nil
            return
        }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.12
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            p.animator().alphaValue = 0
        } completionHandler: {
            p.orderOut(nil)
        }
        panel = nil; hosting = nil
    }

    /// No-op: with the half-screen canvas the panel never resizes. SwiftUI
    /// animates the pill silhouette inside it. Kept for API parity.
    func apply() {
        recomputePillRect()
    }

    // MARK: - NotchHitDelegate (from NotchHostingView)

    func hostingScrollWheelBegan() {
        appController?.scrollWheelBegan()
    }
    func hostingMouseEntered() {
        appController?.hoverChanged(true)
    }
    func hostingMouseExited() {
        appController?.hoverChanged(false)
    }

    // MARK: - Pill rect

    /// Compute the visible pill's bounding rect (in view coords) and push
    /// it to the hosting view. The rect is what:
    ///   - `hitTest` uses to clip clicks
    ///   - the `NSTrackingArea` uses to fire `mouseEntered` / `mouseExited`
    ///
    /// We compute it deterministically from the model — no need to measure
    /// the SwiftUI layout.
    private func recomputePillRect() {
        guard let panel, let hosting else { return }
        let viewSize = panel.frame.size
        let isExpanded = model.visibility == .expanded
        let notchW = max(model.notchSize.width, 1)
        let notchH = max(model.notchSize.height, 1)

        // Pill width = notch width when slim, max(cardWidth, notchWidth) when expanded.
        let cfgW = CGFloat(model.config.expandedCardWidth)
        let pillW: CGFloat
        let pillH: CGFloat
        if isExpanded {
            pillW = max(cfgW, notchW)
            pillH = notchH + computedCardHeight()
        } else {
            pillW = notchW
            pillH = notchH
        }
        let rect = NSRect(
            x: (viewSize.width - pillW) / 2,
            y: viewSize.height - pillH,
            width: pillW,
            height: pillH
        )
        hosting.setPillRect(rect)
    }

    /// Maximum vertical extent of the expanded card content for the
    /// current state. Capped at `Theme.expandedMaxHeight` so we never
    /// overflow the panel.
    private func computedCardHeight() -> CGFloat {
        let hasPermission = model.state.pendingPermission != nil
            && model.config.showPermissionButtons

        var h: CGFloat = 12                  // padding-top of card content
        h += 32                               // header row
        h += 10                               // gap below header

        if hasPermission {
            // Permission bubble layout: header + permission button row.
            // No progress / history (would compete for attention with the
            // decision the user needs to make).
            h += 30 + 12                      // button row + bottom padding
        } else {
            if model.state.todoSummary != nil { h += 20 + 6 }   // todo strip
            if !model.state.history.isEmpty {
                h += 4                        // section gap before "Recent"
                h += 14                       // "Recent" label
                h += CGFloat(min(model.state.history.count, 3)) * 22
                h += 8
            }
        }
        h += 12                               // padding-bottom of card
        return min(h, Theme.expandedMaxHeight)
    }

    // MARK: - Screen changes

    @objc private func screensChanged() {
        guard let panel, let screen = NSScreen.islandScreen else { return }
        model.notchSize = screen.notchSize ?? NSSize(
            width: 300,
            height: screen.menubarHeight
        )
        let canvas = screen.halfScreenCanvas()
        panel.setFrame(canvas, display: true)
        hosting?.frame = NSRect(origin: .zero, size: canvas.size)
        recomputePillRect()
    }
}
