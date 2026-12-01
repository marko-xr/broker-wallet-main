// send-whatsapp-otp: Supabase Auth "Send SMS" hook → Meta WhatsApp Cloud API.
//
// Called by Supabase Auth only, never by the app or users. Deployed with
// verify_jwt = false (supabase/config.toml) because Supabase Auth calls hooks
// before any JWT exists; every request is authenticated here instead, by the
// Standard Webhooks signature, before anything else happens (handler.ts).
//
// Needs migration 20261201120000_whatsapp_otp_delivery_ledger (the durable
// replay ledger); without it every delivery is refused.
//
// Not deployed and not enabled. Activation is a sequence of owner-approved
// hosted steps: docs/PHONE_AUTH_WHATSAPP.md, "Hosted activation".
import { LEDGER_CLAIM_TIMEOUT_MS, LEDGER_FINISH_TIMEOUT_MS, loadConfig } from './config.ts';
import { createHandler } from './handler.ts';
import { PostgrestDeliveryLedger } from './ledger.ts';
import { createLogger } from './log.ts';

const config = await loadConfig((name) => Deno.env.get(name));
const platformFetch: typeof fetch = (input, init) => fetch(input, init);

Deno.serve(createHandler({
  config,
  ledger: config.delivery === null ? null : new PostgrestDeliveryLedger({
    supabaseUrl: config.delivery.supabaseUrl,
    serviceRoleKey: config.delivery.serviceRoleKey,
    fetch: platformFetch,
    claimTimeoutMs: LEDGER_CLAIM_TIMEOUT_MS,
    finishTimeoutMs: LEDGER_FINISH_TIMEOUT_MS,
  }),
  fetch: platformFetch,
  nowMs: () => Date.now(),
  log: createLogger(),
}));
