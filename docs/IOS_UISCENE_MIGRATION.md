# iOS UIScene lifecycle (Xcode 27)

Updated 2026-11-30. Branch `fix/ios-uiscene-xcode27`, cut from `feature/auth-google-ios-v7` at `a9a3027`; the
code is commit `f95d5ca`. Integrated into `integration/broker-wallet-development` on 2026-11-30 (merge `e42e6d1` =
`834fdd7` + `a250f05`, no conflicts, merge tree equal to `a250f05`'s); open iOS items: `docs/GOOGLE_SIGN_IN_IOS.md`,
"Open items after the integration".
Status: **implementation milestone closed.** LOCAL_TESTED on the Xcode 27.2 simulator (owner, see "Simulator
acceptance" below). **Not DEVICE_VERIFIED** as a whole: on a real iPhone (XS Max, iOS 18.7.9, Profile build of
`f470c70` with Xcode 27.2; owner, 2026-11-30) only the Google sign-in cases with an existing Google account ran, all
PASS (`docs/GOOGLE_SIGN_IN_IOS.md`, "iPhone acceptance"); new-user sign-up is NOT VERIFIED, and the other device
checks and APNs are NOT TESTED. BUG-IOS-RECOVERY-COLDSTART-EXPIRED: **closed** (task 02, 2026-11-30). The cause was
the Dart startup order, not the UIScene change; the fix `d2baa7b` on `fix/ios-recovery-coldstart-expired` passed the
owner's simulator and real-iPhone checks and is merged into the development baseline (see the bug section below).

## Why

From Xcode 27 (iOS 27 SDK) Apple requires the UIScene lifecycle for UIKit apps, and the Flutter breaking-change page
says Flutter apps built with Xcode 27 that do not adopt it fail to launch
(<https://docs.flutter.dev/release/breaking-changes/uiscenedelegate>). The owner's Xcode 27.2 build of `a9a3027`
passed, but `Info.plist` had no scene manifest. The Flutter tool's automatic migration (Flutter 3.41+) only rewrites an
unmodified template `AppDelegate`; ours has custom launch code, so it had to be migrated by hand.

## Change

- `ios/Runner/Info.plist`: adds `UIApplicationSceneManifest` exactly as the Flutter 3.47.2 migrator writes it
  (`packages/flutter_tools/lib/src/migrations/uiscene_migration.dart`): one scene (`UIApplicationSupportsMultipleScenes`
  false), `UIWindowScene`, delegate `FlutterSceneDelegate`, configuration `flutter`, storyboard `Main`.
  `UIMainStoryboardFile` stays, as the migrator keeps it. Every other key is byte-identical.
- No `SceneDelegate.swift`: the app has no UI-state logic, so the optional subclass (and the `project.pbxproj` change
  it needs) is not required.
- `ios/Runner/AppDelegate.swift`:
  - Conforms to `FlutterImplicitEngineDelegate`; plugins register in `didInitializeImplicitFlutterEngine` with
    `engineBridge.pluginRegistry` (the guide's and the 3.47.2 template's code).
  - The Scanner backup-exclusion channel (`com.example.broker_wallet/backup_exclusion`) moved into that callback, on
    `engineBridge.applicationRegistrar.messenger()`. Under UIScene `window` is nil at launch, so the old
    `window?.rootViewController` lookup would have skipped the channel silently; the Dart guard would then get
    `MissingPluginException` and return `false`, leaving scanned files in the iCloud backup. Name and handler are
    unchanged.
  - `FLTFirebaseMessagingPlugin.configureNotificationCenterDelegate()` runs before `super`. Apple requires the
    notification-centre delegate before launch ends, and under UIScene plugins register later. This is the call that
    the firebase_messaging 16.5.0 README ("iOS apps using UIScene") and its example app make.
  - `FirebaseApp.configure()` and the Maps key are unchanged and still run first.

## Lifecycle review

Sources read: the Flutter 3.47.2 engine in `C:\Flutter\engine` (`FlutterSceneLifeCycle.mm`,
`FlutterPluginAppLifeCycleDelegate.mm`, `FlutterViewController.mm`) and the locked plugin versions in the pub cache.

- **Google sign-in URL callback.** google_sign_in_ios 6.4.0 registers with `addSceneDelegate` and implements
  `scene(_:openURLContexts:)`, which calls `GIDSignIn.handle`. app_links comes first in plugin order but returns `false`
  by default (`defaultUrlHandling = .never`), so the URL still reaches Google, as it did through
  `application(_:open:options:)` before. On iOS 15+ the Google SDK normally completes through
  `ASWebAuthenticationSession`, so this URL path is the fallback.
- **Supabase `brokerwallet://` links.** app_links 7.2.1 is scene-aware: a cold start arrives in
  `scene(_:willConnectTo:options:)` (initial link), a running app in `scene(_:openURLContexts:)`.
  `FlutterDeepLinkingEnabled` stays false, so the engine does not route links. There are no universal links (no
  associated-domains entitlement).
- **Notifications.** firebase_messaging 16.5.0 is scene-aware: `scene(_:willConnectTo:options:)` reads
  `notificationResponse` for `getInitialMessage`, and a second setup call is guarded. The APNs token and
  `didReceiveRemoteNotification` are app-level callbacks, still delivered to the app delegate and proxied by
  swizzling (`FirebaseAppDelegateProxyEnabled` true). FCM owns the notification-centre delegate before and after.
  flutter_local_notifications 19.5.0 is not scene-aware and reads no launch options.
- **Plugins that are not scene-aware.** Flutter 3.47.2 sends them `application:didFinishLaunchingWithOptions:` (empty
  options) when the storyboard's `FlutterViewController` is created, and forwards app-state and URL events as
  fallbacks. Its conditions hold here: a `FlutterAppDelegate` subclass, the `Main` storyboard and the implicit-engine
  callback.
- **Window access.** Plugins that present UI use `registrar.viewController` (google_sign_in_ios, image_picker_ios,
  url_launcher_ios), the connected scenes (share_plus) or the key window of `UIApplication.windows` (file_picker).
  None uses the app delegate's `window`.
- **Upstream note, no effect found.** firebase_messaging implements `scene:willConnectToSession:options:` as `void`
  while Flutter's protocol returns `BOOL`. It runs after app_links, which has already read the URL, and engine deep
  linking is off.

## Checks run (Windows, 2026-11-30)

- One static script: `Info.plist` is well-formed; only `UIApplicationSceneManifest` was added and the 32 earlier keys
  are byte-identical; the manifest holds the values above. `AppDelegate.swift`: conformance, registration through
  `engineBridge`, the channel on the engine messenger with the handler body identical to `a9a3027`, launch order
  Firebase → Maps → FCM delegate → `super`, no `window` access. Both files are uniformly CRLF; `git diff --check` is
  clean.
- The text patterns of the source-guard tests that read these files were checked by reading
  (`test/notifications/ios_push_config_test.dart`, `test/scanner/scanner_source_guards_test.dart`,
  `test/image_to_pdf/image_pdf_source_guards_test.dart`, D6 in `test/auth/google_sign_in_test.dart`). They were not run.
- Swift was not compiled (no Swift toolchain on Windows). `import firebase_messaging` names the same module that the
  generated plugin registrant imports (`@import firebase_messaging`).

## Simulator acceptance (owner, Mac, Xcode 27.2; recorded 2026-11-30)

The owner ran `f95d5ca` on the Xcode 27.2 iOS simulator. This is simulator evidence, not a real-device result.

| Area | Result |
|---|---|
| Xcode 27.2 simulator build | PASS |
| App startup under UIScene | PASS |
| Lifecycle (background / foreground) | PASS |
| Google sign-in: sheet presentation and cancellation | PASS |
| Scanner backup exclusion (`com.example.broker_wallet/backup_exclusion`) | PASS |
| Password-recovery link, cold start, **expired** link | **FAIL** on `f95d5ca`. Fixed in `d2baa7b` and PASS there on the simulator and a real iPhone XS Max (owner): BUG-IOS-RECOVERY-COLDSTART-EXPIRED below |
| Google sign-in completed with an account (needs the iOS client ID in Supabase "Client IDs") | NOT TESTED |
| `brokerwallet://` links while the app is running, and a valid recovery link | NOT REPORTED |
| Maps, camera, photo picker, share sheet, file picker | NOT REPORTED |
| Real iPhone (any check above) | NOT TESTED in this run. Later, on a real iPhone XS Max (iOS 18.7.9, Profile build of `f470c70`), the Google sign-in cases passed with an existing Google account (owner, 2026-11-30; `docs/GOOGLE_SIGN_IN_IOS.md`, "iPhone acceptance") |
| Push notifications / APNs (token, delivery, taps, `getInitialMessage`) | NOT TESTED: no APNs key (the Apple Developer organization membership is active, owner 2026-11-30) |

## Bug: BUG-IOS-RECOVERY-COLDSTART-EXPIRED

Status (2026-11-30, task 02): **CLOSED.** Root cause found from source and fixed in `d2baa7b` on
`fix/ios-recovery-coldstart-expired` (cut from `a65d849`): LOCAL_TESTED on Windows, then PASS in the owner's checks on
the Xcode 27.2 simulator and a real iPhone XS Max, so **DEVICE_VERIFIED for the tested scenarios** ("Owner acceptance
of the fix" below). Merged into `integration/broker-wallet-development` (local merge commit, not pushed). Not
PRODUCTION_READY. Two older issues the owner saw during the acceptance are deferred follow-ups, not failures of this
fix ("Deferred follow-ups" below).

- **Seen:** Xcode 27.2 simulator, `f95d5ca`. Opening an **expired** password-recovery link
  (`brokerwallet://auth/reset-password`, see `docs/PROJECT_STATE.md`) while the app is not running (cold start)
  fails. The exact symptom and logs were never recorded; from the code the expected symptom is that the app starts
  as if no link was opened (Welcome or Sign In, or Home when signed in), with no "This link no longer works" screen.
- **Root cause (startup order in Dart, proven from source):**
  1. The launching link reaches app_links natively and is stored as its initial link (iOS: the scene's
     `willConnectToSession` options, which Flutter 3.47.2's `FlutterPluginSceneLifeCycleDelegate` forwards, or
     replays, to plugins; app_links registers first and returns false, so the options reach it unchanged).
  2. Supabase's deep-link observer sees it first but, by design, `supabaseShouldExchangeAuthCallback` declines every
     error callback. So no `AuthException` is thrown and nothing is published on `onAuthStateChange`; the lead about
     a stream error is ruled out.
  3. The only route into the app for that link is `AuthCallbackCoordinator`. `SupabaseBootstrapService.initialize`
     starts it inside `initializeAppServices()`, **before `runApp`**, and it reads `getInitialLink()` right there.
     It published the classified error on a broadcast `StreamController`.
  4. Its only consumer for this link, `PasswordRecoveryViewModel`, subscribes in its constructor, which runs only when
     `runApp` builds the provider tree. A broadcast stream drops an event nobody listens to, so the link was lost;
     the coordinator's de-duplication then discarded the second copy that the stream delivers.
- **Not caused by UIScene:** the Dart sources are identical between `a9a3027` (before UIScene) and `a65d849` (only
  `AppDelegate.swift` and `Info.plist` differ), and the ordering dates from `861e76c` / `50cf0a9` (2026-09-12/13).
  By the code the same loss happens on Android and on iOS before UIScene. The 2026-09-13 Android acceptance recorded
  a valid link at cold start and reused/invalid links, not an expired link at cold start (source reading of the
  record; not re-tested).
- **Fix (`lib/src/services/auth_callback_coordinator.dart`):** a callback at the password-recovery address that
  arrives while nobody listens is held (at most one) and handed to the first listener, once. Ownership is the
  address alone, as everywhere else in recovery (no clock, no parameter). Every other callback that arrives with
  nobody listening is still dropped, so Email Change cannot see a stale error. While a listener exists nothing is
  held, so the warm path is unchanged. Supabase still owns every session-bearing link (valid recovery included); no
  session, Supabase setting, route, screen or string changed. The test seam `forTesting` gained an `initialLink`.
- **Tests (Windows, fakes only):** 9 new tests in `test/auth/password_recovery_test.dart`, group "Cold start from a
  recovery link" (expired link signed out and signed in, link arriving on the stream first, OS duplicate claimed
  once, first listener only, general-address callbacks still not held, valid link stays with Supabase, launch
  without a link, live delivery after start). One focused run: `password_recovery_test.dart` 49,
  `email_change_callback_test.dart` 22, `password_ui_test.dart` 12, **83/83 pass**; `flutter analyze` of the two
  changed files: no issues.
- **Behaviour kept as before, for the owner to know:** on the dead-link screen "Back to sign in" ends the recovery,
  which signs out any local session. A user who was signed in and opens an expired recovery link therefore lands on
  Sign In, signed out. That was already the warm-path behaviour; this fix only makes the cold start reach it.

### Mac / iOS validation of the fix (owner)

Build `fix/ios-recovery-coldstart-expired` at its fix commit with Xcode 27.2 (`flutter pub get` only; no dependency
changed). On the iPhone use a **Profile** build, as for the Google acceptance: an iOS debug build cannot be cold
started by a link without Flutter tooling attached. "Cold start" means the app was swiped away from the app
switcher first. Expected dead-link screen: "This link no longer works", "Send a new link", "Back to sign in"
(Arabic: "هذا الرابط لم يعد صالحًا", "إرسال رابط جديد", "العودة إلى تسجيل الدخول").

Simulator:

1. Signed out, cold start with the error redirect opened directly (no Supabase involved):
   `xcrun simctl openurl booted "brokerwallet://auth/reset-password?error=access_denied&error_code=otp_expired&error_description=Email+link+is+invalid+or+has+expired"`.
   Expect the dead-link screen after the splash and no crash; report any Welcome or Home frame seen before it. Then
   "Back to sign in" → Sign In.
2. The same with the parameters in the fragment (`brokerwallet://auth/reset-password#error=access_denied&error_code=otp_expired`).
3. Signed in, cold start with the link of step 1: the dead-link screen, not Home. "Send a new link" opens the reset
   request; "Back to sign in" lands on Sign In (signed out, see above).
4. Warm: app open, then backgrounded; open the link of step 1 each time. The dead-link screen each time.
5. A general-address error, cold start: `xcrun simctl openurl booted "brokerwallet://auth/callback?error=access_denied&error_code=otp_expired"`.
   Expect the normal start with no dead-link screen (unchanged; it belongs to Email Change).
6. Plain launch from the icon: normal Welcome/Sign In or Home; email login works.

Real iPhone XS Max (Profile build):

7. Forgot Password, then tap the link from the email once and complete or cancel; then swipe the app away and tap
   the **same** link again (a used link returns the same expired error), or wait out the link lifetime. Expect the
   dead-link screen. Repeat in Arabic.
8. A **new** reset email, link tapped with the app swiped away: the new-password form, a valid password completes
   and lands on Sign In; the new password signs in (valid-link regression).
9. Plain launch, email login and logout, and the Google sign-in with the existing account if the build has
   `GOOGLE_SIGN_IN_IOS=true` (regression).

Optional, to record the original symptom that was never captured: step 1 on a build of `a65d849`. Report the result
of each step; the bug closes only on the owner's device result.

### Owner acceptance of the fix (recorded 2026-11-30)

The owner's report on `fix/ios-recovery-coldstart-expired` at `d2baa7b`. No agent saw the simulator, the device, a
log or a hosted row. The cold-start checks were reported together, not step by step, so they are recorded as the
groups below.

| Check | Result |
|---|---|
| Xcode 27.2 simulator: cold start from an expired recovery link | PASS |
| Real iPhone XS Max: cold start from an expired recovery link | PASS |
| Valid recovery link against a mock server | PASS |
| Complete real Gmail recovery flow: Forgot Password → email received → link opened → password changed → sign-in with the new password | **OWNER-VERIFIED PASS** (the owner, personally) |

- The real Gmail flow used the shared Supabase project (staging is production): Supabase sent the email, and the
  password of the account used was changed. That was the owner's own action; no agent made a hosted change.
- The report did not state the iPhone build configuration or iOS version, or which device ran the Gmail flow.
- Not run: an expired link at cold start on Android, which takes the same Dart path (a one-step check on the
  Samsung, not a blocker).

### Deferred follow-ups (older than the fix; not failures of it)

During the acceptance the owner saw two issues that existed before this fix and lie outside it. They do not reopen
this bug. Each is deferred to its own future task. The owner's exact observations are not recorded in the
repository. The source notes below are starting points for that task, not confirmed causes.

- **FU-02-RECOVERY-NAVIGATION (navigation).** A navigation issue in the recovery flow. Source note: on the dead-link
  screen "Back to sign in" ends the recovery and signs out any local session, on both the cold and the warm path
  ("Behaviour kept as before" above).
- **FU-02-RECOVERY-REPEATED-LINK (repeated link).** An issue when a recovery link is opened again. Source note:
  `AuthCallbackCoordinator._handle` ignores a link identical to the last one it handled, for the life of the app
  process (`_lastHandled`, already present in `a65d849` and unchanged by the fix), so the same link opened twice in
  one process is delivered once.

## Mac verification still open (owner)

On the simulator, check 1 (build), 2 (startup), 3 and 6 passed, and so did the Google presentation and cancel of
check 5. The two "no warning" points of checks 1 and 2 were not reported separately. On a real iPhone XS Max (iOS
18.7.9; Profile build of `f470c70` with Xcode 27.2; owner, 2026-11-30) check 5, Google sign-in and cancel, passed
with an existing Google account (`docs/GOOGLE_SIGN_IN_IOS.md`, "iPhone acceptance"; new-user sign-up NOT VERIFIED).
The app ran on the device for it, but checks 2–4 and 6–8 were not reported there. For check 4, an expired recovery
link at cold start passed on the simulator and the iPhone with the fix, and so did the real Gmail recovery flow (bug
section above); Email Change links were not reported.
Everything else is still open.

1. Xcode 27.2 / `flutter build ios`: compiles, and the Flutter tool prints no UIScene migration warning.
2. Launch on an iPhone: the app starts. The console has no "UIApplicationDelegate is setting up the UIWindow" warning.
3. Background → foreground: the app resumes, and Dart sees the lifecycle change.
4. Supabase `brokerwallet://` links, cold start and while running (password recovery, email change).
5. Google sign-in and cancel (build with `GOOGLE_SIGN_IN_IOS=true`, see `docs/GOOGLE_SIGN_IN_IOS.md`).
6. Scanner: the scanner folder is excluded from backup (`excludeFromBackup` returns true; no `MissingPluginException`).
7. Notifications: the permission prompt appears when a reminder is set. Push delivery, taps and `getInitialMessage`
   wait for the APNs key (the Apple Developer organization membership is active, owner 2026-11-30; no key is
   recorded yet).
8. Maps, camera, photo picker, share sheet and file picker open correctly.

On Windows, the source guards above can be run with
`flutter test test/notifications/ios_push_config_test.dart test/scanner/scanner_source_guards_test.dart test/image_to_pdf/image_pdf_source_guards_test.dart test/auth/google_sign_in_test.dart`.
