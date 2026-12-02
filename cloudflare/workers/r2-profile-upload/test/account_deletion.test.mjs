// Behavioural tests for account deletion: POST /account/delete, the upload
// quarantine used by POST /authorize, and the scheduled finalizer.
//
// Run with: npm test   (or a bare `node --test` from this directory)
//
// Supabase Auth, PostgREST (including the account_deletion_jobs table) and the
// R2 binding are in-memory fakes that record every call and share one clock,
// so each test can assert what did and did not happen, and when.

import { test } from 'node:test';
import assert from 'node:assert/strict';

import {
  ABANDONED_JOB_AFTER_MS,
  CLEANUP_WINDOW_MS,
  FINALIZER_SAFETY_MARGIN_MS,
  MAX_SIGNING_DELAY_MS,
  PENDING_RECONCILE_AFTER_MS,
  SIGNED_PUT_TTL_SECONDS,
  assertPresignedWithin,
  assertUploadsAllowed,
  handleAccountDeletion,
  handleAccountDeletionChallenge,
  runDeletionFinalizer,
} from '../account_deletion.js';
import {
  APPLE_JWKS_URL,
  APPLE_REVOKE_URL,
  APPLE_TOKEN_URL,
  GOOGLE_JWKS_URL,
  resetProviderKeyCache,
  sha256Hex,
} from '../provider_reauth.js';

const SUPABASE_URL = 'https://project.supabase.test';
const PUBLISHABLE = 'sb_publishable_test';
const SECRET = 'sb_secret_TEST_SECRET_VALUE';
const BUCKET = 'broker-wallet-media';

const ALICE = '11111111-1111-4111-8111-111111111111';
const BOB = '22222222-2222-4222-8222-222222222222';
const PASSWORD = 'Correct-Horse-9';
// Phone accounts (Model X): PAT signs in by phone only; PAM signs in by phone
// and added an email (with a password).
const PAT = '33333333-3333-4333-8333-333333333333';
const PAM = '44444444-4444-4444-8444-444444444444';
const PAT_PHONE = '971501111111';
const PAM_PHONE = '971502222222';
const SMS_CODE = '123456';
const SESSION_1 = 'aaaaaaaa-0000-4000-8000-000000000001';
const SESSION_2 = 'aaaaaaaa-0000-4000-8000-000000000002';

const PUT_TTL_MS = SIGNED_PUT_TTL_SECONDS * 1000;
const START = Date.parse('2026-09-13T08:00:00Z');
const EMPTY_SUMMARY = { finalized: 0, cleanupFailed: 0, stamped: 0, reconciled: 0, cancelled: 0 };

function base64Url(value) {
  return Buffer.from(JSON.stringify(value)).toString('base64url');
}

function token(sub, amr = [{ method: 'password', timestamp: 1 }], sessionId) {
  const claims = sessionId === undefined ? { sub, amr } : { sub, amr, session_id: sessionId };
  return `${base64Url({ alg: 'HS256' })}.${base64Url(claims)}.signature`;
}

function respond(body, status, _env, extraHeaders = {}) {
  return new Response(body === null ? null : JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json', ...extraHeaders },
  });
}

function json(body, status = 200) {
  return new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json' } });
}

function amzDate(ms) {
  return new Date(ms).toISOString().replace(/[-:]/g, '').replace(/\.\d{3}/, '');
}

function presigned(key, signedAtMs) {
  return `https://r2.test/${BUCKET}/${key}?X-Amz-Expires=300&X-Amz-Date=${amzDate(signedAtMs)}&X-Amz-Signature=abc`;
}

class Clock {
  constructor(ms = START) {
    this.ms = ms;
  }
  now = () => new Date(this.ms);
  advance(ms) {
    this.ms += ms;
  }
}

class FakeBucket {
  constructor(keys = []) {
    this.objects = new Set(keys);
    this.sticky = new Set();
    this.failDeletes = false;
    this.failLists = false;
    this.deleteCalls = [];
    this.listCalls = 0;
  }

  async list({ prefix, cursor, limit }) {
    this.listCalls += 1;
    if (this.failLists) throw new Error('R2 unavailable');
    const all = [...this.objects].filter((key) => key.startsWith(prefix)).sort();
    const start = cursor ? Number(cursor) : 0;
    const page = all.slice(start, start + limit);
    const next = start + page.length;
    return {
      objects: page.map((key) => ({ key })),
      truncated: next < all.length,
      cursor: next < all.length ? String(next) : undefined,
    };
  }

  async delete(keys) {
    const list = Array.isArray(keys) ? keys : [keys];
    this.deleteCalls.push(list);
    this.onDelete?.();
    if (this.failDeletes) throw new Error('R2 unavailable');
    for (const key of list) {
      if (!this.sticky.has(key)) this.objects.delete(key);
    }
  }
}

/** Matches a PostgREST filter value such as `eq.x`, `in.(a,b)` or `lte.<iso>`. */
function matches(rowValue, filter) {
  const dot = filter.indexOf('.');
  const op = filter.slice(0, dot);
  const operand = filter.slice(dot + 1);
  if (op === 'eq') return String(rowValue) === operand;
  if (op === 'in') return operand.slice(1, -1).split(',').includes(String(rowValue));
  if (op === 'lte') return rowValue !== null && Date.parse(rowValue) <= Date.parse(operand);
  if (op === 'is' && operand === 'null') return rowValue === null || rowValue === undefined;
  throw new Error(`unsupported filter ${filter}`);
}

const RESERVED_PARAMS = new Set(['select', 'order', 'limit', 'offset', 'on_conflict']);

function filterRows(rows, searchParams) {
  return rows.filter((row) =>
    [...searchParams.entries()].every(([column, filter]) => RESERVED_PARAMS.has(column) || matches(row[column], filter)),
  );
}

/** An in-memory Supabase answering exactly the requests the Worker makes. */
class FakeSupabase {
  constructor(clock) {
    this.clock = clock;
    this.users = new Map([
      [ALICE, { id: ALICE, email: 'alice@example.test', identities: [{ provider: 'email' }] }],
      [BOB, { id: BOB, email: 'bob@example.test', identities: [{ provider: 'email' }] }],
      [PAT, { id: PAT, email: '', phone: PAT_PHONE, phone_confirmed_at: '2026-11-01T00:00:00Z', identities: [{ provider: 'phone' }] }],
      [PAM, {
        id: PAM, email: 'pam@example.test', phone: PAM_PHONE, phone_confirmed_at: '2026-11-01T00:00:00Z',
        identities: [{ provider: 'phone' }, { provider: 'email' }],
      }],
    ]);
    this.passwords = new Map([
      ['alice@example.test', { password: PASSWORD, userId: ALICE }],
      ['bob@example.test', { password: 'Bob-Password-1', userId: BOB }],
      ['pam@example.test', { password: 'Pam-Password-1', userId: PAM }],
    ]);
    // Phone deletion challenges, as the database functions keep them.
    this.challenges = new Map();
    this.challengeIssueRefusal = null;
    this.consumeOverride = undefined;
    this.otpStatus = 200;
    this.revokeOk = true;
    this.verifyUserOverride = null;
    this.validTokens = new Set();
    this.activeSessionAllowed = true;
    this.media = [];
    // Supabase Storage objects: { bucket_id, object_name, owner }.
    this.storageObjects = [];
    this.storageInventoryStatus = 200;
    this.storageDeleteStatus = 200;
    this.stickyStorage = false;
    this.jobs = [];
    this.calls = [];
    this.adminDeleteBehaviour = 'normal'; // normal | fail | throw | throw-after-delete | lie
    this.adminGetBehaviour = 'normal'; // normal | fail
    this.jobsUnavailable = false;
    this.passwordStatus = null;
    this.passwordGrantUserOverride = null;
    this.beforeAdminDelete = null;
  }

  issue(userId, amr, sessionId) {
    const value = token(userId, amr, sessionId);
    this.validTokens.add(value);
    return value;
  }

  job(userId) {
    return this.jobs.find((row) => row.user_id === userId) ?? null;
  }

  insertJob(fields) {
    const at = this.clock.now().toISOString();
    const row = {
      bucket: BUCKET,
      status: 'quarantined',
      created_at: at,
      updated_at: at,
      auth_deleted_at: null,
      cleanup_not_before: null,
      cleanup_attempts: 0,
      last_error_code: null,
      ...fields,
    };
    this.assertJobConstraints(row);
    this.jobs.push(row);
    return row;
  }

  // Mirrors the migration's CHECK constraints and NOT NULL columns.
  assertJobConstraints(row) {
    const valid = ['quarantined', 'auth_delete_pending', 'auth_deleted', 'cleanup_failed'];
    assert.ok(typeof row.bucket === 'string' && row.bucket.trim() !== '', 'bucket constraint');
    assert.ok(valid.includes(row.status), `status constraint: ${row.status}`);
    const deleted = row.status === 'auth_deleted' || row.status === 'cleanup_failed';
    assert.equal(deleted, row.auth_deleted_at !== null, `auth_deleted_at constraint for ${row.status}`);
    assert.ok(row.cleanup_not_before === null || deleted, 'stamp only after auth delete');
    assert.ok(
      row.cleanup_not_before === null || Date.parse(row.cleanup_not_before) >= Date.parse(row.created_at),
      'stamp sanity constraint',
    );
  }

  fetch = async (url, init = {}) => {
    const parsed = new URL(url);
    const method = init.method ?? 'GET';
    const headers = init.headers ?? {};
    this.calls.push({ method, path: parsed.pathname, search: parsed.search, headers, body: init.body });

    // Current Supabase API-key semantics: a secret key travels only in `apikey`.
    for (const value of Object.values(headers)) {
      if (value !== headers.apikey) {
        assert.equal(String(value).includes('sb_secret_'), false, 'secret key outside the apikey header');
      }
    }
    if (headers.apikey === SECRET) {
      assert.equal(headers.Authorization, undefined, 'no Authorization header on secret-key calls');
    }
    if (headers.Authorization) {
      assert.equal(headers.apikey, PUBLISHABLE, 'a user JWT is paired with the publishable key');
    }

    if (parsed.pathname === '/auth/v1/user') {
      const bearer = (headers.Authorization ?? '').slice('Bearer '.length);
      if (!this.validTokens.has(bearer)) return json({ error_code: 'bad_jwt' }, 403);
      const sub = JSON.parse(Buffer.from(bearer.split('.')[1], 'base64url').toString()).sub;
      const user = this.users.get(sub);
      if (!user) return json({ error_code: 'user_not_found' }, 403);
      return json(user);
    }

    if (parsed.pathname === '/rest/v1/rpc/is_current_app_session') {
      return json(this.activeSessionAllowed);
    }

    if (parsed.pathname === '/auth/v1/token') {
      assert.equal(headers.apikey, PUBLISHABLE);
      if (this.passwordStatus) return json({ error_code: 'over_request_rate_limit' }, this.passwordStatus);
      const { email, password } = JSON.parse(init.body);
      const record = this.passwords.get(email);
      if (!record || record.password !== password || !this.users.has(record.userId)) {
        return json({ error_code: 'invalid_credentials' }, 400);
      }
      return json({ access_token: 'verification-access-token', user: { id: this.passwordGrantUserOverride ?? record.userId } });
    }

    if (parsed.pathname === '/auth/v1/logout') {
      if (!this.revokeOk && parsed.search.includes('scope=local')) return json({ error_code: 'unexpected_failure' }, 500);
      return new Response(null, { status: 204 });
    }

    if (parsed.pathname.startsWith('/rest/v1/rpc/account_reauth_challenge_')) {
      assert.equal(headers.apikey, SECRET);
      return this.challengeRpc(parsed.pathname.slice('/rest/v1/rpc/'.length), JSON.parse(init.body));
    }

    if (parsed.pathname === '/rest/v1/rpc/account_storage_objects') {
      assert.equal(headers.apikey, SECRET);
      if (this.storageInventoryStatus !== 200) return json({ message: 'unavailable' }, this.storageInventoryStatus);
      const { p_user: owner } = JSON.parse(init.body);
      return json(this.storageObjects.filter((row) => row.owner === owner)
        .map((row) => ({ bucket_id: row.bucket_id, object_name: row.object_name })));
    }

    if (parsed.pathname.startsWith('/storage/v1/object/')) {
      assert.equal(headers.apikey, SECRET);
      assert.equal(method, 'DELETE');
      if (this.storageDeleteStatus !== 200) return json({ message: 'unavailable' }, this.storageDeleteStatus);
      const bucket = decodeURIComponent(parsed.pathname.slice('/storage/v1/object/'.length));
      const { prefixes } = JSON.parse(init.body);
      this.storageObjects = this.storageObjects.filter(
        (row) => !(row.bucket_id === bucket && prefixes.includes(row.object_name) && !this.stickyStorage),
      );
      return json([]);
    }

    if (parsed.pathname === '/auth/v1/otp') {
      assert.equal(headers.apikey, PUBLISHABLE);
      return json({}, this.otpStatus);
    }

    if (parsed.pathname === '/auth/v1/verify') {
      assert.equal(headers.apikey, PUBLISHABLE);
      const { type, phone, token: code } = JSON.parse(init.body);
      const holder = [...this.users.values()].find((user) => user.phone && user.phone === phone);
      if (type !== 'sms' || !holder || code !== SMS_CODE) return json({ error_code: 'otp_expired' }, 403);
      return json({ access_token: 'phone-check-session', user: { id: this.verifyUserOverride ?? holder.id } });
    }

    if (parsed.pathname === '/rest/v1/account_deletion_jobs') {
      assert.equal(headers.apikey, SECRET);
      if (this.jobsUnavailable) return json({ message: 'unavailable' }, 503);
      const prefer = headers.Prefer ?? '';
      if (method === 'GET') {
        let rows = filterRows(this.jobs, parsed.searchParams);
        const limit = parsed.searchParams.get('limit');
        if (limit) rows = rows.slice(0, Number(limit));
        return json(rows.map((row) => ({ ...row })));
      }
      if (method === 'POST') {
        const body = JSON.parse(init.body);
        const existing = this.job(body.user_id);
        if (existing && prefer.includes('ignore-duplicates')) return json([], 201);
        if (existing && prefer.includes('merge-duplicates')) {
          const merged = { ...existing, ...body, updated_at: this.clock.now().toISOString() };
          this.assertJobConstraints(merged);
          Object.assign(existing, merged);
          return json([], 201);
        }
        assert.equal(existing, null, 'primary key');
        const row = this.insertJob(body);
        return json(prefer.includes('return=representation') ? [row] : [], 201);
      }
      if (method === 'PATCH') {
        const patch = JSON.parse(init.body);
        const rows = filterRows(this.jobs, parsed.searchParams);
        for (const row of rows) {
          const next = { ...row, ...patch, updated_at: this.clock.now().toISOString() };
          this.assertJobConstraints(next);
          Object.assign(row, next);
        }
        return json(rows.map((row) => ({ ...row })));
      }
      if (method === 'DELETE') {
        const rows = filterRows(this.jobs, parsed.searchParams);
        this.jobs = this.jobs.filter((row) => !rows.includes(row));
        return new Response(null, { status: 204 });
      }
    }

    if (parsed.pathname === '/rest/v1/media_objects') {
      assert.equal(headers.apikey, SECRET);
      const owner = parsed.searchParams.get('owner_id')?.replace(/^eq\./, '');
      if (method === 'GET') {
        const limit = Number(parsed.searchParams.get('limit'));
        const offset = Number(parsed.searchParams.get('offset'));
        return json(this.media.filter((row) => row.owner_id === owner).slice(offset, offset + limit));
      }
      if (method === 'PATCH') {
        const patch = JSON.parse(init.body);
        for (const row of this.media) if (row.owner_id === owner) Object.assign(row, patch);
        return new Response(null, { status: 204 });
      }
    }

    if (parsed.pathname.startsWith('/auth/v1/admin/users/')) {
      assert.equal(headers.apikey, SECRET);
      const userId = decodeURIComponent(parsed.pathname.split('/').pop());
      if (method === 'GET') {
        if (this.adminGetBehaviour === 'fail') return json({ error_code: 'unexpected_failure' }, 500);
        const user = this.users.get(userId);
        return user ? json(user) : json({ error_code: 'user_not_found' }, 404);
      }
      assert.equal(method, 'DELETE');
      assert.equal(JSON.parse(init.body).should_soft_delete, false);
      this.beforeAdminDelete?.();
      if (this.adminDeleteBehaviour === 'fail') return json({ error_code: 'unexpected_failure' }, 500);
      if (this.adminDeleteBehaviour === 'lie') return json({}); // a success the read-back contradicts
      if (this.adminDeleteBehaviour === 'throw') throw new Error('connection reset');
      const existed = this.users.delete(userId);
      this.media = this.media.filter((row) => row.owner_id !== userId); // the cascade
      if (this.adminDeleteBehaviour === 'throw-after-delete') throw new Error('connection reset');
      return existed ? json({}) : json({ error_code: 'user_not_found' }, 404);
    }

    throw new Error(`unexpected request ${method} ${parsed.pathname}`);
  };

