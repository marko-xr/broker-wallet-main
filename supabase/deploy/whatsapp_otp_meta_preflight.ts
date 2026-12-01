// Read-only Meta preflight for the send-whatsapp-otp hook (task 02C).
//
// The owner runs it on their own machine with the values in environment
// variables; nothing is sent to WhatsApp and the token is never printed:
//
//   deno run --no-config --allow-net=graph.facebook.com \
//     --allow-env=WHATSAPP_ACCESS_TOKEN,WHATSAPP_PHONE_NUMBER_ID,WHATSAPP_WABA_ID,WHATSAPP_GRAPH_API_VERSION,WHATSAPP_OTP_TEMPLATE_NAME,WHATSAPP_OTP_TEMPLATE_LANGUAGES \
//     supabase/deploy/whatsapp_otp_meta_preflight.ts
//
// It reads (GET only): the token's own debug information (type, expiry,
// permissions), the sending number's status, that the number belongs to the
// WhatsApp Business Account, and the authentication template in every
// required language. Billing and the payment method are not readable here and
// stay a manual check in WhatsApp Manager.

type Env = (name: string) => string | undefined;

export interface PreflightReport {
  ok: boolean;
  lines: string[];
}

const REQUIRED_SCOPES = ['whatsapp_business_messaging', 'whatsapp_business_management'];

function graphErrorCode(body: unknown): string {
  const error = (body as { error?: { code?: unknown } } | null)?.error;
  return typeof error?.code === 'number' ? String(error.code) : 'unknown';
}

