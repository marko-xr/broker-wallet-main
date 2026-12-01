// deno test --no-config supabase/deploy/whatsapp_otp_meta_preflight_test.ts
// Fake Graph API only; no network, no real token.
import { assert, assertEquals, assertFalse } from 'jsr:@std/assert@1';
import { preflight } from './whatsapp_otp_meta_preflight.ts';

const TOKEN = 'EAAG-preflight-test-token-0123456789';
const ENV: Record<string, string> = {
  WHATSAPP_ACCESS_TOKEN: TOKEN,
  WHATSAPP_PHONE_NUMBER_ID: '123456789012345',
  WHATSAPP_WABA_ID: '987654321098765',
  WHATSAPP_OTP_TEMPLATE_NAME: 'broker_wallet_login_code',
  WHATSAPP_OTP_TEMPLATE_LANGUAGES: 'ar,en',
};

function template(language: string, status = 'APPROVED') {
  return {
    name: 'broker_wallet_login_code',
    status,
    category: 'AUTHENTICATION',
    language,
    components: [
      { type: 'BODY', add_security_recommendation: true },
      { type: 'FOOTER', code_expiration_minutes: 10 },
      { type: 'BUTTONS', buttons: [{ type: 'URL', text: 'Copy code', url: 'https://www.whatsapp.com/otp/code/?otp_type=COPY_CODE&code=otp{{1}}' }] },
    ],
  };
}

function graph(overrides: Record<string, unknown> = {}) {
  const urls: string[] = [];
  const answers: Record<string, unknown> = {
    debug_token: { data: { is_valid: true, type: 'SYSTEM_USER', expires_at: 0, scopes: ['whatsapp_business_messaging', 'whatsapp_business_management'], granular_scopes: [{ scope: 'whatsapp_business_messaging', target_ids: ['987654321098765'] }] } },
    number: { id: '123456789012345', display_phone_number: '+971 4 123 4567', verified_name: 'Broker Wallet', name_status: 'APPROVED', platform_type: 'CLOUD_API', status: 'CONNECTED', quality_rating: 'GREEN', code_verification_status: 'VERIFIED', throughput: { level: 'STANDARD' } },
    phone_numbers: { data: [{ id: '123456789012345' }] },
    message_templates: { data: [template('ar'), template('en')] },
    ...overrides,
  };
  const fetchImpl = (async (input: string | URL | Request, init?: RequestInit) => {
    const url = String(input);
    urls.push(url);
    assertEquals(new Headers(init?.headers).get('authorization'), `Bearer ${TOKEN}`);
    assertEquals(init?.method ?? 'GET', 'GET');
    const key = url.includes('debug_token') ? 'debug_token'
      : url.includes('/phone_numbers') ? 'phone_numbers'
      : url.includes('/message_templates') ? 'message_templates'
      : 'number';
    return new Response(JSON.stringify(answers[key]), { status: 200 });
  }) as typeof fetch;
  return { fetchImpl, urls };
}

Deno.test('F1 a ready account passes, reads only, and never prints the token', async () => {
  const { fetchImpl, urls } = graph();
  const report = await preflight((n) => ENV[n], fetchImpl);
  assert(report.ok, report.lines.join('\n'));
  assertEquals(urls.length, 4);
  assert(urls.every((u) => u.startsWith('https://graph.facebook.com/v27.0/')));
  for (const line of report.lines) {
    assertFalse(line.includes(TOKEN));
    assertFalse(line.includes('1234567'), 'the sending number is masked');
  }
});

Deno.test('F2 a missing permission, a user token, a pending language and a bad number status fail', async () => {
  const { fetchImpl } = graph({
    debug_token: { data: { is_valid: true, type: 'USER', expires_at: 1767225600, scopes: ['whatsapp_business_management'] } },
    message_templates: { data: [template('ar'), template('en', 'PENDING')] },
    number: { id: '123456789012345', display_phone_number: '+971 4 123 4567', name_status: 'PENDING_REVIEW', platform_type: 'CLOUD_API', status: 'FLAGGED' },
  });
  const report = await preflight((n) => ENV[n], fetchImpl);
  assertFalse(report.ok);
  const failures = report.lines.filter((l) => l.startsWith('FAIL'));
  assertEquals(failures, [
    'FAIL   token type USER: use a System User token for production',
    'FAIL   permission whatsapp_business_messaging missing',
    'FAIL   number status FLAGGED',
    'FAIL   display name status PENDING_REVIEW',
    'FAIL   template broker_wallet_login_code [en] status PENDING',
  ]);
});

Deno.test('F3 missing settings stop before any request', async () => {
  const { fetchImpl, urls } = graph();
  const report = await preflight((n) => (n === 'WHATSAPP_WABA_ID' ? undefined : ENV[n]), fetchImpl);
  assertFalse(report.ok);
  assertEquals(urls.length, 0);
});
