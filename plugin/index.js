/**
 * OpenIsland plugin for opencode.
 *
 * Emits a small JSON file describing what the agent is doing so the
 * OpenIsland macOS app can show it in the notch / menu bar.
 *
 * - Pure filesystem IPC (~/.config/openisland/state.json), so the
 *   native app needs no socket/IPC stack and survives gracefully when
 *   opencode isn't running.
 * - Atomic writes (tmp + rename) so a partial read never produces a
 *   corrupt JSON payload.
 * - Maintains a rolling history of the last N tool calls so the
 *   drop-down card can show a recent-activity log.
 * - Honours app → plugin permission replies by polling
 *   permission.replied.json and forwarding them to opencode via the
 *   SDK client.
 *
 * Compatibility: opencode ≥ 1.17 (uses the @opencode-ai/plugin SDK).
 *
 * Permission flow:
 *   1. opencode raises `permission.asked`. Plugin writes
 *      `state.json` with `pendingPermission` + `forceExpand=true`.
 *   2. The user taps Approve / Deny in the OpenIsland expanded card.
 *      App writes `permission.replied.json` with `{id, response}`.
 *   3. Plugin's `permission.replied` watcher picks up the file, calls
 *      `client.permission.reply({requestID, response})`, then deletes
 *      the file.
 *   4. opencode fires `permission.replied`, plugin clears
 *      `pendingPermission` from `state.json`.
 */