export async function preflight(env: Env, fetchImpl: typeof fetch): Promise<PreflightReport> {
  const lines: string[] = [];
  let ok = true;
  const pass = (text: string) => lines.push(`PASS   ${text}`);
  const fail = (text: string) => {
    ok = false;
    lines.push(`FAIL   ${text}`);
  };
  const info = (text: string) => lines.push(`INFO   ${text}`);

  const token = (env('WHATSAPP_ACCESS_TOKEN') ?? '').trim();
  const phoneNumberId = (env('WHATSAPP_PHONE_NUMBER_ID') ?? '').trim();
  const wabaId = (env('WHATSAPP_WABA_ID') ?? '').trim();
  const version = (env('WHATSAPP_GRAPH_API_VERSION') ?? 'v27.0').trim();
  const template = (env('WHATSAPP_OTP_TEMPLATE_NAME') ?? '').trim();
  const languages = (env('WHATSAPP_OTP_TEMPLATE_LANGUAGES') ?? '').split(',').map((l) => l.trim()).filter(Boolean);

  if (token.length < 20) fail('WHATSAPP_ACCESS_TOKEN is missing');
  if (!/^[0-9]{5,30}$/.test(phoneNumberId)) fail('WHATSAPP_PHONE_NUMBER_ID is missing or not numeric');
  if (!/^[0-9]{5,30}$/.test(wabaId)) fail('WHATSAPP_WABA_ID is missing or not numeric');
  if (!/^v[0-9]{1,3}\.[0-9]{1,2}$/.test(version)) fail('WHATSAPP_GRAPH_API_VERSION is not like v27.0');
  if (!/^[a-z0-9_]{1,512}$/.test(template)) fail('WHATSAPP_OTP_TEMPLATE_NAME is missing or not a template name');
  if (languages.length === 0) fail('WHATSAPP_OTP_TEMPLATE_LANGUAGES is empty (for example "ar,en")');
  if (!ok) return { ok, lines };

  const get = async (path: string): Promise<{ status: number; body: unknown }> => {
    try {
      const response = await fetchImpl(`https://graph.facebook.com/${version}/${path}`, {
        headers: { Authorization: `Bearer ${token}` },
        signal: AbortSignal.timeout(10_000),
        redirect: 'error',
      });
      let body: unknown = null;
      try {
        body = await response.json();
      } catch {
        body = null;
      }
      return { status: response.status, body };
    } catch {
      return { status: 0, body: null };
    }
  };

  // 1. The token itself.
  const debug = await get(`debug_token?input_token=${encodeURIComponent(token)}`);
  const data = (debug.body as { data?: Record<string, unknown> } | null)?.data;
  if (debug.status !== 200 || data === undefined) {
    fail(`token debug information not readable (HTTP ${debug.status}, Graph code ${graphErrorCode(debug.body)})`);
  } else {
    if (data['is_valid'] === true) pass('token is valid');
    else fail('token is not valid');
    const type = typeof data['type'] === 'string' ? data['type'] : 'unknown';
    if (type === 'SYSTEM_USER') pass('token type SYSTEM_USER');
    else fail(`token type ${type}: use a System User token for production`);
    const expires = data['expires_at'];
    if (expires === 0) pass('token does not expire');
    else info(`token expires at ${typeof expires === 'number' ? new Date(expires * 1000).toISOString() : 'unknown'}: plan its rotation`);
    const scopes = Array.isArray(data['scopes']) ? data['scopes'] as unknown[] : [];
    for (const scope of REQUIRED_SCOPES) {
      if (scopes.includes(scope)) pass(`permission ${scope}`);
      else fail(`permission ${scope} missing`);
    }
    const granular = Array.isArray(data['granular_scopes']) ? data['granular_scopes'] as Record<string, unknown>[] : [];
    const messaging = granular.find((g) => g['scope'] === 'whatsapp_business_messaging');
    const targets = Array.isArray(messaging?.['target_ids']) ? messaging!['target_ids'] as unknown[] : null;
    if (targets === null) info('messaging permission has no target list (applies to all assets the token can reach)');
    else if (targets.includes(wabaId)) pass('messaging permission covers the WhatsApp Business Account');
    else fail('messaging permission does not cover this WhatsApp Business Account');
  }

  // 2. The sending number.
  const number = await get(
    `${phoneNumberId}?fields=display_phone_number,verified_name,code_verification_status,name_status,quality_rating,platform_type,status,throughput`,
  );
  const n = number.body as Record<string, unknown> | null;
  if (number.status !== 200 || n === null || n['id'] === undefined && n['display_phone_number'] === undefined) {
    fail(`sending number not readable (HTTP ${number.status}, Graph code ${graphErrorCode(number.body)})`);
  } else {
    const display = typeof n['display_phone_number'] === 'string' ? n['display_phone_number'] : '';
    info(`sending number ends in ${display.replace(/\D/g, '').slice(-3) || '???'}`);
    const field = (name: string) => (typeof n[name] === 'string' ? n[name] as string : 'unknown');
    if (field('platform_type') === 'CLOUD_API') pass('number is on the Cloud API');
    else fail(`number platform ${field('platform_type')}`);
    if (field('status') === 'CONNECTED') pass('number status CONNECTED');
    else fail(`number status ${field('status')}`);
    if (field('name_status') === 'APPROVED') pass('display name APPROVED');
    else fail(`display name status ${field('name_status')}`);
    info(`quality rating ${field('quality_rating')}; code verification ${field('code_verification_status')}`);
    const throughput = n['throughput'] as { level?: unknown } | undefined;
    info(`throughput ${typeof throughput?.level === 'string' ? throughput.level : 'unknown'}`);
  }

  // 3. The number belongs to the account.
  const owned = await get(`${wabaId}/phone_numbers?fields=id&limit=100`);
  const ids = ((owned.body as { data?: { id?: unknown }[] } | null)?.data ?? []).map((d) => d.id);
  if (owned.status !== 200) fail(`account numbers not readable (HTTP ${owned.status}, Graph code ${graphErrorCode(owned.body)})`);
  else if (ids.includes(phoneNumberId)) pass('number belongs to the WhatsApp Business Account');
  else fail('number is not listed under this WhatsApp Business Account');

  // 4. The template in every required language.
  const templates = await get(
    `${wabaId}/message_templates?name=${encodeURIComponent(template)}&fields=name,status,category,language,components&limit=100`,
  );
  const list = ((templates.body as { data?: Record<string, unknown>[] } | null)?.data ?? [])
    .filter((t) => t['name'] === template);
  if (templates.status !== 200) {
    fail(`templates not readable (HTTP ${templates.status}, Graph code ${graphErrorCode(templates.body)})`);
  } else {
    for (const language of languages) {
      const t = list.find((entry) => entry['language'] === language);
      if (t === undefined) {
        fail(`template ${template} has no ${language} version`);
        continue;
      }
      const label = `template ${template} [${language}]`;
      if (t['status'] === 'APPROVED') pass(`${label} APPROVED`);
      else fail(`${label} status ${String(t['status'])}`);
      if (t['category'] === 'AUTHENTICATION') pass(`${label} category AUTHENTICATION`);
      else fail(`${label} category ${String(t['category'])}`);
      const components = Array.isArray(t['components']) ? t['components'] as Record<string, unknown>[] : [];
      const buttons = components.filter((c) => c['type'] === 'BUTTONS')
        .flatMap((c) => (Array.isArray(c['buttons']) ? c['buttons'] as Record<string, unknown>[] : []));
      const copyCode = buttons.some((b) =>
        b['otp_type'] === 'COPY_CODE' ||
        (b['type'] === 'URL' && typeof b['url'] === 'string' && (b['url'] as string).includes('otp_type=COPY_CODE'))
      );
      if (buttons.length === 1 && copyCode) pass(`${label} has one Copy Code button`);
      else fail(`${label} needs exactly one Copy Code button (found ${buttons.length})`);
      const footer = components.find((c) => c['type'] === 'FOOTER');
      info(`${label} code expiry ${typeof footer?.['code_expiration_minutes'] === 'number' ? `${footer['code_expiration_minutes']} min` : 'not set'}`);
    }
  }

  info('billing / payment method: check manually in WhatsApp Manager (not readable here)');
  return { ok, lines };
}

if (import.meta.main) {
  const report = await preflight((name) => Deno.env.get(name), fetch);
  for (const line of report.lines) console.log(line);
  console.log(report.ok ? 'RESULT PASS' : 'RESULT FAIL');
  Deno.exit(report.ok ? 0 : 1);
}
