// Destination phone numbers: canonical E.164 and the delivery policy.
//
// Supabase Auth stores phone numbers as international digits without the
// leading "+" ("971501234567"); the hook payload may carry either form. The
// function only ever works with the canonical "+<digits>" form and never
// guesses a country for a national number.

const E164 = /^\+[1-9][0-9]{7,14}$/;
const UAE_MOBILE = /^\+9715[0-9]{8}$/;

/** Canonical E.164, or null when [raw] is not an international number. */
export function toE164(raw: unknown): string | null {
  if (typeof raw !== 'string') return null;
  const compact = raw.trim().replace(/[\s\-().]/g, '');
  if (compact.length === 0 || compact.length > 20) return null;
  const withPlus = compact.startsWith('+') ? compact : `+${compact}`;
  return E164.test(withPlus) ? withPlus : null;
}

/** Digits only, as Meta's own `to` examples show. */
export function metaRecipient(e164: string): string {
  return e164.slice(1);
}

/** The country-code part used in logs: "+971", never the number. */
export function logCountry(e164: string): string {
  return e164.startsWith('+971') ? '+971' : 'other';
}

export type DestinationRefusal = 'outside_allowed_prefixes' | 'not_in_allowlist';

/**
 * Applies the delivery policy to a canonical number. A UAE number must also
 * be a UAE mobile number (+9715XXXXXXXX), the same rule as the app and the
 * Before User Created policy.
 */
export function destinationRefusal(
  e164: string,
  allowedPrefixes: readonly string[],
  allowlist: ReadonlySet<string> | null,
): DestinationRefusal | null {
  if (!allowedPrefixes.some((prefix) => e164.startsWith(prefix))) {
    return 'outside_allowed_prefixes';
  }
  if (e164.startsWith('+971') && !UAE_MOBILE.test(e164)) {
    return 'outside_allowed_prefixes';
  }
  if (allowlist !== null && !allowlist.has(e164)) return 'not_in_allowlist';
  return null;
}
