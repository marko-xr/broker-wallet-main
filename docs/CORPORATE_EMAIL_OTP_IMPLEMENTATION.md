# Corporate email OTP, branding and deliverability: implementation

| | |
|---|---|
| Branch | `feature/corporate-email-otp-branding`, cut from `81f59da` |
| Commits | `73117cb` (capability, templates v1, assets v1), and this change (screens, security corrections, templates v2, assets package, docs) |
| Status | **Implemented locally, tested locally (mock HTTP, widget and source-guard level).** **Not** tested against a real local Supabase stack: the machine has no container engine (section 9). **Not deployed. Not accepted in production.** |
| Flag | `EMAIL_OTP_ENABLED` is **off** by default. No production build turns it on. |
| Hosted changes | **None.** No Supabase setting, template, Resend setting, DNS record or Cloudflare project was touched. |

The status words follow the company standard (`docs/NMO_DIGITAL_SIGNING_STANDARD.md`, section 17): proposed,
implemented locally, tested locally, deployed, accepted in production.

The preflight that led here is `docs/CORPORATE_EMAIL_DELIVERABILITY.md`. The owner approved Option B on 2026-12-09:

- official Supabase email OTP;
- no paid Custom Domain add-on;
- brand assets on company-owned Cloudflare infrastructure.

On 2026-12-10 the owner approved connecting the screens and completing local development and testing.
`api.brokerwallet.ae` (the paid Supabase Custom Domain) stays recorded as an optional future improvement; it is
not needed for email.

---

## 0. Corrections to the 2026-12-09 version of this document

The first version made claims that were wrong or unproven. They are corrected here and in the code:

| Earlier claim | Correction |
|---|---|
| Reauthentication by nonce "satisfies secure password change instead of weakening `REQUIRE_CURRENT_PASSWORD`". | **Wrong.** GoTrue checks the nonce (`UpdatePasswordRequireReauthentication`) and the current password (`UpdatePasswordRequireCurrentPassword`) **independently**, and a valid nonce never stands in for the current password. The code now sends the current password with the code exactly when it would without one (section 2.5). |
| "GoTrue answering the first email-change code with no session is the only signal that a second code is owed." | **Not acceptable as evidence.** The absence of a session is no longer used alone. After every accepted email-change code the repository reads the account back (`getUser`) and reports completion only when the server shows the new address in place (section 2.4). |
| "Add an email to a provider-only account: `resend` then `verifyOTP`." | **Wrong.** GoTrue's `/resend` finds the user by the current `email` column, which an account with no address does not have. Add Email repeats `updateUser(email:)` instead (section 1). |
| The templates said "valid for 60 minutes". | **Removed.** The hosted expiry has not been read, so no template promises a number. The app shows the configured value (section 5). |
| "The only installs are the owner's two handsets." | **Not established.** Section 8 inventories every build class and lists what must be confirmed. |
| The Cloudflare Pages project was named `brokerwallet-assets`. | The approved name is **`broker-wallet-assets`**. |
| The asset folder deployed as-is. | It had **no `404.html`**, and Cloudflare Pages then falls back to `index.html` with 200, the exact failure that hid the old logo. The deploy root is now `brand-assets/public/`, with a top-level `404.html` and versioned paths (section 6). |
| Templates switch straight from link to code-only. | A **transition stage** (code and link together) now comes first, so no installed build is sent an email it cannot use (sections 7 and 8). |
| The preflight listed "no `text/plain` alternative" as a finding. | **Withdrawn.** Resend Deliverability Insights showed the "Include plain text version" check passing. Plain text is judged only from a received message's raw MIME (section 5.4). |

---

## 1. The flows and the screens

`EmailOtpCapability` on `AuthRepository`, implemented by `SupabaseAuthRepository`. Nothing in the app generates,
stores or compares a code, and there is no verification table. GoTrue decides; the app asks and reports.

