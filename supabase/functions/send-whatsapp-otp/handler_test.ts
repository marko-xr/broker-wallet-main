// deno test --no-config supabase/functions/send-whatsapp-otp/
//
// Runs the real handler with injected fakes: a signed Supabase Auth hook
// request, a fake Meta Graph API, a ledger with the migration's semantics
// (TestLedger) and a fixed clock. The ledger's real SQL runs in
// ledger_pg_test.ts. No network, no real secrets, no message is ever sent.
import { assert, assertEquals, assertMatch, assertNotEquals, assertRejects } from 'jsr:@std/assert@1';
import { loadConfig } from './config.ts';
import { HookMessage, MAX_BODY_BYTES } from './handler.ts';
import { LedgerError, ledgerKeys, PostgrestDeliveryLedger } from './ledger.ts';
import {
  BASE_ENV,
  Harness,
  hookBody,
  hookError,
  type MetaReply,
  NEW_PHONE,
  NOW,
  OTHER_SECRET,
  otherBytes,
  OTP,
  PHONE,
  SECRET,
  secretBytes,
  SERVICE_KEY,
  sign,
  TestLedger,
  TOKEN,
  UID,
} from './test_support.ts';

// ---------------------------------------------------------------- delivery

Deno.test('D1 a signed sign-in code goes to the account number through the template', async () => {
  const h = await Harness.start();
  const r = await h.send(hookBody());
  assertEquals(r.status, 200);
  assertEquals(r.json, {});
  assertEquals(h.calls.length, 1);
  const call = h.calls[0];
  assertEquals(call.url, 'https://graph.facebook.com/v27.0/123456789012345/messages');
  assertEquals(call.headers.get('authorization'), `Bearer ${TOKEN}`);
  assertEquals(call.body, {
    messaging_product: 'whatsapp',
    recipient_type: 'individual',
    to: PHONE,
    type: 'template',
    template: {
      name: 'broker_wallet_login_code',
      language: { code: 'ar' },
      components: [
        { type: 'body', parameters: [{ type: 'text', text: OTP }] },
        { type: 'button', sub_type: 'url', index: '0', parameters: [{ type: 'text', text: OTP }] },
      ],
    },
  });
  assertEquals(h.lastLog()['outcome'], 'submitted');
  assertEquals(h.lastLog()['meta_status'], 'accepted');
  h.assertLogsClean();
});

Deno.test('D2 the account language picks an approved template language, else the default', async () => {
  const h = await Harness.start();
  await h.send(hookBody({ metadata: { preferred_language: 'en-US' } }));
  await h.send(hookBody({ otp: '111222', metadata: { preferred_language: 'fr' } }));
  await h.send(hookBody({ otp: '333444', metadata: { preferred_language: 'ar_AE' } }));
  await h.send(hookBody({ otp: '555666', metadata: { preferred_language: '<script>' } }));
  const languages = h.calls.map((c) => ((c.body.template as Record<string, unknown>).language as Record<string, string>).code);
  assertEquals(languages, ['en', 'ar', 'ar', 'ar']);
  const env = { ...BASE_ENV, WHATSAPP_OTP_DEFAULT_LANGUAGE: 'en', WHATSAPP_OTP_TEMPLATE_LANGUAGES: 'en,ar' };
  const e = await Harness.start({ env });
  await e.send(hookBody());
  assertEquals(((e.calls[0].body.template as Record<string, unknown>).language as Record<string, string>).code, 'en');
});

Deno.test('D3 a sign-up (unconfirmed number) and a "+"-form number are delivered', async () => {
  const h = await Harness.start();
  assertEquals((await h.send(hookBody({ phone: `+${PHONE}`, smsPhone: `+${PHONE}` }))).status, 200);
  assertEquals(h.calls[0].body.to, PHONE);
});

