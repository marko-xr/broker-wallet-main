import 'package:broker_wallet/src/views/Widgets/save_cancel_buttons.dart';
import 'package:broker_wallet/src/common/data/room_count.dart';
import 'package:broker_wallet/src/common/enums/add_offers_mode.dart';
import 'package:broker_wallet/src/data/models/ScreensModel/offers_model.dart';
import 'package:flutter/material.dart';
import 'package:broker_wallet/src/common/input/input_formatters.dart';
import 'package:broker_wallet/src/views/Widgets/app_text_field.dart';
import 'package:broker_wallet/src/views/Widgets/app_value_text_field.dart';
import 'package:broker_wallet/src/views/Widgets/back_arrow_button.dart';
import 'package:broker_wallet/src/views/Widgets/expandable_area_chips.dart';
import 'package:broker_wallet/src/views/Widgets/follow_up_reminder_field.dart';
import 'package:broker_wallet/src/views/Widgets/input_phone_validation.dart';
import 'package:broker_wallet/src/views/Widgets/selectable_chip.dart';
import 'package:broker_wallet/src/views/Widgets/media_upload_widget.dart';
import 'package:broker_wallet/src/views/Widgets/pickup_location_widget.dart';
import 'package:broker_wallet/src/views/Widgets/plan_attachment_section.dart';
import 'package:broker_wallet/src/views/Widgets/plan_attachment_selection.dart';
import 'package:provider/provider.dart';
import 'package:broker_wallet/src/common/localization/localization_delegate.dart';
import 'package:broker_wallet/src/constants/app_colors.dart';
import 'package:broker_wallet/src/constants/app_control_sizes.dart';
import 'package:broker_wallet/src/constants/constants.dart';
import 'package:broker_wallet/src/common/utils/images.dart';
import 'package:broker_wallet/src/viewmodels/AddScreens/add_offers_viewmodel.dart';
import 'package:broker_wallet/src/views/Widgets/unsaved_form_guard.dart';

class AddOffersView extends StatelessWidget {
  final AddOffersMode mode;
  final String? offerId;
  final OfferModel? offerData;
  final AddOffersViewModel? viewModel;

  const AddOffersView({
    super.key,
    this.mode = AddOffersMode.add,
    this.offerId,
    this.offerData,
    this.viewModel,
  });

