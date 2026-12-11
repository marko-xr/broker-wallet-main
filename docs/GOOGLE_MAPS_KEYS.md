# Google Maps: environments, keys and restrictions (Broker Wallet)

Owns one topic: **how each Broker Wallet build gets its Google Maps key, which key, and what the owner has to do so
maps load.** Signing and certificate fingerprints stay in `docs/ANDROID_RELEASE_SIGNING.md`; the company-wide rule is
`docs/NMO_DIGITAL_SIGNING_STANDARD.md` §21.

Status, 2026-12-11: **CODE + LOCAL_TESTED on Windows; iOS simulator live check PASS on the Mac.** The hardcoded
key is gone from the source; every build now selects one environment and receives only that environment's key.
**Web, development key: live rendering verified locally** (2026-12-11, §8). **iOS, development key: live rendering
verified on the Mac's simulator**, the production archive gate and its key injection verified, and one iOS fix made
(the compass, §5 and §8a). **Physical iPhone: owner-reported working in a Release build** (2026-12-11; not
observed by the agent, scenarios not itemised). **Android: owner-reported working on the Samsung (2026-12-11, a debug APK built after the native-status fix; not observed by the agent, scenarios not itemised).** The owner entered the Android and web values on Windows and the
two iOS values on the Mac (§4). Nothing hosted was changed: no key created, rotated,
restricted or revoked, no API enabled, no billing touched. The 2026-12-09 investigation this replaces is in Git
history (`docs/GOOGLE_MAPS_KEYS.md` at `1afb046`).

## 1. What the app uses

| Platform | Provider | Wiring |
|---|---|---|
| Android | Maps SDK for Android | `google_maps_flutter` (`google_maps_flutter_android`); key in the manifest through a Gradle placeholder |
| iOS | Maps SDK for iOS | `google_maps_flutter_ios` → CocoaPod `GoogleMaps`; `AppDelegate` passes the built Info.plist's key to `GMSServices` |
| Web | Maps JavaScript API | `lib/src/services/web_maps_loader_web.dart` adds the script once |

No Places, Geocoding, Directions or Static Maps API is used (`geocoding` and `geolocator` use the phone's own
services). No Map ID, no cloud styling, no advanced markers, no tile storage or prefetching: the dark look is a local
JSON style (`map_style.dart`), the pins are local bitmaps (`custom_map_pin.dart`).

Maps appear on six surfaces, each built through `MapsGate` (§5): Home map, the location picker (Add/Edit forms), and
the map card of Offer, Owner, Office and Watchman details.

## 2. The environment contract (all platforms)

| Rule | How it is enforced |
|---|---|
| One explicit selection: `--dart-define=BW_MAPS_ENV=development` or `=production` | `lib/src/config/maps_config.dart`; Gradle; `ios/Flutter/bw_maps_config.sh` |
| The build type never implies the environment | no code reads debug/release to choose a key |
| Only the selected environment's key enters the artifact | Android placeholder, iOS plist entry, web const-folded selection |
| No fallback to the other environment, to the old key, or to the legacy `GOOGLE_MAPS_WEB_API_KEY` define | the legacy define now switches Maps **off** with a diagnostic |
| No selection → no key, no Google contact; every map shows "Map not available" | `MapsRuntime` + `MapsGate` |
| A selection whose key is missing, malformed or retired **stops the build** | Gradle gate; iOS phase script; web shows "unavailable" (a web build cannot fail on a missing define) |
| A release artifact (`assembleRelease`, `bundleRelease`, iOS archive) without a selection stops the build | Gradle gate; iOS script (`ACTION=install`) |
| An App Bundle or an iOS archive must be `production` | Gradle gate; iOS script |
| Local and isolated acceptance builds never initialise Maps or contact Google | `BW_ACCEPTANCE_ISOLATED=true` or a loopback `SUPABASE_URL` → Maps off |
| Maps is independent of `BW_DEPLOYMENT_ENV` and `SUPABASE_URL` | a staging backend may still use the development Maps key |

