// Checks a Sign in with Apple key (AuthKey_<KEYID>.p8) BEFORE it becomes a Worker
// secret (task 02D, H3; docs/ACCOUNT_DELETION_02D.md). Owner-run. Never prints,
// copies or sends the key: it prints check names and PASS / FAIL only.
//
//   node staging-bootstrap/check_apple_key.mjs --key <path-outside-the-repo>/AuthKey_<KEYID>.p8 [--live]
//
// Offline (default): the key ID format and file name, a PKCS#8 P-256 key, the
// Worker's own appleRevocationConfigured() and appleClientSecret() with the
// production values (team XCQ42DUUP5, client com.nmodigital.brokerwallet), and
// the ES256 signature of that client secret verified with the key's public half.
// --live: one POST to Apple's /auth/token with a made-up authorization code.
// Apple answers `invalid_grant` only after it accepted the client secret (team,
// key ID, key and client ID); `invalid_client` means one of them is wrong. No
// user, token or account is involved, nothing is revoked.
//
// No package import (same rule as the Worker modules it reuses).
import { readFileSync } from 'node:fs';
import { basename } from 'node:path';
import { pathToFileURL } from 'node:url';

import {
  APPLE_TOKEN_URL,
  appleClientSecret,
  appleRevocationConfigured,
} from '../provider_reauth.js';

export const APPLE_TEAM_ID = 'XCQ42DUUP5';
export const APPLE_CLIENT_ID = 'com.nmodigital.brokerwallet';
const KEY_ID = /^[A-Z0-9]{10}$/;
const FILE_NAME = /^AuthKey_([A-Z0-9]{10})\.p8$/;

function decodeSegment(segment) {
  return JSON.parse(Buffer.from(segment, 'base64url').toString('utf8'));
}

function pemBody(pem) {
  return Buffer.from(
    pem.replace(/-----BEGIN PRIVATE KEY-----|-----END PRIVATE KEY-----|\\n|\s/g, ''),
    'base64',
  );
}

/**
 * Offline checks. Resolves to { ok, checks: [{ name, ok }] }; never throws and
 * never returns key material.
 */
export async function checkAppleKey({ pem, keyId, fileName = null, teamId = APPLE_TEAM_ID, clientId = APPLE_CLIENT_ID, nowMs = Date.now() }) {
  const checks = [];
  const record = (name, ok) => checks.push({ name, ok: Boolean(ok) });

  record('key ID is 10 upper-case letters or digits', KEY_ID.test(keyId ?? ''));
  if (fileName !== null) {
    const match = FILE_NAME.exec(fileName);
    record('file name is AuthKey_<KEYID>.p8 for this key ID', match !== null && match[1] === keyId);
  }
  const text = typeof pem === 'string' ? pem : '';
  record('PEM is a PKCS#8 private key (BEGIN/END PRIVATE KEY)',
    /-----BEGIN PRIVATE KEY-----/.test(text) && /-----END PRIVATE KEY-----/.test(text));

  let publicKey = null;
  try {
    const privateKey = await crypto.subtle.importKey('pkcs8', pemBody(text), { name: 'ECDSA', namedCurve: 'P-256' }, true, ['sign']);
    const jwk = await crypto.subtle.exportKey('jwk', privateKey);
    publicKey = await crypto.subtle.importKey(
      'jwk', { kty: 'EC', crv: 'P-256', x: jwk.x, y: jwk.y, ext: true },
      { name: 'ECDSA', namedCurve: 'P-256' }, false, ['verify'],
    );
    record('key is an ECDSA P-256 key (what Apple issues for Sign in with Apple)', true);
  } catch (_) {
    record('key is an ECDSA P-256 key (what Apple issues for Sign in with Apple)', false);
  }

  const env = { APPLE_TEAM_ID: teamId, APPLE_KEY_ID: keyId, APPLE_PRIVATE_KEY: text, APPLE_CLIENT_IDS: clientId };
  record('Worker accepts the configuration (appleRevocationConfigured)', appleRevocationConfigured(env));

  let secret = null;
  try {
    secret = await appleClientSecret(env, clientId, nowMs);
  } catch (_) {
    secret = null;
  }
  record('Worker signs a client secret with it (appleClientSecret)', secret !== null);
  if (secret !== null) {
    const [h, p, s] = secret.split('.');
    const header = decodeSegment(h);
    const payload = decodeSegment(p);
    record('client secret header: ES256 with this key ID', header.alg === 'ES256' && header.kid === keyId);
    record('client secret claims: team, audience, client ID, 5-minute life',
      payload.iss === teamId && payload.aud === 'https://appleid.apple.com' && payload.sub === clientId &&
      payload.exp - payload.iat === 300);
    let verifies = false;
    if (publicKey) {
      try {
        verifies = await crypto.subtle.verify(
          { name: 'ECDSA', hash: 'SHA-256' }, publicKey, Buffer.from(s, 'base64url'), new TextEncoder().encode(`${h}.${p}`),
        );
      } catch (_) {
        verifies = false;
      }
    }
    record('client secret signature verifies with the key\'s public half', verifies);
  }
  return { ok: checks.every((check) => check.ok), checks, clientSecret: secret };
}

