import Foundation

// MARK: - Public state model
//
// Kept tiny on purpose — this is the only thing the SwiftUI layer and the
// plugin agree on. Adding new fields here is a breaking change for both
// sides, so prefer adding helper methods to existing fields.

// MARK: - Enums

/// What the agent is currently doing. Raw values are part of the
/// on-the-wire contract — the opencode plugin writes them literally.
public enum IslandState: String, Codable, Sendable {
	case idle
	case thinking
	case working
	case waiting
	case done
	case error
}

/// Status of a single todo entry reported by the opencode plugin.
public enum TodoStatus: String, Codable, Sendable {
	case pending
	case in_progress
	case completed
	case cancelled
}

/// What the UI should be doing right now. Decoupled from `IslandState`
/// because "the user clicked" and "the agent is thinking" are different
/// signals that both want to influence the pill.
public enum IslandVisibility: Equatable {
	/// No session — the pill is hidden inside the notch.
	case hidden
	/// Slim bar is showing.
	case slim
	/// Pill is expanded (user clicked, or auto-opened by a permission request).
	case expanded
}

// MARK: - Records

/// One recent tool invocation. The plugin appends to the history list
/// on every `tool.execute.after`; the app shows them in the drop-down
/// card. Decoupled from the current `StateFile` so a history row can be
/// for a tool other than the one currently running.
public struct HistoryEntry: Codable, Sendable, Equatable {
	/// Tool name (e.g. "Edit", "Bash", "Read").
	public var tool: String
	/// Free-form label — file path for Edit/Read, command for Bash, etc.
	public var label: String
	/// Unix seconds when this tool call started.
	public var startedAt: Double
	/// Duration in seconds, when known. Plugin writes 0 for in-flight calls
	/// and patches it on `tool.execute.after`.
	public var duration: Double

	public init(tool: String, label: String, startedAt: Double, duration: Double = 0) {
		self.tool = tool
		self.label = label
		self.startedAt = startedAt
		self.duration = duration
	}


}

/// A pending permission request — the plugin writes this when
/// `permission.asked` fires. The app shows Approve / Deny buttons and
/// resolves the request by writing back to `permission.replied.json`;
/// the plugin reads that file, calls opencode's reply API, and clears
/// the pending entry from `state.json`.
public struct PendingPermission: Codable, Sendable, Equatable {
	/// Stable ID — the plugin generates it from the permission request.
	public var id: String
	/// Human-readable label ("Run bash", "Edit main.swift"…).
	public var tool: String
	/// Free-form context — file path, command, etc.
	public var label: String
	public var details: String
	public var canApprove: Bool
	public init(id: String, tool: String, label: String, details: String = "", canApprove: Bool = false) {
		self.id = id
		self.tool = tool
		self.label = label
		self.details = details
		self.canApprove = canApprove
	}

	private enum CodingKeys: String, CodingKey {
		case id, tool, label, details, canApprove
	}

	/// Tolerant decoder — ignores unknown keys (e.g. `sessionID`,
	/// `requestedAt` written by older plugin versions).
	public init(from decoder: Decoder) throws {
		let c = try decoder.container(keyedBy: CodingKeys.self)
		self.id    = (try? c.decode(String.self, forKey: .id))    ?? ""
		self.tool  = (try? c.decode(String.self, forKey: .tool))  ?? ""
		self.label = (try? c.decode(String.self, forKey: .label)) ?? ""
		self.details = (try? c.decode(String.self, forKey: .details)) ?? ""
		self.canApprove = (try? c.decode(Bool.self, forKey: .canApprove)) ?? false
	}
}

/// One todo item reported by opencode's `todo.updated` event. Reflected
/// in the expanded card as a compact progress strip ("3 of 7 done").
public struct TodoItem: Codable, Sendable, Equatable {
	public var content: String
	public var status: TodoStatus
	public var priority: String

	public init(content: String, status: TodoStatus, priority: String = "normal") {
		self.content = content
		self.status = status
		self.priority = priority
	}
}

// MARK: - StateFile

