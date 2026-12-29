-- SwiftCut: people, purchases, credits, AI jobs and cloud projects.
-- For a Supabase project of SwiftCut's own. Never apply this to another product's database.
--
-- Who may do what:
--   anon, authenticated  may read their own rows (row level security) and write nothing.
--   service_role         is used only by the Cloudflare Worker. It calls the api_* functions in the next migration; they hold every rule about money.
begin;

create table public.products (
  id text primary key,
  kind text not null check (kind in ('subscription', 'credits')),
  credits integer not null check (credits >= 0),       -- given once for each paid period, or for each purchase
  active boolean not null default true
);
insert into public.products (id, kind, credits) values
  ('com.swiftlabslk.swiftcut.premium.monthly', 'subscription', 100),
  ('com.swiftlabslk.swiftcut.premium.yearly', 'subscription', 1200),
  ('com.swiftlabslk.swiftcut.credits.100', 'credits', 100),
  ('com.swiftlabslk.swiftcut.credits.500', 'credits', 500);

create table public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  daily_limit integer not null default 100 check (daily_limit between 0 and 5000),
  created_at timestamptz not null default now()
);

create table public.subscriptions (
  original_id text primary key,                         -- Apple's originalTransactionId
  user_id uuid references public.profiles (id) on delete set null,
  product text not null references public.products (id),
  status text not null check (status in ('active', 'grace', 'expired', 'revoked')),
  expires_at timestamptz not null,
  renews boolean,
  environment text not null check (environment in ('Production', 'Sandbox', 'Xcode')),
  signed_at timestamptz not null,                       -- when Apple signed what we last believed; older news is ignored
  updated_at timestamptz not null default now()
);
create index subscriptions_user on public.subscriptions (user_id);

-- One row for each Apple transaction ever counted. It stays, without a name, after an account is deleted, so that a purchase can't be claimed twice.
create table public.store_transactions (
  id text primary key,
  original_id text not null,
  user_id uuid references public.profiles (id) on delete set null,
  product text not null references public.products (id),
  credits integer not null default 0,
  environment text not null,
  purchased_at timestamptz not null,
  revoked_at timestamptz,
  created_at timestamptz not null default now()
);
create index store_transactions_user on public.store_transactions (user_id);

create table public.credit_wallets (
  user_id uuid primary key references public.profiles (id) on delete cascade,
  available integer not null default 0 check (available >= 0),
  reserved integer not null default 0 check (reserved >= 0),
  updated_at timestamptz not null default now()
);

create table public.ai_generation_jobs (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id) on delete cascade,
  idempotency_key text not null check (length(idempotency_key) between 8 and 80),
  kind text not null check (kind in ('image_to_video', 'text_to_video')),
  model text not null,
  provider text not null,
  provider_ref text,
  status text not null default 'queued' check (status in ('queued', 'running', 'succeeded', 'failed', 'cancelled', 'expired')),
  progress real check (progress between 0 and 1),
  credits integer not null check (credits > 0),
  seconds integer not null check (seconds between 1 and 60),
  aspect text not null,
  prompt text not null default '' check (length(prompt) <= 1000),
  error text,
  result_key text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  finished_at timestamptz,
  expires_at timestamptz,
  unique (user_id, idempotency_key)
);
create index ai_jobs_user on public.ai_generation_jobs (user_id, created_at desc);
create index ai_jobs_open on public.ai_generation_jobs (updated_at) where status in ('queued', 'running');
create index ai_jobs_expiry on public.ai_generation_jobs (expires_at) where result_key is not null;

-- Every change to a wallet, once. `ref` makes a repeated request harmless.
create table public.credit_transactions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id) on delete cascade,
  kind text not null check (kind in ('grant', 'purchase', 'reserve', 'settle', 'release', 'refund')),
  amount integer not null,                              -- change of what can be spent; 0 when held credits are finally used
  job_id uuid references public.ai_generation_jobs (id) on delete set null,
  ref text not null unique,
  created_at timestamptz not null default now()
);
create index credit_transactions_user on public.credit_transactions (user_id, created_at desc);

create table public.assets (
  user_id uuid not null references public.profiles (id) on delete cascade,
  sha256 text not null check (sha256 ~ '^[0-9a-f]{64}$'),
  bytes bigint not null check (bytes between 0 and 5368709120),
  ready boolean not null default false,
  created_at timestamptz not null default now(),
  primary key (user_id, sha256)
);

create table public.user_projects (
  user_id uuid not null references public.profiles (id) on delete cascade,
  id uuid not null,                                     -- made on the phone, so it is only unique together with the person
  name text not null check (length(name) <= 200),
  revision integer not null check (revision > 0),
  bytes bigint not null,
  updated_at timestamptz not null default now(),
  primary key (user_id, id)
);
create table public.user_project_versions (
  user_id uuid not null,
  project_id uuid not null,
  revision integer not null,
  name text not null,
  manifest jsonb not null,
  bytes bigint not null,
  created_at timestamptz not null default now(),
  primary key (user_id, project_id, revision),
  foreign key (user_id, project_id) references public.user_projects (user_id, id) on delete cascade
);

create table public.audit_log (
  id bigint generated always as identity primary key,
  at timestamptz not null default now(),
  actor text not null,                                  -- 'worker', 'apple', or an administrator's id
  action text not null,
  target text,
  details jsonb not null default '{}'
);
create index audit_log_at on public.audit_log (at);

-- Row level security on every table. A table without a policy below can't be read by anyone but the Worker.
do $$ declare t text; begin
  foreach t in array array['products','profiles','subscriptions','store_transactions','credit_wallets','ai_generation_jobs','credit_transactions','assets','user_projects','user_project_versions','audit_log'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('alter table public.%I force row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('grant select, insert, update, delete on public.%I to service_role', t);
  end loop;
end $$;
revoke delete, update on public.audit_log, public.credit_transactions from service_role;

grant select on public.products to anon, authenticated;
create policy products_read on public.products for select to anon, authenticated using (active);
grant select on public.profiles, public.subscriptions, public.credit_wallets, public.credit_transactions, public.assets, public.user_projects, public.user_project_versions to authenticated;
grant select (id, user_id, kind, model, provider, status, progress, credits, seconds, aspect, prompt, error, created_at, finished_at, expires_at) on public.ai_generation_jobs to authenticated;
create policy own_profile on public.profiles for select to authenticated using (id = (select auth.uid()));
create policy own_subscriptions on public.subscriptions for select to authenticated using (user_id = (select auth.uid()));
create policy own_wallet on public.credit_wallets for select to authenticated using (user_id = (select auth.uid()));
create policy own_credits on public.credit_transactions for select to authenticated using (user_id = (select auth.uid()));
create policy own_jobs on public.ai_generation_jobs for select to authenticated using (user_id = (select auth.uid()));
create policy own_assets on public.assets for select to authenticated using (user_id = (select auth.uid()));
create policy own_projects on public.user_projects for select to authenticated using (user_id = (select auth.uid()));
create policy own_versions on public.user_project_versions for select to authenticated using (user_id = (select auth.uid()));
commit;