Environment ↔ key ↔ restriction (owner-configured in project `broker-wallet`, 285578142613; reported active,
not read by this task):

| Key | Restriction (as reported) | Builds it serves |
|---|---|---|
| Android Development | package `com.nmodigital.brokerwallet` + the owner's PC debug certificate | debug/profile builds from that PC |
| Android Production | package + the **three** Play App Signing SHA-1s | installs from Google Play only |
| iOS Development | bundle ID `com.nmodigital.brokerwallet` | Xcode/simulator/development builds |
| iOS Production | bundle ID | archives (TestFlight / App Store) |
| Web Development | `localhost:8080`, `127.0.0.1:8080` | `flutter run -d chrome --web-port=8080` |
| Web Production | `app.brokerwallet.ae` | the hosted web app |

Consequences to know before testing:

- **An APK signed with the upload key gets no working key.** Development allows only the debug certificate,
  Production only the Play certificates. `tool/build_android_production_apk.ps1` builds its acceptance APK with the
  debug certificate, so it defaults to development there and maps work (on the owner's PC). Its store mode defaults to
  production: correct for what Play installs, but the upload-key-signed release APK itself, sideloaded for a check,
  shows **empty map tiles**; the Gradle gate prints a note. Only the owner can change that, by adding the upload-key
  SHA-1 (`docs/ANDROID_RELEASE_SIGNING.md` §5.1) to a key's restriction (hosted change: owner decision).
- A debug build from **another** computer has another debug certificate, so the Development key refuses it.
- A production-selected debug build is accepted by the build (the gate prints a note) but shows empty tiles: the
  Production key does not trust the debug certificate.
- The Web Development key allows port **8080** only, and since 2026-12-11 that is the one local web port: the owner
  registered `http://localhost:8080/auth/google-callback` in Supabase's Redirect URLs (owner decision: 8080
  canonical; the Maps key restriction stayed as it was), and the single web launch serves Maps and Google sign-in
  there. Use `localhost`, not `127.0.0.1`: only the `localhost` return address is registered.

## 3. Where each platform reads its key

| Platform | Key names | Local source (git-ignored) | Build-server source | Template (tracked, empty) |
|---|---|---|---|---|
| Android | `BW_MAPS_ANDROID_API_KEY_DEVELOPMENT`, `..._PRODUCTION` | `android/maps.properties` | environment variable of the same name | `android/maps.properties.example` |
| iOS | `BW_MAPS_IOS_API_KEY_DEVELOPMENT`, `..._PRODUCTION` | `ios/Flutter/MapsKeys.xcconfig` (included with `#include?` by Debug and Release) | Xcode build setting / environment variable | `ios/Flutter/MapsKeys.xcconfig.example` |
| Web | `BW_MAPS_WEB_API_KEY_DEVELOPMENT`, `..._PRODUCTION` | `config/maps/web_keys.json` via `--dart-define-from-file` | the same file or `--dart-define` | `config/maps/web_keys.example.json` |

How the selected key travels, and what it never does:

- **Android** — `android/app/maps.gradle` (applied by `build.gradle`) decodes Flutter's `dart-defines` property, reads
  `BW_MAPS_ENV` only, takes that environment's key (file or environment; both set and different → build stops),
  checks the `AIza` + 35-character shape and the retired list, and fills the manifest placeholders `bwMapsApiKey` and
  `bwMapsEnvironment`. It lives outside `build.gradle` because `build.gradle` may read no property or environment
  variable at all (signing guard); `maps.gradle` has no part in signing (guard test).
- **iOS** — the Runner build phase *Google Maps Key* (after *Thin Binary*) runs `ios/Flutter/bw_maps_config.sh`: it
  decodes `DART_DEFINES`, takes `BW_MAPS_IOS_API_KEY_<ENV>`, checks shape and retired list, and writes
  `BWMapsApiKey` and `BWMapsEnvironment` into the **built** Info.plist (the source plist never holds a key).
  `AppDelegate` calls `GMSServices.provideAPIKey` only when a key is present.
