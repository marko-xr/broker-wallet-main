import 'dart:convert';
import 'dart:math';

import 'package:broker_wallet/src/config/supabase_config.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

/// What Apple issued for one sign-in. It is handed to Supabase Auth once and
/// never stored or logged.
class AppleIdTokens {
  const AppleIdTokens({
    required this.idToken,
    required this.nonce,
    this.givenName,
    this.familyName,
  });

  final String idToken;

  /// The raw nonce. [idToken] carries its SHA-256 in its `nonce` claim, and
  /// Supabase Auth accepts the token only together with this value.
  final String nonce;

  /// The name the user shared with the app. Apple sends it only the first
  /// time an Apple ID authorizes the app (never in the ID token), and the
  /// user may edit or leave it out on Apple's sheet.
  final String? givenName;
  final String? familyName;

  /// [givenName] and [familyName] as one display name, or null when Apple
  /// sent none.
  String? get fullName {
    final parts = [givenName, familyName]
        .map((part) => part?.trim() ?? '')
        .where((part) => part.isNotEmpty);
    final name = parts.join(' ');
    return name.isEmpty ? null : name;
  }

  @override
  String toString() => 'AppleIdTokens(redacted)';
}

/// Why Apple gave the app no ID token.
enum AppleTokenFailure {
  /// This build or platform does not offer Sign in with Apple.
  notConfigured,

  /// Anything else: no Apple ID on the device, a missing capability, no
  /// connection to Apple, an interrupted sheet, or a token without this
  /// attempt's nonce.
  failed,
}

class AppleTokenException implements Exception {
  const AppleTokenException(this.reason);

  final AppleTokenFailure reason;

  @override
  String toString() => 'AppleTokenException(${reason.name})';
}

/// Whether this build offers Sign in with Apple: an iOS build with
/// `APPLE_SIGN_IN_IOS` on ([SupabaseConfig.appleSignInIos]).
bool get appleSignInOfferedOnThisBuild =>
    !kIsWeb &&
    defaultTargetPlatform == TargetPlatform.iOS &&
    SupabaseConfig.appleSignInIos;

/// Obtains an Apple ID token through the system's Sign in with Apple sheet.
///
/// Apple only proves which Apple ID the user chose. Whether that Apple ID may
/// sign in, which Broker Wallet account it is, and whether this device may use
/// it are decided by Supabase Auth and the app session check.
abstract class AppleIdTokenSource {
  /// Whether Sign in with Apple can start on this build and platform.
  bool get isConfigured;

  /// Shows Apple's sheet. Returns null when the user closes it. Throws
  /// [AppleTokenException].
  Future<AppleIdTokens?> obtain();
}

/// A fresh ID-token nonce for one Sign in with Apple attempt.
///
/// Unlike Google's plugin, Apple takes a nonce with every request, so each
/// attempt makes its own: 32 bytes from [Random.secure], kept only in memory
/// for that attempt. Apple receives the SHA-256 and puts it, unchanged, in
/// the ID token's `nonce` claim. The raw value goes to Supabase Auth only,
/// over HTTPS, with a token that carries its hash; Supabase hashes it and
/// accepts the token only when the two match.
@immutable
class AppleSignInNonce {
  AppleSignInNonce._(this.raw) : hashed = hash(raw);

  /// A new nonce from [Random.secure].
  factory AppleSignInNonce.generate() {
    final random = Random.secure();
    final bytes = List<int>.generate(32, (_) => random.nextInt(256));
    return AppleSignInNonce._(base64Url.encode(bytes).replaceAll('=', ''));
  }

  /// Sent to Supabase Auth only.
  final String raw;

  /// Given to Apple, which puts it in the ID token's `nonce` claim.
  final String hashed;

  /// The form Supabase Auth compares: SHA-256 of the UTF-8 bytes of [raw], in
  /// lowercase hex.
  static String hash(String raw) => sha256.convert(utf8.encode(raw)).toString();

  @override
  String toString() => 'AppleSignInNonce(redacted)';
}

/// What Apple returned when the user confirmed their Apple ID for a
/// destructive operation. Sent once to the Broker Wallet server, never stored
/// or logged.
class AppleReauthentication {
  const AppleReauthentication({
    required this.idToken,
    required this.authorizationCode,
  });

  /// Carries the SHA-256 of the server's nonce in its `nonce` claim.
  final String idToken;

  /// Apple's one-time code (valid for minutes). The server exchanges it to
  /// revoke the app's Apple tokens before the account is deleted.
  final String authorizationCode;

  @override
  String toString() => 'AppleReauthentication(redacted)';
}

/// Confirms the signed-in account's Apple ID again, for one operation the
/// SERVER issued a nonce for (Delete Account, task 02D).
///
/// Unlike [AppleIdTokenSource.obtain], the nonce is not made here: the server
/// binds it to the account, the app session and the operation, and accepts
/// the token only when it carries that nonce's hash. No scope is requested:
/// nothing about the user is read.
abstract class AppleReauthenticationSource {
  /// Whether Sign in with Apple can start on this build and platform.
  bool get isConfigured;

  /// Shows Apple's sheet with the SHA-256 of [serverNonce]. Returns null when
  /// the user closes it. Throws [AppleTokenException].
  Future<AppleReauthentication?> reauthenticate(String serverNonce);
}

/// One Sign in with Apple request: the scopes and the hashed nonce.
typedef AppleIdCredentialRequest = Future<AuthorizationCredentialAppleID>
    Function({
  required List<AppleIDAuthorizationScopes> scopes,
  required String nonce,
});

