import 'dart:io';

import 'package:broker_wallet/src/services/map_camera.dart';
import 'package:flutter_test/flutter_test.dart';

/// iOS draws the Google Maps compass in the map's top-right corner. With no
/// padding it sat under the status bar on the Home map and under the search
/// bar in the location picker (simulator, 2026-12-11): a rotated map could not
/// be turned back to north. The full-screen maps now get a top padding on iOS
/// only, and every camera the Home map is given is shifted so that what it
/// shows is unchanged.
void main() {
  group('mapCompassTopPadding', () {
    test('iOS app: the compass starts below the controls', () {
      expect(
        mapCompassTopPadding(isIOSApp: true, controlsBottom: 230),
        230,
      );
    });

    test('Android and web: no padding, as before', () {
      expect(
        mapCompassTopPadding(isIOSApp: false, controlsBottom: 230),
        0,
      );
    });

    test('a meaningless height gives no padding', () {
      for (final value in [0.0, -12.0, double.nan, double.infinity]) {
        expect(
          mapCompassTopPadding(isIOSApp: true, controlsBottom: value),
          0,
          reason: '$value',
        );
      }
    });
  });

  group('MapFraming.underTopPadding', () {
    const camera = MapCameraTarget(latitude: 25.0, longitude: 55.3, zoom: 7.4);
    const viewport = MapViewport(width: 440, height: 956);

    test('no padding: the same camera', () {
      expect(MapFraming.underTopPadding(camera, 0), same(camera));
      expect(MapFraming.underTopPadding(camera, -5), same(camera));
      expect(MapFraming.underTopPadding(camera, double.nan), same(camera));
    });

    test('keeps the zoom and the longitude, and moves the target south', () {
      final shifted = MapFraming.underTopPadding(camera, 230);
      expect(shifted.zoom, camera.zoom);
      expect(shifted.longitude, camera.longitude);
      expect(shifted.latitude, lessThan(camera.latitude));
    });

    // A padded map draws its target in the middle of the part below the
    // padding: padding / 2 lower than the map's middle. The old target must
    // then still be exactly in the map's middle, where it was without padding.
    for (final zoom in [4.0, 7.4, 12.0, 18.0]) {
      for (final padding in [120.0, 230.0, 300.0]) {
        test('zoom $zoom, padding $padding: the view does not move', () {
          final original =
              MapCameraTarget(latitude: 25.2, longitude: 55.27, zoom: zoom);
          final shifted = MapFraming.underTopPadding(original, padding);
          final point = MapFraming.project(
            shifted,
            viewport,
            original.latitude,
            original.longitude,
          );
          // Projected with the target at the map's middle; the padded map
          // draws its target padding / 2 lower, so add that back.
          final drawnAt = point.y + padding / 2;
          expect(drawnAt, closeTo(viewport.height / 2, 1e-6));
          expect(point.x, closeTo(viewport.width / 2, 1e-6));
        });
      }
    }

    test('the UAE opening frame shows the same cities with the padding', () {
      const phone = MapViewport(
        width: 440,
        height: 956,
        top: 62 + 132,
        bottom: 72,
        left: 16,
        right: 16,
      );
      final frame = UaeMapFraming.fit(phone);
      const padding = 62.0 + 128 + 40;
      final shifted = MapFraming.underTopPadding(frame, padding);
      for (final city in const [
        (24.47, 54.38), // Abu Dhabi
        (25.34, 56.36), // Khor Fakkan
        (24.21, 55.76), // Al Ain
        (25.79, 55.94), // Ras Al Khaimah
      ]) {
        final before = UaeMapFraming.project(frame, phone, city.$1, city.$2);
        final after = UaeMapFraming.project(shifted, phone, city.$1, city.$2);
        expect(after.x, closeTo(before.x, 1e-6));
        expect(after.y + padding / 2, closeTo(before.y, 1e-6));
      }
      expect(shifted.zoom, frame.zoom);
    });
  });

  group('wiring', () {
    String squash(String path) =>
        File(path).readAsStringSync().replaceAll(RegExp(r'\s+'), ' ');

    test('Home map: padded on iOS, and every camera it gets is shifted', () {
      final view = squash('lib/src/views/Screens/home/map/map_view.dart');
      expect(
          view.contains('final mapTopPadding = mapCompassTopPadding('), isTrue);
      expect(
          view.contains(
              'isIOSApp: !kIsWeb && Theme.of(context).platform == TargetPlatform.iOS'),
          isTrue);
      expect(
          view.contains('controlsBottom: MediaQuery.paddingOf(context).top + '
              'statusTop + MapFilterStatusLine.height'),
          isTrue);
      expect(view.contains('mapTopPadding: mapTopPadding, ),'), isTrue);
      expect(view.contains('padding: EdgeInsets.only(top: mapTopPadding),'),
          isTrue);

      final model = squash('lib/src/views/Screens/home/map/map_viewmodel.dart');
      expect(
          model
              .contains('MapFraming.underTopPadding(_camera.initial(viewport), '
                  'mapTopPadding)'),
          isTrue);
      expect(
          model.contains('final target = MapFraming.underTopPadding('
              'plan.target, _mapTopPadding);'),
          isTrue);
    });

    test(
        'location picker: padded below its top buttons on iOS, and every '
        'camera it gets is shifted', () {
      final picker = squash('lib/src/views/Widgets/map_picker_view.dart');
      expect(
          picker.contains('double get _mapTopPadding => mapCompassTopPadding( '
              'isIOSApp: !kIsWeb && Theme.of(context).platform == '
              'TargetPlatform.iOS, controlsBottom: 80 + 40 + 8, );'),
          isTrue);
      expect(picker.contains('padding: EdgeInsets.only(top: _mapTopPadding),'),
          isTrue);
      // The opening view, "my location" and a searched place.
      expect(
          picker
              .contains('target: _underPadding( initialCameraPosition.target, '
                  'initialCameraPosition.zoom, ),'),
          isTrue);
      expect(
          picker.contains(
              'CameraUpdate.newLatLngZoom(_underPadding(currentLocation, 18.0),'),
          isTrue);
      expect(picker.contains('target: _underPadding(location, 12.0),'), isTrue);
      // No camera reaches the map without the shift.
      expect('newLatLngZoom('.allMatches(picker).length, 1);
      // The constant opening view, newCameraPosition and its position, and the
      // shifted opening view.
      expect('CameraPosition('.allMatches(picker).length, 4);
    });
  });
}