/// One snapshot of the agent + display state, written by the plugin,
/// read by the app. Either side can be older than the other.
public struct StateFile: Codable, Sendable, Equatable {
	public var state: IslandState
	public var tool: String
	public var label: String
	public var startedAt: Double
	public var forceExpand: Bool
	/// Last N tool calls, newest first. App displays this in the
	/// drop-down card. Plugin caps at ~10.
	public var history: [HistoryEntry]
	/// Most-recent todo list from opencode's `todo.updated` event, when
	/// available. Drives the progress strip in the expanded card.
	public var todos: [TodoItem]
	/// When the agent is waiting on user approval, this describes the
	/// pending permission so the app can show Approve / Deny buttons.
	public var pendingPermission: PendingPermission?
	/// Optional liveness deadline supplied by the OpenCode 2 adapter.
	public var expiresAt: Double?

	public init(
		state: IslandState = .idle,
		tool: String = "",
		label: String = "",
		startedAt: Double = 0,
		forceExpand: Bool = false,
		history: [HistoryEntry] = [],
		todos: [TodoItem] = [],
		pendingPermission: PendingPermission? = nil,
		expiresAt: Double? = nil
	) {
		self.state = state
		self.tool = tool
		self.label = label
		self.startedAt = startedAt
		self.forceExpand = forceExpand
		self.history = history
		self.todos = todos
		self.pendingPermission = pendingPermission
		self.expiresAt = expiresAt
	}

	public static let empty = StateFile()

	/// Initial-empty fallthrough used when the file is missing/corrupt.
	public init(from decoder: Decoder) throws {
		let c = try decoder.container(keyedBy: CodingKeys.self)
		self.state       = (try? c.decode(IslandState.self, forKey: .state)) ?? .idle
		self.tool        = (try? c.decode(String.self,    forKey: .tool))  ?? ""
		self.label       = (try? c.decode(String.self,    forKey: .label)) ?? ""
		self.startedAt   = (try? c.decode(Double.self,    forKey: .startedAt)) ?? 0
		// Plugin versions prior to forceExpand simply didn't write this
		// field; treat its absence as "do not auto-expand".
		self.forceExpand = (try? c.decode(Bool.self,      forKey: .forceExpand)) ?? false
		self.history     = (try? c.decode([HistoryEntry].self, forKey: .history)) ?? []
		self.todos       = (try? c.decode([TodoItem].self,    forKey: .todos))   ?? []
		self.pendingPermission = try? c.decode(PendingPermission.self, forKey: .pendingPermission)
		self.expiresAt = try? c.decode(Double.self, forKey: .expiresAt)
	}

	public var isExpired: Bool {
		guard let expiresAt else { return false }
		return Date().timeIntervalSince1970 > expiresAt
	}

	public var isActive: Bool {
		switch state {
		case .thinking, .working, .waiting: return true
		case .idle, .done, .error:          return false
		}
	}

	/// True when there's nothing to show — idle with no tool. Drives
	/// the "no state file or finished session → hide pill" decision in
	/// the app controller.
	public var isIdle: Bool {
		state == .idle && tool.isEmpty && pendingPermission == nil
	}

	/// Display label for the slim pill — uses `label` if set, otherwise
	/// falls back to the tool name, otherwise a generic state word.
	public var pillLabel: String {
		if !label.isEmpty { return label }
		if !tool.isEmpty  { return tool }
		switch state {
		case .idle:      return "Idle"
		case .thinking:  return "Thinking…"
		case .working:   return "Working…"
		case .waiting:   return "Waiting…"
		case .done:      return "Done"
		case .error:     return "Error"
		}
	}

	/// Progress summary for the expanded card, e.g. "3 / 7" or nil.
	public var todoSummary: (done: Int, total: Int)? {
		if todos.isEmpty { return nil }
		return (todos.filter { $0.status == .completed }.count, todos.count)
	}
}

// MARK: - Disk layout

/// All on-disk locations in one place so install + uninstall + tests agree.
public enum IslandPaths {
	/// `~/.config/openisland` — both plugin and app use this.
	/// `ISLAND_STATE_DIR` overrides for tests / portable installs.
	/// `XDG_CONFIG_HOME` overrides the `~/.config` base (matches plugin).
	public static var supportDir: URL {
		if let p = ProcessInfo.processInfo.environment["ISLAND_STATE_DIR"], !p.isEmpty {
			return URL(fileURLWithPath: p, isDirectory: true)
		}
		if let xdg = ProcessInfo.processInfo.environment["XDG_CONFIG_HOME"], !xdg.isEmpty {
			return URL(fileURLWithPath: xdg, isDirectory: true)
				.appendingPathComponent("openisland", isDirectory: true)
		}
		return FileManager.default.homeDirectoryForCurrentUser
			.appendingPathComponent(".config/openisland", isDirectory: true)
	}

