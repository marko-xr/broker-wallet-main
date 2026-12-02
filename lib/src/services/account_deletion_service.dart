import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'package:broker_wallet/src/services/app_access_policy.dart';
import 'app_session_coordinator.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:broker_wallet/src/config/r2_config.dart';

/// Why an account deletion did not complete.
///
/// Every value is a fixed domain outcome. Nothing from the server response —
/// provider text, a token, an object key — is carried, so no failure can put
/// backend detail in front of the user.
enum AccountDeletionFailureCode {
  /// The password did not match the account. Nothing was deleted.
  reauthenticationFailed,

  /// The account cannot give the confirmation that was sent (for example a
  /// password for an account without one). Nothing was deleted.
  reauthenticationUnsupported,

  /// There is no usable session, or Supabase Auth rejected it. On its own this
  /// says nothing about whether the account still exists.
  sessionExpired,

  /// The signed-in account is not the one the deletion was started for.
  accountChanged,

  /// Another deletion request for this account is already past its point of
  /// no return. The outcome is not known yet.
  deletionInProgress,

  /// The server could not confirm whether the account was deleted and will
  /// settle it itself. The outcome is not known yet.
  deletionPending,

  /// A password-recovery session may not delete an account.
  recoverySession,

  /// Stored media could not be removed. The account was not deleted.
  mediaCleanupFailed,

  /// The server confirmed the account was not deleted. Retrying is safe.
  serverDeleteFailed,

  rateLimited,

  /// The request did not complete. The deletion may or may not have happened.
  network,

  /// Account deletion is not available from this server. Nothing was deleted.
  unavailable,

  /// Phone accounts: there is no usable deletion code for this session (none
  /// requested from it, already used, or expired). A new code is needed.
  /// Nothing was deleted.
  codeExpired,

  /// Google / Apple: the provider confirmed a different Google account or
  /// Apple ID from the one this account signs in with. Nothing was deleted.
  providerMismatch,

  /// The account has an Apple identity, so only a confirmation with Apple
  /// (which lets the server revoke the app's Apple tokens) may delete it.
  /// Nothing was deleted.
  appleReauthenticationRequired,

  /// Apple did not confirm that the app's Apple tokens were revoked, so the
  /// account was not deleted. Retrying (a new Apple confirmation) is safe.
  appleRevocationFailed,

  unknown,
}

/// Failures after which the account is known NOT to have been deleted.
///
/// Every other failure leaves the outcome open, and only Supabase Auth itself
/// can settle it (see [AccountExistenceProbe]).
const Set<AccountDeletionFailureCode> accountDeletionNotAttempted = {
  AccountDeletionFailureCode.reauthenticationFailed,
  AccountDeletionFailureCode.reauthenticationUnsupported,
  AccountDeletionFailureCode.accountChanged,
  AccountDeletionFailureCode.recoverySession,
  AccountDeletionFailureCode.mediaCleanupFailed,
  AccountDeletionFailureCode.serverDeleteFailed,
  AccountDeletionFailureCode.rateLimited,
  AccountDeletionFailureCode.unavailable,
  AccountDeletionFailureCode.codeExpired,
  AccountDeletionFailureCode.providerMismatch,
  AccountDeletionFailureCode.appleReauthenticationRequired,
  AccountDeletionFailureCode.appleRevocationFailed,
};

class AccountDeletionFailure implements Exception {
  const AccountDeletionFailure(this.code);

  final AccountDeletionFailureCode code;

  @override
  String toString() => 'AccountDeletionFailure(${code.name})';
}

/// Performs the server-side deletion of the signed-in account.
abstract class AccountDeletionGateway {
  /// Deletes the account of the live session, which must be [expectedUid].
  ///
  /// Completes normally only when the server reported the account deleted.
  /// [expectedUid] is used only to refuse locally when the session has
  /// changed. It is never sent: the server derives the account from the
  /// session token alone. Throws [AccountDeletionFailure].
  Future<void> deleteAccount({
    required String expectedUid,
    required String password,
  });
}

/// Deletion confirmed by a code sent to a phone account's own sign-in number
/// (Model X). The number is never sent: the server takes it from the session.
abstract class PhoneAccountDeletionGateway {
  /// Asks the server to send a deletion code for the live session, which
  /// must be [expectedUid]. Throws [AccountDeletionFailure].
  Future<void> requestDeletionCode({required String expectedUid});

  /// Deletes the account of the live session with [code]. Completes normally
  /// only when the server reported the account deleted. Throws
  /// [AccountDeletionFailure].
  Future<void> deleteAccountWithCode({
    required String expectedUid,
    required String code,
  });
}

