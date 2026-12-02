import 'dart:convert';
import 'dart:math';

import 'package:broker_wallet/src/config/supabase_config.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

/// What Google issued for one sign-in. It is handed to Supabase Auth once and
/// never stored or logged.
class GoogleIdTokens {
  const GoogleIdTokens({required this.idToken, required this.nonce});

  final String idToken;

  /// The raw nonce. [idToken] carries its SHA-256 in its `nonce` claim, and
  /// Supabase Auth accepts the token only together with this value.
  final String nonce;

  @override
  String toString() => 'GoogleIdTokens(redacted)';
}

/// Why Google gave the app no ID token.
enum GoogleTokenFailure {
  /// This build or platform has no Google sign-in configuration.
  notConfigured,

  /// Anything else: a refused or misconfigured client, no Google account, no
  /// connection to Google, an interrupted sheet, or a token without this
  /// process's nonce. google_sign_in 7.x reports no separate network code.
  failed,
}

class GoogleTokenException implements Exception {
  const GoogleTokenException(this.reason);

  final GoogleTokenFailure reason;

  @override
  String toString() => 'GoogleTokenException(${reason.name})';
}

/// Obtains a Google ID token through the platform's own Google sign-in.
///
/// Google only proves which Google account the user chose. Whether that
/// account may sign in, which Broker Wallet account it is, and whether this
/// device may use it are decided by Supabase Auth and the app session check.
abstract class GoogleIdTokenSource {
  /// Whether Google sign-in can start on this build and platform.
  bool get isConfigured;

  /// Shows Google's account picker. Returns null when the user closes it.
  /// Throws [GoogleTokenException].
  Future<GoogleIdTokens?> obtain();

  /// Shows Google's account picker again to confirm a destructive operation
  /// (Delete Account) and returns an ID token that Google issued for this
  /// request, never one it issued before. The server accepts the token only
  /// when it was issued after the operation's challenge. Returns null when
  /// the user closes the picker. Throws [GoogleTokenException].
  Future<String?> reauthenticate();
}

/// The ID-token nonce of this app process.
///
/// google_sign_in 7.x takes the nonce only in `GoogleSignIn.initialize`, so
/// the sign-in nonce is not fresh per attempt: it is made when the first
/// Google sign-in of the process starts, and every Google sign-in of that
/// process uses it. A new process makes a new one. (A reauthentication uses a
/// nonce of its own instead; see [PluginGoogleIdTokenSource.reauthenticate].)
/// That reuse is safe for the check the nonce serves:
///
/// - Supabase Auth keeps no record of nonces. It accepts a token when the
///   SHA-256 (lowercase hex) of the raw nonce sent with it equals the token's
///   `nonce` claim, so a fresh nonce per attempt would not block a replay
///   there either. What it proves is that the sender knows a secret that only
///   this process holds, and that holds for every attempt alike.
/// - The raw value is 32 bytes from a secure random source, kept only in
///   memory, never stored or logged, and sent only to Supabase Auth, over
///   HTTPS, with a token that carries its hash. Google receives the hash only.
/// - A token is sent only when its `nonce` claim is this hash, so a token not
///   requested by this process, or one without a nonce, never reaches
///   Supabase.
@immutable
class GoogleSignInNonce {
  GoogleSignInNonce._(this.raw) : hashed = hash(raw);

  /// A new nonce from [Random.secure].
  factory GoogleSignInNonce.generate() {
    final random = Random.secure();
    final bytes = List<int>.generate(32, (_) => random.nextInt(256));
    return GoogleSignInNonce._(base64Url.encode(bytes).replaceAll('=', ''));
  }

  /// Sent to Supabase Auth only.
  final String raw;

  /// Given to Google, which puts it in the ID token's `nonce` claim.
  final String hashed;

  /// The form Supabase Auth compares: SHA-256 of the UTF-8 bytes of [raw], in
  /// lowercase hex.
  static String hash(String raw) => sha256.convert(utf8.encode(raw)).toString();

  @override
  String toString() => 'GoogleSignInNonce(redacted)';
}

class _Initialization {
  const _Initialization(this.serverClientId, this.nonce);

  /// Null on iOS, which takes its client from `Info.plist`.
  final String? serverClientId;
  final GoogleSignInNonce nonce;
}

