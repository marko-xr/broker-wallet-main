# Android Gradle plugin upgrade 8.11.1 → 8.13.2

Task: Android AGP compatibility upgrade (2026-11-28/29), branch `chore/android-agp-8.13.2`, cut from the development
baseline `integration/broker-wallet-development` `2621654`. Purpose: lift the AGP blocker in front of the
`google_sign_in` 7.2.x migration (7.x needs AGP 8.12.1). `google_sign_in` itself is **not** upgraded here.

## Change

| File | Change | Why |
|---|---|---|
| `android/settings.gradle` | `com.android.application` `8.11.1` → `8.13.2`; the R8 pin comment now states the 8.13.2 facts | The upgrade itself |
| `android/build.gradle` | `pluginCompileSdkFloor`: raises the compile-time SDK of four named plugin modules to 34 through AGP's `androidComponents.finalizeDsl` | AGP 8.13 library AAR metadata check (below) |
| `test/auth/google_sign_in_test.dart` | D4 source guard: still requires `google_sign_in: ^6.`, now expects AGP `8.13.2` | The guard pinned the old AGP literal |

Unchanged on purpose: Gradle wrapper 8.14.5, Kotlin Gradle plugin 2.3.10, `com.google.gms.google-services` 4.4.2,
the R8 pin `com.android.tools:r8:8.13.25`, the app's `compileSdk`/`targetSdk` 36 and `minSdk` 24, NDK
`29.0.14206865`, Java 17, `gradle.properties`, signing, `pubspec.yaml`, `pubspec.lock` and every plugin version.

The R8 pin was added while the app was on AGP 8.11.1 (bundled R8 8.11.18), whose Kotlin metadata reader stops at
2.2. AGP 8.13.2 bundles R8 8.13.19 (read from `builder-8.13.2.jar`), which Google lists with Kotlin 2.3 support.
The pin (8.13.25) is a later patch of the same line; it stays so this task does not also change the dexer. Removing
it is optional later work.

## Compatibility

| Component | Project | Requirement | Source | Result |
|---|---|---|---|---|
| Gradle | 8.14.5 | AGP 8.13: minimum 8.13 | AGP 8.13 release notes | OK |
| JDK | 17.0.10 (Android Studio JBR) | AGP 8.13: JDK 17 | AGP 8.13 release notes | OK |
| SDK Build Tools | 35.0.0 and 36.0.0 installed | AGP 8.13: minimum 35.0.0 | AGP 8.13 release notes | OK |
| App compileSdk / targetSdk | 36 / 36 | AGP 8.13: maximum API 36.1 | AGP 8.13 release notes | OK |
| Kotlin Gradle plugin | 2.3.10 | KGP 2.3.10 supports AGP 8.2.2–9.0.0, Gradle 7.6.3–9.0.0 | kotlinlang.org Gradle compatibility table | OK |
| Kotlin 2.3 metadata in R8 | pin 8.13.25 | Kotlin 2.3 needs R8 8.13.19+ (AGP 8.13.2) | developer.android.com/build/kotlin-support | OK |
| Flutter 3.47.2 tooling | – | AGP error below 8.11.1, warning below 9.0.1; Gradle error below 8.14.0; KGP error below 2.2.20; Java 17 | `flutter_tools` `DependencyVersionChecker.kt`, `gradle_utils.dart` (AGP 8.13.x ↔ Gradle 8.13+) | OK (the existing "support will soon be dropped" warnings for AGP < 9.0.1, Gradle < 9.1.0 and Kotlin < 2.3.20 remain, as before) |

Android plugins: AGP comes from the root `settings.gradle` plugins block, so a plugin's own `buildscript` AGP line
does not apply. First-party plugins in the lock (`google_maps_flutter_android` 2.19.12, `in_app_purchase_android`
0.5.5, `image_picker_android`, `url_launcher_android`, `video_player_android`, `shared_preferences_android`,
`flutter_plugin_android_lifecycle`) are themselves built against AGP 8.13.1; `flutter_secure_storage` 10.3.1 declares
8.13.2. Every plugin with an Android build file declares a `namespace` (`path_provider_android` 2.3.1 has no
Android folder; it reaches the platform through `jni`).

Resolved dependency graphs of the app (`:app:dependencies`, `releaseRuntimeClasspath` and `debugRuntimeClasspath`)
are **byte-identical** under AGP 8.11.1 and under AGP 8.13.2 with the fix: Firebase (BoM 34.4.0), Maps, Play Billing,
`play-services-auth` (Google sign-in) and every other library resolve to the same versions.

