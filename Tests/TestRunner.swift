//
// OpenIsland IslandCore tests — standalone, no XCTest or Swift Testing
// required (so it works with Xcode Command Line Tools alone).
//
// Run via:    ./scripts/test.sh
// Or directly: cat Sources/IslandCore/*.swift Sources/OpenIsland/Elapsed.swift Tests/TestRunner.swift | swift -
//
// Tests the *real* IslandCore types — no copy-paste, no drift. Just
// concatenate the source files and pipe to swift.

import Foundation

// MARK: - tiny harness ----------------------------------------------------

var passed = 0
var failed = 0

struct AssertionFailure: Error { let message: String }

func test(_ name: String, _ block: () throws -> Void) {
    do {
        try block()
        passed += 1
        print("  ✓ \(name)")
    } catch {
        failed += 1
        print("  ✗ \(name): \(error)")
    }
}

func eq<T: Equatable>(_ a: T, _ b: T, _ msg: String = "") throws {
    if a != b {
        throw AssertionFailure(message: msg.isEmpty ? "\(a) != \(b)" : msg)
    }
}

func truthy(_ v: Bool, _ msg: String = "") throws {
    if !v { throw AssertionFailure(message: msg.isEmpty ? "expected true" : msg) }
}

func falsy(_ v: Bool, _ msg: String = "") throws {
    if  v { throw AssertionFailure(message: msg.isEmpty ? "expected false" : msg) }
}

// MARK: - tests -----------------------------------------------------------

print("IslandCore Tests")
print("================")

test("defaults: state=idle, tool='', startedAt=0, forceExpand=false") {
    let s = StateFile.empty
    try eq(s.state, .idle)
    try eq(s.tool, "")
    try eq(s.startedAt, 0.0)
    try eq(s.forceExpand, false)
}

test("isActive covers thinking/working/waiting only") {
    try falsy(StateFile(state: .idle).isActive,    "idle is inactive")
    try truthy(StateFile(state: .thinking).isActive)
    try truthy(StateFile(state: .working).isActive)
    try truthy(StateFile(state: .waiting).isActive)
    try falsy(StateFile(state: .done).isActive)
    try falsy(StateFile(state: .error).isActive)
}

test("isIdle true only for idle+no-tool (drives pill-hide decision)") {
    try truthy(StateFile(state: .idle).isIdle)
    try truthy(StateFile(state: .idle, tool: "").isIdle)
    try falsy(StateFile(state: .idle, tool: "Edit").isIdle,
              "idle with a tool = previous work, still display")
    try falsy(StateFile(state: .thinking).isIdle)
    try falsy(StateFile(state: .working).isIdle)
    try falsy(StateFile(state: .waiting).isIdle)
    try falsy(StateFile(state: .done).isIdle,
              "done/error must stay visible so the user sees the outcome")
    try falsy(StateFile(state: .error).isIdle)
}

test("pillLabel reflects current state") {
    try eq(StateFile(state: .idle).pillLabel,     "Idle")
    try eq(StateFile(state: .thinking).pillLabel, "Thinking…")
    try eq(StateFile(state: .working).pillLabel,  "Working…")
    try eq(StateFile(state: .waiting).pillLabel,  "Waiting…")
    try eq(StateFile(state: .done).pillLabel,     "Done")
    try eq(StateFile(state: .error).pillLabel,    "Error")
}

test("working pillLabel uses tool name when present") {
    try eq(StateFile(state: .working, tool: "Edit").pillLabel, "Edit")
    try eq(StateFile(state: .working, tool: "").pillLabel,    "Working…")
}

test("waiting pillLabel uses tool name when present") {
    try eq(StateFile(state: .waiting, tool: "Bash").pillLabel, "Bash")
    try eq(StateFile(state: .waiting, tool: "").pillLabel,     "Waiting…")
}

test("pillLabel uses explicit label when set") {
    try eq(StateFile(state: .working, tool: "Edit", label: "Sources/main.swift").pillLabel,
           "Sources/main.swift",
           "explicit label wins over tool name")
    try eq(StateFile(state: .working, label: "").pillLabel, "Working…",
           "empty label falls back")
}

test("history persists through round-trip") {
    let entry = HistoryEntry(tool: "Edit", label: "main.swift", startedAt: 100, duration: 1.5)
    let original = StateFile(state: .working, tool: "Edit", label: "main.swift",
                             startedAt: 100, history: [entry])
    do {
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(StateFile.self, from: data)
        try eq(decoded.history.count, 1)
        try eq(decoded.history[0], entry)
    } catch {
        throw AssertionFailure(message: "history round-trip: \(error)")
    }
}

