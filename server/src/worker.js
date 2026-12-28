import { Bad, handle, rude, template, text } from './clean.js';
import { creatorPage, home, html, linkPage, missing, privacy, support, templatePage, terms } from './pages.js';

const DAY = 86400, HIDE_AT = 2, MAX_BODY = 200_000, PER_CREATOR = 100;
const now = () => Math.floor(Date.now() / 1000);
const hex = (b) => [...new Uint8Array(b)].map((x) => x.toString(16).padStart(2, '0')).join('');
const sha = async (s) => hex(await crypto.subtle.digest('SHA-256', new TextEncoder().encode(s)));
const ip = (req) => req.headers.get('cf-connecting-ip') || 'none';
const json = (o, status = 200) => new Response(JSON.stringify(o), { status, headers: { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store', 'x-content-type-options': 'nosniff', 'referrer-policy': 'no-referrer' } });
const fail = (code, status) => { throw new Bad(code, status); };

/// Counts in one statement, so two requests at once can't both slip under the limit.
async function limit(env, what, req, max, seconds) {
  const slot = Math.floor(now() / seconds), k = `${what}:${(await sha(`${ip(req)}|${slot}`)).slice(0, 24)}`;
  const r = await env.DB.prepare('INSERT INTO counters (k, n, exp) VALUES (?1, 1, ?2) ON CONFLICT(k) DO UPDATE SET n = n + 1 RETURNING n').bind(k, now() + seconds * 2).first();
  if (r.n > max) fail('slow_down', 429);
  if (r.n === 1 && Math.random() < 0.05) await env.DB.prepare('DELETE FROM counters WHERE exp < ?').bind(now()).run();
}
async function body(req) {
  if (!(req.headers.get('content-type') || '').startsWith('application/json')) fail('bad_request', 415);
  if (Number(req.headers.get('content-length') || 0) > MAX_BODY) fail('too_long', 413);
  const raw = await req.text(); if (raw.length > MAX_BODY) fail('too_long', 413);
  try { const j = JSON.parse(raw); if (j && typeof j === 'object' && !Array.isArray(j)) return j; } catch {}
  return fail('bad_request', 400);
}
/// Who is asking, from the secret only their phone holds. Only its hash is stored.
async function me(req, env) {
  const m = /^Bearer ([0-9a-f]{64})$/.exec(req.headers.get('authorization') || ''); if (!m) fail('unauthorized', 401);
  const c = await env.DB.prepare('SELECT id, handle, name FROM creators WHERE token_hash = ? AND blocked = 0').bind(await sha(m[1])).first();
  return c || fail('unauthorized', 401);
}
const LIVE = 'FROM templates t JOIN creators c ON c.id = t.creator_id WHERE t.hidden = 0 AND c.blocked = 0';
const find = (env, code) => env.DB.prepare(`SELECT t.code, t.name, t.body, t.clips, c.handle, c.name AS creator ${LIVE} AND t.code = ?`).bind(code).first();

async function api(req, env, p, M) {
  let m;
  if (p === '/v1/creators' && M === 'POST') {
    await limit(env, 'join', req, 5, DAY);
    const b = await body(req), h = handle(b.handle), n = text(b.name ?? '', 40); if (!n) fail('no_name', 400); if (rude(n)) fail('not_allowed', 400);
    if (b.agreed !== true) fail('terms', 400);
    const token = hex(crypto.getRandomValues(new Uint8Array(32)));
    const r = await env.DB.prepare('INSERT INTO creators (id, token_hash, handle, name, created) VALUES (?, ?, ?, ?, ?) ON CONFLICT DO NOTHING').bind(crypto.randomUUID(), await sha(token), h, n, now()).run();
    if (!r.meta.changes) fail('handle_taken', 409);
    return json({ token, handle: h, name: n }, 201);
  }
  if (p === '/v1/me' && M === 'GET') {
    await limit(env, 'read', req, 600, 3600); const c = await me(req, env);
    const { results } = await env.DB.prepare('SELECT code, name, clips, length, opens, hidden FROM templates WHERE creator_id = ? ORDER BY created DESC LIMIT 100').bind(c.id).all();
    return json({ handle: c.handle, name: c.name, templates: results.map((t) => ({ ...t, hidden: !!t.hidden })) });
  }
  if (p === '/v1/me' && M === 'DELETE') {
    await limit(env, 'write', req, 60, 3600); const c = await me(req, env);
    await env.DB.batch([
      env.DB.prepare('DELETE FROM reports WHERE code IN (SELECT code FROM templates WHERE creator_id = ?)').bind(c.id),
      env.DB.prepare('DELETE FROM templates WHERE creator_id = ?').bind(c.id), env.DB.prepare('DELETE FROM creators WHERE id = ?').bind(c.id)]);
    return json({ ok: true });
  }
  if (p === '/v1/templates' && M === 'POST') {
    await limit(env, 'write', req, 60, 3600); const c = await me(req, env), t = template((await body(req)).template), s = JSON.stringify(t), len = t.slots.reduce((a, x) => a + x.length, 0);
    for (let i = 0; i < 12; i++) {
      // Five digits are easy to read off a video. Six when five begin to run out.
      const span = i < 8 ? 90000 : 900000, code = String(span / 9 + crypto.getRandomValues(new Uint32Array(1))[0] % span);
      const r = await env.DB.prepare('INSERT INTO templates (code, creator_id, name, body, clips, length, created) SELECT ?1, ?2, ?3, ?4, ?5, ?6, ?7 WHERE (SELECT COUNT(*) FROM templates WHERE creator_id = ?2) < ?8 ON CONFLICT(code) DO NOTHING').bind(code, c.id, t.name, s, t.slots.length, len, now(), PER_CREATOR).run();
      if (r.meta.changes) return json({ code }, 201);
      if (i === 0 && (await env.DB.prepare('SELECT COUNT(*) AS n FROM templates WHERE creator_id = ?').bind(c.id).first()).n >= PER_CREATOR) fail('too_many', 409);
    }
    fail('busy', 503);
  }
  if ((m = /^\/v1\/templates\/(\d{5,6})$/.exec(p))) {
    if (M === 'GET') {
      await limit(env, 'read', req, 600, 3600); const r = await find(env, m[1]); if (!r) fail('not_found', 404);
      await env.DB.prepare('UPDATE templates SET opens = opens + 1 WHERE code = ?').bind(m[1]).run();
      return json({ code: r.code, handle: r.handle, creator: r.creator, template: JSON.parse(r.body) });
    }
    if (M === 'DELETE') {
      await limit(env, 'write', req, 60, 3600); const c = await me(req, env);
      const r = await env.DB.prepare('DELETE FROM templates WHERE code = ? AND creator_id = ?').bind(m[1], c.id).run(); if (!r.meta.changes) fail('not_found', 404);
      await env.DB.prepare('DELETE FROM reports WHERE code = ?').bind(m[1]).run(); return json({ ok: true });
    }
  }
  if ((m = /^\/v1\/templates\/(\d{5,6})\/report$/.exec(p)) && M === 'POST') {
    await limit(env, 'report', req, 20, DAY); const b = await body(req), why = ['hate', 'sexual', 'violence', 'spam', 'stolen', 'other'].includes(b.reason) ? b.reason : 'other';
    if (!(await find(env, m[1]))) fail('not_found', 404);
    // One voice for each network. A second one takes the template down until someone has looked at it.
    await env.DB.prepare('INSERT INTO reports (code, who, reason, created) VALUES (?, ?, ?, ?) ON CONFLICT DO NOTHING').bind(m[1], await sha(`${m[1]}|${ip(req)}`), why, now()).run();
    await env.DB.prepare('UPDATE templates SET hidden = 1 WHERE code = ?1 AND (SELECT COUNT(*) FROM reports WHERE code = ?1) >= ?2').bind(m[1], HIDE_AT).run();
    return json({ ok: true });
  }
  fail('not_found', 404);
}
async function page(req, env, p) {
  let m;
  if (p === '/') return home();
  if (p === '/privacy') return privacy();
  if (p === '/terms') return terms();
  if (p === '/support') return support();
  if (p === '/t' || p === '/t/') return linkPage(hex(crypto.getRandomValues(new Uint8Array(16))));
  if (p === '/robots.txt') return new Response('User-agent: *\nDisallow: /v1/\n');
  if ((m = /^\/t\/(\d{5,6})$/.exec(p))) { await limit(env, 'page', req, 600, 3600); const r = await find(env, m[1]); return r ? templatePage(r, JSON.parse(r.body)) : missing(); }
  if ((m = /^\/@([a-z0-9_.]{3,20})$/.exec(p.toLowerCase()))) {
    await limit(env, 'page', req, 600, 3600); const c = await env.DB.prepare('SELECT id, handle, name FROM creators WHERE handle = ? AND blocked = 0').bind(m[1]).first(); if (!c) return missing();
    const { results } = await env.DB.prepare('SELECT code, name, body, clips FROM templates WHERE creator_id = ? AND hidden = 0 ORDER BY created DESC LIMIT 60').bind(c.id).all(); return creatorPage(c, results);
  }
  return missing();
}
export default {
  async fetch(req, env) {
    const u = new URL(req.url); let p; try { p = decodeURIComponent(u.pathname); } catch { return missing(); }
    const isApi = p.startsWith('/v1/');
    try {
      if (isApi) return await api(req, env, p, req.method);
      if (req.method !== 'GET' && req.method !== 'HEAD') fail('not_found', 405);
      return await page(req, env, p);
    } catch (e) {
      const known = e instanceof Bad; if (!known) console.error('failed', p, e && e.message);
      const status = known ? e.status : 500, code = known ? e.code : 'internal';
      return isApi ? json({ error: code }, status) : status === 429 ? html('SwiftCut', '<h1>ටිකක් ඉඳලා ආයෙත් බලන්න</h1>', { status, cache: 'no-store' }) : status === 500 ? html('SwiftCut', '<h1>දැන් වැඩ නැහැ. ටිකකින් බලන්න.</h1>', { status, cache: 'no-store' }) : missing();
    }
  },
};
