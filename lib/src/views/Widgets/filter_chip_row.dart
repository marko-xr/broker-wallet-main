import 'dart:math' as math;

import 'package:broker_wallet/src/constants/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:broker_wallet/src/common/localization/localization_delegate.dart';
import 'package:broker_wallet/src/constants/app_control_sizes.dart';
import 'package:broker_wallet/src/data/models/filter_model.dart';

/// The one filter-chip row of the app: Home, Favorites and Search all show it,
/// so the three can never drift apart.
///
/// A row of compact chips that float on the page. Every chip is the same height
/// ([AppControlSizes.compactChipHeight]), chosen or not, in English or Arabic,
/// and each one is handed a full [AppControlSizes.minTouchTarget] of height to
/// be pressed in, so being compact does not make it hard to press.
///
/// A selection never makes the row jump: the room for the check mark opens and
/// closes over the same [transition] as the colours, and the label keeps one
/// weight, so a chip's width, and with it where its neighbours are, glides in
/// both directions. The spacing between chips follows the reading direction and
/// the row starts at the reading edge.
class FilterChipRow extends StatelessWidget {
  final List<FilterModel> filters;
  final void Function(int) onToggle;

  const FilterChipRow({
    super.key,
    required this.filters,
    required this.onToggle,
  });

  /// How long a chip takes to change between chosen and not chosen. Its colours
  /// and the room for its check mark move together.
  static const Duration transition = Duration(milliseconds: 200);

  /// The pace of that change.
  static const Curve curve = Curves.easeInOut;

  /// The least height the row takes: the touch target.
  static const double rowHeight = AppControlSizes.minTouchTarget;

  /// The label's size and its line height, as a multiple of its size.
  static const double labelFontSize = 14;
  static const double labelLineHeight = 1.2;

  /// The height a chip needs for its label at the current text size, never less
  /// than [AppControlSizes.compactChipHeight].
  static double chipHeightOf(BuildContext context) {
    final line =
        MediaQuery.textScalerOf(context).scale(labelFontSize) * labelLineHeight;
    return math.max(
      AppControlSizes.compactChipHeight,
      line + 2 * (_verticalPadding + _borderWidth),
    );
  }

  /// The height the whole row takes: the touch target at normal text, and
  /// enough for the chips when a large font makes them taller.
  static double rowHeightOf(BuildContext context) =>
      math.max(rowHeight, chipHeightOf(context) + 8);

  // A chip is its label line between this much padding and its border.
  static const double _horizontalPadding = 16;
  static const double _verticalPadding = 8;
  static const double _borderWidth = 1;
  static const double _checkSize = 16;
  static const double _checkGap = 6;

  /// The room a chip makes for its check mark when it is chosen: the check and
  /// the gap before it.
  static const double checkRoom = _checkGap + _checkSize;

  @override
  Widget build(BuildContext context) {
    final localization = AppLocalizations.of(context);
    final touchHeight = rowHeightOf(context);

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        children: [
          for (var index = 0; index < filters.length; index++)
            Padding(
              // A chip keeps its own animation however the row changes.
              key: ValueKey<String>(
                  filters[index].labelKey ?? filters[index].label),
              // Direction-aware spacing (mirrors in RTL)
              padding: const EdgeInsetsDirectional.only(
                end: AppControlSizes.chipSpacing,
              ),
              child: _Chip(
                label: filters[index].labelKey != null
                    ? localization.translate(filters[index].labelKey!)
                    : filters[index].label,
                selected: filters[index].selected,
                onTap: () => onToggle(index),
                touchHeight: touchHeight,
              ),
            ),
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({
    required this.label,
    required this.selected,
    required this.onTap,
    required this.touchHeight,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final double touchHeight;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(AppControlSizes.chipRadius);

    return GestureDetector(
      // The taller area around the chip answers to a tap too. The chip's own
      // InkWell, being nearer, takes the taps that land on the chip.
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      onTap: onTap,
      child: SizedBox(
        height: touchHeight,
        child: Center(
          child: Semantics(
            button: true,
            selected: selected,
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: onTap,
                borderRadius: radius,
                child: AnimatedContainer(
                  duration: FilterChipRow.transition,
                  curve: FilterChipRow.curve,
                  // At least the compact height; the label and its padding decide
                  // when a large font needs more. No alignment here: an aligned
                  // Container grows to fill the room it is given, which is the
                  // whole touch target, not the chip.
                  constraints: const BoxConstraints(
                    minHeight: AppControlSizes.compactChipHeight,
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: FilterChipRow._horizontalPadding,
                    vertical: FilterChipRow._verticalPadding,
                  ),
                  decoration: BoxDecoration(
                    color: selected ? AppColors.primaryFill : colors.surface,
                    borderRadius: radius,
                    border: Border.all(
                      color: selected
                          ? AppColors.primaryFill
                          : colors.outline.withValues(alpha: 0.2),
                      width: FilterChipRow._borderWidth,
                    ),
                    boxShadow: selected
                        ? [
                            BoxShadow(
                              color: colors.primary.withValues(alpha: 0.2),
                              blurRadius: 8,
                              offset: const Offset(0, 2),
                            ),
                          ]
                        : [
                            BoxShadow(
                              color: colors.shadow.withValues(alpha: 0.04),
                              blurRadius: 4,
                              offset: const Offset(0, 1),
                            ),
                          ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AnimatedDefaultTextStyle(
                        duration: FilterChipRow.transition,
                        curve: FilterChipRow.curve,
                        style: TextStyle(
                          color: selected ? colors.onBrandFill : colors.onSurface,
                          // One weight for both states: a weight change makes
                          // the label wider, and that is a second jump.
                          fontWeight: FontWeight.w500,
                          fontSize: FilterChipRow.labelFontSize,
                          // A fixed line box: the chip's height must not depend
                          // on the font's own metrics.
                          height: FilterChipRow.labelLineHeight,
                        ),
                        child: Text(label, maxLines: 1, softWrap: false),
                      ),
                      _CheckMark(visible: selected, color: colors.onBrandFill),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The check mark of a chosen chip, and the room it takes.
///
/// The room opens and closes with the animation (its width is the check's width
/// times how far along the animation is) instead of appearing in one frame, so
/// the chips beside it are carried along smoothly. While it is closed nothing is
/// drawn and nothing takes room.
class _CheckMark extends StatelessWidget {
  const _CheckMark({required this.visible, required this.color});

  final bool visible;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: visible ? 1 : 0),
      duration: FilterChipRow.transition,
      curve: FilterChipRow.curve,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(width: FilterChipRow._checkGap),
          Icon(
            Icons.check_rounded,
            size: FilterChipRow._checkSize,
            color: color,
          ),
        ],
      ),
      builder: (context, progress, check) {
        if (progress <= 0) return const SizedBox.shrink();
        return ClipRect(
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            widthFactor: progress,
            heightFactor: 1,
            child: Opacity(
              opacity: progress > 1 ? 1.0 : progress,
              child: check,
            ),
          ),
        );
      },
    );
  }
}