Gradle warnings (`help --warning-mode all`, AGP number normalised): **no new warning**. AGP 8.13.2 removes 23
plugin deprecation warnings (Groovy space-assignment of `compileSdk`/`minSdk`). The remaining warnings are
pre-existing: Groovy space-assignment in `android/app/build.gradle` and plugins (Gradle 10 removal), `jcenter()` in
`flutter_pdfview`, and "Unsupported Kotlin plugin version" from Flutter's own included build `:gradle`.

## AGP 8.13 library AAR metadata check

**Root cause.** The first debug build on AGP 8.13.2 failed in `:fluttertoast:checkDebugAarMetadata`. AGP 8.13.0
lists "Run CheckAarMetadataTask in library projects when building an AAR" (issue 231712094) as a fixed issue. Measured
in the export: the AAR metadata check ran 2 tasks (the app only) on AGP 8.11.1 and passed; on AGP 8.13.2 it runs 76
tasks (every module, debug and release), and 8 of them failed, in four plugin modules.

The Flutter Gradle plugin adds the Flutter embedding (`io.flutter:flutter_embedding_debug` / `_release`, engine
`a804b261`, Flutter 3.47.2) to every plugin module. Its AndroidX libraries declare `minCompileSdk` in
`META-INF/com/android/build/gradle/aar-metadata.properties`. The four plugins declare no AndroidX dependency of their
own (`fluttertoast` declares only `kotlin-stdlib-jdk7`).

| Module | Locked version | Declared compileSdk | Effective before → after | Culprit libraries (minCompileSdk) | Required |
|---|---|---|---|---|---|
| `fluttertoast` | 8.2.14 | 33 | android-33 → android-34 | activity 1.8.1, annotation-experimental 1.4.0, core 1.13.1, core-ktx 1.13.1, exifinterface 1.4.1, fragment 1.7.1, lifecycle-* 2.7.0 (7 artifacts), window 1.2.0, window-java 1.2.0 (all 34) | 34 |
| `geocoding_android` | 3.3.1 | 33 | android-33 → android-34 | the same 15 libraries (34) | 34 |
| `video_thumbnail` | 0.5.6 | 33 | android-33 → android-34 | the same 15 libraries (34) | 34 |
| `syncfusion_flutter_pdfviewer` | 30.2.7 | 31 | android-31 → android-34 | the same 15 (34), plus arch core-runtime 2.2.0, profileinstaller 1.3.1, savedstate 1.2.1, tracing 1.2.0, window.extensions.core 1.0.0 (33) | 34 |

minSdk and targetSdk of these modules are unchanged (19/33, 16/–, 16/–, 16/–). The other 33 library modules (14 on
34, 4 on 35, 15 on 36) and the app (36) are untouched.

**Metadata gate, not a code incompatibility.** On AGP 8.13.2 without the fix, all four modules compile
(`compileDebugSources`, `compileReleaseSources`) and pass `verifyReleaseResources` against their own SDK (33/31);
only the AAR metadata tasks fail. With the fix they compile and verify against 34 (every task executed, none from
cache), and all 76 AAR metadata tasks pass.

**Fix.** `android/build.gradle` maps exactly these four project names to 34 and, when such a project applies
`com.android.library`, raises `compileSdk` in AGP's `androidComponents.finalizeDsl` callback, the AGP API for
changing DSL values before they are locked (no `afterEvaluate`). It never lowers a value and touches no other
module. Not done: disabling the check, editing the pub cache, forcing dependency versions, a blanket override of all
plugins, or upgrading the four packages (not needed: the targeted correction is sufficient). Remove an entry when its
plugin declares 34 or later.

## Verification

| Check | Result |
|---|---|
| Gradle configuration, `buildEnvironment`, `help --warning-mode all` (AGP 8.13.2) | PASS, no new warning |
| App `releaseRuntimeClasspath` / `debugRuntimeClasspath` vs AGP 8.11.1 | Byte-identical |
| AAR metadata checks, all modules, debug + release (76 tasks) | PASS with the fix (8 failures without it) |
| Four modules: compile debug + release, `verifyReleaseResources` at compileSdk 34 | PASS |
| `flutter test test/auth/google_sign_in_test.dart` (includes the D4 guard) | 26/26 PASS |
| `flutter build apk --debug` (2026-11-29, clean export) | PASS, `assembleDebug` 1,541 s (cold cache) |
| `flutter build apk --release` (2026-11-29, same export) | PASS, `assembleRelease` 873 s, 139.5 MB |
| Store-compliance hook on both builds (Android-only command, export) | Let both run: 0 critical; never overridden |

