import { test } from 'node:test';
import assert from 'node:assert/strict';
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

test('legacy plugin never forwards a reply file as a permission decision', async () => {
  const dir = mkdtempSync(join(tmpdir(), 'openisland-v1-safety-'));
  process.env.ISLAND_STATE_DIR = dir;
  const replies = [];
  const { OpenIslandPlugin } = await import('../plugin/index.js');
  await OpenIslandPlugin({client:{permission:{reply:async value => replies.push(value)}}});
  try {
    writeFileSync(join(dir, 'permission.replied.json'), JSON.stringify({id:'stale-request',response:'always'}));
    await new Promise(resolve => setTimeout(resolve, 400));
    assert.deepEqual(replies, []);
  } finally { rmSync(dir, {recursive:true,force:true}); }
});
