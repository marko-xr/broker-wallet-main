-- SEC-RECOVERY-CLAIM fix R1 (20261211120000_refuse_recovery_app_session):
-- a session whose JWT `amr` names `recovery` never becomes, or counts as, the
-- account's application session. Every other sign-in method keeps the Single
-- Active Device behaviour of 20261005175500.
--
-- NOT covered, by design (the finding stays open): Supabase Auth issues
-- `amr=otp` for a recovery CODE and for a recovery link opened without PKCE,
-- the same label as a phone sign-in. The `otp` case below is phone
-- compatibility; the database cannot tell the two apart.
begin;

create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;

select plan(43);

-- Function attributes the fix must keep.
select is(
  (select p.prosecdef::text || ' ' || p.provolatile::text || ' ' || array_to_string(p.proconfig, ',')
          || ' ' || pg_get_userbyid(p.proowner)
   from pg_proc p where p.oid = 'public.claim_current_app_session()'::regprocedure),
  'true v search_path="" postgres',
  'claim keeps SECURITY DEFINER, volatility, empty search_path and owner');
select is(
  (select p.prosecdef::text || ' ' || p.provolatile::text || ' ' || array_to_string(p.proconfig, ',')
          || ' ' || pg_get_userbyid(p.proowner)
   from pg_proc p where p.oid = 'public.is_current_app_session()'::regprocedure),
  'true s search_path="" postgres',
  'session check keeps SECURITY DEFINER, STABLE, empty search_path and owner');
select ok(
  has_function_privilege('authenticated', 'public.claim_current_app_session()', 'execute')
  and not has_function_privilege('anon', 'public.claim_current_app_session()', 'execute'),
  'claim stays callable by authenticated only');
select ok(
  has_function_privilege('authenticated', 'public.is_current_app_session()', 'execute')
  and has_function_privilege('service_role', 'public.is_current_app_session()', 'execute')
  and not has_function_privilege('anon', 'public.is_current_app_session()', 'execute'),
  'session check stays callable by authenticated and service_role only');

-- Synthetic accounts and sessions, written as postgres (standing in for Supabase Auth).
-- A: email and password. G: Google. P: Apple. H: phone.
insert into auth.users (id, email, raw_user_meta_data, created_at, updated_at)
values
  ('e1e10000-0000-4000-8000-00000000000a', 'r1-email@example.test', '{"name":"R1 Email"}'::jsonb, now(), now()),
  ('e1e10000-0000-4000-8000-00000000000b', 'r1-google@example.test', '{"name":"R1 Google"}'::jsonb, now(), now()),
  ('e1e10000-0000-4000-8000-00000000000c', 'r1-apple@example.test', '{"name":"R1 Apple"}'::jsonb, now(), now());
insert into auth.users (id, phone, phone_confirmed_at, raw_user_meta_data, created_at, updated_at)
values ('e1e10000-0000-4000-8000-00000000000d', '971500000097', now(), '{"name":"R1 Phone"}'::jsonb, now(), now());
insert into auth.sessions (id, user_id, created_at, updated_at)
values
  ('e1e10000-0000-4000-8000-0000000000a1', 'e1e10000-0000-4000-8000-00000000000a', now(), now()),
  ('e1e10000-0000-4000-8000-0000000000a2', 'e1e10000-0000-4000-8000-00000000000a', now(), now()),
  ('e1e10000-0000-4000-8000-0000000000a3', 'e1e10000-0000-4000-8000-00000000000a', now(), now()),
  ('e1e10000-0000-4000-8000-0000000000b1', 'e1e10000-0000-4000-8000-00000000000b', now(), now()),
  ('e1e10000-0000-4000-8000-0000000000c1', 'e1e10000-0000-4000-8000-00000000000c', now(), now()),
  ('e1e10000-0000-4000-8000-0000000000d1', 'e1e10000-0000-4000-8000-00000000000d', now(), now()),
  ('e1e10000-0000-4000-8000-0000000000d2', 'e1e10000-0000-4000-8000-00000000000d', now(), now());

set local role authenticated;

-- A, password session a1: the ordinary claim still works and owns data.
select set_config('request.jwt.claim.sub', 'e1e10000-0000-4000-8000-00000000000a', true);
select set_config('request.jwt.claims', '{"sub":"e1e10000-0000-4000-8000-00000000000a","role":"authenticated","session_id":"e1e10000-0000-4000-8000-0000000000a1","amr":[{"method":"password","timestamp":1765400000}]}', true);
select is(public.claim_current_app_session(), true, 'password session claims');
select is(public.is_current_app_session(), true, 'password session is current');
select lives_ok($$
  insert into public.requests (id, owner_id, request_type, status, min_price, max_price)
  values ('e1e10000-0000-4000-8000-0000000000f1', 'e1e10000-0000-4000-8000-00000000000a', 'rent', 'active', 1000, 2000)
$$, 'password session writes its own data');

