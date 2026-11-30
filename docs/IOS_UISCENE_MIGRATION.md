# iOS UIScene lifecycle (Xcode 27)

Updated 2026-11-30. Branch `fix/ios-uiscene-xcode27`, cut from `feature/auth-google-ios-v7` at `a9a3027`; the
code is commit `f95d5ca`. Integrated into `integration/broker-wallet-development` on 2026-11-30 (merge `e42e6d1` =
`834fdd7` + `a250f05`, no conflicts, merge tree equal to `a250f05`'s); open iOS items: `docs/GOOGLE_SIGN_IN_IOS.md`,
"Open items after the integration".
Status: **implementation milestone closed.** LOCAL_TESTED on the Xcode 27.2 simulator (owner, see "Simulator
acceptance" below). **Not DEVICE_VERIFIED** as a whole: on a real iPhone (XS Max, iOS 18.7.9, Profile build of
`f470c70` with Xcode 27.2; owner, 2026-11-30) only the Google sign-in cases with an existing Google account ran, all
PASS (`docs/GOOGLE_SIGN_IN_IOS.md`, "iPhone acceptance"); new-user sign-up is NOT VERIFIED, and the other device
checks and APNs are NOT TESTED. One open bug, BUG-IOS-RECOVERY-COLDSTART-EXPIRED.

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
| Password-recovery link, cold start, **expired** link | **FAIL**: open bug BUG-IOS-RECOVERY-COLDSTART-EXPIRED below |
| Google sign-in completed with an account (needs the iOS client ID in Supabase "Client IDs") | NOT TESTED |
| `brokerwallet://` links while the app is running, and a valid recovery link | NOT REPORTED |
| Maps, camera, photo picker, share sheet, file picker | NOT REPORTED |
| Real iPhone (any check above) | NOT TESTED in this run. Later, on a real iPhone XS Max (iOS 18.7.9, Profile build of `f470c70`), the Google sign-in cases passed with an existing Google account (owner, 2026-11-30; `docs/GOOGLE_SIGN_IN_IOS.md`, "iPhone acceptance") |
| Push notifications / APNs (token, delivery, taps, `getInitialMessage`) | NOT TESTED: no APNs key (the Apple Developer organization membership is active, owner 2026-11-30) |

## Open bug: BUG-IOS-RECOVERY-COLDSTART-EXPIRED

- **Seen:** Xcode 27.2 simulator, `f95d5ca`. Opening an **expired** password-recovery link
  (`brokerwallet://auth/reset-password`, see `docs/PROJECT_STATE.md`) while the app is not running (cold start)
  fails.
- **Not recorded yet:** the exact symptom and logs; whether the same link fails on `a9a3027` (before UIScene) or on
  Android; whether a valid link or a running app behaves correctly.
- **Cause:** UNKNOWN. It is not attributed to the UIScene change until that comparison is made.
- **Leads, unverified:** the cold-start path is app_links `scene(_:willConnectTo:options:)` → initial link → the
  Supabase deep-link observer. An expired link reaches the app as an `AuthException` that Supabase re-publishes as an
  *error on `onAuthStateChange`*, not as a thrown exception (see the known trap in `CLAUDE.md`).
- **Scope:** a separate task and branch. Nothing in this milestone changes it.

## Mac verification still open (owner)

On the simulator, check 1 (build), 2 (startup), 3 and 6 passed, and so did the Google presentation and cancel of
check 5. The two "no warning" points of checks 1 and 2 were not reported separately. On a real iPhone XS Max (iOS
18.7.9; Profile build of `f470c70` with Xcode 27.2; owner, 2026-11-30) check 5, Google sign-in and cancel, passed
with an existing Google account (`docs/GOOGLE_SIGN_IN_IOS.md`, "iPhone acceptance"; new-user sign-up NOT VERIFIED).
The app ran on the device for it, but checks 2–4 and 6–8 were not reported there. Everything else is still open.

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
