-- SELECT ONLY. Baseline for H1 (rollback-only validation of
-- 20261202120000_account_reauthentication.sql; docs/ACCOUNT_DELETION_02D.md section 8).
-- Run it, as postgres, right before and right after the validation: H1 must
-- leave EVERY row identical, the migration history included, and the new
-- objects absent. Only the last row (counts) can move with real use of the app
-- between the two runs; no row value other than counts is read.
-- After the apply (H2) its digests include the new objects; compare an apply
-- with account_reauthentication_apply_snapshot.sql instead, which excludes them.
with
fn as (
  select md5(string_agg(p.oid::regprocedure::text || ':' || md5(coalesce(p.prosrc, '')) || ':' || p.prosecdef
                        || ':' || pg_get_userbyid(p.proowner)::text || ':' || coalesce(p.proacl::text, '')
                        || ':' || coalesce(array_to_string(p.proconfig, ','), ''),
                        '|' order by p.oid::regprocedure::text)) d,
         count(*) n
    from pg_proc p
   where p.pronamespace in ('public'::regnamespace, 'auth'::regnamespace, 'storage'::regnamespace)
),
col as (
  select md5(string_agg(table_schema || '.' || table_name || '.' || column_name || ':' || data_type || ':' || is_nullable
                        || ':' || coalesce(column_default, ''), '|' order by table_schema, table_name, ordinal_position)) d
    from information_schema.columns
   where table_schema in ('public', 'auth', 'storage')
),
trg as (
  select md5(string_agg(c.relnamespace::regnamespace::text || '.' || c.relname || ':' || t.tgname || ':' || t.tgfoid::regproc::text
                        || ':' || t.tgenabled::text, '|' order by 1)) d, count(*) n
    from pg_trigger t join pg_class c on c.oid = t.tgrelid
   where not t.tgisinternal
     and c.relnamespace in ('public'::regnamespace, 'auth'::regnamespace, 'storage'::regnamespace)
),
idx as (
  select md5(string_agg(schemaname || '.' || indexname || ':' || indexdef, '|' order by schemaname, indexname)) d
    from pg_indexes
   where schemaname in ('public', 'auth', 'storage')
),
con as (
  select md5(string_agg(conrelid::regclass::text || ':' || conname || ':' || pg_get_constraintdef(oid), '|' order by 1)) d
    from pg_constraint
   where connamespace in ('public'::regnamespace, 'auth'::regnamespace, 'storage'::regnamespace)
),
pol as (
  select md5(string_agg(schemaname || '.' || tablename || ':' || policyname || ':' || cmd || ':' || array_to_string(roles, ',')
                        || ':' || coalesce(qual, '') || ':' || coalesce(with_check, ''), '|' order by schemaname, tablename, policyname)) d,
         count(*) n
    from pg_policies where schemaname in ('public', 'storage')
),
acl as (
  select md5(string_agg(c.relnamespace::regnamespace::text || '.' || c.relname || ':' || coalesce(c.relacl::text, '')
                        || ':' || c.relrowsecurity, '|' order by c.relnamespace::regnamespace::text, c.relname)) d
    from pg_class c
   where c.relnamespace in ('public'::regnamespace, 'auth'::regnamespace, 'storage'::regnamespace)
     and c.relkind in ('r', 'v', 'm', 'S', 'p')
),
dacl as (
  select md5(string_agg(pg_get_userbyid(defaclrole)::text || ':' || defaclobjtype::text || ':' || defaclacl::text, '|' order by 1)) d
    from pg_default_acl
),
hist as (
  select md5(string_agg(version, ',' order by version)) d, count(*) n, max(version) latest
    from supabase_migrations.schema_migrations
),
absent as (
  select (to_regclass('public.account_reauth_challenges') is null
          and to_regprocedure('public.account_reauth_challenge_issue(uuid,uuid,text,text,text)') is null
          and to_regprocedure('public.account_reauth_challenge_attempt(uuid,uuid,text,text)') is null
          and to_regprocedure('public.account_reauth_challenge_consume(uuid,uuid,text,text)') is null
          and to_regprocedure('public.account_storage_objects(uuid)') is null)::text v
)
select 'functions (public, auth, storage)' as item, fn.n::text as n, fn.d as digest from fn
union all select 'columns (public, auth, storage)', null, col.d from col
union all select 'triggers (public, auth, storage)', trg.n::text, trg.d from trg
union all select 'indexes (public, auth, storage)', null, idx.d from idx
union all select 'constraints (public, auth, storage)', null, con.d from con
union all select 'policies (public, storage)', pol.n::text, pol.d from pol
union all select 'relation ACLs and RLS (public, auth, storage)', null, acl.d from acl
union all select 'default privileges', null, dacl.d from dacl
union all select 'migration history (all rows)', hist.n::text || ' latest ' || hist.latest, hist.d from hist
union all select '02D objects absent', absent.v, null from absent
union all select 'counts: users / identities / profiles / storage objects (may change with real use)',
  (select count(*) from auth.users)::text || ' / ' || (select count(*) from auth.identities)::text || ' / '
  || (select count(*) from public.profiles)::text || ' / ' || (select count(*) from storage.objects)::text, null;