  // Mirrors the challenge functions of 20261202120000_account_reauthentication.sql.
  challengeRpc(name, args) {
    const refusal = (message) => json({ code: 'P0001', message }, 400);
    assert.equal(args.p_purpose, 'account_deletion');
    const user = this.users.get(args.p_user);
    if (name === 'account_reauth_challenge_issue') {
      if ((args.p_method === 'apple') !== (args.p_nonce_hash !== null)) return refusal('invalid_request');
      const eligible = args.p_method === 'phone'
        ? Boolean(user?.phone && user?.phone_confirmed_at)
        : (user?.identities ?? []).some((entry) => entry.provider === args.p_method);
      if (!eligible) return refusal('not_available_for_account');
      if (this.challengeIssueRefusal) return refusal(this.challengeIssueRefusal);
      this.challenges.set(args.p_user, {
        session: args.p_session,
        method: args.p_method,
        nonceHash: args.p_nonce_hash,
        issuedAt: this.clock.now().toISOString(),
        attempts: 0,
        consumed: false,
        expired: false,
      });
      return json('issued');
    }
    const challenge = this.challenges.get(args.p_user);
    const usable = Boolean(challenge) && !challenge.consumed &&
      challenge.session === args.p_session && challenge.method === args.p_method;
    if (name === 'account_reauth_challenge_attempt') {
      if (!usable) return json({ outcome: 'challenge_required' });
      if (challenge.expired) return json({ outcome: 'challenge_expired' });
      if (challenge.attempts >= 5) {
        challenge.expired = true;
        return json({ outcome: 'too_many_attempts' });
      }
      challenge.attempts += 1;
      return json({ outcome: 'ok', issued_at: challenge.issuedAt, nonce_hash: challenge.nonceHash });
    }
    if (name === 'account_reauth_challenge_consume') {
      if (this.consumeOverride !== undefined) return json(this.consumeOverride);
      const ok = usable && !challenge.expired;
      if (ok) challenge.consumed = true;
      return json(ok);
    }
    throw new Error(`unexpected rpc ${name}`);
  }

  callsTo(path, method) {
    return this.calls.filter((call) => call.path.startsWith(path) && (!method || call.method === method));
  }
}

function mediaRow(ownerId, id, overrides = {}) {
  return { id, owner_id: ownerId, bucket: BUCKET, object_key: `profiles/${ownerId}/${id}.jpg`, status: 'ready', ...overrides };
}

function setup({ bucketKeys = [], bucketName = BUCKET } = {}) {
  const clock = new Clock();
  const supabase = new FakeSupabase(clock);
  const bucket = new FakeBucket(bucketKeys);
  const env = {
    SUPABASE_URL,
    SUPABASE_PUBLISHABLE_KEY: PUBLISHABLE,
    SUPABASE_SECRET_KEY: SECRET,
    R2_BUCKET_NAME: bucketName,
    MEDIA_BUCKET: bucket,
  };
  return { clock, supabase, bucket, env };
}

async function callDelete(ctx, { authorization, body = { password: PASSWORD } } = {}) {
  const headers = new Headers({ 'Content-Type': 'application/json' });
  if (authorization !== undefined) headers.set('Authorization', authorization);
  const request = new Request('https://media-api.test/account/delete', {
    method: 'POST',
    headers,
    body: typeof body === 'string' ? body : JSON.stringify(body),
  });
  const response = await handleAccountDeletion(request, ctx.env, {
    respond,
    fetchImpl: ctx.supabase.fetch,
    now: ctx.clock.now,
  });
  const text = await response.text();
  return { status: response.status, text, body: text ? JSON.parse(text) : null };
}

function finalize(ctx) {
  return runDeletionFinalizer(ctx.env, { fetchImpl: ctx.supabase.fetch, now: ctx.clock.now });
}

/** One cron run that stamps, then the first run at which the stamp is due. */
async function stampThenFinalize(ctx) {
  await finalize(ctx);
  ctx.clock.advance(CLEANUP_WINDOW_MS);
  return finalize(ctx);
}

/** What POST /authorize does around signing, with the fake clock. */
async function authorizeUpload(ctx, userId, key, { signingDelayMs = 0 } = {}) {
  const checkedAt = ctx.clock.ms;
  await assertUploadsAllowed(userId, ctx.env, ctx.supabase.fetch);
  const url = presigned(key, checkedAt + signingDelayMs);
  assertPresignedWithin(url, checkedAt + MAX_SIGNING_DELAY_MS);
  return { url, expiresAt: checkedAt + signingDelayMs + PUT_TTL_MS };
}

async function rejects(promise, code) {
  await assert.rejects(promise, (error) => error.code === code);
}

async function captureConsoleErrors(run) {
  const original = console.error;
  const lines = [];
  console.error = (...args) => lines.push(args.map(String).join(' '));
  try {
    return { result: await run(), lines };
  } finally {
    console.error = original;
  }
}

// ===========================================================================
// POST /account/delete
// ===========================================================================

test('deletes exactly the verified account and leaves a server-owned finalization job', async () => {
  const aliceKey = `profiles/${ALICE}/a1.jpg`;
  const aliceOrphan = `profiles/${ALICE}/orphan-without-metadata.png`;
  const bobKey = `profiles/${BOB}/b1.jpg`;
  const ctx = setup({ bucketKeys: [aliceKey, aliceOrphan, bobKey] });
  ctx.supabase.media = [mediaRow(ALICE, 'a1'), mediaRow(BOB, 'b1')];

  const result = await callDelete(ctx, { authorization: `Bearer ${ctx.supabase.issue(ALICE)}` });

  assert.equal(result.status, 200);
  assert.deepEqual(result.body, { status: 'deleted', mediaObjectsRemoved: 2 });
  assert.equal(ctx.bucket.objects.has(aliceKey), false);
  assert.equal(ctx.bucket.objects.has(aliceOrphan), false);
  assert.equal(ctx.bucket.objects.has(bobKey), true);
  assert.equal(ctx.supabase.users.has(ALICE), false);
  assert.equal(ctx.supabase.users.has(BOB), true);

  const job = ctx.supabase.job(ALICE);
  assert.equal(job.status, 'auth_deleted');
  assert.equal(job.bucket, BUCKET);
  assert.equal(job.cleanup_not_before, null, 'the request path never sets the finalization time');
  assert.equal(ctx.supabase.job(BOB), null);

  // Order: the job is claimed before any R2 delete, and advanced before the auth delete.
  const calls = ctx.supabase.calls;
  const claim = calls.findIndex((call) => call.path.endsWith('account_deletion_jobs') && call.method === 'POST');
  const advance = calls.findIndex((call) => call.path.endsWith('account_deletion_jobs') && call.method === 'PATCH');
  const adminDelete = calls.findIndex((call) => call.path.startsWith('/auth/v1/admin/users/') && call.method === 'DELETE');
  const password = calls.findIndex((call) => call.path === '/auth/v1/token');
  assert.ok(password < claim && claim < advance && advance < adminDelete);
  assert.match(calls[advance].search, /status=eq\.quarantined/, 'advance is a compare-and-set');
  assert.equal(ctx.supabase.callsTo('/auth/v1/admin/users/', 'DELETE')[0].path, `/auth/v1/admin/users/${ALICE}`);
  for (const call of ctx.supabase.callsTo('/rest/v1/media_objects', 'GET')) {
    assert.match(call.search, new RegExp(`owner_id=eq\\.${ALICE}`));
  }
});

test('no bearer token: refused before any Supabase or R2 call', async () => {
  const ctx = setup({ bucketKeys: [`profiles/${ALICE}/a1.jpg`] });
  const result = await callDelete(ctx, {});
  assert.equal(result.status, 401);
  assert.deepEqual(result.body, { error: 'session_expired' });
  assert.equal(ctx.supabase.calls.length, 0);
  assert.equal(ctx.bucket.deleteCalls.length, 0);
});

test('an invalid token is refused and creates nothing', async () => {
  const ctx = setup({ bucketKeys: [`profiles/${ALICE}/a1.jpg`] });
  const result = await callDelete(ctx, { authorization: `Bearer ${token(ALICE)}` });
  assert.equal(result.status, 401);
  assert.equal(ctx.supabase.jobs.length, 0);
  assert.equal(ctx.bucket.deleteCalls.length, 0);
});

test('a displaced but Auth-valid session cannot delete the account', async () => {
  const ctx = setup({ bucketKeys: [`profiles/${ALICE}/a1.jpg`] });
  const bearer = `Bearer ${ctx.supabase.issue(ALICE)}`;
  ctx.supabase.activeSessionAllowed = false;
  const result = await callDelete(ctx, { authorization: bearer });
  assert.equal(result.status, 403);
  assert.deepEqual(result.body, { error: 'session_superseded' });
  assert.equal(ctx.supabase.jobs.length, 0);
  assert.equal(ctx.bucket.listCalls, 0);
  assert.equal(ctx.bucket.deleteCalls.length, 0);
});

test('a client-supplied user id for another account is refused before anything else', async () => {
  const ctx = setup({ bucketKeys: [`profiles/${BOB}/b1.jpg`] });
  ctx.supabase.media = [mediaRow(BOB, 'b1')];
  for (const field of ['userId', 'user_id', 'uid', 'id']) {
    const result = await callDelete(ctx, {
      authorization: `Bearer ${ctx.supabase.issue(ALICE)}`,
      body: { password: PASSWORD, [field]: BOB },
    });
    assert.equal(result.status, 403, field);
    assert.deepEqual(result.body, { error: 'account_mismatch' });
  }
  assert.equal(ctx.supabase.callsTo('/auth/v1/token').length, 0);
  assert.equal(ctx.supabase.jobs.length, 0);
  assert.equal(ctx.bucket.deleteCalls.length, 0);
  // Nobody was deleted (the fake also holds the phone accounts added in C4).
  assert.equal(ctx.supabase.users.has(ALICE) && ctx.supabase.users.has(BOB), true);
  assert.equal(ctx.supabase.users.size, 4);
});

test('a matching client user id is tolerated but never used', async () => {
  const ctx = setup();
  const result = await callDelete(ctx, {
    authorization: `Bearer ${ctx.supabase.issue(ALICE)}`,
    body: { password: PASSWORD, userId: ALICE },
  });
  assert.equal(result.status, 200);
});

test('a password-recovery session cannot delete the account', async () => {
  const ctx = setup({ bucketKeys: [`profiles/${ALICE}/a1.jpg`] });
  const recovery = ctx.supabase.issue(ALICE, [{ method: 'recovery', timestamp: 1 }]);
  const result = await callDelete(ctx, { authorization: `Bearer ${recovery}` });
  assert.equal(result.status, 403);
  assert.deepEqual(result.body, { error: 'recovery_session' });
  assert.equal(ctx.supabase.callsTo('/auth/v1/token').length, 0);
  assert.equal(ctx.supabase.jobs.length, 0);
});

test('a wrong or missing password creates no job and does not block uploads', async () => {
  const ctx = setup({ bucketKeys: [`profiles/${ALICE}/a1.jpg`] });
  ctx.supabase.media = [mediaRow(ALICE, 'a1')];
  const bearer = `Bearer ${ctx.supabase.issue(ALICE)}`;

  const wrong = await callDelete(ctx, { authorization: bearer, body: { password: 'wrong-password' } });
  assert.equal(wrong.status, 403);
  assert.deepEqual(wrong.body, { error: 'reauthentication_failed' });

  const missing = await callDelete(ctx, { authorization: bearer, body: {} });
  assert.deepEqual(missing.body, { error: 'reauthentication_failed' });

  assert.equal(ctx.supabase.jobs.length, 0);
  assert.equal(ctx.supabase.callsTo('/rest/v1/media_objects').length, 0);
  assert.equal(ctx.bucket.deleteCalls.length, 0);
  await assertUploadsAllowed(ALICE, ctx.env, ctx.supabase.fetch);
});

