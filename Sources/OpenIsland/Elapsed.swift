import Foundation

/// Single source of truth for "how long has this been going" formatting.
/// Caps the displayed value so we never show 5-digit minutes in the pill.
enum Elapsed {
    /// Formats `state.json`'s `startedAt` (Unix seconds) as `M:SS`.
    /// Returns `"0:00"` when unset. Caps at `99:59+` so an open session
    /// doesn't push neighbouring UI off the pill.
    static func format(_ startedAt: Double, now: Date = Date()) -> String {
        guard startedAt > 0 else { return "0:00" }
        let secs = max(0, now.timeIntervalSince1970 - startedAt)
        let totalSeconds = Int(secs)
        let mins = totalSeconds / 60
        if mins >= 100 {
            // Past 99 minutes — show "99:59+" so the user knows it ran long,
            // but the rest of the pill UI (label, buttons) is unaffected.
            return "99:59+"
        }
        return String(format: "%d:%02d", mins, totalSeconds % 60)
    }
}
