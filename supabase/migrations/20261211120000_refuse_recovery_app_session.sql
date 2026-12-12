-- SEC-RECOVERY-CLAIM, fix R1: a password-recovery session never becomes the
-- account's application session.
--
-- WHAT CHANGES
--   claim_current_app_session() refuses (42501 `recovery_session`) a caller
--   whose JWT `amr` names the method `recovery`, before it takes any lock or
--   writes any row. is_current_app_session() answers false for the same
--   caller, so every app_session_gate policy, the gated RPCs and the media
--   Worker's session check refuse it even if an active row for that session
--   already exists (for example one claimed before this migration).
--   Nothing else in either function changes: same signatures, language,
--   volatility, SECURITY DEFINER, empty search_path, owner and grants.
--   CREATE OR REPLACE keeps each function's OID, so the restrictive policies
--   and the save_quotation shim that call them are untouched.
--
-- WHY THE JWT CLAIM
--   Supabase Auth builds `amr` from the session's stored AMR claims on every
--   token it issues, refreshes included, and a refresh keeps the session id.
--   A session that began as a recovery therefore carries `recovery` for its
--   whole life. The check matches an entry that is the string "recovery" or
--   an object whose `method` is "recovery", like the Worker's
--   tokenCarriesRecoveryMethod(); the jsonpath runs in lax mode, so an odd
--   shape never raises and never hides a recovery entry.
--
-- WHAT THIS DOES NOT FIX (SEC-RECOVERY-CLAIM stays open)
--   Supabase Auth labels a session `recovery` only when a recovery LINK is
--   exchanged with PKCE, which is the app's own path. A recovery CODE
--   (POST /auth/v1/verify) and a recovery link opened without PKCE both
--   issue `amr=otp`, the same label as a phone sign-in or an emailed sign-up
--   code. The database cannot tell those apart, so such a session can still
--   claim. See docs/SEC_RECOVERY_CLAIM.md.
--
-- Deploy order: this migration needs no client or Worker change. The app
-- never claims during recovery, and the Worker already fails closed on a
-- false session check. No BEGIN/COMMIT here: the CLI runs each migration in
-- its own transaction, and the rollback-only validation includes this file
-- inside its transaction.

create or replace function public.is_current_app_session()
returns boolean language sql stable security definer set search_path = ''
as $function$
  select (select auth.uid()) is not null
    and (auth.jwt()->>'session_id') is not null
    and not coalesce(
      jsonb_path_exists(
        auth.jwt()->'amr', '$[*] ? (@ == "recovery" || @.method == "recovery")'),
      false)
    and exists (
      select 1 from public.user_active_sessions active
      join auth.sessions session on session.id = active.active_session_id
      where active.user_id = (select auth.uid())
        and active.active_session_id = (auth.jwt()->>'session_id')::uuid
        and session.user_id = active.user_id
    );
$function$;

create or replace function public.claim_current_app_session()
returns boolean language plpgsql security definer set search_path = ''
as $function$
declare
  v_user uuid := auth.uid();
  v_session uuid;
begin
  if v_user is null or nullif(auth.jwt()->>'session_id', '') is null then
    raise exception using errcode = '42501', message = 'session_missing';
  end if;
  -- A password-recovery session is never an application session. Refused
  -- before the lock and before any write, so it cannot displace the account's
  -- active device either.
  if coalesce(
       jsonb_path_exists(
         auth.jwt()->'amr', '$[*] ? (@ == "recovery" || @.method == "recovery")'),
       false) then
    raise exception using errcode = '42501', message = 'recovery_session';
  end if;
  v_session := (auth.jwt()->>'session_id')::uuid;
  -- Serialize all claims for one account. Lock order is the successful claim
  -- order; the last committed new claim owns the account.
  perform 1 from auth.users where id = v_user for update;
  if not found or not exists (
    select 1 from auth.sessions where id = v_session and user_id = v_user
  ) then
    raise exception using errcode = '42501', message = 'session_missing';
  end if;

  if exists (select 1 from public.app_session_claims where session_id = v_session) then
    if exists (
      select 1 from public.user_active_sessions
      where user_id = v_user and active_session_id = v_session
    ) then
      return true; -- Only the still-active claimant may retry.
    end if;
    raise exception using errcode = '42501', message = 'session_superseded';
  end if;

  insert into public.app_session_claims(session_id, user_id) values (v_session, v_user);
  insert into public.user_active_sessions(user_id, active_session_id)
  values (v_user, v_session)
  on conflict (user_id) do update
    set active_session_id = excluded.active_session_id,
        claimed_at = now(), updated_at = now();
  return true;
end;
$function$;