Earlier attempts, for the record: the first debug build (before the fix) stopped at the AAR check; a second one
(with a rejected blanket prototype of the fix) ran C: out of disk space in `mergeExtDexDebug`. The owner freed disk
space; both final builds ran from a fresh export of `2621654` with exactly the working-tree files of this commit.

### APK inspection (aapt2, apksigner, zipalign from build-tools 36.0.0; ELF headers read directly)

| Property | Debug APK | Release APK |
|---|---|---|
| Package / version | `com.nmodigital.brokerwallet`, versionCode 1, 1.0.0 | same |
| minSdk / targetSdk / compileSdk | 24 / 36 / 36 | 24 / 36 / 36 |
| Debuggable | yes | no |
| Signature | v2, one signer, `CN=Android Debug`, SHA-256 `6dcf852d…9ef39f61` | **the same debug certificate** (no `android/key.properties`; signing configuration unchanged) |
| 16 KB zip alignment (`zipalign -c -P 16`) | OK, 19 `.so`, 0 bad | OK, 21 `.so`, 0 bad |
| ELF `LOAD` alignment of 64-bit libraries | – | all 14 (arm64-v8a, x86_64) ≥ 16 KB; armeabi-v7a is 32-bit and outside the 16 KB rule |
| ABIs | arm64-v8a, armeabi-v7a, x86_64 | arm64-v8a, armeabi-v7a, x86_64 (armeabi-v7a despite `abiFilters`, as in 01F.1) |
| Google sign-in | `SignInHubActivity`, `GoogleSignInPlugin`, `play-services-auth` 21.2.0 | same |
| Play Billing | `ProxyBillingActivity`, `BILLING` permission, `InAppPurchasePlugin`, Billing 9.1.0 | same |
| Firebase Messaging | `FirebaseMessagingService` (BoM resolves to 34.17.0: messaging 25.1.1, firestore 26.5.0, as on AGP 8.11.1) | same |
| Maps | `com.google.android.geo.API_KEY`, `play-services-maps` 20.0.0 | same |
| The four raised plugins | `FlutterToastPlugin`, `GeocodingPlugin`, `SyncfusionFlutterPdfViewerPlugin`, `VideoThumbnailPlugin` in dex | same |
| R8/D8 "malformed kotlin.Metadata" | none | none |

**Not a production release.** The release APK is debug-signed and must not be uploaded to a store. A
production-signed build needs the upload keystore (`android/key.properties`, not in this checkout), an App Bundle,
and the open store gates in `docs/CURRENT_CHECKPOINT.md`. Neither APK was installed on any device.

## Follow-ups (not done here)

- `google_sign_in` 7.2.x migration with an app nonce: its own task (the AGP floor of 8.12.1 is now met).
- `connectivity_plus` 7.x is no longer blocked by AGP; 7.3.2 still fails to resolve (`nm` → `dbus ^0.8.0` against
  `flutter_local_notifications`' `dbus ^0.7.8`). The `pubspec.yaml` comment that says "the app uses 8.11.1" is left
  unchanged in this task.
- Remove each `pluginCompileSdkFloor` entry when its plugin declares compileSdk 34 or later.
- Optional: drop the R8 8.13.25 pin (AGP 8.13.2's bundled R8 8.13.19 supports Kotlin 2.3), in its own change.
- Flutter's "support will soon be dropped" warnings (AGP < 9.0.1, Gradle < 9.1.0, Kotlin < 2.3.20) predate this task.

## How it was run

- A `git archive` export of `2621654` in `build/_agp1332/src` (gitignored), with the edited files copied in,
  `flutter pub get --offline`, and the Gradle wrapper files (gitignored, generated by Flutter) copied from the main
  checkout. The main checkout was not built, so its generated plugin registrants were not touched by this task.
- The store-compliance hook scans the folder a leading `cd` names. In the main checkout it reports one critical in a
  gitignored local report (`cloudflare/workers/r2-profile-upload/staging-acceptance/reports/…/config.toml`); in the
  export it reports none for an Android-only command. Its Apple checks (including the `supabase/config.toml` finding)
  apply only when the command is not recognised as Android-only: call `flutter build apk` by name (not by full path)
  and add no `2>&1`, whose `&` the hook reads as a separate command. The hook was never overridden.
- Disk: a debug build of this app needed about 8 GB of temporary space on C: (released when the Gradle daemon
  stopped); AGP 8.13.2 also added about 2.8 GB of persistent Gradle cache (new transforms and build-cache entries).
- No device: nothing installed, uninstalled or cleared. No Supabase, Google Cloud, Firebase or store change.
