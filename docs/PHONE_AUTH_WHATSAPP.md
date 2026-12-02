# Phone authentication codes through Meta WhatsApp (task 02C)

Branch `feature/auth-phone-otp`, cut from the development baseline `c8573cd` (2026-12-01).
Status: **CODE + LOCAL_TESTED**. Nothing hosted changed, no migration applied, nothing deployed, no message sent, no
account created.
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
- Replay and duplicate-send protection is a **durable database ledger**, not memory (owner, 2026-12-01, "Prepare the
  migration"): prepared and tested locally only (section 3.3); applying it is a separate approval.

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
| `ledger.ts` | Durable ledger client (PostgREST RPC as service_role) and the keyed HMAC ledger keys; 3.3 |
| `config.ts` | Secrets and settings, validated at boot |
| `log.ts` | One JSON line per request; fixed field names; text fields cannot contain digits |
| `test_support.ts` | Test fixtures only (never imported by `index.ts`/`handler.ts`, so not in the deployed bundle) |
| `handler_test.ts` | 34 tests (section 7) |
| `ledger_pg_test.ts` | 7 end-to-end tests on the real migration in PGlite; ignored unless `BW_PGLITE_MODULE` is set |

### 3.1 Pipeline (fails closed at every step)

1. `POST` only; body at most 32 KB (Supabase documents a 20 KB hook payload limit).
2. `webhook-id` / `webhook-timestamp` / `webhook-signature`; timestamp within ±300 s; HMAC-SHA256 with the hook
   secret. Failure → 401, nothing else runs.
3. Configuration complete (the ledger included) **and** `WHATSAPP_OTP_ENABLED=true`, else a hook error
   `whatsapp_delivery_unavailable`.
4. Payload schema: user id (UUID), code `^[0-9]{6,10}$`, destination = `sms.phone`, which must equal the account's
   number or its pending new number. Without `sms.phone` and with a pending change the destination is ambiguous and
   refused. Failure → 400.
5. Policy: allowed prefixes (default `+9715`, and any `+971` number must be a UAE mobile `+9715XXXXXXXX`); optional
   allowlist; a phone change is refused unless `WHATSAPP_OTP_PHONE_CHANGE=deliver`.
6. **Durable claim**, one database call and one transaction (3.3): the webhook id is processed once (replay → 409);
   the (account, number, code) is sent at most once. Already accepted → 200 without a second message. Pending or
   unknown → refused. The database cannot answer → refused (no in-memory fallback).
7. Meta: accepted (`accepted`, `held_for_quality_assessment`, or no status) → `200 {}`. A definite refusal is recorded
   as `rejected` (a retry of that code may send). Timeout, network error, 5xx, an unreadable 2xx or `paused` are
   recorded as `unknown`: refused, and that code is never sent again.
8. The outcome is recorded with a second database call. If that call fails, the answer is unchanged and the claim
   stays `pending`, which behaves like `unknown` until it expires.

Time budget (Supabase Auth: 5 s per hook attempt): claim 700 ms + Meta at most 3000 ms + finish 500 ms = 4.2 s worst
case. Supabase Auth retries only transport errors and 429/503 with `retry-after`; the function never returns
`retry-after`, and a retry carries the same code, which the ledger recognises.

Hook errors the app can receive (all with HTTP 200 to Supabase Auth, which passes code and message on):

| Message | Code | When | App outcome |
|---|---|---|---|
| `whatsapp_delivery_unavailable` | 422 | Off, misconfigured, ledger unavailable or in doubt, Meta configuration/temporary/unknown refusal, ambiguous outcome | `smsUnavailable` → "couldn't send your code via WhatsApp" |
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
| `WHATSAPP_OTP_LEDGER_KEY` | yes | Base64 of at least 32 random bytes, generated by the owner (for example `openssl rand -base64 32`) and stored only here. Keys the ledger HMACs; the database never sees it. Changing it only makes in-flight retries look new (at most one extra message for a code being retried at that moment) |
| `SUPABASE_URL`, `SUPABASE_SERVICE_ROLE_KEY` | yes | Provided by the platform to every Edge Function; the ledger functions are executable by service_role only |
| `WHATSAPP_GRAPH_API_VERSION` | no | Default `v27.0` |
| `WHATSAPP_OTP_ALLOWED_PREFIXES` | no | Default `+9715` |
| `WHATSAPP_OTP_DESTINATION_ALLOWLIST` | no | Comma-separated E.164 numbers; when set only they receive. Use it for the owner acceptance |
| `WHATSAPP_OTP_PHONE_CHANGE` | no | `refuse` (default) or `deliver` |
| `WHATSAPP_OTP_META_TIMEOUT_MS` | no | Default 3000, 1000–3000 (inside the 5 s budget with the two ledger calls) |

The WABA ID is not needed to send; the preflight (section 6, step M3) uses it. The earlier
`WHATSAPP_OTP_REPLAY_STORE=memory-acknowledged` switch is gone: it no longer enables anything.

### 3.3 Durable replay ledger (owner decision 2026-12-01: migration, not memory)

Migration `supabase/migrations/20261201120000_whatsapp_otp_delivery_ledger.sql` (**prepared and tested locally, not
applied**), with `supabase/rollback/20261201120000_whatsapp_otp_delivery_ledger_down.sql`,
`supabase/validation/whatsapp_otp_delivery_ledger_validation.sql` (rollback-only) and
`supabase/tests/whatsapp_otp_delivery_ledger_test.sql` (pgTAP, 38 assertions), and the SELECT-only post-apply check
`supabase/validation/whatsapp_otp_delivery_ledger_readback.sql`.

- **Table `public.whatsapp_otp_ledger`**: `ledger_key` (primary key, 64 lowercase hex), `kind` (`webhook`/`send`),
  `state`, `created_at`, `updated_at`, `expires_at`. Nothing else: no code, number, account id, token or payload.
  Each key is HMAC-SHA256 with `WHATSAPP_OTP_LEDGER_KEY` over `…|webhook|<webhook-id>` or
  `…|send|<user id>|<number>|<code>`, so a database reader learns nothing without the function's secret.
- **States of a send:** `pending` (claimed, Meta call in flight or the function died) → `accepted` (Meta accepted:
  submission, not delivery) / `rejected` (Meta refused: nothing sent, a retry may claim again) / `unknown` (Meta may
  have sent: never sent again). A `pending` that is never finished is treated like `unknown`.
- **Atomicity:** `claim_whatsapp_otp_send(webhook_key, send_key)` does both claims in one transaction with
  `INSERT … ON CONFLICT (ledger_key) DO UPDATE … WHERE <expired or rejected>`. Concurrent claims of one key serialize
  on the primary key: the second waits for the first to commit, then sees its row and does not claim. `lock_timeout`
  1 s inside the function; the client gives up after 700 ms and refuses.
  `finish_whatsapp_otp_send(send_key, outcome)` moves `pending` to a final state once.
- **Not exactly-once delivery:** the database and Meta are separate systems. What is guaranteed is that the function
  never decides to send the same code twice; a crash after Meta accepted but before the outcome was recorded leaves
  the claim `pending`, so the code is not resent (the user asks for a new code).
- **Retention and cleanup:** webhook rows live 11 minutes (twice the signature window plus a margin), send rows 15
  minutes; no row may live longer than one hour (constraint). Each claim deletes up to 50 expired rows
  (`FOR UPDATE SKIP LOCKED`, never waiting on a row in use). With the hook off, at most 15 minutes of rows wait for
  the next claim; they hold nothing sensitive. No cron job is needed.
- **Access:** RLS on, no policy, every privilege revoked from `public`, `anon`, `authenticated` and `service_role`;
  the two functions are `SECURITY DEFINER`, `search_path = ''`, executable by `service_role` only (the same pattern as
  `push_dispatch_nonces`). PostgREST lists the two RPCs, but anon and authenticated get a permission error.
- **Failure recovery:** database unreachable, slow, erroring or answering something unexpected → the function refuses
  (`whatsapp_delivery_unavailable`) and sends nothing. Rollback of the migration only after the hook is off; without
  the ledger every delivery is refused.
- **Independence:** no foreign key and no dependency on any other migration, and none on it.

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
| Code screen | "We sent a 6-digit code via WhatsApp to", then the whole number on its own centered line (title style, 20sp semibold, forced left to right so `+971 50 123 4567` keeps its order in Arabic, one line, scaled down instead of wrapped at large text sizes on narrow screens; 2026-12-02 after the Android acceptance, replacing a number embedded in the sentence that wrapped in Arabic), a WhatsApp icon instead of the SMS icon, no Android SMS listener (the one-time-code keyboard hint stays) |
| `/phone-otp` route | `PhoneOtpArgs.toJson` / `fromRouteExtra` and `buildPhoneOtpRoute` (2026-12-02, section 6 "S7 results"): the code screen keeps its arguments when GoRouter rebuilds the stack, so Sign in no longer replaces it during verification |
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

## 5. Model X and the migration order (review, 2026-12-01; nothing applied)

Hosted migration history ends at `20261121090000` (read-only check 2026-11-26). Not applied: the phone migrations
`20261122120000` (B1, Before User Created phone policy), `20261122130000` (Model X), `20261122140000` (phone Delete
Account), the subscription migrations `20261123100000`, `20261123120000`, `20261124100000` (unrelated), and the new
ledger `20261201120000`.

**Dependency order:** `20261122120000` → `20261122130000` (replaces B1's `before_user_created_phone_policy` so it also
refuses a number another account holds) → `20261122140000` (needs `account_sign_in_methods`; task 02D). The ledger
`20261201120000` depends on none of them and none depends on it. Applying selected files only follows the established
scratch-project method (`docs/PRODUCTION_DATABASE_BACKUP_RUNBOOK.md` and the hosted rollback-validation recipe), so
the CLI never applies the unrelated pending subscription files.

**Is Model X needed before the first phone account?**
- *For a phone account to sign up and sign in safely: no.* With the hook's policy (allowlist, UAE mobile only, phone
  changes refused) and Supabase Auth rolling the sign-up back when the hook refuses, a phone account works without
  Model X. If Model X is applied later, its backfill classifies an account with a phone and no email as `phone`
  (`sign_in_method_for`), so such accounts are recognised correctly.
