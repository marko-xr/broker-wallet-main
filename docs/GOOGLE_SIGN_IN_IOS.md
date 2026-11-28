# Google sign-in and sign-up (iOS)

Task 02A.2, 2026-11-28, branch `feature/auth-google-ios` (commit `b489557`, cut from
`integration/broker-wallet-development` `2621654`).
Status: **CODE + LOCAL_TESTED on Windows only; iOS client configured; NOT FUNCTIONAL with Supabase nonce validation
on (the owner's required setting).** Not built for iOS, not run on an iPhone, nothing hosted changed. The iOS path
stays off (`GOOGLE_SIGN_IN_IOS` unset), so Android and every other flow are unaffected.

## Owner setup (confirmed by the owner, 2026-11-28)

- Google Cloud project `broker-wallet` (number 285578142613) has all three OAuth clients: Web, Android and **iOS**
  (bundle `com.nmodigital.brokerwallet`). No new client may be created.
- The iOS client ID, verified by the owner, is `285578142613-gm518n0fh4ma483gvnlvn28ah6mht6hp.apps.googleusercontent.com`
  (a public identifier; project number 285578142613 = `broker-wallet`; different from the Web client).
- The Supabase Google provider is enabled. Whether the **iOS client ID is in its "Client IDs" list is not
  confirmed**. **"Skip nonce check" stays OFF** (owner policy; changing it needs a separate, justified approval).
- Repository state (verified 2026-11-28): `GOOGLE_IOS_CLIENT_ID_PREFIX = 285578142613-gm518n0fh4ma483gvnlvn28ah6mht6hp`
  in `ios/Flutter/GoogleSignIn.xcconfig`, included by `Debug.xcconfig` and `Release.xcconfig`. Expanding the Runner
  target's build settings the way Xcode does (a read-only script; Xcode itself was not run) gives, for **Debug,
  Release and Profile** alike: bundle ID `com.nmodigital.brokerwallet`; `GIDClientID` = the iOS client ID above; one
  Google URL scheme, `com.googleusercontent.apps.285578142613-gm518n0fh4ma483gvnlvn28ah6mht6hp`, which equals the
  reversed client ID the Google SDK requires. No project setting overrides the prefix, and `GoogleService-Info.plist`
  has no `CLIENT_ID` that the plugin would prefer.
- **iOS Google sign-in stays disabled**: the `GOOGLE_SIGN_IN_IOS` build flag must stay unset until checkpoint 2 below
  adds the app nonce. Built with the flag anyway, the locked SDK's tokens are expected to be rejected by Supabase
  (fails closed, no session).

## What b489557 changed

- Same flow as Android: `GoogleSignInFlow` → `AuthViewModel.signInWithGoogle` →
  `SupabaseAuthRepository.signInWithGoogle` → `signInWithIdToken` → the same `claim: true` Single Active Device
  authorization before any identity is published.
- `PluginGoogleIdTokenSource` knows the platform. Android: unchanged. iOS: on only with
  `--dart-define=GOOGLE_SIGN_IN_IOS=true`, plugin created without a client ID; `Info.plist` supplies the client ID and
  its URL scheme from one xcconfig value, so they cannot disagree (with `google_sign_in_ios` 5.9.0 a missing scheme
  raises an exception the plugin re-raises, which ends the app).
- A hard-coded Google URL scheme of an unrelated Google Cloud project (`460721646511-…`) was removed from `Info.plist`.

## Security finding: the locked SDK cannot pass Supabase nonce validation on iOS

- Locked: `google_sign_in` 6.3.0, `google_sign_in_ios` 5.9.0 (GoogleSignIn iOS SDK ~> 8.0), `google_sign_in_android`
  6.2.1 (legacy Google Sign-In for Android).
- `google_sign_in_ios` 5.9.0 has no nonce parameter; nonce support starts in 6.1.0 ("Adds support for the `nonce`
  parameter", GoogleSignIn 9.0). The iOS SDK puts its own nonce in the ID token, which the app can neither set nor read.
- Supabase: "Supabase Auth rejects the sign-in when the ID token has a nonce and `signInWithIdToken` doesn't pass one,
  unless the `Skip nonce check` option is enabled." With the owner's setting, every iOS sign-in from b489557 is
  expected to be rejected (not run). It fails closed: no session, no account change.
- Android works today only because legacy Android tokens carry no nonce, and Supabase accepts a token without a nonce
  when none is passed. Android therefore has no nonce replay protection now.
- "Skip nonce check" is one setting for the whole Google provider of the shared staging/production project: turning it
  on would stop nonce comparison for Android, iOS and web together. It is rejected.

## Options compared (official documentation, read 2026-11-28)

| Option | Nonce with "Skip nonce check" OFF | Android impact | Hosted changes | Verdict |
|---|---|---|---|---|
| A. Upgrade to `google_sign_in` 7.2.x (`google_sign_in_ios` 6.4.0, `google_sign_in_android` 7.2.x) | Yes: `initialize({clientId, serverClientId, nonce, hostedDomain})`; "nonce will be passed as part of any authentication requests". Supabase hashes the raw nonce (SHA-256, lowercase hex) and compares it with the token | Moves Android from the deprecated legacy API to Credential Manager; may also give Android nonce protection (the Android changelog does not mention nonce: verify in the plugin source). Needs the AGP upgrade (below) and a full Android re-acceptance | Only adding the iOS client ID to "Client IDs" | **Recommended** |
| B. Supabase browser OAuth (`signInWithOAuth`, redirect `brokerwallet://auth/callback`) | Not applicable (code exchange by Supabase) | None if used on iOS only, but two different Google flows | Google client secret stored in Supabase, Supabase callback URL on the Web client | Fallback only: browser UX showing the Supabase domain, completion and cancel detection through a deep link, a secret to manage |
| C. Own OAuth/PKCE client (e.g. AppAuth plugin) with an app nonce | Yes | New native dependency; its Android side requires build changes even if unused | iOS client ID in "Client IDs" | Not recommended: a hand-built OAuth client to own and review |
| D. Turn "Skip nonce check" on | Bypassed | Weakens Android too | Provider-wide security change | Rejected by the owner |

Version and platform facts for A (pub.dev changelogs): `google_sign_in_ios` 6.4.0 needs iOS 15 (the app targets 15.0)
and Flutter 3.47 / Dart 3.13 (installed: 3.47.2 / 3.13.2); `google_sign_in_android` 7.2.18 needs Flutter 3.41;
`google_sign_in_android` 7.0.4 moved its own build to AGP 8.12.1 and 7.2.6 to 8.13.1 (the minimum AGP for apps is not
stated; this project already found that AndroidX dependencies of that generation need AGP ≥ 8.12.1, which is why
`connectivity_plus` is pinned). The app is on AGP 8.11.1 with Gradle 8.14.5, which already supports AGP 8.12/8.13.

## Recommended approach (one production-grade path)

Two separately approved checkpoints; Supabase "Skip nonce check" stays OFF throughout.

1. **Android build-tool upgrade (own checkpoint):** `android/settings.gradle` AGP 8.11.1 → 8.13.x (Gradle 8.14.5 and
   Kotlin 2.3.10 stay). The R8 8.13.25 classpath pin, a workaround for AGP 8.11's R8, can then be reviewed. Owner runs
   the full Android build and a Samsung regression. Risk: other plugins (maps, Firebase, billing) and build warnings;
   that is why it is isolated.
2. **Google SDK migration (own checkpoint):** `google_sign_in` ^7.2.0. Rewrite only `PluginGoogleIdTokenSource`:
   `GoogleSignIn.instance.initialize(serverClientId: <web id> on Android, nonce: <hashed>)` once per process, then
   `authenticate()`; the access token through `authorizationClient` if Supabase still needs it. Nonce rule: a raw nonce
   from `Random.secure()` (32 bytes) per process, SHA-256 lowercase hex sent to Google, the raw value sent to
   `signInWithIdToken(nonce:)` only when the ID token's `nonce` claim equals that hash (a token without our nonce is
   sent without one, so an Android plugin that ignores the nonce does not break sign-in; a different nonce is
   refused). iOS keeps `GIDClientID` and the URL scheme from `Info.plist` (b489557's design). Tests and the D4 guard
   are updated; Android and iPhone device acceptance are repeated. Risk: `initialize` may be called only once, so the
   nonce is per process, not per attempt (the raw nonce never leaves the device except to Supabase over TLS).

## Owner actions (public identifiers only; no secret in Git or chat)

1. Done 2026-11-28: the existing iOS client ID was provided and configured in `ios/Flutter/GoogleSignIn.xcconfig`.
2. Confirm, or add with an approved hosted step, the iOS client ID in Supabase → Authentication → Providers → Google →
   Client IDs, after the Web client ID. Leave "Skip nonce check" OFF.
3. Approve, or decline, checkpoint 1 (AGP upgrade) as the next task.
4. Later, for the iPhone test: a Mac with Xcode and a signing team, and the iPhone's Google account as an OAuth test
   user while the OAuth app is in Testing.

## Release blockers on iOS

- Google sign-in on iOS cannot pass nonce validation until checkpoint 2.
- Google-only accounts cannot delete themselves (Android document, Known gaps).
- App Store guideline 4.8: an app that offers Google sign-in must also offer Sign in with Apple or an equivalent
  (task 02B).

## Evidence

- 2026-11-28 (b489557, Windows, agent-run): `test/auth/google_sign_in_test.dart` 29/29; with `auth_boundary_invariants`
  and `auth_repository_contract` 41/41; `flutter analyze` on the changed Dart files clean; `Info.plist` parses as XML.
- 2026-11-28 preflight: configuration read from the repository; SDK and Supabase facts from the pub.dev changelogs and
  API pages for `google_sign_in`, `google_sign_in_ios`, `google_sign_in_android` and
  `google_sign_in_platform_interface`, the Supabase Google guide and `signInWithIdToken` / `signInWithOAuth`
  references, and Android's Credential Manager implementation guide. No build, no test run, no hosted call.
- 2026-11-28 client configuration: build-setting expansion of `Info.plist` for Debug, Release and Profile (above);
  guard test D5 passes.
- Not run: iOS build, CocoaPods/SPM resolution, iPhone, any hosted step.
