# SEC-RECOVERY-CLAIM: a password-recovery session can become the application session

Status (2026-12-11): **OPEN.** Fix R1 is CODE + LOCAL_INTEGRATION_TESTED on `fix/security-recovery-session-guard`,
committed as `c112c08` (on origin), not applied hosted, not PRODUCTION_READY. The real Supabase Auth local acceptance
passed 82 of 83 assertions; the one failure is a test expectation, explained in section 5a. R1 covers only sessions
labelled `amr=recovery`. Recovery sessions labelled `amr=otp` (a recovery code, or a recovery link opened without
PKCE) are **not** fixed by R1.

Section 10 records the related read-only review SEC-RATE-LIMIT-ENUMERATION (2026-12-11). It covers how hard the
recovery code is to guess with the hosted settings, the account-existence signals and email-quota abuse. That finding
is **OPEN** too.

## 1. The finding

The Email OTP acceptance on the Mac (2026-12-10, `docs/INTEGRATION_COMPLETE_IOS_2026-12-10.md` section 12) showed a
recovery-code session (`amr=otp`, `aal1`) reading 0 rows until it called `claim_current_app_session()`. The call
returned true, and the session then read business data. `tool/acceptance/email_otp/server_acceptance.py` prints this as
`FINDING SEC-RECOVERY-CLAIM: PRESENT`.

## 2. Root cause

- `claim_current_app_session()` (`20261005175500_single_active_app_session.sql`) accepts any authenticated session whose
  `session_id` exists in `auth.sessions`. It never looks at how the session was authenticated.
- After a claim, `is_current_app_session()` is true. That opens every `app_session_gate` policy, the gated RPCs and the
  media Worker's session check.
- The security invariant "a recovery session is never application-authenticated" (`docs/DECISIONS.md`) was enforced
  only by the Flutter client:
  - the route quarantine;
  - the client never claims during recovery.

## 3. How Supabase Auth labels a recovery session

Source: `supabase/auth` master, read on 2026-12-11. The hosted Auth version was not checked.

| Path | Session `amr` |
|---|---|
| Recovery link exchanged with PKCE (`/recover` with a code challenge, then `grant_type=pkce`). This is the app's path on Android, iOS and the web (supabase_flutter defaults to PKCE) | `recovery` (taken from the flow state) |
| Recovery code, `POST /auth/v1/verify` | `otp` |
| Recovery link opened without PKCE (implicit `GET /verify`) | `otp` |
| Phone sign-in code, emailed sign-up code, email change | `otp` |
| Password | `password` |
| Google or Apple | not `recovery` (OAuth / ID token) |

The PKCE row is now observed, not only read from source: a real local Supabase Auth issued `amr=recovery` for a PKCE
recovery link, and kept it after a refresh (section 5a). The `otp` rows are still from source.

- **Refresh** keeps the same session id. Every token's `amr` is built from all the claims stored for the session,
  and a refresh adds no new claim, so `recovery` stays for the session's whole life.
- **The recovery code is valid even when the email shows only the link.** It is checked against the same stored hash
  as the link. A wrong code changes no state, and there is no per-code attempt limit; only per-IP rate limiting
  applies.
- **Password changes.** Supabase's own `Session.IsRecovery()`, used to skip the "current password" requirement on a
  password change, counts `otp`, `magiclink` and `recovery` claims.

## 4. Fix R1

Migration `supabase/migrations/20261211120000_refuse_recovery_app_session.sql`:

- `claim_current_app_session()` raises `42501 recovery_session` when the JWT `amr` has an entry equal to `"recovery"`
  or with `method` `"recovery"`. It does this before the account lock and before any write, so a refused claim never
  displaces the active device.
- `is_current_app_session()` returns false for the same JWT. Every gate, gated RPC and the Worker then refuse it, even
  when an active row for that session already exists (a claim made before R1).
- The match is a lax-mode jsonpath, `$[*] ? (@ == "recovery" || @.method == "recovery")`. It never raises on an odd
  shape. It mirrors the Worker's `tokenCarriesRecoveryMethod()`.
