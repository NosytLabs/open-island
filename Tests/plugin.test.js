#!/usr/bin/env node
/**
 * Opencode plugin tests — simulates the opencode event stream and asserts
 * that state.json ends up shaped correctly on disk.
 *
 * Usage: node Tests/plugin.test.js
 */

import {
	existsSync,
	mkdtempSync,
	readFileSync,
	rmSync,
	writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

const tmpDir = mkdtempSync(join(tmpdir(), "open-island-test-"));
process.env.ISLAND_STATE_DIR = tmpDir;

const mod = (await import("../plugin/index.js")).default;
if (typeof mod.server !== "function") {
	console.error(
		"  ✗ FAIL: plugin default export must expose `server` (PluginModule shape)",
	);
	process.exit(1);
}
const hooks = await mod.server({});
console.log(`Plugin ID: ${mod.id ?? "(none)"}`);
console.log(`Hooks registered: ${Object.keys(hooks).join(", ")}`);

const emit = (event) => hooks.event?.({ event });
// Per @opencode-ai/plugin SDK: tool.execute.before input has {tool, sessionID, callID},
// output has {args}. We let tests pass extra args via the `args` key on input
// and merge it into the output shape that the plugin actually receives.
const before = (input) => hooks["tool.execute.before"]?.(
	{ tool: input.tool, sessionID: input.sessionID, callID: input.callID },
	{ args: input.args || {} }
);
const after = (input) => hooks["tool.execute.after"]?.(
	{ tool: input.tool, sessionID: input.sessionID, callID: input.callID, args: input.args || {} },
	{
		title: input.title || "",
		output: input.output || "",
		metadata: {},
	}
);
const ask = (input, o) => hooks["permission.ask"]?.(input, o);

let failed = 0;
function assert(cond, msg) {
	if (cond) console.log(`  ✓ ${msg}`);
	else {
		console.error(`  ✗ FAIL: ${msg}`);
		failed++;
	}
}
const readState = () => {
	const p = join(tmpDir, "state.json");
	if (!existsSync(p)) return null;
	return JSON.parse(readFileSync(p, "utf-8"));
};

console.log("\nPlugin Tests");
console.log("============");

// 1. session.status:busy → thinking
await emit({
	type: "session.status",
	properties: { sessionID: "s1", status: { type: "busy" } },
});
assert(readState()?.state === "thinking", "session.status:busy → thinking");

// 2. tool.execute.before → working, with label
await before({
	tool: "Edit",
	sessionID: "s1",
	callID: "c1",
	args: { filePath: "/Users/me/Code/open-island/Sources/OpenIsland/main.swift" },
});
let s = readState();
assert(s?.state === "working", "tool.execute.before → working");
assert(s?.tool === "Edit", "tool name === 'Edit'");
assert(s?.label === "…/OpenIsland/main.swift", "label shortens file paths");

// 3. tool.execute.after → thinking, history entry appended
await after({
	tool: "Edit",
	sessionID: "s1",
	callID: "c1",
	args: { filePath: "/Users/me/Code/open-island/Sources/OpenIsland/main.swift" },
});
s = readState();
assert(s?.state === "thinking", "tool.execute.after → thinking");
assert(Array.isArray(s?.history), "history is an array");
assert(s?.history?.length === 1, "history has 1 entry after first tool call");
assert(s?.history?.[0]?.tool === "Edit", "history entry has tool name");
assert(s?.history?.[0]?.label === "…/OpenIsland/main.swift", "history entry has label");
assert(s?.history?.[0]?.duration >= 0, "history entry has non-negative duration");

// 4. permission.ask:ask → waiting, forceExpand=true
await ask({ sessionID: "s1", permissionID: "p1" }, { status: "ask" });
s = readState();
assert(s?.state === "waiting", "permission.ask → waiting");
assert(s?.forceExpand === true, "permission.ask sets forceExpand=true");

// 5. permission.ask:allow → thinking, forceExpand reset
await ask({ sessionID: "s1", permissionID: "p1" }, { status: "allow" });
s = readState();
assert(s?.state !== "waiting", "permission.ask:allow clears waiting");
assert(s?.forceExpand !== true, "forceExpand cleared after allow");

// 6. session.status:idle → idle
await emit({
	type: "session.status",
	properties: { sessionID: "s1", status: { type: "idle" } },
});
assert(readState()?.state === "idle", "session.status:idle → idle");

// 7. session.error → error, uses err.data.message
await emit({
	type: "session.error",
	properties: {
		sessionID: "s1",
		error: {
			name: "ProviderAuthError",
			data: { providerID: "anthropic", message: "Invalid API key" },
		},
	},
});
s = readState();
assert(s?.state === "error", "session.error → error");
assert(s?.tool === "Invalid API key", "session.error uses err.data.message");

// 8. session.status:retry → error
await emit({
	type: "session.status",
	properties: {
		sessionID: "s1",
		status: { type: "retry", attempt: 2, message: "rate limited", next: 5 },
	},
});
s = readState();
assert(s?.state === "error", "session.status:retry → error");
assert(s?.tool === "rate limited", "session.status:retry uses status.message");

// 9. session.compacted → thinking with "compacting" label
await emit({ type: "session.compacted", properties: { sessionID: "s1" } });
s = readState();
assert(s?.state === "thinking", "session.compacted → thinking");
assert(s?.tool === "compacting", "session.compacted sets compacting tool");

// 10. rapid tool sequencing — history grows then caps
await before({ tool: "Bash", sessionID: "s1", callID: "b1", args: { command: "ls -la" } });
await after({  tool: "Bash", sessionID: "s1", callID: "b1", args: { command: "ls -la" } });
await before({ tool: "Read", sessionID: "s1", callID: "r1", args: { filePath: "/a/b/c.txt" } });
await after({  tool: "Read", sessionID: "s1", callID: "r1", args: { filePath: "/a/b/c.txt" } });
s = readState();
assert(s?.history?.length === 2, "history has 2 entries after 2 tool calls");
assert(s?.history?.[0]?.tool === "Read", "newest entry first");

// 11. history caps at HISTORY_LIMIT (10)
for (let i = 0; i < 15; i++) {
	const id = `bulk${i}`;
	await before({ tool: "Glob", sessionID: "s1", callID: id, args: { pattern: `*.txt` } });
	await after({  tool: "Glob", sessionID: "s1", callID: id, args: { pattern: `*.txt` } });
}
s = readState();
assert(s?.history?.length === 10, `history capped at 10 (got ${s?.history?.length})`);

// 12. Bash tool extracts command as label
await before({ tool: "Bash", sessionID: "s1", callID: "b2", args: { command: "swift test --verbose" } });
s = readState();
assert(s?.label === "swift test --verbose", "Bash label uses command");

// 13. Glob tool extracts pattern
await before({ tool: "Glob", sessionID: "s1", callID: "g1", args: { pattern: "Sources/**/*.swift" } });
s = readState();
assert(s?.label === "Sources/**/*.swift", "Glob label uses pattern");

// 14. Long labels truncate at 80 chars
const longCmd = "x".repeat(200);
await before({ tool: "Bash", sessionID: "s1", callID: "long", args: { command: longCmd } });
s = readState();
assert(s?.label?.length === 80 && s?.label?.endsWith("…"),
       "long command truncated to 80 chars");

// 15. Unknown events are ignored
await emit({ type: "session.deleted", properties: { info: {} } });
await emit({ type: "this.event.does.not.exist", properties: {} });
await emit({});
assert(readState()?.state === "working", "unknown events don't crash plugin");

// 16. State JSON tolerates unknown keys
const futureFile = join(tmpDir, "future.json");
writeFileSync(
	futureFile,
	JSON.stringify({
		state: "thinking",
		tool: "",
		startedAt: 1,
		futureKey: "x",
	}),
);
assert(readState()?.state === "working", "plugin tolerates extra fields");

// 17. todo.updated writes todos array
await emit({
	type: "todo.updated",
	properties: {
		sessionID: "s1",
		todos: [
			{ content: "task A", status: "completed",   priority: "high" },
			{ content: "task B", status: "in_progress", priority: "normal" },
		],
	},
});
s = readState();
assert(Array.isArray(s?.todos), "todos is an array");
assert(s?.todos?.length === 2, "todos has 2 entries");
assert(s?.todos?.[0]?.content === "task A", "todo content preserved");
assert(s?.todos?.[0]?.status === "completed", "todo status preserved");

// 18. permission.ask:ask writes pendingPermission block
await ask(
	{ sessionID: "s1", permissionID: "perm-99" },
	{ status: "ask", id: "perm-99" }
);
s = readState();
assert(s?.state === "waiting", "ask → waiting");
assert(s?.pendingPermission?.id === "perm-99", "pendingPermission.id preserved");
assert(s?.pendingPermission?.tool !== undefined, "pendingPermission.tool field present");

// 19. permission.ask:allow clears pendingPermission
await ask(
	{ sessionID: "s1", permissionID: "perm-99" },
	{ status: "allow" }
);
s = readState();
assert(s?.pendingPermission === null, "allow clears pendingPermission");

console.log(`\n${failed === 0 ? "All passed" : `${failed} failures`}`);
rmSync(tmpDir, { recursive: true, force: true });
process.exit(failed > 0 ? 1 : 0);