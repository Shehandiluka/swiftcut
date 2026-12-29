// Templates, creators, browsing and the desk.
import assert from 'node:assert/strict'; import { readFileSync } from 'node:fs'; import { DatabaseSync } from 'node:sqlite'; import { test } from 'node:test';
import { rude } from '../src/clean.js'; import { mayPublish } from '../src/music.js'; import { place } from '../src/util.js'; import { call, d1, env, full, jwt, outside, strange, worker } from './kit.mjs';
const sample = () => JSON.parse(readFileSync(new URL('../../library/templates/perahera.swiftcut', import.meta.url), 'utf8'));
const join = async (e, handle, ip) => (await call(e, 'POST', '/v1/creators', { handle, name: 'නිමල්', agreed: true }, { ip })).j.token;

test('publish, open, list, delete', async () => {
  const e = env(), token = await join(e, 'Nimal.Edits'); assert.match(token, /^[0-9a-f]{64}$/);
  const p = await call(e, 'POST', '/v1/templates', { template: sample() }, { token }); assert.equal(p.status, 201); assert.match(p.j.code, /^\d{5}$/);
  const g = await call(e, 'GET', '/v1/templates/' + p.j.code); assert.equal(g.j.handle, 'nimal.edits'); assert.equal(g.j.template.name, 'පෙරහැර'); assert.equal(g.j.template.slots.length, 8); assert.equal(g.j.template.texts[0].style.extra.second, 'D9962E');
  assert.equal((await call(e, 'GET', '/v1/me', undefined, { token })).j.templates[0].status, 'code_only');
  assert.match((await call(e, 'GET', '/t/' + p.j.code)).t, new RegExp(`swiftcut://c/${p.j.code}`)); assert.match((await call(e, 'GET', '/@Nimal.Edits')).t, new RegExp(p.j.code));
  assert.equal((await call(e, 'DELETE', '/v1/templates/' + p.j.code, undefined, { token })).status, 200); assert.equal((await call(e, 'GET', '/v1/templates/' + p.j.code)).status, 404);
});
test('every built-in style of template survives cleaning', async () => {
  const e = env(), token = await join(e, 'library'); const { templates } = JSON.parse(readFileSync(new URL('../../library/index.json', import.meta.url), 'utf8'));
  for (const t of templates) { const s = JSON.parse(readFileSync(new URL(`../../library/templates/${t.id}.swiftcut`, import.meta.url), 'utf8')), r = await call(e, 'POST', '/v1/templates', { template: s }, { token }); assert.equal(r.status, 201, t.id); const g = await call(e, 'GET', '/v1/templates/' + r.j.code); assert.deepEqual(g.j.template.slots, s.slots); assert.deepEqual(g.j.template.texts, s.texts); assert.equal(g.j.template.music, s.music); }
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
  assert.equal((await call(e, 'POST', '/v1/templates', '{', { token })).status, 400); assert.equal((await call(e, 'POST', '/v1/templates', 'x'.repeat(700000), { token })).status, 413); assert.equal((await call(e, 'POST', '/v1/templates', '{}', { token, type: 'text/plain' })).status, 415);
});
test('names', async () => {
  const e = env(), t = (handle, x = {}) => call(e, 'POST', '/v1/creators', { handle, name: 'A', agreed: true, ...x }, { ip: String(Math.random()) });
  assert.equal((await t('shehan_x')).status, 201); assert.equal((await t('Shehan_X')).status, 409); for (const h of ['ab', 'admin', 'swiftcut.team', 'a..b', '.abc', 'x y z', '<b>', 'fuck.you']) assert.ok([400, 409].includes((await t(h)).status), h);
  assert.equal((await t('okay1', { agreed: false })).j.error, 'terms'); assert.equal((await t('okay2', { name: ' ' })).j.error, 'no_name');
});
test('three reports from different places hide a new template; one place counts once', async () => {
  const e = env(), token = await join(e, 'ddd'); const { j } = await call(e, 'POST', '/v1/templates', { template: sample() }, { token }), rep = (ip) => call(e, 'POST', `/v1/templates/${j.code}/report`, { reason: 'spam' }, { ip });
  await rep('2.2.2.2'); await rep('2.2.2.2'); await rep('2.2.2.2'); assert.equal((await call(e, 'GET', '/v1/templates/' + j.code)).status, 200); await rep('3.3.3.3'); await rep('2001:db8:1:2::1'); assert.equal((await call(e, 'GET', '/v1/templates/' + j.code)).status, 404); assert.equal((await call(e, 'GET', '/t/' + j.code)).status, 404);
  assert.equal((await call(e, 'GET', '/v1/me', undefined, { token })).j.templates[0].status, 'hidden'); assert.ok(!JSON.stringify(e.DB.raw.prepare('SELECT * FROM reports').all()).includes('2.2.2.2'));
});
test('deleting a profile takes everything along; blocked creators vanish', async () => {
  const e = env(), a = await join(e, 'eee'), b = await join(e, 'fff'); const x = (await call(e, 'POST', '/v1/templates', { template: sample() }, { token: a })).j.code, y = (await call(e, 'POST', '/v1/templates', { template: sample() }, { token: b })).j.code;
  assert.equal((await call(e, 'DELETE', '/v1/me', undefined, { token: a })).status, 200); assert.equal((await call(e, 'GET', '/v1/templates/' + x)).status, 404); assert.equal((await call(e, 'GET', '/@eee')).status, 404); assert.equal((await call(e, 'GET', '/v1/me', undefined, { token: a })).status, 401); assert.equal((await call(e, 'GET', '/v1/templates/' + y)).status, 200);
  e.DB.raw.exec("UPDATE creators SET blocked = 1 WHERE handle = 'fff'"); assert.equal((await call(e, 'GET', '/v1/templates/' + y)).status, 404); assert.equal((await call(e, 'GET', '/v1/me', undefined, { token: b })).status, 401);
});
test('limits', async () => {
  const e = env(); let s; for (let i = 0; i < 21; i++) s = await call(e, 'POST', '/v1/creators', { handle: 'user' + i, name: 'A', agreed: true }); assert.equal(s.status, 429);
  const token = await join(e, 'many', '9.9.9.9'); let last; for (let i = 0; i < 101; i++) last = await call(e, 'POST', '/v1/templates', { template: sample() }, { token, ip: '9.9.9.9' }); assert.equal(last.j.error, 'too_many'); for (let i = 0; i < 20; i++) last = await call(e, 'DELETE', '/v1/templates/99999', undefined, { token, ip: '9.9.9.9' }); assert.equal(last.status, 429);
});
test('pages', async () => {
  const e = env(); for (const p of ['/', '/privacy', '/terms', '/support', '/t/', '/copyright', '/admin']) { const r = await call(e, 'GET', p); assert.equal(r.status, 200, p); assert.match(r.t, /<h1/); }
  for (const p of ['/nope', '/t/123', '/@a', '/%E0%A4%A', '/t/99999']) assert.equal((await call(e, 'GET', p)).status, 404, p); assert.equal((await call(e, 'POST', '/', {})).status, 404); assert.equal((await call(e, 'GET', '/v1/nope')).j.error, 'not_found');
  assert.ok(!rude('අද මෙනු එක') && !rude('Class of 2026') && !rude('STREET') && !rude('සුබ අලුත් අවුරුද්දක්'));
});