- *Before phone accounts go beyond the owner's test numbers: yes, apply B1 and Model X first.* Reasons:
  1. Model X **refuses to apply** while any account holds both an email and a sign-in phone. The app offers Add Email
     to phone accounts, so one phone account adding an email before Model X blocks the migration until the data is
     repaired by hand.
  2. Without Model X, refusing Supabase's self-service phone change (F-AP-1) rests only on the hook's
     `WHATSAPP_OTP_PHONE_CHANGE=refuse`; a configuration mistake or a later provider switch would reopen it. Model X
     refuses it in the database.
  3. Change Phone, contact numbers and phone Delete Account (Worker routes, task 02D) need Model X's tables.
  4. B1 restricts phone sign-ups in the database (`closed` / `allowlist` / `open`, UAE mobile only, no metadata),
     independently of the function's allowlist.
- **Decision for the first deployment (owner, 2026-12-01):** B1 and Model X are not part of it. The owner-only test runs
  without them under the guardrails of section 6; they are applied before any non-owner phone account.
  `20261122140000` belongs to task 02D. **Update 2026-12-02 (task 02D):** it is removed, superseded by the standalone
  `20261202120000_account_reauthentication.sql`, which reads phone eligibility from `auth.users` and needs no Model X,
  so phone-only Delete Account no longer waits for Model X (`docs/ACCOUNT_DELETION_02D.md`).

**Effect of B1 and Model X on existing Google, Apple and Email accounts:**
- Backfill: one `account_sign_in_methods` row per existing account, `email` (every current account has an email; an
  Apple private relay address counts as email). New accounts of every provider get a row from an `AFTER INSERT`
  trigger on `auth.users`.
- A `BEFORE INSERT OR UPDATE OF phone, phone_change, phone_change_token, phone_change_sent_at` guard on `auth.users`:
  email, Google and Apple sign-ups and updates carry no phone and pass; full-row re-saves that leave the phone fields
  untouched pass; any self-service phone change is refused (the app never uses it). Pending phone changes, if any, are
  cleared on apply (none were recorded on 2026-11-22; re-read before applying).
- `sync_auth_identity_to_profile` is replaced: email fields behave as before; an email account's profile phone (a
  contact number) is no longer overwritten from `auth.users`.
- The Before User Created hook, once enabled, runs for **every** sign-up (email, Google, Apple, phone). It returns at
  once for a sign-up without a phone, but if the hook itself fails (function missing, grant revoked, timeout) Supabase
  Auth refuses **all** sign-ups.
- **Risk:** these are triggers on `auth.users`; a fault would affect sign-in, sign-up and account updates for every
  provider. Hence: backup, the existing rollback-only validations on the hosted database first, then the apply, then
  an email/Google/Apple regression check. Preflight read-only query: no `auth.users` row with both an email and a phone.

## 6. Hosted activation: the smallest safe plan (owner-only; S1–S7 done 2026-12-01; phone login owner-verified on Android and iPhone; new-account sign-up DEFERRED / NOT VERIFIED)

Final review (2026-12-01): the first deployment needs **only** the ledger migration, the function, the hook, its
secrets and the phone settings. B1 and Model X are **not** in it: phone sign-up works on the current hosted schema
(the profile trigger accepts a null email, and both auth→profile triggers leave `phone_e164` null for Supabase's
`971…` form, so no constraint fires), and the function's allowlist, UAE-only prefix and phone-change refusal carry the
owner-only test. They become a gate before any non-owner phone account (end of this section).

Release-critical settings for this plan (each one, if wrong, lets a phone account bypass the hook):
- **Phone confirmations ON** ("Enable phone confirmations"; `phone_autoconfirm` off). With autoconfirm Supabase Auth
  creates the account and skips the hook.
