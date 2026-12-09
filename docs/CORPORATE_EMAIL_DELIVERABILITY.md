# Corporate email deliverability, security and branding — preflight

Task: **Corporate Email Deliverability, Security & Branding.** Tracked on its own; it shares no file with the Android
signing task, the legacy Firebase cleanup, subscriptions or payments.

> **Decided.** The owner approved Option B on 2026-12-09: official Supabase email OTP, no paid
> Custom Domain. What was built from this preflight, and the hosted steps still awaiting approval,
> are in `docs/CORPORATE_EMAIL_OTP_IMPLEMENTATION.md`. This file stays as the evidence: the live
> readings and the reasoning behind the choice.

Status, 2026-12-09: **READ-ONLY PREFLIGHT. Nothing was changed.** No Supabase setting, no Cloudflare DNS record, no
Resend configuration, no Apple Developer setting, no credential, no deployment. Every statement below is marked
**VERIFIED** (read in this checkout, or read live over DNS and HTTPS in this session) or **UNVERIFIED (owner console)**.
No OTP, recovery link, token hash, API key or user address appears in this document.

Approved architecture, unchanged: Supabase is auth and backend; Resend carries transactional auth email; Cloudflare
provides DNS, Workers, R2 and web hosting; Firebase is push only; Apple provides Sign in with Apple and APNs.

---

## 1. Inventory of the current implementation

### 1.1 Where the auth emails come from

| Thing | State |
|---|---|
| Email templates | **Hosted only.** There is no `supabase/templates/` directory and no `[auth.email.template.*]` block in `supabase/config.toml` — every template lives in the Supabase dashboard and is not under version control (VERIFIED) |
| `supabase/config.toml` | The **stock CLI default**: `site_url = "http://127.0.0.1:3000"`, `additional_redirect_urls = ["https://127.0.0.1:3000"]`, `enable_confirmations = false`, `otp_length = 6`, `otp_expiry = 3600`, SMTP block commented out. It does **not** describe the hosted project (VERIFIED) |
| SMTP | Supabase custom SMTP through Resend, sender `verify@brokerwallet.ae`. Owner-tested 2026-12-09: PASS |
| Templates in Git | Possible but not done: `[auth.email.template.<type>]` with `content_path` is the documented mechanism |

> **Hazard, VERIFIED.** `supabase config push` from this repository would overwrite the hosted project's auth
> configuration with those local defaults — Site URL `http://127.0.0.1:3000`, confirmations off, the local redirect
> allowlist. **It must never be run against the linked production project** until `config.toml` has been made to
> describe production deliberately. This is a one-command way to break every auth email and every OAuth return.

### 1.2 The flows that send mail

All of them are driven from `lib/src/repositories/supabase_auth_repository.dart` (VERIFIED):

| Flow | Call | Redirect it asks for |
|---|---|---|
| Sign-up confirmation | `signUp(emailRedirectTo:)` — line 610 | `SupabaseConfig.authCallbackUri` |
| Resend sign-up confirmation | `resend(type: OtpType.signup)` — line 1029 | same |
| Password recovery | `resetPasswordForEmail(redirectTo:)` — line 1119 | `SupabaseConfig.passwordRecoveryCallbackUri` |
| Email change (both addresses, `double_confirm_changes`) | `updateUser(emailRedirectTo:)` — lines 1424, 1578 | `authCallbackUri` |
| Resend email change | `resend(type: OtpType.emailChange)` — line 1474 | `authCallbackUri` |
| Google / Apple OAuth return | `signInWithOAuth(redirectTo:)` — line 810 | the web app's own origin |
| Phone / WhatsApp codes | `verifyOTP(type: OtpType.sms)` — line 1967 | no link at all |

Reauthentication: the 02D account-deletion work verifies recent reauthentication server-side; it does not send mail of
its own. There is **no** security-notification email (password changed, new sign-in) configured.

### 1.3 Callbacks, deep links and allowlists

