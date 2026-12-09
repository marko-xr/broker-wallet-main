# Firestore security finding — legacy quota store and the orphaned Firebase backend

Read-only investigation, 2026-12-09, followed the same day by the repository cleanup the owner authorized. Nothing
hosted was enabled, created, deployed, migrated or deleted: no Firebase Authentication, no database, no rules change,
no production data touched. Every statement below is either read from this checkout (marked **local**) or explicitly
flagged as needing the owner to look at a console (**hosted verification**).

> **Status after the cleanup (2026-12-09).** The obsolete Firebase backend has been removed from the repository —
> what went and what stayed is in `docs/LEGACY_FIRESTORE_QUOTA_REMOVAL_PLAN.md`. The findings below are kept in their
> original form, because they are the reasoning behind each removal and because **the hosted half of every one of
> them is still open**: deleting a rules file does not change the rules that are live, and deleting the source of a
> Cloud Function does not undeploy it. §10 is still the owner's list.
>
> The subscription and payment system is **DEFERRED — EXISTING IMPLEMENTATION PRESERVED — AWAITING OWNER BUSINESS
> DECISION.** Nothing in this document authorizes touching it: F1's fix (R3) is the owner's business decision, not a
> cleanup step.

This document exists because the Android signing report found that Firebase is **not** used only for Cloud Messaging:
five files still import `cloud_firestore`. What follows is what that actually means, which turned out to be both less
dangerous and more untidy than the import list suggests.

Related: `docs/LEGACY_FIRESTORE_QUOTA_REMOVAL_PLAN.md`, `docs/ANDROID_RELEASE_SIGNING.md` §6.3,
`docs/AUTH_BUILD_CONFIGURATION.md`, `AGENTS.md`.

---

## 1. Summary

| # | Finding | Severity | Evidence |
|---|---|---|---|
| F1 | **The free-plan limit is not enforced at all** while `SUBSCRIPTION_BACKEND` is off. Every quota check fails open, so all 7 sections and all 4 Toolkit tools are unlimited | **release blocker** (not a live leak: nothing is sold yet) | local |
| F2 | **`firebase.json` still points at the OLD Firebase project `broker-wallet-app`** (559250802209), while the app runs on `broker-wallet` (285578142613). A `firebase deploy` from this checkout would push rules, storage rules and all Cloud Functions to the wrong project | **high** | local |
| F3 | **`firestore.rules` is syntactically broken** — 54 `{` against 56 `}`, with a duplicated half pasted outside the `service` block. It cannot deploy, so **nobody knows which rules are actually live** in either project | **high** | local; which rules are live needs hosted verification |
| F4 | The rules as written let a signed-in client **write its own `plan` and `lifetimeCreated`** — exactly the two fields the limit reads. Only `counts` is protected | **high, latent** | local |
| F5 | `phone_lookup/{phone}` and `email_lookup/{email}` carry `allow get: if true` — **no authentication** — so anyone with the API key shipped in the app can test whether a phone number or email is registered | **medium, latent** | local; whether deployed and whether data remains needs hosted verification |
| F6 | **Account deletion does not touch Firestore.** Any `users/{uid}` document from the Firebase era survives account deletion | **medium** (privacy/retention) | local; whether documents exist needs hosted verification |
| F7 | A complete **Cloud Functions codebase that no Flutter code calls** is still in the repository (`addItemWithQuota`, `syncUserQuota`, `onUserUpdate`, `reconcileUserCounts`, matching, reminders). If any of it is deployed it is running against a Firestore the app abandoned | **medium** | local; deployment state needs hosted verification |
| F8 | `functions/notifications.js` duplicates what `supabase/functions/push-dispatch` now does. Two senders could mean duplicate push notifications | **medium** | local; deployment state needs hosted verification |
| F9 | **No service-account key file is tracked in Git.** Every tracked `.json` was checked | no finding — confirmed clean | local |

The reassuring half: **the Flutter application makes no Firestore request at all**, and could not authorize one if it
tried. The worrying half is everything around it — a stale deploy target, unparseable rules, and a server codebase
whose live state is unknown.

---

## 2. Are the code paths active, legacy, fallback or unreachable?

**Unreachable at runtime, with active callers.** (local)

Five files import `cloud_firestore`:

