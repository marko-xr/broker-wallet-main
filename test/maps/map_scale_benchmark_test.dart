// Map scale measurement with synthetic places (no account, no network, no
// Google). It measures the parts of the Home map the app owns: filtering in
// memory, grouping places at one spot into one marker, and drawing and
// publishing the markers through MapViewViewModel's real pipeline. What the
// Google Maps SDK itself does with the markers is device work and is NOT
// measured here.
//
// The map shows one signed-in broker's own Offers, Owners, Offices and
// Watchmen, so the number of markers grows with that broker's records, not
// with the number of app users. The bounds below are deliberately generous:
// they catch an accidental quadratic step, not a few milliseconds.
//
// Results are printed as `MAP-SCALE ...` lines (docs/GOOGLE_MAPS_KEYS.md,
// "Performance").

import 'dart:math';

import 'package:broker_wallet/src/constants/location_filter.dart';
import 'package:broker_wallet/src/services/map_filter.dart';
import 'package:broker_wallet/src/services/map_filter_controller.dart';
import 'package:broker_wallet/src/services/map_location_data.dart';
import 'package:broker_wallet/src/views/Screens/home/map/map_viewmodel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../responsive/r6a_map_fakes.dart';

const _cities = ['Dubai', 'Abu Dhabi', 'Sharjah', 'Ajman', 'Ras Al Khaimah'];
const _types = [
  LocationFilter.offers,
  LocationFilter.owners,
  LocationFilter.offices,
  LocationFilter.watchmen,
];

/// [count] places spread over the UAE's populated band, deterministic. About
/// one in five shares its building (the same coordinates) with another place,
/// as towers do.
List<CachedLocationData> synthetic(int count, {int seed = 42}) {
  final random = Random(seed);
  final places = <CachedLocationData>[];
  for (var i = 0; i < count; i++) {
    final shared = i > 0 && random.nextInt(5) == 0;
    final base = shared ? places[random.nextInt(places.length)] : null;
    final type = _types[i % _types.length];
    places.add(CachedLocationData(
      id: 'synthetic-$i',
      title: 'Place $i',
      address: '',
      latitude: base?.latitude ?? 24.2 + random.nextDouble() * 1.6,
      longitude: base?.longitude ?? 54.3 + random.nextDouble() * 1.9,
      type: type,
      city: _cities[i % _cities.length],
      transaction: type == LocationFilter.offers
          ? (i.isEven ? MapTransaction.rent : MapTransaction.sale)
          : null,
      price: type == LocationFilter.offers ? 30000.0 + (i * 37) % 900000 : null,
    ));
  }
  return places;
}

int _groups(Iterable<CachedLocationData> places) => places
    .map((p) =>
        ClusteredLocationInfo.coordinateKey(LatLng(p.latitude, p.longitude)))
    .toSet()
    .length;

class _SyntheticSource extends LayoutMapSource {
  _SyntheticSource(this.places);
  final List<CachedLocationData> places;
  @override
  Future<List<CachedLocationData>> load() async {
    reads++;
    return places;
  }
}

void main() {
  group('filtering and grouping in memory', () {
    for (final count in [1000, 10000, 50000]) {
      test('$count places', () {
        final places = synthetic(count);
        final controller = MapFilterController();

        final watch = Stopwatch()..start();
        controller.setRecords(places);
        final load = watch.elapsedMicroseconds;

        watch.reset();
        controller.setEntityType(LocationFilter.offers);
        controller.setTransaction(MapTransaction.rent);
        controller.setPriceRange(
            MapPriceRange.fromBounds(min: 100000, max: 500000));
        controller.setPriceMode(MapPriceMode.lowest);
        controller.setCity('Dubai');
        final filters = watch.elapsedMicroseconds;
        final visible = controller.visible.length;

        watch.reset();
        controller.clear();
        final markers = _groups(controller.visible);
        final grouping = watch.elapsedMicroseconds;

        // ignore: avoid_print
        print('MAP-SCALE filter places=$count markers=$markers '
            'load=${load ~/ 1000}ms fiveFilters=${filters ~/ 1000}ms '
            'visibleAfterFilters=$visible clearAndGroup=${grouping ~/ 1000}ms');

        expect(controller.visible, hasLength(count));
        expect(markers, lessThan(count));
        expect(visible, lessThan(count));
        // Generous: tens of milliseconds are expected on a workstation.
        expect(load + filters + grouping, lessThan(5 * 1000 * 1000));
      });
    }
  });

  group('drawing and publishing the markers', () {
    for (final count in [1000, 10000]) {
      testWidgets('$count places', (tester) async {
        final places = synthetic(count);
        final expectedMarkers = _groups(places);
        late LayoutMapModel vm;
        final watch = Stopwatch();

        Future<void> until(bool Function() done) async {
          await tester.runAsync(() async {
            final limit = Stopwatch()..start();
            while (!done() && limit.elapsed.inSeconds < 120) {
              await Future<void>.delayed(const Duration(milliseconds: 5));
            }
          });
        }

        watch.start();
        await tester.runAsync(() async {
          vm = LayoutMapModel(_SyntheticSource(places), LayoutMapDevice());
        });
        // First draw: pins are rendered once per kind and size, then reused.
        await until(() => vm.filteredMarkers.length == expectedMarkers);
        final firstDraw = watch.elapsedMilliseconds;
        expect(vm.filteredMarkers, hasLength(expectedMarkers));
        // Marker identity is the spot, so ids are unique and stable.
        final idsBefore = vm.filteredMarkers.map((m) => m.markerId).toSet();
        expect(idsBefore, hasLength(expectedMarkers));

        // A filter change redraws from cached pins.
        final offerMarkers =
            _groups(places.where((p) => p.type == LocationFilter.offers));
        watch.reset();
        await tester.runAsync(() async {
          vm.setEntityType(LocationFilter.offers);
        });
        await until(() => vm.filteredMarkers.length == offerMarkers);
        final filterDraw = watch.elapsedMilliseconds;
        expect(vm.filteredMarkers, hasLength(offerMarkers));

        // Back to everything: the very same marker ids come back.
        await tester.runAsync(() async {
          vm.clearFilters();
        });
        await until(() => vm.filteredMarkers.length == expectedMarkers);
        expect(vm.filteredMarkers.map((m) => m.markerId).toSet(), idsBefore);

        // ignore: avoid_print
        print('MAP-SCALE draw places=$count markers=$expectedMarkers '
            'firstDraw=${firstDraw}ms offersOnlyRedraw=${filterDraw}ms '
            'offerMarkers=$offerMarkers');

        vm.dispose();
        expect(firstDraw, lessThan(60 * 1000));
      });
    }
  });
}
