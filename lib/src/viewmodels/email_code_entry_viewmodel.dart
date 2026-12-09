import 'dart:async';

import 'package:broker_wallet/src/config/supabase_config.dart';
import 'package:broker_wallet/src/repositories/auth_repository.dart';
import 'package:broker_wallet/src/repositories/repository_provider.dart';
import 'package:flutter/foundation.dart';

/// Builds the one-second ticker; replaced in tests.
typedef EmailCodeTimerFactory = Timer Function(
  Duration period,
  void Function(Timer timer) callback,
);

/// The state of ONE emailed code on one screen: typing it, sending it to
/// Supabase, asking for another.
///
/// Shared by every screen that takes an emailed code, so each of them treats
/// attempts, expiry, resend waits and refusals the same way. It decides
/// nothing about the code itself: [verify] is a call to Supabase, and a
/// refusal is whatever Supabase said.
///
/// The attempt budget, the expiry and the resend wait shown here are user
/// guidance only. Supabase enforces its own expiry, single use and rate
/// limits, and an app restart or a reinstall resets this object without
/// resetting those.
///
/// The code itself is never stored: it lives in the screen's text field, and
/// this object keeps only the hash of the last refused one (so the same wrong
/// code is not sent twice).
class EmailCodeEntryViewModel extends ChangeNotifier {
  EmailCodeEntryViewModel({
    required EmailOtpSettings settings,
    required Future<void> Function(String code) verify,
    Future<void> Function()? resend,
    DateTime? sentAt,
    DateTime Function()? now,
    EmailCodeTimerFactory? timerFactory,
  })  : _settings = settings,
        _verify = verify,
        _resend = resend,
        _now = now ?? DateTime.now,
        _timerFactory = timerFactory ?? Timer.periodic {
    _guard = EmailOtpEntryGuard(
      settings: settings,
      sentAt: sentAt ?? _now(),
    );
    _startTicker();
  }

  final EmailOtpSettings _settings;
  final Future<void> Function(String code) _verify;
  final Future<void> Function()? _resend;
  final DateTime Function() _now;
  final EmailCodeTimerFactory _timerFactory;

  late EmailOtpEntryGuard _guard;
  Timer? _ticker;
  bool _verifying = false;
  bool _resending = false;
  bool _accepted = false;
  bool _disposed = false;
  String? _errorKey;
  String? _noticeKey;

  EmailOtpSettings get settings => _settings;
  int get codeLength => _settings.length;
  bool get isVerifying => _verifying;
  bool get isResending => _resending;
  bool get isBusy => _verifying || _resending;

  /// Supabase accepted the code; the screen moves on and takes no more.
  bool get isAccepted => _accepted;
  String? get errorKey => _errorKey;
  String? get noticeKey => _noticeKey;

  bool get offersResend => _resend != null;
  bool get isExpired => _guard.isExpired(_now());
  int get attemptsLeft => _guard.attemptsLeft;

  /// The field takes input: not accepted, not expired, attempts left.
  bool get acceptsInput =>
      !_accepted && !isExpired && _guard.attemptsLeft > 0 && !_verifying;

  bool get canResend =>
      offersResend && !_accepted && !isBusy && _guard.canResend(_now());

  int get resendSecondsRemaining {
    final wait = _guard.resendIn(_now());
    if (wait <= Duration.zero) return 0;
    return (wait.inMilliseconds + 999) ~/ 1000;
  }

  /// Minutes the current code is valid for, from the mirrored hosted expiry.
  int get validityMinutes => emailOtpValidityMinutes(_settings.expiry);

  /// Sends [raw] to Supabase. Returns true only when Supabase accepted it.
  Future<bool> submit(String raw) async {
    if (_verifying || _accepted) return false;
    final prepared = _guard.prepare(raw, now: _now());
    final refusal = prepared.refusal;
    if (refusal != null) {
      _errorKey = switch (refusal) {
        EmailOtpRefusal.incomplete => 'emailCodeIncomplete',
        EmailOtpRefusal.alreadyTried => 'emailCodeAlreadyTried',
        EmailOtpRefusal.tooManyAttempts => 'emailCodeTooManyAttempts',
        EmailOtpRefusal.expired => 'emailCodeExpired',
      };
      _notify();
      return false;
    }

    _errorKey = null;
    _noticeKey = null;
    _verifying = true;
    _notify();
    try {
      await _verify(prepared.code!);
      _guard.onAccepted();
      _accepted = true;
      _ticker?.cancel();
      return true;
    } on AuthFailure catch (failure) {
      // Only a refusal of the code itself spends an attempt; a network
      // failure or a rate limit says nothing about the code.
      if (failure.code == AuthFailureCode.otpInvalidOrExpired) {
        _guard.onRefused(prepared.code!);
      }
      _errorKey = emailCodeErrorKey(failure.code);
      return false;
    } catch (_) {
      _errorKey = emailCodeErrorKey(AuthFailureCode.unknown);
      return false;
    } finally {
      _verifying = false;
      _notify();
    }
  }

