// Replay and duplicate-send ledger.
//
// Two kinds of key:
//   "id:<webhook-id>"      a signed request is processed once; a captured
//                          request replayed within the timestamp window is
//                          refused.
//   "send:<HMAC digest>"   one message per (account, number, code). Supabase
//                          Auth retries a hook with a NEW webhook-id but the
//                          same payload, so only this key stops a retry, a
//                          replay or a racing duplicate from sending twice.
// The digest is keyed with a server secret, so the ledger never holds a code.
//
// The in-memory ledger below lives in one Edge Function isolate. Supabase
// runs several isolates and restarts them at will, so it is NOT a complete
// production control: a replay that reaches another isolate is not seen.
// A durable ledger needs a database table and function (a migration), which
// is an owner decision; see docs/PHONE_AUTH_WHATSAPP.md, "Durable replay
// ledger". Until then the function refuses to send unless the operator sets
// WHATSAPP_OTP_REPLAY_STORE=memory-acknowledged.

export type SendState = 'pending' | 'sent' | 'ambiguous';

export type SendClaim = 'claimed' | 'already_sent' | 'in_doubt' | 'unavailable';

export interface DeliveryLedger {
  /** True the first time [id] is seen within [ttlSeconds]. */
  claimWebhookId(id: string, ttlSeconds: number): Promise<boolean | 'unavailable'>;
  /** Claims one send; anything but 'claimed' means do not send. */
  claimSend(key: string, ttlSeconds: number): Promise<SendClaim>;
  /** Records the outcome of a claimed send. */
  finishSend(key: string, state: 'sent' | 'ambiguous', ttlSeconds: number): Promise<void>;
  /** Forgets a claimed send that certainly sent nothing (Meta refused it). */
  releaseSend(key: string): Promise<void>;
}

interface Entry {
  state: SendState | 'seen';
  expiresAt: number;
}

export class MemoryDeliveryLedger implements DeliveryLedger {
  private readonly entries = new Map<string, Entry>();

  constructor(
    private readonly nowMs: () => number = Date.now,
    private readonly maxEntries = 20_000,
  ) {}

  private live(key: string): Entry | null {
    const entry = this.entries.get(key);
    if (entry === undefined) return null;
    if (entry.expiresAt <= this.nowMs()) {
      this.entries.delete(key);
      return null;
    }
    return entry;
  }

  /** False when full of live entries: then nothing new is accepted. */
  private makeRoom(): boolean {
    if (this.entries.size < this.maxEntries) return true;
    const now = this.nowMs();
    for (const [key, entry] of this.entries) {
      if (entry.expiresAt <= now) this.entries.delete(key);
    }
    return this.entries.size < this.maxEntries;
  }

  claimWebhookId(id: string, ttlSeconds: number): Promise<boolean | 'unavailable'> {
    const key = `id:${id}`;
    if (this.live(key) !== null) return Promise.resolve(false);
    if (!this.makeRoom()) return Promise.resolve('unavailable');
    this.entries.set(key, { state: 'seen', expiresAt: this.nowMs() + ttlSeconds * 1000 });
    return Promise.resolve(true);
  }

  claimSend(key: string, ttlSeconds: number): Promise<SendClaim> {
    const entryKey = `send:${key}`;
    const entry = this.live(entryKey);
    if (entry !== null) {
      return Promise.resolve(entry.state === 'sent' ? 'already_sent' : 'in_doubt');
    }
    if (!this.makeRoom()) return Promise.resolve('unavailable');
    this.entries.set(entryKey, { state: 'pending', expiresAt: this.nowMs() + ttlSeconds * 1000 });
    return Promise.resolve('claimed');
  }

  finishSend(key: string, state: 'sent' | 'ambiguous', ttlSeconds: number): Promise<void> {
    this.entries.set(`send:${key}`, { state, expiresAt: this.nowMs() + ttlSeconds * 1000 });
    return Promise.resolve();
  }

  releaseSend(key: string): Promise<void> {
    this.entries.delete(`send:${key}`);
    return Promise.resolve();
  }
}

/** HMAC-SHA256 of the send identity, hex. The code never leaves this call. */
export async function sendKey(
  dedupKey: CryptoKey,
  userId: string,
  destination: string,
  otp: string,
): Promise<string> {
  const content = new TextEncoder().encode(`bw-whatsapp-otp-send-v1|${userId}|${destination}|${otp}`);
  const mac = new Uint8Array(await crypto.subtle.sign('HMAC', dedupKey, content));
  return Array.from(mac, (b) => b.toString(16).padStart(2, '0')).join('');
}