-- A, recovery session a3 (a recovery link exchanged with PKCE).
select set_config('request.jwt.claims', '{"sub":"e1e10000-0000-4000-8000-00000000000a","role":"authenticated","session_id":"e1e10000-0000-4000-8000-0000000000a3","amr":[{"method":"recovery","timestamp":1765400100}]}', true);
select throws_ok($$ select public.claim_current_app_session() $$,
  '42501', 'recovery_session', 'recovery session cannot claim');
select is(public.is_current_app_session(), false, 'recovery session is not current');
select is((select count(*)::integer from public.profiles), 0, 'recovery session reads no profile');
select is((select count(*)::integer from public.requests), 0, 'recovery session reads no business data');
select throws_like($$
  insert into public.requests (id, owner_id, request_type, status, min_price, max_price)
  values ('e1e10000-0000-4000-8000-0000000000f2', 'e1e10000-0000-4000-8000-00000000000a', 'rent', 'active', 1000, 2000)
$$, '%row-level security%', 'recovery session cannot write business data');
select throws_ok($$ select * from public.save_quotation(null, null, null, null, null, null) $$,
  '42501', 'session_superseded', 'recovery session cannot use the gated quotation RPC');

-- The same recovery session after a token refresh: same session id, newer
-- timestamp (Supabase Auth keeps every stored amr entry on refresh).
select set_config('request.jwt.claims', '{"sub":"e1e10000-0000-4000-8000-00000000000a","role":"authenticated","session_id":"e1e10000-0000-4000-8000-0000000000a3","amr":[{"method":"recovery","timestamp":1765403700}]}', true);
select throws_ok($$ select public.claim_current_app_session() $$,
  '42501', 'recovery_session', 'refreshed recovery session cannot claim');
select is(public.is_current_app_session(), false, 'refreshed recovery session is not current');
select is((select count(*)::integer from public.requests), 0, 'refreshed recovery session reads no business data');

-- Every shape that names recovery is refused, whatever else the claim holds.
select set_config('request.jwt.claims', '{"sub":"e1e10000-0000-4000-8000-00000000000a","role":"authenticated","session_id":"e1e10000-0000-4000-8000-0000000000a3","amr":[{"method":"password","timestamp":1765400000},{"method":"recovery","timestamp":1765400100}]}', true);
select throws_ok($$ select public.claim_current_app_session() $$,
  '42501', 'recovery_session', 'recovery among other methods cannot claim');
select set_config('request.jwt.claims', '{"sub":"e1e10000-0000-4000-8000-00000000000a","role":"authenticated","session_id":"e1e10000-0000-4000-8000-0000000000a3","amr":["recovery"]}', true);
select throws_ok($$ select public.claim_current_app_session() $$,
  '42501', 'recovery_session', 'recovery as a plain string cannot claim');
select set_config('request.jwt.claims', '{"sub":"e1e10000-0000-4000-8000-00000000000a","role":"authenticated","session_id":"e1e10000-0000-4000-8000-0000000000a3","amr":{"method":"recovery"}}', true);
select throws_ok($$ select public.claim_current_app_session() $$,
  '42501', 'recovery_session', 'recovery in a non-array amr cannot claim');

-- The refused claims left the password device in place (Single Active Device untouched).
select set_config('request.jwt.claims', '{"sub":"e1e10000-0000-4000-8000-00000000000a","role":"authenticated","session_id":"e1e10000-0000-4000-8000-0000000000a1","amr":[{"method":"password","timestamp":1765400000}]}', true);
select is(public.is_current_app_session(), true, 'refused recovery claims did not displace the active device');
select is((select count(*)::integer from public.requests), 1, 'active device still reads its data');
reset role;
select is(
  (select count(*)::integer from public.app_session_claims
   where session_id = 'e1e10000-0000-4000-8000-0000000000a3'),
  0, 'a refused recovery claim writes no claim history');

-- A recovery session that is already the active row (claimed before R1) is
-- still not current: the gate refuses it without any claim.
update public.user_active_sessions
set active_session_id = 'e1e10000-0000-4000-8000-0000000000a3'
where user_id = 'e1e10000-0000-4000-8000-00000000000a';
insert into public.app_session_claims (session_id, user_id)
values ('e1e10000-0000-4000-8000-0000000000a3', 'e1e10000-0000-4000-8000-00000000000a')
on conflict (session_id) do nothing;
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"e1e10000-0000-4000-8000-00000000000a","role":"authenticated","session_id":"e1e10000-0000-4000-8000-0000000000a3","amr":[{"method":"recovery","timestamp":1765403700}]}', true);
select is(public.is_current_app_session(), false, 'pre-claimed recovery session is not current');
select is((select count(*)::integer from public.requests), 0, 'pre-claimed recovery session reads no business data');
select throws_ok($$ select public.claim_current_app_session() $$,
  '42501', 'recovery_session', 'pre-claimed recovery session cannot claim again');

