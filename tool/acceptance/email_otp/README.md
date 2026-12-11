# Email OTP local acceptance kit

Reproduces the Mac acceptance of 2026-12-10 (`docs/INTEGRATION_COMPLETE_IOS_2026-12-10.md`, sections 11–13).

**Local stack only.** Every script refuses:

- a non-loopback URL;
- any key or URL that carries the production project ref or the production publishable key (both read at run time
  from `lib/src/config/supabase_config.dart`, so a missing file stops the run);
- a JWT key that names a hosted project.

There is no default endpoint: without explicit local configuration nothing runs. Email OTP stays **off in
production**, and passing this kit does not change that.

## Three kinds of evidence — keep them apart

| Kind | What it is | Pieces |
|---|---|---|
| **Server acceptance** | Real GoTrue, PostgREST and Postgres of a local Supabase stack, real email templates rendered to Mailpit | `server_acceptance.py`, `add_email_server_check.py`, `hybrid_stage1_checks.py`, plus the repository's `test/integration_local` |
| **Simulator acceptance** | The real app UI on a throwaway iOS simulator, built from an **isolated export** (below), against the same local stack | `simulator/*.dart` with `run_simulator_ui.sh` and `run_add_email_ui.sh` |
| **Synthetic phone-account fixture** | Add Email needs an email-less account, which only phone sign-up creates. No SMS provider runs locally, so `run_add_email_ui.sh` writes the state a phone sign-up leaves behind directly into the local DB: sign-in method `phone`, a synthetic confirmed phone, no email. That happens in one transaction with triggers suspended (`set local session_replication_role = replica`) | `run_add_email_ui.sh` |

The synthetic phone fixture proves the Add Email screens and the email-change-by-code path. **It is not
phone-provider acceptance.** Phone sign-up, SMS OTP delivery and the phone guards need their own end-to-end
acceptance with a real provider.

`enumeration_probe.py` belongs to none of these. It is a **security diagnostic** for SEC-RATE-LIMIT-ENUMERATION:

- it exits 2 and prints `FINDING … PRESENT` while the weakness reproduces;
- it exits 0 only once it no longer does.

A run that shows the finding is not a pass. Likewise, `server_acceptance.py` prints `FINDING SEC-RECOVERY-CLAIM`
apart from its pass count; that weakness needs a security review before production acceptance
(`docs/CURRENT_CHECKPOINT.md`). Fix R1 (migration `20261211120000`) does **not** change this probe's result. The
probe uses a recovery CODE, which Supabase Auth labels `amr=otp`, and R1 refuses only `amr=recovery`
(`docs/SEC_RECOVERY_CLAIM.md`).

## Privileged fixtures

Some cases write directly to the local database as `postgres`, through `docker exec`:

- `server_acceptance.py` ages a code and a session;
- `add_email_server_check.py` clears a fresh account's email;
- `run_add_email_ui.sh` builds the phone-style account.

Before any such write, `require_synthetic_db()` checks three things:

- `BW_LOCAL_DB_CONTAINER` explicitly names a Supabase CLI DB container (`supabase_db_<project>`, label
  `com.supabase.cli.project`);
- Docker is the local daemon;
- **every account in that database is synthetic**: emails ending `@example.test` or `-local-acceptance@outlook.com`,
  phones `9715000` plus six digits.

A database holding any other account, such as a restored dump, is refused. Check without writing:
`python3 -B tool/acceptance/email_otp/_local_stack.py --privileged`.

## Prerequisites

- A local Supabase stack started from this repository: `supabase start`, with the edge runtime excluded.
  - Use the code-only templates from `supabase/config.toml` for everything except `hybrid_stage1_checks.py`.
  - That script needs a **separate** local project whose `config.toml` points `confirm_signup`, `recovery` and
    `email_change` at `supabase/templates/stage1-hybrid/`, with its own `project_id`.
- Docker Desktop **Port binding behavior = `local-only-port-binding`**. A network option such as `host_binding_ipv4`
  is ignored by Docker Desktop. After every start, confirm that each published port is on `127.0.0.1`/`::1` only:
  - macOS: `docker inspect` and `lsof -nP -iTCP -sTCP:LISTEN`;
  - Windows: `docker inspect` and `netstat -ano`.
- Mailpit is the stack's SMTP (the CLI default). No real email is ever sent.
- Python 3.9 or later, with the standard library only.
- Run Supabase CLI commands with a dummy `SUPABASE_ACCESS_TOKEN` and never link the repository, so no command can
  reach the hosted project.

## Environment

Take the values from the local stack's `supabase status`. Export them in the shell only; never write them into a
file in the repository.

| Variable | Needed by | Notes |
|---|---|---|
| `BW_LOCAL_SUPABASE_URL` | everything | Loopback API URL, e.g. `http://127.0.0.1:54321`. No default |
| `BW_LOCAL_SUPABASE_ANON_KEY` | Python scripts, `run_add_email_ui.sh` | Local anon key |
| `BW_LOCAL_MAILPIT_URL` | Python scripts | Default `http://127.0.0.1:54324`; loopback only |
| `BW_LOCAL_DB_CONTAINER` | privileged fixtures | e.g. `supabase_db_broker_wallet`. No default |
| `BW_LOCAL_SUPABASE_PUBLISHABLE_KEY` | simulator runs | Local publishable key, passed to the app as `SUPABASE_PUBLISHABLE_KEY` |
| `BW_LOCAL_SUPABASE_SERVICE_ROLE_KEY` | `run_add_email_ui.sh` | Local service role key, for the admin API |
| `BW_EXPORT_DIR` | simulator runs | Isolated export containing these tests in `integration_test/` |
| `BW_SIM_UDID` | simulator runs | A throwaway simulator. Never the owner's simulators, never a device |
| `BW_EVIDENCE_DIR` | simulator runs | Where screenshots, socket samples and logs go. Keep it outside the repository |

