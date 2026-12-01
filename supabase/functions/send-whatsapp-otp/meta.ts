// Meta WhatsApp Cloud API: one authentication-template message with a Copy
// Code button.
//
// POST https://graph.facebook.com/<version>/<phone-number-id>/messages with
// the code twice: the body parameter and the button parameter (sub_type
// "url", index "0"; Meta turns a created OTP button into a URL button). An
// accepted request means Meta took the message, not that WhatsApp delivered
// it: delivery is reported later, and only through Meta webhooks.

import { metaRecipient } from './phone.ts';

const GRAPH_VERSION = /^v[0-9]{1,3}\.[0-9]{1,2}$/;
const PHONE_NUMBER_ID = /^[0-9]{5,30}$/;
const TEMPLATE_NAME = /^[a-z0-9_]{1,512}$/;
const LANGUAGE_CODE = /^[a-z]{2,3}(_[A-Z]{2})?$/;
const MAX_RESPONSE_BYTES = 64 * 1024;

export function isGraphVersion(value: string): boolean {
  return GRAPH_VERSION.test(value);
}
export function isPhoneNumberId(value: string): boolean {
  return PHONE_NUMBER_ID.test(value);
}
export function isTemplateName(value: string): boolean {
  return TEMPLATE_NAME.test(value);
}
export function isLanguageCode(value: string): boolean {
  return LANGUAGE_CODE.test(value);
}

export interface MetaSendInput {
  graphApiVersion: string;
  phoneNumberId: string;
  accessToken: string;
  templateName: string;
  language: string;
  destination: string;
  otp: string;
  timeoutMs: number;
  fetch: typeof fetch;
}

/** Why Meta refused a message. None of these sent anything. */
export type RejectionCategory =
  | 'configuration'
  | 'recipient'
  | 'rate_limited'
  | 'temporary'
  | 'unknown';

export type MetaOutcome =
  | { kind: 'accepted'; status: 'accepted' | 'held_for_quality_assessment' | 'unspecified' }
  | { kind: 'rejected'; category: RejectionCategory; httpStatus: number; metaCode: number | null }
  | {
    kind: 'ambiguous';
    reason: 'timeout' | 'network' | 'server_error' | 'unreadable_response' | 'delivery_paused';
    httpStatus: number | null;
    metaCode: number | null;
  };

export function templateMessage(input: {
  templateName: string;
  language: string;
  destination: string;
  otp: string;
}): Record<string, unknown> {
  return {
    messaging_product: 'whatsapp',
    recipient_type: 'individual',
    to: metaRecipient(input.destination),
    type: 'template',
    template: {
      name: input.templateName,
      language: { code: input.language },
      components: [
        { type: 'body', parameters: [{ type: 'text', text: input.otp }] },
        {
          type: 'button',
          sub_type: 'url',
          index: '0',
          parameters: [{ type: 'text', text: input.otp }],
        },
      ],
    },
  };
}

const RATE_LIMITED = new Set([4, 17, 32, 613, 80007, 130429, 131056]);
const RECIPIENT = new Set([131021, 131026]);
const TEMPORARY = new Set([1, 2, 131016, 133004]);
const CONFIGURATION = new Set([
  0, 3, 10, 100, 190, 368, 131005, 131008, 131009, 131030, 131031, 131042,
  131045, 131047, 131048, 131051, 131057, 132000, 132001, 132005, 132007,
  132012, 132015, 132016, 133010, 135000,
]);

export function rejectionCategory(code: number | null): RejectionCategory {
  if (code === null) return 'unknown';
  if (RATE_LIMITED.has(code)) return 'rate_limited';
  if (RECIPIENT.has(code)) return 'recipient';
  if (TEMPORARY.has(code)) return 'temporary';
  if (CONFIGURATION.has(code) || (code >= 200 && code <= 299)) return 'configuration';
  return 'unknown';
}

function metaErrorCode(body: unknown): number | null {
  if (typeof body !== 'object' || body === null) return null;
  const error = (body as Record<string, unknown>)['error'];
  if (typeof error !== 'object' || error === null) return null;
  const code = (error as Record<string, unknown>)['code'];
  return typeof code === 'number' && Number.isInteger(code) ? code : null;
}

function acceptedMessage(body: unknown):
  | { id: string; status: string | null }
  | null {
  if (typeof body !== 'object' || body === null) return null;
  const messages = (body as Record<string, unknown>)['messages'];
  if (!Array.isArray(messages) || messages.length !== 1) return null;
  const message = messages[0];
  if (typeof message !== 'object' || message === null) return null;
  const id = (message as Record<string, unknown>)['id'];
  if (typeof id !== 'string' || id.length === 0 || id.length > 512) return null;
  const status = (message as Record<string, unknown>)['message_status'];
  return { id, status: typeof status === 'string' ? status : null };
}

async function readJson(response: Response): Promise<unknown> {
  const text = await response.text();
  if (text.length > MAX_RESPONSE_BYTES) throw new Error('oversized');
  return JSON.parse(text);
}

/**
 * Sends the template. Never throws: every result is an outcome, and an
 * outcome that cannot rule out a sent message is `ambiguous`.
 */
export async function sendTemplate(input: MetaSendInput): Promise<MetaOutcome> {
  const url = `https://graph.facebook.com/${input.graphApiVersion}/${input.phoneNumberId}/messages`;
  const signal = AbortSignal.timeout(input.timeoutMs);
  let response: Response;
  try {
    response = await input.fetch(url, {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${input.accessToken}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify(templateMessage(input)),
      signal,
      redirect: 'error',
    });
  } catch (error) {
    const timedOut = error instanceof DOMException &&
      (error.name === 'TimeoutError' || error.name === 'AbortError');
    return {
      kind: 'ambiguous',
      reason: timedOut ? 'timeout' : 'network',
      httpStatus: null,
      metaCode: null,
    };
  }

  let body: unknown = null;
  let readable = true;
  try {
    body = await readJson(response);
  } catch (error) {
    readable = false;
    if (error instanceof DOMException && (error.name === 'TimeoutError' || error.name === 'AbortError')) {
      return { kind: 'ambiguous', reason: 'timeout', httpStatus: response.status, metaCode: null };
    }
  }

  if (response.status >= 200 && response.status < 300) {
    const message = readable ? acceptedMessage(body) : null;
    if (message === null) {
      return { kind: 'ambiguous', reason: 'unreadable_response', httpStatus: response.status, metaCode: null };
    }
    switch (message.status) {
      case null:
        return { kind: 'accepted', status: 'unspecified' };
      case 'accepted':
        return { kind: 'accepted', status: 'accepted' };
      case 'held_for_quality_assessment':
        return { kind: 'accepted', status: 'held_for_quality_assessment' };
      default:
        // "paused" (or anything new): Meta holds the message and may send it
        // later. The code is not stored by Supabase Auth unless this call
        // succeeds, so a late delivery would carry a code that never works.
        return { kind: 'ambiguous', reason: 'delivery_paused', httpStatus: response.status, metaCode: null };
    }
  }

  const metaCode = readable ? metaErrorCode(body) : null;
  if (response.status >= 500) {
    return { kind: 'ambiguous', reason: 'server_error', httpStatus: response.status, metaCode };
  }
  return {
    kind: 'rejected',
    category: response.status === 429 && metaCode === null
      ? 'rate_limited'
      : rejectionCategory(metaCode),
    httpStatus: response.status,
    metaCode,
  };
}
