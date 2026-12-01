# Phone authentication codes through Meta WhatsApp (task 02C)

Branch `feature/auth-phone-otp`, cut from the development baseline `c8573cd` (2026-12-01).
Status: **CODE + LOCAL_TESTED**. Nothing hosted changed, nothing deployed, no message sent, no account created.
Phone sign-in stays off (`PHONE_AUTH_ENABLED` unset, Phone provider off, no Send SMS hook).

## 1. Owner decisions this task implements (2026-12-01)

- Phone codes are delivered through the **Meta WhatsApp Cloud API directly**. No Twilio, Firebase Authentication,
  MessageBird or other intermediary. **No SMS fallback** unless separately approved.
- **Supabase Auth is the only authority** for code generation, verification, identity, JWTs and sessions. The new
  Edge Function only delivers the code Supabase Auth generated.
- The owner already holds the Meta access token, WABA ID and phone number ID. They live only in Supabase Edge
  Function secrets and the owner's environment, never in Git, Flutter, documents or logs.
- Staging and production are one Supabase project: every hosted step below is a production step and needs the owner's
  approval of that exact step.

## 2. Architecture and why

```
Flutter  signInWithOtp(phone, shouldCreateUser, channel: sms)
  → Supabase Auth  generates the code, rate-limits, stores only its hash after the hook succeeds
  → Send SMS hook (HTTPS, Standard Webhooks signature)
  → Edge Function send-whatsapp-otp  verifies, applies policy, forwards
  → Meta Graph API  POST /<version>/<phone-number-id>/messages (authentication template, Copy Code button)
Flutter  verifyOTP(phone, token, type: sms) → the existing Single Active Device claim → Home
```

Facts from the Supabase Auth source (GoTrue v2.198.0 and master, read 2026-12-01; v2.199.0 is the newest release):

| # | Fact | Consequence |
|---|---|---|
| G1 | The hook input is `{ metadata, user, sms: { otp, phone } }`. `sms.phone` is the destination: the account's number for sign-in, sign-up and reauthentication, the **new** number for a phone change. `sms_type` exists in the struct but is never set; the **channel is not sent**. | The function routes by `sms.phone` and cross-checks it against `user.phone` / `user.new_phone`. It cannot tell sign-in from reauthentication, and does not need to. |
| G2 | With the Send SMS hook enabled, `IsValidMessageChannel` accepts any channel. The native `whatsapp` channel without a hook is Twilio-only (Supabase docs). | The app keeps `channel: OtpChannel.sms` (explicit since this task). Asking for `whatsapp` would change nothing (the channel never reaches the hook) and would break if the hook were ever disabled. The user is told the code comes through WhatsApp. |
| G3 | `sendPhoneConfirmation`: per-user resend interval, then the project SMS rate limiter (a slot is used even if the hook fails), then the code, then the hook; **only after the hook succeeds** are the code's hash and sent time written. | A hook refusal leaves no usable code. A Meta message that arrives late after a refused or timed-out call carries a code that never works. |
| G4 | Phone sign-up creates the user and calls the hook inside one transaction (`signup.go`). | A refusal (for example a number outside the allowlist) creates **no account**. |
| G5 | The HTTP hook has a 5 s timeout per attempt and up to 3 attempts. A new `webhook-id` is generated for every attempt. Retries happen on transport errors and on 429/503 with a `retry-after` header. 2xx needs `Content-Type: application/json`; 400/401/other become a 500 for the app. A body `{"error":{"http_code":N,"message":M}}` on 200 becomes HTTP N with message M for the app. | Replay protection by `webhook-id` alone cannot stop a retry from sending twice; the function also keys each send by (account, number, code). The function never returns `retry-after`. Refusals use the hook error body so the app gets a fixed, mappable message. |
| G6 | The user JSON names the pending phone change `new_phone` (`models/user.go`). | Parsed as such. |