Deno.test('D4 held_for_quality_assessment and a response without status are submissions', async () => {
  const h = await Harness.start();
  h.reply = { status: 200, body: { messages: [{ id: 'wamid.A', message_status: 'held_for_quality_assessment' }] } };
  assertEquals((await h.send(hookBody())).json, {});
  h.reply = { status: 200, body: { messages: [{ id: 'wamid.B' }] } };
  assertEquals((await h.send(hookBody({ otp: '900100' }))).json, {});
  assertEquals(h.lastLog()['meta_status'], 'unspecified');
});

// ------------------------------------------------------------ phone change

Deno.test('P1 a phone change is refused by default (Model X) and nothing is sent', async () => {
  const h = await Harness.start();
  const r = await h.send(hookBody({ newPhone: NEW_PHONE, smsPhone: NEW_PHONE }));
  assertEquals(hookError(r.json), { http_code: 403, message: HookMessage.phoneChangeNotAllowed });
  assertEquals(h.calls.length, 0);
  assertEquals(h.lastLog()['kind'], 'phone_change');
  h.assertLogsClean();
});

Deno.test('P2 with phone changes allowed the code goes to the NEW number only', async () => {
  const h = await Harness.start({ env: { ...BASE_ENV, WHATSAPP_OTP_PHONE_CHANGE: 'deliver' } });
  const r = await h.send(hookBody({ newPhone: NEW_PHONE, smsPhone: NEW_PHONE }));
  assertEquals(r.json, {});
  assertEquals(h.calls.length, 1);
  assertEquals(h.calls[0].body.to, NEW_PHONE);
});

Deno.test('P3 a sign-in with a stale pending change still goes to the current number', async () => {
  const h = await Harness.start();
  const r = await h.send(hookBody({ newPhone: NEW_PHONE, smsPhone: PHONE }));
  assertEquals(r.json, {});
  assertEquals(h.calls[0].body.to, PHONE);
});

Deno.test('P4 without sms.phone a pending change makes the destination ambiguous: refused', async () => {
  const h = await Harness.start({ env: { ...BASE_ENV, WHATSAPP_OTP_PHONE_CHANGE: 'deliver' } });
  const r = await h.send(hookBody({ newPhone: NEW_PHONE, smsPhone: null }));
  assertEquals(r.status, 400);
  assertEquals(h.calls.length, 0);
  assertEquals(h.lastLog()['reason'], 'payload_destination_ambiguous');
  // Without a pending change the account number is the only candidate.
  const ok = await h.send(hookBody({ smsPhone: null }));
  assertEquals(ok.json, {});
  assertEquals(h.calls[0].body.to, PHONE);
});

Deno.test('P5 a destination that is neither the account number nor its pending number is refused', async () => {
  const h = await Harness.start({ env: { ...BASE_ENV, WHATSAPP_OTP_PHONE_CHANGE: 'deliver' } });
  const r = await h.send(hookBody({ smsPhone: '971500000001' }));
  assertEquals(r.status, 400);
  assertEquals(h.lastLog()['reason'], 'payload_destination_mismatch');
  assertEquals(h.calls.length, 0);
});

// ------------------------------------------------------------------ policy

Deno.test('Y1 only UAE mobile numbers by default', async () => {
  const h = await Harness.start();
  // A UK mobile, a UAE landline, and a UAE "mobile" with one digit too many.
  for (const phone of ['447700900123', '97142345678', '9715012345678']) {
    const r = await h.send(hookBody({ phone, smsPhone: phone }));
    assertEquals(hookError(r.json), { http_code: 403, message: HookMessage.destinationNotAllowed }, phone);
    assertEquals(h.lastLog()['reason'], 'outside_allowed_prefixes');
  }
  assertEquals(h.calls.length, 0);
  h.assertLogsClean();
});