- **Web** — `BW_MAPS_ENV` picks one of the two compile-time constants; the other is never referenced, so the compiler
  drops it from `main.dart.js` (verified, §8).
- **Status to Dart** — the native channel `com.nmodigital.brokerwallet/maps_config` answers `status` with the
  environment and whether a key is present. **The key itself never reaches Dart**, logs or diagnostics.

## 4. Owner: entering the keys (locally, never in chat or in Git)

Never paste a key value into an AI conversation, a ticket, a commit or a document. Copy it from the Google Cloud
console (*APIs & Services → Credentials*, project `broker-wallet`) straight into the local file.

**Android (Windows):**

1. Copy `android/maps.properties.example` to `android/maps.properties`.
2. Fill `BW_MAPS_ANDROID_API_KEY_DEVELOPMENT=` (and `..._PRODUCTION=` only on a machine that builds store artifacts).
3. Run the launch configuration *Broker Wallet (all sign-in methods)*: it, and its profile and release variants,
   read `config/dart_defines/mobile_development.json`, which selects `BW_MAPS_ENV=development`. In a terminal:
   `flutter run --dart-define-from-file=config/dart_defines/mobile_development.json`.
   The Gradle output names the environment in use. *Broker Wallet (email only)* stays the unconfigured build, without
   Maps: the one to use on a machine that has no key file yet (a selection without its key stops the build).

**Web (Windows):**

1. Copy `config/maps/web_keys.example.json` to `config/maps/web_keys.json`; fill the development value.
2. Run the launch configuration *Broker Wallet (web, localhost:8080)* (Maps and Google sign-in;
   `config/dart_defines/web_development.json` plus `--dart-define-from-file=config/maps/web_keys.json`).
3. A production web build: `pwsh -File tool/build_web_production.ps1`. It checks the production value in that file
   (present, well formed, not retired, not the development value; never shown), builds with
   `config/dart_defines/web_production.json`, then checks that the built site holds the production key and not the
   development one. It never deploys. `-GoogleSignIn` adds web Google sign-in, once the production return address
   is in Supabase (`docs/GOOGLE_SIGN_IN_WEB.md`).

**iOS (Mac):** see §9.

Verify a file is ignored before filling it: `git check-ignore -v android/maps.properties` must print a rule.

## 5. In the app

- `MapsRuntime` decides once per run: no selection, an isolated or local-backend build, the legacy web define, a
  native status without a key or with another environment, an unreadable status, a web script failure or a web key
  rejected by Google (`gm_authFailure`) each make Maps **unavailable**, with a fixed reason name in debug logs only.
- The native status is read from the app's own manifest / Info.plist, so a missing answer means "not yet", never
  "no": each question waits up to 10 s, an unanswered one is asked again after 1, 2 and 4 s while the maps stay in
  their neutral pending state, and if all of that fails the next map that opens asks again instead of the run
  keeping the failure. (Before 2026-12-11 one 3 s limit decided for the whole run; see §8, Samsung finding.)
- `MapsGate` builds a `GoogleMap` only when Maps is available; while undecided it shows the surface colour; when
  unavailable it shows the existing "Map not available" notice (Arabic/English, RTL, light/dark, compact form in the
  details cards). The Home cover lifts at once in that case instead of waiting for a map that will never exist.
- The Android SDK warm-up runs only when Maps is available.
- Map types cycle **Standard → Satellite → Hybrid** on Home and in the picker (the button names the next type). 3D
  buildings, tilt, rotate and zoom keep the SDK defaults (enabled). Markers, grouping at one spot, filters, selection
  and the camera policy are unchanged.