/// The identity providers that can confirm a deletion with their own sheet.
enum AccountDeletionProvider { google, apple }

/// What the server issued for one provider confirmation.
class ProviderDeletionChallenge {
  const ProviderDeletionChallenge({this.appleNonce});

  /// Apple only: the raw nonce whose SHA-256 Apple must put in the ID token.
  /// The server stored only that hash, bound to this account, session and
  /// operation.
  final String? appleNonce;

  @override
  String toString() => 'ProviderDeletionChallenge(redacted)';
}

/// Deletion confirmed by signing in again with the account's own Google
/// account or Apple ID (task 02D). The server checks the provider's token
/// itself: the subject must be this account's identity, the token must be
/// newer than the challenge, and an Apple token must carry the challenge's
/// nonce. For Apple it also revokes the app's Apple tokens before deleting.
abstract class ProviderAccountDeletionGateway {
  /// Asks the server for a challenge for the live session, which must be
  /// [expectedUid]. Throws [AccountDeletionFailure].
  Future<ProviderDeletionChallenge> requestProviderChallenge({
    required String expectedUid,
    required AccountDeletionProvider provider,
  });

  /// Deletes the account of the live session with the provider's fresh
  /// [idToken] (and, for Apple, its one-time [authorizationCode]). Completes
  /// normally only when the server reported the account deleted. Throws
  /// [AccountDeletionFailure].
  Future<void> deleteAccountWithProvider({
    required String expectedUid,
    required AccountDeletionProvider provider,
    required String idToken,
    String? authorizationCode,
  });
}

/// What Supabase Auth says about the live session's account.
enum AccountExistence {
  /// Supabase Auth returned the account for this session.
  exists,

  /// Supabase Auth reports that the account in this session does not exist.
  deleted,

  /// Supabase Auth rejected the session for another reason. The session is
  /// unusable either way.
  sessionInvalid,

  /// The question could not be answered (offline, server error).
  unknown,
}

/// Asks Supabase Auth — not the app, not the Worker — whether the live
/// session's account still exists.
abstract class AccountExistenceProbe {
  /// Answers for the account the live session belongs to at call time.
  /// [AccountExistence.exists] is only returned for that same account id.
  Future<AccountExistence> probeCurrentAccount();
}

/// How a deletion whose outcome was unknown was settled on this device.
enum AccountDeletionConvergence {
  /// Nothing to settle, or the account still exists, or the answer is not
  /// available yet.
  none,

  /// Supabase Auth reports the account gone; local state has been ended.
  deleted,

  /// Supabase Auth rejected the session; local state has been ended without
  /// claiming the account was deleted.
  sessionEnded,
}

/// The application-side owner of the session a deletion acts on.
///
/// Implemented by `AuthViewModel`, which remains the single owner of the
/// authenticated application identity.
abstract class AccountDeletionSession {
  String? get currentUserId;

  /// A password-recovery session is never allowed to delete an account.
  bool get isPasswordRecoveryActive;

  /// Ends local state for an account the server has already deleted.
  Future<void> completeAccountDeletion(String deletedUid);

  /// Settles a deletion of [uid] whose outcome is unknown, by asking Supabase
  /// Auth about the live session. Acts only while the live session is [uid].
  Future<AccountDeletionConvergence> reconcileAccountDeletion(String uid);
}

/// The live session's account and access token, read together.
class AccountDeletionCredentials {
  const AccountDeletionCredentials({
    required this.userId,
    required this.accessToken,
  });

  final String userId;
  final String accessToken;
}