Deno.test('Y2 an allowlist limits delivery to the listed numbers', async () => {
  const h = await Harness.start({ env: { ...BASE_ENV, WHATSAPP_OTP_DESTINATION_ALLOWLIST: `+${NEW_PHONE}, +971501111111` } });
  const refused = await h.send(hookBody());
  assertEquals(hookError(refused.json), { http_code: 403, message: HookMessage.destinationNotAllowed });
  assertEquals(h.lastLog()['reason'], 'not_in_allowlist');
  const ok = await h.send(hookBody({ phone: NEW_PHONE, smsPhone: NEW_PHONE }));
  assertEquals(ok.json, {});
  assertEquals(h.calls.length, 1);
});

// ---------------------------------------------------------- authentication

Deno.test('S1 a wrong secret, a tampered body or a missing header is refused before anything else', async () => {
  const h = await Harness.start();
  assertEquals((await h.send(hookBody(), { secret: otherBytes })).status, 401);
  const body = hookBody();
  const id = 'msg_tamper';
  const ts = Math.floor(NOW / 1000);
  const signature = await sign(secretBytes, id, ts, new TextEncoder().encode(body));
  const tampered = body.replace(PHONE, '971509999999').replace(PHONE, '971509999999');
  assertEquals((await h.send(tampered, { id, ts, signature })).status, 401);
  assertEquals((await h.send(body, { signature: 'v1,' })).status, 401);
  assertEquals((await h.send(body, { signature: 'nonsense' })).status, 401);
  assertEquals((await h.send(body, { signature: 'v1a,AAAA' })).status, 401);
  assertEquals((await h.send(body, { id: 'bad id with spaces' })).status, 401);
  assertEquals(h.calls.length, 0);
  h.assertLogsClean();
});

Deno.test('S2 timestamps outside the 5-minute window are refused', async () => {
  const h = await Harness.start();
  const now = Math.floor(NOW / 1000);
  assertEquals((await h.send(hookBody(), { ts: now - 301 })).status, 401);
  assertEquals(h.lastLog()['reason'], 'signature_timestamp_too_old');
  assertEquals((await h.send(hookBody(), { ts: now + 301 })).status, 401);
  assertEquals(h.lastLog()['reason'], 'signature_timestamp_in_future');
  assertEquals((await h.send(hookBody({ otp: '700001' }), { ts: now - 299 })).status, 200);
  assertEquals(h.calls.length, 1);
});

Deno.test('S3 the Supabase ", " joined list and rotated secrets are accepted', async () => {
  const h = await Harness.start({ env: { ...BASE_ENV, SEND_SMS_HOOK_SECRETS: `${OTHER_SECRET}|${SECRET}` } });
  const body = hookBody();
  const id = 'msg_rotate';
  const ts = Math.floor(NOW / 1000);
  const bytes = new TextEncoder().encode(body);
  const good = await sign(secretBytes, id, ts, bytes);
  const stale = await sign(crypto.getRandomValues(new Uint8Array(32)), id, ts, bytes);
  assertEquals((await h.send(body, { id, ts, signature: `${stale}, ${good}` })).status, 200);
  const h2 = await Harness.start();
  assertEquals((await h2.send(hookBody(), { secret: otherBytes })).status, 401);
});

Deno.test('S4 a replayed signed request is refused and sends nothing twice', async () => {
  const h = await Harness.start();
  const body = hookBody();
  const id = 'msg_replay';
  const ts = Math.floor(NOW / 1000);
  const signature = await sign(secretBytes, id, ts, new TextEncoder().encode(body));
  assertEquals((await h.send(body, { id, ts, signature })).status, 200);
  const replay = await h.send(body, { id, ts, signature });
  assertEquals(replay.status, 409);
  assertEquals(h.lastLog()['reason'], 'replayed_webhook_id');
  assertEquals(h.calls.length, 1);
});