test('rate limiting, unsupported providers and a mismatched password grant delete nothing', async () => {
  const limited = setup();
  limited.supabase.passwordStatus = 429;
  assert.deepEqual((await callDelete(limited, { authorization: `Bearer ${limited.supabase.issue(ALICE)}` })).body, {
    error: 'rate_limited',
  });

  const phoneOnly = setup();
  phoneOnly.supabase.users.set(ALICE, { id: ALICE, email: '', identities: [{ provider: 'phone' }] });
  assert.deepEqual((await callDelete(phoneOnly, { authorization: `Bearer ${phoneOnly.supabase.issue(ALICE)}` })).body, {
    error: 'reauthentication_unsupported',
  });

  const crossed = setup();
  crossed.supabase.passwordGrantUserOverride = BOB;
  assert.deepEqual((await callDelete(crossed, { authorization: `Bearer ${crossed.supabase.issue(ALICE)}` })).body, {
    error: 'account_mismatch',
  });
  assert.equal(crossed.supabase.callsTo('/auth/v1/logout').length, 1, 'the verification session is revoked');

  for (const ctx of [limited, phoneOnly, crossed]) {
    assert.equal(ctx.supabase.jobs.length, 0);
    assert.equal(ctx.supabase.users.has(ALICE), true);
  }
});

test('unknown media stops deletion, deletes nothing and releases the quarantine', async () => {
  for (const tamper of [{ bucket: 'some-other-bucket' }, { object_key: `profiles/${BOB}/b1.jpg` }]) {
    const bobKey = `profiles/${BOB}/b1.jpg`;
    const ctx = setup({ bucketKeys: [`profiles/${ALICE}/a1.jpg`, bobKey] });
    ctx.supabase.media = [mediaRow(ALICE, 'a1'), mediaRow(ALICE, 'x1', tamper)];
    const result = await callDelete(ctx, { authorization: `Bearer ${ctx.supabase.issue(ALICE)}` });
    assert.equal(result.status, 502);
    assert.deepEqual(result.body, { error: 'media_cleanup_failed' });
    assert.equal(ctx.bucket.deleteCalls.length, 0);
    assert.equal(ctx.bucket.objects.has(bobKey), true);
    assert.equal(ctx.supabase.callsTo('/auth/v1/admin/users/').length, 0);
    assert.equal(ctx.supabase.job(ALICE), null);
    await assertUploadsAllowed(ALICE, ctx.env, ctx.supabase.fetch);
  }
});

test('an R2 failure keeps the account, cancels the job and allows a retry', async () => {
  const key = `profiles/${ALICE}/a1.jpg`;
  const ctx = setup({ bucketKeys: [key] });
  ctx.supabase.media = [mediaRow(ALICE, 'a1')];
  ctx.bucket.failDeletes = true;
  const bearer = `Bearer ${ctx.supabase.issue(ALICE)}`;

  const failed = await callDelete(ctx, { authorization: bearer });
  assert.deepEqual(failed.body, { error: 'media_cleanup_failed' });
  assert.equal(ctx.supabase.users.has(ALICE), true);
  assert.equal(ctx.supabase.job(ALICE), null);

  ctx.bucket.failDeletes = false;
  assert.equal((await callDelete(ctx, { authorization: bearer })).status, 200);
  assert.equal(ctx.bucket.objects.has(key), false);
});

test('an object that survives deletion is caught before the auth delete', async () => {
  const key = `profiles/${ALICE}/a1.jpg`;
  const ctx = setup({ bucketKeys: [key] });
  ctx.bucket.sticky.add(key);
  const result = await callDelete(ctx, { authorization: `Bearer ${ctx.supabase.issue(ALICE)}` });
  assert.deepEqual(result.body, { error: 'media_cleanup_failed' });
  assert.equal(ctx.supabase.callsTo('/auth/v1/admin/users/').length, 0);
});

test('a definite auth-delete failure is confirmed by reading the user back, then cancelled', async () => {
  const ctx = setup({ bucketKeys: [`profiles/${ALICE}/a1.jpg`] });
  ctx.supabase.media = [mediaRow(ALICE, 'a1')];
  ctx.supabase.adminDeleteBehaviour = 'fail';
  const bearer = `Bearer ${ctx.supabase.issue(ALICE)}`;

  const first = await callDelete(ctx, { authorization: bearer });
  assert.equal(first.status, 502);
  assert.deepEqual(first.body, { error: 'server_delete_failed' });
  assert.equal(ctx.supabase.users.has(ALICE), true);
  assert.equal(ctx.supabase.job(ALICE), null);
  assert.equal(ctx.supabase.media[0].status, 'deleted', 'metadata tells the truth about the removed object');

  ctx.supabase.adminDeleteBehaviour = 'normal';
  assert.equal((await callDelete(ctx, { authorization: bearer })).status, 200);
  assert.equal(ctx.supabase.users.has(ALICE), false);
});

test('an ambiguous auth delete that did happen is recognised as deleted', async () => {
  const ctx = setup();
  ctx.supabase.adminDeleteBehaviour = 'throw-after-delete';
  const result = await callDelete(ctx, { authorization: `Bearer ${ctx.supabase.issue(ALICE)}` });
  assert.equal(result.status, 200);
  assert.equal(ctx.supabase.job(ALICE).status, 'auth_deleted');
});

test('an unresolvable auth delete stays pending and the finalizer settles it', async () => {
  const late = `profiles/${ALICE}/late.jpg`;
  const ctx = setup();
  ctx.supabase.adminDeleteBehaviour = 'throw-after-delete';
  ctx.supabase.adminGetBehaviour = 'fail';

  const result = await callDelete(ctx, { authorization: `Bearer ${ctx.supabase.issue(ALICE)}` });
  assert.equal(result.status, 503);
  assert.deepEqual(result.body, { error: 'deletion_pending' });
  assert.equal(ctx.supabase.job(ALICE).status, 'auth_delete_pending');
  await rejects(assertUploadsAllowed(ALICE, ctx.env, ctx.supabase.fetch), 'deletion_in_progress');

  ctx.bucket.objects.add(late);
  ctx.supabase.adminGetBehaviour = 'normal';

  ctx.clock.advance(PENDING_RECONCILE_AFTER_MS - 1000);
  await finalize(ctx);
  assert.equal(ctx.supabase.job(ALICE).status, 'auth_delete_pending', 'not reconciled early');

  ctx.clock.advance(2000);
  assert.equal((await finalize(ctx)).reconciled, 1);
  assert.equal(ctx.supabase.job(ALICE).status, 'auth_deleted');

  assert.equal((await stampThenFinalize(ctx)).finalized, 1);
  assert.equal(ctx.supabase.job(ALICE), null);
  assert.equal(ctx.bucket.objects.has(late), false);
});

test('a retry after the account is gone is session_expired and cleans nothing', async () => {
  const ctx = setup();
  const bearer = `Bearer ${ctx.supabase.issue(ALICE)}`;
  assert.equal((await callDelete(ctx, { authorization: bearer })).status, 200);

  const late = `profiles/${ALICE}/late-upload.jpg`;
  ctx.bucket.objects.add(late);
  const callsBefore = ctx.supabase.calls.length;
  const listsBefore = ctx.bucket.listCalls;
  const jobBefore = { ...ctx.supabase.job(ALICE) };

  const retry = await callDelete(ctx, { authorization: bearer });
  assert.equal(retry.status, 401);
  assert.deepEqual(retry.body, { error: 'session_expired' });

  // Only the Supabase Auth check ran: the deleted account's token authorized
  // no R2 access, no job change and no admin call.
  const retryCalls = ctx.supabase.calls.slice(callsBefore);
  assert.deepEqual(retryCalls.map((call) => call.path), ['/auth/v1/user']);
  assert.equal(ctx.bucket.listCalls, listsBefore);
  assert.equal(ctx.bucket.objects.has(late), true);
  assert.deepEqual(ctx.supabase.job(ALICE), jobBefore);

  // The server-owned finalizer removes it once due.
  await stampThenFinalize(ctx);
  assert.equal(ctx.bucket.objects.has(late), false);
});

test('a concurrent second request cannot run a second auth delete', async () => {
  const ctx = setup({ bucketKeys: [`profiles/${ALICE}/a1.jpg`] });
  const bearer = `Bearer ${ctx.supabase.issue(ALICE)}`;
  const results = await Promise.all([
    callDelete(ctx, { authorization: bearer }),
    callDelete(ctx, { authorization: bearer }),
  ]);
  assert.equal(ctx.supabase.callsTo('/auth/v1/admin/users/', 'DELETE').length, 1);
  assert.ok(results.some((result) => result.status === 200));
  for (const result of results) {
    assert.ok([200, 409].includes(result.status), JSON.stringify(result.body));
  }
  assert.equal(ctx.supabase.users.has(ALICE), false);
});

test('an existing job past quarantine refuses a new request for a still-existing account', async () => {
  const ctx = setup({ bucketKeys: [`profiles/${ALICE}/a1.jpg`] });
  ctx.supabase.insertJob({ user_id: ALICE, status: 'auth_delete_pending' });
  const result = await callDelete(ctx, { authorization: `Bearer ${ctx.supabase.issue(ALICE)}` });
  assert.equal(result.status, 409);
  assert.deepEqual(result.body, { error: 'deletion_in_progress' });
  assert.equal(ctx.bucket.deleteCalls.length, 0);
  assert.equal(ctx.supabase.callsTo('/auth/v1/admin/users/').length, 0);
});

test('a job abandoned during an in-flight auth delete is recreated and finalized normally', async () => {
  const key = `profiles/${ALICE}/uploaded-while-unquarantined.jpg`;
  const ctx = setup();
  ctx.supabase.beforeAdminDelete = () => {
    // Simulates the finalizer cancelling this job while the delete was stalled,
    // and an upload landing while the account was briefly unquarantined.
    ctx.clock.advance(ABANDONED_JOB_AFTER_MS + 1000);
    ctx.supabase.jobs = [];
    ctx.bucket.objects.add(key);
  };
  const result = await callDelete(ctx, { authorization: `Bearer ${ctx.supabase.issue(ALICE)}` });
  assert.equal(result.status, 200);
  const job = ctx.supabase.job(ALICE);
  assert.equal(job.status, 'auth_deleted');
  assert.equal(job.bucket, BUCKET);
  assert.equal(job.cleanup_not_before, null);
  assert.equal((await stampThenFinalize(ctx)).finalized, 1);
  assert.equal(ctx.bucket.objects.has(key), false);
});

test('the job table being unavailable fails closed before anything is deleted', async () => {
  const ctx = setup({ bucketKeys: [`profiles/${ALICE}/a1.jpg`] });
  ctx.supabase.jobsUnavailable = true;
  const result = await callDelete(ctx, { authorization: `Bearer ${ctx.supabase.issue(ALICE)}` });
  assert.equal(result.status, 503);
  assert.deepEqual(result.body, { error: 'service_unavailable' });
  assert.equal(ctx.bucket.deleteCalls.length, 0);
  assert.equal(ctx.supabase.users.has(ALICE), true);
});

test('the inventory pages through large media sets', async () => {
  const ctx = setup();
  ctx.supabase.media = Array.from({ length: 1203 }, (_, index) => mediaRow(ALICE, `m${String(index).padStart(5, '0')}`));
  for (const row of ctx.supabase.media) ctx.bucket.objects.add(row.object_key);
  const result = await callDelete(ctx, { authorization: `Bearer ${ctx.supabase.issue(ALICE)}` });
  assert.equal(result.status, 200);
  assert.equal(result.body.mediaObjectsRemoved, 1203);
  assert.equal(ctx.bucket.objects.size, 0);
});

test('a malformed body or missing configuration is refused without side effects', async () => {
  const malformed = setup();
  assert.deepEqual(
    (await callDelete(malformed, { authorization: `Bearer ${malformed.supabase.issue(ALICE)}`, body: 'not json' })).body,
    { error: 'invalid_request' },
  );
  assert.equal(malformed.supabase.jobs.length, 0);

  const unconfigured = setup();
  delete unconfigured.env.SUPABASE_SECRET_KEY;
  const result = await callDelete(unconfigured, { authorization: `Bearer ${unconfigured.supabase.issue(ALICE)}` });
  assert.equal(result.status, 503);
  assert.equal(unconfigured.supabase.calls.length, 0);
});

// ===========================================================================
// Upload quarantine and the signed PUT race
// ===========================================================================

test('/authorize refuses to sign while a deletion job exists, and fails closed', async () => {
  const ctx = setup();
  await assertUploadsAllowed(ALICE, ctx.env, ctx.supabase.fetch);

  ctx.supabase.insertJob({ user_id: ALICE });
  await rejects(authorizeUpload(ctx, ALICE, `profiles/${ALICE}/x.jpg`), 'deletion_in_progress');
  await assertUploadsAllowed(BOB, ctx.env, ctx.supabase.fetch);

  ctx.supabase.jobsUnavailable = true;
  await rejects(assertUploadsAllowed(BOB, ctx.env, ctx.supabase.fetch), 'service_unavailable');
});

test('a signature dated later than the quarantine check allows is refused', () => {
  const checkedAt = START;
  assert.doesNotThrow(() => assertPresignedWithin(presigned('k', checkedAt + MAX_SIGNING_DELAY_MS), checkedAt + MAX_SIGNING_DELAY_MS));
  assert.throws(
    () => assertPresignedWithin(presigned('k', checkedAt + MAX_SIGNING_DELAY_MS + 1000), checkedAt + MAX_SIGNING_DELAY_MS),
    (error) => error.code === 'service_unavailable',
  );
  assert.throws(() => assertPresignedWithin('https://r2.test/k?X-Amz-Signature=x', checkedAt), (error) => error.code === 'service_unavailable');
});

