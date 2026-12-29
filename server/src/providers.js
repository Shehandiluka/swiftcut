// The companies that make videos. Everything that differs between them is in here; the rest of the server knows only start, look, cancel and fetch.
// To add one: write an adapter with the same four functions, add its models to MODELS, and give the Worker its key.
import { fail } from './util.js';
const call = async (url, init) => { const r = await fetch(url, { ...init, redirect: 'manual', signal: AbortSignal.timeout(45000) }); let j = {}; try { j = await r.json(); } catch {} return { ok: r.ok, status: r.status, j }; };
/// A refusal by the provider in our own words. The provider's text is never shown or stored.
const refuse = (r) => { const s = JSON.stringify(r.j).toLowerCase(); if (/moderation|safety|content.?policy|nsfw/.test(s)) fail('unsafe'); console.error('provider refused', r.status); return fail(r.status === 429 ? 'slow_down' : 'unavailable', r.status === 429 ? 429 : 503); };

const runway = {
  name: 'Runway', key: 'RUNWAY_API_KEY',
  head: (env) => ({ authorization: 'Bearer ' + env.RUNWAY_API_KEY, 'x-runway-version': '2024-11-06', 'content-type': 'application/json' }),
  async start(env, m, { image, prompt, aspect, seconds }) {
    const ratio = { '9:16': '720:1280', '16:9': '1280:720', '1:1': '960:960' }[aspect];
    const r = await call(`https://api.dev.runwayml.com/v1/${image ? 'image_to_video' : 'text_to_video'}`, { method: 'POST', headers: this.head(env), body: JSON.stringify({ model: m.remote, promptText: prompt || undefined, ...(image ? { promptImage: image } : {}), ratio, duration: seconds }) });
    return r.ok && typeof r.j.id === 'string' && /^[\w-]{8,80}$/.test(r.j.id) ? r.j.id : refuse(r);
  },
  async look(env, ref) {
    const r = await call('https://api.dev.runwayml.com/v1/tasks/' + encodeURIComponent(ref), { headers: this.head(env) }); if (r.status === 404) return { status: 'failed', error: 'lost' }; if (!r.ok) return null;
    switch (r.j.status) {
      case 'PENDING': case 'THROTTLED': return { status: 'queued' };
      case 'RUNNING': return { status: 'running', progress: typeof r.j.progress === 'number' ? r.j.progress : null };
      case 'SUCCEEDED': return { status: 'succeeded', url: r.j.output?.[0] };
      case 'CANCELLED': return { status: 'cancelled' };
      case 'FAILED': return { status: 'failed', error: /^SAFETY|MODERATION/.test(r.j.failureCode ?? '') ? 'unsafe' : 'provider' };
      default: return null;
    }
  },
  /// Only something that hasn't begun can be called back without being paid for.
  async cancel(env, ref) { const now = await this.look(env, ref); if (now?.status !== 'queued') return false; return (await call('https://api.dev.runwayml.com/v1/tasks/' + encodeURIComponent(ref), { method: 'DELETE', headers: this.head(env) })).ok; },
};
const FAL = 'https://queue.fal.run/';
const fal = {
  name: 'fal', key: 'FAL_KEY',
  head: (env) => ({ authorization: 'Key ' + env.FAL_KEY, 'content-type': 'application/json' }),
  async start(env, m, { image, prompt, aspect, seconds }) {
    const r = await call(FAL + m.remote + (image ? '/image-to-video' : '/text-to-video'), { method: 'POST', headers: this.head(env), body: JSON.stringify({ prompt: prompt || 'natural, gentle movement', duration: String(seconds), ...(image ? { image_url: image } : { aspect_ratio: aspect }) }) });
    const s = [r.j.status_url, r.j.response_url, r.j.cancel_url]; return r.ok && s.every((u) => typeof u === 'string' && u.startsWith(FAL) && u.length < 400) ? s.join(' ') : refuse(r);
  },
  async look(env, ref) {
    const [status, result] = ref.split(' '); if (!status?.startsWith(FAL) || !result?.startsWith(FAL)) return { status: 'failed', error: 'lost' };
    const r = await call(status, { headers: this.head(env) }); if (r.status === 404) return { status: 'failed', error: 'lost' }; if (!r.ok) return null;
    if (r.j.status === 'IN_QUEUE') return { status: 'queued' }; if (r.j.status === 'IN_PROGRESS') return { status: 'running' }; if (r.j.status !== 'COMPLETED') return null;
    const o = await call(result, { headers: this.head(env) }); if (o.status >= 500) return null;
    return o.ok && typeof o.j.video?.url === 'string' ? { status: 'succeeded', url: o.j.video.url } : { status: 'failed', error: /content.?policy|safety|nsfw/i.test(JSON.stringify(o.j)) ? 'unsafe' : 'provider' };
  },
  async cancel(env, ref) { const u = ref.split(' ')[2]; if (!u?.startsWith(FAL) || (await this.look(env, ref))?.status !== 'queued') return false; return (await call(u, { method: 'PUT', headers: this.head(env) })).status === 202; },
};
export const PROVIDERS = { runway, fal };
// One credit stands for one US cent of what the provider charges us. Prices read on 29 December 2026; check them before switching a model on.
export const MODELS = [
  { id: 'runway-gen4-turbo', name: 'Gen-4 Turbo', provider: 'runway', remote: 'gen4_turbo', kinds: ['image_to_video'], seconds: [5, 10], aspects: ['9:16', '16:9', '1:1'], creditsPerSecond: 5 },
  { id: 'runway-gen45', name: 'Gen-4.5', provider: 'runway', remote: 'gen4.5', kinds: ['image_to_video', 'text_to_video'], seconds: [5, 10], aspects: ['9:16', '16:9'], creditsPerSecond: 12 },
  { id: 'kling-25-turbo', name: 'Kling 2.5 Turbo Pro', provider: 'fal', remote: 'fal-ai/kling-video/v2.5-turbo/pro', kinds: ['image_to_video', 'text_to_video'], seconds: [5, 10], aspects: ['9:16', '16:9', '1:1'], creditsPerSecond: 7 },
];
export const available = (env) => { const off = (env.OFF ?? '').split(','); return MODELS.filter((m) => env[PROVIDERS[m.provider].key] && !off.includes(m.id) && !off.includes(m.provider)); };
export const cost = (m, s) => Math.ceil(m.creditsPerSecond * s);
