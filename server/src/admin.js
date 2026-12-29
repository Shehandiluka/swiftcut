// The desk where people look at what was published. Every decision is written down.
import { admin as allow, rpc } from './auth.js';
import { text } from './clean.js';
import { log } from './gallery.js';
import { body, fail, int, json, limit, now, place, UUID } from './util.js';
export async function admin(req, env, p, M) {
  if (!p.startsWith('/v1/admin/')) return null; await limit(env, 'admin', place(req), 600, 3600); allow(req, env); const D = env.DB; let m;
  if (p === '/v1/admin/queue' && M === 'GET') {
    const cols = 't.code, t.name, t.about, t.version, t.status, t.hidden, t.uses, t.clips, t.length, t.categories, t.premium, t.featured, t.body, c.handle', from = 'FROM templates t JOIN creators c ON c.id = t.creator_id';
    const [review, reported, claims] = await Promise.all([D.prepare(`SELECT ${cols} ${from} WHERE t.status = 'in_review' AND t.hidden = 0 AND c.blocked = 0 ORDER BY t.updated LIMIT 50`).all(), D.prepare(`SELECT ${cols}, (SELECT COUNT(*) FROM reports r WHERE r.code = t.code) AS reports, (SELECT GROUP_CONCAT(DISTINCT reason) FROM reports r WHERE r.code = t.code) AS reasons ${from} WHERE t.hidden = 1 OR EXISTS (SELECT 1 FROM reports r WHERE r.code = t.code) ORDER BY t.hidden DESC, reports DESC LIMIT 50`).all(), D.prepare("SELECT * FROM claims WHERE status = 'open' ORDER BY created LIMIT 50").all()]);
    const words = (t) => { const { body: s, ...r } = t, b = JSON.parse(s); return { ...r, words: b.texts.map((x) => x.text), music: (b.sounds ?? []).map((x) => x.id).concat(b.music ?? []) }; }; return json({ review: review.results.map(words), reported: reported.results.map(words), claims: claims.results });
  }
  if ((m = /^\/v1\/admin\/templates\/(\d{5,6})$/.exec(p)) && M === 'POST') {
    const b = await body(req), note = text(b.note ?? '', 300), code = m[1], set = { approve: "status = 'listed', listed = ?2, reviewed = 1, hidden = 0", reject: "status = 'rejected', reviewed = 1, featured = 0", hide: 'hidden = 1, featured = 0', restore: 'hidden = 0, reviewed = 1', feature: 'featured = ?2', unfeature: 'featured = 0', premium: 'premium = 1', free: 'premium = 0' }[Object.hasOwn(b, 'action') ? b.action : ''];
    if (!set || !['approve', 'reject', 'hide', 'restore', 'feature', 'unfeature', 'premium', 'free'].includes(b.action)) fail('bad_request');
    // Approving needs the version that was looked at, so one changed in the meantime isn't let through.
    const r = await D.prepare(`UPDATE templates SET ${set} WHERE code = ?1 AND ?2 > 0 AND version = COALESCE(?3, version)${b.action === 'feature' ? " AND status = 'listed'" : ''}`).bind(code, now(), b.action === 'approve' ? int(b.version, 1, 1e6) : null).run(); if (!r.meta.changes) fail('not_found', 404);
    await D.batch([log(env, b.action, code, note), ...(['approve', 'restore'].includes(b.action) ? [D.prepare('DELETE FROM reports WHERE code = ?').bind(code)] : [])]); return json({ ok: true });
  }
  if ((m = /^\/v1\/admin\/creators\/([a-z0-9_.]{3,20})$/.exec(p)) && M === 'POST') { const b = await body(req); if (!['block', 'unblock'].includes(b.action)) fail('bad_request'); const r = await D.prepare('UPDATE creators SET blocked = ? WHERE handle = ?').bind(b.action === 'block' ? 1 : 0, m[1]).run(); if (!r.meta.changes) fail('not_found', 404); await log(env, b.action, '@' + m[1], text(b.note ?? '', 300)).run(); return json({ ok: true }); }
  if ((m = /^\/v1\/admin\/claims\/([0-9a-f-]{36})$/.exec(p)) && M === 'POST') {
    const b = await body(req), note = text(b.note ?? '', 300); if (!['uphold', 'refuse'].includes(b.action) || note.length < 3) fail('bad_request'); const c = await D.prepare("SELECT code FROM claims WHERE id = ? AND status = 'open'").bind(m[1]).first(); if (!c) fail('not_found', 404); const up = b.action === 'uphold';
    await D.batch([D.prepare('UPDATE claims SET status = ?, note = ? WHERE id = ?').bind(up ? 'upheld' : 'refused', note, m[1]), log(env, 'claim_' + b.action, c.code, note), ...(up ? [D.prepare("UPDATE templates SET hidden = 1, featured = 0, status = 'rejected' WHERE code = ?").bind(c.code)] : [])]); return json({ ok: true });
  }
  if ((m = /^\/v1\/admin\/music\/([a-z0-9-]{1,39})$/.exec(p)) && (M === 'PUT' || M === 'DELETE')) {
    // A track whose licence has ended or is disputed: nothing new may use it, and templates that do are hidden.
    if (M === 'DELETE') { await D.batch([D.prepare('DELETE FROM music_blocks WHERE id = ?').bind(m[1]), log(env, 'music_allowed', m[1])]); return json({ ok: true }); }
    const why = text((await body(req)).reason ?? '', 200); if (why.length < 3) fail('bad_request'); const q = `"${m[1]}"`; const r = await D.batch([D.prepare('INSERT INTO music_blocks (id, reason, created) VALUES (?, ?, ?) ON CONFLICT(id) DO UPDATE SET reason = excluded.reason').bind(m[1], why, now()), D.prepare("UPDATE templates SET hidden = 1 WHERE instr(body, '\"music\":' || ?1) > 0 OR instr(body, '{\"id\":' || ?1) > 0").bind(q), log(env, 'music_blocked', m[1], why)]); return json({ ok: true, hidden: r?.[1]?.meta?.changes ?? null });
  }
  if (p === '/v1/admin/credits' && M === 'POST') { const b = await body(req); if (!UUID.test(b.user ?? '')) fail('bad_request'); return json(await rpc(env, 'credits_adjust', { user: b.user.toLowerCase(), amount: int(b.amount, -5000, 5000), reason: text(b.reason ?? '', 200), ref: text(b.ref ?? '', 80), actor: 'admin' })); }
  if (p === '/v1/admin/stats' && M === 'GET') {
    const n = async (q) => (await D.prepare(q).first()).n, [creators, templates, listed, hidden, uses, claims, top, history] = await Promise.all([n('SELECT COUNT(*) AS n FROM creators'), n('SELECT COUNT(*) AS n FROM templates'), n("SELECT COUNT(*) AS n FROM templates WHERE status = 'listed' AND hidden = 0"), n('SELECT COUNT(*) AS n FROM templates WHERE hidden = 1'), n(`SELECT COALESCE(SUM(n), 0) AS n FROM template_uses WHERE day * 86400 > ${now() - 7 * 86400}`), n("SELECT COUNT(*) AS n FROM claims WHERE status = 'open'"), D.prepare('SELECT code, name, uses, favourites FROM templates ORDER BY uses DESC LIMIT 10').all(), D.prepare('SELECT at, action, target, note FROM moderation ORDER BY id DESC LIMIT 50').all()]);
    return json({ creators, templates, listed, hidden, usesThisWeek: uses, openClaims: claims, top: top.results, history: history.results, accounts: env.SUPABASE_SERVICE_KEY ? await rpc(env, 'stats', {}).catch(() => null) : null });
  }
  return null;
}
