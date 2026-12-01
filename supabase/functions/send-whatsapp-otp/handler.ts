// send-whatsapp-otp: Supabase Auth "Send SMS" hook that delivers the code
// Supabase Auth generated through a Meta WhatsApp authentication template.
//
// This function never generates, stores, verifies or logs a code, never
// issues a session and never talks to Supabase Auth: it receives one signed
// request, decides whether that code may go to that number, and forwards it.
//
// Order (fail closed at every step):
//   1. POST only, body at most 32 KB.
//   2. Standard Webhooks signature, id and timestamp (5-minute window).
//   3. Configuration complete and WHATSAPP_OTP_ENABLED=true.
//   4. Payload schema; the destination is `sms.phone`, which must be the
//      account's number or its pending new number.
//   5. Delivery policy: allowed prefixes (UAE mobile by default), optional
//      allowlist, phone changes refused unless explicitly allowed.
//   6. Durable ledger claim, one database transaction (ledger.ts): the
//      webhook id is processed once (replay) and the (account, number, code)
//      is sent at most once (a Supabase Auth retry has a new webhook id).
//      A ledger that cannot answer means no send.
//   7. Meta accepts → 200 {} (Supabase Auth then stores the code's hash).
//      Anything else → a hook error, so Supabase Auth stores nothing and the
//      app shows a delivery failure. The outcome is recorded in the ledger;
//      an ambiguous one is never sent again.
//
// Errors for Supabase Auth use the hook error shape with HTTP 200:
//   {"error":{"http_code":N,"message":"<fixed code>"}}
// Supabase Auth returns N and the message to the app. The messages are this
// project's own fixed codes (mapped in AuthFailure.fromSupabasePhoneSignIn).

import { chooseLanguage, type LoadedConfig } from './config.ts';
import { type DeliveryLedger, type FinishOutcome, ledgerKeys } from './ledger.ts';
import { type Logger, userRef } from './log.ts';
import { type MetaOutcome, sendTemplate } from './meta.ts';
import { parseHookPayload } from './payload.ts';
import { destinationRefusal, logCountry } from './phone.ts';
import { verifyWebhook } from './webhook.ts';

export const MAX_BODY_BYTES = 32 * 1024;

export const HookMessage = {
  unavailable: 'whatsapp_delivery_unavailable',
  recipientUnavailable: 'whatsapp_recipient_unavailable',
  rateLimited: 'whatsapp_rate_limited',
  destinationNotAllowed: 'whatsapp_destination_not_allowed',
  phoneChangeNotAllowed: 'whatsapp_phone_change_not_allowed',
} as const;

export interface HandlerDeps {
  config: LoadedConfig;
  /** Null only when the configuration is incomplete (then nothing is sent). */
  ledger: DeliveryLedger | null;
  fetch: typeof fetch;
  nowMs: () => number;
  log: Logger;
}

function json(status: number, body: unknown): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' },
  });
}

/** A refusal Supabase Auth passes to the app with [httpCode]. */
function hookError(httpCode: number, message: string): Response {
  return json(200, { error: { http_code: httpCode, message } });
}

async function readLimited(request: Request): Promise<Uint8Array<ArrayBuffer> | null> {
  const declared = request.headers.get('content-length');
  if (declared !== null && (!/^[0-9]{1,9}$/.test(declared) || Number(declared) > MAX_BODY_BYTES)) {
    return null;
  }
  if (request.body === null) return new Uint8Array(0);
  const reader = request.body.getReader();
  const chunks: Uint8Array[] = [];
  let total = 0;
  while (true) {
    const { done, value } = await reader.read();
    if (done) break;
    total += value.length;
    if (total > MAX_BODY_BYTES) {
      await reader.cancel();
      return null;
    }
    chunks.push(value);
  }
  const body = new Uint8Array(total);
  let offset = 0;
  for (const chunk of chunks) {
    body.set(chunk, offset);
    offset += chunk.length;
  }
  return body;
}

function outcomeResponse(outcome: MetaOutcome): Response {
  if (outcome.kind === 'rejected') {
    if (outcome.category === 'rate_limited') return hookError(429, HookMessage.rateLimited);
    if (outcome.category === 'recipient') return hookError(422, HookMessage.recipientUnavailable);
  }
  return hookError(422, HookMessage.unavailable);
}

function ledgerOutcome(outcome: MetaOutcome): FinishOutcome {
  switch (outcome.kind) {
    case 'accepted':
      return 'accepted';
    case 'rejected':
      return 'rejected';
    case 'ambiguous':
      return 'unknown';
  }
}

