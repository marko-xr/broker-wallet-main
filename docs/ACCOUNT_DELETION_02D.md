# Task 02D: account security and Delete Account for every sign-in method

Branch `feature/auth-account-security`, cut from the development baseline `9307f7b` (2026-12-02). Status
(2026-12-06): **staging acceptance COMPLETE**: Delete Account passed on real devices through the staging Worker for
every sign-in method (section 8d, summary table at its end). **H5 COMPLETE**: the production Worker serves the 02D code
(version #14 `f8b7ecb3` at 100 %, deployment `4bfe6008`, rollback `b6389479`), and H5e PASS on 2026-12-06 (section 8f
item 5). **Production acceptance (8e item 2) is PENDING** and needs the owner's separate approval, like the rest of
section 8e. Hosted so far: H1 validation, H2 migration, H3b and H4 on the staging Worker, H5a to H5e on production.

## 1. Baseline check (2026-12-02)

- `git ls-remote`: `origin/integration/broker-wallet-development` is at `b3aa057` (the task 02C closeout commit, a
  fast-forward of the branch), **not** at the merge `9307f7b`. The local `integration/broker-wallet-development` is at
  `9307f7b` (parents `c8573cd` + `b3aa057`). Both trees are identical (`ac4ab69…`), and `b3aa057` is an ancestor of
  `9307f7b`, so the local tip is one merge commit ahead of origin with no divergence.
- The branch was cut from `9307f7b`, the approved task 02C merge named by the owner. Pushing it carries `9307f7b`; a
  later push of the integration branch is a fast-forward of origin.
- No screenshot-task branch exists in this checkout or on origin (`git ls-remote --heads`); nothing of it was read,
  touched or depended on. Stashes (4), the generated registrant diff and the untracked files are unchanged.

## 2. What existed, and the gaps

Before this task (`account_deletion.js`, `20260913175221_account_deletion_jobs.sql`, the Delete Account sheet):

| Area | Before 02D |
|---|---|
| Email accounts | Password re-verified by Supabase Auth inside the deletion request; Single Active Device and recovery sessions refused; deletion job, R2 quarantine and cleanup, auth delete, finalizer. Device-verified 2026-09-14 |
| Phone accounts | Code challenge in source (`20261122140000`), but it **depended on Model X** (`account_sign_in_methods`), which is not applied and is excluded from the first phone rollout: phone-only deletion could not run on the hosted schema |
| Google-only accounts | **Refused** (`reauthentication_unsupported`): release blocker |
| Apple-only accounts | **Refused**; **no Apple token revocation anywhere** (FU-02B-DELETION): release blocker |
| Accounts with a linked Apple identity | Deleted with the password, **without** revoking Apple tokens |
| Supabase Storage | Not checked (the app stores files only in R2) |
| Auth delete result | A `200` from the admin delete was taken as proof |
| Password check session | Revoked best effort; a failed revocation was ignored |

## 3. Recent reauthentication (server-verified, bound to the account and the operation)

An ordinary session never deletes an account. `POST /account/delete` requires one proof, checked by the Worker:

| Account | Proof | How it is bound |
|---|---|---|
| Email (and phone accounts that set a password) | `{ password }` | Supabase Auth checks it in the same request for the verified account's email; the check session is revoked, and a failed revocation now stops the deletion |
| Phone | `POST /account/delete/challenge` (no body or `{method:'phone'}`) sends a Supabase code to the account's own confirmed number; `{ code }` | Challenge bound to account + app session + purpose `account_deletion` + method; 10 minutes; 5 attempts; single use. The verify session is revoked strictly |
| Google | Challenge `{method:'google'}`, then the app shows Google's sheet; `{ method:'google', idToken }` | Token verified **in the Worker** against Google's keys: RS256 signature, issuer, audience in `GOOGLE_CLIENT_IDS`, not expired, issued after the challenge (60 s skew) and within 10 minutes, subject = the account's own Google identity (from `GET /auth/v1/user`, never from the request). Challenge used up only after the token is accepted |
| Apple | Challenge `{method:'apple'}` returns a server nonce (only its SHA-256 is stored); the app gives Apple that hash; `{ method:'apple', idToken, authorizationCode }` | As Google, against Apple's keys and `APPLE_CLIENT_IDS`, **plus** the token's `nonce` claim must equal the challenge's stored hash, so the token was minted for this exact challenge (account, session, operation) |

Design decisions:

- **No Supabase `id_token` sign-in for the check.** It would create a session, could create a new account for an
  unknown Google user or Apple ID, and could link an identity by email. Verifying the token directly has none of
  these side effects.
- **Any account with an Apple identity must use the Apple proof** (`apple_reauthentication_required` otherwise): only
  Apple's sheet yields the one-time code that makes revocation possible. Sign in with Apple exists only on iOS, so such
  an account is deleted from an iPhone; on Android and the web the sheet explains this and sends nothing.
- **Google's nonce is per app process** (`google_sign_in` 7.x, FU-02A-NONCE-PER-PROCESS), so the Google proof is tied
  to its challenge by the token's issue time, not by a nonce. An attacker holding only a stolen session still needs a
  fresh Google token for the victim's own Google account, issued after the challenge.
- The deletion flow captures the account at the start and every later step refuses another account; the gateway
  sends only the live token; the server derives the account from the token alone (unchanged).

## 4. What a deletion removes, keeps and revokes

| Category | Mechanism | Evidence required before `{status:'deleted'}` |
|---|---|---|
| Authentication identity | Supabase Auth admin delete (`should_soft_delete:false`) | **Read back**: the admin `GET` must answer 404. A `200` the read-back contradicts is `server_delete_failed`; an unanswered read-back stays `deletion_pending` for the finalizer |
| Sessions and refresh tokens | Removed with the auth user (auth schema cascade); the Single Active Device rows (`user_active_sessions`, `app_session_claims`) reference `auth.users` with `ON DELETE CASCADE`; every check session a proof creates is revoked strictly | Covered by the same read-back. A still-unexpired access token is refused by every Worker route (`GET /auth/v1/user` no longer finds the user) and owns no rows; the app signs out locally and wipes the account's local data (existing `completeAccountDeletion`) |
| Profile and application data | `public.profiles` cascades from `auth.users`; every owned table cascades from `profiles` (listings, favorites, notifications, reminders, Toolkit documents, media metadata, reauthentication challenges) | The cascade runs in the admin delete's transaction |
| Supabase Storage | `account_storage_objects` (service role) lists objects owned by the account (either ownership column); the Worker deletes them through the Storage API and lists again | Inventory empty before R2 cleanup starts; otherwise `storage_cleanup_failed` and nothing else is deleted |
| Cloudflare R2 | Existing: job quarantine, inventory by `owner_id` + `profiles/<id>/` prefix, delete, prove the prefix empty; finalizer sweeps after the signed-URL window | Unchanged |
| Apple credentials | Authorization code exchanged at `appleid.apple.com/auth/token` (ES256 client secret from the Sign in with Apple key), the exchanged tokens must belong to the same Apple subject, then `/auth/revoke` of the refresh token | Apple must answer 200 before any data is deleted; otherwise `apple_revocation_failed` / `revocation_unavailable` and the account stays |
| Google credentials | Nothing to revoke: the app keeps no Google token (the plugin is signed out after every attempt) and Supabase holds none from the native flow | – |
| Legal and financial records | Kept, unlinked: `billing_documents`, `tap_billing_orders`, `billing_events`, `subscription_provider_records`, `play_purchases` use `ON DELETE SET NULL` (UAE tax records outlive the account and do not identify it). These migrations are **not applied** on production; no subscription or payment exists there | Not part of this task's runtime; see FU-02D-SUBSCRIPTION below |
| Server records that outlive the account | `account_deletion_jobs` (no personal data; deleted when finalization completes); the WhatsApp OTP ledger holds keyed HMAC values only and expires within 15 minutes | – |

## 5. Partial failures

`{status:'deleted'}` is returned only after revocation, Storage, R2 and the confirmed auth delete all succeeded.

**No cross-service atomicity.** Apple, Supabase Storage, Cloudflare R2 and Supabase Auth are separate systems and
nothing makes them one transaction. What the design guarantees instead: the order (Apple → Storage → R2 → auth
user) and the deletion job make every failure end in one of two states, both reported truthfully: (a) the account
still exists, the job is cancelled, and whatever this attempt already revoked or deleted **stays** revoked or deleted
(the app says the account was not deleted and is still active; it never says nothing changed in Storage or R2); or
(b) the auth user is gone (confirmed by read-back), and only the finalizer's late-URL R2 sweep remains. Every step is
safe to repeat: revoking an already revoked Apple authorization, deleting absent Storage or R2 objects, the job claim
reusing this bucket's own `quarantined` row (a job whose cancel failed is cancelled by the finalizer after 60 minutes
if the account still exists), and the read-back. A retry needs a new proof (challenges are single use; Apple codes
are one-time); two concurrent requests cannot both pass a provider or phone proof, and of two concurrent password
requests only one wins the compare-and-set to `auth_delete_pending`. The app has no Supabase Storage upload path,
and the finalizer does not sweep Storage.

| Failure | Response | State left | App |
|---|---|---|---|
| Proof refused, wrong provider account, no or expired challenge | 403 `reauthentication_failed` / 403 `provider_mismatch` / 409 `challenge_required` / 410 `challenge_expired` | Nothing deleted, no job | Explained; nothing deleted; retry allowed |
| Apple account without the Apple proof | 409 `apple_reauthentication_required` | Nothing | Told to delete from an iPhone |
| Worker without Google audiences / Apple key | 503 `verification_unavailable` / `revocation_unavailable`, before the provider sheet | Nothing | "Not available right now" |
| Apple revocation not confirmed | 502 `apple_revocation_failed` or 503 `revocation_unavailable` | Job cancelled; no data deleted. An unconfirmed revoke may still have taken effect at Apple (the next Apple sign-in asks for consent again) | Explained; a new Apple confirmation retries |
| Storage inventory or delete failed | 502 `storage_cleanup_failed` | Job cancelled; R2 untouched; account active; Storage objects deleted earlier in this attempt stay deleted | "Not deleted, still active" |
| R2 cleanup failed | 502 `media_cleanup_failed` (unchanged) | Job cancelled; account active; Apple revocation and Storage deletion of this attempt stay; R2 objects already deleted stay deleted (metadata marked `deleted`) | Same |
| Auth delete refused or contradicted by the read-back | 502 `server_delete_failed` | Job cancelled; account active | Same |
| Auth delete outcome unknown | 503 `deletion_pending` | Job `auth_delete_pending`; finalizer reconciles | Session ended; deletion reported only if Supabase Auth confirms it |

## 6. Files

- `supabase/migrations/20261202120000_account_reauthentication.sql` (+ `tests/account_reauthentication_test.sql`,
  `validation/account_reauthentication_validation.sql`, `rollback/20261202120000_account_reauthentication_down.sql`,
  the SELECT-only baseline `validation/account_reauthentication_snapshot.sql` and the hosted single-request builder
  `validation/build_account_reauthentication_hosted_validation.mjs`).
  Standalone: depends on no unapplied migration. **Supersedes and removes** `20261122140000_phone_account_deletion.sql`
  and its three SQL files (never applied anywhere; they needed Model X).
- Worker: `account_deletion.js` (proofs, challenge endpoint, Apple step, Storage step, read-back), new
  `provider_reauth.js` (JWKS verification, Apple client secret, exchange and revocation; no package import),
  `wrangler.toml` (`GOOGLE_CLIENT_IDS`, `APPLE_CLIENT_IDS`, `APPLE_TEAM_ID`), tests in `test/account_deletion.test.mjs`.
- App: `account_deletion_service.dart` (provider gateway, new failure codes), `apple_id_token_source.dart`
  (`AppleReauthenticationSource`: server nonce, no scopes, returns the token and the code),
  `delete_account_viewmodel.dart` (Google/Apple proofs), `delete_account_sheet.dart` (provider confirm step),
  `auth_repository.dart` / `supabase_auth_repository.dart` / `auth_viewmodel.dart` (`signInProviders`), ARB keys in
  English and Arabic, `test/account/delete_account_provider_test.dart`.

## 7. Evidence (LOCAL_TESTED, agent-run, 2026-12-02)

- SQL on PGlite (PostgreSQL 17, in memory; Supabase stand-ins for `auth` and `storage`; not Supabase, not real pgTAP,
  not hosted): pgTAP file 52/52; rollback-only validation PASS with nothing left behind; recovery script PASS and
  re-apply works; **23/23** SQL mutations caught (eligibility, session/method binding, single use, expiry, caps, nonce
  storage, grants, RLS, Storage ownership, lifetime bound, definer rights, cascade).
- Worker: `node --test` **392/392** (deletion file 81: 61 existing, 20 new); **20/20** mutations caught on a scratch
  copy (subject match, Apple requirement, revocation skipped, Storage skipped, challenge not consumed/attempted,
  read-back skipped, strict check-session revocation, signature, audience, issuer, issue time, future token, expiry,
  Apple nonce, algorithm, code subject, revoke result, JWKS refresh rate).
- Flutter: new `test/account/delete_account_provider_test.dart` 24/24; scoped `flutter analyze` of the changed files
  and the new test: no issues. Regression `test/account` + `test/auth`: 909 passed, 1 failed — the source guard
  "the Worker endpoint derives the account from the token only" (no `.sub` read in `account_deletion.js`); fixed
  without weakening the guard by naming the provider token's subject `providerSubject`; after the fix `test/account`
  plus every Dart test that reads Worker sources: 442/442, Worker 392/392 and mutations 20/20 again.

Not proven: hosted Storage API acceptance of the secret key in `apikey` only (FU-02D-STORAGE-KEY), real Google/Apple
tokens, Apple's live token and revoke endpoints, any device behaviour.

## 8. Hosted rollout (each step needs the owner's approval of that exact step; nothing done)

1. **H1** Rollback-only validation of the migration on the hosted project: one request that is one transaction
   ending in ROLLBACK (an error anywhere ends the request and rolls it back too), synthetic accounts only. Exact
   procedure:
   1. Build the request from the committed bytes:
      `node supabase/validation/build_account_reauthentication_hosted_validation.mjs <scratch>/h1.sql` (refuses to
      write if the request does not start with BEGIN, does not end in its only ROLLBACK, contains COMMIT, writes
      migration history, deletes, truncates, drops, alters roles or the system, loads an extension or calls the
      network; inlines only `20261202120000`). Record the printed sha256 values.
   2. In a scratch folder outside the repository: `supabase init`, `supabase link --project-ref rbvcnvqpdqrhywcgxkne`;
      `supabase/.temp/project-ref` must read `rbvcnvqpdqrhywcgxkne` (the one Broker Wallet project: staging =
      production). The script's own preflight also stops unless the database is `postgres`, the latest applied
      migration is `20261201120000`, the WhatsApp ledger and deletion-jobs tables exist and none of this migration's
      objects exist.
   3. Before: `supabase db query --linked --output-format json -f supabase/validation/account_reauthentication_snapshot.sql`.
   4. Run: `supabase db query --linked --output-format json -f <scratch>/h1.sql`. A pass ends with
      `PASS rolled back, 02D objects absent: true`; any error (HTTP 400) means it rolled back: STOP, report, do not
      edit and rerun without approval.
   5. After: the snapshot again. Every row must be identical, the migration history included and
      `02D objects absent = true`; only the last row (counts) may move with real use of the app.
   Effects: the CLI's ephemeral login role (`Initialising login role...`); a SHARE ROW EXCLUSIVE lock on `auth.users`
   for the seconds the request runs (Supabase Auth writes wait; lock 3 s, statement 15 s, idle-in-transaction 15 s
   bound it). Nothing is applied, the migration history is not written, no user is deleted, no auth setting is
   touched, no Storage object is written, the database makes no network call, and no unrelated pending migration is
   read or applied (the request inlines only this one file). Local proof on PGlite (2026-12-02): pass with identical
   before/after snapshot; forced failure after every write leaves nothing; wrong database, newer history, missing
   ledger and already-applied targets stop in the preflight; a COMMIT control is detected by the snapshot.

   **H1 result (2026-12-02, owner-approved, run once): PASS, nothing persisted.**
   - Target: scratch folder linked to `rbvcnvqpdqrhywcgxkne` (`supabase/.temp/project-ref`; `supabase projects list`:
     name `broker-wallet`, ACTIVE_HEALTHY, PostgreSQL 17.6, the linked project). CLI 2.109.1.
   - File: built from `71bb51b`, sha256 `b9ec3789f135833d310cde279a2b1ef88b7343aafddf7d2b2f02572a8bc7a1df` (as
     approved); snapshot file sha256 `dced312a…` (`git show 71bb51b`).
   - Before (10:22:33Z) → H1 10:22:46Z–10:22:50Z, exit 0, last row `PASS rolled back, 02D objects absent: true` (it is
     reached only when every earlier statement passed) → after (10:23:06Z).
   - Snapshot: **11/11 rows identical** — functions (91), columns, triggers (47), indexes, constraints, policies
     (113), relation ACLs and RLS, default privileges, migration history (22 rows, latest `20261201120000`), 02D
     objects absent (`true`), counts users / identities / profiles / Storage objects `10 / 13 / 10 / 0`.
   - Residue check (SELECT only): 0 synthetic users, identities and profiles; no challenge table; 0 new functions;
     0 history rows for `20261202120000`.
   - Hosted side effects: the CLI's ephemeral login role (four `db query` calls) and the `auth.users` lock for the
     ~4 s of the request. Nothing applied; no user, setting, Worker or credential touched.
   - Findings for H2: the hosted Storage has 0 objects; the hosted grants, the auth/storage schemas and the
     history matched every assumption the migration and its preflight make.