| Flow | Screen (reused) | Request | Verify | "Done" means |
|---|---|---|---|---|
| Sign-up confirmation | `EmailVerificationView` (sign-up) | `signUp`; resend `resend(type: signup)` | `verifyOTP(type: signup)` | Session issued, `email_confirmed_at` set, the address matches, **and** the single-active-device claim succeeded |
| Forgot password | `PasswordResetRequestSheet` (login and reset screens) | `resetPasswordForEmail` | `verifyOTP(type: recovery)` | A **recovery-only** session: the existing recovery latch is set and the router allows only `/reset-password` |
| New password after recovery | `ResetPasswordView` (unchanged) | n/a | n/a | Unchanged flow; it is reached only through the latch |
| Secure email change, current address | `EmailChangePendingSheet` | `updateUser(email:)`; resend `resend(type: email_change)` through the confirmed address | `verifyOTP(type: email_change)` | Not done on its own: the account read back still shows the old address with the new one pending |
| Secure email change, new address | `EmailChangePendingSheet` | as above | `verifyOTP(type: email_change)` | Done only when the account read back shows the new address as the email |
| Add an email to an account without one | `EmailVerificationDialog` (Edit Profile) | `updateUser(email:)`; resend repeats it | `verifyOTP(type: email_change)` | One code: the account read back shows the address, confirmed; then the existing `completeAddEmail` sets the chosen password |
| Reauthentication before a password change | `ChangePasswordSheet` | `reauthenticate()` | `updateUser(password:, nonce:, current_password: as configured)` | Supabase accepted the update for the same account |

Each screen keeps its link path: the deep-link handlers, the PKCE exchange and the periodic "check again" for
sign-up were not removed. With the flag off, every screen behaves exactly as before.

**One shared component.** `EmailCodeEntry` (widget) and `EmailCodeEntryViewModel` drive every code step. They reuse
the existing `OtpCodeField`, which gained one opt-in switch, `foldLocalDigits`. It is off by default, so phone codes
behave exactly as before. No new package was added, no new route, and no passwordless sign-in.

**What the screens say.**

- **Email change.** The sheet asks for two codes and says so. After one accepted code it says "one of the two
  confirmations is done", and it never closes. A resend says that it replaced both codes.
- **Password reset.** The code step uses the same words whether or not the address has an account.
- **Validity.** Shown from the configured expiry, in whole minutes, rounded up.

**Addresses.**

- An address the user just typed is shown in full.
- In the password step, the account's own address is masked.
- In the email-change sheet, the address is shown in full, because the sheet's existing "from → to" card already
  shows it in full. Two renderings of one address would read as two mailboxes.

**Input.**

- Arabic-Indic and Persian digits are folded to ASCII as typed.
- Pasting works, with the existing autofill hint.
- The code length follows `BW_EMAIL_OTP_LENGTH` (6 to 10).

**Not persisted.** No code or password is stored anywhere. The new password is read from the sheet's fields at the
moment of verification and never kept elsewhere. Nothing is put in a route, a log, analytics or a crash report, and
the app copies nothing to the clipboard.

**Interruptions.**

- Every screen is a modal over its existing route, so Back leaves it.
- The countdown and the expiry are read from the wall clock, so returning from the mail app or the background shows
  the true state.
- A screen recreated after the code was accepted reads the account from the server, as it always did.

---

## 2. Security: what is enforced, where, and the evidence

### 2.1 Verification and resend types

| Purpose | Verification type | Resend type | Evidence |
|---|---|---|---|
| Sign-up | `signup` | `signup` | SDK `gotrue 2.27.2`: no `OtpType` value is `@Deprecated`, so nothing was changed to silence a warning. GoTrue source: `type: email` matches a **recovery** token too and turns it into a plain sign-in that bypasses the recovery gate, so `email` is never used. |
| Recovery | `recovery` | none (a new `resetPasswordForEmail`) | The SDK emits `passwordRecovery` only for `type == recovery`, and the recovery latch depends on that event. |
| Email change | `email_change` | `email_change` (the confirmed address) | GoTrue's `/resend` rejects `email`, and looks the user up by the current address. |

These are server facts read from the GoTrue source (supabase/auth, default branch, read 2026-12-09, commit not pinned)
and from the installed SDK. `test/integration_local/email_otp_local_stack_test.dart` re-checks each of them against
a real local GoTrue, including the `email`-type hazard; **it has not run yet** (section 9).

### 2.2 Sign-up

A code counts as a sign-in only when all of these hold:

- the session's user has `email_confirmed_at`;
- its address is the one the user typed;
- the single-active-device claim succeeds for that same session.

Otherwise the local session is ended and the screen shows an error. A session for a different address is never
kept.

### 2.3 Recovery never lands in the normal app

The repository subscribes to the recovery event **before** verifying. After the code is accepted it waits for the
existing recovery latch. If the latch does not appear for the same account, it ends the session and refuses. The
recovery session makes no device claim, and the router keeps it on `/reset-password` only. The existence of an
ordinary authenticated session is never taken as recovery authorization.

### 2.4 Email change: authoritative state, not inference

- **Address binding before any request.** The code for "current" is checked only against the confirmed address, and
  the code for "new" only against the pending address of the change in flight. A mismatch sends nothing.
