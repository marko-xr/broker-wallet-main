-- SOURCE ONLY. Rollback-only validation of 20261201120000_whatsapp_otp_delivery_ledger.sql.
-- Run only with the owner's approval, as postgres:
--   psql -X -v ON_ERROR_STOP=1 -f supabase/validation/whatsapp_otp_delivery_ledger_validation.sql
-- The migration is included inside ONE transaction that always ends in
-- ROLLBACK. Keys are fixed test strings (no secret, no code, no number);
-- nothing is sent anywhere. Prints one PASS line, or stops at the first failure.
\set ON_ERROR_STOP on
begin;
set local lock_timeout = '3s';
set local statement_timeout = '30s';

do $preflight$
begin
  if current_user <> 'postgres'
     or to_regclass('public.whatsapp_otp_ledger') is not null
     or to_regprocedure('public.claim_whatsapp_otp_send(text,text)') is not null
     or not pg_has_role('postgres', 'service_role', 'member') then
    raise exception 'whatsapp otp ledger validation preflight failed';
  end if;
end;
$preflight$;

\ir ../migrations/20261201120000_whatsapp_otp_delivery_ledger.sql

-- Fixed 64-hex test keys: w* webhook keys, s* send keys.
select set_config('bw_v.w1', repeat('1', 64), true),
       set_config('bw_v.w2', repeat('2', 64), true),
       set_config('bw_v.w3', repeat('3', 64), true),
       set_config('bw_v.w4', repeat('4', 64), true),
       set_config('bw_v.w5', repeat('5', 64), true),
       set_config('bw_v.s1', repeat('a', 64), true),
       set_config('bw_v.s2', repeat('b', 64), true);

set local role service_role;
do $service$
declare
  w1 text := current_setting('bw_v.w1');
  w2 text := current_setting('bw_v.w2');
  w3 text := current_setting('bw_v.w3');
  s1 text := current_setting('bw_v.s1');
  s2 text := current_setting('bw_v.s2');
begin
  if public.claim_whatsapp_otp_send(w1, s1) <> 'claimed' then
    raise exception 'a first claim was not claimed';
  end if;
  if public.claim_whatsapp_otp_send(w1, s2) <> 'replayed_webhook' then
    raise exception 'a replayed webhook key was accepted';
  end if;
  if public.claim_whatsapp_otp_send(w2, s1) <> 'in_doubt' then
    raise exception 'a pending send was claimed twice';
  end if;
  if not public.finish_whatsapp_otp_send(s1, 'accepted') then
    raise exception 'a pending send could not be finished';
  end if;
  if public.finish_whatsapp_otp_send(s1, 'rejected') then
    raise exception 'a finished send was finished again';
  end if;
  if public.claim_whatsapp_otp_send(w3, s1) <> 'already_sent' then
    raise exception 'an accepted send was not reported as sent';
  end if;
  begin
    perform public.claim_whatsapp_otp_send('not-hex', s2);
    raise exception 'a malformed key was accepted';
  exception when invalid_parameter_value then null;
  end;
  begin
    perform public.finish_whatsapp_otp_send(s2, 'delivered');
    raise exception 'an unknown outcome was accepted';
  exception when invalid_parameter_value then null;
  end;
  begin
    perform 1 from public.whatsapp_otp_ledger;
    raise exception 'service_role could read the ledger table';
  exception when insufficient_privilege then null;
  end;
end;
$service$;
reset role;

do $stored$
begin
  -- Only keys, kinds, states and times are stored.
  if exists (select 1 from information_schema.columns
              where table_schema = 'public' and table_name = 'whatsapp_otp_ledger'
                and column_name not in ('ledger_key', 'kind', 'state', 'created_at', 'updated_at', 'expires_at')) then
    raise exception 'the ledger has an unexpected column';
  end if;
  if (select count(*) from public.whatsapp_otp_ledger) <> 4 then
    raise exception 'expected 3 webhook rows and 1 send row';
  end if;
end;
$stored$;

-- Expiry: an expired send may be claimed again with a new webhook key.
update public.whatsapp_otp_ledger
   set created_at = now() - interval '20 minutes', expires_at = now() - interval '5 minutes'
 where ledger_key = current_setting('bw_v.s1');
set local role service_role;
do $expiry$
begin
  if public.claim_whatsapp_otp_send(current_setting('bw_v.w4'), current_setting('bw_v.s1')) <> 'claimed' then
    raise exception 'an expired send could not be claimed again';
  end if;
  if not public.finish_whatsapp_otp_send(current_setting('bw_v.s1'), 'rejected') then
    raise exception 'the new claim could not be finished as rejected';
  end if;
  -- A definite refusal sent nothing: the same code may be claimed again.
  if public.claim_whatsapp_otp_send(current_setting('bw_v.w5'), current_setting('bw_v.s1')) <> 'claimed' then
    raise exception 'a rejected send could not be claimed again';
  end if;
end;
$expiry$;
reset role;

-- anon and authenticated: nothing.
do $clients$
declare
  v_role text;
begin
  foreach v_role in array array['anon', 'authenticated'] loop
    if has_table_privilege(v_role, 'public.whatsapp_otp_ledger', 'select,insert,update,delete')
       or has_function_privilege(v_role, 'public.claim_whatsapp_otp_send(text,text)', 'execute')
       or has_function_privilege(v_role, 'public.finish_whatsapp_otp_send(text,text)', 'execute') then
      raise exception 'role % can reach the ledger', v_role;
    end if;
  end loop;
end;
$clients$;

select 'PASS whatsapp_otp_delivery_ledger validation (rolled back)' as result;
rollback;
