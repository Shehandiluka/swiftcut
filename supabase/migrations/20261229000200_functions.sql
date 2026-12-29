-- The only way money, jobs and cloud projects change. Each function takes one JSON object, checks everything itself, and either does all of its work or none.
-- They run as service_role through the Worker, which has already checked who the person is; p.user is never taken from the phone.
-- A refusal is raised as an exception whose message is one short word the Worker knows.
begin;
create schema if not exists private;
revoke all on schema private from public;
grant usage on schema private to service_role;

-- Makes sure the person has a profile and a wallet, and locks the wallet: everything about one person's credits happens one at a time.
create function private.open(u uuid) returns public.credit_wallets language plpgsql set search_path = '' as $$
declare w public.credit_wallets; begin
  if u is null then raise exception 'unauthorized'; end if;
  begin insert into public.profiles (id) values (u) on conflict do nothing; exception when foreign_key_violation then raise exception 'unauthorized'; end;
  insert into public.credit_wallets (user_id) values (u) on conflict do nothing;
  select * into w from public.credit_wallets where user_id = u for update; return w;
end $$;

-- Writes one line in the ledger and changes the wallet with it. Returns false when that line is already there.
create function private.move(u uuid, k text, spend integer, hold integer, r text, j uuid default null) returns boolean language plpgsql set search_path = '' as $$ begin
  insert into public.credit_transactions (user_id, kind, amount, job_id, ref) values (u, k, spend, j, r) on conflict (ref) do nothing;
  if not found then return false; end if;
  update public.credit_wallets set available = available + spend, reserved = reserved + hold, updated_at = now() where user_id = u; return true;
end $$;

create function private.premium(u uuid) returns boolean language sql stable set search_path = '' as $$
  select exists (select 1 from public.subscriptions where user_id = u and status in ('active', 'grace') and expires_at > now()) $$;
create function private.cloud_limit(u uuid) returns bigint language sql stable set search_path = '' as $$
  select case when private.premium(u) then 50::bigint * 1073741824 else 536870912::bigint end $$;
create function private.cloud_bytes(u uuid) returns bigint language sql stable set search_path = '' as $$
  select coalesce(sum(bytes), 0)::bigint from public.assets where user_id = u $$;
create function private.spent_today(u uuid) returns integer language sql stable set search_path = '' as $$
  select coalesce(sum(credits), 0)::integer from public.ai_generation_jobs where user_id = u and created_at >= date_trunc('day', now() at time zone 'utc') at time zone 'utc' and status not in ('failed', 'cancelled') $$;
create function private.job(j public.ai_generation_jobs) returns jsonb language sql stable set search_path = '' as $$
  select jsonb_build_object('id', j.id, 'user', j.user_id, 'kind', j.kind, 'model', j.model, 'provider', j.provider, 'ref', j.provider_ref, 'status', j.status, 'progress', j.progress, 'credits', j.credits, 'seconds', j.seconds, 'aspect', j.aspect, 'prompt', j.prompt, 'error', j.error, 'result', j.result_key, 'at', j.created_at, 'updated', j.updated_at, 'expires', j.expires_at) $$;

create function public.api_account(p jsonb) returns jsonb language plpgsql set search_path = '' as $$
declare u uuid := (p->>'user')::uuid; w public.credit_wallets := private.open(u); s public.subscriptions; begin
  if p ? 'daily_limit' then
    if (p->>'daily_limit')::integer not between 0 and 5000 then raise exception 'bad_request'; end if;
    update public.profiles set daily_limit = (p->>'daily_limit')::integer where id = u;
  end if;
  select * into s from public.subscriptions where user_id = u order by (status in ('active', 'grace') and expires_at > now()) desc, expires_at desc limit 1;
  return jsonb_build_object('id', u,
    'plan', jsonb_build_object('premium', private.premium(u), 'product', s.product, 'status', coalesce(case when s.expires_at <= now() and s.status in ('active', 'grace') then 'expired' else s.status end, 'none'), 'until', s.expires_at, 'renews', s.renews),
    'credits', jsonb_build_object('available', w.available, 'reserved', w.reserved),
    'dailyLimit', (select daily_limit from public.profiles where id = u), 'spentToday', private.spent_today(u), 'cloudBytes', private.cloud_bytes(u), 'cloudLimit', private.cloud_limit(u));