test("JSON round-trip preserves all fields") {
    let entry = HistoryEntry(tool: "Edit", label: "main.swift", startedAt: 100, duration: 1.5)
    let original = StateFile(state: .thinking, tool: "Edit", label: "main.swift",
                             startedAt: 1234.5, forceExpand: true, history: [entry])
    do {
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(StateFile.self, from: data)
        try eq(decoded, original)
    } catch {
        throw AssertionFailure(message: "encode/decode: \(error)")
    }
}

test("decoder tolerates missing fields (legacy plugin)") {
    // Plugins before forceExpand didn't write the key.
    let json = #"{"state":"working","tool":"Edit","startedAt":42}"#
    do {
        let s = try JSONDecoder().decode(StateFile.self, from: Data(json.utf8))
        try eq(s.state, .working)
        try eq(s.tool, "Edit")
        try eq(s.startedAt, 42.0)
        try eq(s.forceExpand, false, "forceExpand defaults to false when absent")
    } catch {
        throw AssertionFailure(message: "decode: \(error)")
    }
}

test("decoder tolerates unknown extra fields") {
    let json = #"{"state":"idle","tool":"foo","startedAt":1.0,"forceExpand":false,"futureField":42,"nested":{"x":1}}"#
    do {
        let s = try JSONDecoder().decode(StateFile.self, from: Data(json.utf8))
        try eq(s.state, .idle)
        try eq(s.tool, "foo")
    } catch {
        throw AssertionFailure(message: "decode: \(error)")
    }
}

test("decoder tolerates corrupt field types") {
    // tool wrong type, state wrong type — both should fall through
    // to their defaults instead of throwing.
    let json = #"{"state":"bogus","tool":42,"startedAt":"x","forceExpand":"y"}"#
    do {
        let s = try JSONDecoder().decode(StateFile.self, from: Data(json.utf8))
        try eq(s.state, .idle, "unknown state → idle")
        try eq(s.tool, "",     "non-string tool → empty")
        try eq(s.startedAt, 0, "non-numeric startedAt → 0")
        try eq(s.forceExpand, false, "non-bool forceExpand → false")
    } catch {
        throw AssertionFailure(message: "decode: \(error)")
    }
}

test("IslandState enum round-trips through JSON") {
    for s in [IslandState.idle, .thinking, .working, .waiting, .done, .error] {
        do {
            let data = try JSONEncoder().encode(s)
            let d = try JSONDecoder().decode(IslandState.self, from: data)
            try eq(d, s)
        } catch {
            throw AssertionFailure(message: "\(s): \(error)")
        }
    }
}

test("IslandState raw values match what the JS plugin emits") {
    try eq(IslandState.idle.rawValue,     "idle")
    try eq(IslandState.thinking.rawValue, "thinking")
    try eq(IslandState.working.rawValue,  "working")
    try eq(IslandState.waiting.rawValue,  "waiting")
    try eq(IslandState.done.rawValue,     "done")
    try eq(IslandState.error.rawValue,    "error")
}