- Nothing else changes:
  - the same function bodies otherwise;
  - the same signatures, language, volatility, `SECURITY DEFINER` and empty `search_path`;
  - the same owner and grants;
  - the same OIDs (`CREATE OR REPLACE`), so the policies and the `save_quotation` shim are untouched.
- No table, row, Flutter, Worker or configuration change.

Files:

| File | Purpose |
|---|---|
| `supabase/migrations/20261211120000_refuse_recovery_app_session.sql` | The fix |
| `supabase/rollback/20261211120000_refuse_recovery_app_session_down.sql` | Puts back the two original bodies word for word, and the history row |
| `supabase/tests/recovery_app_session_test.sql` | pgTAP, 43 assertions |
| `supabase/validation/refuse_recovery_app_session_validation.sql` | Rollback-only validation for a hosted run, one transaction ending in `ROLLBACK` |

## 5. Local verification (2026-12-11, agent-run)

The engine was PGlite 0.3.14 (PostgreSQL 17.5, in memory) with stand-ins for the Supabase roles and the `auth` and
`storage` schemas.

- pgTAP is emulated: only the functions the files call.
- Every test file ran on its own fresh copy of the database, made after the full chain was applied.
- The validation's one database-name check was relaxed in memory only, because PGlite's database is `template1`.
- **This is not Supabase, PostgREST, Supabase Auth or the hosted project.**

| Check | Result |
|---|---|
| All 28 existing migrations applied | 0 failures; latest `20261202120000` |
| Rollback-only validation, before the fix | PASS. Functions and migration history unchanged after its `ROLLBACK` |
| New pgTAP file before the fix | 19 of 43 fail. It detects the weakness: claim, data read and write, refresh, pre-claimed row, displacement of the active device |
| New pgTAP file after the fix | **43 of 43 pass** |
| Function identity after the fix | OID, `SECURITY DEFINER`, volatility, `search_path`, owner and ACL identical; only the bodies changed |
| The 14 existing pgTAP files, before and after | 784 of 784 both times, every file the same (`rls_test`, `toolkit_documents_test`, `account_reauthentication_test` and the rest) |
| Rollback script on a fixed copy | Bodies, OIDs, attributes and grants identical to before the fix; history row removed. Then: validation PASS again, the new test fails again (19), re-applying twice passes 43 of 43 |
| Preflights | The down script refuses a database without the fix. The validation refuses a database that already has it |
| Mutations of the migration (13) | **All 13 caught by the pgTAP file.** The validation also catches 10 of them; it does not catch "string entries ignored", "first `amr` entry only" or "refusal after the retry path", which the pgTAP file catches |

What the tests cover:

- **Recovery:** a recovery session is refused (claim, `is_current`, profile and business reads, writes, the gated
  quotation RPC). The same holds after a token refresh (same session id, newer timestamp), with `recovery` among other
  methods, as a plain string, and in a non-array `amr`.
- **A session claimed before R1:** an active row that already belongs to a recovery session is not current and cannot
  claim again.
- **Single Active Device:** a refused recovery claim neither displaces the active device nor writes claim history.
  Displacement between two password devices is unchanged.
- **Other sign-ins:** password, Google (`oauth`), Apple (`oauth`), phone code (`otp`) and a token without `amr` all
  claim as before, and an unknown session is still refused.

Not run here:

- Flutter and Worker tests: no Dart or Worker file changed. The client already never claims during recovery
  (`test/auth/email_otp_test.dart`, `test/auth/password_recovery_quarantine_test.dart`).
- A real Supabase Auth: done afterwards on a local stack, section 5a.
- Any hosted step.

Together, the PGlite runs above are 827 of 827 pgTAP assertions: the 784 existing ones and the 43 new ones.

## 5a. Real Supabase local acceptance (2026-12-11)

Source: the owner's acceptance summary of this run. The detailed run log is not in the repository and was not re-read
for this record.

The run used an isolated local Supabase stack: a real Supabase Auth, database and API, not the hosted project. Nothing
hosted was touched. After the run the stack was stopped and its data volume kept, so it can be run again on the same
data.