Deno.test('S5 a Supabase Auth retry (new webhook id, same code) never sends a second message', async () => {
  const h = await Harness.start();
  const body = hookBody();
  assertEquals((await h.send(body)).status, 200);
  const retry = await h.send(body);
  assertEquals(retry.status, 200);
  assertEquals(retry.json, {}, 'already accepted by Meta: the retry succeeds without sending');
  assertEquals(h.lastLog()['outcome'], 'duplicate_suppressed');
  assertEquals(h.calls.length, 1);
  // A new code for the same account is a new message.
  assertEquals((await h.send(hookBody({ otp: '654321' }))).status, 200);
  assertEquals(h.calls.length, 2);
});

Deno.test('S6 not POST, an oversized body and a malformed payload are refused', async () => {
  const h = await Harness.start();
  assertEquals((await h.send('', { method: 'GET' })).status, 405);
  const big = JSON.stringify({ pad: 'x'.repeat(MAX_BODY_BYTES) });
  assertEquals((await h.send(big)).status, 413);
  for (const body of [
    'not json',
    '[]',
    JSON.stringify({ sms: { otp: OTP, phone: PHONE } }),
    JSON.stringify({ user: { id: 'not-a-uuid', phone: PHONE }, sms: { otp: OTP, phone: PHONE } }),
    hookBody({ otp: '12345' }),
    hookBody({ otp: '12a456' }),
    hookBody({ smsPhone: 'abc' }),
    hookBody({ phone: null, smsPhone: null }),
  ]) {
    assertEquals((await h.send(body)).status, 400, body.slice(0, 60));
  }
  assertEquals(h.calls.length, 0);
  h.assertLogsClean();
});

// ----------------------------------------------------------- configuration

Deno.test('C1 switched off or incomplete configuration sends nothing and says unavailable', async () => {
  for (const env of [
    { ...BASE_ENV, WHATSAPP_OTP_ENABLED: undefined },
    { ...BASE_ENV, WHATSAPP_OTP_ENABLED: 'yes' },
    // The durable ledger is required; there is no in-memory fallback.
    { ...BASE_ENV, WHATSAPP_OTP_LEDGER_KEY: undefined },
    { ...BASE_ENV, WHATSAPP_OTP_LEDGER_KEY: btoa('only sixteen bytes') },
    { ...BASE_ENV, WHATSAPP_OTP_LEDGER_KEY: 'not base64!' },
    { ...BASE_ENV, SUPABASE_URL: undefined },
    { ...BASE_ENV, SUPABASE_URL: 'https://user:pw@example.test' },
    { ...BASE_ENV, SUPABASE_SERVICE_ROLE_KEY: undefined },
    { ...BASE_ENV, WHATSAPP_OTP_REPLAY_STORE: 'memory-acknowledged', WHATSAPP_OTP_LEDGER_KEY: undefined },
    { ...BASE_ENV, WHATSAPP_OTP_META_TIMEOUT_MS: '3500' },
    { ...BASE_ENV, WHATSAPP_ACCESS_TOKEN: undefined },
    { ...BASE_ENV, WHATSAPP_PHONE_NUMBER_ID: '12/../34' },
    { ...BASE_ENV, WHATSAPP_GRAPH_API_VERSION: '27' },
    { ...BASE_ENV, WHATSAPP_OTP_TEMPLATE_NAME: 'Bad Name' },
    { ...BASE_ENV, WHATSAPP_OTP_TEMPLATE_LANGUAGES: 'ar,ar' },
    { ...BASE_ENV, WHATSAPP_OTP_DEFAULT_LANGUAGE: 'fr' },
    { ...BASE_ENV, WHATSAPP_OTP_ALLOWED_PREFIXES: '971' },
    { ...BASE_ENV, WHATSAPP_OTP_DESTINATION_ALLOWLIST: 'not-a-number' },
    { ...BASE_ENV, WHATSAPP_OTP_PHONE_CHANGE: 'maybe' },
    { ...BASE_ENV, WHATSAPP_OTP_META_TIMEOUT_MS: '9000' },
  ]) {
    const h = await Harness.start({ env });
    const r = await h.send(hookBody());
    assertEquals(hookError(r.json), { http_code: 422, message: HookMessage.unavailable }, JSON.stringify(Object.keys(env)));
    assertEquals(h.calls.length, 0);
    assertEquals(h.lastLog()['reason'], 'not_configured');
    h.assertLogsClean();
  }
});

