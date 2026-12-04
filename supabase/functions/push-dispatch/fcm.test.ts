// node --test supabase/functions/push-dispatch/fcm.test.ts   (Node >= 23.6)
// or, without Node: deno test --no-config --allow-read supabase/functions/push-dispatch/fcm.test.ts
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { generateKeyPairSync, createVerify } from 'node:crypto';
import {
  EXPECTED_FIREBASE_PROJECT,
  REMINDER_TTL_SECONDS,
  buildMessage,
  classify,
  errorCode,
  parseServiceAccount,
  probeApiState,
  sameSecret,
  signedAssertion,
  unreadTotal,
  validateOnlyProbe,
  type ClaimedJob,
} from './fcm.ts';

const job: ClaimedJob = {
  job_id: 'j1',
  notification_id: '11111111-1111-4111-8111-111111111111',
  device_id: 'd1',
  token: 'device-token',
  locale: 'ar',
  target: 'offer',
  attempt: 1,
};

test('message carries generic localized text and identifiers only', () => {
  const m = buildMessage(job).message as Record<string, any>;
  assert.equal(m.token, 'device-token');
  assert.equal(m.notification.title, 'تذكير متابعة');
  assert.equal(m.notification.body, 'حان موعد متابعة عرض.');
  assert.deepEqual(m.data, { notification_id: job.notification_id, kind: 'follow_up', target: 'offer' });
  assert.equal(m.android.notification.channel_id, 'follow_up_reminders');
  for (const value of Object.values(m.data)) assert.equal(typeof value, 'string');
  const en = buildMessage({ ...job, locale: null, target: 'request' }).message as Record<string, any>;
  assert.equal(en.notification.title, 'Follow-up reminder');
  assert.equal(en.notification.body, 'A request is due for follow-up.');
});

const NOW = 1_800_000_000;

test('iOS gets an alert push type, priority 10, a one-day expiry and its own collapse id', () => {
  const m = buildMessage(job, NOW).message as Record<string, any>;
  assert.deepEqual(m.apns, {
    headers: {
      'apns-push-type': 'alert',
      'apns-priority': '10',
      'apns-expiration': String(NOW + 86_400),
      'apns-collapse-id': job.notification_id,
    },
    payload: { aps: { sound: 'default' } },
  });
  assert.equal(REMINDER_TTL_SECONDS, 86_400);
  for (const value of Object.values(m.apns.headers)) assert.equal(typeof value, 'string');
  // Nothing private reaches Apple's payload either: sound only.
  assert.deepEqual(Object.keys(m.apns.payload.aps), ['sound']);
});

test('the APNs expiry counts from the send time, in whole seconds', () => {
  const later = buildMessage(job, NOW + 600.9).message as Record<string, any>;
  assert.equal(later.apns.headers['apns-expiration'], String(NOW + 600 + 86_400));
  const before = Math.floor(Date.now() / 1000);
  const live = buildMessage(job).message as Record<string, any>;
  const after = Math.floor(Date.now() / 1000);
  const expiry = Number(live.apns.headers['apns-expiration']);
  assert.ok(expiry >= before + 86_400 && expiry <= after + 86_400, 'default is the current time');
});

test('a resend of one reminder collapses, two reminders never do', () => {
  const first = buildMessage(job, NOW).message as Record<string, any>;
  const resend = buildMessage({ ...job, attempt: 2 }, NOW + 90).message as Record<string, any>;
  const other = buildMessage({ ...job, job_id: 'j2', notification_id: '22222222-2222-4222-8222-222222222222' }, NOW)
    .message as Record<string, any>;
  assert.equal(first.apns.headers['apns-collapse-id'], resend.apns.headers['apns-collapse-id']);
  assert.notEqual(first.apns.headers['apns-collapse-id'], other.apns.headers['apns-collapse-id']);
  // Same key on both platforms: Android's tag is the same inbox row id.
  assert.equal(first.apns.headers['apns-collapse-id'], first.android.notification.tag);
  // An id APNs would refuse (over 64 bytes, or other characters) is left out
  // rather than sent: the push still goes, it just cannot collapse.
  for (const bad of ['x'.repeat(65), 'a b', 'é', '']) {
    const m = buildMessage({ ...job, notification_id: bad }, NOW).message as Record<string, any>;
    assert.equal('apns-collapse-id' in m.apns.headers, false, JSON.stringify(bad));
    assert.equal(m.apns.headers['apns-push-type'], 'alert');
  }
});

