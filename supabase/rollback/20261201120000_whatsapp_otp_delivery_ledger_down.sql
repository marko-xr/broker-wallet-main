-- RECOVERY ONLY. Undoes 20261201120000_whatsapp_otp_delivery_ledger. Run only
-- with the owner's approval, as postgres, AFTER the Send SMS hook is disabled
-- (or WHATSAPP_OTP_ENABLED is unset): without the ledger the Edge Function
-- refuses every delivery, it never falls back to memory.
-- The table holds only HMAC keys, states and times (no code, number or
-- account id), so dropping it loses nothing that needs a backup.
begin;
set local lock_timeout = '3s';

do $preflight$
begin
  if current_user <> 'postgres' or to_regclass('public.whatsapp_otp_ledger') is null then
    raise exception 'whatsapp otp ledger recovery preflight failed: the migration is not applied';
  end if;
end;
$preflight$;

drop function if exists public.finish_whatsapp_otp_send(text, text);
drop function if exists public.claim_whatsapp_otp_send(text, text);
drop table if exists public.whatsapp_otp_ledger;
delete from supabase_migrations.schema_migrations where version = '20261201120000';

commit;