  @override
  Widget build(BuildContext context) {
    final localization = AppLocalizations.of(context);
    return ChangeNotifierProvider(
      create: (_) => viewModel ?? AddOffersViewModel(
        mode: mode,
        offerId: offerId,
        offerData: offerData,
      ),
      child: Consumer<AddOffersViewModel>(
        builder: (context, vm, _) {
          final theme = Theme.of(context);
          final colors = theme.colorScheme;

          return Scaffold(
            backgroundColor: colors.formPage,
            resizeToAvoidBottomInset: false, // Prevent keyboard from moving
            appBar: AppBar(
              leading: BackArrowButton(onPressed: () => vm.cancel(context)),
              title: Text(
                  vm.isEditMode
                      ? localization.translate('editOffer')
                      : localization.translate('addOffer'),
                  style: AppTextStyles.appBarTitle),
              centerTitle: true,
              elevation: 0,
              backgroundColor: colors.formPage,
            ),
            body: UnsavedFormGuard(
              draft: vm.draft,
              saving: vm.isLoading,
              onLeave: () => vm.cancel(context),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  // Detect keyboard visibility
                  final keyboardHeight = MediaQuery.of(context).viewInsets.bottom;
                  // Save rests on the keyboard only while a field still fits
                  // above it; otherwise it stays hidden while typing.
                  final showActions = keyboardHeight == 0 ||
                      SaveCancelButtons.fitsAboveKeyboard(context,
                          bodyHeight: constraints.maxHeight,
                          keyboard: keyboardHeight);

                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      // Scrollable content. With the keyboard open it ends
                      // above the actions, so a focused field is never
                      // scrolled in behind them.
                      Positioned.fill(
                        bottom: keyboardHeight > 0
                            ? keyboardHeight +
                                (showActions
                                    ? SaveCancelButtons.heightOf(context)
                                    : 0)
                            : 0,
                        child: SingleChildScrollView(
                          padding: EdgeInsets.only(
                            left: 16,
                            right: 16,
                            top: 8,
                            bottom: keyboardHeight > 0
                                ? 20
                                : SaveCancelButtons.clearanceOf(context),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              FormDraftNoticeBanner(vm.draft),
                              // Rent/Sell tab
                              _RentSellTabs(
                                tab: vm.tab,
                                onChanged: vm.setTab,
                                localization: localization,
                              ),
                              // What the property is first, then its size and
                              // price, then where it is, its media, and last the
                              // contact and the broker's own notes.
                              const SizedBox(height: 18),
                              _Label(localization
                                  .translate('typeOfOfferPropertiesAlt')),
                              _TypeChips(
                                type: vm.propertyType,
                                onSelect: vm.setPropertyType,
                                localization: localization,
                              ),
                              // Dynamic label and chips for specific property type
                              if (vm.propertyType != null) ...[
                                const SizedBox(height: 18),
                                // Dynamic label and chips for specific property type
                                _Label(
                                  localization
                                      .translate('selectSpecificPropertyFor')
                                      .replaceFirst(
                                          '{propertyType}',
                                          localization.translate(
                                              _propertyTypeLabel(
                                                  vm.propertyType))),
                                ),
                                _SpecificPropertyTypeChips(
                                  types: vm
                                      .getSpecificPropertyTypes(vm.propertyType),
                                  selected: vm.selectedSpecificPropertyType,
                                  onSelect: vm.selectSpecificPropertyType,
                                  localization: localization,
                                ),
                              ],

                              // Conditional rooms and bathrooms sections
                              if (_shouldShowRoomsAndBaths(
                                  vm.selectedSpecificPropertyType)) ...[
                                const SizedBox(height: 18),
                                _Label(localization.translate('numberOfRooms')),
                                _NumbersRow(
                                  count: RoomCount.orMore,
                                  selected: vm.rooms,
                                  onSelect: vm.selectRooms,
                                  lastIsOrMore: true,
                                ),
                                const SizedBox(height: 18),
                                _Label(
                                    localization.translate('numberOfBathrooms')),
                                _NumbersRow(
                                  count: 6,
                                  selected: vm.baths,
                                  onSelect: vm.selectBaths,
                                ),
                              ],
                              const SizedBox(height: 18),
                              _Label(localization.translate('squareFootage')),
                              _SquareFootageBox(
                                value: vm.squareFootage,
                                onChanged: vm.setSquareFootage,
                                hint: localization.translate('squareFootageHint'),
                              ),
                              const SizedBox(height: 18),
                              _Label(localization.translate('priceRange')),
                              Row(
                                children: [
                                  Expanded(
                                    child: _PriceBox(
                                      value: vm.minPrice,
                                      onChanged: (v) => vm.minPrice = v,
                                      hint:
                                          localization.translate('minimumPrice'),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: _PriceBox(
                                      value: vm.maxPrice,
                                      onChanged: (v) => vm.maxPrice = v,
                                      hint:
                                          localization.translate('maximumPrice'),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 18),
                              _Label(localization.translate('selectTheCity')),
                              _CityChips(
                                cities: vm.cities,
                                selected: vm.selectedCity,
                                onSelect: vm.selectCity,
                                localization: localization,
                              ),
                              const SizedBox(height: 18),
                              _Label(localization.translate('locationDescription')),
                              _LocationInput(
                                value: vm.location,
                                onChanged: (v) => vm.location = v,
                                hint: localization.translate('locationHint'),
                              ),
                              const SizedBox(height: 18),
                              _Label(localization.translate('locationOnMap')),
                              PickUpInputWidget(
                                value: vm.pickUpLocation,
                                onChanged: vm.setPickUpLocation,
                                hint:
                                    localization.translate('pickUpLocationHint'),
                                localization: localization,
                                viewModel:
                                    vm, // Pass the ViewModel for location features
                              ),
                              const SizedBox(height: 18),
                              _Label(localization.translate('uploadMedia')),
                              MediaUploadWidget(
                                selectedFiles: vm.selectedFiles,
                                existingFileUrls: vm.uploadedFileUrls,
                                onSelectMedia: () => vm.selectMedia(context),
                                onRemoveFile: vm.removeFile,
                                onRemoveExistingFile: vm.removeUploadedFile,
                                onClearAll: vm.clearAllFiles,
                                isUploading: vm.isUploading,
                                localization: localization,
                                // Standardized to 3 items max; "+N more" opens
                                // the rest, so every item stays reachable.
                                maxDisplayFiles: vm.mediaDisplayCount,
                                showUploadButton:
                                    false, // Disable upload button - we save immediately
                                showImagePreview:
                                    false, // Standardized to match owners
                                hintText:
                                    localization.translate('uploadMediaHint'),
                                offerMedia: vm.usesOfferMediaItems
                                    ? vm.offerMediaItems
                                    : null,
                                onRemoveOfferMedia: vm.removeOfferMediaAt,
                                onRetryOfferMedia: vm.retryOfferMediaAt,
                                onShowAllMedia: vm.showAllMedia,
                              ),
                              // The land / plot plan: its own optional attachment,
                              // apart from the photos and videos above.
                              if (vm.planAttachment case final plan?) ...[
                                const SizedBox(height: 18),
                                _Label(localization
                                    .translate('planAttachmentTitle')),
                                PlanAttachmentSection(
                                  view: plan.view,
                                  localization: localization,
                                  onSelect: () =>
                                      selectPlanAttachment(context, plan),
                                  onRemove: plan.removeSelection,
                                  onKeep: plan.keepExisting,
                                  // The Offer itself is already saved: Save sends
                                  // the plan again under the same upload id.
                                  onRetry: () => vm.save(context),
                                ),
                              ],
                              const SizedBox(height: 18),
                              _Label(localization.translate('phoneNumber')),
                              PhoneInputWidget(
                                countryCode: vm.countryCode,
                                value: vm.phone,
                                onChanged: vm.setPhone,
                                localization: localization,
                                phoneError: vm.phoneError,
                                showError: vm.phone.isNotEmpty,
                                filled: true,
                              ),
                              const SizedBox(height: 18),
                              _Label(localization.translate('notes')),
                              _NotesBox(
                                value: vm.notes,
                                onChanged: (v) => vm.notes = v,
                                hint: localization.translate('notesHint'),
                              ),
                              // On Add only: a saved record's reminder is
                              // changed on its Details screen.
                              if (!vm.isEditMode) ...[
                                const SizedBox(height: 18),
                                _Label(
                                    localization.translate('followUpReminder')),
                                FollowUpReminderField(
                                  draft: vm.reminder,
                                  onChanged: vm.setReminder,
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),

                      // Floating actions: nothing behind them. With the
                      // keyboard open they sit just above it, so Save stays
                      // in reach while typing.
                      if (showActions)
                        Positioned(
                          bottom: keyboardHeight,
                          left: 0,
                          right: 0,
                          child: SaveCancelButtons(
                            pageColor: colors.formPage,
                            isLoading: vm.isLoading,
                            isEnabled: vm.hasAnyContent,
                            isEditMode: mode == AddOffersMode.edit,
                            onSave: () => vm.save(context),
                            onCancel: () => vm.cancel(context),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          );
        },
      ),
    );
  }
}

// ----- WIDGETS (Reusable/Atomic) -----

class _RentSellTabs extends StatelessWidget {
  final OffersTab tab;
  final ValueChanged<OffersTab> onChanged;
  final AppLocalizations localization;

  const _RentSellTabs({
    required this.tab,
    required this.onChanged,
    required this.localization,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      height: 50, // Increased from 50
      padding: const EdgeInsets.all(4), // Reduced from 5
      decoration: BoxDecoration(
        color: colors.primary.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(28),
      ),
      child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              onTap: () => onChanged(OffersTab.rent),
              child: Container(
                decoration: BoxDecoration(
                  color: tab == OffersTab.rent
                      ? colors.brandFill
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(26), // Adjusted to match
                ),
                alignment: Alignment.center,
                child: Text(
                  localization.translate('rent'),
                  style: AppTextStyles.tabText.copyWith(
                    color:
                        tab == OffersTab.rent ? Colors.white : colors.onSurface,
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: GestureDetector(
              onTap: () => onChanged(OffersTab.sell),
              child: Container(
                decoration: BoxDecoration(
                  color: tab == OffersTab.sell
                      ? colors.brandFill
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(26), // Adjusted to match
                ),
                alignment: Alignment.center,
                child: Text(
                  localization.translate('sale'),
                  style: AppTextStyles.tabText.copyWith(
                    color:
                        tab == OffersTab.sell ? Colors.white : colors.onSurface,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Label extends StatelessWidget {
  final String text;
  const _Label(this.text);
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(bottom: 7, start: 2),
      child: Text(
        text,
        style: AppTextStyles.sectionLabel,
      ),
    );
  }
}

class _CityChips extends StatelessWidget {
  final List<String> cities;
  final String selected;
  final ValueChanged<String> onSelect;
  final AppLocalizations localization;
  const _CityChips({
    required this.cities,
    required this.selected,
    required this.onSelect,
    required this.localization,
  });

  @override
  Widget build(BuildContext context) {
    if (selected.isEmpty) {
      // Show main city chips
      return Wrap(
        spacing: AppControlSizes.chipSpacing,
        runSpacing: AppControlSizes.chipSpacing,
        children: cities.map((c) {
          return SelectableChip(
            key: ValueKey<String>('city-chip-$c'),
            label: localization.translate(_cityLocalizationKey(c)),
            isSelected: false,
            onTap: () => onSelect(c),
          );
        }).toList(),
      );
    } else {
      // Show selected city with areas - updated for multiple selection
      return Consumer<AddOffersViewModel>(
        builder: (context, vm, _) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  ClearableChip(
                    key: const ValueKey<String>('city-pill'),
                    clearKey: const ValueKey<String>('city-pill-clear'),
                    label:
                        localization.translate(_cityLocalizationKey(selected)),
                    onClear: () => onSelect(""),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              // Areas selection - the shared catalog, three rows until expanded
              ExpandableAreaChips(
                city: selected,
                selectedAreas: vm.selectedAreas,
                onToggleArea: vm.selectArea,
                localization: localization,
              ),
            ],
          );
        },
      );
    }
  }
}

class _LocationInput extends StatelessWidget {
  final String value;
  final ValueChanged<String> onChanged;
  final String hint;

  const _LocationInput({
    required this.value,
    required this.onChanged,
    required this.hint,
  });

  @override
  Widget build(BuildContext context) {
    return AppValueTextField(
      style: AppFieldStyle.flat,
      leadingBuilder: (color) =>
          Icon(Icons.location_on_outlined, color: color, size: 25),
      hint: hint,
      value: value,
      onChanged: onChanged,
    );
  }
}

class _PriceBox extends StatelessWidget {
  final String value;
  final ValueChanged<String> onChanged;
  final String hint;

  const _PriceBox({
    required this.value,
    required this.onChanged,
    required this.hint,
  });

  @override
  Widget build(BuildContext context) {
    return AppValueTextField(
      style: AppFieldStyle.flat,
      horizontalPadding: 16,
      leadingGap: 10,
      leadingBuilder: (color) => Image.asset(
        AppImages.uaeDirham,
        width: 18,
        height: 18,
        color: color,
      ),
      keyboardType: TextInputType.number,
      // Arabic digits typed on an Arabic keyboard become the Latin digits the
      // app stores.
      inputFormatters: const [DigitNormalizingFormatter()],
      hint: hint,
      value: value,
      onChanged: onChanged,
    );
  }
}

class _SquareFootageBox extends StatelessWidget {
  final String value;
  final ValueChanged<String> onChanged;
  final String hint;

  const _SquareFootageBox({
    required this.value,
    required this.onChanged,
    required this.hint,
  });

  @override
  Widget build(BuildContext context) {
    return AppValueTextField(
      style: AppFieldStyle.flat,
      horizontalPadding: 16,
      leadingGap: 10,
      leadingBuilder: (color) =>
          Icon(Icons.square_foot, size: 22, color: color),
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: AppInputFormatters.decimal(),
      suffix: Text(
        AppLocalizations.of(context).translate('squareFootageUnit'),
        style: AppTextStyles.hintText.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
      hint: hint,
      value: value,
      onChanged: onChanged,
    );
  }
}

class _NotesBox extends StatelessWidget {
  final String value;
  final ValueChanged<String> onChanged;
  final String hint;

  const _NotesBox({
    required this.value,
    required this.onChanged,
    required this.hint,
  });

  @override
  Widget build(BuildContext context) {
    return AppValueTextField(
      style: AppFieldStyle.flat,
      minLines: 3,
      maxLines: 7,
      hint: hint,
      value: value,
      onChanged: onChanged,
    );
  }
}

class _TypeChips extends StatelessWidget {
  final PropertyType? type; // Made nullable
  final ValueChanged<PropertyType> onSelect;
  final AppLocalizations localization;
  const _TypeChips(
      {required this.type, required this.onSelect, required this.localization});
  @override
  Widget build(BuildContext context) {
    List<MapEntry<PropertyType, String>> types = [
      MapEntry(PropertyType.commercial, localization.translate('commercial')),
      MapEntry(PropertyType.residential, localization.translate('residential')),
      MapEntry(PropertyType.furnished, localization.translate('furnished')),
    ];
    return Wrap(
      spacing: AppControlSizes.chipSpacing,
      runSpacing: AppControlSizes.chipSpacing,
      children: types.map((e) {
        return SelectableChip(
          key: ValueKey<String>('type-chip-${e.key.name}'),
          label: e.value,
          isSelected: e.key == type,
          onTap: () => onSelect(e.key),
        );
      }).toList(),
    );
  }
}

class _SpecificPropertyTypeChips extends StatelessWidget {
  final List<String> types;
  final String selected;
  final ValueChanged<String> onSelect;
  final AppLocalizations localization;
  const _SpecificPropertyTypeChips({
    required this.types,
    required this.selected,
    required this.onSelect,
    required this.localization,
  });

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: AppControlSizes.chipSpacing,
      runSpacing: AppControlSizes.chipSpacing,
      children: types.map((t) {
        return SelectableChip(
          key: ValueKey<String>('subtype-chip-$t'),
          label: localization.translate(_propertySubTypeKey(t)),
          isSelected: t == selected,
          onTap: () => onSelect(t),
        );
      }).toList(),
    );
  }
}

class _NumbersRow extends StatelessWidget {
  final int count;
  final int selected;
  final ValueChanged<int> onSelect;

  /// Whether the last choice means "[count] or more" (shown as "7+").
  final bool lastIsOrMore;
  const _NumbersRow({
    required this.count,
    required this.selected,
    required this.onSelect,
    this.lastIsOrMore = false,
  });

  @override
  Widget build(BuildContext context) {
    return Wrap(
      runSpacing: 10,
      children: List.generate(count, (idx) {
        final orMore = lastIsOrMore && idx + 1 == count;
        final sel = (idx + 1) == selected || (orMore && selected > count);
        return GestureDetector(
          // The whole 48 dp slot answers, margin included.
          behavior: HitTestBehavior.opaque,
          onTap: () => onSelect(idx + 1),
          child: Container(
            width: 48,
            height: 40,
            margin: const EdgeInsetsDirectional.only(
                end: 10, top: 4, bottom: 4),
            alignment: Alignment.center,
            decoration: SelectableChip.frame(
              Theme.of(context).colorScheme,
              selected: sel,
            ),
            child: Text(
              orMore ? '$count+' : (idx + 1).toString().padLeft(2, '0'),
              textDirection: TextDirection.ltr,
              style: TextStyle(
                color: SelectableChip.foreground(
                  Theme.of(context).colorScheme,
                  selected: sel,
                ),
                fontWeight: FontWeight.w600,
                fontSize: 16,
              ),
            ),
          ),
        );
      }),
    );
  }
}

String _propertyTypeLabel(PropertyType? type) {
  if (type == null) return "propertyType"; // Fallback key

  switch (type) {
    case PropertyType.residential:
      return "residential";
    case PropertyType.commercial:
      return "commercial";
    case PropertyType.furnished:
      return "furnished";
  }
}

bool _shouldShowRoomsAndBaths(String selectedPropertyType) {
  const allowedTypes = ['Villa', 'Apartment', 'Studio'];
  return allowedTypes.contains(selectedPropertyType);
}

// Helper for localization keys for cities
String _cityLocalizationKey(String city) {
  switch (city.toLowerCase().replaceAll(' ', '')) {
    case "dubai":
      return 'dubai';
    case "abudhabi":
      return 'abuDhabi';
    case "khorfakkan":
      return 'khorFakkan';
    case "alain":
      return 'alAin';
    case "rasalkhaimah":
      return 'rasAlKhaimah';
    case "fujairah":
      return 'fujairah';
    case "sharjah":
      return 'sharjah';
    case "ajman":
      return 'ajman';
    case "ummalquwain":
      return 'ummAlQuwain';
    default:
      return city; // fallback
  }
}

String _propertySubTypeKey(String type) {
  // camel/snake/label mapping to arb keys
  switch (type.toLowerCase().replaceAll(' ', '').replaceAll('&', 'and')) {
    case "apartment":
      return "apartment";
    case "villa":
      return "villa";
    case "studio":
      return "studio";
    case "townhouse":
      return "townhouse";
    case "penthouse":
      return "penthouse";
    case "compound":
      return "compound";
    case "duplex":
      return "duplex";
    case "fullfloor":
      return "fullFloor";
    case "halffloor":
      return "halfFloor";
    case "wholebuilding":
      return "wholeBuilding";
    case "land":
      return "land";
    case "bulkrentunit":
      return "bulkRentUnit";
    case "bungalow":
      return "bungalow";
    case "hotelandhotelapartment":
    case "hotelhotelapartment":
      return "hotelAndHotelApartment";
    case "officespace":
      return "officeSpace";
    case "retail":
      return "retail";
    case "warehouse":
      return "warehouse";
    case "shop":
      return "shop";
    case "showroom":
      return "showRoom";
    case "bulksaleunit":
      return "bulkSaleUnit";
    case "factory":
      return "factory";
    case "laborcamp":
      return "laborCamp";
    case "staffaccommodation":
      return "staffAccommodation";
    case "businesscentre":
      return "businessCentre";
    case "farm":
      return "farm";
    case "offices":
      return "offices"; // fallback for 'Offices'
    default:
      return type;
  }
}
