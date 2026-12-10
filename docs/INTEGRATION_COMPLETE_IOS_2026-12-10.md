# Consolidated branch `development/broker-wallet-unified-complete-ios` (2026-12-10)

The owner approved this branch on 2026-12-10. It holds all approved, committed Broker Wallet work in one place, so the
Mac can run iOS development, the real local Supabase acceptance (Email OTP) and integrated regression. It is **one
shared Flutter codebase** for Android, iOS and Web. The `-ios` suffix names the Mac validation workflow; it is not an
iOS-only fork.

Status: **LOCAL_TESTED on Windows. Not pushed. Not production-ready.** `development/broker-wallet-unified`, `main`,
`feature/corporate-email-otp-branding` and `chore/remove-legacy-firebase-backend` were not changed.

## 1. How it was built

- **Start:** `85da32f` (`feature/corporate-email-otp-branding`, equal to origin). The branch was created at the commit
  that was already checked out, so the working tree did not change.
- **Merge:** `chore/remove-legacy-firebase-backend` (`b91d113`) with `--no-ff`. The result is merge commit `2cf8f8e`,
  with no conflicts. Both parents keep their original history; nothing was rebased or cherry-picked.
- **After the merge:** this record and the checkpoint update. The first branch commit after the merge is the
  documentation commit, so its hash is the branch tip that the checkpoint names.
- **Shape:**

  ```text
  2cf8f8e  Merge chore/remove-legacy-firebase-backend
  |\
  | b91d113  docs(firebase): cleanup test results
  | 47e3cf1  chore(firebase): retire legacy backend, FCM only
  85da32f    feat(auth): emailed codes on every email screen
  73117cb    feat(auth): verify email with a code
  |/
  81f59da  chore(android): fail-closed release signing
  73ac27e  feat(forms): unsaved input guard and drafts   (= development/broker-wallet-unified)
  ```

## 2. Containment (verified with `git merge-base --is-ancestor`)

| Commit | Work | In this branch |
|---|---|---|
| `73ac27e` | Unified development tip: unsaved-form drafts | Yes |
| `81f59da` | Android fail-closed release signing | Yes |
| `47e3cf1` | Legacy Firebase backend removal | Yes |
| `b91d113` | Firebase removal test record | Yes |
| `73117cb` | Email OTP capability | Yes |
| `85da32f` | Email OTP screens, security corrections, templates, brand assets | Yes |

Every local and remote branch tip in the repository is an ancestor of this branch, apart from the four exceptions
in section 4.

That includes every branch merged into Unified:

- Google (Android, iOS, Web), Apple and phone authentication;
- recovery cold start;
- account security, account linking, Single Active Device and Delete Account (02D);
- FCM and APNs notifications and the app badge;
- Cloudflare Worker and R2 media;
- Flutter Web;
- the shared RTL text field and the UI polish and dark mode;
- the Toolkit;
- the subscription, payment, quota and backup tooling branches;
- the AGP upgrade.

## 3. Merge review

- **The merged tree is exactly the union of the two sides.**
  - Every file the Firebase side changed is identical to `b91d113`; every file the email side changed is identical
    to `85da32f`.
  - The only files both sides changed are `docs/CURRENT_CHECKPOINT.md` and `docs/README.md`. Git merged them
    without conflict, and they were then reconciled by hand (section 7).
  - No file outside the two sides changed, and no deleted file came back.
- **Firebase is push-only.**
  - `pubspec.yaml` keeps `firebase_core` and `firebase_messaging`.
  - `cloud_firestore` is gone from `pubspec.yaml`, `pubspec.lock` and every `lib/` import.
  - Removed: `firebase.json`, the rules files, `firestore.indexes.json`, `storage.rules`, `functions/`.
  - Both platform config files remain: `android/app/google-services.json` and `ios/Runner/GoogleService-Info.plist`.
  - Nothing hosted was touched.