/** --live: Apple's verdict on the client credentials, with a made-up code. */
export async function checkWithApple({ clientSecret, clientId = APPLE_CLIENT_ID, fetchImpl = fetch }) {
  let response;
  try {
    response = await fetchImpl(APPLE_TOKEN_URL, {
      method: 'POST',
      headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
      body: new URLSearchParams({
        client_id: clientId,
        client_secret: clientSecret,
        code: 'bw-h3-credential-check-not-a-real-code',
        grant_type: 'authorization_code',
      }).toString(),
      signal: AbortSignal.timeout(10000),
    });
  } catch (_) {
    return { ok: false, verdict: 'unreachable' };
  }
  let error = null;
  try {
    error = (await response.json())?.error ?? null;
  } catch (_) {
    error = null;
  }
  if (error === 'invalid_grant') return { ok: true, verdict: 'credentials accepted (invalid_grant for the made-up code)' };
  if (error === 'invalid_client') return { ok: false, verdict: 'invalid_client: team, key ID, key or client ID rejected' };
  return { ok: false, verdict: `unexpected answer (HTTP ${response.status}${error ? `, ${error}` : ''})` };
}

async function main(argv) {
  const keyIndex = argv.indexOf('--key');
  const path = keyIndex >= 0 ? argv[keyIndex + 1] : null;
  if (!path) {
    console.log('usage: node staging-bootstrap/check_apple_key.mjs --key <path>/AuthKey_<KEYID>.p8 [--live]');
    return 2;
  }
  const fileName = basename(path);
  const keyId = FILE_NAME.exec(fileName)?.[1] ?? '';
  let pem = '';
  try {
    pem = readFileSync(path, 'utf8');
  } catch (_) {
    console.log('FAIL the key file cannot be read');
    return 1;
  }
  const result = await checkAppleKey({ pem, keyId, fileName });
  pem = '';
  for (const check of result.checks) console.log(`${check.ok ? 'PASS' : 'FAIL'} ${check.name}`);
  console.log(`key ID (public): ${keyId || '-'}; team: ${APPLE_TEAM_ID}; client: ${APPLE_CLIENT_ID}`);
  if (!result.ok) {
    console.log('APPLE KEY CHECK: FAIL');
    return 1;
  }
  if (argv.includes('--live')) {
    const live = await checkWithApple({ clientSecret: result.clientSecret });
    console.log(`${live.ok ? 'PASS' : 'FAIL'} Apple /auth/token: ${live.verdict}`);
    if (!live.ok) {
      console.log('APPLE KEY CHECK: FAIL');
      return 1;
    }
  }
  console.log(`APPLE KEY CHECK: PASS${argv.includes('--live') ? ' (offline and Apple)' : ' (offline)'}`);
  return 0;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  process.exitCode = await main(process.argv.slice(2));
}
