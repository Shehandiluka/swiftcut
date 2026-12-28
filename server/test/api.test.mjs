// Runs the worker itself against a real SQLite database.
import assert from 'node:assert/strict'; import { readFileSync } from 'node:fs'; import { DatabaseSync } from 'node:sqlite'; import { test } from 'node:test';
import worker from '../src/worker.js'; import { rude } from '../src/clean.js';
function d1() {
  const db = new DatabaseSync(':memory:'); db.exec(readFileSync(new URL('../schema.sql', import.meta.url), 'utf8'));
  const prep = (sql, args = []) => ({ bind: (...a) => prep(sql, a), first: async () => db.prepare(sql).get(...bind(sql, args)) ?? null, all: async () => ({ results: db.prepare(sql).all(...bind(sql, args)) }), run: async () => { const r = db.prepare(sql).run(...bind(sql, args)); return { meta: { changes: Number(r.changes) } }; } });
  const bind = (sql, a) => (/\?\d/.test(sql) ? [Object.fromEntries(a.map((v, i) => [String(i + 1), v]))] : a);
  return { prepare: prep, batch: async (l) => { for (const s of l) await s.run(); }, raw: db };
}
const env = () => ({ DB: d1() });
const call = async (e, M, p, b, { token, ip = '1.1.1.1', type = 'application/json' } = {}) => {
  const r = await worker.fetch(new Request('https://x' + p, { method: M, headers: { 'cf-connecting-ip': ip, ...(b !== undefined ? { 'content-type': type } : {}), ...(token ? { authorization: 'Bearer ' + token } : {}) }, body: b === undefined ? undefined : typeof b === 'string' ? b : JSON.stringify(b) }), e);
  const t = await r.text(); let j; try { j = JSON.parse(t); } catch {} return { status: r.status, j, t, h: r.headers };
};
const sample = () => JSON.parse(readFileSync(new URL('../../library/templates/perahera.swiftcut', import.meta.url), 'utf8'));
const join = async (e, handle, ip) => (await call(e, 'POST', '/v1/creators', { handle, name: 'නිමල්', agreed: true }, { ip })).j.token;

