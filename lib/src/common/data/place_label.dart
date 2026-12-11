/// The short, readable form of a place picked on the map.
///
/// A geocoder's answer repeats itself. On Android its "street" is the whole
/// address line cut at the first Latin comma, so an Arabic line (separated by
/// dashes) arrives complete: Plus Code, area, city and country. The city and the
/// emirate are then added a second and a third time. A label keeps each name
/// once, in the order first seen, without the Plus Code, the country or an
/// "unnamed road".
///
/// The city and the emirate are kept: the map's city filter and Search read them
/// from this saved text.
///
/// Plain Dart, no network: the same call cleans a fresh answer and a text saved
/// long ago.
abstract final class PlaceLabel {
  /// Where one part of an address ends: a comma (also the Arabic one), a line
  /// break, or a dash with spaces around it. A hyphen inside a name stays.
  static final RegExp _partBreak = RegExp(r'[,،\n\r]+|\s+[-–—]+\s+');

  /// A Plus Code (`CG46+R3Q`), whole or short, wherever it sits.
  static final RegExp _plusCode = RegExp(
    r'(?<![A-Za-z0-9])[23456789CFGHJMPQRVWX]{4,8}\+[23456789CFGHJMPQRVWX]{2,3}(?![A-Za-z0-9])',
    caseSensitive: false,
  );

  /// Direction marks a geocoder may put inside a mixed Arabic and Latin line.
  static final RegExp _directionMarks =
      RegExp(r'[\u061C\u200E\u200F\u202A-\u202E\u2066-\u2069]');

  static final RegExp _edgeDashes = RegExp(r'^[\s\-–—]+|[\s\-–—]+$');
  static final RegExp _spaces = RegExp(r'\s+');
  static final RegExp _arabic = RegExp(r'[\u0600-\u06FF]');
  static final RegExp _coordinates = RegExp(
    r'^\s*-?\d{1,3}\.\d+\s*[,،]\s*-?\d{1,3}\.\d+\s*$',
  );

  /// Names that say nothing about a place inside this app: the one country it
  /// covers, and a road without a name.
  static final Set<String> _silent = <String>{
    for (final name in const <String>[
      'United Arab Emirates',
      'UAE',
      'الإمارات العربية المتحدة',
      'الإمارات',
      'Unnamed Road',
      'طريق بدون اسم',
      'طريق غير مسمى',
    ])
      _key(name),
  };

  /// The label made of a geocoder's [parts], in the order given. [country] is
  /// the geocoder's own country name, dropped whatever its language. Returns
  /// [fallback] when no part names anything.
  static String compose(
    Iterable<String?> parts, {
    String? country,
    String fallback = '',
  }) {
    final countryKey = country == null ? '' : _key(country);
    final seen = <String>{};
    final kept = <String>[];

    for (final part in parts) {
      if (part == null) continue;
      final text =
          part.replaceAll(_directionMarks, '').replaceAll(_plusCode, ' ');
      for (final piece in text.split(_partBreak)) {
        final name =
            piece.replaceAll(_spaces, ' ').replaceAll(_edgeDashes, '').trim();
        final key = _key(name);
        if (key.isEmpty || key == countryKey || _silent.contains(key)) continue;
        if (seen.add(key)) kept.add(name);
      }
    }

    if (kept.isEmpty) return fallback;
    return kept.join(kept.any(_arabic.hasMatch) ? '، ' : ', ');
  }

  /// The label of a text already saved on a record. Coordinates are returned as
  /// they are, and so is a text that would otherwise come out empty.
  static String clean(String stored) {
    final text = stored.trim();
    if (isCoordinates(text)) return text;
    return compose(<String>[text], fallback: text);
  }

  /// True when [text] is a latitude and a longitude and nothing else.
  static bool isCoordinates(String text) => _coordinates.hasMatch(text);

  /// A pin written as text, for a place no geocoder could name.
  static String coordinates(double latitude, double longitude) =>
      '${latitude.toStringAsFixed(6)}, ${longitude.toStringAsFixed(6)}';

  /// What makes two names the same one: case, spacing, punctuation, the Arabic
  /// spelling variants and the word "emirate" do not count.
  static String _key(String name) {
    final out = StringBuffer();
    for (final rune in name.runes) {
      // Arabic vowel marks and the stretching tatweel carry no name.
      if ((rune >= 0x064B && rune <= 0x065F) ||
          rune == 0x0670 ||
          rune == 0x0640) {
        continue;
      }
      switch (rune) {
        case 0x0622: // آ
        case 0x0623: // أ
        case 0x0625: // إ
        case 0x0671: // ٱ
          out.writeCharCode(0x0627); // ا
        case 0x0649: // ى
          out.writeCharCode(0x064A); // ي
        case 0x0629: // ة
          out.writeCharCode(0x0647); // ه
        default:
          out.writeCharCode(rune);
      }
    }
    return out
        .toString()
        .toLowerCase()
        .replaceFirst(RegExp(r'^(اماره|emirate of)\s+'), '')
        .replaceFirst(RegExp(r'\s+emirate$'), '')
        .replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '');
  }
}
