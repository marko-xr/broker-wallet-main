-- SELECT ONLY. "Everything else unchanged" snapshot for S1 (ledger migration
-- 20261201120000). Digests of the schema EXCLUDING the ledger's own objects and
-- history row, so the values before and after a correct apply are identical.
-- No row values are read except counts. Run it (as postgres, read-only) right before
-- and right after the apply: every digest and count except the last row must be equal.
-- S0 baseline (2026-12-01): docs/PHONE_AUTH_WHATSAPP.md section 6.
with
fn as (
  select md5(string_agg(p.oid::regprocedure::text || ':' || md5(coalesce(p.prosrc, '')) || ':' || p.prosecdef
                        || ':' || coalesce(p.proacl::text, '') || ':' || coalesce(array_to_string(p.proconfig, ','), ''),
                        '|' order by p.oid::regprocedure::text)) d,
         count(*) n
    from pg_proc p
   where p.pronamespace in ('public'::regnamespace, 'auth'::regnamespace)
     and p.proname not in ('claim_whatsapp_otp_send', 'finish_whatsapp_otp_send')
),
col as (
  select md5(string_agg(table_schema || '.' || table_name || '.' || column_name || ':' || data_type || ':' || is_nullable
                        || ':' || coalesce(column_default, ''), '|' order by table_schema, table_name, ordinal_position)) d
    from information_schema.columns
   where table_schema = 'public' and table_name <> 'whatsapp_otp_ledger'
),
trg as (
  select md5(string_agg(c.relnamespace::regnamespace::text || '.' || c.relname || ':' || t.tgname || ':' || t.tgfoid::regproc::text
                        || ':' || t.tgenabled::text, '|' order by 1)) d, count(*) n
    from pg_trigger t join pg_class c on c.oid = t.tgrelid
   where not t.tgisinternal and c.relnamespace in ('public'::regnamespace, 'auth'::regnamespace)
),
idx as (
  select md5(string_agg(schemaname || '.' || indexname || ':' || indexdef, '|' order by schemaname, indexname)) d
    from pg_indexes
   where schemaname = 'public' and tablename <> 'whatsapp_otp_ledger'
),
con as (
  select md5(string_agg(conrelid::regclass::text || ':' || conname || ':' || pg_get_constraintdef(oid), '|' order by 1)) d
    from pg_constraint
   where connamespace = 'public'::regnamespace and conrelid <> coalesce(to_regclass('public.whatsapp_otp_ledger'), 0)
),
pol as (
  select md5(string_agg(tablename || ':' || policyname || ':' || cmd || ':' || array_to_string(roles, ',') || ':'
                        || coalesce(qual, '') || ':' || coalesce(with_check, ''), '|' order by tablename, policyname)) d,
         count(*) n
    from pg_policies where schemaname = 'public'
),
acl as (
  select md5(string_agg(c.relname || ':' || coalesce(c.relacl::text, '') || ':' || c.relrowsecurity, '|' order by c.relname)) d
    from pg_class c
   where c.relnamespace = 'public'::regnamespace and c.relkind in ('r', 'v', 'm', 'S')
     and c.relname <> 'whatsapp_otp_ledger'
),
dacl as (
  select md5(string_agg(pg_get_userbyid(defaclrole)::text || ':' || defaclobjtype::text || ':' || defaclacl::text, '|' order by 1)) d
    from pg_default_acl
),
hist as (
  select md5(string_agg(version, ',' order by version)) d, count(*) n
    from supabase_migrations.schema_migrations where version <> '20261201120000'
)
select 'functions (public, auth)' as item, fn.n::text as n, fn.d as digest from fn
union all select 'public columns', null, col.d from col
union all select 'triggers (public, auth)', trg.n::text, trg.d from trg
union all select 'public indexes', null, idx.d from idx
union all select 'public constraints', null, con.d from con
union all select 'public policies', pol.n::text, pol.d from pol
union all select 'public relation ACLs and RLS', null, acl.d from acl
union all select 'default privileges', null, dacl.d from dacl
union all select 'migration history (without the ledger row)', hist.n::text, hist.d from hist
union all select 'counts: users / identities / profiles (may change with real use)',
  (select count(*) from auth.users)::text || ' / ' || (select count(*) from auth.identities)::text || ' / '
  || (select count(*) from public.profiles)::text, null;
