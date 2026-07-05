import AppKit
import SwiftUI
import IslandCore

/// Top-level coordinator. Bridges the SwiftUI pill ↔ plugin IPC ↔
/// NSView scroll/hover events into one consistent state machine.
///
/// Interaction model (matches DynamicNotchKit exactly):
///   - **Slim pill always visible** when there's an active session,
///     nestled into the MacBook notch.
///   - **Scroll wheel over pill** → expanded info briefly shows.
///     Auto-collapses 1.6 s after the last wheel event.
///   - **Click pill** → toggles the expanded info open/closed.
///   - **Hover over pill** → if `hoverKeepVisible` is enabled, the
///     notch stays expanded while the mouse is over it.
///   - **`forceExpand: true`** from the plugin (e.g. permission) auto-
///     expands for 2.0 s then auto-clears.
///   - **Permission approve / deny / always** buttons in the expanded
///     card write a `permission.replied.json` reply; the plugin reads
///     it, calls opencode's reply API, and clears the pending state.
///   - **Global hotkeys**: ⌘⇧E to toggle, ⌘⇧A approve, ⌘⇧D deny,
///     ⌘⇧T test bubble.
///
/// Stability:
///   - Panel frame is half-screen canvas anchored at top center.
///   - All visibility changes go through `commitVisibility` (idempotent).
///   - Scroll wheel events debounced to 150ms at the NSView layer.
@MainActor
final class AppController: NSObject, NSApplicationDelegate {
    let model = IslandModel()
    private lazy var windowController = NotchWindowController(model: model, appController: self)
    private var menuBar: MenuBarController?
    private var config: AppConfig = .load()

    private var pollTimer: Timer?
    private var lastObservedState: IslandState = .idle

    // Visibility flags (mutually compatible — any one being true → .expanded)
    private var userPinned = false
    private var scrollRevealed = false
    private var forceRevealed = false
    private var hoverRevealed = false

    private var clickAwayMonitor: Any?
    private var escapeMonitor: Any?
    private var hotKeyMonitors: [Any] = []
    private var hideWorkItem: DispatchWorkItem?
    private var lastActiveAt: Date?
    private var launchedAt = Date()
    private var quitting = false
    private var pendingPermissionID: String?
    private var lastConfigReload: Date = .distantPast

    // MARK: - NSApplicationDelegate

    func applicationDidFinishLaunching(_ notification: Notification) {
        if !Identity.acquire() {
            NSApp.terminate(nil)
            return
        }
        launchedAt = Date()
        NSLog("OpenIsland: started — state=\(IslandPaths.stateFile.path) pid=\(IslandPaths.pidFile.path)")
        menuBar = MenuBarController(model: model, appController: self)
        windowController.install()
        refreshAndApply()
        schedulePollTimer()
        installHotKeys()
        observePermissionReplies()
        observeHoverChanges()
        observePillTaps()
    }

    func applicationWillTerminate(_ notification: Notification) {
        pollTimer?.invalidate()
        pollTimer = nil
        removeClickAwayMonitor()
        removeHotKeys()
        hideWorkItem?.cancel()
        windowController.tearDown()
        Identity.release()
    }

    // MARK: - Observers

    private func observeHoverChanges() {
        NotificationCenter.default.addObserver(
            forName: .islandHoverChanged, object: nil, queue: .main
        ) { [weak self] note in
            MainActor.assumeIsolated {
                guard let self,
                      let info = note.userInfo,
                      let hovering = info["hovering"] as? Bool
                else { return }
                self.hoverChanged(hovering)
            }
        }
    }