- **Account binding.** A verify answer naming another account ends the local session (`accountChanged`).
- **Completion is read back.** After an accepted code the repository calls `getUser`, checks the uid, and computes
  "completed" (the new address is the email) or "second code owed" (the new address is still pending). Neither
  result means the change is not pending, and that is reported as such. If the second code issued a session, the
  single-active-device claim must succeed for it.
- **Resend replaces both codes.** GoTrue regenerates both tokens and resets the confirmation status, so both entries
  start over, and the screen says so.
- **Provider-only accounts** (Google, Apple) take the Add Email path: one code to the new address, then the existing
  password-enrollment step. The account-linking and password-enrollment policy is unchanged.

| Case | Covered by |
|---|---|
| Current first, new first | `test/auth/email_otp_test.dart`, `test/auth/email_code_screens_test.dart`; local stack (not run) |
| Incorrect code | the same files; local stack (not run) |
| Expired, previously used | client entry guard (UX); server refusal is one answer (`otpInvalidOrExpired`); local stack covers a replay (not run) |
| Resend | `email_otp_test.dart` (both halves go through the confirmed address); local stack checks old codes die (not run) |
| Restart, cancellation | nothing is stored on the device; the sheet re-reads the server on open; Back leaves |
| Conflicting requests | a new `updateUser(email:)` replaces the pending change on the server; the address binding refuses codes for the old target |
| Ownership conflict | another account's answer ends the session (`accountChanged`, tested) |

### 2.5 Password change: two independent checks, both kept

`changePasswordWithEmailCode` sends `current_password` exactly when `changePassword` would, which is when
`REQUIRE_CURRENT_PASSWORD` mirrors a hosted project that requires it. A parity test proves this. The emailed code is
an **addition**, offered only when Supabase answers `reauthentication_needed`.

| Server answer | App |
|---|---|
| `reauthentication_needed` | Offers the emailed code if the account has a confirmed email; otherwise "sign in again", as before. A phone-only account is never sent an SMS by mistake. |
| `reauthentication_not_valid` | "Code incorrect or expired". |
| `current_password_required` or `current_password_invalid` | "Wrong current password". GoTrue spends the nonce before it checks the password, so the screen returns to the passwords, and a new code is needed. |
| `same_password`, `weak_password`, rate limit | Unchanged meaning. |

No security setting was disabled. No alternative password-enrollment path was added. The hosted policy is mirrored,
not assumed.

### 2.6 Enumeration, limits and replay

- **One answer for a refused code**: wrong, used, expired, and unknown address are all `otpInvalidOrExpired`. GoTrue
  itself answers `403 otp_expired` for both a missing user and a wrong code.
- **The reset request** uses identical copy for registered and unregistered addresses. GoTrue answers `/resend` for
  an unknown or already-confirmed address with an empty 200.
  - The server still tells them apart in other ways: a second `/recover` inside the per-user gap gets 429 only for an
    existing address, and `/signup` and `/otp` reveal existence too. This is the open finding
    SEC-RATE-LIMIT-ENUMERATION (`docs/SEC_RECOVERY_CLAIM.md` section 10).
- **Server limits are the boundary**: the per-user resend gap (`max_frequency`, 429 `over_email_send_rate_limit`), the
  `/verify` and `/resend` limiters, single use, and expiry.
  - The client's countdown, attempt counter and expiry display are **UX only**.
  - A restart, a reinstall or a second device starts from zero on the client, and the server refuses all the same.
  - The local-stack test proves this with a second client (not run yet).
- **`/reauthenticate`** has no route limiter in GoTrue. It is bounded only by the per-user email gap and the project's
  email rate limit (a hosted setting, section 4).

---

## 3. Configuration: mirrored, never assumed

| Build constant | `--dart-define` | Default | Mirrors |
|---|---|---|---|
| `emailOtpEnabled` | `EMAIL_OTP_ENABLED` | **false** | whether the hosted templates carry a code (stage 1 or 2, section 7) |
| `emailOtpLength` | `BW_EMAIL_OTP_LENGTH` | 6 | Email OTP length. **Hosted value is 8 (read 2026-12-11): the default does not match. Release blocker for Email OTP** (section 4.1) |
| `emailOtpExpirySeconds` | `BW_EMAIL_OTP_EXPIRY_SECONDS` | 3600 | Email OTP expiration. Hosted 3600, matches (read 2026-12-11) |
| `emailOtpResendCooldownSeconds` | `BW_EMAIL_OTP_RESEND_SECONDS` | 60 | minimum interval between emails per user. Hosted 60, matches (read 2026-12-11) |
| `requireCurrentPasswordOnChange` | `REQUIRE_CURRENT_PASSWORD` | false | the require-current-password policy. Hosted off, matches (read 2026-12-11) |