export function createHandler(deps: HandlerDeps): (request: Request) => Promise<Response> {
  const { config, ledger, log } = deps;

  return async (request: Request): Promise<Response> => {
    const started = deps.nowMs();
    const done = (fields: Record<string, string | number | null>) =>
      log({ event: 'send_sms_hook', duration_ms: deps.nowMs() - started, ...fields });

    if (request.method !== 'POST') {
      done({ outcome: 'refused', reason: 'method_not_allowed' });
      return json(405, { error: 'method_not_allowed' });
    }
    const body = await readLimited(request).catch(() => null);
    if (body === null) {
      done({ outcome: 'refused', reason: 'body_too_large' });
      return json(413, { error: 'payload_too_large' });
    }
    if (config.hookSecrets === null) {
      done({ outcome: 'refused', reason: 'hook_secret_invalid' });
      return json(500, { error: 'not_configured' });
    }

    const verified = await verifyWebhook({
      headers: request.headers,
      body,
      secrets: config.hookSecrets,
      nowSeconds: Math.floor(deps.nowMs() / 1000),
      toleranceSeconds: config.timestampToleranceSeconds,
    });
    if (!verified.ok) {
      done({ outcome: 'refused', reason: `signature_${verified.reason}` });
      return json(401, { error: 'unauthorized' });
    }

    const delivery = config.delivery;
    if (delivery === null || ledger === null) {
      done({ outcome: 'refused', reason: 'not_configured', problems: config.problems.join(',') });
      return hookError(422, HookMessage.unavailable);
    }

    let text: string;
    try {
      text = new TextDecoder('utf-8', { fatal: true }).decode(body);
    } catch {
      done({ outcome: 'refused', reason: 'payload_not_utf8' });
      return json(400, { error: 'invalid_payload' });
    }
    const parsed = parseHookPayload(text);
    if (!parsed.ok) {
      done({ outcome: 'refused', reason: `payload_${parsed.reason}` });
      return json(400, { error: 'invalid_payload' });
    }
    const hook = parsed.value;
    const ref = await userRef(hook.userId);
    const country = logCountry(hook.destination);

    const refusal = destinationRefusal(hook.destination, delivery.allowedPrefixes, delivery.destinationAllowlist);
    if (refusal !== null) {
      done({ outcome: 'refused', reason: refusal, kind: hook.kind, country, user_ref: ref });
      return hookError(403, HookMessage.destinationNotAllowed);
    }
    if (hook.kind === 'phone_change' && delivery.phoneChangePolicy !== 'deliver') {
      done({ outcome: 'refused', reason: 'phone_change_refused', kind: hook.kind, country, user_ref: ref });
      return hookError(403, HookMessage.phoneChangeNotAllowed);
    }

    const keys = await ledgerKeys(delivery.ledgerKey, {
      webhookId: verified.id,
      userId: hook.userId,
      destination: hook.destination,
      otp: hook.otp,
    });
    let claim;
    try {
      claim = await ledger.claim(keys.webhookKey, keys.sendKey);
    } catch {
      // No durable answer, no send. Never an in-memory fallback.
      done({ outcome: 'refused', reason: 'ledger_unavailable', kind: hook.kind, country, user_ref: ref });
      return hookError(422, HookMessage.unavailable);
    }
    switch (claim) {
      case 'replayed_webhook':
        done({ outcome: 'refused', reason: 'replayed_webhook_id', kind: hook.kind, country, user_ref: ref });
        return json(409, { error: 'replayed' });
      case 'already_sent':
        // A retry or replay of a code Meta already accepted: the first request
        // delivered it, so this one succeeds without a second message.
        done({ outcome: 'duplicate_suppressed', reason: 'already_sent', kind: hook.kind, country, user_ref: ref });
        return json(200, {});
      case 'in_doubt':
        done({ outcome: 'refused', reason: 'send_in_doubt', kind: hook.kind, country, user_ref: ref });
        return hookError(422, HookMessage.unavailable);
      case 'claimed':
        break;
    }

    const language = chooseLanguage(delivery, hook.languageHint);
    const outcome = await sendTemplate({
      graphApiVersion: delivery.graphApiVersion,
      phoneNumberId: delivery.phoneNumberId,
      accessToken: delivery.accessToken,
      templateName: delivery.templateName,
      language,
      destination: hook.destination,
      otp: hook.otp,
      timeoutMs: delivery.metaTimeoutMs,
      fetch: deps.fetch,
    });

    // Recording the outcome never changes the answer: if it fails, the claim
    // stays pending, which the ledger treats like an unknown outcome (the
    // code is never sent again), and the row expires.
    const recorded = await ledger.finish(keys.sendKey, ledgerOutcome(outcome)).catch(() => false);
    const common = {
      kind: hook.kind,
      country,
      language,
      user_ref: ref,
      problems: recorded ? null : 'ledger_finish_failed',
    };
    switch (outcome.kind) {
      case 'accepted':
        done({ ...common, outcome: 'submitted', meta_status: outcome.status });
        return json(200, {});
      case 'rejected':
        done({
          ...common,
          outcome: 'meta_rejected',
          reason: outcome.category,
          meta_http: outcome.httpStatus,
          meta_code: outcome.metaCode,
        });
        return outcomeResponse(outcome);
      case 'ambiguous':
        // Meta may have sent it; Supabase Auth stores nothing, so a late
        // message carries a code that never works.
        done({
          ...common,
          outcome: 'meta_ambiguous',
          reason: outcome.reason,
          meta_http: outcome.httpStatus,
          meta_code: outcome.metaCode,
        });
        return outcomeResponse(outcome);
    }
  };
}
