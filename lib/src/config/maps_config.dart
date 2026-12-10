/// Which Google Maps environment a build uses, and whether Maps may run at all.
///
/// The contract (docs/GOOGLE_MAPS_KEYS.md, "Environment contract") is one
/// compile-time selection for every platform:
///
///     --dart-define=BW_MAPS_ENV=development   or   =production
///
/// The selection is not a key. Each platform's build reads its own key for the
/// selected environment from its own git-ignored file and puts only that one
/// key into the artifact: Gradle into the Android manifest, an Xcode build
/// phase into the built iOS Info.plist, and the Dart compiler into the web
/// bundle. Nothing falls back: no selection means no Maps, and a selection
/// whose key is missing stops the native build instead of shipping a blank
/// map. The build type (debug, profile, release) never implies production.
///
/// Maps is deliberately independent of `BW_DEPLOYMENT_ENV` (the backend's
/// public-release check) and of `SUPABASE_URL`: every build class talks to the
/// one production Supabase project, while the Maps key must follow the signing
/// certificate or web origin the key is restricted to.
library;

/// The two Maps environments. Each has one restricted key per platform in the
/// Google Cloud project `broker-wallet`.
enum MapsEnvironment {
  /// Debug-certificate Android builds, local iOS builds, and the web on
  /// `localhost:8080` / `127.0.0.1:8080`.
  development,

  /// Play-signed Android installs, TestFlight / App Store, and
  /// `app.brokerwallet.ae`.
  production,
}

/// Why a build shows the controlled "map not available" state instead of a
/// map. Logged by name in debug builds only; never shown to the person, and
/// never carrying a key.
enum MapsUnavailableReason {
  /// `BW_MAPS_ENV` was not passed. The normal state of a build that does not
  /// need Maps (unit tests, auth acceptance, the email-only configuration).
  notSelected,

  /// `BW_MAPS_ENV` holds something other than `development` or `production`.
  invalidEnvironment,

  /// `BW_ACCEPTANCE_ISOLATED=true`: an isolated local acceptance build, which
  /// must not contact any external service.
  isolatedAcceptanceBuild,

  /// `SUPABASE_URL` points at a loopback stack: a local isolated backend.
  localBackend,

  /// The retired `GOOGLE_MAPS_WEB_API_KEY` define was passed. Its value is
  /// never used: it is the pre-2026-12-11 name and may hold an old key.
  legacyWebDefine,

  /// The native build carries no key (built without the selection, or by a
  /// toolchain that skipped the injection step).
  nativeKeyMissing,

  /// The native build was configured for another environment than the Dart
  /// code (a stale Xcode build, for example).
  nativeEnvironmentMismatch,

  /// The native side could not be asked (no channel on this platform).
  nativeStatusUnreadable,

  /// Web: no key was compiled in for the selected environment.
  webKeyMissing,

  /// Web: the Maps JavaScript API script failed or timed out.
  webScriptFailed,

  /// Web: Google refused the key (wrong origin, API restriction, billing).
  webAuthFailed,
}

/// What the app knows about Maps right now.
final class MapsAvailability {
  const MapsAvailability._(this.environment, this.reason, this.pending);

  /// Not decided yet (the native check or the web script is still running).
  const MapsAvailability.pending() : this._(null, null, true);

  /// Maps may be shown, with the key of [environment].
  const MapsAvailability.available(MapsEnvironment environment)
      : this._(environment, null, false);

  /// Maps must not be created; show the unavailable state instead.
  const MapsAvailability.unavailable(MapsUnavailableReason reason)
      : this._(null, reason, false);

  final MapsEnvironment? environment;
  final MapsUnavailableReason? reason;
  final bool pending;

  bool get isAvailable => environment != null;
  bool get isUnavailable => reason != null;

  @override
  bool operator ==(Object other) =>
      other is MapsAvailability &&
      other.environment == environment &&
      other.reason == reason &&
      other.pending == pending;