test('signed PUT race T0-T4: a late upload after auth deletion is always finalized', async () => {
  const key = `profiles/${ALICE}/in-flight.jpg`;
  const ctx = setup({ bucketKeys: [`profiles/${ALICE}/avatar.jpg`] });

  // T0: /authorize issues a URL just before deletion begins, signed as late as
  // the Worker allows.
  const issued = await authorizeUpload(ctx, ALICE, key, { signingDelayMs: MAX_SIGNING_DELAY_MS });

  // T1-T2: the deletion runs a second later and removes the auth user.
  ctx.clock.advance(1000);
  assert.equal((await callDelete(ctx, { authorization: `Bearer ${ctx.supabase.issue(ALICE)}` })).status, 200);

  // The very next cron run stamps the job. Even at its earliest, the stamp
  // leaves the full window after the latest possible URL expiry.
  assert.equal((await finalize(ctx)).stamped, 1);
  const job = ctx.supabase.job(ALICE);
  const notBefore = Date.parse(job.cleanup_not_before);
  assert.ok(notBefore - issued.expiresAt >= FINALIZER_SAFETY_MARGIN_MS, 'margin after the latest URL expiry');

  // No new URL can be issued now.
  await rejects(authorizeUpload(ctx, ALICE, `profiles/${ALICE}/new.jpg`), 'deletion_in_progress');

  // T3: the still-valid URL is used just before it expires.
  ctx.clock.ms = issued.expiresAt - 1000;
  ctx.bucket.objects.add(key);

  // A finalizer run before cleanup_not_before leaves the job and object alone.
  assert.deepEqual(await finalize(ctx), EMPTY_SUMMARY);
  assert.ok(ctx.supabase.job(ALICE));
  assert.ok(ctx.bucket.objects.has(key));

  // T4 is prevented: the first run at cleanup_not_before removes it.
  ctx.clock.ms = notBefore;
  const summary = await finalize(ctx);
  assert.equal(summary.finalized, 1);
  assert.equal(ctx.bucket.objects.has(key), false);
  assert.equal(ctx.supabase.job(ALICE), null);
  assert.ok(ctx.clock.ms > issued.expiresAt, 'no URL for the prefix is valid any more');
});

test('the finalization stamp is read after the jobs are listed, not before', async () => {
  const ctx = setup();
  ctx.supabase.insertJob({ user_id: ALICE, status: 'auth_deleted', auth_deleted_at: new Date(START).toISOString() });
  const originalFetch = ctx.supabase.fetch;
  ctx.supabase.fetch = async (url, init) => {
    const response = await originalFetch(url, init);
    // The listing takes 30 s to come back.
    if (String(url).includes('cleanup_not_before=is.null')) ctx.clock.advance(30 * 1000);
    return response;
  };
  await finalize(ctx);
  assert.equal(Date.parse(ctx.supabase.job(ALICE).cleanup_not_before), START + 30 * 1000 + CLEANUP_WINDOW_MS);
});

test('the window is the longest PUT URL life plus an explicit margin', () => {
  assert.equal(SIGNED_PUT_TTL_SECONDS, 300);
  assert.equal(MAX_SIGNING_DELAY_MS, 60 * 1000);
  assert.equal(FINALIZER_SAFETY_MARGIN_MS, 120 * 1000);
  assert.equal(CLEANUP_WINDOW_MS, 480 * 1000);
});

// ===========================================================================
// Scheduled finalizer
// ===========================================================================

test('the finalizer acts only on due jobs and only inside each job\'s own prefix', async () => {
  const ctx = setup({ bucketKeys: [`profiles/${ALICE}/late.jpg`, `profiles/${BOB}/b1.jpg`] });
  ctx.supabase.insertJob({ user_id: ALICE, status: 'auth_deleted', auth_deleted_at: new Date(START).toISOString() });

  assert.deepEqual(await finalize(ctx), { ...EMPTY_SUMMARY, stamped: 1 });
  assert.equal(ctx.bucket.objects.size, 2);

  ctx.clock.advance(CLEANUP_WINDOW_MS - 1000);
  assert.deepEqual(await finalize(ctx), EMPTY_SUMMARY);
  assert.equal(ctx.bucket.objects.size, 2);

  ctx.clock.advance(1000);
  assert.equal((await finalize(ctx)).finalized, 1);
  assert.equal(ctx.bucket.objects.has(`profiles/${ALICE}/late.jpg`), false);
  assert.equal(ctx.bucket.objects.has(`profiles/${BOB}/b1.jpg`), true);
  assert.equal(ctx.supabase.callsTo('/rest/v1/media_objects').length, 0);
  assert.equal(ctx.supabase.callsTo('/auth/v1/user').length, 0, 'no client identity is involved');
});

test('a failed finalization is recorded and retried until it succeeds', async () => {
  const ctx = setup({ bucketKeys: [`profiles/${ALICE}/late.jpg`] });
  ctx.supabase.insertJob({ user_id: ALICE, status: 'auth_deleted', auth_deleted_at: new Date(START).toISOString() });
  await finalize(ctx);
  ctx.clock.advance(CLEANUP_WINDOW_MS);

  ctx.bucket.failDeletes = true;
  assert.equal((await finalize(ctx)).cleanupFailed, 1);
  assert.equal(ctx.supabase.job(ALICE).status, 'cleanup_failed');
  assert.equal(ctx.supabase.job(ALICE).cleanup_attempts, 1);
  assert.equal(ctx.supabase.job(ALICE).last_error_code, 'media_cleanup_failed');

  await finalize(ctx);
  assert.equal(ctx.supabase.job(ALICE).cleanup_attempts, 2);

  ctx.bucket.failDeletes = false;
  assert.equal((await finalize(ctx)).finalized, 1);
  assert.equal(ctx.supabase.job(ALICE), null);
  assert.equal(ctx.bucket.objects.size, 0);
});

test('abandoned quarantines are cancelled only when the account still exists and only after an hour', async () => {
  const ctx = setup();
  ctx.supabase.insertJob({ user_id: ALICE });

  ctx.clock.advance(ABANDONED_JOB_AFTER_MS - 1000);
  await finalize(ctx);
  assert.equal(ctx.supabase.job(ALICE).status, 'quarantined');

  ctx.clock.advance(2000);
  assert.equal((await finalize(ctx)).cancelled, 1);
  assert.equal(ctx.supabase.job(ALICE), null);
  await assertUploadsAllowed(ALICE, ctx.env, ctx.supabase.fetch);
});

test('a pending job whose account still exists is kept for an hour, then cancelled', async () => {
  const ctx = setup();
  ctx.supabase.insertJob({ user_id: ALICE, status: 'auth_delete_pending' });

  ctx.clock.advance(PENDING_RECONCILE_AFTER_MS + 1000);
  await finalize(ctx);
  assert.equal(ctx.supabase.job(ALICE).status, 'auth_delete_pending');

  ctx.clock.advance(ABANDONED_JOB_AFTER_MS);
  assert.equal((await finalize(ctx)).cancelled, 1);
  assert.equal(ctx.supabase.job(ALICE), null);
});

test('a quarantined account deleted by other means is still finalized', async () => {
  const key = `profiles/${ALICE}/a1.jpg`;
  const ctx = setup({ bucketKeys: [key] });
  ctx.supabase.insertJob({ user_id: ALICE });
  ctx.supabase.users.delete(ALICE);

  ctx.clock.advance(ABANDONED_JOB_AFTER_MS + 1000);
  assert.equal((await finalize(ctx)).reconciled, 1);
  assert.equal(ctx.supabase.job(ALICE).status, 'auth_deleted');
  assert.equal((await stampThenFinalize(ctx)).finalized, 1);
  assert.equal(ctx.bucket.objects.has(key), false);
});

test('a finalizer only touches jobs for its own bucket', async () => {
  const productionKey = `profiles/${ALICE}/a1.jpg`;
  const ctx = setup({ bucketKeys: [productionKey] });
  // A job created by a Worker bound to a different bucket (for example staging).
  ctx.supabase.insertJob({
    user_id: ALICE,
    bucket: 'broker-wallet-media-staging',
    status: 'auth_deleted',
    auth_deleted_at: new Date(START).toISOString(),
  });
  ctx.supabase.insertJob({ user_id: BOB, bucket: 'broker-wallet-media-staging' });
  ctx.supabase.users.delete(BOB);

  assert.deepEqual(await finalize(ctx), EMPTY_SUMMARY);
  ctx.clock.advance(ABANDONED_JOB_AFTER_MS * 2);
  assert.deepEqual(await finalize(ctx), EMPTY_SUMMARY);

  assert.equal(ctx.supabase.job(ALICE).cleanup_not_before, null);
  assert.equal(ctx.supabase.job(BOB).status, 'quarantined');
  assert.equal(ctx.bucket.objects.has(productionKey), true);
  assert.equal(ctx.bucket.deleteCalls.length, 0);
});

test('the finalizer never rejects, whatever fails', async () => {
  const ctx = setup();
  ctx.supabase.jobsUnavailable = true;
  assert.deepEqual(await finalize(ctx), EMPTY_SUMMARY);
  delete ctx.env.MEDIA_BUCKET;
  assert.deepEqual(await finalize(ctx), EMPTY_SUMMARY);
});

// ===========================================================================
// Job ownership across buckets (production and staging share one table)
// ===========================================================================

const STAGING_BUCKET = 'broker-wallet-media-staging';

function jobSnapshot(ctx, userId) {
  const job = ctx.supabase.job(userId);
  return job ? { ...job } : null;
}

for (const [label, workerBucket, jobBucket] of [
  ['1. a production job cannot be claimed by staging', STAGING_BUCKET, BUCKET],
  ['2. a staging job cannot be claimed by production', BUCKET, STAGING_BUCKET],
]) {
  test(`${label}; 6-7. it never reaches the auth delete or R2`, async () => {
    const key = `profiles/${ALICE}/a1.jpg`;
    const ctx = setup({ bucketKeys: [key], bucketName: workerBucket });
    ctx.supabase.insertJob({ user_id: ALICE, bucket: jobBucket, status: 'quarantined' });
    const before = jobSnapshot(ctx, ALICE);

    const result = await callDelete(ctx, { authorization: `Bearer ${ctx.supabase.issue(ALICE)}` });

    assert.equal(result.status, 409);
    assert.deepEqual(result.body, { error: 'deletion_in_progress' });
    assert.deepEqual(jobSnapshot(ctx, ALICE), before, 'the other bucket\'s job is untouched');
    assert.equal(ctx.supabase.callsTo('/auth/v1/admin/users/').length, 0);
    assert.equal(ctx.supabase.callsTo('/rest/v1/media_objects').length, 0);
    assert.equal(ctx.bucket.deleteCalls.length, 0);
    assert.equal(ctx.bucket.objects.has(key), true);
    assert.equal(ctx.supabase.users.has(ALICE), true);
    for (const call of ctx.supabase.callsTo('/rest/v1/account_deletion_jobs')) {
      assert.ok(['GET', 'POST'].includes(call.method), `no ${call.method} on another bucket's job`);
    }
  });
}

test('3. staging cannot compare-and-set a job that production took over mid-request', async () => {
  const ctx = setup({ bucketName: STAGING_BUCKET, bucketKeys: [`profiles/${ALICE}/a1.jpg`] });
  ctx.bucket.onDelete = () => {
    // While staging's R2 cleanup runs, the uid's job now belongs to production.
    const job = ctx.supabase.job(ALICE);
    if (job) job.bucket = BUCKET;
  };

  const result = await callDelete(ctx, { authorization: `Bearer ${ctx.supabase.issue(ALICE)}` });

  assert.equal(result.status, 409);
  assert.deepEqual(result.body, { error: 'deletion_in_progress' });
  const job = ctx.supabase.job(ALICE);
  assert.equal(job.bucket, BUCKET);
  assert.equal(job.status, 'quarantined', 'not advanced by staging');
  assert.equal(ctx.supabase.callsTo('/auth/v1/admin/users/').length, 0);
  assert.equal(ctx.supabase.users.has(ALICE), true);
  for (const call of ctx.supabase.callsTo('/rest/v1/account_deletion_jobs', 'PATCH')) {
    assert.match(call.search, /bucket=eq\.broker-wallet-media-staging/);
  }
});

test('4. staging cannot cancel a production job', async () => {
  const ctx = setup({ bucketName: STAGING_BUCKET, bucketKeys: [`profiles/${ALICE}/a1.jpg`] });
  ctx.bucket.failDeletes = true;
  ctx.bucket.onDelete = () => {
    const job = ctx.supabase.job(ALICE);
    if (job) job.bucket = BUCKET;
  };

  const result = await callDelete(ctx, { authorization: `Bearer ${ctx.supabase.issue(ALICE)}` });

  assert.deepEqual(result.body, { error: 'media_cleanup_failed' });
  const job = ctx.supabase.job(ALICE);
  assert.ok(job, 'the production job was not deleted by staging');
  assert.equal(job.bucket, BUCKET);
  for (const call of ctx.supabase.callsTo('/rest/v1/account_deletion_jobs', 'DELETE')) {
    assert.match(call.search, /bucket=eq\.broker-wallet-media-staging/);
  }
});

test('5. recording the auth delete never overwrites another bucket\'s job', async () => {
  const ctx = setup();
  ctx.supabase.beforeAdminDelete = () => {
    // The production job disappeared and another bucket now owns the uid.
    ctx.supabase.jobs = [];
    ctx.supabase.insertJob({ user_id: ALICE, bucket: STAGING_BUCKET, status: 'auth_delete_pending' });
  };
  const before = () => jobSnapshot(ctx, ALICE);

  const { result, lines } = await captureConsoleErrors(() =>
    callDelete(ctx, { authorization: `Bearer ${ctx.supabase.issue(ALICE)}` }),
  );

  assert.equal(result.status, 200, 'the account itself was deleted');
  const job = before();
  assert.equal(job.bucket, STAGING_BUCKET);
  assert.equal(job.status, 'auth_delete_pending');
  assert.equal(job.auth_deleted_at, null);
  assert.ok(lines.includes('[account-delete] job owned by another bucket'));
  for (const call of ctx.supabase.callsTo('/rest/v1/account_deletion_jobs', 'POST')) {
    assert.match(call.headers.Prefer, /ignore-duplicates/, 'no merge upsert is ever sent');
  }
});

test('recording the auth delete recreates an absent job only with an ignoring insert', async () => {
  const ctx = setup();
  ctx.supabase.beforeAdminDelete = () => {
    ctx.supabase.jobs = [];
  };
  const result = await callDelete(ctx, { authorization: `Bearer ${ctx.supabase.issue(ALICE)}` });
  assert.equal(result.status, 200);
  const job = ctx.supabase.job(ALICE);
  assert.equal(job.bucket, BUCKET);
  assert.equal(job.status, 'auth_deleted');
});

