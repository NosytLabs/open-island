import AppKit
import SwiftUI
import IslandCore
import Combine

/// Owns the panel + hosting-view lifecycle.
///
/// ## Key insight from DynamicNotchKit
///
/// The panel is sized to the **upper half** of the screen, centered
/// horizontally. SwiftUI renders the pill silhouette via a `NotchShape`
/// **.mask** (NOT .clipShape!) which clips both visuals AND hit-testing.
/// Clicks outside the mask shape pass through naturally — no custom
/// `hitTest` override needed.
@MainActor
final class NotchWindowController {
    let model: IslandModel
    private weak var appController: AppController?

    private var panel: NotchPanel?
    private var hosting: NSHostingView<IslandRootView>?

    /// NSEvent monitor for scroll detection near the notch.
    private var scrollMonitor: Any?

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
        if let m = scrollMonitor { NSEvent.removeMonitor(m) }
    }

    // MARK: - Lifecycle

    func install() {
        guard panel == nil else { return }
        guard let screen = NSScreen.islandScreen else { return }

        // Push notch geometry — DynamicNotchKit uses notchFrameWithMenubarAsBackup.size
        model.notchSize = screen.notchFrameWithMenubarAsBackup.size

        // Build hosting view — plain NSHostingView, no custom subclass needed.
        // The .mask in SwiftUI handles click-through automatically.
        let root = IslandRootView(model: model,
            onPillTapped: { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, !self.model.state.isIdle else { return }
                    self.appController?.toggle()
                }
            },
            onPermissionReply: { [weak self] id, response in
                MainActor.assumeIsolated {
                    guard let self,
                          let pending = self.model.state.pendingPermission,
                          pending.id == id
                    else { return }
                    self.appController?.writePermissionReply(id: id, response: response)
                }
            },
            onHoverChanged: { [weak self] hovering in
                MainActor.assumeIsolated {
                    self?.appController?.hoverChanged(hovering)
                }
            }
        )
        let hosting = NSHostingView(rootView: root)
        self.hosting = hosting

        // Half-screen canvas (DynamicNotchKit exact pattern).
        let size = NSSize(
            width: screen.frame.width / 2,
            height: screen.frame.height / 2
        )
        let origin = NSPoint(
            x: screen.frame.midX - size.width / 2,
            y: screen.frame.maxY - size.height
        )
        let canvas = NSRect(origin: origin, size: size)

        let panel = NotchPanel(contentRect: .zero)
        panel.contentView = hosting
        panel.setFrame(canvas, display: false)
        hosting.frame = NSRect(origin: .zero, size: canvas.size)
        panel.layoutIfNeeded()
        self.panel = panel

        // DynamicNotchKit showWindow pattern: start invisible, then fade in
        panel.alphaValue = 0
        panel.orderFrontRegardless()

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.15
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
        }

        installScrollMonitor()
    }

    func tearDown() {
        if let m = scrollMonitor { NSEvent.removeMonitor(m); scrollMonitor = nil }
        NotificationCenter.default.removeObserver(self)
        guard let p = panel else {
            panel = nil; hosting = nil
            return
        }
        // DynamicNotchKit: fadeOutWindow pattern
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.15
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            p.animator().alphaValue = 0
        } completionHandler: {
            p.orderOut(nil)
        }
        panel = nil; hosting = nil
    }

    // MARK: - Scroll detection

    /// Install a local scroll-wheel monitor. When the user scrolls near the
    /// top of the screen (notch area), forward the event to the controller.
    private func installScrollMonitor() {
        guard scrollMonitor == nil else { return }
        scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            guard let self else { return event }
            let mouseLocation = NSEvent.mouseLocation
            guard let screen = NSScreen.islandScreen else { return event }
            let nearNotch = mouseLocation.y > screen.frame.maxY - screen.menubarHeight - 20

            if nearNotch && !self.model.state.isIdle {
                let isLivePhase = event.phase != .ended && event.momentumPhase == []
                if isLivePhase {
                    self.appController?.scrollWheelBegan()
                }
            }
            return event
        }
    }

    // MARK: - Screen changes

    @objc private func screensChanged() {
        guard let panel, let screen = NSScreen.islandScreen else { return }
        model.notchSize = screen.notchFrameWithMenubarAsBackup.size
        let size = NSSize(
            width: screen.frame.width / 2,
            height: screen.frame.height / 2
        )
        let origin = NSPoint(
            x: screen.frame.midX - size.width / 2,
            y: screen.frame.maxY - size.height
        )
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
        hosting?.frame = NSRect(origin: .zero, size: size)
    }
}
