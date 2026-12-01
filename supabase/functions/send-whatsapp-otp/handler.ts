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
//   3. The webhook id is processed once (replay).
//   4. Configuration complete and WHATSAPP_OTP_ENABLED=true.
//   5. Payload schema; the destination is `sms.phone`, which must be the
//      account's number or its pending new number.
//   6. Delivery policy: allowed prefixes (UAE mobile by default), optional
//      allowlist, phone changes refused unless explicitly allowed.
//   7. One send per (account, number, code): a Supabase Auth retry or a
//      replay of the same code never sends twice.
//   8. Meta accepts → 200 {} (Supabase Auth then stores the code's hash).
//      Anything else → a hook error, so Supabase Auth stores nothing and the
//      app shows a delivery failure.
//
// Errors for Supabase Auth use the hook error shape with HTTP 200:
//   {"error":{"http_code":N,"message":"<fixed code>"}}
// Supabase Auth returns N and the message to the app. The messages are this
// project's own fixed codes (mapped in AuthFailure.fromSupabasePhoneSignIn).

import { chooseLanguage, type LoadedConfig } from './config.ts';
import { type DeliveryLedger, sendKey } from './ledger.ts';
import { type Logger, userRef } from './log.ts';
import { type MetaOutcome, sendTemplate } from './meta.ts';
import { parseHookPayload } from './payload.ts';
import { destinationRefusal, logCountry } from './phone.ts';
import { verifyWebhook } from './webhook.ts';

export const MAX_BODY_BYTES = 32 * 1024;
const LEDGER_TTL_SECONDS = 15 * 60;

export const HookMessage = {
  unavailable: 'whatsapp_delivery_unavailable',
  recipientUnavailable: 'whatsapp_recipient_unavailable',
  rateLimited: 'whatsapp_rate_limited',
  destinationNotAllowed: 'whatsapp_destination_not_allowed',
  phoneChangeNotAllowed: 'whatsapp_phone_change_not_allowed',
} as const;

export interface HandlerDeps {
  config: LoadedConfig;
  ledger: DeliveryLedger;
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

    // Only authenticated requests reach the ledger, so it cannot be filled by
    // anyone without the hook secret.
    const firstUse = await ledger.claimWebhookId(verified.id, config.timestampToleranceSeconds * 2 + 60)
      .catch(() => 'unavailable' as const);
    if (firstUse === 'unavailable') {
      done({ outcome: 'refused', reason: 'ledger_unavailable' });
      return hookError(422, HookMessage.unavailable);
    }
    if (!firstUse) {
      done({ outcome: 'refused', reason: 'replayed_webhook_id' });
      return json(409, { error: 'replayed' });
    }

    const delivery = config.delivery;
    if (delivery === null) {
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

    const key = await sendKey(delivery.dedupKey, hook.userId, hook.destination, hook.otp);
    const claim = await ledger.claimSend(key, LEDGER_TTL_SECONDS).catch(() => 'unavailable' as const);
    if (claim === 'already_sent') {
      // A retry or replay of a code Meta already accepted: the first request
      // delivered it, so this one succeeds without a second message.
      done({ outcome: 'duplicate_suppressed', reason: 'already_sent', kind: hook.kind, country, user_ref: ref });
      return json(200, {});
    }
    if (claim !== 'claimed') {
      done({ outcome: 'refused', reason: `send_${claim}`, kind: hook.kind, country, user_ref: ref });
      return hookError(422, HookMessage.unavailable);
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

    const common = { kind: hook.kind, country, language, user_ref: ref };
    switch (outcome.kind) {
      case 'accepted':
        await ledger.finishSend(key, 'sent', LEDGER_TTL_SECONDS).catch(() => undefined);
        done({ ...common, outcome: 'submitted', meta_status: outcome.status });
        return json(200, {});
      case 'rejected':
        await ledger.releaseSend(key).catch(() => undefined);
        done({
          ...common,
          outcome: 'meta_rejected',
          reason: outcome.category,
          meta_http: outcome.httpStatus,
          meta_code: outcome.metaCode,
        });
        return outcomeResponse(outcome);
      case 'ambiguous':
        // Meta may have sent it. Never send this code again; Supabase Auth
        // stores nothing, so a late message carries a code that never works.
        await ledger.finishSend(key, 'ambiguous', LEDGER_TTL_SECONDS).catch(() => undefined);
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