Deno.test('C2 without a valid hook secret nothing can be authenticated', async () => {
  for (const secret of [undefined, 'whsec_abc', 'v1,whsec_', 'v1,whsec_c2hvcnQ=', `${SECRET}|garbage`]) {
    const h = await Harness.start({ env: { ...BASE_ENV, SEND_SMS_HOOK_SECRETS: secret } });
    const r = await h.send(hookBody());
    assertEquals(r.status, 500, String(secret));
    assertEquals(h.calls.length, 0);
  }
});

// -------------------------------------------------------------------- Meta

Deno.test('M1 Meta refusals become fixed hook errors; nothing is retried', async () => {
  const cases: [number, number, { http_code: number; message: string }][] = [
    [400, 132001, { http_code: 422, message: HookMessage.unavailable }], // template missing
    [400, 132000, { http_code: 422, message: HookMessage.unavailable }], // parameter count
    [401, 190, { http_code: 422, message: HookMessage.unavailable }], // token expired
    [403, 10, { http_code: 422, message: HookMessage.unavailable }], // permission
    [400, 131042, { http_code: 422, message: HookMessage.unavailable }], // billing
    [400, 131026, { http_code: 422, message: HookMessage.recipientUnavailable }],
    [429, 130429, { http_code: 429, message: HookMessage.rateLimited }],
    [400, 131056, { http_code: 429, message: HookMessage.rateLimited }],
    [400, 80007, { http_code: 429, message: HookMessage.rateLimited }],
    [400, 999999, { http_code: 422, message: HookMessage.unavailable }],
  ];
  for (const [status, code, expected] of cases) {
    const h = await Harness.start();
    h.reply = { status, body: { error: { message: `Recipient ${PHONE} code ${OTP}`, type: 'OAuthException', code, fbtrace_id: 'Axyz' } } };
    const r = await h.send(hookBody());
    assertEquals(hookError(r.json), expected, String(code));
    assertEquals(h.calls.length, 1);
    assertEquals(h.lastLog()['outcome'], 'meta_rejected');
    assertEquals(h.lastLog()['meta_code'], code);
    h.assertLogsClean();
    // A definite refusal sent nothing: the same code may be tried again.
    h.reply = { status: 200, body: { messages: [{ id: 'wamid.ok' }] } };
    assertEquals((await h.send(hookBody())).json, {});
    assertEquals(h.calls.length, 2);
  }
});

Deno.test('M2 timeout, network failure, 5xx, unreadable 2xx and paused are ambiguous and never resent', async () => {
  const replies: [MetaReply, string][] = [
    ['timeout', 'timeout'],
    ['network', 'network'],
    [{ status: 500, body: { error: { code: 131000 } } }, 'server_error'],
    [{ status: 503, body: {} }, 'server_error'],
    [{ raw: '<html>', status: 200 }, 'unreadable_response'],
    [{ status: 200, body: { messages: [] } }, 'unreadable_response'],
    [{ status: 200, body: { messages: [{ id: 'wamid.P', message_status: 'paused' }] } }, 'delivery_paused'],
  ];
  for (const [reply, reason] of replies) {
    const h = await Harness.start({ env: { ...BASE_ENV, WHATSAPP_OTP_META_TIMEOUT_MS: '1000' } });
    h.reply = reply;
    const r = await h.send(hookBody());
    assertEquals(hookError(r.json), { http_code: 422, message: HookMessage.unavailable }, reason);
    assertEquals(h.lastLog()['outcome'], 'meta_ambiguous');
    assertEquals(h.lastLog()['reason'], reason);
    // The same code is never sent again, even once Meta works.
    h.reply = { status: 200, body: { messages: [{ id: 'wamid.ok' }] } };
    const retry = await h.send(hookBody());
    assertEquals(hookError(retry.json), { http_code: 422, message: HookMessage.unavailable }, reason);
    assertEquals(h.lastLog()['reason'], 'send_in_doubt');
    assertEquals(h.calls.length, 1, reason);
    h.assertLogsClean();
  }
});

