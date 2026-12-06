/// The sizes the app's reusable controls share.
///
/// A size lives here only when a *kind* of control has one, so that every
/// control of that kind is the same size and changing it is a one-line edit:
///
///  * a large action (Save, Cancel, Update, Done, a full-width confirm) is
///    [standardButtonHeight] tall;
///  * a compact inline action (a "Show more" toggle) has at least
///    [compactButtonHeight] to tap;
///  * a quick-pick chip has the [chipHorizontalPadding] / [chipVerticalPadding]
///    padding, [chipBorderWidth] border and [chipRadius] corners, and sits
///    [chipSpacing] from the next chip;
///  * nothing a person has to tap is smaller than [minTouchTarget].
///
/// Different kinds are deliberately NOT forced to one size: a chip, a text
/// field, an icon button and a large action each keep their own. Colours,
/// radii of the larger controls and type styles are not sizes and stay with
/// their own components.
class AppControlSizes {
  const AppControlSizes._();

  /// A large primary or secondary action: Save, Cancel, Update, Done, a
  /// full-width confirm.
  static const double standardButtonHeight = 48;

  /// The Save / Cancel pair of the add and edit forms. It is the standard large
  /// action, named separately so the forms read as what they are.
  static const double formActionHeight = standardButtonHeight;

  /// A compact inline action: the "Show more" / "Show less" toggle, a retry or
  /// other small utility link. Smaller than [standardButtonHeight] on purpose.
  static const double compactButtonHeight = 40;

  /// The smallest area a person is asked to hit.
  static const double minTouchTarget = 48;

  /// A single-line form field (the Add forms, Login, Signup, the phone field)
  /// and an account row on Edit Profile: one height, so a field and a row
  /// that stand side by side are the same size. The Search field keeps its own
  /// [searchFieldHeight].
  static const double fieldHeight = 52;

  /// A compact filter chip's visible height (the Search filters). Smaller than a
  /// large action on purpose; the area it answers to is still [minTouchTarget].
  static const double compactChipHeight = 36;

  /// The Search field's visible height at normal text: Flutter's own minimum
  /// interactive size, which a text field is never laid out below. It is reached
  /// with [searchFieldVerticalPadding] above and below the field's one 24 dp text
  /// line (16 sp on the theme's 1.5 line height); a larger system font makes the
  /// line, and so the field, taller.
  static const double searchFieldHeight = 48;

  /// The padding above and below the Search field's text line that makes it
  /// [searchFieldHeight].
  static const double searchFieldVerticalPadding = 12;

  /// The border of a text field that has focus: the thin line the chips draw,
  /// in the theme's primary colour. A border is painted inside the field's
  /// bounds, so its width never changes the field's size.
  static const double focusedFieldBorderWidth = chipBorderWidth;

  /// Padding between a quick-pick chip's border and its label, each side.
  static const double chipHorizontalPadding = 18;

  /// Padding between a quick-pick chip's border and its label, top and bottom.
  static const double chipVerticalPadding = 9;

  /// The border of a quick-pick chip.
  static const double chipBorderWidth = 1.3;

  /// The corner radius of a quick-pick chip: a pill.
  static const double chipRadius = 32;

  /// The gap between chips, both across a row and between rows. A layout that
  /// plans rows of chips has to plan with this same gap.
  static const double chipSpacing = 10;
}
