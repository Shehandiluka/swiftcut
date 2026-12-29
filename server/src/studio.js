import { rpc, user } from './auth.js';
import { rude, text } from './clean.js';
import { available, cost, PROVIDERS } from './providers.js';
import { body, fail, json, limit, mac, now, place, same, UUID } from './util.js';
const MAX_IMAGE = 3_300_000, MAX_VIDEO = 300 * 1024 * 1024, GIVE_UP = 2 * 3600;
// A first, coarse check of the words. The provider's own moderation is the real one.
const UNSAFE = /\b(nud(e|ity)|naked|nsfw|sex(ual|y)?|topless|undress\w*|strip(ping|ped)?|gore|behead\w*|child\s*(porn|abuse)|deep\s*fake|loli\w*)\b/i;
/// What a phone may see of a job. A finished one gets a link that works for an hour.
async function show(env, origin, j) {
  let url = null; if (j.status === 'succeeded' && j.result) { const e = now() + 3600; url = `${origin}/v1/media/${j.id}?e=${e}&s=${await mac(env, 'media', `${j.id}|${e}`)}`; }
  const iso = (d) => (d ? new Date(d).toISOString().replace(/\.\d+Z$/, 'Z') : null);
  return { id: j.id, kind: j.kind, model: j.model, provider: PROVIDERS[j.provider]?.name ?? j.provider, status: j.status, progress: j.progress, credits: j.credits, prompt: j.prompt, error: j.error, seconds: j.seconds, at: iso(j.at), expires: iso(j.expires), url };
}
/// Asks the provider how it is going, and brings a finished video into our own storage before anyone is told it is done.
export async function advance(env, j) {
  if (!['queued', 'running'].includes(j.status)) return j; const p = PROVIDERS[j.provider], age = now() - Date.parse(j.at) / 1000, set = (o) => rpc(env, 'job_update', { id: j.id, ...o });
  // Written down but never sent on, because something stopped half-way: the credits go back.
  if (!j.ref) return age > 300 ? set({ status: 'failed', error: 'not_started' }) : j;
  const n = await p.look(env, j.ref); if (!n) return age > GIVE_UP ? set({ status: 'failed', error: 'timeout' }) : j;
  if (n.status !== 'succeeded') return age > GIVE_UP && n.status !== 'failed' && n.status !== 'cancelled' ? set({ status: 'failed', error: 'timeout' }) : n.status !== j.status || n.progress ? set({ status: n.status, ...(n.progress ? { progress: Math.min(1, Math.max(0, n.progress)) } : {}), ...(n.error ? { error: n.error } : {}) }) : j;
  let u; try { u = new URL(n.url); } catch {} if (u?.protocol !== 'https:') return set({ status: 'failed', error: 'provider' });
  const r = await fetch(u, { signal: AbortSignal.timeout(120000) }), size = Number(r.headers.get('content-length'));
  if (!r.ok || !size || size > MAX_VIDEO || !/^(video\/|application\/octet-stream|binary\/)/.test(r.headers.get('content-type') ?? '')) { await r.body?.cancel(); return age > GIVE_UP ? set({ status: 'failed', error: 'provider' }) : j; }
  const key = `u/${j.user}/jobs/${j.id}.mp4`; await env.MEDIA.put(key, r.body, { httpMetadata: { contentType: 'video/mp4' } });
  const d = await set({ status: 'succeeded', result: key }); if (d.status !== 'succeeded') await env.MEDIA.delete(key); return d;
}
export async function studio(req, env, p, M, u, ctx) {
  let m;
  if (p === '/v1/studio/models' && M === 'GET') { await limit(env, 'read', place(req), 3000, 3600); return json({ models: available(env).map(({ remote, provider, ...x }) => ({ ...x, provider: PROVIDERS[provider].name })) }); }
  if ((m = /^\/v1\/media\/([0-9a-f-]{36})$/.exec(p)) && M === 'GET') {
    const e = u.searchParams.get('e') ?? '', s = u.searchParams.get('s') ?? ''; if (!/^\d{10}$/.test(e) || Number(e) < now() || !same(s, await mac(env, 'media', `${m[1]}|${e}`))) fail('not_found', 404);
    const j = await rpc(env, 'job_get', { id: m[1] }); if (!j.result) fail('not_found', 404); return file(env, j.result, req, 'video/mp4');
  }
  if (p !== '/v1/studio/jobs' && !p.startsWith('/v1/studio/jobs/')) return null;
  const me = await user(req, env); await limit(env, 'studio', me.id, 1200, 3600);
  if (p === '/v1/studio/jobs' && M === 'GET') return json({ jobs: await Promise.all((await rpc(env, 'jobs', { user: me.id })).map((j) => show(env, u.origin, j))) });
  if (p === '/v1/studio/jobs' && M === 'POST') {
    const key = req.headers.get('idempotency-key') ?? '', b = await body(req, 6_000_000); if (!/^[\w-]{8,80}$/.test(key)) fail('bad_request');
    const model = available(env).find((x) => x.id === b.model); if (!model) fail('unavailable', 503); if (!model.kinds.includes(b.kind) || !model.seconds.includes(b.seconds) || !model.aspects.includes(b.aspect)) fail('bad_request');
    const prompt = text(b.prompt ?? '', 1000); if (UNSAFE.test(prompt) || (prompt && rude(prompt))) fail('unsafe'); let image = null;
    if (b.kind === 'image_to_video') { if (typeof b.image !== 'string' || !/^\/9j\/[A-Za-z0-9+/]+={0,2}$/.test(b.image)) fail('bad_request'); if (b.image.length * 0.75 > MAX_IMAGE) fail('too_large', 413); image = 'data:image/jpeg;base64,' + b.image; } else if (prompt.length < 3) fail('bad_request');
    // The person agreed to one price. If ours has changed since, nothing starts.
    const credits = cost(model, b.seconds); if (b.credits !== credits) fail('price_changed', 409);
    let j = await rpc(env, 'job_start', { user: me.id, key, kind: b.kind, model: model.id, provider: model.provider, credits, seconds: b.seconds, aspect: b.aspect, prompt }); if (!j.new) return json(await show(env, u.origin, j));
    try { const ref = await PROVIDERS[model.provider].start(env, model, { image, prompt, aspect: b.aspect, seconds: b.seconds }); j = await rpc(env, 'job_update', { id: j.id, status: 'running', ref }); }
    catch (e) { await rpc(env, 'job_update', { id: j.id, status: 'failed', error: e.code ?? 'provider' }); throw e; }
    return json(await show(env, u.origin, j), 201);
  }
  if ((m = /^\/v1\/studio\/jobs\/([^/]+)$/.exec(p)) && UUID.test(m[1])) {
    let j = await rpc(env, 'job_get', { id: m[1], user: me.id });
    if (M === 'GET') return json(await show(env, u.origin, await advance(env, j)));
    if (M === 'DELETE') { if (['queued', 'running'].includes(j.status)) { if (j.ref && !(await PROVIDERS[j.provider].cancel(env, j.ref))) fail('already_running', 409); if (!j.ref) fail('already_running', 409); j = await rpc(env, 'job_update', { id: j.id, status: 'cancelled' }); } return json(await show(env, u.origin, j)); }
  }
  return null;
}
/// A stored file, whole or the part a player asks for.
export async function file(env, key, req, type) {
  const range = req.headers.has('range') ? { range: req.headers } : {}, o = await env.MEDIA.get(key, range).catch(() => null); if (!o?.body) fail('not_found', 404);
  const h = { 'content-type': type, 'cache-control': 'private, no-store', 'x-content-type-options': 'nosniff', 'content-disposition': 'attachment', 'accept-ranges': 'bytes', 'content-security-policy': "default-src 'none'" };
  if (range.range && o.range && 'offset' in o.range) { const a = o.range.offset ?? 0, n = o.range.length ?? o.size - a; return new Response(o.body, { status: 206, headers: { ...h, 'content-range': `bytes ${a}-${a + n - 1}/${o.size}`, 'content-length': String(n) } }); }
  return new Response(o.body, { headers: { ...h, 'content-length': String(o.size) } });
}
/// Every few minutes: jobs nobody is watching are moved on, videos past their thirty days go.
export async function tick(env) {
  const due = await rpc(env, 'jobs_due', {}); for (const j of due.open) { try { await advance(env, j); } catch (e) { console.error('job', e?.message); } }
  for (const j of due.expired) { await env.MEDIA.delete(j.result); await rpc(env, 'job_update', { id: j.id, status: 'expired' }); }
}