/// [GoogleIdTokenSource] on the `google_sign_in` plugin (7.x: Credential
/// Manager on Android, the GoogleSignIn SDK on iOS).
///
/// - Android: the ID token is issued to the Web client ID (`serverClientId`).
/// - iOS: the client ID and its URL scheme come from `Info.plist`, both built
///   from one value in `ios/Flutter/GoogleSignIn.xcconfig`; the Dart side
///   passes neither a client ID nor a server client ID, so it can never name
///   a client whose scheme is missing (the Google SDK ends the app in that
///   case), and the ID token is issued to the iOS client. The
///   `GOOGLE_SIGN_IN_IOS` build flag turns it on.
/// - Web and other platforms report "not configured": the web plugin does not
///   return an ID token from a button of the app's own.
///
/// Both platforms use the same process nonce ([GoogleSignInNonce]) and accept
/// a token only when it carries its hash. The plugin is initialized on the
/// first Google sign-in, never at startup, so an unconfigured build never
/// touches it. Its own signed-in state is not kept: Supabase holds the
/// session. It is cleared after every attempt.
///
/// Re-initializing: the app-facing package calls a second `initialize`
/// undefined, but in the versions this app pins (google_sign_in 7.2.0,
/// google_sign_in_android 7.2.19, google_sign_in_ios 6.4.0; a guard test
/// fails on any other) it only replaces stored values: Android stores the
/// server client ID and nonce, iOS stores the nonce and applies no
/// configuration when Dart names no client, and neither platform has an
/// event stream that a second call would subscribe twice. Only
/// [reauthenticate] re-initializes, and it puts the process nonce back
/// afterwards, so sign-in always runs on the process nonce.
class PluginGoogleIdTokenSource implements GoogleIdTokenSource {
  PluginGoogleIdTokenSource({
    String? webClientId,
    bool? iosEnabled,
    TargetPlatform? platform,
    @visibleForTesting GoogleSignIn? googleSignIn,
  })  : _webClientId = (webClientId ?? SupabaseConfig.googleWebClientId).trim(),
        _iosEnabled = iosEnabled ?? SupabaseConfig.googleSignInIos,
        _platform = kIsWeb ? null : (platform ?? defaultTargetPlatform),
        _googleSignInOverride = googleSignIn;

  final String _webClientId;
  final bool _iosEnabled;

  /// Null on the web.
  final TargetPlatform? _platform;
  final GoogleSignIn? _googleSignInOverride;

  GoogleSignIn get _google => _googleSignInOverride ?? GoogleSignIn.instance;

  /// The one `initialize` of each plugin object. In the app that object is
  /// always `GoogleSignIn.instance`, so this is once per process however many
  /// sources exist; concurrent sign-ins share the same call. A failed
  /// `initialize` is kept as failed and never repeated.
  static final Expando<Future<_Initialization>> _initializations =
      Expando<Future<_Initialization>>('google_sign_in initialize');

  /// Plugin objects whose re-initialization failed. Which nonce such a plugin
  /// holds is unknown, so it is never used again in this process.
  static final Expando<bool> _unusable =
      Expando<bool>('google_sign_in re-initialize failed');

  @override
  bool get isConfigured => switch (_platform) {
        TargetPlatform.android => _webClientId.isNotEmpty,
        TargetPlatform.iOS => _iosEnabled,
        _ => false,
      };

  /// The `serverClientId` this source initializes the plugin with: the Web
  /// client ID on Android; none on iOS, where the plugin takes `GIDClientID`
  /// from `Info.plist` and the ID token is issued to that iOS client.
  String? get _serverClientId =>
      _platform == TargetPlatform.iOS ? null : _webClientId;

  @override
  Future<GoogleIdTokens?> obtain() async {
    if (!isConfigured) {
      throw const GoogleTokenException(GoogleTokenFailure.notConfigured);
    }
    final google = _google;
    final GoogleSignInNonce nonce;
    try {
      nonce = await _initialized(google);
    } catch (_) {
      if (kDebugMode) debugPrint('[google-sign-in] initialize -> failed');
      // Nothing else may be called on a plugin that did not initialize.
      throw const GoogleTokenException(GoogleTokenFailure.failed);
    }
    final idToken = await _authenticate(google, nonce.hashed);
    return idToken == null
        ? null
        : GoogleIdTokens(idToken: idToken, nonce: nonce.raw);
  }

