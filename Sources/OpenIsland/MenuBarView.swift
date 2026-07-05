import AppKit
import IslandCore

/// Right-clickable menu-bar icon. The pill itself is the primary
/// surface (under the notch); the menu-bar icon is a fallback for users
/// without a notched display or who want a second-click entry point.
@MainActor
final class MenuBarController: NSObject {
    private let statusItem: NSStatusItem
    private let model: IslandModel
    private weak var appController: AppController?

    init(model: IslandModel, appController: AppController) {
        self.model = model
        self.appController = appController
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()
        configure()
    }

	private func configure() {
		if let img = NSImage(systemSymbolName: "sparkles", accessibilityDescription: "OpenIsland") {
			img.isTemplate = true
			statusItem.button?.image = img
		} else {
			statusItem.button?.title = "◉"
		}

		let menu = NSMenu()
		menu.addItem(NSMenuItem(title: "OpenIsland", action: nil, keyEquivalent: ""))

		menu.addItem(.separator())

		let show = NSMenuItem(title: "Show detail", action: #selector(showDetail), keyEquivalent: "e")
		show.target = self
		show.keyEquivalentModifierMask = [.command, .shift]
		menu.addItem(show)

		// Permission actions — only meaningful when something is pending,
		// but they're cheap so we always include them.
		let approve = NSMenuItem(title: "Approve pending permission",
		                        action: #selector(approvePending), keyEquivalent: "a")
		approve.target = self
		approve.keyEquivalentModifierMask = [.command, .shift]
		menu.addItem(approve)

		let deny = NSMenuItem(title: "Deny pending permission",
		                      action: #selector(denyPending), keyEquivalent: "d")
		deny.target = self
		deny.keyEquivalentModifierMask = [.command, .shift]
		menu.addItem(deny)

		menu.addItem(.separator())

		let test = NSMenuItem(title: "Test indicator", action: #selector(testIndicator), keyEquivalent: "")
		test.target = self
		menu.addItem(test)

		let testPerm = NSMenuItem(title: "Test permission bubble", action: #selector(testPermission), keyEquivalent: "")
		testPerm.target = self
		menu.addItem(testPerm)

		let reveal = NSMenuItem(title: "Reveal state file in Finder", action: #selector(revealState), keyEquivalent: "")
		reveal.target = self
		menu.addItem(reveal)

		let revealCfg = NSMenuItem(title: "Reveal config file in Finder", action: #selector(revealConfig), keyEquivalent: "")
		revealCfg.target = self
		menu.addItem(revealCfg)

		menu.addItem(.separator())

		let quit = NSMenuItem(title: "Quit OpenIsland", action: #selector(quit), keyEquivalent: "q")
		quit.target = self
		menu.addItem(quit)

		statusItem.menu = menu
	}

    @objc private func showDetail()   { appController?.toggle() }
    @objc private func approvePending() { appController?.approvePendingPermission() }
    @objc private func denyPending()    { appController?.denyPendingPermission() }
    @objc private func testIndicator()  { appController?.testIndicator() }
    @objc private func testPermission()  { appController?.testPermission() }
    @objc private func revealState()    { appController?.revealStateFile() }
    @objc private func revealConfig()   { appController?.revealConfigFile() }
    @objc private func quit()           { appController?.quit() }

    // MARK: - Adaptive icon

    /// SF Symbol per state. Sparkles = idle/default; semaphore colours
    /// for the busy states. We use filled variants so the colour reads
    /// at menu-bar size.
    private static func symbol(for state: IslandState) -> String {
        switch state {
        case .idle:     return "sparkles"
        case .thinking: return "ellipsis.bubble.fill"
        case .working:  return "hammer.fill"
        case .waiting:  return "hand.raised.fill"
        case .done:     return "checkmark.circle.fill"
        case .error:    return "exclamationmark.triangle.fill"
        }
    }

    /// Update the menu-bar icon to reflect the current state.
    /// Cheap — re-applies only when the symbol or state actually changed.
    func applyState(_ state: IslandState) {
        let symbol = Self.symbol(for: state)
        let img = NSImage(systemSymbolName: symbol, accessibilityDescription: "OpenIsland")
        if let img {
            img.isTemplate = (state == .idle)  // idle stays monochrome like other menu items
            statusItem.button?.image = img
            statusItem.button?.title = ""
        }
    }
}
