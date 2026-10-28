import Foundation
import AppKit
import IslandCore

@main struct ControllerTest {
    @MainActor static func main() {
        let controller = AppController()
        let request = PendingPermission(id: "test", tool: "shell", label: "safe test")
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
    }
}
