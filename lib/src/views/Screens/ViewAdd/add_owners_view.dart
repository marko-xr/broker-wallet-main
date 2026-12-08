import 'package:broker_wallet/src/constants/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:broker_wallet/src/views/Widgets/app_text_field.dart';
import 'package:broker_wallet/src/views/Widgets/app_value_text_field.dart';
import 'package:broker_wallet/src/views/Widgets/back_arrow_button.dart';
import 'package:broker_wallet/src/views/Widgets/input_phone_validation.dart';
import 'package:broker_wallet/src/views/Widgets/media_upload_widget.dart';
import 'package:broker_wallet/src/views/Widgets/pickup_location_widget.dart';
import 'package:broker_wallet/src/views/Widgets/plan_attachment_section.dart';
import 'package:broker_wallet/src/views/Widgets/plan_attachment_selection.dart';
import 'package:broker_wallet/src/views/Widgets/property_type_chips.dart';
import 'package:broker_wallet/src/views/Widgets/save_cancel_buttons.dart';
import 'package:broker_wallet/src/views/Widgets/uae_city_area_picker.dart';
import 'package:provider/provider.dart';
import 'package:broker_wallet/src/constants/constants.dart';
import 'package:broker_wallet/src/common/localization/localization_delegate.dart';
import 'package:broker_wallet/src/viewmodels/AddScreens/add_owners_viewmodel.dart';
import 'package:broker_wallet/src/common/enums/add_owners_mode.dart';
import 'package:broker_wallet/src/data/models/ScreensModel/owners_model.dart';
import 'package:broker_wallet/src/views/Widgets/unsaved_form_guard.dart';

class AddOwnersView extends StatelessWidget {
  final AddOwnersMode mode;
  final String? ownerId;
  final OwnerModel? ownerData;

  /// Optional local test dependency; normal routes create the default model.
  final AddOwnersViewModel? viewModel;

  const AddOwnersView({
    super.key,
    this.mode = AddOwnersMode.add,
    this.ownerId,
    this.ownerData,
    this.viewModel,
  });

  @override
  Widget build(BuildContext context) {
    final localization = AppLocalizations.of(context);

    return ChangeNotifierProvider<AddOwnersViewModel>(
      create: (context) =>
          viewModel ??
          AddOwnersViewModel(
            mode: mode,
            ownerId: ownerId,
            ownerData: ownerData,
          ),
      child: Consumer<AddOwnersViewModel>(
        builder: (context, vm, child) {
          final colors = Theme.of(context).colorScheme;

          return Scaffold(
            backgroundColor: colors.formPage,
            resizeToAvoidBottomInset: false, // Prevent keyboard from moving
            appBar: AppBar(
              leading: BackArrowButton(onPressed: () => vm.cancel(context)),
              title: Text(
                  localization.translate(
                      mode == AddOwnersMode.edit ? 'editOwner' : 'addOwner'),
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
                            top: 20,
                            bottom: keyboardHeight > 0
                                ? 20
                                : SaveCancelButtons.clearanceOf(context),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              FormDraftNoticeBanner(vm.draft),
                              _Label(localization.translate('name')),
                              AppValueTextField(
                                style: AppFieldStyle.flat,
                                iconAsset: 'assets/icons/profile-person.svg',
                                hint: localization.translate('enterOwnersName'),
                                value: vm.name,
                                onChanged: vm.setName,
                              ),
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
                              _Label(localization.translate('typeOfProperties')),
                              // Quick picks only: the text field below stays the
                              // one stored value and accepts any property type.
                              PropertyTypeChips(
                                value: vm.typeOfProperties,
                                onSelected: vm.setTypeOfProperties,
                                localization: localization,
                              ),
                              const SizedBox(height: 12),
                              AppValueTextField(
                                style: AppFieldStyle.flat,
                                iconAsset: 'assets/icons/building-property.svg',
                                hint:
                                    localization.translate('enterPropertiesType'),
                                value: vm.typeOfProperties,
                                onChanged: vm.setTypeOfProperties,
                              ),
                              const SizedBox(height: 18),
                              _Label(localization.translate('propertyLocation')),
                              // The shared UAE city and area catalog, one choice:
                              // an Owner has a single location. It is written into
                              // the text field below, which stays the stored value.
                              UaeCityAreaPicker(
                                cities: vm.locationCities,
                                selectedCity: vm.locationCity,
                                onCityChanged: (city) => vm.selectLocationCity(
                                    city, localization.locale.languageCode),
                                selectedAreas: vm.locationAreaKeys,
                                onToggleArea: (areaKey) => vm.toggleLocationArea(
                                    areaKey, localization.locale.languageCode),
                                maxSelectedAreas: 1,
                                localization: localization,
                              ),
                              const SizedBox(height: 12),
                              AppValueTextField(
                                style: AppFieldStyle.flat,
                                icon: Icons.location_on_outlined,
                                hint: localization
                                    .translate('enterPropertyLocation'),
                                value: vm.propertyLocation,
                                onChanged: vm.setPropertyLocation,
                              ),
                              const SizedBox(height: 18),
                              _Label(localization.translate('notes')),
                              AppValueTextField(
                                style: AppFieldStyle.flat,
                                minLines: 3,
                                maxLines: 7,
                                value: vm.notes,
                                onChanged: vm.setNotes,
                                hint: localization.translate('notesHint'),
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
                                // Standardized to 3 like offers; "+N more" opens
                                // the rest, so every item stays reachable.
                                maxDisplayFiles: vm.mediaDisplayCount,
                                showUploadButton:
                                    false, // Disable upload button - we save immediately
                                showImagePreview: false,
                                hintText:
                                    localization.translate('uploadMediaHint'),
                                offerMedia: vm.usesOwnerMediaItems
                                    ? vm.ownerMediaItems
                                    : null,
                                onRemoveOfferMedia: vm.removeOwnerMediaAt,
                                onRetryOfferMedia: vm.retryOwnerMediaAt,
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
                                  // The Owner itself is already saved: Save sends
                                  // the plan again under the same upload id.
                                  onRetry: () => vm.save(context),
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
                            isEditMode: mode == AddOwnersMode.edit,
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
// --- WIDGETS ---

class _Label extends StatelessWidget {
  final String text;
  const _Label(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(bottom: 7, start: 2),
      child: Text(text, style: AppTextStyles.sectionLabel),
    );
  }
}
