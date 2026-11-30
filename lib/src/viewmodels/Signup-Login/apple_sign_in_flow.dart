import 'package:broker_wallet/src/common/localization/localization_delegate.dart';
import 'package:broker_wallet/src/repositories/auth_failure.dart';
import 'package:broker_wallet/src/services/map_data_cache_service.dart';
import 'package:broker_wallet/src/viewmodels/Signup-Login/auth_viewmodel.dart';
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

/// Where a screen goes once "Continue with Apple" ends.
enum AppleSignInOutcome {
  /// Signed in and authorized for this device.
  home,

  /// Signed in, but the account's email is not confirmed.
  emailVerification,

  /// Nothing to show: Apple's sheet was closed, or the app-wide "signed in
  /// on another device" dialog owns the notice.
  silent,

  /// Show [AppleSignInResult.errorKey].
  failed,
}

class AppleSignInResult {
  const AppleSignInResult(this.outcome, {this.errorKey, this.email});

  final AppleSignInOutcome outcome;

  /// A localization key, only for [AppleSignInOutcome.failed].
  final String? errorKey;

  /// The account email, only for [AppleSignInOutcome.emailVerification].
  final String? email;
}

/// "Continue with Apple", shared by the Login and Sign-up screens (iOS).
///
/// Both buttons run the same sign-in: Supabase Auth creates the account when
/// the Apple ID has none and signs in to the existing one otherwise, so there
/// is no separate Apple sign-up that could create a second account.
abstract final class AppleSignInFlow {
  static Future<AppleSignInResult> run(AuthViewModel authViewModel) async {
    try {
      final user = await authViewModel.signInWithApple();
      if (user == null) {
        return const AppleSignInResult(
          AppleSignInOutcome.failed,
          errorKey: 'appleSignInFailed',
        );
      }
      if (!user.isEmailVerified) {
        return AppleSignInResult(
          AppleSignInOutcome.emailVerification,
          email: user.email,
        );
      }
      return const AppleSignInResult(AppleSignInOutcome.home);
    } on AuthFailure catch (failure) {
      if (failure.code == AuthFailureCode.cancelled ||
          (failure.code == AuthFailureCode.sessionExpired &&
              authViewModel.wasCurrentSignInSuperseded)) {
        return const AppleSignInResult(AppleSignInOutcome.silent);
      }
      return AppleSignInResult(
        AppleSignInOutcome.failed,
        errorKey: errorKeyFor(failure.code),
      );
    } catch (_) {
      return const AppleSignInResult(
        AppleSignInOutcome.failed,
        errorKey: 'appleSignInFailed',
      );
    }
  }

  /// The message for a failed Sign in with Apple. Never provider text.
  static String errorKeyFor(AuthFailureCode code) => switch (code) {
        AuthFailureCode.providerUnavailable => 'appleSignInUnavailable',
        AuthFailureCode.network => 'appleSignInNetworkError',
        AuthFailureCode.tooManyRequests => 'authTooManyRequests',
        AuthFailureCode.appSessionUnavailable => 'appSessionCheckFailed',
        AuthFailureCode.sessionExpired => 'authSessionExpired',
        _ => 'appleSignInFailed',
      };

  /// Carries out [result] on the screen that started the sign-in, the way the
  /// email and Google sign-ins do.
  static void apply(
    BuildContext context,
    AppleSignInResult result, {
    required void Function(String message) showError,
  }) {
    switch (result.outcome) {
      case AppleSignInOutcome.home:
        // Non-blocking, as after an email sign-in.
        MapDataCacheService().preloadMapData().catchError((_) {});
        context.go('/home');
      case AppleSignInOutcome.emailVerification:
        context.go('/email-verification', extra: result.email);
      case AppleSignInOutcome.silent:
        break;
      case AppleSignInOutcome.failed:
        showError(AppLocalizations.of(context)
            .translate(result.errorKey ?? 'appleSignInFailed'));
    }
  }
}
