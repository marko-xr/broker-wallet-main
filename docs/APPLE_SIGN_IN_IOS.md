# Sign in with Apple (iOS)

Task 02B. Written 2026-11-30 on **`feature/auth-apple-signin`**, cut from the development baseline
`integration/broker-wallet-development` `dfba555` (on origin when the branch was cut).

Status (2026-12-01): **LOCAL_TESTED (Windows and the owner's Mac), built on the Mac (simulator, unsigned Profile,
signed Profile) and DEVICE_VERIFIED for the tested scenarios only** (owner, real iPhone XS Max, iOS 18.7.9; "Mac and
iPhone acceptance" below). The scenarios listed there as NOT VERIFIED were not run. **Not PRODUCTION_READY**
(Release blockers below). Task closed and merged into `integration/broker-wallet-development` with an explicit merge
commit (local, not pushed).

**Off by default.** The Apple button appears only in an iOS build with `--dart-define=APPLE_SIGN_IN_IOS=true`; the
repository leaves it unset, so every existing build, Android and the web are unchanged. The signed Profile build of
the acceptance is a development test build that the owner installed on the iPhone, not an App Store or TestFlight
release build.

## Design

Native Sign in with Apple (AuthenticationServices) through `sign_in_with_apple` 8.2.0, then Supabase Auth's ID-token
sign-in, the same shape as Google on Android and iOS:

1. `PluginAppleIdTokenSource` (`lib/src/services/apple_id_token_source.dart`) makes a fresh nonce for each attempt
   (`AppleSignInNonce`: 32 bytes from `Random.secure`, base64url), asks Apple for the `email` and `fullName` scopes
   with the nonce's SHA-256 (lowercase hex), and accepts the identity token only when its `nonce` claim is that hash.
   Closing the sheet (`AuthorizationErrorCode.canceled`) returns null; every other plugin error is a plain failure;
   nothing from the plugin (token, code, email, name, Apple's message) is logged.
2. `SupabaseAuthRepository.signInWithApple` sends `signInWithIdToken(provider: OAuthProvider.apple, idToken, nonce:
   raw)`. Supabase Auth verifies Apple's signature, issuer, expiry, the audience (the bundle ID must be among the
   Apple provider's client IDs) and the nonce (SHA-256 of the raw value = the token's claim), and finds or creates
   the user. No access token, no authorization code, no Service ID, key or client secret is involved on the device.
3. The session is not access until the same Single Active Device claim as every sign-in succeeds
   (`_authorizeProviderSession`, shared with Google; `claim: true`, identity published only after the claim). A
   refused or superseded claim ends the local session.
4. Apple sends the user's name only the first time an Apple ID authorizes the app, and never in the ID token, so the
   profile the database creates for a new Apple user has an empty name. Right after the claim, the name Apple shared
   is written into the profile **only when that profile was read and its name is empty**, and only while the
   session still belongs to the account this sign-in authorized. A write that fails does not undo the sign-in; the
   name then stays empty and the user can set it in Edit Profile. Apple's review guidance also asks apps not to ask
   again for a name or email that Sign in with Apple already provided, which is why the name is taken from Apple.
5. The flow is a separate capability, `AppleSignInCapability` (`auth_repository.dart`, like
   `GoogleRedirectSignInCapability`), so `AuthRepository` and its many test doubles are unchanged.
   `AuthViewModel.signInWithApple` runs it as one sign-in operation; `AppleSignInFlow` (shared by Login and Sign-up)
   maps the result: Home, email verification, silent (cancel, or a sign-in displaced by another device), or a
   localized message (`appleSignInUnavailable`, `appleSignInNetworkError`, `authTooManyRequests`,
   `appSessionCheckFailed`, `authSessionExpired`, otherwise `appleSignInFailed`). Supabase failures map through the
   same rules as Google's (`AuthFailure.fromSupabaseAppleSignIn`; no server text reaches a screen).
6. Login and Sign-up view models keep one sign-in at a time: Apple, Google, email and phone each refuse to start
   while another runs.

Session restoration and logout need nothing Apple-specific: the plugin keeps no signed-in state, Supabase holds the
session, a restored session goes through the same session check as every account, and logout ends the Supabase
session as for any account.

### Accounts, linking and Apple's private relay

- The same Apple ID always returns the same user (Apple's stable `sub`, stored by Supabase as the identity).
- Linking is Supabase's own automatic linking, as for Google: when the email in Apple's token is an existing
  account's email and is verified (Apple marks its emails verified), the Apple identity joins that account. One
  user, one profile; the app never matches or merges accounts itself.
- **"Hide My Email"**: the token carries an `@privaterelay.appleid.com` address that matches no existing account, so
  it starts a new account. That is by design and cannot be detected on the device. Joining such an account to an
  existing one needs manual identity linking (`linkIdentity`, a hosted Supabase setting that is off), which is not
  part of this task (FU-02B-MANUAL-LINKING below).
- Emails that Supabase or the app sends to a relay address are delivered only after the sending domain is registered
  with Apple (Certificates, Identifiers & Profiles → Services → Sign in with Apple for Email Communication). Until
  then, a recovery or email-change email to a relay address is dropped (FU-02B-RELAY-EMAIL).

### UI

Login and Sign-up show "Continue with Apple" (Arabic: "المتابعة باستخدام Apple") directly under the Google button,
only on the email tab where the Google button already is, and only when the build offers Apple. It uses the screens'
existing social button: the same size and outline as Google's, Apple's logo drawn with the plugin's own logo path, and
the logo and title in one colour (`colorScheme.onSurface`: black-ish in light mode, white-ish in dark mode, as Apple's
guidelines require). While Apple runs, its icon becomes the same-size progress indicator as Google's. The social
button label now scales down on one line when it does not fit (narrow screen, large text), on both screens; at
normal sizes nothing moves or changes.

## iOS configuration in the repository

- `ios/Runner/Runner.entitlements`: `com.apple.developer.applesignin` = `[Default]`, next to the existing
  `aps-environment`. All three Runner configurations already sign with this file.
- No `Info.plist` key, URL scheme or `AppDelegate` change is needed for the native flow.
- `ios/Runner/PrivacyInfo.xcprivacy` already declares Name, Email Address and User ID for app functionality.
- `pubspec.yaml`: `sign_in_with_apple: ^8.2.0` (lock: 8.2.0, `sign_in_with_apple_platform_interface` 2.0.0,
  `sign_in_with_apple_web` 3.0.0; nothing else in the lock changed). 8.2.x needs Flutter 3.44 / Dart 3.12 and
  supports Swift Package Manager and CocoaPods. Its Android module has an empty manifest (no activity, no permission)
  and adds `androidx.browser:browser:1.8.0`; Android never shows or calls it. Its web package registers a web
  plugin but is never called.
- Generated plugin registrants changed after `flutter pub get` (`macos/Flutter/GeneratedPluginRegistrant.swift`);
  they are not committed.

## Owner setup (each step needs the owner's own action or explicit approval)

Status (2026-12-01): steps 1 and 2 are in effect. The signed Profile build carries the Sign in with Apple
entitlement under team `XCQ42DUUP5`, and Supabase accepted Apple identity tokens for the bundle ID on the iPhone,
which it refuses while the provider is off or the bundle ID is missing from Client IDs (both fail closed). The exact
settings were not read back by an agent. Step 3 is not done.

1. **Apple Developer (capability change):** Certificates, Identifiers & Profiles → Identifiers → App ID
   `com.nmodigital.brokerwallet` (team `XCQ42DUUP5`) → enable **Sign in with Apple** ("Enable as a primary App ID")
   → Save. Building this branch with automatic signing would otherwise make Xcode add the capability by itself; do it
   consciously first. No Service ID, no Sign in with Apple key and no client secret are needed for the native iOS
   flow (they are only for a web or Android Apple sign-in, which this task does not add).
2. **Supabase (hosted auth setting; staging = production):** Authentication → Sign In / Providers → **Apple** →
   enable; **Client IDs** = `com.nmodigital.brokerwallet`; leave the OAuth secret empty (native only). Change nothing
   else. Without the bundle ID in Client IDs Supabase refuses every token (audience), and the app shows
   `appleSignInFailed`; with the provider off it shows `appleSignInUnavailable`. Both fail closed.
3. **Optional before a release:** register the email sending domain for Apple's private relay (FU-02B-RELAY-EMAIL).

## Mac validation plan (owner; nothing here was run by an agent)

The plan as written before the acceptance; the results are in the next section.

1. On the Mac, check out `feature/auth-apple-signin` (after the owner pushes it) and run `flutter pub get`.
2. Xcode 27.2, `ios/Runner.xcworkspace`, Runner target → Signing & Capabilities: Team **NMO Digital
   (XCQ42DUUP5)**, automatic signing. Expect **Sign in with Apple** and **Push Notifications** listed with no signing
   error. Do not commit the team ID or other Mac-only project changes unless decided separately.
3. Simulator smoke test (optional, signed in to an Apple ID in the simulator's Settings):
   `flutter run -d <simulator> --dart-define=APPLE_SIGN_IN_IOS=true` → Login shows "Continue with Apple"; the
   sheet opens; Cancel returns silently.
4. Real iPhone (the owner installs it): Profile build with the defines used for the Google acceptance plus
   `--dart-define=APPLE_SIGN_IN_IOS=true`. Record every case separately:
   - AP1 Login and Sign-up show the Apple button under Google, the same size; English and Arabic; light and dark.
   - AP2 Cancel on Apple's sheet → back on the screen, no message, no account created.
   - AP3 **New user** (creates a production account: owner approval first): an Apple ID new to the app, "Share My
     Email" → Home; the profile name is the Apple name; then an approved read-only integrity check (one user, one
     `apple` identity, one profile).
   - AP4 Returning sign-in: logout → Continue with Apple → the same account and profile.
   - AP5 Restart (force quit, reopen) → still signed in.
   - AP6 Logout → Welcome; signing in again works.
   - AP7 Single Active Device: the same account on a second device signs the iPhone out with the existing notice, and
     the other way round.
   - AP8 Sign-up screen's Apple button behaves exactly like Login's.
   - AP9 Linking (optional, production data): an Apple ID whose email is an existing confirmed Broker Wallet email
     account → signs in to that account (same name and data); integrity check shows one user with two identities.
   - AP10 "Hide My Email" (optional, creates another account): a new separate account with a relay address,
     expected.
   - AP11 No connection (airplane mode) → a message, no crash.
   - AP12 Regression: email/password sign-in and logout; Google on iOS if that build turns it on.

## Mac and iPhone acceptance (owner, recorded 2026-12-01)

Everything in this section was run and reported by the owner; no agent ran a build, a simulator, an iPhone or a
hosted query. Only the items listed as PASS were verified.

**Tests and builds on the owner's Mac** (`feature/auth-apple-signin`, code commit `25fe49e`):

- Tests: 132/132 PASS (owner-reported; the file list of the Mac run is not recorded here).
- iOS simulator build: PASS.
- Unsigned Profile build: PASS.
- Signed Profile build: PASS, signed with the NMO Digital team `XCQ42DUUP5` for development testing. The Mac's
  signing set-up (team selection, provisioning resources) stays on the Mac; the repository sets no
  `DEVELOPMENT_TEAM`.

**Real iPhone** (iPhone XS Max, iOS 18.7.9, the signed Profile build above, `APPLE_SIGN_IN_IOS=true`):

| Case | Result |
|---|---|
| AP1 Apple button on Login and Sign-up | PASS |
| AP2 Apple's native sheet opens; Cancel returns to the screen | PASS |
| AP4 Returning Apple sign-in reaches the same account | PASS |
| AP5 Cold restart keeps the session | PASS |
| AP6 Logout ends and releases the session | PASS |
| AP9 Apple identity joins an existing account that already had Email and Google identities | PASS |
| AP7, cross-provider form: the same account with Apple on the iPhone and Google on the Android phone; each sign-in signs the other device out, both directions | PASS |

**Supabase integrity** (owner-reported read-only check after the cases above): 5 users, 5 profiles, 8 identities, of
which one is `apple`; no duplicate users and no duplicate profiles. With one `apple` identity and AP9's link, no
separate Apple-only user exists.

**DEFERRED / NOT VERIFIED** (not run; none of them is claimed by this acceptance):

- AP3 New Apple user (an Apple ID new to the app, "Share My Email"; creates a production account, so it needs the
  owner's approval first, then a read-only integrity check).
- AP10 "Hide My Email" (creates a separate account with a private-relay address).
- AP7 in its same-provider form (Apple on both devices).
- AP8 the Sign-up screen's Apple sign-in end to end (AP1 covered the button on both screens).
- AP11 no connection (airplane mode).
- AP12 regression on the iPhone build (email/password sign-in and logout; Google on iOS).
- The AP1 sub-checks English/Arabic and light/dark, which were not reported separately.
- The profile name taken from Apple (needs AP3: Apple sends the name only on an Apple ID's first authorization).
- An App Store, TestFlight or release-configuration build.

## Release blockers

- **Apple-only Delete Account and Apple token revocation: mandatory release blockers, assigned to task 02D**
  (Authentication End-to-End). Apple-only accounts cannot delete themselves, as for Google-only accounts: the Worker's
  Delete Account needs a password re-check and refuses accounts without an email identity
  (`reauthentication_unsupported`, fail-closed). App Store guideline 5.1.1(v) requires in-app deletion, and for Sign
  in with Apple also **revoking the user's Apple tokens** through Apple's REST API (`/auth/revoke`), which needs a
  server-side Sign in with Apple key. Designed together with the Google-only deletion (FU-02B-DELETION).
- The scenarios listed above as DEFERRED / NOT VERIFIED, AP3 first.
- Sign in with Apple stays off by default (`APPLE_SIGN_IN_IOS` unset in the repository). Turning it on for iOS builds,
  and any App Store or TestFlight build, is the owner's decision.
- App Store guideline 4.8: any iOS build that sets `GOOGLE_SIGN_IN_IOS=true` must also set `APPLE_SIGN_IN_IOS=true`.

## Open follow-ups of task 02B

- **FU-02B-DELETION** (release blocker above, task 02D): Apple-only Delete Account with Apple token revocation.
  **Update 2026-12-02:** implemented as CODE + LOCAL_TESTED on `feature/auth-account-security` (server nonce bound
  to the challenge, Apple ID token verified in the Worker, authorization code exchanged and the refresh token revoked
  before anything is deleted; every account with an Apple identity must confirm with Apple). Still open until the
  owner creates the Sign in with Apple key, the migration and Worker are deployed and the iPhone flow is verified.
  `docs/ACCOUNT_DELETION_02D.md`.
- **FU-02B-CREDENTIAL-STATE**: Apple recommends checking `getCredentialState` at launch and signing out when the user
  stopped using their Apple ID with the app (Settings → Apple ID → Sign in with Apple). Not implemented: it adds a
  native call to the cold-start path and needs the Apple user ID kept per account; Apple's server-to-server
  notifications (consent revoked, account deleted) would be the server-side counterpart.
- **FU-02B-MANUAL-LINKING**: joining a "Hide My Email" account to an existing account (Supabase manual linking, a
  hosted setting, plus a signed-in "Link Apple" action). Not requested.
- **FU-02B-RELAY-EMAIL**: register the email sending domain with Apple so relay addresses receive Supabase emails.
- **FU-02B-ANDROID-WEB**: Sign in with Apple on Android or the web needs a Service ID, a key, the Supabase OAuth
  secret and a redirect flow; not part of this task.

## Evidence (Windows, 2026-11-30)

- New `test/auth/apple_sign_in_test.dart`: 43/43 PASS (repository on a real `SupabaseClient` behind a recorded HTTP
  layer, the plugin adapter against a fake request, the shared flow and view-model guards, the Login and Sign-up
  screens in English/Arabic, light/dark and a 280-pt screen at text scale 2, source guards).
- Mutation check: 7 deliberate defects, each caught by the named test (nonce claim check removed, raw nonce sent to
  Apple, a profile name overwritten, the name written before the claim, the Google guard ignoring a running Apple
  sign-in, Apple failures worded as Google, the Apple button left in the brand colour); every file restored byte for
  byte.
- `test/auth/phone_verification_test.dart`: the old guard "no Apple provider work" was rewritten for the approved
  task: `OAuthProvider.apple` and `OAuthProvider.google` only in the auth repository, the Apple plugin only in its
  token source and the logo widget, and the phone flow names no social sign-in.
- Regression: 1,345/1,345 PASS (`test/auth`, `test/account`, `test/app`, `test/profile`, `test/notifications`, the auth responsive test and the auth-related favorites, home, share and subscription files). Scoped `flutter analyze` of every changed Dart file: no issues.
