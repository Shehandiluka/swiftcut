// Purchases. Nothing the phone says is believed: only what Apple has signed, checked back to Apple's own root certificate.
import { X509Certificate } from 'node:crypto';
import { rpc, user } from './auth.js';
import { body, fail, json, limit, place, UUID } from './util.js';
const APPLE_ROOT_G3 = '63343abfb89a6a03ebb57e9b3f5fa7be7c4f5c756f3017b3a8c488c3653e9179';
const b64 = (s) => Uint8Array.from(atob(s.replace(/-/g, '+').replace(/_/g, '/')), (c) => c.charCodeAt(0)), part = (s) => JSON.parse(new TextDecoder().decode(b64(s)));
// Marks Apple puts in the two certificates it uses for this: 1.2.840.113635.100.6.11.1 and 1.2.840.113635.100.6.2.1, as they are written inside a certificate.
const LEAF = [0x06, 0x0a, 0x2a, 0x86, 0x48, 0x86, 0xf7, 0x63, 0x64, 0x06, 0x0b, 0x01], MIDDLE = [0x06, 0x0a, 0x2a, 0x86, 0x48, 0x86, 0xf7, 0x63, 0x64, 0x06, 0x02, 0x01];
const holds = (cert, oid) => { const d = cert.raw; for (let i = 0; i + oid.length <= d.length; i++) if (oid.every((x, k) => d[i + k] === x)) return true; return false; };
export async function apple(jws, env) {
  const no = () => fail('bad_receipt'); if (typeof jws !== 'string' || jws.length > 30000) no(); const p = jws.split('.'); if (p.length !== 3) no();
  let h, c, chain; try { h = part(p[0]); c = part(p[1]); chain = h.x5c.map((x) => new X509Certificate(b64(x))); } catch { no(); }
  if (h.alg !== 'ES256' || chain.length !== 3) no(); const [leaf, mid, root] = chain, at = Number(c.signedDate) || Date.now(), print = (x) => x.fingerprint256.replace(/:/g, '').toLowerCase();
  if (print(root) !== (env.APPLE_ROOT_SHA256 ?? APPLE_ROOT_G3).toLowerCase() || !holds(leaf, LEAF) || !holds(mid, MIDDLE)) no();
  if (!mid.verify(root.publicKey) || !leaf.verify(mid.publicKey) || leaf.issuer !== mid.subject || mid.issuer !== root.subject || !chain.every((x) => Date.parse(x.validFrom) <= at && at <= Date.parse(x.validTo)) || at > Date.now() + 600000) no();
  const k = await crypto.subtle.importKey('spki', leaf.publicKey.export({ type: 'spki', format: 'der' }), { name: 'ECDSA', namedCurve: 'P-256' }, false, ['verify']);
  if (!(await crypto.subtle.verify({ name: 'ECDSA', hash: 'SHA-256' }, k, b64(p[2]), new TextEncoder().encode(p[0] + '.' + p[1])))) no(); return c;
}
const iso = (ms) => (Number.isFinite(ms) ? new Date(ms).toISOString() : null);
function record(t, env, extra = {}) {
  if (t.bundleId !== env.BUNDLE_ID) fail('bad_receipt'); if (t.environment !== 'Production' && env.STORE_SANDBOX !== 'allow') fail('bad_receipt'); if (t.inAppOwnershipType === 'FAMILY_SHARED') fail('bad_receipt');
  return { id: String(t.transactionId), original: String(t.originalTransactionId), product: t.productId, purchased: iso(t.purchaseDate), expires: iso(t.expiresDate), revoked: iso(t.revocationDate), signed: iso(t.signedDate), environment: t.environment, ...extra };
}
export async function store(req, env, p, M) {
  if (p === '/v1/store/transactions' && M === 'POST') {
    const me = await user(req, env); await limit(env, 'store', me.id, 120, 3600); const t = await apple((await body(req, 60000)).jws, env);
    // The phone puts the account's id into every purchase it starts; a receipt carrying another one belongs to someone else.
    if (t.appAccountToken && t.appAccountToken.toLowerCase() !== me.id) fail('other_account', 409); await rpc(env, 'store', { user: me.id, ...record(t, env) }); return json({ ok: true });
  }
  if (p === '/v1/store/notifications' && M === 'POST') {
    await limit(env, 'apple', place(req), 6000, 3600); const n = await apple((await body(req, 200000)).signedPayload, env); if (n.notificationType === 'TEST' || !n.data?.signedTransactionInfo) return json({ ok: true });
    const t = await apple(n.data.signedTransactionInfo, env), r = n.data.signedRenewalInfo ? await apple(n.data.signedRenewalInfo, env) : null, extra = { signed: iso(n.signedDate), ...(r ? { renews: r.autoRenewStatus === 1 } : {}) };
    if (['EXPIRED', 'GRACE_PERIOD_EXPIRED'].includes(n.notificationType)) extra.status = 'expired'; if (n.notificationType === 'DID_FAIL_TO_RENEW' && n.subtype === 'GRACE_PERIOD' && r?.gracePeriodExpiresDate) { extra.status = 'grace'; extra.expires = iso(r.gracePeriodExpiresDate); }
    const owner = UUID.test(t.appAccountToken ?? '') ? { user: t.appAccountToken.toLowerCase() } : {};
    // Someone who has deleted the account, or a purchase we know under another one: nothing to do, and Apple needn't ask again.
    try { await rpc(env, 'store', { ...record(t, env, extra), ...owner }); } catch (e) { if (!['unauthorized', 'other_account'].includes(e.code)) throw e; } return json({ ok: true });
  }
  return null;
}
