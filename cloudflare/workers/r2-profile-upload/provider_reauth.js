/**
 * Google and Apple proofs for Delete Account (task 02D), and the revocation of
 * the app's Apple tokens. Used only by account_deletion.js.
 *
 * NO PACKAGE IMPORTS: like account_deletion.js this module must load under a
 * bare `node --test` with no `npm ci`. It uses only WebCrypto, fetch, atob and
 * TextEncoder, which Workers and Node both provide.
 *
 * ID TOKENS
 *   A provider ID token is verified HERE, against the provider's published
 *   keys, never by asking Supabase Auth to sign in with it: Supabase's
 *   id_token grant would create a session, could create a new account for an
 *   unknown Apple or Google user, and could link an identity by email. The
 *   checks: RS256 signature by a key from the provider's JWKS, issuer,
 *   audience among this app's client IDs (GOOGLE_CLIENT_IDS / APPLE_CLIENT_IDS),
 *   not expired, issued no earlier than the challenge (minus clock skew) and
 *   no longer ago than MAX_TOKEN_AGE_MS, and for Apple a nonce claim equal to
 *   the challenge's stored hash. The caller then requires the token's subject
 *   to be the account's own identity for that provider.
 *
 * APPLE REVOCATION
 *   Apple requires an app that offers Sign in with Apple to revoke the user's
 *   tokens when the account is deleted. The app's native flow gives Supabase
 *   only the ID token, so no Apple refresh token exists anywhere; the deletion
 *   sheet therefore also returns Apple's one-time authorization code, which is
 *   exchanged here (client secret: an ES256 JWT signed with the Sign in with
 *   Apple key APPLE_PRIVATE_KEY / APPLE_KEY_ID of team APPLE_TEAM_ID) for the
 *   refresh token, which is then revoked. The exchanged tokens must belong to
 *   the same Apple subject, so a code for another Apple ID cannot stand in.
 *
 * Nothing here logs or returns a token, a code, a key, a subject or an email.
 */

export const GOOGLE_JWKS_URL = 'https://www.googleapis.com/oauth2/v3/certs';
export const APPLE_JWKS_URL = 'https://appleid.apple.com/auth/keys';
export const APPLE_TOKEN_URL = 'https://appleid.apple.com/auth/token';
export const APPLE_REVOKE_URL = 'https://appleid.apple.com/auth/revoke';

const GOOGLE_ISSUERS = new Set(['https://accounts.google.com', 'accounts.google.com']);
const APPLE_ISSUER = 'https://appleid.apple.com';

/** Allowed difference between the provider's clock and ours. */
export const CLOCK_SKEW_MS = 60 * 1000;

/** A provider token older than this is not a recent reauthentication. */
export const MAX_TOKEN_AGE_MS = 10 * 60 * 1000;

const JWKS_DEFAULT_TTL_MS = 60 * 60 * 1000;
const JWKS_MAX_TTL_MS = 24 * 60 * 60 * 1000;
const JWKS_MIN_REFRESH_MS = 60 * 1000;
const PROVIDER_TIMEOUT_MS = 10 * 1000;
const MAX_TOKEN_LENGTH = 8192;
const APPLE_CLIENT_SECRET_TTL_S = 300;

/** Why a provider token or revocation did not succeed. */
export const ProviderFailure = Object.freeze({
  /** The token is not a valid, recent token of this app for this challenge. */
  invalid: 'invalid',
  /** The provider or the configuration could not answer; retrying may work. */
  unavailable: 'unavailable',
});

export class ProviderProofError extends Error {
  constructor(reason) {
    super(reason);
    this.reason = reason;
  }
}

export class AppleRevocationError extends Error {
  constructor(reason) {
    super(reason);
    this.reason = reason;
  }
}

// ---------------------------------------------------------------------------
// Configuration
// ---------------------------------------------------------------------------

function listFrom(value) {
  return typeof value === 'string'
    ? value.split(',').map((entry) => entry.trim()).filter((entry) => entry.length > 0)
    : [];
}