-- Single Active Device between two password devices, unchanged.
select set_config('request.jwt.claims', '{"sub":"e1e10000-0000-4000-8000-00000000000a","role":"authenticated","session_id":"e1e10000-0000-4000-8000-0000000000a2","amr":[{"method":"password","timestamp":1765400200}]}', true);
select is(public.claim_current_app_session(), true, 'a new password device claims');
select is(public.claim_current_app_session(), true, 'the active device may retry its claim');
select is((select count(*)::integer from public.requests), 1, 'the new device reads the account data');
select set_config('request.jwt.claims', '{"sub":"e1e10000-0000-4000-8000-00000000000a","role":"authenticated","session_id":"e1e10000-0000-4000-8000-0000000000a1","amr":[{"method":"password","timestamp":1765400000}]}', true);
select is(public.is_current_app_session(), false, 'the displaced device is no longer current');
select is((select count(*)::integer from public.requests), 0, 'the displaced device reads no data');
select throws_ok($$ select public.claim_current_app_session() $$,
  '42501', 'session_superseded', 'the displaced device cannot reclaim');

-- Google (OAuth or ID token, `oauth`).
select set_config('request.jwt.claim.sub', 'e1e10000-0000-4000-8000-00000000000b', true);
select set_config('request.jwt.claims', '{"sub":"e1e10000-0000-4000-8000-00000000000b","role":"authenticated","session_id":"e1e10000-0000-4000-8000-0000000000b1","amr":[{"method":"oauth","timestamp":1765400300}]}', true);
select is(public.claim_current_app_session(), true, 'Google session claims');
select is(public.is_current_app_session(), true, 'Google session is current');
select is((select count(*)::integer from public.profiles), 1, 'Google session reads its own profile');

-- Apple (ID token, `oauth`).
select set_config('request.jwt.claim.sub', 'e1e10000-0000-4000-8000-00000000000c', true);
select set_config('request.jwt.claims', '{"sub":"e1e10000-0000-4000-8000-00000000000c","role":"authenticated","session_id":"e1e10000-0000-4000-8000-0000000000c1","amr":[{"method":"oauth","timestamp":1765400400}]}', true);
select is(public.claim_current_app_session(), true, 'Apple session claims');
select is(public.is_current_app_session(), true, 'Apple session is current');

-- Phone sign-in code (`otp`). The same label is what a recovery CODE gets:
-- this compatibility is exactly why R1 cannot cover that path.
select set_config('request.jwt.claim.sub', 'e1e10000-0000-4000-8000-00000000000d', true);
select set_config('request.jwt.claims', '{"sub":"e1e10000-0000-4000-8000-00000000000d","role":"authenticated","session_id":"e1e10000-0000-4000-8000-0000000000d1","amr":[{"method":"otp","timestamp":1765400500}]}', true);
select is(public.claim_current_app_session(), true, 'phone code session claims');
select is(public.is_current_app_session(), true, 'phone code session is current');

-- A token without amr keeps the earlier behaviour.
select set_config('request.jwt.claims', '{"sub":"e1e10000-0000-4000-8000-00000000000d","role":"authenticated","session_id":"e1e10000-0000-4000-8000-0000000000d2"}', true);
select is(public.claim_current_app_session(), true, 'a token without amr claims as before');
select is(public.is_current_app_session(), true, 'a token without amr is current as before');
select set_config('request.jwt.claims', '{"sub":"e1e10000-0000-4000-8000-00000000000d","role":"authenticated","session_id":"e1e10000-0000-4000-8000-0000000000d1","amr":[{"method":"otp","timestamp":1765400500}]}', true);
select is(public.is_current_app_session(), false, 'the earlier phone device was displaced');

-- A session id that does not exist is still refused as before.
select set_config('request.jwt.claims', '{"sub":"e1e10000-0000-4000-8000-00000000000d","role":"authenticated","session_id":"e1e10000-0000-4000-8000-0000000000d9","amr":[{"method":"otp","timestamp":1765400500}]}', true);
select throws_ok($$ select public.claim_current_app_session() $$,
  '42501', 'session_missing', 'an unknown session is still refused');

reset role;
select is(
  (select active_session_id from public.user_active_sessions
   where user_id = 'e1e10000-0000-4000-8000-00000000000a'),
  'e1e10000-0000-4000-8000-0000000000a2'::uuid,
  'the account ends on the last password device, never on the recovery session');

select * from finish();
rollback;