`EmailOtpSettings.assertMirrorsHostedSettings` rejects values GoTrue could not have: a length outside 6 to 10, an
expiry that is not positive or is over a day, or a resend gap longer than the expiry. The hosted values were read on
2026-12-11 (section 4.1). No default was changed then: that was a documentation-only task. No file in
`config/dart_defines/` sets `EMAIL_OTP_ENABLED` or `BW_EMAIL_OTP_LENGTH`.

**The local test profile** in `supabase/config.toml` (labelled there) has confirmations on, secure email change on,
secure password change on, a 60 s gap, 6 digits and 3600 s. It drives `supabase start` only. It is not a record of
production. **`supabase config push` must never be run against a hosted project**, and a guard test keeps that
warning in the file.

---

## 4. Hosted settings to read (owner, read-only)

H2, H4 and H6, and parts of H3, H5 and H8, were read on 2026-12-11 (section 4.1). H1, H7, H9 and H10, the rest of
H3 and H5, and H8's MFA settings are still **unverified**. Each value is recorded with its date when it is read, and
the app's constants are then corrected to match. Dashboard names are as shown on 2026-12-10 and may move.

| # | Where | What to record | Why |
|---|---|---|---|
| H1 | Supabase → Authentication → Emails → Templates | **Save a copy of every template** (Confirm signup, Invite, Magic link, Change email address, Reset password, Reauthentication) and its subject, to the owner's private backup, not to Git | The rollback, and step 3 of the migration. Also answers: **does any current template already contain `{{ .Token }}`?** |
| H2 | Authentication → Sign In / Providers → Email | Email OTP length; Email OTP expiration (seconds) | `BW_EMAIL_OTP_LENGTH`, `BW_EMAIL_OTP_EXPIRY_SECONDS` |
| H3 | same panel | Confirm email (on/off); Secure email change (expected on: both addresses confirm); Secure password change; any "require current password" option; minimum password length and requirements | The app assumes secure email change is on; `REQUIRE_CURRENT_PASSWORD` must equal the hosted policy |
| H4 | Authentication → Rate Limits | Emails per hour; token verifications; sign-ups and sign-ins | Server-side abuse limits the flows rely on |
| H5 | Authentication → Emails → SMTP Settings | Host (expected Resend), sender `verify@brokerwallet.ae`, sender name, **minimum interval between emails** | `BW_EMAIL_OTP_RESEND_SECONDS` |
| H6 | Authentication → Attack Protection | CAPTCHA provider (if any), leaked-password protection | A CAPTCHA would need the app to send a token; none is sent today |
| H7 | Authentication → URL Configuration | Site URL and redirect allow-list | The link path of the transition stage |
| H8 | Authentication → Multi-Factor | Is MFA enabled for any account? | GoTrue requires AAL2 for a password change when MFA is on |
| H9 | Resend → Domains → `brokerwallet.ae` | Click tracking, open tracking | Must be off for authentication mail |
| H10 | Resend / DNS | Can `verify@brokerwallet.ae` receive mail? Is a Reply-To set? | Replies to authentication mail currently go nowhere |

### 4.1 Hosted values read on 2026-12-11

**Source:**
- The Supabase Dashboard of project `broker-wallet`, in the owner's signed-in browser session. The agent read the
  form values. Nothing was edited or saved.
- No access token was used and no Management API request was made.
- The Auth version comes from `GET /auth/v1/health` with the public key: GoTrue v2.199.0.

