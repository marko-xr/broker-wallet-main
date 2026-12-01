// Test support shared by handler_test.ts and ledger_pg_test.ts. Never
// imported by the function itself (index.ts / handler.ts), so it is not part
// of the deployed bundle. No real secret, number or network.
import { assertFalse } from 'jsr:@std/assert@1';
import { loadConfig } from './config.ts';
import { createHandler } from './handler.ts';
import type { ClaimOutcome, DeliveryLedger, FinishOutcome } from './ledger.ts';
import { createLogger } from './log.ts';

export const UID = '0f8fad5b-d9cb-469f-a165-70867728950e';
export const PHONE = '971501234567'; // Supabase Auth's stored form
export const NEW_PHONE = '971559876543';
export const OTP = '482913';
export const TOKEN = 'EAAG-test-token-not-real-0123456789abcdef';
export const SERVICE_KEY = 'service-role-test-key-not-real-0123456789';
export const LEDGER_URL = 'https://ledger.test';
export const NOW = 1_764_600_000_000;

function base64(bytes: Uint8Array): string {
  return btoa(String.fromCharCode(...bytes));
}

export const secretBytes = crypto.getRandomValues(new Uint8Array(32));
export const SECRET = `v1,whsec_${base64(secretBytes)}`;
export const otherBytes = crypto.getRandomValues(new Uint8Array(32));
export const OTHER_SECRET = `v1,whsec_${base64(otherBytes)}`;
export const LEDGER_KEY = base64(crypto.getRandomValues(new Uint8Array(32)));

export const BASE_ENV: Record<string, string> = {
  SEND_SMS_HOOK_SECRETS: SECRET,
  WHATSAPP_ACCESS_TOKEN: TOKEN,
  WHATSAPP_PHONE_NUMBER_ID: '123456789012345',
  WHATSAPP_OTP_TEMPLATE_NAME: 'broker_wallet_login_code',
  WHATSAPP_OTP_TEMPLATE_LANGUAGES: 'ar,en',
  WHATSAPP_OTP_DEFAULT_LANGUAGE: 'ar',
  WHATSAPP_OTP_ENABLED: 'true',
  WHATSAPP_OTP_LEDGER_KEY: LEDGER_KEY,
  SUPABASE_URL: LEDGER_URL,
  SUPABASE_SERVICE_ROLE_KEY: SERVICE_KEY,
};

