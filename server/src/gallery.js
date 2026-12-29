import { creator, user, who } from './auth.js';
import { categories, CATEGORIES, handle, rude, template, text } from './clean.js';
import { check } from './music.js';
import { body, DAY, fail, int, json, limit, mac, now, place, sha, token } from './util.js';
const PER_CREATOR = 100, PAGE = 24, HIDE_NEW = 3, HIDE_REVIEWED = 6;
export const LIVE = 'FROM templates t JOIN creators c ON c.id = t.creator_id WHERE t.hidden = 0 AND c.blocked = 0';
const COLUMNS = 't.code, t.name, t.clips, t.length, t.uses, t.stars, t.ratings, t.favourites, t.categories, t.premium, t.version, t.about, t.created, t.status, t.hidden, c.handle, c.name AS creator';
const item = (t, own) => ({ code: t.code, name: t.name, handle: t.handle, creator: t.creator, clips: t.clips, length: t.length, uses: t.uses, rating: t.ratings >= 3 || own ? (t.ratings ? Math.round((t.stars / t.ratings) * 10) / 10 : null) : null, ratings: t.ratings, favourites: t.favourites, categories: t.categories.split(',').filter(Boolean), premium: !!t.premium, version: t.version, about: t.about, at: new Date(t.created * 1000).toISOString().replace('.000', ''), ...(own ? { status: t.hidden ? 'hidden' : t.status } : {}) });
export const find = (env, code) => env.DB.prepare(`SELECT ${COLUMNS}, t.body, t.creator_id, t.reviewed ${LIVE} AND t.code = ?`).bind(code).first();
const parse = (r) => JSON.parse(r.body);
const log = (env, action, target, note = '') => env.DB.prepare('INSERT INTO moderation (at, action, target, note) VALUES (?, ?, ?, ?)').bind(now(), action, target, note);

/// What a phone sends when publishing, checked and ready to store.
async function sheet(req, env) {
  const b = await body(req), t = template(b.template); await check(env, t);
  const about = text(b.about ?? '', 300); if (rude(about)) fail('not_allowed');
  return { t, s: JSON.stringify(t), about, cats: ',' + categories(b.categories ?? []).map((c) => c + ',').join(''), status: b.list === true ? 'in_review' : 'code_only', length: t.slots.reduce((a, x) => a + x.length, 0) };
}
async function list(req, env, u) {
  await limit(env, 'read', place(req), 3000, 3600);
  const q = u.searchParams, sort = ['featured', 'trending', 'new'].includes(q.get('sort')) ? q.get('sort') : 'new', cat = q.get('category'), after = Math.min(2000, Math.max(0, parseInt(q.get('after') ?? '0', 10) || 0)), words = (q.get('q') ?? '').slice(0, 60).trim().replace(/[\\%_]/g, (c) => '\\' + c);
  if (cat && !CATEGORIES.includes(cat)) return json({ templates: [] });
  const args = [now() - 7 * DAY]; let where = " AND t.status = 'listed'"; if (cat) { args.push(`%,${cat},%`); where += ` AND t.categories LIKE ?${args.length}`; }
  if (words) { args.push(`%${words}%`); where += ` AND (t.name LIKE ?${args.length} ESCAPE '\\' OR c.handle LIKE ?${args.length} ESCAPE '\\' OR t.about LIKE ?${args.length} ESCAPE '\\')`; } if (sort === 'featured') where += ' AND t.featured > 0';
  const order = { featured: 't.featured DESC', trending: '(SELECT COALESCE(SUM(n), 0) FROM template_uses x WHERE x.code = t.code AND x.day * 86400 > ?1) DESC, t.uses DESC, t.listed DESC', new: 't.listed DESC' }[sort];
  const { results } = await env.DB.prepare(`SELECT ${COLUMNS}, t.body ${LIVE}${where} AND ?1 > 0 ORDER BY ${order}, t.code LIMIT ${PAGE + 1} OFFSET ${after}`).bind(...args).all();
  let room = 1_500_000; const out = results.slice(0, PAGE).map((r) => ({ ...item(r), ...((room -= r.body.length) > 0 ? { template: parse(r) } : {}) }));
  return json({ templates: out, ...(results.length > PAGE ? { next: String(after + PAGE) } : {}) });
}
const published = async (env, id, own) => (await env.DB.prepare(`SELECT ${COLUMNS} FROM templates t JOIN creators c ON c.id = t.creator_id WHERE t.creator_id = ? ${own ? '' : "AND t.hidden = 0 AND t.status <> 'rejected'"} ORDER BY t.created DESC LIMIT 100`).bind(id).all()).results.map((r) => item(r, own));
const wipe = (env, id) => ['reports', 'template_versions', 'template_uses', 'template_ratings', 'template_favourites'].map((t) => env.DB.prepare(`DELETE FROM ${t} WHERE code IN (SELECT code FROM templates WHERE creator_id = ?)`).bind(id)).concat([env.DB.prepare('DELETE FROM templates WHERE creator_id = ?').bind(id), env.DB.prepare('DELETE FROM creators WHERE id = ?').bind(id)]);
/// Everything a person has in the public part, by their creator profile and by name of actor.
export async function forget(env, { id, actor }) { await env.DB.batch([...(id ? wipe(env, id) : []), env.DB.prepare('UPDATE templates SET stars = stars - (SELECT stars FROM template_ratings r WHERE r.code = templates.code AND r.actor = ?1), ratings = ratings - 1 WHERE code IN (SELECT code FROM template_ratings WHERE actor = ?1)').bind(actor), env.DB.prepare('UPDATE templates SET favourites = favourites - 1 WHERE code IN (SELECT code FROM template_favourites WHERE actor = ?)').bind(actor), env.DB.prepare('DELETE FROM template_ratings WHERE actor = ?').bind(actor), env.DB.prepare('DELETE FROM template_favourites WHERE actor = ?').bind(actor)]); }