/// Calls `POST /account/delete` on the Broker Wallet media Worker.
///
/// The Worker holds the only credentials that can remove R2 objects and delete
/// a Supabase Auth user. This client sends the live session's access token and
/// the password the user just typed, and nothing else — no user id, no object
/// key. The password is neither stored nor logged.
class WorkerAccountDeletionGateway
    implements
        AccountDeletionGateway,
        PhoneAccountDeletionGateway,
        ProviderAccountDeletionGateway {
  WorkerAccountDeletionGateway({
    http.Client? httpClient,
    AccountDeletionCredentials? Function()? readCredentials,
  })  : _http = AppAccessPolicy.guard(httpClient ?? http.Client()),
        _readCredentials = readCredentials ?? _liveSupabaseCredentials;

  /// Deletion removes media and then the account, so it is allowed longer than
  /// an ordinary metadata call. A timeout is reported as [network]: the
  /// outcome is then unknown and is settled through Supabase Auth.
  static const Duration requestTimeout = Duration(seconds: 45);

  final http.Client _http;
  final AccountDeletionCredentials? Function() _readCredentials;

  static AccountDeletionCredentials? _liveSupabaseCredentials() {
    final session = Supabase.instance.client.auth.currentSession;
    if (session == null) return null;
    return AccountDeletionCredentials(
      userId: session.user.id,
      accessToken: session.accessToken,
    );
  }

  @override
  Future<void> deleteAccount({
    required String expectedUid,
    required String password,
  }) async {
    final (response, token) = await _post(
      '/account/delete',
      {'password': password},
      expectedUid: expectedUid,
    );
    interpretAccountDeletionResponse(
      response.statusCode,
      response.body,
      accessToken: token,
    );
  }

  @override
  Future<void> requestDeletionCode({required String expectedUid}) async {
    final (response, token) = await _post(
      '/account/delete/challenge',
      const <String, Object?>{},
      expectedUid: expectedUid,
    );
    interpretDeletionChallengeResponse(
      response.statusCode,
      response.body,
      accessToken: token,
    );
  }

  @override
  Future<void> deleteAccountWithCode({
    required String expectedUid,
    required String code,
  }) async {
    final (response, token) = await _post(
      '/account/delete',
      {'code': code},
      expectedUid: expectedUid,
    );
    interpretAccountDeletionResponse(
      response.statusCode,
      response.body,
      accessToken: token,
    );
  }

  @override
  Future<ProviderDeletionChallenge> requestProviderChallenge({
    required String expectedUid,
    required AccountDeletionProvider provider,
  }) async {
    final (response, token) = await _post(
      '/account/delete/challenge',
      {'method': provider.name},
      expectedUid: expectedUid,
    );
    return interpretProviderChallengeResponse(
      response.statusCode,
      response.body,
      provider: provider,
      accessToken: token,
    );
  }

  @override
  Future<void> deleteAccountWithProvider({
    required String expectedUid,
    required AccountDeletionProvider provider,
    required String idToken,
    String? authorizationCode,
  }) async {
    final (response, token) = await _post(
      '/account/delete',
      {
        'method': provider.name,
        'idToken': idToken,
        if (authorizationCode != null) 'authorizationCode': authorizationCode,
      },
      expectedUid: expectedUid,
    );
    interpretAccountDeletionResponse(
      response.statusCode,
      response.body,
      accessToken: token,
    );
  }

  Future<(http.Response, String)> _post(
    String path,
    Map<String, Object?> payload, {
    required String expectedUid,
  }) async {
    if (!R2Config.isConfigured) {
      throw const AccountDeletionFailure(
        AccountDeletionFailureCode.unavailable,
      );
    }

    // The user id and the token are read from the same session in the same
    // turn, so the token that is sent is known to belong to [expectedUid].
    final credentials = _readCredentials();
    final token = credentials?.accessToken;
    if (credentials == null || token == null || token.isEmpty) {
      throw const AccountDeletionFailure(
        AccountDeletionFailureCode.sessionExpired,
      );
    }
    if (credentials.userId != expectedUid) {
      throw const AccountDeletionFailure(
        AccountDeletionFailureCode.accountChanged,
      );
    }

    try {
      final response = await _http
          .post(
            Uri.parse('${R2Config.workerUrl}$path'),
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
            body: jsonEncode(payload),
          )
          .timeout(requestTimeout);
      return (response, token);
    } on TimeoutException {
      throw const AccountDeletionFailure(AccountDeletionFailureCode.network);
    } catch (_) {
      throw const AccountDeletionFailure(AccountDeletionFailureCode.network);
    }
  }
}

/// Accepts only the exact challenge success; anything else becomes a fixed
/// failure read from the `error` code alone.
void interpretDeletionChallengeResponse(int statusCode, String body,
    {String? accessToken}) {
  String? status;
  String? error;
  try {
    final decoded = jsonDecode(body);
    if (decoded is Map) {
      final rawStatus = decoded['status'];
      final rawError = decoded['error'];
      if (rawStatus is String) status = rawStatus;
      if (rawError is String) error = rawError;
    }
  } catch (_) {}

  if (statusCode == 200 && status == 'code_sent') return;
  if (error == 'session_superseded' && accessToken != null) {
    AppSessionCoordinator.reportBackendError(
      'session_superseded',
      accessToken: accessToken,
    );
  }
  throw AccountDeletionFailure(_failureCodeFor(statusCode, error));
}

/// The raw nonce the server sends with an Apple challenge: 32 random bytes,
/// base64url without padding.
final RegExp _appleChallengeNonce = RegExp(r'^[A-Za-z0-9_-]{43}$');

