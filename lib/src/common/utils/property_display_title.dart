/// Composes the property title shown on Details ("Villa" + "Residential").
///
/// The category (Residential, Commercial, Furnished) is an adjective of the
/// unit, so it has to follow the unit's grammar: in Arabic it comes after the
/// noun and agrees with its gender ("فيلا سكنية", "استوديو مفروش"); in
/// English it comes before the noun ("Residential Villa").
abstract final class PropertyDisplayTitle {
  /// Unit types whose Arabic name is feminine (or a non-human plural, which
  /// takes the feminine singular adjective). Keys are the localization keys
  /// of the unit type.
  static const Set<String> _feminineUnitKeys = {
    'apartment',
    'villa',
    'land',
    'farm',
    'bulkRentUnit',
    'bulkSaleUnit',
    'officeSpace',
    'showRoom',
    'offices',
  };

  /// Whether the Arabic category adjective for the unit with localization key
  /// [unitKey] takes its feminine form.
  static bool isFeminineUnit(String unitKey) =>
      _feminineUnitKeys.contains(unitKey);

  /// The title from the already-localized [unit] and [category]; either may be
  /// empty, and the other is then returned alone.
  static String compose({
    required String unit,
    required String category,
    required bool arabic,
  }) {
    if (unit.isEmpty) return category;
    if (category.isEmpty) return unit;
    return arabic ? '$unit $category' : '$category $unit';
  }
}