2. **H2** Apply `20261202120000` (scratch-project `db push` method, exactly one pending file), then a read-only
   read-back of the objects and grants.

   **H2 result (2026-12-02, owner-approved): APPLIED, read back, nothing else changed.**
   - Preflight: hosted history 22 rows ending `20261201120000`, names equal to the repository files; migration bytes
     sha256 `10c3fca1…` identical at HEAD `1d0d30d`, at H1's `71bb51b` and at `9df8197`.
   - Scratch project (outside the repository) linked to `rbvcnvqpdqrhywcgxkne`, `supabase/migrations/` = the 22
     hosted migrations (Git LF bytes, same names) + this one; left out on purpose: `20261122120000`, `20261122130000`,
     `20261123100000`, `20261123120000`, `20261124100000` (not on hosted, stay unapplied). No seed or roles file.
   - `supabase db push --linked --dry-run` (CLI 2.109.1): "Would push these migrations: • 20261202120000_account_reauthentication.sql"
     and nothing else. `supabase db push --linked --yes`: 10:28:17Z–10:28:21Z, exit 0, one "Applying migration";
     the only warning was the known local Docker "failed to cache migrations catalog".
   - Read-back (`supabase/validation/account_reauthentication_readback.sql`, SELECT only): history 23 rows, the new
     version exactly once (name `account_reauthentication`, 15 statements), latest `20261202120000`; table owned by
     `postgres`, RLS on, 0 rows, 0 policies, ACL `{postgres=arwdDxtm/postgres}`, no table privilege for anon,
     authenticated or service_role; 12 columns, 9 constraints (primary key, foreign key to `auth.users` ON DELETE
     CASCADE, the 7 checks) and the primary-key index as in the migration; the 4 functions SECURITY DEFINER, owner
     `postgres`, `search_path=""`, ACL `{postgres=X, service_role=X}`, EXECUTE false for anon and authenticated, true
     for service_role, and `md5(prosrc)` equal to the migration's bodies for all 4; read-only answers for a random
     account: attempt → `challenge_required`, Storage inventory → 0; WhatsApp ledger table and functions present.
   - "Everything else unchanged" (`supabase/validation/account_reauthentication_apply_snapshot.sql`, excluding this
     migration's own objects and history row), before 10:27:46Z and after 10:29:47Z: **13/13 rows identical** —
     functions (91), columns, triggers (47), indexes, constraints, policies (113), ACLs and RLS, default privileges,
     history (22 without the new row), digests of `auth.users` (10), `auth.identities` (13) and `public.profiles` (10)
     ids, and the counts of sessions 14, refresh tokens 28, active device sessions 3, session claims 131, WhatsApp
     ledger 2, deletion jobs 0, Storage objects 0.
   - Not changed: no user, profile or identity; no auth provider, hook or Send SMS setting; no Worker, secret or
     credential. The new objects are inert until a Worker that calls them is deployed (H3–H5).
3. **H3** Owner: create a Sign in with Apple key for team `XCQ42DUUP5` in the Apple Developer portal; set Worker
   secrets `APPLE_KEY_ID` and `APPLE_PRIVATE_KEY` (staging first). Add the Google **Web** client ID (the app's
   `GOOGLE_WEB_CLIENT_ID`) to `GOOGLE_CLIENT_IDS` in `wrangler.toml`.

   **H3 preparation (2026-12-02, local only; nothing uploaded, deployed or changed on Apple, Google, Supabase or
   Cloudflare):**
   - **Apple key: none to reuse; a new dedicated key is required.** No `.p8` / `AuthKey_*` file exists on this machine,
     no key ever entered Git, and the native Sign in with Apple flow never needed one (`docs/APPLE_SIGN_IN_IOS.md`); the
     APNs key of the notifications plan was never created. Even if it existed, a key with only **Sign in with Apple**
     enabled is preferred: it lives only in the Worker, so a leak elsewhere (for example Firebase for APNs) cannot mint
     Apple client secrets, and it can be revoked alone.
   - **What the code needs** (`provider_reauth.js`): `APPLE_TEAM_ID` = `XCQ42DUUP5` (client-secret `iss`);
     `APPLE_KEY_ID` = the key's 10-character ID (`kid`); `APPLE_PRIVATE_KEY` = the `.p8` file's PKCS#8 PEM text, an
     ECDSA P-256 key (ES256); `APPLE_CLIENT_IDS` = `com.nmodigital.brokerwallet` (the audience of the app's ID tokens,
     the `client_id` of `/auth/token` and `/auth/revoke`, and the client-secret `sub`). The key's primary App ID must be
     `com.nmodigital.brokerwallet`. The Worker now trims the two IDs (a piped secret can end with a newline).
   - **Google: the existing clients are reused; no new OAuth client.** Both are in Google Cloud project `285578142613`
     (`broker-wallet`): the **Web** client `285578142613-qal5tpevudgjtk5ouuo4rrd7ptho6n75…` is the
     `GOOGLE_WEB_CLIENT_ID` the owner-approved Android builds were compiled with (02A/02C; found in the build commands
     of earlier sessions, 32 identical occurrences), and Android ID tokens carry it as `aud` (`serverClientId`); the
     **iOS** client `…-gm518…` is the `aud` of iPhone tokens (no `serverClientId`). Supabase already accepts both:
     Android and iPhone Google sign-ins through Supabase's ID-token check passed on real devices with exactly these
     clients. The web build has no Google ID token (OAuth redirect), so no web audience (FU-02D-WEB). The `559250…`
     client IDs in old transcripts belong to a replaced Firebase `google-services.json` (`com.example` era) and are not
     used. `GOOGLE_CLIENT_IDS` in `wrangler.toml` now lists Web + iOS for production and staging.
   - **Worker bindings:** vars in `wrangler.toml` (`GOOGLE_CLIENT_IDS`, `APPLE_CLIENT_IDS`, `APPLE_TEAM_ID`, same for
     production and staging); secrets `APPLE_KEY_ID`, `APPLE_PRIVATE_KEY` set only by the owner-run
     `staging-bootstrap/set_apple_revocation_secrets.ps1` (staging by default; production needs the owner's separate
     approval, `-ConfirmProduction` and the Worker name typed again). It refuses a key inside the repository, runs
     `staging-bootstrap/check_apple_key.mjs` first, sends the file's bytes straight to `wrangler secret put` stdin and
     lists secret names only. `check_apple_key.mjs` proves offline that the key is a P-256 PKCS#8 key and that the
     Worker's own `appleClientSecret()` signs a verifiable ES256 client secret with the production team, key ID and
     client; `--live` asks Apple's `/auth/token` once with a made-up code (`invalid_grant` = credentials accepted,
     `invalid_client` = rejected; no user involved).
   - **Secret hygiene:** `.gitignore` now ignores `*.p8`, `AuthKey_*`, `*.pem`, `*.p12` (before, a key saved in the
     repository folder could have been committed from GitHub Desktop); no key file in any commit of any branch; the
     three tracked files with a PEM header generate throwaway keys per test run; no Flutter source names an Apple key or
     Worker secret; the Worker logs fixed error codes only; the tests assert that no key, token, code, nonce or subject
     reaches a response or a log.
   - **Staging is NOT isolated from production data.** `r2-profile-upload-staging` has its own Worker code version,
     R2 bucket (`broker-wallet-media-staging`), bucket-scoped deletion jobs, its own revocable Supabase secret key and
     the `STAGING_TEST_KEY` gate, but the **same Supabase project** (`rbvcnvqpdqrhywcgxkne`): the same `auth.users`,
     profiles, data and reauthentication challenges (one row per account, shared by both Workers). A Delete Account
     test through staging therefore deletes a real account in the shared project, and an Apple test revokes a real
     Apple ID's authorization for the app. Only explicitly designated disposable identities may be used, each created
     with the owner's approval. The live staging Worker and its secret names were **not read**: wrangler on this
     machine is not logged in to Cloudflare (`wrangler login` is the owner's).
   - Focused checks: Worker `node --test test/apple_key_check.test.mjs test/account_deletion.test.mjs` 87/87 (6 new:
     checker pass on LF and CRLF keys, refusal of RSA keys, wrong file name and ID, nothing printed, live verdicts,
     trimmed IDs, `wrangler.toml` identifiers equal for production and staging with no secret among the vars); Dart
     tests that read `wrangler.toml` 79/79; the PowerShell script parses.
   - **Owner actions left for H3:** (1) create the Apple key (portal steps in the task report), store the `.p8`
     outside the repository; (2) `node staging-bootstrap/check_apple_key.mjs --key <path> --live`; (3) `wrangler login`;
     (4) with approval, the staging secrets through the script.

   **H3 validation (2026-12-02; local and read-only; nothing uploaded or deployed):**
   - **Apple key (owner-created):** name "Broker Wallet", Key ID `AL36ARTQ52`, team `XCQ42DUUP5`, Sign in with Apple
     only (no APNs), primary App ID `XCQ42DUUP5.com.nmodigital.brokerwallet`. The `.p8` (257 bytes) is outside the
     repository, in the owner's Downloads documents folder; it was never printed, copied or committed. The IDs match the
     implementation (`wrangler.toml` team and client; Key ID format; bundle ID in the three app build configurations;
     the Sign in with Apple entitlement).
   - `check_apple_key.mjs` offline: 9/9 PASS (PKCS#8, ECDSA P-256, file name = Key ID, Worker
     `appleRevocationConfigured()` true, Worker `appleClientSecret()` signs an ES256 client secret with `kid`
     `AL36ARTQ52`, `iss` `XCQ42DUUP5`, `sub` `com.nmodigital.brokerwallet`, `aud` `https://appleid.apple.com`, 300 s,
     signature verified with the key's public half). `--live`: PASS, Apple's `/auth/token` answered `invalid_grant` for
     the made-up code, i.e. Apple accepted the team, key, Key ID and client ID. The checker never calls `/auth/revoke`
     (no reference to it) and uses a made-up code, so nothing was issued or revoked and no user was involved; neither
     the key nor the client secret was printed.
   - **Google (owner-confirmed):** project "Broker Wallet" (`285578142613`), Web client "Broker Wallet - Supabase" =
     `285578142613-qal5tpevudgjtk5ouuo4rrd7ptho6n75.apps.googleusercontent.com`; iOS client from
     `ios/Flutter/GoogleSignIn.xcconfig`. Read-only check against the providers' published documents: Google issuer,
     `jwks_uri` and RS256; Apple issuer, `jwks_uri`, `token_endpoint`, `revocation_endpoint`, `client_secret_post`
     and RS256 all equal the Worker's constants; every published key (Google 2/2, Apple 3/3) imports with the Worker's
     WebCrypto parameters; `GOOGLE_CLIENT_IDS` (production and staging) = Web + iOS exactly. **No Google client
     secret is needed:** the Worker verifies an ID token's RS256 signature against Google's public keys plus issuer,
     audience, times and subject; a client secret is only used to exchange an OAuth code, which the Worker never does
     (the web OAuth flow's exchange is Supabase's, with the secret already stored there, untouched). No module names a
     Google client secret.
   - **Cloudflare staging, from the committed configuration and code** (live read pending, see below): a separate
     Worker `r2-profile-upload-staging` (`--env staging`, workers.dev only, no route, `*/5` cron), its own R2 bucket
     `broker-wallet-media-staging` and `R2_BUCKET_NAME`, so its deletion jobs are a separate namespace (every job
     query filters `bucket=eq.<R2_BUCKET_NAME>`), its own revocable Supabase secret key and the `STAGING_TEST_KEY` gate,
     which `worker.js` checks before any route, `/account/delete` included. It uses the SAME `SUPABASE_URL`
     (`rbvcnvqpdqrhywcgxkne`): not isolated for accounts and data (above).
   - **Live Cloudflare read: not done at first.** wrangler's saved login had expired; two owner-browser logins were
     attempted (`wrangler login` opened the default browser, Edge, with no Cloudflare session: `request_forbidden`,
     "No CSRF value available in the session cookie"; `wrangler login --browser=false`: timed out). No `--temporary`
     account was used. Completed later the same day (next item).
   - **Live staging read (2026-12-02, read-only, wrangler 4.151.3):** `wrangler login --browser=false`, the link opened
     in the owner's Chrome (signed in to Cloudflare), owner clicked Allow; the CLI printed "Successfully logged in" and a
     separate `wrangler whoami` confirmed account **Nmo Digital `cb2f5eeef339651f8c7d94dd04866726`** (the account of
     the committed `R2_S3_ENDPOINT`). Then, printing names, ids, dates and non-sensitive values only:
     - `r2-profile-upload-staging`: one deployment, 100 % version `d5102f8c-a358-446f-b878-7153b762c238` (#31, created
       2026-10-20T16:50Z, script etag `fe4284fd…`, handlers `fetch,scheduled`, compatibility `2024-11-01` +
       `nodejs_compat`): code that predates task 02D.
     - Bindings vs `wrangler.toml [env.staging]`: `MEDIA_BUCKET` → `broker-wallet-media-staging`; every plain var
       live EQUAL to the committed value (`SUPABASE_URL` `https://rbvcnvqpdqrhywcgxkne.supabase.co`,
       `R2_BUCKET_NAME` `broker-wallet-media-staging`, `ALLOWED_ORIGIN`, the publishable key, the R2 endpoint, the sweep
       modes off, `TOOLKIT_DOCUMENTS_ENABLED` true); the only differences are `GOOGLE_CLIENT_IDS`, `APPLE_CLIENT_IDS`
       and `APPLE_TEAM_ID`, committed for 02D and not live yet (they arrive with the H4 deploy, not with secrets).
     - Secret names: `R2_ACCESS_KEY_ID`, `R2_SECRET_ACCESS_KEY`, `STAGING_TEST_KEY`, `SUPABASE_SECRET_KEY` = exactly
       the four `[env.staging.secrets] required`; `APPLE_KEY_ID` and `APPLE_PRIVATE_KEY` do not exist (no collision).
     - R2: buckets `broker-wallet-media` and `broker-wallet-media-staging`; the staging bucket has r2.dev public access
       disabled and no custom domain.
     - Gate and routes (credential-free probes): the staging workers.dev address
       `https://r2-profile-upload-staging.mohammed-developer-code.workers.dev` answers 403 `{"error":"Forbidden"}` to
       `GET /`, `POST /account/delete`, `POST /account/delete/challenge` and to a wrong gate key; the production
       Worker has no workers.dev address (404); `https://media-api.brokerwallet.ae` answers as production (401
       `session_expired` / missing Authorization), not with the staging gate's 403, so staging does not serve the
       production hostname. `wrangler.toml` declares no route for staging; the dashboard's route list was not read (the
       CLI cannot list it) and is not touched by H3b.
     - Isolation: separate Worker, version history, bucket, job namespace (`R2_BUCKET_NAME`), Supabase secret key and
       gate; the SAME Supabase project as production.
     - **No mismatch makes H3b unsafe.** The CLI stays signed in on this machine with the owner's account (standard
       wrangler OAuth scopes, including Workers write); `wrangler logout` after the rollout if wanted.
   - The upload script now pins `wrangler@4.151.3` (the copy used for earlier deployments) instead of whatever `npx`
     would fetch.

   **H3b — staging Apple secrets (PREPARED; needs the owner's separate approval: it deploys a staging version):**
   1. Done 2026-12-02 (read-only, above): CLI signed in; rollback target = the live staging version
      `d5102f8c-a358-446f-b878-7153b762c238`; the Apple secret names do not exist yet; bindings as committed. Right
      before the upload, re-read `deployments status` and `secret list` (names) to confirm nothing changed.
   2. From `cloudflare/workers/r2-profile-upload`:
      `pwsh -File staging-bootstrap/set_apple_revocation_secrets.ps1 -KeyPath "<path>\AuthKey_AL36ARTQ52.p8"`
      (staging is the default; it re-runs the offline key check, then `secret put APPLE_KEY_ID` and
      `secret put APPLE_PRIVATE_KEY` from the file to stdin, then lists secret names).
   3. **Effects:** each `secret put` creates and immediately deploys a new version of the staging Worker with its
      CURRENT code (two versions). That code predates 02D and does not read the Apple secrets, so staging behaviour is
      unchanged until H4 deploys the 02D code. Production, the shared Supabase project, R2 data and users are not
      touched.
   4. **Verify:** the secret list shows both names; `deployments status --env staging` shows the new version.
   5. **Rollback:** `wrangler secret delete APPLE_PRIVATE_KEY --env staging` and `... APPLE_KEY_ID ...` (each deploys
      another version), or `wrangler rollback <recorded version ID> --env staging`. If the key may have leaked: revoke
      it in the Apple Developer portal (Keys) and create a new one; the Worker then refuses Apple deletions
      (`revocation_unavailable`) until the new key is set.
   6. Production gets the same two secrets only at H5, with its own approval (`-Environment production
      -ConfirmProduction`).

   **H3b result (2026-12-02, owner-approved, staging only): DONE.**
   - Before (read-only snapshot, names and digests only): CLI account Nmo Digital `cb2f5eeef339651f8c7d94dd04866726`;
     key file `AuthKey_AL36ARTQ52.p8` present outside the repository; staging active version `d5102f8c` (#31, 100 %,
     script etag `fe4284fd…`, 4 secrets); production active version `64a9589b-718b-4419-8594-cb6fef01c021` (#11,
     100 %, deployed 2026-10-21, same script etag, 3 secrets).
   - Run once: `set_apple_revocation_secrets.ps1 -KeyPath <…>\AuthKey_AL36ARTQ52.p8` (staging default,
     `wrangler@4.151.3`): offline key check 9/9 PASS; "Success! Uploaded secret APPLE_KEY_ID"; "Success! Uploaded
     secret APPLE_PRIVATE_KEY"; exit 0. Nothing secret was printed (the key went from the file to wrangler's stdin).
   - New staging versions: **#32 `0ae21032-bc54-4ceb-88e0-9cdd2f7ac142`** (11:19:02Z, `APPLE_KEY_ID`) and **#33
     `79964fb2-9cdd-459b-a3a0-41d8f038fdcc`** (11:19:13Z, `APPLE_PRIVATE_KEY`), #33 active at 100 %.
   - After: staging secret names = `APPLE_KEY_ID`, `APPLE_PRIVATE_KEY`, `R2_ACCESS_KEY_ID`, `R2_SECRET_ACCESS_KEY`,
     `STAGING_TEST_KEY`, `SUPABASE_SECRET_KEY` (exactly two added, none removed); script etag, handlers and every
     non-secret binding (names, types, bucket, plain-var digests) unchanged, so the code is still the pre-02D build and
     does not read the new secrets. Production: active version, etag, handlers, bindings and secret names all unchanged.
   - Probes unchanged: staging answers 403 `Forbidden` without or with a wrong gate key (`/`, `/account/delete`,
     `/account/delete/challenge`); `media-api.brokerwallet.ae/account/delete` answers 401 `session_expired`
     (production); the production workers.dev address answers 404.
   - **Rollback reference:** `wrangler rollback d5102f8c-a358-446f-b878-7153b762c238 --env staging` (the pre-H3b
     version), or `wrangler secret delete APPLE_PRIVATE_KEY --env staging` and `... APPLE_KEY_ID ...`; key compromise:
     revoke `AL36ARTQ52` in the Apple Developer portal.
   - Owner follow-up: move the `.p8` from Downloads into the password manager or the encrypted drive and delete the
     Downloads copy (the script needs it again only for H5).
4. **H4** Deploy the staging Worker (`--env staging`); exercise only with explicitly designated disposable test
   identities created for this purpose — never an existing account, never the screenshot demo accounts.

   **H4 result (2026-12-02, owner-approved, staging only): DEPLOYED, gate intact, production unchanged.**
   - Scope of the code change: besides 02D, the deploy carries the Worker changes made since staging's previous build
     (2026-10-20): `75b3894` (Toolkit), `5d15ddb` (phone Model X routes) and `02ec76b` (subscription quotas). They are
     inert here: media enforcement runs only when `SUBSCRIPTION_ENFORCEMENT` is `"on"` (never set), the Toolkit change
     only maps a database error the unapplied subscription migration would raise, and the phone routes answer 503
     `verification_unavailable` (no SMS provider). Behaviour changes only through 02D.
   - Artifact: `git -c core.autocrlf=false archive 4067b36` of the Worker folder into a scratch folder (all 64 files
     byte-identical to the Git blobs) plus the local `node_modules` (`aws4fetch` 1.0.20 = lock file). Deploy gate on
     those bytes: `account_deletion` + `apple_key_check` 87/87. `wrangler@4.151.3 deploy --env staging --dry-run`:
     273.69 KiB (gzip 54.98 KiB), bindings = the staging bucket and every committed var, the three 02D vars included.
   - Deploy (11:27:03Z–11:27:18Z, exit 0, tag `02d-h4-4067b36`, message "Task 02D Delete Account H4 from commit
     4067b36"): **staging version #34 `24af491a-d5ac-4853-b8e2-2bdf2b900899`**, 100 %, triggers `*/5 * * * *`, only
     the staging workers.dev address. Script etag `f48a251c…` (new code); bindings: exactly `GOOGLE_CLIENT_IDS`,
     `APPLE_CLIENT_IDS`, `APPLE_TEAM_ID` added, nothing removed or changed; all 12 plain vars equal `wrangler.toml`;
     bucket `broker-wallet-media-staging`; the six secrets kept.
   - Gate: 403 `Forbidden` with no key and with a wrong key on `/`, `/account/delete`, `/account/delete/challenge`,
     `/authorize`, `/toolkit-documents`.
   - Production `r2-profile-upload`: version `64a9589b` (#11), etag, handlers, bindings and secrets unchanged;
     `media-api.brokerwallet.ae/account/delete` 401 `session_expired` and `/account/delete/challenge` 404 (the old
     production code has no challenge route); no production workers.dev address (404).
   - Smoke behind the gate (non-destructive, owner types the gate key):
     `staging-acceptance/delete_account_smoke.ps1` sends no session or a made-up one to `/account/delete` and
     `/account/delete/challenge` and expects 401 `session_expired` each time. Started for the owner; **result pending**
     (the hidden prompt was not answered during H4).
   - **Rollback reference:** `wrangler rollback 79964fb2-9cdd-459b-a3a0-41d8f038fdcc --env staging` (pre-H4, same
     secrets) or `d5102f8c-a358-446f-b878-7153b762c238` (pre-H3b).
   - **Finding for acceptance:** the app sends Delete Account only to the production `workerUrl` and never sends the
     staging gate key (the staging override exists for Toolkit only), and a staging Worker refuses an account whose
     media rows name the production bucket (`media_cleanup_failed`, by design). So the Google, Apple and phone sheets
     can be accepted on a real device only against production (after H5), or after a debug-only app override for
     Delete Account like Toolkit's (not built; the owner decides).
5. **H5** Deploy the production Worker (migration first, always).
6. **H6** Device verification with disposable identities: Google-only on Android, Apple-only and Apple-linked on the
   iPhone (Apple revocation visible in Settings > Apple ID > Sign in with Apple), phone-only, email; cancel paths; the
   Android message for an Apple account; Arabic and English. Any real hosted account deletion needs its own approval.

## 8a. Production readiness after H4 (2026-12-02)

**Proven** (named evidence): the migration is on the hosted database and reads back as designed (H1, H2); the Apple key
is accepted by Apple (H3 live check); the Google audiences are the clients that already sign in through Supabase on
real devices; the 02D Worker runs on staging with the right bindings, secrets and a working gate (H4); every server
rule in sections 3–5 is enforced by tests and caught mutations (Worker 392 + 20/20, SQL 52 + 23/23, Flutter 24 +
regression). The old email-only deletion was device-verified on production on 2026-09-14.

**Implementation only (never run against a real provider, device or account):** every 02D deletion path end to end.

**Mandatory before calling Delete Account production-ready** (nothing else in this document blocks it):
1. **H5:** the production Apple secrets and the production Worker deploy (migration already applied), each approved.
2. **Disposable identities**, created with the owner's approval in the shared project, none of them an existing or
   screenshot-demo account:
   - an email/password account;
   - a Google-only account (a Google account used for nothing else in Broker Wallet), signed up on Android, and one
     on iPhone (different token audience);
   - an Apple-only account from an Apple ID that is **not** linked to any Broker Wallet account (the owner's Apple ID
     is linked to an existing account through AP9, so it would sign in to that account instead);
   - an email account with a linked Apple identity (AP9 shape);
   - a phone-only account on a number the owner designates as disposable (the WhatsApp hook delivers only to the
     allowlisted owner numbers; the existing phone account came from the 02C delivery test).
3. **Device acceptance (H6)** on builds that contain the 02D app code, each case: Delete Account succeeds; the app
   signs out; a second signed-in device loses its session; signing in again creates a new, empty account; for Apple,
   Broker Wallet disappears from Settings > Apple ID > Sign in with Apple; plus closing the provider sheet (nothing
   sent), the wrong Google account (`provider_mismatch` message) and an Apple-linked account on Android (the
   iPhone-only message).
4. **Hosted read-back after each deletion** (SELECT only): user, identities, sessions, profile and owned rows gone;
   the deletion job finalized; no R2 object under the account's prefix; no challenge row left.

Not blocking, recorded: FU-02D-STORAGE-KEY (the Storage delete call runs only when an account owns Storage objects;
there are 0 and the app has no Storage upload path), FU-02D-SUBSCRIPTION (subscriptions are not live), FU-02D-WEB.
Store-release gates stay in `docs/CURRENT_CHECKPOINT.md`.

**Staging smoke behind the gate: PASS (2026-12-02, owner typed the gate key, 64 characters, never shown):** the key
passes the gate and the request reaches the authentication checks; `/account/delete` and
`/account/delete/challenge` answer 401 `session_expired` with no session and with a made-up one (4/4). Production
re-read afterwards: identical to the H4 snapshot.

## 8b. Staging acceptance on real devices (prepared 2026-12-02; COMPLETE 2026-12-04, results in 8d)

**Routing (app, DEBUG builds only).** `R2Config.workerStagingKey` + `PolicyGuardedClient`: with
`--dart-define=R2_UPLOAD_WORKER_URL=<staging workers.dev>` and `WORKER_STAGING_KEY` (from a define file), a debug build
sends ALL its Worker traffic to staging with the gate header, so a test account's media is stored in
`broker-wallet-media-staging` and its deletion cleans that bucket (a staging Worker refuses an account whose media rows
name the production bucket). The key is honored only in a debug build, only for an https `*.workers.dev` Worker that is
not `media-api.brokerwallet.ae`, and is added only to requests for that Worker's own origin (never Supabase, signed
storage links or other hosts); in a release build the constant is empty (`dart.vm.product`). Tests:
`test/services/worker_staging_gate_test.dart` 8/8 with the access-policy and Toolkit environment suites (42/42);
scoped analyze clean. Single Active Device, recent reauthentication and every server check are unchanged.

**Builds.** Android: `pwsh -File cloudflare/workers/r2-profile-upload/staging-acceptance/build_android_staging_acceptance_apk.ps1`
(hidden prompt for the gate key, temporary define file outside the repository deleted afterwards; staging Worker,
`GOOGLE_WEB_CLIENT_ID`, `PHONE_AUTH_ENABLED=true`); install with `adb install -r` on the test phone only. Apple and
iOS-audience Google cases: the **iOS Simulator on the Mac**, signed in (Simulator Settings) to the test Apple ID only,
so the owner's iPhone and primary iCloud account are never touched. In a FRESH clone (never the Mac's original
checkout): `git clone --branch feature/auth-account-security <origin> ~/bw-02d-acceptance`, confirm `git log -1` shows
the pushed acceptance commit, then (debug builds must be started by `flutter run`) `flutter run --debug -d <simulator>
--dart-define=R2_UPLOAD_WORKER_URL=https://r2-profile-upload-staging.mohammed-developer-code.workers.dev
--dart-define=APPLE_SIGN_IN_IOS=true --dart-define=GOOGLE_SIGN_IN_IOS=true --dart-define-from-file=<file outside the
clone with WORKER_STAGING_KEY>` (create that file from a hidden prompt, delete it after the run). After acceptance:
uninstall, `flutter clean` / delete the clone (build outputs contain the key), rotate `STAGING_TEST_KEY` (staging
secret update).

**Identities — FRESH accounts only (owner decision 2026-12-02).** No existing account is designated: not the
owner's (`…c2d6e7`, `…51ef33`, `…ef0b91`), not the presumed screenshot demo accounts (`…da0eb0`, `…211982`,
`…d8a82d`, `…e2e5ff`), and not the 02A.1 Google accounts (`…939145`, `…4f3f5c`) or the 02C phone account
(`…598b52`). Acceptance baseline **T0 = 2026-12-02T12:00:39Z**: every test account is created after T0 and is
checked with `supabase/validation/account_deletion_acceptance_setup.sql` (SELECT only, masked: unique user, providers,
identity count, one profile, media by bucket, listings, device claim; 0 accounts at T0). An account is deleted only
after the owner designates its exact id tail in writing.