| Check | Result |
|---|---|
| Real Supabase Auth acceptance | **82 of 83 assertions pass, 1 fails** (below). Not 83 of 83 |
| PKCE recovery link | The real JWT carries `amr=recovery` |
| R1 on that session | Refused: the claim is refused, and the RLS-gated reads give it no data |
| After a token refresh | Still `amr=recovery`, still refused |
| Ordinary sign-in | Unchanged: a normal session claims the app session and reads data as before |
| Rollback | Verified on the local stack |

The one failing assertion:

- It expected `session_superseded` for the old session after a password change, and received `session_missing`.
- The password change had already revoked the old session, so it no longer exists and the server reports it as missing
  rather than superseded. The old session is refused either way.
- This is the assertion's expectation, not an R1 defect: R1 changes only the two session functions and does not touch
  password changes or session revocation. The assertion was not changed.

Status: CODE + LOCAL_INTEGRATION_TESTED. Not HOSTED_VERIFIED, not DEVICE_VERIFIED, not PRODUCTION_READY. Not covered:
`amr=otp` recovery (section 6), any hosted step, and the device checks of section 9.

## 6. What R1 does not fix

A recovery session labelled `otp` can still claim and read data without changing the password. Such a session comes
from a recovery code, or from a recovery link opened without PKCE.

The database cannot tell it from a phone sign-in or an emailed sign-up code, which carry the same label and must keep
working. `server_acceptance.py` therefore still prints `FINDING SEC-RECOVERY-CLAIM: PRESENT`: it uses a recovery
code. **The finding stays open.**

Precondition: the holder must already have a valid recovery code or link. That alone lets them set a new password,
because Supabase's `IsRecovery()` counts `otp`. What the residual adds is:

- **silent access:** no password change, so no password-changed signal;
- **displacement:** the account's active device is pushed out (Single Active Device).

## 7. Remaining OTP risk: recommendation (not implemented)

1. **R2 candidate: a deterministic recovery marker.** This needs the owner's approval of the design, then proof on the
   Mac's local Supabase stack, before any hosted step.
   - From source: `POST /verify` and the implicit `GET /verify` consume the recovery token and create the session,
     with its `otp` AMR claim, inside one database transaction.
   - Triggers could record that consumption and mark the session created in the same transaction in a service-only
     table. The two session functions would then refuse a marked session, as R1 does for `amr`.
   - No time window is involved.
   - Magic-link sessions share the recovery token, so they would be marked too. Phone codes, sign-up codes and email
     change use other tokens and are not affected.
   - Risks:
     - It depends on Auth internals: transaction scope, and where tokens are stored (`auth.users` columns versus
       `auth.one_time_tokens`).
     - It needs triggers on Supabase-owned `auth` tables, which the hosted project may refuse.
     - It must be re-proven on every Auth upgrade.
2. **Alternative: the owner explicitly accepts the residual**, with the justification in section 6.
3. **Hardening that helps either way.** These belong to SEC-RATE-LIMIT-ENUMERATION and the Email OTP hosted review
   (H1–H10). The hosted values were read on 2026-12-11 (section 10). Each change needs approval.
   - A shorter email-code expiry and a longer code where supported. **Hosted already: 8 digits, 3600 s.** No change
     is needed at present.
   - A stricter token-verification rate limit, because there is no per-code attempt limit. **Hosted: the default, 30
     per 5 minutes per IP.** Not lowered: phone sign-in codes share this limiter. No change is needed at present.
   - CAPTCHA on recovery requests. **Hosted: off.** Turning it on today would break installed builds (section 10.5).
   - The password-changed notification (`supabase/templates/password_changed_notification.html`), so that a takeover
     by reset is visible. **Hosted: off.** Owner decision.
   - The account-existence signals let an attacker aim these attempts. They are open (section 10.3).
4. **Not recommended:**
   - Inferring recovery from `recovery_sent_at` with a time window: forbidden by the owner's deterministic-ownership
     rule.
   - Refusing every `amr=otp` session: it breaks phone sign-in and emailed sign-up codes.
   - A Send Email hook only for this: it takes over email delivery, a change larger than the risk.

