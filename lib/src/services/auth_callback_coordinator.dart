import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart';

import '../config/supabase_config.dart';

/// What an incoming `brokerwallet://auth/callback` deep link actually is.
///
/// Supabase's own deep-link observer only ever *exchanges* a link; everything
/// else it either drops silently or turns into a stream exception. Classifying
/// the link first is what lets the application keep Supabase as the single
/// session authority while still reacting to the callbacks Supabase cannot use.
enum AuthCallbackKind {
  /// Carries `access_token` or `code`. Supabase must exchange it for a session;
  /// the application must not touch it.
  session,

  /// Carries `error`, `error_code` or `error_description`. Exchanging it can
  /// only throw, so the application owns it.
  error,

  /// Carries an informational `message` and nothing else. Secure Email Change
  /// reports the first of its two confirmations this way.
  informational,

  /// An auth callback carrying none of the above.
  unknown,
}

/// A classified auth callback.
///
/// Only the provider's *codes* are carried. The human-readable
/// `error_description`, any token, hash or OTP in the link is deliberately
/// dropped here so it cannot reach a log, a screen or an error report.
@immutable
class AuthCallbackEvent {
  const AuthCallbackEvent({
    required this.kind,
    this.errorCode,
    this.error,
    this.isPasswordRecovery = false,
  });

  final AuthCallbackKind kind;

  /// Whether this callback arrived at the dedicated password-recovery address.
  ///
  /// This is ownership, not a hint. Supabase is told to send recovery links to
  /// [SupabaseConfig.passwordRecoveryCallbackUri] and nothing else is, so a
  /// callback at that address belongs to password recovery and a callback at
  /// [SupabaseConfig.authCallbackUri] does not â whatever parameters either
  /// carries, and whatever GoTrue chose to include or omit.
  ///
  /// It deliberately replaces an earlier `type` hint: GoTrue does not
  /// guarantee a `type` parameter on an error redirect, so that signal could
  /// never be relied on for ownership.
  final bool isPasswordRecovery;

  /// Supabase's `error_code`, e.g. `otp_expired`. Never a message.
  final String? errorCode;

  /// Supabase's `error`, e.g. `access_denied`. Never a message.
  final String? error;

  /// Safe to log: contains no token, address or provider prose.
  @override
  String toString() => 'AuthCallbackEvent(${kind.name}, error: $error, '
      'errorCode: $errorCode, passwordRecovery: $isPasswordRecovery)';
}

/// Merges the query and fragment parameters of an auth callback.
///
/// Supabase's implicit flow returns its parameters in the fragment and its PKCE
/// flow returns them in the query, so both have to be considered.
Map<String, String> _callbackParameters(Uri uri) {
  final parameters = <String, String>{...uri.queryParameters};
  if (uri.fragment.isNotEmpty) {
    try {
      parameters.addAll(Uri.splitQueryString(uri.fragment));
    } on FormatException {
      // A fragment that is not a query string carries nothing we can use.
    }
  }
  return parameters;
}

/// Classifies [uri] without performing any network call.
AuthCallbackKind classifyAuthCallback(Uri uri) {
  final parameters = _callbackParameters(uri);
  if (parameters.containsKey('access_token') ||
      parameters.containsKey('code')) {
    return AuthCallbackKind.session;
  }
  if (parameters.containsKey('error') ||
      parameters.containsKey('error_code') ||
      parameters.containsKey('error_description')) {
    return AuthCallbackKind.error;
  }
  if (parameters.containsKey('message')) {
    return AuthCallbackKind.informational;
  }
  return AuthCallbackKind.unknown;
}

/// The predicate handed to `FlutterAuthClientOptions.detectSessionInUriPredicate`.
///
/// It is deliberately *narrower* than the SDK default, which also treats
/// `error`/`error_code`/`error_description` links as exchangeable. Exchanging
/// one of those can only ever throw an `AuthException`, which the SDK then
/// republishes on `onAuthStateChange` as a stream error. Returning false for
/// them removes that failure at the source while leaving every legitimate
/// session-bearing callback — signup verification, magic link, recovery and
/// OAuth — on Supabase's normal path.
///
/// A browser's return from Google ([isGoogleWebSignInCallback]) is declined
/// too, whatever it carries: the Google web sign-in exchanges its one-time
/// code itself, through the same SDK, so that the session it authorizes is
/// the one that exchange returned and a failure reaches the screen as a
/// result rather than as a stream error.
bool supabaseShouldExchangeAuthCallback(Uri uri) =>
    classifyAuthCallback(uri) == AuthCallbackKind.session &&
    !isGoogleWebSignInCallback(uri);

