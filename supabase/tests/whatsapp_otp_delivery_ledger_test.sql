-- Task 02C: the WhatsApp OTP replay / duplicate-send ledger (20261201120000).
--
-- Run with `supabase test db` against the local stack. Keys are fixed test
-- strings; nothing here holds a code, a number or a secret, and nothing is
-- sent. Concurrency between two database sessions cannot be expressed in one
-- pgTAP transaction: what is asserted is the committed-row path a second,
-- waiting claim takes (it sees the first claim's row and does not claim).
begin;

create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;

select plan(38);

-- ---------------------------------------------------------------------------
-- Structure and access
-- ---------------------------------------------------------------------------

select has_table('public', 'whatsapp_otp_ledger', 'the ledger table exists');
select has_function('public', 'claim_whatsapp_otp_send', array['text', 'text'], 'the claim function exists');
select has_function('public', 'finish_whatsapp_otp_send', array['text', 'text'], 'the finish function exists');
select has_index('public', 'whatsapp_otp_ledger', 'whatsapp_otp_ledger_expires_idx', 'expiry is indexed for cleanup');
select ok((select relrowsecurity from pg_class where oid = 'public.whatsapp_otp_ledger'::regclass),
  'row level security is on');
select is((select count(*) from pg_policies where schemaname = 'public' and tablename = 'whatsapp_otp_ledger'),
  0::bigint, 'there is no policy: no client can ever match one');
select is(
  (select array_agg(column_name::text order by column_name::text) from information_schema.columns
    where table_schema = 'public' and table_name = 'whatsapp_otp_ledger'),
  array['created_at', 'expires_at', 'kind', 'ledger_key', 'state', 'updated_at'],
  'only keys, kinds, states and times are stored');

select ok(not has_table_privilege('anon', 'public.whatsapp_otp_ledger', 'select,insert,update,delete'),
  'anon has no table privilege');
select ok(not has_table_privilege('authenticated', 'public.whatsapp_otp_ledger', 'select,insert,update,delete'),
  'authenticated has no table privilege');
select ok(not has_table_privilege('service_role', 'public.whatsapp_otp_ledger', 'select,insert,update,delete'),
  'service_role reaches the table only through the functions');
select ok(not has_function_privilege('anon', 'public.claim_whatsapp_otp_send(text,text)', 'execute'),
  'anon cannot claim');
select ok(not has_function_privilege('authenticated', 'public.claim_whatsapp_otp_send(text,text)', 'execute'),
  'authenticated cannot claim');
select ok(not has_function_privilege('anon', 'public.finish_whatsapp_otp_send(text,text)', 'execute'),
  'anon cannot finish');
select ok(not has_function_privilege('authenticated', 'public.finish_whatsapp_otp_send(text,text)', 'execute'),
  'authenticated cannot finish');
select ok(has_function_privilege('service_role', 'public.claim_whatsapp_otp_send(text,text)', 'execute')
      and has_function_privilege('service_role', 'public.finish_whatsapp_otp_send(text,text)', 'execute'),
  'service_role can claim and finish');
select ok((select prosecdef and proconfig @> array['search_path=""']
             from pg_proc where oid = 'public.claim_whatsapp_otp_send(text,text)'::regprocedure),
  'claim is SECURITY DEFINER with an empty search_path');

-- ---------------------------------------------------------------------------
-- Input shape
-- ---------------------------------------------------------------------------

select throws_ok($$ select public.claim_whatsapp_otp_send('abc', repeat('a', 64)) $$,
  '22023', null, 'a webhook key that is not 64 hex is refused');
select throws_ok($$ select public.claim_whatsapp_otp_send(repeat('1', 64), upper(repeat('a', 64))) $$,
  '22023', null, 'an uppercase send key is refused');
select throws_ok($$ select public.claim_whatsapp_otp_send(repeat('1', 64), repeat('1', 64)) $$,
  '22023', null, 'one key cannot be both the webhook and the send key');
select throws_ok($$ select public.finish_whatsapp_otp_send(repeat('a', 64), 'delivered') $$,
  '22023', null, 'only accepted, rejected and unknown are outcomes');
select throws_ok($$ insert into public.whatsapp_otp_ledger (ledger_key, kind, state, expires_at)
                   values (repeat('c', 64), 'send', 'seen', now() + interval '1 minute') $$,
  '23514', null, 'a send row cannot take the webhook state');
select throws_ok($$ insert into public.whatsapp_otp_ledger (ledger_key, kind, state, expires_at)
                   values (repeat('c', 64), 'send', 'pending', now() + interval '2 hours') $$,
  '23514', null, 'no row lives longer than one hour');

-- ---------------------------------------------------------------------------
-- Claims
-- ---------------------------------------------------------------------------

select is(public.claim_whatsapp_otp_send(repeat('1', 64), repeat('a', 64)), 'claimed',
  'a new request and a new code are claimed');
select is((select state from public.whatsapp_otp_ledger where ledger_key = repeat('a', 64)), 'pending',
  'the claimed send is pending');
select is(public.claim_whatsapp_otp_send(repeat('1', 64), repeat('b', 64)), 'replayed_webhook',
  'the same signed request is refused (replay)');
select is(public.claim_whatsapp_otp_send(repeat('2', 64), repeat('a', 64)), 'in_doubt',
  'a retry with a new webhook id and the same code is not claimed while the first is pending');
select ok(public.finish_whatsapp_otp_send(repeat('a', 64), 'accepted'), 'the pending send is finished');
select ok(not public.finish_whatsapp_otp_send(repeat('a', 64), 'rejected'), 'a finished send stays finished');
select is(public.claim_whatsapp_otp_send(repeat('3', 64), repeat('a', 64)), 'already_sent',
  'a retry of an accepted code is reported as sent, not sent again');

select is(public.claim_whatsapp_otp_send(repeat('4', 64), repeat('b', 64)), 'claimed', 'a second code is claimed');
select ok(public.finish_whatsapp_otp_send(repeat('b', 64), 'unknown'), 'an ambiguous outcome is recorded');
select is(public.claim_whatsapp_otp_send(repeat('5', 64), repeat('b', 64)), 'in_doubt',
  'a code whose outcome is unknown is never sent again');

select is(public.claim_whatsapp_otp_send(repeat('6', 64), repeat('d', 64)), 'claimed', 'a third code is claimed');
select ok(public.finish_whatsapp_otp_send(repeat('d', 64), 'rejected'), 'a definite refusal is recorded');
select is(public.claim_whatsapp_otp_send(repeat('7', 64), repeat('d', 64)), 'claimed',
  'a refused code (nothing sent) may be claimed again by a retry');

-- Expiry and cleanup: expired rows free their keys and are removed.
update public.whatsapp_otp_ledger
   set created_at = now() - interval '30 minutes', expires_at = now() - interval '15 minutes'
 where ledger_key in (repeat('1', 64), repeat('b', 64));
select is(public.claim_whatsapp_otp_send(repeat('1', 64), repeat('e', 64)), 'claimed',
  'an expired webhook key may be used again (its signature window is long over)');

-- Cleanup is bounded (50 rows per claim, oldest first). With 60 older expired
-- rows the expired key below survives the cleanup and is reclaimed through
-- the conflict path instead.
insert into public.whatsapp_otp_ledger (ledger_key, kind, state, created_at, expires_at)
select encode(sha256(convert_to('filler' || i, 'UTF8')), 'hex'), 'send', 'accepted',
       now() - interval '3 hours', now() - interval '3 hours' + interval '15 minutes'
  from generate_series(1, 60) i;
update public.whatsapp_otp_ledger
   set created_at = now() - interval '20 minutes', expires_at = now() - interval '1 second'
 where ledger_key = repeat('2', 64);
select is(public.claim_whatsapp_otp_send(repeat('2', 64), repeat('f', 64)), 'claimed',
  'an expired webhook key that the cleanup did not reach is reclaimed');
select is((select count(*) from public.whatsapp_otp_ledger where expires_at < now()), 10::bigint,
  'one claim removes at most 50 expired rows');

select * from finish();
rollback;
