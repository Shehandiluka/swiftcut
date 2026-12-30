// Which music may be inside a published template: only tracks whose licence says so, and that nobody has taken down.
import library from '../../library/index.json' with { type: 'json' };
import { fail } from './util.js';
const BUNDLED = ['baila', 'beat', 'lofi', 'calm', 'drop-phonk', 'drop-love', 'drop-baila', 'drop-sky', 'drop-raja', 'drop-rain', 'drop-night', 'drop-hope'];             // made by Swift Labs, inside the app
const today = () => new Date().toISOString().slice(0, 10);
export function mayPublish(id, day = today(), list = library.music) {
  if (BUNDLED.includes(id)) return true;
  const l = list.find((m) => m.id === id)?.license; if (!l) return false;
  // A template can be opened anywhere, so its music has to be cleared everywhere.
  return ['composition', 'master', 'sync', 'performers'].every((r) => l.rights?.[r] === true) && l.uses?.includes('template') && l.territories?.includes('*') && !(l.except?.length) && (l.starts ?? '0') <= day && (l.ends ?? '9999') >= day;
}
export async function check(env, t) {
  const ids = new Set([t.music, ...(t.sounds ?? []).map((s) => s.id)].filter(Boolean)); if (!ids.size) return;
  const { results } = await env.DB.prepare('SELECT id FROM music_blocks').all(), off = new Set(results.map((r) => r.id));
  for (const i of ids) if (off.has(i) || !mayPublish(i)) fail('music_rights', 409);
}