/// Accepts only an issued challenge for exactly [provider] (with a
/// well-formed nonce for Apple); anything else becomes a fixed failure read
/// from the `error` code alone.
ProviderDeletionChallenge interpretProviderChallengeResponse(
  int statusCode,
  String body, {
  required AccountDeletionProvider provider,
  String? accessToken,
}) {
  String? status;
  String? error;
  String? method;
  String? nonce;
  try {
    final decoded = jsonDecode(body);
    if (decoded is Map) {
      if (decoded['status'] is String) status = decoded['status'] as String;
      if (decoded['error'] is String) error = decoded['error'] as String;
      if (decoded['method'] is String) method = decoded['method'] as String;
      if (decoded['nonce'] is String) nonce = decoded['nonce'] as String;
    }
  } catch (_) {}

  if (statusCode == 200 &&
      status == 'challenge_issued' &&
      method == provider.name) {
    if (provider == AccountDeletionProvider.google) {
      return const ProviderDeletionChallenge();
    }
    if (nonce != null && _appleChallengeNonce.hasMatch(nonce)) {
      return ProviderDeletionChallenge(appleNonce: nonce);
    }
    throw const AccountDeletionFailure(AccountDeletionFailureCode.unknown);
  }
  if (error == 'session_superseded' && accessToken != null) {
    AppSessionCoordinator.reportBackendError(
      'session_superseded',
      accessToken: accessToken,
    );
  }
  throw AccountDeletionFailure(_failureCodeFor(statusCode, error));
}

/// Accepts only the exact success response; anything else becomes a fixed
/// failure read from the `error` code alone.
void interpretAccountDeletionResponse(int statusCode, String body, {String? accessToken}) {
  String? status;
  String? error;
  try {
    final decoded = jsonDecode(body);
    if (decoded is Map) {
      final rawStatus = decoded['status'];
      final rawError = decoded['error'];
      if (rawStatus is String) status = rawStatus;
      if (rawError is String) error = rawError;
    }
  } catch (_) {}

  if (statusCode == 200 && status == 'deleted') return;
  if (error == 'session_superseded' && accessToken != null) {
    AppSessionCoordinator.reportBackendError(
      'session_superseded', accessToken: accessToken,
    );
  }
  throw AccountDeletionFailure(_failureCodeFor(statusCode, error));
}

AccountDeletionFailureCode _failureCodeFor(int statusCode, String? error) {
  switch (error) {
    case 'reauthentication_failed':
      return AccountDeletionFailureCode.reauthenticationFailed;
    case 'reauthentication_unsupported':
      return AccountDeletionFailureCode.reauthenticationUnsupported;
    case 'session_expired':
      return AccountDeletionFailureCode.sessionExpired;
    case 'account_mismatch':
      return AccountDeletionFailureCode.accountChanged;
    case 'recovery_session':
      return AccountDeletionFailureCode.recoverySession;
    case 'deletion_in_progress':
      return AccountDeletionFailureCode.deletionInProgress;
    case 'deletion_pending':
      return AccountDeletionFailureCode.deletionPending;
    case 'media_cleanup_failed':
      return AccountDeletionFailureCode.mediaCleanupFailed;
    case 'server_delete_failed':
      return AccountDeletionFailureCode.serverDeleteFailed;
    case 'rate_limited':
      return AccountDeletionFailureCode.rateLimited;
    case 'service_unavailable':
      return AccountDeletionFailureCode.network;
    case 'challenge_required':
    case 'challenge_expired':
      return AccountDeletionFailureCode.codeExpired;
    case 'too_many_attempts':
      return AccountDeletionFailureCode.rateLimited;
    case 'verification_unavailable':
    case 'revocation_unavailable':
      return AccountDeletionFailureCode.unavailable;
    case 'provider_mismatch':
      return AccountDeletionFailureCode.providerMismatch;
    case 'apple_reauthentication_required':
      return AccountDeletionFailureCode.appleReauthenticationRequired;
    case 'apple_revocation_failed':
      return AccountDeletionFailureCode.appleRevocationFailed;
    case 'storage_cleanup_failed':
      // Like R2 media: the account was not deleted.
      return AccountDeletionFailureCode.mediaCleanupFailed;
  }
  if (statusCode == 401) return AccountDeletionFailureCode.sessionExpired;
  if (statusCode == 429) return AccountDeletionFailureCode.rateLimited;
  // The endpoint is not deployed on this Worker yet.
  if (statusCode == 404) return AccountDeletionFailureCode.unavailable;
  if (statusCode >= 500) return AccountDeletionFailureCode.network;
  return AccountDeletionFailureCode.unknown;
}
