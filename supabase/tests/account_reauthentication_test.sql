-- Recent reauthentication challenges and the Storage inventory
-- (20261202120000_account_reauthentication.sql). Run with `supabase test db`.
-- Writes to auth.* and storage.* run as postgres, standing in for Supabase
-- Auth and Storage; the functions are what the Worker calls with the service
-- role.
begin;

create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;

select plan(52);

-- E: email account. P: confirmed phone account. U: unconfirmed phone.
-- G: Google account. A: Apple account that also has a Google identity.
insert into auth.users (id, email, raw_user_meta_data, created_at, updated_at)
values
  ('e1111111-1111-4111-8111-111111111111', 'reauth-e@example.test', '{}'::jsonb, now(), now()),
  ('c4444444-4444-4444-8444-444444444444', 'reauth-g@example.test', '{}'::jsonb, now(), now()),
  ('d5555555-5555-4555-8555-555555555555', 'reauth-a@privaterelay.example.test', '{}'::jsonb, now(), now());
insert into auth.users (id, phone, phone_confirmed_at, raw_user_meta_data, created_at, updated_at)
values
  ('a2222222-2222-4222-8222-222222222222', '971501111301', now(), '{}'::jsonb, now(), now()),
  ('b3333333-3333-4333-8333-333333333333', '971501111302', null, '{}'::jsonb, now(), now());
insert into auth.identities (provider_id, user_id, identity_data, provider, created_at, updated_at)
values
  ('e1111111-1111-4111-8111-111111111111', 'e1111111-1111-4111-8111-111111111111',
   '{"sub":"e1111111-1111-4111-8111-111111111111"}'::jsonb, 'email', now(), now()),
  ('google-sub-g', 'c4444444-4444-4444-8444-444444444444', '{"sub":"google-sub-g"}'::jsonb, 'google', now(), now()),
  ('apple-sub-a', 'd5555555-5555-4555-8555-555555555555', '{"sub":"apple-sub-a"}'::jsonb, 'apple', now(), now()),
  ('google-sub-a', 'd5555555-5555-4555-8555-555555555555', '{"sub":"google-sub-a"}'::jsonb, 'google', now(), now());

-- Fixed test values: sessions s1/s2, and the SHA-256 of a test nonce.
select set_config('bw_t.s1', '0e000000-0000-4000-8000-000000000001', true),
       set_config('bw_t.s2', '0e000000-0000-4000-8000-000000000002', true),
       set_config('bw_t.h1', repeat('a1', 32), true),
       set_config('bw_t.h2', repeat('b2', 32), true);

-- ---------------------------------------------------------------------------
-- Structure and grants
-- ---------------------------------------------------------------------------

select has_table('public', 'account_reauth_challenges', 'challenge table exists');
select ok((select relrowsecurity from pg_class where oid = 'public.account_reauth_challenges'::regclass),
  'row level security is on');
select ok(not exists (
  select 1 from (values ('SELECT'), ('INSERT'), ('UPDATE'), ('DELETE')) p(priv)
  cross join (values ('anon'), ('authenticated'), ('service_role')) r(role)
  where has_table_privilege(r.role, 'public.account_reauth_challenges', p.priv)),
  'no role reads or writes challenges directly');
select ok(not exists (
  select 1 from (values
    ('public.account_reauth_challenge_issue(uuid,uuid,text,text,text)'),
    ('public.account_reauth_challenge_attempt(uuid,uuid,text,text)'),
    ('public.account_reauth_challenge_consume(uuid,uuid,text,text)'),
    ('public.account_storage_objects(uuid)')) f(sig)
  cross join (values ('anon'), ('authenticated'), ('public')) r(role)
  where has_function_privilege(r.role, f.sig, 'EXECUTE')),
  'clients cannot execute the functions');
select ok((select bool_and(has_function_privilege('service_role', f.sig, 'EXECUTE')) from (values
    ('public.account_reauth_challenge_issue(uuid,uuid,text,text,text)'),
    ('public.account_reauth_challenge_attempt(uuid,uuid,text,text)'),
    ('public.account_reauth_challenge_consume(uuid,uuid,text,text)'),
    ('public.account_storage_objects(uuid)')) f(sig)),
  'the service role (Worker) can execute them');