    private func observePillTaps() {
        NotificationCenter.default.addObserver(
            forName: .islandPillTapped, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                guard !self.model.state.isIdle else { return }
                self.toggle()
            }
        }
    }

    private func observePermissionReplies() {
        NotificationCenter.default.addObserver(
            forName: .islandPermissionReply, object: nil, queue: .main
        ) { [weak self] note in
            MainActor.assumeIsolated {
                guard let self,
                      let info = note.userInfo,
                      let id = info["id"] as? String,
                      let response = info["response"] as? String
                else { return }
                if let pending = self.model.state.pendingPermission,
                   pending.id != id { return }
                self.writePermissionReply(id: id, response: response)
            }
        }
    }

    private func writePermissionReply(id: String, response: String) {
        let reply = PermissionReply(id: id, response: response)
        do {
            try FileManager.default.createDirectory(
                at: IslandPaths.supportDir,
                withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(reply)
            try data.write(to: IslandPaths.replyFile, options: .atomic)
            NSLog("OpenIsland: \(response) \(id)")
        } catch {
            NSLog("OpenIsland: failed to write permission reply: \(error)")
        }
    }

    private func schedulePollTimer() {
        pollTimer?.invalidate()
        let interval = max(0.1, TimeInterval(config.pollIntervalMs) / 1000.0)
        pollTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshAndApply() }
        }
    }

    // MARK: - Core loop

    private func refreshAndApply() {
        let changed = model.refresh()

        // Reload config periodically (every ~2 seconds).
        let now = Date()
        if now.timeIntervalSince(lastConfigReload) >= 2.0 {
            lastConfigReload = now
            let newCfg = AppConfig.load()
            if newCfg.pollIntervalMs != config.pollIntervalMs {
                config = newCfg
                schedulePollTimer()
            } else {
                config = newCfg
            }
        }
        model.config = config
        let s = model.state

        // New pending permission → play sound + auto-expand
        if let pending = s.pendingPermission, pending.id != pendingPermissionID {
            pendingPermissionID = pending.id
            if config.soundOnPermission && config.sounds.enabled {
                Sound.play(config.sounds.permission)
            }
            startForceReveal(duration: Theme.forceRevealDuration)
        } else if s.pendingPermission == nil, pendingPermissionID != nil {
            pendingPermissionID = nil
        }

        if changed {
            if s.forceExpand && !forceRevealed {
                startForceReveal(duration: Theme.forceRevealDuration)
            } else if !s.forceExpand && forceRevealed && s.pendingPermission == nil {
                forceRevealed = false
                cancelHide()
            }
            applyVisibility(for: s)
        }
        checkLifecycle(active: s.isActive)
        applySideEffects(for: s)
    }

    private func applySideEffects(for s: StateFile) {
        if s.state != lastObservedState {
            if config.sounds.enabled {
                switch s.state {
                case .waiting: Sound.play(config.sounds.attention)
                case .done:
                    let elapsed = max(0, Date().timeIntervalSince1970 - s.startedAt)
                    if elapsed >= TimeInterval(config.sounds.minDurationSec) {
                        Sound.play(config.sounds.done)
                    }
                case .error: Sound.play(config.sounds.error)
                default: break
                }
            }
            lastObservedState = s.state
        }
        menuBar?.applyState(s.state)
    }

    // MARK: - Visibility

    func applyVisibility(for s: StateFile) {
        let target: IslandVisibility
        if s.isIdle {
            target = .hidden
        } else if userPinned || scrollRevealed || forceRevealed || hoverRevealed {
            target = .expanded
        } else {
            target = .slim
        }
        commitVisibility(target)
    }

    private func commitVisibility(_ next: IslandVisibility) {
        guard next != model.visibility else { return }
        model.visibility = next
        windowController.apply()
        if next == .expanded && userPinned {
            installClickAwayMonitor()
        } else if next != .expanded {
            removeClickAwayMonitor()
        }
    }

    // MARK: - User interactions

    /// Toggle expand/collapse via ⌘⇧E or clicking the pill.
    func toggle() {
        userPinned.toggle()
        if !userPinned {
            cancelHide()
            scrollRevealed = false
            hoverRevealed = false
        }
        applyVisibility(for: model.state)
    }

    /// NSView-layer scroll handler (NotchHostingView → here).
    func scrollWheelBegan() {
        guard !model.state.isIdle else { return }
        guard !userPinned else { return }
        scrollRevealed = true
        applyVisibility(for: model.state)
        // Re-schedule hide on each new scroll tick — the debounce is
        // already done at the NSView layer.
        scheduleHide(after: Theme.scrollRevealDuration)
    }

    /// Hover state changed (from SwiftUI .onHover).
    func hoverChanged(_ hovering: Bool) {
        guard Theme.hoverKeepVisible else { return }
        guard !model.state.isIdle else { return }
        guard !userPinned else { return }

        if hovering {
            hoverRevealed = true
            cancelHide()
            applyVisibility(for: model.state)
        } else {
            // Schedule collapse after a short grace period — avoids
            // flicker when the mouse briefly leaves on its way to a button.
            scheduleHide(after: Theme.hoverCollapseDelay)
        }
    }

    private func startForceReveal(duration: TimeInterval) {
        forceRevealed = true
        applyVisibility(for: model.state)
        scheduleHide(after: duration)
    }

    private func scheduleHide(after seconds: TimeInterval) {
        cancelHide()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.scrollRevealed = false
                self.forceRevealed = false
                if !self.model.hovering {
                    self.hoverRevealed = false
                }
                self.applyVisibility(for: self.model.state)
            }
        }
        hideWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    func cancelHide() {
        hideWorkItem?.cancel()
        hideWorkItem = nil
    }

    // MARK: - Test indicators

    func revealStateFile() {
        NSWorkspace.shared.activateFileViewerSelecting([IslandPaths.stateFile])
    }

    func revealConfigFile() {
        NSWorkspace.shared.activateFileViewerSelecting([IslandPaths.configFile])
    }

    func testIndicator() {
        let payload: [String: Any] = [
            "state":     "working",
            "tool":      "OpenIsland",
            "label":     "demo run",
            "startedAt": Date().timeIntervalSince1970,
            "forceExpand": false,
            "history":   [
                ["tool": "Edit", "label": "main.swift", "startedAt": Date().timeIntervalSince1970 - 12, "duration": 12],
                ["tool": "Bash", "label": "swift test", "startedAt": Date().timeIntervalSince1970 - 22, "duration": 10],
            ],
            "todos": [
                ["content": "Ship 2.0 release", "status": "in_progress", "priority": "high"],
                ["content": "Fix notch positioning", "status": "completed", "priority": "normal"],
                ["content": "Add permission buttons", "status": "pending", "priority": "high"],
            ]
        ]
        writeTestState(payload)
    }

    func testPermission() {
        let payload: [String: Any] = [
            "state":     "waiting",
            "tool":      "Bash",
            "label":     "swift test",
            "startedAt": Date().timeIntervalSince1970,
            "forceExpand": true,
            "history":   [],
            "pendingPermission": [
                "id":          "test-\(UUID().uuidString)",
                "tool":        "Bash",
                "label":       "swift test",
                "sessionID":   "demo",
                "requestedAt": ISO8601DateFormatter().string(from: Date())
            ]
        ]
        writeTestState(payload)
    }

    private func writeTestState(_ payload: [String: Any]) {
        do {
            let data = try JSONSerialization.data(withJSONObject: payload, options: [])
            try data.write(to: IslandPaths.stateFile, options: .atomic)
        } catch {
            NSLog("OpenIsland: failed to write test state: \(error)")
        }
    }

    func quit() {
        guard !quitting else { return }
        quitting = true
        pollTimer?.invalidate(); pollTimer = nil
        removeClickAwayMonitor()
        removeHotKeys()
        hideWorkItem?.cancel()
        userPinned = false
        model.visibility = .hidden
        windowController.tearDown()
        Identity.release()
        NSApp.terminate(nil)
    }

    // MARK: - Permission reply (called from menu bar, hot keys)

    func approvePendingPermission() {
        if let pending = model.state.pendingPermission {
            writePermissionReply(id: pending.id, response: PermissionReply.responseAllow)
        }
    }

    func denyPendingPermission() {
        if let pending = model.state.pendingPermission {
            writePermissionReply(id: pending.id, response: PermissionReply.responseDeny)
        }
    }

    func alwaysAllowPendingPermission() {
        if let pending = model.state.pendingPermission {
            writePermissionReply(id: pending.id, response: PermissionReply.responseAlways)
        }
    }

    // MARK: - Global hotkeys

    private func installHotKeys() {
        let monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self = self else { return event }
            guard event.modifierFlags.contains([.command, .shift]) else { return event }
            MainActor.assumeIsolated {
                switch event.keyCode {
                case 14: self.toggle()                       // ⌘⇧E — toggle expanded
                case 49: self.toggle()                       // ⌘⇧Space — toggle expanded (alternate)
                case 0:  self.approvePendingPermission()     // ⌘⇧A — approve
                case 2:  self.denyPendingPermission()        // ⌘⇧D — deny
                case 17: self.testPermission()               // ⌘⇧T — test permission bubble
                default: break
                }
            }
            return event
        }
        if let m = monitor { hotKeyMonitors.append(m) }
    }

    private func removeHotKeys() {
        for m in hotKeyMonitors { NSEvent.removeMonitor(m) }
        hotKeyMonitors.removeAll()
    }

    // MARK: - Click-away monitor (only active when user-pinned)

    private func installClickAwayMonitor() {
        guard clickAwayMonitor == nil else { return }
        clickAwayMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.userPinned else { return }
                self.userPinned = false
                self.removeClickAwayMonitor()
                self.applyVisibility(for: self.model.state)
            }
        }
        escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == 53 else { return event }
            var handled = false
            MainActor.assumeIsolated {
                guard let self, self.userPinned else { return }
                self.userPinned = false
                self.removeClickAwayMonitor()
                self.applyVisibility(for: self.model.state)
                handled = true
            }
            return handled ? nil : event
        }
    }

    private func removeClickAwayMonitor() {
        if let m = clickAwayMonitor { NSEvent.removeMonitor(m) }
        clickAwayMonitor = nil
        if let m = escapeMonitor { NSEvent.removeMonitor(m) }
        escapeMonitor = nil
    }

    // MARK: - Auto-quit when idle

    private func checkLifecycle(active: Bool) {
        let now = Date()
        if active {
            lastActiveAt = now
            return
        }
        if now.timeIntervalSince(launchedAt) < TimeInterval(config.launchGraceSeconds) { return }
        if let last = lastActiveAt, now.timeIntervalSince(last) >= TimeInterval(config.autoQuitSeconds) {
            quit()
        }
    }
}