end $$;

create function public.api_credits(p jsonb) returns jsonb language sql stable set search_path = '' as $$
  select jsonb_build_object('entries', coalesce(jsonb_agg(x order by x->>'at' desc), '[]')) from
    (select jsonb_build_object('id', id, 'kind', kind, 'amount', amount, 'at', created_at, 'job', job_id) x from public.credit_transactions where user_id = (p->>'user')::uuid and kind <> 'settle' order by created_at desc limit 100) t $$;

-- Holds the credits and writes the job down before anything is sent to a paid service.
create function public.api_job_start(p jsonb) returns jsonb language plpgsql set search_path = '' as $$
declare u uuid := (p->>'user')::uuid; c integer := (p->>'credits')::integer; w public.credit_wallets := private.open(u); j public.ai_generation_jobs; begin
  select * into j from public.ai_generation_jobs where user_id = u and idempotency_key = p->>'key';
  if found then return private.job(j) || '{"new": false}'; end if;
  if c is null or c <= 0 then raise exception 'bad_request'; end if;
  if (select count(*) from public.ai_generation_jobs where user_id = u and status in ('queued', 'running')) >= 3 then raise exception 'too_many'; end if;
  if w.available < c then raise exception 'no_credits'; end if;
  if private.spent_today(u) + c > (select daily_limit from public.profiles where id = u) then raise exception 'spending_limit'; end if;
  insert into public.ai_generation_jobs (user_id, idempotency_key, kind, model, provider, credits, seconds, aspect, prompt)
    values (u, p->>'key', p->>'kind', p->>'model', p->>'provider', c, (p->>'seconds')::integer, p->>'aspect', coalesce(p->>'prompt', '')) returning * into j;
  perform private.move(u, 'reserve', -c, c, 'reserve:' || j.id, j.id);
  return private.job(j) || '{"new": true}';
end $$;

-- Moves a job forward. A finished job never changes again, so a late or repeated answer from a provider can't pay out twice.
create function public.api_job_update(p jsonb) returns jsonb language plpgsql set search_path = '' as $$
declare i uuid := (p->>'id')::uuid; s text := p->>'status'; j public.ai_generation_jobs; u uuid; begin
  select user_id into u from public.ai_generation_jobs where id = i; if not found then raise exception 'not_found'; end if;
  perform private.open(u); select * into j from public.ai_generation_jobs where id = i for update;
  if j.status in ('succeeded', 'failed', 'cancelled', 'expired') then
    if s = 'expired' and j.status = 'succeeded' then update public.ai_generation_jobs set status = 'expired', result_key = null, updated_at = now() where id = i returning * into j; end if;
    return private.job(j) || '{"changed": false}';
  end if;
  if s = 'succeeded' and coalesce(p->>'result', j.result_key) is null then raise exception 'bad_request'; end if;
  update public.ai_generation_jobs set status = coalesce(s, status), progress = coalesce((p->>'progress')::real, progress), provider_ref = coalesce(p->>'ref', provider_ref), error = coalesce(left(p->>'error', 60), error), result_key = coalesce(p->>'result', result_key),
    updated_at = now(), finished_at = case when s in ('succeeded', 'failed', 'cancelled') then now() end, expires_at = case when s = 'succeeded' then now() + interval '30 days' end where id = i returning * into j;
  if j.status = 'succeeded' then perform private.move(u, 'settle', 0, -j.credits, 'settle:' || i, i);
  elsif j.status in ('failed', 'cancelled') then perform private.move(u, 'release', j.credits, -j.credits, 'release:' || i, i); end if;
  return private.job(j) || '{"changed": true}';
end $$;
create function public.api_job_get(p jsonb) returns jsonb language plpgsql stable set search_path = '' as $$
declare j public.ai_generation_jobs; begin select * into j from public.ai_generation_jobs where id = (p->>'id')::uuid and (p->>'user' is null or user_id = (p->>'user')::uuid); if not found then raise exception 'not_found'; end if; return private.job(j); end $$;
create function public.api_jobs(p jsonb) returns jsonb language sql stable set search_path = '' as $$
  select coalesce(jsonb_agg(private.job(j) order by j.created_at desc), '[]') from (select * from public.ai_generation_jobs where user_id = (p->>'user')::uuid order by created_at desc limit 50) j $$;
