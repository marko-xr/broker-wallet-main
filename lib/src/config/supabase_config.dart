/// Compile-time Supabase configuration.
///
/// Values are supplied with Flutter's `--dart-define` flags so no backend
/// credentials need to be committed to the application source tree.
abstract final class SupabaseConfig {
  /// The general auth callback: signup verification, magic link and Email
  /// Change. Its behaviour is VERIFIED_RUNTIME and must not change.
  static const String authCallbackUri = 'brokerwallet://auth/callback';

  /// The dedicated password-recovery callback.
  ///
  /// Password recovery gets its own exact address so a recovery callback can be
  /// recognised from the link itself rather than inferred. This matters most
  /// when the link has expired: GoTrue then redirects back carrying only
  /// `error` and `error_code`, with no guaranteed `type`, so an expired
  /// recovery link and an expired Email Change link are otherwise
  /// indistinguishable. Separate addresses make the distinction structural.
  ///
  /// Same scheme and host as [authCallbackUri], so the existing Android
  /// intent filter and iOS URL scheme already accept it; only the path
  /// differs. Supabase's own deep-link observer never inspects the path, so
  /// the exchange itself is unaffected.
  ///
  /// This exact URL must be present in the hosted Supabase redirect allowlist.
  static const String passwordRecoveryCallbackUri =
      'brokerwallet://auth/reset-password';

