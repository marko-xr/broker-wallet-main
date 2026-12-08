# Google sign-in and sign-up (Android)

Task 02A.1, 2026-11-28, branch `feature/auth-google-signin` (cut from `chore/task01-final-handoff` `f01bcc9`; code
commit `cadd04f`, on origin).
Status (Android, debug build): **LOCAL_TESTED, HOSTED_VERIFIED, DEVICE_VERIFIED** (owner, Samsung, 2026-11-28).
**Not PRODUCTION_READY**: Google-only accounts cannot delete themselves (mandatory release blocker, see Known gaps).

**Task 02A, 2026-11-30, branch `feature/auth-google7-secure-nonce`** (cut from `integration/broker-wallet-development`
`5eb1c90`): `google_sign_in` 6.3.0 → 7.2.0 with an ID-token nonce (section "`google_sign_in` 7.x and the nonce").
Status (Android, debug build of `9f4059d`): **LOCAL_TESTED, DEVICE_VERIFIED** for the cases in "Device acceptance on
7.x" (owner, Samsung, 2026-11-30). Nothing hosted changed. **Not PRODUCTION_READY**, and the device run is no security
approval: the nonce is per process, not per attempt (limitation in that section), and the release blocker above stands.
Integrated into `integration/broker-wallet-development` on 2026-11-30 (merge `199b8dc` = `5eb1c90` + `7130080`, no
conflicts, merge tree equal to `7130080`'s). Open follow-ups: "Open follow-ups of task 02A" below.

## What it does

- The existing Google button on Login and on Sign-up (unchanged layout) runs one flow:
  `SignInViewModel.signInWithGoogle` / `SignUpViewModel.signUpWithGoogle` → `GoogleSignInFlow` →
  `AuthViewModel.signInWithGoogle` → `SupabaseAuthRepository.signInWithGoogle`.
- `PluginGoogleIdTokenSource` (`lib/src/services/google_id_token_source.dart`) shows Google's "Sign in with Google"
  sheet (`google_sign_in` 7.2.0, Credential Manager, `serverClientId` = the Web client ID) and returns the ID token
  and the raw nonce. The plugin's own credential state is cleared after every attempt; Supabase holds the session.
  Nothing is stored or logged.
- The repository sends the ID token and the raw nonce once to Supabase Auth (`signInWithIdToken`, provider `google`,
  no access token). Supabase verifies the token and finds or creates the user. The session then goes through the
  same `claim: true` Single Active Device authorization as email and phone sign-in; the identity is published only
  after the claim succeeds, and a refused or superseded claim ends the local session.
- Login and Sign-up are the same sign-in. A new Google account gets an account; an existing one is signed in. There is
  no separate "Google sign-up" that could create a second account.
- Session restore, token refresh and logout are the existing provider-independent Supabase paths; Google keeps no state.

## Identity and account safety

- The same Google account always maps to the same Supabase user (identity = provider + Google `sub`).
- `auth.users.id = public.profiles.id` is unchanged. A new account's profile is created by the existing
  `on_auth_user_created` trigger with the Google `full_name`; `sync_auth_identity_to_profile` then sets
  `is_email_verified`. An existing profile name is never overwritten (the profile wins over Google metadata).
- The app never matches, links or merges accounts. Joining an existing account with the same email is Supabase Auth's
  automatic linking: only an email the provider reports as verified links, and for an account whose email was never
  confirmed GoTrue first removes that account's unconfirmed credentials (pre-account-takeover protection). This is
  Supabase's documented behaviour, not this project's design, and it has **not** been observed on the hosted project:
  the device test deliberately used Gmail addresses that no Broker Wallet account had (all five earlier accounts are
  Gmail addresses, so signing in with one of them would link Google to that real account).
- The phone sign-up hook (`20261122120000`) returns early for sign-ups without a phone, and Model X records a Google
  account as `email` primary. Neither is applied on the hosted project.
- Failures carry fixed messages only (`AuthFailure.fromSupabaseGoogleSignIn`): no server text, token or account detail
  reaches a screen. Closing the picker is `AuthFailureCode.cancelled` and shows nothing.

## `google_sign_in` 7.x and the nonce

Task 02A.1 shipped on 6.3.0 (Google's deprecated legacy Sign-In API) because 7.x needed AGP 8.12.1; the app is on
AGP 8.13.2 since `docs/ANDROID_AGP_UPGRADE.md`. Task 02A moved to 7.2.0 (lock: `google_sign_in_android` 7.2.19,
`google_sign_in_ios` 6.4.0, `google_sign_in_web` 1.1.3, platform interface 3.1.0; nothing else changed). The lock's
SDK floor is now Flutter 3.47 / Dart 3.13 (installed: 3.47.2 / 3.13.2), and `google_sign_in_ios` 6.4.0 needs iOS 15,
which the iOS project already targets. The Android plugin uses AndroidX Credentials 1.6.0, `googleid` 1.2.0 and
`play-services-auth` 21.6.0 (was 21.2.0), and is compiled with the app's Kotlin 2.3.10: Flutter 3.47 applies
`kotlin-android` to it because `android.builtInKotlin=false`. Not built yet.

Contract (read in the 7.2.0 sources): `GoogleSignIn.instance.initialize(serverClientId, nonce, …)` must run **exactly
once per process**; a second call is undefined behaviour. The nonce is an `initialize` parameter only:
`authenticate()` takes none. The Android plugin puts that value into every Credential Manager request
(`GetSignInWithGoogleOption.setNonce`), so every ID token of the process carries it. Supabase Auth with nonce
checking on (`internal/api/token_oidc.go`): a token with a nonce needs a `nonce` parameter whose SHA-256, as
lowercase hex, equals the token's `nonce` claim; a token without one is refused when a nonce is sent. Supabase keeps
no record of used nonces.

Design (`GoogleSignInNonce`, `PluginGoogleIdTokenSource`):

- One nonce per app process, not per attempt. On the first Google sign-in of the process the adapter makes 32 bytes
  from `Random.secure()` (base64url), calls `initialize` once with its SHA-256 hex, and keeps the raw value in memory
  only. Concurrent sign-ins and further adapter instances share that one `initialize`; a failed one is never
  repeated (Google sign-in then fails until the app restarts). A new process makes a new nonce.
- Google receives only the hash. The raw value goes only to Supabase Auth, over HTTPS, with a token that carries its
  hash. It is never stored, logged or shown.
- The adapter reads the returned token's `nonce` claim and sends the token only when the claim is exactly this hash.
  A token without it, with another value, or unreadable fails closed and never reaches Supabase.
- Why the reuse is safe: Supabase's check is stateless, so a fresh nonce per attempt would not stop a replay there
  either. The check proves that the sender knows a secret only this process holds, and that holds for every attempt.
  Tokens arrive from the OS Credential Manager, not through a redirect a third party could inject into, and are used
  at once, never kept.
- Re-initializing per attempt, or calling the platform interface directly, would rely on undefined behaviour; neither
  is done. "Skip nonce check" stays off.
- No access token: 7.x returns one only through a separate authorization step that could show a consent screen.
  Supabase accepts an ID token without it (it checks `at_hash` only when an access token is sent).

Behaviour changes from 6.x: the sheet is Credential Manager's; the plugin reports no network code. On the Samsung
(2026-11-30) airplane mode ended as a **cancellation**: no sign-in, the button recovered, and the app showed **no
message** (6.x showed the network message). Other Google-side failures show the general "Google sign-in failed"
message; a Supabase-side connection failure still shows the network message. A missing SHA-1 no longer logs
`ApiException: 10`; the debug log names the plugin's error code only.
Guards: `test/auth/google_sign_in_test.dart` D4 (7.2.x and AGP 8.13.2) and D5 (only the adapter touches the plugin).

## Platforms

- **Android:** implemented.
- **iOS:** task 02A.2, `docs/GOOGLE_SIGN_IN_IOS.md` (off unless built with `GOOGLE_SIGN_IN_IOS=true`).
- **Web:** reports "not available". The web plugin does not return an ID token from the app's own button.

## Owner setup (no secret goes into Git or a chat)

Done by the owner on 2026-11-28 in Google Cloud project `broker-wallet` (number 285578142613) and the Supabase
project: Web client, Android client for the debug SHA-1 below, Google provider enabled. The OAuth app is in
**Testing**. Clients for the release/upload key and the Play App Signing keys do not exist yet.

**Correction, 2026-12-09:** this section used to add "(only listed test users can sign in)". That is the general rule
for Testing, but Google's Audience documentation exempts an app that requests only name, email and user profile, and
this app requests exactly `openid`, `email` and `profile` and nothing else (verified from source: `authenticate()`
with no `scopeHint`, no `requestScopes` in `lib/`). For such an app the test-user list, the unverified-app warning and
the seven-day authorization expiry do not apply. Adding any other scope re-imposes all three. Details and the release
consequences: `docs/ANDROID_RELEASE_SIGNING.md` §7. The Play App Signing certificate inventory and the Android OAuth
clients each signing certificate needs are in §5 and §6 of the same document.

1. **Google Cloud** (the project that will own sign-in): OAuth consent screen (app name, support email, privacy policy
   URL, scopes `openid`, `email`, `profile`).
2. **Web application** OAuth client. Its client ID is the `serverClientId`; its client secret is needed only for a
   browser OAuth flow, which this Android implementation does not use.
3. **Android** OAuth client(s) with package `com.nmodigital.brokerwallet`, one per signing certificate SHA-1:
   - debug key on this computer: `23:EE:CE:98:0F:47:3D:D1:72:A4:D1:E0:D7:ED:F6:3E:78:A4:EF:31`
     (`%USERPROFILE%\.android\debug.keystore`, the key the 01F.1 APK was signed with);
   - the release/upload key, once created (none exists yet);
   - the Play App Signing key from Play Console, for store installs.
   On 6.x a missing SHA-1 showed as `sign_in_failed` with `ApiException: 10` (DEVELOPER_ERROR) in the debug log; on
   7.x it is a plain failure and the debug log shows only the plugin's error code.
4. **Supabase Dashboard** → Authentication → Sign In / Providers → Google: enable, and put the **Web** client ID first
   in "Client IDs". Leave "Skip nonce check" off for Android. This is a hosted auth change on the shared
   staging/production project: it needs the owner's explicit approval of that step.
5. **Build:** `--dart-define=GOOGLE_WEB_CLIENT_ID=<web client id>.apps.googleusercontent.com`. Without it the button
   reports "Google sign-in isn't available right now" (Arabic: «تسجيل الدخول بحساب Google غير متاح حاليًا»).

Read-only check of the hosted provider state (public endpoint, publishable key from `supabase_config.dart`):
`GET https://rbvcnvqpdqrhywcgxkne.supabase.co/auth/v1/settings` → `external.google`. Read on 2026-11-28 after the
owner's setup: `google: true`, `email: true`, `phone: false`, `disable_signup: false`.

## Test build and install (2026-11-28)

- A debug APK only signs in with Google when built with the define, for example
  `flutter build apk --debug --target-platform android-arm64 --dart-define=GOOGLE_WEB_CLIENT_ID=<web client id>`.
  The first APK on the phone (built in the main checkout at 19:04 +04) had the Google code but no client ID (0 matches
  in its `kernel_blob.bin`), so it showed the "not available" message by design; a build with the define fixed it.
- Install with `adb -s <serial> install -r --user 0 <apk>` only; never `flutter run` / `flutter install`, which can
  uninstall the app and wipe its data. The Samsung is reachable over wireless ADB as
  `adb-R5CY10YYLSM-kfXa7O._adb-tls-connect._tcp` (users: 0 owner, 95 Dual App, 150 Secure Folder).
- The store-compliance hook blocks `flutter build apk` in the main checkout on git-ignored staging reports. Building a
  `git archive` export inside `build/` scopes the scan to the committed tree; the build command must stand alone (an
  extra `flutter pub get`, `2>&1` or similar segment keeps the Apple-only rules on and blocks it).

## Device acceptance (owner, Samsung SM-S928B, Android 17, 2026-11-28, `google_sign_in` 6.3.0)

Results are the owner's own runs, reported to the agent; the agent did not operate the phone.

| # | Case | Result |
|---|---|---|
| G1 | New Google account → Home, profile with the Google name | OWNER-VERIFIED PASS |
| G9 | Google from the Sign-up screen (same flow, no second account) | OWNER-VERIFIED PASS |
| L1 | Logout → Login screen, stays signed out after reopening | OWNER-VERIFIED PASS |
| L2 | Returning login with the same Google account → picker → same user | OWNER-VERIFIED PASS |
| L3 | Cancel the account picker → no message, button works | OWNER-VERIFIED PASS |
| L4 | Network failure (airplane mode) → network message, button recovers | OWNER-VERIFIED PASS |
| L5 | App closed from recents and reopened → Home without signing in | OWNER-VERIFIED PASS |
| L6 | Arabic and English: button, messages, RTL/LTR | OWNER-VERIFIED PASS |
| G8 | Same Google account on a second device → first device signed out (Single Active Device) | OWNER-VERIFIED PASS (device attribution is not visible in the database) |
| E1–E4 | Email/password regression with the designated test account: login, wrong-password message, logout and login, restart keeps the session | OWNER-VERIFIED PASS |

Not tested: linking Google to an existing email account (avoided on purpose, see above); dark mode; Delete Account
with a Google-only account (refused by design, see Known gaps); Change Password / Change Email for a Google-only
account; a release-signed or Play-installed build; iOS and web.

Hosted integrity, read-only SQL (aggregates, booleans and 6-character id tails only), 2026-11-28:

| Check | 12:15 UTC (before) | 15:54 UTC (after) |
|---|---|---|
| `auth.users` / `public.profiles` | 5 / 5 | 7 / 7 |
| Users without profile / profiles without user | 0 / 0 | 0 / 0 |
| Duplicate emails / duplicate identities | 0 / 0 | 0 / 0 |
| Email identities / Google identities | 5 / 0 | 5 / 2 |
| Users with both Google and email identities (linking) | 0 | 0 |
| Profile email or verified flag differing from Auth | 0 | 0 |
| Users with more than one active-session row | 0 | 0 |

The two Google test accounts (`…4f3f5c`, created 15:36:02 UTC, 4 sign-in claims; `…939145`, created 15:36:43 UTC,
1 claim) each have one Google identity, one profile whose name is the Google name, a matching verified email, no
phone, and at 15:54 UTC no live session and no active-session row (signed out). They are production rows and cannot
be removed from the app (Known gaps); removing them is a separate, owner-approved admin step. Email sign-ins of one
email account at 15:56:59 and 15:57:41 UTC created session claims as expected.

## Device acceptance on 7.x (owner, Samsung SM-S928B, Android 17, 2026-11-30, `google_sign_in` 7.2.0)

Build (agent-run): one debug APK of `9f4059d` from a `git archive` export under `build/_02a7/src`,
`--target-platform android-arm64`, `GOOGLE_WEB_CLIENT_ID` = the existing Web client (project 285578142613, the one
the 02A.1 device test used). Gradle step 427 s, exit 0. APK SHA-256 `60aaab19…f5251a47a5`: package
`com.nmodigital.brokerwallet`, versionCode 1, min/target/compile SDK 24/36/36, debuggable; signed with the debug
certificate SHA-1 `23:EE:CE:98:…:EF:31` (SHA-256 `6dcf85…9f61`), the same as the installed app and the Android OAuth
client; the Web client ID appears once in `kernel_blob.bin` (the iOS one does not); the 7.x adapter
(`GoogleSignInNonce`) is in, the 6.x API is not; Credential Manager, `googleid` and plugin classes are in the dex;
AndroidX Credentials 1.6.0. Flutter warned that its support for Gradle 8.14.5, AGP 8.13.2 and Kotlin 2.3.10 will
soon end (no error; backlog).

Install (agent-run, owner-approved, 2026-11-30 13:10:59 +04): `adb -s R5CY10YYLSM install -r --user 0` → Success.
`firstInstallTime` stayed 2026-11-28 19:35:17 and the user-0 data inodes stayed 3123226 / 3106526 (an in-place update;
app data kept). Dual App user 95 had no copy before or after. Rollback copy of the replaced APK (SHA-256
`932949ff…20e107ad6`, same certificate) and the new APK: `C:\Users\xr343\BrokerWallet-Artifacts\02A-google7\` with
`SHA256SUMS.txt`. A rollback needs its own approval.

Results are the owner's runs; the agent read the app's debug log (`flutter` tag; only fixed categories, emails and ids
masked). Only existing accounts were used: one of the two existing Google test accounts and the daily email account.

| # | Case | Result |
|---|---|---|
| U1 | Open after the update: the existing Google session → Home without signing in | OWNER-VERIFIED PASS (log: new process, profile loaded 13:12:17) |
| L1 | Logout → Login screen; closed and reopened → still signed out | OWNER-VERIFIED PASS (log: session absent 13:13:00; new process 13:13:05 without a session) |
| L3 | Close the Google sheet without choosing → no message, button works | OWNER-VERIFIED PASS (no adapter log line) |
| L4 | Airplane mode → Continue with Google | No sign-in, button recovered, **no message** (6.x: network message). The adapter logs every plugin error except a cancel and logged nothing, so the plugin reported a cancellation. Safe (fails closed); the missing feedback is an owner decision |
| L2 | Returning login with the same existing Google test account → Home, same account | OWNER-VERIFIED PASS (log: profile loaded 13:15:59; no `token rejected` line) |
| L1b | Logout of the Google account → Login screen | OWNER-VERIFIED PASS (log: session absent 13:16:13) |
| E2 | Email account, wrong password → wrong-password message, no sign-in | OWNER-VERIFIED PASS |
| E1 | Email account, correct password → Home | OWNER-VERIFIED PASS (log: profile loaded 13:18:41) |
| E4 | Force stop, reopen → Home without signing in | OWNER-VERIFIED PASS (log: new process 13:20:15, profile loaded 13:20:18). A first "close from recents" left the process running, so it was repeated with Force stop |

What L2 shows about the nonce: the adapter sends a token only when its `nonce` claim is this process's hash, and
Supabase Auth accepted the token with the raw nonce. That proves Supabase's comparison passed only if "Skip nonce
check" is off; it is off by the owner's policy but was not re-read in this task (the public settings endpoint does
not show it, and no hosted read was done).

Not tested on 7.x: a new Google user and the Sign-up screen button, a second device (Single Active Device), Arabic
and English, dark mode, a release-signed build, iOS and web. No hosted integrity read was run, so "no account was
created" rests on the owner choosing an existing account.

**Security limitation (not removed by any device test):** `google_sign_in` 7.x takes the nonce only in its one
`initialize` per process, so every Google sign-in in one app process carries the same nonce; a new process gets a
new one. Supabase Auth keeps no record of used nonces, so an ID token together with its raw nonce can be replayed
until the token expires (Google ID tokens: about one hour), and within one process any such pair matches the
process nonce. The raw nonce never leaves memory except in the HTTPS request to Supabase, where the token travels
with it, so per-process reuse exposes nothing a per-attempt nonce would hide; the nonce stops a token taken without
its raw nonce, not a replay of a captured request. This was assessed from the SDK and Supabase sources, not proven by
a security test, and is not a production security approval.

## Known gaps

- **Mandatory release blocker, unresolved: Delete Account for a Google-only account is refused** (Worker
  `verifyAccountPassword` → `reauthentication_unsupported`, fail-closed; app message `deleteAccountErrorUnsupported`).
  A Google account that is linked to an email/password account can still delete with its password. Google Play and
  Apple both require in-app account deletion, so Google sign-in cannot ship until a Google re-authentication for
  deletion is designed, approved by the owner, implemented and device-verified.
  **Update 2026-12-02 (task 02D, CODE + LOCAL_TESTED on `feature/auth-account-security`, nothing hosted):** a Google
  proof is implemented (server challenge, Google's sheet, ID token verified in the Worker against Google's keys and the
  account's own Google identity). The blocker stays open until the migration and Worker are deployed and the flow is
  device-verified. `docs/ACCOUNT_DELETION_02D.md`.
- The OAuth app is in Testing; only the debug SHA-1 has an Android client. Release/upload and Play App Signing
  clients and publishing the OAuth app belong to the release task.
- Two Google test accounts now exist in production (above).
- Change Password / Change Email for a Google-only account were not reviewed (task 02D).
- On Sign-up the email submit button also shows its spinner while Google runs (it reads `authVM.isLoading`); left
  as it was.
- `google_sign_in` 7.x (task 02A): device-verified only for the cases in "Device acceptance on 7.x"; one nonce per
  process (limitation there); airplane mode shows no message. Web is not implemented; iOS is task 02A.2
  (`docs/GOOGLE_SIGN_IN_IOS.md`, off by default, not built or run on an iPhone). Tracked below.

## Open follow-ups of task 02A (recorded at integration, 2026-11-30)

None of these blocks the merge into the development baseline; each is open, and none was worked on.

- **FU-02A-NETWORK-UX (UX regression).** With no network, 7.x ends Google sign-in as a cancellation: no sign-in, the
  button recovers, and **no message** appears (device case L4 on 7.x). On 6.x the same case showed the network message
  (L4 of 02A.1). It fails closed, but the user is not told why nothing happened. The plugin reports no network code,
  so a message would need another signal. Showing one is a user-facing change: the owner decides whether it is
  needed and how; nothing was changed.
- **FU-02A-UNTESTED-7X (acceptance gaps).** Not run on 7.x: a new Google user (G1) and the Sign-up screen button (G9),
  a second device with the same account (G8, Single Active Device), Arabic and English (L6), dark mode, a
  release-signed build (it also needs the release/upload and Play App Signing OAuth clients), iOS and web. A new-user
  run creates a production account, so it needs the owner's approval and a read-only integrity check afterwards.
- **FU-02A-NONCE-PER-PROCESS (security limitation).** `google_sign_in` 7.x takes the nonce only in its one
  `initialize` per process, so every Google sign-in in one app process carries the same nonce (the "Security
  limitation" paragraph in "Device acceptance on 7.x"). The assessment comes from the SDK and Supabase sources, not
  from a security test. It needs the owner's explicit security decision (accept, or a different design) before any release.
  Delete Account (task 02D, `6174694`) does not use the process nonce: each reauthentication initializes the plugin
  with a nonce of its own and restores the process nonce afterwards, because Google returned the cached sign-in token
  for the same nonce and the server refuses a token issued before its challenge (`docs/ACCOUNT_DELETION_02D.md` 8d).

## Evidence (2026-11-28, Windows, Flutter 3.47.2 / Dart 3.13.2, agent-run)

- `test/auth/google_sign_in_test.dart`: 26/26 (repository on a real `SupabaseClient` with a recorded HTTP layer, the
  plugin adapter with a fake plugin, the screen flow on a real `AuthViewModel`, guards).
- Related auth files (`auth_boundary_invariants`, `auth_failure_mapping`, `auth_repository_contract`, `phone_sign_in`,
  `password_policy`, `phone_account_lifecycle`, `facebook_auth_removed`, `logout_contract`,
  `responsive/r4_auth_responsive`): together with the new file 204/204.
- Mutation check: skipping the device claim (A5, A6), not clearing the plugin state (B3–B7) and dropping the
  double-tap guard (C4) each failed tests.
- `flutter analyze` on the changed and new files: no issues. `git diff --check` clean. New files `dart format` clean.
- Hosted and device evidence: the sections above (owner-run device cases; agent-run read-only hosted checks).
- Not run: full suite, a release build, iOS, web.

Task 02A (2026-11-30, Windows, Flutter 3.47.2 / Dart 3.13.2, agent-run, one run as the task allowed):

- `test/auth/google_sign_in_test.dart`: 30 tests, with the related auth files above 208/208 pass. New or changed: the
  raw nonce in the Supabase request and no access token (A3), Supabase's nonce refusal (A7), `initialize` once with
  the hashed nonce (B3, B4, also concurrent and across sources; a new process gets a new nonce), cancel (B5), every
  plugin error code (B6), tokens without this nonce rejected (B7), a failed `initialize` not repeated (B8), no reuse
  for another client ID (B9), the hash equals Supabase's (B10, SHA-256 test vector), no nonce in logs (D3), the 7.2.x
  guard (D4), one place that touches the plugin (D5).
- `flutter analyze` on the three changed Dart files: no issues. Changed Dart files `dart format` clean, except
  `supabase_auth_repository.dart`, which already deviated and was not formatted.
- Not run: mutation checks, full suite, any build, a device, iOS, web.