/// Whether [uri] is a browser's return from the Google web sign-in: an
/// `http`/`https` page whose path is exactly
/// [SupabaseConfig.googleWebCallbackPath] (a trailing slash aside).
///
/// Decided by the address alone, like [isPasswordRecoveryCallback]. The host
/// is not compared: in a browser this is always the app's own page, whose
/// host is the deployment's. No app deep link (`brokerwallet://`) can match.
bool isGoogleWebSignInCallback(Uri uri) {
  final scheme = uri.scheme.toLowerCase();
  return (scheme == 'https' || scheme == 'http') &&
      _normalizedPath(uri) == SupabaseConfig.googleWebCallbackPath;
}

/// The address Supabase is told to send password-recovery links to.
final Uri _passwordRecoveryCallback =
    Uri.parse(SupabaseConfig.passwordRecoveryCallbackUri);

/// A path with any trailing slash removed, so `/x` and `/x/` compare equal.
String _normalizedPath(Uri uri) {
  final path = uri.path;
  if (path.length > 1 && path.endsWith('/')) {
    return path.substring(0, path.length - 1);
  }
  return path;
}

/// Whether [uri] is the dedicated password-recovery callback.
///
/// Scheme, host and path must all match exactly. Scheme and host are compared
/// case-insensitively because the OS may normalise them; the path is compared
/// exactly, apart from a trailing slash, so no other auth callback can match.
/// No parameter of the link participates, which is what makes this usable on an
/// expired link that carries nothing but an error code.
bool isPasswordRecoveryCallback(Uri uri) =>
    uri.scheme.toLowerCase() == _passwordRecoveryCallback.scheme &&
    uri.host.toLowerCase() == _passwordRecoveryCallback.host &&
    _normalizedPath(uri) == _normalizedPath(_passwordRecoveryCallback);

/// Builds the application-owned event for a callback Supabase will not exchange.
AuthCallbackEvent describeAuthCallback(Uri uri) {
  final kind = classifyAuthCallback(uri);
  final isRecovery = isPasswordRecoveryCallback(uri);

  if (kind != AuthCallbackKind.error) {
    return AuthCallbackEvent(kind: kind, isPasswordRecovery: isRecovery);
  }
  final parameters = _callbackParameters(uri);
  return AuthCallbackEvent(
    kind: kind,
    error: parameters['error'],
    errorCode: parameters['error_code'],
    isPasswordRecovery: isRecovery,
  );
}

/// The single application-level listener for auth deep links.
///
/// This is *not* a second auth authority. It never creates, refreshes or
/// invalidates a session and never touches identity: Supabase still owns every
/// session-bearing callback, `AuthViewModel` still owns application identity and
/// GoRouter still owns navigation. This class only answers one question —
/// "a callback that Supabase ignored just arrived, what kind was it?" — so a
/// feature that is waiting on one can re-read authoritative state.
///
/// It subscribes to `AppLinks()`, which is itself a singleton with one shared
/// broadcast stream, so no second native listener is registered.
///
/// ## Cold start
///
/// [start] runs during `SupabaseBootstrapService.initialize`, before `runApp`,
/// and reads the link the app was launched with right there. Its consumers are
/// view models that only exist once `runApp` has built the provider tree, and
/// a broadcast stream drops an event nobody is listening to. So a callback at
/// the password-recovery address that arrives while nobody listens is held and
/// handed to the first listener (BUG-IOS-RECOVERY-COLDSTART-EXPIRED: an
/// expired recovery link that launched the app was silently lost, because
/// Supabase declines it by design and this was its only route into the app).
///
/// Only that address is held. It is decided by the address alone, like every
/// other recovery ownership decision, with no clock and no parameter, and the
/// only other consumer, Email Change, ignores callbacks at that address. Any
/// other callback that arrives with nobody listening is still dropped, exactly
/// as before. While a listener exists, nothing is held at all.
class AuthCallbackCoordinator {
  AuthCallbackCoordinator._()
      : _testLinks = null,
        _testInitialLink = null;

