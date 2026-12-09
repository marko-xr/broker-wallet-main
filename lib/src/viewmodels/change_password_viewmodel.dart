import 'package:broker_wallet/src/common/utils/password_policy.dart';
import 'package:broker_wallet/src/repositories/auth_repository.dart';
import 'package:flutter/foundation.dart';

/// Changes the password of the signed-in account.
///
/// The current password is collected, and sent, only when the backend actually
/// verifies it ([PasswordCapability.verifiesCurrentPassword]). There is no
/// client-side substitute: re-signing in to "check" the old password would
/// mutate the very session the change is about, and would prove nothing the
/// server had not already been asked.
///
/// The password values live in the caller's text controllers and in the
/// arguments below. Nothing here stores, caches, copies into state, or logs
/// them, and no failure path carries a password or a provider message.
///
/// When Supabase answers that the change needs reauthentication ("secure
/// password change" with an older session), an account with a confirmed
/// email can finish with a code Supabase emails to it. That code is an
/// ADDITIONAL proof: the current password is still collected and sent
/// exactly as without it, because GoTrue checks the two independently.
class ChangePasswordViewModel extends ChangeNotifier {
  ChangePasswordViewModel({
    required PasswordCapability? gateway,
    required AuthRepository? authRepository,
    EmailOtpCapability? emailCodes,
  })  : _gateway = gateway,
        _authRepository = authRepository,
        _codes = emailCodes != null && emailCodes.isEmailOtpEnabled
            ? emailCodes
            : null;

  final PasswordCapability? _gateway;
  final AuthRepository? _authRepository;
  final EmailOtpCapability? _codes;
  bool _needsEmailCode = false;

  /// Supabase asked for reauthentication and this account can receive the
  /// code by email: the sheet shows the code step.
  bool get needsEmailCode => _needsEmailCode;

  EmailOtpSettings? get emailCodeSettings => _codes?.emailOtpSettings;

  /// The account's own address, masked: it is shown in a security step.
  String get emailCodeAddress =>
      maskEmailAddress(_authRepository?.currentUser?.email ?? '');

  bool get _canUseEmailCode =>
      _codes != null &&
      (_authRepository?.currentUser?.email ?? '').trim().isNotEmpty;

  bool _submitting = false;
  bool _succeeded = false;
  String? _errorKey;
  bool _disposed = false;

  bool get isAvailable => _gateway != null;

  /// Whether this configuration asks for the current password.
  bool get requiresCurrentPassword =>
      _gateway?.verifiesCurrentPassword ?? false;

  bool get isSubmitting => _submitting;
  bool get hasSucceeded => _succeeded;
  String? get errorKey => _errorKey;

  /// Requirements [password] has not met yet, for the on-screen checklist.
  Set<PasswordRequirement> unmetRequirements(String password) =>
      PasswordPolicy.unmetRequirements(password);

  /// Attempts the change. Returns true only when Supabase confirmed it.
  ///
  /// A duplicate submit is refused while one is in flight, so a double tap
  /// cannot produce two `updateUser` calls.
  Future<bool> submit({
    required String currentPassword,
    required String newPassword,
    required String confirmPassword,
  }) async {
    if (_submitting) return false;

    final gateway = _gateway;
    if (gateway == null) {
      _fail('passwordChangeUnavailable');
      return false;
    }

    // Local policy runs first, so an invalid password never reaches the
    // network and never spends the account's rate limit.
    if (requiresCurrentPassword && currentPassword.isEmpty) {
      _fail('currentPasswordRequired');
      return false;
    }
    final validation = PasswordPolicy.validatePair(
      password: newPassword,
      confirmation: confirmPassword,
    );
    if (!validation.isValid) {
      _fail(validation.messageKey!);
      return false;
    }
    if (requiresCurrentPassword && currentPassword == newPassword) {
      _fail('passwordChangeSame');
      return false;
    }

    // Identity is captured before the call and re-checked after it. A sign-out
    // or an account switch that lands mid-request must never be reported as a
    // successful change.
    final ownerUid = _authRepository?.currentUserId;
    if (ownerUid == null || ownerUid.isEmpty) {
      _fail(changePasswordErrorKey(AuthFailureCode.sessionExpired));
      return false;
    }

    _errorKey = null;
    _submitting = true;
    _notify();
    try {
      await gateway.changePassword(
        newPassword: newPassword,
        currentPassword: requiresCurrentPassword ? currentPassword : null,
      );
      if (_authRepository?.currentUserId != ownerUid) {
        _fail(changePasswordErrorKey(AuthFailureCode.accountChanged));
        return false;
      }
      _succeeded = true;
      return true;
    } on AuthFailure catch (failure) {
      if (failure.code == AuthFailureCode.reauthenticationRequired &&
          _canUseEmailCode) {
        _errorKey = null;
        _needsEmailCode = true;
        return false;
      }
      _fail(changePasswordErrorKey(failure.code));
      return false;
    } catch (_) {
      _fail(changePasswordErrorKey(AuthFailureCode.unknown));
      return false;
    } finally {
      _submitting = false;
      _notify();
    }
  }

