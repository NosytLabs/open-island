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

	/// Width of the compact leading content (updated by GeometryReader
	/// in IslandRootView). Used to compute x-offset compensation so the
	/// pill stays visually centered around the physical notch when
	/// left/right content widths differ. Matches DynamicNotchKit's
	/// `@State compactLeadingWidth`.
	@Published var compactLeadingWidth: CGFloat = 0

	/// Width of the compact trailing content. See compactLeadingWidth.
	@Published var compactTrailingWidth: CGFloat = 0

	/// Most recent state — used so we don't republish identical state.
	/// StateFile is Equatable, so we compare directly instead of building
	/// a manual string signature.
	private var lastState: StateFile = .empty

	/// Pull the latest file content and republish if it changed.
	/// Returns whether anything was published.
	@discardableResult
	func refresh() -> Bool {
		let next = StateStore.read()
		guard next != lastState else { return false }
		lastState = next
		state = next
		return true
	}
}