| Thing | State |
|---|---|
| App callbacks | `brokerwallet://auth/callback` and `brokerwallet://auth/reset-password` — **custom scheme, not https** (VERIFIED, `lib/src/config/supabase_config.dart`) |
| Android | one intent filter, `scheme="brokerwallet" host="auth"`, **no `autoVerify`** (VERIFIED, `AndroidManifest.xml`) |
| iOS | `CFBundleURLSchemes` holds `brokerwallet` and the Google reversed-client scheme (VERIFIED, `Info.plist`) |
| App Links / Universal Links | **None.** No `assetlinks.json` and no `apple-app-site-association` in the repository, and none served by `app.brokerwallet.ae` (VERIFIED both ways) |
| Hosted redirect allowlist | `brokerwallet://auth/callback`, `brokerwallet://auth/reset-password`, `http://localhost:5000/auth/google-callback` (recorded in `docs/AUTH_BUILD_CONFIGURATION.md`; owner-applied, not read back by an agent) |
| Production web return address | **Missing** from the allowlist, so a deployed web Google sign-in lands on the Site URL instead |
| Site URL | **UNVERIFIED (owner console)** |
| Flow type | PKCE for OAuth (the SDK default); the email flows are GoTrue verify links |
| Email OTP (a code instead of a link) | **Not implemented.** `verifyOTP` is used only with `OtpType.sms`. The code-entry UI already exists and is device-verified for phone: `lib/src/views/Widgets/otp_code_field.dart`, `phone_otp_view.dart`, `phone_otp_viewmodel.dart` |

### 1.4 Web and asset hosting (live, VERIFIED this session)

| Host | What it is |
|---|---|
| `app.brokerwallet.ae` | Cloudflare-fronted Flutter **web build, version 1.0.0+1** (`/version.json`). Serves real files correctly (`/favicon.png` -> 200 `image/png`, 1,995 bytes) |
| `www.brokerwallet.ae` | resolves (Cloudflare) |
| `media-api.brokerwallet.ae` | the R2 media Worker, same Cloudflare front |
| `assets.brokerwallet.ae` | **does not resolve** |
| `api.brokerwallet.ae` | **does not resolve** (so no Supabase custom domain exists yet) |

> **The trap that broke the logo exists on `app.brokerwallet.ae` too (VERIFIED).** A missing path there answers
> **`200` with `text/html`**, not `404`: `/does-not-exist-xyz.png` -> `200 text/html`, `/some/missing/route` ->
> `200 text/html`. Any wrong asset path would therefore fail **silently**, exactly as it does today on
> `nmodigital.com`. Brand assets must be served from somewhere that returns a real `404`.

### 1.5 Brand assets in the repository

| Asset | Facts (VERIFIED) |
|---|---|
| `assets/images/app-logo.png` | 1024x1024, 8-bit, colour type 6 (RGBA) — **has an alpha channel**, 114,396 bytes |
| `assets/icons/app-logo.svg` | light variant, gradient `#01322A` -> `#02957D` |
| `assets/icons/app-logo-dark.svg` | genuinely different: gradient `#02957D` -> `#4CC3AE` |
| `lib/src/widgets/brand_splash/brand_logo_data.dart` | generated vector paths, viewBox 1024, used for the splash |
| `app_icon_master.svg` | named as the master in that generated file but **not tracked in this repository** |

Resend click/open tracking configuration: **UNVERIFIED (owner console).**

---

## 2. The two Resend warnings — verified causes

### 2.1 "Ensure link URLs match sending domain" — CONFIRMED, and it is the most likely spam signal

The mail is sent **From `verify@brokerwallet.ae`**, but every link in it is a GoTrue verify URL on the Supabase project
host: `https://rbvcnvqpdqrhywcgxkne.supabase.co/auth/v1/verify?...&redirect_to=brokerwallet://auth/...`
(VERIFIED: the app passes only `emailRedirectTo` / `redirectTo`; the link itself is built by GoTrue from the project
URL, and `SupabaseConfig.url` defaults to `https://rbvcnvqpdqrhywcgxkne.supabase.co`).

