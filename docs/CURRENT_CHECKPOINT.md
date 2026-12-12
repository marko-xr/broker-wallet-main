# Current checkpoint

Updated 2026-12-11: Google Maps on company keys, one environment per build (`BW_MAPS_ENV`), CODE + LOCAL_TESTED; live maps PASS on the web (localhost) and the iOS simulator (Mac, `development/broker-wallet-unified-complete-ios`, with an iOS compass fix), owner-reported working on the physical iPhone (Release), production archive gate verified; Android owner-reported working on the Samsung (2026-12-11, a debug APK built after the native-status fix; not observed by the agent, scenarios not itemised); Windows and Mac branches identical at `9c64c2d` (item "Google Maps" under "Feature status"; register rows MAPS-*). Before that, updated 2026-12-10: consolidated branch `development/broker-wallet-unified-complete-ios` (section "Consolidated branch and open task register"). Before that, updated 2026-12-06 (H5d DONE, owner-approved: production Worker `r2-profile-upload` serves the 02D code to all traffic, version #14 `f8b7ecb3` at 100 % in deployment `4bfe6008`, credential-free probes PASS, rollback `b6389479` ready; H5e PASS (4 cron runs on f8b7ecb3 ok; owner device check 4/4 PASS on the Samsung with a production-configured APK; the first check failed because the Samsung ran the staging-configured APK, not an established H5d regression); production acceptance PENDING, needs the owner's approval. Before that H5c put `f8b7ecb3` at 0 % with override probes PASS. Earlier: task 02D staging acceptance COMPLETE on `feature/auth-account-security`: Delete Account with server-verified recent reauthentication PASS on real devices through the staging Worker for email, Google (Android and iOS), email + Google, Apple-linked and Apple-only (Apple revocation owner-verified) and phone-only accounts, each with Supabase, R2 and finalizer clean-up; the phone sign-up name fixes `a8e8113` and `a1299ef` PASS on the Samsung and in the hosted logs; UI tasks 03A–03C integrated into the 02D branch; hosted so far: H1 validation, H2 migration `20261202120000`, the staging Worker (H3b, H4); production Worker NOT deployed, H5 and the rest of `docs/ACCOUNT_DELETION_02D.md` section 8e need approval; the read-only H5 preflight (2026-12-04, section 8f) found production unchanged on the 2026-10-21 code (`75b3894`) and nothing that blocks H5; H5-S turned production Version URLs off (2026-12-04, owner-approved, nothing else changed); H5a set the two production Apple secrets (2026-12-04, owner-approved; same `75b3894` code, now version `b6389479`); H5b verified the `daee86d` deployment artifact locally (bundle byte-identical to staging's, 87/87 tests, nothing uploaded); task 02C closed for owner-number phone login: codes through Meta WhatsApp by a Supabase Send SMS hook, live on the hosted project for one allowlisted number, phone login OWNER-VERIFIED on Android (Samsung, 6/6) and iPhone XS Max (iOS 18.7.9, 9/9), new-account phone sign-up PASS on Android in task 02D (T6b), merged locally into `integration/broker-wallet-development`, not pushed; task 02B closed: Sign in with Apple on iOS, DEVICE_VERIFIED for the tested scenarios on a real iPhone, off by default; not PRODUCTION_READY). This page is the one source of truth for **current status**. Keep it
short: replace a status when it changes, and move long evidence into the topic document it belongs to.

**Active development branch (2026-12-03):** `development/broker-wallet-unified`, created pointing exactly at
`feature/auth-account-security@8247aee` (tree verified identical by `git diff --stat`, no content change). All new
development, fixes, UI changes and commits now go on this branch. `feature/auth-account-security` is kept unchanged
at `8247aee` as a reference branch and receives no further commits. `integration/broker-wallet-development` and
`main` are untouched by this change; no merge was performed into either. The paused task 02D acceptance workflow
(T1 Google-only deletion retest) resumes on the unified branch — see NOW/NEXT.
**2026-12-05, on the owner's instruction:** `development/broker-wallet-unified`, `feature/auth-account-security` and the
Mac's `development/broker-wallet-unified-iOS` were fast-forwarded (no force) to one commit, the task 03 closeout
(iOS push and app icon badge, `feature/ios-push-apns`). The Windows checkout must `git pull --ff-only` before it resumes H5.
**2026-12-10, owner-approved:** `development/broker-wallet-unified-complete-ios` (merge `2cf8f8e`, local) consolidates Unified with the Android signing,
legacy Firebase removal and Email OTP work, for the Mac validation. Unified itself is unchanged; see
"Consolidated branch and open task register".

The full history up to 2026-11-27 (18,323 lines, every dated section, evidence, version ids and rollback notes) is
frozen in `docs/archive/CURRENT_CHECKPOINT_HISTORY_TO_2026-11-27.md`; see `docs/archive/README.md` for its map. Any
reference written before 2026-11-28 to a section of `docs/CURRENT_CHECKPOINT.md` means that section of the archive.
Documentation map: `docs/README.md`.

## Status vocabulary

| Status | Meaning |
|---|---|
| CODE | The source exists on the named branch. Nothing run |
| LOCAL_TESTED | Tests or analysis ran locally (Flutter, Worker `node --test`, Deno, PostgreSQL/PGlite). Providers and hosted services were fakes |
| LOCAL_INTEGRATION_TESTED | Also ran against a real, isolated local Supabase stack (real Auth, database and API, not the hosted project). Nothing hosted |
| HOSTED_VERIFIED | Applied, deployed or read back on the hosted Supabase or Cloudflare. Staging and production share **one** Supabase project, so a hosted step is a production step |
| DEVICE_VERIFIED | The owner verified it on a real phone (earlier sections call this VERIFIED_RUNTIME / VERIFIED_REAL_DEVICE) |
| PRODUCTION_READY | Every gate passed for a public store release: hosted, device, store policy, legal. **No feature carries this status today**, because the app has no public release and the store gates below are open |

Never promote a status without the evidence named in this page or in a linked document.

The company standard (`docs/NMO_DIGITAL_SIGNING_STANDARD.md`, section 17) names the same stages for every NMO DIGITAL
product. They map onto this page's terms as follows:

| Company standard | This page |
|---|---|
| proposed | (not yet code) |
| implemented locally | CODE |
| tested locally | LOCAL_TESTED |
| deployed | HOSTED_VERIFIED |
| accepted in production | DEVICE_VERIFIED on a production-configured build, after deployment |

Neither vocabulary reaches PRODUCTION_READY without the store gates.

## Git map (read 2026-12-02; remote tips read with `git ls-remote`, no fetch)

- **Task 03, iOS push and app icon badge (closed 2026-12-05):** `feature/ios-push-apns`, cut from Unified `5a2d32f`:
  `bb194fe` (APNs parity), `d635cac` (docs), `d72df78` (app badge), `d7f3821` (server badge, deployed as
  `push-dispatch` version 8), `fd07793` (v8 acceptance), then the closeout. Fast-forwarded into Unified and
  `feature/auth-account-security` (see the note above); the branch ref is kept. The temporary Mac worktree was
  removed after its artifacts were saved in `~/Documents/BrokerWallet-Backups/2026-12-05-task03-ios-push/`.

- **Task 02D, account security and Delete Account for every sign-in method (staging acceptance COMPLETE; origin has
  the branch at `ef38bd7`, the H5-S record, read with `git ls-remote` 2026-12-04).
  `development/broker-wallet-unified` (`daee86d`, local = origin) holds all of 02D through the merge `daee86d` of
  `e8d11af` into `59609a4`, only collects approved progress and is not changed from here:**
  `feature/auth-account-security`, cut from the development baseline `9307f7b` (origin's integration branch is at
  `b3aa057`, a fast-forward to the 02C closeout with the same tree; see `docs/ACCOUNT_DELETION_02D.md` section 1).
  Server commit (migration `20261202120000`, Worker), app commits and this documentation, including the acceptance
  records `89e9f2e`, `164db25`, `da1552b`, `89c7ab9`, the phone sign-up name fixes `a8e8113` and `a1299ef`, and the
  closeout commit `e8d11af`, all in Unified through `daee86d`. The H5 preflight record `974e4fe` and the H5-S record
  `ef38bd7` and the H5a record `fa92864` (all on origin) and the H5b record after them (local) are on this branch only,
  not in Unified.

- **Task 02C, phone codes through Meta WhatsApp (origin has the branch at `d609f71`; the closeout commit is local):**
  `feature/auth-phone-otp`, cut from the development baseline `c8573cd`: `6df55c8` (the `send-whatsapp-otp` Edge
  Function, the Meta preflight, the Flutter changes, their tests and `docs/PHONE_AUTH_WHATSAPP.md`), `edb3619` (the
  durable replay ledger, migration `20261201120000`), the review and hosted-activation records `92f6939` to `776181b`,
  `7e29963` (the two fixes from the Android acceptance), `d609f71` (the Samsung acceptance), then a closeout
  documentation commit (the iPhone acceptance). Merged into the development baseline below with an explicit merge commit
  (local, not pushed; `c8573cd` is an ancestor of the branch, so the merge tree equals the branch tip's).
- **Task 02B, Sign in with Apple on iOS (origin has the branch at `25fe49e`; the closeout commit is local):**
  `feature/auth-apple-signin`, cut from the development baseline `dfba555`: `25fe49e` (the code, its tests and
  `docs/APPLE_SIGN_IN_IOS.md`), then a closeout documentation commit (the owner's Mac and iPhone acceptance record).
  Merged into the development baseline below (merge `c8573cd`, on origin as of 2026-12-01).
- **Task 02A.3, Google sign-in on Flutter Web (origin has the branch at `6d952d0`; the closeout commit `4fba107` is on
  origin through the development baseline):**
  `feature/auth-google-web`, cut from the development baseline `6b34bf3`: `6d952d0` (the code, its tests and
  `docs/GOOGLE_SIGN_IN_WEB.md`), then a closeout commit (browser acceptance record, the corrected phone-track provider
  guard). Merged into the development baseline below (merge `dfba555`).
- **Task 02, BUG-IOS-RECOVERY-COLDSTART-EXPIRED (origin has the branch at `d2baa7b`; the documentation commit
  `6931a2f` is on origin through the development baseline):**
  `fix/ios-recovery-coldstart-expired`, cut from the development baseline `a65d849`: `d2baa7b` (the recovery
  cold-start fix, its tests and documents), then a documentation commit that records the owner's acceptance.
  Merged into the development baseline below (merge `6b34bf3`).
- **Task 02A.2 iPhone acceptance documentation (origin has the branch at `73683b9`; the correction commit `539ddad`
  is on origin through the development baseline):** `docs/02a2-iphone-acceptance`, cut from the development baseline `f470c70`: `73683b9` records the
  owner's real-iPhone Google acceptance and the Apple Developer membership status, and the next commit corrects it
  (an existing Google account; new-user sign-up NOT VERIFIED; Profile build of `f470c70`, Xcode 27.2, iOS 18.7.9).
  Documents only. Merged into the development baseline below (merge `a65d849`).
- **Development baseline (origin at `c8573cd`, the task 02B merge, read with `git ls-remote` 2026-12-02; the local tip adds the task 02C merge, not pushed):** the tip of
  `integration/broker-wallet-development`. Merge `6d2fcf4` = `chore/task01-final-handoff` `f01bcc9` +
  `feature/auth-google-signin` (`cadd04f` code, `1e41c2c` device-acceptance docs), docs `2621654`, then merge
  `0e67110` = `2621654` + `chore/android-agp-8.13.2` `f1c8973` (AGP 8.13.2), docs `5eb1c90`, then merge `199b8dc` =
  `5eb1c90` + `feature/auth-google7-secure-nonce` `7130080` (task 02A, `google_sign_in` 7.2.0), docs `834fdd7`, then
  merge `e42e6d1` = `834fdd7` + `fix/ios-uiscene-xcode27` `a250f05` (task 02A.2 iOS on 7.x and the iOS UIScene
  change), then the documentation commit `f470c70`, then merge `a65d849` of `docs/02a2-iphone-acceptance` (documents
  only), then the merge `6b34bf3` of `fix/ios-recovery-coldstart-expired` (task 02; `a65d849` is an ancestor of that
  branch, so the merge tree equals the branch tip's), then the merge `dfba555` of `feature/auth-google-web` (task 02A.3;
  `6b34bf3` is an ancestor of that branch, so the merge tree equals the branch tip's), then the merge of
  `feature/auth-apple-signin` (task 02B; `dfba555` is an ancestor of that branch, so the merge tree equals the branch
  tip's), then (local) the merge of `feature/auth-phone-otp` (task 02C; `c8573cd` is an ancestor of that branch, so
  the merge tree equals the branch tip's). All merges had no conflicts; the trees of `0e67110`, `199b8dc` and
  `e42e6d1` equal those of `f1c8973`, `7130080` and `a250f05`, the tested trees, and each documentation commit on a
  merge changes only documents. Cut each new task branch from this tip and merge accepted tasks back into it; `main` is not
  involved.
- **Task 02A, `google_sign_in` 7.x (on origin at `7130080`):** `feature/auth-google7-secure-nonce`, cut from
  the development baseline `5eb1c90`: 6.3.0 → 7.2.0 with an ID-token nonce (see NOW below). Merged into the
  development baseline above (merge `199b8dc`).
- **Task AGP 8.13.2 (origin has the branch at `2621654`; `f1c8973` is on origin through the development
  baseline):** `chore/android-agp-8.13.2`, cut from the development baseline `2621654`: Android Gradle plugin 8.11.1 → 8.13.2 plus a compileSdk floor for four
  plugin modules (see Android below). `docs/ANDROID_AGP_UPGRADE.md`. Merged into the development baseline above
  (merge `0e67110`).
- **Task 02A.1:** `feature/auth-google-signin` `1e41c2c` (on origin), cut from `f01bcc9`: Google sign-in for
  Android (see Authentication below). Merged into the development baseline above.
- **Task 02A.2 on 7.x (on origin at `a9a3027`):** `feature/auth-google-ios-v7`, cut from
  the development baseline `834fdd7`. Merge `f8179dd` = `834fdd7` + `feature/auth-google-ios` `1e6a350` (history
  kept; conflicts in the adapter and its test resolved for the 7.x API), then a documentation commit `a9a3027` (see
  Authentication below). Merged into the development baseline through the UIScene branch below (merge `e42e6d1`).
- **iOS UIScene for Xcode 27 (origin has the branch at `f95d5ca`; `a250f05` is on origin through the development
  baseline):** `fix/ios-uiscene-xcode27`,
  cut from `feature/auth-google-ios-v7` `a9a3027`: `f95d5ca` adopts the UIScene lifecycle (`Info.plist` scene
  manifest, `AppDelegate` on the implicit-engine callback), then the documentation commit `a250f05` records the
  simulator acceptance. `docs/IOS_UISCENE_MIGRATION.md`. Merged into the development baseline above (merge `e42e6d1`).
- **Task 02A.2 on 6.x (on origin at `1e6a350`, kept unchanged):** `feature/auth-google-ios`, cut from the
  development baseline `2621654`: `b489557` (iOS code on 6.x) and `1e6a350` (iOS client configured, nonce preflight).
  Superseded by the 7.x branch above; not for a separate merge.
- **Previous baseline for task 02 (task 01G; not on origin as its own branch, 2026-11-28):** `chore/task01-final-handoff`, a documentation-only commit on
  `fix/android-build-readiness` `8feca38`; its code is the integration tree `2cf3602`. Handoff, integrity check and
  external security-file status: `docs/TASK_01_FINAL_HANDOFF.md`. Pushing it uploaded the commits of the branches
  below as its history; those branches themselves stay local.
- **Integration base:** `fix/import-path-casing` at `6951b29` (on origin). It contains every older branch: `main`,
  `backend-implementation`, `perf/phase-1-startup-baseline`, notifications, iOS, splash, phone auth (`ceb488d`) and the
  repo-cleanup chain (`57d0c5e` → `27869bb` → `8012e84` → `29cfa57` → `6951b29`). `main` (`c29115e`, 2026-09-10) is far
  behind.
- **Integration branch (task 01F, local, not pushed):** `integration/broker-wallet-consolidated`, cut from
  `docs/project-context-refresh` `46e931f`, merges `feature/subscriptions-payments-flutter` `f7d2ffa`,
  `chore/store-compliance-targetsdk36` `950bb2b` and `ops/production-backup-tooling` `b8917a8` (histories kept), plus
  two fixes (remaining import casing, S4 doc guard). LOCAL_TESTED; record, conflicts and WIP reconciliation in
  `docs/INTEGRATION_01F_2026-11-28.md`. The WIP `2118fea` was not merged.
- **Task 01F.1 branch (local, not pushed):** `fix/android-build-readiness`, cut from the integration tip `2cf3602`;
  documentation only (this record). The release APK was built from a `git archive` export of `2cf3602` with no source,
  dependency or hook change.
- **Not in the base `46e931f`** (cut from `ceb488d`, local only unless marked; all of them are in the integration
  branch, either directly or through `f7d2ffa`):

| Branch | Commit | Content |
|---|---|---|
| `backup/subscriptions-payments-web-wip` (on origin) | `2118fea` | WIP snapshot of all subscriptions, payments, web, store and backup work. Source of the six branches below. Not for merge |
| `chore/store-compliance-targetsdk36` | `950bb2b` | `targetSdk` 36, predictive back off, iOS `PrivacyInfo.xcprivacy` |
| `ops/production-backup-tooling` | `b8917a8` | `supabase/backup/` scripts and the backup runbook |
| `feature/flutter-web-foundation` | `53c313b` | Browser HTTP transport, web Maps loader, platform guards |
| `feature/subscriptions-backend-quotas` | `02ec76b` | Migration `20261123100000`, quota tests/rollback/preflight, Staging test mode, Worker quota |
| `feature/payment-backend-tap-play` | `5a6c956` (on `02ec76b`) | Payment migrations `20261123120000`, `20261124100000`, billing/webhook functions |
| `feature/subscriptions-payments-flutter` | `f7d2ffa` (merge `42bd6e5` of payments + web) | Flutter subscription, quota and payment client, Profile plan screens |

  Of the WIP's 147 changed files, only `deno.lock` and the WIP's checkpoint text exist nowhere else; that text is
  archived here byte-identical. The two runbooks are on this branch byte-identical to the WIP.
- **Stashes (keep):** `stash@{0}` ios-notifications-implementation, `stash@{1}` iOS-branch, `stash@{2}` update-some-issues
  "UI rollback backup before restoring HEAD", `stash@{3}` toolkit-cloud-documents-readiness.
- **Working tree:** `macos/Flutter/GeneratedPluginRegistrant.swift` shows as modified (generated; commit only in a dedicated maintenance commit, see `docs/DECISIONS.md`).
  `docs/TASK_01_COMPLETE_REFERENCE_AND_TASK_02_PLAN.md` is committed with task 03A (2026-12-02) as a reference
  document. `.claude/launch.json` (local preview config) stays untracked.
- **Task 03A, Requests Sale count and Google/Apple button wording (committed locally, not pushed):**
  `feature/ui-ux-improvements`, cut from the development baseline `9307f7b` (same tree as origin's `b3aa057`).
  Does not touch or import `feature/auth-account-security` (task 02D). See "Other areas" below.
- **Task 03B, legacy media permission dialog removed (committed, `47f6485`):** same branch, on top of
  `cfdbdfe`. See "Other areas" below.
- **Task 03C, remaining hardcoded user-facing text localized (committed locally, not pushed):** same branch, on top
  of `47f6485`. See "Other areas" below.
- **03A–03C are also on `feature/auth-account-security` (2026-12-03, `git cherry-pick -x`, no conflicts, not merged
  anywhere):** `cfdbdfe` → `1c41b14`, `47f6485` → `96610dd`, `dc80f75` → `5f18c94`, then the test-only fix `ffb4759`.
  The source branch `feature/ui-ux-improvements` is unchanged (`dc80f75`, also on origin) and was not merged.

## Feature status

### Authentication

| Area | Code | Local | Hosted | Device | Notes |
|---|---|---|---|---|---|
| Email sign-up, login, logout, session restore | Base | Yes | Yes | Yes (2026-08/09) | Supabase Auth only; Firebase Auth code removed |
| Password change, forgot, recovery link | Base | Yes | Yes | Yes; the expired-link cold-start fix of task 02 (`d2baa7b`) on a real iPhone XS Max and the owner's real Gmail recovery flow (2026-11-30) | `docs/PROJECT_STATE.md`. Android cold start from an expired link not run. Deferred: FU-02-RECOVERY-NAVIGATION, FU-02-RECOVERY-REPEATED-LINK (`docs/IOS_UISCENE_MIGRATION.md`) |
| Email Change (incl. Secure Email Change) | Base | Yes | Yes | Yes | |
| Delete Account, email accounts | Base | Yes | Yes | Yes (production, 2026-09-14) | Lost-response path NOT RUN |
| Delete Account, every sign-in method (task 02D) | `feature/auth-account-security`: server-verified recent reauthentication (password, phone code, Google ID token, Apple ID token with a challenge nonce), Apple token revocation before deletion, Supabase Storage cleanup, read-back of the auth delete, strict check-session revocation; migration `20261202120000` supersedes the never-applied `20261122140000` (no Model X dependency) | Yes (2026-12-02, agent-run): PGlite pgTAP 52/52, validation and recovery PASS, SQL mutations 23/23; Worker 392/392, mutations 20/20; Flutter new tests 24/24, scoped analyze clean | **Partly** (2026-12-02, owner-approved): H1 rollback-only validation PASS; H2 migration `20261202120000` APPLIED and read back (objects, grants and function sources as in the repository; everything else 13/13 unchanged); staging Worker only: H3b Apple secrets, H4 02D code (#34 `24af491a`). **Production Worker: 02D code DEPLOYED** (H5d 2026-12-06: version #14 `f8b7ecb3` at 100 %, deployment `4bfe6008`, credential-free probes PASS; rollback `b6389479`; H5e PASS 2026-12-06, owner device check 4/4 on a production-configured APK; production acceptance PENDING; section 8f) | **Staging acceptance COMPLETE** (2026-12-02 to 12-04, owner, Samsung and real iPhone through the staging Worker): email, Google (Android and iOS), email + Google, Apple-linked, Apple-only (Apple revocation owner-verified), phone-only; clean-up PASS for each | The Google-only, Apple-only and phone-only deletion release blockers close only after H5 and production acceptance (section 8e). `docs/ACCOUNT_DELETION_02D.md` |
| Single Active Device | Base | Yes | Yes (Worker parity 2026-10-12) | Runtime-verified on staging | Authenticated production A-B test not run |
| Phone accounts, Model X (B1–C4) | Base (`5d15ddb`, `ceb488d`) | Yes (PGlite, Worker 359/359, Flutter 2,453) | **No** | **No** | `PHONE_AUTH_ENABLED` defaults to false. Migrations `20261122120000`, `130000`, `140000` NOT applied; no hook enabled; Worker phone routes NOT deployed. `docs/PHONE_ACCOUNT_SECURITY_DESIGN.md` |
| Phone codes through Meta WhatsApp (task 02C) | `feature/auth-phone-otp`: Edge Function `send-whatsapp-otp` (Send SMS hook: signature, replay and duplicate-send protection, UAE-only and allowlist policy, phone changes refused, Meta authentication template with Copy Code), read-only Meta preflight, Flutter WhatsApp copy and error mapping, RTL-isolated number | Yes (2026-12-01): Deno 23/23 + 21/21 mutations, preflight 3/3; `test/auth` + R4 865 passed / 3 failed (2 test defects in the new test, fixed and re-run 39/39; 1 unrelated `logout_contract_test` timing failure that passes alone); scoped analyze clean | **Sending on for one allowlisted number (2026-12-01, owner-approved S1–S7):** ledger migration `20261201120000` applied and read back; `send-whatsapp-otp` deployed; Send SMS hook enabled; `WHATSAPP_OTP_ENABLED=true`, Meta timeout 2000 ms; Phone provider on (confirmations required, 6 digits, 600 s, 60 s resend, 10 SMS/h). Two real messages delivered (2,396 ms cold, 1,444 ms warm) | **Phone login: OWNER-VERIFIED** on Android (Samsung, 6/6, with the `7e29963` fixes) and iPhone (XS Max, iOS 18.7.9, 9/9, session persistence included; the iPhone login ended the Samsung session, Single Active Device). New-account phone sign-up PASS on Android in task 02D T6b (2026-12-04, Samsung, staging build, after the name fixes `a8e8113` and `a1299ef`); iOS phone sign-up and Android session persistence NOT VERIFIED | Build switch `PHONE_AUTH_ENABLED` off by default. 2026-12-02 fixes (local, 210/210 focused tests): Sign in no longer flashes between the code screen and Home (GoRouter rebuilt `/phone-otp` without its arguments), and the number has its own left-to-right line; both owner-verified on the Samsung. Change Phone's new-number proof open (FU-02C-NEW-NUMBER-PROOF); phone-only deletion is task 02D. `docs/PHONE_AUTH_WHATSAPP.md` |
| Google sign-in / sign-up, Android (task 02A.1) | `feature/auth-google-signin` (`cadd04f`) | Yes (26 Google tests; 204 with related auth files, 2026-11-28) | Yes: owner set up the Google clients (debug SHA-1 only, OAuth app in Testing) and the Supabase Google provider; read-only integrity check after the device test: 2 Google test accounts, one user, profile and identity each, no duplicates or linking | Yes (owner, Samsung, 2026-11-28): new user, Sign-up screen, logout, returning login, cancel, network failure, restart, Arabic/English, second device, email/password regression | **Release blocker: Google-only accounts cannot use Delete Account** (Worker refuses, fail-closed). Off unless built with `GOOGLE_WEB_CLIENT_ID`; the web has its own path (Web row below). `docs/GOOGLE_SIGN_IN_ANDROID.md` |
| Google sign-in / sign-up, iOS (task 02A.2) | Development baseline (merge `e42e6d1`; code from `feature/auth-google-ios-v7`: `google_sign_in` 7.2.0, `google_sign_in_ios` 6.4.0, same nonce design as Android) | Yes: Windows focused auth tests 211/211 (`a9a3027`, `docs/GOOGLE_SIGN_IN_IOS.md`); Xcode 27.2 simulator build and Google sheet presentation and cancel PASS (owner, `f95d5ca`, `docs/IOS_UISCENE_MIGRATION.md`) | Owner-applied, not read back by an agent: the iOS OAuth client (configured in `ios/Flutter/GoogleSignIn.xcconfig`, resolved for Debug, Release and Profile) was added to Supabase Google "Client IDs" before the iPhone test (owner, 2026-11-30). "Skip nonce check" stays OFF (owner policy). The iPhone test created no account (existing Google account) | **Yes, tested scenarios only** (owner, real iPhone XS Max, iOS 18.7.9, Profile build of `f470c70` with Xcode 27.2, 2026-11-30), with an existing Google account: returning sign-in, cancel, Sign-up button, logout, restart with the session kept, second device, Arabic/English, email/password regression. **New-user sign-up NOT VERIFIED** | Off unless built with `GOOGLE_SIGN_IN_IOS=true`; the repository leaves it unset, and turning it on for iOS builds is the owner's decision. Release also needs Sign in with Apple (4.8), the nonce security decision (FU-02A-NONCE-PER-PROCESS) and the deletion blocker above. `docs/GOOGLE_SIGN_IN_IOS.md` |
| Google sign-in / sign-up, Web (task 02A.3) | Development baseline (merge of `feature/auth-google-web`: Supabase OAuth with PKCE, return address `/auth/google-callback`, explicit code exchange, same Single Active Device claim) | Yes (Windows, 2026-11-30): scoped analyze clean; `test/auth` and the web start-route test 779 passed, 1 failed (a pre-existing phone-track guard, corrected in the closeout commit: 1/1 PASS); 33/33 new web tests | Owner-configured for the local origin (2026-11-30): the Supabase callback added to the existing Google Web client's redirect URIs, `http://localhost:5000/auth/google-callback` in Supabase Redirect URLs; the Web client secret proven by the successful sign-ins. **Production web host not configured** | **OWNER-VERIFIED in a real browser, tested scenarios only** (owner, Chrome, `localhost:5000`, release build, existing Google account, 2026-11-30): sign-in, Sign-up with the existing account, Single Active Device both ways (web signs mobile out, mobile signs web out); agent-observed in the built-in browser: callback processed exactly once, reload and new tab keep the session, logout, cancel back to the start screen, failure message in English and Arabic. New Google user on the web NOT VERIFIED | Off unless built with `GOOGLE_SIGN_IN_WEB=true`; the repository leaves it unset. **Not PRODUCTION_READY.** `docs/GOOGLE_SIGN_IN_WEB.md` |
| Sign in with Apple, iOS (task 02B) | Development baseline (merge of `feature/auth-apple-signin`: `sign_in_with_apple` 8.2.0, per-attempt nonce, Supabase ID-token sign-in, same Single Active Device claim) | Yes. Windows (2026-11-30): 43/43 new tests, 7/7 mutations caught; regression 1,345/1,345; scoped analyze clean. Owner's Mac: 132/132 tests; simulator build, unsigned Profile build and signed Profile build (team `XCQ42DUUP5`) PASS | Owner-applied, not read back by an agent: Supabase accepted Apple tokens for the bundle ID on the iPhone (the provider and its Client IDs are in effect); the signed build carries the App ID capability. Owner-reported read-only integrity check: 5 users, 5 profiles, 8 identities (one `apple`), no duplicate users or profiles | **Yes, tested scenarios only** (owner, real iPhone XS Max, iOS 18.7.9, signed Profile development build, recorded 2026-12-01): AP1 button on Login/Sign-up, AP2 native sheet and cancel, AP4 returning sign-in to the same account, AP5 cold restart keeps the session, AP6 logout, AP9 Apple identity linked to an existing Email/Google account, Single Active Device Apple iPhone ↔ Google Android both ways. **NOT VERIFIED:** AP3 new Apple user, AP10 Hide My Email, AP7 same-provider, AP8, AP11, AP12 | Off unless built with `APPLE_SIGN_IN_IOS=true`; the repository leaves it unset. The signed build is for development testing, not an App Store or TestFlight build. **Mandatory release blockers for task 02D:** Apple-only Delete Account and Apple token revocation (FU-02B-DELETION). **Not PRODUCTION_READY.** `docs/APPLE_SIGN_IN_IOS.md` |

Since merge `199b8dc` (2026-11-30) the development baseline runs Android Google sign-in on `google_sign_in` 7.2.0 with
an ID-token nonce (task 02A); the Google row above records the 6.x acceptance of task 02A.1. The 7.x status and its
open follow-ups are in NOW below.

Phone codes are delivered through Meta WhatsApp (owner decision 2026-12-01, task 02C), not by an SMS provider; the
hosted activation is a sequence of separately approved production steps (`docs/PHONE_AUTH_WHATSAPP.md`, section 5),
with an allowlist of the owner's numbers for the first OTP tests on the shared project.

### Notifications

| Area | Code | Local | Hosted | Device | Notes |
|---|---|---|---|---|---|
| Inbox, follow-up reminders, Android FCM push | Base | Yes | Yes: migrations `20261120130000` and `20261121090000` applied 2026-11-21; `push-dispatch` (nonce) deployed; scheduler active since 2026-11-21 | Yes (Samsung, groups 1–7) | Open: 5c second account, 5d second device, 6(b) Arabic visuals, production retry path |
| iOS push (APNs) | Base (`831e7c9`); task 03 on `feature/ios-push-apns` (from `5a2d32f`, local, not pushed): `push-dispatch` APNs parity (alert push type, per-notification collapse id, one-day expiry, `THIRD_PARTY_AUTH_ERROR` as `apns_auth_error` without OAuth refresh or device deletion). 2026-12-05, committed locally: the iOS app icon badge follows the server-confirmed unread count (native `app_badge` channel; 0 on sign-out or when push is off in the app); `push-dispatch` sends the recipient's unread inbox count as `aps.badge` (two service-role reads on `notifications`, no migration; a failed count sends without a badge) | Yes (agent, Mac): 2026-12-04 Deno `fcm.test.ts` 12/12 and `handler_test.ts` 12/12 steps; 2026-12-05 Flutter notification suites 150/150, scoped analyze clean, Swift handler type-checked; server badge: `fcm.test.ts` 15/15, `handler_test.ts` 17/17 steps, `deno check` clean | Owner-reported 2026-12-04: topic-specific Development and Production APNs keys uploaded to their Firebase slots, Team ID matching, Sign in with Apple key separate; App ID push proven by the development profiles. `push-dispatch` from `d7f3821` (APNs parity + `aps.badge`) DEPLOYED 2026-12-05 02:03 local, owner-approved: platform version 8, ACTIVE, `verify_jwt=false`, deployed code hashes match `d7f3821`, scheduler calls on version 8 return 200 (before: version 7, code identical to `1a240bd`; rollback source prepared, would create version 9, owner approval needed). Read-only (agent, 2026-12-04 UTC): I2 PASS (one iOS row, active session, locale `ar`); I10 no APNs or FCM error in the logs or the jobs, but the iPhone's sent jobs were deleted with their inbox rows (cascade) | DONE for development APNs (task 03 closed 2026-12-05). iPhone on version 8: owner-reported PASS for delivery, the background icon badge before opening, badge = in-app unread count, permissions, I4 navigation, I6, I7, I2, I9 (and earlier I3, I5); agent read-only I10 PASS per job (two v8 jobs `sent`, attempt 1, FCM id, no error; 16 runs all 200). Owner-confirmed PASS: Android regression on v8 and I8 Single Active Device. TestFlight/App Store production-APNs acceptance is a TASK 07 release gate (not tested) | `docs/NOTIFICATIONS_PRODUCTION_PLAN.md`, "Task 03, iOS push completion" |

### Subscriptions and quotas

| Area | Code | Local | Hosted | Device |
|---|---|---|---|---|
| Server entitlements, quotas, cutover/cutback | `feature/subscriptions-backend-quotas` | Yes (real PostgreSQL 17, emulated pgTAP, mutation and race checks) | **No**: no subscription object exists on production | No |
| Flutter plan screens and quota client | `feature/subscriptions-payments-flutter`, integration branch | Yes (integration branch full suite 8,489 pass / 13 skip, 2026-11-28, on a case-sensitive export; WIP 8,490 / 13 on 2026-11-26) | – | No |

**Owner status, 2026-12-09: DEFERRED — EXISTING IMPLEMENTATION PRESERVED — AWAITING OWNER BUSINESS DECISION.**
Everything above exists and stays: tables, migrations, Edge Functions, RLS, models, repositories, controllers, plan
screens, the Tap and Play work, the quota infrastructure, the feature flags, the tests and the docs. Postponed, not
cancelled: the final architecture, prices, free-tier limits, the remaining implementation, payment-provider
activation, IAP configuration, applying the pending migrations, and commercial launch. Nothing of it may be deleted,
disabled, rolled back or refactored, and `SUBSCRIPTION_BACKEND` / `BW_PUBLIC_RELEASE` stay as they are.

On the base branch quotas are **not** enforced: core entities always allow creation, and with `SUBSCRIPTION_BACKEND`
off the Toolkit gates allow every use. That is a known production gap, closed only by the subscription work above.
Release procedure: `docs/SUBSCRIPTION_PRODUCTION_RUNBOOK.md`. The legacy Firestore half of that gap is gone: it never
enforced anything (every call threw into a fail-open `catch`), and it was removed on 2026-12-09 with the rest of the
obsolete Firebase backend — `docs/FIRESTORE_SECURITY_FINDING.md`,
`docs/LEGACY_FIRESTORE_QUOTA_REMOVAL_PLAN.md`. **Firebase is now push-only.**

### Payments

| Area | Code | Local | Hosted / sandbox | Device |
|---|---|---|---|---|
| Tap Payments (web cards), UAE VAT invoices | `feature/payment-backend-tap-play` + Flutter branch | Yes, fake Tap only | **No**: no Tap test key, no sandbox run | – |
| Google Play Billing (direct, `in_app_purchase_android` 0.5.5) | Same | Yes, fake Play only | **No**: no Play Console product | No. LOCAL_TESTED only: compiled and packaged in the 01F.1 release APK (Billing Library 9.1.0, `BILLING` permission, `ProxyBillingActivity`); no purchase ever run |

Final prices (owner, 2026-11-26): AED 20.00 monthly, AED 180.00 yearly, VAT included. RevenueCat, Stripe and Ziina are not
used. No real payment has been made.

### Flutter Web

| Code | Local | Hosted |
|---|---|---|
| `feature/flutter-web-foundation` (also merged into the Flutter subscription branch and the integration branch) | Boots, signs in, keeps its page on refresh and completes the billing journey in a local browser with fakes; release web build compiled 2026-11-24, and again from the integration branch 2026-11-28 | `app.brokerwallet.ae` serves an older build (1.0.0+1); its Cloudflare project was not inspected |

Not web-ready: Scanner and Signature crash on open, Images to PDF and Combine PDFs are expected to, Maps need
`BW_MAPS_ENV` and the web key file on port 8080 (`docs/GOOGLE_MAPS_KEYS.md`; the old `GOOGLE_MAPS_WEB_API_KEY` now switches maps off), media upload, Quotation PDF, sharing and web realtime are unverified. The Toolkit web design
waits for the owner. The base branch lacks the web startup fixes (the WIP recorded a white screen at startup before
them).

### Production infrastructure

- **Supabase** project `rbvcnvqpdqrhywcgxkne`, the only project (staging = production), Free plan, no managed backup,
  PITR off. Migration history ends at `20261202120000` (task 02D reauthentication challenges and Storage inventory,
  applied 2026-12-02, 23 rows; before it `20261201120000`, the WhatsApp OTP ledger, applied 2026-12-01). 5 accounts; several already exceed
  the planned Free limits. Since then two old accounts were deleted around 2026-11-28; the owner explicitly confirmed
  in chat on 2026-11-30 that the owner deleted them (which ones, and how, not recorded; not read back). After the
  Apple iPhone acceptance the owner reported a read-only integrity check (2026-12-01): 5 users, 5 profiles,
  8 identities (one `apple`), no duplicate users or profiles.
- **Backup:** encrypted logical backup `20261126T194340Z` on the owner's drive `F:\BrokerWallet\ProductionBackups\`,
  verified by decryption, checksum and row counts. **No isolated full restore yet** (Task 01B: needs the owner's
  approval of a temporary recovery project). After any restore re-create the three `auth.users` triggers. Not in any
  dump: R2 media, Vault secret, function/Worker secrets, auth settings, Firestore. `docs/PRODUCTION_DATABASE_BACKUP_RUNBOOK.md`.
- **Cloudflare Worker** `r2-profile-upload`: production code of 2026-10-21 (Toolkit cloud documents, `64a9589b`),
  re-read 2026-12-04 (`docs/ACCOUNT_DELETION_02D.md` section 8f): its served sources equal commit `75b3894`; since H5a
  (2026-12-04) the same code runs as version #13 `b6389479` (deployment `fcd1645a`) with the two Apple secrets added;
  custom domain `media-api.brokerwallet.ae`, cron `*/5`; Version URLs (preview URLs) turned off 2026-12-04 (H5-S). Since
  H5d (2026-12-06 10:52:18Z) deployment `4bfe6008` serves the 02D version #14 `f8b7ecb3` (sources `daee86d`, etag
  equal to staging #34) at 100 %; rollback target `b6389479` (#13, the `75b3894` code with the Apple secrets). Staging Worker
  `r2-profile-upload-staging` runs the 02D code (#34 `24af491a`, sources equal `daee86d`). No phone or subscription
  Worker code is deployed to production.
- **Android:** application id `com.nmodigital.brokerwallet`. Base branch is `targetSdk` 35; Play requires 36
  (fixed on `chore/store-compliance-targetsdk36` and the integration branch). **Release APK of `2cf3602`: build PASS,
  LOCAL_TESTED** (01F.1, 2026-11-28): `targetSdk`/`compileSdk` 36, **debug-key signed** (no release keystore used; not
  uploadable), 16 KB alignment OK, store-compliance hook 0 critical. Not installed on any device; no release-key,
  public-release (`BW_PUBLIC_RELEASE`) or App Bundle build. Evidence and remaining findings: the 01F record.
  **AGP 8.13.2** (`chore/android-agp-8.13.2`, 2026-11-29): debug and release APK builds PASS, LOCAL_TESTED; the
  release APK is again **debug-key signed** (not uploadable), `targetSdk` 36, 16 KB aligned. AGP 8.13 checks AAR
  metadata in library modules, so four plugins compile against SDK 34 through a scoped `finalizeDsl` floor. Not
  installed on any device. `docs/ANDROID_AGP_UPGRADE.md`. Merged into the development baseline (merge `0e67110`);
  the merged tree equals `f1c8973`'s, so this build evidence covers it and was not repeated.
- **Android release signing (2026-12-09, `chore/auth-build-configuration`, CODE + LOCAL_TESTED, uncommitted):** the
  Play Console app is a **draft** under the NMO DIGITAL organization account (owner `info@nmodigital.com`), free
  download with paid in-app subscriptions, **Play App Signing enabled** with Google-generated quantum-ready hybrid
  keys; all six public fingerprints collected, no AAB knowingly uploaded, **upload key registration unverified**. The
  owner created the **three Android OAuth clients** for the Play certificates (accepted by Google Cloud; six clients
  now), with Web, iOS and debug preserved; OAuth branding, logo, homepage, privacy and terms saved (texts not final),
  publishing status Testing, brand verification pending; `brokerwallet.ae` verified in Search Console; **corporate
  billing closed**, verification pending with Google Support. In the repository a release build can no longer be
  signed with the debug key by any route: `android/app/build.gradle` **fails** when the signing configuration is
  missing, incomplete, or is the debug keystore in disguise; the earlier command-line override was removed.
  Store-readiness is decided by **fingerprint equality**, not by names: `android/signing_certificates.properties`
  (tracked, public fingerprints only) holds the approved `upload.sha256` and the three `play.sha256` values, and the
  verifier refuses any artifact whose signer is not the approved one — **including a refusal to pass while no approved
  fingerprint is recorded**, which is the state today. The debug certificate cannot be declared approved either.
  Added: `android/key.properties.example`, `android/signing_certificates.properties`,
  `tool/create_upload_keystore.ps1`, `tool/verify_android_signing.ps1`
  (15 checks pass, 3 informational, none failed; it rejects the existing debug-signed release APK), a guard test
  (`test/android`, 13 tests pass), and a widened `key.properties` ignore rule. **Verified by running Gradle**
  (`--dry-run`: the task graph is built and the gate judged, nothing is compiled or signed): `assembleRelease` and
  `bundleRelease` both fail for a missing configuration, a missing keystore file and a debug keystore in disguise,
  `installRelease` does not exist while signing is unconfigured, and `assembleDebug` / `assembleProfile` succeed with
  the gate silent. `flutter analyze` 67 issues, all informational and all pre-existing, no error or warning;
  `test/auth` 829 tests pass. **Still no upload key and no release-signed artifact**, so no store build exists.
  `docs/ANDROID_RELEASE_SIGNING.md`, `docs/NMO_DIGITAL_SIGNING_STANDARD.md`.
- **Google Maps (2026-12-11, company keys): CODE + LOCAL_TESTED; live PASS on web and iOS simulator; owner-reported working on the Samsung and a physical iPhone.** The hardcoded personal key
  is gone from `AndroidManifest.xml` and `AppDelegate.swift` (still in Git history; hash in
  `config/maps/retired_maps_keys.sha256`, refused by every build). Every build names one environment,
  `--dart-define=BW_MAPS_ENV=development|production`, and receives only that environment's key: Android from
  git-ignored `android/maps.properties` (or the environment) through `android/app/maps.gradle`, iOS from git-ignored
  `ios/Flutter/MapsKeys.xcconfig` through the *Google Maps Key* build phase, web from git-ignored
  `config/maps/web_keys.json` compiled in by selection. No selection → every map shows "Map not available" and Google
  is never contacted; release artifacts without a selection, App Bundles and iOS archives without production, and
  missing, malformed or retired keys stop the build. Isolated/local acceptance builds never initialise Maps. Map types
  cycle Standard → Satellite → Hybrid. Verified on Windows: `test/maps` and the affected regressions (only the 8
  historical failures remain), analyze 67 info, Gradle gate `--dry-run` cases, a debug APK and a web build checked
  by key hash. The six key values are with the owner (entry: `docs/GOOGLE_MAPS_KEYS.md` §4); iOS on the Mac
  (§8a): simulator live check PASS (Home, markers, three map types, details map, picker, zoom, rotate; tilt not
  verifiable on the simulator), archive gate refuses no/development selection and injects only the production key; the
  iOS compass sat under the status bar / search bar and is now padded below the controls on iOS only, with every
  camera shifted so the frames are unchanged. Physical iPhone: owner-reported working in a Release build (2026-12-11). Open decisions: upload-key APKs match no key; web Maps (8080) and web Google sign-in (5000) need
  one hosted change. `docs/GOOGLE_MAPS_KEYS.md`, company rule `docs/NMO_DIGITAL_SIGNING_STANDARD.md` §21.
- **Store gates open:** Apple has no identified basis for the no-IAP iPhone model (UAE); Google Play UAE billing choice
  for Tap; Sign in with Apple (DEVICE_VERIFIED for the tested scenarios but off by default; Apple-only deletion and
  token revocation pass staging acceptance, production Worker not deployed, task 02D); export-compliance answer; R8; App Links; store privacy answers; release signing. The
  store-compliance hook scans the main checkout unless the command starts with a `cd` into a folder inside it; an
  iOS build of the integration tree is still blocked by its Apple-only `supabase/config.toml` finding (owner decision).

## Other areas (details in the archive and topic docs)

Offer, Owner and Quotation private media, land/plot plan attachments, Search, Share, Favorites, Home filters, Toolkit
tools S1–S5 and cloud documents (production Worker since 2026-10-21; real-phone check owed), responsive hardening
R1–R8A, offline-first performance work (`docs/PERFORMANCE_OFFLINE_FIRST_MASTER_TRACKER.md`) and the launch screen.

**Task 03A, targeted UI/UX fixes (2026-12-02, committed locally, not pushed):** `feature/ui-ux-improvements`, cut
from the development baseline `9307f7b`.
- **Issue 01, Requests list Sale count:** the Sale stat card compared `requestType` against the literal `'sale'`;
  the only values the app ever writes or reads are `'rent'` and `'sell'` (`public.listing_transaction_type`;
  `RequestTab.sell` in `add_requested_viewmodel.dart`), matching `offerType` in the parallel `offers_list_view.dart`.
  `'sale'` never matched, so the Sale count was always 0 and tapping the Sale card to filter also silently showed
  nothing. A first fix compared against `'sell'`; the owner then reported the Sale card still at 0 on the device
  (screenshot: Rent 3, Sale 0, every visible card a Rent request) and asked for the UI to use "sale", not "sell".
  Final fix: `RequestedListViewModel.saleFilter = 'sale'` is the Sale filter key, and
  `RequestedListViewModel.isSaleType` treats `'sell'` and `'sale'` (trimmed, case-insensitive) as Sale; the stat-card
  count in `requests_list_view.dart` and the tap filter in `filteredRequests` both use it. The stored value is
  unchanged (`'sell'`, the only one the enum and `core_entity_payload_builder.dart` accept). Small `Key`s were added
  to the two stat cards for deterministic testing (no visual change). No backend, pagination, cache or filter-scope
  change. If the account has no active Sale request, 0 is the correct count.
- **Issue 02, Google/Apple button wording:** the Apple button on Login and Signup already said "Continue with
  Apple" (`continueWithApple`), which matches Apple's HIG. The Google button showed only the bare brand name
  "Google" (`google` ARB key), inconsistent with Apple's fuller phrasing and against Google's own branding
  guidelines, which call for a full-sentence title next to the logo. Both screens call the same shared sign-in flow
  for existing and new users (`LoginViewModel.signInWithGoogle` / `SignUpViewModel.signUpWithGoogle` both delegate to
  `AuthViewModel.signInWithGoogle` through `GoogleSignInFlow`), so the fix sets the `google` ARB value (en/ar) to
  "Continue with Google" / "المتابعة باستخدام Google" — the same title pattern as Apple's. No logo, color, size,
  OAuth, nonce, Supabase config or tap-handler change.
- **Tests:** new `test/lists/requests_sale_rent_count_test.dart` (11 widget tests: the task's count table, cross
  status-filter leakage, tap-to-filter, create/edit/type-change/delete via successive stream emissions, Arabic) and
  new `test/auth/google_button_wording_test.dart` (EN/AR ARB guard, wording/size/order on Login and Signup, Arabic
  RTL/dark/narrow/large-text layout, the existing Apple-availability gate unaffected); one stale assertion in the
  existing `test/auth/apple_sign_in_test.dart` (`_buttonWith('Google')`) updated to the new label. LOCAL_TESTED:
  `flutter analyze` on the five changed/added files clean; the two new test files (11 tests) and the touched
  `apple_sign_in_test.dart` (43 tests) pass; the adjacent Requests suites (`r5a_requests_responsive_test.dart`,
  `list_week_grouping_screens_test.dart`, `requests_local_first_test.dart`, `requests_keyset_pagination_test.dart`,
  `home_count_requests_test.dart`, `favorites_request_count_test.dart` — 140 tests) pass unchanged; `git diff --check`
  clean. Those results were for the first ('sell') fix. **The final 'sale' revision was NOT run** (owner's
  instruction: the owner runs analyze and tests); the only test change for it is the tap-filter expectation in
  `requests_sale_rent_count_test.dart` (`selectedFilter` is now `'sale'`). **Not yet device-verified** (owner):
  Samsung and iPhone should confirm the Sale/Rent counts on a real mixed list (add one Sale request: the card must
  show 1) and the two button labels in English and Arabic, light and dark. Does not touch or import task 02D
  (`feature/auth-account-security`). Committed locally on `feature/ui-ux-improvements`; pushing is the owner's step.

**Task 03B, legacy media permission dialog removed (2026-12-02, committed locally, not pushed):** same branch.
- **Dialog:** the app-made "Media Permission Required / الحاجة لإذن الوسائط" pre-permission dialog ("Allow Access /
  Not Now", "the next dialog will come from your device") was the private `_showPrePermissionDialog` in
  `clean_permission_service.dart`. It ran before every request of that service: media (gallery, video, documents),
  camera, microphone, camera + microphone, and location (`clean_location_service.dart`). Reached from Edit Profile
  (profile photo from gallery and camera), the Owners fallback media path (`CleanMediaService.showMediaSelectionDialog`;
  the Supabase path already uses `OfferMediaPicker`) and the location service. Offers, land/plot plan attachments,
  Quotation, Scanner, Images to PDF, Combine PDF and Signature never used it (their source guards forbid it).
- **Platform check, from source:** iOS deployment target 15.0, so `image_picker_ios` 0.8.13+6 opens PHPicker for the
  gallery, which needs no photo-library authorization (the `PHPhotoLibrary requestAuthorization` path is the pre-iOS
  14 `UIImagePickerController` fallback only). On Android `image_picker` and `file_picker` open the system picker,
  which grants access to the picked items only. So gallery, video and document selection need no permission at all.
  The camera does (Android declares `CAMERA`; iOS asks natively).
- **Change:** the dialog widget and `requestStoragePermissions` (with its unused `_getAndroidSdkVersion` and
  `_showLimitedAccessSnackBar`) are removed; `CleanMediaService` gallery/multi-image/video/document picks open the
  system picker directly; camera, microphone and location are requested with the system dialog at the moment of use.
  The permanently-denied Settings dialog and the denied message are unchanged; picker cancellation still returns
  null. `AndroidManifest.xml`, `Info.plist` and the ARB files are unchanged (the dialog's keys stay, unused).
  `permission_service.dart`'s separate rationale dialog is untouched: its only user, `MediaPermissionWrapper`, has no
  caller.
- **Not run** (owner's instruction: no tests, analyze or builds). **Not device-verified:** the owner checks the Edit
  Profile gallery and camera on Samsung and iPhone (the system picker opens at once; the camera shows only the
  system permission prompt the first time).

**Task 03C, remaining hardcoded user-facing text localized (2026-12-02, committed locally, not pushed):** same
branch, on top of `47f6485`. Presentation text only: no auth, verification, business, backend or design change.
- **Media:** details gallery "View All", "Media Gallery" title and video "Retry" are localized; the raw video
  exception text is no longer shown. The full-screen viewer counter uses `mediaCounterOf` ("{current} of {total}" /
  "{current} من {total}") and localized type labels. The upload grid's "Add Media", "+N more" (`mediaMoreCount`),
  "Converting HEIC..." and the upload widget's "Replace" (`planAttachmentReplace`) are localized.
- **Email verification screen:** every text, toast and button uses `AppLocalizations`, so it follows the chosen
  language before sign-in; the address is shown LTR. Logic unchanged.
- **Sign-up and login:** field validation messages are localized; `AuthFailure` codes map to existing localized
  keys through the new `auth_failure_message_key.dart` (`authFailureMessageKey`), so no English backend text is shown.
- **Other screens:** Edit Profile toasts, media/location picker errors, map picker, the email verification dialog,
  match details (errors, "Up to"/"Any budget"), the Quotation discard dialog, payment methods, signed-out toast and
  PDF footer (`pageOf`), the Offers list swipe "Delete", the Analytics placeholder and the "sq ft" unit
  (`squareFootageUnit`). Raw exception text is replaced by fixed localized messages.
- **ARB:** 28 new keys in both `app_en.arb` and `app_ar.arb`; existing keys reused wherever they fit.
- **Tests adjusted to the localized text:** `real_email_verification_route_test.dart` (localization delegates),
  `r5c_owners_responsive_test.dart` (Arabic "+2" label) and `r6b_quotations_responsive_test.dart` ("keepEditing").
- **Kept as is:** the inline "1/10" gallery counter, the "AED" currency code, the match-details date format, and
  unused legacy files (`permission_service.dart`, `media_permission_wrapper.dart`, `EmailVerificationViewModel`,
  `UniversalMediaViewer`, `OptimizedFavoriteCard`) and the subscription preview screen.
- **Not run** (owner's instruction: no tests, analyze or builds). **Not device-verified:** the owner checks both
  languages on the device.

## UI polish and icon assets (2026-12-07, branch `fix/ui-polish-audit`)

LOCAL_TESTED, not DEVICE_VERIFIED and not built for iOS: one look for fields, large actions, empty states and filter
chips, 48 dp targets, spoken names, sharp icons and launcher icons, and a deeper green under white words
(`AppColors.primaryFill`), a Welcome screen that no longer moves on a language switch, Arabic hints on the right,
and a required terms agreement at Sign up (not recorded on the server).

Dark mode (2026-12-08): a dark palette derived from the brand green, dark Google Maps, matching system bars and a dark
launch splash. Profile offers "Same as phone", Light and Dark. The Add forms use the filled field of the Quotation
form, selectors are one pill chip, and Arabic dates use 0-9. Screens were checked as rendered pictures with stand-in
fonts and no map tiles. Details: `docs/UI_POLISH_AUDIT.md`, `docs/ICON_ASSETS_AUDIT.md`. Open: the owner's device
check in both appearances, and an iOS build.

## Corporate email OTP, branding and deliverability (updated 2026-12-10, branch `feature/corporate-email-otp-branding`, consolidated into `development/broker-wallet-unified-complete-ios`)

Its own task, kept out of the Android signing, legacy Firebase and subscription work. Owner-approved direction
(2026-12-09): **official Supabase email OTP, no paid Custom Domain**. On 2026-12-10 the owner approved connecting the
screens and completing local development and testing. **Nothing hosted has changed**: no setting, template, Resend
option, DNS record or Cloudflare project.

| Part | Status |
|---|---|
| Code entry on every applicable screen: sign-up, forgot password, both email-change addresses, Add Email, and the password-change reauthentication | **LOCAL_TESTED** (mock HTTP, widget and guard tests); off by default (`EMAIL_OTP_ENABLED`) |
| Security corrections: the current password is still sent with the emailed code; email-change completion is read back from the server; recovery waits for the latch; addresses are bound before any request | **LOCAL_TESTED** |
| Real local Supabase and Mailpit acceptance (`test/integration_local/`) | **CODE**: blocked, no container engine on this machine; downloading one needs the owner's permission |
| Templates: stage 1 (code and link) and stage 2 (code only), versioned, with an inventory; no fixed expiry promise; bilingual subjects | **LOCAL_TESTED** (guards); **not deployed** |
| Brand-asset package `brand-assets/public/` for Pages `broker-wallet-assets` / `assets.brokerwallet.ae`, with a real `404.html` and the versioned `brand/v1/` | **LOCAL_TESTED** (guards, reproducible export); **not deployed** |
| Hosted settings (OTP length and expiry, secure change policies, rate limits, SMTP gap, tracking) | **Partly read 2026-12-11** (Dashboard, read-only, nothing saved). OTP length **8**; expiry 3600 s; token verifications 30 per 5 min per IP; sign-ups and sign-ins 30 per 5 min per IP; 60 s per user; 30 emails per hour; CAPTCHA off; security notifications off; secure password change and require-current-password off. **Release blocker BLK-OTP-LENGTH**: the client default `BW_EMAIL_OTP_LENGTH` is 6. H1, H7, H9 and H10 are still unread. Details: `docs/CORPORATE_EMAIL_OTP_IMPLEMENTATION.md` section 4.1 |
| Production acceptance | **Not started.** Not production-ready |

The details are in `docs/CORPORATE_EMAIL_OTP_IMPLEMENTATION.md`:

- section 0, corrections to the 2026-12-09 claims;
- section 7, the compatibility matrix;
- section 9, the 12-step migration and the local-stack owner action;
- section 13, the test results;
- section 14, integration readiness.

- Full suite: 9,069 pass, 13 skipped, 11 failed.
  - 1 failure was caused here and fixed.
  - 2 are a flaky Windows temp-folder lock that passes in isolation.
  - 8 are pre-existing from `73ac27e`: `test/forms/unsaved_form_guard_test.dart` and the quotation localization
    scan. They fail identically on `73117cb`.
- The analyzer is unchanged at 67 `info`.
- Open, and deliberately separate:
  - root SPF is absent;
  - `_dmarc` is `p=none` with no `rua=`;
  - the root MX means `verify@brokerwallet.ae` probably cannot receive.

  Each needs an approved sending inventory first.
- `api.brokerwallet.ae` stays an optional future improvement.

## Consolidated branch and open task register (2026-12-10)

**Branch `development/broker-wallet-unified-complete-ios`.** The owner approved it on 2026-12-10. It was created from `85da32f` and merges
`chore/remove-legacy-firebase-backend` (merge commit **`2cf8f8e`**, no conflicts, history preserved). The
documentation commit that records it is the branch tip.

- **What it contains:** every approved committed workstream, including all six of `73ac27e`, `81f59da`, `47e3cf1`,
  `b91d113`, `73117cb` and `85da32f`. Every local and remote branch is contained, except the superseded
  `update-app-icon` and WIP backup, and the patch-equivalent `feature/ui-ux-improvements`.
- **Status:** LOCAL_TESTED on Windows. **Not pushed. Not production-ready.**
- **Unchanged:** `development/broker-wallet-unified` (`73ac27e`), `main` and both feature branches.
- **The Mac uses this branch,** not the email-only `85da32f`, once the owner pushes it.
- Record and Mac handoff: `docs/INTEGRATION_COMPLETE_IOS_2026-12-10.md`.

**Open tasks for this branch.** This is the one register; each item is its own task, and each needs the owner's
approval of that exact step:

| Id | Task | Status |
|---|---|---|
| PUSH-COMPLETE-IOS | The owner pushes `development/broker-wallet-unified-complete-ios` with GitHub Desktop. That also publishes `47e3cf1` and `b91d113`, which were never pushed | Done: origin `…-complete-ios` and `…-complete-android` both = `a1c267b` (Mac fetch, 2026-12-10) |
| MAC-OTP-ACCEPTANCE | Real local Supabase and Mailpit acceptance of Email OTP on the Mac (installed Docker Desktop; `bw_screenshots` untouched), then iOS simulator checks | LOCAL_TESTED (2026-12-10): loopback fixed with Docker Desktop `local-only-port-binding`; code-only stack 12/12 + 25/25, hybrid stack 12/12 + 13/13, Add Email at the server; simulator UI PASS (sign-up EN light, AR dark RTL with Arabic-Indic digits, EN dark with resend; Add Email), no non-local connection seen. Findings for the main conversation: recovery session can claim itself (confirmed), rate limit reveals account existence, Add Email sheet still mentions a link. The Add Email UI run used a privileged local fixture (synthetic phone-style account), not phone-provider end to end. Evidence: `docs/INTEGRATION_COMPLETE_IOS_2026-12-10.md` sections 11–13 |
| MAC-REGISTRANTS | Regenerated `macos/` and `windows/` registrants (Linux already current), byte-identical to a clean build of `a1c267b` | Done (2026-12-10): policy settled by the owner (dedicated maintenance commit, `docs/DECISIONS.md`); committed alone as `chore(platform): regenerate plugin registrants after Firestore removal`, right after the documentation commit |
| MAC-REGRESSION | Full `flutter test` and `flutter analyze`, an iOS build, and the open UI acceptance (dark mode, RTL, email screens in both languages) | Done (2026-12-10): analyze 67 `info` (baseline); simulator debug build PASS; full suite 8,824 pass / 25 skip / 264 fail = the 8 known + 256 macOS-host test failures (FU-MACOS-TEST-HOST); UI acceptance PASS (section 12) |
| FU-MACOS-TEST-HOST | On macOS, `flutter_cache_manager` 3.4.2 picks its SQLite index (`sqflite`, no channel in `flutter test`), so 15 media/favorites/perf test files time out or leak `databaseFactory not initialized`; plus one Hive `tearDownAll` order issue in `offer_media_session_test.dart`. Tests written for the JSON index on Windows. Not a product or merge regression. Not fixed here | Open |
| FU-UNSAVED-FORM-REGRESSIONS | The 8 failing tests from `73ac27e`: 7 in `test/forms/unsaved_form_guard_test.dart` and 1 in `test/quotation/quotation_legacy_removal_test.dart`, the latter = FU-QUOTATION-EN-QUOTATIONID. Suggested branch `fix/unsaved-form-regressions`. Not fixed here | Open |
| SEC-RECOVERY-CLAIM | A recovery-code session (`amr=otp`, `aal1`) can call `claim_current_app_session()`, which returns true, and then reads business data (local server probe: unclaimed 0 rows, after the claim 1 row). Security review done 2026-12-11 (`docs/SEC_RECOVERY_CLAIM.md`): LOW, a gap in defense in depth, not an escalation, because a valid recovery code or link already lets its holder set a new password. **Fix R1** (migration `20261211120000`): both session functions refuse a JWT whose `amr` names `recovery`, i.e. the app's own PKCE link recovery | **OPEN.** R1 is CODE + LOCAL_INTEGRATION_TESTED (2026-12-11), committed `c112c08` on `fix/security-recovery-session-guard` (on origin), not hosted, not PRODUCTION_READY. PGlite: pgTAP 827/827 (new 43, existing 784), validation, rollback and 13/13 mutations. Real local Supabase Auth (owner's run, `docs/SEC_RECOVERY_CLAIM.md` section 5a): **82/83 assertions**; the one failure expected `session_superseded` but got `session_missing`, because the password change had already revoked the old session (a test expectation, not an R1 defect); a real PKCE recovery JWT carries `amr=recovery` and is refused before and after a refresh; ordinary sign-in unchanged; rollback verified; the stack is stopped with its volume kept. **R1 does not fix `amr=otp` recovery** (code, or a link without PKCE): the acceptance kit still prints the FINDING. The hosted recovery code behind that residual is 8 digits, with only a per-IP verification limit (SEC-RATE-LIMIT-ENUMERATION, `docs/SEC_RECOVERY_CLAIM.md` section 10). Next: owner decision on R2 or explicit risk acceptance (`docs/SEC_RECOVERY_CLAIM.md` section 7) |
| SEC-RATE-LIMIT-ENUMERATION | `/recover` twice inside 60 s: unknown address 200, 200; existing address 200, 429 `over_email_send_rate_limit`. A repeated `/signup` for an existing unconfirmed address also gets 429. Bodies are uniform, but the 429 reveals that the account exists. Reproduction: `tool/acceptance/email_otp/enumeration_probe.py` in the preserved acceptance kit (section 13). Read-only review 2026-12-11 (`docs/SEC_RECOVERY_CLAIM.md` section 10): hosted GoTrue v2.199.0; `/signup` (empty `identities`) and `/otp` with `create_user: false` (422) reveal existence too; `/verify` has only a per-IP limit and no per-code attempt limit; with the hosted 8-digit code, guessing needs about 250,000 IP-hours; one IP could use up the 30-emails-per-hour quota; CAPTCHA is off, and turning it on would break installed builds | **OPEN**: not eliminated, not accepted. The account-existence signals, email-quota abuse and `amr=otp` stay open findings. No hosted OTP-length or rate-limit change is needed at present. Next: owner decisions on the password-changed notification and on a CAPTCHA checkpoint before a public release |
| UX-ADD-EMAIL-LINK-COPY | With codes on, the Add Email sheet (`email_addition_dialog.dart`) still says "Click the verification link" and "A verification email will be sent". Screenshot evidence in the Add Email UI run | Open |
| UX-OTP-ERROR-KEYBOARD | On the sign-up code screen the keyboard covers part of the code error text (seen in the Arabic dark run) | Open |
| PRODUCT-EMAIL-PROVIDER-ALLOWLIST | Sign Up accepts only the six `EmailValidator.knownProviders` (gmail, yahoo, outlook, hotmail, icloud, protonmail); any other domain, corporate ones included, is refused before a request | Open: product decision |
| ACCEPTANCE-KIT-REPO | The sanitized Email OTP acceptance kit in `tool/acceptance/email_otp/`: server scripts, the enumeration diagnostic, simulator tests for an isolated export, run scripts and a README. Guards: loopback only, no default endpoint, production markers refused, privileged fixtures only on a named Supabase CLI container whose accounts are all synthetic. The recovery-claim and enumeration weaknesses print as FINDING, never as PASS | Done (2026-12-10, committed as `test(auth): preserve reproducible local email OTP acceptance kit`). Verified in its committed form on the local stack: guards, server 23/23 + FINDING SEC-RECOVERY-CLAIM present, Add Email server 8/8, enumeration diagnostic reproduces the finding, simulator sign-up and Add Email with no non-loopback socket. **`hybrid_stage1_checks.py` has not been re-run since it was sanitized** (its original inline run passed 13/13) |
| EMAIL-OTP-HOSTED | Read hosted settings H1–H10, then Pages `broker-wallet-assets` and DNS, stage 1 templates, device acceptance and production activation. `EMAIL_OTP_ENABLED` stays off in production until everything passes, and SEC-RECOVERY-CLAIM has had its security review | H2, H4 and H6 read 2026-12-11 (read-only); the rest not started. **Release blocker BLK-OTP-LENGTH**: hosted codes are 8 digits and the client default `BW_EMAIL_OTP_LENGTH` is 6. A build with codes on would refuse every real code. Production is unaffected while `EMAIL_OTP_ENABLED` is off |
| FIREBASE-HOSTED-RETIREMENT | Inventory and retirement of the hosted legacy Firebase resources (repository half done) | Not started |
| PUSH-DEVICE-ACCEPTANCE | FCM and APNs delivery on real devices after the Firestore removal | Not started |
| 02D-PRODUCTION-ACCEPTANCE | Delete Account production acceptance (see NOW) | Pending approval |
| SUBSCRIPTIONS | DEFERRED — EXISTING IMPLEMENTATION PRESERVED — AWAITING OWNER BUSINESS DECISION | Deferred |
| ICON-BRANCH-REVIEW | `origin/update-app-icon` `87aa6b9`: Figma SVG masters and a 512² Play icon are unique source files. Merging would regress the dark launch screen and the monochrome icon | Owner review |
| STASH-3-REVIEW | Windows `stash@{3}` (2026-10-22 UI rollback backup, 30 files + 3 untracked) is potentially unique | Owner review |
| UNIFIED-INTEGRATION | After the Mac acceptance, fast-forward or merge the consolidated branch into `development/broker-wallet-unified` | Not authorized yet |
| DNS-MAIL-INVENTORY | Root SPF, `_dmarc` `p=none` without `rua=`, root MX. Needs an approved sending inventory first | Open |
| MAPS-COMPANY-KEYS | Google Maps on the company keys, one environment per build, no hardcoded key (`docs/GOOGLE_MAPS_KEYS.md`) | CODE + LOCAL_TESTED (2026-12-11); both development branches at `9c64c2d` (pushed by the owner). Live: web and iOS simulator PASS (agent); Samsung and physical iPhone owner-reported working |
| MAPS-KEY-ENTRY | The owner enters the key values locally (Android, web on Windows; iOS on the Mac) and confirms live maps on each platform | Partly done (2026-12-11): Android and web values entered and validated without display; **web live check PASS** on localhost:8080 (three map types, markers, selection, details map). Samsung "Map not available" (2026-12-11): root cause found in the device log (a launch without `BW_MAPS_ENV`, then a 3 s native-status timeout kept for the whole run); fixed in `MapsRuntime` and `.vscode/launch.json` (`docs/GOOGLE_MAPS_KEYS.md` §8). Android after the fix: owner-reported working on the Samsung (2026-12-11, a debug APK built after the native-status fix; not observed by the agent, scenarios not itemised). iOS values entered on the Mac (2026-12-11; also found typed into the tracked template, emptied again, never committed) |
| MAC-MAPS-ACCEPTANCE | iOS build and simulator/device checks of the Maps key phase and screens (`docs/GOOGLE_MAPS_KEYS.md` §9.2, §8a) | Simulator part done (2026-12-11, Mac): no-selection and development builds, plist key checks, unsigned archive gate (none/development refused, production injected only), live maps PASS on the iPhone 18 Pro Max simulator; iOS compass fix (padding below the controls, cameras shifted), 798 Maps tests pass. Physical iPhone: owner-reported working in Release (2026-12-11). Shared settings files checked on the Mac after the sync to `1f3c761`: `mobile_development.json` simulator build injects the development key, `ios_production.json` unsigned archive the production key only. Windows check of the compass commit (2026-12-11, `9c64c2d`): Android and web get no padding and unchanged cameras (by code review and the 20 compass tests); `test/maps`, `test/map`, `details_map_address_test.dart` 798/798 on Windows; full `flutter analyze` 67, the baseline. Open: tilt, Arabic/dark on the maps, Android compass position on the Samsung |
| MAPS-UPLOAD-KEY | APKs signed with the upload key match neither Android key (Development = debug certificate, Production = Play certificates), so they show empty tiles | Open: owner decision (hosted) |
| MAPS-WEB-PORT | Web Maps key allows port 8080; web Google sign-in used port 5000 (the only Supabase redirect) | **Done (2026-12-11):** owner chose 8080 and registered `http://localhost:8080/auth/google-callback`; one web launch; live on 8080: Google sign-in (owner signed in on Google's page) and the map in that session PASS (`docs/GOOGLE_MAPS_KEYS.md` §8b). Optional: remove the unused `localhost:5000` return address |
| MAPS-OLD-KEY-RETIREMENT | Restrict, then delete, the retired personal key after acceptance on all platforms; every older build loses maps then | Open: owner, after acceptance |
| MAPS-CLUSTER-NATIVE | Native marker clustering for very large portfolios (visible UX change) | Proposed; needs UX approval |
| SHARE-MEDIA-ONE-STEP | Android: two or more photos and videos, in any mix, go in ONE share (one `ACTION_SEND_MULTIPLE`, files only, declared `*/*` with every real type in the ClipDescription); the details are copied once; a tinted notice card says so before the sheet opens and the button stays a short "Share"; the two-step split and Continue are removed; in the message the map line reads "View on map" / "عرض على الخريطة" with the link alone on the next line; iOS unchanged | CODE + LOCAL_TESTED (2026-12-11, branch `fix/share-media-one-step`, uncommitted): `flutter test test/share` and a scoped `flutter analyze` pass. Owner build: the mixed share works on the Samsung with WhatsApp (2026-12-11); the label and map-line follow-up is not yet seen on the phone |

## NOW / NEXT

The current NOW and NEXT are the last two paragraphs of this section.
**Legacy Firebase backend retirement (2026-12-09, branch `chore/remove-legacy-firebase-backend`, never pushed;
consolidated 2026-12-10 into `development/broker-wallet-unified-complete-ios`):** the
repository half is **DONE**; the hosted half is **NOT**, so the retirement as a whole is **not complete**. Removed:
the legacy Firestore quota read in `quota_helper.dart`, the four Toolkit counter writes,
`lib/src/services/legacy_quota_store.dart`, `cloud_firestore`, `firebase-firestore`, `firebase.json`, four rules
files, `firestore.indexes.json`, `storage.rules` and the whole `functions/` directory. **Firebase is now push-only**
(`firebase_core`, `firebase_messaging`, the BoM, the `google-services` plugin and both platform config files, all
naming `broker-wallet`). Nothing hosted was touched and nothing was deployed. Records:
`docs/FIRESTORE_SECURITY_FINDING.md`, `docs/LEGACY_FIRESTORE_QUOTA_REMOVAL_PLAN.md`.
**Still open, each its own tracked task:** hosted Firebase retirement (inventory of deployed Functions, live rules,
remaining Firestore and Storage data, historical-value and personal-data assessment, then the owner's explicit
approval); the generated plugin registrants left out of the commit under the `CLAUDE.md` rule, with the
reproducible-build conflict and a proposed fix written up in the removal record; **FU-QUOTATION-EN-QUOTATIONID**, a
confirmed pre-existing defect — `test/quotation/quotation_legacy_removal_test.dart` fails with `en is missing
quotationId` identically on the untouched baseline `81f59da` and on this branch, so it is not from this cleanup and
is not fixed here; and real-device push acceptance, which no automated test can stand in for (FCM and APNs delivery
must be verified on a device).
**Task 01 (handed off):** task 01 is handed off (`docs/TASK_01_FINAL_HANDOFF.md`). The baseline `chore/task01-final-handoff` is
LOCAL_TESTED, including a debug-signed Android release APK; it is **not** PRODUCTION_READY. Two external files (a
plaintext passphrase note and the unencrypted 01B repository snapshot) await the owner's confirmation and deletion
approval.
**Task AGP 8.13.2 (2026-11-29, integrated):** AGP 8.11.1 → 8.13.2 is LOCAL_TESTED on `chore/android-agp-8.13.2`
(debug and debug-signed release APK builds, Gradle and AAR metadata checks, 26 Google sign-in tests); not installed on
any device. It is integrated into the development baseline `integration/broker-wallet-development` (merge `0e67110`,
on origin). It meets the AGP floor of the `google_sign_in` 7.2.x migration (task 02A below).
**Task 02A (2026-11-30, `google_sign_in` 7.x, integrated):** `feature/auth-google7-secure-nonce` moves Android
Google sign-in to `google_sign_in` 7.2.0 (Credential Manager) with an ID-token nonce: one random nonce per app process (7.x allows one
`initialize` per process), its SHA-256 to Google, the raw value to Supabase only with a token that carries that hash;
"Skip nonce check" stays off. LOCAL_TESTED (208/208 focused auth tests, scoped analyze clean) and DEVICE_VERIFIED
on the Samsung on 2026-11-30 (owner; debug APK of `9f4059d` updated in place for user 0, data kept): session kept
across the update, logout, cancel, returning login with an existing Google test account, email wrong password,
email login and restart. Nothing hosted changed. Integrated into the development baseline (merge `199b8dc`, on
origin); the merge changed no file, so this evidence covers its tree. **Not PRODUCTION_READY**, no security
approval; the Google-only deletion blocker stands. Open follow-ups (`docs/GOOGLE_SIGN_IN_ANDROID.md`, "Open
follow-ups of task 02A"): **FU-02A-NETWORK-UX**, airplane mode now ends as a silent cancel with no message (6.x showed
the network message), the owner decides whether a message is needed; **FU-02A-UNTESTED-7X**, new Google user, Sign-up
button, second device, Arabic/English, dark mode and a release build not run on 7.x; **FU-02A-NONCE-PER-PROCESS**,
one nonce per app process (7.x limitation), assessed from sources only, needs a security decision before any
release.
**Task 02A.1 (2026-11-28, closed):** Google sign-in for Android is LOCAL_TESTED, HOSTED_VERIFIED and DEVICE_VERIFIED
(owner, Samsung) on `feature/auth-google-signin`. It is **not** PRODUCTION_READY: Google-only accounts cannot delete
themselves (mandatory release blocker), and two Google test accounts now exist in production.
It is integrated into the development baseline `integration/broker-wallet-development` (merge `6d2fcf4`).
**Task 02A.2 (2026-11-30, iOS on 7.x, integrated):** `feature/auth-google-ios-v7` (cut from `834fdd7`) merges the 6.x iOS
work `feature/auth-google-ios` `1e6a350` and adapts it to the 7.x adapter: on iOS the plugin is initialized with the
same process nonce as Android and no client from Dart (`GIDClientID` and the URL scheme come from one xcconfig value
through `Info.plist`); Android is unchanged. LOCAL_TESTED: Windows 211/211 focused auth tests and scoped analyze
clean (`a9a3027`); with the UIScene change below, the owner's Xcode 27.2 simulator build and the Google sheet
presentation and cancel PASS (`f95d5ca`). **iPhone acceptance (owner, 2026-11-30): DEVICE_VERIFIED for the tested
scenarios only.** Real iPhone XS Max on iOS 18.7.9, Profile build of the development baseline `f470c70` with Xcode
27.2: the cases of owner action 4 PASS with an existing Google account, after the owner added the iOS client ID to
Supabase "Client IDs" ("Skip nonce check" stays OFF). **New-user sign-up: NOT VERIFIED.** `GOOGLE_SIGN_IN_IOS` stays
unset in the repository; turning it on for iOS builds is the owner's decision (owner action 5). **Not
PRODUCTION_READY.** Details: `docs/GOOGLE_SIGN_IN_IOS.md`, "iPhone acceptance". The documentation branch
`docs/02a2-iphone-acceptance` (`73683b9` and its correction commit) is merged locally into
`integration/broker-wallet-development` (merge commit, not pushed); the merge changes documents only.
**Apple Developer (owner, 2026-11-30):** the D-U-N-S number was obtained and the Apple Developer account is open under
the company name; the organization membership is active. The APNs steps (App ID push capability, APNs key, Firebase
upload) are not recorded as done.
**Final iOS integration (2026-11-30):** `fix/ios-uiscene-xcode27` `a250f05`, which contains all of
`feature/auth-google-ios-v7`, is merged into `integration/broker-wallet-development` (merge `e42e6d1` = `834fdd7` +
`a250f05`; on origin with its documentation commit `f470c70`). The baseline was an ancestor of the source, there were
no conflicts, and the merge tree equals `a250f05`'s (`git merge-tree`), so no code changed and no check was repeated.
**Not PRODUCTION_READY.**
**iOS UIScene for Xcode 27 (2026-11-30, integrated):** `fix/ios-uiscene-xcode27` (cut from `a9a3027`) adopts the UIScene
lifecycle that Xcode 27 requires: the Flutter scene manifest in `Info.plist`; plugins and the Scanner backup channel
registered in `didInitializeImplicitFlutterEngine`; the Firebase Messaging notification-centre delegate set at launch.
Google URL callbacks, `brokerwallet://` links and notifications were reviewed against the Flutter 3.47.2 engine and
plugin sources. **Implementation milestone closed.** LOCAL_TESTED on the Xcode 27.2 simulator (owner, `f95d5ca`):
build, UIScene startup, lifecycle, Google sheet presentation and cancel, and Scanner backup exclusion PASS. **Not
DEVICE_VERIFIED:** on a real iPhone only the Google cases ran (above); the other device checks and APNs NOT TESTED.
**Task 02, BUG-IOS-RECOVERY-COLDSTART-EXPIRED (2026-11-30, closed and integrated):** a cold start from an expired
password-recovery link failed on the simulator. Root cause, from source: the link's only route into the app,
`AuthCallbackCoordinator`, is started and reads the launching link before `runApp`, while its consumer
`PasswordRecoveryViewModel` subscribes only when `runApp` builds the providers, so the broadcast event was dropped
(Supabase declines error links by design). Not caused by UIScene. Fix `d2baa7b` on
`fix/ios-recovery-coldstart-expired`: a recovery-address callback that arrives with no listener is held for the
first one. LOCAL_TESTED (Windows: 83/83 focused tests, 9 new; scoped analyze clean) and **DEVICE_VERIFIED for the
tested scenarios** (owner, 2026-11-30): cold start from an expired link PASS on the Xcode 27.2 simulator and on a
real iPhone XS Max; a valid link PASS against a mock server; and the owner personally ran the complete real Gmail
recovery flow (Forgot Password, email received, link opened, password changed, sign-in with the new password):
**OWNER-VERIFIED PASS**. Not run: an expired link at cold start on Android (same Dart path). Merged into
`integration/broker-wallet-development` with an explicit merge commit (local, not pushed); `a65d849` is an ancestor
of the branch, so the merge tree equals the branch tip's and no check was repeated. **Not PRODUCTION_READY.** Two
older recovery issues the owner saw during the acceptance are **deferred follow-ups, not failures of this fix**:
**FU-02-RECOVERY-NAVIGATION** and **FU-02-RECOVERY-REPEATED-LINK** (`docs/IOS_UISCENE_MIGRATION.md`, "Deferred
follow-ups").
**Open iOS items after the integration (2026-11-30; `docs/GOOGLE_SIGN_IN_IOS.md`, "Open items after the integration"):**
BUG-IOS-RECOVERY-COLDSTART-EXPIRED is closed (above). **FU-02A2-IPHONE-ACCEPTANCE**, existing-account Google
cases done on the iPhone XS Max (above), still open on a real iPhone: new-user sign-up (creates a production account:
owner approval, then an approved read-only integrity check), the UIScene device checks other than Google and APNs;
**FU-02A-NONCE-PER-PROCESS**, the security review of one nonce per app process, now for Android and iOS (iOS not
re-assessed), an owner decision before any release.
**Task 02A.3, Google sign-in on Flutter Web (2026-11-30, closed and integrated locally):** `feature/auth-google-web`
(cut from `6b34bf3`) adds the browser path: Supabase Auth's Google OAuth flow with PKCE, a dedicated return address
`/auth/google-callback` owned by its address (Supabase's automatic exchange, the deep-link coordinator and the web start
route never take it), an explicit code exchange, and the same Single Active Device claim before any access. A cancel at
Google returns silently to the start screen; any failure shows the existing localized Google message there.
LOCAL_TESTED (Windows): scoped analyze clean; `test/auth` plus the web start-route test 779 passed and 1 failed, a
phone-track guard that already failed on `6b34bf3`. It was outdated (written before Google sign-in was approved) and
is corrected in the closeout commit: Apple checks unchanged, `OAuthProvider.google` allowed only in the auth repository
(FU-02A3-STALE-PROVIDER-GUARD, 1/1 PASS). Hosted (owner, 2026-11-30): the Supabase callback added to the existing
Google Web client's redirect URIs after a read-only check found `redirect_uri_mismatch`; `http://localhost:5000/auth/google-callback`
in Supabase Redirect URLs. **OWNER-VERIFIED in a real browser for the tested scenarios** (Chrome and the built-in
browser, `localhost:5000`, release web build, existing Google account): sign-in, Sign-up with the existing account,
Single Active Device in both directions, callback processed exactly once, session kept on reload and in a new tab,
logout, cancel back to the start screen, failure message in English and Arabic. New Google user on the web NOT
VERIFIED. **Not PRODUCTION_READY:** the production web host's return address is not configured, no deployed build has
this code, and it is off unless built with `GOOGLE_SIGN_IN_WEB=true`. Android and iOS are unchanged. Merged into
`integration/broker-wallet-development` with an explicit merge commit (local, not pushed); `6b34bf3` is an ancestor of
the branch, so the merge tree equals the branch tip's. Details: `docs/GOOGLE_SIGN_IN_WEB.md`.
**Task 02B, Sign in with Apple on iOS (2026-12-01, closed and integrated locally):** `feature/auth-apple-signin`
(cut from `dfba555`): native Sign in with Apple with a per-attempt nonce, Supabase's ID-token sign-in and the same
Single Active Device claim. LOCAL_TESTED on Windows (43/43 Apple tests, 1,345/1,345 focused regression) and on the
owner's Mac (132/132); simulator, unsigned Profile and signed Profile builds PASS. **DEVICE_VERIFIED for the tested
scenarios only** (owner, real iPhone XS Max, iOS 18.7.9, signed with the NMO Digital team `XCQ42DUUP5`): AP1, AP2,
AP4, AP5, AP6, AP9 and Single Active Device between an Apple iPhone and a Google Android phone in both directions
PASS; the owner's read-only integrity check shows 5 users, 5 profiles and 8 identities (one `apple`), no duplicates.
**DEFERRED / NOT VERIFIED:** AP3 new Apple user, AP10 Hide My Email, and the other cases listed in
`docs/APPLE_SIGN_IN_IOS.md` ("Mac and iPhone acceptance"). Off by default (`APPLE_SIGN_IN_IOS` unset); the signed
build was a development test build, not an App Store or TestFlight build. **Mandatory release blockers, assigned to
task 02D:** Apple-only Delete Account and Apple token revocation (FU-02B-DELETION), with the Google-only deletion
(staging acceptance PASS 2026-12-04; production pending, `docs/ACCOUNT_DELETION_02D.md` section 8e).
**Not PRODUCTION_READY.** Merged into `integration/broker-wallet-development` with an explicit merge commit (local,
not pushed); `dfba555` is an ancestor of the branch, so the merge tree equals the branch tip's and no check was
repeated.
**Task 02C, phone authentication through Meta WhatsApp (2026-12-01, implemented locally):** `feature/auth-phone-otp`
(cut from `c8573cd`). Supabase Auth generates and verifies every code; a new Send SMS hook, the Edge Function
`send-whatsapp-otp`, only delivers it through a Meta authentication template with a Copy Code button. The app keeps
Supabase's `sms` channel (its own WhatsApp channel is Twilio-only and the channel never reaches the hook) and tells
the user the code arrives in WhatsApp. The function verifies the Standard Webhooks signature, refuses replays and
never sends the same code twice, delivers only to UAE mobile numbers (and only to an allowlist while set), refuses
Supabase phone changes (Model X), and fails closed on any doubt. LOCAL_TESTED (Deno, Flutter), then hosted on 2026-12-01 (S1–S7, see **NOW**; was: **nothing hosted,
deployed or sent**). Replay protection (owner chose the migration, 2026-12-01): migration `20261201120000`, a durable
ledger of keyed HMAC keys only, service_role only, prepared with rollback, rollback-only validation and pgTAP, and run
on a local PostgreSQL engine (PGlite: pgTAP 38/38, validation and rollback PASS, 14/14 SQL mutations caught; real
parallel database sessions not run); the function now claims through it and refuses to send when it cannot answer
(Deno 37/37, end to end on the real SQL 7/7, 20/20 mutations caught). Applied and read back on 2026-12-01 (S1). Final security review
(2026-12-01): no code defect; effective privileges checked on PGlite (only service_role executes the two functions,
no API role touches the table, caller search_path cannot redirect them); a SELECT-only post-apply read-back added.
The first deployment excludes B1 and Model X (owner): phone sign-up works on the current hosted schema, and they are a
gate before any non-owner phone account (Model X refuses to apply once a phone account has added an email). Open owner
decisions: FU-02C-NEW-NUMBER-PROOF, FU-02C-LOGIN-ENUMERATION. Details: `docs/PHONE_AUTH_WHATSAPP.md`.
**Task 02C (2026-12-02, closed):** task 02C is closed for owner-number phone login and merged locally into `integration/broker-wallet-development`
(explicit merge commit, not pushed). The iPhone acceptance (XS Max, iOS 18.7.9) passed 9/9 for the owner: code layout,
verification, Home with no flash, session persistence, and the iPhone login invalidating the Samsung session; a read-only
check found no new account and the active device session on the iPhone login. S1–S7 are done (2026-12-01,
owner-approved): WhatsApp sending is on for the one allowlisted number, and the owner's Android phone login passed (code delivered, verified, Home, Profile, Edit Profile; one confirmed phone account
with one profile and one Single Active Device claim on its latest session). Two issues from that login are fixed in `7e29963`
(2026-12-02): the Sign in flash after verification and the Arabic number wrapping; the owner installed that build and
verified six checks on the Samsung (no new account; the active device session is the new login). The phone account has no name
because the delivery test created it; the owner sets one in Edit Profile. Meta still waits on the display name
(PENDING_REVIEW) and the manual billing and app-mode checks.
**After task 02C:** pushing the integration merge is the owner's step. Release blockers for phone authentication stay open
(`docs/PHONE_AUTH_WHATSAPP.md` section 8): production-wide rollout (B1 then Model X, allowlist decision, CAPTCHA,
delivery webhooks), Meta display name approval and the billing and app-mode checks, FU-02C-NEW-NUMBER-PROOF,
FU-02C-LOGIN-ENUMERATION and Android session persistence (new-account sign-up, FU-02C-SIGNUP-ACCEPTANCE, passed on Android in task 02D T6b on 2026-12-04; iOS not run). Task 02D, Authentication End-to-End, carries phone-only, Apple-only
and Google-only Delete Account and Apple token revocation. A web production release of Google sign-in needs its own
step: the production return address in Supabase Redirect URLs, a deployed build with `GOOGLE_SIGN_IN_WEB=true`, and the
browser checks on that host.
Still open, each as its own task on a branch from that tip: the deferred Apple cases (AP3 and AP10 create production
accounts and need the owner's approval first) and FU-02B-CREDENTIAL-STATE, FU-02B-MANUAL-LINKING,
FU-02B-RELAY-EMAIL; the APNs steps of `docs/NOTIFICATIONS_PRODUCTION_PLAN.md` ("iOS / APNs checklist"), no longer
blocked on the Apple membership; the remaining UIScene device checks on the iPhone; iOS Google new-user sign-up once
the owner approves creating that production account; FU-02-RECOVERY-NAVIGATION and
FU-02-RECOVERY-REPEATED-LINK; the one-step Android check of an expired link at cold start on the Samsung. The owner
decides FU-02A-NONCE-PER-PROCESS and whether iOS builds turn `GOOGLE_SIGN_IN_IOS` on (owner action 5 in
`docs/GOOGLE_SIGN_IN_IOS.md`). Web verification follows where it applies. Google-only and Apple-only account deletion,
with Apple token revocation, belong to task 02D and block any release. Whether and when `main` is updated is the
owner's decision; every hosted, store and payment step stays behind its own approval.
**NOW:** task 02D is implemented on `feature/auth-account-security` (not merged): server-verified recent
reauthentication for every sign-in method, Apple token revocation before any data is deleted, Supabase Storage
cleanup, a read-back of the auth delete and strict revocation of check sessions; CODE + LOCAL_TESTED
(`docs/ACCOUNT_DELETION_02D.md`). **H1 PASS** (rollback-only, nothing persisted) and **H2 APPLIED** (2026-12-02,
owner-approved): migration `20261202120000` is in the hosted database exactly once (history 23 rows), its table,
functions and grants read back as in the repository, and everything else is unchanged (13/13 baseline rows, users,
identities and profiles included). The objects are inert until the Worker is deployed; no account was deleted. The
owner decides on H3.
H3 is validated locally (2026-12-02): the owner's new Sign in with Apple key `AL36ARTQ52` passes the offline check
and Apple accepted it (`invalid_grant` for a made-up code; nothing issued or revoked); the existing Google Web and iOS
clients are the configured audiences and match the providers' published documents; no Google client secret is needed.
Staging is a separate Worker, bucket, job namespace and gate but shares the production Supabase project. The live
staging read (Cloudflare account Nmo Digital, read-only) matches `wrangler.toml`: version `d5102f8c` (pre-02D code),
the four required secrets, no Apple secret yet, the private staging bucket, the gate answering 403. H3 is complete.
**H3b DONE (2026-12-02, owner-approved, staging only):** `APPLE_KEY_ID` and `APPLE_PRIVATE_KEY` are on
`r2-profile-upload-staging` (versions #32 `0ae21032`, #33 `79964fb2` active; code etag and every other binding
unchanged; rollback `d5102f8c`); production version `64a9589b` and its secrets unchanged; the staging gate still answers
403.
**H4 DONE (2026-12-02, owner-approved, staging only):** the 02D Worker from commit `4067b36` runs on staging as version
#34 `24af491a` (bindings as committed, secrets kept, gate 403; rollback `79964fb2`); production `64a9589b` unchanged.
The non-destructive smoke behind the gate PASSED 4/4 with the owner's gate key. A debug-only whole-app staging route
now exists (`WORKER_STAGING_KEY`, honored only by debug builds pointed at a workers.dev Worker; release builds cannot
contain it), with an owner-run Android build script, a SELECT-only read-back and the production handoff
(`docs/ACCOUNT_DELETION_02D.md` sections 8b and 8c). No acceptance deletion had run by then: it needed designated disposable
identities (a second Apple ID among them).
**Acceptance so far (section 8d):** T2 email deletion PASS; T1 Google: closed sheet and wrong account PASS, its own
account FAIL (a cached sign-in token older than the challenge), fixed in the app (`6174694`, no server change); the
retest result is below.
**UI tasks 03A–03C integrated (2026-12-03):** on this branch by cherry-pick (ids in the Git map above). Each picked
patch has the same stable patch id as its source; the 32 files only the UI commits touched equal the UI branch and the 46
files only 02D touched equal `71124f1`, byte for byte; this page and the two ARB files merged without a conflict, and
each ARB file equals the expected three-way result (28 keys added in each language, `google` reworded, no new
duplicate). No migration, Worker, native, pubspec or generated file changed. The app loads the ARB files at run time
(no `l10n.yaml`, nothing to generate). LOCAL_TESTED (agent-run): `flutter analyze` on 38 changed and 02D files, no error
or warning (15 older deprecation infos, none on a line these commits added); 34 focused suites, 1062 tests pass (Google
sign-in and reauthentication 38, account deletion 106, staging gate 8, Apple, phone, web Google and email verification,
the 03A tests, and the screens 03C localized). This is the first test run of 03B, 03C and the final 03A revision: the
five "realistic" 03A tests could not pass as committed (real file I/O in the fake-async zone, and rows saved under
another account); `ffb4759` corrects the tests only. The three UI tasks are not device-verified on this branch.
**T1 retest checked (2026-12-02 22:45Z, read only; `docs/ACCOUNT_DELETION_02D.md` section 8d):**
- Google-only deletion on Android after the nonce fix: **PASS** through the staging Worker for four disposable Google
  accounts, all finalized; one proof was accepted 131 s after its sign-in, the condition that failed before.
- The original T1 `…369d80`: gone from Supabase (0 rows), but removed from the **Supabase Dashboard** (22:24:28Z), not
  by the app, so it is not a PASS of the app. The 4 staging R2 objects it left were deleted by hand with the owner's
  approval (22:51Z, read back as absent): FU-02D-T1-R2-ORPHANS closed.
- New Google account `…1b8cba`: another user id, no old data, a different Google account from T1's; preserved.
**T3 and the iPhone Apple failure (checked 2026-12-03 20:06Z; section 8d):**
- T3 email + Google linked, password proof, Samsung: **PASS**; finalized 20:00:55Z, both photo keys absent from staging
  R2; the old password is refused; the new Google account `…17a07ce` is empty and preserved.
- Apple on the real iPhone ("unavailable"): the iPhone build had no staging Worker URL, so it called the production
  Worker `64a9589b`, which has no `/account/delete/challenge` route (404 → "unavailable"); the staging Worker never saw
  the request. Build configuration only; no code change. Regression test added (25/25 pass).
- The Apple-linked account `…f215fb768ce4` is intact and NOT designated for deletion.
- Dashboard deletions today (10:21Z four accounts, including the one preserved after T1; 17:28Z an Apple sign-up) are
  recorded in section 8d; none had Worker media.
**Apple-linked deletion on the real iPhone (2026-12-03 20:40Z, staging; section 8d):** `…f215fb768ce4` (Apple + email
+ Google, Apple proof) deleted by the staging Worker: deletion **PASS**, data and R2 cleanup **PASS** (finalized
20:50:55Z). Apple revocation: the server only continues after Apple confirms it, and it continued; Apple's side not
yet observed by then; the owner has since checked the iPhone: Apple revocation **OWNER-VERIFIED PASS**.
**Google-only deletion on iOS (2026-12-03 21:21Z, real iPhone, staging; section 8d): PASS.** The approved account
`…6b9b5e225585` (Google only) was deleted with a Google proof (iOS audience) and finalized 21:35:55Z, nothing left.
`…91ade7f87ba2` was deleted at 21:08Z as an Apple-linked account (Apple linked at 21:02Z), not as Google-only. A
second Google-only account, `…fcee23a620da`, was deleted at 21:27Z without a written approval (finalized 21:40:55Z);
its proof came 87 s after its sign-in, so the long-gap case also passes on iOS.
**T4 Apple-only (2026-12-03 21:53Z, real iPhone, staging; section 8d):** `…3b4c6ecd2d80` (Apple only) deleted with the
Apple proof: deletion and cleanup **PASS** (photo absent, finalized 22:05:55Z). Apple revocation for this new
authorization: **OWNER-VERIFIED PASS** (Broker Wallet no longer listed under the Apple ID's Sign in with Apple).
**T6 phone-only (2026-12-03/04, Samsung, staging; section 8d):** the first phone sign-up (`…56cdebf09ab0`) worked
but did not save the typed name, and Home showed the full phone number. Both are fixed in the app: `a8e8113` (a number
is never a name; a localized generic greeting instead) and `a1299ef` (the sign-up name is saved even after the code
screen has closed); 198 focused tests, analyzer clean. Its deletion with a fresh WhatsApp code through the staging
Worker: **PASS** (Auth DELETE 23:16:51Z, finalized 23:30:55Z, Supabase 0, photo absent from staging R2). A new staging
APK (`24c20b30…`, Dart byte-identical to `a1299ef`, same certificate) was installed in place on the Samsung (user 0
data kept), and a new phone sign-up (`…a46b8f4c52a1`, preserved) showed the typed name on Home at once; the hosted logs
show the name saved by the sign-up flow 2 s after the code was verified: **PASS** (FU-02C-SIGNUP-ACCEPTANCE on Android).
**TASK 02D STAGING ACCEPTANCE: COMPLETE (2026-12-04).** Delete Account passed on real devices through the staging Worker
for every sign-in method: email, Google (Android and iOS), email + Google, Apple-linked and Apple-only (Apple revocation
owner-verified) and phone-only, each with the Worker-only chain, a Supabase read-back of 0, R2 clean-up and the
finalizer (summary table at the end of `docs/ACCOUNT_DELETION_02D.md` section 8d). Delete test accounts only in the
app, never from the Dashboard.
**H5 preflight (2026-12-04, read-only; `docs/ACCOUNT_DELETION_02D.md` section 8f):** origin Unified is `daee86d`;
production still runs `64a9589b` (code `75b3894`) and lacks only the two Apple secrets and the three 02D vars; staging
runs exactly `daee86d`'s Worker sources; the new code is inert on production except for 02D; installed older app builds
keep the password path; 0 deletion jobs, 0 Storage objects, 0 Apple accounts; the phone configuration of the shared
project is complete. Findings: FU-02D-PREVIEW-URLS and FU-02D-MIXED-BUCKETS. **H5-S DONE (2026-12-04 01:48Z,
owner-approved):** production Version URLs are off (one guarded `POST …/subdomain`; old versions now answer
Cloudflare's 404 `error code: 1042`); deployment `ca5b6a68` / `64a9589b`, versions, secrets, bindings, the custom domain
and the cron read back unchanged. **H5a DONE (2026-12-04 10:11Z, owner-approved, owner-run script):** production has
`APPLE_KEY_ID` and `APPLE_PRIVATE_KEY` (key check 9/9 PASS offline, key never printed); two versions of the same
`75b3894` code (etag `fe4284fd…`), #12 `56119649` and #13 `b6389479`, each deployed at 100 %, now deployment `fcd1645a`
/ `b6389479`; the custom domain, the cron, the Version URL setting and every baseline probe unchanged; the running code
reads no Apple binding. **Rollback target for H5c and H5d: `b6389479-c397-4ead-bb44-8721be7eeefd`.** **H5b DONE
(2026-12-04, local only, READY):** artifact exported from `daee86d` (tar `2b6039f1…`, 66 files equal to their blobs) plus
`aws4fetch` 1.0.20, with `preview_urls = false` in its copy of `wrangler.toml` only; focused tests 87/87 PASS; dry-run
with 0 Cloudflare requests produced `worker.js` `31bce849…`, byte-identical to the module staging serves; the nine
existing production vars equal, three new 02D vars, five secrets present; existing media, plan, quotation, profile and
Toolkit routes unchanged (subscription checks inert while `SUBSCRIPTION_ENFORCEMENT` is unset); manifest `114639dc…`.
**H5c DONE (2026-12-06, owner-approved; section 8f):** the Windows checkout was already at `e87c188` (= origin
Unified and `feature/auth-account-security`), so no Git sync was needed. Guarded `versions upload` of the H5b artifact
(one `POST …/versions`, bundle `31bce849…`) made version #14 `f8b7ecb3-9eec-4005-9abf-1d76d8dd10fb` (etag equal to
staging #34, 18 bindings, five secrets, 12 vars equal to the file); a guarded `versions deploy` (one `POST
…/deployments`) made deployment `f300090b` with `b6389479` at 100 % and `f8b7ecb3` at 0 %. Credential-free probes: without
a header the baseline is unchanged (challenge 404, 20/20); with the version-override header every row matches the
expected H5 column (challenge 401 `session_expired`). Domain, cron, secrets, Version URLs (off) unchanged.
**H5c closeout (2026-12-06):** docs commit `e70ed8b`; a `wrangler tail` saw the 01:20:44Z and 01:25:44Z cron runs on
`b6389479` (outcome ok) while the split was 100/0.
**H5d DONE (2026-12-06 10:52:18Z, owner-approved; section 8f):** a guarded `versions deploy f8b7ecb3…@100%` (one `POST
…/deployments`) made deployment `4bfe6008`; `b6389479` left it. Read-back: only the deployment, active version, etag
(`f48a251c…`) and bindings (15 → 18, the three 02D vars) changed; secrets, bucket, domain, cron, Version URLs (off)
unchanged. Credential-free probes without a header match the expected H5 column (challenge 401 `session_expired`, 10/10;
existing routes unchanged). Rollback dry-run (GET only) PASS; a real rollback needs approval.
**H5e PASS (2026-12-06, owner-approved; section 8f).** Agent part: read-back unchanged since H5d; baseline table as
expected; 0 deletion jobs and 0 open challenges; a `wrangler tail` saw the 11:00:44Z to 11:15:44Z cron runs (4/4) on
`f8b7ecb3`, outcome ok, 0 exceptions.
The first owner app check (11:31Z to 11:36Z) did not test production. The owner account's media, Toolkit documents
and quotation PDFs failed while `…e2e5ff`'s loaded. Read-only evidence: all live rows of the owner account are in
`broker-wallet-media`, all of `…e2e5ff`'s are in `broker-wallet-media-staging`, and the read routes serve only their own
bucket. adb confirmed the Samsung ran the staging-configured debug APK `24c20b30` (staging URL, gate key present). No
H5d Worker regression was established; the read paths are unchanged between `75b3894` and `daee86d`. No rollback.
Production-configured APK installed in place (2026-12-06 12:06Z, owner-approved): the saved `7e29963` debug APK
`b1817b0f` (production Worker URL, no staging key, same certificate); data and firstInstall unchanged; users 0 and 95.
**Owner device check on that APK (owner-verified): PASS 4/4.** Profile image, Offer and Owner media, existing Toolkit
documents, and quotation PDF opening. Production is unchanged: deployment `4bfe6008`, `f8b7ecb3` at 100 %, rollback
`b6389479` (H5d/H5e read-backs; not repeated).
**NOW:** H5 is complete. **Production acceptance of Delete Account (8e item 2) is PENDING:** it needs the owner's
separate approval and a production-configured build of the 02D branch; the `7e29963` APK has no 02D Delete Account app
code.
**NEXT: production work, each step only with the owner's approval of that exact step** (`docs/ACCOUNT_DELETION_02D.md`
sections 8e and 8f): production acceptance; the
`wrangler.toml` part of FU-02D-PREVIEW-URLS; staging clean-up (the Samsung's staging APK is already replaced; still
`flutter clean`, the Mac clone, scratch APK copies) and `STAGING_TEST_KEY` rotation; legacy clean-up (the orphaned production R2
prefix of `…ef0b91`, the preserved test accounts). The Google-only, Apple-only and phone-only deletion release blockers
close only after H5 and production acceptance.
