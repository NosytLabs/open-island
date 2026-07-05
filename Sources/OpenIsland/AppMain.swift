import AppKit

/// Application entry point. AppController doubles as the NSApplicationDelegate
/// — no separate AppDelegate wrapper needed.
///
/// Naming: the Swift compiler requires `@main` to live in a file *not* named
/// `main.swift`. We use `AppMain.swift` instead.
@main struct AppMain {
	static func main() {
		let app = NSApplication.shared
		app.setActivationPolicy(.accessory)

		// Minimal app menu so Cmd+Q works — without this, LSUIElement apps
		// have no keyboard quit shortcut and can only be killed via the
		// status-item menu, Activity Monitor, or `kill`.
		let appMenu = NSMenu(title: "OpenIsland")
		let appMenuItem = NSMenuItem(title: "OpenIsland", action: nil, keyEquivalent: "")
		appMenu.addItem(appMenuItem)
		appMenu.addItem(.separator())
		let quitItem = NSMenuItem(title: "Quit OpenIsland", action: #selector(NSApp.terminate), keyEquivalent: "q")
		quitItem.target = NSApp
		appMenu.addItem(quitItem)
		let mainMenu = NSMenu(title: "Main")
		let mainMenuItem = NSMenuItem(title: "Main", action: nil, keyEquivalent: "")
		mainMenuItem.submenu = appMenu
		mainMenu.addItem(mainMenuItem)
		app.mainMenu = mainMenu

		let controller = AppController()
		app.delegate = controller

		app.run()
	}
}