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

Repository policy (`CLAUDE.md`): the committed registrants under `macos/Flutter/`, `windows/flutter/` and
`linux/flutter/` are never edited by hand and never ride in a feature commit.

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
