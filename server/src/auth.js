// Who is asking. Two kinds of secret: a Supabase sign-in token, or the random token a phone was given with its creator profile.
import { fail, now, same, sha, UUID } from './util.js';
const un = () => fail('unauthorized', 401), b64 = (s) => Uint8Array.from(atob(s.replace(/-/g, '+').replace(/_/g, '/')), (c) => c.charCodeAt(0)), part = (s) => JSON.parse(new TextDecoder().decode(b64(s)));
const bearer = (req) => /^Bearer ([\w.-]{20,4000})$/.exec(req.headers.get('authorization') || '')?.[1];
let keys = { url: '', at: 0, list: [] };
async function jwks(env, kid) {
  const url = env.SUPABASE_URL + '/auth/v1/.well-known/jwks.json';
  if (keys.url !== url || now() - keys.at > 600 || (!keys.list.some((k) => k.kid === kid) && now() - keys.at > 30)) {
    const r = await fetch(url, { signal: AbortSignal.timeout(8000) }); if (!r.ok) fail('unavailable', 503);
    keys = { url, at: now(), list: (await r.json()).keys ?? [] };
  }
  return keys.list.find((k) => k.kid === kid);
}
/// Checks the signature, who issued it, whom it is for and when it ends. The kind of signature is chosen by us, never by the token.
export async function user(req, env) {
  const t = bearer(req); if (!t || !env.SUPABASE_URL) un(); const p = t.split('.'); if (p.length !== 3) un();
  let h, c, sig; try { h = part(p[0]); c = part(p[1]); sig = b64(p[2]); } catch { un(); }
  const data = new TextEncoder().encode(p[0] + '.' + p[1]); let ok = false;
  if (h.alg === 'ES256') { const k = await jwks(env, h.kid); if (k?.kty !== 'EC' || k.crv !== 'P-256') un(); ok = await crypto.subtle.verify({ name: 'ECDSA', hash: 'SHA-256' }, await crypto.subtle.importKey('jwk', { kty: k.kty, crv: k.crv, x: k.x, y: k.y }, { name: 'ECDSA', namedCurve: 'P-256' }, false, ['verify']), sig, data); }
  else if (h.alg === 'RS256') { const k = await jwks(env, h.kid); if (k?.kty !== 'RSA') un(); ok = await crypto.subtle.verify('RSASSA-PKCS1-v1_5', await crypto.subtle.importKey('jwk', { kty: k.kty, n: k.n, e: k.e }, { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' }, false, ['verify']), sig, data); }
  else if (h.alg === 'HS256' && env.SUPABASE_JWT_SECRET?.length >= 32) ok = await crypto.subtle.verify('HMAC', await crypto.subtle.importKey('raw', new TextEncoder().encode(env.SUPABASE_JWT_SECRET), { name: 'HMAC', hash: 'SHA-256' }, false, ['verify']), sig, data);
  if (!ok || c.iss !== env.SUPABASE_URL + '/auth/v1' || c.aud !== 'authenticated' || c.role !== 'authenticated' || c.is_anonymous === true || !(c.exp > now()) || (c.nbf ?? 0) > now() + 60 || !UUID.test(c.sub ?? '')) un();
  return { id: c.sub.toLowerCase(), email: typeof c.email === 'string' ? c.email : null };
}
/// The creator behind a request, by phone token or by account. `actor` names the person for ratings and favourites, with or without a profile.
export async function who(req, env) {
  const t = bearer(req); if (!t) un();
  if (/^[0-9a-f]{64}$/.test(t)) {
    const c = await env.DB.prepare('SELECT id, handle, name, about, blocked, user_id FROM creators WHERE token_hash = ?').bind(await sha(t)).first(); if (!c || c.blocked) un(); return { creator: c, actor: c.user_id ? 'u:' + c.user_id : 'c:' + c.id };
  }
  const u = await user(req, env), c = await env.DB.prepare('SELECT id, handle, name, about, blocked, user_id FROM creators WHERE user_id = ?').bind(u.id).first(); if (c?.blocked) un();
  return { creator: c, actor: 'u:' + u.id, user: u };
}
export async function creator(req, env) { const w = await who(req, env); return w.creator ? w : fail('not_found', 404); }
/// The desk's key may hold any visible character, unlike the tokens the app makes. A key that is missing or too short opens nothing.
export function admin(req, env) {
  const set = typeof env.ADMIN_TOKEN === 'string' ? env.ADMIN_TOKEN.trim() : ''; if (set.length < 32) fail('desk_not_set_up', 503);
  if (!same(/^Bearer ([\x21-\x7e]{32,4000})$/.exec(req.headers.get('authorization') || '')?.[1] ?? '', set)) un();
}

/// The database that holds people and money. Its functions check everything again; the words they refuse with are the only ones passed on.
const KNOWN = { unauthorized: 401, not_found: 404, bad_request: 400, no_credits: 402, spending_limit: 429, too_many: 409, conflict: 409, quota: 413, missing_files: 409, other_account: 409 };
export async function rpc(env, fn, p) {
  if (!env.SUPABASE_URL || !env.SUPABASE_SERVICE_KEY) fail('unavailable', 503);
  const k = env.SUPABASE_SERVICE_KEY, r = await fetch(`${env.SUPABASE_URL}/rest/v1/rpc/api_${fn}`, { method: 'POST', headers: { apikey: k, ...(k.startsWith('sb_') ? {} : { authorization: 'Bearer ' + k }), 'content-type': 'application/json' }, body: JSON.stringify({ p }), signal: AbortSignal.timeout(20000) });
  if (r.ok) return r.json();
  let m; try { m = (await r.json()).message; } catch {} if (Object.hasOwn(KNOWN, m ?? '')) fail(m, KNOWN[m]);
  console.error('database', fn, r.status); return fail('unavailable', 503);
}
