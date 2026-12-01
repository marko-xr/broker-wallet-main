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
`supabase/tests/whatsapp_otp_delivery_ledger_test.sql` (pgTAP, 38 assertions).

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
- **Recommendation:** apply B1 and Model X before the owner's first phone sign-up, so the first phone account is born
  under the final rules; `20261122140000` with task 02D.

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

## 6. Hosted activation (owner-approved steps, in this order; none done)

Each step is reversible as noted. Steps S0–S8 change the shared production project.

| # | Where | Step | Risk to production | Undo |
|---|---|---|---|---|
| M1 | WhatsApp Manager | Create one AUTHENTICATION template (Copy Code button, security recommendation on, expiry footer equal to the Supabase OTP expiry) in `ar` and `en`; wait for APPROVED | None for Supabase | Delete the template |
| M2 | Business settings | System User token with `whatsapp_business_messaging` (+ `whatsapp_business_management` for the preflight), assigned to the WABA; payment method on the WABA; display name approved; number CONNECTED | None for Supabase. A token that can send is a cost risk if leaked | Revoke the token |
| M3 | Owner's machine | Run `supabase/deploy/whatsapp_otp_meta_preflight.ts` (read-only GETs; prints PASS/FAIL, never the token) | None | – |
| S0 | Database | Encrypted backup (`docs/PRODUCTION_DATABASE_BACKUP_RUNBOOK.md`), required before any hosted migration | None (read-only) | – |
| S1 | Database | Ledger: run `supabase/validation/whatsapp_otp_delivery_ledger_validation.sql` (rollback-only), then apply `20261201120000` | Low: one new table and two functions, service_role only, no trigger, nothing existing changes | `supabase/rollback/20261201120000_whatsapp_otp_delivery_ledger_down.sql` (hook off first) |
| S2 | Database | B1 and Model X (section 5): preflight query, the rollback-only validations of `20261122120000` and `20261122130000`, apply both; B1 stays `closed` | **High**: triggers on `auth.users` for every account and provider | `supabase/validation/phone_identity_model_x_rollback.sql`, `phone_signup_policy_rollback.sql` |
| S3 | Auth Hooks + database | Enable the Before User Created hook (`public.before_user_created_phone_policy`); set B1 to `allowlist` and add the owner's test numbers | **High**: the hook runs on every sign-up; a hook failure blocks all sign-ups | Disable the hook; mode `closed` |
| S4 | Edge Functions | Deploy `send-whatsapp-otp` (`verify_jwt = false`) with **`WHATSAPP_OTP_ENABLED` unset** | A public URL that answers 401 to anything unsigned and sends nothing | Delete the function |
| S5 | Auth Hooks | Create the Send SMS hook (HTTPS, the function URL); Supabase generates the secret | While enabled, every Supabase phone message goes to the function. With the Phone provider off only `updateUser(phone)` (which ignores that switch) can reach it, and the function refuses phone changes | Disable the hook |
| S6 | Secrets | Set the secrets of 3.2: the hook secret from S5, the Meta values, the template settings, a new `WHATSAPP_OTP_LEDGER_KEY`, `WHATSAPP_OTP_DESTINATION_ALLOWLIST` = the owner's test numbers | A wrong value only makes the function refuse | Change or unset the secret |
| S7 | Auth settings | Phone provider on with sign-up allowed; SMS OTP length 6; OTP expiry 300–600 s (equal to the template footer); "SMS sent" project rate limit low for the acceptance (for example 10/h); keep per-IP `/otp` and `/verify` limits; `phone_autoconfirm` stays off; no CAPTCHA yet | Anyone can now request a code for any number; the allowlists, the UAE-only prefix, B1 and the rate limits bound who receives one and the cost | Phone provider off |
| S8 | Secrets | `WHATSAPP_OTP_ENABLED=true`, then the owner's acceptance on a build with `PHONE_AUTH_ENABLED=true` | Real WhatsApp messages to the allowlisted numbers only; each creates or signs in a production phone account | `WHATSAPP_OTP_ENABLED` unset (instant), then S7/S5 undo |

Acceptance cases for S8 (owner's numbers only): sign-up of a new number (creates a production account: approve it
first), returning login, unknown-number login, wrong code, expired code, reused code, resend after 60 s, a number
without WhatsApp, Arabic/English, RTL number display, dark mode, logout and restart, Single Active Device against an
email/Google/Apple session, and the email/Google/Apple regression. Phone-only test accounts cannot delete themselves
until task 02D; the owner removes them in the Dashboard afterwards. After the first sends, a read-only look at
`public.whatsapp_otp_ledger` should show only hex keys, states and times.

Before any public release: lift the allowlists only as decided (B1 `allowlist`/`open`); decide CAPTCHA; Meta delivery
webhooks for monitoring (not built); task 02D (phone-only Delete Account, reauthentication).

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

Not verified: anything hosted; a real Meta call; WhatsApp delivery; the real Supabase Auth → hook exchange (no local
Supabase stack was run); PostgREST itself; a device. Supabase Auth behaviour in section 2 is from source reading, not
from a run.

## 8. Open follow-ups

- **FU-02C-NEW-NUMBER-PROOF**: how Change Phone proves the new number and how an email account verifies a contact
  number, now that the provider is Meta (section 4).
- **FU-02C-LOGIN-ENUMERATION**: keep or hide "no account for this number".
- **FU-02C-DELIVERY-WEBHOOK**: Meta status webhooks (`failed`, 131026) for monitoring and cost; not built.
- **FU-02C-LANGUAGE**: the app does not tell the function the user's language; the default template language applies.
- **FU-02C-CAPTCHA**: decide after the acceptance, from the rate-limit and cost data.
- **FU-02C-PARALLEL-SQL**: run the ledger's concurrency against a real PostgreSQL server (a local Supabase stack or
  the hosted rollback-only validation) when one is available.
- Closed: **FU-02C-REPLAY-LEDGER** (owner chose the migration; prepared and tested locally, section 3.3).
- Task 02D: phone-only Delete Account and reauthentication (designs in `docs/PHONE_ACCOUNT_SECURITY_DESIGN.md`).