  /// Test seam: drives the coordinator from a plain stream instead of the
  /// platform channel. [initialLink] stands in for the link the app was
  /// launched with; without it no initial link is read.
  @visibleForTesting
  AuthCallbackCoordinator.forTesting(
    Stream<Uri> links, {
    Future<Uri?> Function()? initialLink,
  })  : _testLinks = links,
        _testInitialLink = initialLink;

  static final AuthCallbackCoordinator instance = AuthCallbackCoordinator._();

  final Stream<Uri>? _testLinks;
  final Future<Uri?> Function()? _testInitialLink;

  late final StreamController<AuthCallbackEvent> _events =
      StreamController<AuthCallbackEvent>.broadcast(onListen: _releaseHeld);

  /// A password-recovery callback that arrived while nobody was listening.
  /// At most one: a launch carries one link, and a later one replaces it.
  AuthCallbackEvent? _heldRecovery;

  StreamSubscription<Uri>? _subscription;
  bool _started = false;
  String? _lastHandled;

  /// Callbacks Supabase did not exchange, already classified.
  Stream<AuthCallbackEvent> get events => _events.stream;

  bool get isStarted => _started;

  /// Begins observing deep links. Safe to call more than once.
  Future<void> start() async {
    if (_started) return;
    _started = true;

    final source = _testLinks ?? AppLinks().uriLinkStream;
    _subscription = source.listen(
      _handle,
      // A deep-link transport failure must never become an unhandled error.
      onError: (Object _, StackTrace __) {},
    );

    final readInitialLink =
        _testLinks == null ? AppLinks().getInitialLink : _testInitialLink;
    if (readInitialLink == null) return;

    // The launching link is replayed on `uriLinkStream` (Android intent; iOS
    // scene connection or open-URL), but a cold start can deliver it before
    // this subscription exists. Reading the initial link once closes that
    // window; `_handle` de-duplicates the overlap.
    try {
      final initial = await readInitialLink();
      if (initial != null) _handle(initial);
    } catch (_) {
      // The platform channel may be unavailable; there is nothing to recover.
    }
  }

  void _handle(Uri uri) {
    // A browser's return from Google belongs to the Google web sign-in
    // (`GoogleWebSignInReturn`), including a cancel that carries only an
    // error; no consumer here may read it as one of its own.
    if (isGoogleWebSignInCallback(uri)) return;

    // Supabase owns session-bearing callbacks. Touching them here would create
    // exactly the competing authority this class exists to avoid.
    if (classifyAuthCallback(uri) == AuthCallbackKind.session) return;

    // The OS can deliver the same intent twice (resume plus initial link).
    final fingerprint = uri.toString();
    if (fingerprint == _lastHandled) return;
    _lastHandled = fingerprint;

    if (_events.isClosed) return;
    final event = describeAuthCallback(uri);
    if (_events.hasListener) {
      _events.add(event);
    } else if (event.isPasswordRecovery) {
      // Cold start: the recovery view model is not built yet (class docs).
      _heldRecovery = event;
    }
  }

  /// Hands a held recovery callback to the first listener, once.
  ///
  /// The listener is already registered when the controller calls this, so the
  /// event reaches it, asynchronously, like any live callback.
  void _releaseHeld() {
    final held = _heldRecovery;
    if (held == null) return;
    _heldRecovery = null;
    _events.add(held);
  }

  /// Releases the subscription. Production never calls this — the coordinator is
  /// process-lifetime — but tests need a deterministic teardown.
  @visibleForTesting
  Future<void> dispose() async {
    await _subscription?.cancel();
    _subscription = null;
    _started = false;
    _lastHandled = null;
    _heldRecovery = null;
    await _events.close();
  }
}
