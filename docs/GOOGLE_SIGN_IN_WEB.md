# Google sign-in and sign-up (Flutter Web)

Task 02A.3, 2026-11-30, on **`feature/auth-google-web`**, cut from the development baseline
`integration/broker-wallet-development` `6b34bf3`: `6d952d0` (code, tests, this document; on origin), then a closeout
commit (browser acceptance record, the corrected phone-track provider guard). Merged locally into
`integration/broker-wallet-development` with an explicit merge commit (not pushed).

Local origin since 2026-12-11: **`http://localhost:8080`** (one web launch with Maps; the owner registered
`http://localhost:8080/auth/google-callback` in Supabase, and a Google sign-in there was checked live,
`docs/GOOGLE_MAPS_KEYS.md` §8b). The 2026-11-30 acceptance below ran on `localhost:5000`, which no configuration uses now.

Status (2026-11-30): **CODE + LOCAL_TESTED + OWNER-VERIFIED in a real browser for the tested scenarios** (Chrome and
the desktop app's built-in browser, `http://localhost:5000`, release web build with `GOOGLE_SIGN_IN_WEB=true`; see
"Browser acceptance" below). The hosted settings it needs for that local origin were completed by the owner (Owner
actions). **Not PRODUCTION_READY:** the production web host's return address is not configured or verified, no
deployed build carries this code, and the release blockers shared with Android and iOS stand. Off unless the web build
is made with `--dart-define=GOOGLE_SIGN_IN_WEB=true`; the repository leaves it unset. Android and iOS are unchanged
(they never take the web path).

## Design