- **iOS compass (2026-12-11).** The iOS SDK draws its compass, the only control that turns a rotated map back to
  north, in the map's top-right corner. With no map padding it sat under the status bar on Home and under the search
  bar in the location picker, where it could not be tapped. On iOS only, both full-screen maps now get a top
  `padding` that puts it just below the app's own top controls (`mapCompassTopPadding`, `lib/src/services/map_camera.dart`):
  Home below the result line, the picker below its two top buttons. A padded map centres its camera lower, so every
  camera handed to these maps (Home's opening frame and planned moves, the picker's opening view, "my location" and
  a searched place) is shifted by `MapFraming.underTopPadding`, and what each shows is unchanged. Android and web keep
  no padding (Android's compass is not checked yet, §10). The details cards had no overlap and are unchanged.

## 6. The retired personal key

- One Maps key was hardcoded in `AndroidManifest.xml` and `AppDelegate.swift` (the same key on both) from the initial
  commit `ddb20a63` until this change. It is still in **Git history**, which is not rewritten: treat it as public.
- Its SHA-256 is listed in `config/maps/retired_maps_keys.sha256`; Android and iOS builds refuse it, and a guard test
  fails if it reappears in any tracked file.
- It is the only Maps key in history; the other key-shaped strings are the Firebase keys
  (`google-services.json`, `GoogleService-Info.plist`, `lib/firebase_options.dart`), out of scope here.
- Its owning project was never identified from this machine (it is not `broker-wallet`).

Retirement procedure (owner, after §9's acceptance passes on all three platforms; not done by this task):

1. Confirm in the new project's Maps metrics that Android, iOS and web traffic arrives on the new keys.
2. In the project that owns the old key, first **restrict** it (application + API restriction) or set a quota of 0,
   and watch for a week; then delete it.
3. Every build made before this change (including anything installed on test phones) loses its maps at that moment.
   No public release exists, so no customer is affected.
4. Record the date in `docs/CURRENT_CHECKPOINT.md`.

## 7. Cost and quota notes

- Mobile map loads (Maps SDK for Android/iOS) and web map loads (Maps JavaScript API) are separate SKUs. Read the
  current Google Maps Platform pricing page before release; this task did not verify prices.
- The web script loads once per page session; each `GoogleMap` widget created on web is a map load. The details
  cards create one map each time a details page opens.
- Recommended owner actions (hosted, not done): per-API daily quotas and a budget alert on `broker-wallet`.
- Nothing in the app stores, prefetches or caches tiles.

## 8. Validation done on Windows (2026-12-11)

| Check | Result |
|---|---|
| `flutter test test/maps` (config, runtime, gate en/ar × light/dark, map-type cycle, key-injection guards, scale) | pass |
| Regression run over every test file touching maps, localization, platform files (4,602 tests) | 8 historical failures only (7 `unsaved_form_guard`, 1 `quotation_legacy_removal`) after the 3 Maps-caused source-shape expectations were updated |
| `flutter analyze` | 67 info, all pre-existing; no error, no warning |
| Gradle gate, `--dry-run` | no selection → passes, "Maps off"; invalid env / missing key / malformed key / retired key / production without key → stop; release without selection → stop; App Bundle with development → stop; a valid (fake) development key → passes; no key-shaped string in any output |
| Real debug APK (`flutter build apk --debug`, development, a fake key from a temporary `android/maps.properties`, deleted afterwards) | built; the merged manifest holds exactly one key-shaped value, equal by SHA-256 to the selected one, and `MAPS_ENVIRONMENT` = `development`; the retired key is absent. Not installed on any device |
| Web release build, development selected, two different fake keys | built; the development value is in `main.dart.js`, the production value is nowhere in the output. Output deleted |

**Live check with the real development keys (2026-12-11, owner-entered values, none displayed):**

| Check | Result |
|---|---|
| The four local values (Android and web, development and production) | each present, `AIza` + 35 characters, no surrounding spaces, not the retired key, not a Firebase key, all four distinct (booleans only; no value or hash shown) |
| Where they were entered | the two web values had been typed into the tracked template `config/maps/web_keys.example.json`; moved by script into the git-ignored `config/maps/web_keys.json` (verified by hash) and the template restored empty. Never staged or committed |
| Web release build, `BW_MAPS_ENV=development`, served on `http://localhost:8080` (built-in browser) | Maps JavaScript API 3.67 loaded once, no `gm_authFailure`, no console error; real tiles drawn |
| Home map, signed in (owner account, Arabic) | opens on Hybrid; the type button cycles Hybrid → Standard (dark style) → Satellite → Hybrid (Google's own map-type parameter `t=h`, `t=m`, `t=k`, `t=h`); the tooltip names the next type |
| Markers and selection | 2 results, 2 markers (an Offer in Dubai, a Watchman in Ajman); selecting each opens its card; switching between them replaces the card |
| Grouping at one spot | not exercised live: the account has no two places at one spot (covered by the unit tests and §8's scale measurement) |
| Details map (Watchman) | the compact map drew 7 real tiles with its location marker |
| Android, development key | not checked by the agent (no emulator on the workstation); later owner-reported working on the Samsung (2026-12-11, a debug APK built after the native-status fix; not observed by the agent, scenarios not itemised) |

Advisory, not an error: Google logs that the script is loaded without `loading=async`. The Flutter web plugin uses
`google.maps.*` synchronously, so changing that is its own task.

**Samsung finding (2026-12-11, owner's S24 Ultra, two VS Code launches, read from the device log with every
key-shaped string masked):**

| Launch | Device log | Cause |
|---|---|---|
| 02:00 | `MapsAvailability.unavailable(notSelected)` | a launch configuration without `BW_MAPS_ENV`: Maps off by design |
| 02:03 | `MapsAvailability.unavailable(nativeStatusUnreadable)`, 3.0 s after the Dart VM started | the merged manifest of that build carried the **development** key and environment `development` (compared with the local file, not displayed), so Gradle and the manifest were right. The native-status question timed out at the old 3 s limit while the debug start kept the platform thread busy (the log then shows "Skipped 90 frames"), and `MapsRuntime` kept that one failure for the whole run |

Not a Google restriction: no Maps request was made in either run. Fixed in the app (§5: 10 s per question, retries,
no cached failure) and in `.vscode/launch.json` (the daily configurations select development). A VS Code launch
installs with `flutter run`, which can reinstall the app and clear its data: on 2026-12-11 the package's first-install
time on the Samsung was 02:03:49. Use the acceptance APK with `adb install -r` (§9.1) when the data must stay.

Not verified here: live tiles on Android and iOS, and an Xcode build of the phase and `AppDelegate` (Mac). The
phase script's own logic was exercised on Windows (§9.2). The Wasm dry run no longer flags the Maps loader
(`isA<JSObject>()` since 2026-12-11); `tap_card_host_web.dart` keeps its own, unrelated flags.

Scale (synthetic places across the UAE, test VM on the workstation, not a phone; `test/maps/map_scale_benchmark_test.dart`):

| Places | Markers after grouping | Load into filter | Five filters | Clear + group | First marker draw | Offers-only redraw |
|---|---|---|---|---|---|---|
| 1,000 | 823 | 6 ms | 13 ms | 13 ms | 1.05 s | 64 ms |
| 10,000 | 8,025 | 2 ms | 26 ms | 55 ms | 3.7 s | 168 ms |
| 50,000 | 39,779 | 7 ms | 32 ms | 156 ms | not measured | not measured |

Reading: every map shows **one broker's own records**, so markers scale with that broker's portfolio, not with the
number of app users; 10,000+ users add server load, not markers per map. In-memory filtering is linear and cheap.
The first draw is dominated by per-marker work in the view model. Beyond a few thousand markers on one phone, native
clustering (`ClusterManager`) is the next step (follow-up **MAPS-CLUSTER-NATIVE**, a visible UX change for the
owner to approve). No migration, backend service or tile cache was added.

## 8a. Mac iOS acceptance (2026-12-11)

Mac (Xcode 27.2, Flutter 3.47.6), branch `development/broker-wallet-unified-complete-ios` fast-forwarded to `add0588`.
The owner entered both iOS values into the git-ignored `ios/Flutter/MapsKeys.xcconfig`; checked by booleans only:
present, `AIza` + 35 characters, not the retired key, the two distinct, in no tracked file.

| Check | Result |
|---|---|
| Simulator debug build, no `BW_MAPS_ENV` | built; the built Info.plist has neither `BWMapsEnvironment` nor `BWMapsApiKey` |
| Simulator debug build, `BW_MAPS_ENV=development` (the *all sign-in methods* defines) | built; `BWMapsEnvironment` = `development`; `BWMapsApiKey` equals the development value (compared, not shown); one key-shaped value in the plist |
| Native status on iOS | the first question comes before `AppDelegate` registers the channel and goes unanswered; the 1 s retry gets the answer (log: one "not answered yet (attempt 1)", no unavailable state) |
| `flutter build ipa --no-codesign`, no selection | **refused** by the *Google Maps Key* phase: "an archive … needs `BW_MAPS_ENV=production`" |
| `flutter build ipa --no-codesign`, `development` | **refused**: "an archive is for TestFlight / App Store and needs `BW_MAPS_ENV=production`" |
| `flutter build ipa --no-codesign`, `production` | archive built (Release, unsigned, nothing uploaded); `BWMapsEnvironment` = `production`; `BWMapsApiKey` equals the production value; the development value appears **nowhere** in the archive; the production value only in `Runner.app/Info.plist`; no retired key. The one other key-shaped string in the `Runner` executable is the Google Maps SDK's own constant (next to `mapsmobilesdks-pa.googleapis.com`), not one of ours |
| Live maps, simulator iPhone 18 Pro Max (iOS 27.2), signed-in owner account on the hosted backend (the owner signed in) | **PASS**: Home opens on Hybrid with real tiles; the type button cycles Hybrid → Standard → Satellite → Hybrid and its tooltip names the next type ("Normal View"); 2 results, 2 markers (Offer in Dubai, Watchman in Ajman); each marker opens its card and switching replaces it; a city filter (Dubai) frames its one result in the free part of the map, Reset frames both |
| Details map (Watchman) | compact map with real tiles and its marker |
| Location picker (Add Watchman, left without saving) | real tiles; Standard → Satellite; a tap places the pin and fills the address; "my location" zooms to 18 with 3D buildings once the simulator has a location (without one, `Geolocator` never answers on the simulator: environment, not app) |
| Camera gestures | pinch zoom and two-finger rotation PASS; **tilt NOT VERIFIED** (the simulator's synthetic two-finger drag pans instead); the iOS SDK has no zoom buttons (`zoomControlsEnabled` is Android-only) |
| Compass | **failed before the fix**: under the status bar (Home) and the search bar (picker), a tap did nothing. **After the fix** (§5): visible below the controls on both maps, a tap turns the map back to north; Home's opening frame and the picker's opening view are pixel-for-pixel where they were; a city filter and "my location" land where they did |
| Regression | `test/maps`, `test/map`, `details_map_address_test.dart`: 798 pass (778 before + 20 in the new `test/maps/map_compass_padding_test.dart`); scoped `flutter analyze` only the 3 pre-existing infos |
| Shared settings files (after the Windows sync to `1f3c761`) | `flutter build ios --simulator --debug --dart-define-from-file=config/dart_defines/mobile_development.json`: `BWMapsEnvironment` = `development`, development value, no production value. `flutter build ipa --release --no-codesign --dart-define-from-file=config/dart_defines/ios_production.json`: archive built, `production` with the production value, development value absent. So the file route reaches the *Google Maps Key* phase exactly as single `--dart-define`s do. `dart_define_profiles_test.dart`, `maps_key_injection_guard_test.dart`, `map_compass_padding_test.dart`: 50 pass |

Security finding during the run: the two iOS values had also been typed into the **tracked** template
`ios/Flutter/MapsKeys.xcconfig.example` (as happened with the web template, §8). The key-injection guard tests
failed on it, as designed. After checking that the ignored file held the same two values, the template's two lines
were emptied by script (the file is byte-identical to the commit again). Never staged or committed.

Windows check of the compass commit (2026-12-11): the Android branch fast-forwarded to `9c64c2d` (HEAD and tree
identical to the iOS branch). By code review, `mapCompassTopPadding` is 0 unless the app is a native iOS app, and
`MapFraming.underTopPadding` returns the camera unchanged for 0, so Android and the web get the same padding
(none) and the same cameras as before; their unit tests say the same. `test/maps`, `test/map` and
`details_map_address_test.dart`: 798/798 on Windows; full `flutter analyze`: 67 infos, the baseline. Not checked:
where the Android compass sits on a rotated map (the SDK draws it top-left; it was left unpadded until seen on a
device).

Physical iPhone (2026-12-11, owner-reported, after this run): Google Maps works in a Release build. The agent did
not install, observe or itemise it. Not verified by the agent: tilt, Arabic/RTL and dark mode on
the maps (the account ran in English, light), a signed archive (signing is a separate matter; the gate and the key
are what this checks).

## 8b. One web port and one set of build settings (Windows, 2026-12-11)

The owner made `localhost:8080` the one local web port and registered
`http://localhost:8080/auth/google-callback` in Supabase's Redirect URLs (the Maps key restriction stayed as it was).
The build switches moved into `config/dart_defines/` (`docs/AUTH_BUILD_CONFIGURATION.md` §3).

| Check | Result |
|---|---|
| Web release build from `web_development.json` + `web_keys.json`, served on `http://localhost:8080` (built-in browser) | Maps JavaScript API loaded once before sign-in |
| Google sign-in from the app's Sign-in screen | Supabase sent the browser to Google with `flow_type=pkce` and `redirect_to=http://localhost:8080/auth/google-callback` (accepted, no fallback to the Site URL); the **owner** signed in on Google's page; the browser came back to `localhost:8080`, the code was consumed (not left in the address), the session was stored (`FlutterSecureStorage.supabase.auth.token`, `flutter.is_authenticated`; key names only were read) and the app opened Home |
| Map in that signed-in session | Hybrid, 10 real tiles, no `gm_authFailure`, one Maps script. That account had no places, so no markers to check here (markers were checked in §8 with another account) |
| Console | two 401 responses from the page load **before** sign-in (unauthenticated requests); none after |
| Android debug APK built with `--dart-define-from-file=config/dart_defines/mobile_development.json` | Gradle: "Maps environment development"; merged manifest holds the development key (compared with the local file, not shown) |
| `tool/build_web_production.ps1` (output in a scratch folder, then deleted) | key checks passed; built; production key in 1 file, development key in none; nothing deployed |

Not verified: the VS Code debug launch itself (`flutter run -d chrome`, which the agent cannot drive; same files and
port as the release build above), iOS with the define files (Mac; Xcode reads the same `DART_DEFINES`).

## 9. Device acceptance handoff

Nothing here claims Android or iOS acceptance: Windows has no emulator and cannot build iOS. Record each result as
DEVICE_VERIFIED or NOT VERIFIED in `docs/CURRENT_CHECKPOINT.md` (row MAPS-KEY-ENTRY / MAC-MAPS-ACCEPTANCE).

### 9.1 Android, the owner's Samsung (Windows)

The development key trusts this PC's debug certificate (SHA-1 `23:EE:CE:98:0F:47:3D:D1:72:A4:D1:E0:D7:ED:F6:3E:78:A4:EF:31`,
`docs/ANDROID_RELEASE_SIGNING.md`), which signs the acceptance APK. Never `flutter run` or `flutter install` on
the Samsung: either can uninstall the app first and wipe its data.

1. In PowerShell at the repository root: `pwsh -File tool/build_android_production_apk.ps1`. Expect
   `Maps: development` from the script and `Broker Wallet: Maps environment development` from Gradle. It rebuilds
   `build\app\outputs\flutter-apk\app-debug.apk`; an older file of that name may hold a test key and must not be
   installed.
2. `adb devices -l`, then `adb -s <serial> install -r --user 0 build\app\outputs\flutter-apk\app-debug.apk`
   (`-r` keeps the app's data).
3. Check: Home opens on Hybrid; the map-type button cycles Standard → Satellite → Hybrid and names the next type;
   the markers match the result count; tapping a marker opens its card; a details page shows its small map; the
   location picker of an Add/Edit form shows the map (leave without saving); two-finger tilt and rotate; Arabic and
   English, light and dark.
4. A grey map with the Google logo means the key refused this build: the development key's Android restriction must
   list package `com.nmodigital.brokerwallet` with the SHA-1 above. `adb -s <serial> logcat -d | Select-String
   "Authorization failure"` shows Google's reason without the key.

### 9.2 iOS, the Mac

Done on 2026-12-11 on the simulator (results in §8a); steps kept for a repeat or a physical iPhone.

Checked on Windows (2026-12-11): the phase script is stored with LF endings; its logic ran unchanged under a
stand-in for PlistBuddy in 11 cases (no selection, stale keys cleared, archive without selection or with development
refused, production archive accepted, invalid environment, missing, malformed and retired key refused; no key in any
log); the phase runs after *Thin Binary* with the built Info.plist as input; Profile uses `Release.xcconfig`; script
sandboxing is off in all three configurations. Not checked: an Xcode build, `GMSServices`, the simulator.

1. Sync (stop and report if any step refuses): `git fetch origin`, `git switch development/broker-wallet-unified-complete-ios`,
   `git status` clean, `git merge --ff-only origin/development/broker-wallet-unified-complete-android`.
2. `cp ios/Flutter/MapsKeys.xcconfig.example ios/Flutter/MapsKeys.xcconfig`, fill both values in an editor, then
   `git check-ignore -v ios/Flutter/MapsKeys.xcconfig` must name a rule and `git status` must stay clean.
3. Simulator: the VS Code configuration *Broker Wallet (all sign-in methods)* (it selects Maps development), or
   `flutter run -d <simulator> --dart-define=BW_MAPS_ENV=development` with the usual sign-in defines. The build log
   shows `note: Broker Wallet: Maps environment development`.
4. The built app carries one key without showing it:
   `/usr/libexec/PlistBuddy -c "Print :BWMapsEnvironment" <Runner.app>/Info.plist` prints `development`, and
   `/usr/libexec/PlistBuddy -c "Print :BWMapsApiKey" <Runner.app>/Info.plist >/dev/null && echo present`.
5. The same screen checks as 9.1 step 3.
6. Without `BW_MAPS_ENV`: every map shows "Map not available".
7. Archive gate, nothing uploaded: `flutter build ipa --dart-define=BW_MAPS_ENV=development` must stop with the
   Maps message; with `=production` the *Google Maps Key* phase must pass (signing is a separate matter).

## 10. Open items

| # | Item | Owner |
|---|---|---|
| 1 | Android, web and iOS values entered (2026-12-11); web and iOS simulator live checks passed (§8, §8a); the Samsung "Map not available" cause found and fixed in code (§8). Samsung owner-reported working after that fix. Still: the Android compass position (Android keeps no map padding: rotate the Home map and the picker map and check that the top-left compass is visible and turns the map back to north), and on the iPhone, which the owner reports working in Release, tilt, Arabic and dark mode | owner |
| 2 | Upload-key APKs have no matching key (§2) | owner decision (hosted) |
| 3 | Web port: **decided 2026-12-11**, 8080 for Maps and Google sign-in (§2); the unused Supabase `localhost:5000` return address may be removed | owner (optional clean-up) |
| 4 | Retire the old key after acceptance (§6) | owner |
| 5 | Native marker clustering for very large portfolios | MAPS-CLUSTER-NATIVE, needs UX approval |
| 6 | The staging acceptance script builds without Maps (deliberate; add `BW_MAPS_ENV` only if a staging map check is wanted) | owner decision |