A message whose visible sender is one organization's domain and whose only call-to-action points at an unrelated
third-party host is the shape of a phishing mail. That is what filters weigh, and it is the one warning here with a
direct line to the Gmail "Spam" result.

### 2.2 "Host images on the sending domain" — CONFIRMED, and the image is also simply missing (see section 3)

The template loads its logo from `nmodigital.com`, a different domain from both the sender and the app.

---

## 3. The broken logo — root cause, VERIFIED

The URL in the template is
`https://nmodigital.com/wp-content/uploads/2026/12/broker-wallet-logo.png`.

Fetched read-only in this session:

- Status **`200 OK`** — not 404.
- **`Content-Type: text/html; charset=utf-8`** — not an image.
- The body is the **NMO Digital home page**: `<!doctype html>` with
  `<title>NMO Digital — Software Engineering, Applied AI & Digital Growth</title>`.
- `x-content-type-options: nosniff` is set, so no client may re-interpret those bytes as an image even if it wanted to.
- The markup is a hand-built site with Google-Fonts preconnects and no WordPress output, while the URL is a
  **WordPress uploads path**.

**Conclusion.** The file does not exist at that path. The site appears to have been rebuilt without WordPress, so
`/wp-content/uploads/...` no longer resolves to anything, and the site's catch-all answers every unknown path with its
home page at `200`. Resend Preview and Gmail both request an image, receive an HTML page, and draw a broken image.
Because the status is `200`, nothing anywhere reports an error — which is why this went unnoticed.

It is **not** a Resend problem, not a Gmail problem and not an image-blocking problem.

---

## 4. Email authentication and DNS — read live, VERIFIED

| Record | Value |
|---|---|
| `brokerwallet.ae` TXT | `google-site-verification=...` only — **no SPF record** |
| `resend._domainkey.brokerwallet.ae` | **present** (RSA public key) — Resend signs DKIM as `d=brokerwallet.ae` |
| `rsend.brokerwallet.ae` TXT | `v=spf1 include:amazonses.com ~all` |
| `send.brokerwallet.ae` TXT | `v=spf1 ip4:52.3.252.119 ip4:44.222.39.36 ip4:199.249.231.0/24 ~all` |
| `_dmarc.brokerwallet.ae` TXT | `v=DMARC1; p=none;` — **no `rua=`, so no aggregate reports are collected at all** |
| `_dmarc.rsend.brokerwallet.ae` | none (inherits the organizational policy) |
| `brokerwallet.ae` MX | `dallah.tasjeel.ae` — the registrar's default, **not a mailbox provider** |

### What this actually means

**The setup is better than it looks, and the root SPF matters for a different reason than expected.** DKIM is
published at the **root**, so Resend signs with `d=brokerwallet.ae`, which aligns **strictly** with the From address.
DMARC therefore passes on DKIM alone — and DKIM is what survives Apple's Private Email Relay, because forwarding
rewrites the envelope sender and breaks SPF for the original domain by design. This is consistent with the owner's
results: SPF, DKIM and DMARC all PASS in direct Gmail delivery, and the forwarded message was still delivered.

So the missing root SPF is **not** why Gmail flagged the forwarded copy. Its real consequences are:

1. **Apple Developer shows `verify@brokerwallet.ae` as SPF-unverified** — Apple checks SPF for the sender domain
   itself, and the root has none. The two sending subdomains pass because they carry SPF.
2. It removes one positive signal for receivers that evaluate the header-From domain.

**`p=none` with no `rua=` means DMARC is doing nothing at all** — not even monitoring. Nobody is receiving reports, so
there is no data on which to base enforcement later.

**The root MX points at the registrar's default**, which means `verify@brokerwallet.ae` very likely cannot *receive*
mail: a user who replies, or any mailbox that bounces, goes nowhere. Some filters also treat a From address on a domain
with no real inbound mail less favourably.

### Why Gmail classified the forwarded copy as Spam — ranked, and honestly labelled