| # | Dashboard page | Setting | Hosted value |
|---|---|---|---|
| H2 | Authentication → Sign In / Providers → Email | Email OTP length | **8 digits** |
| H2 | same | Email OTP expiration | 3600 s |
| H3 | same | Confirm email | on (`mailer_autoconfirm` false in `/auth/v1/settings`) |
| H3 | same | Secure email change | on |
| H3 | same | Secure password change | off |
| H3 | same | Require current password when updating | off |
| H3 | same | Minimum password length | 8 |
| H3 | same | Password requirements | not read |
| H3 | same | Enable magic links and email OTP | on |
| H4 | Authentication → Rate Limits | Rate limit for sending emails | 30 per hour, whole project |
| H4 | same | Rate limit for token verifications (OTP and link verifications) | 30 per 5 minutes per IP |
| H4 | same | Rate limit for sign-ups and sign-ins (GoTrue applies it to `/signup`, `/recover`, `/resend`, `/otp`) | 30 per 5 minutes per IP |
| H4 | same | Rate limit for sending SMS messages | 10 per hour |
| H4 | same | Rate limit for token refreshes | 150 per 5 minutes per IP |
| H4 | same | Enable IP address forwarding | off |
| H5 | Authentication → Rate Limits | Minimum interval per user (custom SMTP only) | 60 s |
| H6 | Authentication → Attack Protection | Enable Captcha protection | **off** |
| H6 | Authentication → Sign In / Providers → Email | Prevent use of leaked passwords | off (a Pro plan feature) |
| §11 | Authentication → Emails → Templates → Security | Password changed notification | **off**. Every other security notification is off too |
| H8 | (read-only SQL, not the dashboard) | MFA factors enrolled | 0 |

**Compared with Supabase's documented defaults:**
- These match the documented defaults: the email limit (30 an hour with custom SMTP), the token-verification,
  sign-up/sign-in and token-refresh limits, and the 60 s per-user gap.
- The SMS limit (10 an hour) is below the default of 30. Task 02C set it low on purpose for WhatsApp phone codes
  (`docs/PHONE_AUTH_WHATSAPP.md`, step S6).
- The 3600 s expiry is the longest Supabase recommends.
- The OTP length was raised from the default 6 to 8. The change is not recorded in this repository; when and by whom
  it was made is unknown.

**No hosted OTP-length or rate-limit change is needed at present.**
- The 8-digit code already gives the main protection against guessing, which has no per-code attempt limit in GoTrue
  (`docs/SEC_RECOVERY_CLAIM.md` section 10).
- The token-verification limit is shared with phone sign-in codes and should not be lowered. Mobile users often share
  IP addresses.

**Release compatibility blocker for Email OTP (BLK-OTP-LENGTH):**
- The server sends **8-digit** codes. The app's `BW_EMAIL_OTP_LENGTH` defaults to **6**.
- `normalizeEmailOtpCode` refuses any code whose length differs. A build with `EMAIL_OTP_ENABLED` on and the
  default length would therefore reject every real code on the device as "invalid or expired", before any request.
- No production build turns codes on today, so production is unaffected: the link flows do not depend on the length.
- Before any build enables Email OTP, `BW_EMAIL_OTP_LENGTH` must equal the hosted length, and the code screens must be
  checked with 8 boxes. The configuration change itself needs the owner's approval and is not made here.
- The local stack (`supabase/config.toml`) and the 2026-12-10 Mac acceptance used 6 digits. A hosted acceptance must
  use 8.

---

## 5. The email templates

`supabase/templates/inventory.json` is the single record of every template file. It gives:

- purpose and Supabase template type;
- the English and Arabic subject;
- the variables used;
- the operation and verification method;
- version and previous version;
- stage;
- deployment status (all "implemented locally; not deployed");
- rollback.

A guard test fails if a file has no record, if a record has no file, or if the file's version comment disagrees with
its record.

| Stage | Files | Content |
|---|---|---|
| 1, transition | `supabase/templates/stage1-hybrid/{confirm_signup,recovery,email_change}.html` (v1) | The code **and** the existing `{{ .ConfirmationURL }}` link, once per language, worded "if your app does not ask for a code, open this link on the phone where the app is installed" |
| 2, final | `supabase/templates/{confirm_signup,recovery,email_change,reauthentication}.html` (v2) | The code only; no link of any kind |
| Notification | `password_changed_notification.html` (v2) | No code; **inactive** (section 11) |

Reauthentication has no transition version: Supabase's own default reauthentication template is already a code, and
no installed build follows a reauthentication link.

### 5.1 Subjects

They are bilingual in one line, English first, for example
`Broker Wallet verification code · رمز التحقق من بروكر واليت`. They are recorded in `config.toml` and in the
inventory, and a guard test keeps the two identical.

### 5.2 No expiry promise

GoTrue has no template variable for the expiry, so the templates say only "works once and for a limited time; if it no
longer works, request a new code in the app". The app shows the configured minutes. A guard test rejects any "N
minutes" or "N hours", in either language, in any stage.

### 5.3 The logo

Every template loads `https://assets.brokerwallet.ae/brand/v1/broker-wallet-logo-email.png`, the versioned URL. This
is the only remote resource, and a guard test enforces that. If the host is unreachable, mail clients show the alt
text "Broker Wallet"; no operation depends on the image.

### 5.4 Plain text

