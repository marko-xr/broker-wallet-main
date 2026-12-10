import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:broker_wallet/src/services/web_maps_load_result.dart';

export 'package:broker_wallet/src/services/web_maps_load_result.dart';

/// The browser key for the Maps JavaScript API, chosen at compile time by
/// `BW_MAPS_ENV` (docs/GOOGLE_MAPS_KEYS.md, "Environment contract").
///
/// Both names are read inside one constant expression, so the compiler keeps
/// only the selected key in the web bundle: a build for development never
/// contains the production key, even when the define file names both. There
/// is no fallback between them, and the retired `GOOGLE_MAPS_WEB_API_KEY` is
/// never read for a key.
///
/// The key is public by design. It is safe only because Google Cloud restricts
/// it to this web app's own origins (HTTP referrers) and to the Maps JavaScript
/// API.
const String _environment = String.fromEnvironment('BW_MAPS_ENV');
const String _key = _environment == 'production'
    ? String.fromEnvironment('BW_MAPS_WEB_API_KEY_PRODUCTION')
    : _environment == 'development'
        ? String.fromEnvironment('BW_MAPS_WEB_API_KEY_DEVELOPMENT')
        : '';

/// The id of the one script element this app adds.
const String _scriptId = 'bw-google-maps-js';

Future<WebMapsLoadResult>? _loading;

/// Loads the Maps JavaScript API once, before any map is made. Called only
/// after the shared selection allowed Maps ([MapsConfig.buildSelection]).
///
/// A second call returns the first call's result, and a page that already has
/// `google.maps` (or this app's script tag) is never given a second copy.
/// [onAuthFailure] runs if Google later refuses the key (`gm_authFailure`,
/// Google's documented global hook): wrong origin, API restriction or billing.
/// A slow or failed load never blocks the app for long.
Future<WebMapsLoadResult> loadGoogleMapsForWeb({
  void Function()? onAuthFailure,
}) {
  return _loading ??= _load(onAuthFailure);
}

Future<WebMapsLoadResult> _load(void Function()? onAuthFailure) async {
  if (_key.isEmpty) return WebMapsLoadResult.noKey;

  if (onAuthFailure != null) {
    globalContext['gm_authFailure'] = (() => onAuthFailure()).toJS;
  }

  if (_mapsPresent()) return WebMapsLoadResult.loaded;

  final document = globalContext['document'] as JSObject;
  final existing =
      document.callMethod<JSAny?>('getElementById'.toJS, _scriptId.toJS);
  if (existing != null) {
    // Added by an earlier page life (hot restart): wait for it, do not add
    // another.
    return _waitForMaps();
  }

  final done = Completer<WebMapsLoadResult>();
  void loaded(JSAny? _) {
    if (!done.isCompleted) {
      done.complete(
          _mapsPresent() ? WebMapsLoadResult.loaded : WebMapsLoadResult.failed);
    }
  }

  void failed(JSAny? _) {
    if (!done.isCompleted) done.complete(WebMapsLoadResult.failed);
  }

  final script =
      document.callMethod<JSObject>('createElement'.toJS, 'script'.toJS);
  script['id'] = _scriptId.toJS;
  script['async'] = true.toJS;
  script['src'] = Uri.https('maps.googleapis.com', '/maps/api/js', {
    'key': _key,
  }).toString().toJS;
  script['onload'] = loaded.toJS;
  script['onerror'] = failed.toJS;
  (document['head'] as JSObject).callMethod<JSAny?>('appendChild'.toJS, script);
  return done.future.timeout(
    const Duration(seconds: 8),
    onTimeout: () => WebMapsLoadResult.failed,
  );
}

bool _mapsPresent() {
  final google = globalContext['google'];
  // isA, not `is`: a Dart type test on a JS value differs between the
  // JavaScript and WebAssembly compilers.
  return google.isA<JSObject>() && (google as JSObject)['maps'] != null;
}

Future<WebMapsLoadResult> _waitForMaps() async {
  for (var i = 0; i < 40; i++) {
    if (_mapsPresent()) return WebMapsLoadResult.loaded;
    await Future<void>.delayed(const Duration(milliseconds: 200));
  }
  return WebMapsLoadResult.failed;
}