- **Subscriptions and payments are untouched.**
  - No file under `supabase/migrations`, `supabase/functions` or the subscription, billing, payment and entitlement
    screens changed since `73ac27e`.
  - `lib/src/config/supabase_config.dart` gained only the Email OTP settings (33 added lines, 0 removed).
  - The gates are unchanged: `SUBSCRIPTION_BACKEND`, `BW_PUBLIC_RELEASE` and `EMAIL_OTP_ENABLED` (off).
  - The Toolkit gates changed only on the Firebase side, which took out the dead Firestore calls.
  - **Status: DEFERRED — EXISTING IMPLEMENTATION PRESERVED — AWAITING OWNER BUSINESS DECISION.**
- **Email OTP is preserved** as committed in `73117cb` and `85da32f`:
  - the screens and the shared entry;
  - Supabase-native OTP;
  - recovery latch, current-password enforcement and secure email change;
  - link compatibility;
  - stage 1 and stage 2 templates with their inventory;
  - `brand-assets/`;
  - tests and documents.

  It is approved and implemented locally. Real-stack acceptance and production activation are still pending.
- **Dependencies are consistent.** `dart pub get --offline --dry-run` reports "No dependencies would change".
- **Secret scan of `73ac27e..2cf8f8e`:**
  - no tokens, API keys, private keys or keystores;
  - the only password-shaped lines are the `REPLACE_WITH_…` placeholders in `android/key.properties.example` and
    its guard test (`81f59da`);
  - the only addresses are synthetic `@example.test` ones and the company accounts already recorded in
    `docs/ANDROID_RELEASE_SIGNING.md`.

## 4. Not included, and why

| Item | Why it is not in the branch |
|---|---|
| `origin/update-app-icon` `87aa6b9` (2026-10-07) | Never merged; superseded by the current branding (section 6). Kept for owner review; not deleted |
| `backup/subscriptions-payments-web-wip` `2118fea` (local and origin) | A WIP snapshot whose content reached Unified through the split branches `02ec76b`, `5a6c956`, `f7d2ffa`, `53c313b` and `b8917a8`. The only lines not carried over are older copies of the checkpoint, `deno.lock` and `project.pbxproj`. Superseded; keep as backup |
| `feature/ui-ux-improvements` `dc80f75` (remote deleted) | Its three commits are patch-equivalent to commits already in Unified (`git cherry`: 0 unique). Nothing missing |
| Windows stashes | See section 8. None was applied, popped, dropped or changed |
| Mac checkout, its four modified files and its three stashes | Outside this Windows task |

The branch therefore holds **all approved committed work**, but not every byte that exists on this machine.
`stash@{3}` still needs the owner's review.

## 5. Generated plugin registrants

Repository policy (owner, 2026-12-10; `CLAUDE.md`, `AGENTS.md`, `docs/DECISIONS.md`): the tracked registrants under
`macos/Flutter/`, `windows/flutter/` and `linux/flutter/` are never edited by hand and never ride as unrelated changes
in a feature commit. They may be updated in a dedicated maintenance commit when dependencies change and a clean build
verifies reproducible generation. Done on the Mac (section 13).

**Committed in this branch, and stale since `9d45059` (2026-11-02):**

- `macos/Flutter/GeneratedPluginRegistrant.swift` still names `cloud_firestore` and the old `FLTGoogleSignInPlugin`,
  and lacks `firebase_messaging` and `sign_in_with_apple`.
- `windows/flutter/generated_plugins.cmake` still lists `cloud_firestore`.
- Linux lists neither.

**What this breaks: nothing.**

- Flutter rewrites all three from `pubspec.yaml` on every `flutter pub get`, `flutter run` and `flutter build`,
  before compiling.
- iOS (`ios/Runner/GeneratedPluginRegistrant.*`) and Android (`GeneratedPluginRegistrant.java`) are gitignored and
  always regenerated.
- So Android, iOS, macOS and Windows builds use registrants that match the dependencies: Firebase Messaging, Sign in
  with Apple and Google, without Firestore.
- The stale committed copies only show up as modified files after any Flutter command.

**Not regenerated here.** On Windows, regenerating would overwrite the owner's uncommitted
`macos/Flutter/GeneratedPluginRegistrant.swift`, which this task must preserve. Every Flutter command here therefore
ran with `--no-pub`, and the owner's file kept its exact bytes (sha256 `44f75fc9…` before and after).