Meta facts (developers.facebook.com, read 2026-12-01): newest Graph API version **v27.0** (2026-11-04); an
authentication template's text is fixed by Meta ("`<code>` is your verification code.", optional security line,
optional expiry footer 1–90 min); the code goes twice in the send call (body parameter and the button parameter,
`sub_type: "url"`, `index: "0"`), at most 15 characters; `messages[].message_status` may be `accepted`,
`held_for_quality_assessment` or `paused`; delivery is reported later only through Meta webhooks; error 131026 means
the recipient cannot receive (no WhatsApp, old client, terms not accepted) and may arrive synchronously or only by
webhook. Language codes: `ar` (also `ar_AE`), `en` (also `en_US`, `en_GB`, `en_AE`). Authentication messages go only
to the user's primary device.

## 3. The Edge Function `supabase/functions/send-whatsapp-otp/`

| File | Role |
|---|---|
| `index.ts` | Wiring only (`Deno.serve`). `verify_jwt = false` in `supabase/config.toml`: Supabase Auth calls hooks before any JWT exists |
| `handler.ts` | The request pipeline below |
| `webhook.ts` | Standard Webhooks verification over the raw bytes, constant-time compare, both separators (`" "` and Supabase's `", "`), secret rotation (`a|b`) |
| `payload.ts` | Schema validation and destination resolution (G1, G6) |
| `phone.ts` | Canonical E.164 and the destination policy |
| `meta.ts` | Template message, the Graph call with a timeout and no redirects, outcome classification |
| `ledger.ts` | Replay / duplicate ledger (in-memory; see 3.3) |
| `config.ts` | Secrets and settings, validated at boot |
| `log.ts` | One JSON line per request; fixed field names; text fields cannot contain digits |
| `handler_test.ts` | 23 tests (section 6) |

### 3.1 Pipeline (fails closed at every step)

1. `POST` only; body at most 32 KB (Supabase documents a 20 KB hook payload limit).
2. `webhook-id` / `webhook-timestamp` / `webhook-signature`; timestamp within ±300 s; HMAC-SHA256 with the hook
   secret. Failure → 401, nothing else runs.
3. The `webhook-id` is processed once (replay → 409).
4. Configuration complete **and** `WHATSAPP_OTP_ENABLED=true`, else a hook error `whatsapp_delivery_unavailable`.
5. Payload schema: user id (UUID), code `^[0-9]{6,10}$`, destination = `sms.phone`, which must equal the account's
   number or its pending new number. Without `sms.phone` and with a pending change the destination is ambiguous and
   refused. Failure → 400.
6. Policy: allowed prefixes (default `+9715`, and any `+971` number must be a UAE mobile `+9715XXXXXXXX`); optional
   allowlist; a phone change is refused unless `WHATSAPP_OTP_PHONE_CHANGE=deliver`.
7. Send ledger: one send per HMAC(account, number, code). Already accepted → 200 without a second message. In doubt →
   refused.
8. Meta: accepted (`accepted`, `held_for_quality_assessment`, or no status) → `200 {}`. A definite refusal frees the
   ledger entry. Timeout, network error, 5xx, an unreadable 2xx or `paused` are **ambiguous**: refused, and that code
   is never sent again.

Hook errors the app can receive (all with HTTP 200 to Supabase Auth, which passes code and message on):

| Message | Code | When | App outcome |
|---|---|---|---|
| `whatsapp_delivery_unavailable` | 422 | Off, misconfigured, Meta configuration/temporary/unknown refusal, ambiguous outcome | `smsUnavailable` → "couldn't send your code via WhatsApp" |
| `whatsapp_recipient_unavailable` | 422 | Meta 131021/131026 | same as above (the text asks the user to check WhatsApp) |
| `whatsapp_rate_limited` | 429 | Meta 4, 17, 32, 613, 80007, 130429, 131056 | `tooManyRequests` |
| `whatsapp_destination_not_allowed` | 403 | Outside the prefixes or the allowlist | `phoneAuthNotAllowed` → "phone sign-in isn't available" |
| `whatsapp_phone_change_not_allowed` | 403 | A Supabase phone change while the policy is `refuse` | (the app never uses Supabase phone change) |

### 3.2 Secrets and settings (Edge Function secrets only)

| Name | Required | Meaning |
|---|---|---|
| `SEND_SMS_HOOK_SECRETS` | yes | The hook secret `v1,whsec_<base64>` that Supabase generates for the Send SMS hook |
| `WHATSAPP_ACCESS_TOKEN` | yes | Meta System User token (`whatsapp_business_messaging`) |
| `WHATSAPP_PHONE_NUMBER_ID` | yes | The sending number's id |
| `WHATSAPP_OTP_TEMPLATE_NAME` | yes | The approved authentication template (one name, one translation per language) |
| `WHATSAPP_OTP_TEMPLATE_LANGUAGES` | yes | Approved languages, e.g. `ar,en` |
| `WHATSAPP_OTP_DEFAULT_LANGUAGE` | yes | One of them. An account's `user_metadata.preferred_language`, when it names an approved language, wins; the app sets none today, so the default applies |
| `WHATSAPP_OTP_ENABLED` | yes | `true` to send; anything else refuses every message (the kill switch) |
| `WHATSAPP_OTP_REPLAY_STORE` | yes | `memory-acknowledged` (3.3). Missing → nothing is sent |
| `WHATSAPP_GRAPH_API_VERSION` | no | Default `v27.0` |
| `WHATSAPP_OTP_ALLOWED_PREFIXES` | no | Default `+9715` |
| `WHATSAPP_OTP_DESTINATION_ALLOWLIST` | no | Comma-separated E.164 numbers; when set only they receive. Use it for the owner acceptance |
| `WHATSAPP_OTP_PHONE_CHANGE` | no | `refuse` (default) or `deliver` |
| `WHATSAPP_OTP_META_TIMEOUT_MS` | no | Default 3500, 1000–4000 (inside Supabase Auth's 5 s) |

The WABA ID is not needed to send; the preflight (section 5, step M3) uses it.

### 3.3 Durable replay ledger (open: needs a migration, an owner decision)

The ledger is in memory, per Edge Function isolate. It stops Supabase Auth retries and replays that reach the same
isolate, which covers the normal retry case (seconds apart). It does **not** stop a replay that lands on another
isolate within the 5-minute window. The blast radius of such a replay is bounded: the signature covers the payload,
so a replay can only resend the **same** code to the **same** number (cost and nuisance, no takeover), and only
someone who captured a signed request between Supabase Auth and the function could do it.

Because memory-only is not a complete production control, the function refuses to send until the operator sets
`WHATSAPP_OTP_REPLAY_STORE=memory-acknowledged`. The durable alternative, **not created** (it is a migration):

```sql
-- proposal only: private schema, service-role-only function, no client access
create table private.whatsapp_otp_ledger (
  key        text primary key,            -- 'id:<webhook-id>' or 'send:<hmac hex>'
  state      text not null check (state in ('seen', 'pending', 'sent', 'ambiguous')),
  expires_at timestamptz not null
);
-- claim(key, ttl): insert … on conflict do update only when expired, returning the previous live state;
-- finish(key, state, ttl) and release(key); a pg_cron job deletes expired rows.
```

The adapter would implement `DeliveryLedger` (`ledger.ts`) with one PostgREST RPC call per step and must fail closed
when the database is unreachable (Supabase Auth's 5 s budget covers one round trip).

## 4. Flutter

Existing work reused (C1, 2026-11-22): `PhoneSignInCapability`, `requestPhoneSignInCode` (`signInWithOtp`),
`verifyPhoneSignInCode` (`verifyOTP` type `sms` → `_authorizeAndPublish(claim: true)`), `PhoneOtpViewModel`
(countdown, single flight, success only once `AuthViewModel` is authenticated for the same uid), name saved only into
an empty profile, the GoRouter `/phone-otp` route and the build switch.

Changed in this task:

| Area | Change |
|---|---|
| Repository | `channel: OtpChannel.sms` explicit, with the reason (G2) |
| `AuthFailure.fromSupabasePhoneSignIn` | Maps the hook messages of 3.1 |
| `PhoneOtpViewModel.errorKeyFor` | `smsUnavailable` → `phoneWhatsAppUnavailable` (sign-in flow only; Add Phone and Change Phone keep their own keys) |
| Code screen | "We sent a 6-digit code to WhatsApp on {phone}", the number in a left-to-right isolate (U+2066…U+2069) so `+971 50 123 4567` reads correctly in Arabic, a WhatsApp icon instead of the SMS icon, no Android SMS listener (the one-time-code keyboard hint stays) |
| Sign-in and Sign-up phone tabs | Button "Send code via WhatsApp"; one hint line under the number: the code arrives in WhatsApp, not by SMS |
| ARB (en, ar) | `sendCodeViaWhatsApp`, `whatsAppCodeHint`, `otpSentToWhatsApp`, `phoneWhatsAppUnavailable` |

Semantics (unchanged, reviewed):
- **Login** sends `create_user: false`. An unknown number gets 422 `otp_disabled` → "No account found… sign up first".
  This tells anyone whether a number has an account (**FU-02C-LOGIN-ENUMERATION**, owner decision; mitigations are the
  per-IP `/otp` limit and, later, CAPTCHA).
- **Sign-up** sends `create_user: true`. For a number that already has an account Supabase Auth sends a sign-in code to
  that account; after verification the user is signed in to the **existing** account, its name is kept, and the app
  says so (`phoneAccountExistsSignedIn`). Nothing is revealed before the code is entered.
- **No silent merge:** under Model X an email, Google or Apple account never holds `auth.users.phone`, so a phone
  sign-up can never land in one. The function's phone-change refusal also keeps codes from confirming a number onto
  such an account through Supabase's own phone change.
- **Add Phone and Change Phone** keep the Model X design (`docs/PHONE_ACCOUNT_SECURITY_DESIGN.md`): Worker routes bound
  to the current app session, never `updateUser(phone)` / `OtpType.phoneChange`, which issue a session to whoever holds
  the code (F-AP-1). So `OtpType.phoneChange` is deliberately **not** used. The current-number proof (a Supabase
  sign-in code, `create_user: false`) will reach WhatsApp through this hook. The new-number proof and the email
  account's contact number still need a verification method (the Worker answers 503 today): Meta has no verification
  API, and a Worker-generated code would break "Supabase is the only OTP authority". **FU-02C-NEW-NUMBER-PROOF**, owner
  decision before Change Phone can work.
- Single Active Device, session restore, logout, account caches and R2 access are unchanged: the phone session goes
  through the same claim as email, Google and Apple.

## 5. Hosted activation (owner-approved steps, in this order; none done)

Each step is reversible as noted. Steps S1–S6 change the shared production project.

| # | Where | Step | Risk to production | Undo |
|---|---|---|---|---|
| M1 | WhatsApp Manager | Create one AUTHENTICATION template (Copy Code button, security recommendation on, expiry footer equal to the Supabase OTP expiry) in `ar` and `en`; wait for APPROVED | None for Supabase | Delete the template |
| M2 | Business settings | System User token with `whatsapp_business_messaging` (+ `whatsapp_business_management` for the preflight), assigned to the WABA; payment method on the WABA; display name approved; number CONNECTED | None for Supabase. A token that can send is a cost risk if leaked | Revoke the token |
| M3 | Owner's machine | Run `supabase/deploy/whatsapp_otp_meta_preflight.ts` (read-only GETs; prints PASS/FAIL, never the token) | None | – |
| S1 | Database | Back up, then rollback-only validation, then apply `20261122120000` (UAE-only Before User Created policy, mode `closed`/`allowlist`), `20261122130000` (Model X) and `20261122140000`, and enable the Before User Created hook. Recommended **before the first phone account**, because Model X records an account's sign-in method when it is created | A migration on production; the Before User Created hook runs on **every** sign-up (email, Google, Apple), so a fault there blocks all sign-ups | The rollback scripts in `supabase/rollback/`; disable the hook |
| S2 | Edge Functions | Deploy `send-whatsapp-otp` (`verify_jwt = false`) with **`WHATSAPP_OTP_ENABLED` unset** | A public URL that answers 401 to anything unsigned and sends nothing | Delete the function |
| S3 | Auth Hooks | Create the Send SMS hook (HTTPS, the function URL); Supabase generates the secret | While enabled, every Supabase phone message goes to the function. Today the Phone provider is off, so only `updateUser(phone)` (which ignores that switch) can reach it, and the function refuses phone changes | Disable the hook |
| S4 | Secrets | Set the secrets of 3.2: the hook secret from S3, the Meta values, the template settings, `WHATSAPP_OTP_DESTINATION_ALLOWLIST` = the owner's test numbers, and `WHATSAPP_OTP_REPLAY_STORE` (owner decision 3.3) | A wrong value only makes the function refuse | Change or unset the secret |
| S5 | Auth settings | Phone provider on with sign-up allowed; SMS OTP length 6; OTP expiry 300–600 s (equal to the template footer); "SMS sent" project rate limit low for the acceptance (for example 10/h); keep per-IP `/otp` and `/verify` limits; `phone_autoconfirm` stays off; no CAPTCHA yet | Anyone can now request a code for any number; the allowlist, the UAE-only prefix, the B1 policy and the rate limits bound who receives one and the cost | Phone provider off |
| S6 | Secrets | `WHATSAPP_OTP_ENABLED=true`, then the owner's acceptance on a build with `PHONE_AUTH_ENABLED=true` | Real WhatsApp messages to the allowlisted numbers only; each creates or signs in a production phone account | `WHATSAPP_OTP_ENABLED` unset (instant), then S5/S3 undo |

Acceptance cases for S6 (owner's numbers only): sign-up of a new number (creates a production account: approve it
first), returning login, unknown-number login, wrong code, expired code, reused code, resend after 60 s, a number
without WhatsApp, Arabic/English, RTL number display, dark mode, logout and restart, Single Active Device against an
email/Google/Apple session, and the email/Google/Apple regression. Phone-only test accounts cannot delete themselves
until task 02D; the owner removes them in the Dashboard afterwards.

Before any public release: remove the allowlist only with B1 in `allowlist`/`open` mode as decided; decide CAPTCHA;
Meta delivery webhooks for monitoring (not built); a durable ledger or an explicit acceptance of 3.3; task 02D
(phone-only Delete Account, reauthentication).

## 6. Verification (2026-12-01, Windows, agent-run)

| Check | Result |
|---|---|
| `deno check` of the function and tests | PASS |
| `deno test --no-config supabase/functions/send-whatsapp-otp/` | **23/23 PASS** (delivery, template and languages, phone change refused/allowed, stale pending change, ambiguous destination, UAE-only and allowlist, signature/timestamp/rotation/replay/retry, malformed payloads, every configuration problem, Meta refusals, timeout/network/5xx/paused, log privacy) |
| Mutation check of those tests (scratchpad script, 21 mutations of signature, timestamp, destination, policy, ledger, Meta classification and configuration) | **21/21 caught** |
| `deno test --no-config supabase/deploy/whatsapp_otp_meta_preflight_test.ts` | **3/3 PASS** |
| `flutter analyze` on the 8 changed Dart files | No issues |
| `flutter test test/auth test/responsive/r4_auth_responsive_test.dart` (one run) | 865 passed, 3 failed: the two W1 cases of the new `phone_whatsapp_copy_test.dart` (the test's expected text lacked the formatter's existing left-to-right mark, then compared the wrong icon property; both test defects, fixed) and `logout_contract_test.dart` "successful logout sets AuthViewModel to unauthenticated" (a `path_provider` call from `OfferMediaUploadQueue` after the test had completed; no file of this task is involved; the file passed when re-run alone) |
| Re-run after the fixes: `phone_whatsapp_copy_test.dart` + `phone_sign_in_test.dart` | **39/39 PASS**; `logout_contract_test.dart` alone: PASS; analyze of both test files: no issues |

Not verified: anything hosted; a real Meta call; WhatsApp delivery; the real Supabase Auth → hook exchange (no local
Supabase stack was run); a device. Supabase Auth behaviour in section 2 is from source reading, not from a run.

## 7. Open follow-ups

- **FU-02C-REPLAY-LEDGER**: durable ledger (3.3) or a recorded acceptance of the memory ledger.
- **FU-02C-NEW-NUMBER-PROOF**: how Change Phone proves the new number and how an email account verifies a contact
  number, now that the provider is Meta (section 4).
- **FU-02C-LOGIN-ENUMERATION**: keep or hide "no account for this number".
- **FU-02C-DELIVERY-WEBHOOK**: Meta status webhooks (`failed`, 131026) for monitoring and cost; not built.
- **FU-02C-LANGUAGE**: the app does not tell the function the user's language; the default template language applies.
- **FU-02C-CAPTCHA**: decide after the acceptance, from the rate-limit and cost data.
- Task 02D: phone-only Delete Account and reauthentication (designs in `docs/PHONE_ACCOUNT_SECURITY_DESIGN.md`).
