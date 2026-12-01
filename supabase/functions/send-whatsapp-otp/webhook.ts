// Standard Webhooks verification for Supabase Auth HTTP hooks.
//
// Supabase Auth signs every hook request (https://www.standardwebhooks.com):
//   webhook-id         a new UUID for every attempt, retries included
//   webhook-timestamp  Unix seconds
//   webhook-signature  "v1,<base64 HMAC-SHA256>" entries; Supabase Auth joins
//                      several with ", ", the specification with " "
// The signed content is `${id}.${timestamp}.${raw body}` and the key is the
// base64 part of the hook secret "v1,whsec_<base64>". Verification uses the
// raw request bytes, never a re-serialized JSON value.

const SECRET_PREFIX = 'v1,whsec_';
const BASE64 = /^[A-Za-z0-9+/]+={0,2}$/;
const WEBHOOK_ID = /^[A-Za-z0-9_.:-]{1,128}$/;
const TIMESTAMP = /^[0-9]{1,12}$/;
const MAX_SIGNATURES = 10;
const MIN_SECRET_BYTES = 16;

export type WebhookFailure =
  | 'missing_headers'
  | 'bad_id'
  | 'bad_timestamp'
  | 'timestamp_too_old'
  | 'timestamp_in_future'
  | 'bad_signature_header'
  | 'signature_mismatch';

export type WebhookResult =
  | { ok: true; id: string; timestamp: number }
  | { ok: false; reason: WebhookFailure };

function decodeBase64(value: string): Uint8Array<ArrayBuffer> | null {
  if (value.length === 0 || value.length % 4 !== 0 || !BASE64.test(value)) {
    return null;
  }
  try {
    const binary = atob(value);
    const bytes = new Uint8Array(binary.length);
    for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
    return bytes;
  } catch {
    return null;
  }
}

/**
 * Parses the hook secret(s): one "v1,whsec_<base64>" value, or several
 * separated by "|" while a secret is being rotated. Null when any entry is
 * malformed, so a typo never silently disables one of the keys.
 */
export function parseHookSecrets(raw: string | undefined): Uint8Array<ArrayBuffer>[] | null {
  if (raw === undefined) return null;
  const entries = raw.split('|').map((entry) => entry.trim()).filter((e) => e.length > 0);
  if (entries.length === 0 || entries.length > 5) return null;
  const keys: Uint8Array<ArrayBuffer>[] = [];
  for (const entry of entries) {
    if (!entry.startsWith(SECRET_PREFIX)) return null;
    const key = decodeBase64(entry.slice(SECRET_PREFIX.length));
    if (key === null || key.length < MIN_SECRET_BYTES) return null;
    keys.push(key);
  }
  return keys;
}

function signatureCandidates(header: string): Uint8Array<ArrayBuffer>[] | null {
  const candidates: Uint8Array<ArrayBuffer>[] = [];
  for (const token of header.trim().split(/\s+/)) {
    const entry = token.replace(/,+$/, '');
    if (entry.length === 0) continue;
    const comma = entry.indexOf(',');
    if (comma < 0) return null;
    // Other versions (for example asymmetric "v1a") are not ours to check.
    if (entry.slice(0, comma) !== 'v1') continue;
    const bytes = decodeBase64(entry.slice(comma + 1));
    if (bytes === null) return null;
    candidates.push(bytes);
    if (candidates.length > MAX_SIGNATURES) return null;
  }
  return candidates.length === 0 ? null : candidates;
}

/** Constant-time for equal lengths; lengths are not secret. */
function sameBytes(a: Uint8Array, b: Uint8Array): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a[i] ^ b[i];
  return diff === 0;
}

async function hmacSha256(key: Uint8Array<ArrayBuffer>, content: Uint8Array<ArrayBuffer>): Promise<Uint8Array> {
  const cryptoKey = await crypto.subtle.importKey(
    'raw',
    key,
    { name: 'HMAC', hash: 'SHA-256' },
    false,
    ['sign'],
  );
  return new Uint8Array(await crypto.subtle.sign('HMAC', cryptoKey, content));
}

export async function verifyWebhook(input: {
  headers: Headers;
  body: Uint8Array<ArrayBuffer>;
  secrets: readonly Uint8Array<ArrayBuffer>[];
  nowSeconds: number;
  toleranceSeconds: number;
}): Promise<WebhookResult> {
  const id = input.headers.get('webhook-id');
  const timestampText = input.headers.get('webhook-timestamp');
  const signatureHeader = input.headers.get('webhook-signature');
  if (id === null || timestampText === null || signatureHeader === null) {
    return { ok: false, reason: 'missing_headers' };
  }
  if (!WEBHOOK_ID.test(id)) return { ok: false, reason: 'bad_id' };
  if (!TIMESTAMP.test(timestampText)) return { ok: false, reason: 'bad_timestamp' };
  const timestamp = Number(timestampText);
  if (input.nowSeconds - timestamp > input.toleranceSeconds) {
    return { ok: false, reason: 'timestamp_too_old' };
  }
  if (timestamp - input.nowSeconds > input.toleranceSeconds) {
    return { ok: false, reason: 'timestamp_in_future' };
  }
  const candidates = signatureCandidates(signatureHeader);
  if (candidates === null) return { ok: false, reason: 'bad_signature_header' };

  const prefix = new TextEncoder().encode(`${id}.${timestampText}.`);
  const content = new Uint8Array(prefix.length + input.body.length);
  content.set(prefix, 0);
  content.set(input.body, prefix.length);

  for (const secret of input.secrets) {
    const expected = await hmacSha256(secret, content);
    let matched = false;
    // Every candidate is compared, so timing does not reveal which matched.
    for (const candidate of candidates) {
      if (sameBytes(candidate, expected)) matched = true;
    }
    if (matched) return { ok: true, id, timestamp };
  }
  return { ok: false, reason: 'signature_mismatch' };
}
