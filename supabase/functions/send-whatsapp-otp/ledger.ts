// Durable replay and duplicate-send ledger (migration
// 20261201120000_whatsapp_otp_delivery_ledger.sql).
//
// One claim per delivery, in one database transaction:
//   webhook key  a signed request is processed once (replay protection);
//   send key     one message per (account, number, code). Supabase Auth
//                retries a hook with a NEW webhook-id and the same payload,
//                so only this key stops a retry, a replay or a racing
//                duplicate from sending twice.
// Both keys are HMAC-SHA256 with WHATSAPP_OTP_LEDGER_KEY, a secret the
// database never sees: the table holds no code, number, account id or token.
//
// The ledger lives in the database, not in the isolate, so it holds across
// isolates and restarts. When it cannot answer (timeout, HTTP error, an
// unexpected value) the claim throws and the handler refuses to send. There
// is no in-memory fallback.

export type ClaimOutcome = 'claimed' | 'replayed_webhook' | 'already_sent' | 'in_doubt';
export type FinishOutcome = 'accepted' | 'rejected' | 'unknown';

export interface DeliveryLedger {
  /** Throws when the ledger cannot answer. */
  claim(webhookKey: string, sendKey: string): Promise<ClaimOutcome>;
  /** Records the Meta outcome of a claimed send; false when nothing was
   * pending for the key. Throws when the ledger cannot answer. */
  finish(sendKey: string, outcome: FinishOutcome): Promise<boolean>;
}

export class LedgerError extends Error {}

const CLAIM_OUTCOMES = new Set<string>(['claimed', 'replayed_webhook', 'already_sent', 'in_doubt']);

/** The two functions of the migration, called through PostgREST as
 * service_role (the only role that may execute them). */
export class PostgrestDeliveryLedger implements DeliveryLedger {
  private readonly url: string;
  private readonly serviceRoleKey: string;
  private readonly fetchImpl: typeof fetch;
  private readonly claimTimeoutMs: number;
  private readonly finishTimeoutMs: number;

  constructor(options: {
    supabaseUrl: string;
    serviceRoleKey: string;
    fetch: typeof fetch;
    claimTimeoutMs: number;
    finishTimeoutMs: number;
  }) {
    this.url = options.supabaseUrl.replace(/\/+$/, '');
    this.serviceRoleKey = options.serviceRoleKey;
    this.fetchImpl = options.fetch;
    this.claimTimeoutMs = options.claimTimeoutMs;
    this.finishTimeoutMs = options.finishTimeoutMs;
  }

  private async rpc(name: string, args: Record<string, string>, timeoutMs: number): Promise<unknown> {
    let response: Response;
    try {
      response = await this.fetchImpl(`${this.url}/rest/v1/rpc/${name}`, {
        method: 'POST',
        headers: {
          apikey: this.serviceRoleKey,
          Authorization: `Bearer ${this.serviceRoleKey}`,
          'Content-Type': 'application/json',
          Accept: 'application/json',
        },
        body: JSON.stringify(args),
        signal: AbortSignal.timeout(timeoutMs),
        redirect: 'error',
      });
    } catch {
      throw new LedgerError(`ledger_${name}_unreachable`);
    }
    // Status only: a PostgREST error body can echo the arguments.
    if (!response.ok) {
      await response.body?.cancel().catch(() => undefined);
      throw new LedgerError(`ledger_${name}_http_${response.status}`);
    }
    try {
      return await response.json();
    } catch {
      throw new LedgerError(`ledger_${name}_unreadable`);
    }
  }

  async claim(webhookKey: string, sendKey: string): Promise<ClaimOutcome> {
    const value = await this.rpc(
      'claim_whatsapp_otp_send',
      { p_webhook_key: webhookKey, p_send_key: sendKey },
      this.claimTimeoutMs,
    );
    if (typeof value !== 'string' || !CLAIM_OUTCOMES.has(value)) {
      throw new LedgerError('ledger_claim_unexpected');
    }
    return value as ClaimOutcome;
  }

  async finish(sendKey: string, outcome: FinishOutcome): Promise<boolean> {
    const value = await this.rpc(
      'finish_whatsapp_otp_send',
      { p_send_key: sendKey, p_outcome: outcome },
      this.finishTimeoutMs,
    );
    if (typeof value !== 'boolean') throw new LedgerError('ledger_finish_unexpected');
    return value;
  }
}

function hex(bytes: ArrayBuffer): string {
  return Array.from(new Uint8Array(bytes), (b) => b.toString(16).padStart(2, '0')).join('');
}

/** The two ledger keys. The code goes into an HMAC and nowhere else. */
export async function ledgerKeys(
  ledgerKey: CryptoKey,
  input: { webhookId: string; userId: string; destination: string; otp: string },
): Promise<{ webhookKey: string; sendKey: string }> {
  const encode = (text: string) => new TextEncoder().encode(text);
  const webhookKey = hex(
    await crypto.subtle.sign('HMAC', ledgerKey, encode(`bw-whatsapp-otp-ledger-v1|webhook|${input.webhookId}`)),
  );
  const sendKey = hex(
    await crypto.subtle.sign(
      'HMAC',
      ledgerKey,
      encode(`bw-whatsapp-otp-ledger-v1|send|${input.userId}|${input.destination}|${input.otp}`),
    ),
  );
  return { webhookKey, sendKey };
}