test('the Android part of the message is unchanged', () => {
  const m = buildMessage(job, NOW).message as Record<string, any>;
  assert.deepEqual(m.android, {
    priority: 'HIGH',
    ttl: '86400s',
    notification: { channel_id: 'follow_up_reminders', tag: job.notification_id },
  });
  assert.deepEqual(Object.keys(m).sort(), ['android', 'apns', 'data', 'notification', 'token']);
});

// Task 03 (2026-12-05): the iOS app icon badge. A push that arrives while the
// app is in the background or not running is drawn by iOS alone, so the badge
// travels in the push as the recipient's unread inbox count (absolute).
test('iOS carries the unread count as the badge: 0, 1 and many', () => {
  for (const count of [0, 1, 42]) {
    const m = buildMessage({ ...job, unread_count: count }, NOW).message as Record<string, any>;
    assert.deepEqual(m.apns.payload, { aps: { sound: 'default', badge: count } }, String(count));
    // Nothing else changes: same alert headers, text, data and Android part.
    const plain = buildMessage(job, NOW).message as Record<string, any>;
    assert.deepEqual(m.apns.headers, plain.apns.headers);
    assert.deepEqual([m.token, m.notification, m.data, m.android], [plain.token, plain.notification, plain.data, plain.android]);
    assert.deepEqual(Object.keys(m).sort(), ['android', 'apns', 'data', 'notification', 'token']);
  }
});

test('an unknown or invalid count sends no badge, never a wrong one', () => {
  for (const bad of [undefined, null, -1, 1.5, Number.NaN, Number.POSITIVE_INFINITY, '3' as unknown as number]) {
    const m = buildMessage({ ...job, unread_count: bad }, NOW).message as Record<string, any>;
    assert.deepEqual(m.apns.payload, { aps: { sound: 'default' } }, String(bad));
  }
});

test('the exact count is read from PostgREST Content-Range', () => {
  assert.equal(unreadTotal('*/0'), 0);
  assert.equal(unreadTotal('0-0/1'), 1);
  assert.equal(unreadTotal('0-41/42'), 42);
  for (const bad of [null, '', '*/*', '0-2/', '0-2/x', '0-2/-1', '0-2/1.5', '3']) {
    assert.equal(unreadTotal(bad), null, String(bad));
  }
});

test('THIRD_PARTY_AUTH_ERROR is an APNs key problem: retried, no OAuth refresh, device kept', () => {
  const apns = { error: { code: 401, status: 'UNAUTHENTICATED', details: [{ '@type': 'type.googleapis.com/google.firebase.fcm.v1.FcmError', errorCode: 'THIRD_PARTY_AUTH_ERROR' }] } };
  assert.deepEqual(classify(401, apns, null), { kind: 'retry', error: 'apns_auth_error', retryAfterSeconds: null });
  // The code decides, not the HTTP status.
  assert.equal(classify(403, apns, null).kind, 'retry');
  // A plain 401 is still our expired OAuth token: refreshed once by the handler.
  assert.equal(classify(401, { error: { status: 'UNAUTHENTICATED' } }, null).kind, 'auth');
  assert.equal(classify(401, null, null).kind, 'auth');
  // The stored code fits the queue's last_error constraint.
  assert.match('apns_auth_error', /^[a-z0-9_]{1,64}$/);
});

