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
  })  : _selection = selection ?? MapsConfig.buildSelection(),
        _nativeStatus = nativeStatus ?? readNativeMapsStatus,
        _webLoader = webLoader ?? loadGoogleMapsForWeb,
        _isWeb = isWeb ?? kIsWeb;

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

  /// What every map listens to.
  final ValueNotifier<MapsAvailability> availability =
      ValueNotifier(const MapsAvailability.pending());

  Future<MapsAvailability>? _resolving;

  /// Works the answer out, once; later calls return the same answer. Never
  /// throws.
  Future<MapsAvailability> resolve() => _resolving ??= _resolve();

  Future<MapsAvailability> _resolve() async {
    final MapsAvailability result;
    try {
      result = await _decide();
    } catch (_) {
      return _publish(const MapsAvailability.unavailable(
          MapsUnavailableReason.nativeStatusUnreadable));
    }
    return _publish(result);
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
    return MapsConfig.decideNative(selected, await _nativeStatus());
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

/// Reads the native status over [MapsRuntime.channel]. Null when the host has
/// no such channel (an older native build, a desktop host, a test).
Future<MapsNativeStatus?> readNativeMapsStatus() async {
  try {
    final reply = await MapsRuntime.channel
        .invokeMapMethod<String, Object?>('status')
        .timeout(const Duration(seconds: 3));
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