No single cause can be proven from outside Gmail. The list below is ordered by how directly each item was observed,
**not** by proven effect on placement.

> **Correction, 2026-12-10.** Item 4 is withdrawn. Resend Deliverability Insights showed the "Include plain text
> version" check **passing**. A plain-text part can be added by the provider after GoTrue hands over the HTML, so it
> is judged only from a received message's raw MIME source, never from the template. Nothing here proves that the
> link-domain mismatch was the sole or the strongest cause.

1. **The link domain does not match the sender domain** (section 2.1) — VERIFIED, and the classic phishing shape.
2. **The logo is a broken remote image** (section 3) — VERIFIED; a failing remote fetch in an otherwise sparse HTML
   body is a negative signal.
3. **Click/open tracking, if it is on**, rewrites the links to a *third* domain — **UNVERIFIED (owner console)**.
4. ~~No `text/plain` alternative.~~ **Withdrawn (2026-12-10)**: Resend's own check passed; see the correction above.
5. **Forwarding plus a brand-new sending domain.** The message reaches Gmail from Apple's relay IPs with no history
   between that Gmail account and `brokerwallet.ae`; reputation is near zero either way.
6. **Missing root SPF**, as a lost positive signal (not a failure).

**Resolving the two Resend warnings will not guarantee inbox placement.** It removes two known negative signals
under our control; reputation builds only with volume and time.

---

## 5. The two solutions, compared

### Option A — official Supabase Custom Domain, `api.brokerwallet.ae`

Every GoTrue URL, email links included, becomes `https://api.brokerwallet.ae/auth/v1/...`, so the link domain matches
the sender domain.

| Dimension | Assessment |
|---|---|
| Security | **No new attack surface.** GoTrue still mints and validates every token; no proxy, no redirect service, no second auth backend. The custom domain is Supabase's own documented feature |
| Google / Apple dependencies | Google's **Web** OAuth client must gain `https://api.brokerwallet.ae/auth/v1/callback` as an authorized redirect URI. Native Google and native Apple sign-in send ID tokens directly and are unaffected. Supabase's Google "Client IDs" list is unchanged |
| OAuth callbacks | The app's own return addresses do not change: the custom scheme stays, and the web return stays on the app origin |
| Flutter integration | One `--dart-define`: `SUPABASE_URL=https://api.brokerwallet.ae`. The publishable key is unchanged |
| **Code that breaks (VERIFIED)** | `SupabaseConfig.publicReleaseProblem` refuses to start a public build unless `SUPABASE_URL` **contains** `rbvcnvqpdqrhywcgxkne` (`supabase_config.dart:167`), and `isStagingBackend` uses the same test (line 153). Changing the URL **breaks the public-release gate**. It must be widened deliberately — pinned to the exact custom host *or* the project ref, never loosened to accept anything |
| PKCE | Unaffected: same GoTrue, same code exchange |
| Scanner / prefetch protection | **No improvement.** It is still a one-time link in an email; a scanner that fetches it can still consume it |
| Token expiry / replay | Unchanged — GoTrue's own single-use verify tokens |
| Open redirect | No change: `redirect_to` is still validated against the hosted allowlist |
| Logging / leakage | No change; nothing new logs a token |
| Cost | **Paid Supabase add-on** (a monthly per-project charge) |
| Complexity | Low: one DNS record set, one dashboard step, one dart-define, one gate fix, one Google client update |
| Migration / rollback | Add the domain, verify it, update Google, rebuild with the new URL. Rollback: point `SUPABASE_URL` back at the project host and rebuild; the project host keeps working throughout, so both are live at once and rollback is immediate |

### Option B — email codes instead of links, no paid add-on

Switch the email templates from `{{ .ConfirmationURL }}` to `{{ .Token }}` and verify with
`verifyOTP(type: signup | recovery | emailChange)`. **There is then no URL in the email at all.**

