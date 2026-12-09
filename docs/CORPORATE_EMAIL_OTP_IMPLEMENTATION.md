# Corporate email OTP, branding and deliverability — implementation

Status: **built locally, nothing hosted changed.** Branch
`feature/corporate-email-otp-branding`, cut from `81f59da`.

The preflight that led here, with the live DNS readings and the evidence for
each finding, is `docs/CORPORATE_EMAIL_DELIVERABILITY.md`. The owner approved
Option B on 2026-12-09: official Supabase email OTP, no paid Custom Domain
add-on, brand assets on company-owned Cloudflare infrastructure.

`api.brokerwallet.ae` (the paid Supabase Custom Domain) stays recorded as an
optional future improvement. It is the only way to put the project's own name
on the OAuth and REST endpoints, and it is not needed for email.

---

## 1. What the code does now

### The emailed code

`EmailOtpCapability` on `AuthRepository`, implemented by
`SupabaseAuthRepository`. A separate capability, like `PasswordCapability`, so
no other implementation of `AuthRepository` had to change.

| Operation | Official Supabase call | Verification type |
|---|---|---|
| Sign-up confirmation | `resend` then `verifyOTP` | `signup` |
| Resend a confirmation | `resend` | `signup` |
| Password recovery | `resetPasswordForEmail` then `verifyOTP` | `recovery` |
| Secure email change, old address | `resend` then `verifyOTP` | `email_change` |
| Secure email change, new address | `resend` then `verifyOTP` | `email_change` |
| Add an email to a provider-only account | `resend` then `verifyOTP` | `email_change` |
| Reauthentication before a password change | `reauthenticate` then `updateUser(nonce:)` | GoTrue nonce |

Nothing generates a code, stores one, compares one or keeps a verification
table. GoTrue decides; this code asks and reports. There is no second
authentication backend and no redirect service.

**Reauthentication is Supabase's own mechanism**, not a second recovery mail:
`auth.reauthenticate()` emails a nonce, and the new password is set with
`updateUser(UserAttributes(password:, nonce:))`. That satisfies
`secure_password_change` by an officially supported means instead of weakening
`REQUIRE_CURRENT_PASSWORD`.

### Code length and expiry are mirrored, never assumed

`SupabaseConfig.emailOtpLength`, `emailOtpExpirySeconds` and
`emailOtpResendCooldownSeconds` are `--dart-define` values that **describe**
the hosted project. They do not configure it. The defaults are Supabase's own
documented defaults (6 digits, 3600 s) and the repository's local
`supabase/config.toml` agrees — but **the hosted values have not been read**,
and reading them is an owner action (§7). `EmailOtpSettings
.assertMirrorsHostedSettings` rejects a configuration GoTrue could not have
(length outside 6–10, a non-positive or over-a-day expiry, a resend gap longer
than the expiry).

The shared `OtpCodeField` now takes a `length` instead of hard-coding six, so
an 8- or 10-digit hosted setting draws the right number of boxes. Phone flows
pass nothing and keep six. All 98 existing phone-OTP widget tests still pass.

### What a user types

`normalizeEmailOtpCode` turns what was typed into what GoTrue will accept:

- **Arabic-Indic digits become ASCII** (`U+0660–0669` and `U+06F0–06F9`). An
  Arabic keyboard produces them, and GoTrue would reject them as a wrong code
  — spending one of the account's attempts on a code the user typed correctly.
- Spaces, bidirectional marks and the sentence around a pasted code are
  dropped.
- A paste that is longer than the code is **refused, not truncated**.
  Submitting the first six of twelve digits would spend an attempt on a value
  the user never meant to send.

### Security controls

| Control | How it is kept |
|---|---|
| Account enumeration | A wrong code, an expired code and a code for an address with no account are **one answer**: `otpInvalidOrExpired`. `user_not_found` is mapped there deliberately — it is the one GoTrue reply that would otherwise confirm an address is registered. |
| No provider text leaks | `AuthFailure.fromSupabaseEmailOtp` carries the code only. The message is a fixed internal string and the exception is not attached, so no provider text and no code value can reach a screen or a log. |
| Rate limits | Reported as `tooManyRequests` so the user can be told to wait. GoTrue's own limits are untouched; the client adds a resend cooldown and an attempt budget on top. |
| Replay | A refused code is remembered for the screen and cannot be resubmitted; an accepted one closes the budget so a late second submission cannot start another verification. |
| Resend abuse | A resend restarts the expiry clock and forgets old refusals, but **never refills the attempt budget**. |
| Wasted attempts | A code of the wrong length never reaches the server. |
| Session binding | `changePasswordWithEmailCode` checks the account before and after and raises `accountChanged` if it moved — the same check `changePassword` already made. |
| Recovery gate | `verifyOTP(recovery)` raises `AuthChangeEvent.passwordRecovery`, so the existing recovery quarantine and the reset screen it guards work unchanged. |
| Google / Apple | Untouched, Hide My Email included. No provider, scope, client id or nonce handling was modified. |
| Account deletion | Untouched. |
| Release gates | `BW_PUBLIC_RELEASE`, `SUBSCRIPTION_BACKEND` and `publicReleaseProblem` are unchanged. Option B needs no change to `SUPABASE_URL`, which is exactly why it does not break them. |