  /// Asks Supabase to email the reauthentication code. Throws [AuthFailure].
  Future<void> requestEmailCode() async {
    final codes = _codes;
    if (codes == null || !_needsEmailCode) {
      throw const AuthFailure(
        code: AuthFailureCode.operationNotAllowed,
        message: 'No emailed code is offered here.',
      );
    }
    await codes.requestReauthenticationCode();
  }

  /// Finishes the change with the emailed [code]. Throws [AuthFailure]; on
  /// success [hasSucceeded] becomes true.
  ///
  /// The same local checks as [submit] run again, so a password edited after
  /// the first attempt is held to the same policy, and the current password
  /// goes to Supabase exactly as [submit] would send it.
  Future<void> changeWithEmailCode({
    required String code,
    required String currentPassword,
    required String newPassword,
    required String confirmPassword,
  }) async {
    final codes = _codes;
    if (codes == null || !_needsEmailCode) {
      throw const AuthFailure(
        code: AuthFailureCode.operationNotAllowed,
        message: 'No emailed code is offered here.',
      );
    }
    if (requiresCurrentPassword && currentPassword.isEmpty) {
      throw const AuthFailure(
        code: AuthFailureCode.invalidCurrentPassword,
        message: 'The current password is required.',
      );
    }
    final validation = PasswordPolicy.validatePair(
      password: newPassword,
      confirmation: confirmPassword,
    );
    if (!validation.isValid) {
      throw const AuthFailure(
        code: AuthFailureCode.weakPassword,
        message: 'The new password does not meet the password policy.',
      );
    }
    final ownerUid = _authRepository?.currentUserId;
    if (ownerUid == null || ownerUid.isEmpty) {
      throw const AuthFailure(
        code: AuthFailureCode.sessionExpired,
        message: 'No active session.',
      );
    }

    try {
      await codes.changePasswordWithEmailCode(
        newPassword: newPassword,
        code: code,
        currentPassword: requiresCurrentPassword ? currentPassword : null,
      );
    } on AuthFailure catch (failure) {
      if (failure.code == AuthFailureCode.invalidCurrentPassword) {
        // GoTrue spends the code before it checks the current password, so
        // this code is gone: back to the passwords, and a new code next time.
        _needsEmailCode = false;
        _fail(changePasswordErrorKey(failure.code));
      }
      rethrow;
    }
    if (_authRepository?.currentUserId != ownerUid) {
      throw const AuthFailure(
        code: AuthFailureCode.accountChanged,
        message: 'The authenticated account changed.',
      );
    }
    _succeeded = true;
    _notify();
  }

  /// Back from the code step to the password fields.
  void leaveEmailCode() {
    if (!_needsEmailCode) return;
    _needsEmailCode = false;
    _notify();
  }

  void clearError() {
    if (_errorKey == null) return;
    _errorKey = null;
    _notify();
  }

  void _fail(String key) {
    _succeeded = false;
    _errorKey = key;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// Maps a password failure to an ARB key. Raw provider text never leaves the
/// repository, and never reaches this function at all.
String changePasswordErrorKey(AuthFailureCode code) {
  switch (code) {
    case AuthFailureCode.invalidCurrentPassword:
    case AuthFailureCode.invalidCredentials:
      return 'passwordChangeWrongCurrent';
    case AuthFailureCode.weakPassword:
      return 'passwordChangeWeak';
    case AuthFailureCode.samePassword:
      return 'passwordChangeSame';
    case AuthFailureCode.reauthenticationRequired:
      return 'passwordChangeReauthRequired';
    case AuthFailureCode.tooManyRequests:
      return 'passwordChangeRateLimited';
    case AuthFailureCode.network:
      return 'passwordChangeNetworkError';
    case AuthFailureCode.sessionExpired:
      return 'passwordChangeSessionExpired';
    case AuthFailureCode.accountChanged:
      return 'passwordChangeAccountChanged';
    case AuthFailureCode.otpInvalidOrExpired:
      return 'resetLinkExpiredMessage';
    case AuthFailureCode.providerUnavailable:
    case AuthFailureCode.operationNotAllowed:
      return 'passwordChangeUnavailable';
    default:
      return 'passwordChangeFailed';
  }
}
