// The Send SMS hook input and where its code must go.
//
// Supabase Auth (internal/hooks/v0hooks, v2.198.0 and master) sends
//   { "metadata": {...}, "user": <auth user>, "sms": { "otp", "phone" } }
// `sms.phone` is the number the code is for: the account's own number for a
// phone sign-in, sign-up confirmation or reauthentication, and the NEW number
// for a phone change (Supabase Auth also sets the user's pending phone change
// to it before calling the hook; the user JSON names that field `new_phone`).
// The OTP type and the requested channel are not sent. Nothing here generates
// or checks a code; the code is only forwarded.

import { toE164 } from './phone.ts';

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
// Supabase Auth's OTP length is configurable from 6 to 10 digits; the app
// itself only accepts 6.
const OTP = /^[0-9]{6,10}$/;
const LANGUAGE_HINT = /^[A-Za-z]{2,3}([_-][A-Za-z]{2})?$/;

export type DeliveryKind = 'own_number' | 'phone_change';

export interface HookRequest {
  userId: string;
  otp: string;
  destination: string;
  kind: DeliveryKind;
  /** A language the account asked for, if any; only ever matched against
   * the approved template languages. */
  languageHint: string | null;
}

export type PayloadFailure =
  | 'not_json'
  | 'not_object'
  | 'user_missing'
  | 'user_id_invalid'
  | 'sms_missing'
  | 'otp_invalid'
  | 'phone_invalid'
  | 'destination_missing'
  | 'destination_mismatch'
  | 'destination_ambiguous';

export type PayloadResult =
  | { ok: true; value: HookRequest }
  | { ok: false; reason: PayloadFailure };

function isObject(value: unknown): value is Record<string, unknown> {
  return typeof value === 'object' && value !== null && !Array.isArray(value);
}

/** Absent or empty → null; present but not a number → 'invalid'. */
function optionalPhone(value: unknown): string | null | 'invalid' {
  if (value === undefined || value === null) return null;
  if (typeof value !== 'string') return 'invalid';
  if (value.trim().length === 0) return null;
  return toE164(value) ?? 'invalid';
}

function languageHint(user: Record<string, unknown>): string | null {
  const metadata = user['user_metadata'];
  if (!isObject(metadata)) return null;
  const hint = metadata['preferred_language'];
  return typeof hint === 'string' && LANGUAGE_HINT.test(hint) ? hint : null;
}

export function parseHookPayload(text: string): PayloadResult {
  let parsed: unknown;
  try {
    parsed = JSON.parse(text);
  } catch {
    return { ok: false, reason: 'not_json' };
  }
  if (!isObject(parsed)) return { ok: false, reason: 'not_object' };

  const user = parsed['user'];
  if (!isObject(user)) return { ok: false, reason: 'user_missing' };
  const userId = user['id'];
  if (typeof userId !== 'string' || !UUID.test(userId)) {
    return { ok: false, reason: 'user_id_invalid' };
  }

  const sms = parsed['sms'];
  if (!isObject(sms)) return { ok: false, reason: 'sms_missing' };
  const otp = sms['otp'];
  if (typeof otp !== 'string' || !OTP.test(otp)) {
    return { ok: false, reason: 'otp_invalid' };
  }

  const target = optionalPhone(sms['phone']);
  const own = optionalPhone(user['phone']);
  // models.User serializes the pending number as `new_phone`.
  const pending = optionalPhone(user['new_phone']);
  if (target === 'invalid' || own === 'invalid' || pending === 'invalid') {
    return { ok: false, reason: 'phone_invalid' };
  }

  let destination: string;
  let kind: DeliveryKind;
  if (target !== null) {
    // The number the code is for must be one the account holds or asked for.
    if (own !== null && target === own) {
      destination = target;
      kind = 'own_number';
    } else if (pending !== null && target === pending) {
      destination = target;
      kind = 'phone_change';
    } else {
      return { ok: false, reason: 'destination_mismatch' };
    }
  } else if (pending !== null) {
    // Without `sms.phone` a sign-in to the current number and a phone change
    // to the pending one look the same. Never guess which number gets it.
    return { ok: false, reason: 'destination_ambiguous' };
  } else if (own !== null) {
    destination = own;
    kind = 'own_number';
  } else {
    return { ok: false, reason: 'destination_missing' };
  }

  return {
    ok: true,
    value: {
      userId: userId.toLowerCase(),
      otp,
      destination,
      kind,
      languageHint: languageHint(user),
    },
  };
}
