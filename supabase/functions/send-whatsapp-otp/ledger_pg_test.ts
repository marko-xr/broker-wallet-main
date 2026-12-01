// The durable ledger end to end on a real PostgreSQL engine:
//   real handler → PostgrestDeliveryLedger → a PostgREST stand-in → the real
//   migration 20261201120000 running in PGlite (PostgreSQL 17.5, in memory),
//   each RPC in its own transaction as service_role, like PostgREST.
//
// PGlite is not part of this repository. Point BW_PGLITE_MODULE at its ESM
// entry to run these tests; without it they are reported as ignored:
//   BW_PGLITE_MODULE=file:///.../@electric-sql/pglite/dist/index.js \
//     deno test --no-config --allow-env --allow-read supabase/functions/send-whatsapp-otp/ledger_pg_test.ts
//
// What this does not prove: PostgREST itself, Supabase's managed roles, and
// truly parallel database sessions (PGlite runs one session; concurrent
// requests here interleave at the RPC boundary, each RPC atomic). Parallel
// sessions are covered by PostgreSQL's primary-key semantics, which the
// migration relies on (see its header).
import { assert, assertEquals } from 'jsr:@std/assert@1';
import { HookMessage } from './handler.ts';
import { PostgrestDeliveryLedger } from './ledger.ts';
import { BASE_ENV, Harness, hookBody, hookError, LEDGER_URL, NOW, OTP, PHONE, secretBytes, SERVICE_KEY, sign, UID } from './test_support.ts';

const MODULE = Deno.env.get('BW_PGLITE_MODULE');
const ignore = MODULE === undefined;

const MIGRATION = new URL('../../migrations/20261201120000_whatsapp_otp_delivery_ledger.sql', import.meta.url);

// Supabase stand-ins: the API roles and the platform's default privileges, so
// the migration's own revokes are what keep clients out.
const BOOTSTRAP = `
create role anon nologin;
create role authenticated nologin;
create role service_role nologin bypassrls;
alter default privileges in schema public grant all on tables to anon, authenticated, service_role;
alter default privileges in schema public grant all on functions to anon, authenticated, service_role;
grant usage on schema public to anon, authenticated, service_role;
`;

interface Db {
  exec(sql: string): Promise<unknown>;
  query<T>(sql: string, params?: unknown[]): Promise<{ rows: T[] }>;
  transaction<T>(fn: (tx: Db) => Promise<T>): Promise<T>;
  close(): Promise<void>;
}

async function database(): Promise<Db> {
  const { PGlite } = await import(MODULE!);
  const db = new PGlite() as Db;
  await db.exec(BOOTSTRAP);
  await db.exec(await Deno.readTextFile(MIGRATION));
  return db;
}

const RPC = new Set(['claim_whatsapp_otp_send', 'finish_whatsapp_otp_send']);

/** A PostgREST stand-in: service_role key required, one transaction per call. */
function postgrest(db: Db, counter: { calls: number }): typeof fetch {
  return (async (input: string | URL | Request, init?: RequestInit) => {
    const url = String(input);
    const name = url.startsWith(`${LEDGER_URL}/rest/v1/rpc/`) ? url.slice(`${LEDGER_URL}/rest/v1/rpc/`.length) : '';
    const headers = new Headers(init?.headers);
    if (!RPC.has(name) || headers.get('apikey') !== SERVICE_KEY) return new Response('{}', { status: 401 });
    counter.calls++;
    const args = JSON.parse(String(init?.body)) as Record<string, string>;
    const values = name === 'claim_whatsapp_otp_send'
      ? [args['p_webhook_key'], args['p_send_key']]
      : [args['p_send_key'], args['p_outcome']];
    try {
      const value = await db.transaction(async (tx) => {
        await tx.exec('set local role service_role');
        const result = await tx.query<{ v: unknown }>(`select public.${name}($1, $2) as v`, values);
        return result.rows[0].v;
      });
      return new Response(JSON.stringify(value), { status: 200 });
    } catch (error) {
      return new Response(JSON.stringify({ code: 'PG', message: String(error) }), { status: 400 });
    }
  }) as typeof fetch;
}

async function start(db: Db, counter = { calls: 0 }): Promise<Harness> {
  return await Harness.start({
    ledger: () =>
      new PostgrestDeliveryLedger({
        supabaseUrl: LEDGER_URL,
        serviceRoleKey: SERVICE_KEY,
        fetch: postgrest(db, counter),
        claimTimeoutMs: 5000,
        finishTimeoutMs: 5000,
      }),
  });
}

async function rows(db: Db): Promise<{ ledger_key: string; kind: string; state: string }[]> {
  return (await db.query<{ ledger_key: string; kind: string; state: string }>(
    'select ledger_key, kind, state from public.whatsapp_otp_ledger order by kind, state',
  )).rows;
}

Deno.test({
  name: 'G1 twenty concurrent hook calls with one code: one Meta call, one accepted row',
  ignore,
  fn: async () => {
    const db = await database();
    const h = await start(db);
    h.metaDelayMs = 20;
    const body = hookBody();
    const results = await Promise.all(Array.from({ length: 20 }, () => h.send(body)));
    assertEquals(h.calls.length, 1);
    assertEquals(results.filter((r) => hookError(r.json) === null && r.status === 200).length, 1);
    const sends = (await rows(db)).filter((r) => r.kind === 'send');
    assertEquals(sends.map((r) => r.state), ['accepted']);
    assertEquals((await rows(db)).filter((r) => r.kind === 'webhook').length, 20);
    await db.close();
  },
});

