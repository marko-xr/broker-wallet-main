// Standard, Satellite and Hybrid, in turn, on the Home map and the location
// picker, with a name in both languages.

import 'dart:convert';
import 'dart:io';

import 'package:broker_wallet/src/constants/map_type_cycle.dart';
import 'package:broker_wallet/src/services/map_camera.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../responsive/r6a_map_fakes.dart';

void main() {
  test('steps Standard, Satellite, Hybrid and back', () {
    expect(MapTypeCycle.next(MapType.normal), MapType.satellite);
    expect(MapTypeCycle.next(MapType.satellite), MapType.hybrid);
    expect(MapTypeCycle.next(MapType.hybrid), MapType.normal);
    // A type outside the cycle starts it again.
    expect(MapTypeCycle.next(MapType.terrain), MapType.normal);
    expect(MapTypeCycle.next(MapType.none), MapType.normal);
  });

  test('each type has its own icon and a name in English and Arabic', () {
    final en = jsonDecode(
            File('lib/src/common/localization/app_en.arb').readAsStringSync())
        as Map<String, dynamic>;
    final ar = jsonDecode(
            File('lib/src/common/localization/app_ar.arb').readAsStringSync())
        as Map<String, dynamic>;
    final icons = <Object>{};
    for (final type in MapTypeCycle.order) {
      final key = MapTypeCycle.labelKeyOf(type);
      expect(en[key], isA<String>(), reason: key);
      expect(ar[key], isA<String>(), reason: key);
      expect((ar[key] as String).trim(), isNotEmpty);
      expect(ar[key], isNot(en[key]));
      icons.add(MapTypeCycle.iconOf(type));
    }
    expect(icons, hasLength(3));
    expect(en['hybridView'], 'Hybrid View');
  });

  test('the Home map opens on Hybrid and its button walks the cycle', () {
    final vm = LayoutMapModel(LayoutMapSource(), LayoutMapDevice());
    addTearDown(vm.dispose);
    expect(vm.mapType, MapType.hybrid);
    vm.toggleMapType();
    expect(vm.mapType, MapType.normal);
    vm.toggleMapType();
    expect(vm.mapType, MapType.satellite);
    vm.toggleMapType();
    expect(vm.mapType, MapType.hybrid);
    // The camera is not touched by a change of base map.
    expect(vm.initialCameraApplied, isFalse);
    expect(MapViewport.referencePhone.width, greaterThan(0));
  });

  test('both screens use the shared cycle, not their own pair', () {
    final picker =
        File('lib/src/views/Widgets/map_picker_view.dart').readAsStringSync();
    final viewModel =
        File('lib/src/views/Screens/home/map/map_viewmodel.dart')
            .readAsStringSync();
    expect(picker, contains('MapTypeCycle.next(_mapType)'));
    expect(viewModel, contains('MapTypeCycle.next(_mapType)'));
    expect(picker, isNot(contains('MapType.normal ? MapType.hybrid')));
    expect(viewModel, isNot(contains('MapType.hybrid ? MapType.normal')));
  });
}
