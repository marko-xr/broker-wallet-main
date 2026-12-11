import 'package:broker_wallet/src/constants/app_button_styles.dart';
import 'package:broker_wallet/src/constants/app_colors.dart';
import 'package:broker_wallet/src/views/Widgets/loading_label.dart';
import 'package:flutter/material.dart';
import 'package:fluttertoast/fluttertoast.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:broker_wallet/src/views/Widgets/map_picker_view.dart';
import 'package:broker_wallet/src/common/data/picked_location_gate.dart';
import 'package:broker_wallet/src/common/data/place_label.dart';
import 'package:broker_wallet/src/common/localization/localization_delegate.dart';
import 'package:broker_wallet/src/constants/app_control_sizes.dart';
import 'package:broker_wallet/src/constants/constants.dart';

// Abstract interface for ViewModels that support location
abstract class LocationCapableViewModel {
  bool get hasSelectedLocation;
  bool get isLocationLoading => false;
  LatLng? get selectedLocation;
  Future<void> setSelectedLocation(LatLng location, BuildContext context);
}

class PickUpInputWidget extends StatefulWidget {
  final String value;
  final ValueChanged<String> onChanged;
  final String hint;
  final AppLocalizations localization;
  final LocationCapableViewModel?
      viewModel; // Optional ViewModel for location features

  const PickUpInputWidget({
    required this.value,
    required this.onChanged,
    required this.hint,
    required this.localization,
    this.viewModel,
  });

  @override
  State<PickUpInputWidget> createState() => _PickUpInputWidgetState();
}

class _PickUpInputWidgetState extends State<PickUpInputWidget> {
  /// The location row of the Offer, Owner, Office and Watchman forms.
  ///
  /// Nobody types here, so it is one filled field that opens the map wherever it
  /// is tapped, with a soft pill naming the action at its end. A picked place is
  /// shown inside the same field as its short name ([PlaceLabel]) on up to two
  /// lines, told apart by the filled pin and not by a second box. Coordinates
  /// appear only for a pin that has no name.
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final vm = widget.viewModel;
    final picked = vm?.hasSelectedLocation == true;
    final VoidCallback? open = vm == null || vm.isLocationLoading
        ? null
        : () {
            // This is not a text field: put away the keyboard of the field
            // that had it before the map covers the form.
            FocusManager.instance.primaryFocus?.unfocus();
            _openMapPicker(context, vm);
          };

    return Material(
      color: AppInputStyle.fill(colors),
      borderRadius: BorderRadius.circular(AppInputStyle.fieldRadius),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: open,
        // The field grows when a place is picked; ease it instead of jumping.
        child: AnimatedSize(
          duration: MediaQuery.of(context).disableAnimations
              ? Duration.zero
              : const Duration(milliseconds: 200),
          curve: Curves.easeOut,
          alignment: AlignmentDirectional.topStart,
          child: ConstrainedBox(
            constraints:
                const BoxConstraints(minHeight: AppControlSizes.fieldHeight),
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(10, 2, 8, 2),
              child: LayoutBuilder(
                builder: (context, constraints) => Row(
                  children: [
                    Icon(
                      picked ? Icons.location_on : Icons.location_on_outlined,
                      color: picked
                          ? colors.primary
                          : AppInputStyle.icon(colors, focused: false),
                      size: 25,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: vm != null && vm.hasSelectedLocation
                            ? _pickedPlace(colors, vm)
                            : _emptyPlace(colors),
                      ),
                    ),
                    if (vm != null) ...[
                      const SizedBox(width: 8),
                      ConstrainedBox(
                        constraints:
                            BoxConstraints(maxWidth: constraints.maxWidth / 2),
                        child: _mapAction(context, colors, vm, open),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// No pin yet: the hint, or the text an older record already carries.
  Widget _emptyPlace(ColorScheme colors) {
    final text = PlaceLabel.clean(widget.value);
    return Text(
      text.isEmpty ? widget.hint : text,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: text.isEmpty
          ? AppTextStyles.hintText
              .copyWith(color: AppInputStyle.filledHint(colors))
          : AppTextStyles.bodyText,
    );
  }

  Widget _pickedPlace(ColorScheme colors, LocationCapableViewModel vm) {
    final place = vm.selectedLocation;
    final name = PlaceLabel.clean(widget.value);
    final named = name.isNotEmpty && !PlaceLabel.isCoordinates(name);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          widget.localization.translate('locationSelected'),
          style: AppTextStyles.bodyText.copyWith(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: colors.tertiary,
          ),
        ),
        if (named) ...[
          const SizedBox(height: 2),
          Text(
            name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.bodyText,
          ),
        ] else if (place != null) ...[
          const SizedBox(height: 2),
          Text(
            PlaceLabel.coordinates(place.latitude, place.longitude),
            // Latitude then longitude in Arabic too: a right-to-left line
            // would swap the two numbers.
            textDirection: TextDirection.ltr,
            style: AppTextStyles.bodyText,
          ),
        ],
      ],
    );
  }

  /// "Map", or "Edit" once a place is picked: a tinted pill with no outline,
  /// drawn smaller than the field so it sits inside it, and still answering to a
  /// full touch target.
  Widget _mapAction(BuildContext context, ColorScheme colors,
      LocationCapableViewModel vm, VoidCallback? open) {
    return TextButton.icon(
      onPressed: open,
      style: TextButton.styleFrom(
        foregroundColor: colors.tertiary,
        backgroundColor: colors.primary.withValues(alpha: 0.12),
        shape: AppButtonStyles.pillShape,
        minimumSize: const Size(0, AppControlSizes.compactChipHeight),
        tapTargetSize: MaterialTapTargetSize.padded,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        textStyle: AppTextStyles.buttonText.copyWith(fontSize: 13),
      ),
      icon: vm.isLocationLoading
          ? SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                semanticsLabel: loadingSemanticsLabel(context),
                strokeWidth: 2,
                color: colors.tertiary,
              ),
            )
          : Icon(
              vm.hasSelectedLocation ? Icons.edit_outlined : Icons.map_outlined,
              size: 18,
            ),
      label: Text(
        vm.hasSelectedLocation
            ? widget.localization.translate('edit')
            : widget.localization.translate('map'),
        textAlign: TextAlign.center,
      ),
    );
  }

  Future<void> _openMapPicker(
      BuildContext context, LocationCapableViewModel vm) async {
    final selectedLocation = await Navigator.of(context).push<LatLng>(
      MaterialPageRoute(
        builder: (context) => MapPickerView(
          initialLocation: vm.selectedLocation,
          title: widget.localization.translate('selectPickupLocation'),
        ),
      ),
    );

    if (selectedLocation == null || !context.mounted) return;

    // The one place a pin picked on the map enters a form (Offer, Owner,
    // Office, Watchman). A position that could not be in the UAE is turned away
    // with a short message, and the form keeps the pickup location it had.
    await PickedLocationGate.admit(
      latitude: selectedLocation.latitude,
      longitude: selectedLocation.longitude,
      accept: () => vm.setSelectedLocation(selectedLocation, context),
      reject: _showOutsideUae,
    );
  }

  void _showOutsideUae() {
    Fluttertoast.showToast(
      msg: widget.localization.translate('pickupLocationOutsideUae'),
      toastLength: Toast.LENGTH_SHORT,
      gravity: ToastGravity.BOTTOM,
      timeInSecForIosWeb: 1,
      backgroundColor: Colors.red,
      textColor: Colors.white,
    );
  }
}
