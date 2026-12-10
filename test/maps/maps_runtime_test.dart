// MapsRuntime decides once per run whether a map may be created, and is the
// only place that asks the native build or loads the web script.

import 'package:broker_wallet/src/config/maps_config.dart';
import 'package:broker_wallet/src/services/maps_runtime.dart';
import 'package:broker_wallet/src/services/web_maps_load_result.dart';
import 'package:flutter_test/flutter_test.dart';

({MapsEnvironment? environment, MapsUnavailableReason? reason}) _selected(
        MapsEnvironment environment) =>
    (environment: environment, reason: null);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(MapsRuntime.debugReset);

  test('without a selection, neither the native side nor the web is asked',
      () async {
    var nativeCalls = 0;
    var webCalls = 0;
    final runtime = MapsRuntime(
      selection: (environment: null, reason: MapsUnavailableReason.notSelected),
      nativeStatus: () async {
        nativeCalls++;
        return null;
      },
      webLoader: ({onAuthFailure}) async {
        webCalls++;
        return WebMapsLoadResult.loaded;
      },
      isWeb: false,
    );

    final result = await runtime.resolve();

    expect(result.reason, MapsUnavailableReason.notSelected);
    expect(runtime.availability.value, result);
    expect(nativeCalls, 0);
    expect(webCalls, 0);
  });

  test('an isolated acceptance build asks nothing either', () async {
    var asked = 0;
    final runtime = MapsRuntime(
      selection: (
        environment: null,
        reason: MapsUnavailableReason.isolatedAcceptanceBuild
      ),
      nativeStatus: () async {
        asked++;
        return null;
      },
      isWeb: false,
    );
    expect((await runtime.resolve()).reason,
        MapsUnavailableReason.isolatedAcceptanceBuild);
    expect(asked, 0);
  });

  test('a phone asks the native build once and keeps the answer', () async {
    var calls = 0;
    final runtime = MapsRuntime(
      selection: _selected(MapsEnvironment.development),
      nativeStatus: () async {
        calls++;
        return const MapsNativeStatus(
            environment: 'development', keyConfigured: true);
      },
      isWeb: false,
    );

    expect(runtime.availability.value.pending, isTrue);
    final first = await runtime.resolve();
    final second = await runtime.resolve();

    expect(first.isAvailable, isTrue);
    expect(identical(first, second), isTrue);
    expect(calls, 1);
  });

  test('a native failure ends unavailable, never thrown', () async {
    final runtime = MapsRuntime(
      selection: _selected(MapsEnvironment.production),
      nativeStatus: () async => throw StateError('boom'),
      isWeb: false,
    );
    final result = await runtime.resolve();
    expect(result.reason, MapsUnavailableReason.nativeStatusUnreadable);
  });

  group('web', () {
    test('a loaded script makes Maps available', () async {
      final runtime = MapsRuntime(
        selection: _selected(MapsEnvironment.development),
        webLoader: ({onAuthFailure}) async => WebMapsLoadResult.loaded,
        isWeb: true,
      );
      expect((await runtime.resolve()).environment,
          MapsEnvironment.development);
    });

    test('no key compiled in is unavailable', () async {
      final runtime = MapsRuntime(
        selection: _selected(MapsEnvironment.production),
        webLoader: ({onAuthFailure}) async => WebMapsLoadResult.noKey,
        isWeb: true,
      );
      expect((await runtime.resolve()).reason,
          MapsUnavailableReason.webKeyMissing);
    });

    test('a failed script is unavailable', () async {
      final runtime = MapsRuntime(
        selection: _selected(MapsEnvironment.production),
        webLoader: ({onAuthFailure}) async => WebMapsLoadResult.failed,
        isWeb: true,
      );
      expect((await runtime.resolve()).reason,
          MapsUnavailableReason.webScriptFailed);
    });

    test('Google refusing the key later replaces the maps on screen',
        () async {
      void Function()? authFailure;
      final runtime = MapsRuntime(
        selection: _selected(MapsEnvironment.development),
        webLoader: ({onAuthFailure}) async {
          authFailure = onAuthFailure;
          return WebMapsLoadResult.loaded;
        },
        isWeb: true,
      );
      expect((await runtime.resolve()).isAvailable, isTrue);
      expect(authFailure, isNotNull);

      authFailure!();

      expect(runtime.availability.value.reason,
          MapsUnavailableReason.webAuthFailed);
    });
  });

  group('readNativeMapsStatus', () {
    const channel = MapsRuntime.channel;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    test('reads the environment and whether a key is present', () async {
      String? method;
      messenger.setMockMethodCallHandler(channel, (call) async {
        method = call.method;
        return {'environment': 'production', 'keyConfigured': true};
      });
      final status = await readNativeMapsStatus();
      expect(method, 'status');
      expect(status!.environment, 'production');
      expect(status.keyConfigured, isTrue);
    });

    test('a malformed reply never reads as configured', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        return {'environment': 7, 'keyConfigured': 'yes'};
      });
      final status = await readNativeMapsStatus();
      expect(status!.environment, '');
      expect(status.keyConfigured, isFalse);
    });

    test('a host without the channel answers null', () async {
      expect(await readNativeMapsStatus(), isNull);
    });
  });

  test('debugSetAvailability makes every map see the given answer', () async {
    MapsRuntime.debugSetAvailability(
        const MapsAvailability.available(MapsEnvironment.development));
    expect(MapsRuntime.instance.availability.value.isAvailable, isTrue);
    expect((await MapsRuntime.instance.resolve()).isAvailable, isTrue);
  });
}