Current Supabase guidance for Flutter **web** is the OAuth redirect flow (`signInWithOAuth`), not Google Identity
Services: the app has its own Google button, and the web `google_sign_in` plugin returns no ID token from an app
button. The app reuses the Google provider already enabled in Supabase; the flow is PKCE (the SDK default and the
app's bootstrap setting).

1. **Start** (Sign-in or Sign-up, both run the same sign-in; Supabase creates the account only when the Google account
   has none). `GoogleSignInFlow.run` → `AuthViewModel.startGoogleWebSignIn` →
   `SupabaseAuthRepository.startGoogleRedirectSignIn`: the SDK builds Supabase Auth's `/authorize?provider=google` URL
   with `flow_type=pkce`, an S256 `code_challenge` and `prompt=select_account`, and stores the code verifier in this
   browser (SharedPreferences = `localStorage`). The same tab opens it (`_self`, what `signInWithOAuth` does on the
   web). The start screen is remembered (SharedPreferences, routing memory only).
2. **Return address** `https://<app host>/auth/google-callback` (`SupabaseConfig.googleWebCallbackPath`), built from
   the page's own origin with nothing of the page's query or fragment. It is a dedicated address, like
   `brokerwallet://auth/reset-password` for recovery, so ownership is decided by the address alone:
   - `supabaseShouldExchangeAuthCallback` declines it, so Supabase's automatic deep-link exchange never consumes the
     code;
   - `AuthCallbackCoordinator` ignores it, so no Email Change or recovery consumer can read a Google error as its own;
   - `WebStartRoute` never keeps it (it is not a page and its address carries the code);
   - the router declares it as a redirect-only route to `/` (protected like any other path; it never renders).
3. **Callback** (a fresh page load). `main` reads `Uri.base` before Supabase starts, only when the build flag is on
   (`GoogleWebSignInReturn.capture`):
   - `code` → kept in memory until taken once. Never stored, logged or shown; worthless without this browser's
     verifier; single use, 5 minutes (GoTrue).
   - `error=access_denied` with **no `error_code` key** → Google itself refused (the user turned the request down):
     silent, like a closed account picker. Source evidence (GoTrue `internal/api/errors.go`,
     `getErrorQueryString`): an `OAuthError` (the provider's error) sets only `error` and `error_description`; every
     `HTTPError` (GoTrue's own failures, including signup disabled, banned user, unverified provider email) also
     sets `error_code`, even when empty. Only `error` and `error_code` are read, never the description.
   - any other error, or tokens in the address (implicit flow) → a fixed failure.
4. **Finish.** The `AuthViewModel`, created once when the router is built, takes the code and calls
   `SupabaseAuthRepository.completeGoogleRedirectSignIn`: `exchangeCodeForSession(code)` (POST
   `/token?grant_type=pkce` with the stored verifier, which the SDK then deletes), then the same tail as Android and
   iOS: the session is not access until the Single Active Device **claim** (`claim_current_app_session`) succeeds; the
   identity is published only then; a refused claim signs the session out locally; a superseded claim is reported as
   an expired session. The SDK's own `signedIn` event takes the repository's existing path and joins the same claim
   (`AppSessionCoordinator` shares one claim per session id). Exchanging explicitly, rather than letting the SDK do it
   during `Supabase.initialize`, makes the session that is claimed exactly the one this exchange returned, and makes a
   failure a result instead of an error on the auth stream.
5. **Routing.** While the code is being finished, `GoogleWebSignInReturn.redirectFor` holds the start gate `/` (the
   splash), so the claim never shows Welcome on its way Home. The outcome is recorded before the operation ends, so the
   router reads both in the same notification. Success → Home (the existing rules). No session → the screen the
   sign-in started from instead of Welcome; that screen shows the result once after its first frame (a failure as the
   usual red toast with the existing localized Google messages; a cancel says nothing). The recovery gate always wins;
   Welcome's "signed in on another device" notice owns its outcome (the Google notice is then dropped); a notice is
   dropped once the browser is signed in. GoRouter replaces the callback address in the address bar on the first
   redirect, so neither the code nor an error stays visible or survives a refresh.
6. **Session persistence and logout** are the existing ones: `SupabaseSecureStorage` keeps the session in the browser
   (restored on refresh and new tabs, checked with `is_current_app_session`); logout releases the active session and
   signs out locally. Google's own browser session is not touched; `prompt=select_account` lets the next sign-in pick
   another account.

The Google client secret lives only in the Supabase Google provider; the app never sees it. No ID token, access token,
code, verifier or provider text is logged.

## Files

- `lib/src/config/supabase_config.dart`: `googleWebCallbackPath`, `googleSignInWeb` (`GOOGLE_SIGN_IN_WEB`).
- `lib/src/services/google_web_sign_in.dart` (new): `GoogleWebSignInScreen`, `GoogleWebSignInNotice`,
  `GoogleWebSignInReturn` (capture, code, notice, start screen, router decision).
- `lib/src/services/auth_callback_coordinator.dart`: `isGoogleWebSignInCallback`; the Supabase predicate and the
  coordinator skip it.
- `lib/src/services/web_start_route.dart`: never keeps the return address.
- `lib/src/repositories/auth_repository.dart`: `GoogleRedirectSignInCapability`, `googleRedirectSignInOf`.
- `lib/src/repositories/supabase_auth_repository.dart`: start and complete; the Google tail shared with
  `signInWithGoogle` (`_authorizeGoogleSession`, unchanged behaviour).
- `lib/src/viewmodels/Signup-Login/auth_viewmodel.dart`: `usesGoogleWebRedirect`, `startGoogleWebSignIn`,
  `isCompletingGoogleWebSignIn`, the one-time finish at construction.
- `lib/src/viewmodels/Signup-Login/google_sign_in_flow.dart`: the web branch (`redirecting` outcome), `takeWebReturn`,
  `showWebReturn`.
- Login and Sign-up view models and views: the start screen, and the one-time display after the first frame. No
  visible UI change.
- `lib/app.dart`: the redirect-only route and the router hook. `lib/main.dart`: capture before Supabase starts, start
  screen after the services.
- `test/auth/google_web_sign_in_test.dart` (new).

## Owner actions (hosted; no secret in Git or chat)

No agent changed a hosted setting. Each hosted change needs the owner's approval of that step.

Read-only check by the agent (2026-11-30, public endpoints only): `GET /auth/v1/settings` → `google: true`;
Supabase's Google authorize redirect names the existing Web client `285578142613-qal5…` (no new client) and the
callback `https://rbvcnvqpdqrhywcgxkne.supabase.co/auth/v1/callback`; Google answered **`redirect_uri_mismatch`** for
that pair, so the Web client did not list the callback (the ID-token flows of Android and iOS never needed it). The one
authorize request most likely left a short-lived, unused sign-in state row in Supabase Auth, like an abandoned sign-in.

1. **Supabase → Authentication → Providers → Google, Client Secret:** not read by an agent. A web sign-in can only
   finish when Supabase exchanges Google's code with the Web client's secret, so the owner's successful sign-ins on
   2026-11-30 prove it is set and valid. Client IDs and "Skip nonce check" (OFF) were not touched.
2. **Supabase → Authentication → URL Configuration:** **done for the local origin** (owner, 2026-11-30, screenshot):
   Redirect URLs are `brokerwallet://auth/callback`, `brokerwallet://auth/reset-password` and
   `http://localhost:5000/auth/google-callback`. The Site URL was not recorded. **Open for production:** the production
   web address (for example `https://app.brokerwallet.ae/auth/google-callback`) is not in the list; it needs an exact
   entry, unless the Site URL's host is that host. Without a match GoTrue silently sends the browser to the Site URL.
3. **Google Cloud → the Web OAuth client** (project `broker-wallet`): **done** (owner, 2026-11-30): the Authorized
   redirect URI `https://rbvcnvqpdqrhywcgxkne.supabase.co/auth/v1/callback` was added to the existing Web client, and the
   agent's repeated read-only check then reached Google's sign-in page. Authorized JavaScript origins were not needed
   by this flow and were not changed. The OAuth app is in Testing, so a Google account must be a listed test user.
4. **Local run used for the acceptance:** `flutter run -d web-server --release --web-port 5000 --web-hostname localhost
   --dart-define=GOOGLE_SIGN_IN_WEB=true`. Its server returns `index.html` for `/auth/google-callback`. A debug
   `web-server` run never starts the app without the Dart Debug Chrome extension (it waits for the debug service);
   `-d chrome` was not used.

## Real-browser acceptance (owner)

W1 Sign-in → Continue with Google → Google's account chooser → back to the app → splash → Home (an existing Google
test account). W2 Sign-up → the same with the existing account (no second account). W3 cancel: on Google's page
press Back, and in a second try deny consent → back on the start screen with no message. W4 refresh on Home and a new
tab keep the session. W5 logout → Welcome; Continue with Google shows the chooser again; another account can be
picked. W6 second device: sign in with the same account on the phone → the older session gets "signed in on another
device". W7 Arabic and English. W8 the address bar shows no `code=` after the return; reloading a copied callback
address shows "Google sign-in failed" on Sign-in. W9 email/password regression on the web. A new Google user creates a
production account: it needs its own approval, then a read-only integrity check (one user, one identity, one profile).

## Browser acceptance (2026-11-30)

**Owner-verified in Chrome** (owner, 2026-11-30, existing Google test account, `http://localhost:5000`): Google
sign-in; Sign-up with the existing account (no second account); **Single Active Device in both directions**: a web
sign-in signed the mobile app out, and a mobile sign-in signed the web out. The owner accepted the browser tests below.

**Observed by the agent in the desktop app's built-in browser** (same build; the owner typed the Google credentials;
request counts from the page's own Resource Timing, since the pane's network log does not list cross-origin calls):

| Case | Result |
|---|---|
| Start from Sign-in: Supabase → Google with `flow_type=pkce`, `redirect_to=http://localhost:5000/auth/google-callback`, `prompt=select_account` | PASS |
| Sign-in with the existing account → splash → Home (an existing user, no new account) | PASS |
| The callback is processed exactly once: the page loaded at `/auth/google-callback`, then one `POST /auth/v1/token?grant_type=pkce`, then one `claim_current_app_session`, and no `is_current_app_session`; Supabase's automatic handler did not exchange the code | PASS |
| After the return: address bar `/home` with no `code=`; the code verifier and the start-screen marker removed; session stored | PASS |
| Reload on Home and a new tab: Home, no token request, no claim (only `is_current_app_session`) | PASS |
| Logout: Welcome; `release_current_app_session` once, `/auth/v1/logout` once, stored session removed; `/home` afterwards → Welcome | PASS |
| After logout, Google shows the account chooser with "use another account" | PASS |
| Cancel with Back on Google's page, started from Sign-in and from Sign-up: back on that screen, signed out, no message | PASS |
| GoTrue's refusal return replayed (`access_denied`, no `error_code`, in query and fragment), started from Sign-up: Sign-up, silent, address bar clean | PASS (simulated return; the account had consented before, so Google offered no consent-screen Cancel) |
| An invalid or replayed code: one token request, refused by Supabase; no claim, no session; Sign-in with "Google sign-in didn't complete. Please try again." once; no Welcome on the way | PASS |
| The same failure in Arabic: «لم يكتمل تسجيل الدخول بحساب Google. يرجى المحاولة مرة أخرى.» | PASS |

Not verified: a new Google user on the web (no account created, by instruction), Google's own consent-screen Cancel,
dark mode, the production web host, a deployed build, email/password regression on the web. Hosted side effects of the
acceptance: the owner's existing test account signed in and out; the abandoned starts most likely left short-lived,
unused sign-in state rows in Supabase Auth; no account or setting was created or changed by an agent.

## Known limits and open items

- Google-only accounts cannot delete themselves (same release blocker as Android and iOS).
- Before a production web release: the production return address in Supabase's Redirect URLs (Owner actions, item 2),
  that host's origin in the Google Web client if Google asks for it, a deployed build with `GOOGLE_SIGN_IN_WEB=true`,
  and the same browser checks on that host. The `http://localhost:5000` entries are for local testing only.
- An account whose Google email is unverified would go Home rather than to email verification on the web (the mobile
  screen flow routes it explicitly). Google reports verified emails, so this was not built.
- The deployed `app.brokerwallet.ae` serves an older build; its hosting must serve `index.html` for
  `/auth/google-callback` like any deep path (not inspected).
- FU-02A-NONCE-PER-PROCESS does not apply to the web: no app nonce is used; PKCE and GoTrue's OAuth `state` protect the
  flow.

## Evidence (local verification, Windows, 2026-11-30)

- `flutter analyze` of the 14 changed or new Dart files under `lib/` and the new test file: **No issues found.** The
  first run of the pass found one error (the repository lacked the capability's `isGoogleRedirectSignInAvailable`
  getter); the test run started with it was stopped before any result, the getter was added, and the pass was run
  again.
- `flutter test test/auth test/subscription/subscription_payment_channels_test.dart` (all 36 auth test files, including
  the new one, and the web start-route test): **779 passed, 1 failed.** All 33 tests of
  `test/auth/google_web_sign_in_test.dart` passed. The one failure is **pre-existing and not caused by this task**:
  `phone_verification_test.dart`, "no Apple, Google or Facebook provider work was introduced", a scope guard from the
  phone-auth track that forbids the text `OAuthProvider.google` anywhere in `lib/`. The baseline `6b34bf3` already
  contains it (`lib/src/repositories/supabase_auth_repository.dart:737`, the ID-token sign-in of task 02A.1), so the
  guard fails there too; this task adds one more occurrence (the authorize URL). **Resolved in the closeout commit
  (FU-02A3-STALE-PROVIDER-GUARD):** the guard predates the approved Google work; it keeps every Apple check unchanged
  and still forbids `OAuthProvider.google` in every file except `lib/src/repositories/supabase_auth_repository.dart`, the
  one place Google sign-in calls Supabase (the phone flow included). Only that test was run: 1/1 PASS.
- The browser acceptance above ran on a release web build (2026-11-30); no full suite was repeated.