export function googleAudiences(env) {
  return listFrom(env.GOOGLE_CLIENT_IDS);
}

export function appleAudiences(env) {
  return listFrom(env.APPLE_CLIENT_IDS);
}

/**
 * The team and key IDs as configured, without surrounding whitespace: a
 * secret piped into `wrangler secret put` can carry a trailing newline.
 */
function appleTeamId(env) {
  return typeof env.APPLE_TEAM_ID === 'string' ? env.APPLE_TEAM_ID.trim() : '';
}

function appleKeyId(env) {
  return typeof env.APPLE_KEY_ID === 'string' ? env.APPLE_KEY_ID.trim() : '';
}

/** Whether this Worker can exchange and revoke Apple tokens. */
export function appleRevocationConfigured(env) {
  return (
    appleAudiences(env).length > 0 &&
    /^[A-Z0-9]{10}$/.test(appleTeamId(env)) &&
    /^[A-Z0-9]{10}$/.test(appleKeyId(env)) &&
    typeof env.APPLE_PRIVATE_KEY === 'string' && env.APPLE_PRIVATE_KEY.includes('PRIVATE KEY')
  );
}

// ---------------------------------------------------------------------------
// Identity subjects
// ---------------------------------------------------------------------------

/**
 * The provider subjects of the account's identities for [provider], as
 * Supabase Auth returned them for the verified session (`GET /auth/v1/user`):
 * GoTrue serializes an identity's provider id as `id`; `identity_data.sub`
 * carries the same value.
 */
export function providerSubjects(identity, provider) {
  const subjects = new Set();
  const identities = Array.isArray(identity?.identities) ? identity.identities : [];
  for (const entry of identities) {
    if (entry?.provider !== provider) continue;
    for (const value of [entry.id, entry.provider_id, entry.identity_data?.sub]) {
      if (typeof value === 'string' && value.length > 0) subjects.add(value);
    }
  }
  return subjects;
}

// ---------------------------------------------------------------------------
// ID token verification
// ---------------------------------------------------------------------------

/**
 * Verifies a provider ID token. Resolves to `{ providerSubject, audience }`; throws
 * ProviderProofError(invalid | unavailable).
 *
 *   provider          'google' | 'apple'
 *   audiences         this app's client IDs for that provider
 *   notBeforeMs       when the challenge was issued
 *   expectedNonceHash Apple only: the challenge's stored nonce hash
 */
