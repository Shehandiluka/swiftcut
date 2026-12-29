-- Undoes 20261229000200_functions.sql. No data is lost.
begin;
do $$ declare f record; begin for f in select p.oid::regprocedure n from pg_proc p join pg_namespace s on s.oid = p.pronamespace where s.nspname = 'public' and p.proname like 'api\_%' loop execute format('drop function %s', f.n); end loop; end $$;
drop schema if exists private cascade;
commit;