Deno.test({
  name: 'G2 a restarted function on the same database refuses the replay and does not resend',
  ignore,
  fn: async () => {
    const db = await database();
    const first = await start(db);
    const body = hookBody();
    const id = 'msg_pg_restart';
    const ts = Math.floor(NOW / 1000);
    const signature = await sign(secretBytes, id, ts, new TextEncoder().encode(body));
    assertEquals((await first.send(body, { id, ts, signature })).json, {});
    const second = await start(db);
    assertEquals((await second.send(body, { id, ts, signature })).status, 409);
    assertEquals((await second.send(body)).json, {}, 'a retry of an accepted code succeeds without sending');
    assertEquals(second.calls.length, 0);
    await db.close();
  },
});

Deno.test({
  name: 'G3 a Meta timeout is recorded as unknown and that code is never sent again',
  ignore,
  fn: async () => {
    const db = await database();
    const h = await Harness.start({
      env: { ...BASE_ENV, WHATSAPP_OTP_META_TIMEOUT_MS: '1000' },
      ledger: () =>
        new PostgrestDeliveryLedger({
          supabaseUrl: LEDGER_URL,
          serviceRoleKey: SERVICE_KEY,
          fetch: postgrest(db, { calls: 0 }),
          claimTimeoutMs: 5000,
          finishTimeoutMs: 5000,
        }),
    });
    h.reply = 'timeout';
    const body = hookBody();
    assertEquals(hookError((await h.send(body)).json)?.message, HookMessage.unavailable);
    assertEquals((await rows(db)).find((r) => r.kind === 'send')?.state, 'unknown');
    h.reply = { status: 200, body: { messages: [{ id: 'wamid.ok' }] } };
    assertEquals(hookError((await h.send(body)).json)?.message, HookMessage.unavailable);
    assertEquals(h.calls.length, 1);
    await db.close();
  },
});

Deno.test({
  name: 'G4 a Meta refusal is recorded as rejected and a retry may send',
  ignore,
  fn: async () => {
    const db = await database();
    const h = await start(db);
    h.reply = { status: 400, body: { error: { code: 131042 } } };
    const body = hookBody();
    await h.send(body);
    assertEquals((await rows(db)).find((r) => r.kind === 'send')?.state, 'rejected');
    h.reply = { status: 200, body: { messages: [{ id: 'wamid.ok' }] } };
    assertEquals((await h.send(body)).json, {});
    assertEquals((await rows(db)).find((r) => r.kind === 'send')?.state, 'accepted');
    assertEquals(h.calls.length, 2);
    await db.close();
  },
});

Deno.test({
  name: 'G5 an expired claim frees the code; expired rows are cleaned up',
  ignore,
  fn: async () => {
    const db = await database();
    const h = await start(db);
    h.reply = 'network';
    const body = hookBody();
    await h.send(body);
    await db.exec(`update public.whatsapp_otp_ledger
                      set created_at = now() - interval '20 minutes', expires_at = now() - interval '1 minute'`);
    h.reply = { status: 200, body: { messages: [{ id: 'wamid.ok' }] } };
    assertEquals((await h.send(body)).json, {});
    const all = await rows(db);
    assertEquals(all.filter((r) => r.kind === 'send').map((r) => r.state), ['accepted']);
    assertEquals(all.filter((r) => r.kind === 'webhook').length, 1, 'the expired webhook row was removed');
    await db.close();
  },
});

Deno.test({
  name: 'G6 a database error means no message',
  ignore,
  fn: async () => {
    const db = await database();
    const h = await start(db);
    await db.exec('drop function public.claim_whatsapp_otp_send(text, text)');
    const r = await h.send(hookBody());
    assertEquals(hookError(r.json), { http_code: 422, message: HookMessage.unavailable });
    assertEquals(h.calls.length, 0);
    assertEquals(h.lastLog()['reason'], 'ledger_unavailable');
    await db.close();
  },
});

Deno.test({
  name: 'G7 the database holds no code, number, account id or token, and clients cannot reach it',
  ignore,
  fn: async () => {
    const db = await database();
    const h = await start(db);
    await h.send(hookBody());
    await h.send(hookBody({ otp: '135790' }));
    const dump = JSON.stringify((await db.query('select * from public.whatsapp_otp_ledger')).rows);
    for (const value of [OTP, '135790', PHONE, '501234567', UID, UID.replace(/-/g, ''), SERVICE_KEY]) {
      assert(!dump.includes(value), `stored: ${value}`);
    }
    for (const role of ['anon', 'authenticated']) {
      let refused = false;
      try {
        await db.transaction(async (tx) => {
          await tx.exec(`set local role ${role}`);
          await tx.query(`select public.claim_whatsapp_otp_send($1, $2)`, ['1'.repeat(64), '2'.repeat(64)]);
        });
      } catch {
        refused = true;
      }
      assert(refused, `${role} could claim`);
    }
    await db.close();
  },
});
