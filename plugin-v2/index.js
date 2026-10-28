import { mkdirSync, readFileSync, renameSync, writeFileSync, unlinkSync } from 'node:fs';
import { homedir } from 'node:os';
import { join } from 'node:path';

export default {
  id: 'open-island',
  async setup(ctx) {
    const dir = process.env.ISLAND_STATE_DIR || join(process.env.XDG_CONFIG_HOME || join(homedir(), '.config'), 'openisland');
    const statePath = join(dir, 'state.json');
    const replyPath = join(dir, 'permission.replied.json');
    const controller = new AbortController();
    const pending = new Map();
    let state = {state:'idle', tool:'', label:'', startedAt:0, forceExpand:false, history:[], todos:[], pendingPermission:null};
    let inFlight = false;

    function write(patch) {
      state = {...state, ...patch};
      mkdirSync(dir, {recursive:true});
      const tmp = `${statePath}.${process.pid}.tmp`;
      writeFileSync(tmp, JSON.stringify({...state, updatedAt:Date.now()/1000}));
      renameSync(tmp, statePath);
    }

    function showPending() {
      const item = pending.values().next().value;
      if (!item) {
        write({state:'thinking', tool:'', label:'', forceExpand:false, pendingPermission:null});
        return;
      }
      const label = (item.resources || []).join(', ').slice(0, 80) || 'Awaiting approval';
      write({state:'waiting', tool:item.action, label, startedAt:Date.now()/1000, forceExpand:true,
        pendingPermission:{id:item.id, sessionID:item.sessionID, tool:item.action, label}});
    }

    async function handle(event) {
      const data = event.data || {};
      if (event.type === 'permission.asked' && data.id && data.sessionID && data.action) {
        pending.set(data.id, data);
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

    void (async () => {
      try {
        for await (const event of ctx.event.subscribe({signal:controller.signal})) {
          try { await handle(event); }
          catch (error) { console.error('[open-island] event:', error); }
        }
      }
      catch (error) { if (!controller.signal.aborted) console.error('[open-island] event stream:', error); }
    })();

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

    const timer = setInterval(async () => {
      if (inFlight) return;
      let raw;
      try { raw = readFileSync(replyPath, 'utf8'); } catch { return; }
      inFlight = true;
      try {
        const reply = JSON.parse(raw);
        const current = pending.values().next().value;
        const decision = new Map([['allow','once'], ['deny','reject'], ['always','always']]).get(reply.response);
        if (!current || reply.id !== current.id || !decision) return;
        await ctx.permission.reply({sessionID:current.sessionID, requestID:current.id, decision});
        if (readFileSync(replyPath, 'utf8') === raw) unlinkSync(replyPath);
      } catch (error) { console.error('[open-island] permission reply:', error); }
      finally { inFlight = false; }
    }, 250);
    timer.unref?.();
    return () => { clearInterval(timer); controller.abort(); };
  },
};
