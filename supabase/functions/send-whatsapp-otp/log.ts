// One JSON line per request with fixed field names and short category
// values only. The shape itself keeps codes, tokens, phone numbers, payloads
// and Meta error text out: an unknown field, a number in a text field, or a
// text value that is not a short plain token is dropped, not logged.

const TEXT_FIELDS = new Set([
  'event',
  'outcome',
  'reason',
  'kind',
  'country',
  'language',
  'user_ref',
  'meta_status',
  'problems',
]);
const NUMBER_FIELDS = new Set(['meta_http', 'meta_code', 'duration_ms']);
const SAFE_TEXT = /^[a-z_.:+,\-]{0,120}$|^\+971$/i;

export type LogFields = Record<string, string | number | boolean | null | undefined>;
export type Logger = (fields: LogFields) => void;

export function safeLine(fields: LogFields): string {
  const out: Record<string, string | number | boolean> = { fn: 'send-whatsapp-otp' };
  for (const [key, value] of Object.entries(fields)) {
    if (value === null || value === undefined) continue;
    if (NUMBER_FIELDS.has(key)) {
      if (typeof value === 'number' && Number.isInteger(value)) out[key] = value;
    } else if (TEXT_FIELDS.has(key)) {
      // Letters and punctuation only (no digits), so neither a code nor a
      // phone number can pass as a category by mistake.
      if (typeof value === 'boolean') out[key] = value;
      else if (typeof value === 'string' && SAFE_TEXT.test(value)) out[key] = value;
    }
  }
  return JSON.stringify(out);
}

export function createLogger(sink: (line: string) => void = console.log): Logger {
  return (fields) => sink(safeLine(fields));
}

const REF_ALPHABET = 'abcdefghjkmnpqrstuvwxyz';

/** A short, stable, letters-only reference to an account for correlating
 * log lines; not reversible to the account id. */
export async function userRef(userId: string): Promise<string> {
  const digest = new Uint8Array(
    await crypto.subtle.digest('SHA-256', new TextEncoder().encode(`bw-otp-log|${userId}`)),
  );
  return Array.from(digest.slice(0, 10), (b) => REF_ALPHABET[b % REF_ALPHABET.length]).join('');
}
