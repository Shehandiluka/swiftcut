-- Undoes 20261229000100_core.sql. THIS DELETES EVERY PURCHASE, CREDIT, JOB AND CLOUD PROJECT. Take a backup first; see docs/deployment/rollback.md.
begin;
drop table if exists public.audit_log, public.user_project_versions, public.user_projects, public.assets, public.credit_transactions, public.ai_generation_jobs, public.credit_wallets, public.store_transactions, public.subscriptions, public.profiles, public.products cascade;
commit;