-- For the Worker's clock: jobs still open, and finished videos whose time is up.
create function public.api_jobs_due(p jsonb) returns jsonb language sql stable set search_path = '' as $$
  select jsonb_build_object(
    'open', (select coalesce(jsonb_agg(private.job(j)), '[]') from (select * from public.ai_generation_jobs where status in ('queued', 'running') order by updated_at limit 50) j),
    'expired', (select coalesce(jsonb_agg(private.job(j)), '[]') from (select * from public.ai_generation_jobs where result_key is not null and expires_at < now() order by expires_at limit 50) j)) $$;

-- One Apple transaction whose signature the Worker has checked. p.user may be missing when the news comes from Apple; then the owner is looked up.
create function public.api_store(p jsonb) returns jsonb language plpgsql set search_path = '' as $$
declare u uuid := (p->>'user')::uuid; o text := p->>'original'; t text := p->>'id'; pr public.products; x public.store_transactions; s public.subscriptions; st text; gone timestamptz := (p->>'revoked')::timestamptz; signed timestamptz := (p->>'signed')::timestamptz; back integer; begin
  select * into pr from public.products where id = p->>'product'; if not found or t is null or o is null or signed is null then raise exception 'bad_request'; end if;
  perform pg_advisory_xact_lock(hashtextextended(o, 0));
  select * into s from public.subscriptions where original_id = o; select * into x from public.store_transactions where id = t;
  -- A purchase belongs to the first account that brought it, for as long as that account exists.
  if u is null then u := coalesce(x.user_id, s.user_id); if u is null then return '{"known": false}'; end if;
  elsif (x.user_id is not null and x.user_id <> u) or (s.user_id is not null and s.user_id <> u) then raise exception 'other_account'; end if;
  perform private.open(u);
  if x.id is null then
    insert into public.store_transactions (id, original_id, user_id, product, credits, environment, purchased_at) values (t, o, u, pr.id, case when gone is null then pr.credits else 0 end, p->>'environment', (p->>'purchased')::timestamptz) returning * into x;
    if gone is null and pr.credits > 0 then perform private.move(u, case pr.kind when 'credits' then 'purchase' else 'grant' end, pr.credits, 0, 'store:' || t); end if;
  elsif x.user_id is null then update public.store_transactions set user_id = u where id = t; end if;
  if gone is not null and x.revoked_at is null then
    -- Refunded by Apple. What has already been spent can't be taken back; the rest is.
    update public.store_transactions set revoked_at = gone where id = t;
    select least(available, x.credits) into back from public.credit_wallets where user_id = u;
    if back > 0 then perform private.move(u, 'refund', -back, 0, 'refund:' || t); end if;
    insert into public.audit_log (actor, action, target, details) values ('apple', 'refund', t, jsonb_build_object('credits', x.credits, 'taken', back));
  end if;
  if pr.kind = 'subscription' then
    st := case when gone is not null then 'revoked' when p->>'status' in ('active', 'grace', 'expired') then p->>'status' when (p->>'expires')::timestamptz <= now() then 'expired' else 'active' end;
    insert into public.subscriptions as z (original_id, user_id, product, status, expires_at, renews, environment, signed_at) values (o, u, pr.id, st, (p->>'expires')::timestamptz, (p->>'renews')::boolean, p->>'environment', signed)
      on conflict (original_id) do update set user_id = u, product = excluded.product, status = excluded.status, expires_at = excluded.expires_at, renews = coalesce(excluded.renews, z.renews), signed_at = excluded.signed_at, updated_at = now() where z.signed_at <= excluded.signed_at;
    update public.subscriptions set user_id = u where original_id = o and user_id is null;
  end if;
  return '{"known": true}';
end $$;

create function public.api_assets_missing(p jsonb) returns jsonb language plpgsql set search_path = '' as $$
declare u uuid := (p->>'user')::uuid; begin
  perform private.open(u);
  return jsonb_build_object('missing', (select coalesce(jsonb_agg(distinct f->>'sha256'), '[]') from jsonb_array_elements(p->'files') f where not exists (select 1 from public.assets a where a.user_id = u and a.sha256 = f->>'sha256' and a.ready)));
