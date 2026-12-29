import assert from 'node:assert/strict'; import { randomUUID } from 'node:crypto'; import { readFileSync, readdirSync } from 'node:fs'; import { after, before, test } from 'node:test'; import { start } from './pg.mjs';
let db; before(async () => { db = start(); await db.migrate(); }); after(() => db?.stop());
const person = async (credits = 0) => { const id = randomUUID(); await db.psql(`insert into auth.users values ('${id}', 'x@y.z')`); if (credits) await db.rpc('api_credits_adjust', { user: id, amount: credits, reason: 'test money', ref: randomUUID(), actor: 'test' }); return id; };
const wallet = async (u) => (await db.rpc('api_account', { user: u })).credits, job = (user, o = {}) => db.rpc('api_job_start', { user, key: randomUUID(), kind: 'text_to_video', model: 'm', provider: 'p', credits: 30, seconds: 5, aspect: '9:16', prompt: 'a', ...o });
const no = (p, why) => assert.rejects(p, (e) => (assert.match(e.message, why), true));
const sha = (c) => c.repeat(64);

test('people see only their own rows and can write nothing', async () => {
  const a = await person(100), b = await person(100); await job(a); await db.rpc('api_asset_begin', { user: a, sha256: sha('a'), bytes: 5 }); await db.rpc('api_asset_end', { user: a, sha256: sha('a'), ok: true }); await db.rpc('api_project_save', { user: a, id: randomUUID(), name: 'x', base: 0, manifest: { files: [{ name: 'a', sha256: sha('a'), bytes: 5 }] } });
  for (const t of ['profiles', 'credit_wallets', 'credit_transactions', 'ai_generation_jobs', 'assets', 'user_projects', 'user_project_versions']) {
    const col = t === 'profiles' ? 'id' : 'user_id'; assert.ok(Number(await db.psql(`select count(${col}) from public.${t}`, 'authenticated', a)) > 0, t); assert.equal(await db.psql(`select count(*) from public.${t} where ${col} <> '${b}'`, 'authenticated', b), '0', t);
    await no(db.psql(`delete from public.${t}`, 'authenticated', a), /permission denied/); await no(db.psql(`select ${col} from public.${t}`, 'anon'), /permission denied/);
  }
  await no(db.psql(`update public.credit_wallets set available = 9999`, 'authenticated', a), /permission denied/); await no(db.psql('select provider_ref from public.ai_generation_jobs', 'authenticated', a), /permission denied/);
  for (const t of ['audit_log', 'store_transactions']) await no(db.psql(`select * from public.${t}`, 'authenticated', a), /permission denied/);
  for (const f of ['api_account', 'api_store', 'api_credits_adjust', 'api_job_update']) for (const r of ['anon', 'authenticated']) await no(db.rpc(f, { user: a }, r), /permission denied/);
  await no(db.psql(`update public.credit_transactions set amount = 1`, 'service_role'), /permission denied/); await no(db.psql(`delete from public.audit_log`, 'service_role'), /permission denied/);
  assert.equal(await db.psql(`select count(*) from pg_tables where schemaname = 'public' and not rowsecurity`), '0');
});
test('credits are held, used or given back, once', async () => {
  const u = await person(100), key = randomUUID(), j = await job(u, { key }); assert.equal(j.new, true); assert.deepEqual(await wallet(u), { available: 70, reserved: 30 });
  assert.equal((await job(u, { key })).id, j.id); assert.deepEqual(await wallet(u), { available: 70, reserved: 30 });
  await no(db.rpc('api_job_update', { id: j.id, status: 'succeeded' }), /bad_request/);
  for (let i = 0; i < 3; i++) await db.rpc('api_job_update', { id: j.id, status: 'succeeded', result: 'k' }); await db.rpc('api_job_update', { id: j.id, status: 'failed', error: 'late' }); assert.deepEqual(await wallet(u), { available: 70, reserved: 0 });
  const f = await job(u); for (let i = 0; i < 3; i++) await db.rpc('api_job_update', { id: f.id, status: 'failed', error: 'x' }); assert.deepEqual(await wallet(u), { available: 70, reserved: 0 });
  assert.equal((await db.rpc('api_job_update', { id: j.id, status: 'expired' })).result, null); assert.deepEqual(await wallet(u), { available: 70, reserved: 0 });
  const e = (await db.rpc('api_credits', { user: u })).entries; assert.equal(e.reduce((a, x) => a + x.amount, 0), 70);
  await no(db.rpc('api_job_get', { id: j.id, user: await person() }), /not_found/); await no(job(u, { credits: 71 }), /no_credits/); await no(job(u, { credits: -5 }), /bad_request/); await no(job(randomUUID()), /unauthorized/);
});
test('twenty requests at once never spend more than there is', async () => {
  const u = await person(100); await db.rpc('api_account', { user: u, daily_limit: 5000 }); const r = await Promise.allSettled(Array.from({ length: 20 }, () => job(u, { credits: 40 }))); assert.equal(r.filter((x) => x.status === 'fulfilled').length, 2); assert.deepEqual(await wallet(u), { available: 20, reserved: 80 });
  const v = await person(100), key = randomUUID(), s = await Promise.all(Array.from({ length: 10 }, () => job(v, { key }))); assert.equal(new Set(s.map((x) => x.id)).size, 1); assert.deepEqual(await wallet(v), { available: 70, reserved: 30 });
  const t = await Promise.all([...Array(8)].map((_, i) => db.rpc('api_job_update', { id: s[0].id, status: i % 2 ? 'failed' : 'succeeded', result: 'k' }))); assert.equal(t.filter((x) => x.changed).length, 1); const w = await wallet(v); assert.equal(w.reserved, 0); assert.ok([70, 100].includes(w.available));
});
test('daily limit and three at a time', async () => {
  const u = await person(1000); await db.rpc('api_account', { user: u, daily_limit: 60 }); await job(u); const b = await job(u); await no(job(u), /spending_limit/); await db.rpc('api_job_update', { id: b.id, status: 'failed' }); await job(u);
  await db.rpc('api_account', { user: u, daily_limit: 5000 }); await job(u); await no(job(u), /too_many/); await no(db.rpc('api_account', { user: u, daily_limit: 99999 }), /bad_request/);
});
const sub = (o = {}) => ({ id: randomUUID(), original: randomUUID(), product: 'com.swiftlabslk.swiftcut.premium.monthly', purchased: new Date().toISOString(), expires: new Date(Date.now() + 864e5 * 30).toISOString(), signed: new Date().toISOString(), environment: 'Sandbox', ...o });
test('a purchase counts once, for one account, and refunds are taken back', async () => {
  const u = await person(), t = sub(); await Promise.all([1, 2, 3, 4].map(() => db.rpc('api_store', { user: u, ...t }))); let a = await db.rpc('api_account', { user: u }); assert.equal(a.credits.available, 100); assert.equal(a.plan.premium, true); assert.equal(a.cloudLimit, 50 * 1024 ** 3);
  await no(db.rpc('api_store', { user: await person(), ...t }), /other_account/);
  await db.rpc('api_store', { ...t, id: randomUUID() }); assert.equal((await wallet(u)).available, 200, 'a renewal from Apple finds its owner');
  await db.rpc('api_store', { ...t, status: 'expired', signed: '2020-01-01T00:00:00Z' }); assert.equal((await db.rpc('api_account', { user: u })).plan.premium, true, 'old news is ignored');
  await job(u, { credits: 50 }); await db.rpc('api_job_start', { user: u, key: randomUUID(), kind: 'text_to_video', model: 'm', provider: 'p', credits: 50, seconds: 5, aspect: '1:1' });
  for (let i = 0; i < 2; i++) await db.rpc('api_store', { ...t, revoked: new Date().toISOString(), signed: new Date(Date.now() + 1000).toISOString() }); a = await db.rpc('api_account', { user: u }); assert.equal(a.credits.available, 0); assert.equal(a.plan.premium, false); assert.equal(a.plan.status, 'revoked');
  const v = await person(), pack = sub({ product: 'com.swiftlabslk.swiftcut.credits.500', expires: null }); await db.rpc('api_store', { user: v, ...pack }); assert.equal((await wallet(v)).available, 500);
  await db.rpc('api_account_delete', { user: v }); const w = await person(); await db.rpc('api_store', { user: w, ...pack }); assert.equal((await wallet(w)).available, 0, 'the same purchase gives nothing to a new account');
  assert.deepEqual(await db.rpc('api_store', sub()), { known: false }); await no(db.rpc('api_store', { user: u, ...sub({ product: 'free.money' }) }), /bad_request/);
});
test('cloud projects: versions, conflicts, space, sweeping', async () => {
  const u = await person(), id = randomUUID(), put = async (c, bytes = 10) => { await db.rpc('api_asset_begin', { user: u, sha256: sha(c), bytes }); await db.rpc('api_asset_end', { user: u, sha256: sha(c), ok: true }); }, m = (...c) => ({ files: c.map((x) => ({ name: x, sha256: sha(x), bytes: 10 })) }), save = (base, man, user = u) => db.rpc('api_project_save', { user, id, name: 'n' + base, base, manifest: man });
  await no(save(0, m('b')), /missing_files/); await put('b'); assert.deepEqual((await db.rpc('api_assets_missing', { user: u, files: m('b', 'c').files })).missing, [sha('c')]);
  assert.equal((await save(0, m('b'))).revision, 1); await no(save(0, m('b')), /conflict/); const r = await Promise.allSettled([1, 2, 3].map(() => save(1, m('b')))); assert.equal(r.filter((x) => x.status === 'fulfilled').length, 1);
  await put('c'); for (let i = 2; i < 14; i++) await save(i, m('c')); assert.equal((await db.rpc('api_project_get', { user: u, id })).revisions.length, 10); assert.equal((await db.rpc('api_project_get', { user: u, id, revision: 6 })).name, 'n5'); await no(db.rpc('api_project_get', { user: u, id, revision: 1 }), /not_found/); await no(db.rpc('api_project_get', { user: await person(), id }), /not_found/);
  assert.deepEqual((await db.rpc('api_assets_sweep', { user: u })).files, []); await db.psql(`update public.assets set created_at = now() - interval '2 days' where user_id = '${u}'`); assert.deepEqual((await db.rpc('api_assets_sweep', { user: u })).files, [{ user: u, sha256: sha('b') }]);
  await no(db.rpc('api_asset_begin', { user: u, sha256: sha('d'), bytes: 536870912 }), /quota/); const big = await Promise.allSettled(['e', 'f', '0'].map((c) => db.rpc('api_asset_begin', { user: u, sha256: sha(c), bytes: 300_000_000 }))); assert.equal(big.filter((x) => x.status === 'fulfilled').length, 1);
  await no(db.rpc('api_asset_get', { user: u, sha256: sha('e') }), /not_found/); await db.rpc('api_project_delete', { user: u, id }); await no(db.rpc('api_project_delete', { user: u, id }), /not_found/); await db.rpc('api_account_delete', { user: u }); assert.equal(await db.psql(`select count(*) from public.assets where user_id = '${u}'`), '0');
});
test('migrations can be undone and applied again', async () => {
  const d = start(); try { await d.migrate(); for (const f of readdirSync(new URL('../rollback', import.meta.url)).sort().reverse()) await d.file('rollback/' + f); assert.equal(await d.psql(`select count(*) from pg_class c join pg_namespace n on n.oid = c.relnamespace where n.nspname = 'public'`), '0'); for (const f of readdirSync(new URL('../migrations', import.meta.url)).sort()) await d.file('migrations/' + f); } finally { d.stop(); }
});
