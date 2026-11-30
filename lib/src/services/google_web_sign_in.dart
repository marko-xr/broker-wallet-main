import 'package:broker_wallet/src/config/supabase_config.dart';
import 'package:broker_wallet/src/repositories/auth_failure.dart';
import 'package:broker_wallet/src/services/auth_callback_coordinator.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The screen a browser's Google sign-in started from.
enum GoogleWebSignInScreen {
  signIn('/sign-in'),
  signUp('/sign-up');

  const GoogleWebSignInScreen(this.route);

  /// Its route: where a sign-in that did not finish brings the browser back.
  final String route;
}

/// How a browser's Google sign-in ended without a session, waiting for the
/// screen it started from.
@immutable
class GoogleWebSignInNotice {
  const GoogleWebSignInNotice({required this.screen, this.failure});

  final GoogleWebSignInScreen screen;

  /// Null when the user turned Google down, or when another notice owns the
  /// outcome: nothing is shown, as after a closed account picker.
  final AuthFailureCode? failure;

  @override
  String toString() =>
      'GoogleWebSignInNotice(${screen.name}, ${failure?.name ?? 'silent'})';
}

/// The return of a browser's Google sign-in.
///
/// In a browser "Continue with Google" leaves the app: Supabase Auth sends the
/// tab to Google, and Google sends it back to
/// [SupabaseConfig.googleWebCallbackPath], which is a fresh load of the app.
/// This class carries what that load brought back, from `main` to the code
/// that finishes it, and nothing else:
///
/// - A one-time PKCE code. [takeCode] hands it out once; the sign-in
///   exchanges it (the code verifier never left this browser's storage) and
///   authorizes the session like every sign-in. It is kept in memory only,
///   never stored, logged or shown, and is useless without the verifier.
/// - An error. Only GoTrue's `error` and `error_code` are read, never its
///   description. `access_denied` with no `error_code` at all is Google's own
///   refusal (the user turned the request down): GoTrue copies the provider's
///   error without a code, while every failure of its own carries an
///   `error_code` key. It ends silently, like a closed account picker; any
///   other error is a failure.
///
/// Whatever does not end in a session becomes one [GoogleWebSignInNotice]. The
/// router brings a signed-out browser to the screen the sign-in started from
/// instead of Welcome ([redirectFor]), and that screen shows it once
/// ([takeNotice]).
abstract final class GoogleWebSignInReturn {
  static const String _screenKey = 'google_web_sign_in_screen';

  static bool _returned = false;
  static String? _code;
  static GoogleWebSignInScreen _screen = GoogleWebSignInScreen.signIn;
  static GoogleWebSignInNotice? _notice;

  /// Whether this page load was a return from Google (whatever it carried).
  static bool get returned => _returned;

  /// Whether a code is waiting for [takeCode].
  static bool get hasCode => _code != null;

  /// The notice waiting for its screen, if any.
  static GoogleWebSignInNotice? get notice => _notice;

  /// Reads the address this page was loaded at. Only a return from Google
  /// ([isGoogleWebSignInCallback]) is taken; any other address is left alone.
  static void capture(Uri location) {
    if (!isGoogleWebSignInCallback(location)) return;
    _returned = true;
    _code = null;
    _notice = null;
    final callback = describeAuthCallback(location);
    switch (callback.kind) {
      case AuthCallbackKind.session:
        final code = location.queryParameters['code'];
        if (code != null && code.isNotEmpty) {
          _code = code;
        } else {
          // Tokens in the address (the implicit flow) are not this app's
          // PKCE sign-in, and are never used.
          _end(AuthFailureCode.unknown);
        }
      case AuthCallbackKind.error:
        final refusedByGoogle =
            callback.error == 'access_denied' && callback.errorCode == null;
        _end(refusedByGoogle ? null : _failureFor(callback.errorCode));
      case AuthCallbackKind.informational:
      case AuthCallbackKind.unknown:
        // The bare address, for example a reload after the code was used:
        // there is nothing to finish.
        break;
    }
  }

  /// Remembers which screen a sign-in starts from, for its return. It is
  /// routing memory only: it decides no ownership and no outcome.
  static Future<void> rememberScreen(GoogleWebSignInScreen screen) async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(_screenKey, screen.name);
  }

  /// After a return from Google: reads, and forgets, the screen the sign-in
  /// started from. Sign-in when it is unknown.
  static Future<void> restoreScreen() async {
    if (!_returned) return;
    try {
      final preferences = await SharedPreferences.getInstance();
      final name = preferences.getString(_screenKey);
      await preferences.remove(_screenKey);
      _screen = GoogleWebSignInScreen.values.firstWhere(
        (screen) => screen.name == name,
        orElse: () => GoogleWebSignInScreen.signIn,
      );
    } catch (_) {
      _screen = GoogleWebSignInScreen.signIn;
    }
    final notice = _notice;
    if (notice != null) {
      _notice = GoogleWebSignInNotice(screen: _screen, failure: notice.failure);
    }
  }

  /// The code Google brought back, once.
  static String? takeCode() {
    final code = _code;
    _code = null;
    return code;
  }

  /// The sign-in that took the code ended. [failure] is null for a session;
  /// [silent] ends it without a message (another notice owns the outcome).
  static void finish({AuthFailureCode? failure, bool silent = false}) {
    if (failure == null && !silent) {
      _notice = null;
      return;
    }
    _end(silent ? null : failure);
  }

  /// The notice for the screen that shows it, once.
  static GoogleWebSignInNotice? takeNotice() {
    final notice = _notice;
    _notice = null;
    return notice;
  }

  /// Where the router goes instead of [target], the location the auth rules
  /// chose for [path].
  ///
  /// - While the returned code is being exchanged and authorized
  ///   ([completing]) the browser stays on the start gate `/`, so a sign-in
  ///   still waiting for its Single Active Device claim never shows Welcome
  ///   on its way Home.
  /// - A signed-out browser holding a notice goes to the screen the sign-in
  ///   started from instead of Welcome, unless the "signed in on another
  ///   device" notice owns Welcome; then the Google notice is dropped.
  /// - A signed-in browser needs no notice: any is dropped.
  ///
  /// A password recovery always wins: its gate is never changed here.
  static String? redirectFor(
    String path,
    String? target, {
    required bool recovering,
    required bool completing,
    required bool signedIn,
    required bool sessionSupersededNotice,
  }) {
    if (recovering) return target;
    if (completing) return path == '/' ? null : '/';
    final notice = _notice;
    if (notice == null) return target;
    if (signedIn || sessionSupersededNotice) {
      _notice = null;
      return target;
    }
    return target == '/welcome' ? notice.screen.route : target;
  }

  static void _end(AuthFailureCode? failure) {
    _notice = GoogleWebSignInNotice(screen: _screen, failure: failure);
  }

  /// GoTrue's `error_code` on a failed return, as a fixed outcome.
  static AuthFailureCode _failureFor(String? errorCode) => switch (errorCode) {
        'provider_disabled' => AuthFailureCode.providerUnavailable,
        'over_request_rate_limit' ||
        'too_many_requests' =>
          AuthFailureCode.tooManyRequests,
        _ => AuthFailureCode.unknown,
      };

  @visibleForTesting
  static void debugReset() {
    _returned = false;
    _code = null;
    _screen = GoogleWebSignInScreen.signIn;
    _notice = null;
  }
}
