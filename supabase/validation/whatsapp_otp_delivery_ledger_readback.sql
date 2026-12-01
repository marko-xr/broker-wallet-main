-- SELECT ONLY. Read-back of 20261201120000_whatsapp_otp_delivery_ledger after
-- it was applied (activation step S1 in docs/PHONE_AUTH_WHATSAPP.md). Writes
-- nothing, calls neither function, reads no ledger row.
-- Run only with the owner's approval, as postgres:
--   psql -X -f supabase/validation/whatsapp_otp_delivery_ledger_readback.sql
-- Every row must say ok = true (a missing object reads as false); the last row
-- sums them up. The two ACL rows
-- print the raw ACL for the record.
with
tbl as (
  select c.oid, c.relrowsecurity, c.relforcerowsecurity, pg_get_userbyid(c.relowner) as owner, c.relacl
    from pg_class c
   where c.oid = to_regclass('public.whatsapp_otp_ledger')
),
fns as (
  select p.oid, p.proname, p.prosecdef, p.proconfig, p.provolatile, pg_get_userbyid(p.proowner) as owner, p.proacl
    from pg_proc p
   where p.oid in (to_regprocedure('public.claim_whatsapp_otp_send(text,text)'),
                   to_regprocedure('public.finish_whatsapp_otp_send(text,text)'))
),
fn_grantees as (
  select f.proname, coalesce(r.rolname, 'PUBLIC') as grantee
    from fns f
    cross join lateral aclexplode(f.proacl) a
    left join pg_roles r on r.oid = a.grantee
),
tbl_grantees as (
  select coalesce(r.rolname, 'PUBLIC') as grantee
    from tbl t
    cross join lateral aclexplode(t.relacl) a
    left join pg_roles r on r.oid = a.grantee
),
checks(check_name, ok) as (
  values
  ('table exists', (select count(*) = 1 from tbl)),
  ('table owned by postgres', (select owner = 'postgres' from tbl)),
  ('row level security on', (select relrowsecurity from tbl)),
  ('no policy on the table',
     not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'whatsapp_otp_ledger')),
  ('only keys, kinds, states and times stored',
     (select array_agg(column_name::text order by column_name::text)
        from information_schema.columns
       where table_schema = 'public' and table_name = 'whatsapp_otp_ledger')
     = array['created_at', 'expires_at', 'kind', 'ledger_key', 'state', 'updated_at']),
  ('table ACL holds only the owner',
     not exists (select 1 from tbl_grantees where grantee <> 'postgres')),
  ('anon, authenticated, service_role cannot touch the table',
     not has_table_privilege('anon', to_regclass('public.whatsapp_otp_ledger'), 'select,insert,update,delete,truncate,references,trigger')
     and not has_table_privilege('authenticated', to_regclass('public.whatsapp_otp_ledger'), 'select,insert,update,delete,truncate,references,trigger')
     and not has_table_privilege('service_role', to_regclass('public.whatsapp_otp_ledger'), 'select,insert,update,delete,truncate,references,trigger')),
  ('both functions exist', (select count(*) = 2 from fns)),
  ('functions owned by postgres, SECURITY DEFINER, volatile',
     (select bool_and(owner = 'postgres' and prosecdef and provolatile = 'v') from fns)),
  ('functions pin search_path and lock_timeout',
     (select bool_and(proconfig @> array['search_path=""', 'lock_timeout=1s']) from fns)),
  ('function ACLs: only postgres and service_role',
     not exists (select 1 from fn_grantees where grantee not in ('postgres', 'service_role'))
     and (select count(*) = 2 from fn_grantees where grantee = 'service_role')),
  ('PUBLIC, anon and authenticated cannot execute',
     not exists (select 1 from fn_grantees where grantee in ('PUBLIC', 'anon', 'authenticated'))
     and not has_function_privilege('anon', to_regprocedure('public.claim_whatsapp_otp_send(text,text)'), 'execute')
     and not has_function_privilege('authenticated', to_regprocedure('public.claim_whatsapp_otp_send(text,text)'), 'execute')
     and not has_function_privilege('anon', to_regprocedure('public.finish_whatsapp_otp_send(text,text)'), 'execute')
     and not has_function_privilege('authenticated', to_regprocedure('public.finish_whatsapp_otp_send(text,text)'), 'execute')),
  ('service_role can execute both',
     has_function_privilege('service_role', to_regprocedure('public.claim_whatsapp_otp_send(text,text)'), 'execute')
     and has_function_privilege('service_role', to_regprocedure('public.finish_whatsapp_otp_send(text,text)'), 'execute')),
  ('no trigger on the table',
     not exists (select 1 from pg_trigger where tgrelid = to_regclass('public.whatsapp_otp_ledger') and not tgisinternal)),
  ('no foreign key to or from the table',
     not exists (select 1 from pg_constraint
                  where contype = 'f'
                    and (conrelid = to_regclass('public.whatsapp_otp_ledger')
                         or confrelid = to_regclass('public.whatsapp_otp_ledger')))),
  ('migration recorded',
     to_regclass('supabase_migrations.schema_migrations') is not null
     and (select count(*) = 1 from supabase_migrations.schema_migrations where version = '20261201120000'))
)
select check_name, coalesce(ok, false) as ok, null::text as detail from checks
union all
select 'raw table ACL (for the record)', null, (select relacl::text from tbl)
union all
select 'raw function ACLs (for the record)', null,
       (select string_agg(proname || ' ' || proacl::text, '; ' order by proname) from fns)
union all
select 'ALL CHECKS', (select bool_and(coalesce(ok, false)) from checks), null;
