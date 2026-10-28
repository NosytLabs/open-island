import { test } from 'node:test';
import assert from 'node:assert/strict';
import { chmodSync, existsSync, mkdtempSync, readFileSync, writeFileSync, rmSync, statSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { spawn } from 'node:child_process';
import { once } from 'node:events';
import { pathToFileURL } from 'node:url';

const openStream = () => ({async *[Symbol.asyncIterator]() { await new Promise(() => {}); }});

for (const failure of ['ends', 'throws']) {
  test(`a permission becomes unavailable when the event stream ${failure}`, async () => {
    const dir = mkdtempSync(join(tmpdir(), 'openisland-v2-stream-'));
    process.env.ISLAND_STATE_DIR = dir;
    let finish;
    const stream = {async *[Symbol.asyncIterator]() {
      yield {type:'permission.asked', data:{id:'request',sessionID:'session',action:'shell',resources:['fixture']}};
      await new Promise(resolve => { finish = resolve; });
      if (failure === 'throws') throw new Error('fixture disconnect');
    }};
    const replies = [];
    const {default:plugin} = await import('../plugin-v2/index.js');
    const cleanup = await plugin.setup({event:{subscribe:()=>stream},
      session:{get:async()=>({location:{directory:'/fixture'}})},
      permission:{reply:async input=>replies.push(input)},tool:{hook:async()=>{}}});
    try {
      await new Promise(resolve => setTimeout(resolve, 50));
      assert.equal(JSON.parse(readFileSync(join(dir,'state.json'))).pendingPermission.id, 'request');
      finish();
      await new Promise(resolve => setTimeout(resolve, 50));
      assert.equal(JSON.parse(readFileSync(join(dir,'state.json'))).pendingPermission, null);
      writeFileSync(join(dir,'permission.replied.json'), JSON.stringify({id:'request',response:'allow'}));
      await new Promise(resolve => setTimeout(resolve, 350));
      assert.deepEqual(replies, []);
    } finally { cleanup(); rmSync(dir,{recursive:true,force:true}); }
  });
}

test('a failed state reset does not crash when the event stream ends', async () => {
  const dir = mkdtempSync(join(tmpdir(), 'openisland-v2-reset-'));
  process.env.ISLAND_STATE_DIR = dir;
  let finish;
  const stream = {async *[Symbol.asyncIterator]() {
    yield {type:'permission.asked', data:{id:'request',sessionID:'session',action:'shell'}};
    await new Promise(resolve => { finish = resolve; });
  }};
  const {default:plugin} = await import('../plugin-v2/index.js');
  const cleanup = await plugin.setup({event:{subscribe:()=>stream},
    session:{get:async()=>({location:{directory:'/fixture'}})},
    permission:{reply:async()=>{}},tool:{hook:async()=>{}}});
  try {
    await new Promise(resolve => setTimeout(resolve, 50));
    const expiry = JSON.parse(readFileSync(join(dir,'state.json'))).expiresAt;
    chmodSync(dir, 0o500);
    finish();
    await new Promise(resolve => setTimeout(resolve, 350));
    assert.equal(JSON.parse(readFileSync(join(dir,'state.json'))).expiresAt, expiry);
  } finally { chmodSync(dir, 0o700); cleanup(); rmSync(dir,{recursive:true,force:true}); }
});

test('a real request is displayed and its matching response is sent once', async () => {
  const dir = mkdtempSync(join(tmpdir(), 'openisland-v2-'));
  process.env.ISLAND_STATE_DIR = dir;
  const queue = [];
  let wake;
  const stream = {
    async *[Symbol.asyncIterator]() {
      while (true) {
        if (!queue.length) await new Promise(resolve => { wake = resolve; });
        const event = queue.shift();
        if (!event) return;
        yield event;
      }
    },
  };
  const emit = event => { queue.push(event); wake?.(); };
  const replies = [];
  const hooks = {};
  const { default: plugin } = await import('../plugin-v2/index.js');
  const cleanup = await plugin.setup({
    event: { subscribe: () => stream },
    permission: { reply: async input => { replies.push(input); } },
    session: { get: async () => ({location:{directory:'/fixture/project'}}) },
    tool: { hook: async (name, callback) => { hooks[name] = callback; } },
  });
  try {
    const command = 'echo ' + 'x'.repeat(120) + ' END-OF-COMMAND';
    emit({type:'permission.asked', data:{id:'request-1',sessionID:'session-1',action:'shell',resources:[command],metadata:{reason:'fixture'}}});
    await new Promise(resolve => setTimeout(resolve, 50));
    let state = JSON.parse(readFileSync(join(dir, 'state.json')));
    assert.equal(state.pendingPermission.id, 'request-1');
    assert.equal(state.pendingPermission.sessionID, 'session-1');
    assert.ok(state.expiresAt > Date.now()/1000);
    assert.match(state.pendingPermission.details, /END-OF-COMMAND/);
    assert.match(state.pendingPermission.details, /session-1/);
    assert.match(state.pendingPermission.details, /fixture\/project/);
    emit({type:'permission.asked', data:{id:'request-2',sessionID:'session-2',action:'edit',resources:['test.txt']}});
    writeFileSync(join(dir, 'permission.replied.json'), JSON.stringify({id:'stale',response:'allow'}));
    await new Promise(resolve => setTimeout(resolve, 350));
    assert.deepEqual(replies, []);
    assert.equal(existsSync(join(dir, 'permission.replied.json')), true);
    state = JSON.parse(readFileSync(join(dir, 'state.json')));
    assert.equal(state.pendingPermission.id, 'request-1');
    writeFileSync(join(dir, 'permission.replied.json'), JSON.stringify({id:'request-1',response:'allow'}));
    await new Promise(resolve => setTimeout(resolve, 600));
    assert.deepEqual(replies, [{sessionID:'session-1',requestID:'request-1',decision:'once'}]);
    emit({type:'permission.replied', data:{requestID:'request-1',sessionID:'session-1'}});
    await new Promise(resolve => setTimeout(resolve, 50));
    state = JSON.parse(readFileSync(join(dir, 'state.json')));
    assert.equal(state.pendingPermission.id, 'request-2');
    emit({type:'permission.replied', data:{requestID:'request-2',sessionID:'session-2'}});
    await new Promise(resolve => setTimeout(resolve, 50));
    state = JSON.parse(readFileSync(join(dir, 'state.json')));
    assert.equal(state.pendingPermission, null);
    await hooks['execute.before']({tool:'shell', input:{command:'echo hello'}});
    state = JSON.parse(readFileSync(join(dir, 'state.json')));
    assert.equal(state.state, 'working');
    assert.equal(state.tool, 'shell');
    await hooks['execute.after']({tool:'shell', status:'completed'});
    state = JSON.parse(readFileSync(join(dir, 'state.json')));
    assert.equal(state.state, 'thinking');
  } finally {
    cleanup(); emit(null); rmSync(dir, {recursive:true,force:true});
  }
});

test('a second instance cannot consume or replace the active instance state', async () => {
  const dir = mkdtempSync(join(tmpdir(), 'openisland-v2-lock-'));
  process.env.ISLAND_STATE_DIR = dir;
  let subscriptions = 0;
  const ctx = {
    event: { subscribe: () => { subscriptions++; return openStream(); } },
    permission: { reply: async () => {} },
    tool: { hook: async () => {} },
  };
  const { default: plugin } = await import('../plugin-v2/index.js');
  const first = await plugin.setup(ctx);
  const second = await plugin.setup(ctx);
  try { assert.equal(subscriptions, 1); }
  finally { second(); first(); rmSync(dir, {recursive:true,force:true}); }
});

test('a new instance clears a stale permission card on startup', async () => {
  const dir = mkdtempSync(join(tmpdir(), 'openisland-v2-restart-'));
  process.env.ISLAND_STATE_DIR = dir;
  writeFileSync(join(dir, 'state.json'), JSON.stringify({state:'waiting', pendingPermission:{id:'old'}}));
  const { default: plugin } = await import('../plugin-v2/index.js');
  const cleanup = await plugin.setup({
    event: { subscribe: openStream },
    permission: { reply: async () => {} }, tool: { hook: async () => {} },
  });
  try {
    const state = JSON.parse(readFileSync(join(dir, 'state.json')));
    assert.equal(state.pendingPermission, null);
  } finally { cleanup(); rmSync(dir, {recursive:true,force:true}); }
});

test('an insecure custom state directory is rejected without changing its permissions', async () => {
  const dir = mkdtempSync(join(tmpdir(), 'openisland-v2-perms-'));
  chmodSync(dir, 0o755);
  writeFileSync(join(dir, 'state.json'), '{}', {mode:0o644});
  process.env.ISLAND_STATE_DIR = dir;
  const {default:plugin} = await import('../plugin-v2/index.js');
  try {
    await assert.rejects(plugin.setup({event:{subscribe:openStream},
      permission:{reply:async()=>{}},tool:{hook:async()=>{}}}), /private/i);
    assert.equal(statSync(dir).mode & 0o777, 0o755);
  } finally { rmSync(dir,{recursive:true,force:true}); }
});

test('the default state directory and file are owner-only', async () => {
  const root = mkdtempSync(join(tmpdir(), 'openisland-v2-default-'));
  const dir = join(root, 'openisland');
  const {mkdirSync} = await import('node:fs');
  mkdirSync(dir, {mode:0o755});
  writeFileSync(join(dir, 'state.json'), '{}', {mode:0o644});
  delete process.env.ISLAND_STATE_DIR;
  process.env.XDG_CONFIG_HOME = root;
  const {default:plugin} = await import('../plugin-v2/index.js');
  const cleanup = await plugin.setup({event:{subscribe:openStream},
    permission:{reply:async()=>{}},tool:{hook:async()=>{}}});
  try {
    assert.equal(statSync(dir).mode & 0o777, 0o700);
    assert.equal(statSync(join(dir, 'state.json')).mode & 0o777, 0o600);
  } finally { cleanup(); delete process.env.XDG_CONFIG_HOME; rmSync(root,{recursive:true,force:true}); }
});

test('a new instance recovers the lock after its owner is killed', async () => {
  const dir = mkdtempSync(join(tmpdir(), 'openisland-v2-crash-'));
  const moduleUrl = pathToFileURL(join(process.cwd(), 'plugin-v2/index.js')).href;
  const script = `import(${JSON.stringify(moduleUrl)}).then(async ({default:p}) => {
    await p.setup({event:{subscribe:()=>({async *[Symbol.asyncIterator]() { await new Promise(()=>{}); }})},permission:{reply:async()=>{}},tool:{hook:async()=>{}}});
    console.log('ready'); setInterval(()=>{},1000);
  });`;
  const child = spawn(process.execPath, ['-e', script], {env:{...process.env,ISLAND_STATE_DIR:dir},stdio:['ignore','pipe','pipe']});
  try {
    const [chunk] = await once(child.stdout, 'data');
    assert.match(String(chunk), /ready/);
    child.kill('SIGKILL');
    await once(child, 'exit');
    process.env.ISLAND_STATE_DIR = dir;
    let subscriptions = 0;
    const {default:plugin} = await import('../plugin-v2/index.js');
    const cleanup = await plugin.setup({event:{subscribe:()=>{subscriptions++; return openStream();}},
      permission:{reply:async()=>{}},tool:{hook:async()=>{}}});
    try { assert.equal(subscriptions, 1); } finally { cleanup(); }
  } finally { if (child.exitCode === null && child.signalCode === null) child.kill('SIGKILL'); rmSync(dir,{recursive:true,force:true}); }
});