select ok((select bool_and(p.prosecdef and p.proconfig @> array['search_path=""']) from pg_proc p
  where p.oid in ('public.account_reauth_challenge_issue(uuid,uuid,text,text,text)'::regprocedure,
                  'public.account_reauth_challenge_attempt(uuid,uuid,text,text)'::regprocedure,
                  'public.account_reauth_challenge_consume(uuid,uuid,text,text)'::regprocedure,
                  'public.account_storage_objects(uuid)'::regprocedure)),
  'the functions run as their owner with an empty search_path');

-- ---------------------------------------------------------------------------
-- Who may ask, and for what
-- ---------------------------------------------------------------------------

select throws_ok($$ select public.account_reauth_challenge_issue(
  'e1111111-1111-4111-8111-111111111111', current_setting('bw_t.s1')::uuid, 'account_deletion', 'phone', null) $$,
  'P0001', 'not_available_for_account', 'an email account has no phone proof');
select throws_ok($$ select public.account_reauth_challenge_issue(
  'b3333333-3333-4333-8333-333333333333', current_setting('bw_t.s1')::uuid, 'account_deletion', 'phone', null) $$,
  'P0001', 'not_available_for_account', 'an unconfirmed number is not a phone proof');
select throws_ok($$ select public.account_reauth_challenge_issue(
  'e1111111-1111-4111-8111-111111111111', current_setting('bw_t.s1')::uuid, 'account_deletion', 'google', null) $$,
  'P0001', 'not_available_for_account', 'an account without a Google identity has no Google proof');
select throws_ok($$ select public.account_reauth_challenge_issue(
  'c4444444-4444-4444-8444-444444444444', current_setting('bw_t.s1')::uuid, 'account_deletion', 'apple',
  current_setting('bw_t.h1')) $$,
  'P0001', 'not_available_for_account', 'an account without an Apple identity has no Apple proof');
select throws_ok($$ select public.account_reauth_challenge_issue(
  'd5555555-5555-4555-8555-555555555555', current_setting('bw_t.s1')::uuid, 'account_deletion', 'apple', null) $$,
  'P0001', 'invalid_request', 'an Apple challenge needs a nonce hash');
select throws_ok($$ select public.account_reauth_challenge_issue(
  'c4444444-4444-4444-8444-444444444444', current_setting('bw_t.s1')::uuid, 'account_deletion', 'google',
  current_setting('bw_t.h1')) $$,
  'P0001', 'invalid_request', 'only an Apple challenge carries a nonce hash');
select throws_ok($$ select public.account_reauth_challenge_issue(
  'd5555555-5555-4555-8555-555555555555', current_setting('bw_t.s1')::uuid, 'account_deletion', 'apple', 'ABC') $$,
  'P0001', 'invalid_request', 'a nonce hash must be 64 lowercase hex');
select throws_ok($$ select public.account_reauth_challenge_issue(
  'c4444444-4444-4444-8444-444444444444', current_setting('bw_t.s1')::uuid, 'email_change', 'google', null) $$,
  'P0001', 'invalid_request', 'only the account_deletion purpose exists');
select throws_ok($$ select public.account_reauth_challenge_issue(
  'c4444444-4444-4444-8444-444444444444', current_setting('bw_t.s1')::uuid, 'account_deletion', 'password', null) $$,
  'P0001', 'invalid_request', 'the password needs no challenge');
select is((select count(*)::int from public.account_reauth_challenges), 0, 'refusals record nothing');

-- ---------------------------------------------------------------------------
-- Phone: one challenge, one session, one use
-- ---------------------------------------------------------------------------

select is(public.account_reauth_challenge_issue('a2222222-2222-4222-8222-222222222222',
  current_setting('bw_t.s1')::uuid, 'account_deletion', 'phone', null), 'issued', 'a phone account gets a challenge');
select is(public.account_reauth_challenge_attempt('a2222222-2222-4222-8222-222222222222',
  current_setting('bw_t.s2')::uuid, 'account_deletion', 'phone') ->> 'outcome', 'challenge_required',
  'another session cannot use it');
select is(public.account_reauth_challenge_attempt('a2222222-2222-4222-8222-222222222222',
  current_setting('bw_t.s1')::uuid, 'account_deletion', 'google') ->> 'outcome', 'challenge_required',
  'another method cannot use it');
select is(public.account_reauth_challenge_attempt('a2222222-2222-4222-8222-222222222222',
  current_setting('bw_t.s1')::uuid, 'account_deletion', 'phone') ->> 'outcome', 'ok', 'the asking session may try');
select ok(public.account_reauth_challenge_attempt('a2222222-2222-4222-8222-222222222222',
  current_setting('bw_t.s1')::uuid, 'account_deletion', 'phone') ->> 'issued_at' is not null,
  'an attempt reports when the challenge was issued');
