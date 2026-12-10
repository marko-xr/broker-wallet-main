# Legacy Firestore quotas — removal record

Status: **DONE in the repository, 2026-12-09.** This file was a plan
(2026-11-20, "PLAN ONLY"); the removal it proposed has now been carried out,
under the owner's clarification of the same date. The plan text is in Git
history; what follows is what was actually done, and what deliberately was not.

The reasoning, the security findings that justified each step, and the hosted
questions that remain are in **`docs/FIRESTORE_SECURITY_FINDING.md`**.

## What was removed

| Removed | Why it was obsolete |
|---|---|
| `lib/src/services/legacy_quota_store.dart` | Its only function threw on every call, so no Firestore request was ever issued |
| The Firestore read in `QuotaHelper.checkAndWarnQuota` | The throw landed in its fail-open `catch`; the answer was always "allowed" |
| The four counter writes in the Toolkit usage gates | Same: every write threw and the error was swallowed, so no counter was kept |
| `cloud_firestore` (`pubspec.yaml`) and `firebase-firestore` (`android/app/build.gradle`) | Nothing imports or links them any more |
| `firebase.json` | Named the **old** project `broker-wallet-app` and declared deploy targets for rules, storage and Cloud Functions; its only remaining effect was to misdirect `firebase deploy` |
| `firestore.rules`, `firestore.rules.quota-option-a`, `firestore.rules.quota-option-b`, `firestore_quota_rules.rules`, `firestore.indexes.json` | Four competing rules files for a database the app does not use; the one `firebase.json` named could not even parse (54 `{` against 56 `}`) |
| `storage.rules` | Firebase Storage is not used; media lives in R2 and Supabase |
| `functions/` (`addItemWithQuota`, `syncUserQuota`, `onUserUpdate`, `reconcileUserCounts`, matching, reminders, `notifications.js`, `transcoding.js`, tests, `package.json`) | No Flutter code calls any of it; push is sent by the Supabase Edge Function `push-dispatch` |
| The Firebase Storage host string in `offline_image_service.dart` | No image is served from Firebase Storage; the generic network-failure check remains |
| `test/services/legacy_quota_store_test.dart` | Replaced by `test/services/firebase_push_only_test.dart`, which asserts the stronger rule |

Nothing is lost: every removed file is in Git history and can be read with
`git show <commit>^:<path>` or restored with `git checkout <commit>^ -- <path>`.

## What was deliberately NOT removed

- **The whole modern subscription and payment system**, which is Supabase's and
  has nothing to do with Firebase. Status:
  **DEFERRED — EXISTING IMPLEMENTATION PRESERVED — AWAITING OWNER BUSINESS
  DECISION.**
- `firebase_core` and `firebase_messaging`, the Firebase BoM, the
  `google-services` plugin, `google-services.json`, `GoogleService-Info.plist`
  and `FirebaseApp.configure()` — **push needs all of them.**
- The four Toolkit usage gates and their interfaces, and
  `core_entity_quota_bridge.dart`. They are the seams the tools call; they now
  defer entirely to `QuotaHelper`, which is where the server-authoritative
  limit lives.
- The `uid` parameter of `checkAndWarnQuota`, and the class names
  `LegacyFirestore*UsageGate`. Both are now misnomers, and renaming them would
  churn every call site and several tests for no behaviour change. A tidy-up
  for a later task.
- The upgrade block inside `_showQuotaExceededDialog` that runs when
  `SUBSCRIPTION_BACKEND` is off. With the legacy path gone it is unreachable,
  but it is subscription UI, which the owner's clarification says to preserve.
- `docs/backend-migration-plan.md` and the other historical design documents.
- `NotificationCategoryParser.firestoreValue` in
  `lib/src/data/models/notification_model.dart`. It is **named** after the
  retired backend and has **no caller anywhere** in `lib/` or `test/`, but it
  sits in a modern notification model and touches no Firebase API, so it was
  reported rather than removed. A rename or deletion belongs to a separate
  tidy-up, with the notification tests re-run.
- `NOTIFICATION_TEST_GUIDE.md` at the repository root. It is the original
  Firebase notification design and told the reader to deploy
  `functions/notifications.js` with `firebase deploy`, which would re-deploy a
  retired backend. It was **not deleted** (it is documentation, and the history
  is worth keeping); a SUPERSEDED banner was added at the top pointing at
  `docs/NOTIFICATIONS_PRODUCTION_PLAN.md`.

## What this did NOT change

**No behaviour changed.** With `SUBSCRIPTION_BACKEND` off the quota check
returned "allowed" before and returns "allowed" now, online and offline, and no
counter was written before or now. With it on, the check never reached the
legacy code at all. The limit was not weakened by this cleanup; it was already
absent, and restoring it is the deferred subscription work, not a Firebase
question.

**Nothing hosted was touched.** Deleting the source of a Cloud Function does
not undeploy it, and deleting a rules file does not change the rules that are
live. Both still need the owner at a console — see
`docs/FIRESTORE_SECURITY_FINDING.md` §10.

## Verification, and the two failures that are not from this cleanup

Run on this branch after the removal (Windows, `flutter test`):

| Suite | Result |
|---|---|
| `flutter analyze` | **67 issues, every one `info`** - the same count as the baseline, and none in a file this cleanup touched |
| `firebase_push_only_test` + `app_access_policy_test` | **39/39 pass** |
| The four Toolkit source guards | **99/99 pass** |
| `test/auth` | **829/829 pass** |
| `test/notifications` | **103/103 pass** |
| `test/subscription` + the Profile subscription UI | **pass** |
| `test/android` signing guards | pass |

