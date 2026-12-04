// deno test --allow-env --allow-net=127.0.0.1 --no-config supabase/functions/push-dispatch/handler_test.ts
//
// Runs the real handler (index.ts) with fetch replaced by a fake Supabase,
// Google OAuth and FCM. No real network, no real keys.
import { assertEquals } from 'jsr:@std/assert@1';

const realFetch = globalThis.fetch;
const calls: { url: string; body: unknown; method: string; headers: Headers }[] = [];
let fcmAnswer: { status: number; body: unknown } = { status: 200, body: { name: 'projects/broker-wallet/messages/1' } };
let claimed: unknown[] = [];

// A tiny public.notifications behind a fake PostgREST: eq filters, `select`,
// and HEAD with `Prefer: count=exact` answering in Content-Range, as the real
// one does. `inboxDown` makes it answer with an error.
type InboxRow = { id: string; recipient_id: string; is_read: boolean };
let inbox: InboxRow[] = [];
let inboxDown: 'none' | 'lookup' | 'count' | 'network' = 'none';
const ACCOUNT_A = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
const ACCOUNT_B = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';
function inboxReply(url: URL, method: string): Response {
  const head = method === 'HEAD';
  if (inboxDown === 'network') throw new TypeError('connection reset');
  if (inboxDown === (head ? 'count' : 'lookup')) return new Response(null, { status: 503 });
  let rows = inbox;
  for (const [column, filter] of url.searchParams) {
    if (column === 'select') continue;
    const value = filter.replace(/^eq\./, '');
    rows = rows.filter((r) => String(r[column as keyof InboxRow]) === value);
  }
  if (head) {
    const range = rows.length === 0 ? '*/0' : `0-${rows.length - 1}/${rows.length}`;
    return new Response(null, { status: 200, headers: { 'Content-Range': range } });
  }
  const columns = (url.searchParams.get('select') ?? '').split(',');
  const body = rows.map((r) => Object.fromEntries(columns.map((c) => [c, r[c as keyof InboxRow]])));
  return new Response(JSON.stringify(body), { status: 200, headers: { 'Content-Type': 'application/json' } });
}
function unread(recipient: string, count: number, prefix: string): InboxRow[] {
  return Array.from({ length: count }, (_, i) => ({
    id: `${prefix}${String(i).padStart(3, '0')}-0000-4000-8000-000000000000`, recipient_id: recipient, is_read: false,
  }));
}
const VALID_NONCE = '0123456789abcdef'.repeat(4);
const issuedNonces = new Set<string>([VALID_NONCE]);

// A throwaway RSA key in the service-account shape (generated per run).
const keys = await crypto.subtle.generateKey(
  { name: 'RSASSA-PKCS1-v1_5', modulusLength: 2048, publicExponent: new Uint8Array([1, 0, 1]), hash: 'SHA-256' },
  true, ['sign', 'verify'],
);
const pkcs8 = new Uint8Array(await crypto.subtle.exportKey('pkcs8', keys.privateKey));
const pem = `-----BEGIN PRIVATE KEY-----\n${btoa(String.fromCharCode(...pkcs8))}\n-----END PRIVATE KEY-----\n`;
function serviceAccount(project: string) {
  return JSON.stringify({ project_id: project, client_email: 'svc@example.iam.gserviceaccount.com', private_key: pem });
}

Deno.env.set('SUPABASE_URL', 'https://fake.supabase.test');
Deno.env.set('SUPABASE_SERVICE_ROLE_KEY', 'service-role-test');
Deno.env.set('PUSH_DISPATCH_SECRET', 'test-secret-value');
Deno.env.set('FCM_SERVICE_ACCOUNT_JSON', serviceAccount('broker-wallet'));

