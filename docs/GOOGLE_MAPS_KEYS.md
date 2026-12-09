# Google Maps providers, keys and restrictions (Broker Wallet)

Owns one topic: **which map and location services the app really uses, which API keys authorize them, and what has to
change before a store release.** Signing and certificate fingerprints stay in `docs/ANDROID_RELEASE_SIGNING.md`.

Status, 2026-12-09: **read-only investigation. Nothing was changed.** No key was created, rotated, revoked or printed;
no API was enabled; billing was not touched; no source file was edited for this document.

**Tracked task — Corporate Google Maps Migration (owner, 2026-12-09).** The personal Google Maps credentials now in
the source must eventually be replaced with **restricted credentials owned by NMO DIGITAL**: separate keys per
platform, each restricted to its own application and APIs, held in the corporate Google Cloud account. This is its
own implementation task (§7), it waits on corporate billing verification (§8), and **it must not block any unrelated
task.** No existing key is to be disclosed, rotated or revoked until that task runs, and the current key's owning
project stays **UNVERIFIED** until it is actually identified (§5).

## 1. What the app uses, verified from the current source

| Platform | Map provider | How it is wired |
|---|---|---|
| Android | **Google Maps SDK for Android** | `google_maps_flutter: ^2.12.3` with `google_maps_flutter_android: ^2.18.1`; `map_sdk_warmup.dart` touches the Android implementation directly |
| iOS | **Google Maps SDK for iOS** | `google_maps_flutter_ios` → CocoaPod `GoogleMaps 9.4.0` (`ios/Podfile.lock`); `GMSServices.provideAPIKey(...)` in `ios/Runner/AppDelegate.swift` |
| Web | **Maps JavaScript API** | `lib/src/services/web_maps_loader_web.dart` injects `https://maps.googleapis.com/maps/api/js` |

Location and address lookup:

| Need | Package | Which service |
|---|---|---|
| Device position | `geolocator: ^14.0.0` | the platform's own location services. No Google Cloud API |
| Address from coordinates and back | `geocoding: ^3.0.0` | the **platform's native geocoder** (Android `Geocoder`, Apple `CLGeocoder`). No Google Cloud API |

**The app uses no Places API and no Geocoding API.** A search of the whole source for
`maps/api/geocode`, `maps/api/place`, `places.googleapis`, `maps/api/directions`, `staticmap` and `autocomplete`
returns nothing. So the owner's console reading — Places API and Geocoding API not enabled — matches the code and is
**not** a defect to fix. Only the three Maps SDKs/APIs in the table above are needed.

## 2. Hardcoded keys: confirmed

The archived snapshot's finding holds for the current source. Verified today by comparing SHA-256 hashes of the key
strings, never their values:

- `android/app/src/main/AndroidManifest.xml` carries `com.google.android.geo.API_KEY` with a literal key.
- `ios/Runner/AppDelegate.swift` calls `GMSServices.provideAPIKey("…")` with a literal key.
- **They are the same key**: the two literals are byte-identical (equal hashes). One key serves two platforms.
- The web key is **not** hardcoded: `String.fromEnvironment('GOOGLE_MAPS_WEB_API_KEY')`, supplied at build time, and
  absent from the repository. That is the pattern the other two should follow.
- A scan of the entire working tree finds a Google API key literal in exactly four files: the two above, plus
  `android/app/google-services.json` and `ios/Runner/GoogleService-Info.plist`, which are the **Firebase** keys.
- The Maps key is **neither** Firebase key: it differs from the Android one in `google-services.json` and from the iOS
  one in `GoogleService-Info.plist`. Three distinct keys exist in the repository.

Both Maps literals are committed and have been in Git history for a long time. Treat the key as **public**: anything
in an APK or a web page is readable by anyone, which is why Google's own guidance is not secrecy but **restriction**
(§6). The real exposure is not that the string is known; it is that an unrestricted key can be used by anybody, and
billable usage lands on the project that owns it.

## 3. Which project owns that key

**Not determinable from this machine, and not determined.** An API key string carries no project identifier, and
resolving it would require an authenticated Google Cloud call, which this task forbids.

What can be said:

- It is not one of the three keys the owner saw in the production project's Credentials page, because those were
  created by Firebase and the Maps key matches neither Firebase key in the repository.
- The owner reports that in the production project `broker-wallet`: **Maps SDK for Android is not enabled**, Maps SDK
  for iOS is not listed, and **corporate billing is closed**. A Maps SDK request authorized by a key of that project
  would therefore fail.
- Maps nevertheless work in the installed builds. So the key belongs to **some other Google Cloud project**, where the
  Maps SDKs are enabled and billing is active.

**The owning project is UNVERIFIED, and this document does not guess at it.** It is not `broker-wallet`; everything
beyond that — whether it is another project of the owner's, an older company project, or one belonging to someone
else — is unknown until it is read from Google Cloud. No conclusion in this document, and no decision about the key,
may rest on an assumed owner.

How the owner can establish it safely, read-only: in Google Cloud, with the organization selected — and then with *No
organization* / *All* selected, since a project created outside an organization is not listed under one — open each
project's *APIs & Services → Credentials* and compare the key's visible name and first characters; the owning project
is the one that lists it. Or in *Metrics* for Maps SDK for Android, the project with non-zero traffic is the one
serving the app. Do not delete or restrict the key before the replacement keys work, or maps break in every installed
copy.

## 4. Consequence for the release

