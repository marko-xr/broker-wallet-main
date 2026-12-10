import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

/// The base maps the map-type button steps through, in order: Standard,
/// Satellite, Hybrid, then Standard again. Shared by the Home map and the
/// location picker so both behave alike. Terrain is left out: the UAE is flat
/// enough that it adds nothing a broker needs.
///
/// All three are Google's standard base maps, available on Android, iOS and
/// the web with the same key and no Map ID.
abstract final class MapTypeCycle {
  static const List<MapType> order = [
    MapType.normal,
    MapType.satellite,
    MapType.hybrid,
  ];

  /// The type a tap on the button switches to.
  static MapType next(MapType current) {
    final at = order.indexOf(current);
    return order[(at < 0 ? 0 : at + 1) % order.length];
  }

  /// The icon of [type]. The button shows the icon of [next], the type a tap
  /// switches to, as it always has.
  static IconData iconOf(MapType type) => switch (type) {
        MapType.satellite => Icons.satellite_alt,
        MapType.hybrid => Icons.layers_outlined,
        _ => Icons.map_outlined,
      };

  /// The localization key that names [type].
  static String labelKeyOf(MapType type) => switch (type) {
        MapType.satellite => 'satelliteView',
        MapType.hybrid => 'hybridView',
        _ => 'normalView',
      };
}