export async function sign(
  secret: Uint8Array<ArrayBuffer>,
  id: string,
  ts: number,
  body: Uint8Array<ArrayBuffer>,
): Promise<string> {
  const key = await crypto.subtle.importKey('raw', secret, { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
  const prefix = new TextEncoder().encode(`${id}.${ts}.`);
  const content = new Uint8Array(prefix.length + body.length);
  content.set(prefix);
  content.set(body, prefix.length);
  const mac = new Uint8Array(await crypto.subtle.sign('HMAC', key, content));
  return `v1,${base64(mac)}`;
}

export function hookBody(o: {
  phone?: string | null;
  newPhone?: string;
  smsPhone?: string | null;
  otp?: string;
  metadata?: Record<string, unknown>;
} = {}): string {
  const user: Record<string, unknown> = {
    id: UID,
    aud: 'authenticated',
    role: 'authenticated',
    email: '',
    phone: o.phone === undefined ? PHONE : o.phone,
    app_metadata: { provider: 'phone', providers: ['phone'] },
    user_metadata: o.metadata ?? {},
    identities: [],
    created_at: '2026-12-01T10:00:00Z',
    updated_at: '2026-12-01T10:00:00Z',
    is_anonymous: false,
  };
  if (o.newPhone !== undefined) user['new_phone'] = o.newPhone;
  const sms: Record<string, unknown> = { otp: o.otp ?? OTP };
  const smsPhone = o.smsPhone === undefined ? PHONE : o.smsPhone;
  if (smsPhone !== null) sms['phone'] = smsPhone;
  return JSON.stringify({
    metadata: { uuid: crypto.randomUUID(), time: '2026-12-01T10:00:00Z', name: 'send-sms', ip_address: '203.0.113.9' },
    user,
    sms,
  });
}

/**
 * The ledger contract with the migration's semantics, in memory, for handler
 * tests (the real SQL runs in ledger_pg_test.ts and the pgTAP file).
 */
export class TestLedger implements DeliveryLedger {
  rows = new Map<string, { kind: 'webhook' | 'send'; state: string; expiresAt: number }>();
  claims: { webhookKey: string; sendKey: string }[] = [];
  failClaim = false;
  failFinish = false;
  private readonly now: () => number;

  constructor(now: () => number) {
    this.now = now;
  }

  private live(key: string) {
    const row = this.rows.get(key);
    return row !== undefined && row.expiresAt > this.now() ? row : null;
  }

  claim(webhookKey: string, sendKey: string): Promise<ClaimOutcome> {
    if (this.failClaim) return Promise.reject(new Error('ledger down'));
    this.claims.push({ webhookKey, sendKey });
    if (this.live(webhookKey) !== null) return Promise.resolve('replayed_webhook');
    this.rows.set(webhookKey, { kind: 'webhook', state: 'seen', expiresAt: this.now() + 11 * 60_000 });
    const send = this.live(sendKey);
    if (send !== null && send.state !== 'rejected') {
      return Promise.resolve(send.state === 'accepted' ? 'already_sent' : 'in_doubt');
    }
    this.rows.set(sendKey, { kind: 'send', state: 'pending', expiresAt: this.now() + 15 * 60_000 });
    return Promise.resolve('claimed');
  }

  finish(sendKey: string, outcome: FinishOutcome): Promise<boolean> {
    if (this.failFinish) return Promise.reject(new Error('ledger down'));
    const row = this.live(sendKey);
    if (row === null || row.state !== 'pending') return Promise.resolve(false);
    row.state = outcome;
    return Promise.resolve(true);
  }
}

export interface MetaCall {
  url: string;
  headers: Headers;
  body: Record<string, unknown>;
}

export type MetaReply =
  | { status: number; body: unknown }
  | { raw: string; status: number }
  | 'timeout'
  | 'network';

export const ACCEPTED: MetaReply = {
  status: 200,
  body: {
    messaging_product: 'whatsapp',
    contacts: [{ input: `+${PHONE}`, wa_id: PHONE }],
    messages: [{ id: 'wamid.HBgLOTcxNTAx', message_status: 'accepted' }],
  },
};

export class Harness {
  calls: MetaCall[] = [];
  lines: string[] = [];
  reply: MetaReply = ACCEPTED;
  /** Delay before Meta answers, to let concurrent requests overlap. */
  metaDelayMs = 0;
  now = NOW;
  handler!: (r: Request) => Promise<Response>;
  ledger!: DeliveryLedger;

  static async start(options: {
    env?: Record<string, string | undefined>;
    ledger?: (h: Harness) => DeliveryLedger;
  } = {}): Promise<Harness> {
    const h = new Harness();
    const env = options.env ?? BASE_ENV;
    const config = await loadConfig((name) => env[name]);
    h.ledger = options.ledger ? options.ledger(h) : new TestLedger(() => h.now);
    h.handler = createHandler({
      config,
      ledger: config.delivery === null ? null : h.ledger,
      nowMs: () => h.now,
      log: createLogger((line) => h.lines.push(line)),
      fetch: h.metaFetch(),
    });
    return h;
  }

  metaFetch(): typeof fetch {
    return (async (input: string | URL | Request, init?: RequestInit) => {
      const url = typeof input === 'string' ? input : input instanceof URL ? input.href : input.url;
      this.calls.push({ url, headers: new Headers(init?.headers), body: JSON.parse(String(init?.body)) });
      const reply = this.reply;
      if (this.metaDelayMs > 0) await new Promise((r) => setTimeout(r, this.metaDelayMs));
      if (reply === 'network') throw new TypeError('error sending request');
      if (reply === 'timeout') {
        await new Promise<void>((_, reject) => {
          const signal = init?.signal;
          if (signal?.aborted) reject(signal.reason);
          signal?.addEventListener('abort', () => reject(signal.reason));
        });
      }
      if (typeof reply === 'object' && 'raw' in reply) {
        return new Response(reply.raw, { status: reply.status });
      }
      const r = reply as { status: number; body: unknown };
      return new Response(JSON.stringify(r.body), { status: r.status, headers: { 'Content-Type': 'application/json' } });
    }) as typeof fetch;
  }

  async send(
    body: string,
    o: {
      id?: string;
      ts?: number;
      secret?: Uint8Array<ArrayBuffer>;
      signature?: string;
      method?: string;
      headers?: Record<string, string>;
    } = {},
  ): Promise<{ status: number; json: Record<string, unknown> }> {
    const bytes = new TextEncoder().encode(body);
    const id = o.id ?? `msg_${crypto.randomUUID()}`;
    const ts = o.ts ?? Math.floor(this.now / 1000);
    const signature = o.signature ?? await sign(o.secret ?? secretBytes, id, ts, bytes);
    const request = new Request('http://localhost/functions/v1/send-whatsapp-otp', {
      method: o.method ?? 'POST',
      headers: {
        'Content-Type': 'application/json',
        'webhook-id': id,
        'webhook-timestamp': String(ts),
        'webhook-signature': signature,
        ...(o.headers ?? {}),
      },
      body: (o.method ?? 'POST') === 'GET' ? undefined : bytes,
    });
    const response = await this.handler(request);
    const text = await response.text();
    return { status: response.status, json: text.length === 0 ? {} : JSON.parse(text) };
  }

  lastLog(): Record<string, unknown> {
    return JSON.parse(this.lines[this.lines.length - 1]);
  }

  /** Nothing private ever reaches the logs. */
  assertLogsClean(): void {
    for (const line of this.lines) {
      for (const secret of [OTP, PHONE, NEW_PHONE, TOKEN, UID, SERVICE_KEY, '501234567', SECRET.slice(9, 30), LEDGER_KEY.slice(0, 20)]) {
        assertFalse(line.includes(secret), `log leaked a private value: ${line}`);
      }
      assertFalse(
        /[0-9]{6,}/.test(line.replace(/"(meta_code|meta_http|duration_ms)":[0-9]+/g, '')),
        `digits in log: ${line}`,
      );
    }
  }
}

export function hookError(json: Record<string, unknown>): { http_code: number; message: string } | null {
  const error = json['error'];
  return typeof error === 'object' && error !== null ? error as { http_code: number; message: string } : null;
}