export async function gallery(req, env, p, M, u) {
  let m; const write = () => limit(env, 'write', place(req), 120, 3600);
  if (p === '/v1/creators' && M === 'POST') {
    await limit(env, 'join', place(req), 20, DAY);
    const b = await body(req), h = handle(b.handle), n = text(b.name ?? '', 40); if (!n) fail('no_name'); if (rude(n)) fail('not_allowed'); if (b.agreed !== true) fail('terms');
    const account = req.headers.has('authorization') ? await user(req, env) : null, id = crypto.randomUUID(), t = account ? null : token();
    const r = await env.DB.prepare('INSERT INTO creators (id, token_hash, handle, name, created, user_id) VALUES (?, ?, ?, ?, ?, ?) ON CONFLICT DO NOTHING').bind(id, t ? await sha(t) : 'account:' + id, h, n, now(), account?.id ?? null).run();
    if (!r.meta.changes) fail('handle_taken', 409);
    return json({ ...(t ? { token: t } : {}), handle: h, name: n }, 201);
  }
  if (p === '/v1/me/link' && M === 'POST') {
    // A profile made before signing in moves to the account. The phone's own token stops working.
    await write(); const a = await user(req, env), b = await body(req); if (!/^[0-9a-f]{64}$/.test(b.token ?? '')) fail('bad_request');
    const c = await env.DB.prepare('SELECT id FROM creators WHERE token_hash = ? AND user_id IS NULL AND blocked = 0').bind(await sha(b.token)).first(); if (!c) fail('not_found', 404);
    const r = await env.DB.prepare('UPDATE OR IGNORE creators SET user_id = ?1, token_hash = ?2 WHERE id = ?3 AND user_id IS NULL').bind(a.id, 'account:' + c.id, c.id).run(); if (!r.meta.changes) fail('too_many', 409); return json({ ok: true });
  }
  if (p === '/v1/me') {
    if (M === 'GET') { await limit(env, 'read', place(req), 3000, 3600); const { creator: c } = await creator(req, env); return json({ handle: c.handle, name: c.name, about: c.about, templates: await published(env, c.id, true) }); }
    if (M === 'PATCH') { await write(); const { creator: c } = await creator(req, env), b = await body(req), n = text(b.name ?? '', 40), a = text(b.about ?? '', 160); if (!n) fail('no_name'); if (rude(n) || rude(a)) fail('not_allowed'); await env.DB.prepare('UPDATE creators SET name = ?, about = ? WHERE id = ?').bind(n, a, c.id).run(); return json({ ok: true }); }
    if (M === 'DELETE') { await write(); const w = await creator(req, env); await forget(env, { id: w.creator.id, actor: w.actor }); return json({ ok: true }); }
  }
  if ((m = /^\/v1\/creators\/([a-z0-9_.]{3,20})$/.exec(p)) && M === 'GET') {
    await limit(env, 'read', place(req), 3000, 3600); const c = await env.DB.prepare('SELECT id, handle, name, about FROM creators WHERE handle = ? AND blocked = 0').bind(m[1]).first(); if (!c) fail('not_found', 404);
    const l = await published(env, c.id, false); return json({ handle: c.handle, name: c.name, about: c.about, templates: l, uses: l.reduce((a, t) => a + t.uses, 0) });
  }
  if (p === '/v1/templates' && M === 'GET') return list(req, env, u);
  if (p === '/v1/templates' && M === 'POST') {
    await write(); const { creator: c } = await creator(req, env), x = await sheet(req, env); x.t.version = 1; x.s = JSON.stringify(x.t);
    for (let i = 0; i < 12; i++) {
      // Five digits are easy to read off a video. Six when five begin to run out.
      const span = i < 8 ? 90000 : 900000, code = String(span / 9 + (crypto.getRandomValues(new Uint32Array(1))[0] % span));
      const r = await env.DB.prepare(`INSERT INTO templates (code, creator_id, name, body, clips, length, created, updated, status, about, categories)
        SELECT ?1, ?2, ?3, ?4, ?5, ?6, ?7, ?7, ?9, ?10, ?11 WHERE (SELECT COUNT(*) FROM templates WHERE creator_id = ?2) < ?8 ON CONFLICT(code) DO NOTHING`).bind(code, c.id, x.t.name, x.s, x.t.slots.length + (x.t.overlays?.length ?? 0), x.length, now(), PER_CREATOR, x.status, x.about, x.cats).run();
      if (r.meta.changes) { await env.DB.prepare('INSERT INTO template_versions (code, version, body, created) VALUES (?, 1, ?, ?)').bind(code, x.s, now()).run(); return json({ code, version: 1, status: x.status }, 201); }
      if (i === 0 && (await env.DB.prepare('SELECT COUNT(*) AS n FROM templates WHERE creator_id = ?').bind(c.id).first()).n >= PER_CREATOR) fail('too_many', 409);
    }
    fail('busy', 503);
  }
  if ((m = /^\/v1\/templates\/(\d{5,6})(?:\/(use|favourite|rating|report))?$/.exec(p))) {
    const code = m[1], what = m[2];
    if (!what && M === 'GET') { await limit(env, 'read', place(req), 3000, 3600); const r = await find(env, code); if (!r) fail('not_found', 404); await env.DB.prepare('UPDATE templates SET opens = opens + 1 WHERE code = ?').bind(code).run(); return json({ ...item(r), template: parse(r) }); }
    if (!what && M === 'PUT') {
      // A new version keeps its code. It is looked at again before it goes back on the lists; a hidden one stays hidden.
      await write(); const { creator: c } = await creator(req, env), old = await env.DB.prepare('SELECT version FROM templates WHERE code = ? AND creator_id = ?').bind(code, c.id).first(); if (!old) fail('not_found', 404);
      const x = await sheet(req, env), v = old.version + 1; x.t.version = v; x.s = JSON.stringify(x.t);
      const r = await env.DB.prepare('UPDATE templates SET name = ?1, body = ?2, clips = ?3, length = ?4, updated = ?5, version = ?6, status = ?7, about = ?8, categories = ?9, reviewed = 0, featured = 0 WHERE code = ?10 AND creator_id = ?11 AND version = ?12').bind(x.t.name, x.s, x.t.slots.length + (x.t.overlays?.length ?? 0), x.length, now(), v, x.status, x.about, x.cats, code, c.id, old.version).run(); if (!r.meta.changes) fail('busy', 409);
      await env.DB.batch([env.DB.prepare('INSERT INTO template_versions (code, version, body, created) VALUES (?, ?, ?, ?)').bind(code, v, x.s, now()), env.DB.prepare('DELETE FROM template_versions WHERE code = ? AND version <= ?').bind(code, v - 10)]); return json({ code, version: v, status: x.status });
    }
    if (!what && M === 'DELETE') { await write(); const { creator: c } = await creator(req, env); const r = await env.DB.prepare('DELETE FROM templates WHERE code = ? AND creator_id = ?').bind(code, c.id).run(); if (!r.meta.changes) fail('not_found', 404); await env.DB.batch(['reports', 'template_versions', 'template_uses', 'template_ratings', 'template_favourites'].map((t) => env.DB.prepare(`DELETE FROM ${t} WHERE code = ?`).bind(code))); return json({ ok: true }); }
    const t = what && (await find(env, code)); if (!t) fail('not_found', 404);
    if (what === 'use' && M === 'POST') {
      // Ten a day from one place move the count, so nobody can push their own to the top from one phone.
      await limit(env, 'use:' + code, place(req), 10, DAY); await env.DB.batch([env.DB.prepare('UPDATE templates SET uses = uses + 1 WHERE code = ?').bind(code), env.DB.prepare('INSERT INTO template_uses (code, day, n) VALUES (?, ?, 1) ON CONFLICT(code, day) DO UPDATE SET n = n + 1').bind(code, Math.floor(now() / DAY))]); return json({ ok: true });
    }
    if (what === 'favourite' && (M === 'PUT' || M === 'DELETE')) {
      await limit(env, 'mark', place(req), 600, 3600); const { actor } = await who(req, env), r = await (M === 'PUT' ? env.DB.prepare('INSERT INTO template_favourites (code, actor, created) VALUES (?, ?, ?) ON CONFLICT DO NOTHING').bind(code, actor, now()) : env.DB.prepare('DELETE FROM template_favourites WHERE code = ? AND actor = ?').bind(code, actor)).run();
      if (r.meta.changes) await env.DB.prepare('UPDATE templates SET favourites = (SELECT COUNT(*) FROM template_favourites WHERE code = ?1) WHERE code = ?1').bind(code).run(); return json({ ok: true });
    }
    if (what === 'rating' && M === 'PUT') {
      await limit(env, 'mark', place(req), 600, 3600); const w = await who(req, env), n = int((await body(req)).stars, 1, 5); if (w.creator?.id === t.creator_id) fail('not_allowed', 403);
      await env.DB.batch([env.DB.prepare('INSERT INTO template_ratings (code, actor, stars, created) VALUES (?, ?, ?, ?) ON CONFLICT(code, actor) DO UPDATE SET stars = excluded.stars').bind(code, w.actor, n, now()), env.DB.prepare('UPDATE templates SET stars = (SELECT COALESCE(SUM(stars), 0) FROM template_ratings WHERE code = ?1), ratings = (SELECT COUNT(*) FROM template_ratings WHERE code = ?1) WHERE code = ?1').bind(code)]); return json({ ok: true });
    }
    if (what === 'report' && M === 'POST') {
      await limit(env, 'report', place(req), 20, DAY); const b = await body(req), why = ['hate', 'sexual', 'violence', 'spam', 'stolen', 'other'].includes(b.reason) ? b.reason : 'other';
      await env.DB.prepare('INSERT INTO reports (code, who, reason, created) VALUES (?, ?, ?, ?) ON CONFLICT DO NOTHING').bind(code, await mac(env, 'report', `${code}|${place(req)}`), why, now()).run();
      // One voice for each network. Something nobody has looked at yet goes down after three; something we have approved needs more, and more still when many people use it, so a small group can't take it down.
      const need = t.reviewed ? Math.max(HIDE_REVIEWED, Math.ceil(t.uses / 100)) : HIDE_NEW, r = await env.DB.prepare('UPDATE templates SET hidden = 1 WHERE code = ?1 AND hidden = 0 AND (SELECT COUNT(*) FROM reports WHERE code = ?1) >= ?2').bind(code, need).run();
      if (r.meta.changes) await log(env, 'auto_hidden', code).run(); return json({ ok: true });
    }
  }
  if (p === '/v1/claims' && M === 'POST') return json(await claim(env, req, await body(req)), 201);
  return null;
}
/// Someone says a template holds their work. A person reads it; nothing is taken down by the form itself.
export async function claim(env, req, b) {
  await limit(env, 'claim', place(req), 5, DAY); const f = (k, max, min = 2) => { const s = text(b[k] ?? '', max); return s.length >= min ? s : fail('bad_request'); };
  const code = String(b.code ?? ''), email = f('email', 120); if (!/^\d{5,6}$/.test(code) || !/^[^\s@<>"]+@[^\s@<>"]+\.[^\s@<>"]+$/.test(email) || (b.agreed !== true && b.agreed !== 'yes')) fail('bad_request');
  const v = [f('name', 100), email, f('work', 1000, 5), f('statement', 1000, 5)]; if (!(await env.DB.prepare('SELECT 1 AS x FROM templates WHERE code = ?').bind(code).first())) fail('not_found', 404);
  const id = crypto.randomUUID(); await env.DB.prepare('INSERT INTO claims (id, code, name, email, work, statement, created) VALUES (?, ?, ?, ?, ?, ?, ?)').bind(id, code, ...v, now()).run(); return { id };
}
export { log };