test('recording the auth delete accepts this bucket\'s job already reconciled by the finalizer', async () => {
  const ctx = setup();
  ctx.supabase.beforeAdminDelete = () => {
    const job = ctx.supabase.job(ALICE);
    job.status = 'auth_deleted';
    job.auth_deleted_at = ctx.clock.now().toISOString();
  };
  const { result, lines } = await captureConsoleErrors(() =>
    callDelete(ctx, { authorization: `Bearer ${ctx.supabase.issue(ALICE)}` }),
  );
  assert.equal(result.status, 200);
  assert.equal(ctx.supabase.job(ALICE).status, 'auth_deleted');
  assert.equal(lines.includes('[account-delete] job record failed'), false);
});

test('8. uploads are blocked when a deletion job exists in ANY bucket', async () => {
  const production = setup();
  production.supabase.insertJob({ user_id: ALICE, bucket: STAGING_BUCKET });
  await rejects(assertUploadsAllowed(ALICE, production.env, production.supabase.fetch), 'deletion_in_progress');

  const staging = setup({ bucketName: STAGING_BUCKET });
  staging.supabase.insertJob({ user_id: ALICE, bucket: BUCKET });
  await rejects(assertUploadsAllowed(ALICE, staging.env, staging.supabase.fetch), 'deletion_in_progress');
});

test('9. a same-bucket quarantined job left by an earlier attempt is safely reused', async () => {
  const key = `profiles/${ALICE}/a1.jpg`;
  const ctx = setup({ bucketKeys: [key] });
  ctx.supabase.insertJob({ user_id: ALICE, status: 'quarantined' });

  const result = await callDelete(ctx, { authorization: `Bearer ${ctx.supabase.issue(ALICE)}` });

  assert.equal(result.status, 200);
  assert.equal(ctx.supabase.job(ALICE).status, 'auth_deleted');
  assert.equal(ctx.supabase.job(ALICE).bucket, BUCKET);
  assert.equal(ctx.bucket.objects.has(key), false);
});

test('10-12. each finalizer finalizes its own bucket\'s jobs and never the other\'s', async () => {
  const stagingKey = `profiles/${ALICE}/late.jpg`;
  const productionKey = `profiles/${BOB}/late.jpg`;
  const staging = setup({ bucketName: STAGING_BUCKET, bucketKeys: [stagingKey] });
  const production = setup({ bucketKeys: [productionKey] });
  // One shared job table.
  production.supabase = staging.supabase;
  production.clock = staging.clock;
  staging.supabase.insertJob({
    user_id: ALICE,
    bucket: STAGING_BUCKET,
    status: 'auth_deleted',
    auth_deleted_at: new Date(START).toISOString(),
  });
  staging.supabase.insertJob({
    user_id: BOB,
    bucket: BUCKET,
    status: 'auth_deleted',
    auth_deleted_at: new Date(START).toISOString(),
  });

  // The staging cron alone: only the staging job is stamped and finalized.
  assert.equal((await finalize(staging)).stamped, 1);
  assert.equal(staging.supabase.job(BOB).cleanup_not_before, null);
  staging.clock.advance(CLEANUP_WINDOW_MS);
  assert.equal((await finalize(staging)).finalized, 1);
  assert.equal(staging.supabase.job(ALICE), null);
  assert.equal(staging.bucket.objects.has(stagingKey), false);
  assert.ok(staging.supabase.job(BOB), 'production job untouched by staging');
  assert.equal(production.bucket.objects.has(productionKey), true);

  // 10. Production still finalizes its own job normally.
  assert.equal((await stampThenFinalize(production)).finalized, 1);
  assert.equal(production.supabase.job(BOB), null);
  assert.equal(production.bucket.objects.has(productionKey), false);
});

// ===========================================================================
// Leaks
// ===========================================================================

test('responses and logs never contain secrets, tokens, passwords, ids or object keys', async () => {
  const scenarios = [
    (ctx) => {
      ctx.supabase.media = [mediaRow(ALICE, 'a1')];
      ctx.bucket.objects.add(`profiles/${ALICE}/a1.jpg`);
    },
    (ctx) => {
      ctx.supabase.passwords.get('alice@example.test').password = 'something-else';
    },
    (ctx) => {
      ctx.supabase.media = [mediaRow(ALICE, 'a1', { bucket: 'elsewhere' })];
    },
    (ctx) => {
      ctx.supabase.adminDeleteBehaviour = 'fail';
    },
    (ctx) => {
      ctx.supabase.adminDeleteBehaviour = 'throw';
      ctx.supabase.adminGetBehaviour = 'fail';
    },
    (ctx) => {
      ctx.env.MEDIA_BUCKET.list = () => {
        throw new Error(`boom ${SECRET} ${PASSWORD} profiles/${ALICE}`);
      };
    },
  ];

  for (const prepare of scenarios) {
    const ctx = setup();
    prepare(ctx);
    const issued = ctx.supabase.issue(ALICE);
    const { result, lines } = await captureConsoleErrors(async () => {
      const response = await callDelete(ctx, { authorization: `Bearer ${issued}` });
      ctx.clock.advance(ABANDONED_JOB_AFTER_MS * 2);
      await finalize(ctx);
      return response;
    });
    const forbidden = [SECRET, PASSWORD, issued, 'verification-access-token', `profiles/${ALICE}`, ALICE, 'alice@example.test'];
    for (const value of forbidden) {
      assert.equal(result.text.includes(value), false, `response leaked ${value}`);
      for (const line of lines) assert.equal(line.includes(value), false, `log leaked ${value}`);
    }
  }
});

// ===========================================================================
// Phone accounts (Model X, C4): POST /account/delete/challenge + { code }
// ===========================================================================

async function callChallenge(ctx, { authorization } = {}) {
  const headers = new Headers({ 'Content-Type': 'application/json', 'CF-Connecting-IP': '198.51.100.9' });
  if (authorization !== undefined) headers.set('Authorization', authorization);
  const request = new Request('https://media-api.test/account/delete/challenge', { method: 'POST', headers, body: '{}' });
  const response = await handleAccountDeletionChallenge(request, ctx.env, { respond, fetchImpl: ctx.supabase.fetch });
  const text = await response.text();
  return { status: response.status, body: text ? JSON.parse(text) : null };
}

const phoneBearer = (ctx, userId = PAT, sessionId = SESSION_1, amr) =>
  `Bearer ${ctx.supabase.issue(userId, amr, sessionId)}`;

test('phone: the challenge sends a code to the account\'s own confirmed number, bound to this session', async () => {
  const ctx = setup();
  const result = await callChallenge(ctx, { authorization: phoneBearer(ctx) });
  assert.equal(result.status, 200);
  assert.deepEqual(result.body, { status: 'code_sent', expiresInSeconds: 600 });
  const issue = ctx.supabase.callsTo('/rest/v1/rpc/account_reauth_challenge_issue')[0];
  assert.deepEqual(JSON.parse(issue.body), {
    p_user: PAT, p_session: SESSION_1, p_purpose: 'account_deletion', p_method: 'phone', p_nonce_hash: null,
  });
  const otp = ctx.supabase.callsTo('/auth/v1/otp');
  assert.equal(otp.length, 1);
  assert.deepEqual(JSON.parse(otp[0].body), { phone: PAT_PHONE, create_user: false });
  assert.equal(otp[0].headers['Sb-Forwarded-For'], '198.51.100.9');
  assert.equal(ctx.supabase.users.has(PAT), true, 'a challenge deletes nothing');
});

test('phone: an email account gets no challenge and no SMS', async () => {
  const ctx = setup();
  const result = await callChallenge(ctx, { authorization: `Bearer ${ctx.supabase.issue(ALICE, undefined, SESSION_1)}` });
  assert.equal(result.status, 409);
  assert.deepEqual(result.body, { error: 'reauthentication_unsupported' });
  assert.equal(ctx.supabase.callsTo('/auth/v1/otp').length, 0);
  assert.equal(ctx.supabase.callsTo('/rest/v1/rpc/account_reauth_challenge_issue').length, 0);
});

test('phone: a superseded session or a recovery session cannot ask for a code', async () => {
  const superseded = setup();
  superseded.supabase.activeSessionAllowed = false;
  let result = await callChallenge(superseded, { authorization: phoneBearer(superseded) });
  assert.equal(result.status, 403);
  assert.deepEqual(result.body, { error: 'session_superseded' });
  assert.equal(superseded.supabase.callsTo('/auth/v1/otp').length, 0);

  const recovery = setup();
  result = await callChallenge(recovery, {
    authorization: phoneBearer(recovery, PAT, SESSION_1, [{ method: 'recovery', timestamp: 1 }]),
  });
  assert.equal(result.status, 403);
  assert.deepEqual(result.body, { error: 'recovery_session' });
  assert.equal(recovery.supabase.callsTo('/auth/v1/otp').length, 0);

  const noToken = setup();
  result = await callChallenge(noToken, {});
  assert.equal(result.status, 401);
  assert.equal(noToken.supabase.calls.length, 0);
});

test('phone: challenge refusals and SMS failures are fixed outcomes', async () => {
  const limited = setup();
  limited.supabase.challengeIssueRefusal = 'too_many_requests';
  let result = await callChallenge(limited, { authorization: phoneBearer(limited) });
  assert.equal(result.status, 429);
  assert.deepEqual(result.body, { error: 'rate_limited' });
  assert.equal(limited.supabase.callsTo('/auth/v1/otp').length, 0, 'no SMS past the limit');

  const off = setup();
  off.supabase.otpStatus = 422; // Phone provider off, or the number refused
  result = await callChallenge(off, { authorization: phoneBearer(off) });
  assert.equal(result.status, 503);
  assert.deepEqual(result.body, { error: 'verification_unavailable' });

  const slow = setup();
  slow.supabase.otpStatus = 429;
  result = await callChallenge(slow, { authorization: phoneBearer(slow) });
  assert.equal(result.status, 429);

  const noSession = setup();
  result = await callChallenge(noSession, { authorization: `Bearer ${noSession.supabase.issue(PAT)}` });
  assert.equal(result.status, 401, 'a token without a session id is refused');
});

test('phone: a valid code deletes exactly this account through the existing lifecycle', async () => {
  const patKey = `profiles/${PAT}/p1.jpg`;
  const ctx = setup({ bucketKeys: [patKey, `profiles/${ALICE}/a1.jpg`] });
  ctx.supabase.media = [mediaRow(PAT, 'p1'), mediaRow(ALICE, 'a1')];
  const authorization = phoneBearer(ctx);
  await callChallenge(ctx, { authorization });

  const result = await callDelete(ctx, { authorization, body: { code: SMS_CODE } });

  assert.equal(result.status, 200, result.text);
  assert.deepEqual(result.body, { status: 'deleted', mediaObjectsRemoved: 1 });
  assert.equal(ctx.supabase.users.has(PAT), false);
  assert.equal(ctx.supabase.users.has(ALICE), true);
  assert.equal(ctx.bucket.objects.has(patKey), false);
  assert.equal(ctx.supabase.job(PAT).status, 'auth_deleted');
  const verify = ctx.supabase.callsTo('/auth/v1/verify')[0];
  assert.deepEqual(JSON.parse(verify.body), { type: 'sms', phone: PAT_PHONE, token: SMS_CODE });
  const revoke = ctx.supabase.callsTo('/auth/v1/logout')[0];
  assert.equal(revoke.headers.Authorization, 'Bearer phone-check-session', 'the check session is revoked');
  const order = ctx.supabase.calls.map((call) => call.path);
  assert.ok(order.indexOf('/auth/v1/logout') < order.indexOf('/rest/v1/rpc/account_reauth_challenge_consume'));
  assert.ok(order.indexOf('/rest/v1/rpc/account_reauth_challenge_consume') < order.indexOf('/rest/v1/account_deletion_jobs'));
  assert.equal(ctx.supabase.callsTo('/auth/v1/token').length, 0, 'no password involved');
});

test('phone: a wrong code deletes nothing and can be corrected', async () => {
  const ctx = setup();
  const authorization = phoneBearer(ctx);
  await callChallenge(ctx, { authorization });
  const wrong = await callDelete(ctx, { authorization, body: { code: '999999' } });
  assert.equal(wrong.status, 403);
  assert.deepEqual(wrong.body, { error: 'reauthentication_failed' });
  assert.equal(ctx.supabase.job(PAT), null, 'no job was claimed');
  assert.equal(ctx.supabase.users.has(PAT), true);
  const right = await callDelete(ctx, { authorization, body: { code: SMS_CODE } });
  assert.equal(right.status, 200);
  assert.equal(ctx.supabase.challenges.get(PAT).attempts, 2, 'both codes were counted');
});

test('phone: without a challenge from this session nothing is checked or deleted', async () => {
  const none = setup();
  let result = await callDelete(none, { authorization: phoneBearer(none), body: { code: SMS_CODE } });
  assert.equal(result.status, 409);
  assert.deepEqual(result.body, { error: 'challenge_required' });
  assert.equal(none.supabase.callsTo('/auth/v1/verify').length, 0);

  // The code was requested from session 1; session 2 is now current.
  const other = setup();
  await callChallenge(other, { authorization: phoneBearer(other, PAT, SESSION_1) });
  result = await callDelete(other, { authorization: phoneBearer(other, PAT, SESSION_2), body: { code: SMS_CODE } });
  assert.equal(result.status, 409);
  assert.equal(other.supabase.callsTo('/auth/v1/verify').length, 0);
  assert.equal(other.supabase.users.has(PAT), true);
});

test('phone: a superseded session cannot use a code, even the right one', async () => {
  const ctx = setup();
  const authorization = phoneBearer(ctx);
  await callChallenge(ctx, { authorization });
  ctx.supabase.activeSessionAllowed = false;
  const result = await callDelete(ctx, { authorization, body: { code: SMS_CODE } });
  assert.equal(result.status, 403);
  assert.deepEqual(result.body, { error: 'session_superseded' });
  assert.equal(ctx.supabase.callsTo('/rest/v1/rpc/account_reauth_challenge_attempt').length, 0);
  assert.equal(ctx.supabase.users.has(PAT), true);
});