test('publish, open, list, delete', async () => {
  const e = env(), token = await join(e, 'Nimal.Edits'); assert.match(token, /^[0-9a-f]{64}$/);
  const p = await call(e, 'POST', '/v1/templates', { template: sample() }, { token }); assert.equal(p.status, 201); assert.match(p.j.code, /^\d{5}$/);
  const g = await call(e, 'GET', '/v1/templates/' + p.j.code); assert.equal(g.j.handle, 'nimal.edits'); assert.equal(g.j.template.name, 'පෙරහැර'); assert.equal(g.j.template.slots.length, 8); assert.equal(g.j.template.texts[0].style.extra.second, 'D9962E');
  assert.equal((await call(e, 'GET', '/v1/me', undefined, { token })).j.templates[0].opens, 1);
  assert.match((await call(e, 'GET', '/t/' + p.j.code)).t, new RegExp(`swiftcut://c/${p.j.code}`)); assert.match((await call(e, 'GET', '/@Nimal.Edits')).t, new RegExp(p.j.code));
  assert.equal((await call(e, 'DELETE', '/v1/templates/' + p.j.code, undefined, { token })).status, 200); assert.equal((await call(e, 'GET', '/v1/templates/' + p.j.code)).status, 404);
});
test('every built-in style of template survives cleaning', async () => {
  const e = env(), token = await join(e, 'library'); const { templates } = JSON.parse(readFileSync(new URL('../../library/index.json', import.meta.url), 'utf8'));
  for (const t of templates) { const s = JSON.parse(readFileSync(new URL(`../../library/templates/${t.id}.swiftcut`, import.meta.url), 'utf8')), r = await call(e, 'POST', '/v1/templates', { template: s }, { token }); assert.equal(r.status, 201, t.id); const g = await call(e, 'GET', '/v1/templates/' + r.j.code); assert.deepEqual(g.j.template.slots, s.slots); assert.deepEqual(g.j.template.texts, s.texts); }
});
test('no token, wrong token, someone else’s template', async () => {
  const e = env(), a = await join(e, 'aaa'), b = await join(e, 'bbb'); const { j } = await call(e, 'POST', '/v1/templates', { template: sample() }, { token: a });
  assert.equal((await call(e, 'POST', '/v1/templates', { template: sample() })).status, 401); assert.equal((await call(e, 'GET', '/v1/me', undefined, { token: 'f'.repeat(64) })).status, 401); assert.equal((await call(e, 'GET', '/v1/me', undefined, { token: "' OR 1=1 --" })).status, 401);
  assert.equal((await call(e, 'DELETE', '/v1/templates/' + j.code, undefined, { token: b })).status, 404); assert.equal((await call(e, 'GET', '/v1/templates/' + j.code)).status, 200);
  assert.ok(!JSON.stringify(e.DB.raw.prepare('SELECT * FROM creators').all()).includes(a));
});
test('odd input is refused and extra fields are dropped', async () => {
  const e = env(), token = await join(e, 'ccc'), post = (f) => { const t = sample(); f(t); return call(e, 'POST', '/v1/templates', { template: t }, { token }); };
  for (const f of [(t) => (t.slots = []), (t) => (t.slots[0].length = 1e9), (t) => (t.slots[0].fx = '<script>'), (t) => (t.texts[0].style.color = 'red;}'), (t) => (t.name = ''), (t) => (t.name = 'x'.repeat(61)), (t) => (t.aspect = '9:17'), (t) => (t.music = '../x'), (t) => (t.texts[0].pose.x = null), (t) => (t.texts[0].text = 'visit evil.com now'), (t) => (t.texts[0].text = 'call 077 123 4567'), (t) => (t.name = 'F u c k'.replace(/ /g, ''))]) assert.equal((await post(f)).status, 400, f.toString());
  const ok = await post((t) => { t.sound = 'AAAA'; t.owner = 'admin'; t.code = '1'; t.slots[0].extra = 1; t.texts[0].text = '<img src=x onerror=alert(1)>'; t.name = '"><script>alert(1)</script>'; }); assert.equal(ok.status, 201);
  const g = (await call(e, 'GET', '/v1/templates/' + ok.j.code)).j.template; for (const k of ['sound', 'owner', 'code']) assert.ok(!(k in g)); assert.ok(!('extra' in g.slots[0]));
  for (const p of ['/t/' + ok.j.code, '/@ccc']) { const r = await call(e, 'GET', p); assert.ok(!r.t.includes('<script'), p); assert.match(r.h.get('content-security-policy'), /default-src 'none'/); assert.equal(r.h.get('x-content-type-options'), 'nosniff'); }
  assert.equal((await call(e, 'POST', '/v1/templates', '{', { token })).status, 400); assert.equal((await call(e, 'POST', '/v1/templates', 'x'.repeat(300000), { token })).status, 413); assert.equal((await call(e, 'POST', '/v1/templates', '{}', { token, type: 'text/plain' })).status, 415);
});
test('names', async () => {
  const e = env(), t = (handle, x = {}) => call(e, 'POST', '/v1/creators', { handle, name: 'A', agreed: true, ...x }, { ip: String(Math.random()) });
  assert.equal((await t('shehan_x')).status, 201); assert.equal((await t('Shehan_X')).status, 409); for (const h of ['ab', 'admin', 'swiftcut.team', 'a..b', '.abc', 'x y z', '<b>', 'fuck.you']) assert.ok([400, 409].includes((await t(h)).status), h);
  assert.equal((await t('okay1', { agreed: false })).j.error, 'terms'); assert.equal((await t('okay2', { name: ' ' })).j.error, 'no_name');
});
test('two reports from different places hide a template; one place counts once', async () => {
  const e = env(), token = await join(e, 'ddd'); const { j } = await call(e, 'POST', '/v1/templates', { template: sample() }, { token }), rep = (ip) => call(e, 'POST', `/v1/templates/${j.code}/report`, { reason: 'spam' }, { ip });
  await rep('2.2.2.2'); await rep('2.2.2.2'); assert.equal((await call(e, 'GET', '/v1/templates/' + j.code)).status, 200); await rep('3.3.3.3'); assert.equal((await call(e, 'GET', '/v1/templates/' + j.code)).status, 404); assert.equal((await call(e, 'GET', '/t/' + j.code)).status, 404);
  assert.equal((await call(e, 'GET', '/v1/me', undefined, { token })).j.templates[0].hidden, true); assert.ok(!JSON.stringify(e.DB.raw.prepare('SELECT * FROM reports').all()).includes('2.2.2.2'));
});
test('deleting a profile takes everything along; blocked creators vanish', async () => {
  const e = env(), a = await join(e, 'eee'), b = await join(e, 'fff'); const x = (await call(e, 'POST', '/v1/templates', { template: sample() }, { token: a })).j.code, y = (await call(e, 'POST', '/v1/templates', { template: sample() }, { token: b })).j.code;
  assert.equal((await call(e, 'DELETE', '/v1/me', undefined, { token: a })).status, 200); assert.equal((await call(e, 'GET', '/v1/templates/' + x)).status, 404); assert.equal((await call(e, 'GET', '/@eee')).status, 404); assert.equal((await call(e, 'GET', '/v1/me', undefined, { token: a })).status, 401); assert.equal((await call(e, 'GET', '/v1/templates/' + y)).status, 200);
  e.DB.raw.exec("UPDATE creators SET blocked = 1 WHERE handle = 'fff'"); assert.equal((await call(e, 'GET', '/v1/templates/' + y)).status, 404); assert.equal((await call(e, 'GET', '/v1/me', undefined, { token: b })).status, 401);
});
test('limits', async () => {
  const e = env(); let s; for (let i = 0; i < 6; i++) s = await call(e, 'POST', '/v1/creators', { handle: 'user' + i, name: 'A', agreed: true }); assert.equal(s.status, 429);
  const token = await join(e, 'many', '9.9.9.9'); let last; for (let i = 0; i < 61; i++) last = await call(e, 'POST', '/v1/templates', { template: sample() }, { token, ip: '9.9.9.9' }); assert.equal(last.status, 429);
});
test('pages', async () => {
  const e = env(); for (const p of ['/', '/privacy', '/terms', '/support', '/t/']) { const r = await call(e, 'GET', p); assert.equal(r.status, 200, p); assert.match(r.t, /<h1/); }
  for (const p of ['/nope', '/t/123', '/@a', '/%E0%A4%A', '/t/99999']) assert.equal((await call(e, 'GET', p)).status, 404, p); assert.equal((await call(e, 'POST', '/', {})).status, 404); assert.equal((await call(e, 'GET', '/v1/nope')).j.error, 'not_found');
  assert.ok(!rude('අද මෙනු එක') && !rude('Class of 2026') && !rude('STREET') && !rude('සුබ අලුත් අවුරුද්දක්'));
});