  /// Asks Supabase for a new code. The attempt budget is NOT refilled.
  Future<bool> resendCode() async {
    final resend = _resend;
    if (resend == null || !canResend) return false;
    _errorKey = null;
    _noticeKey = null;
    _resending = true;
    _notify();
    try {
      await resend();
      _guard.onCodeResent(_now());
      _noticeKey = 'emailCodeResent';
      _startTicker();
      return true;
    } on AuthFailure catch (failure) {
      _errorKey = emailCodeErrorKey(failure.code);
      if (failure.code == AuthFailureCode.tooManyRequests) {
        // Supabase refused because a code went out moments ago: wait a full
        // gap before offering again rather than inviting another refusal.
        _guard.onCodeResent(_now());
        _startTicker();
      }
      return false;
    } catch (_) {
      _errorKey = emailCodeErrorKey(AuthFailureCode.unknown);
      return false;
    } finally {
      _resending = false;
      _notify();
    }
  }

  /// A new code went out by another route (for example the "send both codes
  /// again" of an email change): restart the clock and drop the error.
  void restart({String? noticeKey}) {
    _guard.onCodeResent(_now());
    _accepted = false;
    _errorKey = null;
    _noticeKey = noticeKey;
    _startTicker();
    _notify();
  }

  void clearError() {
    if (_errorKey == null) return;
    _errorKey = null;
    _notify();
  }

  void _startTicker() {
    _ticker?.cancel();
    var shown = (resendSecondsRemaining, isExpired);
    _ticker = _timerFactory(const Duration(seconds: 1), (timer) {
      if (_disposed || _accepted) {
        timer.cancel();
        return;
      }
      // Wall-clock based: after the app was in the background the countdown
      // and the expiry are simply read again, never counted down from where
      // they stopped.
      final now = (resendSecondsRemaining, isExpired);
      if (now.$2 && now.$1 == 0) timer.cancel();
      // Redraw only when something on screen changes: the countdown, or the
      // moment the code expires.
      if (now == shown) return;
      shown = now;
      _notify();
    });
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _ticker?.cancel();
    super.dispose();
  }
}

/// The app's emailed-code capability, only when this build takes codes.
///
/// A build without `EMAIL_OTP_ENABLED` never even reaches the repository
/// here, so every screen (and every existing test of it) behaves exactly as
/// it did before codes existed.
EmailOtpCapability? appEmailCodes() {
  if (!SupabaseConfig.emailOtpEnabled) return null;
  return usableEmailCodes(
      emailOtpOf(RepositoryProvider.instance.authRepository));
}

/// [codes] when it is switched on, otherwise null.
EmailOtpCapability? usableEmailCodes(EmailOtpCapability? codes) =>
    codes != null && codes.isEmailOtpEnabled ? codes : null;

/// Maps a refusal to an ARB key. Raw provider text never reaches this point.
///
/// A wrong, used, expired and unknown-address code are one message: telling
/// them apart would tell an attacker whether an address is registered.
String emailCodeErrorKey(AuthFailureCode code) {
  switch (code) {
    case AuthFailureCode.otpInvalidOrExpired:
      return 'emailCodeInvalid';
    case AuthFailureCode.tooManyRequests:
      return 'emailCodeRateLimited';
    case AuthFailureCode.network:
      return 'emailCodeNetworkError';
    case AuthFailureCode.sessionExpired:
      return 'emailCodeSessionExpired';
    case AuthFailureCode.accountChanged:
      return 'emailCodeAccountChanged';
    case AuthFailureCode.noPendingEmailChange:
      return 'emailCodeNothingPending';
    case AuthFailureCode.providerUnavailable:
    case AuthFailureCode.operationNotAllowed:
      return 'emailCodeUnavailable';
    case AuthFailureCode.invalidCurrentPassword:
      return 'passwordChangeWrongCurrent';
    case AuthFailureCode.weakPassword:
      return 'passwordChangeWeak';
    case AuthFailureCode.samePassword:
      return 'passwordChangeSame';
    default:
      return 'emailCodeFailed';
  }
}
