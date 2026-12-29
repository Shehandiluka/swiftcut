import { admin } from './admin.js';
import { ai } from './ai.js';
import { rpc, user } from './auth.js';
import { Bad, body, DAY, fail, int, json, limit, now, place, token } from './util.js';
import { claim, find, forget, gallery, LIVE } from './gallery.js';
import { adminPage, claimed, claimPage, creatorPage, home, html, linkPage, missing, privacy, support, templatePage, terms } from './pages.js';
import { available, PROVIDERS } from './providers.js';
import { store } from './store.js';
import { studio, tick } from './studio.js';
import { sweep, sync, wipe } from './sync.js';

/// What is switched on, worked out from the keys that are really there. OFF="studio,voice" switches things off without a new version of the app.
export function config(env) {
  const people = !!(env.SUPABASE_URL && env.SUPABASE_ANON_KEY && env.SUPABASE_SERVICE_KEY), off = (env.OFF ?? '').split(',').map((s) => s.trim());
  const on = { gallery: !!env.DB && env.HASH_SECRET?.length >= 32, ai: !!env.GEMINI_API_KEY, voice: !!env.GEMINI_API_KEY, accounts: people, sync: people && !!env.MEDIA, studio: people && !!env.MEDIA && available(env).length > 0, store: people && !!env.BUNDLE_ID };
  return { features: Object.keys(on).filter((k) => on[k] && on.gallery && !off.includes(k)), ...(people ? { auth: { url: env.SUPABASE_URL, key: env.SUPABASE_ANON_KEY } } : {}), ...(env.MIN_APP ? { minApp: env.MIN_APP } : {}) };
}
const FEATURE = [[/^\/v1\/(creators|me|templates|claims)(\/|$)/, 'gallery'], [/^\/v1\/ai\/speak$/, 'voice'], [/^\/v1\/ai\//, 'ai'], [/^\/v1\/(projects|assets)(\/|$)/, 'sync'], [/^\/v1\/(studio|media)\//, 'studio'], [/^\/v1\/store\//, 'store'], [/^\/v1\/account(\/|$)/, 'accounts']];

async function account(req, env, p, M) {
  if (!/^\/v1\/account(\/credits)?$/.test(p)) return null; const me = await user(req, env); await limit(env, 'account', me.id, 1200, 3600);
  const iso = (d) => (d ? new Date(d).toISOString().replace(/\.\d+Z$/, 'Z') : null);
  if (p.endsWith('/credits') && M === 'GET') return json({ entries: (await rpc(env, 'credits', { user: me.id })).entries.map((e) => ({ ...e, at: iso(e.at) })) });
  if (p !== '/v1/account') return null; const c = await env.DB.prepare('SELECT id, handle, name FROM creators WHERE user_id = ?').bind(me.id).first();
  if (M === 'GET') { const a = await rpc(env, 'account', { user: me.id }); return json({ ...a, plan: { ...a.plan, until: iso(a.plan.until) }, email: me.email, handle: c?.handle ?? null, name: c?.name ?? null }); }
  if (M === 'PATCH') { await rpc(env, 'account', { user: me.id, daily_limit: int((await body(req)).dailyLimit, 0, 5000) }); return json({ ok: true }); }
  if (M === 'DELETE') {
    if ((await body(req)).confirm !== 'delete') fail('bad_request'); const { open } = await rpc(env, 'account_delete', { user: me.id });
    for (const j of open) if (j.ref) await PROVIDERS[j.provider]?.cancel(env, j.ref).catch(() => {}); if (env.MEDIA) await wipe(env, me.id); await forget(env, { id: c?.id, actor: 'u:' + me.id });
    // Last, because without the sign-in nobody could ask again if something above had failed.
    const k = env.SUPABASE_SERVICE_KEY, r = await fetch(`${env.SUPABASE_URL}/auth/v1/admin/users/${me.id}`, { method: 'DELETE', headers: { apikey: k, authorization: 'Bearer ' + k }, signal: AbortSignal.timeout(20000) }); if (!r.ok && r.status !== 404) fail('unavailable', 503); return json({ ok: true });
  }
  return null;
}
async function diagnostics(req, env, p, M) {
  if (p !== '/v1/diagnostics' || M !== 'POST') return null; await limit(env, 'diag', place(req), 40, DAY); const b = await body(req, 1_100_000); if (!['metric', 'diagnostic'].includes(b.kind)) fail('bad_request');
  if (env.MEDIA) await env.MEDIA.put(`diag/${new Date().toISOString().slice(0, 10)}/${crypto.randomUUID()}.json`, JSON.stringify({ kind: b.kind, app: String(b.app ?? '').slice(0, 20), report: b.report, counters: b.counters })); return json({ ok: true });
}
async function api(req, env, p, M, u, ctx) {
  if (p === '/v1/config' && M === 'GET') return json(config(env), 200, { 'cache-control': 'public, max-age=60' });
  const f = FEATURE.find(([r]) => r.test(p))?.[1]; if (f && !config(env).features.includes(f)) fail('unavailable', 503);
  for (const part of [gallery, ai, account, studio, sync, store, diagnostics, admin]) { const r = await part(req, env, p, M, u, ctx); if (r) return r; } return fail('not_found', 404);
}
async function page(req, env, p, M) {
  let m;
  if (p === '/copyright') {
    if (M !== 'POST') return claimPage(); if (!(req.headers.get('content-type') ?? '').startsWith('application/x-www-form-urlencoded') || Number(req.headers.get('content-length') ?? 0) > 20000) fail('bad_request');
    const raw = await req.text(); if (raw.length > 20000) fail('too_large', 413); try { const { id } = await claim(env, req, Object.fromEntries(new URLSearchParams(raw))); return claimed(id); } catch (e) { if (!(e instanceof Bad) || e.status === 429) throw e; return claimPage(true); }
  }
  if (M !== 'GET' && M !== 'HEAD') fail('not_found', 405);
  const fixed = { '/': home, '/privacy': privacy, '/terms': terms, '/support': support }[p]; if (fixed) return fixed();
  if (p === '/t' || p === '/t/') return linkPage(token(16)); if (p === '/admin') return adminPage(token(16));
  if (p === '/robots.txt') return new Response('User-agent: *\nDisallow: /v1/\nDisallow: /admin\n');
  if ((m = /^\/t\/(\d{5,6})$/.exec(p))) { await limit(env, 'page', place(req), 3000, 3600); const r = await find(env, m[1]); return r ? templatePage(r, JSON.parse(r.body)) : missing(); }
  if ((m = /^\/@([a-z0-9_.]{3,20})$/.exec(p.toLowerCase()))) {
    await limit(env, 'page', place(req), 3000, 3600); const c = await env.DB.prepare('SELECT id, handle, name, about FROM creators WHERE handle = ? AND blocked = 0').bind(m[1]).first(); if (!c) return missing();
    const { results } = await env.DB.prepare(`SELECT t.code, t.name, t.body, t.clips ${LIVE} AND t.creator_id = ? AND t.status <> 'rejected' ORDER BY t.created DESC LIMIT 60`).bind(c.id).all(); return creatorPage(c, results);
  }
  return missing();
}
export default {
  async fetch(req, env, ctx) {
    const u = new URL(req.url); let p; try { p = decodeURIComponent(u.pathname); } catch { return missing(); } const isApi = p.startsWith('/v1/');
    try { return isApi ? await api(req, env, p, req.method, u, ctx) : await page(req, env, p, req.method); } catch (e) {
      const known = e instanceof Bad; if (!known) console.error('failed', p.replace(/[0-9a-f-]{20,}/g, '…'), e?.name, e?.message);
      const status = known ? e.status : 500, code = known ? e.code : 'internal';
      return isApi ? json({ error: code }, status) : status === 429 ? html('SwiftCut', '<h1>ටිකක් ඉඳලා ආයෙත් බලන්න</h1>', { status, cache: 'no-store' }) : status >= 500 ? html('SwiftCut', '<h1>දැන් වැඩ නැහැ. ටිකකින් බලන්න.</h1>', { status, cache: 'no-store' }) : missing();
    }
  },
  async scheduled(event, env) {
    const jobs = [env.DB.prepare('DELETE FROM counters WHERE exp < ?').bind(now()).run()], f = config(env).features; if (f.includes('studio')) jobs.push(tick(env));
    if (event.cron?.startsWith('17 ')) { if (f.includes('sync')) jobs.push(sweep(env)); jobs.push(env.DB.prepare('DELETE FROM template_uses WHERE day < ?').bind(Math.floor(now() / DAY) - 60).run()); if (env.MEDIA) jobs.push(tidy(env)); }
    for (const r of await Promise.allSettled(jobs)) if (r.status === 'rejected') console.error('scheduled', r.reason?.message);
  },
};
/// Problem reports are kept for ninety days.
async function tidy(env) { const last = 'diag/' + new Date(Date.now() - 90 * 864e5).toISOString().slice(0, 10), l = await env.MEDIA.list({ prefix: 'diag/', limit: 1000 }), old = l.objects.map((o) => o.key).filter((k) => k < last); if (old.length) await env.MEDIA.delete(old); }