**Mac action (owner-approved step):**

1. After `flutter pub get` on the consolidated branch, confirm that the three files no longer mention `cloud_firestore`.
2. Commit them alone as `chore(platform): regenerate plugin registrants after Firestore removal`.
3. Never put them in a feature commit.

## 6. Old icon branch `origin/update-app-icon` (`87aa6b9`)

The current accepted branding is newer, from `bfb538a` (2026-12-08): "one form look, appearance choice and dark launch
screen". It has:

- `assets/images/app-logo.png`, `assets/icons/app-logo.svg` and `assets/icons/app-logo-dark.svg`;
- an Android adaptive icon with **monochrome** layers (`ic_launcher_monochrome.png` in every density, which the old
  branch's `ic_launcher.xml` lacks);
- the iOS `AppIcon.appiconset` and a dark launch screen.

The old branch would replace the launcher XML, the iOS launch image and storyboard, and six Dart screens. Merging it
would regress the dark launch screen and the monochrome icon, so it must not be merged.

**Unique files (none exists anywhere in this branch):**

- `assets/Broker_Wallet_Branding/` (11 files): the original Figma artwork, as SVG masters (`logo.svg`,
  `app_icon_master.svg`, `android_icon_foreground.svg`) and PNG exports (1024² iOS and master, 512² Google Play, and
  separate Android foreground and background layers);
- `ios/…/LaunchImage.imageset/BrokerWalletLaunch.png`.

**Possibly useful:** the SVG masters and the 512² Play icon, as **source** files for future store artwork.

Registered for separate owner review. Branch not deleted, nothing taken from it.

## 7. Documentation reconciliation

- `docs/CURRENT_CHECKPOINT.md` keeps both sides' records:
  - Firebase: the subscription status note and the NOW/NEXT retirement paragraph;
  - Email: the corporate email OTP section and the status-vocabulary mapping.

  Each is marked as consolidated here. The checkpoint adds one register of open tasks for this branch.
- `docs/README.md` keeps all rows from both sides and adds this record.
- `docs/DECISIONS.md` gains this branch's decision.

## 8. Windows stashes (all five unchanged; hashes recorded before and after)

| Stash | Content | Classification |
|---|---|---|
| `stash@{0}` (2026-12-06, `feature/auth-account-security`) | `macos/Flutter/GeneratedPluginRegistrant.swift` only | Generated file; same change as the owner's current uncommitted copy. Not work |
| `stash@{1}` (2026-11-21, `ios-notifications-implementation`) | The same generated macOS file | Generated file. Not work |
| `stash@{2}` (2026-11-09, `iOS-branch`) | Empty: its tree equals its base | Nothing |
| `stash@{3}` (2026-10-22, `update-some-issues`, "UI rollback backup before restoring HEAD") | 30 tracked files (29 Dart under `lib/src/views`, `lib/src/constants`, `lib/src/common`, plus the checkpoint), +336 / −15,420 lines, plus 3 untracked files | Historical backup of a UI state that was deliberately rolled back. Its base is in this branch, and none of its files matches this branch. **Potentially unique unfinished work: owner review** |
| `stash@{4}` (2026-10-22, `toolkit-cloud-documents-readiness`) | `wrangler.toml`, line endings only (+0 / −0) | Nothing |

## 9. Validation on Windows

The disk had 8.6 GB free. No Docker was installed and no build was made. Every Flutter command ran with `--no-pub`.

- Ancestry and merge review: sections 2 and 3.
- `flutter analyze --no-pub`: 67 issues, all `info`; the baseline is unchanged.
- `flutter test --no-pub` (full suite): see "Full suite result" below.
- **Not run on Windows:**
  - real Supabase and Mailpit acceptance (`test/integration_local/`, 12 tests skipped without a local stack);
  - Android, iOS, macOS and Web builds;
  - device push (FCM and APNs) and every device acceptance.

### Full suite result

`flutter test --no-pub --reporter expanded` on merge `2cf8f8e` ran for 18 minutes: **9,079 passed, 25 skipped and 8
failed.**

- **The 8 failures are exactly the known pre-existing set from `73ac27e`**, with no new failure from the merge:
  - 7 in `test/forms/unsaved_form_guard_test.dart`;
  - 1 in `test/quotation/quotation_legacy_removal_test.dart`, "every message the Quotation screens can show is
    defined, and none is orphaned" (FU-QUOTATION-EN-QUOTATIONID).

  Both files failed identically on `73117cb` and `81f59da` before this branch existed. They stay open as
  FU-UNSAVED-FORM-REGRESSIONS. They were not fixed, skipped or weakened here.
- The 25 skipped tests are the 13 skipped before plus the 12 local-stack Email OTP tests, which skip without a local
  Supabase.
- Among the passing tests:
  - the Firebase push-only guards in `test/services/firebase_push_only_test.dart`;
  - the Email OTP, template and asset guards;
  - the Android signing guards;
  - the authentication, account, subscription and notification suites.

## 10. Mac handoff

Use the consolidated branch at the tip the checkpoint names, **after the owner pushes it**. Do not start from the
email-only `85da32f`.

1. `git fetch origin` and verify that `origin/development/broker-wallet-unified-complete-ios` equals the recorded tip.
   Its history must contain `2cf8f8e` and all six commits (`git merge-base --is-ancestor`).
2. **Protect the existing Mac checkout:**
   - its branch `development/broker-wallet-unified-iOS`;
   - its four modified files;
   - its three stashes.

   Do not stash, reset, restore, switch away from or overwrite them. Do not reuse `development/broker-wallet-unified-iOS`.
3. **Get a safe workspace.** This Windows task authorized no worktree or clone. The Mac session must ask the owner:
   - either for a separate clone or worktree;
   - or for permission to commit or park the Mac's own changes first.

   Do not check out the consolidated branch over uncommitted Mac work.
4. **Run the local Supabase on the installed Docker Desktop:**
   - `supabase start` from the consolidated checkout;
   - check that every URL is `127.0.0.1` or `localhost` before any test;
   - never `supabase link`, `db push` or `config push` toward the hosted project;
   - keep the `bw_screenshots` environment untouched (its own containers, volumes and project id).
5. **Email OTP acceptance:**
   - run `test/integration_local/email_otp_local_stack_test.dart` with `BW_LOCAL_SUPABASE_URL`,
     `BW_LOCAL_SUPABASE_ANON_KEY` and `BW_LOCAL_MAILPIT_URL`;
   - use synthetic accounts only;
   - then do the iOS simulator checks in `docs/CORPORATE_EMAIL_OTP_IMPLEMENTATION.md` section 13.
6. `flutter pub get`, then the registrant chore commit (section 5).
7. **Full regression:**
   - `flutter test` and `flutter analyze`;
   - the iOS build;
   - the open UI acceptance: dark mode, the RTL field and the email screens in both languages.
8. **Keep every gate:**
   - `EMAIL_OTP_ENABLED` off in production builds;
   - `SUBSCRIPTION_BACKEND` and `BW_PUBLIC_RELEASE` as they are;
   - no StoreKit, RevenueCat or Play Billing;
   - no hosted change.

## 11. Mac validation, first pass (2026-12-10)

Branch `development/broker-wallet-unified-complete-ios` at `a1c267b`, equal to origin (`…-complete-android` is the
same commit). The owner had switched the existing checkout to it with GitHub Desktop; nothing was committed, pushed or
merged, and no branch, clone or worktree was created. Local work is backed up outside the repository with checksums
(`~/Documents/BrokerWallet-Backups/2026-12-10-otp-acceptance/`); the three Mac stashes and
`development/broker-wallet-unified-iOS` (`73ac27e`, an ancestor) are unchanged.

### Local Supabase: blocked on loopback binding

- No name, volume, network or port conflict with `bw_screenshots`, whose network and DB volume were left as they were.
- The approved network `bw_otp_local` was created with `com.docker.network.bridge.host_binding_ipv4=127.0.0.1`, and
  `supabase start --network-id bw_otp_local` (CLI 2.117.0, reduced service set) applied all 28 migrations and the seed.
- **Docker Desktop ignored the option:** Kong (54321), Postgres (54322) and Mailpit (54324) were published on
  `0.0.0.0` and `::` (`docker inspect`, and `lsof` showed `com.docker.backend` on `*:<port>`). A plain `docker run -p`
  on the same network behaves the same, so this is Docker Desktop, not the CLI.
- The stack was stopped at once with `supabase stop --project-id broker_wallet`. It was reachable for about five
  minutes (16:15–~16:20 local), with an empty database (migrations only, no users) and the CLI's default local
  credentials; the macOS firewall is off.
- Hosted Supabase was never contacted (dummy `SUPABASE_ACCESS_TOKEN`, repository not linked). The CLI's own update
  check did reach GitHub.
- **Needs the owner:** a loopback route, e.g. Docker Desktop engine setting `"ip": "127.0.0.1"` (default bind address)
  plus a Docker Desktop restart, or the macOS firewall. Neither was changed.

### Reviewed before startup

- Migrations and seed make no outbound connection: no `pg_net` call, no hook enabled in `config.toml`. One `pg_cron`
  sweep is scheduled only when `pg_cron` exists. SMTP goes to Mailpit, SMS and Apple are disabled, and Edge Functions
  were excluded.
- The local templates in `config.toml` are the code-only (stage 2) set. Hybrid (stage 1) templates are in
  `supabase/templates/stage1-hybrid/` and need a separate local run.

### Firebase and external isolation (prepared, not yet exercised)

- `AppDelegate.swift` runs `FirebaseApp.configure()` with the production `GoogleService-Info.plist` at every launch.
  Firebase Messaging auto-init is on by default, and the Dart push service requests the APNs/FCM token after sign-in
  (`iosPushReady = true`). Refusing the notification permission does not stop configuration or token traffic.
- `SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY` and `R2_UPLOAD_WORKER_URL` default to production.
  `GMSServices.provideAPIKey` runs at launch, but no Maps request is made until a map opens.
- A `git archive` export of `a1c267b` (`~/BrokerWallet-Artifacts/otp-acceptance-a1c267b`) carries test-only changes,
  never in the repository: a synthetic `GoogleService-Info.plist`, `FirebaseMessagingAutoInitEnabled` false,
  `iosPushReady = false`, and fail-closed defaults (`http://127.0.0.1:9`, empty key). Its simulator debug build
  passed (2 min 57 s).

### Recovery session (from source; to be confirmed on the local stack)

- No migration checks `amr` or recovery state. GoTrue issues an ordinary authenticated session for a recovery code.
- Business data is still gated server-side: restrictive `app_session_gate` policies and the gated RPCs require
  `is_current_app_session()`. An unclaimed recovery session therefore reads nothing.
- **Limitation:** `claim_current_app_session()` accepts any authenticated session, so a client holding a recovery
  session can claim itself and get full data access. The client never does this (no claim during recovery), and
  the holder already controls the mailbox, so it is equivalent to completing the reset. Still, the guarantee for
  this case is client-side, not server-side.

### Regression on the Mac

- `flutter analyze --no-pub`: 67 `info`, the baseline.
- `flutter test --no-pub`: 8,824 passed, 25 skipped, 264 failed in 2 h 22 min:
  - the 8 known (FU-UNSAVED-FORM-REGRESSIONS);
  - 256 in 16 media, favorites and perf files: on macOS, `flutter_cache_manager` 3.4.2 uses `sqflite`, which has no
    channel under `flutter test`, so the calls time out or leak `databaseFactory not initialized` into the next
    test;
  - one Hive `tearDownAll` order issue (FU-MACOS-TEST-HOST).
- No auth, account, Email OTP or Firebase guard test failed.

### Generated files and iOS locks

- A clean build of `a1c267b` rewrote the macOS and Windows registrants and `Runner.xcscheme` byte-identically to the
  Mac checkout's copies, so they are deterministic, not machine-specific.
- The `Package.resolved` pins (GoogleSignIn 10.1.0, AppAuth 3.0.0, GTMAppAuth 6.0.0) are required:
  `google_sign_in_ios` 6.4.0 declares GoogleSignIn-iOS `9.0.0..<11.0.0`, and the committed 8.0.0 pins cannot satisfy
  it.
- `customLLDBInitFile` is added by Flutter's `lldb_init_migration` and uses `$(SRCROOT)`.

## 12. Mac validation, second pass (2026-12-10)

Same branch and commit (`a1c267b`); nothing committed, pushed or merged; no branch, clone or worktree. Only the two
documentation files of this record changed in the checkout.

### Loopback isolation: resolved

- Docker Desktop 4.100.1 now has **Port binding behavior = `local-only-port-binding`**
  (`PortBindingBehavior` in `settings-store.json`; the original file is backed up with its checksum). The Docker
  Desktop window could not be captured, so the value was written while Docker Desktop was stopped, then Docker
  Desktop was started again. `daemon.json` is unchanged; nothing was installed or upgraded; no prune.
- Proof with a disposable container (`mailpit:v1.30.2`, removed afterwards): an implicit `-p` became `127.0.0.1` and
  `::1`; an explicit `0.0.0.0` mapping was refused ("for local-only port binding, the host IP must be a loopback
  address"); `lsof` listed only `127.0.0.1:<port>` and `[::1]:<port>`; the Mac's LAN address did not answer.
- The stack was started again with the same command. Kong 54321, Postgres 54322 and Mailpit 54324 are on
  `127.0.0.1`/`::1` only (`docker inspect` and `lsof`); the LAN address is closed.
- The setting is global: every container on this Docker Desktop, `bw_screenshots` included, now binds to loopback
  only.

### The earlier ~5-minute exposure

- Before any test, the database held no users, identities, sessions, refresh tokens or audit entries, no
  `public.profiles` rows, the 28 migrations, and only the 10 default roles.
- The container logs of the first run were removed with the containers, and the volume keeps no log files, so
  **whether anyone connected cannot be shown either way**. Nothing was written that persisted, and there was nothing
  to read: no customer data, no production credentials, only the CLI's default local keys.

### Real local stack: Email OTP (code-only, stage 2 templates)

- `test/integration_local`: 12/12 PASS.
- A scripted server run (`otp_server_acceptance.py`, refuses any non-local host): 25/25 PASS.
  - Sign-up: a wrong code gets 403 `otp_expired`; a used code is refused; an expired code (its `confirmation_sent_at`
    aged two hours in the local DB) is refused; a resend inside 60 s gets 429.
  - Recovery: both a known and an unknown address get `200 {}`.
  - Single Active Device: device B's claim ends device A's data access (0 rows, a reclaim gets 403 `42501`).
  - Reauthentication: a session older than 24 h changing its password gets 400 `reauthentication_needed`. A wrong
    nonce gets 422, the emailed nonce gets 200, and reusing it gets 422.
- Add Email at the server: `PUT /user {email}` sends the code to the new address only. A wrong code gets 403. A
  request after 61 s sends a new code and voids the old one. The new code confirms the address on the same account.
- Code-only templates contain no link.

### Real local stack: hybrid (stage 1) templates

- A separate local project (`broker_wallet_hybrid`, loopback verified, now stopped) used `stage1-hybrid/`.
- `test/integration_local`: 12/12 PASS.
- Code and link checks: 13/13 PASS.
  - A sign-up link (303 with a session) voids the code, and the code voids the link.
  - A recovery link voids the code.
  - An email change can be confirmed with the code at the current address and the link at the new one.

### Recovery session: confirmed on the server

- A recovery code gives `amr=otp`, `aal1`. Unclaimed, the session reads 0 profiles, `is_current_app_session()` is
  false, and `get_subscription_state` gets 403 `42501`.
- **`claim_current_app_session()` returns true for it, and it then reads data.** The limitation in section 11 is real:
  the guarantee during recovery is client-side. Registered for the main development conversation; no redesign here.

### Finding: the rate limit reveals whether an account exists

- Two `/recover` calls inside 60 s for an unknown address both get 200. For an existing address, the second gets 429
  `over_email_send_rate_limit`. A repeated `/signup` for an existing unconfirmed address also gets 429.
- The responses themselves are uniform. The timing of the 429 tells an attacker which address has an account.
  Registered for the main development conversation; not changed here.

### iOS simulator UI acceptance (isolated)

- A new throwaway simulator ("BW OTP Acceptance 2026-12-10", iPhone 18 Pro, iOS 27.2) was used. The owner's
  simulators and the physical iPhone were not touched.
- The app was the isolated export build:
  - a synthetic Firebase plist with a valid-length dummy key (a wrong length aborts in `FIRInstallations`);
  - push off;
  - fail-closed defaults;
  - local dart-defines.
- The tests are integration tests in the export only. The app was reinstalled and the simulator keychain reset
  before each run, and codes were read from local Mailpit.
- Sign-up confirmation:
  - English, light mode: PASS.
  - Arabic, dark mode, RTL, with the code pasted in Arabic-Indic digits: PASS.
  - English, dark mode, with resend: PASS. The countdown runs, resend issues a new code, the old code is refused
    and the new code is accepted.
  - In each run a wrong code shows "incorrect or has expired" and stays on the screen. The right code confirms the
    account and leads Home. The code boxes stay left-to-right in Arabic, and a loading state shows on submit.
- Add Email: PASS.
  - The fixture is an email-less phone account built in the local DB only (sign-in method `phone`, trigger-suspended
    single transaction), with a host-claimed session.
  - Edit Profile shows "Add Email". A wrong code is refused and the emailed code adds and confirms the address on the
    same account.
- Network: a 0.2 s `lsof` watch of the app process over all runs (2,836 samples) saw only `127.0.0.1`: Supabase
  54321 and the test VM service. At launch only the VM service listened, so no outbound connection was seen.
  The production Supabase host is absent from the built app.
- UX notes, not fixed:
  - The Add Email sheet still says "Click the verification link" and "A verification email will be sent" when codes
    are on.
  - The keyboard covers part of the code error text on the sign-up code screen.
  - Sign Up accepts only six known mail providers (`EmailValidator.knownProviders`), so `example.test` addresses
    are refused before any request.

### Still open

- `PRODUCTION_READY` is not claimed: production activation stays disabled, and hosted templates are unchanged.
- FU-MACOS-TEST-HOST and FU-UNSAVED-FORM-REGRESSIONS remain separate tasks.

## 13. Finalization (2026-12-10)

Owner-approved local commits on `development/broker-wallet-unified-complete-ios`; no push, merge, branch or
worktree.

1. `chore(ios): update SwiftPM pins for google_sign_in_ios 6.4.0 and Flutter LLDB init`: both `Package.resolved`
   copies (identical) and `Runner.xcscheme`.
   - The pins change GoogleSignIn 8.0.0 → 10.1.0, AppAuth 1.7.6 → 3.0.0 and GTMAppAuth 4.1.1 → 6.0.0. Nothing else
     changes.
   - The scheme adds one `$(SRCROOT)`-relative `customLLDBInitFile` line, twice.
   - No user path and no credential.
2. This documentation commit. It settles the registrant policy (`CLAUDE.md`, `AGENTS.md`, `docs/DECISIONS.md`,
   section 5, `docs/LEGACY_FIRESTORE_QUOTA_REMOVAL_PLAN.md`) before any registrant is committed, and records the
   acceptance and its findings.
3. `chore(platform): regenerate plugin registrants after Firestore removal`: `macos/Flutter/GeneratedPluginRegistrant.swift`,
   `windows/flutter/generated_plugin_registrant.cc`, `windows/flutter/generated_plugins.cmake`. They are
   byte-identical to a clean build of `a1c267b`. Linux was already current.

`ios/.DS_Store` stays uncommitted. The three Mac stashes, `development/broker-wallet-unified-iOS` and the Android
branch are unchanged.

### Acceptance evidence, preserved

The evidence is on the Mac, outside the repository, owner-only:
`~/Documents/BrokerWallet-Backups/2026-12-10-otp-acceptance/acceptance-evidence/` (README, SHA256SUMS).

- `raw/` holds:
  - every script as run, including the inline hybrid, Add Email server and enumeration checks recovered from the
    session record;
  - every log;
  - the four simulator runs with screenshots and socket samples;
  - the export's isolation patch.
- `repo-ready/tool/acceptance/email_otp/` is a sanitized kit for later inclusion (ACCEPTANCE-KIT-REPO, needs the
  owner's approval). It contains:
  - the server scripts with a shared loopback-only helper and the enumeration probe;
  - the two simulator tests, which refuse to run outside an isolated export build;
  - the run scripts and a README.

  It has no fixed password, no key and no machine path.
- **The sanitized kit was re-run on the local stack:**
  - server acceptance 25/25;
  - Add Email at the server 8/8;
  - simulator sign-up in Arabic dark mode with resend: PASS;
  - simulator Add Email: PASS, the DB showing the new address set and confirmed;
  - no non-loopback socket in either UI run;
  - the enumeration probe reproduced the finding: an unknown address gets 200 then 200, an existing address 200 then
    429. Sign-up and recovery are rate-limited separately, so the comparison is two `/recover` calls on the same
    address.

  The hybrid script was sanitized but not re-run, because that stack is stopped. Its original run passed 13/13.
- The export `~/BrokerWallet-Artifacts/otp-acceptance-a1c267b` (build, synthetic Firebase plist) is kept and is
  never committed.

### What relied on temporary configuration or privileged fixtures

| Evidence | Relies on |
|---|---|
| `test/integration_local` (code-only and hybrid) | Nothing beyond the local stack; the hybrid run used a temporary `config.toml` copy |
| Server acceptance 25/25 | Privileged local SQL to age a code and a session |
| Add Email at the server | Privileged local SQL clearing a fresh account's email |
| Simulator sign-up runs | The isolated export build (synthetic Firebase, push off, fail-closed defaults) |
| Simulator Add Email run | The isolated export build **and** a privileged fixture: admin API, a host-claimed session, and one local transaction with triggers suspended that makes a phone-style email-less account |

**The Add Email UI pass is not phone-provider acceptance.** No SMS path ran: the phone was written into the local
DB. Phone sign-up, phone OTP delivery and the phone guards still need genuine phone-provider end-to-end acceptance.

### Findings registered for the main conversation (`docs/CURRENT_CHECKPOINT.md`)

- SEC-RECOVERY-CLAIM: needs an explicit security review before production acceptance.
- SEC-RATE-LIMIT-ENUMERATION.
- UX-ADD-EMAIL-LINK-COPY.
- UX-OTP-ERROR-KEYBOARD.
- PRODUCT-EMAIL-PROVIDER-ALLOWLIST.

FU-MACOS-TEST-HOST and FU-UNSAVED-FORM-REGRESSIONS stay separate tasks. Nothing was fixed or redesigned here.

### Infrastructure left behind

- Docker Desktop keeps `local-only-port-binding`; the original settings file is backed up.
- `bw_screenshots` is unchanged.
- The local test stack `broker_wallet` was stopped with its data kept: volume `supabase_db_broker_wallet`,
  hybrid volume and network `bw_otp_local` kept.
- The throwaway simulator and the export are kept.
- Nothing was deleted or pruned, and the macOS firewall was not touched.

Status: **LOCAL_TESTED, not PRODUCTION_READY.** `EMAIL_OTP_ENABLED` stays off in production; no hosted change.

### Acceptance kit in the repository (2026-12-10)

The sanitized kit is now committed in `tool/acceptance/email_otp/` (README there), with the owner's approval. Before
it was committed:

- The recovery-claim probe stopped counting as a pass. Weaknesses now print as `FINDING … PRESENT` and stay out of the
  pass count, so `server_acceptance.py` reports 23 passes instead of 25.
- The enumeration probe became a diagnostic that exits 2 while the weakness reproduces.
- The guards were added:
  - no default endpoint;
  - loopback only;
  - production ref and publishable key refused (read from `supabase_config.dart`);
  - hosted JWT keys refused;
  - privileged fixture SQL only on an explicitly named Supabase CLI container on the local daemon whose accounts are
    all synthetic.

The local test stack was started again (loopback verified) only to re-verify that form, and stopped afterwards with
its data kept. The verification log stays outside Git with the rest of the evidence.

**Not re-run:** `hybrid_stage1_checks.py`, which needs the separate hybrid stack. It is recorded as unverified in its
sanitized form.
