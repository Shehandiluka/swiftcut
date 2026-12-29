// Runs the Worker itself: a real SQLite in place of D1, a real PostgreSQL behind the same address Supabase would have, and stand-ins for R2, Google, Runway, fal and Apple.
import { createHash, generateKeyPairSync, sign } from 'node:crypto'; import { readdirSync, readFileSync } from 'node:fs'; import { DatabaseSync } from 'node:sqlite';
import worker from '../src/worker.js';
export { worker };
export function d1(only) {
  const db = new DatabaseSync(':memory:'), dir = new URL('../migrations/', import.meta.url); for (const f of readdirSync(dir).sort().slice(0, only)) db.exec(readFileSync(new URL(f, dir), 'utf8'));
  // D1 takes ?1 ?2 or plain ?, always by place.
  const bind = (sql, a) => (/\?\d/.test(sql) ? [Object.fromEntries(a.map((v, i) => [String(i + 1), v]).filter(([k]) => new RegExp(`\\?${k}(?!\\d)`).test(sql)))] : a);
  const prep = (sql, args = []) => ({ bind: (...a) => prep(sql, a), first: async () => db.prepare(sql).get(...bind(sql, args)) ?? null, all: async () => ({ results: db.prepare(sql).all(...bind(sql, args)) }), run: async () => ({ meta: { changes: Number(db.prepare(sql).run(...bind(sql, args)).changes) } }) });
  return { prepare: prep, batch: async (l) => { db.exec('BEGIN'); try { const o = []; for (const s of l) o.push(await s.run()); db.exec('COMMIT'); return o; } catch (e) { db.exec('ROLLBACK'); throw e; } }, raw: db };
}
export function r2() {
  const m = new Map(), up = new Map(), bytes = async (b) => new Uint8Array(await new Response(b).arrayBuffer());
  return { m, async put(k, b, o = {}) { const d = await bytes(b); if (o.sha256 && createHash('sha256').update(d).digest('hex') !== o.sha256) throw new Error('checksum'); m.set(k, d); return { size: d.length }; },
    async get(k, o = {}) { const d = m.get(k); if (!d) return null; const r = /bytes=(\d+)-(\d*)/.exec(o.range?.get?.('range') ?? ''); if (!r) return { size: d.length, body: new Response(d).body }; const a = Number(r[1]), b = r[2] ? Number(r[2]) : d.length - 1; return { size: d.length, range: { offset: a, length: b - a + 1 }, body: new Response(d.slice(a, b + 1)).body }; },
    async delete(k) { for (const x of [k].flat()) m.delete(x); }, async list({ prefix, limit = 1000 }) { const l = [...m.keys()].filter((k) => k.startsWith(prefix)); return { objects: l.slice(0, limit).map((key) => ({ key })), truncated: l.length > limit, cursor: 'x' }; },
    async createMultipartUpload(k) { const id = 'up' + up.size; up.set(id, { k, p: new Map() }); return { uploadId: id }; },
    resumeMultipartUpload(k, id) { const u = up.get(id); if (u?.k !== k) return { uploadPart: async () => { throw new Error('no'); }, complete: async () => { throw new Error('no'); } }; return { uploadPart: async (n, b) => { u.p.set(n, await bytes(b)); return { etag: 'e' + n }; }, complete: async (l) => { const d = Buffer.concat(l.map((x) => u.p.get(x.partNumber))); m.set(k, new Uint8Array(d)); return { size: d.length }; } }; } };
}
const { publicKey, privateKey } = generateKeyPairSync('ec', { namedCurve: 'P-256' }), other = generateKeyPairSync('ec', { namedCurve: 'P-256' }), b64 = (o) => Buffer.from(typeof o === 'string' ? o : JSON.stringify(o)).toString('base64url');
export const SB = 'https://sb.test';
export const jwt = (sub, o = {}, h = {}, key = privateKey) => { const s = b64({ alg: 'ES256', kid: 'k1', typ: 'JWT', ...h }) + '.' + b64({ iss: SB + '/auth/v1', aud: 'authenticated', role: 'authenticated', sub, email: 'a@b.c', exp: Math.floor(Date.now() / 1000) + 600, ...o }); return s + '.' + sign('sha256', Buffer.from(s), { key, dsaEncoding: 'ieee-p1363' }).toString('base64url'); };
export const strange = other.privateKey, jwk = publicKey.export({ format: 'jwk' });
/// Everything the Worker asks of the outside world. A request nobody expects fails the test.
export function outside({ pg, ...more } = {}) {
  const log = []; globalThis.fetch = async (u, i = {}) => {
    const url = String(u), M = i.method ?? 'GET', b = typeof i.body === 'string' ? JSON.parse(i.body) : null; log.push({ url, M, b, h: i.headers }); const J = (o, status = 200) => new Response(JSON.stringify(o), { status, headers: { 'content-type': 'application/json' } });
    if (url === SB + '/auth/v1/.well-known/jwks.json') return J({ keys: [{ ...jwk, kid: 'k1', alg: 'ES256' }] });
    if (pg && url.startsWith(SB + '/rest/v1/rpc/')) { try { return J(await pg.rpc(url.split('/').pop(), b.p)); } catch (e) { return J({ message: e.message }, 400); } }
    if (pg && url.startsWith(SB + '/auth/v1/admin/users/') && M === 'DELETE') { await pg.psql(`delete from auth.users where id = '${url.split('/').pop()}'`); return J({}); }
    for (const [k, f] of Object.entries(more)) if (url.includes(k)) return f({ url, M, b, J, h: i.headers }); throw new Error('unexpected request ' + url);
  }; return log;
}
export const env = (o = {}) => ({ DB: d1(), HASH_SECRET: 'h'.repeat(40), ADMIN_TOKEN: 'a'.repeat(40), BUNDLE_ID: 'com.swiftlabslk.swiftcut', ...o });
export const full = (o = {}) => env({ MEDIA: r2(), SUPABASE_URL: SB, SUPABASE_ANON_KEY: 'sb_publishable_x', SUPABASE_SERVICE_KEY: 'sb_secret_x', RUNWAY_API_KEY: 'rk', FAL_KEY: 'fk', GEMINI_API_KEY: 'gk', STORE_SANDBOX: 'allow', ...o });
export const call = async (e, M, p, b, { token, ip = '1.1.1.1', type = 'application/json', h = {} } = {}) => {
  const raw = b instanceof Uint8Array || typeof b === 'string', r = await worker.fetch(new Request(p.startsWith('https://') ? p : 'https://x' + p, { method: M, headers: { 'cf-connecting-ip': ip, ...(b !== undefined ? { 'content-type': type } : {}), ...(token ? { authorization: 'Bearer ' + token } : {}), ...h }, body: b === undefined ? undefined : raw ? b : JSON.stringify(b) }), e, {});
  const d = Buffer.from(await r.arrayBuffer()), t = d.toString(); let j; try { j = JSON.parse(t); } catch {} return { status: r.status, j, t, d, h: r.headers };
};