Deno.test('M3 the timeout bounds the Meta call within Supabase Auth\'s 5-second budget', async () => {
  const h = await Harness.start({ env: { ...BASE_ENV, WHATSAPP_OTP_META_TIMEOUT_MS: '1000' } });
  h.reply = 'timeout';
  const started = performance.now();
  await h.send(hookBody());
  const elapsed = performance.now() - started;
  assert(elapsed >= 900 && elapsed < 3000, `elapsed ${elapsed}`);
});

Deno.test('L1 every log line is one JSON object with fixed fields and no private values', async () => {
  const h = await Harness.start();
  await h.send(hookBody());
  await h.send(hookBody({ phone: '447700900123', smsPhone: '447700900123' }));
  h.reply = { status: 400, body: { error: { code: 131026, message: `+${PHONE}` } } };
  await h.send(hookBody({ otp: '246810' }));
  for (const line of h.lines) {
    const parsed = JSON.parse(line);
    assertEquals(parsed.fn, 'send-whatsapp-otp');
    assertMatch(String(parsed.user_ref ?? 'abcdefghjk'), /^[a-z]{10}$/);
  }
  h.assertLogsClean();
});

// ------------------------------------------------------------ durable ledger

Deno.test('R1 concurrent requests carrying the same code send one message', async () => {
  const h = await Harness.start();
  h.metaDelayMs = 30;
  const body = hookBody();
  const results = await Promise.all(Array.from({ length: 10 }, () => h.send(body)));
  assertEquals(h.calls.length, 1);
  assertEquals(results.filter((r) => r.status === 200 && hookError(r.json) === null).length, 1);
  for (const r of results.filter((r) => hookError(r.json) !== null)) {
    assertEquals(hookError(r.json), { http_code: 422, message: HookMessage.unavailable });
  }
  assertEquals(h.lines.filter((l) => l.includes('send_in_doubt')).length, 9);
  h.assertLogsClean();
});

Deno.test('R2 a restarted function (same ledger) refuses the replay and does not resend', async () => {
  const first = await Harness.start();
  const body = hookBody();
  const id = 'msg_restart';
  const ts = Math.floor(NOW / 1000);
  const signature = await sign(secretBytes, id, ts, new TextEncoder().encode(body));
  assertEquals((await first.send(body, { id, ts, signature })).status, 200);
  // A new isolate: new handler, new Meta fake, the same durable ledger.
  const second = await Harness.start({ ledger: () => first.ledger });
  assertEquals((await second.send(body, { id, ts, signature })).status, 409);
  assertEquals(second.lastLog()['reason'], 'replayed_webhook_id');
  const retry = await second.send(body);
  assertEquals(retry.json, {});
  assertEquals(second.lastLog()['outcome'], 'duplicate_suppressed');
  assertEquals(second.calls.length, 0);
});

Deno.test('R3 a ledger that cannot answer means no message, never a fallback', async () => {
  const h = await Harness.start();
  (h.ledger as TestLedger).failClaim = true;
  const r = await h.send(hookBody());
  assertEquals(hookError(r.json), { http_code: 422, message: HookMessage.unavailable });
  assertEquals(h.calls.length, 0);
  assertEquals(h.lastLog()['reason'], 'ledger_unavailable');
  h.assertLogsClean();
});

