-- SELECT ONLY. Post-apply read-back of 20261202120000_account_reauthentication.sql
-- (H2, docs/ACCOUNT_DELETION_02D.md section 8). One row per check; no account
-- data is read. The two function calls are read-only answers for a random
-- account (no challenge, no Storage object), so they write nothing.
with
fns as (
  select p.oid, p.proname, p.oid::regprocedure::text sig
    from pg_proc p
   where p.pronamespace = 'public'::regnamespace
     and p.proname in ('account_reauth_challenge_issue', 'account_reauth_challenge_attempt',
                       'account_reauth_challenge_consume', 'account_storage_objects')
),
t as (select to_regclass('public.account_reauth_challenges') oid)
select 'history: rows / 02D rows / latest / 02D name / 02D statements' as check,
       (select count(*) from supabase_migrations.schema_migrations)::text || ' / '
       || (select count(*) from supabase_migrations.schema_migrations where version = '20261202120000')::text || ' / '
       || (select max(version) from supabase_migrations.schema_migrations) || ' / '
       || coalesce((select to_jsonb(m) ->> 'name' from supabase_migrations.schema_migrations m where version = '20261202120000'), '-')
       || ' / ' || coalesce((select jsonb_array_length(to_jsonb(m) -> 'statements')::text
                               from supabase_migrations.schema_migrations m where version = '20261202120000'), '-') as value
union all
select 'table: exists / owner / RLS / force RLS / rows / policies',
       (t.oid is not null)::text || ' / ' || coalesce((select pg_get_userbyid(relowner)::text from pg_class where oid = t.oid), '-')
       || ' / ' || coalesce((select relrowsecurity::text from pg_class where oid = t.oid), '-')
       || ' / ' || coalesce((select relforcerowsecurity::text from pg_class where oid = t.oid), '-')
       || ' / ' || (select count(*) from public.account_reauth_challenges)::text
       || ' / ' || (select count(*) from pg_policies where schemaname = 'public' and tablename = 'account_reauth_challenges')::text
  from t
union all
select 'table ACL', coalesce((select relacl::text from pg_class where oid = t.oid), 'null') from t
union all
select 'table privileges anon / authenticated / service_role (any of select, insert, update, delete, truncate, references, trigger)',
       has_table_privilege('anon', t.oid, 'select,insert,update,delete,truncate,references,trigger')::text || ' / '
       || has_table_privilege('authenticated', t.oid, 'select,insert,update,delete,truncate,references,trigger')::text || ' / '
       || has_table_privilege('service_role', t.oid, 'select,insert,update,delete,truncate,references,trigger')::text
  from t
union all
select 'columns', (select string_agg(column_name || ':' || data_type || ':' || is_nullable || ':' || coalesce(column_default, ''),
                                     ', ' order by ordinal_position)
                     from information_schema.columns where table_schema = 'public' and table_name = 'account_reauth_challenges')
union all
select 'constraints', (select string_agg(conname || ' = ' || pg_get_constraintdef(oid), ' | ' order by conname)
                         from pg_constraint where conrelid = (select oid from t))
union all
select 'indexes', (select string_agg(indexname, ', ' order by indexname) from pg_indexes
                    where schemaname = 'public' and tablename = 'account_reauth_challenges')
union all
select 'function ' || f.proname || ': definer / owner / config / acl / md5(prosrc)',
       p.prosecdef::text || ' / ' || pg_get_userbyid(p.proowner)::text || ' / ' || coalesce(array_to_string(p.proconfig, ','), '-')
       || ' / ' || coalesce(p.proacl::text, 'null') || ' / ' || md5(p.prosrc)
  from fns f join pg_proc p on p.oid = f.oid
union all
select 'function ' || f.proname || ': execute anon / authenticated / service_role',
       has_function_privilege('anon', f.oid, 'execute')::text || ' / '
       || has_function_privilege('authenticated', f.oid, 'execute')::text || ' / '
       || has_function_privilege('service_role', f.oid, 'execute')::text
  from fns f
union all
select 'function count', (select count(*) from fns)::text
union all
select 'answer: attempt for a random account (writes nothing)',
       public.account_reauth_challenge_attempt(gen_random_uuid(), gen_random_uuid(), 'account_deletion', 'google')::text
union all
select 'answer: storage objects of a random account', (select count(*) from public.account_storage_objects(gen_random_uuid()))::text
union all
select 'WhatsApp ledger functions still present',
       (to_regprocedure('public.claim_whatsapp_otp_send(text,text)') is not null
        and to_regprocedure('public.finish_whatsapp_otp_send(text,text)') is not null
        and to_regclass('public.whatsapp_otp_ledger') is not null)::text;