- **No test OTP numbers** configured (a test OTP skips the hook).
- **`WHATSAPP_OTP_PHONE_CHANGE` unset** (`refuse`). Until Model X exists, this is the only control on Supabase's
  self-service phone change (F-AP-1).

Starting M3 from the repository root (PowerShell 7). The child `pwsh` ends with the check, so the token never stays in
the session; the IDs and the template name are not secrets:

```powershell
pwsh -NoProfile -Command {
  $s = Read-Host -AsSecureString 'Meta access token (hidden)'
  $b = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($s)
  try {
    $env:WHATSAPP_ACCESS_TOKEN = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($b)
    $env:WHATSAPP_WABA_ID = Read-Host 'WhatsApp Business Account ID'
    $env:WHATSAPP_PHONE_NUMBER_ID = Read-Host 'Phone Number ID'
    $env:WHATSAPP_OTP_TEMPLATE_NAME = Read-Host 'Authentication template name'
    $env:WHATSAPP_OTP_TEMPLATE_LANGUAGES = 'ar,en'
    deno run --no-config --no-prompt --allow-net=graph.facebook.com --allow-env=WHATSAPP_ACCESS_TOKEN,WHATSAPP_PHONE_NUMBER_ID,WHATSAPP_WABA_ID,WHATSAPP_GRAPH_API_VERSION,WHATSAPP_OTP_TEMPLATE_NAME,WHATSAPP_OTP_TEMPLATE_LANGUAGES supabase/deploy/whatsapp_otp_meta_preflight.ts
  } finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($b) }
}
```

**M3 attempt (2026-12-01, owner's token through a hidden prompt, read-only):** every Graph request (token, WABA, number,
health, templates) answered HTTP 401, Graph error **190/463, session expired**. Nothing else could be read, so M1 and
M2 are NOT VERIFIED. The name typed for the template ("Broker Wallet") is not a template name: Meta names are lowercase
letters, digits and underscores, listed in WhatsApp Manager → Message templates (category Authentication). Next: a
System User token as in M2, then M3 again.

**M3 re-runs (2026-12-01, same method):** with a System User token (never expires, both WhatsApp permissions) every
token, WABA (ACTIVE, business verified, review APPROVED, WABA limit TIER_2K) and app check passes; the number is
CONNECTED, on the Cloud API, `account_mode` LIVE, quality GREEN. Template **`otp`** has **`ar` and `en_US`**, both
APPROVED with a Copy Code button and one body variable (function settings: `WHATSAPP_OTP_TEMPLATE_NAME=otp`,
`WHATSAPP_OTP_TEMPLATE_LANGUAGES=ar,en_US`). Still open: the display name is **PENDING_REVIEW**, so the number is LIMITED
(TIER_250) and the repository preflight fails on that line only; billing and app Live mode need a manual check (the
funding source read was refused, Graph error 10); neither template shows a code expiry, so the Supabase OTP expiry
follows the templates' 600-second message TTL.

Every S step writes to the shared production project and needs the owner's approval of that exact step. The
agent never types a secret; the owner sets secrets and Meta values.

| # | Step | Verify | Roll back |
|---|---|---|---|
| M1 | WhatsApp Manager: one AUTHENTICATION template, Copy Code button, security recommendation on, expiry footer = the OTP expiry of S6, languages `ar` and `en`, wait for APPROVED | Preflight template lines PASS | Delete the template |
| M2 | A **System User** token (Business settings → Users → System users → the user, with the WABA and the app assigned as assets → Generate new token → the app → Token expiration **Never** → `whatsapp_business_messaging` and `whatsapp_business_management`). A token copied from the app's WhatsApp **API Setup** page is temporary and stops working within about a day. Also: payment method on the WABA; display name approved; number CONNECTED; app in Live mode | Preflight token and number lines PASS; billing and app mode checked by hand | Revoke the token |
| M3 | Owner's machine: `supabase/deploy/whatsapp_otp_meta_preflight.ts` (read-only GETs, never prints the token), started as below so the token goes into a hidden prompt, never into a command line or a typed `$env:` line (both land in shell history). Graph serves `debug_token` only to an app token or an app developer's user token and does not document its `type` field: with a valid System User token those token lines may FAIL, and then count as NOT VERIFIED; the gate is the WABA, number, template and health lines | `RESULT PASS`, or only the two `debug_token` lines failing | – |
| S0 | Encrypted backup (`docs/PRODUCTION_DATABASE_BACKUP_RUNBOOK.md`) and the read-only "everything else" digest snapshot of the hosted recipe | Backup verified by decryption | – |
| S1 | Ledger: `whatsapp_otp_delivery_ledger_validation.sql` (rollback-only, as `postgres`) → apply `20261201120000` alone from a scratch-linked project (one pending migration, LF bytes from Git) | `whatsapp_otp_delivery_ledger_readback.sql` (SELECT-only): every row `ok = true`, ACLs `{postgres=arwdDxtm/postgres}` and `{postgres=X/postgres,service_role=X/postgres}`; the digest snapshot unchanged apart from the new objects | `supabase/rollback/20261201120000_whatsapp_otp_delivery_ledger_down.sql` |
| S2 | Deploy `send-whatsapp-otp` from the repository (`verify_jwt = false` comes from `supabase/config.toml`) with **no secrets yet** | Function listed with JWT verification off; `GET` → 405; an unsigned `POST` → 500 `not_configured` (no hook secret yet). Nothing can send | Delete the function |
| S3 | Auth Hooks: create the Send SMS hook (HTTPS, the function URL), **disabled** if the Dashboard allows it; copy the generated secret | Hook listed | Delete the hook |
| S4 | Function secrets: `SEND_SMS_HOOK_SECRETS` (from S3), `WHATSAPP_ACCESS_TOKEN`, `WHATSAPP_PHONE_NUMBER_ID`, `WHATSAPP_OTP_TEMPLATE_NAME`, `WHATSAPP_OTP_TEMPLATE_LANGUAGES=ar,en`, `WHATSAPP_OTP_DEFAULT_LANGUAGE`, a new random `WHATSAPP_OTP_LEDGER_KEY`, `WHATSAPP_OTP_DESTINATION_ALLOWLIST` = the owner's test numbers only. **Leave `WHATSAPP_OTP_ENABLED` unset** | `supabase secrets list` shows the names (never values); unsigned `POST` → 401 | Unset the secrets |
| S5 | Enable the Send SMS hook | Hook enabled. With the Phone provider still off, only `updateUser(phone)` can reach it, and the function answers "unavailable" (sending is off) | Disable the hook |
| S6 | Auth → Phone: provider on, sign-up allowed, confirmations ON, OTP length 6, OTP expiry 300–600 s (= template footer), resend interval 60 s, no test OTPs; Rate limits: "SMS sent" low (for example 10 per hour), keep the per-IP `/otp` and `/verify` limits; no CAPTCHA yet | Settings read back in the Dashboard | Provider off |
| S7 | `WHATSAPP_OTP_ENABLED=true`, then the owner's acceptance on a build of `feature/auth-phone-otp` with `PHONE_AUTH_ENABLED=true` (each new number creates a production account: approve it first) | Function logs: `submitted` lines, no number, code or token; a read-only look at the ledger: hex keys, states and times only; `auth.users` grows only by the owner's numbers | Unset `WHATSAPP_OTP_ENABLED` (instant), then S6, S5 |