Deno.test('R4 a failed outcome record keeps the answer and never allows a resend', async () => {
  const h = await Harness.start();
  (h.ledger as TestLedger).failFinish = true;
  const body = hookBody();
  assertEquals((await h.send(body)).json, {}, 'Meta accepted: the code was submitted');
  assertEquals(h.lastLog()['problems'], 'ledger_finish_failed');
  (h.ledger as TestLedger).failFinish = false;
  const retry = await h.send(body);
  assertEquals(hookError(retry.json), { http_code: 422, message: HookMessage.unavailable });
  assertEquals(h.lastLog()['reason'], 'send_in_doubt', 'the unfinished claim stays in doubt');
  assertEquals(h.calls.length, 1);
});

Deno.test('R5 after the claim expires the same code may be claimed again', async () => {
  const h = await Harness.start();
  h.reply = 'network';
  const body = hookBody();
  await h.send(body);
  assertEquals(h.lastLog()['reason'], 'network');
  h.reply = { status: 200, body: { messages: [{ id: 'wamid.late' }] } };
  assertEquals(hookError((await h.send(body)).json)?.message, HookMessage.unavailable);
  h.now += 16 * 60_000;
  assertEquals((await h.send(body)).json, {});
  assertEquals(h.calls.length, 2);
});

Deno.test('R6 a definite refusal lets a retry send; a replay of that request may not', async () => {
  const h = await Harness.start();
  h.reply = { status: 400, body: { error: { code: 132001 } } };
  const body = hookBody();
  const id = 'msg_rejected';
  const ts = Math.floor(NOW / 1000);
  const signature = await sign(secretBytes, id, ts, new TextEncoder().encode(body));
  await h.send(body, { id, ts, signature });
  h.reply = { status: 200, body: { messages: [{ id: 'wamid.ok' }] } };
  assertEquals((await h.send(body, { id, ts, signature })).status, 409);
  assertEquals((await h.send(body)).json, {});
  assertEquals(h.calls.length, 2);
});

Deno.test('K1 ledger keys are keyed HMACs: fixed shape, separate, deterministic, nothing readable', async () => {
  const h = await Harness.start();
  await h.send(hookBody(), { id: 'msg_keys' });
  const { webhookKey, sendKey } = (h.ledger as TestLedger).claims[0];
  assertMatch(webhookKey, /^[0-9a-f]{64}$/);
  assertMatch(sendKey, /^[0-9a-f]{64}$/);
  assertNotEquals(webhookKey, sendKey);
  for (const key of [webhookKey, sendKey]) {
    for (const value of [OTP, PHONE, UID.replace(/-/g, ''), 'msg_keys']) assert(!key.includes(value));
  }
  const config = await loadConfig((n) => BASE_ENV[n]);
  const input = { webhookId: 'msg_keys', userId: UID, destination: `+${PHONE}`, otp: OTP };
  assertEquals(await ledgerKeys(config.delivery!.ledgerKey, input), { webhookKey, sendKey });
  const other = await loadConfig((n) =>
    n === 'WHATSAPP_OTP_LEDGER_KEY' ? btoa(String.fromCharCode(...new Uint8Array(32).fill(9))) : BASE_ENV[n]
  );
  const otherKeys = await ledgerKeys(other.delivery!.ledgerKey, input);
  assertNotEquals(otherKeys.sendKey, sendKey, 'another secret gives other keys');
  assertNotEquals((await ledgerKeys(config.delivery!.ledgerKey, { ...input, otp: '482914' })).sendKey, sendKey);
});

// ---------------------------------------------------- PostgREST ledger client

function hang(signal?: AbortSignal): Promise<Response> {
  return new Promise((_, reject) => {
    if (signal?.aborted) reject(signal.reason);
    signal?.addEventListener('abort', () => reject(signal.reason));
  });
}