test('FCM responses map to queue outcomes', () => {
  assert.deepEqual(classify(200, { name: 'projects/p/messages/1' }, null), { kind: 'sent', messageId: 'projects/p/messages/1' });
  const unregistered = { error: { status: 'NOT_FOUND', details: [{ '@type': 'type.googleapis.com/google.firebase.fcm.v1.FcmError', errorCode: 'UNREGISTERED' }] } };
  assert.equal(classify(404, unregistered, null).kind, 'invalid_token');
  const mismatch = { error: { status: 'PERMISSION_DENIED', details: [{ errorCode: 'SENDER_ID_MISMATCH' }] } };
  // Our configuration or message is wrong: the job fails, the device stays.
  assert.deepEqual(classify(403, mismatch, null), { kind: 'failed', error: 'sender_id_mismatch' });
  assert.deepEqual(classify(400, { error: { status: 'INVALID_ARGUMENT' } }, null), { kind: 'failed', error: 'invalid_argument' });
  // Only FCM's "token gone" answer removes the device.
  const unregistered400 = { error: { status: 'INVALID_ARGUMENT', details: [{ errorCode: 'UNREGISTERED' }] } };
  assert.equal(classify(400, unregistered400, null).kind, 'invalid_token');
  assert.deepEqual(classify(429, {}, '120'), { kind: 'retry', error: 'quota_exceeded', retryAfterSeconds: 120 });
  assert.deepEqual(classify(503, null, null), { kind: 'retry', error: 'http_503', retryAfterSeconds: null });
  assert.equal(classify(401, {}, null).kind, 'auth');
  assert.equal(classify(403, { error: { status: 'PERMISSION_DENIED' } }, null).kind, 'failed');
});

test('the expected Firebase project is the Android app\'s project', async () => {
  const { readFileSync } = await import('node:fs');
  const gs = JSON.parse(readFileSync('android/app/google-services.json', 'utf8'));
  assert.equal(EXPECTED_FIREBASE_PROJECT, gs.project_info.project_id);
});

test('the FCM API probe never targets a real device and reads FCM answers', () => {
  const probe = validateOnlyProbe() as { validate_only: boolean; message: { token: string } };
  assert.equal(probe.validate_only, true);
  assert.equal(probe.message.token, 'bw-fcm-api-check-not-a-real-token');
  assert.equal(probeApiState(400), 'enabled');
  assert.equal(probeApiState(404), 'enabled');
  assert.equal(probeApiState(403), 'disabled_or_denied');
  assert.equal(probeApiState(401), 'unauthorized');
  assert.equal(probeApiState(500), 'unknown');
});

test('error codes never carry free text', () => {
  assert.equal(errorCode('Token: abc DEF!', 'x'), 'token_abc_def');
  assert.equal(errorCode('', 'fallback'), 'fallback');
  assert.match(errorCode('A'.repeat(200), 'x'), /^[a-z0-9_]{1,64}$/);
});

test('shared secret comparison', () => {
  assert.equal(sameSecret('abc', 'abc'), true);
  assert.equal(sameSecret('abc', 'abd'), false);
  assert.equal(sameSecret('abc', 'abcd'), false);
  assert.equal(sameSecret(null, 'abc'), false);
  assert.equal(sameSecret('abc', undefined), false);
});

test('service account JWT is RS256-signed and verifiable', async () => {
  const { privateKey, publicKey } = generateKeyPairSync('rsa', { modulusLength: 2048 });
  const pem = privateKey.export({ type: 'pkcs8', format: 'pem' }).toString();
  const account = parseServiceAccount(JSON.stringify({
    project_id: 'broker-wallet', client_email: 'svc@example.iam.gserviceaccount.com', private_key: pem,
  }));
  const jwt = await signedAssertion(account, 1_700_000_000);
  const [h, c, s] = jwt.split('.');
  const claims = JSON.parse(Buffer.from(c, 'base64url').toString());
  assert.equal(claims.scope, 'https://www.googleapis.com/auth/firebase.messaging');
  assert.equal(claims.exp - claims.iat, 3600);
  const ok = createVerify('RSA-SHA256').update(`${h}.${c}`).verify(publicKey, Buffer.from(s, 'base64url'));
  assert.equal(ok, true);
  assert.throws(() => parseServiceAccount(''), /fcm_service_account_missing/);
  assert.throws(() => parseServiceAccount('{}'), /fcm_service_account_invalid/);
});