### S0 preflight (2026-12-01, read-only; nothing written)

Method: the Supabase connector's SQL (SELECT only; session role `postgres`, not a superuser; no CLI, so no temporary
login role), the public `GET /auth/v1/settings` and `/auth/v1/health`, and the security advisor. Counts and object
names only.

| Area | Hosted state |
|---|---|
| Project | ACTIVE_HEALTHY, PostgreSQL 17.6; Supabase Auth **v2.199.0** |
| Auth settings | email, google, apple on; **phone off**; `phone_autoconfirm` false; `sms_provider` twilio (unused); sign-ups on. Hooks are not readable without exposing secrets: the owner confirms in the Dashboard (Authentication → Hooks) that none is enabled |
| Accounts | 5 users, all with email; 0 with a phone, 0 phone confirmed, 0 pending phone change, 0 with email and phone (Model X precondition holds); 0 anonymous, SSO, banned or deleted. Identities: apple 1, email 3, google 4. Profiles 5; no user without a profile and no profile without a user; 13 sessions |
| Migrations | 21 rows, `20260821000100` … `20261121090000`. Not applied: the ledger, B1, Model X, phone deletion, subscriptions |
| Conflicts | No relation or function named like `whatsapp` / `otp_ledger` / `otp_send` in any schema; no B1 or Model X object; triggers on `auth.users`: the expected three |
| Schema | public 42 tables / 1 view / 61 functions / 113 policies / 33 triggers, 0 tables without RLS (= the 2026-11-26 runbook baseline) |
| Privileges | `postgres` default privileges in `public` grant tables, functions and sequences to anon, authenticated and service_role (the migration revokes them on its objects); `postgres` is a member of `service_role` (the validation's preflight holds); event trigger `pgrst_ddl_watch` present (PostgREST reloads after DDL). Precedent `push_dispatch_nonces`: table `{postgres=arwdDxtm/postgres}`, function `{postgres=X/postgres,service_role=X/postgres}`, exactly what the ledger's read-back expects |
| Edge Functions | `push-dispatch` only (`verify_jwt` false) |
| Security advisor | INFO `rls_enabled_no_policy` ×7; WARN authenticated SECURITY DEFINER ×8 (the app's own RPCs); WARN leaked-password protection off. Expected after S1: INFO ×8 (the ledger), nothing else |

Schema snapshot (`supabase/validation/whatsapp_otp_delivery_ledger_snapshot.sql`, which excludes the ledger's own objects, so
the values must be identical after a correct apply):

| Item | n | md5 |
|---|---|---|
| functions (public, auth) | 65 | `5d511e6b49affe2ad5db9a08f3abb618` |
| public columns | | `5f7dba752882877b5f1bcc0c2dbe6954` |
| triggers (public, auth) | 36 | `e77ee6623079ef36777b498fb1af0df0` |
| public indexes | | `7ae2f90978b9257ec9ab0a7d7b804486` |
| public constraints | | `b55197cf751967128c812122e8f2408f` |
| public policies | 113 | `62da75fd3e6e4ff7bce211d882d9130e` |
| public relation ACLs and RLS | | `389eeff22138e605995408f2aae5c6d0` |
| default privileges | | `751154f97a59fa70ccc2983587f36785` |
| migration history (without the ledger row) | 21 | `f51d6cb4264b13a3d423d06eba57c74a` |
| users / identities / profiles | 5 / 8 / 5 | (changes with real use) |

Backup readiness: GnuPG 2.4.5, `pg_dump`/`psql` 17.12 and Supabase CLI 2.109.1 are installed; `supabase/backup/backup_production.sh`
and the SELECT-only `baseline.sql` are in the repository; **the backup SSD (F:) was not connected**. The last backup is
from 2026-11-26. There is no managed backup or PITR, and an isolated full restore has never been tested (Task 01B), so
the ledger's own rollback is its down script, not a restore. The CLI dump uses the CLI's temporary login role: a hosted
side effect the owner approves with the backup.

### S1 procedure (each numbered step needs the owner's approval; not run)

1. **Backup** (S0): connect the SSD; `baseline.json` from `supabase/backup/baseline.sql`; `backup_production.sh` (the owner
   types the passphrase); verify (SHA-256, decryption, counts); record its time and SHA-256 in `docs/CURRENT_CHECKPOINT.md`.
2. **Snapshot before**: run the snapshot (read-only). Every schema digest must equal the table above; any difference is
   unexplained drift: stop and report.
3. **Build the single-file validation**: `node supabase/validation/build_whatsapp_otp_hosted_validation.mjs <file outside the repo>`.
   Expected SHA-256 (Git bytes): migration `beafc7422ae5eda7efb3d71be57d344b5249008fec2f79af4229b6ce106e8606`, validation
   `ea7d26269655665db3c64af04ae4259b60ff63c1d5f22d4b6270bbf2b1bb2467`, single file
   `39e4e57726c6a5635038f7e52ea275b6ba2a555ea24eef93cb5ca9c07f2320fe`. Rehearsed on PGlite: PASS, nothing left behind,
   snapshot unchanged.
4. **Hosted rollback-only validation**: send that file as one request as `postgres` (the connector's SQL, which needs no
   login role, or `supabase db query --linked -f`). Pass: the last row reads `PASS rolled back, ledger absent: true`.
   Any error: **stop**; do not apply, do not edit the script; report the failing assertion.
5. **Apply**: `supabase db push --linked --yes` from a scratch project whose `supabase/migrations/` holds the 21 applied
   files plus `20261201120000_whatsapp_otp_delivery_ledger.sql`, all as Git (LF) bytes, so exactly one migration is pending
   (the established recipe; the CLI's temporary login role). The connector's `apply_migration` is not used: it would
   record a different version.
6. **Read-back**: `supabase/validation/whatsapp_otp_delivery_ledger_readback.sql` (read-only): every row ok; the snapshot
   equals step 2; the migration list ends with `20261201120000`; the advisor shows one more INFO `rls_enabled_no_policy`
   and nothing else new.
7. **Abort and rollback**: a failed validation stops before the apply. A failed apply leaves nothing (the push runs in a
   transaction; confirm with the read-back). A failed read-back stops the activation; then, with approval,
   `supabase/rollback/20261201120000_whatsapp_otp_delivery_ledger_down.sql` removes only the ledger's objects and its
   history row (the hook is not enabled before S5, and the table holds nothing worth keeping).

Effect on existing accounts: none expected. The migration adds one table and two functions, with no trigger, no foreign
key, no change to `auth`, profiles or any existing grant, policy or function; the only shared effect is PostgREST
reloading its schema once. B1 and Model X stay out of S1 and of the owner-only acceptance (section 5).

### S1 and S2 results (2026-12-01, owner-approved; HOSTED)

The owner treats the current accounts and data as disposable test data and waived the encrypted backup for this step;
the schema snapshot and the down script were the safety net.

**S1, ledger migration (applied).** Scratch project outside the repository, linked to the project, holding the 21
applied migration files plus `20261201120000_whatsapp_otp_delivery_ledger.sql` as Git bytes (SHA-256
`beafc742…8606`): `migration list` showed exactly one pending migration and `db push --dry-run` named only it.
- Snapshot before = the S0 digests (all nine).
- Rollback-only validation on the hosted database (single file `39e4e577…20fe`, one request): `PASS rolled back,
  ledger absent: true`.
- `supabase db push --linked`: applied; history row `20261201120000 whatsapp_otp_delivery_ledger` (10 statements).
  The CLI's "failed to cache migrations catalog … docker" warning is local and harmless.
- Read-back (`whatsapp_otp_delivery_ledger_readback.sql`): every check ok; table ACL `{postgres=arwdDxtm/postgres}`,
  function ACLs `{postgres=X/postgres,service_role=X/postgres}`; function bodies equal to the migration (md5
  `c49e566f…b012` / 1823 and `8b90ce6e…4b4a` / 490); the ledger is empty.
- Snapshot after = before (all nine digests): nothing else changed. Security advisor: one new INFO
  `rls_enabled_no_policy` for `whatsapp_otp_ledger` (by design), nothing else new.
- Real API as anon: both RPCs and the table answer 401 / 42501 (permission denied; PostgREST already knows the
  functions).
- Side effect: the CLI's temporary login role (as in every earlier hosted apply).

**S2, function deployed disabled.** `supabase functions deploy send-whatsapp-otp --no-verify-jwt --use-api` from the same
scratch project, with only the nine production modules (Git bytes; no test file). Listed ACTIVE, version 1,
`verify_jwt` false; `push-dispatch` unchanged (version 5, same bundle hash). Project secrets hold no `WHATSAPP_*` and
no `SEND_SMS_HOOK_SECRETS` (names read, values never shown), so the function refuses everything: `GET` → 405,
an unsigned `POST` and a `POST` with a fake signature → 500 `not_configured`, before any parsing. It cannot send:
it has no hook secret, no Meta token and no enable flag. No hook, provider or secret was changed. The deployed
entrypoint path shows the scratch folder it was uploaded from (cosmetic).

**Timing finding for S4.** The first request (cold start, measured from the owner's network) took about 1.4 s, the next
ones about 0.2 s. With the 700 ms claim, 500 ms finish and a 3000 ms Meta timeout a cold start could exceed Supabase
Auth's 5 s. Set `WHATSAPP_OTP_META_TIMEOUT_MS=2500` in S4, and check `duration_ms` in the acceptance.

### S3–S6 results (2026-12-01, owner-approved; HOSTED; sending still off)

Run by the owner from a terminal script with hidden prompts (a Supabase personal access token, the Meta token, the
Phone Number ID and the allowlist; the hook signing secret and the ledger key were generated in memory). The
Management API was used for the hook, the secrets and the auth settings; the script kept a full copy of the auth
settings and checked after every change that nothing else moved (it would have restored and stopped). It printed
statuses and counts only.

| Step | Result |
|---|---|
| Before | Providers email, Google, Apple on; no hook enabled; phone off; `sms_autoconfirm` false; OTP length 6, expiry 60 s, resend interval **5 s**; SMS sent 30/h; `/otp` and `/verify` 30 per 5 min; no test OTP; `sms_provider` twilio (unused) |
| S3 | Send SMS hook: HTTPS, `…/functions/v1/send-whatsapp-otp`, signing secret set (the API masks it on read), **disabled** |
| S4 | 10 secrets set: `SEND_SMS_HOOK_SECRETS`, `WHATSAPP_ACCESS_TOKEN`, `WHATSAPP_PHONE_NUMBER_ID`, `WHATSAPP_OTP_TEMPLATE_NAME=otp`, `WHATSAPP_OTP_TEMPLATE_LANGUAGES=ar,en_US`, `WHATSAPP_OTP_DEFAULT_LANGUAGE=ar`, `WHATSAPP_GRAPH_API_VERSION=v27.0`, `WHATSAPP_OTP_LEDGER_KEY`, `WHATSAPP_OTP_DESTINATION_ALLOWLIST` (1 number), `WHATSAPP_OTP_META_TIMEOUT_MS=2500`. **`WHATSAPP_OTP_ENABLED` absent.** The 9 existing secrets kept |
| Function check | Unsigned → 401; correctly signed → 422 `whatsapp_delivery_unavailable`. Function log: `problems: "disabled"` and nothing else, so every other secret parsed as valid |
| S5 | Hook **enabled** |
| S6 | Phone provider on; confirmations required (`sms_autoconfirm` false); OTP 6 digits, **600 s**; resend interval **60 s** (was 5 s); SMS sent **10/h** (was 30); `/otp` and `/verify` 30 per 5 min unchanged; no test OTP; no SMS provider credentials asked for or entered; email, Google, Apple, sign-up and mailer settings unchanged |
| Negative end-to-end test | `POST /auth/v1/otp` for a format-valid fake UAE number with `create_user: true`: the first call, a second after S6, still saw the provider off (`phone_provider_disabled`, settings propagating); the second answered **422 `whatsapp_delivery_unavailable`**: Supabase Auth signed the hook with the configured secret, the function verified it and refused because sending is off. No message. Database afterwards: 5 users, 0 with a phone, no user created in the last 2 hours, identities unchanged (apple 1, email 3, Google 4), ledger empty |

**Timing (platform edge logs):** the first request on a new isolate after the secrets change took **1,324 ms** inside the
platform (boot itself 20 ms); warm requests 143 ms (signed check) and **246 ms** (the call from Supabase Auth). The
end-to-end `/otp` from the owner's network took 689 ms warm. Worst case for a real send on a cold isolate: about
1.3 s + 0.7 s (claim) + 2.5 s (Meta timeout) + 0.5 s (finish) ≈ **5.0 s**, at Supabase Auth's limit: a cold start
combined with a slow Meta answer can time out (Supabase Auth then stores no code; the user is told and asks again). A
typical cold send should be about 2–2.5 s. Recommended with S7: `WHATSAPP_OTP_META_TIMEOUT_MS=2000` (worst case about
4.5 s), then read `duration_ms` in the acceptance.

Known exposure until S7: `/auth/v1/otp` for phone is public, so anyone can make Supabase Auth call the hook; every such
request is refused (no message, no account) but uses one of the 10 SMS slots per hour.

Acceptance cases (owner's numbers only): new-number sign-up, returning login, unknown-number login, wrong, expired and
reused code, resend after 60 s, a number without WhatsApp, a number outside the allowlist (refused, no account),
Arabic/English, RTL number display, dark mode, logout and restart, Single Active Device against an
email/Google/Apple session, and the email/Google/Apple regression. During the test **do not use Add Email on a phone
account** (Model X would then refuse to apply) and do not set `WHATSAPP_OTP_PHONE_CHANGE=deliver`. Phone-only test
accounts cannot delete themselves before task 02D; the owner removes them in the Dashboard afterwards (each a
production write).

Gate before any non-owner phone account or a public build: B1 then Model X (section 5) with backup, their rollback-only
validations and an email/Google/Apple regression check; then B1 `allowlist` or `open` as decided; CAPTCHA decision;
Meta delivery webhooks (not built); task 02D.

Time budget in practice: the function logs `duration_ms`. If the acceptance shows totals near 4.5 s (a cold start plus
a slow Meta answer), lower `WHATSAPP_OTP_META_TIMEOUT_MS`. When Supabase Auth gives up at 5 s it stores no code, so a
late message carries a code that does not work: the user is told it failed and asks again.

### S7 results (2026-12-01, owner-approved; HOSTED; sending on, allowlist of one number)

| Step | Result |
|---|---|
| Secrets | `WHATSAPP_OTP_META_TIMEOUT_MS=2000` and `WHATSAPP_OTP_ENABLED=true` set with the CLI from the linked scratch project (11 hook and WhatsApp secrets). Unsigned POST still 401 |
| Controlled delivery (16:15 UTC) | One `POST /auth/v1/otp` (`create_user: true`) for the owner's allowlisted number, typed into a hidden prompt: HTTP 200 in 4,098 ms at the client. Function log: `duration_ms` 2,396 (cold isolate), `outcome: submitted`, `meta_status: accepted`, language `ar`; edge execution 2,675 ms. The message arrived. This request **created the phone account** (unconfirmed, no name); its code was not entered |
| Android build | Debug APK of `776181b` from a `git archive` export, `PHONE_AUTH_ENABLED=true`, arm64; same package and signing certificate as the installed app; installed in place with `adb install -r --user 0` (first-install time and data directories unchanged) |
| Android phone **login** (16:20 UTC, owner) | Sign in → phone tab → new WhatsApp code (`duration_ms` 1,444, warm, `accepted`) → code entered → Home; Profile and Edit Profile opened. **OWNER-VERIFIED PASS on the Samsung.** Login sends `create_user: false` (`LoginViewModel` → `requestPhoneSignInCode(createAccount: false)` → `shouldCreateUser: false`), so it found the account the delivery test had created and confirmed it; it cannot create an unknown user |
| Phone **sign-up** | **NOT VERIFIED** (not run on a device) |
| Fixed build installed (21:03 UTC; 2026-12-02 01:03 Gulf time, owner-approved) | APK of `7e29963` (sha256 `b1817b0f…3b75`), after checks: device `R5CY10YYLSM`, installed build was the `776181b` one, same package, same signing certificate (`6dcf85…9f61`). One `adb install -r --user 0`: Success; first-install time and data directories (`ceDataInode`, `deDataInode`) unchanged, so data kept |
| Android phone **login with the fix** (21:20 UTC, owner) | One new WhatsApp code (`duration_ms` 2,045, `accepted`); the owner checked six items, all **OWNER-VERIFIED PASS**: (1) launch and logout; (2) phone login with the existing account; (3) the whole number on its own centered line; (4) the new code received and verified; (5) Home directly, **no Sign in or Welcome flash**; (6) Home and Profile with the correct account and data |
| Read-only check after it (21:24 UTC) | Users 6, profiles 6 (no new account). One phone user, confirmed, one identity (`phone`), no duplicate identities anywhere; one live profile. One auth session (created 21:20:33); `user_active_sessions` holds exactly that session, claimed the same second, with its claim row. `app_session_claims` also keeps the 16:20 claim of the earlier, ended session: claim history kept by design so an old JWT cannot reclaim. Ledger: the earlier rows expired and were cleaned up; one `accepted` send, nothing pending, rejected or unknown |
| Android **session persistence** (cold start after a force close) | **NOT VERIFIED**: not part of the owner's confirmed checks |
| Read-only check (2026-12-02, counts and booleans only) | Users 6, profiles 6 (unchanged since the delivery test). One phone user, confirmed, no email, identities `phone` only; exactly one live profile, `is_phone_verified` true, `phone_e164` null (the hosted triggers leave it null for `971…`, section 7), name empty. One auth session and one Single Active Device claim, which is that latest session; no orphan claims. Ledger: webhook `seen` 2, send `accepted` 2, nothing pending, rejected or unknown. Function logs: exactly two real sends since S7 (16:15:55 and 16:20:31 UTC), both to that account |

iPhone handoff (owner's Mac; nothing hosted changes, one WhatsApp code to the allowlisted number):

1. Push `feature/auth-phone-otp` from GitHub Desktop on Windows (the code under test is `7e29963`; the branch tip is
   the documentation commit after it, with identical code). On the Mac: `git fetch`, `git switch feature/auth-phone-otp`,
   `git pull --ff-only`, and check that `git log --oneline -2` shows that tip over `7e29963`.
2. `flutter pub get`, then `cd ios && pod install && cd ..`.
3. `flutter run -d <iPhone id> --release --dart-define=PHONE_AUTH_ENABLED=true` (no other flag is needed for phone
   login; Apple and Google stay off unless their own flags are added).
4. In Arabic: Sign in → phone tab → the allowlisted number → one code. Check the sentence alone, the whole number on
   its own centered left-to-right line, Home with no Sign in or Welcome flash, Profile showing the same account. Then
   close the app from the app switcher and reopen it: Home without signing in again (session persistence on iOS).
5. Expected side effect: the iPhone login takes the Single Active Device claim, so the Samsung's session ends and it
   shows the "signed in on another device" notice on its next check.

iPhone acceptance (2026-12-01 21:47 UTC; 2026-12-02 01:47 Gulf time), owner-run on an **iPhone XS Max, iOS 18.7.9**,
built on the owner's Mac from the pushed branch: **9/9 OWNER-VERIFIED PASS** (owner's report). The checks the owner
named: the code screen layout (the sentence alone, the whole number on its own centered left-to-right line), the
WhatsApp code received and verified, Home with **no Sign in or Welcome flash**, **session persistence** (Home again after
the app was closed and reopened), and **Single Active Device: the iPhone login invalidated the Samsung's session**.

| Read-only check (21:52 UTC, counts and booleans only) | Result |
|---|---|
| Delivery | One new code for the iPhone login: function log 21:47:28, `duration_ms` 1,433, `accepted`; no other send |
| Accounts | Users 6, profiles 6: no new account. One phone user, confirmed, one identity (`phone`), one live profile |
| Single Active Device | One auth session left for the account, created 21:47:40 (the iPhone login); `user_active_sessions` holds exactly that session, claimed the same second. The Samsung's 21:20:33 session no longer exists. Claim history: 3 rows (16:20, 21:20, 21:47), kept by design |
| Ledger | Nothing pending, rejected or unknown |

Platform status after both devices: phone **login** OWNER-VERIFIED on Android (6/6) and iPhone (9/9); session
persistence verified on the iPhone only (Android NOT VERIFIED); **new-account phone sign-up DEFERRED / NOT VERIFIED**
(FU-02C-SIGNUP-ACCEPTANCE).

Issues the owner saw in the first login, fixed on 2026-12-02 in `7e29963` (source and tests, then owner-verified on the
Samsung, rows above):

- **Sign in flashed between the code screen and Home.** Cause (go_router 16.3.0 source and test R2 in
  `test/auth/phone_otp_route_refresh_test.dart`): after a navigation GoRouter stores the route stack in serialized form
  and, whenever its refresh listenable fires, rebuilds the stack from that copy. In the app the listenable includes
  `AuthViewModel`, which notifies the moment verification starts (`_beginOperation`). `PhoneOtpArgs` had no JSON form,
  so the copy held `null`, and the `/phone-otp` builder treated "no arguments" as "no pending code" and returned
  `SignInView` in place of the code screen until the authenticated refresh redirected to Home. It was not the Single
  Active Device claim or the redirect rules: access still waits for the claim. The same cause also disposed the code
  screen's view model, so a refused code would have left the user on Sign in, and a phone sign-up would have skipped
  saving its name (both by code reading, not run on a device). Fix: `PhoneOtpArgs.toJson` and
  `PhoneOtpArgs.fromRouteExtra` (the object or its JSON map; a map without a number is still "no pending code") and a
  `buildPhoneOtpRoute` builder in `lib/app.dart`. No delay, no change to the redirect or the claim. Side effect: the
  route state now carries the number, the sign-up name and the send time. On Android and iOS it stays in memory (no
  state restoration is configured); on the web it is kept in that tab's browser history state, never in the address.
- **Number split across two lines in Arabic.** The sentence and the number are now separate (section 4).
- **Phone number shown as the name in Home and Profile, empty name in Edit Profile.** Expected, not a defect: the
  account was created by the delivery test with no name and Login never asks for one, so the profile name is empty and
  the app falls back to the phone number for display (`AuthViewModel._computeDisplayName`: name, then email, then
  phone). The owner sets a name in Edit Profile. A phone sign-up passes its name to the code screen, which saves it after
  verification.

## 7. Verification (agent-run on Windows; never hosted)

Task 02C delivery code (2026-12-01, commit `6df55c8`):

| Check | Result |
|---|---|
| `deno check` of the function and tests | PASS |
| `deno test` of the function (then 23 tests) | **23/23 PASS**; mutation check 21/21 caught |
| `deno test --no-config supabase/deploy/whatsapp_otp_meta_preflight_test.ts` | **3/3 PASS** |
| `flutter analyze` on the 8 changed Dart files | No issues |
| `flutter test test/auth test/responsive/r4_auth_responsive_test.dart` (one run) | 865 passed, 3 failed: the two W1 cases of the new `phone_whatsapp_copy_test.dart` (the test's expected text lacked the formatter's existing left-to-right mark, then compared the wrong icon property; both test defects, fixed) and `logout_contract_test.dart` "successful logout sets AuthViewModel to unauthenticated" (a `path_provider` call from `OfferMediaUploadQueue` after the test had completed; no file of this task is involved; the file passed when re-run alone) |
| Re-run after the fixes: `phone_whatsapp_copy_test.dart` + `phone_sign_in_test.dart` | **39/39 PASS**; `logout_contract_test.dart` alone: PASS; analyze of both test files: no issues |

Durable ledger (2026-12-01). The SQL ran on **PGlite 0.3.14 (PostgreSQL 17.5, in memory)** with stand-ins for the
Supabase API roles and their default privileges; not Supabase, not real pgTAP (a minimal emulation of the functions
the file uses), not hosted. No full PostgreSQL server or Docker was available locally, so two truly parallel database
sessions were **not** run; parallel claims rely on PostgreSQL's primary-key semantics (section 3.3).

| Check | Result |
|---|---|
| pgTAP `supabase/tests/whatsapp_otp_delivery_ledger_test.sql` | **38/38 PASS** |
| Rollback-only validation | **PASS**, nothing left behind after `ROLLBACK` |
| Rollback script, then re-apply | **PASS** |
| SQL mutation check (replay, pending re-claim, rejected/unknown handling, finish twice, client grants, RLS, key shape, outcome check, lifetime bound, invoker rights, expired webhook) | **14/14 caught** (the first run missed one: the expired-webhook path was masked by the cleanup; a test with more than 50 expired rows now covers it and the 50-row bound) |
| `deno test --no-config supabase/functions/send-whatsapp-otp/handler_test.ts supabase/deploy/whatsapp_otp_meta_preflight_test.ts` | **37/37 PASS** (34 + 3): the earlier cases plus concurrency (10 parallel requests, one Meta call), restart with the same ledger, ledger down, outcome record failing, expiry, rejected-then-retry versus replay, keyed HMAC keys, and the PostgREST client (arguments, service_role headers, every outcome, HTTP errors, odd answers, unreachable, 700 ms cut-off) |
| `ledger_pg_test.ts` with `BW_PGLITE_MODULE` set (real handler → client → PostgREST stand-in → real migration) | **7/7 PASS**: 20 concurrent calls with one code send once and leave one `accepted` row; restart refuses the replay and does not resend; Meta timeout → `unknown`, never resent; Meta refusal → `rejected`, retry sends; expiry frees the code and cleans up; dropped function → no message; the table holds no code, number, account id or key, and anon/authenticated cannot call the functions. Without the variable: 7 ignored |
| Mutation check of the function after the change (20 mutations of signature, destination, policy, the claim and its outcomes, fallback on ledger failure, the outcome record, the client's checks, the keys, the timeout bound, Meta classification) | **20/20 caught** |

Final security review (2026-12-01, source and PGlite; no code defect found):

| Area | Finding |
|---|---|
| Effective privileges (PGlite, objects owned by `postgres`, Supabase-like default grants to anon, authenticated and service_role on tables and functions) | Table ACL `{postgres=arwdDxtm/postgres}`, RLS on, not forced (the owner-run definer functions need it), no policy. Function ACLs `{postgres=X/postgres,service_role=X/postgres}`: the migration's revokes remove the default grants and PUBLIC's EXECUTE. anon, authenticated, a role with nothing (PUBLIC only) and `authenticator` are refused both the table and the functions; service_role can execute both, PostgREST-style with named arguments inside `SET LOCAL ROLE`, and cannot read or write the table directly |
| `SECURITY DEFINER` and `search_path` | Both functions pin `search_path=""` and `lock_timeout=1s`; every object is schema-qualified. A caller that sets `search_path` to a schema with its own `now()` still gets `pg_catalog.now()` (probe: expiry stayed in the future) |
| Schema exposure | The table is in `public` but invisible: no privilege for any API role, so PostgREST, pg_graphql and Realtime expose no row. The two RPCs exist in PostgREST's schema but answer a permission error to anon and authenticated (same pattern as `push_dispatch_nonces`, deployed since 2026-11-21) |
| Client ↔ RPC | `POST /rest/v1/rpc/claim_whatsapp_otp_send {p_webhook_key, p_send_key}` and `…/finish_whatsapp_otp_send {p_send_key, p_outcome}` match the functions' argument names; `apikey` and `Authorization` carry the service-role key; a scalar answer (`"claimed"`, `true`) is what PostgREST returns for a scalar function. Any other status or value fails closed |
| Atomicity and concurrency | Both claims in one transaction; second claimant of a key waits on the primary key and then sees the committed row. Lock order is webhook key then send key in every call, the cleanup never waits (`SKIP LOCKED`), so no deadlock. A claim that commits after the client's 700 ms timeout leaves `pending`: never sent, expires in 15 minutes |
| Replay and expiry | Webhook keys outlive the ±300 s signature window (11 min); a replay of a refused request inside the window is refused; send keys live 15 min, longer than Supabase Auth's retries (seconds) |
| Duplicate delivery and timeouts | Retries carry the same code and meet the same send key; `unknown` (timeout, 5xx, network, unreadable, `paused`) and an unfinished `pending` are never resent |
| Phone-only accounts on the current hosted schema | Work without Model X: the baseline profile trigger inserts a null email; both auth→profile triggers leave `phone_e164` null for `971…`, so no CHECK fires; the hosted phone-change guard only acts on `phone_change` |
| Google, Apple and Email after the ledger migration | Unaffected: no trigger, no foreign key, no change to `auth`, profiles or any existing function, grant or policy; email OTP and links do not use the Send SMS hook. The only shared effect is PostgREST reloading its schema cache once |
| Read-back script `supabase/validation/whatsapp_otp_delivery_ledger_readback.sql` (new, SELECT-only) | PGlite: clean apply → all ok; before the apply → not ok (no error); each of 9 unsafe changes (client EXECUTE, PUBLIC EXECUTE, service_role table read, RLS off, a policy, invoker rights, search_path reset, missing history row, an extra column) → not ok |

**NOT VERIFIED (needs the hosted project, PostgREST or Meta; PGlite does not prove hosted behaviour):** the hosted
ACLs and default privileges after the apply (the read-back of step S1 checks them); PostgREST itself (named-argument
matching, scalar JSON, schema-cache reload, the anon error code); that the hosted Edge runtime still provides
`SUPABASE_URL` and `SUPABASE_SERVICE_ROLE_KEY` (the deployed `push-dispatch` relies on the same two today) and how long
its first ledger call takes; the hosted Supabase Auth version's hook payload (`sms.phone`), retry and 5-second
behaviour, the error pass-through to the app and the sign-up rollback on refusal (all read from source); whether the
Dashboard accepts the Phone provider with the hook and no SMS provider credentials; two parallel database sessions;
every Meta fact (template approval, Copy Code payload, language codes, token permissions, sender status, billing, app
mode, delivery, whether 131026 comes back synchronously).

Also not verified: a device; the real Supabase Auth → hook exchange end to end (no local Supabase stack was run).
Both were later exercised on the hosted project and the owner's Samsung (section 6, "S7 results").

Android acceptance fixes (2026-12-02, agent-run on Windows):

| Check | Result |
|---|---|
| `flutter analyze` on the 3 changed Dart files and the 2 test files | No issues |
| `flutter test` (one run): `phone_otp_route_refresh_test.dart` (new: R1 the route extra round trip, R2 the go_router cause reproduced, R3 sign-in and sign-up keep the same code screen and its view model when verification starts and when a code is refused), `phone_whatsapp_copy_test.dart` (W1 now at 393×852 en and ar, 320×568 ar at 2× text, 280×600 dark at 2× text: the description alone, the whole number on one left-to-right line below it, 20sp semibold, centered, inside the screen), `r4_auth_responsive_test.dart`, `route_authorization_test.dart`, `navigation_authority_test.dart`, `phone_sign_in_test.dart`, `phone_account_lifecycle_test.dart`, `google_web_sign_in_test.dart` | **210/210 PASS** |
| Device | **OWNER-VERIFIED PASS** on the Samsung with the `7e29963` APK (section 6, "S7 results"): number line and no Sign in flash. Session persistence and phone sign-up NOT VERIFIED |

## 8. Open follow-ups

Task 02C is closed (2026-12-02) for owner-number phone login: merged locally into
`integration/broker-wallet-development`, not pushed. **Not PRODUCTION_READY.** Release blockers that stay open:

- **Production-wide rollout:** sending is limited to the one allowlisted number. Before any non-owner phone account or a
  public build: B1 then Model X (section 5) with backup and their validations, the B1 allowlist/open decision, the
  CAPTCHA decision, and Meta delivery webhooks (section 6, "Gate").
- **Meta:** display name approval (PENDING_REVIEW; the number stays LIMITED at TIER_250 until then); billing and app
  mode, checked by hand only.
- **Account security still unresolved:** FU-02C-NEW-NUMBER-PROOF (Change Phone and the email account's contact number),
  FU-02C-LOGIN-ENUMERATION, and phone-only Delete Account and reauthentication (task 02D).
- **Not verified:** new-account phone sign-up (DEFERRED, FU-02C-SIGNUP-ACCEPTANCE) and Android session persistence.

- **FU-02C-NEW-NUMBER-PROOF**: how Change Phone proves the new number and how an email account verifies a contact
  number, now that the provider is Meta (section 4).
- **FU-02C-LOGIN-ENUMERATION**: keep or hide "no account for this number".
- **FU-02C-DELIVERY-WEBHOOK**: Meta status webhooks (`failed`, 131026) for monitoring and cost; not built.
- **FU-02C-LANGUAGE**: the app does not tell the function the user's language; the default template language applies.
- **FU-02C-CAPTCHA**: decide after the acceptance, from the rate-limit and cost data.
- **FU-02C-PREFLIGHT-CHECKS**: teach the repository preflight what the 2026-12-01 M3 run checked from the session
  scratchpad: NOT VERIFIED instead of FAIL when `debug_token` is refused, `/me/permissions` as a fallback, WABA
  `business_verification_status` and `primary_funding_id`, `health_status` of the WABA, number and template, the number's
  `account_mode`, and a list of the WABA's authentication templates when no name is given.
- **FU-02C-PARALLEL-SQL**: run the ledger's concurrency against a real PostgreSQL server (a local Supabase stack or
  the hosted rollback-only validation) when one is available.
- **FU-02C-SIGNUP-ACCEPTANCE** (DEFERRED by the owner at the 02C closeout, 2026-12-02): new-account phone sign-up is
  not verified on a device. When it is, check that the name is saved:
  the code screen saves it after access is granted, while the router is already moving to Home, so a failed name save
  is not shown to the user (the profile keeps an empty name, which Edit Profile can set). The owner's number already has
  an account, so a sign-up with it signs in to that account; a genuinely new account needs another allowlisted number
  or the removal of the current test phone account first (each a hosted change needing its own approval).
- Closed: **FU-02C-REPLAY-LEDGER** (owner chose the migration; prepared and tested locally, section 3.3).
- Task 02D: phone-only Delete Account and reauthentication (designs in `docs/PHONE_ACCOUNT_SECURITY_DESIGN.md`).