| File | What it would do |
|---|---|
| `lib/src/services/legacy_quota_store.dart` | the single gateway |
| `lib/src/services/quota_helper.dart` | read `users/{uid}` → `plan`, `lifetimeCreated.<section>` |
| `lib/src/services/scanner/scanner_usage_gate.dart` | increment `counts.scanner`, `lifetimeCreated.scanner` |
| `lib/src/services/signature/signature_usage_gate.dart` | the same for `signature` |
| `lib/src/services/image_to_pdf/image_pdf_usage_gate.dart` | the same for `imageToPdf` |
| `lib/src/services/combine_pdf/combine_usage_gate.dart` | the same for `combinePdf` |

Every one of them reaches Firestore through `legacyQuotaFirestore()`, and that function is:

```dart
FirebaseFirestore legacyQuotaFirestore() => throw const LegacyQuotaStoreDisconnected();
```

There is **no branch that returns a `FirebaseFirestore`**. `FirebaseFirestore.instance` appears nowhere else in
`lib/`. The imports remain only for the types the call sites still mention (`FieldValue.increment`, `SetOptions`) and
for the day a server-authoritative quota replaces them.

So the Firestore access is dead. The **callers are very much alive**: `QuotaHelper.checkAndWarnQuota` runs on every
attempt to add an item in the seven sections and to use the four Toolkit tools.

## 3. Does the Flutter app access Firestore directly?

**No — not one request.** (local)

`Firebase.initializeApp()` does run, once, in `lib/src/services/push/firebase_push_platform.dart`, for Cloud
Messaging. That is precisely the hazard `legacy_quota_store.dart` was written against: before Firebase was
initialized, `FirebaseFirestore.instance` failed with `[core/no-app]` and the gates took their fail-open paths;
initializing Firebase for push would otherwise have silently connected the legacy gates to the new project's
Firestore and started reading counters that belong to nobody. The deliberate throw keeps the old failure mode.

## 4. Which project, collections and documents?

**The app's Firebase project is `broker-wallet`** (number 285578142613) — `android/app/google-services.json` and
`ios/Runner/GoogleService-Info.plist` agree, and `Firebase.initializeApp()` takes its options from them
(`lib/firebase_options.dart` does not exist). (local)

**But `firebase.json` names a different project (F2):**

```json
"flutter": { "platforms": { "android": { "default": { "projectId": "broker-wallet-app",
  "appId": "1:559250802209:android:510945e0a62a9172858560" } } } }
```

`broker-wallet-app` / 559250802209 is the **old** Firebase project. The same file declares deploy targets for
Firestore rules (`firestore.rules`), Storage rules (`storage.rules`) and the whole `functions` codebase. Anyone who
runs `firebase deploy` in this checkout, for any of those three, aims at the old project — and, if they pass
`--project broker-wallet`, pushes rules written for the old data model at the live one. Neither outcome is wanted.

Collections involved:

| Collection / document | Who touches it |
|---|---|
| `users/{uid}` — `plan`, `counts.<section>`, `lifetimeCreated.<section>` | the legacy quota code (disconnected) |
| `users/{uid}/{offers,requests,owners,offices,tools,quotations}/{itemId}` | rules and Cloud Functions only; **no Dart code** |
| `users/{uid}/idempotency_tokens/{id}` | Cloud Functions only |
| `audit_logs/{id}` | rules only (`allow read, write: if false`) |
| `feedback/{id}` | rules only; no Dart code |
| `phone_lookup/{phoneE164}`, `email_lookup/{email}` | rules only; **no Dart code** (F5) |
| `pending_email_verifications/{id}` | rules only; no Dart code — a pre-Supabase email-verification flow |
| `app_config/{id}` | rules only; `functions/index.js` exposes `checkAppUpdate` |

Everything except `users/{uid}` is a leftover from the pre-Supabase architecture. The Flutter app references none of
those collection names: searched across `lib/`, there is no occurrence of `phone_lookup`, `email_lookup` or
`pending_email_verifications`.

**Hosted verification needed:** which of these collections still exist, in which project, and whether they hold real
user data.

## 5. How is access authorized, when Supabase is the only authentication provider?

**It is not authorized at all — and cannot be.** (local)