  /// The path a browser's Google sign-in returns to, on the web app's own
  /// origin (`https://<app host>/auth/google-callback`).
  ///
  /// The Google web sign-in gets its own exact address for the same reason
  /// password recovery does: whether a page load is that return is decided by
  /// the address alone, so neither Supabase's automatic exchange nor any other
  /// callback consumer can take it, and a cancel that carries only an error is
  /// still recognised as Google's. No app route renders it.
  ///
  /// Supabase accepts it when its host is the Site URL's host or the full
  /// address matches an entry of the hosted redirect allow list; otherwise
  /// GoTrue silently sends the browser to the Site URL instead.
  static const String googleWebCallbackPath = '/auth/google-callback';
  static const String url = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://rbvcnvqpdqrhywcgxkne.supabase.co',
  );
  static const String publishableKey =
      String.fromEnvironment(
        'SUPABASE_PUBLISHABLE_KEY',
        defaultValue: 'sb_publishable_zGvG-mwMCkcpjtTYcscv1A_Xec0qXZz',
      );

  /// Controls the identity/profile repository backend.
  static const bool useSupabaseAuth =
      bool.fromEnvironment('USE_SUPABASE_AUTH', defaultValue: true);

  /// Mirrors the hosted GoTrue setting
  /// `GOTRUE_SECURITY_UPDATE_PASSWORD_REQUIRE_CURRENT_PASSWORD`
  /// ("Require current password" in the Supabase Dashboard).
  ///
  /// It defaults to false because that is the hosted project's state. The app
  /// asks for, and sends, a current password only when this is true, so the
  /// field can never appear while the server would silently ignore it — and
  /// the current password is never "verified" by a second sign-in, which would
  /// mutate session state to answer a question the server already answers.
  ///
  /// Turning this on is a two-part change: enable the hosted setting first,
  /// then build with `--dart-define=REQUIRE_CURRENT_PASSWORD=true`.
  static const bool requireCurrentPasswordOnChange =
      bool.fromEnvironment('REQUIRE_CURRENT_PASSWORD');

  /// Whether the Login/Sign-up Phone tabs call Supabase phone OTP.
  ///
  /// Off by default: the tabs keep their existing "not available yet"
  /// messages. This is a client switch only and protects nothing on its own —
  /// whether a phone number can create an account or sign in is decided by
  /// the server (the hosted Phone provider setting and the Before User Created
  /// policy hook). Build with `--dart-define=PHONE_AUTH_ENABLED=true` only for
  /// a build that is meant to reach a server where phone auth is enabled.
  static const bool phoneAuthEnabled =
      bool.fromEnvironment('PHONE_AUTH_ENABLED');

  /// The Google Cloud OAuth **Web** client ID that Supabase's Google provider
  /// accepts as an ID-token audience (first entry of its "Client IDs").
  ///
  /// Android asks Google for an ID token issued to this client
  /// (`serverClientId`), and Supabase Auth verifies that audience. A client
  /// ID is public, not a secret, but it belongs to one Google Cloud project,
  /// so it is a build setting rather than source:
  /// `--dart-define=GOOGLE_WEB_CLIENT_ID=<id>.apps.googleusercontent.com`.
  /// Empty (the default) means Google sign-in reports "not available" and
  /// never opens Google's account picker. The client secret is never part of
  /// the app.
  static const String googleWebClientId =
      String.fromEnvironment('GOOGLE_WEB_CLIENT_ID');

  /// Whether this iOS build signs in with Google.
  ///
  /// On iOS the client ID is not a Dart value: `ios/Flutter/GoogleSignIn.xcconfig`
  /// sets it once, and `Info.plist` derives both `GIDClientID` and the URL
  /// scheme the Google SDK requires from it, so the two can never disagree (a
  /// missing scheme makes the SDK abort the app). This flag only says that the
  /// xcconfig value has been filled in:
  /// `--dart-define=GOOGLE_SIGN_IN_IOS=true`. Off (the default) means the
  /// Google button reports "not available" on iOS. Android ignores it.
  static const bool googleSignInIos = bool.fromEnvironment('GOOGLE_SIGN_IN_IOS');

  /// Whether this web build signs in with Google.
  ///
  /// In a browser the app obtains no Google token itself. "Continue with
  /// Google" sends the tab to Supabase Auth's Google sign-in (OAuth with
  /// PKCE), which uses the Google provider already set up in Supabase, and
  /// Google brings the tab back to [googleWebCallbackPath] on the same origin.
  /// Three hosted settings must be in place first: Supabase's redirect rules
  /// accept that address, the Google provider in Supabase holds the Web
  /// client's secret, and the Google Web client lists the app's origin and
  /// the Supabase callback (`<SUPABASE_URL>/auth/v1/callback`). This flag says
  /// they are: `--dart-define=GOOGLE_SIGN_IN_WEB=true`. Off (the default)
  /// means the Google button reports "not available" in a browser. Android
  /// and iOS ignore it.
  static const bool googleSignInWeb = bool.fromEnvironment('GOOGLE_SIGN_IN_WEB');

  /// Whether this iOS build signs in with Apple (task 02B).
  ///
  /// Sign in with Apple needs two things outside the app: the Sign in with
  /// Apple capability on the App ID `com.nmodigital.brokerwallet` (the
  /// `com.apple.developer.applesignin` entitlement in
  /// `ios/Runner/Runner.entitlements`), and the Apple provider in Supabase
  /// Auth with that bundle ID among its client IDs. This flag says both are in
  /// place: `--dart-define=APPLE_SIGN_IN_IOS=true`. On, the Login and Sign-up
  /// screens of an iOS build offer "Continue with Apple". Off (the default),
  /// and on every other platform, no Apple button is shown. App Store
  /// guideline 4.8: an iOS build that turns on [googleSignInIos] must turn
  /// this on too.
  static const bool appleSignInIos = bool.fromEnvironment('APPLE_SIGN_IN_IOS');

  /// Whether saves and quota checks use the server-authoritative subscription
  /// functions. Off by default because no hosted database has that migration
  /// yet. It must be turned on in the same rollout that applies it, since the
  /// migration removes the direct client writes the off path uses.
  static const bool subscriptionBackendEnabled =
      bool.fromEnvironment('SUBSCRIPTION_BACKEND');

  /// The hosted production project. A build pointing at it is never Staging,
  /// whatever its flags say.
  static const String productionProjectRef = 'rbvcnvqpdqrhywcgxkne';

  static const String deploymentEnvironment =
      String.fromEnvironment('BW_DEPLOYMENT_ENV');

  /// Only decides whether the debug test control is drawn. The Staging backend
  /// makes the real decision and refuses everywhere else.
  static bool get isStagingBackend =>
      deploymentEnvironment == 'staging' &&
      !url.contains(productionProjectRef);

  /// Whether this build asks for an emailed CODE instead of following an
  /// emailed LINK, for the flows that support it.
  ///
  /// Off in the repository, and it must stay off until the hosted email
  /// templates send `{{ .Token }}`: with the templates still sending
  /// `{{ .ConfirmationURL }}` there is no code in the message to type. The
  /// link handlers are never removed, so a build with this on still accepts a
  /// link that is already in someone's inbox, and turning it back off is a
  /// rebuild with no migration.
  static const bool emailOtpEnabled = bool.fromEnvironment('EMAIL_OTP_ENABLED');

  /// Mirrors the hosted GoTrue email OTP length
  /// (Authentication -> Providers -> Email -> OTP Length).
  ///
  /// **This does not configure Supabase; it only tells the app what to draw.**
  /// A build that disagrees with the dashboard shows the wrong number of
  /// boxes, so the value must be read from the dashboard and supplied with
  /// `--dart-define=BW_EMAIL_OTP_LENGTH=...`. The default is Supabase's own
  /// documented default and is NOT a verified reading of this project.
  static const int emailOtpLength =
      int.fromEnvironment('BW_EMAIL_OTP_LENGTH', defaultValue: 6);

  /// Mirrors the hosted GoTrue email OTP expiry, in seconds
  /// (Authentication -> Providers -> Email -> OTP Expiry). Same caveat as
  /// [emailOtpLength]: it describes, it does not decide.
  static const int emailOtpExpirySeconds =
      int.fromEnvironment('BW_EMAIL_OTP_EXPIRY_SECONDS', defaultValue: 3600);

  /// Mirrors the hosted minimum gap between two auth emails
  /// (`max_frequency`), in seconds.
  static const int emailOtpResendCooldownSeconds =
      int.fromEnvironment('BW_EMAIL_OTP_RESEND_SECONDS', defaultValue: 60);

  /// Set only on the build that goes to the public stores.
  static const bool isPublicRelease = bool.fromEnvironment('BW_PUBLIC_RELEASE');

  /// Why this build must not start as a public release, or null. A public build
  /// must never silently fall back to the old client-side quota paths or point
  /// at Staging, so the app refuses to start instead.
  static String? get publicReleaseProblem {
    if (!isPublicRelease) return null;
    if (!subscriptionBackendEnabled) return 'SUBSCRIPTION_BACKEND must be true';
    if (deploymentEnvironment != 'production') {
      return 'BW_DEPLOYMENT_ENV must be production';
    }
    if (!url.contains(productionProjectRef)) {
      return 'SUPABASE_URL must be the production project';
    }
    return null;
  }

  static bool get isConfigured =>
      url.trim().isNotEmpty && publishableKey.trim().isNotEmpty;
}