Side observation, unverified on hosted: because `IsRecovery()` counts `otp`, any `otp` session skips Supabase's
"current password" requirement. That includes phone sign-in and sign-up codes. Record it for the Email OTP hosted
review of `REQUIRE_CURRENT_PASSWORD`.

## 8. Rollback

`supabase/rollback/20261211120000_refuse_recovery_app_session_down.sql`, as `postgres`, with the owner's approval.

- It puts back the two original bodies and deletes the history row.
- Its preflight refuses a database without the fix.
- No data is involved, and nothing needs a backup.
- After a rollback, a recovery session can claim again.

## 9. Hosted steps

No hosted step is done. Each needs the owner's explicit approval of that exact step.

1. Commit and push: done. `c112c08` was committed on 2026-12-11 and is on origin.
2. Run the rollback-only validation hosted, with a single-request builder like the 02D one if psql is not used.
   Snapshot before and after.
3. Apply the migration.
4. Read back both function definitions and grants.
5. Device checks on a production-configured build:
   - an ordinary sign-in on Android, iOS and the web for each enabled sign-in method;
   - Single Active Device both ways;
   - a full password reset by link on a test account the owner approves (expected: reset works, then sign-in with the
     new password).
6. Observe `amr=recovery` for a real PKCE recovery link and the claim refusal it then gets: done on an isolated local
   stack, not hosted (section 5a).

## 10. SEC-RATE-LIMIT-ENUMERATION: read-only review (2026-12-11)

Status: **OPEN.** Nothing was changed, hosted or in code. The hosted settings reduce the risks below. They are not
eliminated, and none of them has been formally accepted.

### 10.1 Sources

- **Hosted Auth settings:** the Supabase Dashboard, read in the owner's signed-in browser session, nothing saved. The
  values are in `docs/CORPORATE_EMAIL_OTP_IMPLEMENTATION.md` section 4.1.
- **Hosted Auth version:** GoTrue v2.199.0, from one `GET /auth/v1/health` with the public key. One
  `GET /auth/v1/settings` showed the email, phone, Google and Apple providers, and confirm email on.
- **Read-only SQL** (SELECT only):
  - 8 accounts and 0 MFA factors;
  - no recovery code sent in the past hour, so none was live;
  - only the project's own 3 triggers on `auth.users`.
- **Edge logs**, for the 24 hours before the query (2026-12-11, about 16:00 UTC): no `/verify`, `/recover`, `/otp`,
  `/signup` or `/resend` request. Earlier windows were not checked.
- **GoTrue v2.199.0 source:** `internal/api/api.go`, `internal/api/apilimiter/`, `internal/api/middleware.go`,
  `internal/sbff/`, `internal/api/verify.go`, `recover.go`, `mail.go`, `otp.go`, `signup.go` and `magic_link.go`.
- **Earlier evidence:** the local probe `tool/acceptance/email_otp/enumeration_probe.py` (2026-12-10, GoTrue v2.196.0).
- No recovery email was sent, no code was tried, and no repeated request was made against hosted Auth.

### 10.2 Guessing a recovery code

From source:

- `/verify` is limited only by a token bucket keyed by client IP: `rate_limit_verify` requests per 5 minutes, with a
  burst of 30. The key is the whole IP address; GoTrue does not group IPv6 addresses.
- There is no attempt counter per code or per account, and no lockout.
  - A wrong code changes no state.
  - It gets the same `403 otp_expired` as an unknown address.
- CAPTCHA never applies to `/verify`.
- A PKCE recovery still accepts the emailed code through `POST /verify`, because `isOtpValid` also matches the `pkce_`
  prefix. The session is then `amr=otp`, which R1 does not refuse (section 6).
- A code is valid for `mailer_otp_exp` after it is sent. A new `/recover` replaces it.

With the hosted values (8 digits, 3600 s, 30 per 5 minutes per IP, which is 360 an hour after a burst of 30):

- One IP gets about 390 guesses per code.
- On average a success needs about 10^8 / 390 ≈ 250,000 IP-hours.
- The attacker needs a new code every hour, so the victim receives a recovery email every hour.
- With the default 6 digits it would be about 2,600 IP-hours. The 8-digit length is the main protection.