Firestore rules key on `request.auth.uid`, which is a **Firebase Authentication** uid. This app has no
`firebase_auth` package, no `FirebaseAuth` reference and no Firebase sign-in anywhere; Supabase issues the only
identity. So in any request the app could make, `request.auth` is `null`, `isAuthenticated()` is false, `isOwner()`
is false, and every rule that depends on either **denies**. A Supabase user id used as a document id grants nothing:
the rule compares it against a Firebase uid that does not exist.

That is a second, independent reason the legacy quota could never work — and it means that even if
`legacyQuotaFirestore()` were reconnected tomorrow, reads would come back `PERMISSION_DENIED`, be swallowed by the
`catch`, and fail open exactly as they do now.

**The one exception, and it needs no identity (F5):**

```
match /phone_lookup/{phoneE164} { allow get: if true; }
match /email_lookup/{email}     { allow get: if true; }
```

`allow get: if true` is unauthenticated read. The Firebase API key that reaches those rules is shipped in every APK
and in the iOS bundle, and an API key is not a secret. So if these rules are live in a project whose
`phone_lookup`/`email_lookup` collections still hold entries, **anyone can test whether a given phone number or email
address is registered** — one document id at a time, which is enough to confirm a number they already suspect. The
comment in the rules ("This only reveals if a phone is registered, not who owns it") is accurate and still describes
a privacy leak the UAE market would care about.

The app does not write these collections, so nothing new is being exposed; the exposure, if any, is historical data.

**Hosted verification needed:** are these rules deployed, in which project, and are the collections empty?

## 6. Can usage quotas be manipulated by an unauthenticated or unauthorized client?

**Today: there is no quota to manipulate.** No value is read, no counter is written, and the limit does not bite
(§7). (local)

**If the store were reconnected under the rules in this repository: yes, by the account holder.** (local, F4)

```
match /users/{userId} {
  allow update: if isOwner(userId)
    && !request.resource.data.diff(resource.data).affectedKeys().hasAny(['counts']);
}
```

Only `counts` is protected. `plan` and `lifetimeCreated` are **not** — and those are the two fields
`QuotaHelper.checkAndWarnQuota` actually reads: `plan != 'free'` removes the limit entirely, and
`lifetimeCreated[section]` is the counter the limit compares against. A client that could authenticate to this
project could set either and give itself unlimited usage. The rules' own banner calls this design "Server-Enforced
Quota System", which it is not for those two fields.

Unauthenticated manipulation is not possible (every write path needs `isOwner`), and the app holds no Firebase
identity, so this is **latent, not live**. It matters because it rules out "just reconnect the legacy store" as a way
to restore the limit — the data model is not defensible.

And because `firestore.rules` cannot be parsed (F3), the rules quoted above may not be what is live. There are four
rules files in the repository, all tracked, none of them the obvious source of truth:

| File | Braces | Note |
|---|---|---|
| `firestore.rules` | 54 `{` / 56 `}` — **unbalanced** | the file `firebase.json` names; cannot deploy |
| `firestore.rules.quota-option-a` | balanced | an alternative, never selected |
| `firestore.rules.quota-option-b` | balanced | an alternative, never selected |
| `firestore_quota_rules.rules` | balanced | a fourth copy |

**Hosted verification needed:** the live rules of both projects, read from the Firebase console's Rules tab. Until
then, the live authorization state is unknown, and that is itself the finding.

## 7. Can a Firestore failure incorrectly grant access to paid features?

**Yes. That is what happens on every check today.** (local, F1)

`lib/src/services/quota_helper.dart`:

```dart
try {
  final userDoc = await legacyQuotaFirestore().collection('users').doc(uid).get();
  ...
} catch (e) {
  return true; // Fail open for better UX
}
```

`legacyQuotaFirestore()` always throws, so the legacy branch **always returns `true` = allowed**. While
`SUBSCRIPTION_BACKEND` is off — the default, and the only state in which anything has been built — the free-plan
limit is enforced **nowhere**. The counter writes (`recordScan` and its three siblings) swallow their own errors, so
no usage is recorded either.

Two routes reach this, and only one of them ever involved Firestore:

- **The four Toolkit tools** (Scanner, Signature, Images→PDF, Combine PDFs) call
  `QuotaHelper.checkAndWarnQuota`, which is the method above. This is the Firestore path.
- **The seven core sections** (requests, offers, owners, offices, brokers, watchmen, quotations) go through
  `CoreEntityQuotaBridge.canCreate`, which returns `true` immediately when the flag is off and **never touched
  Firestore at all**.

