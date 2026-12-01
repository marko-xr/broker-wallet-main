-- Task 02C: durable replay and duplicate-send ledger for the Supabase Auth
-- Send SMS hook `send-whatsapp-otp` (Meta WhatsApp delivery).
--
-- Supabase Auth generates every phone code and calls the hook to deliver it.
-- The hook must never deliver the same code twice and never process the same
-- signed request twice, across Edge Function isolates and restarts:
--   * Supabase Auth retries a hook with a NEW webhook-id and the SAME payload
--     (hookshttp.go), so a retry is recognised by (account, number, code);
--   * a captured signed request replayed inside the 5-minute signature window
--     is recognised by its webhook-id.
--
-- What the table holds: only keys, states and times. Every key is an
-- HMAC-SHA256 (64 lowercase hex) that the Edge Function computes with its own
-- secret WHATSAPP_OTP_LEDGER_KEY, which the database never sees. No code, no
-- phone number, no account id, no token, no payload, so the table reveals
-- nothing without that secret, and rows expire after at most 15 minutes.
--
-- States of a send ("kind = send"):
--   pending   claimed; the Meta request is in flight (or the function died)
--   accepted  Meta accepted the message (submission, not proof of delivery)
--   rejected  Meta refused it, so nothing was sent; the same code may be
--             claimed again (a Supabase Auth retry)
--   unknown   timeout, network error, 5xx, unreadable answer or "paused":
--             Meta may have sent it, so it is never sent again
-- A pending row whose function never finished behaves like unknown: never
-- resent, and gone when it expires. Supabase Auth stores a code only after
-- the hook succeeds, so a code that was refused here never works anyway.
--
-- This is idempotency for the hook's own decisions, not exactly-once
-- delivery: the database write and the Meta request are separate systems.
--
-- Access: the table has RLS on and no privileges for anyone; two SECURITY
-- DEFINER functions are executable by service_role only (the Edge Function's
-- PostgREST call). anon and authenticated can neither read nor call anything.
--
-- Independent of every other migration (no foreign keys, no auth objects).
-- No BEGIN/COMMIT: applied by the reviewed single-transaction apply and
-- included by the rollback-only validation. Hosted application needs the
-- owner's approval of that exact step.

create table public.whatsapp_otp_ledger (
  ledger_key text primary key,
  kind text not null,
  state text not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  expires_at timestamptz not null,
  constraint whatsapp_otp_ledger_key_shape check (ledger_key ~ '^[0-9a-f]{64}$'),
  constraint whatsapp_otp_ledger_kind check (kind in ('webhook', 'send')),
  constraint whatsapp_otp_ledger_state check (
    (kind = 'webhook' and state = 'seen')
    or (kind = 'send' and state in ('pending', 'accepted', 'rejected', 'unknown'))
  ),
  constraint whatsapp_otp_ledger_lifetime check (
    expires_at > created_at and expires_at <= created_at + interval '1 hour'
  )
);
create index whatsapp_otp_ledger_expires_idx on public.whatsapp_otp_ledger (expires_at);

alter table public.whatsapp_otp_ledger enable row level security;
revoke all on public.whatsapp_otp_ledger from public, anon, authenticated, service_role;
-- No policy and no grant: only the two functions below touch the table.

-- Claims one delivery in one transaction:
--   1. the signed request (webhook key) is processed once within 11 minutes
--      (twice the 5-minute signature window, plus a margin);
--   2. the code (send key) is sent at most once within 15 minutes.
-- Returns 'claimed', 'replayed_webhook', 'already_sent' or 'in_doubt'.
-- Concurrent claims of one key serialize on the primary key: the second waits
-- for the first to commit, then sees its row and does not claim.
create function public.claim_whatsapp_otp_send(p_webhook_key text, p_send_key text)
returns text
language plpgsql
volatile
security definer
set search_path = ''
set lock_timeout = '1s'
as $function$
declare
  v_rows integer;
  v_state text;
begin
  if p_webhook_key is null or p_webhook_key !~ '^[0-9a-f]{64}$'
     or p_send_key is null or p_send_key !~ '^[0-9a-f]{64}$'
     or p_webhook_key = p_send_key then
    raise exception using errcode = '22023', message = 'whatsapp_otp_ledger_invalid_key';
  end if;

  -- Bounded housekeeping. Rows another call holds are skipped, never waited on.
  delete from public.whatsapp_otp_ledger l
   where l.ledger_key in (
     select x.ledger_key
       from public.whatsapp_otp_ledger x
      where x.expires_at < now()
      order by x.expires_at
      limit 50
      for update skip locked
   );

  insert into public.whatsapp_otp_ledger as l (ledger_key, kind, state, expires_at)
  values (p_webhook_key, 'webhook', 'seen', now() + interval '11 minutes')
  on conflict (ledger_key) do update
     set state = 'seen',
         created_at = now(),
         updated_at = now(),
         expires_at = now() + interval '11 minutes'
   where l.kind = 'webhook' and l.expires_at <= now();
  get diagnostics v_rows = row_count;
  if v_rows <> 1 then
    return 'replayed_webhook';
  end if;

  insert into public.whatsapp_otp_ledger as l (ledger_key, kind, state, expires_at)
  values (p_send_key, 'send', 'pending', now() + interval '15 minutes')
  on conflict (ledger_key) do update
     set state = 'pending',
         created_at = now(),
         updated_at = now(),
         expires_at = now() + interval '15 minutes'
   where l.kind = 'send' and (l.expires_at <= now() or l.state = 'rejected');
  get diagnostics v_rows = row_count;
  if v_rows = 1 then
    return 'claimed';
  end if;

  select l.state into v_state
    from public.whatsapp_otp_ledger l
   where l.ledger_key = p_send_key;
  return case when v_state = 'accepted' then 'already_sent' else 'in_doubt' end;
end;
$function$;
revoke all on function public.claim_whatsapp_otp_send(text, text) from public, anon, authenticated, service_role;
grant execute on function public.claim_whatsapp_otp_send(text, text) to service_role;

-- Records the Meta outcome of a claimed send: pending -> accepted, rejected
-- or unknown, once. Returns false when there is no pending claim for the key
-- (already finished, expired or never claimed). The hook finishes within
-- Supabase Auth's 5-second budget, far inside the 15-minute claim lifetime,
-- so a finish never reaches a later claim of the same key.
create function public.finish_whatsapp_otp_send(p_send_key text, p_outcome text)
returns boolean
language plpgsql
volatile
security definer
set search_path = ''
set lock_timeout = '1s'
as $function$
begin
  if p_send_key is null or p_send_key !~ '^[0-9a-f]{64}$'
     or p_outcome is null or p_outcome not in ('accepted', 'rejected', 'unknown') then
    raise exception using errcode = '22023', message = 'whatsapp_otp_ledger_invalid_finish';
  end if;
  update public.whatsapp_otp_ledger l
     set state = p_outcome,
         updated_at = now()
   where l.ledger_key = p_send_key
     and l.kind = 'send'
     and l.state = 'pending'
     and l.expires_at > now();
  return found;
end;
$function$;
revoke all on function public.finish_whatsapp_otp_send(text, text) from public, anon, authenticated, service_role;
grant execute on function public.finish_whatsapp_otp_send(text, text) to service_role;
