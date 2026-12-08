import 'package:broker_wallet/src/constants/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:broker_wallet/src/views/Widgets/app_text_field.dart';
import 'package:broker_wallet/src/views/Widgets/app_value_text_field.dart';
import 'package:broker_wallet/src/views/Widgets/back_arrow_button.dart';
import 'package:broker_wallet/src/views/Widgets/input_phone_validation.dart';
import 'package:broker_wallet/src/views/Widgets/save_cancel_buttons.dart';
import 'package:provider/provider.dart';
import 'package:broker_wallet/src/constants/constants.dart';
import 'package:broker_wallet/src/common/localization/localization_delegate.dart';
import 'package:broker_wallet/src/viewmodels/AddScreens/add_brokers_viewmodel.dart';
import 'package:broker_wallet/src/common/enums/add_brokers_mode.dart';
import 'package:broker_wallet/src/data/models/ScreensModel/brokers_model.dart';
import 'package:broker_wallet/src/views/Widgets/unsaved_form_guard.dart';

class AddBrokersView extends StatelessWidget {
  final AddBrokersMode mode;
  final String? brokerId;
  final BrokerModel? brokerData;
  final AddBrokersViewModel? viewModel;

  const AddBrokersView({
    super.key,
    this.mode = AddBrokersMode.add,
    this.brokerId,
    this.brokerData,
    this.viewModel,
  });

  @override
  Widget build(BuildContext context) {
    final localization = AppLocalizations.of(context);

    return ChangeNotifierProvider(
      create: (_) =>
          viewModel ??
          AddBrokersViewModel(
            mode: mode,
            brokerId: brokerId,
            brokerData: brokerData,
          ),
      child: Consumer<AddBrokersViewModel>(
        builder: (context, vm, _) {
          final colors = Theme.of(context).colorScheme;
          return Scaffold(
            backgroundColor: colors.formPage,
            resizeToAvoidBottomInset: false, // Prevent keyboard from moving
            appBar: AppBar(
              leading: BackArrowButton(onPressed: () => vm.cancel(context)),
              title: Text(
                  mode == AddBrokersMode.edit
                      ? localization.translate('editBroker')
                      : localization.translate('addBroker'),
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
                              // Show error if exists
                              if (vm.error != null || vm.errorKey != null)
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(12),
                                  margin: const EdgeInsets.only(bottom: 16),
                                  decoration: BoxDecoration(
                                    color: colors.error.withValues(alpha: 0.1),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                        color:
                                            colors.error.withValues(alpha: 0.3)),
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(Icons.error_outline,
                                          color: colors.error, size: 20),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          vm.error ??
                                              localization
                                                  .translate(vm.errorKey!),
                                          style: TextStyle(
                                              color: colors.error, fontSize: 14),
                                        ),
                                      ),
                                      IconButton(
                                        onPressed: vm.clearError,
                                        tooltip: localization.translate('close'),
                                        icon: Icon(Icons.close,
                                            color: colors.error, size: 18),
                                      ),
                                    ],
                                  ),
                                ),

                              _Label(localization.translate('name')),
                              AppValueTextField(
                                style: AppFieldStyle.flat,
                                iconAsset: 'assets/icons/profile-person.svg',
                                hint: localization.translate('enterBrokerName'),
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
                              _Label(localization.translate('notes')),
                              AppValueTextField(
                                style: AppFieldStyle.flat,
                                minLines: 3,
                                maxLines: 7,
                                value: vm.notes,
                                onChanged: vm.setNotes,
                                hint: localization.translate('notesHint'),
                              ),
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
                            isEditMode: mode == AddBrokersMode.edit,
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

// --- REUSABLE WIDGETS ---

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