globalThis.fetch = (async (input: Request | URL | string, init?: RequestInit) => {
  const url = typeof input === 'string' ? input : input instanceof URL ? input.href : input.url;
  if (url.startsWith('http://127.0.0.1')) return realFetch(input, init);
  const body = init?.body instanceof URLSearchParams ? Object.fromEntries(init.body) :
    typeof init?.body === 'string' ? JSON.parse(init.body) : null;
  const method = init?.method ?? 'GET';
  calls.push({ url, body, method, headers: new Headers(init?.headers) });
  const reply = (status: number, b: unknown) => new Response(JSON.stringify(b), { status, headers: { 'Content-Type': 'application/json' } });
  if (url.startsWith('https://fake.supabase.test/rest/v1/notifications?')) return inboxReply(new URL(url), method);
  if (url.endsWith('/rpc/fire_due_follow_up_reminders')) return reply(200, 1);
  if (url.endsWith('/rpc/claim_push_delivery_jobs')) return reply(200, claimed);
  if (url.endsWith('/rpc/complete_push_delivery_job')) return reply(200, true);
  if (url.endsWith('/rpc/consume_push_dispatch_nonce')) {
    const nonce = (body as { p_nonce: string }).p_nonce;
    const ok = issuedNonces.delete(nonce);
    return reply(200, ok);
  }
  if (url.startsWith('https://oauth2.googleapis.com/token')) return reply(200, { access_token: 'ya29.test', expires_in: 3600 });
  if (url.startsWith('https://fcm.googleapis.com/')) return reply(fcmAnswer.status, fcmAnswer.body);
  return reply(404, {});
}) as typeof fetch;

const port = 18000 + Math.floor(Math.random() * 1000);
const realServe = Deno.serve;
let server: Deno.HttpServer | null = null;
// index.ts calls Deno.serve(handler); bind it to a local test port.
(Deno as unknown as { serve: unknown }).serve = (handler: Deno.ServeHandler) => {
  server = realServe({ port, hostname: '127.0.0.1', onListen() {} }, handler);
  return server;
};
await import('./index.ts');
(Deno as unknown as { serve: unknown }).serve = realServe;

const base = `http://127.0.0.1:${port}/`;
const post = (body: unknown, secret?: string) =>
  realFetch(base, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', ...(secret ? { 'x-dispatch-secret': secret } : {}) },
    body: JSON.stringify(body),
  });
const job = {
  job_id: 'j1', notification_id: '11111111-1111-4111-8111-111111111111', device_id: 'd1',
  token: 'device-token', locale: 'ar', target: 'request', attempt: 1,
};