function rpcFake(
  reply: (name: string, body: Record<string, string>, signal?: AbortSignal) => Response | Promise<Response>,
) {
  const calls: { url: string; init: RequestInit }[] = [];
  const fetchImpl = (async (input: string | URL | Request, init?: RequestInit) => {
    const url = String(input);
    calls.push({ url, init: init! });
    const name = url.split('/rpc/')[1];
    return await reply(name, JSON.parse(String(init?.body)), init?.signal ?? undefined);
  }) as typeof fetch;
  const ledger = new PostgrestDeliveryLedger({
    supabaseUrl: 'https://ledger.test/',
    serviceRoleKey: SERVICE_KEY,
    fetch: fetchImpl,
    claimTimeoutMs: 200,
    finishTimeoutMs: 200,
  });
  return { ledger, calls };
}

const W = 'a'.repeat(64);
const S = 'b'.repeat(64);

Deno.test('A1 the client calls the two functions as service_role with the exact arguments', async () => {
  const { ledger, calls } = rpcFake((name) =>
    new Response(JSON.stringify(name === 'claim_whatsapp_otp_send' ? 'claimed' : true), { status: 200 })
  );
  assertEquals(await ledger.claim(W, S), 'claimed');
  assertEquals(await ledger.finish(S, 'unknown'), true);
  assertEquals(calls.map((c) => c.url), [
    'https://ledger.test/rest/v1/rpc/claim_whatsapp_otp_send',
    'https://ledger.test/rest/v1/rpc/finish_whatsapp_otp_send',
  ]);
  const headers = new Headers(calls[0].init.headers);
  assertEquals(headers.get('apikey'), SERVICE_KEY);
  assertEquals(headers.get('authorization'), `Bearer ${SERVICE_KEY}`);
  assertEquals(calls[0].init.method, 'POST');
  assertEquals(calls[0].init.redirect, 'error');
  assertEquals(JSON.parse(String(calls[0].init.body)), { p_webhook_key: W, p_send_key: S });
  assertEquals(JSON.parse(String(calls[1].init.body)), { p_send_key: S, p_outcome: 'unknown' });
});

Deno.test('A2 every outcome the database can return is passed through', async () => {
  for (const outcome of ['claimed', 'replayed_webhook', 'already_sent', 'in_doubt']) {
    const { ledger } = rpcFake(() => new Response(JSON.stringify(outcome), { status: 200 }));
    assertEquals(await ledger.claim(W, S), outcome);
  }
});

Deno.test('A3 errors, odd answers and timeouts throw, without echoing the response', async () => {
  const cases: [string, (signal?: AbortSignal) => Response | Promise<Response>][] = [
    ['http_500', () => new Response(JSON.stringify({ message: `key ${S}` }), { status: 500 })],
    ['http_401', () => new Response('{}', { status: 401 })],
    ['http_404', () => new Response('{"code":"PGRST202"}', { status: 404 })],
    ['unexpected', () => new Response(JSON.stringify('sent'), { status: 200 })],
    ['unexpected', () => new Response(JSON.stringify(null), { status: 200 })],
    ['unreadable', () => new Response('<html>', { status: 200 })],
    ['unreachable', () => Promise.reject(new TypeError('connection refused'))],
    ['unreachable', (signal?: AbortSignal) => hang(signal)],
  ];
  for (const [label, reply] of cases) {
    const { ledger } = rpcFake((_name, _body, signal) => reply(signal));
    const error = await assertRejects(() => ledger.claim(W, S), LedgerError);
    assert(error.message.includes(label), `${label}: ${error.message}`);
    assert(!error.message.includes(S));
  }
  const { ledger } = rpcFake(() => new Response(JSON.stringify('yes'), { status: 200 }));
  await assertRejects(() => ledger.finish(S, 'accepted'), LedgerError);
});

Deno.test('A4 a hung database is cut off within the claim timeout', async () => {
  const { ledger } = rpcFake((_name, _body, signal) => hang(signal));
  const started = performance.now();
  await assertRejects(() => ledger.claim(W, S), LedgerError);
  assert(performance.now() - started < 1000);
});
