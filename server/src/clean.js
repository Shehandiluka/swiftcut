// Rebuilds a template from scratch, following spec/template.schema.json field by field. Nothing that isn't named there is ever stored.
import schema from '../../spec/template.schema.json' with { type: 'json' };
import { fail } from './util.js';
const bad = (c = 'bad_template') => fail(c);
// Control characters and the ones that flip the direction of text go; line breaks and the joiners Sinhala needs stay.
export const text = (v, max) => {
  if (typeof v !== 'string') bad('bad_request');
  const s = v.replace(/[\u0000-\u0009\u000B-\u001F\u007F\u202A-\u202E\u2066-\u2069]/g, '').trim();
  return [...s].length <= max ? s : bad('too_long');
};
const patterns = new Map(), re = (p) => { if (!patterns.has(p)) patterns.set(p, new RegExp(p, 'u')); return patterns.get(p); };
/// The part of JSON Schema that the file uses. An unknown field is dropped, a wrong one refuses the whole template.
export function shape(s, v, words = []) {
  if (s.$ref) return shape(schema.$defs[s.$ref.slice(8)], v, words);
  if ('const' in s) return v === s.const ? v : bad();
  if (s.enum) return s.enum.includes(v) ? v : bad();
  switch (s.type) {
    case 'object': {
      if (!v || typeof v !== 'object' || Array.isArray(v)) bad();
      const o = {}; for (const [k, p] of Object.entries(s.properties)) { const x = Object.hasOwn(v, k) ? v[k] : undefined; if (x === undefined || x === null) { if (s.required?.includes(k)) bad(); } else o[k] = shape(p, x, words); } return o;
    }
    case 'array': if (!Array.isArray(v) || v.length > s.maxItems || v.length < (s.minItems ?? 0)) bad(); return s.items ? v.map((x) => shape(s.items, x, words)) : [];
    case 'number': case 'integer': return typeof v === 'number' && Number.isFinite(v) && v >= s.minimum && v <= s.maximum && (s.type === 'number' || Number.isInteger(v)) ? v : bad();
    case 'boolean': return typeof v === 'boolean' ? v : bad();
    case 'string': if (typeof v !== 'string') bad(); if (s['x-text']) { const t = text(v, s.maxLength); words.push(t); return t; } return v.length <= 200 && re(s.pattern).test(v) ? v : bad();
    default: throw new Error('schema');
  }
}
export function template(t) {
  // Templates written by SwiftCut 1.x leave out what is always the same.
  const words = [], old = t && typeof t === 'object' && Array.isArray(t.texts) ? { ...t, texts: t.texts.map((x) => ({ words: [], keys: [], isCaption: false, ...x })) } : t, out = shape(schema, old, words);
  if (!out.name) bad('no_name'); if (words.some(rude)) bad('not_allowed');
  // A clip belongs to one slot; its length can't say something else than the slot's.
  return out;
}
export const CATEGORIES = ['sinhala', 'romantic', 'birthday', 'wedding', 'travel', 'family', 'cinematic', 'social', 'reels', 'tiktok', 'shorts', 'slideshow', 'ai'];
export const categories = (v) => { const l = Array.isArray(v) ? [...new Set(v)] : []; return l.length <= 4 && l.every((c) => CATEGORIES.includes(c)) ? l : fail('bad_request'); };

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
  if (RESERVED.has(s) || /swiftcut|swiftlabs/.test(s) || rude(s.replace(/\./g, '_')) || rude(s.replace(/[._]/g, ''))) fail('handle_taken', 409);
  return s;
}
