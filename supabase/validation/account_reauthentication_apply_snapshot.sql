-- SELECT ONLY. "Everything else unchanged" baseline for H2 (applying
-- 20261202120000_account_reauthentication.sql; docs/ACCOUNT_DELETION_02D.md section 8).
-- Digests of the public, auth and storage schemas EXCLUDING this migration's own
-- objects and history row, so a correct apply leaves every structure row
-- identical. Data rows digest only ids and creation times of existing accounts
-- (no email, phone, token or other value is read); counts of sessions, Single
-- Active Device rows and the WhatsApp ledger can move with real use.
with
fn as (
  select md5(string_agg(p.oid::regprocedure::text || ':' || md5(coalesce(p.prosrc, '')) || ':' || p.prosecdef
                        || ':' || pg_get_userbyid(p.proowner)::text || ':' || coalesce(p.proacl::text, '')
                        || ':' || coalesce(array_to_string(p.proconfig, ','), ''),
                        '|' order by p.oid::regprocedure::text)) d,
         count(*) n
    from pg_proc p
   where p.pronamespace in ('public'::regnamespace, 'auth'::regnamespace, 'storage'::regnamespace)
     and p.proname not in ('account_reauth_challenge_issue', 'account_reauth_challenge_attempt',
                           'account_reauth_challenge_consume', 'account_storage_objects')
),
col as (
  select md5(string_agg(table_schema || '.' || table_name || '.' || column_name || ':' || data_type || ':' || is_nullable
                        || ':' || coalesce(column_default, ''), '|' order by table_schema, table_name, ordinal_position)) d
    from information_schema.columns
   where table_schema in ('public', 'auth', 'storage')
     and not (table_schema = 'public' and table_name = 'account_reauth_challenges')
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
     and not (schemaname = 'public' and tablename = 'account_reauth_challenges')
),
con as (
  select md5(string_agg(conrelid::regclass::text || ':' || conname || ':' || pg_get_constraintdef(oid), '|' order by 1)) d
    from pg_constraint
   where connamespace in ('public'::regnamespace, 'auth'::regnamespace, 'storage'::regnamespace)
     and conrelid <> coalesce(to_regclass('public.account_reauth_challenges'), 0)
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
     and c.oid <> coalesce(to_regclass('public.account_reauth_challenges'), 0)
     and c.oid not in (select i.indexrelid from pg_index i
                        where i.indrelid = coalesce(to_regclass('public.account_reauth_challenges'), 0))
),
dacl as (
  select md5(string_agg(pg_get_userbyid(defaclrole)::text || ':' || defaclobjtype::text || ':' || defaclacl::text, '|' order by 1)) d
    from pg_default_acl
),
hist as (
  select md5(string_agg(version, ',' order by version)) d, count(*) n, max(version) latest
    from supabase_migrations.schema_migrations where version <> '20261202120000'
),
users_d as (
  select count(*) n, md5(coalesce(string_agg(id::text || ':' || coalesce(created_at::text, ''), ',' order by id), '')) d
    from auth.users
),
ident_d as (
  select count(*) n, md5(coalesce(string_agg(id::text || ':' || user_id::text || ':' || provider, ',' order by id), '')) d
    from auth.identities
),
prof_d as (
  select count(*) n, md5(coalesce(string_agg(id::text || ':' || coalesce(created_at::text, ''), ',' order by id), '')) d
    from public.profiles
)
select 'functions (public, auth, storage) without 02D' as item, fn.n::text as n, fn.d as digest from fn
union all select 'columns without 02D', null, col.d from col
union all select 'triggers (public, auth, storage)', trg.n::text, trg.d from trg
union all select 'indexes without 02D', null, idx.d from idx
union all select 'constraints without 02D', null, con.d from con
union all select 'policies (public, storage)', pol.n::text, pol.d from pol
union all select 'relation ACLs and RLS without 02D', null, acl.d from acl
union all select 'default privileges', null, dacl.d from dacl
union all select 'migration history without 20261202120000', hist.n::text || ' latest ' || hist.latest, hist.d from hist
union all select 'auth.users ids and creation times', users_d.n::text, users_d.d from users_d
union all select 'auth.identities ids, owners, providers', ident_d.n::text, ident_d.d from ident_d
union all select 'public.profiles ids and creation times', prof_d.n::text, prof_d.d from prof_d
union all select 'moving counts: sessions / refresh tokens / active sessions / session claims / ledger / deletion jobs / storage objects',
  (select count(*) from auth.sessions)::text || ' / ' || (select count(*) from auth.refresh_tokens)::text || ' / '
  || (select count(*) from public.user_active_sessions)::text || ' / ' || (select count(*) from public.app_session_claims)::text
  || ' / ' || (select count(*) from public.whatsapp_otp_ledger)::text || ' / '
  || (select count(*) from public.account_deletion_jobs)::text || ' / ' || (select count(*) from storage.objects)::text, null;
