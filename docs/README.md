# Broker Wallet documentation map

One topic, one source of truth. When two documents disagree, the one named here for that topic wins; fix the other.

## Read first

| File | Owns |
|---|---|
| `AGENTS.md` | Rules for every agent: architecture, safety, Git, approvals, reporting |
| `CLAUDE.md` | Claude-specific pointers and known tool traps |
| `docs/CURRENT_CHECKPOINT.md` | **Current status** of every feature, the Git map, NOW / NEXT |

## Durable references

| File | Owns |
|---|---|
| `docs/PROJECT_STATE.md` | How the verified behaviour works (auth, recovery, deletion, media) and its verification history |
| `docs/DECISIONS.md` | Durable decisions, including security decisions; superseded ones stay, marked with what replaced them |
| `docs/PHONE_ACCOUNT_SECURITY_DESIGN.md` | Phone account design (Model X) |
| `docs/PHONE_AUTH_WHATSAPP.md` | Phone codes through Meta WhatsApp (task 02C): Send SMS hook design, `send-whatsapp-otp`, abuse controls, hosted activation steps |
| `docs/GOOGLE_SIGN_IN_ANDROID.md` | Google sign-in on Android: design, SDK choice, owner setup, device acceptance, gaps |
| `docs/GOOGLE_SIGN_IN_IOS.md` | Google sign-in on iOS: native client ID / URL scheme setup, 7.x nonce design, owner actions, iPhone acceptance |
| `docs/GOOGLE_SIGN_IN_WEB.md` | Google sign-in on Flutter Web: OAuth/PKCE redirect design, return address, owner hosted checks, browser acceptance |
| `docs/APPLE_SIGN_IN_IOS.md` | Sign in with Apple on iOS (task 02B): nonce and Supabase design, private relay and linking, owner setup, Mac and iPhone validation, release blockers |
| `docs/AUTH_BUILD_CONFIGURATION.md` | Which build settings each sign-in method needs: the compile-time switches, the VS Code launch configurations, the Android build script, the three build classes, and the owner's external-console actions (Google Cloud, Play, Apple, Supabase, WhatsApp) |
| `docs/ANDROID_RELEASE_SIGNING.md` | Android release signing: what signs each build class, the fail-closed Gradle gate, `key.properties`, the upload key, the Play App Signing certificate inventory and where each fingerprint is registered, the Samsung migration plan |
| `docs/NMO_DIGITAL_SIGNING_STANDARD.md` | **The NMO DIGITAL engineering standard**, company-wide, for every product. Part I covers signing and credentials: key parameters, storage, repository rules, build rules, console rules, rotation, new-app checklist. Part II covers infrastructure and delivery: ownership and naming, product and environment separation, domains, transactional email, public brand assets, credential ownership, version-controlled configuration, security review, testing and acceptance (status vocabulary), deployment and rollback, monitoring. Product-specific detail stays in each product's topic documents |
| `docs/GOOGLE_MAPS_KEYS.md` | Google Maps: the `BW_MAPS_ENV` environment contract, where each platform reads its company key (never in Git), the owner's key-entry steps, which build each restricted key serves, the retired personal key and its retirement procedure, validation and scale results, and the Mac acceptance handoff |
| `docs/ACCOUNT_DELETION_02D.md` | Delete Account for every sign-in method (task 02D): recent reauthentication, Apple token revocation, Storage/R2/auth cleanup, partial failures, retention, hosted rollout steps |
| `docs/CORPORATE_EMAIL_DELIVERABILITY.md` | The authentication-email preflight: what sends mail today, the two Resend warnings and their proven causes, why the logo URL returns HTML, live SPF/DKIM/DMARC/MX readings, and the paid-custom-domain option weighed against emailed codes |
| `docs/CORPORATE_EMAIL_OTP_IMPLEMENTATION.md` | Emailed one-time codes in Broker Wallet: screens and flows, security evidence, the mirrored configuration, hosted settings to read (H1–H10), the template stages and inventory, the brand-asset package, the compatibility matrix, the 12-step migration with the local-stack owner action, rollback, test results, cross-branch integration readiness. Also: `supabase/templates/inventory.json` (template record) and `brand-assets/README.md` (asset deployment package) |
| `docs/SEC_RECOVERY_CLAIM.md` | SEC-RECOVERY-CLAIM: how a password-recovery session could become the application session, how Supabase Auth labels recovery sessions, fix R1 (refuse `amr=recovery`) and its local evidence, the open `amr=otp` residual and the recommendation for it, rollback and hosted steps. Also the SEC-RATE-LIMIT-ENUMERATION review (section 10): how hard the recovery code is to guess with the hosted settings, the account-existence signals, email-quota abuse, CAPTCHA |
| `docs/TEXT_INPUT_RTL.md` | The shared text input (`AppTextField`): why Arabic typing broke, the rule, styles, what was migrated and left, guards |
| `docs/UI_POLISH_AUDIT.md` | Production UI polish audit: per-screen inventory, sources, the phone-error design, Edit Profile row spec, checkpoint status |
| `docs/ICON_ASSETS_AUDIT.md` | PNG/SVG icon audit: what to re-export from Figma, what the repo already has, what to leave |
| `docs/IOS_UISCENE_MIGRATION.md` | iOS UIScene lifecycle for Xcode 27: native changes, lifecycle callback review, Mac verification |
| `docs/NOTIFICATIONS_PRODUCTION_PLAN.md` | Notifications design, hosted runbook, iOS/APNs checklist |
| `docs/SUBSCRIPTION_PRODUCTION_RUNBOOK.md` | Subscriptions and payments release procedure, configuration, rollback, store gates, web audit. Its code is on the integration branch, not on `46e931f`: see the Git map in the checkpoint |
| `docs/PRODUCTION_DATABASE_BACKUP_RUNBOOK.md` | Production database backup, its record and the restore-test plan. The `supabase/backup/` scripts it uses are on `ops/production-backup-tooling` and the integration branch |
| `docs/PERFORMANCE_OFFLINE_FIRST_MASTER_TRACKER.md` | Performance and offline-first work, measurements, deferred device tests |
| `docs/BROKER_WALLET_MASTER_TEST_PLAN_DEFERRED_2026-09-18.md` | Deferred device test scenarios (`MEDIA-*` and others) |
| `docs/OFFER_MEDIA_DEVICE_ISSUES.md` | Offer media device issues |
| `docs/INTEGRATION_01F_2026-11-28.md` | Task 01F integration: commits, conflict resolutions, WIP reconciliation, local verification |
| `docs/INTEGRATION_COMPLETE_IOS_2026-12-10.md` | The consolidated branch `development/broker-wallet-unified-complete-ios`: how it was built, commit containment, merge review, what is not included, the generated registrants, the old icon branch, the Windows stashes, the validation results and the Mac handoff |
| `docs/TASK_01_FINAL_HANDOFF.md` | Task 01 closeout: baseline for task 02, branch map, integrity check, external security-file status |
| `docs/ANDROID_AGP_UPGRADE.md` | Android Gradle plugin 8.13.2: compatibility, the library AAR metadata fix, build and APK verification |
| `docs/LEGACY_FIRESTORE_QUOTA_REMOVAL_PLAN.md` | Record of the legacy Firestore quota removal (done 2026-12-09): what was removed, what was deliberately kept, and why no behaviour changed |
| `docs/FIRESTORE_SECURITY_FINDING.md` | Firestore security finding (2026-12-09) and the Firebase cleanup it led to: the quota limit is unenforced, the old project was still named, the rules file could not deploy, what account deletion does not cover, and the hosted steps that remain open |
| `docs/toolbox/` | Toolkit cloud documents rollout and production enablement, UAE links verification |
| `docs/backend-migration-plan.md`, `docs/backend-schema-decisions.md` | Original Firebase → Supabase migration plan and schema decisions (historical; the migration is complete — Firebase is push-only since 2026-12-09) |
| `docs/checkpoint4-supabase-auth-profile-manual-test.md`, `docs/stage3-core-crud-*.md` | Early stage test notes (historical) |
| `supabase/README.md` | Supabase CLI usage |

## History

`docs/archive/` holds frozen documents. `docs/archive/README.md` explains each file and how to verify it against Git.

## How to update

- A status change: edit `docs/CURRENT_CHECKPOINT.md` (replace the row; do not append a diary).
- Evidence, commands and long results: the topic document above, as a dated section.
- A new durable decision: `docs/DECISIONS.md`, dated. A replaced decision is marked "Superseded (date)", never deleted.
- Never edit `docs/archive/`.