  @override
  int get hashCode => Object.hash(environment, reason, pending);

  @override
  String toString() => pending
      ? 'MapsAvailability.pending'
      : isAvailable
          ? 'MapsAvailability.available(${environment!.name})'
          : 'MapsAvailability.unavailable(${reason!.name})';
}

/// What the native build reports about the key it carries. The key itself is
/// never returned to Dart.
final class MapsNativeStatus {
  const MapsNativeStatus({
    required this.environment,
    required this.keyConfigured,
  });

  /// The environment the native build injected a key for; empty when none.
  final String environment;

  /// Whether a key is present in the manifest / Info.plist.
  final bool keyConfigured;
}

abstract final class MapsConfig {
  /// The selection, exactly as passed. Not a secret.
  static const String selectedEnvironment =
      String.fromEnvironment('BW_MAPS_ENV');

  /// Set by the isolated local acceptance kit (`tool/acceptance/`).
  static const bool acceptanceIsolated =
      bool.fromEnvironment('BW_ACCEPTANCE_ISOLATED');

  /// Whether the retired define was passed. Only the fact is compiled in, not
  /// the value: the comparison is folded at compile time.
  static const bool legacyWebDefineSet =
      String.fromEnvironment('GOOGLE_MAPS_WEB_API_KEY') != '';

  static const String _supabaseUrl = String.fromEnvironment('SUPABASE_URL');

  /// `development` and `production`, exactly; anything else (other case,
  /// spaces, `prod`, `release`) is invalid rather than guessed at.
  static MapsEnvironment? parseEnvironment(String raw) => switch (raw) {
        'development' => MapsEnvironment.development,
        'production' => MapsEnvironment.production,
        _ => null,
      };

  /// Whether [url] is a local stack on this machine (or the Android emulator's
  /// alias for it).
  static bool isLoopbackBackend(String url) {
    final host = Uri.tryParse(url.trim())?.host.toLowerCase() ?? '';
    return host == 'localhost' ||
        host == '127.0.0.1' ||
        host == '::1' ||
        host == '[::1]' ||
        host == '10.0.2.2';
  }

  /// The decision every platform shares, before any platform is asked.
  /// Returns the environment to use, or the reason Maps stays off.
  static ({MapsEnvironment? environment, MapsUnavailableReason? reason})
      buildSelection({
    String environment = selectedEnvironment,
    bool isolated = acceptanceIsolated,
    String supabaseUrl = _supabaseUrl,
    bool legacyWebDefine = legacyWebDefineSet,
  }) {
    if (isolated) {
      return (environment: null, reason: MapsUnavailableReason.isolatedAcceptanceBuild);
    }
    if (supabaseUrl.isNotEmpty && isLoopbackBackend(supabaseUrl)) {
      return (environment: null, reason: MapsUnavailableReason.localBackend);
    }
    if (legacyWebDefine) {
      return (environment: null, reason: MapsUnavailableReason.legacyWebDefine);
    }
    if (environment.isEmpty) {
      return (environment: null, reason: MapsUnavailableReason.notSelected);
    }
    final parsed = parseEnvironment(environment);
    if (parsed == null) {
      return (environment: null, reason: MapsUnavailableReason.invalidEnvironment);
    }
    return (environment: parsed, reason: null);
  }

  /// Combines the build selection with what the native build reports.
  static MapsAvailability decideNative(
    MapsEnvironment selected,
    MapsNativeStatus? status,
  ) {
    if (status == null) {
      return const MapsAvailability.unavailable(
          MapsUnavailableReason.nativeStatusUnreadable);
    }
    if (!status.keyConfigured) {
      return const MapsAvailability.unavailable(
          MapsUnavailableReason.nativeKeyMissing);
    }
    if (parseEnvironment(status.environment) != selected) {
      return const MapsAvailability.unavailable(
          MapsUnavailableReason.nativeEnvironmentMismatch);
    }
    return MapsAvailability.available(selected);
  }
}
