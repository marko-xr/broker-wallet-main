import 'package:broker_wallet/src/repositories/auth_failure.dart';

/// The localization key of the message shown for an email sign-in, sign-up or
/// verification-email failure.
///
/// [AuthFailure.message] is a fixed English sentence (or the provider's own
/// text), so it is never shown as is: every known code has a localized
/// message, and anything else falls back to [fallbackKey].
String authFailureMessageKey(
  AuthFailureCode code, {
  required String fallbackKey,
}) {
  switch (code) {
    case AuthFailureCode.invalidCredentials:
      return 'authInvalidCredentials';
    case AuthFailureCode.emailAlreadyInUse:
      return 'authEmailExists';
    case AuthFailureCode.weakPassword:
      return 'authWeakPassword';
    case AuthFailureCode.invalidEmail:
      return 'authInvalidEmail';
    case AuthFailureCode.emailNotConfirmed:
      return 'authEmailNotConfirmed';
    case AuthFailureCode.userDisabled:
      return 'authUserDisabled';
    case AuthFailureCode.tooManyRequests:
      return 'authTooManyRequests';
    case AuthFailureCode.network:
      return 'authNetworkFailed';
    case AuthFailureCode.sessionExpired:
      return 'authSessionExpired';
    case AuthFailureCode.captchaFailed:
      return 'authCaptchaFailed';
    default:
      return fallbackKey;
  }
}