test("plugin state file defaults to ~/.config/openisland/state.json") {
    try eq(IslandPaths.stateFile.path,
           FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/openisland/state.json").path)
}

test("IslandVisibility transitions are explicit") {
    try eq(IslandVisibility.hidden, .hidden)
    try eq(IslandVisibility.slim,   .slim)
    try eq(IslandVisibility.expanded, .expanded)
    try truthy(IslandVisibility.hidden != .expanded, "hidden != expanded")
}

test("Elapsed.format: zero startedAt → 0:00") {
    let now = Date(timeIntervalSince1970: 1_000_000)
    try eq(Elapsed.format(0, now: now), "0:00")
}

test("Elapsed.format: negative (future) startedAt clamps to 0:00") {
    let now = Date(timeIntervalSince1970: 1_000_000)
    let future = now.addingTimeInterval(60).timeIntervalSince1970
    try eq(Elapsed.format(future, now: now), "0:00")
}

test("Elapsed.format: 2:05") {
    let now = Date(timeIntervalSince1970: 1_000_000)
    let started = now.addingTimeInterval(-125).timeIntervalSince1970
    try eq(Elapsed.format(started, now: now), "2:05")
}

test("Elapsed.format: long duration 59:07") {
    let now = Date(timeIntervalSince1970: 1_000_000)
    let started = now.addingTimeInterval(-(59 * 60 + 7)).timeIntervalSince1970
    try eq(Elapsed.format(started, now: now), "59:07")
}

test("StateStore.read on missing file returns .empty") {
    let tmp = FileManager.default.temporaryDirectory
        .appendingPathComponent("open-island-test-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: tmp) }
    try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
    let prior = ProcessInfo.processInfo.environment["ISLAND_STATE_DIR"]
    setenv("ISLAND_STATE_DIR", tmp.path, 1)
    defer {
        if let p = prior { setenv("ISLAND_STATE_DIR", p, 1) } else { unsetenv("ISLAND_STATE_DIR") }
    }
    try eq(StateStore.read(), .empty)
}

test("StateStore.read round-trips a freshly written file") {
    let tmp = FileManager.default.temporaryDirectory
        .appendingPathComponent("open-island-test-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: tmp) }
    try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
    let prior = ProcessInfo.processInfo.environment["ISLAND_STATE_DIR"]
    setenv("ISLAND_STATE_DIR", tmp.path, 1)
    defer {
        if let p = prior { setenv("ISLAND_STATE_DIR", p, 1) } else { unsetenv("ISLAND_STATE_DIR") }
    }
    let written = StateFile(state: .waiting, tool: "permission", startedAt: 42, forceExpand: true)
    let data = try JSONEncoder().encode(written)
    try data.write(to: IslandPaths.stateFile, options: .atomic)
    try eq(StateStore.read(), written)
}

// MARK: - AppConfig

test("AppConfig.default has sensible values") {
    let cfg = AppConfig.default
    try eq(cfg.pollIntervalMs, 500)
    try eq(cfg.sounds.enabled, true)
    try eq(cfg.sounds.attention, "Pop")
    try eq(cfg.sounds.done, "Glass")
    try eq(cfg.sounds.error, "Basso")
    try eq(cfg.sounds.permission, "Submarine")
    try eq(cfg.sounds.minDurationSec, 0)
    try eq(cfg.autoQuitSeconds, 60)
    try eq(cfg.launchGraceSeconds, 5)
    try eq(cfg.expandedCardWidth, 340)
    try eq(cfg.showPermissionButtons, true)
    try eq(cfg.soundOnPermission, true)
}

test("AppConfig.load on missing file returns defaults") {
    let tmp = FileManager.default.temporaryDirectory
        .appendingPathComponent("open-island-cfg-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: tmp) }
    try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
    let prior = ProcessInfo.processInfo.environment["ISLAND_STATE_DIR"]
    setenv("ISLAND_STATE_DIR", tmp.path, 1)
    defer {
        if let p = prior { setenv("ISLAND_STATE_DIR", p, 1) } else { unsetenv("ISLAND_STATE_DIR") }
    }
    try eq(AppConfig.load(), .default)
}

test("AppConfig.load round-trips a written file") {
    let tmp = FileManager.default.temporaryDirectory
        .appendingPathComponent("open-island-cfg-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: tmp) }
    try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
    let prior = ProcessInfo.processInfo.environment["ISLAND_STATE_DIR"]
    setenv("ISLAND_STATE_DIR", tmp.path, 1)
    defer {
        if let p = prior { setenv("ISLAND_STATE_DIR", p, 1) } else { unsetenv("ISLAND_STATE_DIR") }
    }
    let custom = AppConfig(
        pollIntervalMs: 250,
        sounds: .init(enabled: false, attention: "Tink", done: "Ping", error: "Funk", permission: "Hero"),
        autoQuitSeconds: 30,
        launchGraceSeconds: 10,
        expandedCardWidth: 280,
        showPermissionButtons: false,
        soundOnPermission: false
    )
    let data = try JSONEncoder().encode(custom)
    try data.write(to: IslandPaths.configFile, options: .atomic)
    try eq(AppConfig.load(), custom)
}

test("AppConfig.load tolerates partial config (only some fields)") {
    let tmp = FileManager.default.temporaryDirectory
        .appendingPathComponent("open-island-cfg-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: tmp) }
    try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
    let prior = ProcessInfo.processInfo.environment["ISLAND_STATE_DIR"]
    setenv("ISLAND_STATE_DIR", tmp.path, 1)
    defer {
        if let p = prior { setenv("ISLAND_STATE_DIR", p, 1) } else { unsetenv("ISLAND_STATE_DIR") }
    }
    // Only override poll interval — everything else must keep its default.
    let partial = #"{"pollIntervalMs": 1000}"#
    try Data(partial.utf8).write(to: IslandPaths.configFile, options: .atomic)
    let cfg = AppConfig.load()
    try eq(cfg.pollIntervalMs, 1000)
    try eq(cfg.sounds.enabled, AppConfig.default.sounds.enabled)
    try eq(cfg.autoQuitSeconds, AppConfig.default.autoQuitSeconds)
}

test("AppConfig.load tolerates corrupt JSON → defaults") {
    let tmp = FileManager.default.temporaryDirectory
        .appendingPathComponent("open-island-cfg-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: tmp) }
    try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
    let prior = ProcessInfo.processInfo.environment["ISLAND_STATE_DIR"]
    setenv("ISLAND_STATE_DIR", tmp.path, 1)
    defer {
        if let p = prior { setenv("ISLAND_STATE_DIR", p, 1) } else { unsetenv("ISLAND_STATE_DIR") }
    }
    try Data("{not json".utf8).write(to: IslandPaths.configFile, options: .atomic)
    try eq(AppConfig.load(), .default)
}

test("IslandPaths.configFile lives next to state.json") {
    try eq(IslandPaths.configFile.path,
           FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/openisland/config.json").path)
}

test("IslandPaths.replyFile lives in the support dir") {
    try truthy(IslandPaths.replyFile.path
        .contains(".config/openisland/permission.replied.json"))
}

// MARK: - New fields (todos + pendingPermission)

test("StateFile round-trips todos and pendingPermission") {
    let original = StateFile(
        state: .waiting,
        tool: "permission",
        label: "Bash",
        startedAt: 100,
        forceExpand: true,
        history: [],
        todos: [
            TodoItem(content: "Ship open-island 2.0", status: .in_progress, priority: "high"),
            TodoItem(content: "Fix notch positioning", status: .completed,  priority: "normal"),
            TodoItem(content: "Add permission buttons", status: .pending, priority: "high"),
        ],
        pendingPermission: PendingPermission(
            id: "abc-123",
            tool: "Bash",
            label: "swift test"
        )
    )
    do {
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(StateFile.self, from: data)
        try eq(decoded.todos.count, 3)
        try eq(decoded.todos[0].content, "Ship open-island 2.0")
        try eq(decoded.todos[0].status, .in_progress)
        try eq(decoded.todos[1].status, .completed)
        try eq(decoded.pendingPermission?.id, "abc-123")
        try eq(decoded.pendingPermission?.tool, "Bash")
    } catch {
        throw AssertionFailure(message: "todos+permission round-trip: \(error)")
    }
}

test("StateFile decoder tolerates missing todos / pendingPermission") {
    let json = #"{"state":"idle","tool":"","startedAt":0,"forceExpand":false,"history":[]}"#
    do {
        let s = try JSONDecoder().decode(StateFile.self, from: Data(json.utf8))
        try eq(s.todos.count, 0, "missing todos → empty")
        try truthy(s.pendingPermission == nil, "missing permission → nil")
    } catch {
        throw AssertionFailure(message: "decode: \(error)")
    }
}

test("todoSummary returns nil on empty list") {
    try truthy(StateFile.empty.todoSummary == nil)
}

test("todoSummary counts completed items") {
    let todos = [
        TodoItem(content: "a", status: .completed),
        TodoItem(content: "b", status: .completed),
        TodoItem(content: "c", status: .in_progress),
        TodoItem(content: "d", status: .pending),
    ]
    let s = StateFile(todos: todos)
    try eq(s.todoSummary?.done, 2)
    try eq(s.todoSummary?.total, 4)
}

test("isIdle is false when pendingPermission is set") {
    let pending = PendingPermission(id: "x", tool: "Bash", label: "test")
    let s = StateFile(state: .idle, tool: "", label: "", pendingPermission: pending)
    try falsy(s.isIdle, "pending permission must keep the pill visible")
}

test("PendingPermission round-trips through JSON") {
    let original = PendingPermission(id: "perm-1", tool: "Edit", label: "main.swift")
    do {
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(PendingPermission.self, from: data)
        try eq(decoded, original)
    } catch {
        throw AssertionFailure(message: "permission round-trip: \(error)")
    }
}

test("PermissionReply responses match expected constants") {
    try eq(PermissionReply.responseAllow, "allow")
    try eq(PermissionReply.responseDeny, "deny")
    try eq(PermissionReply.responseAlways, "always")
}

test("permission review details survive decoding") {
    let json = #"{"id":"x","tool":"shell","label":"short","details":"full command END","canApprove":true}"#
    let pending = try JSONDecoder().decode(PendingPermission.self, from: Data(json.utf8))
    let encoded = try JSONEncoder().encode(pending)
    let object = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
    try eq(object["details"] as? String, "full command END")
    try eq(object["canApprove"] as? Bool, true)
}

test("expired v2 permission state is hidden") {
    let json = #"{"state":"waiting","expiresAt":1,"pendingPermission":{"id":"old","tool":"shell","label":"old","details":"old","canApprove":true}}"#
    let state = try JSONDecoder().decode(StateFile.self, from: Data(json.utf8))
    try truthy(state.isExpired, "expired state must not offer permission controls")
}

// MARK: - summary ---------------------------------------------------------

print("\n\(passed) passed, \(failed) failed")
exit(failed > 0 ? 1 : 0)
