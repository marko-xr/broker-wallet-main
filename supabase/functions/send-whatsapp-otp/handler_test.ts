// deno test --no-config --allow-env supabase/functions/send-whatsapp-otp/
//
// Runs the real handler with injected fakes: a signed Supabase Auth hook
// request, a fake Meta Graph API, an in-memory ledger and a fixed clock. No
// network, no real secrets, no message is ever sent.
import { assert, assertEquals, assertFalse, assertMatch } from 'jsr:@std/assert@1';
import { loadConfig } from './config.ts';
import { createHandler, HookMessage, MAX_BODY_BYTES } from './handler.ts';
import { MemoryDeliveryLedger } from './ledger.ts';
import { createLogger } from './log.ts';

const UID = '0f8fad5b-d9cb-469f-a165-70867728950e';
const PHONE = '971501234567'; // Supabase Auth's stored form
const NEW_PHONE = '971559876543';
const OTP = '482913';
const TOKEN = 'EAAG-test-token-not-real-0123456789abcdef';
const NOW = 1_764_600_000_000;

const secretBytes = crypto.getRandomValues(new Uint8Array(32));
const SECRET = `v1,whsec_${btoa(String.fromCharCode(...secretBytes))}`;
const otherBytes = crypto.getRandomValues(new Uint8Array(32));
const OTHER_SECRET = `v1,whsec_${btoa(String.fromCharCode(...otherBytes))}`;

const BASE_ENV: Record<string, string> = {
  SEND_SMS_HOOK_SECRETS: SECRET,
  WHATSAPP_ACCESS_TOKEN: TOKEN,
  WHATSAPP_PHONE_NUMBER_ID: '123456789012345',
  WHATSAPP_OTP_TEMPLATE_NAME: 'broker_wallet_login_code',
  WHATSAPP_OTP_TEMPLATE_LANGUAGES: 'ar,en',
  WHATSAPP_OTP_DEFAULT_LANGUAGE: 'ar',
  WHATSAPP_OTP_ENABLED: 'true',
  WHATSAPP_OTP_REPLAY_STORE: 'memory-acknowledged',
};