So the effect on the user is the same everywhere — no limit — but only the Toolkit half was ever a Firebase
question. Removing Firestore therefore could not, and did not, change what either route answers.

Two things keep this from being a live incident: **nothing is sold yet** (no public release, no live subscription, and
`BW_PUBLIC_RELEASE` cannot be turned on while the subscription backend is unapplied), and the offline branch returns
the same "allowed" answer it always did, so no behaviour regressed. The gates' own comments are honest about it — the
Scanner gate says in its doc comment that it "is a courtesy, not entitlement enforcement" and that "nothing here may
be presented as secure enforcement".

It is nonetheless a **hard release gate**: shipping to Play with the subscription backend off means giving the entire
paid tier away, and the store listing already declares paid in-app subscriptions.

**With `SUBSCRIPTION_BACKEND=true` the behaviour inverts and is correct.** `QuotaHelper` then routes to
`SubscriptionStateController.checkCreate` (online) or `decideWithoutServer` (offline), and an unverifiable state
produces `QuotaDecision.unavailable` → refused with a message. Fail-closed, as designed.

## 8. Has the functionality already been migrated to Supabase?

**Written, yes. Activated, no.** (local)

`SupabaseConfig.subscriptionBackendEnabled` is the switch at the top of `QuotaHelper.checkAndWarnQuota`. When it is
on, the legacy Firestore branch is never reached: the decision comes from `SubscriptionServerState` /
`SubscriptionStateController`, which is server-authoritative, counts per category, and fails closed. That is the
replacement, and it is complete enough to make the Firestore code removable.

It is off because its backend is **not applied to production** — the same dependency recorded in
`docs/AUTH_BUILD_CONFIGURATION.md` and `docs/CURRENT_CHECKPOINT.md` as the reason `BW_PUBLIC_RELEASE=true` throws at
startup. So the order is fixed: apply the subscription backend, turn the flag on, then delete the Firestore quota
code — not the other way round.

## 9. Do account deletion and subscription enforcement cover these records?

**Account deletion: no.** (local, F6) Searched across `supabase/functions/` and `r2-profile-upload/`: there is no
reference to Firestore, `firebase-admin` or any Firebase project in the deletion path. Deletion covers Supabase rows
and R2 objects (task 02D). Any `users/{uid}` document, or any item under it, that was created in the Firebase era
**survives deletion of the account**, in whichever project holds it. For a store listing that must answer a data-safety
questionnaire and offer account deletion, that is a gap worth closing before release — even if the answer turns out to
be "the collections are empty".

**Subscription enforcement: no, and it should not.** (local) Entitlement lives in Supabase. Nothing reads the
Firestore `plan` field once the server path is on, and nothing writes it. The two were never reconciled, so the
Firestore `plan` is stale data rather than a second source of truth — which is the right outcome, but it means any
`plan: 'premium'` left in Firestore is meaningless and must not be migrated as if it were an entitlement.

**Hosted verification needed:** whether `users/{uid}` documents exist in either project, how many, and whether any
carry a non-free `plan`.

---

## 10. What needs the owner at a console

**This list is the reason the Firebase retirement must not be described as complete.** The repository no longer
contains the obsolete backend, but every question below is about infrastructure that is still live and still
unverified. Deleting a rules file did not change the rules in effect; deleting `functions/` did not undeploy a single
function. Until these are answered and the owner approves each deletion, the retirement is **half done**: source
removed, hosted untouched.

Read-only, in either project's Firebase console. None of it changes anything.

1. **Firestore → Rules tab, for `broker-wallet` AND for `broker-wallet-app`:** what is actually deployed. This is the
   question F3 and F4 both hang on.
2. **Firestore → Data, both projects:** does a `(default)` database exist at all; do `users`, `phone_lookup`,
   `email_lookup`, `pending_email_verifications`, `feedback` exist; how many documents.
3. **Functions, both projects:** is anything deployed — especially `addItemWithQuota`, `syncUserQuota`,
   `onUserUpdate`, `reconcileUserCounts`, `reconcileAllUserCounts`, the scheduled `checkExpiringSubscriptions` and
   `sendItemReminders`, and `notifications.js`'s senders (F7, F8). A deployed scheduled function bills and writes even
   though no app calls it.