export async function verifyProviderIdToken(
  { provider, idToken, audiences, notBeforeMs, expectedNonceHash = null },
  { fetchImpl = fetch, nowMs = Date.now() } = {},
) {
  if (audiences.length === 0) throw new ProviderProofError(ProviderFailure.unavailable);
  const parsed = parseJwt(idToken);
  if (!parsed || parsed.header.alg !== 'RS256' || typeof parsed.header.kid !== 'string') {
    throw new ProviderProofError(ProviderFailure.invalid);
  }

  const jwksUrl = provider === 'apple' ? APPLE_JWKS_URL : GOOGLE_JWKS_URL;
  const jwk = await signingKey(jwksUrl, parsed.header.kid, fetchImpl, nowMs);
  if (!jwk) throw new ProviderProofError(ProviderFailure.invalid);

  let valid = false;
  try {
    const key = await crypto.subtle.importKey(
      'jwk',
      { kty: 'RSA', n: jwk.n, e: jwk.e, alg: 'RS256', ext: true },
      { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' },
      false,
      ['verify'],
    );
    valid = await crypto.subtle.verify('RSASSA-PKCS1-v1_5', key, parsed.signature, parsed.signedBytes);
  } catch (_) {
    valid = false;
  }
  if (!valid) throw new ProviderProofError(ProviderFailure.invalid);

  const claims = parsed.payload;
  const issuerOk = provider === 'apple' ? claims.iss === APPLE_ISSUER : GOOGLE_ISSUERS.has(claims.iss);
  const audience = audienceOf(claims.aud, audiences);
  const issuedAtMs = Number.isFinite(claims.iat) ? claims.iat * 1000 : NaN;
  const expiresAtMs = Number.isFinite(claims.exp) ? claims.exp * 1000 : NaN;
  if (
    !issuerOk ||
    !audience ||
    typeof claims.sub !== 'string' || claims.sub.length === 0 ||
    !(expiresAtMs > nowMs) ||
    !(issuedAtMs <= nowMs + CLOCK_SKEW_MS) ||
    !(issuedAtMs >= notBeforeMs - CLOCK_SKEW_MS) ||
    !(nowMs - issuedAtMs <= MAX_TOKEN_AGE_MS)
  ) {
    throw new ProviderProofError(ProviderFailure.invalid);
  }
  if (provider === 'apple' && !constantTimeEqual(claims.nonce, expectedNonceHash)) {
    throw new ProviderProofError(ProviderFailure.invalid);
  }
  // Only what the caller needs: the provider's subject (compared with the
  // account's own identity, never used to pick an account) and the audience.
  return { providerSubject: claims.sub, audience };
}

function audienceOf(aud, audiences) {
  const values = Array.isArray(aud) ? aud : [aud];
  // A token issued to several audiences is not one of this app's own tokens.
  if (values.length !== 1 || typeof values[0] !== 'string') return null;
  return audiences.includes(values[0]) ? values[0] : null;
}

function parseJwt(token) {
  if (typeof token !== 'string' || token.length === 0 || token.length > MAX_TOKEN_LENGTH) return null;
  const parts = token.split('.');
  if (parts.length !== 3) return null;
  try {
    const header = JSON.parse(utf8(base64UrlBytes(parts[0])));
    const payload = JSON.parse(utf8(base64UrlBytes(parts[1])));
    const signature = base64UrlBytes(parts[2]);
    if (!header || typeof header !== 'object' || !payload || typeof payload !== 'object') return null;
    return { header, payload, signature, signedBytes: new TextEncoder().encode(`${parts[0]}.${parts[1]}`) };
  } catch (_) {
    return null;
  }
}

/** Decodes a JWT payload WITHOUT verifying it. Only for tokens received directly from Apple over TLS. */
function unverifiedClaims(token) {
  const parts = typeof token === 'string' ? token.split('.') : [];
  if (parts.length !== 3) return null;
  try {
    return JSON.parse(utf8(base64UrlBytes(parts[1])));
  } catch (_) {
    return null;
  }
}

// ---------------------------------------------------------------------------
// JWKS (cached per isolate; refreshed once when a kid is unknown)
// ---------------------------------------------------------------------------

const keyCache = new Map();

/** Test seam: forgets every cached key set. */
export function resetProviderKeyCache() {
  keyCache.clear();
}

async function signingKey(url, kid, fetchImpl, nowMs) {
  let cached = keyCache.get(url);
  if (!cached || cached.expiresAtMs <= nowMs) {
    cached = await fetchKeySet(url, fetchImpl, nowMs);
  }
  let jwk = cached.keys.find((key) => key.kid === kid);
  if (!jwk && nowMs - cached.fetchedAtMs >= JWKS_MIN_REFRESH_MS) {
    // The provider may have rotated its keys since the set was cached. An
    // unknown kid refreshes the set at most once a minute, so made-up kids
    // cannot turn deletion requests into a stream of JWKS fetches.
    cached = await fetchKeySet(url, fetchImpl, nowMs);
    jwk = cached.keys.find((key) => key.kid === kid);
  }
  if (!jwk || jwk.kty !== 'RSA' || typeof jwk.n !== 'string' || typeof jwk.e !== 'string') return null;
  if (jwk.use !== undefined && jwk.use !== 'sig') return null;
  if (jwk.alg !== undefined && jwk.alg !== 'RS256') return null;
  return jwk;
}

async function fetchKeySet(url, fetchImpl, nowMs) {
  let response;
  try {
    response = await fetchImpl(url, { method: 'GET', signal: timeoutSignal() });
  } catch (_) {
    throw new ProviderProofError(ProviderFailure.unavailable);
  }
  if (!response.ok) throw new ProviderProofError(ProviderFailure.unavailable);
  let body;
  try {
    body = await response.json();
  } catch (_) {
    throw new ProviderProofError(ProviderFailure.unavailable);
  }
  if (!body || !Array.isArray(body.keys)) throw new ProviderProofError(ProviderFailure.unavailable);
  const maxAge = /max-age=(\d+)/.exec(response.headers?.get?.('Cache-Control') ?? '');
  const ttl = maxAge ? Math.min(Number(maxAge[1]) * 1000, JWKS_MAX_TTL_MS) : JWKS_DEFAULT_TTL_MS;
  const entry = { keys: body.keys, fetchedAtMs: nowMs, expiresAtMs: nowMs + ttl };
  keyCache.set(url, entry);
  return entry;
}

// ---------------------------------------------------------------------------
// Apple token revocation
// ---------------------------------------------------------------------------

/**
 * Exchanges [authorizationCode] for the app's Apple tokens and revokes them.
 * Resolves only when Apple confirmed the revocation; throws
 * AppleRevocationError(invalid | unavailable) otherwise.
 *
 *   clientId     the verified ID token's audience (the app's bundle ID)
 *   expectedSub  the verified ID token's subject (the account's Apple identity)
 */
export async function revokeAppleAuthorization(
  { authorizationCode, clientId, expectedSub },
  env,
  { fetchImpl = fetch, nowMs = Date.now() } = {},
) {
  if (!appleRevocationConfigured(env) || !appleAudiences(env).includes(clientId)) {
    throw new AppleRevocationError(ProviderFailure.unavailable);
  }
  if (typeof authorizationCode !== 'string' || authorizationCode.length === 0 || authorizationCode.length > 2048) {
    throw new AppleRevocationError(ProviderFailure.invalid);
  }

  let clientSecret;
  try {
    clientSecret = await appleClientSecret(env, clientId, nowMs);
  } catch (_) {
    throw new AppleRevocationError(ProviderFailure.unavailable);
  }

  const exchange = await postForm(fetchImpl, APPLE_TOKEN_URL, {
    client_id: clientId,
    client_secret: clientSecret,
    code: authorizationCode,
    grant_type: 'authorization_code',
  });
  if (exchange === null || exchange.status >= 500 || exchange.status === 429) {
    throw new AppleRevocationError(ProviderFailure.unavailable);
  }
  if (!exchange.ok) {
    // invalid_grant: the code was used, expired, or issued to another client.
    throw new AppleRevocationError(ProviderFailure.invalid);
  }
  const tokens = await readJson(exchange);
  const subject = unverifiedClaims(tokens?.id_token)?.sub;
  if (subject !== expectedSub) throw new AppleRevocationError(ProviderFailure.invalid);

  const [token, hint] = typeof tokens?.refresh_token === 'string' && tokens.refresh_token
    ? [tokens.refresh_token, 'refresh_token']
    : [tokens?.access_token, 'access_token'];
  if (typeof token !== 'string' || token.length === 0) throw new AppleRevocationError(ProviderFailure.invalid);

  const revoke = await postForm(fetchImpl, APPLE_REVOKE_URL, {
    client_id: clientId,
    client_secret: clientSecret,
    token,
    token_type_hint: hint,
  });
  if (revoke === null || !revoke.ok) {
    throw new AppleRevocationError(
      revoke !== null && revoke.status >= 400 && revoke.status < 500 && revoke.status !== 429
        ? ProviderFailure.invalid
        : ProviderFailure.unavailable,
    );
  }
}

/** The ES256 client secret Apple's token and revoke endpoints require. */
export async function appleClientSecret(env, clientId, nowMs) {
  const issuedAt = Math.floor(nowMs / 1000);
  const header = { alg: 'ES256', kid: appleKeyId(env), typ: 'JWT' };
  const payload = {
    iss: appleTeamId(env),
    iat: issuedAt,
    exp: issuedAt + APPLE_CLIENT_SECRET_TTL_S,
    aud: APPLE_ISSUER,
    sub: clientId,
  };
  const signingInput = `${base64UrlJson(header)}.${base64UrlJson(payload)}`;
  const key = await crypto.subtle.importKey(
    'pkcs8',
    pemBytes(env.APPLE_PRIVATE_KEY),
    { name: 'ECDSA', namedCurve: 'P-256' },
    false,
    ['sign'],
  );
  // WebCrypto returns the raw r||s form JWS ES256 expects.
  const signature = await crypto.subtle.sign({ name: 'ECDSA', hash: 'SHA-256' }, key, new TextEncoder().encode(signingInput));
  return `${signingInput}.${base64UrlFromBytes(new Uint8Array(signature))}`;
}

async function postForm(fetchImpl, url, fields) {
  try {
    return await fetchImpl(url, {
      method: 'POST',
      headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
      body: new URLSearchParams(fields).toString(),
      signal: timeoutSignal(),
    });
  } catch (_) {
    return null;
  }
}

// ---------------------------------------------------------------------------
// Nonces
// ---------------------------------------------------------------------------

/**
 * A fresh Apple nonce for one challenge: the raw value goes to the app, which
 * gives Apple its hash; only the hash (lowercase hex SHA-256 of the UTF-8 raw
 * value, the app's existing AppleSignInNonce form) is stored.
 */
export async function newAppleNonce() {
  const bytes = crypto.getRandomValues(new Uint8Array(32));
  const raw = base64UrlFromBytes(bytes);
  return { raw, hash: await sha256Hex(raw) };
}

export async function sha256Hex(value) {
  const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(value));
  return [...new Uint8Array(digest)].map((byte) => byte.toString(16).padStart(2, '0')).join('');
}