Today's maps depend on a Google Cloud project that is **not** the production project `broker-wallet`
(`nmodigital-org` → Products → Broker Wallet → `broker-wallet`), and whose identity is not yet established. That is a
release risk whichever project it turns out to be: its billing, quota, ownership and lifetime are not governed through
the company's Broker Wallet project, and if it is closed or its key is deleted or restricted, every shipped build
loses its maps at once. The risk is worse, not better, while the owner is unknown. Moving Maps onto keys the company
owns is therefore part of release readiness, not cosmetic — and identifying the current project is the first step of
that task, not a prerequisite for recording the risk.

## 5. APIs that must be enabled in the production project

| API | Needed for | Enabled today |
|---|---|---|
| Maps SDK for Android | the Android app | **no** |
| Maps SDK for iOS | the iOS app | **no** |
| Maps JavaScript API | the web build only | not reported; assume no |
| Places API | — | not needed |
| Geocoding API | — | not needed |

Each needs an **enabled billing account** on the project. Corporate billing is closed and verification documents are
with Google Support, so enabling them is blocked until billing is restored (§8).

## 6. Restrictions the replacement keys must carry

| Key | Application restriction | API restriction |
|---|---|---|
| Android | package `com.nmodigital.brokerwallet` + **five** certificate SHA-1 values: workstation debug, upload key, and the three Play App Signing certificates (`docs/ANDROID_RELEASE_SIGNING.md` §5.1) | Maps SDK for Android only |
| iOS | bundle ID `com.nmodigital.brokerwallet` | Maps SDK for iOS only |
| Web | HTTP referrers: the web app's own origins only (for example `https://app.brokerwallet.ae/*`), plus `http://localhost:5000/*` while testing | Maps JavaScript API only |

The Android restriction is the one that interacts with signing: a Play-distributed copy is signed by a Play App
Signing certificate, so a key restricted to the debug SHA-1 alone shows an **empty map** on every store install. That
failure looks like a map bug, not a configuration error, which is why it is called out here and in the signing
document. Add all five SHA-1 values before the first Play install.

## 7. Migration plan (separate task, not started)

One key per product, platform and environment; no shared keys; no value in Git.

1. Restore billing on the production project, then enable the three APIs of §5.
2. Create four keys in `broker-wallet`, named by purpose, each restricted as in §6:
   `BW Maps Android (release)`, `BW Maps Android (debug)`, `BW Maps iOS`, `BW Maps Web`. Keeping debug and release
   Android keys apart means a leaked developer key cannot serve store traffic. Leave the Firebase-created keys alone.
3. Inject them without committing any value:
   - **Android:** replace the literal in `AndroidManifest.xml` with a placeholder
     (`android:value="${mapsApiKey}"`) filled by `manifestPlaceholders` in `android/app/build.gradle`, read from a
     git-ignored `android/maps.properties` — exactly the pattern `android/key.properties` already uses, with a tracked
     `android/maps.properties.example`, and a build that fails closed when the value is missing rather than shipping an
     empty map silently.
   - **iOS:** move the key out of `AppDelegate.swift` into an xcconfig, as this project already does for Google
     sign-in (`ios/Flutter/GoogleSignIn.xcconfig`, included by both Debug and Release), surface it through
     `Info.plist`, and have `AppDelegate` read it from the bundle. The xcconfig that holds the value stays git-ignored.
   - **Web:** unchanged; keep `--dart-define=GOOGLE_MAPS_WEB_API_KEY=…`.
4. Verify on each platform, then and only then restrict or delete the old shared key in whichever project owns it.
5. Add a guard test, like the signing guards, that fails if a literal Google API key ever reappears in
   `AndroidManifest.xml` or `AppDelegate.swift`.

Not part of this plan: rotating the Firebase keys, touching `google-services.json` or `GoogleService-Info.plist`.

## 8. Billing and testing dependencies

- Everything in §5 and §7 step 1–2 waits on the corporate billing account. Billing verification is pending with
  Google Support, and this must not block unrelated development.
- Until then, maps keep working through the current key and project. Nothing in the app needs to change to keep them
  working, so no emergency action is required.
- Testing after migration needs: a debug build (debug key), a locally signed release build (upload key), and a build
  installed from an internal-testing track (Play certificates) — the third is the only one that proves the Play SHA-1
  restrictions, and on Android it should be checked on both an Android 16-or-lower device and an Android 17-or-higher
  device, because Play serves them copies signed by different certificates.
- Each map screen to check: Home map, the map picker, and the map in Add/Edit forms.

## 9. Findings summary

| # | Finding | Severity |
|---|---|---|
| 1 | One Google Maps key is hardcoded in both `AndroidManifest.xml` and `AppDelegate.swift`, identical on both platforms | medium: no secrecy loss, but no per-platform restriction is possible and one revocation breaks both |
| 2 | That key is not in the production Google Cloud project; the project that owns it is **unidentified** (not classified as external — simply unknown) | **high for release**: billing, quota, ownership and lifetime are outside the company's Broker Wallet project |
| 3 | Maps SDKs are not enabled in the production project and billing is closed | blocks the migration, not current operation |
| 4 | A Play-distributed build will show empty maps unless the three Play SHA-1 values are added to the Android key's restriction | **high**: appears only after a store install |
| 5 | Places API and Geocoding API are neither used nor needed | none: no action |
| 6 | The web key is already injected at build time and absent from Git | none: this is the target pattern |