4. **`broker-wallet-app`:** does the old project still exist, who owns it, and is it still receiving traffic. If it is
   dormant and empty, F2/F5/F6 shrink to tidying.
5. **Service-account keys:** the inventory the owner already has in progress. Nothing is in Git (F9), so the question
   is only about files on machines and in downloads — the same folder already recorded in
   `docs/ANDROID_RELEASE_SIGNING.md` §8. An Admin SDK key reads Firestore past every rule in this document.

### 10a. What the cleanup is and is not evidence of

| Claim | Status |
|---|---|
| No Dart, Gradle or Pod file reaches Firestore, Firebase Auth, Firebase Storage or Cloud Functions | **Verified by running** the analyzer and the architecture tests on this branch |
| The repository holds no Firebase deploy target | **Verified**: `firebase.json`, the rules files, the indexes and `functions/` are gone |
| Push still works on a real phone | **NOT verified here.** No automated test sends an FCM or APNs message. Green tests prove the wiring and the configuration, nothing about delivery; device acceptance for Android and iOS push is its own test, recorded in `docs/NOTIFICATIONS_PRODUCTION_PLAN.md` |
| The hosted legacy backend is retired | **NOT verified.** See the list above |

## 11. Remediation plan — and what has since been done

Ordered so that each step is safe on its own and none of them depends on billing. **R1, R2 (repository half), R4 and
R6 (repository half) were carried out on 2026-12-09** under the owner's clarification; R3 is deferred by the owner's
business decision; R5 and the hosted halves of R2 and R6 need the console first. The step text is unchanged below —
each one still describes what remains.

**R1 — Correct the deploy target, or remove it (fixes F2, closes the path to F3's blast radius).** Either repoint
`firebase.json` at `broker-wallet` with the current app ids, or — better, if nothing in this repository is meant to be
deployed to Firebase any more — delete its `firestore`, `functions` and `storage` sections so that
`firebase deploy` has nothing to aim. A one-line change with no runtime effect, and it removes the possibility of a
mistaken deploy. Cheapest first step.

**R2 — Settle the rules situation (fixes F3, F4, F5).** Once §10.1 says what is live: keep exactly one rules file,
delete the three unused copies, and make the surviving one parse. If the live answer is "no Firestore data is used by
this app", the correct rules are a deny-all baseline — `allow read, write: if false` for every path — which also
closes F5 outright. Do not try to repair the current rules' quota model; it is superseded by Supabase (§8).

**R3 — Apply the subscription backend and turn `SUBSCRIPTION_BACKEND` on (fixes F1).** This is the real fix for the
unenforced limit, and it is already built. Nothing about Firestore needs to happen first.

**R4 — Delete the legacy Firestore quota code (removes F1's dead branch and F4's relevance).** With R3 in place, the
five importers lose their only reason to exist: drop `legacy_quota_store.dart`, the legacy branch of
`QuotaHelper.checkAndWarnQuota`, and the `recordScan`-style counter writes, and remove the `cloud_firestore`
dependency from `pubspec.yaml`. The existing source-guard tests that assert `cloud_firestore` is absent from other
layers become assertions about the whole app. Plan already drafted in
`docs/LEGACY_FIRESTORE_QUOTA_REMOVAL_PLAN.md`.

**R5 — Decide the old project's fate (fixes F5 and F6 at the root).** If `broker-wallet-app` holds no data worth
keeping, delete the project, and F5, F6 and half of F7 disappear with it. If it holds data, export it, then decide
per collection whether anything must be carried into Supabase — remembering §9: a Firestore `plan` is not an
entitlement.

**R6 — Remove or repoint the orphaned Cloud Functions (fixes F7, F8).** Once §10.3 says what is deployed: delete the
deployments that nothing calls, and in particular make sure only one push sender is live, the Supabase
`push-dispatch` one. Then remove `functions/` from the repository, or keep it with a README saying which project it
belongs to and that it is not deployed.

**R7 — Cover Firestore in account deletion, only if R5 leaves data behind (fixes F6).** If any collection survives and
is tied to a user, the deletion path needs a step for it. If R5 deletes the project, this step disappears — which is
why it comes last.

Nothing in R1–R7 should be started before the owner has answered §10 and approved the task; each step depends on
knowing what is live.
