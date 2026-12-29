export class Bad extends Error { constructor(code, status = 400) { super(code); this.code = code; this.status = status; } }
export const fail = (code, status = 400) => { throw new Bad(code, status); };
export const DAY = 86400, now = () => Math.floor(Date.now() / 1000);
export const hex = (b) => [...new Uint8Array(b)].map((x) => x.toString(16).padStart(2, '0')).join('');
export const sha = async (s) => hex(await crypto.subtle.digest('SHA-256', new TextEncoder().encode(s)));
export const token = (n = 32) => hex(crypto.getRandomValues(new Uint8Array(n)));
export const json = (o, status = 200, more = {}) => new Response(JSON.stringify(o), { status, headers: { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store', 'x-content-type-options': 'nosniff', 'x-frame-options': 'DENY', 'referrer-policy': 'no-referrer', 'strict-transport-security': 'max-age=31536000', ...more } });

/// Everything that is scrambled or signed uses one secret of at least 32 characters. Without it the server refuses to work instead of falling back to something guessable.
export async function mac(env, purpose, s) {
  if (typeof env.HASH_SECRET !== 'string' || env.HASH_SECRET.length < 32) fail('not_ready', 503);
  const k = await crypto.subtle.importKey('raw', new TextEncoder().encode(env.HASH_SECRET), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
  return hex(await crypto.subtle.sign('HMAC', k, new TextEncoder().encode(purpose + '|' + s)));
}
export function same(a, b) { if (typeof a !== 'string' || typeof b !== 'string' || a.length !== b.length) return false; let d = 0; for (let i = 0; i < a.length; i++) d |= a.charCodeAt(i) ^ b.charCodeAt(i); return d === 0; }

/// One place on the network. A household's IPv6 addresses share their first half, so they count as one.
export function place(req) {
  const ip = req.headers.get('cf-connecting-ip') || 'none'; if (!ip.includes(':')) return ip;
  const [a, b] = ip.toLowerCase().split('::'), l = a ? a.split(':') : [], r = b ? b.split(':') : [];
  return (ip.includes('::') ? [...l, ...Array(Math.max(0, 8 - l.length - r.length)).fill('0'), ...r] : l).slice(0, 4).map((x) => x.replace(/^0+(?=.)/, '')).join(':') + '::/64';
}
/// Counts in one statement, so two requests at once can't both slip under the limit. `who` is scrambled together with the time slot, so counts can't be joined up later.
export async function limit(env, what, who, max, seconds, code = 'slow_down') {
  const slot = Math.floor(now() / seconds), k = `${what}:${(await mac(env, 'limit', `${who}|${slot}`)).slice(0, 24)}`;
  const r = await env.DB.prepare('INSERT INTO counters (k, n, exp) VALUES (?1, 1, ?2) ON CONFLICT(k) DO UPDATE SET n = n + 1 RETURNING n').bind(k, now() + seconds * 2).first();
  if (r.n > max) fail(code, 429);
}
export async function body(req, max = 600_000) {
  if (!(req.headers.get('content-type') || '').startsWith('application/json')) fail('bad_request', 415);
  if (Number(req.headers.get('content-length') || 0) > max) fail('too_large', 413);
  // Read piece by piece, because the length someone states may not be true.
  const parts = []; let n = 0; if (req.body) for await (const c of req.body) { n += c.byteLength; if (n > max) fail('too_large', 413); parts.push(c); }
  const all = new Uint8Array(n); let at = 0; for (const c of parts) { all.set(c, at); at += c.byteLength; }
  try { const j = JSON.parse(new TextDecoder('utf-8', { fatal: true }).decode(all)); if (j && typeof j === 'object' && !Array.isArray(j)) return j; } catch {}
  return fail('bad_request', 400);
}
/// Dates the way the app reads them: ISO 8601, without fractions of a second.
export const iso = (d) => (d ? new Date(d).toISOString().replace(/\.\d+Z$/, 'Z') : null);
export const UUID = /^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;
export const int = (v, lo, hi) => (Number.isInteger(v) && v >= lo && v <= hi ? v : fail('bad_request'));
