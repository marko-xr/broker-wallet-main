import 'package:broker_wallet/src/services/web_maps_load_result.dart';

export 'package:broker_wallet/src/services/web_maps_load_result.dart';

/// Phones load the maps SDK natively: there is no script to load, and no web
/// key is ever compiled into a phone build.
Future<WebMapsLoadResult> loadGoogleMapsForWeb({
  void Function()? onAuthFailure,
}) async =>
    WebMapsLoadResult.noKey;