async function sign(secret: Uint8Array<ArrayBuffer>, id: string, ts: number, body: Uint8Array<ArrayBuffer>): Promise<string> {
  const key = await crypto.subtle.importKey('raw', secret, { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
  const prefix = new TextEncoder().encode(`${id}.${ts}.`);
  const content = new Uint8Array(prefix.length + body.length);
  content.set(prefix);
  content.set(body, prefix.length);
  const mac = new Uint8Array(await crypto.subtle.sign('HMAC', key, content));
  return `v1,${btoa(String.fromCharCode(...mac))}`;
}

function hookBody(o: {
  phone?: string | null;
  newPhone?: string;
  smsPhone?: string | null;
  otp?: string;
  metadata?: Record<string, unknown>;
} = {}): string {
  const user: Record<string, unknown> = {
    id: UID,
    aud: 'authenticated',
    role: 'authenticated',
    email: '',
    phone: o.phone === undefined ? PHONE : o.phone,
    app_metadata: { provider: 'phone', providers: ['phone'] },
    user_metadata: o.metadata ?? {},
    identities: [],
    created_at: '2026-12-01T10:00:00Z',
    updated_at: '2026-12-01T10:00:00Z',
    is_anonymous: false,
  };
  if (o.newPhone !== undefined) user['new_phone'] = o.newPhone;
  const sms: Record<string, unknown> = { otp: o.otp ?? OTP };
  const smsPhone = o.smsPhone === undefined ? PHONE : o.smsPhone;
  if (smsPhone !== null) sms['phone'] = smsPhone;
  return JSON.stringify({
    metadata: { uuid: crypto.randomUUID(), time: '2026-12-01T10:00:00Z', name: 'send-sms', ip_address: '203.0.113.9' },
    user,
    sms,
  });
}

interface MetaCall {
  url: string;
  headers: Headers;
  body: Record<string, unknown>;
}

type MetaReply =
  | { status: number; body: unknown }
  | { raw: string; status: number }
  | 'timeout'
  | 'network';

class Harness {
  calls: MetaCall[] = [];
  lines: string[] = [];
  reply: MetaReply = { status: 200, body: { messaging_product: 'whatsapp', contacts: [{ input: `+${PHONE}`, wa_id: PHONE }], messages: [{ id: 'wamid.HBgLOTcxNTAx', message_status: 'accepted' }] } };
  now = NOW;
  handler!: (r: Request) => Promise<Response>;
  ledger = new MemoryDeliveryLedger(() => this.now);

  static async start(env: Record<string, string | undefined> = BASE_ENV): Promise<Harness> {
    const h = new Harness();
    const config = await loadConfig((name) => env[name]);
    h.handler = createHandler({
      config,
      ledger: h.ledger,
      nowMs: () => h.now,
      log: createLogger((line) => h.lines.push(line)),
      fetch: (async (input: string | URL | Request, init?: RequestInit) => {
        const url = typeof input === 'string' ? input : input instanceof URL ? input.href : input.url;
        h.calls.push({ url, headers: new Headers(init?.headers), body: JSON.parse(String(init?.body)) });
        const reply = h.reply;
        if (reply === 'network') throw new TypeError('error sending request');
        if (reply === 'timeout') {
          await new Promise<void>((_, reject) => {
            const signal = init?.signal;
            if (signal?.aborted) reject(signal.reason);
            signal?.addEventListener('abort', () => reject(signal.reason));
          });
        }
        if (typeof reply === 'object' && 'raw' in reply) {
          return new Response(reply.raw, { status: reply.status });
        }
        const r = reply as { status: number; body: unknown };
        return new Response(JSON.stringify(r.body), { status: r.status, headers: { 'Content-Type': 'application/json' } });
      }) as typeof fetch,
    });
    return h;
  }

  async send(body: string, o: { id?: string; ts?: number; secret?: Uint8Array<ArrayBuffer>; signature?: string; method?: string; headers?: Record<string, string> } = {}): Promise<{ status: number; json: Record<string, unknown> }> {
    const bytes = new TextEncoder().encode(body);
    const id = o.id ?? `msg_${crypto.randomUUID()}`;
    const ts = o.ts ?? Math.floor(this.now / 1000);
    const signature = o.signature ?? await sign(o.secret ?? secretBytes, id, ts, bytes);
    const request = new Request('http://localhost/functions/v1/send-whatsapp-otp', {
      method: o.method ?? 'POST',
      headers: {
        'Content-Type': 'application/json',
        'webhook-id': id,
        'webhook-timestamp': String(ts),
        'webhook-signature': signature,
        ...(o.headers ?? {}),
      },
      body: (o.method ?? 'POST') === 'GET' ? undefined : bytes,
    });
    const response = await this.handler(request);
    const text = await response.text();
    return { status: response.status, json: text.length === 0 ? {} : JSON.parse(text) };
  }

  lastLog(): Record<string, unknown> {
    return JSON.parse(this.lines[this.lines.length - 1]);
  }

  /** Nothing private ever reaches the logs. */
  assertLogsClean(): void {
    for (const line of this.lines) {
      for (const secret of [OTP, PHONE, NEW_PHONE, TOKEN, UID, '501234567', SECRET.slice(9, 30)]) {
        assertFalse(line.includes(secret), `log leaked a private value: ${line}`);
      }
      assertFalse(/[0-9]{6,}/.test(line.replace(/"(meta_code|meta_http|duration_ms)":[0-9]+/g, '')), `digits in log: ${line}`);
    }
  }
}

function hookError(json: Record<string, unknown>): { http_code: number; message: string } | null {
  const error = json['error'];
  return typeof error === 'object' && error !== null ? error as { http_code: number; message: string } : null;
}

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
  const e = await Harness.start(env);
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
  const h = await Harness.start({ ...BASE_ENV, WHATSAPP_OTP_PHONE_CHANGE: 'deliver' });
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
  const h = await Harness.start({ ...BASE_ENV, WHATSAPP_OTP_PHONE_CHANGE: 'deliver' });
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
  const h = await Harness.start({ ...BASE_ENV, WHATSAPP_OTP_PHONE_CHANGE: 'deliver' });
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
  const h = await Harness.start({ ...BASE_ENV, WHATSAPP_OTP_DESTINATION_ALLOWLIST: `+${NEW_PHONE}, +971501111111` });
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
  const h = await Harness.start({ ...BASE_ENV, SEND_SMS_HOOK_SECRETS: `${OTHER_SECRET}|${SECRET}` });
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
    { ...BASE_ENV, WHATSAPP_OTP_REPLAY_STORE: undefined },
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
    const h = await Harness.start(env);
    const r = await h.send(hookBody());
    assertEquals(hookError(r.json), { http_code: 422, message: HookMessage.unavailable }, JSON.stringify(Object.keys(env)));
    assertEquals(h.calls.length, 0);
    assertEquals(h.lastLog()['reason'], 'not_configured');
    h.assertLogsClean();
  }
});

Deno.test('C2 without a valid hook secret nothing can be authenticated', async () => {
  for (const secret of [undefined, 'whsec_abc', 'v1,whsec_', 'v1,whsec_c2hvcnQ=', `${SECRET}|garbage`]) {
    const h = await Harness.start({ ...BASE_ENV, SEND_SMS_HOOK_SECRETS: secret });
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
    const h = await Harness.start({ ...BASE_ENV, WHATSAPP_OTP_META_TIMEOUT_MS: '1000' });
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
  const h = await Harness.start({ ...BASE_ENV, WHATSAPP_OTP_META_TIMEOUT_MS: '1000' });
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
