-- SOURCE ONLY. Rollback-only validation of 20261211120000_refuse_recovery_app_session.sql.
-- Run only with the owner's approval, as postgres, from an LF copy:
--   psql -X -v ON_ERROR_STOP=1 -f supabase/validation/refuse_recovery_app_session_validation.sql
-- ONE transaction that always ends in ROLLBACK. The synthetic accounts use
-- example.invalid addresses and a fictional number (971500000098) and exist
-- only inside this transaction. Nothing is called over the network.
-- Locks: CREATE OR REPLACE takes an exclusive lock on the two functions' rows
-- in pg_proc until the ROLLBACK, and every claim takes a row lock on its
-- synthetic auth.users row only. lock_timeout stops the script from queueing
-- behind other work; statement_timeout and idle_in_transaction_session_timeout
-- end it, and its locks, if it stalls.
-- Prints one PASS line, or stops at the first failure.
\set ON_ERROR_STOP on
begin;
set local lock_timeout = '3s';
set local statement_timeout = '15s';
set local idle_in_transaction_session_timeout = '15s';

-- Target: the Broker Wallet project after 02D (latest applied migration
-- 20261202120000) with Single Active Device and nothing of this migration yet.
do $preflight$
begin
  if current_user <> 'postgres'
     or current_database() <> 'postgres'
     or to_regclass('supabase_migrations.schema_migrations') is null
     or (select max(m.version) from supabase_migrations.schema_migrations m) is distinct from '20261202120000'
     or to_regclass('public.user_active_sessions') is null
     or to_regclass('public.app_session_claims') is null
     or to_regprocedure('public.claim_current_app_session()') is null
     or to_regprocedure('public.is_current_app_session()') is null
     or position('recovery' in pg_get_functiondef('public.claim_current_app_session()'::regprocedure)) <> 0
     or position('recovery' in pg_get_functiondef('public.is_current_app_session()'::regprocedure)) <> 0 then
    raise exception 'refuse recovery app session validation preflight failed';
  end if;
  -- Remembered to prove the replacement kept identity, attributes and grants.
  perform set_config('bw_v.fn_before', (
    select string_agg(p.oid::text || '|' || p.prosecdef::text || '|' || p.provolatile::text || '|'
                      || coalesce(array_to_string(p.proconfig, ','), '') || '|'
                      || pg_get_userbyid(p.proowner) || '|' || coalesce(p.proacl::text, ''),
                      ';' order by p.oid)
      from pg_proc p
     where p.oid in ('public.claim_current_app_session()'::regprocedure,
                     'public.is_current_app_session()'::regprocedure)), true);
  perform set_config('bw_v.history',
    (select count(*)::text || ':' || md5(string_agg(m.version, ',' order by m.version))
       from supabase_migrations.schema_migrations m), true);
end;
$preflight$;

\ir ../migrations/20261211120000_refuse_recovery_app_session.sql

do $catalog$
begin
  if (select string_agg(p.oid::text || '|' || p.prosecdef::text || '|' || p.provolatile::text || '|'
                        || coalesce(array_to_string(p.proconfig, ','), '') || '|'
                        || pg_get_userbyid(p.proowner) || '|' || coalesce(p.proacl::text, ''),
                        ';' order by p.oid)
        from pg_proc p
       where p.oid in ('public.claim_current_app_session()'::regprocedure,
                       'public.is_current_app_session()'::regprocedure))
     is distinct from current_setting('bw_v.fn_before') then
    raise exception 'catalog: function identity, attributes or grants changed';
  end if;
  if position('recovery_session' in pg_get_functiondef('public.claim_current_app_session()'::regprocedure)) = 0
     or position('recovery' in pg_get_functiondef('public.is_current_app_session()'::regprocedure)) = 0 then
    raise exception 'catalog: the recovery refusal is missing';
  end if;
end;
$catalog$;

-- Synthetic accounts and sessions, written as postgres (standing in for Supabase Auth).
do $accounts$
declare
  v_email constant uuid := gen_random_uuid();
  v_phone constant uuid := gen_random_uuid();
begin
  insert into auth.users (id, email, raw_user_meta_data, created_at, updated_at)
  values (v_email, 'r1-validation@example.invalid', '{}'::jsonb, now(), now());
  insert into auth.users (id, phone, phone_confirmed_at, raw_user_meta_data, created_at, updated_at)
  values (v_phone, '971500000098', now(), '{}'::jsonb, now(), now());
  perform set_config('bw_v.email', v_email::text, true),
          set_config('bw_v.phone', v_phone::text, true),
          set_config('bw_v.s_pw', gen_random_uuid()::text, true),
          set_config('bw_v.s_rec', gen_random_uuid()::text, true),
          set_config('bw_v.s_pw2', gen_random_uuid()::text, true),
          set_config('bw_v.s_otp', gen_random_uuid()::text, true);
  insert into auth.sessions (id, user_id, created_at, updated_at)
  values (current_setting('bw_v.s_pw')::uuid, v_email, now(), now()),
         (current_setting('bw_v.s_rec')::uuid, v_email, now(), now()),
         (current_setting('bw_v.s_pw2')::uuid, v_email, now(), now()),
         (current_setting('bw_v.s_otp')::uuid, v_phone, now(), now());
end;
$accounts$;

