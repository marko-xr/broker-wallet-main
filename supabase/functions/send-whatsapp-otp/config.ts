// Configuration from Edge Function secrets (never Flutter, Git or logs).
//
//   SEND_SMS_HOOK_SECRETS              required: the Send SMS hook secret
//                                      "v1,whsec_<base64>" ("|" separates two
//                                      while rotating)
//   WHATSAPP_ACCESS_TOKEN              required: Meta System User token with
//                                      whatsapp_business_messaging
//   WHATSAPP_PHONE_NUMBER_ID           required: the sending number's id
//   WHATSAPP_OTP_TEMPLATE_NAME         required: approved AUTHENTICATION
//                                      template with a Copy Code button
//   WHATSAPP_OTP_TEMPLATE_LANGUAGES    required: approved languages, e.g. "ar,en"
//   WHATSAPP_OTP_DEFAULT_LANGUAGE      required: one of those languages
//   WHATSAPP_OTP_ENABLED               "true" to send; anything else refuses
//   WHATSAPP_OTP_REPLAY_STORE          required: "memory-acknowledged" (the
//                                      only implemented store; see ledger.ts)
//   WHATSAPP_GRAPH_API_VERSION         default "v27.0"
//   WHATSAPP_OTP_ALLOWED_PREFIXES      default "+9715" (UAE mobile numbers)
//   WHATSAPP_OTP_DESTINATION_ALLOWLIST optional: comma-separated E.164
//                                      numbers; when set, only they receive
//   WHATSAPP_OTP_PHONE_CHANGE          "refuse" (default) or "deliver"
//   WHATSAPP_OTP_META_TIMEOUT_MS       default 3500, 1000..4000 (Supabase Auth
//                                      gives the whole hook 5 s)

import { parseHookSecrets } from './webhook.ts';
import { isGraphVersion, isLanguageCode, isPhoneNumberId, isTemplateName } from './meta.ts';
import { toE164 } from './phone.ts';

export type PhoneChangePolicy = 'refuse' | 'deliver';

export interface DeliveryConfig {
  accessToken: string;
  phoneNumberId: string;
  graphApiVersion: string;
  templateName: string;
  templateLanguages: string[];
  defaultLanguage: string;
  allowedPrefixes: string[];
  destinationAllowlist: Set<string> | null;
  phoneChangePolicy: PhoneChangePolicy;
  metaTimeoutMs: number;
  /** HMAC key for the send ledger, derived from the hook secret. */
  dedupKey: CryptoKey;
}

export interface LoadedConfig {
  /** Null when the hook secret is missing or malformed: nothing can be
   * authenticated, so every request is refused. */
  hookSecrets: Uint8Array<ArrayBuffer>[] | null;
  /** Null when anything needed to send is missing, invalid or switched off;
   * [problems] says what (fixed codes, never values). */
  delivery: DeliveryConfig | null;
  problems: string[];
  timestampToleranceSeconds: number;
}

export const TIMESTAMP_TOLERANCE_SECONDS = 300;
const PREFIX = /^\+[1-9][0-9]{0,6}$/;

function list(raw: string | undefined): string[] {
  return (raw ?? '').split(',').map((v) => v.trim()).filter((v) => v.length > 0);
}