end $$;
-- Room is taken before the first byte arrives, so two uploads at once can't both use the last of it.
create function public.api_asset_begin(p jsonb) returns jsonb language plpgsql set search_path = '' as $$
declare u uuid := (p->>'user')::uuid; b bigint := (p->>'bytes')::bigint; a public.assets; begin
  perform private.open(u); select * into a from public.assets where user_id = u and sha256 = p->>'sha256';
  if a.ready then return '{"ready": true}'; end if;
  if private.cloud_bytes(u) - coalesce(a.bytes, 0) + b > private.cloud_limit(u) then raise exception 'quota'; end if;
  insert into public.assets (user_id, sha256, bytes) values (u, p->>'sha256', b) on conflict (user_id, sha256) do update set bytes = excluded.bytes, created_at = now(); return '{"ready": false}';
end $$;
create function public.api_asset_end(p jsonb) returns jsonb language plpgsql set search_path = '' as $$ begin
  if (p->>'ok')::boolean then update public.assets set ready = true, created_at = now() where user_id = (p->>'user')::uuid and sha256 = p->>'sha256';
  else delete from public.assets where user_id = (p->>'user')::uuid and sha256 = p->>'sha256' and not ready; end if; return '{"ok": true}';
end $$;
create function public.api_asset_get(p jsonb) returns jsonb language plpgsql stable set search_path = '' as $$
declare n bigint; begin select bytes into n from public.assets where user_id = (p->>'user')::uuid and sha256 = p->>'sha256' and ready; if not found then raise exception 'not_found'; end if; return jsonb_build_object('bytes', n); end $$;

create function public.api_projects(p jsonb) returns jsonb language sql stable set search_path = '' as $$
  select jsonb_build_object('projects', coalesce(jsonb_agg(jsonb_build_object('id', upper(id::text), 'name', name, 'revision', revision, 'bytes', bytes, 'updated', updated_at) order by updated_at desc), '[]')) from public.user_projects where user_id = (p->>'user')::uuid $$;
create function public.api_project_get(p jsonb) returns jsonb language plpgsql stable set search_path = '' as $$
declare v public.user_project_versions; begin
  select v2.* into v from public.user_project_versions v2 join public.user_projects q on q.user_id = v2.user_id and q.id = v2.project_id where q.user_id = (p->>'user')::uuid and q.id = (p->>'id')::uuid and v2.revision = coalesce((p->>'revision')::integer, q.revision);
  if not found then raise exception 'not_found'; end if;
  return jsonb_build_object('id', upper(v.project_id::text), 'name', v.name, 'revision', v.revision, 'updated', v.created_at, 'manifest', v.manifest, 'revisions', (select jsonb_agg(jsonb_build_object('revision', revision, 'at', created_at) order by revision desc) from public.user_project_versions where user_id = v.user_id and project_id = v.project_id));
end $$;
-- Saves a new version only when the phone has seen the last one. The ten newest are kept.
create function public.api_project_save(p jsonb) returns jsonb language plpgsql set search_path = '' as $$
declare u uuid := (p->>'user')::uuid; i uuid := (p->>'id')::uuid; base integer := (p->>'base')::integer; m jsonb := p->'manifest'; q public.user_projects; b bigint; r integer; begin
  perform private.open(u); select * into q from public.user_projects where user_id = u and id = i for update;
  if coalesce(q.revision, 0) <> base then raise exception 'conflict'; end if;
  if q.id is null and (select count(*) from public.user_projects where user_id = u) >= 500 then raise exception 'too_many'; end if;
  if exists (select 1 from jsonb_array_elements(m->'files') f where not exists (select 1 from public.assets a where a.user_id = u and a.sha256 = f->>'sha256' and a.ready)) then raise exception 'missing_files'; end if;
  select coalesce(sum(a.bytes), 0) into b from public.assets a where a.user_id = u and a.sha256 in (select f->>'sha256' from jsonb_array_elements(m->'files') f);
  r := base + 1;
  insert into public.user_projects as z (user_id, id, name, revision, bytes) values (u, i, p->>'name', r, b) on conflict (user_id, id) do update set name = excluded.name, revision = r, bytes = b, updated_at = now() returning * into q;
  insert into public.user_project_versions (user_id, project_id, revision, name, manifest, bytes) values (u, i, r, p->>'name', m, b);
  delete from public.user_project_versions where user_id = u and project_id = i and revision <= r - 10;
  return jsonb_build_object('revision', r, 'updated', q.updated_at);
