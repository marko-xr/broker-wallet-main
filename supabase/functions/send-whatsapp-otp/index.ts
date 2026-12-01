// send-whatsapp-otp: Supabase Auth "Send SMS" hook → Meta WhatsApp Cloud API.
//
// Called by Supabase Auth only, never by the app or users. Deployed with
// verify_jwt = false (supabase/config.toml) because Supabase Auth calls hooks
// before any JWT exists; every request is authenticated here instead, by the
// Standard Webhooks signature, before anything else happens (handler.ts).
//
// Not deployed and not enabled. Activation is a sequence of owner-approved
// hosted steps: docs/PHONE_AUTH_WHATSAPP.md, "Hosted activation".
import { loadConfig } from './config.ts';
import { createHandler } from './handler.ts';
import { MemoryDeliveryLedger } from './ledger.ts';
import { createLogger } from './log.ts';

const config = await loadConfig((name) => Deno.env.get(name));

Deno.serve(createHandler({
  config,
  ledger: new MemoryDeliveryLedger(),
  fetch: (input, init) => fetch(input, init),
  nowMs: () => Date.now(),
  log: createLogger(),
}));