### The flag

`EMAIL_OTP_ENABLED` is **off** in the repository. With the hosted templates
still sending a link there is no code in the message to type, so a build that
asked for one would show an empty box. Turning it on is a `--dart-define`, and
turning it back off is a rebuild with no migration.

---

## 2. The email templates

Version-controlled, bilingual, in `supabase/templates/`:

| File | Sent when |
|---|---|
| `confirm_signup.html` | A new account confirms its address |
| `recovery.html` | Password recovery |
| `email_change.html` | Either side of a secure email change |
| `reauthentication.html` | Before a password change |
| `password_changed_notification.html` | **Optional, off.** See §6 |

GoTrue also offers `invite` and `magic_link` templates. Neither is applicable
here: the app never invites anyone and never signs anyone in with a magic
link, so leaving them at Supabase defaults is correct - writing branded
versions would only suggest flows this product does not have.

Each one: one `{{ .Token }}`, Arabic first (RTL) then English (LTR), the
approved logo, and **no link of any kind**. No `ConfirmationURL`, no
`TokenHash`, no `href`, no script, no stylesheet, no web font, no tracking
pixel, and no email address in the file. `test/auth/email_templates_guards_test.dart`
holds all of that as a rule.

Removing the link is what removes the causes, rather than renaming them:

- Resend's "match the link domain to the sending domain" warning cannot apply
  to a message with no link.
- The phishing shape — a message from `brokerwallet.ae` whose button points at
  `rbvcnvqpdqrhywcgxkne.supabase.co` — is gone.
- A mail scanner that follows links can no longer spend a one-time link before
  the user opens the message.

They are wired into `supabase/config.toml` so `supabase start` uses them, which
is how the flow is exercised end to end against Inbucket before anything
hosted is touched.

> **`supabase config push` must never be run against production.** It would
> overwrite the hosted auth settings with this file's local defaults —
> `site_url = http://127.0.0.1:3000`, confirmations off — and break every
> authentication email and every OAuth return at once. A warning block now
> sits at the top of the `[auth]` section, and a guard test fails if it is
> removed.

### The validity line is coupled to the hosted expiry

GoTrue has no template variable for the expiry, so "valid for 60 minutes" is
written into the templates. It matches `otp_expiry = 3600`. **If the hosted
expiry is not 3600, the templates and `BW_EMAIL_OTP_EXPIRY_SECONDS` must both
be corrected.**

---

## 3. The logo, and why it was broken

The old URL returns **HTTP 200 with `Content-Type: text/html`** — the NMO
Digital home page, not an image, with `nosniff` set so no client could treat
it as one. The site was rebuilt without WordPress, `/wp-content/uploads/`
went with it, and the single-page catch-all answers every unknown path with
the home page at 200. Nothing ever reported an error.

**`app.brokerwallet.ae` has the same trap**: `/does-not-exist-xyz.png` returns
`200 text/html`. Hosting the logo there would work only until the file moved,
and then fail silently in exactly the same way.

### Recommendation: a dedicated `assets.brokerwallet.ae` Cloudflare Pages project

Of the owner's two options, the dedicated project is the one that satisfies
every acceptance check, including the one `app.` fails:

- **A missing file returns a real 404**, because there is no single-page
  fallback. That is the check that would have caught the original breakage.
- An app web rebuild can never remove a logo that emails in people's inboxes
  still point at.
- Public brand art stays off the host that serves the app, and nowhere near
  the private R2 bucket or any signed URL.
- Cloudflare Pages on the account that already holds the zone: **no new
  provider, no recurring cost**.

The deployable folder is `brand-assets/` — `index.html`, `_headers`,
`brand/broker-wallet-logo.png` (transparent, general use) and
`brand/broker-wallet-logo-email.png` (**the one the templates use**).

