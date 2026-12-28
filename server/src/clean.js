// Rebuilds a template from scratch, field by field. Nothing that isn't listed here is ever stored.
export class Bad extends Error { constructor(code, status = 400) { super(code); this.code = code; this.status = status; } }
const bad = (c) => { throw new Bad(c); };
const num = (v, lo, hi) => (typeof v === 'number' && Number.isFinite(v) && v >= lo && v <= hi ? v : bad('bad_template'));
const word = (v) => (typeof v === 'string' && /^[A-Za-z]{1,20}$/.test(v) ? v : bad('bad_template'));
const opt = (v, f) => (v === undefined || v === null ? undefined : f(v));
const hex = (v) => (typeof v === 'string' && /^([0-9A-Fa-f]{6})?$/.test(v) ? v : bad('bad_template'));
const bool = (v) => (typeof v === 'boolean' ? v : bad('bad_template'));
const list = (v, max) => (Array.isArray(v) && v.length <= max ? v : bad('bad_template'));
const uuid = (v) => (typeof v === 'string' && /^[0-9A-Fa-f-]{36}$/.test(v) ? v : bad('bad_template'));
// Control characters and the ones that flip the direction of text go; line breaks and the joiners Sinhala needs stay.
export const text = (v, max) => {
  if (typeof v !== 'string') bad('bad_template');
  const s = v.replace(/[\u0000-\u0009\u000B-\u001F\u007F\u202A-\u202E\u2066-\u2069]/g, '').trim();
  return [...s].length <= max ? s : bad('too_long');
};
const pose = (p) => ({ x: num(p?.x, -5, 5), y: num(p?.y, -5, 5), scale: num(p?.scale, 0, 30), rotation: num(p?.rotation, -36000, 36000), opacity: num(p?.opacity, 0, 1) });
const style = (s) => {
  const e = s?.extra ?? {};
  return {
    font: word(s?.font), size: num(s?.size, 4, 600), color: hex(s?.color), stroke: hex(s?.stroke), strokeWidth: num(s?.strokeWidth, 0, 2), background: hex(s?.background), shadow: bool(s?.shadow),
    align: num(s?.align, 0, 2) | 0, spoken: hex(s?.spoken), words: word(s?.words), anim: word(s?.anim),
    extra: { second: hex(e.second ?? ''), glow: num(e.glow ?? 0, 0, 1), tracking: num(e.tracking ?? 0, 0, 1), leading: num(e.leading ?? 0, 0, 1), out: opt(e.out, word), loop: opt(e.loop, word), badge: opt(e.badge, word), drawn: opt(e.drawn, word) },
  };
};
const item = (t) => ({
  id: uuid(t?.id), text: text(t?.text, 300), start: num(t?.start, 0, 600), duration: num(t?.duration, 0.05, 600), style: style(t?.style), pose: pose(t?.pose),
  keys: list(t?.keys ?? [], 60).map((k) => ({ t: num(k?.t, 0, 600), pose: pose(k?.pose), ease: opt(k?.ease, (v) => num(v, 0, 4) | 0) })),
  words: [], isCaption: false, sticker: opt(t?.sticker, bool),
});
const slot = (s) => ({ length: num(s?.length, 0.05, 60), transition: { kind: word(s?.transition?.kind), duration: num(s?.transition?.duration, 0, 5) }, fx: word(s?.fx), look: word(s?.look), curve: list(s?.curve ?? [], 50).map((v) => num(v, 0.05, 20)), fill: bool(s?.fill) });

export function template(t) {
  if (!t || typeof t !== 'object') bad('bad_template');
  const slots = list(t.slots, 80).map(slot); if (!slots.length) bad('bad_template');
  const name = text(t.name, 60); if (!name) bad('no_name');
  const out = {
    id: uuid(t.id), name, aspect: ['9:16', '4:5', '1:1', '16:9'].includes(t.aspect) ? t.aspect : bad('bad_template'), background: t.background === 'blur' ? 'blur' : hex(t.background), slots,
    texts: list(t.texts ?? [], 60).map(item), music: opt(t.music, (v) => (typeof v === 'string' && /^[a-z0-9-]{1,39}$/.test(v) ? v : bad('bad_template'))), volume: num(t.volume, 0, 4), tint: hex(t.tint),
  };
  for (const s of [name, ...out.texts.map((x) => x.text)]) if (rude(s)) bad('not_allowed');
  return out;
}

// Links and phone numbers can't be put in a public template, and neither can the worst words. Reports catch the rest.
const RUDE = ['fuck', 'nigger', 'nigga', 'cunt', 'porn', 'rape', 'faggot', 'whore', 'xxx', 'හුත්ත', 'හුකන', 'හුකන්න', 'පකයා', 'පකය', 'වේසි', 'වේසාවි', 'කැරි', 'පොන්නය', 'புண்ட', 'ஓத்த', 'தேவடியா'];
export function rude(s) {
  const t = s.normalize('NFC').toLowerCase().replace(/[@4]/g, 'a').replace(/[1!|]/g, 'i').replace(/0/g, 'o').replace(/3/g, 'e').replace(/[$5]/g, 's');
  if (/(https?:|www\.|\b[a-z0-9-]+\.(com|net|org|lk|io|me|app|xyz|ru|cn)\b)/i.test(s) || /(?:\+?\d[\s-]?){9,}/.test(s)) return true;
  return RUDE.some((w) => (/^[a-z]+$/.test(w) ? new RegExp(`(^|[^a-z])${w}`).test(t) : t.includes(w)));
}
const RESERVED = new Set(['admin', 'swiftcut', 'swiftlabs', 'swift', 'support', 'help', 'apple', 'tiktok', 'capcut', 'official', 'privacy', 'terms', 'root', 'api', 'mod', 'moderator', 'staff']);
export function handle(v) {
  const s = typeof v === 'string' ? v.trim().toLowerCase().replace(/^@/, '') : '';
  if (!/^[a-z0-9](?:[a-z0-9_]|\.(?!\.)){1,18}[a-z0-9]$/.test(s)) bad('bad_handle');
  if (RESERVED.has(s) || /swiftcut|swiftlabs/.test(s) || rude(s.replace(/\./g, '_')) || rude(s.replace(/[._]/g, ''))) bad('handle_taken');
  return s;
}