Not classified as missing. Resend's Insights showed the plain-text check passing. GoTrue hands the provider HTML,
and the provider may add the text part. The local-stack test records whether GoTrue itself sends one. Production is
judged only from a received message's raw source ("Show original").

### 5.5 Git and hosted must not diverge

A hosted template is changed only by pasting the exact file named in the inventory. The inventory's deployment
status is updated in the same step, and H1's backup is the rollback.

---

## 6. Brand assets

`brand-assets/README.md` is the deployment package:

- layout, files, sha256, provenance and light/dark reasoning;
- versioning and caching;
- why a real 404 is needed;
- headers, deploy steps, checks and rollback.

`brand-assets/manifest.json` holds the checksums and the guard test checks them.

| | |
|---|---|
| Project / host | Cloudflare Pages `broker-wallet-assets` → `assets.brokerwallet.ae` |
| Deploy root | `brand-assets/public/` only (the README and manifest stay outside it) |
| Files | `brand/v1/broker-wallet-logo-email.png` (320x320, opaque, used by email), `brand/v1/broker-wallet-logo.png` (320x320, transparent), `404.html`, `index.html`, `_headers` |
| Source | `assets/images/app-logo.png` (the approved mark, 1024x1024), resized only, by `tool/brand_email_logo.dart`; the export is byte-for-byte reproducible |
| Caching | `/brand/*` is `public, max-age=31536000, immutable`; a published version never changes |
| Separation | public files only; nothing from R2, nothing signed, no secret; `media-api.brokerwallet.ae` untouched |
| Status | **implemented locally, not deployed**; no project, no DNS record |

---

## 7. Compatibility matrix

"Existing app" means any build that does not ask for an emailed code: every build before this change, and any build
of this branch with `EMAIL_OTP_ENABLED` off. "New app" means a build of this branch with the flag on.

| Server templates | Existing app | New app |
|---|---|---|
| **Current hosted (links)** | Works, as today | **Not allowed.** The links still complete every flow, because the handlers were kept. But the screens ask for a code the email may not contain; H1 tells. So the flag stays off until stage 1 is live. |
| **Stage 1 (code and link)** | Works: the same `ConfirmationURL` link, if H1 shows the current templates use it | Works: the code, or the link |
| **Stage 2 (code only)** | **Breaks** sign-up confirmation, password reset and email change: there is nothing it can open | Works |
| **Rollback from 2 to 1** | Works again | Works |
| **Rollback from 1 to current** | Works | Link path works; rebuild with the flag off |

**Rule:** stage 2 only when no existing-app build is still in use. Until then stage 1 stays.

**A "new app" must also match the hosted code length.** The server sends 8-digit codes (section 4.1). A build with the
flag on and the default `BW_EMAIL_OTP_LENGTH` of 6 refuses every real code in every row above. This is blocker
BLK-OTP-LENGTH, open.

Reauthentication is unaffected in every row. Its template is a code in all stages, and it is only reached from a
password change Supabase asks to confirm.

**H1 decides one detail.** If a current hosted template builds its own link (for example with `{{ .TokenHash }}` to an
app route) instead of `{{ .ConfirmationURL }}`, the stage 1 files must carry that same link, not the default one.

---

## 8. Installed builds

The matrix covers every one of these, not only the owner's phones:

| Build | Known | To confirm (owner) |
|---|---|---|
| Owner's Samsung (Android), development and production-configured APKs | yes | which build is installed now |
| Owner's iPhone XS Max | yes | which build is installed now |
| iOS simulator, Android emulator builds | yes (development) | none |
| Play Console internal / closed testing tracks | unknown | whether any track has a release, and who can install it |
| TestFlight | unknown | whether any build was distributed |
| APKs given to anyone else | unknown | any |
| Public store release | **none** (`BW_PUBLIC_RELEASE` is off) | n/a |

---

## 9. Migration order (12 steps) and where each stands

