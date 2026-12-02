-- Task 02D: recent reauthentication for Delete Account, and the Supabase
-- Storage inventory the deletion checks.
--
-- REAUTHENTICATION CHALLENGES
--   An ordinary session is never enough to delete an account. The media
--   Worker (POST /account/delete) accepts a deletion only with a proof that
--   the person holding the session controls the account's sign-in method
--   right now:
--     password  checked by Supabase Auth inside the same request (no row here);
--     phone     a Supabase sign-in code sent to the account's own confirmed
--               number (taken from auth.users, never from the request);
--     google    a Google ID token issued AFTER the challenge, whose subject is
--               the account's Google identity;
--     apple     an Apple ID token whose nonce claim is the hash this challenge
--               stored, whose subject is the account's Apple identity. Apple's
--               authorization code from the same sheet lets the Worker revoke
--               the app's Apple tokens before the account is deleted.
--   This table binds that proof to one account, one app session, one purpose
--   (`account_deletion`) and one method, caps attempts and issues, expires
--   after 10 minutes and is single-use, so a proof cannot be replayed, cannot
--   be moved to another account, and a superseded or stolen older session
--   cannot use a challenge the current session asked for. It holds no number,
--   no code, no token and no raw nonce: only the SHA-256 (lowercase hex) of
--   the Apple nonce, which Apple prints in the ID token anyway.
--
--   `issued_at` is returned to the Worker so it can require the provider
--   token to be newer than the challenge (Google's plugin takes one nonce per
--   app process, so recency, not the nonce, ties a Google token to this
--   challenge; see docs/ACCOUNT_DELETION_02D.md).
--
--   Supersedes 20261122140000_phone_account_deletion.sql (never applied; it
--   needed Model X's account_sign_in_methods). Eligibility is read from
--   auth.users / auth.identities directly, so this migration depends on no
--   other unapplied migration.
--
-- SUPABASE STORAGE INVENTORY
--   The app stores no file in Supabase Storage (all media is in R2), but a
--   deletion must never be reported complete while an object the account owns
--   remains anywhere. `account_storage_objects` lists the objects owned by an
--   account (either ownership column Storage has used) so the Worker can
--   delete them through the Storage API and prove none remain. It reads the
--   row as JSON, so it does not depend on which ownership column the hosted
--   Storage version has, and returns nothing when the storage schema is absent.
--
-- Access: the table has RLS on and no privileges for anyone; the functions are
-- SECURITY DEFINER with an empty search_path and executable by service_role
-- only (the Worker's server secret). anon and authenticated can neither read
-- nor call anything.
--
-- No BEGIN/COMMIT: applied by the reviewed single-transaction apply and
-- included by the rollback-only validation. Hosted application needs the
-- owner's approval of that exact step, BEFORE the Worker that calls it is
-- deployed.

create table public.account_reauth_challenges (
  user_id uuid primary key references auth.users(id) on delete cascade,
  purpose text not null
    constraint account_reauth_challenges_purpose check (purpose = 'account_deletion'),
  method text not null
    constraint account_reauth_challenges_method check (method in ('phone', 'google', 'apple')),
  session_id uuid not null,
  nonce_hash text
    constraint account_reauth_challenges_nonce_format check (nonce_hash is null or nonce_hash ~ '^[0-9a-f]{64}$'),
  attempts integer not null default 0
    constraint account_reauth_challenges_attempts check (attempts between 0 and 5),
  issued_in_window integer not null default 0
    constraint account_reauth_challenges_issued check (issued_in_window between 0 and 5),
  window_started_at timestamptz not null default now(),
  issued_at timestamptz not null default now(),
  expires_at timestamptz not null,
  consumed_at timestamptz,
  updated_at timestamptz not null default now(),
  constraint account_reauth_challenges_apple_nonce check ((method = 'apple') = (nonce_hash is not null)),
  constraint account_reauth_challenges_lifetime check (expires_at <= issued_at + interval '10 minutes')
);
alter table public.account_reauth_challenges enable row level security;
revoke all on public.account_reauth_challenges from public, anon, authenticated, service_role;

-- Records a challenge for this account, session, purpose and method. A new
-- challenge replaces the previous one, which can no longer be used. At most
-- five per account per hour. Refuses a method the account does not have.
create function public.account_reauth_challenge_issue(
  p_user uuid,
  p_session uuid,
  p_purpose text,
  p_method text,
  p_nonce_hash text
)
returns text
language plpgsql
volatile
security definer
set search_path = ''
as $function$
declare
  v public.account_reauth_challenges%rowtype;
begin
  if p_user is null or p_session is null
     or p_purpose is distinct from 'account_deletion'
     or p_method is null or p_method not in ('phone', 'google', 'apple')
     or (p_method = 'apple') is distinct from (p_nonce_hash is not null)
     or (p_nonce_hash is not null and p_nonce_hash !~ '^[0-9a-f]{64}$') then
    raise exception using errcode = 'P0001', message = 'invalid_request';
  end if;

  if p_method = 'phone' then
    if not exists (select 1 from auth.users u
                    where u.id = p_user
                      and coalesce(u.phone, '') <> ''
                      and u.phone_confirmed_at is not null) then
      raise exception using errcode = 'P0001', message = 'not_available_for_account';
    end if;
  elsif not exists (select 1 from auth.identities i
                     where i.user_id = p_user and i.provider = p_method) then
    raise exception using errcode = 'P0001', message = 'not_available_for_account';
  end if;

  -- One row per account; concurrent requests serialize on it.
  insert into public.account_reauth_challenges
    (user_id, purpose, method, session_id, nonce_hash, attempts, issued_in_window,
     window_started_at, issued_at, expires_at, consumed_at)
  values (p_user, p_purpose, p_method, p_session, p_nonce_hash, 0, 0, now(), now(), now(), now())
  on conflict (user_id) do nothing;
  select * into v from public.account_reauth_challenges c where c.user_id = p_user for update;

  if v.window_started_at <= now() - interval '1 hour' then
    v.issued_in_window := 0;
    v.window_started_at := now();
  end if;
  if v.issued_in_window >= 5 then
    raise exception using errcode = 'P0001', message = 'too_many_requests';
  end if;

  update public.account_reauth_challenges c
     set purpose = p_purpose,
         method = p_method,
         session_id = p_session,
         nonce_hash = p_nonce_hash,
         attempts = 0,
         issued_in_window = v.issued_in_window + 1,
         window_started_at = v.window_started_at,
         issued_at = now(),
         expires_at = now() + interval '10 minutes',
         consumed_at = null,
         updated_at = now()
   where c.user_id = p_user;
  return 'issued';
end;
$function$;

-- Before the Worker checks a proof: counts one attempt on this account's
-- challenge from this session, for this purpose and method. Outcomes are
-- returned, not raised, so a closed challenge stays closed:
--   {"outcome":"ok","issued_at":...,"nonce_hash":...}
--   {"outcome":"challenge_required"}  none, used, or another session/purpose/method
--   {"outcome":"challenge_expired"}
--   {"outcome":"too_many_attempts"}   the challenge is closed as well
create function public.account_reauth_challenge_attempt(
  p_user uuid,
  p_session uuid,
  p_purpose text,
  p_method text
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $function$
declare
  v public.account_reauth_challenges%rowtype;
begin
  select * into v from public.account_reauth_challenges c where c.user_id = p_user for update;
  if not found
     or v.consumed_at is not null
     or v.session_id is distinct from p_session
     or v.purpose is distinct from p_purpose
     or v.method is distinct from p_method then
    return jsonb_build_object('outcome', 'challenge_required');
  end if;
  if v.expires_at <= now() then
    return jsonb_build_object('outcome', 'challenge_expired');
  end if;
  if v.attempts >= 5 then
    update public.account_reauth_challenges c
       set expires_at = least(c.expires_at, now()), updated_at = now()
     where c.user_id = p_user;
    return jsonb_build_object('outcome', 'too_many_attempts');
  end if;
  update public.account_reauth_challenges c
     set attempts = c.attempts + 1, updated_at = now()
   where c.user_id = p_user;
  return jsonb_build_object(
    'outcome', 'ok',
    'issued_at', v.issued_at,
    'nonce_hash', v.nonce_hash
  );
end;
$function$;

-- After the proof was accepted: uses the challenge up. True exactly once per
-- issued challenge, and only for the same session, purpose and method.
create function public.account_reauth_challenge_consume(
  p_user uuid,
  p_session uuid,
  p_purpose text,
  p_method text
)
returns boolean
language plpgsql
volatile
security definer
set search_path = ''
as $function$
begin
  update public.account_reauth_challenges c
     set consumed_at = now(), updated_at = now()
   where c.user_id = p_user
     and c.session_id = p_session
     and c.purpose = p_purpose
     and c.method = p_method
     and c.consumed_at is null
     and c.expires_at > now();
  return found;
end;
$function$;

-- Supabase Storage objects owned by an account (at most 1000 per call; the
-- Worker deletes them and calls again until none remain).
create function public.account_storage_objects(p_user uuid)
returns table (bucket_id text, object_name text)
language plpgsql
stable
security definer
set search_path = ''
as $function$
begin
  if p_user is null then
    raise exception using errcode = 'P0001', message = 'invalid_request';
  end if;
  if to_regclass('storage.objects') is null then
    return;
  end if;
  return query execute
    'select o.bucket_id::text, o.name::text
       from storage.objects o
      where (to_jsonb(o) ->> ''owner'') = $1
         or (to_jsonb(o) ->> ''owner_id'') = $1
      order by o.bucket_id, o.name
      limit 1000'
    using p_user::text;
end;
$function$;

revoke all on function public.account_reauth_challenge_issue(uuid, uuid, text, text, text) from public, anon, authenticated, service_role;
revoke all on function public.account_reauth_challenge_attempt(uuid, uuid, text, text) from public, anon, authenticated, service_role;
revoke all on function public.account_reauth_challenge_consume(uuid, uuid, text, text) from public, anon, authenticated, service_role;
revoke all on function public.account_storage_objects(uuid) from public, anon, authenticated, service_role;
grant execute on function public.account_reauth_challenge_issue(uuid, uuid, text, text, text) to service_role;
grant execute on function public.account_reauth_challenge_attempt(uuid, uuid, text, text) to service_role;
grant execute on function public.account_reauth_challenge_consume(uuid, uuid, text, text) to service_role;
grant execute on function public.account_storage_objects(uuid) to service_role;
