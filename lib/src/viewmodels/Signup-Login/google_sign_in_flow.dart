import 'package:broker_wallet/src/common/localization/localization_delegate.dart';
import 'package:broker_wallet/src/repositories/auth_failure.dart';
import 'package:broker_wallet/src/services/google_web_sign_in.dart';
import 'package:broker_wallet/src/services/map_data_cache_service.dart';
import 'package:broker_wallet/src/viewmodels/Signup-Login/auth_viewmodel.dart';
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

/// Where a screen goes once "Continue with Google" ends.
enum GoogleSignInOutcome {
  /// Signed in and authorized for this device.
  home,

  /// Signed in, but the account's email is not confirmed.
  emailVerification,

  /// Nothing to show: the account picker was closed, or the app-wide
  /// "signed in on another device" dialog owns the notice.
  silent,

  /// Web: the tab is on its way to Google and this page is about to unload.
  /// The sign-in finishes when Google brings the tab back.
  redirecting,

  /// Show [GoogleSignInResult.errorKey].
  failed,
}

class GoogleSignInResult {
  const GoogleSignInResult(this.outcome, {this.errorKey, this.email});

  final GoogleSignInOutcome outcome;

  /// A localization key, only for [GoogleSignInOutcome.failed].
  final String? errorKey;

  /// The account email, only for [GoogleSignInOutcome.emailVerification].
  final String? email;
}

/// "Continue with Google", shared by the Login and Sign-up screens.
///
/// Both buttons run the same sign-in: Supabase Auth creates the account when
/// the Google account has none and signs in to the existing one otherwise,
/// so there is no separate Google sign-up that could create a second account.
///
/// In a browser ([AuthViewModel.usesGoogleWebRedirect]) the same sign-in
/// leaves the app for Google's page and comes back to a fresh page load:
/// [run] only starts it, the app finishes it at startup, and a sign-in that
/// did not end in a session is shown on the screen it started from by
/// [showWebReturn].
abstract final class GoogleSignInFlow {
  static Future<GoogleSignInResult> run(
    AuthViewModel authViewModel, {
    GoogleWebSignInScreen screen = GoogleWebSignInScreen.signIn,
  }) async {
    if (authViewModel.usesGoogleWebRedirect) {
      return _startWebRedirect(authViewModel, screen);
    }
    try {
      final user = await authViewModel.signInWithGoogle();
      if (user == null) {
        return const GoogleSignInResult(
          GoogleSignInOutcome.failed,
          errorKey: 'googleSignInFailed',
        );
      }
      if (!user.isEmailVerified) {
        return GoogleSignInResult(
          GoogleSignInOutcome.emailVerification,
          email: user.email,
        );
      }
      return const GoogleSignInResult(GoogleSignInOutcome.home);
    } on AuthFailure catch (failure) {
      if (failure.code == AuthFailureCode.cancelled ||
          (failure.code == AuthFailureCode.sessionExpired &&
              authViewModel.wasCurrentSignInSuperseded)) {
        return const GoogleSignInResult(GoogleSignInOutcome.silent);
      }
      return GoogleSignInResult(
        GoogleSignInOutcome.failed,
        errorKey: errorKeyFor(failure.code),
      );
    } catch (_) {
      return const GoogleSignInResult(
        GoogleSignInOutcome.failed,
        errorKey: 'googleSignInFailed',
      );
    }
  }

  static Future<GoogleSignInResult> _startWebRedirect(
    AuthViewModel authViewModel,
    GoogleWebSignInScreen screen,
  ) async {
    try {
      await GoogleWebSignInReturn.rememberScreen(screen);
      await authViewModel.startGoogleWebSignIn();
      return const GoogleSignInResult(GoogleSignInOutcome.redirecting);
    } on AuthFailure catch (failure) {
      return GoogleSignInResult(
        GoogleSignInOutcome.failed,
        errorKey: errorKeyFor(failure.code),
      );
    } catch (_) {
      return const GoogleSignInResult(
        GoogleSignInOutcome.failed,
        errorKey: 'googleSignInFailed',
      );
    }
  }

  /// Web: the result of a Google sign-in that came back to this page without
  /// a session, once. Null when there is none.
  static GoogleSignInResult? takeWebReturn() {
    final notice = GoogleWebSignInReturn.takeNotice();
    if (notice == null) return null;
    final failure = notice.failure;
    return failure == null
        ? const GoogleSignInResult(GoogleSignInOutcome.silent)
        : GoogleSignInResult(
            GoogleSignInOutcome.failed,
            errorKey: errorKeyFor(failure),
          );
  }

  /// Web: shows, on the Sign-in or Sign-up screen, how a Google sign-in that
  /// came back without a session ended. Does nothing on any other load.
  static void showWebReturn(
    BuildContext context, {
    required void Function(String message) showError,
  }) {
    final result = takeWebReturn();
    if (result == null || !context.mounted) return;
    apply(context, result, showError: showError);
  }

  /// The message for a failed Google sign-in. Never provider text.
  static String errorKeyFor(AuthFailureCode code) => switch (code) {
        AuthFailureCode.providerUnavailable => 'googleSignInUnavailable',
        AuthFailureCode.network => 'googleSignInNetworkError',
        AuthFailureCode.tooManyRequests => 'authTooManyRequests',
        AuthFailureCode.appSessionUnavailable => 'appSessionCheckFailed',
        AuthFailureCode.sessionExpired => 'authSessionExpired',
        _ => 'googleSignInFailed',
      };

  /// Carries out [result] on the screen that started the sign-in, the way the
  /// email sign-in does.
  static void apply(
    BuildContext context,
    GoogleSignInResult result, {
    required void Function(String message) showError,
  }) {
    switch (result.outcome) {
      case GoogleSignInOutcome.home:
        // Non-blocking, as after an email sign-in.
        MapDataCacheService().preloadMapData().catchError((_) {});
        context.go('/home');
      case GoogleSignInOutcome.emailVerification:
        context.go('/email-verification', extra: result.email);
      case GoogleSignInOutcome.silent:
      case GoogleSignInOutcome.redirecting:
        break;
      case GoogleSignInOutcome.failed:
        showError(AppLocalizations.of(context)
            .translate(result.errorKey ?? 'googleSignInFailed'));
    }
  }
}