const put = async (e, token, o = {}, f = () => {}) => { const t = sample(); f(t); return call(e, 'POST', '/v1/templates', { template: t, ...o }, { token }); }, desk = (e, M, p, b) => call(e, M, '/v1/admin/' + p, b, { token: 'a'.repeat(40) });
test('nothing is listed before someone has looked, and a new version is looked at again', async () => {
  const e = env(), token = await join(e, 'maker'), { j } = await put(e, token, { list: true, categories: ['sinhala', 'family'], about: 'පෙරහැර දවස' }); assert.equal(j.status, 'in_review'); assert.equal((await call(e, 'GET', '/v1/templates?sort=new')).j.templates.length, 0);
  const q = (await desk(e, 'GET', 'queue')).j; assert.equal(q.review[0].code, j.code); assert.ok(q.review[0].words.includes('පෙරහැර')); assert.equal((await desk(e, 'POST', 'templates/' + j.code, { action: 'approve', version: 2 })).status, 404, 'approving something else than was looked at'); assert.equal((await desk(e, 'POST', 'templates/' + j.code, { action: 'approve', version: 1 })).status, 200);
  for (const s of ['sort=new', 'sort=trending&category=sinhala', 'sort=new&q=%E0%B6%B4%E0%B7%99', 'q=maker']) { const l = (await call(e, 'GET', '/v1/templates?' + s)).j.templates; assert.equal(l.length, 1, s); assert.equal(l[0].template.slots.length, 8); assert.deepEqual(l[0].categories, ['sinhala', 'family']); assert.ok(!('status' in l[0])); }
  for (const s of ['sort=featured', 'category=travel', 'q=%25', "q=' OR 1=1 --", 'category=x']) assert.equal((await call(e, 'GET', '/v1/templates?' + s)).j.templates.length, 0, s);
  await desk(e, 'POST', 'templates/' + j.code, { action: 'feature' }); assert.equal((await call(e, 'GET', '/v1/templates?sort=featured')).j.templates.length, 1);
  const u = await call(e, 'PUT', '/v1/templates/' + j.code, { template: { ...sample(), name: 'දෙවෙනි' }, list: true }, { token }); assert.deepEqual(u.j, { code: j.code, version: 2, status: 'in_review' }); const g = (await call(e, 'GET', '/v1/templates/' + j.code)).j; assert.equal(g.name, 'දෙවෙනි'); assert.equal(g.template.version, 2); assert.equal((await call(e, 'GET', '/v1/templates?sort=new')).j.templates.length, 0);
  assert.equal((await call(e, 'PUT', '/v1/templates/' + j.code, { template: sample() }, { token: await join(e, 'other') })).status, 404); for (const t of [undefined, 'b'.repeat(40), token]) assert.equal((await call(e, 'GET', '/v1/admin/queue', undefined, { token: t })).status, 401); assert.equal((await call(env({ ADMIN_TOKEN: undefined }), 'GET', '/v1/admin/queue', undefined, { token: 'undefined'.repeat(4) })).status, 401);
});
test('ratings, favourites and uses can be pushed only so far', async () => {
  const e = env(), a = await join(e, 'aaa'), { code } = (await put(e, a)).j, fans = await Promise.all([1, 2, 3].map((i) => join(e, 'fan' + i))); assert.equal((await call(e, 'PUT', `/v1/templates/${code}/rating`, { stars: 5 }, { token: a })).status, 403);
  for (const f of fans) { await call(e, 'PUT', `/v1/templates/${code}/rating`, { stars: 5 }, { token: f }); await call(e, 'PUT', `/v1/templates/${code}/rating`, { stars: 4 }, { token: f }); for (let i = 0; i < 2; i++) await call(e, 'PUT', `/v1/templates/${code}/favourite`, {}, { token: f }); } for (const s of [0, 6, 4.5, '5', null]) assert.equal((await call(e, 'PUT', `/v1/templates/${code}/rating`, { stars: s }, { token: fans[0] })).status, 400);
  let g = (await call(e, 'GET', '/v1/templates/' + code)).j; assert.equal(g.rating, 4); assert.equal(g.ratings, 3); assert.equal(g.favourites, 3); assert.equal((await call(e, 'PUT', `/v1/templates/${code}/favourite`, {})).status, 401);
  let r; for (let i = 0; i < 11; i++) r = await call(e, 'POST', `/v1/templates/${code}/use`, {}); assert.equal(r.status, 429); await call(e, 'DELETE', '/v1/me', undefined, { token: fans[0] }); g = (await call(e, 'GET', '/v1/templates/' + code)).j; assert.equal(g.uses, 10); assert.equal(g.favourites, 2); assert.equal(g.ratings, 2);
});
test('approved templates need more reports, and everything is written down', async () => {
  const e = env(), t = await join(e, 'aaa'), { code } = (await put(e, t, { list: true })).j; await desk(e, 'POST', 'templates/' + code, { action: 'approve', version: 1 }); for (let i = 0; i < 5; i++) await call(e, 'POST', `/v1/templates/${code}/report`, { reason: 'spam' }, { ip: '7.7.7.' + i }); assert.equal((await call(e, 'GET', '/v1/templates/' + code)).status, 200); await call(e, 'POST', `/v1/templates/${code}/report`, { reason: 'spam' }, { ip: '8.8.8.8' }); assert.equal((await call(e, 'GET', '/v1/templates/' + code)).status, 404);
  await desk(e, 'POST', 'templates/' + code, { action: 'restore' }); assert.equal((await call(e, 'GET', '/v1/templates/' + code)).status, 200); await desk(e, 'POST', 'creators/aaa', { action: 'block', note: 'spam' }); assert.equal((await call(e, 'GET', '/v1/me', undefined, { token: t })).status, 401); assert.deepEqual((await desk(e, 'GET', 'stats')).j.history.map((h) => h.action), ['block', 'restore', 'auto_hidden', 'approve']);
});
test('music without the right to be published stays out', async () => {
  const e = env(), token = await join(e, 'aaa'), song = (id) => (t) => { t.schema = 'swiftcut.template/1'; t.sounds = [{ id, start: 0, from: 2, duration: 3, volume: 1, fadeIn: 0, fadeOut: 0 }]; delete t.music; }; assert.equal((await put(e, token, {}, song('some-hit'))).j.error, 'music_rights'); const a = await put(e, token, {}, song('lofi')); assert.equal(a.status, 201); assert.equal((await put(e, token)).status, 201);
  await desk(e, 'PUT', 'music/lofi', { reason: 'licence ended' }); assert.equal((await put(e, token, {}, song('lofi'))).j.error, 'music_rights'); assert.equal((await call(e, 'GET', '/v1/templates/' + a.j.code)).status, 404);
  const l = { rights: { composition: true, master: true, sync: true, performers: true }, uses: ['post', 'template'], territories: ['*'], ends: '2027-01-01' }, m = (x) => [{ id: 'x', license: { ...l, ...x } }]; assert.ok(mayPublish('x', '2026-12-30', m({}))); for (const x of [{ ends: '2026-01-01' }, { starts: '2028-01-01' }, { uses: ['post'] }, { territories: ['LK'] }, { except: ['US'] }, { rights: { ...l.rights, performers: false } }]) assert.ok(!mayPublish('x', '2026-12-30', m(x)), JSON.stringify(x)); assert.ok(!mayPublish('x', '2026-12-30', [{ id: 'x' }]));
});
test('copyright claims', async () => {
  const e = env(), token = await join(e, 'aaa'), { code } = (await put(e, token)).j, good = { code, name: 'Nimal', email: 'n@x.lk', work: 'my song, 2020', statement: 'the words are mine', agreed: 'yes' }, form = (o) => call(e, 'POST', '/copyright', new URLSearchParams({ ...good, ...o }).toString(), { type: 'application/x-www-form-urlencoded', ip: String(Math.random()) });
  assert.match((await form({})).t, /We have your claim/); for (const o of [{ email: 'x' }, { code: '99999' }, { agreed: '' }, { work: '' }]) assert.equal((await form(o)).status, 400); assert.equal((await call(e, 'GET', '/v1/templates/' + code)).status, 200, 'a claim alone takes nothing down');
  const c = (await desk(e, 'GET', 'queue')).j.claims; assert.equal(c.length, 1); assert.equal((await desk(e, 'POST', 'claims/' + c[0].id, { action: 'uphold', note: 'checked' })).status, 200); assert.equal((await call(e, 'GET', '/v1/templates/' + code)).status, 404);
});
test('a full 2.0 template survives; what doesn\'t belong is dropped', async () => {
  const e = env(), token = await join(e, 'aaa'), full = JSON.parse(readFileSync(new URL('./full.template.json', import.meta.url), 'utf8')); full.slots[0].clip.sound = { file: 'x', noise: 1 }; full.sound = 'AAAA'; const r = await call(e, 'POST', '/v1/templates', { template: full }, { token }); assert.equal(r.status, 201, r.t); const g = (await call(e, 'GET', '/v1/templates/' + r.j.code)).j.template; assert.ok(!('sound' in g)); assert.ok(!('sound' in g.slots[0].clip)); delete full.sound; delete full.slots[0].clip.sound; assert.deepEqual(g, { ...full, version: 1 });
  for (const f of [(t) => (t.slots[0].clip.media.file = '../../x'), (t) => (t.slots[0].clip.speed = 0), (t) => (t.slots[0].clip.pro.grade.curves = []), (t) => (t.requires = ['x'])]) { const t = structuredClone(full); f(t); assert.equal((await call(e, 'POST', '/v1/templates', { template: t }, { token })).status, 400, f.toString()); }
});
test('what the app itself writes is accepted whole', async () => { const e = env(), token = await join(e, 'aaa'), t = JSON.parse(readFileSync(new URL('./app.template.json', import.meta.url), 'utf8')), r = await call(e, 'POST', '/v1/templates', { template: t }, { token }); assert.equal(r.status, 201, r.t); const g = (await call(e, 'GET', '/v1/templates/' + r.j.code)).j.template; for (const k of Object.keys(t)) assert.ok(k in g, 'lost: ' + k); assert.deepEqual(g.slots, t.slots); assert.deepEqual(g.overlays, t.overlays); });
test('accounts: only properly signed tokens; a phone\'s profile can move to an account once', async () => {
  outside(); const e = full(), id = crypto.randomUUID(), t = jwt(id), phone = await join(e, 'nimal'); await put(e, phone);
  for (const x of [jwt(id, {}, {}, strange), jwt(id, { exp: 1 }), jwt(id, { iss: 'https://evil' }), jwt(id, { aud: 'x' }), jwt(id, { role: 'service_role' }), jwt(id, { is_anonymous: true }), jwt("x' OR 1"), jwt(id, {}, { alg: 'none' }), jwt(id, {}, { alg: 'HS256' }), jwt(id, {}, { kid: 'k2' }), t.slice(0, -4) + 'AAAA', t.split('.').slice(0, 2).join('.') + '.']) assert.equal((await call(e, 'GET', '/v1/me', undefined, { token: x })).status, 401, x.slice(0, 40));
  assert.equal((await call(e, 'GET', '/v1/me', undefined, { token: t })).status, 404); assert.equal((await call(e, 'POST', '/v1/me/link', { token: phone }, { token: t })).status, 200); assert.equal((await call(e, 'GET', '/v1/me', undefined, { token: phone })).status, 401); assert.equal((await call(e, 'GET', '/v1/me', undefined, { token: t })).j.templates.length, 1);
  assert.equal((await call(e, 'POST', '/v1/me/link', { token: phone }, { token: jwt(crypto.randomUUID()) })).status, 404); const second = await join(e, 'second'); assert.equal((await call(e, 'POST', '/v1/me/link', { token: second }, { token: t })).status, 409); assert.equal((await call(e, 'GET', '/v1/me', undefined, { token: second })).status, 200);
  const n = await call(e, 'POST', '/v1/creators', { handle: 'kamal', name: 'K', agreed: true }, { token: jwt(crypto.randomUUID()) }); assert.equal(n.status, 201); assert.ok(!('token' in n.j));
});
test('switched off means switched off, and a missing secret stops everything', async () => {
  const f = async (e) => (await call(e, 'GET', '/v1/config')).j; assert.deepEqual((await f(env())).features, ['gallery']); const c = await f(full()); assert.deepEqual(c.features.sort(), ['accounts', 'ai', 'gallery', 'store', 'studio', 'sync', 'voice']); assert.ok(!JSON.stringify(c).includes('secret')); assert.ok(!(await f(full({ OFF: 'studio, voice' }))).features.includes('studio'));
  assert.deepEqual((await f(env({ HASH_SECRET: 'short' }))).features, []); assert.equal((await call(env({ HASH_SECRET: undefined }), 'POST', '/v1/creators', { handle: 'abc', name: 'a', agreed: true })).status, 503); for (const p of ['/v1/studio/models', '/v1/projects', '/v1/account', '/v1/ai/voice']) assert.equal((await call(env(), 'GET', p)).status, 503, p);
});
test('the first migration alone, then the second, keeps what was there', () => { const a = d1(1).raw; a.exec("INSERT INTO creators VALUES ('1','h','old','Old',1,0); INSERT INTO templates VALUES ('12345','1','t','{}',1,1,1,0,0)"); const dir = new URL('../migrations/0002_platform.sql', import.meta.url), back = new URL('../rollback/0002_platform.sql', import.meta.url), cols = () => a.prepare("SELECT name FROM pragma_table_info('templates')").all().length, n = cols(); a.exec(readFileSync(dir, 'utf8')); assert.equal(a.prepare('SELECT status FROM templates').get().status, 'code_only'); a.exec(readFileSync(back, 'utf8')); assert.equal(cols(), n); assert.equal(a.prepare('SELECT COUNT(*) AS n FROM templates').get().n, 1); a.exec(readFileSync(dir, 'utf8')); });
test('places', () => { const p = (ip) => place({ headers: new Headers({ 'cf-connecting-ip': ip }) }); assert.equal(p('2001:db8:1:2:3:4:5:6'), p('2001:0db8:1:2::9')); assert.notEqual(p('2001:db8:1:2::1'), p('2001:db8:1:3::1')); assert.equal(p('1.2.3.4'), '1.2.3.4'); assert.equal(p('::1'), p('0:0:0:0:9::')); });
test('the clock cleans up', async () => { const e = env(); e.DB.raw.exec("INSERT INTO counters VALUES ('a', 1, 1)"); await worker.scheduled({ cron: '17 * * * *' }, e); assert.equal(e.DB.raw.prepare('SELECT COUNT(*) AS n FROM counters').get().n, 0); void DatabaseSync; });