	public static var stateFile:   URL { supportDir.appendingPathComponent("state.json") }
	public static var pidFile:     URL { supportDir.appendingPathComponent("app.pid") }
	public static var configFile:  URL { supportDir.appendingPathComponent("config.json") }
	/// App → plugin: user clicked Approve / Deny. Plugin reads, deletes.
	public static var replyFile:   URL { supportDir.appendingPathComponent("permission.replied.json") }

	/// Prepare the dedicated default directory, or verify a custom one without
	/// changing its permissions. Reject a final-component symlink.
	public static func prepareSupportDirectory() throws {
		let fm = FileManager.default
		let dir = supportDir
		try fm.createDirectory(at: dir, withIntermediateDirectories: true,
			attributes: [.posixPermissions: 0o700])
		let attrs = try fm.attributesOfItem(atPath: dir.path)
		guard attrs[.type] as? FileAttributeType == .typeDirectory else {
			throw NSError(domain: "OpenIsland", code: 1, userInfo: [NSLocalizedDescriptionKey: "State directory must be a private directory, not a symlink."])
		}
		let mode = (attrs[.posixPermissions] as? NSNumber)?.intValue ?? 0o777
		let custom = !(ProcessInfo.processInfo.environment["ISLAND_STATE_DIR"] ?? "").isEmpty
		if custom && (mode & 0o077) != 0 {
			throw NSError(domain: "OpenIsland", code: 2, userInfo: [NSLocalizedDescriptionKey: "Custom state directory must be private (mode 700)."])
		}
		if !custom { try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path) }
	}
}

/// Read-only `state.json` access for the app (the plugin is the writer).
public enum StateStore {
	public static func read() -> StateFile {
		guard let data = try? Data(contentsOf: IslandPaths.stateFile),
			  let file = try? JSONDecoder().decode(StateFile.self, from: data)
		else { return .empty }
		if file.isExpired { return .empty }
		return file
	}
}

// MARK: - User configuration

/// Optional user-facing knobs. Written by the user (or scripts), read by
/// the app. Missing file → all defaults. Missing fields → per-field defaults.
public struct AppConfig: Codable, Sendable, Equatable {
	public var pollIntervalMs: Int
	public var sounds: Sounds
	public var autoQuitSeconds: Int
	public var launchGraceSeconds: Int
	/// Expanded card width in points.
	public var expandedCardWidth: Int
	/// When true, Approve / Deny buttons show in the expanded card while a
	/// permission is pending.
	public var showPermissionButtons: Bool
	/// When true, emit a sound when permissions are asked. Otherwise silent.
	public var soundOnPermission: Bool

	public struct Sounds: Codable, Sendable, Equatable {
		public var enabled: Bool
		public var attention: String
		public var done: String
		public var error: String
		public var permission: String
		/// Only play the `done` sound when the task lasted at least this
		/// many seconds. Avoids beeping on every short task.
		public var minDurationSec: Int

		public init(
			enabled: Bool = true,
			attention: String = "Pop",
			done: String = "Glass",
			error: String = "Basso",
			permission: String = "Submarine",
			minDurationSec: Int = 0
		) {
			self.enabled = enabled
			self.attention = attention
			self.done = done
			self.error = error
			self.permission = permission
			self.minDurationSec = minDurationSec
		}
	}

	public init(
		pollIntervalMs: Int = 500,
		sounds: Sounds = .init(),
		autoQuitSeconds: Int = 60,
		launchGraceSeconds: Int = 5,
		expandedCardWidth: Int = 340,
		showPermissionButtons: Bool = true,
		soundOnPermission: Bool = true
	) {
		self.pollIntervalMs = pollIntervalMs
		self.sounds = sounds
		self.autoQuitSeconds = autoQuitSeconds
		self.launchGraceSeconds = launchGraceSeconds
		self.expandedCardWidth = expandedCardWidth
		self.showPermissionButtons = showPermissionButtons
		self.soundOnPermission = soundOnPermission
	}