end $$;
create function public.api_project_delete(p jsonb) returns jsonb language plpgsql set search_path = '' as $$ begin
  delete from public.user_projects where user_id = (p->>'user')::uuid and id = (p->>'id')::uuid; if not found then raise exception 'not_found'; end if; return '{"ok": true}'; end $$;
-- Files that no kept version uses any more and that are at least a day old, so an upload that is still going on is left alone. The Worker deletes the objects it is given.
create function public.api_assets_sweep(p jsonb) returns jsonb language plpgsql set search_path = '' as $$
declare o jsonb; begin
  with dead as (select a.user_id, a.sha256 from public.assets a where (p->>'user' is null or a.user_id = (p->>'user')::uuid) and a.created_at < now() - interval '1 day'
      and not exists (select 1 from public.user_project_versions v where v.user_id = a.user_id and v.manifest @> jsonb_build_object('files', jsonb_build_array(jsonb_build_object('sha256', a.sha256)))) limit 500 for update skip locked),
    gone as (delete from public.assets a using dead d where a.user_id = d.user_id and a.sha256 = d.sha256 returning a.user_id, a.sha256)
  select coalesce(jsonb_agg(jsonb_build_object('user', user_id, 'sha256', sha256)), '[]') into o from gone; return jsonb_build_object('files', o);
end $$;

-- Before the sign-in itself is deleted: stop open jobs, and say what else has to go.
create function public.api_account_delete(p jsonb) returns jsonb language plpgsql set search_path = '' as $$
declare u uuid := (p->>'user')::uuid; o jsonb; begin
  perform private.open(u); select coalesce(jsonb_agg(private.job(j)), '[]') into o from public.ai_generation_jobs j where user_id = u and status in ('queued', 'running');
  delete from public.profiles where id = u; insert into public.audit_log (actor, action, details) values ('worker', 'account_deleted', '{}'); return jsonb_build_object('open', o);
end $$;
create function public.api_audit(p jsonb) returns jsonb language plpgsql set search_path = '' as $$ begin
  insert into public.audit_log (actor, action, target, details) values (left(p->>'actor', 80), left(p->>'action', 60), left(p->>'target', 200), coalesce(p->'details', '{}')); return '{"ok": true}'; end $$;
-- An administrator's correction, always with a reason, never below zero.
create function public.api_credits_adjust(p jsonb) returns jsonb language plpgsql set search_path = '' as $$
declare u uuid := (p->>'user')::uuid; n integer := (p->>'amount')::integer; w public.credit_wallets := private.open(u); begin
  if coalesce(length(p->>'reason'), 0) < 5 or n = 0 or abs(n) > 5000 or w.available + n < 0 or p->>'ref' is null then raise exception 'bad_request'; end if;
  if private.move(u, case when n > 0 then 'grant' else 'refund' end, n, 0, 'admin:' || (p->>'ref')) then insert into public.audit_log (actor, action, target, details) values (p->>'actor', 'credits', u::text, jsonb_build_object('amount', n, 'reason', p->>'reason')); end if;
  return '{"ok": true}';
end $$;
create function public.api_stats(p jsonb) returns jsonb language sql stable set search_path = '' as $$
  select jsonb_build_object('people', (select count(*) from public.profiles), 'premium', (select count(distinct user_id) from public.subscriptions where status in ('active', 'grace') and expires_at > now()),
    'jobs', (select coalesce(jsonb_object_agg(status, n), '{}') from (select status, count(*) n from public.ai_generation_jobs where created_at > now() - interval '30 days' group by 1) s),
    'creditsUsed', (select coalesce(sum(credits), 0) from public.ai_generation_jobs where status in ('succeeded', 'expired') and created_at > now() - interval '30 days'), 'cloudBytes', (select coalesce(sum(bytes), 0) from public.assets)) $$;

do $$ declare f record; begin
  for f in select p.oid::regprocedure n from pg_proc p join pg_namespace s on s.oid = p.pronamespace where (s.nspname = 'public' and p.proname like 'api\_%') or s.nspname = 'private' loop
    execute format('revoke all on function %s from public, anon, authenticated', f.n); execute format('grant execute on function %s to service_role', f.n);
  end loop;
end $$;
commit;