| # | Identity | Created how | Reused for | Owner provides |
|---|---|---|---|---|
| T1 | one NEW Google account (a new Gmail, used for nothing else) | Sign in with Google in the staging build on the Samsung | T1 Google-only (Android audience), then after its deletion again on the iOS Simulator (iOS audience) | the Google account; sign-in on the device |
| T2 | email/password `<newgmail>+bwdel@gmail.com` (a `+alias` of T1's Gmail: a different Supabase email, so no automatic link with T1) | Sign up in the staging build, confirm from T1's inbox | T2 email-only | the T1 inbox (confirmation link) |
| T3 | email/password with T1's own Gmail address, then Sign in with Google with T1 | after T1's deletion: sign up, confirm, then Google sign-in links automatically | T3 email+Google linked (password proof) | — |
| T4 | one NEW Apple ID, signed in ONLY in the Mac's iOS Simulator (Settings), never on the owner's iPhone, so the primary iCloud account is untouched | Sign in with Apple in the staging build run by `flutter run` on the Simulator, sharing the real email | T4 Apple-only + actual revocation | the Apple ID (its 2FA prompt) |
| T5 | email/password with T4's Apple ID email, then Sign in with Apple with T4 | after T4's deletion: sign up, confirm, then Sign in with Apple links automatically | T5 Apple-linked (Apple proof required; on the Samsung the iPhone-only message) | T4's mailbox |
| T6 | phone-only on a SECOND UAE WhatsApp number of the owner | Phone sign-up in the staging build | T6 phone-only | the number, and approval to add it to `WHATSAPP_OTP_DESTINATION_ALLOWLIST` (today one number, `…42`, which already has an account); or a later designation of `…598b52` |

Reuse is sequential and unambiguous: a deleted account no longer exists, so the next sign-up with the same provider
identity creates a new user (checked by the setup query before each deletion). Google keeps no app token to revoke;
Apple's revocation of T4 also removes the authorization T5 would otherwise reuse, so T5 starts with a new consent.

**Supabase Storage cleanup cannot be exercised end to end** under this task's limits: the app has no Storage upload
path, storage holds 0 objects and no bucket for the app, and an object owned by a user needs a bucket plus an RLS
policy on `storage.objects` (excluded: no RLS changes). Evidence stays: the hosted inventory RPC (H1/H2 read-back,
random account → 0), the per-account read-back row, and the Worker tests for the delete-and-prove path.

**Samsung precaution.** The staging build replaces the installed app in place (same package; data kept). Before its
first launch the owner signs out of the current account in the CURRENT app, with no pending upload, so no owner
session ever runs against the staging Worker; the staging build is then used only with T1–T6. Afterwards the normal
build is reinstalled in place.

**Android staging build (2026-12-02):** built by the owner-run script from `e6782cd` (gate key through the hidden
prompt; 756.6 s; no temporary define file left in `%TEMP%`): `app-debug.apk` sha256 `4b6ab02f4e738d21…`,
`com.nmodigital.brokerwallet` 1.0.0 (versionCode 1), debuggable, signed by this machine's Android Debug certificate
`6dcf852de490e490…` (the certificate of the installed app, so `adb install -r` updates in place and keeps data).
**The gate key is embedded and extractable:** dart-defines are compiled into the debug kernel (the staging URL
defined the same way appears literally in `assets/flutter_assets/kernel_blob.bin`), so anyone holding this APK can read
the key. Rules: the APK stays on this machine and the test Samsung, is never shared or uploaded; after acceptance it is
uninstalled, `flutter clean` removes `build/` and `.dart_tool/` (both hold the compiled key), and `STAGING_TEST_KEY`
is rotated (staging secret update). A release build cannot contain it (`dart.vm.product`).
Read-only state check at 12:5xZ: the staging APK was already installed on the Samsung (SM-S928B, Android 17; installed
file byte-identical, updated 12:43:45Z, installed by the owner) and running; since T0 there were no new accounts, no
sign-ins of existing accounts, no media rows in either bucket and no staging deletion job — no existing account has
written through the staging route.

**Mac (iOS Simulator; never the original checkout, never the owner's iPhone iCloud):** the owner pushes the branch
first (the Mac needs the acceptance commits). Then in Terminal:
`git clone --branch feature/auth-account-security <origin> ~/bw-02d-acceptance && cd ~/bw-02d-acceptance && git log -1 --oneline`;
`read -s -p 'Staging gate key: ' K; echo; umask 077; F=$(mktemp); printf '{"WORKER_STAGING_KEY":"%s"}' "$K" > "$F"; unset K`;
`flutter run --debug -d <simulator> --dart-define=R2_UPLOAD_WORKER_URL=https://r2-profile-upload-staging.mohammed-developer-code.workers.dev --dart-define=APPLE_SIGN_IN_IOS=true --dart-define=GOOGLE_SIGN_IN_IOS=true --dart-define-from-file="$F"`;
after the session `rm -f "$F"`. In the Simulator: Settings > Sign in to your iPhone with the TEST Apple ID only. A
Simulator result proves the server path with real Apple tokens and real revocation, but is not physical-device
acceptance: the iPhone case stays NOT VERIFIED until it runs on a real device with a test Apple ID.
**Real iPhone (2026-12-03):** the same commands with the iPhone's id from `flutter devices` in place of the Simulator,
`flutter run --debug -d <iPhone id> …` with all four defines. Only a debug build honours the gate key, and an iOS
debug build runs only while `flutter run` stays attached; a build from Xcode, a profile or release build, or a run
without `R2_UPLOAD_WORKER_URL` talks to the production Worker, where Delete Account answers "unavailable" until H5.

**Per identity** (owner on the device; agent read-back with `supabase/validation/account_deletion_acceptance_readback.sql`,
SELECT only, the account's uuid in a copy outside the repository; validated on the hosted schema with a random uuid,
all 0): read-back before (optionally after uploading a profile photo and one listing image through the staging build,
so R2 cleanup is exercised); the negative checks (close the provider sheet: nothing sent; I2 with another Google
account: `provider_mismatch` message; I4 on Android: iPhone-only message; a wrong password on I1); Delete Account;
the app returns to the start screen and reopening it does not restore the session; read-back right after (every row
0 except the job, `auth_deleted`) and again ≥ 10 minutes later (job gone = the Worker proved the R2 prefix empty); for
I3/I4, Settings > Apple ID > Sign-In & Security > Sign in with Apple no longer lists Broker Wallet. A case is PASS
only when all of that is observed. Partial-failure paths (Apple, Storage, R2, auth read-back failures) stay proven by
tests and mutations only; they are not induced on hosted systems.

## 8d. Acceptance log

**Setup verification of T1 and T2 (2026-12-02 ~13:20Z, SELECT only + read-only R2 gets): PASS.**

| | T1 Google-only | T2 email-only |
|---|---|---|
| User id | `1f09ab77-ae87-4d70-9d09-fff557369d80` | `72dfa60a-2982-4c24-a7c9-7553781612c4` |
| Created (after T0 12:00:39Z) | 12:53:36Z | 13:03:44Z |
| Identities | 1: `google` (email verified) | 1: `email` (confirmed; a `+alias` address) |
| Profiles | 1 (named) | 1 (named) |
| Records | 1 offer | – |
| Media rows | 7, all `broker-wallet-media-staging`, all under `profiles/<own id>/`: 4 `ready` (3 images, 1 video) + 3 `failed` (webp, never uploaded) | 2, same bucket and prefix: 1 `ready` image + 1 `failed` webp |
| R2 objects (staging, read-only get) | the 4 `ready` objects exist (533,166 + 263,381 + 362,117 B images, 3,924,626 B video); the 3 `failed` keys absent | the `ready` image exists (537,736 B); the `failed` key absent |
| Sessions / device claim | 0 sessions, no active device (logged out); 1 historical session claim | same |

No identity email of T1 or T2 is shared with any other account (no accidental link). The remaining pre-T0 accounts
show no sign-in, media or listing change since T0. Full per-account read-backs ("before") are kept outside the
repository with the acceptance evidence.

**Finding — four existing accounts were deleted from the Supabase Dashboard, not through the app or the Worker.**
The pre-T0 count fell from 10 accounts / 13 identities to 6 / 7. Supabase edge logs (read-only) show
`DELETE /auth/v1/admin/users/<id>` with user agent `@supabase-infra/mgmt-api` (Dashboard / Management API), HTTP 200,
at 12:26:48Z (`…ef0b91`, apple+email+google), 12:27:00Z (`…4f3f5c`, google), 12:27:09Z (`…939145`, google) and
12:51:52Z (`…598b52`, phone). The agent made none of these calls (its hosted calls were SELECT queries, wrangler reads
and the approved H1–H4 steps). A Dashboard delete runs none of the 02D work, so:
- the Apple authorization of the owner's Apple ID for the app (`…ef0b91`'s Apple identity) was **not revoked**: the
  owner can end it on the iPhone (Settings > Apple ID > Sign-In & Security > Sign in with Apple > Broker Wallet > Stop
  Using Apple ID);
- R2 objects of `…ef0b91` (6 media rows in `broker-wallet-media` at ~11:55Z) are probably **orphaned** under
  `profiles/79790252-18cf-47b5-a098-d7ec83ef0b91/` in the production bucket (the rows cascaded away; this wrangler
  cannot list R2). Cleanup is a separate production step needing approval (Cloudflare dashboard R2 browser, that prefix).
  The other three accounts had no media rows.
- Operational rule for release: accounts are deleted through the app (Worker), never from the Supabase Dashboard.
Side effect for the plan: the allowlisted number `…42` no longer has an account (T6 can be created on it without an
allowlist change), and the owner's Apple ID is no longer linked to any account.
**Owner confirmation (2026-12-02):** the owner made these four Dashboard deletions personally ("نعم، أنا حذفتها"); no
security incident. Follow-ups: stop the stale Apple authorization on the iPhone; clean the orphaned R2 prefix of
`…ef0b91` in the production bucket (separate approval).

**T2 — email/password deletion on the Samsung (owner-approved for `72dfa60a-2982-4c24-a7c9-7553781612c4` only):**
- Device (owner): wrong password refused with "That password is incorrect. Nothing was deleted."; correct password
  deleted the account; the app returned to the start screen; signing in again with T2's credentials failed.
- Server chain (Supabase edge logs, UTC): 16:31:29 device check → password grant **400** (wrong password; no job, nothing
  else); 16:31:43 device check → password grant **200** → check session revoked **204** (16:31:44) → job claimed **201**
  → Storage inventory **200** (empty) → media read and marked → job `auth_delete_pending` → `DELETE /auth/v1/admin/users/72dfa60a…`
  **200** (16:31:46.486, from the Worker, not the Dashboard) → read-back **404** → job `auth_deleted`; 16:31:47 the app's
  own sign-out was refused **403** (the session no longer existed); 16:35:55 the finalizer stamped the R2 sweep time.
- Immediate read-back (16:38Z): `auth.users`, `auth.identities`, `auth.sessions`, `auth.refresh_tokens`, profile, media
  rows, Storage objects all 0; job `auth_deleted` in `broker-wallet-media-staging`, sweep after 16:43:55Z. T1's 7 media
  rows untouched.
- R2: the Worker deleted and proved the prefix empty before the auth delete; an independent per-key R2 check was not
  possible for T2 (only masked keys had been kept); for T1 the full keys are kept locally first.
- Delayed read-back (read-only watcher, once a minute): the job stayed `auth_deleted` until 16:45:03Z and was gone at
  16:46:07Z (the staging finalizer re-proved `profiles/72dfa60a…/` empty in `broker-wallet-media-staging` and deleted
  the job); final read-back: every row 0.
- **T2 RESULT: PASS** — email/password recent reauthentication (wrong password refused, nothing deleted), deletion
  through the Worker, session invalidated (sign-out refused, sessions and refresh tokens 0), profile and owned rows
  gone, Storage inventory empty, R2 prefix proven empty twice (request and finalizer), auth delete confirmed by
  read-back. Not covered by T2: provider proofs, Apple revocation, an independent R2 per-key check.

**T1 — Google-only deletion on the Samsung (staging APK from `e6782cd`): correct account FAIL, fixed locally in
`6174694`; T1 not deleted.**
- Device (owner): closing Google's sheet sent nothing (PASS); another Google account was refused as a different account
  (PASS); T1's own account was refused twice with "تعذّر التأكد من هويتك. لم يُحذف أي شيء." (FAIL).
- Server evidence (edge logs and SELECT only, UTC): 16:52:44 Google sign-in of T1 (`grant_type=id_token` 200);
  challenges 16:53:19 (sheet closed, no attempt), 16:53:41 → attempt 16:53:56 (other account: its token passed
  signature, audience, issuer and issue-time checks, then `provider_mismatch`), 16:54:11 → attempt 16:54:17 and
  16:54:46 → attempt 16:54:52 (T1's account: `reauthentication_failed`). Challenge row afterwards: google, attempts 1,
  not consumed. Read-back at 17:19Z: T1 intact (1 user, 1 Google identity, 7 media rows, 2 offers, no deletion job;
  signed in again at 17:03:41Z).
- Root cause: the deletion took its token through the sign-in path (`obtain()`), whose nonce is fixed for the app
  process (google_sign_in 7.x takes it only in `initialize`; Android 7.2.19 sends it with `GetSignInWithGoogleOption`).
  Asked again for the same account with the same nonce, Google returned the token of the 16:52:44 sign-in; its `iat`
  is more than the 60 s skew before each challenge, so the Worker refused it as designed. The other account had no
  earlier token, so it got a fresh one. Closing the sheet and the wrong account did not cause it: any Google
  reauthentication more than a minute after a Google sign-in in the same app run (within the token's hour) failed.
- Fix (`6174694`, app only): Delete Account calls `GoogleIdTokenSource.reauthenticate()`, which initializes the plugin
  with a nonce of its own for that request, accepts only a token carrying it, and then restores the process nonce
  (sign-in unchanged; a failed re-initialize makes the plugin unusable for the process). Every server check is
  unchanged, so the staging Worker needs no deployment; a new staging APK is required. Agent-run: 38 Google sign-in
  tests (B13–B16 and D7 new) and 24 provider deletion tests pass, analyzer clean.
- Retest (needs the owner's explicit go-ahead, because a passing proof deletes T1 at once): new staging APK; sign out,
  sign in with Google as T1, and in the same app run open Delete Account: close the sheet, try another account, then
  T1's own account; then the read-back and the delayed finalizer check as for T2.
- Retest build (2026-12-03): use this branch after the 03A–03C integration (`docs/CURRENT_CHECKPOINT.md`), never the APK
  now on the Samsung: that one is a UI-branch debug build without 02D code and on the production Worker. Before the
  in-place install the owner signs its account out, because the staging build keeps the app data and would send that
  account's media requests to the staging Worker. More than a minute must pass between the Google sign-in and the
  deletion, as in the failed run; the closed sheet and the wrong account already passed and need no repeat.

**T1 retest — result (checked 2026-12-02 22:36–22:45Z; SELECT, edge and auth logs, R2 gets; nothing changed).** The
owner reports PASS on the Samsung. The server evidence splits that into two results:

1. **Google-only deletion on Android after `6174694`: PASS, on other disposable Google accounts.** Four Google-only
   accounts were deleted through the staging Worker (job bucket `broker-wallet-media-staging`), each with challenge →
   attempt → consume → job → Storage inventory → Auth DELETE 200 → GET 404 → job finalized by the cron (204):

   | Account | Google sign-up | Challenge → consumed | Deleted | Finalized |
   |---|---|---|---|---|
   | `…ae31ab` | 20:32:25 | 20:33:28 → not consumed (attempt 20:34:28); 20:34:36 → 20:34:42 | 20:34:44 | 20:45:55 |
   | `…978d29` | 20:34:47 | 22:15:57 → 22:16:04 | 22:16:05 | 22:30:55 |
   | `…dd371a` | 22:27:41 | 22:27:53 → not consumed (attempt 22:28:00); 22:28:04 → 22:28:11 | 22:28:12 | 22:40:58 |
   | `…927812` | 22:28:37 | 22:29:01 → 22:29:08 | 22:29:09 | 22:40:59 |

   `…ae31ab` is the run that proves the fix: its proof was accepted for a challenge issued 131 s after its Google
   sign-in in the same app run (no other sign-in, and none of the reads of an app start, in between), which is the
   condition that failed before. `…dd371a` and `…927812` were
   inside the 60 s skew and prove nothing about the nonce. The logs do not say why the two first attempts were refused.
   The email account `…a22681` was also deleted (wrong password 400, then correct; 22:26:53, finalized 22:40:56).
   No row of any of these accounts remains (84 uuid columns of the public tables). They had no media: this run proves
   that the finalizer completes, not that it removes R2 objects (T2 proved that).
2. **The original T1 `1f09ab77-ae87-4d70-9d09-fff557369d80`: deleted, but NOT by the app — not a PASS.** It was removed
   at 22:24:28Z by the Supabase Dashboard / Management API (`DELETE /auth/v1/admin/users/…` 200, user agent
   `@supabase-infra/mgmt-api`; the same request for `…978d29`, already deleted by the Worker, returned 404). There was
   no Worker deletion job for T1. T1's last Google sign-in was 17:03:41Z, before the fix.
   - Supabase: clean. Users, identities, sessions, refresh tokens, profile, media rows, Storage objects and job are 0.
   - **Staging R2: not cleaned by the app; cleaned by hand.** T1's 4 ready objects (3 images, 1 video, 5,083,290 bytes)
     were still in `broker-wallet-media-staging` under `profiles/1f09ab77-…/` (no job, so the finalizer would never have
     removed them); its 3 failed uploads never had an object. With the owner's approval exactly these 4 keys were deleted
     with `wrangler r2 object delete` on 2026-12-02 22:50–22:51Z, after checking bucket, prefix, sizes and that no
     database row refers to the prefix. Read-back: all 7 known keys absent. The prefix was not listed.

**New Google account: separate and empty.** `7a8b6460-203f-4686-8a47-c1e4e01b8cba`, created 22:29:19Z, Google only, one
session, one profile, no listing, media, job or challenge; its only public rows are the profile and the session claim
(2 rows). It is not T1's Google account: the hashed email differs from T1's and equals that of `…978d29`, `…dd371a` and
`…927812`, so it is the fresh account of that same Google user after three deletions (the expected behaviour). T1's own
Google account has not signed in since its deletion. The new account is preserved for later tests.

Not verified: the APK installed on the Samsung (the phone was not connected). The local staging APK built from this
branch at 20:16:59Z has sha256 `1ee71a08578d85b9…`, the staging Worker URL, the fresh-nonce code and 03A–03C.
Rule for T3–T6: delete a test account only in the app. A Dashboard deletion leaves its R2 objects behind.

**T3 — email + Google linked, password proof, Samsung (staging): PASS (checked 2026-12-03 19:58–20:06Z; SELECT, edge
and auth logs, R2 gets).** Account `5df43796-5dc4-4e4a-a2b4-1695abce35ab`: email sign-up 19:23:44Z, Google sign-in
19:24:09Z linked to it, profile photo uploaded through the staging Worker 19:24:24–44Z. Deletion 19:48:16–21Z: session
and app-session check, password checked (token 200, check session logged out 204), job 201, Storage inventory,
media quarantined, Auth DELETE 200, GET 404, job `auth_deleted`; app logout 403. Stamped 19:50:55Z, finalized
20:00:55Z (the Worker proved the R2 prefix empty, then removed the job: 204). Read-back: user, identities, profile,
media and offers 0, no job. Both photo keys are absent from `broker-wallet-media-staging` under every allowed
extension. The old password was refused afterwards (400, 19:48:42Z). Google sign-in then created a new, empty account
`378d8dd4-76d1-457e-ae1f-ef6ce17a07ce` (19:48:54Z, Google only, profile only), preserved.

**Dashboard deletions on 2026-12-03 (not the app; for the record):** 10:21:13–27Z four accounts — two unconfirmed
email sign-ups (`…a95a`, `…ea14`), the Google account `…3631` (created 01:14Z) and the account preserved after T1
(`7a8b6460-…1b8cba`); 17:28:30Z the Apple sign-up `f092ad7c-…bab9db` (created 17:24:38Z). No Worker request ever
carried any of their ids, so none had media through the Worker. A Dashboard deletion does not revoke Apple's
authorization: the Apple ID behind `…bab9db` may still list Broker Wallet.

**Apple on a real iPhone: "حذف الحساب غير متاح حاليًا. لم يُحذف أي شيء." — cause found: the build used the production
Worker.** Account `a4530f5f-f0f1-4830-858e-f215fb768ce4` (email sign-up 17:30:41Z, then Google 17:31:27Z and Apple
17:31:49Z linked; Apple + email + Google). It is intact: 1 profile, 1 session, no listing, media, job or challenge;
the only account with its email (a real address, not an Apple relay). It was created during this testing, after T0,
but the owner has not designated it, and whether its Apple ID is the owner's own is not known, so it is not a
disposable identity until the owner says so.
- The app shows this text for `unavailable` only: Worker URL empty, a gateway without provider support, the Worker's
  `verification_unavailable` / `revocation_unavailable`, or **HTTP 404**.
- The staging Worker #34 runs every Apple challenge through `GET /auth/v1/user` and `is_current_app_session` (Worker
  calls, empty user agent) before any Apple check; it did so for T3. From 17:20 to 19:23Z there was no Worker call to
  Supabase at all, and none carried this account's id. So the staging Worker never handled the request, and its two
  Apple refusals (which come after those calls) did not happen. Its gate refuses a request without the key with 403
  `Forbidden`, which the app shows as the "unknown" error, not this text.
- Without `--dart-define=R2_UPLOAD_WORKER_URL`, the app uses `https://media-api.brokerwallet.ae`, the production
  Worker `64a9589b` (2026-10-21). Its code predates `5d15ddb`, where `/account/delete/challenge` first appears; it
  answers any unknown route with 404 `Not found` before any authentication, and the app maps 404 to `unavailable`.
  That is exactly the observed text with no server trace.
- Ruled out: an older app (for this account it would offer the password, and the production Worker would then call
  Supabase), Apple configuration (staging has `APPLE_KEY_ID`, `APPLE_PRIVATE_KEY`, team `XCQ42DUUP5`;
  `APPLE_CLIENT_IDS` = `com.nmodigital.brokerwallet` = the Runner bundle id), nonce and revocation (never reached).
  Not observable: the Worker's own request log (observability is off), so the production 404 is inferred from the
  code and the absence of every staging trace, not read from Cloudflare.
- Layer: build configuration of the iPhone run. No app, Worker or Apple change is needed. Regression test added:
  `test/account/delete_account_provider_test.dart` pins that a missing route (404 `Not found`) reads as
  `deleteAccountErrorUnavailable` and the staging gate (403 `Forbidden`) does not (25/25 pass, analyzer clean).
- Retest on the real iPhone: a debug build started by `flutter run` with the staging Worker and the gate key (below).

**T5-type — Apple + email + Google linked, Apple proof, real iPhone (staging): deletion PASS, cleanup PASS, Apple
revocation server-evidenced but NOT VERIFIED on Apple's side (checked 2026-12-03 20:49–20:55Z; SELECT, edge and auth
logs, R2 gets).** The owner designated and deleted `a4530f5f-f0f1-4830-858e-f215fb768ce4` (the account above) from
the iPhone build run with the staging defines.
- Chain (staging Worker, every call with the Worker's empty user agent): profile photo uploaded 20:40:15–19Z (media
  `…84b05b42`); challenge issued 20:40:29.7 (Apple, nonce); attempt 20:40:36.0, consumed 20:40:37.0; job 201
  20:40:37.4; Storage inventory 20:40:38.8; media quarantined; job `auth_delete_pending`; Auth DELETE 200 20:40:40.0;
  GET 404; job `auth_deleted`; app logout 403; stamped 20:40:55.7; finalized 20:50:55Z (the Worker proved the R2
  prefix empty, then removed the job). Auth log: `user_deleted` 20:40:40Z by the service role, not the Dashboard.
- Supabase: user, identities, sessions, refresh tokens and Storage objects 0; no row in any of the 84 uuid columns of
  the public tables. R2: the photo key is absent from `broker-wallet-media-staging` under every allowed extension.
- Apple revocation: the Worker revokes between the job claim and the Storage inventory (`account_deletion.js` step
  4): token exchange with the one-time code, subject check, then `/auth/revoke`; any failure cancels the job and
  nothing is deleted. Staging #34 runs `4067b36`, identical to this branch for `provider_reauth.js`,
  `account_deletion.js` and `worker.js`. The inventory and the Auth delete did happen, and the job-to-inventory gap was
  1.36 s against 0.42 s for T3's password deletion, room for the two Apple calls. So the server code only continued
  after Apple answered both with success. Apple's own answer is not logged (Worker observability is off), and the
  owner has not yet looked at the Apple ID, so the case stays NOT VERIFIED until Settings > [name] > Sign-In &
  Security > Sign in with Apple no longer lists Broker Wallet, or the next Sign in with Apple shows the first-time
  consent sheet again. The same Apple ID was behind the Apple sign-up deleted from the Dashboard at 17:28:30Z (same
  hashed email), so one revocation covers both.
- New account: `768f5bc0-f8ef-4bf6-b650-91ade7f87ba2`, Google sign-up 20:41:16Z, same email as the deleted account,
  Google identity only, a profile and nothing else (no photo, listing, request, media, job or challenge). Preserved
  then; deleted later (next entry).
- Apple revocation: OWNER-VERIFIED PASS afterwards (the owner's check on the iPhone, reported 2026-12-03).

**Second Apple-linked deletion, not the Google-only case (2026-12-03 21:08Z, real iPhone, staging).** `768f5bc0-…
91ade7f87ba2` got an Apple identity at 21:02:30Z: a Sign in with Apple with the same email linked automatically. An
account with an Apple identity can only be deleted with the Apple proof (`apple_reauthentication_required` otherwise),
so the deletion at 21:08:37Z (challenge 21:08:25, attempt and consume 21:08:33–34, job, inventory, Auth DELETE 200,
GET 404) used Apple and revoked the new Apple authorization again. Finalized 21:20:55Z; no row left. PASS as an
Apple-linked deletion; it does not count as Google-only.

**Google-only deletion on iOS (iOS audience), real iPhone, staging: PASS (checked 2026-12-03 21:40–21:42Z; SELECT,
edge and auth logs).**
- Approved account `67d86fd8-f4cf-42e9-b490-6b9b5e225585` (owner's written approval): Google sign-up 21:09:06Z; the
  auth log shows Google events only until the deletion (logout 21:20:38, Google sign-in 21:21:20), so its only
  identity was Google. Challenge 21:21:32.6; attempt 21:21:43.6, consumed 21:21:43.8 (first proof accepted); job 201;
  Storage inventory; media read (none); Auth DELETE 200 21:21:45.2; GET 404; job `auth_deleted`; app logout 403;
  stamped 21:25:55; finalized 21:35:55Z (204). Read-back: user, identities, sessions, refresh tokens, Storage 0 and no
  row in the 84 uuid columns. It never had media, so R2 holds nothing to check by key; the finalizer proved the prefix
  empty.
- The proof passed every server check the Worker makes for Google: signature against Google's keys, audience in
  `GOOGLE_CLIENT_IDS` (the iPhone's `GIDClientID` is the iOS client `…gm518…`, listed there), issuer, issue time
  after the challenge, and subject equal to the account's own Google identity. The Worker consumes a challenge only
  after the proof is accepted. Its challenge came 12 s after the sign-in, inside the 60 s skew, so it does not show the
  cached-token case.
- **Not covered by the approval:** a second Google-only account, `7824eff8-6c48-412e-a8e2-fcee23a620da`, was created
  at 21:25:58Z with the Google email used before in the Apple-linked tests (the account in the owner's screenshots),
  then deleted from the iPhone at 21:27:52Z by the same chain (challenge 21:27:25.2, attempt and consume
  21:27:50.8–51.0, Auth DELETE 200, GET 404), finalized 21:40:55Z; no row left. Its challenge came 87 s after its Google
  sign-in with no sign-in in between, and the first proof was accepted: the iOS run of the case that failed on Android
  before `6174694`.

**T4 — Apple-only, real iPhone, staging: deletion PASS, cleanup PASS, Apple revocation OWNER-VERIFIED PASS (checked
2026-12-03 21:55–22:07Z; SELECT, edge and auth logs, R2 gets; revocation reported by the owner afterwards).**
- Account `ef570e98-bf46-4302-b2e0-3b4c6ecd2d80`: Apple sign-up 21:51:52Z (Apple shared the real email, not a relay);
  the auth log has no other event for it until the deletion, and no account held that email then, so its only
  identity was Apple (no email, Google or phone).
- Chain (staging Worker): profile photo uploaded 21:52:44–50 (media `…7b00d2`); challenge 21:52:57.7 (Apple, nonce);
  attempt 21:53:04.1, consumed 21:53:04.9 (first proof accepted: Apple's signature, audience, issuer, issue time,
  challenge nonce and the account's own Apple subject); job 201 21:53:05.1; Storage inventory 21:53:06.5; media
  quarantined; Auth DELETE 200 21:53:07.5; GET 404; job `auth_deleted`; app release and logout 403; stamped 21:55:55;
  finalized 22:05:55Z (204).
- Read-back: user, identities, sessions, refresh tokens and Storage objects 0; no row in the 84 uuid columns. R2: the
  photo key is absent under every allowed extension; the finalizer proved the prefix empty.
- Apple revocation: same server evidence as the Apple-linked case (revocation sits between the job claim and the
  inventory, and any failure stops the deletion). Its sign-in at 21:51 created a new authorization for that Apple ID,
  so the owner's earlier check did not cover it. The owner then checked the iPhone: the Apple ID's Sign in with Apple
  list no longer shows Broker Wallet (reported 2026-12-03). OWNER-VERIFIED PASS (owner-reported; no Apple-side log).
- Unrelated activity in the same minutes, not part of the deletion: an existing account (`…ea51ef33`) asked for a
  password reset (21:50:44Z), opened the link in an Android browser and signed in with its password from an Android
  app at 21:53:05Z (app user agent; the Worker's calls carry none).

**T6 — phone-only sign-up, Samsung (staging APK `1ee71a08…`, Dart byte-identical to `89c7ab9`): sign-up PASS, but the
name typed at sign-up was NOT saved; fixed in the app (checked 2026-12-03 ~23:00Z; SELECT, edge and auth logs, R2 gets).**
- Preflight (read-only): the installed APK was the local `app-debug.apk`, compiled with `PHONE_AUTH_ENABLED=true`, the
  staging Worker URL and the gate key. The number was the allowlisted `…42` (free since the Dashboard deletion of
  `…598b52`), not a second number, so no allowlist or hosted change was needed.
- Account `5c41d91f-5e90-4bd2-9395-56cdebf09ab0`: created 22:49:15Z, WhatsApp code verified 22:49:26Z, phone identity
  only (no email), one session and one app session; profile photo uploaded through the staging Worker (row in
  `broker-wallet-media-staging`, `ready`; the R2 object present with the recorded size).
- Defect 1, the sign-up name was never saved: the profile trigger creates the row with an empty name; publishing the
  session moves the router to Home and closes the code screen while `verifyCode` is still running, and the view model
  returned at `if (_disposed)` before saving the name. Edge logs: no name write after the verify; the name was saved
  later from Edit Profile (22:50:16Z). This is FU-02C-SIGNUP-ACCEPTANCE, now seen on a device.
- Defect 2, Home showed the full phone number as the name: the display-name fallbacks of `AuthViewModel` and
  `ProfileViewModel` ended with the phone number.
- Fixes (app only; no server, Worker or hosted change):
  - `a8e8113`: a phone number is never a display name (it stays on the Profile identity line). With no name the header
    shows a localized generic greeting (`greetingNoName`: "Hi there" / «أهلاً بك»); e-mail accounts keep their e-mail
    fallback. `test/profile/display_name_never_phone_test.dart` (9 tests).
  - `a1299ef`: when the code screen has closed after a successful verify of a NEW account, the name is still saved in
    the background with the same guards (only after access is granted, only for the same account, never over an
    existing name; a failure is silent and the session is unaffected); a login sends no name. Tests B10a–B10e in
    `test/auth/phone_sign_in_test.dart`; B10a fails on the old code exactly as on the device.
  - LOCAL_TESTED (agent-run): 11 focused test files, 198 tests PASS; analyzer clean on the changed files.

**T6 — phone-only deletion, Samsung (staging, owner-approved for `5c41d91f-…56cdebf09ab0`): PASS (checked 2026-12-03
after the finalizer; SELECT, edge logs, R2 gets).** The deletion code was unchanged, so the installed APK was used.
- Chain (staging Worker): challenge 23:16:37.9; Worker `POST /auth/v1/otp` 23:16:38.3, a fresh code (the WhatsApp hook
  accepted it 23:16:40.3); Worker `/auth/v1/verify` 200 23:16:49.5; challenge consumed 23:16:49.9; job 201; Storage
  inventory; photo quarantined; Auth DELETE 200 23:16:51.8; GET 404; job `auth_deleted`; stamped 23:20:55.8; finalized
  23:30:55Z (204). Every call came from the Worker, none from the Dashboard.
- Read-back: user, phone identity, sessions, refresh tokens and Storage objects 0; no row in the 84 uuid columns; no
  deletion job; 0 phone users. R2: the photo key `…bed12e07` is absent from `broker-wallet-media-staging` under every
  allowed extension.

**T6b — phone sign-up with the fixes, Samsung (2026-12-03 23:51–23:55Z): PASS (device: owner; hosted: SELECT and edge
logs).**
- APK built by the owner with the unchanged script from `a1299ef`: `app-debug.apk` sha256 `24c20b30a87bf194…`. Checked
  read-only before the install: the 545 embedded app libraries are byte-identical to `a1299ef` (against `89c7ab9`
  exactly the four fixed files differ); both ARB files equal `a1299ef` and carry `greetingNoName`;
  `PHONE_AUTH_ENABLED` true, staging Worker URL, gate key present (not printed); same package, version, manifest and
  debug certificate `6dcf852d…` as the installed `1ee71a08…`; only the kernel and the two ARB files differ.
- Install (owner-approved): hash-gated `adb -s R5CY10YYLSM install -r --user 0` → Success at 23:51:51Z. The phone's
  `base.apk` is `24c20b30…`; the user 0 data inodes, the Dual App copy's data (user 95) and the first-install time are
  unchanged (in-place update, no data lost).
- Sign-up: account `50ec7697-28cc-4fba-b103-a46b8f4c52a1` (created 23:54:42Z, phone identity only, no email, one session
  and one app session). The owner saw the typed name in the Home greeting at once. Edge logs, all from the app:
  `/auth/v1/otp` 23:54:41.9 → WhatsApp hook claim and finish 23:54:43.2 / 45.2 → `/auth/v1/verify` 200 23:54:52.5 →
  app-session claim 23:54:53.0 → `PATCH profiles?id=eq.<id>&select=name` 200 at 23:54:54.4 (the sign-up name save, 2.0 s
  after the verify) → profile reads. The profile's last update equals that PATCH (name of 4 characters, no digits); no
  Edit Profile write.
- `50ec7697-…a46b8f4c52a1` is **preserved** (owner decision); it is deleted only through the app, with approval.
- FU-02C-SIGNUP-ACCEPTANCE (a new phone account on a real device): PASS on Android. Phone sign-up on iOS was not run
  (the iPhone acceptance build has no phone define).

**Staging acceptance: COMPLETE (2026-12-04).**

| Case | Device | Account (deleted unless noted) | Proof | Result |
|---|---|---|---|---|
| Email-only (T2) | Samsung | `…7553781612c4` | password; a wrong one refused, nothing deleted | PASS |
| Google-only, Android | Samsung | `…ae31ab`, `…978d29`, `…dd371a`, `…927812` | Google ID token, fresh nonce (`6174694`) | PASS |
| Google-only, iOS | real iPhone | `…6b9b5e225585`; also `…fcee23a620da` | Google ID token, iOS audience | PASS |
| Email + Google (T3) | Samsung | `…1695abce35ab` | password | PASS |
| Apple-linked | real iPhone | `…f215fb768ce4`, `…91ade7f87ba2` | Apple ID token and challenge nonce | PASS; revocation OWNER-VERIFIED |
| Apple-only (T4) | real iPhone | `…3b4c6ecd2d80` | Apple ID token and challenge nonce | PASS; revocation OWNER-VERIFIED |
| Phone-only (T6) | Samsung | `…56cdebf09ab0` | fresh WhatsApp code | PASS |
| Phone sign-up and name (T6b) | Samsung | `…a46b8f4c52a1` (kept) | — | PASS (device and edge logs) |

Every deletion ran the Worker-only chain (challenge, proof, job, Storage inventory, media quarantine, Auth DELETE, GET
404), and each read back as Supabase 0, its R2 keys absent or prefix proven empty, and the job removed by the finalizer.
Not covered, by design: partial-failure paths on hosted systems (tests and mutations only), Supabase Storage objects
(none exist), an independent per-key R2 check for T2, phone sign-up on iOS, deletion from the web (FU-02D-WEB). This is
staging acceptance against the shared Supabase project and the staging Worker and bucket; production is section 8e.

## 8c. Production handoff (prepared; NOT deployed)

The H5 preflight of 2026-12-04 (section 8f) re-read production and replaces the order below with H5-S (Version URLs
off), the secrets, `versions upload`, a 0 % deployment probed with a version override, then `versions deploy`, and the
rollback target with the last H5a version. The rest still applies.

- **Release artifact:** the Worker folder of the release commit, exported with `git -c core.autocrlf=false archive`
  (the H4 recipe). The Worker sources are unchanged since `5d1a386` (later commits change the app, tools and docs), so
  the artifact equals staging #34 (`24af491a`, etag `f48a251c…`); check the export's hashes against `4067b36` and the
  focused gate (87/87) before deploying.
- **Configuration:** production `[vars]` already carry `GOOGLE_CLIENT_IDS`, `APPLE_CLIENT_IDS`, `APPLE_TEAM_ID`
  (deployed with the code). Secrets: `APPLE_KEY_ID` (`AL36ARTQ52`) and `APPLE_PRIVATE_KEY` through
  `set_apple_revocation_secrets.ps1 -Environment production -ConfirmProduction` (creates two production versions of the
  CURRENT code, which ignores them). Existing production secrets stay. Migration `20261202120000` is already applied.
- **Order:** (1) production secrets; (2) export, gate, `wrangler@4.151.3 deploy --dry-run`; (3)
  `wrangler@4.151.3 deploy --tag 02d-h5-<sha> --message "Task 02D Delete Account H5 from <sha>"` from the export
  (production, no `--env`); (4) smoke; each step only with the owner's approval of H5.
- **Smoke (non-destructive):** `OPTIONS /account/delete` 204; `POST /account/delete` without a session 401
  `session_expired`; `POST /account/delete/challenge` without a session 401 `session_expired` (404 before: proves the
  new code); `POST /authorize` without a session 401; `deployments status` / `versions view` (bucket
  `broker-wallet-media`, the three new vars, secret names incl. `APPLE_*`, etag equal to staging #34); the owner opens
  the app once (profile image and listings load).
- **Rollback:** `wrangler rollback 64a9589b-718b-4419-8594-cb6fef01c021 --name r2-profile-upload`. Limits: deletions
  and Apple revocations already done cannot be undone; the old code refuses Google, Apple and phone deletions again;
  the migration and the Apple secrets stay (inert for the old code; delete the secrets separately if wanted); deletion
  jobs are compatible with the old finalizer.
- **Remaining release blockers:** the staging acceptance of section 8b is COMPLETE (section 8d); what remains is
  section 8e.

## 8e. Remaining production work (2026-12-04; each step only with the owner's approval of that exact step)

1. **H5, production Worker:** the production Apple secrets, then the export, gate, dry run, deployment and
   non-destructive smoke of section 8c. Until then the production Worker `64a9589b` answers 404 for the challenge route
   and the app shows "unavailable"; nothing is deleted. **DONE 2026-12-06:** H5a to H5e, results in section 8f; H5e
   PASS.
2. **Production acceptance:** after H5, with a build that does not carry the staging defines (so it uses the production
   Worker and `broker-wallet-media`): designated disposable accounts deleted through the app, with the same read-back,
   R2 and finalizer checks. Which sign-in methods to repeat is the owner's decision. **PENDING (2026-12-06):** needs
   the owner's separate approval and a production-configured build of the 02D branch. The `7e29963` APK now on the
   Samsung calls production but does not carry the 02D Delete Account app code.
3. **Staging clean-up and key rotation:** the staging APK holds the gate key in its kernel. Replace it on the Samsung
   with a normal build (in place: `adb install -r --user 0`, data kept; the Dual App copy, user 95, shares the code) or
   uninstall it (that wipes the app's data); `flutter clean` (removes `build/` and `.dart_tool/`, both hold the key);
   delete the Mac's `~/bw-02d-acceptance` clone and any define file left there; delete scratch copies of staging APKs;
   then rotate `STAGING_TEST_KEY` on `r2-profile-upload-staging` (staging secret update). Progress 2026-12-06: on the
   Samsung the staging APK was replaced in place by the production-configured `7e29963` APK (users 0 and 95, data
   kept; section 8f item 5). The rest of this item is open.
4. **Legacy clean-up:** the probably orphaned production R2 prefix `profiles/79790252-18cf-47b5-a098-d7ec83ef0b91/` in
   `broker-wallet-media` (the Dashboard-deleted `…ef0b91`, section 8d), deleted only after the checks used for T1's
   staging leftovers; the test accounts kept on the shared project (`50ec7697-…a46b8f4c52a1` and any other marked
   preserved in section 8d), deleted only through the app; FU-02D-STORAGE-KEY (section 9).
5. **Release path:** app builds that contain the 02D client (installed older builds show the password step and are
   refused safely); the store gates of `docs/CURRENT_CHECKPOINT.md`. Phone authentication's own release blockers stay
   with task 02C (`docs/PHONE_AUTH_WHATSAPP.md` section 8). The 02D commits are in `development/broker-wallet-unified`
   since merge `daee86d` (2026-12-04, on origin; section 8f).

## 8f. H5 preflight (2026-12-04, read-only; nothing deployed, set or written)

Owner-authorized read-only inspection of Git, Cloudflare, Supabase and configuration before H5. No deployment,
secret, migration, account, build, install, merge or push. Hosted side effects: the Supabase CLI's ephemeral login
role (one `secrets list`) and wrangler's refresh of its own login file.

**Git (`git ls-remote`, no fetch).** origin `development/broker-wallet-unified` = `daee86d` (merge of
`feature/auth-account-security` `e8d11af` into `59609a4`); origin `feature/auth-account-security` = `e8d11af`. The
Worker's runtime files (`worker.js`, `account_deletion.js`, `active_session.js`, `phone_verification.js`,
`provider_reauth.js`, `staging_gate.js`, `toolkit_content.js`, `toolkit_documents.js`, `wrangler.toml`,
`package.json`, `package-lock.json`) at `daee86d` are blob-identical to `4067b36`, the source of staging #34; only
two `staging-acceptance/` scripts differ in that folder.

**Cloudflare** (wrangler 4.151.3 from the npx cache, the owner's login, account Nmo Digital
`cb2f5eeef339651f8c7d94dd04866726`). Every Workers and R2 API request was a GET; the only other requests were the
two GraphQL analytics queries of `r2 bucket info` (audited from the debug log).

| | Production `r2-profile-upload` | Staging `r2-profile-upload-staging` |
|---|---|---|
| Active | #11 `64a9589b-718b-4419-8594-cb6fef01c021`, 100 %, deployed 2026-10-21T19:26:17Z, tag `toolkit2-f45173f3` | #34 `24af491a-d5ac-4853-b8e2-2bdf2b900899`, 100 %, deployed 2026-12-02T11:27:14Z, tag `02d-h4-4067b36` |
| Script etag | `fe4284fd…` | `f48a251c…` |
| Served module | `worker.js` sha256 `f45173f3…`, 224,940 bytes (the C3.4 bundle) | `worker.js` sha256 `31bce849…`, 280,259 bytes |
| Sources in the served source map | equal commit **`75b3894`** for all six modules | equal **`daee86d`** for all eight modules |
| Bucket | `broker-wallet-media` | `broker-wallet-media-staging` |
| Plain vars | 9, each equal to `wrangler.toml` `[vars]`; `GOOGLE_CLIENT_IDS`, `APPLE_CLIENT_IDS`, `APPLE_TEAM_ID` absent (they come with the code) | 12, each equal to `[env.staging.vars]` |
| Secret names | `R2_ACCESS_KEY_ID`, `R2_SECRET_ACCESS_KEY`, `SUPABASE_SECRET_KEY` (no `APPLE_*`, no `STAGING_TEST_KEY`) | those three + `APPLE_KEY_ID`, `APPLE_PRIVATE_KEY`, `STAGING_TEST_KEY` |
| Routes, triggers | custom domain `media-api.brokerwallet.ae` (zone `brokerwallet.ae`; set outside `wrangler.toml`), cron `*/5 * * * *`, `workers_dev` false, `preview_urls` true | no route, cron `*/5 * * * *`, `workers_dev` true, `preview_urls` false |

- Sources: `wrangler init --from-dash <script> --no-delegate-c3` in empty scratch folders (GET requests only; no npm or
  create-cloudflare run), then each `sourcesContent` entry of the served source map compared with the Git blob (CRLF
  normalized). Last-deployed-from is `wrangler` on both scripts, so a deploy shows no dashboard-difference prompt.
- R2: both buckets have r2.dev public access disabled and no custom domain. `r2 bucket info` reports 0 objects for the
  production bucket; that figure is the newest storage-analytics sample of the last 24 hours (wrangler prints 0 when
  there is none), not a listing: 75 `ready` media rows name the production bucket.

**Code delta, production → `daee86d`** (`git diff 75b3894 daee86d`, runtime files; +1,775 / −28 in 6 files):
`account_deletion.js` (02D reauthentication, Apple revocation, Storage cleanup), `provider_reauth.js` (new),
`phone_verification.js` (new, Model X), `worker.js` (`POST /account/delete/challenge`, the four Model X phone routes,
subscription checks on media authorize/remove), `toolkit_documents.js` (quota error mapping), `wrangler.toml` (the three
vars). Inert on production: the subscription check returns at once unless `SUBSCRIPTION_ENFORCEMENT` is `"on"` (not
set, not in `wrangler.toml`); the `PBQ` error codes exist only in the unapplied migration `20261123100000` (no hosted
function contains them); the phone routes authenticate the caller, then answer 503 `verification_unavailable` (no
provider). Installed older app builds send `{ password }`, which takes the password proof as today; Google-only,
Apple and phone accounts are refused before anything is deleted. One intended change: an email account with a linked
Apple identity now needs the Apple proof (`apple_reauthentication_required`); the old code accepted its password.

**Supabase** (SELECT only through the Supabase MCP SQL tool; function and secret NAMES only):
- Migration history 23 rows, latest `20261202120000` (once); `account_reauth_challenges` present with 0 rows; the four
  02D functions present, EXECUTE for `service_role` only.
- `account_deletion_jobs`: 0 rows, so neither finalizer has work in flight. `storage.objects`: 0.
- Accounts: 8 users, 8 profiles; identities email 7, Google 2, phone 1; 0 accounts with an Apple identity; 1 phone
  account (the T6b account `…a46b8f4c52a1`, kept).
- `media_objects`: production bucket 75 `ready` + 3 `deleted`; staging bucket 32 `ready` + 38 `deleted` + 1
  `pending_upload`; 0 production `ready` rows without an account; 0 rows under `…ef0b91`'s prefix (its R2 objects stay
  unverified: no read-only tool here lists R2 objects).
- Mixed buckets: `…c2d6e7` (owner) has media rows in both buckets, so every Worker refuses to delete it
  (`media_cleanup_failed`, before anything is deleted; the old code has the same rule); `…e2e5ff` has staging rows only,
  so the production Worker refuses it; `…51ef33` and `…d8a82d` have production rows only.
- Phone deletion configuration (shared project, the same one staging acceptance used): `send-whatsapp-otp` version 3
  ACTIVE; function secret names `SEND_SMS_HOOK_SECRETS` and ten `WHATSAPP_*` names, `WHATSAPP_OTP_DESTINATION_ALLOWLIST`
  included, present.

**Provider configuration for production:** Apple needs the secrets `APPLE_KEY_ID` and `APPLE_PRIVATE_KEY` (missing);
the key file `AuthKey_AL36ARTQ52.p8` is still in the owner's Downloads folder (presence checked, not read). Google needs
no secret, only `GOOGLE_CLIENT_IDS`, which arrives with the code. Phone needs nothing on the Worker beyond its existing
Supabase secret.

**Credential-free baseline on `https://media-api.brokerwallet.ae`** (for the H5 smoke):

| Request | Now (`64a9589b`) | Expected after H5 |
|---|---|---|
| `OPTIONS /account/delete` | 204 | 204 |
| `POST /account/delete` | 401 `session_expired` | 401 `session_expired` |
| `POST /account/delete/challenge` | 404 `Not found` | 401 `session_expired` |
| `POST /account/contact-phone/start` | 404 `Not found` | 401 `session_expired` (checked before the 503) |
| `GET /profile-image-url` | 401 | 401 |
| `GET /toolkit-documents` | 401 | 401 |
| `POST /authorize` | 401 | 401 |
| `GET /no-such-route` | 404 | 404 |

**Preview URLs (finding, FU-02D-PREVIEW-URLS).** With `preview_urls = true`, the preview URL of production version
#6 `6387e2c0` (2026-09-28, before Single Active Device) still answers from the Worker (401 on `/profile-image-url`,
credential-free), with the production bindings and secrets. After H5 an older version reached that way would skip 02D's
rules (for example delete an Apple-linked email account with its password, without Apple revocation). Version ids are
not published. Cloudflare now calls these Version URLs ("previously called preview URLs"): public once enabled, they
run one uploaded version against the Worker's production resources. They are turned off first, as step H5-S below.

**Deployment method.** Neither `wrangler deploy` nor `versions upload` / `versions deploy` touches the dashboard custom
domain (wrangler 4.151.3 writes routes and custom domains only when the configuration lists them). `wrangler deploy`
and `wrangler triggers deploy` also write the Version URL setting from `preview_urls`, which is `true` in
`daee86d`'s `wrangler.toml`: with that file they would turn Version URLs back on, so neither is used for production
until `wrangler.toml` says `false` (FU-02D-PREVIEW-URLS). `versions upload` only reads the setting (to print a URL) and
`versions deploy` does not touch it. Recommended: `versions upload` (one write, no traffic) → a deployment that gives
the new version 0 % → probes that reach it with a version override → `versions deploy` at 100 %.

**Version overrides (Cloudflare documentation, read 2026-12-04).** Header
`Cloudflare-Workers-Version-Overrides: r2-profile-upload="<version id>"` (a Dictionary Structured Header: Worker
name = version id). It applies only if that version is in the current deployment, "even those set to serve 0% of
traffic"; the documented smoke test is the new version at 0 % beside the old one at 100 %. A malformed or inapplicable
override is ignored and the request quietly takes the normal split, so every probe must prove which code answered:
`POST /account/delete/challenge` is 404 on the old code and 401 `session_expired` on the new. Anyone may send the
header, but it can reach only the two versions of the current deployment (the live one and the one about to go live),
never an older version.

**H5 plan, each step only with the owner's approval of that exact step:**
0. **H5-S, Version URLs off for production (before H5a; DONE 2026-12-04, result at the end of this item).** The setting is the Worker's
   script-level subdomain flag `previews_enabled` (`POST /accounts/<acct>/workers/scripts/r2-profile-upload/subdomain`
   with `{"enabled": false, "previews_enabled": false}`; `enabled` is the workers.dev route, already off). It is not
   part of a version: wrangler writes it in a call of its own, apart from uploads and deployments.
   - **Operation (agent-run through the guard, after approval):** in an empty scratch folder outside the repository, a
     three-line `wrangler.toml` (`name = "r2-profile-upload"`, `workers_dev = false`, `preview_urls = false`; no
     `[triggers]`, routes, bindings or code), then `wrangler@4.151.3 triggers deploy --config <that file>` with
     `CLOUDFLARE_ACCOUNT_ID` set and the debug log in the scratch folder. Read in wrangler 4.151.3: with no
     `[triggers]` the cron is not sent (crons stay `undefined`, so no `PUT …/schedules`); with no routes or domains
     nothing is published for them; no queues or workflows; the only write is `POST …/subdomain`. The guard fixes the
     argv, strips token variables and afterwards requires exactly one non-GET request, that POST, on
     `r2-profile-upload` only. wrangler labels `triggers deploy` experimental; its `--dry-run` with the same file and an
     invalid token passed on 2026-12-04 (config parsed, zero API requests). Fallback with the same effect (owner-run):
     Cloudflare dashboard, Workers & Pages → `r2-profile-upload` → Settings → Domains & Routes → Version URLs →
     Disable; afterwards check that last deployed from is still `wrangler` (a `dash` value would make a later
     `versions upload --strict` stop on the configuration difference, safely).
   - **Unchanged:** the custom domain `media-api.brokerwallet.ae` (its own `previews_enabled` is already false), the
     cron `*/5 * * * *`, deployment `ca5b6a68` with version `64a9589b` at 100 %, the 10 versions, the three secrets,
     every binding, and the app (it calls only `media-api.brokerwallet.ae`; nothing in the app or the repository's
     scripts calls a production Version URL).
   - **Effect:** expected at once for every version, with no new version or deployment; Cloudflare's documentation
     says only that disabling "disables routing to Version URLs and aliased Version URLs", so the verification below
     is the proof.
   - **Verification (read-only):** `init --from-dash r2-profile-upload --no-delegate-c3` in a new empty folder shows
     `preview_urls` false, `workers_dev` false, the custom domain and the cron; `deployments status` still `ca5b6a68` /
     `64a9589b` 100 %; `versions list` still 10; `versions view 64a9589b` etag `fe4284fd…` and last deployed from
     `wrangler`; secret names unchanged; credential-free GET `/profile-image-url` on the Version URLs of `64a9589b` and
     `6387e2c0` no longer answers from the Worker (it was 401 JSON); the custom-domain baseline table unchanged; the
     debug log shows the one POST.
   - **Rollback:** the same command with `preview_urls = true` (or the dashboard's Enable): one write, no version or
     deployment.
   - **H5-S result (2026-12-04, owner-approved "Approve H5-S"): DONE, Version URLs off.**
     - Before (01:47:20Z, read-only, 12 GET requests): deployment `ca5b6a68` with `64a9589b` at 100 %, 10 versions
       (latest #11 `64a9589b`), etag `fe4284fd…`, last deployed from `wrangler`, 13 bindings, secret names
       `R2_ACCESS_KEY_ID`, `R2_SECRET_ACCESS_KEY`, `SUPABASE_SECRET_KEY`, `workers_dev` false, `preview_urls` true,
       custom domain `media-api.brokerwallet.ae` (enabled, its previews off), cron `*/5 * * * *`.
     - Run once (01:48:15Z–01:48:23Z): `wrangler@4.151.3 triggers deploy --config <scratch three-line file>` through the
       guard, exit 0, "No targets deployed for r2-profile-upload". Requests: `GET …/workers/workers/r2-profile-upload`
       and `POST …/workers/scripts/r2-profile-upload/subdomain`, nothing else. GUARD PASS.
     - After (01:48:34Z, same read-only snapshot): only `preview_urls` changed, true → false. Deployment, version count
       and latest version, etag, last deployed from `wrangler`, bindings, secret names, `workers_dev`, the custom domain
       and the cron are identical. No new version and no new deployment, so the setting took effect without one.
     - Probes (01:49Z, credential-free): the Version URLs of `64a9589b` and `6387e2c0` now answer 404 `error code:
       1042` from Cloudflare's edge (text/plain) instead of the Worker's 401 JSON; every row of the custom-domain
       baseline table is unchanged (production still serves `64a9589b`).
     - Not touched: code, secrets, routes, cron, R2, Supabase, accounts, Git. The repository's `wrangler.toml` still says
       `preview_urls = true` (FU-02D-PREVIEW-URLS, repository part).
1. **H5a, production Apple secrets (owner-run; the script asks for the Worker name; DONE 2026-12-04, result at the end
   of this item):** from
   `cloudflare/workers/r2-profile-upload`,
   `pwsh -File staging-bootstrap/set_apple_revocation_secrets.ps1 -KeyPath "<path>\AuthKey_AL36ARTQ52.p8" -Environment production -ConfirmProduction`.
   Each `wrangler secret put` is one `PUT …/scripts/r2-profile-upload/secrets`; Cloudflare then creates and deploys a
   version of the CURRENT (`75b3894`) code with the secret, so two versions, no new code. It touches no route, cron or
   Version URL setting. If a newer version were uploaded but not deployed, wrangler 4.151.3 refuses ("the latest
   version of your Worker isn't currently deployed") instead of deploying it, so H5a must run before H5c. Check: five
   secret names, script etag still `fe4284fd…`, baseline probes unchanged. Record the last new version id: it is the
   rollback target for H5c and H5d.
   - **H5a result (2026-12-04, owner-approved "Approve H5a"): DONE, production has the two Apple secrets.**
     - Before (read-only snapshot, 12 GET requests): deployment `ca5b6a68` with `64a9589b` at 100 %, latest version #11
       `64a9589b`, etag `fe4284fd…`, last deployed from `wrangler`, 13 bindings, secret names `R2_ACCESS_KEY_ID`,
       `R2_SECRET_ACCESS_KEY`, `SUPABASE_SECRET_KEY`, `workers_dev` false, `preview_urls` false, custom domain
       `media-api.brokerwallet.ae` (enabled, its previews off), cron `*/5 * * * *`; the baseline table as recorded above;
       the Version URLs of `64a9589b` and `6387e2c0` answer 404 `error code: 1042`.
     - Run: the owner started the script in a Terminal tab (pwsh 7.7.0, `CLOUDFLARE_ACCOUNT_ID` set to the Nmo Digital
       account so wrangler could not prompt for or pick another account) and typed `r2-profile-upload` at its prompt.
       Key check offline 9/9 PASS (key ID `AL36ARTQ52`, team `XCQ42DUUP5`, client `com.nmodigital.brokerwallet`; the
       key was never printed or copied); "Success! Uploaded secret APPLE_KEY_ID" and "Success! Uploaded secret
       APPLE_PRIVATE_KEY" on `r2-profile-upload` (wrangler 4.151.3 warned that no `--env` was given: expected, the
       script targets the top-level production environment on purpose); the script's own read-back listed the five
       names.
     - New versions and deployments (both `source=wrangler`, no message, no tag): #12
       `56119649-82e9-47ab-8fd2-188aafb14f12` (10:11:48Z, deployment `c7a82091` at 100 %, 14 bindings: `APPLE_KEY_ID`
       added) and #13 `b6389479-c397-4ead-bb44-8721be7eeefd` (10:11:55Z, deployment `fcd1645a` at 100 %, 15 bindings:
       `APPLE_PRIVATE_KEY` added). Both carry etag `fe4284fd…`: the same `75b3894` code, no new code.
     - After (same read-only snapshot, 12 GET requests, 0 writes): deployment `fcd1645a` with `b6389479` at 100 %; secret
       names `APPLE_KEY_ID`, `APPLE_PRIVATE_KEY`, `R2_ACCESS_KEY_ID`, `R2_SECRET_ACCESS_KEY`, `SUPABASE_SECRET_KEY`; the
       other 13 bindings (bucket `broker-wallet-media`), etag, last deployed from `wrangler`, `workers_dev` false,
       `preview_urls` false, the custom domain and the cron identical. Every row of the custom-domain baseline table is
       byte-identical to before (`POST /account/delete/challenge` still 404: the old code serves). The Version URLs of
       `56119649` and `b6389479` answer 404 `error code: 1042`, like the older ones.
     - The running code (`75b3894`) reads no `APPLE_*` binding (`git grep` of its Worker folder), so the secrets are inert
       until H5d.
     - **`<last H5a version>` = `b6389479-c397-4ead-bb44-8721be7eeefd`** (#13): the rollback target for H5c and H5d.
     - Not touched: code, vars, routes, cron, Version URL setting, R2, Supabase, accounts, Git.
2. **H5b, artifact and gate (local; DONE 2026-12-04, result at the end of this item):**
   `git -c core.autocrlf=false archive daee86d` of the Worker folder into a scratch
   folder, blobs checked against `4067b36`, the local `node_modules` (`aws4fetch` 1.0.20, the lock file's version)
   copied in; `account_deletion` + `apple_key_check` tests (87/87); `wrangler@4.151.3 versions upload --dry-run
   --outfile` with an invalid token (zero API requests); compare the module with staging's served module (bytes, or
   bytes without the esbuild path comments, as in C3.4).
   - **H5b result (2026-12-04 ~10:25Z, owner-approved "H5b — Production Worker Package Verification"): READY. Nothing
     uploaded, deployed or set; Git untouched (HEAD `fa92864`, clean, five stashes).**
     - Source: origin `development/broker-wallet-unified` = `daee86d` (`git ls-remote`). The Worker folder's tree at
       `daee86d` is `1d10f6c` (same as `e8d11af` and HEAD); against `4067b36` (staging's build) it differs only by two
       acceptance helpers outside the bundle (`build_android_staging_acceptance_apk.ps1`, `delete_account_smoke.ps1`).
       Export: `git -c core.autocrlf=false archive --format=tar daee86d cloudflare/workers/r2-profile-upload`, tar
       sha256 `2b6039f182b6ebe2ac70516cde3edf5b3a71f8f86795eab2f38545f3af88904d` (1,515,520 B); all 66 files equal
       their blobs (`git hash-object --no-filters`); text files LF only.
     - Staging re-read (GET only, 10 requests): deployment `febd17c0` with `24af491a` at 100 %, etag `f48a251c…`,
       handlers `fetch` + `scheduled`, compatibility `2024-11-01` + `nodejs_compat`; its served source map's eight own
       modules are byte-equal to the artifact's.
     - `node_modules`: the local `aws4fetch` 1.0.20 (lock file version and integrity) copied in; its
       `dist/aws4fetch.esm.mjs` (`3049cd99…`) equals the copy staging serves.
     - Tests, once, in the artifact (Node 24.19.0): `node --test test/account_deletion.test.mjs
       test/apple_key_check.test.mjs` **87 pass, 0 fail** (the Apple key test makes its own throwaway key and stubs the
       network). The other test files were not run (not in the plan).
     - Config: the artifact's `wrangler.toml` line 6 changed from `preview_urls = true` to `preview_urls = false`
       (sha256 `9e5b3b38…` → `05bc7e28…`), the only difference from `daee86d`; the repository is unchanged
       (FU-02D-PREVIEW-URLS, repository part, still open).
     - Dry-run: `wrangler@4.151.3 versions upload --env= --dry-run --strict --outdir <scratch> --tag 02d-h5-daee86d
       --message "Task 02D Delete Account H5 from daee86d (staging 24af491a)"` from the artifact, with an invalid API
       token, the proxy pointed at a closed local port and `CI=true`: exit 0, **0 Cloudflare API requests**, Total Upload
       273.69 KiB / gzip 54.98 KiB. Bundle `worker.js` 280,259 B, sha256
       `31bce849d30b94aab27eecfc3da11dc50460991bb177128067f2fa90a7d74d85`: **byte-identical to the module staging serves**.
       Its source map (`683dee82…`) differs from staging's only in the `sources` path strings, `sourceRoot` and `file`;
       `sourcesContent`, `mappings` and `names` are equal. Bindings printed: `MEDIA_BUCKET` → `broker-wallet-media` and
       12 vars.
     - Production config (GET only, 2 requests) against version `b6389479`: the nine existing vars equal by digest
       (`ALLOWED_ORIGIN`, `OFFER_MEDIA_SWEEP_MODE`, `OWNER_MEDIA_SWEEP_MODE`, `R2_BUCKET_NAME`, `R2_S3_ENDPOINT`,
       `SUPABASE_PUBLISHABLE_KEY`, `SUPABASE_URL`, `TOOLKIT_DOCUMENTS_ENABLED`, `TOOLKIT_DOCUMENT_SWEEP_MODE`); new:
       `GOOGLE_CLIENT_IDS`, `APPLE_CLIENT_IDS`, `APPLE_TEAM_ID`; none removed. Secrets (version and script):
       `APPLE_KEY_ID`, `APPLE_PRIVATE_KEY`, `R2_ACCESS_KEY_ID`, `R2_SECRET_ACCESS_KEY`, `SUPABASE_SECRET_KEY`; the three
       `[secrets] required` names are present; no var shares a name with a secret. Every `env.NAME` the code reads is a
       var, a secret or the bucket, except two optional flags that stay off when unset: `TOOLKIT_DOC_VERIFY_SHA256`
       (also read by today's production code, set nowhere) and `SUBSCRIPTION_ENFORCEMENT` (new, set nowhere, staging
       included).
     - Version URLs (wrangler 4.151.3 source, `wrangler-dist/cli.js`): the subdomain setting is written only by
       `subdomainDeploy`, called only from `triggersDeploy`, which only `wrangler deploy` and `wrangler triggers deploy`
       reach. `versions upload` (`uploadWorkerVersion`) sends one `POST …/versions` with `keepSecrets: true` (the Apple
       secrets carry over) and `keep_vars` off (vars come from the file); `versions deploy` only creates a deployment.
       `--strict` stops before writing when the Worker was last changed from the dashboard or the API, or when a var
       would shadow a secret; `--dry-run` skips those checks and asks for no account.
     - Existing endpoints (`git diff 75b3894 daee86d`, modules only): the 23 profile, offer/owner media, quotation and
       offer/owner plan routes and the Toolkit routes are unchanged in path and order; profile image, active session and
       staging gate code are unchanged. The six media/plan authorize/remove handlers gained
       `assertSubscriptionAllowsMediaChange`, which returns at once while `SUBSCRIPTION_ENFORCEMENT` is not `on`.
       Toolkit gained a refusal path for database codes `PBQ01`/`PBQ03`/`PBQ06`; the hosted database has no function that
       raises them and no `subscription_authorize_media_change` (read-only SQL; latest migration `20261202120000`), so
       Toolkit behaves as today. New, separate paths: `POST /account/delete/challenge` and
       `/account/contact-phone/start|confirm`, `/account/phone-identity/start|confirm` (503 until an SMS provider is set,
       after authentication). `POST /account/delete` takes the 02D reauthentication. No subscription endpoint exists in
       the Worker.
     - Artifact identity: scratch folder `h5b/artifact/cloudflare/workers/r2-profile-upload` of this session, 77 files
       (66 from `daee86d` with the one-line config change, 11 of `node_modules/aws4fetch`), all read-only; manifest
       `ARTIFACT_MANIFEST.sha256` (sha256 `114639dc1b31328d26104bf8304e8a4d097c27847389ff66070c6d2c748c527b`, `sha256sum
       -c` PASS). Key files: `worker.js` `1e76d44e…`, `account_deletion.js` `448d6951…`, `provider_reauth.js`
       `aaf5879b…`, `phone_verification.js` `7b469ee3…`, `toolkit_documents.js` `911aa520…`, `toolkit_content.js`
       `26a8ebce…`, `active_session.js` `af8b1d46…`, `staging_gate.js` `e1082426…`, `wrangler.toml` `05bc7e28…`. The
       scratch folder may not survive a reboot; it is rebuilt exactly from the tar above, `aws4fetch` 1.0.20 and the
       one-line change, and the bundle must again be `31bce849…`.
     - H5c prerequisites: the owner's approval of H5c; a fresh read-only snapshot showing deployment `fcd1645a` with
       `b6389479` at 100 %, etag `fe4284fd…`, last deployed from `wrangler`, five secrets, `preview_urls` false;
       `sha256sum -c ARTIFACT_MANIFEST.sha256` PASS; the same wrangler (4.151.3, the npx cache used here) and the
       owner's wrangler login with `CLOUDFLARE_ACCOUNT_ID` set to the Nmo Digital account; a guard that allows GET
       requests and exactly one `POST /accounts/<acct>/workers/scripts/r2-profile-upload/versions` and fails on any
       other write. Never `wrangler deploy` or `wrangler triggers deploy` for production.
3. **H5c, upload and version-specific test (no Version URL):**
   - H5c-1: from the H5b artifact, `versions upload --env= --strict --outdir <new scratch folder> --tag 02d-h5-daee86d
     --message "Task 02D Delete Account H5 from daee86d (staging 24af491a)"` through the guard (exactly one `POST
     …/versions` on `r2-profile-upload`). The `--outdir` bundle is the uploaded one: its `worker.js` must be `31bce849…`.
     No traffic; with Version URLs off it has no public address. Read back the version: bucket `broker-wallet-media`,
     the 12 vars, five secrets.
   - H5c-2: `versions deploy <last H5a version>@100% <H5c version>@0% --name r2-profile-upload --message "…" --yes`
     through the guard (exactly one `POST …/deployments`). All traffic, cron included, stays on the old code; the new
     version only becomes selectable by an override.
   - H5c-3, credential-free probes on `https://media-api.brokerwallet.ae`: without the header
     `POST /account/delete/challenge` is still 404 (old code serves); with
     `-H 'Cloudflare-Workers-Version-Overrides: r2-profile-upload="<H5c version id>"'` it is 401 `session_expired`
     (the override reached the new code). Then every other row of the baseline table with the header, each matching
     the "Expected after H5" column. Any 404 on the challenge route with the header means the override was ignored:
     stop, nothing has changed for users.
   - Stop condition at any point: `versions deploy <last H5a version>@100%` (one write) removes the new version from
     the deployment.
   - **H5c result (2026-12-06, owner-approved "Approve H5c"): DONE. The 02D code is production version #14
     `f8b7ecb3-9eec-4005-9abf-1d76d8dd10fb`, in the deployment at 0 %; users still get the old code.**
     - Preflight (same day, read-only): the Windows checkout is on `feature/auth-account-security` =
       `development/broker-wallet-unified` = origin = `e87c188`, clean, five stashes; the Worker folder is identical in
       `daee86d` and `e87c188`; the H5b artifact is present (manifest PASS; the tar `2b6039f1…` reproduces from
       `git archive daee86d`); production as after H5a.
     - Gates before the writes. Wrangler 4.151.3 source: `versions upload` inherits secrets (`keep_bindings`
       `secret_text`), takes vars from the file (`keep_vars` unset), and patches the script tags only when they differ;
       the production tags were already `["cf:service=r2-profile-upload"]` (GET only). `versions deploy` syncs
       non-versioned settings only when `logpush`, `tail_consumers`, `streaming_tail_consumers` or `observability` is
       configured; none is. Upload dry-run through the guard (invalid token, closed proxy port): 0 Cloudflare requests,
       bundle `31bce849…`. Before-snapshot (12 GET): deployment `fcd1645a` with `b6389479` at 100 %, 10 versions listed
       (latest #13), etag `fe4284fd…`, last deployed from `wrangler`, five secrets, `preview_urls` false.
     - H5c-1 (01:07:51Z): `versions upload --env= --strict --outdir <scratch> --tag 02d-h5-daee86d --message "Task 02D
       Delete Account H5 from daee86d (staging 24af491a)"` from the artifact. GUARD PASS: GET services, GET secrets, GET
       settings, **`POST …/versions`**, GET workers; the `--outdir` `worker.js` is `31bce849…`. Read-back (GET only):
       version #14, tag `02d-h5-daee86d`, etag `f48a251c…` (the same as staging #34 `24af491a`: the same artifact),
       handlers `fetch` + `scheduled`, `2024-11-01` + `nodejs_compat`, 18 bindings: `MEDIA_BUCKET` →
       `broker-wallet-media`, the five secrets (`APPLE_KEY_ID`, `APPLE_PRIVATE_KEY`, `R2_ACCESS_KEY_ID`,
       `R2_SECRET_ACCESS_KEY`, `SUPABASE_SECRET_KEY`) and 12 vars, each equal to the artifact's `wrangler.toml` by
       digest. The deployment was unchanged after the upload; the version's Version URL answers 404 `error code: 1042`.
     - H5c-2 (01:08:51Z): a deploy dry-run (`--dry-run`, GET only) PASS, then `versions deploy
       b6389479-c397-4ead-bb44-8721be7eeefd@100% f8b7ecb3-9eec-4005-9abf-1d76d8dd10fb@0% --env= --message "Task 02D
       H5c: daee86d at 0% beside b6389479 at 100% for version-override probes" --yes` from the artifact folder (the
       Worker name from its `wrangler.toml`). GUARD PASS: one non-GET, **`POST …/deployments`**; "No non-versioned
       settings to sync". New deployment **`f300090b-bda2-4161-861b-3985dfc0a464`**: `b6389479` 100 %, `f8b7ecb3` 0 %.
     - H5c-3 probes (01:09Z, credential-free, `media-api.brokerwallet.ae`): without the header the whole baseline table
       is unchanged (`/account/delete/challenge` and `/account/contact-phone/start` 404; 20 of 20 challenge requests
       404). With `Cloudflare-Workers-Version-Overrides: r2-profile-upload="f8b7ecb3-…"` every row equals the "Expected
       after H5" column (challenge and contact-phone start 401 `session_expired`, 5 of 5 repeated; the other rows as
       before). With the override naming `b6389479` both routes stay 404. Version URLs of `f8b7ecb3` and `b6389479`:
       404 `error code: 1042`.
     - After-snapshot (12 GET): only the deployment and the version list changed (latest #14). The 100 % version's
       etag `fe4284fd…`, last deployed from `wrangler`, bindings, secret names, `workers_dev` false, `preview_urls`
       false, the custom domain and the cron are identical. `init --from-dash` now downloads the new module
       (`worker.js` `31bce849…`: it returns the newest version's content); the probes show that traffic still reaches
       the old code.
     - Cron under the 100/0 split: not observed during H5c itself. The H5c closeout (same day, docs commit `e70ed8b`)
       observed it: a `wrangler tail` of `r2-profile-upload` from 01:20:13Z to 01:25:41Z (one `POST …/tails`, one
       `DELETE …/tails/<id>`; only scheduled events kept, request events counted, none arrived) saw the scheduled runs
       of 01:20:44Z and 01:25:44Z (`*/5 * * * *`) on `scriptVersion` `b6389479`, outcome `ok`, 0 exceptions, 0 logs.
       Supabase edge logs show the production finalizer's three `GET /rest/v1/account_deletion_jobs` (bucket
       `broker-wallet-media`, status 200) every 5 minutes from 00:00 to 01:20Z, before and after H5c; old and new code
       send identical queries, so those logs do not show the version.
     - Not touched: the live code, secrets, vars of the live version, routes, custom domain, cron, Version URL setting,
       R2, Supabase, accounts, Git.
     - Rollback before H5d, if needed: `versions deploy b6389479-c397-4ead-bb44-8721be7eeefd@100%` (one write); #14
       then stays uploaded with no traffic and no public address.
4. **H5d, deploy:** `versions deploy <H5c version>@100% --name r2-profile-upload --message "…" --yes` through the guard
   (exactly one `POST …/deployments`).
   - **H5d result (2026-12-06, owner-approved "Approve H5d"): DONE. Production serves the 02D code
     (`f8b7ecb3`, sources `daee86d`) to all traffic.**
     - Before (10:5xZ, 12 GET): deployment `f300090b` with `b6389479` at 100 % and `f8b7ecb3` at 0 %, 10 versions
       listed (latest #14), five secrets, `preview_urls` false, custom domain and cron as before.
     - Guard (`h5d/guard_h5d.mjs`): a GET-only precondition requires exactly that deployment and split; the deploy
       dry-run (`--dry-run`, 5 GET) PASS.
     - Run (10:52:18Z): `versions deploy f8b7ecb3-9eec-4005-9abf-1d76d8dd10fb@100% --env= --message "Task 02D H5d:
       daee86d (f8b7ecb3) at 100%" --yes` from the artifact folder. GUARD PASS: one non-GET, **`POST …/deployments`**;
       "No non-versioned settings to sync". New deployment **`4bfe6008-0b76-4fbc-af3e-79990e573df9`**: `f8b7ecb3`
       100 %; `b6389479` left the deployment.
     - After (12 GET), compared with before: only the deployment, the active version (#14), its etag (`f48a251c…`) and
       bindings (15 → 18; the three 02D vars now present and equal to the file) changed. Last deployed from `wrangler`,
       the five secret names, the bucket, handlers, runtime, `workers_dev` false, `preview_urls` false, the custom
       domain and the cron are identical.
     - Credential-free probes on `media-api.brokerwallet.ae` without any header (10:52:27Z): every row equals the
       "Expected after H5" column (`/account/delete/challenge` and `/account/contact-phone/start` 401
       `session_expired`, 10 of 10 challenge requests 401; `/account/delete` 401 `session_expired`; the profile image,
       Toolkit and authorize routes 401; OPTIONS 204; unknown route 404). Version URLs of `f8b7ecb3` and `b6389479`:
       404 `error code: 1042`.
     - Rollback path checked: `guard_h5d.mjs dry-rollback` (`versions deploy b6389479-…@100% --dry-run`, 5 GET, 0
       writes) PASS; `b6389479` (#13, etag `fe4284fd…`, 15 bindings) stays available. A real rollback needs the owner's
       approval of that step.
     - Not done here (H5e and later, each with its own approval): `wrangler tail` across a cron run on the new version,
       the owner's app check, production acceptance.
     - Not touched: secrets, routes, custom domain, cron, Version URL setting, R2, Supabase, accounts, Git.
5. **H5e, smoke (non-destructive):** the baseline table above on `media-api.brokerwallet.ae`; `deployments status` and
   `versions view`; `wrangler tail` (read-only) across one cron run (0 jobs to finalize); the owner opens the app once
   (profile image, listings and Toolkit documents load).
   - **H5e result (2026-12-06): PASS.** The agent part (owner-approved "Approve H5e") passed, and the owner's device
     check passed on the production-configured APK (last bullet). The first device check failed because the Samsung ran
     the staging-configured APK; no H5d Worker regression was established.
     - Read-back (11:00Z, 12 GET): deployment `4bfe6008` with `f8b7ecb3` (#14) at 100 %, etag `f48a251c…`, 18
       bindings, five secret names, 12 vars equal to the file, `workers_dev` false, `preview_urls` false, the custom
       domain and the cron `*/5 * * * *`; nothing changed since the H5d read-back.
     - Baseline table (11:00:09Z, credential-free): every row equals the "Expected after H5" column.
     - Supabase (SELECT only): `account_deletion_jobs` 0 rows, `account_reauth_challenges` 0 rows, migration history 23
       rows ending `20261202120000`.
     - `wrangler tail` of `r2-profile-upload` from 10:59:30Z to 11:15:40Z (one `POST …/tails`, one `DELETE
       …/tails/<id>`; scheduled events kept, request events reduced to version, method, masked path and status):
       the cron runs of 11:00:44Z, 11:05:44Z, 11:10:44Z and 11:15:44Z all ran on `f8b7ecb3`, outcome `ok`, 0
       exceptions, 0 logs. Request events, all on `f8b7ecb3`, outcome `ok`, 0 exceptions: the eight baseline probes
       above and one anonymous `GET /` (404). No app request reached the Worker in that window.
     - Owner app check (2026-12-06 11:31Z to 11:36Z, Android): on the owner account `…c2d6e7` the profile image, Offer
       and Owner media and the Toolkit list did not load, and a quotation PDF did not open (the list showed 7). On
       `…e2e5ff` media loaded. **Read-only investigation: the app on that phone did not call the production Worker.**
       Supabase edge logs show the Worker side of every request (empty user agent: `/auth/v1/user`,
       `is_current_app_session`, then the reads), all 200, for `…c2d6e7` and then `…e2e5ff`. SELECT only: every
       ready media row (60) and Toolkit document (16) of `…c2d6e7`, its profile image and all 7 quotation PDFs are
       in `broker-wallet-media` (its 38 staging rows are 37 `deleted` and one old `pending_upload`). Every ready row
       of `…e2e5ff` is in `broker-wallet-media-staging`. The read routes (profile image URL, Offer and Owner media,
       quotation media, Toolkit list) refuse or skip rows whose bucket is not `R2_BUCKET_NAME`. Production's
       `R2_BUCKET_NAME` is `broker-wallet-media` (read-back), so production would have shown `…c2d6e7` and hidden
       `…e2e5ff`, the opposite of what was seen. Only the staging Worker (`broker-wallet-media-staging`) gives the
       observed result. The push device the app registered at 11:35Z is Android/FCM. The Samsung's staging debug APK
       (staging Worker URL and gate key, 8e item 3) was the likely build; the APK check below confirmed it.
     - H5d regression: NO. Between `75b3894` and `daee86d` the read paths are unchanged. `worker.js` adds the new
       routes and the subscription checks on writes, which stay inert because `SUBSCRIPTION_ENFORCEMENT` is not set
       in production. `toolkit_documents.js` changes only confirm. Rollback not justified: it would not change
       what this phone calls, and the old code refuses Google, Apple and phone deletions again.
     - Remedy: repeat the same app check on a build that calls `media-api.brokerwallet.ae` (production Worker URL, no
       staging key), installed in place (never an uninstall). Done below.
     - APK check (2026-12-06, read-only adb over wireless `adb-R5CY10YYLSM-…`): users 0 (owner) and 95 (DUAL_APP) both
       have `com.nmodigital.brokerwallet` and share one `base.apk` (150 Secure Folder: not installed). That APK is
       `24c20b30…a61c04`, the staging build: debuggable, versionCode 1, debug certificate `6dcf85…9f61`, compiled
       Worker URL = the staging `workers.dev` address, staging gate key PRESENT (64 characters, value not read), 545
       embedded libraries identical to `a1299ef`. lastUpdate 2026-12-04 03:51:51 +04, firstInstall 2026-12-02 22:17:22
       +04; user 0 ce/de inodes 3118273/2448760, user 95 ce 2448527, the same values as at the 12-04 install.
     - Production-configured APK already on disk: `BrokerWallet-Artifacts\02C-whatsapp\broker-wallet-7e29963-phone-whatsapp-debug.apk`
       (`b1817b0f…`, SHA256SUMS OK). Same package, versionCode 1 and debug certificate as the installed APK; compiled
       Worker URL `https://media-api.brokerwallet.ae`; it has no staging-key field and its Toolkit key is absent; 544
       embedded libraries identical to `7e29963` (an ancestor of `a1299ef`). From `7e29963` to `a1299ef` no
       storage, cache, offline, database or `pubspec` file changed (40 auth, deletion and UI files only). So an
       in-place `adb install -r --user 0` keeps the data and is enough for the H5e read check. It does NOT carry the
       02D Delete Account app code, so production acceptance (8e item 2) needs a new production-configured build of
       the 02D branch. These are debug builds, not store releases.
     - INSTALLED 2026-12-06 12:06:33Z (owner: "Approve the install"). The first attempt (a streamed `adb install -r
       --user 0` at 12:03:46Z) failed with no change on the phone: the wireless link dropped and the file arrived
       truncated ("EOCD not found … is not zip", session result -100). Retry by a verified route: push the APK to
       `/data/local/tmp`, check its SHA-256 on the phone (`b1817b0f…` = local), `pm install -r --user 0` → Success,
       copy deleted. Read-back: base.apk `b1817b0f…`, the same signature, user 0 inodes 3118273/2448760, user 95
       2448527/3167636 and firstInstall 2026-12-02 22:17:22 +04 all UNCHANGED (in place, data kept); lastUpdate
       16:06:33 +04. The Dual App copy (user 95) shares the code, so it now also calls production. The app was not
       launched by the agent. The media of `…e2e5ff` are staging-only and do not show through production; that is
       expected.
     - **Owner device check on the production-configured APK (2026-12-06, after 12:06:33Z, Samsung, owner-verified):
       PASS 4/4.** Profile image PASS; Offer and Owner media PASS; existing Toolkit documents PASS; quotation PDF
       opening PASS. All four had failed on the staging-configured APK, so that APK was the cause. These loads also show
       that the production Worker serves `…c2d6e7`'s rows from `broker-wallet-media` (the R2 objects were not listed
       separately). Production evidence comes from the H5d and H5e read-backs above (deployment `4bfe6008`, `f8b7ecb3`
       at 100 %, rollback `b6389479`); hosted checks were not repeated for this closeout.
6. **Rollback:** `versions deploy <last H5a version>@100% --name r2-profile-upload` (old code with the Apple secrets;
   `b6389479-c397-4ead-bb44-8721be7eeefd`, H5a result above), or `64a9589b-718b-4419-8594-cb6fef01c021`. Deletions and Apple revocations already done cannot be undone; the
   migration stays (inert for the old code); the old code refuses Google, Apple and phone deletions again.

Separate approvals after H5: production acceptance (section 8e item 2), the `wrangler.toml` part of FU-02D-PREVIEW-URLS,
the staging clean-up and `STAGING_TEST_KEY` rotation (8e item 3), the legacy R2 clean-up (8e item 4).

## 9. Follow-ups

- **FU-02D-STORAGE-KEY:** confirm on staging that Storage's delete accepts the `sb_secret_` key in `apikey` only (the
  Worker's rule for every secret-key call). If it does not, the Worker refuses deletions that find Storage objects
  (`storage_cleanup_failed`), which today is none.
- **FU-02D-T1-R2-ORPHANS: CLOSED 2026-12-02.** The 4 staging objects left by T1's Dashboard deletion were deleted with
  the owner's approval and read back as absent (section 8d).
- **FU-02C-SIGNUP-ACCEPTANCE (from task 02C): PASS on Android 2026-12-04** (section 8d, T6b), after the app fixes
  `a8e8113` and `a1299ef`; phone sign-up on iOS not run.
- **FU-02D-SUBSCRIPTION:** before subscriptions go live, Delete Account must cancel or refuse an active paid
  agreement on the provider side (Tap agreement, Play subscription) and keep the tax records; the review sheet's
  existing note covers App Store / Play purchases only.
- **FU-02D-WEB:** Google-only accounts cannot delete from the web build (no Google ID token there); the web sheet sends
  them to the phone app. A web provider proof would need a redirect flow.
- **FU-02D-GOOGLE-NONCE:** a per-challenge Google nonce needs a `google_sign_in` initialization per attempt, which 7.x
  does not allow (see FU-02A-NONCE-PER-PROCESS); recency binding is used instead.
- **FU-02D-PREVIEW-URLS (2026-12-04, section 8f):** production has `preview_urls = true`, so older production versions
  (for example #6 `6387e2c0`, before Single Active Device) still answer at their preview URLs with the production
  bindings. After H5 such a version would skip 02D's rules. Hosted part: **DONE 2026-12-04** (H5-S, section 8f:
  Version URLs off, old versions answer Cloudflare's 404 `error code: 1042`). Repository part: production `preview_urls` in `wrangler.toml` is still `true` (also in `daee86d`); set it to
  `false` in a later commit, and until then never run `wrangler deploy` or `wrangler triggers deploy` for production
  with the repository's `wrangler.toml` (either would turn Version URLs back on). `versions upload` and `versions deploy`
  leave the setting alone.
- **FU-02D-MIXED-BUCKETS (2026-12-04, section 8f):** the owner's account `…c2d6e7` has media rows in both the
  production and the staging bucket, and `…e2e5ff` in the staging bucket only, so the production Worker refuses to
  delete them (`media_cleanup_failed`, nothing deleted). Resolve before either account is ever deleted.