| # | Step | Owner approval | State |
|---|---|---|---|
| 1 | Local verification: mock, widget and guard tests; then the real local stack (Supabase and Mailpit) | download permission for the stack | **mock/widget/guards: done. Local stack: blocked** (no container engine) |
| 2 | Confirm hosted settings H1–H10; correct the app constants | read-only | **partly done** (2026-12-11, section 4.1): H2, H4 and H6 read, H3 and H5 partly. H1, H7, H9 and H10 open. The length constant is not corrected: BLK-OTP-LENGTH, hosted 8 against the client default 6 |
| 3 | Back up every hosted template (H1) | read-only | not started |
| 4 | Approve infrastructure: the Pages project and the `assets` DNS record | yes | not started |
| 5 | Deploy and validate the logo (`brand-assets/README.md` checks, including the 404 check) | yes | not started |
| 6 | Build compatible Android and iOS apps (flag on, constants from step 2) and install them on every build in section 8 that will stay in use | yes | not started |
| 7 | Verify the matrix (section 7) on those builds against the current templates; the link path must still work | n/a | not started |
| 8 | Approve template activation | yes | not started |
| 9 | Activate stage 1, one template at a time, in this order: recovery, email change, sign-up. Each must pass step 10 before the next | yes, each | not started |
| 10 | Test each flow on Android and iOS, in Gmail and in iCloud: code and link both complete; Apple Hide My Email relay; Google and Apple sign-in unaffected | n/a | not started |
| 11 | Monitor for at least a day after each activation: Resend delivery, bounces, complaints; Supabase auth logs; the asset host's 200 and 404 checks | n/a | not started |
| 12 | Roll back (section 10) if any acceptance check fails. Stage 2 is a later, separate approval, once section 8 shows no existing-app build in use | yes | not started |

### Local stack: the owner action for step 1

`supabase start` needs a container engine, and this machine has none. Both options below download software, so
nothing was installed. Sizes are approximate, and exact figures will be stated when the download is approved.

| Option | Downloads | Approx. size | Notes |
|---|---|---|---|
| **A (recommended)**: Docker Engine inside the existing WSL Ubuntu | `docker-ce`, `docker-ce-cli`, `containerd.io` and the compose plugin from `download.docker.com` (apt); the Supabase CLI Linux build from github.com/supabase/cli releases | about 150 MB of packages, plus about 40 MB for the CLI | Free (Apache 2.0). Runs as a WSL service. |
| B: Docker Desktop for Windows | the installer from docker.com | about 600 MB | Free only under Docker's small-business terms |

Either option then pulls container images on first start. With the unneeded services excluded, that means
PostgreSQL, Auth (GoTrue), Kong, PostgREST and Mailpit:

```
supabase start -x realtime,storage-api,imgproxy,edge-runtime,logflare,vector,studio,postgres-meta,supavisor
```

That is about 1–1.5 GB on first start. The stack applies `supabase/migrations/`, so the app's session RPCs exist.

Then run the acceptance test:

```
set BW_LOCAL_SUPABASE_URL=http://127.0.0.1:54321
set BW_LOCAL_SUPABASE_ANON_KEY=<from supabase status>
flutter test test/integration_local
```

The test refuses any host that is not local and uses only synthetic `@example.test` accounts.

One case it cannot reach by itself: GoTrue checks a reauthentication nonce only for a session **older than 24
hours**. To see the refusal of a wrong nonce locally, age the test session first, against the **local** database only:
`update auth.sessions set created_at = now() - interval '25 hours' where user_id = '<test user id>';`

---

## 10. Rollback

| What | Undo | Effect |
|---|---|---|
| A stage 1 or stage 2 template | Paste the previous version: the H1 backup for stage 1, or the stage 1 file for stage 2; update the inventory | Immediate for new emails; emails already sent keep their contents |
| The app build | Rebuild with `EMAIL_OTP_ENABLED` off | Every screen returns to its link behaviour; the handlers were never removed |
| The asset host | Pages: roll back to the previous deployment, or remove the custom domain | Templates show the alt text; no operation depends on the image |
| DNS | Remove the one `assets` record | n/a |
| The security notification | It is not active; if it ever is, switch it off in the dashboard | n/a |

There is no data migration, schema change or token-format change, and no stored state that a rollback would strand.

---

## 11. The optional security notification

`password_changed_notification.html` (no code) is ready, and its config entry is **commented out**. A guard test
fails if it is enabled in the repository.

Activating it needs, in order:

1. owner approval;
2. a check of the project's hourly email allowance (H4). Read on 2026-12-11: 30 emails per hour for the whole
   project. Each password change would use one;
3. enabling it in the dashboard.

Hosted state on 2026-12-11: **off**, like every other security notification (section 4.1).

A "new sign-in" notice is not prepared: GoTrue has no such template.

---

## 12. Deliverability items (separate, unchanged)

Owner-confirmed and not re-investigated:

- SMTP through Resend works.
- SPF, DKIM and DMARC pass on direct Gmail delivery.
- Sign in with Apple works.
- **Apple Private Email Relay delivers end to end.**

The one failure was a **forwarded** message classified as spam by Gmail.

