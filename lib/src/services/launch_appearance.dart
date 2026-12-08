import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter/services.dart';

/// Tells Android (12 and later) which appearance the app uses, so the launch
/// screen the system draws before Flutter starts matches it. Android remembers
/// the answer between launches. iOS offers no such control.
abstract final class LaunchAppearance {
  static const MethodChannel _channel =
      MethodChannel('broker_wallet/appearance');

  static Future<void> apply(ThemeMode mode) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _channel.invokeMethod<void>('setNightMode', mode.name);
    } catch (_) {
      // Only the next launch screen depends on it.
    }
  }
}