### Why the email export is opaque

Tested, not assumed. The approved mark was composited on `#ffffff`, `#1a1a1a`
and Outlook's `#27292c` and looked at. On white it reads perfectly. On a dark
background its darker half — the right roof slope and the wallet's lower
contour — sinks into the background and the shape breaks up. A mail client's
background is not ours to choose, so the email export carries the light plate
(`#F4F7F6`) the app itself puts behind the mark, and reads identically in a
light and a dark client. The transparent file stays for every other use.

Both are produced by `dart run tool/brand_email_logo.dart`, which only
resizes: no recolouring, no cropping, no new artwork.

---

## 4. Migration and rollback

### There are no installed versions at risk

Broker Wallet has **no public release**: `BW_PUBLIC_RELEASE` is off, nothing
has shipped to either store, and the only installs are the owner's own test
devices. So "compatibility with existing installed application versions" is
the owner's two handsets, not a user base — which is what makes a staged
switch cheap. **If that changes before the switch, the order below becomes
mandatory rather than merely correct.**

The risk is real all the same: a build that does not know about codes can do
nothing with a message that contains only a code. **The hosted templates must
not change before the app that reads them is installed.**

### Order

1. **Local only.** `supabase start`, templates from this branch, flag on. Walk
   every flow against Inbucket. Nothing hosted is touched.
2. **Read the hosted settings** (§7) and correct `BW_EMAIL_OTP_LENGTH`,
   `BW_EMAIL_OTP_EXPIRY_SECONDS` and the templates' validity line to match.
3. **Install a build with `EMAIL_OTP_ENABLED=true` on both test devices**, still
   against the current hosted templates. The link flow is unchanged and still
   works, so this step cannot break anything: it only proves the build runs.
4. **Switch one hosted template**, starting with `reauthentication` — the
   lowest-traffic flow, reached only from an explicit password change. Verify
   on a real device, in Gmail and in iCloud.
5. **Then `recovery`, then `email_change`, then `confirmation`**, one at a
   time, each verified before the next.
6. **Re-check Resend Insights.** The link-domain warning should be gone
   because there is no link. The image warning should be gone because the logo
   is on the sending domain's own asset host.

### Rollback

Each step reverses on its own, and none of them has a migration:

| Step | Undo |
|---|---|
| A hosted template | Paste the previous template back. The old template is captured in §7's first owner action before anything is replaced. |
| The app build | Rebuild without `EMAIL_OTP_ENABLED`. The link handlers were never removed, so a link already in an inbox still works. |
| The asset host | The templates are the only thing pointing at it. Reverting a template reverts the dependency. |
| DNS | A single `assets` record, added only in §7, removable in one action. |

**Nothing in this change is one-way.** There is no data migration, no schema
change, no token format change and no stored state that a rollback would
strand.

---

## 5. Deliverability — separate review items

Confirmed by the owner's own tests on 2026-12-09, and not re-investigated:
custom SMTP through Resend works, SPF, DKIM and DMARC all pass on direct
Gmail delivery, Sign in with Apple works, and **Apple Private Email Relay
delivers end to end**. The one failure was Gmail classifying a *forwarded*
message as spam.

No single cause can be proven from outside Gmail. What this change removes is
the two strongest signals that were under our control — the link whose domain
disagreed with the sender, and a remote image that did not load. **Resolving
Resend's warnings does not guarantee inbox placement**; it removes known
negatives.

The rest are independent items, deliberately not bundled into this change:

| Item | Finding | Action |
|---|---|---|
| Resend click/open tracking | **Not verified** — needs the dashboard | If on, turn it **off** for authentication mail. Tracking rewrites links through a third domain, which is the same mismatch again, and there is no reason to measure opens on a security message. |
| Root SPF | `brokerwallet.ae` has **no SPF record** | An independent DNS review item. It is **not** the cause of the spam classification: DKIM is published at the root, so the signature aligns strictly with `From: verify@brokerwallet.ae` and DMARC passes on DKIM alone — which is also why delivery survives Apple's relay, where SPF breaks by design. Its real cost is that Apple shows the sender as not SPF-verified. Needs an approved inventory of every legitimate sending service first; one merged record, never a second record and never hard-coded IPs. |
| DMARC | `v=DMARC1; p=none;` with **no `rua=`** | Authentication is still evaluated and reported in headers; what is missing is enforcement and aggregate reporting. Adding `rua=` first is the safe step: it collects the data that any later tightening must be based on. Tightening before that can silently drop real mail. |
| Root MX | `dallah.tasjeel.ae`, the registrar default | `verify@brokerwallet.ae` almost certainly cannot **receive**. A reply to an authentication email goes nowhere. Worth a decision, not a change made in passing. |
| Sending address | Unchanged | Not touched. Changing it would need Apple relay registration and the delivery history re-established. |