Not verified:

- whether Supabase's edge groups IPv6 addresses;
- whether more than one Auth instance serves the project (either would multiply the effective limit);
- any platform abuse protection in front of Auth.

A successful guess gives an `amr=otp` session. That session can set a new password without the current one: the
hosted "require current password" setting is off, and `IsRecovery()` counts `otp`. That is an account takeover, not
only the silent access of section 6.

### 10.3 Account-existence signals (open)

| Request | Existing account | Unknown address | Evidence |
|---|---|---|---|
| `/recover` twice inside the 60 s per-user gap | 200, then 429 `over_email_send_rate_limit` | 200, 200 | Local probe 2026-12-10; source |
| `/signup` for a confirmed address (confirm email on) | 200 with an obfuscated user whose `identities` is empty; the app then reports `emailAlreadyInUse` (`supabase_auth_repository.dart`) | 200 with a new user and one identity | Source (`obfuscatedSignupUser`); app code |
| `/otp` with `create_user: false` (email or phone) | 200, and a sign-in email or code is sent | 422 `otp_disabled` | Source (`shouldCreateUser`) |
| `/resend` type `signup` inside the gap | 429 for an unconfirmed account | 200 | Local probe |

- **Timing:** an existing address does more work, database writes and an email send, than an unknown one. This was
  not measured.
- **What does not help:**
  - Tuning rate limits cannot remove these signals: they come from GoTrue's own responses.
  - CAPTCHA only raises the cost of each probe.
  - Changing the app's sign-up wording would not help while the API answers this way.
  - Switching off "magic links and email OTP" does not close the `/otp` signal. `shouldCreateUser` runs first, and a
    known address would then get a different 422, `email_provider_disabled`.

### 10.4 Email-quota abuse (open)

- The whole project may send 30 emails an hour (hosted).
- `/recover` is limited to 30 per 5 minutes per IP and one email a minute per account.
- One IP that sends `/recover` for 30 existing addresses could therefore use up the hour's quota. Legitimate recovery,
  sign-up and email-change emails would then get 429 until the hour ends.
- This comes from the documented limits and the source. It was not tested, because no hosted request was made.

### 10.5 CAPTCHA

- Hosted: **off**.
- When it is on, GoTrue requires a CAPTCHA token on `/signup`, `/recover`, `/resend`, `/otp`, `/magiclink` and the
  password grant of `/token`. Only the `pkce`, `refresh_token` and `id_token` grants are exempt, so native Google and
  Apple sign-in would keep working.
- The app sends no CAPTCHA token anywhere. Turning CAPTCHA on today would break, in every installed build:
  - password sign-in;
  - phone sign-in;
  - sign-up, recovery and resend.
- It needs its own checkpoint: client support, the installed-build inventory and the compatibility matrix.

### 10.6 Assessment and what stays open

| Item | Rating | Status |
|---|---|---|
| Guessing a recovery code, then taking over the account | LOW with the hosted 8-digit code (source and hosted settings). The questions in section 10.2 remain | **Open**: no per-code attempt limit exists |
| Account-existence signals | LOW | **Open** |
| Email-quota abuse | LOW (availability) | **Open** |
| `amr=otp` recovery session (section 6) | LOW | **Open**; R1 not deployed |

- **No hosted OTP-length or rate-limit change is needed at present.** Do not lower the token-verification or
  sign-up/sign-in limits: phone codes share them, and mobile users often share IP addresses.
- **Release blocker for Email OTP:** the server uses 8 digits and the client default `BW_EMAIL_OTP_LENGTH` is 6. This
  is BLK-OTP-LENGTH, in `docs/CORPORATE_EMAIL_OTP_IMPLEMENTATION.md` section 4.1.
- **R1 and R2:**
  - R1 is independent and still needed for PKCE recovery links.
  - R2 would stop the silent claim of section 6, but not a takeover by reset (set a new password, then sign in with
    it). It does not address section 10.2.
- **Owner decisions still open:**
  - the password-changed notification;
  - whether a CAPTCHA checkpoint comes before a public release;
  - how each open finding is handled.

  None is accepted here.
