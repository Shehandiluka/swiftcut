import { rpc, user } from './auth.js';
import { text } from './clean.js';
import { file } from './studio.js';
import { body, fail, int, iso, json, limit, UUID } from './util.js';
const HASH = /^[0-9a-f]{64}$/, PART = 32 * 1024 * 1024, SINGLE = 64 * 1024 * 1024, MOST = 5 * 1024 ** 3;
const files = (l, max) => (Array.isArray(l) && l.length <= max ? l.map((f) => ({ ...(f?.name !== undefined ? { name: name(f.name) } : {}), sha256: HASH.test(f?.sha256 ?? '') ? f.sha256 : fail('bad_request'), bytes: int(f?.bytes, 0, MOST) })) : fail('bad_request'));
const name = (n) => (typeof n === 'string' && n.length <= 200 && !/[/\\\u0000-\u001f]/.test(n) && !n.startsWith('.') ? n : fail('bad_request'));
const date = (p) => ({ ...p, updated: iso(p.updated) });
export async function sync(req, env, p, M, u) {
  if (!/^\/v1\/(projects|assets)(\/|$)/.test(p)) return null; const me = await user(req, env), id = me.id; await limit(env, 'sync', id, 6000, 3600); let m;
  if (p === '/v1/projects' && M === 'GET') return json({ projects: (await rpc(env, 'projects', { user: id })).projects.map(date) });
  if ((m = /^\/v1\/projects\/([^/]+)$/.exec(p)) && UUID.test(m[1])) {
    if (M === 'GET') { const r = u.searchParams.get('revision'); { const g = await rpc(env, 'project_get', { user: id, id: m[1], ...(r ? { revision: /^\d{1,7}$/.test(r) ? Number(r) : fail('bad_request') } : {}) }); return json({ ...date(g), revisions: g.revisions.map((v) => ({ ...v, at: iso(v.at) })) }); } }
    if (M === 'DELETE') return json(await rpc(env, 'project_delete', { user: id, id: m[1] }));
    if (M === 'PUT') {
      const b = await body(req), n = b.manifest, l = files(n?.files, 3000); if (n.format !== 'swiftcut.project' || !l.every((f) => f.name) || new Set(l.map((f) => f.name)).size !== l.length || !l.some((f) => f.name === 'project.json')) fail('bad_request');
      return json(date(await rpc(env, 'project_save', { user: id, id: m[1], name: [...text(b.name ?? '', 1000)].slice(0, 100).join(''), base: int(b.base, 0, 1e7), manifest: { format: n.format, version: int(n.version, 1, 1000), files: l } })));
    }
  }
  if (p === '/v1/assets/missing' && M === 'POST') return json(await rpc(env, 'assets_missing', { user: id, files: files((await body(req)).files, 3000) }));
  if ((m = /^\/v1\/assets\/([0-9a-f]{64})(?:\/(parts|complete)(?:\/(\d{1,3}))?)?$/.exec(p))) {
    const h = m[1], key = `u/${id}/a/${h}`, begin = (bytes) => rpc(env, 'asset_begin', { user: id, sha256: h, bytes }), end = (ok) => rpc(env, 'asset_end', { user: id, sha256: h, ok });
    if (!m[2] && M === 'GET') { await rpc(env, 'asset_get', { user: id, sha256: h }); return file(env, key, req, 'application/octet-stream'); }
    if (!m[2] && M === 'PUT') {
      const bytes = int(Number(req.headers.get('x-bytes') ?? req.headers.get('content-length')), 1, SINGLE); if (Number(req.headers.get('content-length') ?? bytes) !== bytes) fail('bad_request'); if ((await begin(bytes)).ready) { await req.body?.cancel(); return json({ ok: true }); }
      // The store itself compares what arrived with its fingerprint, and keeps nothing that differs.
      try { const o = await env.MEDIA.put(key, req.body, { sha256: h }); if (o.size !== bytes) { await env.MEDIA.delete(key); fail('bad_file'); } } catch (e) { await end(false); if (e.code) throw e; fail('bad_file'); }
      await end(true); return json({ ok: true });
    }
    // Long videos come in pieces, because one request can't be that large. Their fingerprint is checked by the phone that brings them down again.
    if (m[2] === 'parts' && !m[3] && M === 'POST') { const n = int((await body(req)).bytes, 1, MOST); if ((await begin(n)).ready) return json({ ready: true }); return json({ upload: (await env.MEDIA.createMultipartUpload(key)).uploadId, part: PART }); }
    const up = u.searchParams.get('upload') ?? ''; if (m[2] && (!up || up.length > 1200)) fail('bad_request');
    if (m[2] === 'parts' && M === 'PUT') { const n = int(Number(m[3]), 1, 160), size = int(Number(req.headers.get('content-length')), 1, PART); void size; try { const r = await env.MEDIA.resumeMultipartUpload(key, up).uploadPart(n, req.body); return json({ n, etag: r.etag }); } catch { fail('bad_file'); } }
    if (m[2] === 'complete' && M === 'POST') {
      const b = await body(req), l = Array.isArray(b.parts) && b.parts.length && b.parts.length <= 160 ? b.parts.map((x) => ({ partNumber: int(x?.n, 1, 160), etag: typeof x?.etag === 'string' && x.etag.length < 200 ? x.etag : fail('bad_request') })) : fail('bad_request'), n = int(b.bytes, 1, MOST);
      let o; try { o = await env.MEDIA.resumeMultipartUpload(key, up).complete(l); } catch { await end(false); fail('bad_file'); } if (o.size !== n) { await env.MEDIA.delete(key); await end(false); fail('bad_file'); }
      await begin(n); await end(true); return json({ ok: true });
    }
  }
  return null;
}
/// Files no project uses any more.
export async function sweep(env) { const { files: l } = await rpc(env, 'assets_sweep', {}); for (let i = 0; i < l.length; i += 500) await env.MEDIA.delete(l.slice(i, i + 500).map((f) => `u/${f.user}/a/${f.sha256}`)); return l.length; }
export async function wipe(env, id) { let cursor; do { const l = await env.MEDIA.list({ prefix: `u/${id}/`, cursor, limit: 500 }); if (l.objects.length) await env.MEDIA.delete(l.objects.map((o) => o.key)); cursor = l.truncated ? l.cursor : null; } while (cursor); }