No single cause is proven. The link whose domain differed from the sender and the remote image that did not load are
two known negative signals, and both are removed by this change. Removing them does not guarantee inbox placement.

| Item | Finding | Next step |
|---|---|---|
| Resend tracking | unverified (H9) | Off for authentication mail |
| Root SPF | `brokerwallet.ae` has no SPF record | An independent DNS review item; it needs an approved inventory of every legitimate sender first; one merged record |
| DMARC | `p=none`, no `rua=` | Authentication is evaluated, but there is no enforcement and no aggregate reporting. Add `rua=` first, as its own approved step |
| Root MX | registrar default | `verify@` likely cannot receive (H10); a decision, not a passing change |

SPF, MX and DMARC are not modified without that approved inventory.

---

## 13. Tests and regression (2026-12-10)

| Suite | Result |
|---|---|
| `test/auth/email_otp_test.dart` (repository against the real SDK and a mock HTTP server: types, binding, read-back, recovery latch, reauthentication parity) | **55 pass** |
| `test/auth/email_code_entry_test.dart` (shared entry: digits, attempts, expiry, resend gap, Arabic RTL, 8-digit length, password-step view model) | **21 pass** |
| `test/auth/email_code_screens_test.dart` (email change current-first and new-first, refused code, link-only sheet, Arabic RTL, reset by code, password step on screen) | **8 pass** |
| `test/auth/email_templates_guards_test.dart` (templates, stages, inventory, subjects, expiry wording, assets, 404, headers, manifest) | **23 pass** |
| `test/integration_local/email_otp_local_stack_test.dart` (real GoTrue and Mailpit) | **12 skipped**: no local stack (section 9) |
| `test/auth`, `test/account`, `test/services/app_access_policy_test.dart`, `test/lists/list_refresh_test.dart`, rerun after the fixes | **1,087 pass** |
| Full suite, `flutter test` | **9,069 pass, 13 skipped, 11 failed**, classified below |
| `flutter analyze` | 67 `info`, the baseline; the changed files are clean |

**The 11 failures:**

- **1 caused by this change, fixed.** A source guard forbids `error is AuthException &&` in the repository. The new
  code-path error mapping was rewritten without it, and the guard passes.
- **2 flaky, unrelated.** `test/lists/list_refresh_test.dart`: Windows refused to delete a temp folder ("being used by
  another process") under the parallel run. The test passes in isolation.
- **8 pre-existing, unrelated.**
  - 7 in `test/forms/unsaved_form_guard_test.dart` and 1 in `test/quotation/quotation_legacy_removal_test.dart` (the
    quotation scan finds the JSON key `'quotationId'`, which has no message).
  - All 8 fail identically on an exported copy of the committed `73117cb`, without this change. They were
    introduced by `73ac27e` (unsaved-form drafts).
  - Their import closures contain no file this branch changed.
  - Recorded as a separate follow-up; not fixed here.

**Protections confirmed intact by the suites above:**

- Google and Apple sign-in, Hide My Email included;
- account deletion;
- phone authentication and the phone OTP field (unchanged behaviour, with the new switch off);
- FCM notifications;
- subscription protections;
- the release-signing guards.

**No test here proves delivery, real devices or hosted behaviour.**

---

## 14. Cross-branch integration readiness (no merge performed)

| | |
|---|---|
| This branch | `feature/corporate-email-otp-branding`, from `81f59da` |
| The other branch | `chore/remove-legacy-firebase-backend` (`47e3cf1`, `b91d113`), from `81f59da` |
| Overlapping files | `docs/CURRENT_CHECKPOINT.md` and `docs/README.md` only: text conflicts, resolved by keeping both sections |
| No overlap | No source, test, pubspec or platform file is changed by both |
| `pubspec.yaml` / `pubspec.lock` | Changed only by the Firebase branch (it removes `cloud_firestore`); this branch adds no package |
| Generated plugin registrants | Committed copies on **both** branches still list `cloud_firestore`, and the macOS one lacks `firebase_messaging` and `sign_in_with_apple`. They are stale generated files. `flutter pub get` regenerates them from the lockfile, so an integrated build registers the right plugins. |

**Integration check, when authorized:**

1. Merge both branches.
2. Run `flutter pub get`.
3. Confirm that the regenerated registrants have no `cloud_firestore` and do have `firebase_core`,
   `firebase_messaging`, `google_sign_in` and `sign_in_with_apple`.
4. Commit the regenerated registrants as their own chore commit, never inside a feature commit.
5. Run the full suite and analyzer.

Five stashes and all other branches were left untouched.
