import Foundation
import AppKit
import IslandCore

@main struct ControllerTest {
    @MainActor static func main() {
        let directory = IslandPaths.supportDir
        try! FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try! FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: directory.path)
        guard !Identity.acquire() else { print("FAIL: insecure custom directory accepted"); exit(1) }
        try! FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        guard Identity.acquire() else { print("FAIL: could not acquire identity"); exit(1) }
        let mode = try! FileManager.default.attributesOfItem(atPath: directory.path)[.posixPermissions] as! Int
        guard mode & 0o777 == 0o700 else { print("FAIL: state directory is not private"); exit(1) }
        let controller = AppController()
        let request = PendingPermission(id: "test", tool: "shell", label: "safe test", details: "fixture", canApprove: true)
        var state = StateFile(state: .waiting, pendingPermission: request)
        state.expiresAt = Date().timeIntervalSince1970 - 1
        controller.model.state = state
        try! JSONEncoder().encode(state).write(to: IslandPaths.stateFile)
        controller.writePermissionReply(id: "test", response: PermissionReply.responseAllow)
        guard !FileManager.default.fileExists(atPath: IslandPaths.replyFile.path) else { print("FAIL: expired request was accepted"); exit(1) }
        state.expiresAt = Date().timeIntervalSince1970 + 10
        controller.model.state = state
        try! JSONEncoder().encode(state).write(to: IslandPaths.stateFile)
        controller.writePermissionReply(id: "test", response: PermissionReply.responseAllow)
        let replyMode = try! FileManager.default.attributesOfItem(atPath: IslandPaths.replyFile.path)[.posixPermissions] as! Int
        guard replyMode & 0o777 == 0o600 else { print("FAIL: reply file is not private"); exit(1) }
        controller.applyVisibility(for: StateFile(state: .waiting, pendingPermission: request))
        guard controller.model.visibility == .expanded else {
            print("FAIL: pending permission is not expanded")
            exit(1)
        }
        controller.applyVisibility(for: StateFile(state: .thinking))
        guard controller.model.visibility == .slim else {
            print("FAIL: resolved permission did not collapse")
            exit(1)
        }
        print("PASS: pending permission remains visible and collapses when resolved")
        Identity.release()
    }
}