---

## 6. The optional security notification

Supabase can email an account when its password changes. The template is ready
(`password_changed_notification.html`, bilingual, carries **no code**) and the
config entry is present but **commented out**.

Activating it requires, in order: owner approval; checking the project's
hourly email allowance, because it adds a message to a flow that already sends
one; and enabling it in the dashboard. A guard test fails if the entry is
uncommented in the repository, so it cannot be turned on by accident.

Not prepared: a "new sign-in" notice. GoTrue has no such template, so it would
need an Edge Function and a sending path of its own — a separate piece of work,
not a template.

---

## 7. Exact owner actions

**Nothing below has been done.** Read-only steps first; they change the plan.

### Read-only, in the Supabase dashboard

1. **Authentication → Emails → Templates.** Copy each current template to a
   file before anything is replaced. This is the rollback.
2. **Authentication → Providers → Email.** Read **OTP Length** and **OTP
   Expiry**. These are the values the app must mirror.
3. Read **Secure email change** (expected on) and **Secure password change**.
4. **Authentication → URL Configuration.** Read the Site URL and the redirect
   allow-list. The production web return address is **not** in the list today.

### Read-only, in Resend

5. **Domains → brokerwallet.ae → tracking.** Is click or open tracking on?

### Read-only, elsewhere

6. Can `verify@brokerwallet.ae` **receive** mail, or is it send-only?
7. Which logo file is the official one, and where is `nmodigital.com` managed
   now that it is no longer WordPress?

### Changes, each needing separate approval

8. **Create the Cloudflare Pages project** `brokerwallet-assets` from
   `brand-assets/`, with no build command and no single-page fallback.
9. **Add the DNS record** for `assets.brokerwallet.ae` (Cloudflare Pages custom
   domain, proxied).
10. **Verify, before any template is switched:**
    - `https://assets.brokerwallet.ae/brand/broker-wallet-logo-email.png`
      returns **200**, `Content-Type: image/png`, and valid PNG bytes;
    - a path that does not exist returns a real **404**, not 200 HTML;
    - no authentication, no cookie, no expiring URL;
    - the image draws correctly in a light and a dark client.
11. **Switch the hosted templates one at a time**, in the order in §4.
12. Turn Resend tracking off for authentication mail, if it is on.
13. The DNS items in §5, each on its own, after an approved sending inventory.

---

## 8. Cost

**Zero recurring cost.** Cloudflare Pages on the existing account, one DNS
record in a zone already there, no new provider, and the Supabase Custom
Domain add-on deliberately not purchased.

---

## 9. Tests

| Suite | What it covers | Result |
|---|---|---|
| `test/auth/email_otp_test.dart` | **41 new.** The pure rules (Arabic-Indic digits, paste handling, attempt budget, resend cooldown, the exact expiry instant) and the wire: each purpose's endpoint and verification type, the two-step email change, enumeration equality, the reauthentication nonce. | **41 pass** |
| `test/auth/email_templates_guards_test.dart` | **14 new.** No link in any template, one token each, both languages, no secret and no address, the `config push` warning intact, the notification off, the brand assets opaque, static and separate. | **14 pass** |
| `test/auth` (the whole suite, the two above included) | Every authentication flow: sessions, recovery quarantine, phone, Google, Apple, email change, the shared OTP field. | **884 pass** (829 before this change, plus the 55 added here) |
| `test/account` + `test/services/app_access_policy_test.dart` | Account deletion and the access policy. | **134 pass** |
| `test/subscription` + `test/android` | Subscription infrastructure and the release/signing gates. | **118 pass, 13 skipped** |
| `test/notifications` | Firebase push, untouched by this change. | **103 pass** |
| `flutter analyze` | Whole package. | **67 issues, every one `info`** - the same count as the baseline, none in a file this change touched |


The wire tests run against a mock HTTP client, so they exercise the real
GoTrue request and response shapes — including GoTrue answering the first
email-change code with no session at all, which is the only signal that a
second code is owed.

**No test here proves delivery.** Inbox placement, Apple relay forwarding and
real-device behaviour are acceptance, and they are listed in §7.