  /// Asked again for the same account with the same nonce, Google can hand
  /// back the ID token it already issued while that token is still valid. A
  /// reauthentication with the process nonce could therefore get the token
  /// of the last Google sign-in of this process, issued before the deletion
  /// challenge, which the server refuses as too old. So
  /// every reauthentication initializes the plugin with a nonce of its own,
  /// returns only a token that carries it (Google issued that token for this
  /// request, after the challenge), and then puts the process nonce back.
  /// The server never needs that nonce: it checks the token's signature,
  /// audience, issuer, account and issue time itself.
  @override
  Future<String?> reauthenticate() async {
    if (!isConfigured) {
      throw const GoogleTokenException(GoogleTokenFailure.notConfigured);
    }
    final google = _google;
    final fresh = GoogleSignInNonce.generate();
    final GoogleSignInNonce processNonce;
    try {
      processNonce = await _initialized(google);
      await _reinitialize(google, fresh);
    } catch (_) {
      if (kDebugMode) debugPrint('[google-sign-in] reinitialize -> failed');
      throw const GoogleTokenException(GoogleTokenFailure.failed);
    }
    try {
      return await _authenticate(google, fresh.hashed);
    } finally {
      try {
        await _reinitialize(google, processNonce);
      } catch (_) {
        // The plugin is now unusable for this process (see [_unusable]).
        if (kDebugMode) debugPrint('[google-sign-in] restore -> failed');
      }
    }
  }

  /// Shows the picker and returns the ID token only when its `nonce` claim
  /// is [expectedNonce]; null when the user closes the picker. The plugin's
  /// signed-in state is cleared afterwards in every case.
  Future<String?> _authenticate(
    GoogleSignIn google,
    String expectedNonce,
  ) async {
    try {
      final account = await google.authenticate();
      final idToken = account.authentication.idToken;
      if (idToken == null ||
          idToken.isEmpty ||
          nonceClaimOf(idToken) != expectedNonce) {
        if (kDebugMode) debugPrint('[google-sign-in] token rejected -> failed');
        throw const GoogleTokenException(GoogleTokenFailure.failed);
      }
      return idToken;
    } on GoogleTokenException {
      rethrow;
    } on GoogleSignInException catch (error) {
      if (error.code == GoogleSignInExceptionCode.canceled) return null;
      if (kDebugMode) {
        // The code only: never a token, an account or the description.
        debugPrint('[google-sign-in] ${error.code.name} -> failed');
      }
      throw const GoogleTokenException(GoogleTokenFailure.failed);
    } catch (_) {
      throw const GoogleTokenException(GoogleTokenFailure.failed);
    } finally {
      try {
        await google.signOut();
      } catch (_) {
        // Nothing depends on it: Supabase holds the session, and the next
        // attempt clears it too.
      }
    }
  }

  Future<GoogleSignInNonce> _initialized(GoogleSignIn google) async {
    if (_unusable[google] ?? false) {
      throw StateError('google_sign_in holds an unknown nonce');
    }
    final serverClientId = _serverClientId;
    final initialization =
        _initializations[google] ??= _initialize(google, serverClientId);
    final done = await initialization;
    // Another client ID cannot be applied to an initialized plugin.
    if (done.serverClientId != serverClientId) {
      throw StateError('google_sign_in is initialized for another client');
    }
    return done.nonce;
  }

  static Future<_Initialization> _initialize(
    GoogleSignIn google,
    String? serverClientId,
  ) async {
    final nonce = GoogleSignInNonce.generate();
    // Android issues the ID token to the Web client ID (its audience in
    // Supabase); `clientId` is not used on Android. iOS gets no client ID
    // from Dart: the plugin then keeps the GoogleSignIn SDK's configuration
    // from `Info.plist`. The default scopes (`openid`, email, profile) are
    // all an ID token for Supabase needs.
    await google.initialize(
      serverClientId: serverClientId,
      nonce: nonce.hashed,
    );
    return _Initialization(serverClientId, nonce);
  }

  /// Gives the already initialized plugin [nonce], with the same client.
  Future<void> _reinitialize(
    GoogleSignIn google,
    GoogleSignInNonce nonce,
  ) async {
    if (_unusable[google] ?? false) {
      throw StateError('google_sign_in holds an unknown nonce');
    }
    try {
      await google.initialize(
        serverClientId: _serverClientId,
        nonce: nonce.hashed,
      );
    } catch (_) {
      _unusable[google] = true;
      rethrow;
    }
  }

  /// The `nonce` claim of an ID token, read without verifying the token
  /// (Supabase Auth verifies it). Null when there is none or the token is not
  /// a JWT.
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