	public static let `default` = AppConfig()

	public static func load() -> AppConfig {
		guard let data = try? Data(contentsOf: IslandPaths.configFile),
			  let cfg = try? AppConfig.from(data)
		else { return .default }
		return cfg
	}

	/// Decoder that falls back to per-field defaults when keys are
	/// missing — same shape as `StateFile`'s tolerant decoder, so users
	/// can ship a one-field config without breaking everything else.
	fileprivate static func from(_ data: Data) throws -> AppConfig {
		let dec = JSONDecoder()
		guard let raw = try? dec.decode([String: AnyCodableValue].self, from: data) else {
			throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "not an object"))
		}
		let poll    = (raw["pollIntervalMs"]?.intValue).map { Int($0) } ?? Self.default.pollIntervalMs
		let autoQ   = (raw["autoQuitSeconds"]?.intValue).map { Int($0) } ?? Self.default.autoQuitSeconds
		let grace   = (raw["launchGraceSeconds"]?.intValue).map { Int($0) } ?? Self.default.launchGraceSeconds
		let cardW   = (raw["expandedCardWidth"]?.intValue).map { Int($0) } ?? Self.default.expandedCardWidth
		let showBt  = raw["showPermissionButtons"]?.boolValue ?? Self.default.showPermissionButtons
		let sndPerm = raw["soundOnPermission"]?.boolValue ?? Self.default.soundOnPermission

		var sounds = Self.default.sounds
		if let s = raw["sounds"]?.objectValue {
			if let v = s["enabled"]?.boolValue        { sounds.enabled = v }
			if let v = s["attention"]?.stringValue    { sounds.attention = v }
			if let v = s["done"]?.stringValue        { sounds.done = v }
			if let v = s["error"]?.stringValue       { sounds.error = v }
			if let v = s["permission"]?.stringValue  { sounds.permission = v }
			if let v = s["minDurationSec"]?.intValue { sounds.minDurationSec = Int(v) }
		}
		return AppConfig(
			pollIntervalMs: poll,
			sounds: sounds,
			autoQuitSeconds: autoQ,
			launchGraceSeconds: grace,
			expandedCardWidth: cardW,
			showPermissionButtons: showBt,
			soundOnPermission: sndPerm
		)
	}
}

// MARK: - Permission reply flow

/// Written by the app when the user taps Approve / Deny in the expanded
/// card. The plugin reads it inside its `permission.asked` listener, calls
/// opencode's reply API, and deletes the file once handled.
public struct PermissionReply: Codable, Sendable {
	public var id: String
	public var response: String   // "allow" | "deny" | "always"
	public var timestamp: Double

	public init(id: String, response: String, timestamp: Double = Date().timeIntervalSince1970) {
		self.id = id
		self.response = response
		self.timestamp = timestamp
	}

	public static let responseAllow  = "allow"
	public static let responseDeny   = "deny"
	public static let responseAlways = "always"
}

// MARK: - minimal AnyCodable for tolerant config decoding

/// Hand-rolled type-erased JSON value so we can decode `AppConfig` with
/// per-field fallbacks without losing type info. Tiny and only used
/// inside `AppConfig.from(_:)` — if it grows, swap in a real AnyCodable
/// library.
fileprivate enum AnyCodableValue {
	case string(String), int(Int), bool(Bool), object([String: AnyCodableValue]), null

	var stringValue: String? { if case .string(let s) = self { return s } else { return nil } }
	var intValue:    Int?    { if case .int(let i)    = self { return i } else { return nil } }
	var boolValue:   Bool?   { if case .bool(let b)   = self { return b } else { return nil } }
	var objectValue: [String: AnyCodableValue]? {
		if case .object(let o) = self { return o } else { return nil } }
}

extension AnyCodableValue: Decodable {
	init(from decoder: Decoder) throws {
		let c = try decoder.singleValueContainer()
		if c.decodeNil() { self = .null; return }
		if let v = try? c.decode(Bool.self)   { self = .bool(v);   return }
		if let v = try? c.decode(Int.self)    { self = .int(v);    return }
		if let v = try? c.decode(String.self) { self = .string(v); return }
		if let v = try? c.decode([String: AnyCodableValue].self) { self = .object(v); return }
		self = .null
	}
}
