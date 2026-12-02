-- RECOVERY ONLY. Undoes 20261202120000_account_reauthentication. Run only with
-- the owner's approval, as postgres, AFTER a Worker that no longer calls these
-- functions is deployed (or accept that Delete Account is then refused for
-- every account as "temporarily unavailable": the Worker fails closed without
-- the Storage inventory and the challenges, it never skips them).
-- The table holds only short-lived challenges (account, session, method,
-- counters, times, an Apple nonce hash): no number, code or token, and nothing
-- that needs a backup.
begin;
set local lock_timeout = '3s';

do $preflight$
begin
  if current_user <> 'postgres' or to_regclass('public.account_reauth_challenges') is null then
    raise exception 'account reauthentication recovery preflight failed: the migration is not applied';
  end if;
end;
$preflight$;

drop function if exists public.account_storage_objects(uuid);
drop function if exists public.account_reauth_challenge_consume(uuid, uuid, text, text);
drop function if exists public.account_reauth_challenge_attempt(uuid, uuid, text, text);
drop function if exists public.account_reauth_challenge_issue(uuid, uuid, text, text, text);
drop table if exists public.account_reauth_challenges;
delete from supabase_migrations.schema_migrations where version = '20261202120000';

commit;
