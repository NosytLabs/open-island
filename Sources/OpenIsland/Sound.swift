import AppKit

/// Plays macOS system sounds via `NSSound`. Names match files in
/// `/System/Library/Sounds/` (Pop, Glass, Basso, Funk, Hero, Ping,
/// Submarine, Tink). Pass `"off"` to disable per-event.
enum Sound {
    static func play(_ name: String) {
        guard !name.isEmpty, name.lowercased() != "off" else { return }
        if let sound = NSSound(named: name) {
            sound.play()
        }
    }
}