test('phone: an expired or exhausted challenge never reaches Supabase Auth', async () => {
  const expired = setup();
  let authorization = phoneBearer(expired);
  await callChallenge(expired, { authorization });
  expired.supabase.challenges.get(PAT).expired = true;
  let result = await callDelete(expired, { authorization, body: { code: SMS_CODE } });
  assert.equal(result.status, 410);
  assert.deepEqual(result.body, { error: 'challenge_expired' });

  const exhausted = setup();
  authorization = phoneBearer(exhausted);
  await callChallenge(exhausted, { authorization });
  exhausted.supabase.challenges.get(PAT).attempts = 5;
  result = await callDelete(exhausted, { authorization, body: { code: SMS_CODE } });
  assert.equal(result.status, 429);
  assert.deepEqual(result.body, { error: 'too_many_attempts' });
  for (const ctx of [expired, exhausted]) {
    assert.equal(ctx.supabase.callsTo('/auth/v1/verify').length, 0);
    assert.equal(ctx.supabase.users.has(PAT), true);
  }
});

test('phone: a used challenge cannot be replayed', async () => {
  const ctx = setup();
  const authorization = phoneBearer(ctx);
  await callChallenge(ctx, { authorization });
  ctx.supabase.consumeOverride = false; // another request used it first
  const result = await callDelete(ctx, { authorization, body: { code: SMS_CODE } });
  assert.equal(result.status, 409);
  assert.deepEqual(result.body, { error: 'challenge_required' });
  assert.equal(ctx.supabase.job(PAT), null);
  assert.equal(ctx.supabase.users.has(PAT), true);
});

test('phone: if the check session cannot be revoked, nothing is deleted', async () => {
  const ctx = setup();
  ctx.supabase.revokeOk = false;
  const authorization = phoneBearer(ctx);
  await callChallenge(ctx, { authorization });
  const result = await callDelete(ctx, { authorization, body: { code: SMS_CODE } });
  assert.equal(result.status, 503);
  assert.equal(ctx.supabase.callsTo('/rest/v1/rpc/account_reauth_challenge_consume').length, 0);
  assert.equal(ctx.supabase.users.has(PAT), true);
});

test('phone: a check session for another account is revoked and refused', async () => {
  const ctx = setup();
  ctx.supabase.verifyUserOverride = BOB;
  const authorization = phoneBearer(ctx);
  await callChallenge(ctx, { authorization });
  const result = await callDelete(ctx, { authorization, body: { code: SMS_CODE } });
  assert.equal(result.status, 403);
  assert.deepEqual(result.body, { error: 'account_mismatch' });
  assert.equal(ctx.supabase.callsTo('/auth/v1/logout').length, 1);
  assert.equal(ctx.supabase.users.has(PAT), true);
  assert.equal(ctx.supabase.users.has(BOB), true);
});

test('phone: a malformed code is refused before any check', async () => {
  const ctx = setup();
  const authorization = phoneBearer(ctx);
  await callChallenge(ctx, { authorization });
  for (const code of ['12', 'abcdef', 123456, '', '12345678901']) {
    const result = await callDelete(ctx, { authorization, body: { code } });
    assert.equal(result.status, 403, String(code));
  }
  assert.equal(ctx.supabase.callsTo('/rest/v1/rpc/account_reauth_challenge_attempt').length, 0);
  assert.equal(ctx.supabase.callsTo('/auth/v1/verify').length, 0);
});

test('phone: a phone account that added an email can delete with its password or with a code', async () => {
  const byPassword = setup();
  let result = await callDelete(byPassword, {
    authorization: phoneBearer(byPassword, PAM), body: { password: 'Pam-Password-1' },
  });
  assert.equal(result.status, 200, result.text);
  assert.equal(byPassword.supabase.callsTo('/auth/v1/otp').length, 0);

  // No password set (or forgotten): the code still works.
  const byCode = setup();
  byCode.supabase.passwords.delete('pam@example.test');
  const authorization = phoneBearer(byCode, PAM);
  const noPassword = await callDelete(byCode, { authorization, body: { password: 'anything' } });
  assert.equal(noPassword.status, 403);
  await callChallenge(byCode, { authorization });
  result = await callDelete(byCode, { authorization, body: { code: SMS_CODE } });
  assert.equal(result.status, 200, result.text);
  assert.deepEqual(JSON.parse(byCode.supabase.callsTo('/auth/v1/otp')[0].body), { phone: PAM_PHONE, create_user: false });
});

test('phone: an email account sending a code gets nothing new; its password path is unchanged', async () => {
  const ctx = setup();
  const result = await callDelete(ctx, { authorization: `Bearer ${ctx.supabase.issue(ALICE, undefined, SESSION_1)}`, body: { code: SMS_CODE } });
  assert.equal(result.status, 409);
  assert.deepEqual(result.body, { error: 'reauthentication_unsupported' });
  assert.equal(ctx.supabase.callsTo('/auth/v1/verify').length, 0);
  assert.equal(ctx.supabase.users.has(ALICE), true);

  // A body with a password always takes the password path, a code alongside is ignored.
  const both = setup();
  const deleted = await callDelete(both, {
    authorization: `Bearer ${both.supabase.issue(ALICE)}`, body: { password: PASSWORD, code: SMS_CODE },
  });
  assert.equal(deleted.status, 200);
  assert.equal(both.supabase.callsTo('/auth/v1/verify').length, 0);
  assert.equal(both.supabase.callsTo('/auth/v1/token').length, 1);
});

test('phone: nothing about the number, code or session is logged', async () => {
  const ctx = setup();
  const authorization = phoneBearer(ctx);
  const { lines } = await captureConsoleErrors(async () => {
    await callChallenge(ctx, { authorization });
    await callDelete(ctx, { authorization, body: { code: '999999' } });
    ctx.supabase.otpStatus = 422;
    await callChallenge(ctx, { authorization });
  });
  const text = lines.join('\n');
  assert.ok(lines.length >= 2);
  for (const secret of [PAT_PHONE, '999999', SMS_CODE, PAT, SESSION_1, 'phone-check-session', 'Bearer']) {
    assert.equal(text.includes(secret), false, secret);
  }
});

// ===========================================================================
// Task 02D: Google and Apple proofs, Apple revocation, Supabase Storage
// cleanup, the confirmed auth delete and strict check-session revocation
// ===========================================================================

const GIA = '55555555-5555-4555-8555-555555555555'; // Google only
const APL = '66666666-6666-4666-8666-666666666666'; // Apple only
const LNK = '77777777-7777-4777-8777-777777777777'; // email + linked Apple identity
const GIA_SUB = '109876543210987654321';
const OTHER_GOOGLE_SUB = '100000000000000000001';
const APL_SUB = '001234.abcdef0123456789abcdef0123456789.0123';
const LNK_SUB = '001234.fedcba9876543210fedcba9876543210.3210';
const OTHER_APPLE_SUB = '009999.99999999999999999999999999999999.9999';
const WEB_CLIENT = 'web-client.apps.googleusercontent.com';
const IOS_CLIENT = 'ios-client.apps.googleusercontent.com';
const BUNDLE_ID = 'com.nmodigital.brokerwallet';
const TEAM_ID = 'TEAMID1234';
const KEY_ID = 'KEYID12345';
const APPLE_CODE = 'c0de.apple.authorization.0001';

const RSA = { name: 'RSASSA-PKCS1-v1_5', modulusLength: 2048, publicExponent: new Uint8Array([1, 0, 1]), hash: 'SHA-256' };
const googleSigningKey = await crypto.subtle.generateKey(RSA, true, ['sign', 'verify']);
const appleSigningKey = await crypto.subtle.generateKey(RSA, true, ['sign', 'verify']);
const strangerSigningKey = await crypto.subtle.generateKey(RSA, true, ['sign', 'verify']);
const appleClientKey = await crypto.subtle.generateKey({ name: 'ECDSA', namedCurve: 'P-256' }, true, ['sign', 'verify']);

function b64u(bytes) {
  return Buffer.from(bytes).toString('base64url');
}

async function publicJwk(pair, kid) {
  const jwk = await crypto.subtle.exportKey('jwk', pair.publicKey);
  return { kty: 'RSA', n: jwk.n, e: jwk.e, kid, alg: 'RS256', use: 'sig' };
}

async function signJwt(pair, header, payload) {
  const input = `${base64Url(header)}.${base64Url(payload)}`;
  const signature = await crypto.subtle.sign('RSASSA-PKCS1-v1_5', pair.privateKey, new TextEncoder().encode(input));
  return `${input}.${b64u(new Uint8Array(signature))}`;
}

const GOOGLE_JWKS = [await publicJwk(googleSigningKey, 'g1')];
const APPLE_JWKS = [await publicJwk(appleSigningKey, 'a1')];
const applePkcs8 = new Uint8Array(await crypto.subtle.exportKey('pkcs8', appleClientKey.privateKey));
const APPLE_PEM = `-----BEGIN PRIVATE KEY-----\n${Buffer.from(applePkcs8).toString('base64').match(/.{1,64}/g).join('\n')}\n-----END PRIVATE KEY-----\n`;

const PROVIDER_ENV = {
  GOOGLE_CLIENT_IDS: `${WEB_CLIENT}, ${IOS_CLIENT}`,
  APPLE_CLIENT_IDS: BUNDLE_ID,
  APPLE_TEAM_ID: TEAM_ID,
  APPLE_KEY_ID: KEY_ID,
  APPLE_PRIVATE_KEY: APPLE_PEM,
};

function decodeSegment(segment) {
  return JSON.parse(Buffer.from(segment, 'base64url').toString());
}

/** Google's key endpoint and Apple's key, token and revoke endpoints. */
class FakeProviders {
  constructor(ctx) {
    this.ctx = ctx;
    this.googleJwksStatus = 200;
    this.appleJwksStatus = 200;
    this.jwksCalls = { google: 0, apple: 0 };
    // Authorization codes Apple issued: code -> the Apple subject it belongs to.
    this.appleCodes = new Map([[APPLE_CODE, APL_SUB]]);
    this.usedCodes = new Set();
    this.tokenStatus = null;
    this.revokeStatus = 200;
    this.revoked = [];
    this.tokenCalls = 0;
    this.revokeCalls = 0;
    this.onRevoke = null;
    this.calls = [];
  }

  async verifyClientSecret(secret, clientId) {
    const [header, payload, signature] = secret.split('.');
    const h = decodeSegment(header);
    const p = decodeSegment(payload);
    const valid = await crypto.subtle.verify(
      { name: 'ECDSA', hash: 'SHA-256' },
      appleClientKey.publicKey,
      Buffer.from(signature, 'base64url'),
      new TextEncoder().encode(`${header}.${payload}`),
    );
    return valid && h.alg === 'ES256' && h.kid === KEY_ID && p.iss === TEAM_ID && p.sub === clientId &&
      p.aud === 'https://appleid.apple.com' && p.exp > p.iat && p.exp - p.iat <= 15777000;
  }

  fetch = async (url, init = {}) => {
    const method = init.method ?? 'GET';
    this.calls.push({ url, method });
    if (url === GOOGLE_JWKS_URL) {
      this.jwksCalls.google += 1;
      if (this.googleJwksStatus !== 200) return json({}, this.googleJwksStatus);
      return new Response(JSON.stringify({ keys: GOOGLE_JWKS }), {
        status: 200, headers: { 'Content-Type': 'application/json', 'Cache-Control': 'public, max-age=3600' },
      });
    }
    if (url === APPLE_JWKS_URL) {
      this.jwksCalls.apple += 1;
      if (this.appleJwksStatus !== 200) return json({}, this.appleJwksStatus);
      return json({ keys: APPLE_JWKS });
    }
    if (url === APPLE_TOKEN_URL || url === APPLE_REVOKE_URL) {
      assert.equal(method, 'POST');
      assert.equal(init.headers['Content-Type'], 'application/x-www-form-urlencoded');
      const form = new URLSearchParams(init.body);
      if (!(await this.verifyClientSecret(form.get('client_secret'), form.get('client_id')))) {
        return json({ error: 'invalid_client' }, 400);
      }
      if (url === APPLE_TOKEN_URL) {
        this.tokenCalls += 1;
        if (this.tokenStatus) return json({ error: 'server_error' }, this.tokenStatus);
        assert.equal(form.get('grant_type'), 'authorization_code');
        const code = form.get('code');
        const sub = this.appleCodes.get(code);
        if (!sub || this.usedCodes.has(code)) return json({ error: 'invalid_grant' }, 400);
        this.usedCodes.add(code);
        return json({
          access_token: `apple-access-${sub}`,
          refresh_token: `apple-refresh-${sub}`,
          token_type: 'Bearer',
          expires_in: 3600,
          id_token: `${base64Url({ alg: 'RS256', kid: 'a1' })}.${base64Url({ sub, aud: form.get('client_id') })}.sig`,
        });
      }
      this.revokeCalls += 1;
      this.onRevoke?.();
      if (this.revokeStatus !== 200) return json({ error: 'invalid_request' }, this.revokeStatus);
      this.revoked.push({ token: form.get('token'), hint: form.get('token_type_hint'), clientId: form.get('client_id') });
      return new Response(null, { status: 200 });
    }
    throw new Error(`unexpected provider request ${method} ${url}`);
  };
}

function isProviderUrl(url) {
  return url.startsWith('https://www.googleapis.com/') || url.startsWith('https://appleid.apple.com/');
}

function providerSetup(options) {
  resetProviderKeyCache();
  const ctx = setup(options);
  Object.assign(ctx.env, PROVIDER_ENV);
  ctx.providers = new FakeProviders(ctx);
  ctx.fetch = (url, init) => (isProviderUrl(url) ? ctx.providers.fetch(url, init) : ctx.supabase.fetch(url, init));
  ctx.supabase.users.set(GIA, {
    id: GIA, email: 'gia@gmail.example.test',
    identities: [{ provider: 'google', id: GIA_SUB, identity_data: { sub: GIA_SUB } }],
  });
  ctx.supabase.users.set(APL, {
    id: APL, email: 'apl@privaterelay.example.test',
    identities: [{ provider: 'apple', id: APL_SUB, identity_data: { sub: APL_SUB } }],
  });
  ctx.supabase.users.set(LNK, {
    id: LNK, email: 'lnk@example.test',
    identities: [{ provider: 'email' }, { provider: 'apple', id: LNK_SUB, identity_data: { sub: LNK_SUB } }],
  });
  ctx.supabase.passwords.set('lnk@example.test', { password: 'Lnk-Password-1', userId: LNK });
  return ctx;
}

const bearerFor = (ctx, userId, sessionId = SESSION_1) =>
  `Bearer ${ctx.supabase.issue(userId, [{ method: 'oauth', timestamp: 1 }], sessionId)}`;

