-- SOURCE ONLY. Rollback-only validation of 20261202120000_account_reauthentication.sql.
-- Run only with the owner's approval, as postgres, from an LF copy:
--   psql -X -v ON_ERROR_STOP=1 -f supabase/validation/account_reauthentication_validation.sql
-- ONE transaction that always ends in ROLLBACK. The synthetic accounts use
-- example.invalid addresses, a fictional number (971500000096) and fixed test
-- provider subjects, and exist only inside this transaction. Nothing is called
-- over the network and no Storage object is written: the Storage inventory is
-- only called for an account that has none, which proves it runs with the
-- hosted Storage schema and the definer's privileges.
-- Hosted transport: the single-request form built by
-- build_account_reauthentication_hosted_validation.mjs (no psql needed); run
-- account_reauthentication_snapshot.sql right before and right after it.
-- Locks: the new table's foreign key takes a SHARE ROW EXCLUSIVE lock on
-- auth.users until the ROLLBACK, so Supabase Auth's own writes (sign-ins,
-- sign-ups) wait for the few seconds the request runs. lock_timeout stops the
-- script from queueing behind them; statement_timeout and
-- idle_in_transaction_session_timeout end it, and with it the lock, if it
-- stalls. Writes: synthetic rows in auth.users (its one INSERT trigger adds a
-- profile row), auth.identities and the new table, all inside the transaction;
-- no trigger or function involved makes a network call.
-- Prints one PASS line, or stops at the first failure.
\set ON_ERROR_STOP on
begin;
set local lock_timeout = '3s';
set local statement_timeout = '15s';
set local idle_in_transaction_session_timeout = '15s';

-- Target: the Broker Wallet project in its post-02C state (latest applied
-- migration 20261201120000, the WhatsApp ledger present) and nothing of this
-- migration yet. Any other database stops here, before anything is written.
do $preflight$
begin
  if current_user <> 'postgres'
     or current_database() <> 'postgres'
     or to_regclass('supabase_migrations.schema_migrations') is null
     or (select max(m.version) from supabase_migrations.schema_migrations m) is distinct from '20261201120000'
     or to_regclass('public.whatsapp_otp_ledger') is null
     or to_regclass('public.account_deletion_jobs') is null
     or to_regclass('public.account_reauth_challenges') is not null
     or to_regprocedure('public.account_reauth_challenge_issue(uuid,uuid,text,text,text)') is not null
     or to_regprocedure('public.account_storage_objects(uuid)') is not null
     or to_regclass('auth.identities') is null
     or not pg_has_role('postgres', 'service_role', 'member') then
    raise exception 'account reauthentication validation preflight failed';
  end if;
  -- Remembered to prove at the end that this transaction never touched the history.
  perform set_config('bw_v.history',
    (select count(*)::text || ':' || md5(string_agg(m.version, ',' order by m.version))
       from supabase_migrations.schema_migrations m), true);
end;
$preflight$;

\ir ../migrations/20261202120000_account_reauthentication.sql

do $catalog$
declare
  v_role text;
  v_fn text;
begin
  foreach v_fn in array array[
    'public.account_reauth_challenge_issue(uuid,uuid,text,text,text)',
    'public.account_reauth_challenge_attempt(uuid,uuid,text,text)',
    'public.account_reauth_challenge_consume(uuid,uuid,text,text)',
    'public.account_storage_objects(uuid)'] loop
    if has_function_privilege('anon', v_fn, 'execute')
       or has_function_privilege('authenticated', v_fn, 'execute')
       or not has_function_privilege('service_role', v_fn, 'execute') then
      raise exception 'execute grants on % are not service_role only', v_fn;
    end if;
  end loop;
  foreach v_role in array array['anon', 'authenticated', 'service_role'] loop
    if has_table_privilege(v_role, 'public.account_reauth_challenges', 'select,insert,update,delete,truncate') then
      raise exception '% can reach reauthentication challenges directly', v_role;
    end if;
  end loop;
  if not (select relrowsecurity from pg_class where oid = 'public.account_reauth_challenges'::regclass) then
    raise exception 'RLS is off on account_reauth_challenges';
  end if;
end;
$catalog$;

-- Synthetic accounts, written as postgres (standing in for Supabase Auth).
do $accounts$
declare
  v_email constant uuid := gen_random_uuid();
  v_phone constant uuid := gen_random_uuid();
  v_apple constant uuid := gen_random_uuid();