select is(public.account_reauth_challenge_consume('a2222222-2222-4222-8222-222222222222',
  current_setting('bw_t.s2')::uuid, 'account_deletion', 'phone'), false, 'another session cannot use it up');
select is(public.account_reauth_challenge_consume('a2222222-2222-4222-8222-222222222222',
  current_setting('bw_t.s1')::uuid, 'account_deletion', 'apple'), false, 'another method cannot use it up');
select is(public.account_reauth_challenge_consume('a2222222-2222-4222-8222-222222222222',
  current_setting('bw_t.s1')::uuid, 'account_deletion', 'phone'), true, 'the asking session uses it up');
select is(public.account_reauth_challenge_consume('a2222222-2222-4222-8222-222222222222',
  current_setting('bw_t.s1')::uuid, 'account_deletion', 'phone'), false, 'a used challenge is used once');
select is(public.account_reauth_challenge_attempt('a2222222-2222-4222-8222-222222222222',
  current_setting('bw_t.s1')::uuid, 'account_deletion', 'phone') ->> 'outcome', 'challenge_required',
  'a used challenge accepts no further attempt');

-- ---------------------------------------------------------------------------
-- Apple: the nonce hash travels with the challenge; a new challenge replaces it
-- ---------------------------------------------------------------------------

select is(public.account_reauth_challenge_issue('d5555555-5555-4555-8555-555555555555',
  current_setting('bw_t.s1')::uuid, 'account_deletion', 'apple', current_setting('bw_t.h1')), 'issued',
  'an Apple account gets a challenge with a nonce hash');
select is(public.account_reauth_challenge_attempt('d5555555-5555-4555-8555-555555555555',
  current_setting('bw_t.s1')::uuid, 'account_deletion', 'apple') ->> 'nonce_hash', current_setting('bw_t.h1'),
  'the attempt returns the stored nonce hash');
select is(public.account_reauth_challenge_issue('d5555555-5555-4555-8555-555555555555',
  current_setting('bw_t.s1')::uuid, 'account_deletion', 'google', null), 'issued',
  'the same account may ask for its Google proof instead');
select is(public.account_reauth_challenge_attempt('d5555555-5555-4555-8555-555555555555',
  current_setting('bw_t.s1')::uuid, 'account_deletion', 'apple') ->> 'outcome', 'challenge_required',
  'the replaced Apple challenge is gone');
select is((select nonce_hash from public.account_reauth_challenges
  where user_id = 'd5555555-5555-4555-8555-555555555555'), null, 'the replacement cleared the nonce hash');
select is(public.account_reauth_challenge_issue('d5555555-5555-4555-8555-555555555555',
  current_setting('bw_t.s2')::uuid, 'account_deletion', 'apple', current_setting('bw_t.h2')), 'issued',
  'a newer session replaces the challenge');
select is(public.account_reauth_challenge_attempt('d5555555-5555-4555-8555-555555555555',
  current_setting('bw_t.s1')::uuid, 'account_deletion', 'apple') ->> 'outcome', 'challenge_required',
  'the older session lost it');
select is(public.account_reauth_challenge_attempt('d5555555-5555-4555-8555-555555555555',
  current_setting('bw_t.s2')::uuid, 'account_deletion', 'apple') ->> 'nonce_hash', current_setting('bw_t.h2'),
  'the newer session holds the new nonce hash');

-- ---------------------------------------------------------------------------
-- Expiry, attempt cap and issue cap
-- ---------------------------------------------------------------------------

select is(public.account_reauth_challenge_issue('c4444444-4444-4444-8444-444444444444',
  current_setting('bw_t.s1')::uuid, 'account_deletion', 'google', null), 'issued', 'a Google account gets a challenge');
update public.account_reauth_challenges
   set issued_at = now() - interval '11 minutes', expires_at = now() - interval '1 minute'
 where user_id = 'c4444444-4444-4444-8444-444444444444';
select is(public.account_reauth_challenge_attempt('c4444444-4444-4444-8444-444444444444',
  current_setting('bw_t.s1')::uuid, 'account_deletion', 'google') ->> 'outcome', 'challenge_expired',
  'an expired challenge is refused');
select is(public.account_reauth_challenge_consume('c4444444-4444-4444-8444-444444444444',
  current_setting('bw_t.s1')::uuid, 'account_deletion', 'google'), false, 'an expired challenge cannot be used up');