async function challengeP(ctx, { authorization, body }) {
  const headers = new Headers({ 'Content-Type': 'application/json' });
  if (authorization !== undefined) headers.set('Authorization', authorization);
  const request = new Request('https://media-api.test/account/delete/challenge', {
    method: 'POST', headers, body: body === undefined ? '' : JSON.stringify(body),
  });
  const response = await handleAccountDeletionChallenge(request, ctx.env, { respond, fetchImpl: ctx.fetch });
  const text = await response.text();
  return { status: response.status, text, body: text ? JSON.parse(text) : null };
}

async function deleteP(ctx, { authorization, body }) {
  const request = new Request('https://media-api.test/account/delete', {
    method: 'POST',
    headers: new Headers({ 'Content-Type': 'application/json', Authorization: authorization }),
    body: JSON.stringify(body),
  });
  const response = await handleAccountDeletion(request, ctx.env, { respond, fetchImpl: ctx.fetch, now: ctx.clock.now });
  const text = await response.text();
  return { status: response.status, text, body: text ? JSON.parse(text) : null };
}

const nowSeconds = (ctx) => Math.floor(ctx.clock.ms / 1000);

function googleToken(ctx, overrides = {}, { pair = googleSigningKey, header = {} } = {}) {
  const iat = nowSeconds(ctx);
  return signJwt(pair, { alg: 'RS256', kid: 'g1', typ: 'JWT', ...header }, {
    iss: 'https://accounts.google.com', aud: WEB_CLIENT, azp: 'android-client', sub: GIA_SUB,
    email: 'gia@gmail.example.test', email_verified: true, nonce: 'process-nonce-hash', iat, exp: iat + 3600, ...overrides,
  });
}

function appleToken(ctx, nonceHash, overrides = {}, { pair = appleSigningKey } = {}) {
  const iat = nowSeconds(ctx);
  return signJwt(pair, { alg: 'RS256', kid: 'a1' }, {
    iss: 'https://appleid.apple.com', aud: BUNDLE_ID, sub: APL_SUB, nonce: nonceHash, nonce_supported: true,
    email: 'apl@privaterelay.example.test', iat, exp: iat + 600, ...overrides,
  });
}

/** A challenge, then the provider's sheet a few seconds later. */
async function googleChallenge(ctx, authorization) {
  const challenge = await challengeP(ctx, { authorization, body: { method: 'google' } });
  assert.equal(challenge.status, 200, challenge.text);
  ctx.clock.advance(5000);
  return challenge;
}

async function appleChallenge(ctx, authorization) {
  const challenge = await challengeP(ctx, { authorization, body: { method: 'apple' } });
  assert.equal(challenge.status, 200, challenge.text);
  ctx.clock.advance(5000);
  return { challenge, nonceHash: await sha256Hex(challenge.body.nonce) };
}

function assertNothingDeleted(ctx, userId, keys = []) {
  assert.equal(ctx.supabase.users.has(userId), true, 'the account still exists');
  assert.equal(ctx.supabase.job(userId), null, 'no deletion job is left behind');
  for (const key of keys) assert.equal(ctx.bucket.objects.has(key), true, `${key} kept`);
  assert.equal(ctx.supabase.callsTo('/auth/v1/admin/users/', 'DELETE').length, 0, 'no auth delete');
}

test('google: a fresh token for the account\'s own Google identity deletes it, without any Supabase sign-in', async () => {
  const key = `profiles/${GIA}/g1.jpg`;
  const ctx = providerSetup({ bucketKeys: [key] });
  ctx.supabase.media = [mediaRow(GIA, 'g1')];
  const authorization = bearerFor(ctx, GIA);

  const challenge = await googleChallenge(ctx, authorization);
  assert.deepEqual(challenge.body, { status: 'challenge_issued', method: 'google', expiresInSeconds: 600 });
  const issue = JSON.parse(ctx.supabase.callsTo('/rest/v1/rpc/account_reauth_challenge_issue')[0].body);
  assert.deepEqual(issue, { p_user: GIA, p_session: SESSION_1, p_purpose: 'account_deletion', p_method: 'google', p_nonce_hash: null });

  const result = await deleteP(ctx, { authorization, body: { method: 'google', idToken: await googleToken(ctx) } });
  assert.equal(result.status, 200, result.text);
  assert.deepEqual(result.body, { status: 'deleted', mediaObjectsRemoved: 1 });
  assert.equal(ctx.supabase.users.has(GIA), false);
  assert.equal(ctx.bucket.objects.has(key), false);
  for (const path of ['/auth/v1/token', '/auth/v1/verify', '/auth/v1/logout', '/auth/v1/otp']) {
    assert.equal(ctx.supabase.callsTo(path).length, 0, `${path}: the proof creates no Supabase session`);
  }

  const order = ctx.supabase.calls.map((call) => `${call.method} ${call.path}`);
  const at = (entry) => order.indexOf(entry);
  assert.ok(at('POST /rest/v1/rpc/account_reauth_challenge_attempt') < at('POST /rest/v1/rpc/account_reauth_challenge_consume'));
  assert.ok(at('POST /rest/v1/rpc/account_reauth_challenge_consume') < at('POST /rest/v1/account_deletion_jobs'));
  assert.ok(at('POST /rest/v1/account_deletion_jobs') < at('POST /rest/v1/rpc/account_storage_objects'));
  assert.ok(at('POST /rest/v1/rpc/account_storage_objects') < at(`DELETE /auth/v1/admin/users/${GIA}`));
  assert.ok(at(`DELETE /auth/v1/admin/users/${GIA}`) < order.lastIndexOf(`GET /auth/v1/admin/users/${GIA}`),
    'the auth delete is confirmed by reading the user back');
});

test('google: the iOS client is an accepted audience too', async () => {
  const ctx = providerSetup();
  const authorization = bearerFor(ctx, GIA);
  await googleChallenge(ctx, authorization);
  const result = await deleteP(ctx, { authorization, body: { method: 'google', idToken: await googleToken(ctx, { aud: IOS_CLIENT }) } });
  assert.equal(result.status, 200, result.text);
});

test('google: a token older than the challenge, from the future, expired, not for this app or not signed by Google deletes nothing', async () => {
  const cases = [
    ['issued before the challenge', (ctx) => googleToken(ctx, { iat: nowSeconds(ctx) - 5 - 61 })],
    ['issued in the future', (ctx) => googleToken(ctx, { iat: nowSeconds(ctx) + 120 })],
    ['expired', (ctx) => googleToken(ctx, { exp: nowSeconds(ctx) - 1 })],
    ['another app', (ctx) => googleToken(ctx, { aud: 'someone-else.apps.googleusercontent.com' })],
    ['several audiences', (ctx) => googleToken(ctx, { aud: [WEB_CLIENT, 'someone-else'] })],
    ['another issuer', (ctx) => googleToken(ctx, { iss: 'https://accounts.example.test' })],
    ['no subject', (ctx) => googleToken(ctx, { sub: '' })],
    ['signed by another key', (ctx) => googleToken(ctx, {}, { pair: strangerSigningKey })],
    ['not RS256', (ctx) => googleToken(ctx, {}, { header: { alg: 'HS256' } })],
    ['not a JWT', () => Promise.resolve('not-a-token')],
    ['a tampered payload', async (ctx) => {
      const [h, , s] = (await googleToken(ctx)).split('.');
      return `${h}.${base64Url({ iss: 'https://accounts.google.com', aud: WEB_CLIENT, sub: GIA_SUB })}.${s}`;
    }],
  ];
  for (const [name, makeToken] of cases) {
    const key = `profiles/${GIA}/keep.jpg`;
    const ctx = providerSetup({ bucketKeys: [key] });
    const authorization = bearerFor(ctx, GIA);
    await googleChallenge(ctx, authorization);
    const result = await deleteP(ctx, { authorization, body: { method: 'google', idToken: await makeToken(ctx) } });
    assert.equal(result.status, 403, `${name}: ${result.text}`);
    assert.deepEqual(result.body, { error: 'reauthentication_failed' }, name);
    assertNothingDeleted(ctx, GIA, [key]);
    assert.equal(ctx.supabase.callsTo('/rest/v1/rpc/account_reauth_challenge_consume').length, 0, `${name}: challenge kept`);
  }
});

test('google: a token of another Google account is provider_mismatch, and the right one may follow', async () => {
  const ctx = providerSetup();
  const authorization = bearerFor(ctx, GIA);
  await googleChallenge(ctx, authorization);
  const wrong = await deleteP(ctx, { authorization, body: { method: 'google', idToken: await googleToken(ctx, { sub: OTHER_GOOGLE_SUB }) } });
  assert.equal(wrong.status, 403);
  assert.deepEqual(wrong.body, { error: 'provider_mismatch' });
  assertNothingDeleted(ctx, GIA);

  const right = await deleteP(ctx, { authorization, body: { method: 'google', idToken: await googleToken(ctx) } });
  assert.equal(right.status, 200, right.text);
  assert.equal(ctx.supabase.users.has(GIA), false);
});

test('google: without this session\'s challenge the token is never checked', async () => {
  const none = providerSetup();
  const noChallenge = await deleteP(none, { authorization: bearerFor(none, GIA), body: { method: 'google', idToken: await googleToken(none) } });
  assert.equal(noChallenge.status, 409);
  assert.deepEqual(noChallenge.body, { error: 'challenge_required' });
  assert.equal(none.providers.jwksCalls.google, 0);
  assertNothingDeleted(none, GIA);

  const other = providerSetup();
  await googleChallenge(other, bearerFor(other, GIA, SESSION_1));
  const stolen = await deleteP(other, {
    authorization: bearerFor(other, GIA, SESSION_2), body: { method: 'google', idToken: await googleToken(other) },
  });
  assert.equal(stolen.status, 409, 'a challenge another session asked for cannot be used');
  assert.deepEqual(stolen.body, { error: 'challenge_required' });
  assertNothingDeleted(other, GIA);
});

test('google: a used challenge cannot be replayed after a deletion that stopped', async () => {
  const key = `profiles/${GIA}/g1.jpg`;
  const ctx = providerSetup({ bucketKeys: [key] });
  const authorization = bearerFor(ctx, GIA);
  await googleChallenge(ctx, authorization);
  const idToken = await googleToken(ctx);
  ctx.supabase.storageInventoryStatus = 500;
  const first = await deleteP(ctx, { authorization, body: { method: 'google', idToken } });
  assert.equal(first.status, 502);
  assert.deepEqual(first.body, { error: 'storage_cleanup_failed' });
  assertNothingDeleted(ctx, GIA, [key]);

  ctx.supabase.storageInventoryStatus = 200;
  const replay = await deleteP(ctx, { authorization, body: { method: 'google', idToken } });
  assert.equal(replay.status, 409);
  assert.deepEqual(replay.body, { error: 'challenge_required' });
  assertNothingDeleted(ctx, GIA, [key]);
});

test('google: an account without a Google identity has no Google proof; a Google-only account has no password', async () => {
  const ctx = providerSetup();
  const alice = `Bearer ${ctx.supabase.issue(ALICE, undefined, SESSION_1)}`;
  const challenge = await challengeP(ctx, { authorization: alice, body: { method: 'google' } });
  assert.equal(challenge.status, 409);
  assert.deepEqual(challenge.body, { error: 'reauthentication_unsupported' });
  assert.equal(ctx.supabase.callsTo('/rest/v1/rpc/account_reauth_challenge_issue').length, 0);
  const deletion = await deleteP(ctx, { authorization: alice, body: { method: 'google', idToken: await googleToken(ctx) } });
  assert.equal(deletion.status, 409);
  assert.equal(ctx.supabase.users.has(ALICE), true);

  const password = await deleteP(ctx, { authorization: bearerFor(ctx, GIA), body: { password: 'anything' } });
  assert.equal(password.status, 409);
  assert.deepEqual(password.body, { error: 'reauthentication_unsupported' });
  assert.equal(ctx.supabase.callsTo('/auth/v1/token').length, 0);

  const unknown = await deleteP(ctx, { authorization: bearerFor(ctx, GIA), body: { method: 'facebook', idToken: 'x' } });
  assert.equal(unknown.status, 400);
  assert.deepEqual(unknown.body, { error: 'invalid_request' });
});

test('google: a Worker without Google client IDs, or without Google\'s keys, deletes nothing', async () => {
  const unconfigured = providerSetup();
  delete unconfigured.env.GOOGLE_CLIENT_IDS;
  const challenge = await challengeP(unconfigured, { authorization: bearerFor(unconfigured, GIA), body: { method: 'google' } });
  assert.equal(challenge.status, 503);
  assert.deepEqual(challenge.body, { error: 'verification_unavailable' });
  assert.equal(unconfigured.supabase.callsTo('/rest/v1/rpc/account_reauth_challenge_issue').length, 0);

  const down = providerSetup();
  const authorization = bearerFor(down, GIA);
  await googleChallenge(down, authorization);
  down.providers.googleJwksStatus = 500;
  const result = await deleteP(down, { authorization, body: { method: 'google', idToken: await googleToken(down) } });
  assert.equal(result.status, 503);
  assert.deepEqual(result.body, { error: 'verification_unavailable' });
  assertNothingDeleted(down, GIA);
});

test('google: an unknown key id refreshes Google\'s keys at most once a minute', async () => {
  const second = providerSetup();
  const bearer = bearerFor(second, GIA);
  await googleChallenge(second, bearer);
  for (let index = 0; index < 3; index += 1) {
    const result = await deleteP(second, { authorization: bearer, body: { method: 'google', idToken: await googleToken(second, {}, { header: { kid: 'rotated' } }) } });
    assert.equal(result.status, 403);
  }
  assert.equal(second.providers.jwksCalls.google, 1, 'no refresh storm from made-up key ids');
  second.clock.advance(61 * 1000);
  await deleteP(second, { authorization: bearer, body: { method: 'google', idToken: await googleToken(second, {}, { header: { kid: 'rotated' } }) } });
  assert.equal(second.providers.jwksCalls.google, 2);
});