begin
  insert into auth.users (id, email, raw_user_meta_data, created_at, updated_at)
  values (v_email, 'reauth-x@example.invalid', '{}'::jsonb, now(), now()),
         (v_apple, 'reauth-apple-x@example.invalid', '{}'::jsonb, now(), now());
  insert into auth.users (id, phone, phone_confirmed_at, raw_user_meta_data, created_at, updated_at)
  values (v_phone, '971500000096', now(), '{}'::jsonb, now(), now());
  insert into auth.identities (provider_id, user_id, identity_data, provider, created_at, updated_at)
  values ('bw-02d-validation-apple-sub', v_apple, '{"sub":"bw-02d-validation-apple-sub"}'::jsonb, 'apple', now(), now());
  perform set_config('bw_v.email', v_email::text, true),
          set_config('bw_v.phone', v_phone::text, true),
          set_config('bw_v.apple', v_apple::text, true);
end;
$accounts$;

-- Behaviour, as the Worker calls it.
set local role service_role;
do $behaviour$
declare
  v_email constant uuid := current_setting('bw_v.email')::uuid;
  v_phone constant uuid := current_setting('bw_v.phone')::uuid;
  v_apple constant uuid := current_setting('bw_v.apple')::uuid;
  v_s1 constant uuid := gen_random_uuid();
  v_s2 constant uuid := gen_random_uuid();
  v_hash constant text := repeat('c3', 32);
  v_attempt jsonb;
  v_count integer;
begin
  begin
    perform public.account_reauth_challenge_issue(v_email, v_s1, 'account_deletion', 'phone', null);
    raise exception 'behaviour: an email account got a phone challenge';
  exception when raise_exception then
    if sqlerrm <> 'not_available_for_account' then raise; end if;
  end;
  begin
    perform public.account_reauth_challenge_issue(v_email, v_s1, 'account_deletion', 'google', null);
    raise exception 'behaviour: an account without Google got a Google challenge';
  exception when raise_exception then
    if sqlerrm <> 'not_available_for_account' then raise; end if;
  end;

  if public.account_reauth_challenge_issue(v_phone, v_s1, 'account_deletion', 'phone', null) <> 'issued' then
    raise exception 'behaviour: no phone challenge issued';
  end if;
  if public.account_reauth_challenge_attempt(v_phone, v_s2, 'account_deletion', 'phone') ->> 'outcome'
     <> 'challenge_required' then
    raise exception 'behaviour: another session used the phone challenge';
  end if;
  if public.account_reauth_challenge_attempt(v_phone, v_s1, 'account_deletion', 'phone') ->> 'outcome' <> 'ok' then
    raise exception 'behaviour: the owning session could not try a code';
  end if;
  if not public.account_reauth_challenge_consume(v_phone, v_s1, 'account_deletion', 'phone') then
    raise exception 'behaviour: the phone proof could not be used';
  end if;
  if public.account_reauth_challenge_consume(v_phone, v_s1, 'account_deletion', 'phone') then
    raise exception 'behaviour: the phone proof was used twice';
  end if;

  if public.account_reauth_challenge_issue(v_apple, v_s1, 'account_deletion', 'apple', v_hash) <> 'issued' then
    raise exception 'behaviour: no Apple challenge issued';
  end if;
  v_attempt := public.account_reauth_challenge_attempt(v_apple, v_s1, 'account_deletion', 'apple');
  if v_attempt ->> 'outcome' <> 'ok' or v_attempt ->> 'nonce_hash' <> v_hash
     or (v_attempt ->> 'issued_at') is null then
    raise exception 'behaviour: the Apple attempt did not return its challenge';
  end if;
  if not public.account_reauth_challenge_consume(v_apple, v_s1, 'account_deletion', 'apple') then
    raise exception 'behaviour: the Apple proof could not be used';
  end if;

  select count(*) into v_count from public.account_storage_objects(v_apple);
  if v_count <> 0 then
    raise exception 'behaviour: a new account owns Storage objects';
  end if;
end;
$behaviour$;
reset role;

do $storage$
begin
  if to_regclass('storage.objects') is null then
    raise exception 'storage.objects is absent: the inventory would prove nothing here';
  end if;
end;
$storage$;

do $history$
begin
  if (select count(*)::text || ':' || md5(string_agg(m.version, ',' order by m.version))
        from supabase_migrations.schema_migrations m) is distinct from current_setting('bw_v.history') then
    raise exception 'migration history changed inside the validation';
  end if;
end;
$history$;

select 'account_reauthentication_validation: PASS' as result;
rollback;