Deno.test({ name: 'push-dispatch handler', sanitizeOps: false, sanitizeResources: false }, async (t) => {
  await t.step('rejects calls without or with a wrong secret, and non-POST', async () => {
    calls.length = 0;
    assertEquals((await post({})).status, 401);
    assertEquals((await post({}, 'wrong')).status, 401);
    const get = await realFetch(base);
    await get.body?.cancel();
    assertEquals(get.status, 405);
    assertEquals(calls.length, 0, 'nothing reached Supabase or Google');
  });

  await t.step('check mode: key, OAuth and a validate_only FCM probe; nothing else', async () => {
    calls.length = 0;
    fcmAnswer = { status: 400, body: { error: { status: 'INVALID_ARGUMENT' } } };
    const r = await post({ mode: 'check' }, 'test-secret-value');
    const out = await r.json();
    assertEquals([r.status, out.ok, out.oauth, out.fcm_api], [200, true, true, 'enabled']);
    assertEquals(calls.map((c) => new URL(c.url).hostname), ['oauth2.googleapis.com', 'fcm.googleapis.com']);
    const probe = calls[1].body as { validate_only: boolean; message: { token: string } };
    assertEquals(probe.validate_only, true);
    assertEquals(probe.message.token, 'bw-fcm-api-check-not-a-real-token');
  });

  await t.step('check mode reports a disabled FCM API', async () => {
    calls.length = 0;
    fcmAnswer = { status: 403, body: { error: { status: 'PERMISSION_DENIED' } } };
    const out = await (await post({ mode: 'check' }, 'test-secret-value')).json();
    assertEquals([out.ok, out.fcm_api], [false, 'disabled_or_denied']);
    assertEquals(calls.some((c) => c.url.includes('/rpc/')), false, 'no database call');
  });

  await t.step('a normal run fires, claims, sends and completes', async () => {
    calls.length = 0;
    claimed = [job];
    fcmAnswer = { status: 200, body: { name: 'projects/broker-wallet/messages/1' } };
    const r = await post({}, 'test-secret-value');
    const out = await r.json();
    assertEquals([out.fired, out.claimed, out.sent], [1, 1, 1]);
    const fcm = calls.find((c) => c.url.includes('fcm.googleapis.com'))!;
    assertEquals(fcm.url, 'https://fcm.googleapis.com/v1/projects/broker-wallet/messages:send');
    const done = calls.find((c) => c.url.endsWith('/rpc/complete_push_delivery_job'))!;
    assertEquals((done.body as Record<string, unknown>).p_outcome, 'sent');
  });

  await t.step('the sent message carries the APNs headers and the unchanged Android part', async () => {
    calls.length = 0;
    claimed = [job];
    fcmAnswer = { status: 200, body: { name: 'projects/broker-wallet/messages/2' } };
    const before = Math.floor(Date.now() / 1000);
    await (await post({}, 'test-secret-value')).json();
    const after = Math.floor(Date.now() / 1000);
    // deno-lint-ignore no-explicit-any
    const message = (calls.find((c) => c.url.includes('fcm.googleapis.com'))!.body as any).message;
    const headers = message.apns.headers as Record<string, string>;
    assertEquals([headers['apns-push-type'], headers['apns-priority'], headers['apns-collapse-id']],
      ['alert', '10', job.notification_id]);
    const expiry = Number(headers['apns-expiration']);
    assertEquals(expiry >= before + 86_400 && expiry <= after + 86_400, true, 'one day from the send');
    assertEquals(message.android, {
      priority: 'HIGH', ttl: '86400s',
      notification: { channel_id: 'follow_up_reminders', tag: job.notification_id },
    });
  });

  await t.step('THIRD_PARTY_AUTH_ERROR is retried as apns_auth_error, without an OAuth refresh', async () => {
    calls.length = 0;
    claimed = [job];
    fcmAnswer = {
      status: 401,
      body: { error: { code: 401, status: 'UNAUTHENTICATED', details: [{ errorCode: 'THIRD_PARTY_AUTH_ERROR' }] } },
    };
    const out = await (await post({}, 'test-secret-value')).json();
    assertEquals(calls.filter((c) => c.url.startsWith('https://oauth2.googleapis.com/')).length, 0, 'no token refresh');
    assertEquals(calls.filter((c) => c.url.includes('fcm.googleapis.com')).length, 1, 'sent once');
    const done = calls.find((c) => c.url.endsWith('/rpc/complete_push_delivery_job'))!.body as Record<string, unknown>;
    assertEquals([done.p_outcome, done.p_error, done.p_device_id], ['retry', 'apns_auth_error', undefined]);
    assertEquals([out.retry, out.invalid_token, out.failed], [1, 0, 0]);
  });

  await t.step('a plain 401 still refreshes the OAuth token once, then retries the job', async () => {
    calls.length = 0;
    claimed = [job];
    fcmAnswer = { status: 401, body: { error: { code: 401, status: 'UNAUTHENTICATED' } } };
    await (await post({}, 'test-secret-value')).json();
    assertEquals(calls.filter((c) => c.url.startsWith('https://oauth2.googleapis.com/')).length, 1, 'one refresh');
    assertEquals(calls.filter((c) => c.url.includes('fcm.googleapis.com')).length, 2, 'sent, refreshed, sent again');
    const done = calls.find((c) => c.url.endsWith('/rpc/complete_push_delivery_job'))!.body as Record<string, unknown>;
    assertEquals([done.p_outcome, done.p_error, done.p_device_id], ['retry', 'http_401', undefined]);
  });

  await t.step('SENDER_ID_MISMATCH fails the job and keeps the device', async () => {
    calls.length = 0;
    claimed = [job];
    fcmAnswer = { status: 403, body: { error: { status: 'PERMISSION_DENIED', details: [{ errorCode: 'SENDER_ID_MISMATCH' }] } } };
    await (await post({}, 'test-secret-value')).json();
    const done = calls.find((c) => c.url.endsWith('/rpc/complete_push_delivery_job'))!.body as Record<string, unknown>;
    assertEquals(done.p_outcome, 'failed');
    assertEquals(done.p_device_id, undefined, 'no device deletion');
  });

  await t.step('UNREGISTERED removes the device', async () => {
    calls.length = 0;
    claimed = [job];
    fcmAnswer = { status: 404, body: { error: { status: 'NOT_FOUND', details: [{ errorCode: 'UNREGISTERED' }] } } };
    await (await post({}, 'test-secret-value')).json();
    const done = calls.find((c) => c.url.endsWith('/rpc/complete_push_delivery_job'))!.body as Record<string, unknown>;
    assertEquals([done.p_outcome, done.p_device_id], ['invalid_token', 'd1']);
  });

  const postNonce = (nonce: string) =>
    realFetch(base, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', 'x-dispatch-nonce': nonce },
      body: '{}',
    });

  await t.step('a scheduler nonce works exactly once', async () => {
    calls.length = 0;
    claimed = [];
    const first = await postNonce(VALID_NONCE);
    assertEquals(first.status, 200);
    await first.body?.cancel();
    assertEquals((calls[0].body as { p_nonce: string }).p_nonce, VALID_NONCE);
    const again = await postNonce(VALID_NONCE);
    await again.body?.cancel();
    assertEquals(again.status, 401, 'a replayed nonce is refused');
  });

  await t.step('a malformed nonce is refused without a database call', async () => {
    calls.length = 0;
    for (const bad of ['', 'abc', 'Z'.repeat(64), `${VALID_NONCE}0`, "' or 1=1 --"]) {
      const r = await postNonce(bad);
      await r.body?.cancel();
      assertEquals(r.status, 401, bad);
    }
    assertEquals(calls.length, 0);
  });

  await t.step('a 503 is retried with the provider delay', async () => {
    calls.length = 0;
    claimed = [job];
    fcmAnswer = { status: 503, body: {} };
    await (await post({}, 'test-secret-value')).json();
    const done = calls.find((c) => c.url.endsWith('/rpc/complete_push_delivery_job'))!.body as Record<string, unknown>;
    assertEquals(done.p_outcome, 'retry');
  });

  // Task 03 (2026-12-05): the iOS app icon badge is the recipient's unread
  // inbox count, read at send time from the same rows the app counts.
  // deno-lint-ignore no-explicit-any
  const sentMessages = () => calls.filter((c) => c.url.includes('fcm.googleapis.com')).map((c) => (c.body as any).message);
  const inboxCalls = () => calls.filter((c) => c.url.includes('/rest/v1/notifications?'));
  const jobFor = (notificationId: string, extra: Record<string, unknown> = {}) =>
    ({ ...job, job_id: `job-${notificationId.slice(0, 5)}`, notification_id: notificationId, ...extra });
  const sentOk = { status: 200, body: { name: 'projects/broker-wallet/messages/3' } };

  await t.step('the badge is the unread inbox count: 1 and many, then 0 once read', async () => {
    fcmAnswer = sentOk;
    for (const count of [1, 5]) {
      inbox = unread(ACCOUNT_A, count, 'a0000');
      calls.length = 0;
      claimed = [jobFor(inbox[0].id)];
      const out = await (await post({}, 'test-secret-value')).json();
      assertEquals(out.sent, 1);
      const message = sentMessages()[0];
      assertEquals(message.apns.payload, { aps: { sound: 'default', badge: count } });
      assertEquals(message.android, {
        priority: 'HIGH', ttl: '86400s',
        notification: { channel_id: 'follow_up_reminders', tag: inbox[0].id },
      }, 'the Android part is unchanged');
    }
    // Read in the app after the claim, before the send: the count says 0
    // rather than leaving a stale number on the icon.
    inbox = unread(ACCOUNT_A, 1, 'a0000').map((r) => ({ ...r, is_read: true }));
    calls.length = 0;
    claimed = [jobFor(inbox[0].id)];
    await (await post({}, 'test-secret-value')).json();
    assertEquals(sentMessages()[0].apns.payload, { aps: { sound: 'default', badge: 0 } });

    // Server-side reads only: service role, the inbox row's recipient, an
    // exact HEAD count of unread rows; never the device token.
    const [lookup, count] = inboxCalls();
    assertEquals(lookup.method, 'GET');
    assertEquals(new URL(lookup.url).searchParams.get('id'), `eq.${inbox[0].id}`);
    assertEquals(count.method, 'HEAD');
    assertEquals(count.headers.get('Prefer'), 'count=exact');
    assertEquals(count.headers.get('apikey'), 'service-role-test');
    const filters = new URL(count.url).searchParams;
    assertEquals([filters.get('recipient_id'), filters.get('is_read')], [`eq.${ACCOUNT_A}`, 'eq.false']);
    assertEquals(inboxCalls().some((c) => c.url.includes('device-token')), false);
  });

  await t.step('each account gets its own count, never another account\'s', async () => {
    fcmAnswer = sentOk;
    const a = unread(ACCOUNT_A, 3, 'a0000');
    const b = unread(ACCOUNT_B, 7, 'b0000');
    inbox = [...a, ...b];
    calls.length = 0;
    claimed = [jobFor(a[0].id, { token: 'token-a', device_id: 'da' }), jobFor(b[0].id, { token: 'token-b', device_id: 'db' })];
    const out = await (await post({}, 'test-secret-value')).json();
    assertEquals(out.sent, 2);
    const badges = Object.fromEntries(sentMessages().map((m) => [m.token, m.apns.payload.aps.badge]));
    assertEquals(badges, { 'token-a': 3, 'token-b': 7 });
  });

  await t.step('a resend counts again and still collapses into the same alert', async () => {
    fcmAnswer = sentOk;
    inbox = unread(ACCOUNT_A, 3, 'a0000');
    calls.length = 0;
    claimed = [jobFor(inbox[0].id)];
    await (await post({}, 'test-secret-value')).json();
    const first = sentMessages()[0];
    inbox[2] = { ...inbox[2], is_read: true };
    calls.length = 0;
    claimed = [jobFor(inbox[0].id, { attempt: 2 })];
    await (await post({}, 'test-secret-value')).json();
    const resend = sentMessages()[0];
    assertEquals([first.apns.payload.aps.badge, resend.apns.payload.aps.badge], [3, 2]);
    assertEquals(resend.apns.headers['apns-collapse-id'], first.apns.headers['apns-collapse-id']);
  });

  await t.step('a failed count still sends the push, without a badge', async () => {
    fcmAnswer = sentOk;
    for (const down of ['lookup', 'count', 'network', 'gone'] as const) {
      inbox = unread(ACCOUNT_A, 2, 'a0000');
      inboxDown = down === 'gone' ? 'none' : down;
      calls.length = 0;
      claimed = [jobFor(down === 'gone' ? 'c0000000-0000-4000-8000-000000000000' : inbox[0].id)];
      const out = await (await post({}, 'test-secret-value')).json();
      assertEquals([out.sent, out.retry, out.failed], [1, 0, 0], down);
      assertEquals(sentMessages()[0].apns.payload, { aps: { sound: 'default' } }, down);
      const done = calls.find((c) => c.url.endsWith('/rpc/complete_push_delivery_job'))!.body as Record<string, unknown>;
      assertEquals(done.p_outcome, 'sent', down);
    }
    inboxDown = 'none';
  });

  await t.step('nothing claimed (push off, already read, no active device): no inbox read', async () => {
    inbox = unread(ACCOUNT_A, 4, 'a0000');
    calls.length = 0;
    claimed = [];
    const out = await (await post({}, 'test-secret-value')).json();
    assertEquals([out.claimed, out.sent], [0, 0]);
    assertEquals(inboxCalls().length, 0);
    assertEquals(sentMessages().length, 0);
    inbox = [];
  });

  await server!.shutdown();
});
