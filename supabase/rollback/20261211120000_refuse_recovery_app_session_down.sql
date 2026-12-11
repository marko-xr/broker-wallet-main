-- RECOVERY ONLY. Undoes 20261211120000_refuse_recovery_app_session. Run only
-- with the owner's approval, as postgres. It puts back the two function bodies
-- of 20261005175500_single_active_app_session word for word, which means a
-- password-recovery session can claim the application session again
-- (SEC-RECOVERY-CLAIM). CREATE OR REPLACE keeps each function's OID, owner and
-- grants, so the policies and the save_quotation shim that call them are not
-- touched. No table, row or grant changes; nothing needs a backup.
begin;
set local lock_timeout = '3s';

do $preflight$
begin
  if current_user <> 'postgres'
     or to_regprocedure('public.claim_current_app_session()') is null
     or to_regprocedure('public.is_current_app_session()') is null
     or position('recovery_session' in pg_get_functiondef('public.claim_current_app_session()'::regprocedure)) = 0 then
    raise exception 'refuse recovery app session recovery preflight failed: the migration is not applied';
  end if;
end;
$preflight$;

create or replace function public.is_current_app_session()
returns boolean language sql stable security definer set search_path = ''
as $function$
  select (select auth.uid()) is not null
    and (auth.jwt()->>'session_id') is not null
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

delete from supabase_migrations.schema_migrations where version = '20261211120000';

commit;