| Dimension | Assessment |
|---|---|
| Security | **Better than either link flow.** A code cannot be clicked by a scanner, cannot be prefetched, cannot be forwarded into a redirect, and carries no `redirect_to` — the open-redirect surface disappears instead of being revalidated. It is the same mechanism already device-verified for phone |
| Google / Apple dependencies | **None.** OAuth is untouched |
| OAuth callbacks | Unchanged |
| Flutter integration | Reuses `otp_code_field.dart` and the `phone_otp_view` pattern; new repository paths for the email OTP types. More app work than Option A |
| PKCE | Unaffected. OTP verification is a token exchange, not a PKCE flow; the OAuth PKCE flows stay as they are |
| Scanner / prefetch protection | **Solved**, not mitigated |
| Token expiry / replay | GoTrue settings: `otp_length`, `otp_expiry`, and the per-hour email rate limit. Replay is GoTrue's single-use token |
| Open redirect | **Eliminated** for these flows |
| Logging / leakage | A code must never be logged. The project's existing masking rules already cover this class |
| Email change | `double_confirm_changes = true` means **both** addresses must be confirmed; each needs its own code path and its own UI step |
| Cost | **Zero** |
| Complexity | Medium: hosted template edits plus app work, with the link flow kept as a fallback during migration |
| Migration / rollback | Per flow, one at a time. Rollback is a template edit back to `{{ .ConfirmationURL }}`; the app keeps the link handler, so both work during the transition |

### Recommendation

**Take Option B as the destination and Option A only if the owner wants the branded host for its own sake.**

Option B removes the cause rather than relabelling it: with no link in the mail, the Resend warning cannot apply, the
phishing shape is gone, and email scanners can no longer burn a one-time link. It costs nothing, needs no change to
Google or Apple, and reuses a code-entry flow that is already verified on real devices.

Option A is a clean, officially supported change and the only one that also brands the OAuth and REST endpoints — but
it is paid, it keeps the clickable one-time link, and it requires a careful fix to the public-release gate.

**They are not exclusive**, and the ordering matters: **fix the logo and the tracking first** (section 6, phase 1).
That is free, needs no decision, and removes one of the two verified signals on its own.

---

## 6. What has to change — exact files and settings

### Phase 1 — free, no architecture decision (recommended first)

| What | Where | Kind |
|---|---|---|
| Serve the logo from a host that returns a real 404 | a new `assets.brokerwallet.ae` (Cloudflare Pages or an R2 public bucket), **separate from private user media and from the protected R2 buckets** | hosted |
| Point the template's `<img>` at that URL | Supabase dashboard templates | hosted |
| Export the logo for email: **flattened on an opaque background**, PNG, around 480 px wide at 2x | from `assets/icons/app-logo.svg` (light) and `app-logo-dark.svg` | repo + asset |
| Turn **click and open tracking off** for auth email | Resend dashboard | hosted |
| ~~Add a `text/plain` alternative to every auth template~~ **Withdrawn (2026-12-10)**: Resend's plain-text check passed; verify from raw MIME only | n/a | n/a |
| Add `rua=` to `_dmarc.brokerwallet.ae` so reports start arriving | Cloudflare DNS | hosted |
| Add an SPF record at the **root** so Apple can verify `verify@brokerwallet.ae` | Cloudflare DNS — **one record only**, no duplicate SPF, no hard-coded IPs, no arbitrary includes | hosted |

### Phase 2 — the chosen option

**If Option B:** hosted template changes (`{{ .Token }}`), then app work in
`lib/src/repositories/supabase_auth_repository.dart`, the view models under `lib/src/viewmodels/Signup-Login/`, and a
reuse of `otp_code_field.dart`; new tests beside `test/auth/`.

**If Option A:** Cloudflare DNS for `api.brokerwallet.ae`, the Supabase add-on, the Google Web client's redirect URIs,
`SUPABASE_URL` in the build commands and `docs/AUTH_BUILD_CONFIGURATION.md`, and a deliberate fix to
`SupabaseConfig.publicReleaseProblem` and `isStagingBackend` (`lib/src/config/supabase_config.dart:144-170`).

### Phase 3 — hardening, independent of the choice