export async function loadConfig(env: (name: string) => string | undefined): Promise<LoadedConfig> {
  const problems: string[] = [];
  const hookSecrets = parseHookSecrets(env('SEND_SMS_HOOK_SECRETS'));
  if (hookSecrets === null) problems.push('hook_secret_invalid');

  if (env('WHATSAPP_OTP_ENABLED') !== 'true') problems.push('disabled');

  const accessToken = (env('WHATSAPP_ACCESS_TOKEN') ?? '').trim();
  if (accessToken.length < 20 || /\s/.test(accessToken)) problems.push('access_token_invalid');

  const phoneNumberId = (env('WHATSAPP_PHONE_NUMBER_ID') ?? '').trim();
  if (!isPhoneNumberId(phoneNumberId)) problems.push('phone_number_id_invalid');

  const graphApiVersion = (env('WHATSAPP_GRAPH_API_VERSION') ?? 'v27.0').trim();
  if (!isGraphVersion(graphApiVersion)) problems.push('graph_version_invalid');

  const templateName = (env('WHATSAPP_OTP_TEMPLATE_NAME') ?? '').trim();
  if (!isTemplateName(templateName)) problems.push('template_name_invalid');

  const templateLanguages = list(env('WHATSAPP_OTP_TEMPLATE_LANGUAGES'));
  if (
    templateLanguages.length === 0 || templateLanguages.length > 10 ||
    !templateLanguages.every(isLanguageCode) ||
    new Set(templateLanguages).size !== templateLanguages.length
  ) {
    problems.push('template_languages_invalid');
  }
  const defaultLanguage = (env('WHATSAPP_OTP_DEFAULT_LANGUAGE') ?? '').trim();
  if (!templateLanguages.includes(defaultLanguage)) problems.push('default_language_invalid');

  const prefixesRaw = env('WHATSAPP_OTP_ALLOWED_PREFIXES');
  const allowedPrefixes = prefixesRaw === undefined ? ['+9715'] : list(prefixesRaw);
  if (allowedPrefixes.length === 0 || !allowedPrefixes.every((p) => PREFIX.test(p))) {
    problems.push('allowed_prefixes_invalid');
  }

  let destinationAllowlist: Set<string> | null = null;
  const allowlistRaw = env('WHATSAPP_OTP_DESTINATION_ALLOWLIST');
  if (allowlistRaw !== undefined && allowlistRaw.trim().length > 0) {
    const numbers = list(allowlistRaw).map(toE164);
    if (numbers.length === 0 || numbers.some((n) => n === null)) {
      problems.push('destination_allowlist_invalid');
    } else {
      destinationAllowlist = new Set(numbers as string[]);
    }
  }

  const phoneChangeRaw = (env('WHATSAPP_OTP_PHONE_CHANGE') ?? 'refuse').trim();
  if (phoneChangeRaw !== 'refuse' && phoneChangeRaw !== 'deliver') {
    problems.push('phone_change_policy_invalid');
  }

  // Memory-only replay protection is a known gap (ledger.ts); it is used only
  // when the operator has acknowledged it explicitly.
  if (env('WHATSAPP_OTP_REPLAY_STORE') !== 'memory-acknowledged') {
    problems.push('replay_store_unacknowledged');
  }

  const timeoutRaw = env('WHATSAPP_OTP_META_TIMEOUT_MS');
  const metaTimeoutMs = timeoutRaw === undefined ? 3500 : Number(timeoutRaw);
  if (!Number.isInteger(metaTimeoutMs) || metaTimeoutMs < 1000 || metaTimeoutMs > 4000) {
    problems.push('meta_timeout_invalid');
  }

  let delivery: DeliveryConfig | null = null;
  if (problems.length === 0 && hookSecrets !== null) {
    // A separate key per purpose: the ledger digest is not a hook signature.
    const material = await crypto.subtle.importKey('raw', hookSecrets[0], 'HKDF', false, ['deriveKey']);
    const dedupKey = await crypto.subtle.deriveKey(
      {
        name: 'HKDF',
        hash: 'SHA-256',
        salt: new Uint8Array(0),
        info: new TextEncoder().encode('bw-whatsapp-otp-send-ledger-v1'),
      },
      material,
      { name: 'HMAC', hash: 'SHA-256', length: 256 },
      false,
      ['sign'],
    );
    delivery = {
      accessToken,
      phoneNumberId,
      graphApiVersion,
      templateName,
      templateLanguages,
      defaultLanguage,
      allowedPrefixes,
      destinationAllowlist,
      phoneChangePolicy: phoneChangeRaw as PhoneChangePolicy,
      metaTimeoutMs,
      dedupKey,
    };
  }

  return {
    hookSecrets,
    delivery,
    problems,
    timestampToleranceSeconds: TIMESTAMP_TOLERANCE_SECONDS,
  };
}

/** The approved template language for an account's hint, else the default. */
export function chooseLanguage(config: DeliveryConfig, hint: string | null): string {
  if (hint === null) return config.defaultLanguage;
  const normalized = hint.replace('-', '_');
  const exact = config.templateLanguages.find((l) => l.toLowerCase() === normalized.toLowerCase());
  if (exact !== undefined) return exact;
  const base = normalized.split('_')[0].toLowerCase();
  return config.templateLanguages.find((l) => l.split('_')[0] === base) ?? config.defaultLanguage;
}