-- Behaviour, as PostgREST calls it for each token.
set local role authenticated;
select set_config('request.jwt.claim.sub', current_setting('bw_v.email'), true);
select set_config('request.jwt.claims', jsonb_build_object(
  'sub', current_setting('bw_v.email'), 'role', 'authenticated', 'session_id', current_setting('bw_v.s_pw'),
  'amr', jsonb_build_array(jsonb_build_object('method', 'password', 'timestamp', 1765400000)))::text, true);
-- Claim and check are separate statements: the STABLE check uses the snapshot
-- of the statement that calls it, so in one expression it cannot see the claim.
do $password$
begin
  if not public.claim_current_app_session() then
    raise exception 'behaviour: a password session could not claim';
  end if;
  if not public.is_current_app_session() then
    raise exception 'behaviour: a claimed password session is not current';
  end if;
end;
$password$;

select set_config('request.jwt.claims', jsonb_build_object(
  'sub', current_setting('bw_v.email'), 'role', 'authenticated', 'session_id', current_setting('bw_v.s_rec'),
  'amr', jsonb_build_array(jsonb_build_object('method', 'recovery', 'timestamp', 1765400100)))::text, true);
do $recovery$
begin
  begin
    perform public.claim_current_app_session();
    raise exception 'behaviour: a recovery session claimed';
  exception when insufficient_privilege then
    if sqlerrm <> 'recovery_session' then raise; end if;
  end;
  if public.is_current_app_session() or (select count(*) from public.profiles) <> 0 then
    raise exception 'behaviour: a recovery session reached account data';
  end if;
end;
$recovery$;

-- The same session after a refresh: same session id, newer timestamp.
select set_config('request.jwt.claims', jsonb_build_object(
  'sub', current_setting('bw_v.email'), 'role', 'authenticated', 'session_id', current_setting('bw_v.s_rec'),
  'amr', jsonb_build_array(jsonb_build_object('method', 'recovery', 'timestamp', 1765403700)))::text, true);
do $refreshed$
begin
  begin
    perform public.claim_current_app_session();
    raise exception 'behaviour: a refreshed recovery session claimed';
  exception when insufficient_privilege then
    if sqlerrm <> 'recovery_session' then raise; end if;
  end;
  if public.is_current_app_session() then
    raise exception 'behaviour: a refreshed recovery session is current';
  end if;
end;
$refreshed$;

select set_config('request.jwt.claims', jsonb_build_object(
  'sub', current_setting('bw_v.email'), 'role', 'authenticated', 'session_id', current_setting('bw_v.s_pw'),
  'amr', jsonb_build_array(jsonb_build_object('method', 'password', 'timestamp', 1765400000)))::text, true);
do $still_active$
begin
  if not public.is_current_app_session() then
    raise exception 'behaviour: a refused recovery claim displaced the active device';
  end if;
end;
$still_active$;

select set_config('request.jwt.claims', jsonb_build_object(
  'sub', current_setting('bw_v.email'), 'role', 'authenticated', 'session_id', current_setting('bw_v.s_pw2'),
  'amr', jsonb_build_array(jsonb_build_object('method', 'password', 'timestamp', 1765400200)))::text, true);
do $takeover$
begin
  if not public.claim_current_app_session() then
    raise exception 'behaviour: a second password device could not claim';
  end if;
  if not public.is_current_app_session() then
    raise exception 'behaviour: a second password device did not take over';
  end if;
end;
$takeover$;

select set_config('request.jwt.claims', jsonb_build_object(
  'sub', current_setting('bw_v.email'), 'role', 'authenticated', 'session_id', current_setting('bw_v.s_pw'),
  'amr', jsonb_build_array(jsonb_build_object('method', 'password', 'timestamp', 1765400000)))::text, true);
do $displaced$
begin
  if public.is_current_app_session() then
    raise exception 'behaviour: the displaced device is still current';
  end if;
  begin
    perform public.claim_current_app_session();
    raise exception 'behaviour: the displaced device reclaimed';
  exception when insufficient_privilege then
    if sqlerrm <> 'session_superseded' then raise; end if;
  end;
end;
$displaced$;

select set_config('request.jwt.claim.sub', current_setting('bw_v.phone'), true);
select set_config('request.jwt.claims', jsonb_build_object(
  'sub', current_setting('bw_v.phone'), 'role', 'authenticated', 'session_id', current_setting('bw_v.s_otp'),
  'amr', jsonb_build_array(jsonb_build_object('method', 'otp', 'timestamp', 1765400500)))::text, true);
do $phone$
begin
  -- A phone sign-in code session claims as before. A recovery CODE carries the
  -- same `otp` label, which is why R1 does not cover that path.
  if not public.claim_current_app_session() then
    raise exception 'behaviour: a phone code session could not claim';
  end if;
  if not public.is_current_app_session() then
    raise exception 'behaviour: a claimed phone code session is not current';
  end if;
end;
$phone$;
reset role;

do $state$
begin
  if exists (select 1 from public.app_session_claims where session_id = current_setting('bw_v.s_rec')::uuid)
     or (select active_session_id from public.user_active_sessions
          where user_id = current_setting('bw_v.email')::uuid) <> current_setting('bw_v.s_pw2')::uuid then
    raise exception 'state: a recovery claim was recorded or the wrong device owns the account';
  end if;
end;
$state$;

do $history$
begin
  if (select count(*)::text || ':' || md5(string_agg(m.version, ',' order by m.version))
        from supabase_migrations.schema_migrations m) is distinct from current_setting('bw_v.history') then
    raise exception 'migration history changed inside the validation';
  end if;
end;
$history$;

select 'refuse_recovery_app_session_validation: PASS' as result;
rollback;
