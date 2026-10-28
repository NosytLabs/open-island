import Foundation

/// Single-instance / pid-file plumbing. The app writes its PID at launch
/// and clears it on exit; if a second instance sees a live PID file, it
/// bows out instead of drawing a second notch pill.
public enum Identity {
    /// PID in the file IF the file exists and the process is still alive;
    /// otherwise `nil`. A stale PID file (process gone but file remains)
    /// is treated as `nil` so a fresh launch always wins.
    public static func livePid() -> pid_t? {
        guard let raw = try? String(contentsOf: IslandPaths.pidFile, encoding: .utf8),
              let pid = pid_t(raw.trimmingCharacters(in: .whitespacesAndNewlines)),
              pid > 0,
              kill(pid, 0) == 0
        else { return nil }
        return pid
    }

    /// Acquire the single-instance lock. Returns `false` (and does NOT
    /// touch the file) if another live instance already owns it.
    @discardableResult
    public static func acquire() -> Bool {
        if let other = livePid(), other != ProcessInfo.processInfo.processIdentifier {
            return false
        }
        do {
            try IslandPaths.prepareSupportDirectory()
            let me = String(ProcessInfo.processInfo.processIdentifier)
            try me.write(to: IslandPaths.pidFile, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: IslandPaths.pidFile.path)
            return true
        } catch {
            NSLog("OpenIsland: cannot prepare private state directory: \(error)")
            return false
        }
    }

    /// Drop the PID file — but only if it still points at us, so a
    /// concurrent winner isn't clobbered by a losing instance.
    public static func release() {
        if let pid = livePid(), pid == ProcessInfo.processInfo.processIdentifier {
            try? FileManager.default.removeItem(at: IslandPaths.pidFile)
        }
    }
}