/// [AppleIdTokenSource] on the `sign_in_with_apple` plugin
/// (AuthenticationServices on iOS).
///
/// - iOS only, behind the `APPLE_SIGN_IN_IOS` build flag. The ID token is
///   issued to the app's bundle ID, which Supabase Auth must list among the
///   Apple provider's client IDs. No Service ID, key or secret is involved:
///   the native flow needs none.
/// - Android, the web and other platforms report "not configured"; no Apple
///   button is shown there.
///
/// Each attempt asks for the email and full-name scopes with a fresh nonce
/// ([AppleSignInNonce]) and returns a token only when it carries that nonce's
/// hash. The plugin keeps no signed-in state of its own: Supabase holds the
/// session, so there is nothing to clear afterwards.
class PluginAppleIdTokenSource
    implements AppleIdTokenSource, AppleReauthenticationSource {
  PluginAppleIdTokenSource({
    bool? iosEnabled,
    TargetPlatform? platform,
    @visibleForTesting AppleIdCredentialRequest? requestCredential,
    @visibleForTesting AppleSignInNonce Function()? newNonce,
  })  : _iosEnabled = iosEnabled ?? SupabaseConfig.appleSignInIos,
        _platform = kIsWeb ? null : (platform ?? defaultTargetPlatform),
        _requestCredential = requestCredential ?? _platformRequest,
        _newNonce = newNonce ?? AppleSignInNonce.generate;

  final bool _iosEnabled;

  /// Null on the web.
  final TargetPlatform? _platform;
  final AppleIdCredentialRequest _requestCredential;
  final AppleSignInNonce Function() _newNonce;

  static Future<AuthorizationCredentialAppleID> _platformRequest({
    required List<AppleIDAuthorizationScopes> scopes,
    required String nonce,
  }) =>
      SignInWithApple.getAppleIDCredential(scopes: scopes, nonce: nonce);

  @override
  bool get isConfigured => _platform == TargetPlatform.iOS && _iosEnabled;

  @override
  Future<AppleIdTokens?> obtain() async {
    if (!isConfigured) {
      throw const AppleTokenException(AppleTokenFailure.notConfigured);
    }
    final nonce = _newNonce();
    final AuthorizationCredentialAppleID credential;
    try {
      credential = await _requestCredential(
        // Apple shares the email and name only when asked, and the name only
        // the first time an Apple ID authorizes the app.
        scopes: const [
          AppleIDAuthorizationScopes.email,
          AppleIDAuthorizationScopes.fullName,
        ],
        nonce: nonce.hashed,
      );
    } on SignInWithAppleAuthorizationException catch (error) {
      if (error.code == AuthorizationErrorCode.canceled) return null;
      if (kDebugMode) {
        // The code only: never a token, an account or Apple's message.
        debugPrint('[apple-sign-in] ${error.code.name} -> failed');
      }
      throw const AppleTokenException(AppleTokenFailure.failed);
    } on SignInWithAppleNotSupportedException {
      throw const AppleTokenException(AppleTokenFailure.notConfigured);
    } catch (_) {
      if (kDebugMode) debugPrint('[apple-sign-in] request -> failed');
      throw const AppleTokenException(AppleTokenFailure.failed);
    }

    final idToken = credential.identityToken;
    if (idToken == null ||
        idToken.isEmpty ||
        nonceClaimOf(idToken) != nonce.hashed) {
      if (kDebugMode) debugPrint('[apple-sign-in] token rejected -> failed');
      throw const AppleTokenException(AppleTokenFailure.failed);
    }
    return AppleIdTokens(
      idToken: idToken,
      nonce: nonce.raw,
      givenName: credential.givenName,
      familyName: credential.familyName,
    );
  }

  @override
  Future<AppleReauthentication?> reauthenticate(String serverNonce) async {
    if (!isConfigured) {
      throw const AppleTokenException(AppleTokenFailure.notConfigured);
    }
    if (serverNonce.isEmpty) {
      throw const AppleTokenException(AppleTokenFailure.failed);
    }
    final hashed = AppleSignInNonce.hash(serverNonce);
    final AuthorizationCredentialAppleID credential;
    try {
      credential = await _requestCredential(scopes: const [], nonce: hashed);
    } on SignInWithAppleAuthorizationException catch (error) {
      if (error.code == AuthorizationErrorCode.canceled) return null;
      if (kDebugMode) {
        // The code only: never a token, an account or Apple's message.
        debugPrint('[apple-reauth] ${error.code.name} -> failed');
      }
      throw const AppleTokenException(AppleTokenFailure.failed);
    } on SignInWithAppleNotSupportedException {
      throw const AppleTokenException(AppleTokenFailure.notConfigured);
    } catch (_) {
      if (kDebugMode) debugPrint('[apple-reauth] request -> failed');
      throw const AppleTokenException(AppleTokenFailure.failed);
    }

    final idToken = credential.identityToken;
    final code = credential.authorizationCode;
    if (idToken == null ||
        idToken.isEmpty ||
        code.isEmpty ||
        nonceClaimOf(idToken) != hashed) {
      if (kDebugMode) debugPrint('[apple-reauth] token rejected -> failed');
      throw const AppleTokenException(AppleTokenFailure.failed);
    }
    return AppleReauthentication(idToken: idToken, authorizationCode: code);
  }

  /// The `nonce` claim of an ID token, read without verifying the token
  /// (Supabase Auth verifies its signature, issuer, audience and expiry).
  /// Null when there is none or the token is not a JWT.
  @visibleForTesting
  static String? nonceClaimOf(String idToken) {
    final parts = idToken.split('.');
    if (parts.length != 3) return null;
    try {
      final claims = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
      );
      final nonce = claims is Map<String, dynamic> ? claims['nonce'] : null;
      return nonce is String ? nonce : null;
    } on FormatException {
      return null;
    }
  }
}