import { chmodSync, lstatSync, mkdirSync, readFileSync, renameSync, writeFileSync, existsSync, unlinkSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";

// Where we keep state.json. Override with ISLAND_STATE_DIR for tests.
function stateDir() {
	const env = process.env.ISLAND_STATE_DIR;
	if (env) return env;
	const xdg = process.env.XDG_CONFIG_HOME;
	if (xdg) return join(xdg, "openisland");
	return join(homedir(), ".config", "openisland");
}

const STATE_DIR = stateDir();
const STATE_FILE = join(STATE_DIR, "state.json");
const REPLY_FILE = join(STATE_DIR, "permission.replied.json");

// How many recent tool calls to keep in the history log.
const HISTORY_LIMIT = 10;

// Cap how long any human-readable label can be. The pill has finite width;
// anything longer gets elided. Centralised so we can tune once.
const MAX_LABEL = 80;

// Active-tool tracking: when a tool.execute.before fires we open a
// "pending" entry keyed by callID; when .after fires we patch its
// duration. This way the history shows accurate "tool X took 4s" rows
// even though before/after are separate events.
const pending = new Map(); // callID → { tool, label, startedAt }

// In-memory mirror of the last known state so we can update history
// without re-reading the file. Keeps plugin writes O(1).
let lastKnownState = null;

// opencode SDK client — set in the plugin entry, used for permission
// reply forwarding and structured logging.
let _client = null;

function nowSec() {
	return Date.now() / 1000;
}

function readStateSafe() {
	try {
		const raw = readFileSync(STATE_FILE, "utf-8");
		const parsed = JSON.parse(raw);
		// Basic shape — only keep fields the app understands.
		return {
			state:       typeof parsed.state === "string" ? parsed.state : "idle",
			tool:        typeof parsed.tool === "string" ? parsed.tool : "",
			label:       typeof parsed.label === "string" ? parsed.label : "",
			startedAt:   typeof parsed.startedAt === "number" ? parsed.startedAt : 0,
			forceExpand: Boolean(parsed.forceExpand),
			history:     Array.isArray(parsed.history) ? parsed.history : [],
			todos:       Array.isArray(parsed.todos) ? parsed.todos : [],
			pendingPermission: (parsed.pendingPermission && typeof parsed.pendingPermission === "object")
				? {
					id:          String(parsed.pendingPermission.id || ""),
					tool:        String(parsed.pendingPermission.tool || ""),
					label:       String(parsed.pendingPermission.label || ""),
					sessionID:   String(parsed.pendingPermission.sessionID || ""),
					requestedAt: String(parsed.pendingPermission.requestedAt || ""),
				} : null,
		};
	} catch {
		return null;
	}
}

function write(payload) {
	mkdirSync(STATE_DIR, { recursive: true, mode: 0o700 });
	const stat = lstatSync(STATE_DIR);
	if (!stat.isDirectory() || stat.isSymbolicLink()) throw new Error("OpenIsland state directory must be private and not a symlink");
	if (process.env.ISLAND_STATE_DIR && (stat.mode & 0o077)) throw new Error("Custom OpenIsland state directory must be private (mode 700)");
	if (!process.env.ISLAND_STATE_DIR) chmodSync(STATE_DIR, 0o700);
	const data = JSON.stringify({ ...payload, updatedAt: nowSec() });
	const tmp = `${STATE_FILE}.tmp.${process.pid}`;
	writeFileSync(tmp, data, { encoding: "utf-8", mode: 0o600 });
	chmodSync(tmp, 0o600);
	try {
		renameSync(tmp, STATE_FILE);
	} catch {
		// EXDEV — fall back to direct write.
		writeFileSync(STATE_FILE, data, { encoding: "utf-8", mode: 0o600 });
		chmodSync(STATE_FILE, 0o600);
	}
	lastKnownState = { ...payload, updatedAt: nowSec() };
}

function writeMerged(patch) {
	const cur = loadOrInit();
	write({ ...cur, ...patch });
}

function clear() {
	const empty = {
		state: "idle",
		tool: "",
		label: "",
		startedAt: 0,
		forceExpand: false,
		history: [],
		todos: [],
		pendingPermission: null,
		updatedAt: nowSec(),
	};
	try { write(empty); } catch { /* best effort */ }
	lastKnownState = empty;
}

function loadOrInit() {
	if (!lastKnownState) {
		lastKnownState = readStateSafe() ?? {
			state: "idle", tool: "", label: "", startedAt: 0,
			forceExpand: false, history: [], todos: [], pendingPermission: null,
		};
	}
	return lastKnownState;
}

function truncate(s) {
	if (typeof s !== "string" || s.length === 0) return s;
	return s.length > MAX_LABEL ? `${s.slice(0, MAX_LABEL - 1)}…` : s;
}

// Shorten a file path to its last two segments for compact display.
function shortPath(file) {
	const parts = String(file).split("/").filter(Boolean);
	if (parts.length <= 2) return String(file);
	return `…/${parts.slice(-2).join("/")}`;
}

// Extract a useful human-readable label from tool input/output.
function extractLabel(tool, input, output) {
	if (!input || typeof input !== "object") return "";
	const file =
		input.filePath || input.file_path || input.path || input.notebookPath;
	const cmd = input.command || input.cmd;
	const glob = input.pattern;
	const grep = input.pattern;
	const query = input.query || input.url;
	if (file) return shortPath(file);
	if (cmd)  return truncate(cmd);
	if (glob && (tool || "").toLowerCase() === "glob") return truncate(glob);
	if (grep && (tool || "").toLowerCase() === "grep") return truncate(grep);
	if (query) return truncate(query);
	if (output && typeof output === "object" && output.title) {
		return truncate(String(output.title));
	}
	return "";
}

// Forward a permission reply from the reply file to opencode via the SDK.
// Returns true on success so the watcher can delete the file.
async function forwardPermissionReply(reply) {
	if (!_client || !_client.permission) {
		console.warn("[open-island] no SDK client available — cannot forward permission reply");
		return false;
	}
	try {
		await _client.permission.reply({
			requestID: reply.id,
			response: reply.response, // "allow" | "deny" | "always"
		});
		return true;
	} catch (e) {
		console.error(`[open-island] permission.reply failed: ${e?.message || e}`);
		return false;
	}
}

// --- Event handlers ------------------------------------------------------

function onSessionStatus(event) {
	const status = event?.properties?.status;
	if (!status || typeof status.type !== "string") return;
	const state = loadOrInit();
	switch (status.type) {
		case "busy":
			write({
				...state,
				state: "thinking",
				startedAt: nowSec(),
				forceExpand: false,
			});
			break;
		case "idle":
			clear();
			pending.clear();
			break;
		case "retry":
			write({
				...state,
				state: "error",
				tool: status.message ? truncate(status.message) : "retrying",
				label: "",
				forceExpand: false,
			});
			break;
	}
}

function onSessionError(event) {
	const err = event?.properties?.error;
	if (!err) return;
	const state = loadOrInit();
	const tool = err?.data?.message || err?.name || "error";
	write({
		...state,
		state: "error",
		tool: typeof tool === "string" ? truncate(tool) : "error",
		label: "",
		forceExpand: false,
	});
}

function onSessionCompacted(event) {
	const state = loadOrInit();
	write({
		...state,
		state: "thinking",
		tool: "compacting",
		label: "compacting context…",
		startedAt: nowSec(),
		forceExpand: false,
	});
}

function onFileEdited(event) {
	const file = event?.properties?.file;
	if (typeof file !== "string" || file.length === 0) return;
	const state = loadOrInit();
	write({
		...state,
		state: "working",
		tool: "Edit",
		label: shortPath(file),
		startedAt: nowSec(),
		forceExpand: false,
	});
}

function onToolBefore(input, output) {
	if (!input || typeof input !== "object") return;
	const tool = typeof input.tool === "string" ? input.tool : "tool";
	const label = extractLabel(tool, output?.args ?? input, null);
	const startedAt = nowSec();
	if (input.callID) {
		pending.set(input.callID, { tool, label, startedAt });
	}
	const state = loadOrInit();
	// Don't restart the elapsed counter if this is a nested call in the
	// same state — only set startedAt when we're transitioning into
	// "working" from a non-working state.
	const nextStartedAt = state.state === "working" ? state.startedAt : startedAt;
	write({
		...state,
		state: "working",
		tool,
		label,
		startedAt: nextStartedAt,
		forceExpand: false,
	});
}

function onToolAfter(input, output) {
	if (!input || typeof input !== "object") return;
	const tool = typeof input.tool === "string" ? input.tool : "tool";
	const state = loadOrInit();
	const now = nowSec();

	// Patch the pending entry's duration; append to history.
	let history = Array.isArray(state.history) ? [...state.history] : [];
	if (input.callID && pending.has(input.callID)) {
		const p = pending.get(input.callID);
		pending.delete(input.callID);
		history.unshift({
			tool: p.tool,
			label: p.label,
			startedAt: p.startedAt,
			duration: Math.max(0, Math.round((now - p.startedAt) * 100) / 100),
		});
		if (history.length > HISTORY_LIMIT) {
			history = history.slice(0, HISTORY_LIMIT);
		}
	}

	write({
		...state,
		state: "thinking",
		tool,
		label: extractLabel(tool, output?.args ?? input, null),
		startedAt: state.startedAt || now,
		forceExpand: false,
		history,
	});
}

async function onPermissionAsk(_input, output) {
	const state = loadOrInit();
	if (output?.status === "ask") {
		// Build a stable id from whatever the SDK gives us — fall back to
		// a content hash so multi-prompt workflows still match the
		// plugin's reply to the SDK call.
		const id = String(
			output?.id ?? output?.requestID ?? output?.callID
			?? `perm-${Date.now()}-${Math.random().toString(36).slice(2, 8)}`
		);
		const tool   = String(_input?.tool || "permission");
		const label  = extractLabel(tool, _input, output) || "Awaiting approval";
		const sessID = String(output?.sessionID ?? output?.sessionId ?? "");

		write({
			...state,
			state: "waiting",
			tool,
			label,
			startedAt: nowSec(),
			forceExpand: true,
			pendingPermission: {
				id,
				tool,
				label,
				sessionID: sessID,
				requestedAt: new Date().toISOString(),
			},
		});
		return;
	}
	if (output?.status === "allow" || output?.status === "deny") {
		// resolve event — clear pending permission so the bubble goes away
		write({
			...state,
			state: "thinking",
			tool: "",
			label: "",
			startedAt: state.startedAt || nowSec(),
			forceExpand: false,
			pendingPermission: null,
		});
	}
}

function onTodoUpdated(event) {
	const props = event?.properties;
	if (!props || !Array.isArray(props.todos)) return;
	const todos = props.todos.map(t => ({
		content:  String(t?.content ?? t?.text ?? ""),
		status:   String(t?.status ?? "pending"),
		priority: String(t?.priority ?? "normal"),
	}));
	writeMerged({ todos });
}

function onMessageUpdated(event) {
	const props = event?.properties;
	if (!props) return;
	const role = props.role ?? props.parts?.role;
	if (role && role !== "assistant") return; // only react to model output
	if (props.finished || props.done) {
		// Switch back to idle; tool calls will follow if needed.
		const state = loadOrInit();
		if (!state.pendingPermission && !pending.size) {
			write({ ...state, state: "idle", tool: "", label: "" });
		}
	}
}

// --- App → plugin: permission reply watcher ---------------------------
//
// Polls the reply file every 250 ms while it exists. When the app
// writes a reply, forward it to opencode, then delete the file so we
// don't process it twice.
function startReplyWatcher() {
	const tick = async () => {
		if (!existsSync(REPLY_FILE)) return;
		try {
			const raw = readFileSync(REPLY_FILE, "utf-8");
			const reply = JSON.parse(raw);
			if (!reply?.id || !reply?.response) {
				unlinkSync(REPLY_FILE);
				return;
			}
			const ok = await forwardPermissionReply(reply);
			if (ok) {
				unlinkSync(REPLY_FILE);
				log(`forwarded ${reply.response} for ${reply.id}`);
			}
		} catch (e) {
			log(`reply watcher error: ${e?.message || e}`);
		}
	};
	setInterval(tick, 250).unref?.();
}

function log(msg) {
	if (_client?.app?.log) {
		_client.app.log({
			body: { service: "open-island", level: "info", message: msg },
		}).catch(() => {});
	} else {
		console.log(`[open-island] ${msg}`);
	}
}

// --- Plugin entry ---------------------------------------------------------

export const OpenIslandPlugin = async ({ client }) => {
	_client = client ?? null;
	startReplyWatcher();

	return {
		event: async ({ event }) => {
			if (!event || typeof event.type !== "string") return;
			switch (event.type) {
				case "session.status":  onSessionStatus(event); break;
				case "session.error":   onSessionError(event); break;
				case "session.idle":    clear(); pending.clear(); break;
				case "session.compacted": onSessionCompacted(event); break;
				case "file.edited":     onFileEdited(event); break;
				case "todo.updated":    onTodoUpdated(event); break;
				case "message.updated": onMessageUpdated(event); break;
				case "permission.replied":
					// Opencode resolved a permission (via terminal or app).
					// Clear pending so the bubble disappears.
					onPermissionReplied(event);
					break;
			}
		},

		"tool.execute.before": async (input, output) => onToolBefore(input, output),
		"tool.execute.after":  async (input, output) => onToolAfter(input, output),
		"permission.ask":      async (input, output) => onPermissionAsk(input, output),
	};
};

function onPermissionReplied(event) {
	const state = loadOrInit();
	if (state.pendingPermission) {
		write({ ...state, pendingPermission: null });
	}
}

export default {
	id: "open-island",
	// Old-style PluginModule shape: { server } — backward-compatible with
	// the SDK's PluginModule shape used by opencode ≥ 1.17.
	server: OpenIslandPlugin,
	// New-style Plugin shape: { plugin } — used by future opencode versions.
	plugin: OpenIslandPlugin,
};

