import { test } from 'node:test';
import assert from 'node:assert/strict';
import { existsSync, mkdtempSync, readFileSync, writeFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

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
    tool: { hook: async (name, callback) => { hooks[name] = callback; } },
  });
  try {
    emit({type:'permission.asked', data:{id:'request-1',sessionID:'session-1',action:'shell',resources:['echo test']}});
    await new Promise(resolve => setTimeout(resolve, 50));
    let state = JSON.parse(readFileSync(join(dir, 'state.json')));
    assert.equal(state.pendingPermission.id, 'request-1');
    assert.equal(state.pendingPermission.sessionID, 'session-1');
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