Green tests here prove wiring and configuration. **They prove nothing about FCM or APNs delivery**, which is
device acceptance and is recorded in `docs/NOTIFICATIONS_PRODUCTION_PLAN.md`.

### FU-QUOTATION-EN-QUOTATIONID - confirmed pre-existing

`test/quotation/quotation_legacy_removal_test.dart` fails with `en is missing quotationId`. Proven independent of
this cleanup: the commit `81f59da` tree was exported read-only to a scratch directory with `git archive` (the
working tree was never touched, reset or stashed) and the same test fails there with the **identical** message and
the identical count, `+25 -1`. `quotationId` is a payload key in `add_quotation_viewmodel.dart`, not a localization
key. Not fixed here: unrelated Quotation work is out of scope.

### FU-IMAGEPDF-FLAKY-UNDER-LOAD - flaky, not a regression

`test/image_to_pdf` fails differently from run to run, and never on a file this cleanup touched:

- Under the full regression load on this branch: `image_pdf_viewmodel_test` failed twice
  ("Clear all removes every private copy", "any change discards the draft").
- The same suite run **alone** on this branch: those two pass and a different test fails
  (`image_pdf_engine_test`, "a 24 megapixel photograph is processed and bounded by quality").
- The baseline `81f59da`, same suite alone, run **twice**: **263/263 pass both times**.

A different test failing on each run, and none of the three reading any changed file, makes this machine load and
timing - the 24-megapixel case is the expensive one. It needs its own task: give those tests deterministic budgets
instead of wall-clock tolerance.

## Generated plugin registrants — a policy conflict, left unresolved on purpose

> **Resolved (owner, 2026-12-10).** Tracked registrants may be updated in a dedicated maintenance commit when
> dependencies change and a clean build verifies reproducible generation; never in a feature commit (`CLAUDE.md`,
> `AGENTS.md`, `docs/DECISIONS.md`). The Mac committed the regenerated macOS and Windows files that way on
> `development/broker-wallet-unified-complete-ios`. The text below is the original analysis.

Removing `cloud_firestore` changed four files nobody writes by hand:

| File | Tracked? | Change |
|---|---|---|
| `macos/Flutter/GeneratedPluginRegistrant.swift` | yes | loses `import cloud_firestore` and `FLTFirebaseFirestorePlugin.register`; also picks up `firebase_messaging`, `sign_in_with_apple` and the renamed `GoogleSignInPlugin`, which were already missing before this task |
| `windows/flutter/generated_plugin_registrant.cc` | yes | loses the Firestore registration |
| `windows/flutter/generated_plugins.cmake` | yes | loses `cloud_firestore` from the plugin list |
| `linux/flutter/generated_plugin_registrant.cc` | yes | unchanged (`cloud_firestore` has no Linux implementation) |

**The conflict.** `CLAUDE.md` says never to include these in a feature commit,
because Flutter rewrites them on every command and they churn. That rule is
right for the usual case — a phantom change with identical content — but here
the content genuinely changed, so following it leaves the committed files
registering a plugin the package no longer depends on. A fresh clone that built
macOS or Windows **from the committed files without running `flutter pub get`
first** would fail to compile on `import cloud_firestore`.

**Why it is not acted on here.** In practice `pub get` always runs before a
build and regenerates all four, so no real build path is broken; Android, iOS
and Web do not read these files at all. Committing them would also mix a
generated-file change into this cleanup, which is the thing the rule exists to
prevent. They are therefore **left out of this commit and reported**, as the
rule requires.

**Proposed remediation (a separate task, owner's call).** One `chore` commit
that does nothing but regenerate and commit all four registrants, made when no
feature work is in flight — plus a decision on whether these files should be
tracked at all. Flutter itself treats them as build output; untracking them (and
adding them to `.gitignore`) would remove the churn and the staleness together.
That is a repository-policy change, not a cleanup step.

## Found while verifying: `ios/Podfile.lock` carries no Firebase pod at all

Checking that no iOS pod still pins Firestore turned up something broader: the
committed `ios/Podfile.lock` contains **no Firebase pod whatsoever** — not
Firestore, and not `FirebaseMessaging` either. It was last written by `3717f52`,
before iOS push existed, and the Mac regenerates it on `pod install`.

Nothing about this cleanup caused it and nothing here depends on it: iOS push is
device-verified separately, and `FirebaseApp.configure()` is in
`ios/Runner/AppDelegate.swift`. But it means the iOS pod set is **not
reproducible from this repository**, and that the lock cannot be used as
evidence either way about iOS Firebase dependencies. Committing the Mac's
regenerated lock is a separate task for a session on the Mac.

## Hosted Firebase retirement — a separate tracked task

This task removed the repository's *source*. The hosted side is untouched and
**unverified**, so the Firebase retirement as a whole is **not complete**:

- Which Cloud Functions are still deployed in `broker-wallet-app`, and whether
  any of them still runs on a schedule or a trigger.
- Which Firestore rules are live, and what data the database still holds
  (historical value, personal data, retention).
- Whether Firebase Storage still holds objects.
- Whether anything outside this repository still calls them.

Each needs an inventory and the owner's explicit approval before deletion.
**The production FCM project `broker-wallet` stays exactly as it is** — push
depends on it.