// ---------------------------------------------------------------------------
// Encoding helpers
// ---------------------------------------------------------------------------

function constantTimeEqual(left, right) {
  if (typeof left !== 'string' || typeof right !== 'string' || left.length !== right.length) return false;
  let difference = 0;
  for (let index = 0; index < left.length; index += 1) {
    difference |= left.charCodeAt(index) ^ right.charCodeAt(index);
  }
  return difference === 0;
}

function timeoutSignal() {
  return typeof AbortSignal?.timeout === 'function' ? AbortSignal.timeout(PROVIDER_TIMEOUT_MS) : undefined;
}

async function readJson(response) {
  try {
    return await response.json();
  } catch (_) {
    return null;
  }
}

function base64UrlBytes(segment) {
  if (typeof segment !== 'string' || !/^[A-Za-z0-9_-]*$/.test(segment)) throw new Error('not base64url');
  const normalized = segment.replace(/-/g, '+').replace(/_/g, '/');
  const padded = normalized + '='.repeat((4 - (normalized.length % 4)) % 4);
  const binary = atob(padded);
  const bytes = new Uint8Array(binary.length);
  for (let index = 0; index < binary.length; index += 1) bytes[index] = binary.charCodeAt(index);
  return bytes;
}

function base64UrlFromBytes(bytes) {
  let binary = '';
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

function base64UrlJson(value) {
  return base64UrlFromBytes(new TextEncoder().encode(JSON.stringify(value)));
}

function utf8(bytes) {
  return new TextDecoder().decode(bytes);
}

function pemBytes(pem) {
  const body = String(pem)
    .replace(/\\n/g, '\n')
    .replace(/-----BEGIN [A-Z ]+-----/, '')
    .replace(/-----END [A-Z ]+-----/, '')
    .replace(/\s+/g, '');
  const binary = atob(body);
  const bytes = new Uint8Array(binary.length);
  for (let index = 0; index < binary.length; index += 1) bytes[index] = binary.charCodeAt(index);
  return bytes;
}
