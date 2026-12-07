import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// What a list screen shows when it has nothing to list, and when it could not
/// load: one look for every list (Brokers, Offices, Owners, Watchmen, Offers,
/// Requests), so the same situation never looks different from one screen to
/// the next. The loading state is `ListLoadingIndicator`.
///
/// Both fill 50 % of the screen height and centre their content, so the message
/// sits where the list would start, and both scroll if a large system font
/// makes the content taller than that.
class _ListStateLayout extends StatelessWidget {
  const _ListStateLayout({
    required this.circleColor,
    required this.icon,
    required this.title,
    required this.titleColor,
    required this.message,
    this.action,
  });

  final Color circleColor;
  final Widget icon;
  final String title;
  final Color titleColor;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final texts = theme.textTheme;

    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.5,
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: circleColor,
                  shape: BoxShape.circle,
                ),
                child: icon,
              ),
              const SizedBox(height: 16),
              Text(
                title,
                style: texts.titleLarge?.copyWith(
                  color: titleColor,
                  fontWeight: FontWeight.bold,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                message,
                style: texts.bodyMedium?.copyWith(
                  color: colors.onSurface.withValues(alpha: 0.6),
                  height: 1.5,
                ),
                textAlign: TextAlign.center,
              ),
              if (action != null) ...[
                const SizedBox(height: 16),
                action!,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// A list with nothing in it. Give it a Material [icon] or an [iconAsset]
/// (an SVG drawn in the primary colour), a [title], a [message], and an
/// optional [action] such as "show all".
class ListEmptyState extends StatelessWidget {
  const ListEmptyState({
    super.key,
    this.icon,
    this.iconAsset,
    required this.title,
    required this.message,
    this.action,
  }) : assert(
          icon != null || iconAsset != null,
          'Give an icon or an iconAsset',
        );

  final IconData? icon;
  final String? iconAsset;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return _ListStateLayout(
      circleColor: colors.primary.withValues(alpha: 0.1),
      icon: iconAsset != null
          ? SvgPicture.asset(
              iconAsset!,
              width: 48,
              height: 48,
              colorFilter: ColorFilter.mode(colors.primary, BlendMode.srcIn),
            )
          : Icon(icon, size: 48, color: colors.primary),
      title: title,
      titleColor: colors.onSurface,
      message: message,
      action: action,
    );
  }
}

/// A list that could not be loaded.
class ListErrorState extends StatelessWidget {
  const ListErrorState({
    super.key,
    required this.title,
    required this.message,
    this.action,
  });

  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return _ListStateLayout(
      circleColor: colors.error.withValues(alpha: 0.1),
      icon: Icon(Icons.wifi_off_rounded, size: 48, color: colors.error),
      title: title,
      titleColor: colors.error,
      message: message,
      action: action,
    );
  }
}
