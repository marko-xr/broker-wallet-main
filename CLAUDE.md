# Claude instructions

Read `AGENTS.md` and `docs/CURRENT_CHECKPOINT.md` first. Read `docs/PROJECT_STATE.md` and `docs/DECISIONS.md` only when relevant.

Follow the "Work rules" section of `AGENTS.md`: one task per branch and per chat, reports to the owner in Arabic, preserve all Git work (branches, commits, stashes, uncommitted changes), and no production or staging change without the owner's explicit approval of that exact step.

Documentation map: `docs/README.md`. History lives in `docs/archive/` (18,000+ lines): search it for a specific section, never read it whole, and never edit it.

Graphify: read and follow the "Graphify (supporting tool only)" section of `AGENTS.md` before using anything in `graphify-out/`. It is a navigation aid, never evidence; do not run or rebuild Graphify unless the owner asks.

Known trap: Flutter commands rewrite the generated plugin registrant files under `linux/flutter/`, `macos/Flutter/` and `windows/flutter/`, so they show as modified in `git status` even when `git diff` shows no content change. Never edit them by hand, and never include them as unrelated changes in a feature commit; when Flutter only rewrites them, report them rather than restoring them unless the owner asks. Policy (owner, 2026-12-10): tracked registrants may be updated in a dedicated maintenance commit when dependencies change and a clean build verifies that the generation is reproducible.

Known trap: do not run a bare `dart format` on `lib/` or on already-tracked
files. The package language version is 3.5, so the formatter uses the old short
style, but files still carry pre-existing deviations from it —
`lib/src/viewmodels/Signup-Login/auth_viewmodel.dart` and
`lib/src/views/Screens/home/Profile/edit_profile_view.dart` (the third one
named here, `lib/src/repositories/firebase_auth_repository.dart`, was deleted
in Firebase removal phase 1, `19e964a`). Formatting them injects
unrelated churn into a feature diff. Format only genuinely new files, and
verify with `dart format --output=none --set-exit-if-changed` first.

Known trap: `core.autocrlf` is `true` and there is no `.gitattributes`, so the
working tree is CRLF while the index is LF. Newly written blocks often land as
LF inside an otherwise-CRLF file. Git normalizes this on staging, so it never
reaches a commit and `git diff --check` stays clean — but `dart format` and
plain `diff` will report those lines as changed. Treat a format/diff hit whose
content is byte-identical as a line-ending artifact, not a defect.

Known trap: `pumpEventQueue()` hangs inside `testWidgets`. The test body runs
in a fake-async zone, so the event queue only advances when the tester pumps.
In a widget test, pump the widget first and then drive streams with
`await tester.pump()` / `pumpAndSettle()`; keep `pumpEventQueue()` for plain
`test()` bodies, where it works normally.

Known trap: an `AuthException` from Supabase's deep-link observer does not
reach you as a thrown exception. `SupabaseAuth._handleDeeplink` catches it and
calls `notifyException`, which re-publishes it as an *error on the
`onAuthStateChange` stream*. Any `.listen(...)` on that stream — or on anything
forwarding it, such as `AuthRepository.authStateChanges` — without an `onError`
turns it into an unhandled async error far from its cause. Always pass
`onError`, and never treat an auth-stream error as a sign-out: a real sign-out
arrives as a null identity event.

Known trap: the `r2-profile-upload` Worker's `node_modules` is not part of
source control. It may exist locally after `npm ci`, stays gitignored, and must
never be committed. Without it `worker.js` (which imports `aws4fetch`) cannot be
loaded by Node, so the account-deletion logic lives in `account_deletion.js`,
whose tests must keep running with no install: keep that module free of
`aws4fetch` and of any other package import. Run the tests with `npm test` or a bare `node --test`
from that directory; on Node 24 `node --test test/` fails because a directory
argument is treated as a module path.
