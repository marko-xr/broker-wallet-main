import 'dart:async';

import 'package:broker_wallet/src/config/maps_config.dart';
import 'package:broker_wallet/src/services/web_maps_loader.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Asks the native build which Maps key it carries. Only whether one is
/// present, and for which environment: the key never crosses to Dart.
typedef MapsNativeStatusReader = Future<MapsNativeStatus?> Function();

/// Loads the Maps JavaScript API in a browser.
typedef MapsWebLoader = Future<WebMapsLoadResult> Function({
  void Function()? onAuthFailure,
});

/// Decides, once per run, whether this build may show Google Maps, and tells
/// every map in the app.
///
/// A map widget is created only while [availability] says available
/// (`MapsGate`). Otherwise the app shows its controlled "map not available"
/// state and everything else keeps working: places, filters by list, forms,
/// details. Nothing here ever reads, logs or returns a key.
class MapsRuntime {
  MapsRuntime({
    ({MapsEnvironment? environment, MapsUnavailableReason? reason})?
        selection,
    MapsNativeStatusReader? nativeStatus,
    MapsWebLoader? webLoader,
    bool? isWeb,
    List<Duration> nativeRetryDelays = defaultNativeRetryDelays,
  })  : _selection = selection ?? MapsConfig.buildSelection(),
        _nativeStatus = nativeStatus ?? readNativeMapsStatus,
        _webLoader = webLoader ?? loadGoogleMapsForWeb,
        _isWeb = isWeb ?? kIsWeb,
        _nativeRetryDelays = nativeRetryDelays;

  /// The pauses before asking the native build again when it has not
  /// answered (or could not be asked yet). Its answer never changes during a
  /// run, so a missing answer is always "not yet", never "no": a debug start
  /// on a phone keeps the platform thread busy for seconds (2026-12-11, a
  /// Samsung S24 Ultra answered after more than 3 s), and an iOS host may
  /// register the channel just after Dart starts.
  static const List<Duration> defaultNativeRetryDelays = [
    Duration(seconds: 1),
    Duration(seconds: 2),
    Duration(seconds: 4),
  ];

  /// The app's one instance.
  static MapsRuntime instance = MapsRuntime();

  /// The channel the Android and iOS hosts answer on (MainActivity.kt,
  /// AppDelegate.swift).
  static const MethodChannel channel =
      MethodChannel('com.nmodigital.brokerwallet/maps_config');

  final ({MapsEnvironment? environment, MapsUnavailableReason? reason})
      _selection;
  final MapsNativeStatusReader _nativeStatus;
  final MapsWebLoader _webLoader;
  final bool _isWeb;
  final List<Duration> _nativeRetryDelays;

  /// What every map listens to.
  final ValueNotifier<MapsAvailability> availability =
      ValueNotifier(const MapsAvailability.pending());

  Future<MapsAvailability>? _resolving;

  /// Works the answer out, once; later calls return the same answer. Never
  /// throws. The one exception: when the native build never answered, the
  /// next call (the next map that opens) asks again instead of keeping a
  /// "no" that was only a "not yet".
  Future<MapsAvailability> resolve() => _resolving ??= _resolve();

  Future<MapsAvailability> _resolve() async {
    MapsAvailability result;
    try {
      result = await _decide();
    } catch (_) {
      result = const MapsAvailability.unavailable(
          MapsUnavailableReason.nativeStatusUnreadable);
    }
    if (result.reason == MapsUnavailableReason.nativeStatusUnreadable) {
      _resolving = null;
    }
    return _publish(result);
  }

  /// Asks the native build, again after each of [_nativeRetryDelays] while it
  /// gives no answer. The maps stay in their neutral pending state meanwhile.
  Future<MapsNativeStatus?> _askNative() async {
    for (var attempt = 0;; attempt++) {
      MapsNativeStatus? status;
      try {
        status = await _nativeStatus();
      } catch (_) {
        status = null;
      }
      if (status != null || attempt >= _nativeRetryDelays.length) {
        return status;
      }
      if (kDebugMode) {
        debugPrint('Broker Wallet Maps: native status not answered yet '
            '(attempt ${attempt + 1}); asking again');
      }
      await Future<void>.delayed(_nativeRetryDelays[attempt]);
    }
  }

  Future<MapsAvailability> _decide() async {
    final selected = _selection.environment;
    if (selected == null) {
      return MapsAvailability.unavailable(_selection.reason!);
    }
    if (_isWeb) {
      final loaded = await _webLoader(onAuthFailure: _onWebAuthFailure);
      return switch (loaded) {
        WebMapsLoadResult.loaded => MapsAvailability.available(selected),
        WebMapsLoadResult.noKey => const MapsAvailability.unavailable(
            MapsUnavailableReason.webKeyMissing),
        WebMapsLoadResult.failed => const MapsAvailability.unavailable(
            MapsUnavailableReason.webScriptFailed),
      };
    }
    return MapsConfig.decideNative(selected, await _askNative());
  }

  /// Google refused the web key after the script loaded: maps already on
  /// screen are replaced by the unavailable state.
  void _onWebAuthFailure() {
    _publish(const MapsAvailability.unavailable(
        MapsUnavailableReason.webAuthFailed));
  }

  MapsAvailability _publish(MapsAvailability value) {
    if (kDebugMode && value.isUnavailable && availability.value != value) {
      // A reason name only: never a key, never a value of a define.
      debugPrint('Broker Wallet Maps: $value');
    }
    availability.value = value;
    return value;
  }

  /// Makes every map in a test see [value] without any platform being asked.
  @visibleForTesting
  static void debugSetAvailability(MapsAvailability value) {
    final runtime = MapsRuntime(
      selection: (environment: null, reason: MapsUnavailableReason.notSelected),
    );
    runtime._resolving = Future.value(value);
    runtime.availability.value = value;
    instance = runtime;
  }

  /// Puts back a fresh instance that works the answer out from the build.
  @visibleForTesting
  static void debugReset() => instance = MapsRuntime();
}

/// How long one native question may take. Generous on purpose: the answer is
/// read from the app's own manifest / Info.plist, so a slow reply means a busy
/// platform thread (a debug start), not a missing answer.
const Duration nativeMapsStatusTimeout = Duration(seconds: 10);

/// Reads the native status over [MapsRuntime.channel]. Null when the host has
/// no such channel (an older native build, a desktop host, a test) or did not
/// answer within [timeout]; [MapsRuntime] then asks again.
Future<MapsNativeStatus?> readNativeMapsStatus({
  Duration timeout = nativeMapsStatusTimeout,
}) async {
  try {
    final reply = await MapsRuntime.channel
        .invokeMapMethod<String, Object?>('status')
        .timeout(timeout);
    if (reply == null) return null;
    final environment = reply['environment'];
    final keyConfigured = reply['keyConfigured'];
    return MapsNativeStatus(
      environment: environment is String ? environment : '',
      keyConfigured: keyConfigured == true,
    );
  } on MissingPluginException {
    return null;
  } on PlatformException {
    return null;
  } on TimeoutException {
    return null;
  }
}