Bring the templates into Git under `supabase/templates/` with `[auth.email.template.*]` in `config.toml` — **only
after `config.toml` has been made to describe production**, because of the hazard in section 1.1. Bilingual
Arabic/English templates, one standard for all auth and security mail, reusing the existing palette
(`#01322A`, `#02957D`, `#4CC3AE`) and changing the design no more than necessary. Add `app_icon_master.svg` to the
repository. Then App Links / Universal Links, which would also let the app open https auth links directly.

---

## 7. Security and compatibility risks

1. **`supabase config push`** would overwrite hosted auth config with local defaults (section 1.1). Highest risk here.
2. **The public-release gate** breaks under Option A if `SUPABASE_URL` changes and the gate is not fixed first; fixing
   it carelessly (a loose match) would weaken a real protection.
3. **An SPA catch-all hiding a 404.** Hosting assets anywhere that answers `200 text/html` for a missing path
   reproduces today's bug invisibly. The acceptance test is explicit below.
4. **A second SPF record** at the root would invalidate SPF for the whole domain. Exactly one, merged.
5. **Changing the sending address** would require re-registering the source with Apple and would reset whatever
   reputation exists. Not proposed.
6. **Turning DMARC up to `quarantine` or `reject`** before `rua=` reports have been read could silently drop real
   mail — including Apple relay traffic. Enforcement comes after monitoring, not before.
7. **Codes in logs.** Option B must never log a code or a token hash.
8. **Keeping the link handler** during an Option B migration is required, not optional: links already in inboxes must
   keep working.
9. **No App Links** means https auth links cannot open the app today; that is why the custom scheme must stay whatever
   else changes.

---

## 8. Testing and acceptance criteria

**Assets.** `curl -I` on the new logo URL returns `200` **and** `Content-Type: image/png`; a deliberately wrong path
on the same host returns a real **`404`** (this is the check that would have caught the current bug); the logo renders
in Resend Preview, Gmail light and dark, Outlook, iCloud mail and Apple Mail.

**Deliverability.** A fresh send to each of Gmail, Outlook, iCloud and an Apple private relay address lands in the
inbox; headers show `spf=pass`, `dkim=pass` with `d=brokerwallet.ae`, and `dmarc=pass`; the forwarded relay copy is
**not** marked spam. DMARC aggregate reports arrive at the `rua=` address.

**Auth, unchanged behaviour.** Sign-up confirmation, password recovery, email change on both addresses,
reauthentication, Google (Android, iOS, web), Apple with Share and Hide My Email, phone and WhatsApp codes, and
account deletion for every sign-in method all still pass — on real devices, not only in tests.

**Option B specifically.** A correct code verifies once and only once; a wrong code, an expired code and a replayed
code each fail closed with the right message in Arabic and English; the rate limit holds; no code appears in any log.

---

## 9. Costs, owner actions, blockers

**Cost.** Phase 1 and Option B: **nothing**. Option A: a paid Supabase add-on, monthly, per project. A Cloudflare
Pages project or a public R2 bucket for assets: within the existing plan.

**Needs the owner at a console (read-only first).**

1. Resend: whether click and open tracking are on for the auth emails.
2. Supabase: the Site URL, and the current redirect allowlist read back.
3. Supabase: the live text of each auth email template.
4. Apple Developer: the registered email sources, and what Apple reports after a root SPF record exists.
5. Whether `verify@brokerwallet.ae` can receive mail at all, given the registrar MX.
6. Which logo file is the official one, and where the corporate site's assets are managed now that
   `nmodigital.com` is no longer WordPress.

**Blockers.** The Option A / Option B decision is the owner's. Everything in phase 1 can proceed without it.

---

## 10. What this preflight did not do

No hosted change, no DNS change, no deployment, no credential touched, no paid service activated. Nothing in the
Android signing task, the legacy Firebase cleanup, subscriptions or payments was read for this or modified by it. The
uncommitted work on `chore/remove-legacy-firebase-backend` and all five stashes are untouched.
