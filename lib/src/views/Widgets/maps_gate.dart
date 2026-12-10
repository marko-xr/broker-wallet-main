import 'package:broker_wallet/src/common/localization/localization_delegate.dart';
import 'package:broker_wallet/src/config/maps_config.dart';
import 'package:broker_wallet/src/services/maps_runtime.dart';
import 'package:flutter/material.dart';

/// Builds a Google map only while this build may show one
/// ([MapsRuntime.availability]).
///
/// Every `GoogleMap` in the app sits under one of these, so no platform ever
/// creates a map without its key: on iOS that would end the app, on Android
/// and the web it would draw an empty grey map, and either would contact
/// Google for nothing. While the answer is still being worked out (a few
/// milliseconds on a phone, the script load in a browser) the gate shows the
/// surface colour; when Maps is unavailable it shows a calm "Map not
/// available" in the app's own words, and the rest of the screen keeps
/// working.
class MapsGate extends StatefulWidget {
  const MapsGate({
    super.key,
    required this.mapBuilder,
    this.compact = false,
    this.runtime,
  });

  /// Builds the map. Called only while Maps is available.
  final WidgetBuilder mapBuilder;

  /// A small embedded map (a details card): the notice is one short line.
  final bool compact;

  /// For tests; the app uses [MapsRuntime.instance].
  final MapsRuntime? runtime;

  @override
  State<MapsGate> createState() => _MapsGateState();
}

class _MapsGateState extends State<MapsGate> {
  late MapsRuntime _runtime;

  @override
  void initState() {
    super.initState();
    _runtime = widget.runtime ?? MapsRuntime.instance;
    _runtime.resolve();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<MapsAvailability>(
      valueListenable: _runtime.availability,
      builder: (context, availability, _) {
        if (availability.isAvailable) return widget.mapBuilder(context);
        if (availability.pending) {
          return ColoredBox(color: Theme.of(context).colorScheme.surface);
        }
        return MapsUnavailableNotice(compact: widget.compact);
      },
    );
  }
}

/// The controlled state shown in place of a map when this build carries no
/// usable Maps key. Never names a reason or a key: the person can do nothing
/// about either.
class MapsUnavailableNotice extends StatelessWidget {
  const MapsUnavailableNotice({super.key, this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final text = AppLocalizations.of(context).translate('mapNotAvailable');
    final style = Theme.of(context)
        .textTheme
        .bodyMedium
        ?.copyWith(color: colors.onSurfaceVariant);
    return ColoredBox(
      key: const ValueKey('maps-unavailable'),
      color: colors.surfaceContainerHighest,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: compact
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.map_outlined,
                        size: 20, color: colors.onSurfaceVariant),
                    const SizedBox(width: 8),
                    Flexible(child: Text(text, style: style)),
                  ],
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.map_outlined,
                        size: 48, color: colors.onSurfaceVariant),
                    const SizedBox(height: 12),
                    Text(text, style: style, textAlign: TextAlign.center),
                  ],
                ),
        ),
      ),
    );
  }
}
