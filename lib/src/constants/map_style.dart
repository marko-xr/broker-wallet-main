import 'package:flutter/material.dart';

/// The value for `GoogleMap.style` under this theme: a dark base map in the
/// app's own greens when the app is dark, and Google's default otherwise.
String? mapStyleOf(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark ? _darkMapStyle : null;

const _darkMapStyle = '''
[
  {"elementType": "geometry", "stylers": [{"color": "#1b2321"}]},
  {"elementType": "labels.text.fill", "stylers": [{"color": "#afbcb8"}]},
  {"elementType": "labels.text.stroke", "stylers": [{"color": "#0f1413"}]},
  {"featureType": "administrative", "elementType": "geometry.stroke",
   "stylers": [{"color": "#4a5754"}]},
  {"featureType": "poi", "elementType": "geometry",
   "stylers": [{"color": "#1d2825"}]},
  {"featureType": "poi", "elementType": "labels.text.fill",
   "stylers": [{"color": "#8c9c97"}]},
  {"featureType": "poi.park", "elementType": "geometry",
   "stylers": [{"color": "#152a22"}]},
  {"featureType": "road", "elementType": "geometry",
   "stylers": [{"color": "#2f3b38"}]},
  {"featureType": "road", "elementType": "geometry.stroke",
   "stylers": [{"color": "#161c1b"}]},
  {"featureType": "road.highway", "elementType": "geometry",
   "stylers": [{"color": "#3d4d49"}]},
  {"featureType": "transit", "elementType": "geometry",
   "stylers": [{"color": "#232c2a"}]},
  {"featureType": "water", "elementType": "geometry",
   "stylers": [{"color": "#0b1517"}]},
  {"featureType": "water", "elementType": "labels.text.fill",
   "stylers": [{"color": "#5f7773"}]}
]
''';
