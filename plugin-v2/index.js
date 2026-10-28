import { chmodSync, lstatSync, mkdirSync, readFileSync, realpathSync, renameSync, writeFileSync, unlinkSync } from 'node:fs';
import { homedir } from 'node:os';
import { join } from 'node:path';
import { createHash, randomUUID } from 'node:crypto';
import { createServer } from 'node:net';

export default {
  id: 'open-island',
  async setup(ctx) {
    const customDir = Boolean(process.env.ISLAND_STATE_DIR);
    let dir = process.env.ISLAND_STATE_DIR || join(process.env.XDG_CONFIG_HOME || join(homedir(), '.config'), 'openisland');
    mkdirSync(dir, {recursive:true, mode:0o700});
    const stat = lstatSync(dir);
    if (!stat.isDirectory() || stat.isSymbolicLink()) throw new Error('OpenIsland state directory must be a private directory, not a symlink.');
    if (customDir && (stat.mode & 0o077)) throw new Error('Custom OpenIsland state directory must be private (mode 700).');
    if (!customDir) chmodSync(dir, 0o700);
    dir = realpathSync(dir);
    const statePath = join(dir, 'state.json');
    const replyPath = join(dir, 'permission.replied.json');
    // A loopback listener is an OS-owned lock: it disappears when the process
    // exits, including after a crash. A collision with another service fails closed.
    const port = 20000 + (createHash('sha256').update(dir).digest().readUInt32BE(0) % 40000);
    const ownership = createServer(socket => socket.destroy());
    try {
      await new Promise((resolve, reject) => {
        ownership.once('error', reject);
        ownership.listen({host:'127.0.0.1', port, exclusive:true}, () => {
          ownership.removeListener('error', reject);
          resolve();
        });
      });
    } catch (error) {
      console.error(`[open-island] cannot acquire local ownership port ${port}:`, error.message);
      return () => {};
    }
    ownership.on('error', error => console.error('[open-island] ownership listener:', error));
    ownership.unref();
    const controller = new AbortController();
    let timer;
    let resetState = () => {};
    let closed = false;
    const release = () => {
      if (closed) return;
      clearInterval(timer);
      controller.abort();
      try { resetState(); }
      catch (error) { console.error('[open-island] could not clear state:', error); }
      finally { closed = true; ownership.close(); }
    };
    try {
    const pending = new Map();
    let state = {state:'idle', tool:'', label:'', startedAt:0, forceExpand:false, history:[], todos:[], pendingPermission:null};
    let inFlight = false;

    function write(patch) {
      if (closed) return;
      state = {...state, ...patch};
      mkdirSync(dir, {recursive:true});
      const tmp = `${statePath}.${randomUUID()}.tmp`;
      const now = Date.now()/1000;
      writeFileSync(tmp, JSON.stringify({...state, updatedAt:now, expiresAt:now + 4}), {mode:0o600, flag:'wx'});
      renameSync(tmp, statePath);
    }

    // Never expose a previous process's pending request after a restart.
    write({});
    resetState = () => write({state:'idle', tool:'', label:'', forceExpand:false, pendingPermission:null});

    function showPending() {
      const item = pending.values().next().value;
      if (!item) {
        write({state:'thinking', tool:'', label:'', forceExpand:false, pendingPermission:null});
        return;
      }
      const label = (item.resources || []).join(', ').slice(0, 80) || 'Awaiting approval';
      const details = JSON.stringify({project:item.directory || 'Unavailable', request:item.request}, null, 2);
      write({state:'waiting', tool:item.action, label, startedAt:Date.now()/1000, forceExpand:true,
        pendingPermission:{id:item.id, sessionID:item.sessionID, tool:item.action, label, details,
          canApprove:Boolean(item.directory)}});
    }

    async function handle(event) {
      const data = event.data || {};
      if (event.type === 'permission.asked' && data.id && data.sessionID && data.action) {
        let directory = '';
        try { directory = (await ctx.session.get({sessionID:data.sessionID})).location?.directory || ''; }
        catch (error) { console.error('[open-island] could not resolve permission session:', error); }
        pending.set(data.id, {...data, directory, request:data});
        if (pending.size === 1) showPending();
      } else if (event.type === 'permission.replied') {
        const request = pending.get(data.requestID);
        if (request && request.sessionID === data.sessionID) {
          pending.delete(data.requestID);
          showPending();
        }
      } else if (!pending.size && event.type === 'session.execution.started') {
        write({state:'thinking', tool:'', label:'', startedAt:Date.now()/1000});
      } else if (!pending.size && (event.type === 'session.execution.succeeded' || event.type === 'session.idle')) {
        write({state:'idle', tool:'', label:'', forceExpand:false});
      } else if (!pending.size && event.type === 'session.execution.failed') {
        write({state:'error', tool:'error', label:String(data.error?.message || 'Session failed').slice(0,80)});
      }
    }

    await ctx.tool.hook('execute.before', event => {
      if (pending.size) return;
      try {
        const input = event.input || {};
        const label = String(input.command || input.filePath || input.path || '').slice(0,80);
        write({state:'working', tool:String(event.tool || 'tool'), label, startedAt:Date.now()/1000});
      } catch (error) { console.error('[open-island] tool status:', error); }
    });
    await ctx.tool.hook('execute.after', event => {
      if (pending.size) return;
      try { write({state:'thinking', tool:String(event.tool || 'tool'), label:''}); }
      catch (error) { console.error('[open-island] tool status:', error); }
    });

    let lastHeartbeat = Date.now();
    timer = setInterval(async () => {
      if (Date.now() - lastHeartbeat >= 1000) {
        try { write({}); lastHeartbeat = Date.now(); }
        catch (error) { console.error('[open-island] heartbeat:', error); }
      }
      if (inFlight) return;
      let raw;
      try { raw = readFileSync(replyPath, 'utf8'); } catch { return; }
      inFlight = true;
      try {
        const reply = JSON.parse(raw);
        const current = pending.values().next().value;
        const decision = new Map([['allow','once'], ['deny','reject']]).get(reply.response);
        if (!current || !current.directory || reply.id !== current.id || !decision) return;
        await ctx.permission.reply({sessionID:current.sessionID, requestID:current.id, decision});
        if (readFileSync(replyPath, 'utf8') === raw) unlinkSync(replyPath);
      } catch (error) { console.error('[open-island] permission reply:', error); }
      finally { inFlight = false; }
    }, 250);
    timer.unref?.();
    void (async () => {
      try {
        for await (const event of ctx.event.subscribe({signal:controller.signal})) {
          try { await handle(event); }
          catch (error) { console.error('[open-island] event:', error); }
        }
      }
      catch (error) { if (!controller.signal.aborted) console.error('[open-island] event stream:', error); }
      finally { release(); }
    })();
    return release;
    } catch (error) {
      release();
      throw error;
    }
  },
};
