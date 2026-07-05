import AppKit
import SwiftUI
import IslandCore

/// In-memory view-model of the current island. The app controller polls
/// `state.json` on the main actor, pushes a new `StateFile` into here on
/// change, and SwiftUI's `@Published` diffing does the rest.
@MainActor
final class IslandModel: ObservableObject {
	@Published var state: StateFile = .empty
	@Published var visibility: IslandVisibility = .hidden

	/// Whether the cursor is hovering over the pill.
	@Published var hovering: Bool = false

	/// Live screen notch geometry — set by NotchWindowController when the
	/// panel is installed or the screen layout changes. The SwiftUI
	/// hierarchy reads this to size the visible pill shape.
	@Published var notchSize: CGSize = .zero

	/// Live config (reloaded periodically by the controller so users can
	/// edit `~/.config/openisland/config.json` without restarting).
	@Published var config: AppConfig = .load()

	/// Most recent file signature — used so we don't republish identical state.
	private var lastSig: String = ""

	/// Pull the latest file content and republish if it changed.
	/// Returns whether anything was published.
	@discardableResult
	func refresh() -> Bool {
		let next = StateStore.read()
		let sig = signature(of: next)
		guard sig != lastSig else { return false }
		lastSig = sig
		state = next
		return true
	}

	/// A compact signature so we can skip no-op updates without hashing.
	/// Bump this when adding/removing a `StateFile` field.
	private func signature(of s: StateFile) -> String {
		let historyCount = s.history.count
		let lastTool = s.history.first?.tool ?? ""
		let lastLabel = s.history.first?.label ?? ""
		let todoSummary = s.todoSummary.map { "\($0.done)/\($0.total)" } ?? "-"
		let perm = s.pendingPermission?.id ?? "-"
		return "\(s.state.rawValue)|\(s.tool)|\(s.label)|\(s.startedAt)|\(s.forceExpand)|\(historyCount)|\(lastTool)|\(lastLabel)|\(todoSummary)|\(perm)"
	}
}