Passwords are random per run. Addresses are synthetic: `@example.test` for the server scripts. The simulator tests
use `…-local-acceptance@outlook.com`, because Sign Up accepts only `EmailValidator.knownProviders`; Mailpit catches
those too. Output is statuses and error codes only: never tokens, codes or passwords.

## Run and expected results

```bash
python3 -B tool/acceptance/email_otp/_local_stack.py --privileged
python3 -B tool/acceptance/email_otp/server_acceptance.py
python3 -B tool/acceptance/email_otp/add_email_server_check.py
python3 -B tool/acceptance/email_otp/enumeration_probe.py
python3 -B tool/acceptance/email_otp/hybrid_stage1_checks.py
tool/acceptance/email_otp/run_simulator_ui.sh signup_code_acceptance_test.dart en light
tool/acceptance/email_otp/run_simulator_ui.sh signup_code_acceptance_test.dart ar dark true
tool/acceptance/email_otp/run_add_email_ui.sh
```

`hybrid_stage1_checks.py` runs only against the separate hybrid stack.

| Piece | Expected | Verified state |
|---|---|---|
| `_local_stack.py --privileged` | `local acceptance environment: OK` | Verified 2026-12-10 |
| `server_acceptance.py` | `23 passed, 0 failed`, plus `FINDING SEC-RECOVERY-CLAIM: PRESENT` until that is fixed. About 2 min | Verified 2026-12-10, in this form |
| `add_email_server_check.py` | `8 passed, 0 failed`. About 70 s | Verified 2026-12-10, in this form |
| `enumeration_probe.py` | Exit 2 with `FINDING SEC-RATE-LIMIT-ENUMERATION: PRESENT` until fixed; exit 0 after the fix | Verified 2026-12-10, in this form |
| `hybrid_stage1_checks.py` | `13 passed, 0 failed` | **Not re-run since it was sanitized.** The original inline run passed 13/13 on 2026-12-10. Run it before relying on it |
| `run_simulator_ui.sh` (sign-up) | `exit=0 non_loopback=0` | Verified 2026-12-10 with these test files: EN light (committed scripts), AR dark with resend and Arabic-Indic digits (before the guard lines were added to the script). EN dark with resend passed only in the pre-sanitized form |
| `run_add_email_ui.sh` | `exit=0 non_loopback=0` and `db: new_email_set=true confirmed=true` | Verified 2026-12-10 |
| `test/integration_local` | 12/12 on both template sets | Verified 2026-12-10 |

`python3 -I` would drop this folder from the import path. The scripts add their own folder explicitly, so run them
with `-B` (no bytecode in the tree).

## Isolated export build (simulator tests only)

The app's defaults point at production, and `AppDelegate` configures Firebase at launch. **Never run the simulator
tests from a normal checkout.** Make a `git archive` export of the commit under test, then apply these test-only
changes there. They are never committed.

1. A synthetic `ios/Runner/GoogleService-Info.plist`:
   - an invalid project ID;
   - sender `000000000000`;
   - a 39-character dummy `AIzaSy…` key (a wrong length aborts in `FIRInstallations`).
2. `FirebaseMessagingAutoInitEnabled` and `FirebaseDataCollectionDefaultEnabled` set to false in `Info.plist`.
3. `iosPushReady = false` in `lib/src/services/push/firebase_push_platform.dart`.
4. Fail-closed defaults:
   - `SUPABASE_URL` `http://127.0.0.1:9`;
   - an empty `SUPABASE_PUBLISHABLE_KEY` default;
   - `R2_UPLOAD_WORKER_URL` `http://127.0.0.1:9`.

Then:

1. Copy `simulator/*.dart` into the export's `integration_test/`.
2. Check that the built app contains no production Supabase host.
3. Use a throwaway simulator.

`run_simulator_ui.sh` passes `BW_ACCEPTANCE_ISOLATED=true` and the local endpoints, and the tests refuse to run
without both. Each run:

- reinstalls the app and resets the simulator keychain;
- saves a screenshot every 2 s;
- samples the app's sockets every 0.2 s (`netwatch.sh`);
- writes `non-loopback.txt`, which must be empty.

Sampling can miss a very short connection; the scan of the build covers that gap.

## Platforms

- **macOS:** everything. The shell scripts are zsh and use `xcrun simctl`, `lsof` and `pgrep`. The simulator tests
  need Xcode and an iOS simulator runtime.
- **Windows:** the Python scripts and `test/integration_local`, with Docker Desktop and the same port-binding setting.
  - Use `py -3 -B tool\acceptance\email_otp\server_acceptance.py`, and the same pattern for the other scripts.
  - Set the variables with `$env:NAME = "value"` in PowerShell.
  - The simulator scripts and `netwatch.sh` do not run on Windows.

## Known traps

- An animated splash covers Welcome for several seconds and swallows taps. The tests wait 10 s after Welcome
  appears.
- Pinput does not always auto-submit a value entered by `enterText`, so the tests press "Verify code" when the
  screen stays.
- Single Active Device signs out a session injected with `setSession` unless that session was claimed first.
  `run_add_email_ui.sh` claims it on the host.
- Sign-up and recovery are rate-limited separately. The enumeration comparison is therefore two `/recover` calls on
  the same address.
