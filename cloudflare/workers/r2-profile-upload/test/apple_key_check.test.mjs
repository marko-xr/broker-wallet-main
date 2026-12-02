// Task 02D H3: the owner-run Apple key checker, the Worker's tolerance of a
// piped secret, and the Delete Account credential configuration in wrangler.toml.
// Keys are generated per run; nothing here reaches Apple or Cloudflare.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

import { appleClientSecret, appleRevocationConfigured } from '../provider_reauth.js';
import { APPLE_CLIENT_ID, APPLE_TEAM_ID, checkAppleKey, checkWithApple } from '../staging-bootstrap/check_apple_key.mjs';

const WORKER = join(dirname(fileURLToPath(import.meta.url)), '..');
const KEY_ID = 'KEYID12345';

async function p256Pem({ crlf = false } = {}) {
  const pair = await crypto.subtle.generateKey({ name: 'ECDSA', namedCurve: 'P-256' }, true, ['sign', 'verify']);
  const body = Buffer.from(await crypto.subtle.exportKey('pkcs8', pair.privateKey)).toString('base64');
  const eol = crlf ? '\r\n' : '\n';
  return { pem: `-----BEGIN PRIVATE KEY-----${eol}${body.match(/.{1,64}/g).join(eol)}${eol}-----END PRIVATE KEY-----${eol}`, body };
}

async function rsaPem() {
  const pair = await crypto.subtle.generateKey(
    { name: 'RSASSA-PKCS1-v1_5', modulusLength: 2048, publicExponent: new Uint8Array([1, 0, 1]), hash: 'SHA-256' },
    true, ['sign', 'verify'],
  );
  const body = Buffer.from(await crypto.subtle.exportKey('pkcs8', pair.privateKey)).toString('base64');
  return `-----BEGIN PRIVATE KEY-----\n${body}\n-----END PRIVATE KEY-----\n`;
}

test('a P-256 Sign in with Apple key passes every offline check, CRLF or LF', async () => {
  for (const crlf of [false, true]) {
    const { pem } = await p256Pem({ crlf });
    const result = await checkAppleKey({ pem, keyId: KEY_ID, fileName: `AuthKey_${KEY_ID}.p8` });
    assert.equal(result.ok, true, JSON.stringify(result.checks));
    const header = JSON.parse(Buffer.from(result.clientSecret.split('.')[0], 'base64url').toString());
    const payload = JSON.parse(Buffer.from(result.clientSecret.split('.')[1], 'base64url').toString());
    assert.deepEqual([header.alg, header.kid], ['ES256', KEY_ID]);
    assert.deepEqual([payload.iss, payload.sub, payload.aud], [APPLE_TEAM_ID, APPLE_CLIENT_ID, 'https://appleid.apple.com']);
  }
});

test('a wrong key type, file name or key ID fails before anything could be uploaded', async () => {
  const { pem } = await p256Pem();
  const rsa = await checkAppleKey({ pem: await rsaPem(), keyId: KEY_ID, fileName: `AuthKey_${KEY_ID}.p8` });
  assert.equal(rsa.ok, false);
  assert.equal(rsa.checks.find((c) => c.name.startsWith('key is an ECDSA P-256')).ok, false);
  assert.equal((await checkAppleKey({ pem, keyId: KEY_ID, fileName: 'AuthKey_OTHERKEY99.p8' })).ok, false);
  assert.equal((await checkAppleKey({ pem, keyId: 'short', fileName: null })).ok, false);
  assert.equal((await checkAppleKey({ pem: 'not a key', keyId: KEY_ID, fileName: null })).ok, false);
});

test('the checker prints PASS / FAIL lines only, never the key', async () => {
  const dir = mkdtempSync(join(tmpdir(), 'bw-apple-key-'));
  try {
    const { pem, body } = await p256Pem();
    const path = join(dir, `AuthKey_${KEY_ID}.p8`);
    writeFileSync(path, pem);
    const out = execFileSync(process.execPath, ['staging-bootstrap/check_apple_key.mjs', '--key', path], { cwd: WORKER, encoding: 'utf8' });
    assert.match(out, /APPLE KEY CHECK: PASS \(offline\)/);
    for (const fragment of [body.slice(0, 24), body.slice(-24), 'PRIVATE KEY-----', 'eyJ']) {
      assert.equal(out.includes(fragment), false, `printed ${fragment.slice(0, 8)}`);
    }
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});

test('the live check accepts only Apple\'s invalid_grant for the made-up code', async () => {
  const answer = (status, body) => async () => new Response(JSON.stringify(body), { status });
  assert.equal((await checkWithApple({ clientSecret: 'x', fetchImpl: answer(400, { error: 'invalid_grant' }) })).ok, true);
  assert.equal((await checkWithApple({ clientSecret: 'x', fetchImpl: answer(400, { error: 'invalid_client' }) })).ok, false);
  assert.equal((await checkWithApple({ clientSecret: 'x', fetchImpl: answer(200, { access_token: 'y' }) })).ok, false);
  const down = await checkWithApple({ clientSecret: 'x', fetchImpl: async () => { throw new Error('offline'); } });
  assert.deepEqual(down, { ok: false, verdict: 'unreachable' });
});

test('a key ID or team piped with a trailing newline still configures and signs', async () => {
  const { pem } = await p256Pem();
  const env = { APPLE_CLIENT_IDS: APPLE_CLIENT_ID, APPLE_TEAM_ID: `${APPLE_TEAM_ID}\n`, APPLE_KEY_ID: ` ${KEY_ID}\r\n`, APPLE_PRIVATE_KEY: pem };
  assert.equal(appleRevocationConfigured(env), true);
  const secret = await appleClientSecret(env, APPLE_CLIENT_ID, Date.now());
  assert.equal(JSON.parse(Buffer.from(secret.split('.')[0], 'base64url').toString()).kid, KEY_ID);
  assert.equal(JSON.parse(Buffer.from(secret.split('.')[1], 'base64url').toString()).iss, APPLE_TEAM_ID);
  assert.equal(appleRevocationConfigured({ ...env, APPLE_KEY_ID: 'KEYID1234\n' }), false, 'a 9-character ID stays refused');
});

test('wrangler.toml: the same public Delete Account identifiers for production and staging, no secret among the vars', () => {
  const toml = readFileSync(join(WORKER, 'wrangler.toml'), 'utf8').replace(/\r\n/g, '\n');
  const valuesOf = (name) => [...toml.matchAll(new RegExp(`^${name} = "([^"]*)"$`, 'gm'))].map((m) => m[1]);
  const google = valuesOf('GOOGLE_CLIENT_IDS');
  assert.equal(google.length, 2, 'production and staging');
  assert.equal(google[0], google[1]);
  assert.deepEqual(google[0].split(','), [
    '285578142613-qal5tpevudgjtk5ouuo4rrd7ptho6n75.apps.googleusercontent.com', // Web client: Android tokens
    '285578142613-gm518n0fh4ma483gvnlvn28ah6mht6hp.apps.googleusercontent.com', // iOS client
  ]);
  assert.deepEqual(valuesOf('APPLE_CLIENT_IDS'), [APPLE_CLIENT_ID, APPLE_CLIENT_ID]);
  assert.deepEqual(valuesOf('APPLE_TEAM_ID'), [APPLE_TEAM_ID, APPLE_TEAM_ID]);
  assert.equal(/^APPLE_(PRIVATE_KEY|KEY_ID)\s*=/m.test(toml), false, 'the Apple key and key ID are secrets, never vars');
  assert.equal(/PRIVATE KEY-----/.test(toml), false);
});