test('apple: the challenge stores only the hash of its nonce; a matching token deletes the account after Apple revokes the app\'s tokens', async () => {
  const key = `profiles/${APL}/a1.jpg`;
  const ctx = providerSetup({ bucketKeys: [key] });
  ctx.supabase.media = [mediaRow(APL, 'a1')];
  const authorization = bearerFor(ctx, APL);

  const { challenge, nonceHash } = await appleChallenge(ctx, authorization);
  assert.equal(challenge.body.status, 'challenge_issued');
  assert.equal(challenge.body.method, 'apple');
  assert.match(challenge.body.nonce, /^[A-Za-z0-9_-]{43}$/);
  const issue = JSON.parse(ctx.supabase.callsTo('/rest/v1/rpc/account_reauth_challenge_issue')[0].body);
  assert.equal(issue.p_nonce_hash, nonceHash);
  assert.equal(JSON.stringify(issue).includes(challenge.body.nonce), false, 'the raw nonce is never stored');

  let atRevoke = null;
  ctx.providers.onRevoke = () => {
    atRevoke = {
      job: ctx.supabase.job(APL)?.status ?? null,
      userExists: ctx.supabase.users.has(APL),
      mediaKept: ctx.bucket.objects.has(key),
    };
  };
  const result = await deleteP(ctx, {
    authorization,
    body: { method: 'apple', idToken: await appleToken(ctx, nonceHash), authorizationCode: APPLE_CODE },
  });
  assert.equal(result.status, 200, result.text);
  assert.deepEqual(result.body, { status: 'deleted', mediaObjectsRemoved: 1 });
  assert.deepEqual(ctx.providers.revoked, [{ token: `apple-refresh-${APL_SUB}`, hint: 'refresh_token', clientId: BUNDLE_ID }]);
  assert.deepEqual(atRevoke, { job: 'quarantined', userExists: true, mediaKept: true },
    'Apple revokes after the job is claimed and before anything is deleted');
  assert.equal(ctx.supabase.users.has(APL), false);
  assert.equal(ctx.bucket.objects.has(key), false);
  assert.equal(ctx.supabase.callsTo('/auth/v1/token').length, 0);
});

test('apple: a token without this challenge\'s nonce, or not for this app, revokes and deletes nothing', async () => {
  const cases = [
    ['another nonce', (ctx) => appleToken(ctx, '0'.repeat(64))],
    ['no nonce', (ctx) => appleToken(ctx, undefined)],
    ['another app', (ctx, hash) => appleToken(ctx, hash, { aud: 'com.example.other' })],
    ['a Google issuer', (ctx, hash) => appleToken(ctx, hash, { iss: 'https://accounts.google.com' })],
    ['signed by another key', (ctx, hash) => appleToken(ctx, hash, {}, { pair: strangerSigningKey })],
  ];
  for (const [name, makeToken] of cases) {
    const ctx = providerSetup();
    const authorization = bearerFor(ctx, APL);
    const { nonceHash } = await appleChallenge(ctx, authorization);
    const result = await deleteP(ctx, {
      authorization, body: { method: 'apple', idToken: await makeToken(ctx, nonceHash), authorizationCode: APPLE_CODE },
    });
    assert.equal(result.status, 403, `${name}: ${result.text}`);
    assert.deepEqual(result.body, { error: 'reauthentication_failed' }, name);
    assert.equal(ctx.providers.tokenCalls + ctx.providers.revokeCalls, 0, `${name}: Apple was not called`);
    assertNothingDeleted(ctx, APL);
  }
});

test('apple: a token of another Apple ID is provider_mismatch; an authorization code of another Apple ID cannot stand in', async () => {
  const mismatch = providerSetup();
  const bearer = bearerFor(mismatch, APL);
  const first = await appleChallenge(mismatch, bearer);
  const wrongToken = await deleteP(mismatch, {
    authorization: bearer,
    body: { method: 'apple', idToken: await appleToken(mismatch, first.nonceHash, { sub: OTHER_APPLE_SUB }), authorizationCode: APPLE_CODE },
  });
  assert.equal(wrongToken.status, 403);
  assert.deepEqual(wrongToken.body, { error: 'provider_mismatch' });
  assertNothingDeleted(mismatch, APL);

  const key = `profiles/${APL}/a1.jpg`;
  const ctx = providerSetup({ bucketKeys: [key] });
  ctx.providers.appleCodes.set('code-of-someone-else', OTHER_APPLE_SUB);
  const authorization = bearerFor(ctx, APL);
  const { nonceHash } = await appleChallenge(ctx, authorization);
  const result = await deleteP(ctx, {
    authorization,
    body: { method: 'apple', idToken: await appleToken(ctx, nonceHash), authorizationCode: 'code-of-someone-else' },
  });
  assert.equal(result.status, 502);
  assert.deepEqual(result.body, { error: 'apple_revocation_failed' });
  assert.equal(ctx.providers.revokeCalls, 0, 'nothing of the other Apple ID is revoked');
  assertNothingDeleted(ctx, APL, [key]);
});

test('apple: when Apple does not confirm the revocation, nothing is deleted and a new attempt can succeed', async () => {
  const cases = [
    ['revoke refused', (ctx) => { ctx.providers.revokeStatus = 400; }, 502, 'apple_revocation_failed'],
    ['revoke unavailable', (ctx) => { ctx.providers.revokeStatus = 503; }, 503, 'revocation_unavailable'],
    ['code already used', (ctx) => { ctx.providers.usedCodes.add(APPLE_CODE); }, 502, 'apple_revocation_failed'],
    ['token endpoint down', (ctx) => { ctx.providers.tokenStatus = 500; }, 503, 'revocation_unavailable'],
  ];
  for (const [name, prepare, status, error] of cases) {
    const key = `profiles/${APL}/a1.jpg`;
    const ctx = providerSetup({ bucketKeys: [key] });
    ctx.supabase.media = [mediaRow(APL, 'a1')];
    prepare(ctx);
    const authorization = bearerFor(ctx, APL);
    const { nonceHash } = await appleChallenge(ctx, authorization);
    const result = await deleteP(ctx, {
      authorization, body: { method: 'apple', idToken: await appleToken(ctx, nonceHash), authorizationCode: APPLE_CODE },
    });
    assert.equal(result.status, status, `${name}: ${result.text}`);
    assert.deepEqual(result.body, { error }, name);
    assertNothingDeleted(ctx, APL, [key]);
    assert.equal(ctx.supabase.media[0].status, 'ready', `${name}: media metadata untouched`);

    // The user repeats the Apple sheet: a new challenge, a new code.
    ctx.providers.revokeStatus = 200;
    ctx.providers.tokenStatus = null;
    ctx.providers.appleCodes.set('second-code', APL_SUB);
    const again = await appleChallenge(ctx, authorization);
    const retry = await deleteP(ctx, {
      authorization, body: { method: 'apple', idToken: await appleToken(ctx, again.nonceHash), authorizationCode: 'second-code' },
    });
    assert.equal(retry.status, 200, `${name} retry: ${retry.text}`);
  }
});

test('apple: a Worker that cannot revoke Apple tokens refuses Apple accounts before the sheet', async () => {
  for (const missing of ['APPLE_PRIVATE_KEY', 'APPLE_KEY_ID', 'APPLE_TEAM_ID', 'APPLE_CLIENT_IDS']) {
    const ctx = providerSetup();
    delete ctx.env[missing];
    const authorization = bearerFor(ctx, APL);
    const challenge = await challengeP(ctx, { authorization, body: { method: 'apple' } });
    assert.equal(challenge.status, 503, missing);
    assert.deepEqual(challenge.body, { error: 'revocation_unavailable' }, missing);
    assert.equal(ctx.supabase.callsTo('/rest/v1/rpc/account_reauth_challenge_issue').length, 0, missing);
    const result = await deleteP(ctx, {
      authorization, body: { method: 'apple', idToken: await appleToken(ctx, '0'.repeat(64)), authorizationCode: APPLE_CODE },
    });
    assert.ok(result.status === 503, `${missing}: ${result.text}`);
    assertNothingDeleted(ctx, APL);
  }
});

test('apple: an account with a linked Apple identity must confirm with Apple, whatever else it has', async () => {
  const ctx = providerSetup();
  const authorization = bearerFor(ctx, LNK);
  const password = await deleteP(ctx, { authorization, body: { password: 'Lnk-Password-1' } });
  assert.equal(password.status, 409);
  assert.deepEqual(password.body, { error: 'apple_reauthentication_required' });
  assert.equal(ctx.supabase.callsTo('/auth/v1/token').length, 0, 'the password is not even checked');
  for (const body of [undefined, { method: 'phone' }, { method: 'google' }]) {
    const challenge = await challengeP(ctx, { authorization, body });
    assert.equal(challenge.status, 409);
    assert.deepEqual(challenge.body, { error: 'apple_reauthentication_required' });
  }
  assertNothingDeleted(ctx, LNK);

  ctx.providers.appleCodes.set('lnk-code', LNK_SUB);
  const { nonceHash } = await appleChallenge(ctx, authorization);
  const result = await deleteP(ctx, {
    authorization, body: { method: 'apple', idToken: await appleToken(ctx, nonceHash, { sub: LNK_SUB }), authorizationCode: 'lnk-code' },
  });
  assert.equal(result.status, 200, result.text);
  assert.deepEqual(ctx.providers.revoked.map((entry) => entry.token), [`apple-refresh-${LNK_SUB}`]);
});

test('storage: objects the account owns are deleted through the Storage API and proven gone; others are untouched', async () => {
  const ctx = setup();
  ctx.supabase.storageObjects = [
    { bucket_id: 'avatars', object_name: `${ALICE}/a.png`, owner: ALICE },
    { bucket_id: 'documents', object_name: 'contracts/alice.pdf', owner: ALICE },
    { bucket_id: 'avatars', object_name: `${BOB}/b.png`, owner: BOB },
  ];
  const result = await callDelete(ctx, { authorization: `Bearer ${ctx.supabase.issue(ALICE)}` });
  assert.equal(result.status, 200, result.text);
  assert.deepEqual(ctx.supabase.storageObjects.map((row) => row.object_name), [`${BOB}/b.png`]);
  const deletes = ctx.supabase.callsTo('/storage/v1/object/', 'DELETE').map((call) => [call.path, JSON.parse(call.body)]);
  assert.deepEqual(deletes, [
    ['/storage/v1/object/avatars', { prefixes: [`${ALICE}/a.png`] }],
    ['/storage/v1/object/documents', { prefixes: ['contracts/alice.pdf'] }],
  ]);
  assert.equal(ctx.supabase.callsTo('/rest/v1/rpc/account_storage_objects').length, 2, 'the inventory is read again to prove it empty');
});

test('storage: an unreadable inventory, a refused delete or an object that will not go stops before R2 and keeps the account', async () => {
  const cases = [
    ['inventory unavailable', (ctx) => { ctx.supabase.storageInventoryStatus = 404; }],
    ['delete refused', (ctx) => { ctx.supabase.storageDeleteStatus = 403; }],
    ['object never goes', (ctx) => { ctx.supabase.stickyStorage = true; }],
  ];
  for (const [name, prepare] of cases) {
    const key = `profiles/${ALICE}/a1.jpg`;
    const ctx = setup({ bucketKeys: [key] });
    ctx.supabase.media = [mediaRow(ALICE, 'a1')];
    ctx.supabase.storageObjects = [{ bucket_id: 'avatars', object_name: `${ALICE}/a.png`, owner: ALICE }];
    prepare(ctx);
    const result = await callDelete(ctx, { authorization: `Bearer ${ctx.supabase.issue(ALICE)}` });
    assert.equal(result.status, 502, `${name}: ${result.text}`);
    assert.deepEqual(result.body, { error: 'storage_cleanup_failed' }, name);
    assert.equal(ctx.bucket.deleteCalls.length, 0, `${name}: R2 untouched`);
    assert.equal(ctx.supabase.media[0].status, 'ready', name);
    assertNothingDeleted(ctx, ALICE, [key]);
  }
});

test('auth delete: a success that the read-back contradicts is not reported as a deletion', async () => {
  const ctx = setup();
  ctx.supabase.adminDeleteBehaviour = 'lie';
  const result = await callDelete(ctx, { authorization: `Bearer ${ctx.supabase.issue(ALICE)}` });
  assert.equal(result.status, 502);
  assert.deepEqual(result.body, { error: 'server_delete_failed' });
  assert.equal(ctx.supabase.users.has(ALICE), true);
  assert.equal(ctx.supabase.job(ALICE), null, 'the job is cancelled so the account can upload again');
});

test('password: a check session that cannot be revoked stops the deletion', async () => {
  const key = `profiles/${ALICE}/a1.jpg`;
  const ctx = setup({ bucketKeys: [key] });
  ctx.supabase.revokeOk = false;
  const result = await callDelete(ctx, { authorization: `Bearer ${ctx.supabase.issue(ALICE)}` });
  assert.equal(result.status, 503);
  assert.deepEqual(result.body, { error: 'service_unavailable' });
  assertNothingDeleted(ctx, ALICE, [key]);
});

test('provider proofs: no token, code, nonce, subject or key reaches a response or a log', async () => {
  const ctx = providerSetup();
  const authorization = bearerFor(ctx, APL);
  const secrets = [];
  let failedText = '';
  const { lines } = await captureConsoleErrors(async () => {
    const { challenge, nonceHash } = await appleChallenge(ctx, authorization);
    const idToken = await appleToken(ctx, nonceHash);
    secrets.push(idToken, nonceHash, challenge.body.nonce);
    ctx.providers.revokeStatus = 400;
    const failed = await deleteP(ctx, { authorization, body: { method: 'apple', idToken, authorizationCode: APPLE_CODE } });
    failedText = failed.text;
    const google = providerSetup();
    const gBearer = bearerFor(google, GIA);
    await googleChallenge(google, gBearer);
    const gToken = await googleToken(google, { sub: OTHER_GOOGLE_SUB });
    secrets.push(gToken);
    await deleteP(google, { authorization: gBearer, body: { method: 'google', idToken: gToken } });
  });
  const text = lines.join('\n');
  assert.ok(lines.length >= 2);
  for (const value of [APPLE_CODE, APL_SUB, GIA_SUB, OTHER_GOOGLE_SUB, APL, GIA, KEY_ID, TEAM_ID, 'PRIVATE KEY',
    `apple-refresh-${APL_SUB}`, ...secrets]) {
    assert.equal(text.includes(value), false, `log leaked ${value.slice(0, 12)}`);
  }
  assert.deepEqual(JSON.parse(failedText), { error: 'apple_revocation_failed' }, 'the failure response carries a code only');
});