select is(public.account_reauth_challenge_issue('c4444444-4444-4444-8444-444444444444',
  current_setting('bw_t.s1')::uuid, 'account_deletion', 'google', null), 'issued', 'a fresh challenge after expiry');
select is((select count(*)::int from generate_series(1, 5) n
  where public.account_reauth_challenge_attempt('c4444444-4444-4444-8444-444444444444',
    current_setting('bw_t.s1')::uuid, 'account_deletion', 'google') ->> 'outcome' = 'ok'), 5, 'five attempts are allowed');
select is(public.account_reauth_challenge_attempt('c4444444-4444-4444-8444-444444444444',
  current_setting('bw_t.s1')::uuid, 'account_deletion', 'google') ->> 'outcome', 'too_many_attempts',
  'the sixth attempt is refused');
select is(public.account_reauth_challenge_attempt('c4444444-4444-4444-8444-444444444444',
  current_setting('bw_t.s1')::uuid, 'account_deletion', 'google') ->> 'outcome', 'challenge_expired',
  'too many attempts closes the challenge');
select is(public.account_reauth_challenge_consume('c4444444-4444-4444-8444-444444444444',
  current_setting('bw_t.s1')::uuid, 'account_deletion', 'google'), false, 'a closed challenge cannot be used up');

-- Two issues so far in this window for G; three more are allowed, then none.
select is((select count(*)::int from generate_series(1, 3) n
  where public.account_reauth_challenge_issue('c4444444-4444-4444-8444-444444444444',
    current_setting('bw_t.s1')::uuid, 'account_deletion', 'google', null) = 'issued'), 3, 'five issues per hour');
select throws_ok($$ select public.account_reauth_challenge_issue('c4444444-4444-4444-8444-444444444444',
  current_setting('bw_t.s1')::uuid, 'account_deletion', 'google', null) $$,
  'P0001', 'too_many_requests', 'the sixth issue in an hour is refused');
update public.account_reauth_challenges set window_started_at = now() - interval '61 minutes'
 where user_id = 'c4444444-4444-4444-8444-444444444444';
select is(public.account_reauth_challenge_issue('c4444444-4444-4444-8444-444444444444',
  current_setting('bw_t.s1')::uuid, 'account_deletion', 'google', null), 'issued', 'a new hour allows a new issue');

select throws_ok($$ update public.account_reauth_challenges set expires_at = issued_at + interval '11 minutes'
  where user_id = 'c4444444-4444-4444-8444-444444444444' $$,
  '23514', null::text, 'no challenge lives longer than ten minutes');
select throws_ok($$ update public.account_reauth_challenges set nonce_hash = null
  where user_id = 'd5555555-5555-4555-8555-555555555555' $$,
  '23514', null::text, 'an Apple challenge always keeps its nonce hash');

-- ---------------------------------------------------------------------------
-- Deleting the account deletes its challenge
-- ---------------------------------------------------------------------------

delete from auth.users where id = 'd5555555-5555-4555-8555-555555555555';
select is((select count(*)::int from public.account_reauth_challenges
  where user_id = 'd5555555-5555-4555-8555-555555555555'), 0, 'the challenge follows the account');

-- ---------------------------------------------------------------------------
-- Storage inventory
-- ---------------------------------------------------------------------------

insert into storage.buckets (id, name) values ('bw-02d-test', 'bw-02d-test');
insert into storage.objects (bucket_id, name, owner)
values ('bw-02d-test', 'g/one.jpg', 'c4444444-4444-4444-8444-444444444444'),
       ('bw-02d-test', 'e/other.jpg', 'e1111111-1111-4111-8111-111111111111');
insert into storage.objects (bucket_id, name, owner_id)
values ('bw-02d-test', 'g/two.pdf', 'c4444444-4444-4444-8444-444444444444');

select is((select array_agg(object_name order by object_name)
  from public.account_storage_objects('c4444444-4444-4444-8444-444444444444')),
  array['g/one.jpg', 'g/two.pdf'], 'both ownership columns are inventoried');
select is((select count(*)::int from public.account_storage_objects('c4444444-4444-4444-8444-444444444444')
  where bucket_id = 'bw-02d-test'), 2, 'the bucket is reported');
select is((select count(*)::int from public.account_storage_objects('a2222222-2222-4222-8222-222222222222')), 0,
  'an account with no object gets none');
select throws_ok($$ select * from public.account_storage_objects(null) $$,
  'P0001', 'invalid_request', 'an account is required');

select * from finish();
rollback;
