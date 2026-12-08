// lib/src/Views/Screens/home/quotation/add_quotation_view.dart
// ignore_for_file: unused_element_parameter

import 'dart:io';

import 'package:broker_wallet/src/views/Screens/home/quotation/add_quotation_viewmodel.dart';
import 'package:broker_wallet/src/views/Screens/home/quotation/quotation_model.dart';
import 'package:broker_wallet/src/views/Widgets/app_text_field.dart';
import 'package:broker_wallet/src/views/Widgets/app_value_text_field.dart';
import 'package:broker_wallet/src/views/Widgets/back_arrow_button.dart';
import 'package:broker_wallet/src/views/Widgets/save_cancel_buttons.dart';
import 'package:broker_wallet/src/views/Widgets/unsaved_form_guard.dart';
import 'package:broker_wallet/src/common/localization/localization_delegate.dart';
import 'package:broker_wallet/src/constants/app_colors.dart';
import 'package:broker_wallet/src/constants/constants.dart';
import 'package:flutter/material.dart';
import 'package:broker_wallet/src/views/Widgets/loading_label.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:provider/provider.dart';

class AddQuotationView extends StatelessWidget {
  const AddQuotationView({super.key, this.quotationId, this.viewModel});

  /// The Quotation to reopen and edit; null creates a new one.
  final String? quotationId;
  final AddQuotationViewModel? viewModel;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final keyboardHeight = MediaQuery.of(context).viewInsets.bottom;

    return ChangeNotifierProvider(
      create: (_) => viewModel ??
          (AddQuotationViewModel(editQuotationId: quotationId)..loadForEdit()),
      child: Consumer<AddQuotationViewModel>(
        builder: (context, vm, _) {
          final colors = Theme.of(context).colorScheme;

          return Scaffold(
            backgroundColor: colors.page,
            appBar: AppBar(
              leading: IgnorePointer(
                ignoring: vm.isLoading,
                child: BackArrowButton(onPressed: () => vm.cancel(context)),
              ),
              title: Text(loc.translate('quotation'),
                  style: AppTextStyles.appBarTitle),
              centerTitle: true,
              elevation: 0,
              backgroundColor: colors.page,
            ),
            body: UnsavedFormGuard(
              draft: vm.draft,
              saving: vm.isLoading,
              onLeave: () => vm.cancel(context),
              child: vm.isLoadingExisting
                ? Center(child: CircularProgressIndicator(
                  semanticsLabel: loadingSemanticsLabel(context),
                ))
                : vm.loadFailed
                    ? _LoadFailedBody(onRetry: vm.loadForEdit, loc: loc)
                    : Stack(
              fit: StackFit.expand,
              children: [
                // Scrollable content
                AbsorbPointer(
                  absorbing: vm.isLoading,
                  child: SingleChildScrollView(
                  padding: EdgeInsets.only(
                    left: 16,
                    right: 16,
                    top: 20,
                    bottom: keyboardHeight > 0
                        ? keyboardHeight + 20
                        : SaveCancelButtons.clearanceOf(context),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FormDraftNoticeBanner(vm.draft),
                      // ===== HEADER / GENERAL =====
                      _CollapsibleSection(
                        title: loc.translate('generalInformation'),
                        child: _SectionCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _Label(loc.translate('propertyTitle')),
                              _TextFieldIcon(
                                iconAsset: 'assets/icons/profile-person.svg',
                                hint: loc.translate('enterPropertyTitle'),
                                value: vm.propertyTitle,
                                onChanged: vm.setPropertyTitle,
                              ),
                              const SizedBox(height: 14),
                              _Label(loc.translate('propertyType')),
                              _TextFieldIcon(
                                iconAsset: 'assets/icons/subtitle-lable.svg',
                                hint: loc.translate('enterPropertyType'),
                                value: vm.propertyType,
                                onChanged: vm.setPropertyType,
                              ),
                              const SizedBox(height: 14),
                              _Label(loc.translate('parking')),
                              _SwitchRow(
                                labelOn: loc.translate('yes'),
                                labelOff: loc.translate('no'),
                                value: vm.parking,
                                onChanged: vm.setParking,
                              ),
                              const SizedBox(height: 14),
                              _Label(loc.translate('date')),
                              _DatePickerField(
                                iconAsset: 'assets/icons/calendar-lable.svg',
                                hint: loc.translate('enterDate'),
                                value: vm.date,
                                onChanged: vm.setDate,
                              ),
                              const SizedBox(height: 14),
                              _Label(loc.translate('starting')),
                              _SmartDatePickerField(
                                iconAsset: 'assets/icons/calendar-lable.svg',
                                hint: 'YYYY-MM-DD',
                                value: vm.startDate,
                                onChanged: vm.setStartDate,
                                isStartDate: true,
                              ),
                              const SizedBox(height: 14),
                              _Label(loc.translate('ending')),
                              _AutoCalculatedDateField(
                                iconAsset: 'assets/icons/calendar-lable.svg',
                                hint: 'YYYY-MM-DD',
                                value: vm.endDate,
                                onChanged: vm.setEndDate,
                              ),
                              const SizedBox(height: 14),

                              // Welcome Message Configuration
                              _Label(loc.translate('welcomeMessageSettings')),
                              _WelcomeMessageModeSelector(
                                mode: vm.welcomeMessageMode,
                                onModeChanged: vm.setWelcomeMessageMode,
                              ),

                              // Show template message preview only for auto mode
                              if (vm.welcomeMessageMode ==
                                  WelcomeMessageMode.auto) ...[
                                const SizedBox(height: 12),
                                Container(
                                  padding: const EdgeInsets.all(16),
                                  decoration: BoxDecoration(
                                    color: colors.primary.withValues(alpha: 0.08),
                                    border: Border.all(color: colors.primary),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Icon(Icons.auto_awesome,
                                              size: 16, color: colors.primary),
                                          const SizedBox(width: 8),
                                          Flexible(
                                              child: Text(
                                            _getLocalizedWithFallback(
                                                loc,
                                                'templatePreview',
                                                'Template Preview'),
                                            style: TextStyle(
                                              fontWeight:
                                                  FontWeight.w600,
                                              color:
                                                  colors.primary,
                                              fontSize: 14,
                                            ),
                                          )),
                                        ],
                                      ),
                                      const SizedBox(height: 10),
                                      Text(
                                        _generateWelcomeMessagePreview(vm, loc),
                                        style: TextStyle(
                                          color: colors.primary,
                                          fontSize: 13,
                                          height: 1.4,
                                          fontStyle: FontStyle.italic,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],

                              if (vm.welcomeMessageMode ==
                                  WelcomeMessageMode.custom) ...[
                                const SizedBox(height: 8),
                                _NotesBox(
                                  value: vm.customWelcomeMessage,
                                  onChanged: vm.setCustomWelcomeMessage,
                                  hint: loc
                                      .translate('writeCustomWelcomeMessage'),
                                ),
                              ],

                              const SizedBox(height: 14),
                              _Label(loc.translate('customNote')),
                              _NotesBox(
                                value: vm.customNote,
                                onChanged: vm.setCustomNote,
                                hint: loc.translate('enterCustomNote'),
                              ),
                            ],
                          ),
                        ),
                      ),

                      const SizedBox(height: 14),

                      // ===== MONEY & TERMS =====
                      _CollapsibleSection(
                        title: loc.translate('moneyAndTerms'),
                        child: _SectionCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _Label(loc.translate('currencyCode')),
                              _TextFieldIcon(
                                iconAsset: 'assets/icons/price-lable.svg',
                                hint: 'AED',
                                value: vm.currencyCode,
                                onChanged: vm.setCurrencyCode,
                              ),
                              const SizedBox(height: 14),
                              _LabelWithCurrency(loc.translate('totalAmount')),
                              _TextFieldIcon(
                                iconAsset: 'assets/icons/price-lable.svg',
                                hint: loc.translate('enterTotalPrice'),
                                value: vm.totalAmount,
                                onChanged: vm.setTotalAmount,
                                keyboardType: TextInputType.number,
                              ),
                              const SizedBox(height: 14),
                              _Label(loc.translate('numberOfInstallments')),
                              _TextFieldIcon(
                                iconAsset:
                                    'assets/icons/installments-lable.svg',
                                hint: loc.translate('enterInstallmentsNumber'),
                                value: vm.numberOfInstallments,
                                onChanged: vm.setNumberOfInstallments,
                                keyboardType: TextInputType.number,
                              ),
                              const SizedBox(height: 14),
                              _Label(loc.translate('paymentType')),
                              _PaymentTypeChips(
                                value: vm.paymentType,
                                onChanged: vm.setPaymentType,
                                cashLabel: loc.translate('cash'),
                                chequeLabel: loc.translate('cheque'),
                                bankLabel: loc.translate('bankTransfer'),
                              ),
                              const SizedBox(height: 14),
                              _LabelWithCurrency(
                                  loc.translate('insuranceAmount')),
                              _TextFieldIcon(
                                iconAsset: 'assets/icons/price-lable.svg',
                                hint: loc.translate('enterAmount'),
                                value: vm.insuranceAmount,
                                onChanged: vm.setInsuranceAmount,
                                keyboardType: TextInputType.number,
                              ),
                              const SizedBox(height: 10),
                              _SwitchRow(
                                labelOn:
                                    '${loc.translate('returnable')} : ${loc.translate('yes')}',
                                labelOff:
                                    '${loc.translate('returnable')} : ${loc.translate('no')}',
                                value: vm.insuranceReturnable,
                                onChanged: vm.setInsuranceReturnable,
                              ),
                            ],
                          ),
                        ),
                      ),

                      const SizedBox(height: 14),

                      // ===== DOWNPAYMENTS TABLE =====
                      _CollapsibleSection(
                        title: loc.translate('downpayments'),
                        onExpanded: vm
                            .triggerInitialSmartCalculation, // Trigger smart calc when opened
                        child: _SectionCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // Show smart calculation info if possible
                              if (vm.canGenerateSmartDownpayments &&
                                  vm.downpayments.isEmpty)
                                Container(
                                  padding: const EdgeInsets.all(12),
                                  margin: const EdgeInsets.only(bottom: 12),
                                  decoration: BoxDecoration(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .primaryContainer,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                ),
                              _HelperLabelRow(labels: [
                                loc.translate('paymentMethod'),
                                loc.translate('paymentNumber'),
                                loc.translate('paymentDate'),
                                loc.translate('installmentAmount'),
                              ]),
                              const SizedBox(height: 8),
                              ListView.builder(
                                itemCount: vm.downpayments.length,
                                shrinkWrap: true,
                                physics: const NeverScrollableScrollPhysics(),
                                itemBuilder: (context, index) {
                                  final row = vm.downpayments[index];
                                  return Padding(
                                    padding: const EdgeInsets.only(bottom: 10),
                                    child: _DownpaymentRow(
                                      index: index,
                                      method: row.method,
                                      number: row.number,
                                      date: row.date,
                                      amount: row.amount,
                                      onMethodChanged: (m) =>
                                          vm.updateDownpaymentMethod(index, m),
                                      onNumberChanged: (v) =>
                                          vm.updateDownpaymentNumber(index, v),
                                      onDateChanged: (v) =>
                                          vm.updateDownpaymentDate(index, v),
                                      onAmountChanged: (v) =>
                                          vm.updateDownpaymentAmount(index, v),
                                      onRemove: () =>
                                          vm.removeDownpaymentRow(index),
                                    ),
                                  );
                                },
                              ),
                              const SizedBox(height: 6),
                              Row(
                                children: [
                                  Flexible(child: TextButton.icon(
                                    onPressed: vm.addDownpaymentRow,
                                    icon: const Icon(Icons.add),
                                    label: Text(loc.translate('addRow')),
                                  )),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),

                      const SizedBox(height: 14),

                      // ===== GOVERNMENT FEES =====
                      _CollapsibleSection(
                        title: loc.translate('governmentFees'),
                        child: _SectionCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _LabelWithCurrency(loc.translate('municipality')),
                              _TextFieldIcon(
                                iconAsset: 'assets/icons/price-lable.svg',
                                hint: 'AED',
                                value: vm.govMunicipality,
                                onChanged: vm.setGovMunicipality,
                                keyboardType: TextInputType.number,
                              ),
                              const SizedBox(height: 14),
                              _LabelWithCurrency(loc.translate('electricity')),
                              _TextFieldIcon(
                                iconAsset: 'assets/icons/price-lable.svg',
                                hint: 'AED',
                                value: vm.govElectricity,
                                onChanged: vm.setGovElectricity,
                                keyboardType: TextInputType.number,
                              ),
                              const SizedBox(height: 14),
                              _LabelWithCurrency(loc.translate('sewerage')),
                              _TextFieldIcon(
                                iconAsset: 'assets/icons/price-lable.svg',
                                hint: 'AED',
                                value: vm.govSewerage,
                                onChanged: vm.setGovSewerage,
                                keyboardType: TextInputType.number,
                              ),
                              const SizedBox(height: 14),
                              _LabelWithCurrency(loc.translate('total')),
                              _TextFieldIcon(
                                iconAsset: 'assets/icons/price-lable.svg',
                                hint: loc.translate('autoOrManual'),
                                value: vm.govTotal,
                                onChanged: vm.setGovTotal,
                                keyboardType: TextInputType.number,
                              ),
                            ],
                          ),
                        ),
                      ),

                      const SizedBox(height: 14),

                      // ===== ADMINISTRATIVE FEES =====
                      _CollapsibleSection(
                        title: loc.translate('administrativeFees'),
                        onExpanded: () {
                          // Add default fee if empty when section is expanded
                          if (vm.administrativeFees.isEmpty) {
                            vm.addAdministrativeFeeRow();
                          }
                        },
                        child: _SectionCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // Show message if no fees added yet
                              if (vm.administrativeFees.isEmpty) ...[
                                Container(
                                  width: double.infinity,
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 20),
                                  child: Text(
                                    loc.translate('addAdministrativeFeeHint'),
                                    style: AppTextStyles.hintText,
                                    textAlign: TextAlign.center,
                                  ),
                                ),
                              ],

                              // Dynamic Administrative Fee Rows
                              if (vm.administrativeFees.isNotEmpty) ...[
                                for (int i = 0;
                                    i < vm.administrativeFees.length;
                                    i++)
                                  Padding(
                                    padding: EdgeInsets.only(bottom: 14),
                                    child: _AdministrativeFeeRow(
                                      index: i,
                                      title: vm.administrativeFees[i].title,
                                      amount: vm.administrativeFees[i].amount,
                                      onTitleChanged:
                                          vm.updateAdministrativeFeeTitle,
                                      onAmountChanged:
                                          vm.updateAdministrativeFeeAmount,
                                      onRemove: () =>
                                          vm.removeAdministrativeFeeRow(i),
                                    ),
                                  ),
                              ],

                              // Add Fee Button
                              Container(
                                width: double.infinity,
                                constraints: const BoxConstraints(minHeight: 52),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: colors.primary),
                                ),
                                child: InkWell(
                                  onTap: vm.addAdministrativeFeeRow,
                                  borderRadius: BorderRadius.circular(10),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(
                                        Icons.add,
                                        color: colors.primary,
                                      ),
                                      const SizedBox(width: 8),
                                      Flexible(
                                          child: Text(
                                        loc.translate(
                                            'addAdministrativeFee'),
                                        style: TextStyle(
                                          color: colors.primary,
                                          fontSize: 16,
                                        ),
                                      )),
                                    ],
                                  ),
                                ),
                              ),

                              const SizedBox(height: 14),

                              _LabelWithCurrency(loc.translate('total')),
                              _TextFieldIcon(
                                iconAsset: 'assets/icons/price-lable.svg',
                                hint: loc.translate('autoOrManual'),
                                value: vm.admTotal,
                                onChanged: vm.setAdmTotal,
                                keyboardType: TextInputType.number,
                              ),
                            ],
                          ),
                        ),
                      ),

                      const SizedBox(height: 14),

                      // ===== OFFICE =====
                      _CollapsibleSection(
                        title: loc.translate('officeInformation'),
                        child: _SectionCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _Label(loc.translate('officeName')),
                              _TextFieldIcon(
                                iconAsset: 'assets/icons/offices-lable.svg',
                                hint: loc.translate('enterOfficeName'),
                                value: vm.officeName,
                                onChanged: vm.setOfficeName,
                              ),
                              const SizedBox(height: 14),
                              _Label(loc.translate('officeLogo')),
                              _LogoUploadBox(
                                uploadedFileName: vm.officeLogoFileName,
                                previewFile: vm.officeLogoPreviewFile,
                                previewUrl: vm.officeLogoPreviewUrl,
                                onTap: () => vm.selectLogo(context),
                                onClear: () => vm.clearLogo(),
                                localization: loc,
                              ),
                              const SizedBox(height: 12),
                              _LogoBackgroundToggle(
                                value: vm.removeLogoBackground,
                                enabled: vm.canRemoveLogoBackground &&
                                    !vm.isProcessingLogoBackground,
                                isProcessing: vm.isProcessingLogoBackground,
                                title: loc.translate('removeLogoBackground'),
                                subtitle:
                                    loc.translate('removeLogoBackgroundHint'),
                                onChanged: (value) => vm
                                    .setRemoveLogoBackground(context, value),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  ),
                ),
                // Floating actions: nothing behind them, hidden while the keyboard is open
                if (keyboardHeight == 0)
                  Positioned(
                    bottom: 0,
                    left: 0,
                    right: 0,
                    child: SaveCancelButtons(
                      isLoading: vm.isLoading,
                      // Saving shows the one centered indicator, not a spinner
                      // inside the button.
                      showProgress: false,
                      isEnabled:
                          vm.hasAnyContent && !vm.isProcessingLogoBackground,
                      isEditMode: vm.isEditMode,
                      onSave: vm.isProcessingLogoBackground
                          ? null
                          : () => vm.save(context),
                      onCancel: () => vm.cancel(context),
                    ),
                  ),
                if (vm.isLoading)
                  Positioned.fill(
                    child: _QuotationSaveOverlay(
                      message: loc.translate('quotationSaving'),
                    ),
                  ),
              ],
            ),
            ),
          );
        },
      ),
    );
  }

  /// Generate a preview of the welcome message template
  String _generateWelcomeMessagePreview(
      AddQuotationViewModel vm, AppLocalizations loc) {
    final officeName = vm.officeName.trim().isNotEmpty
        ? vm.officeName
        : (loc.translate('ourOffice') != 'ourOffice'
            ? loc.translate('ourOffice')
            : 'Our Office');
    final propertyType = vm.propertyType.trim().isNotEmpty
        ? vm.propertyType.toLowerCase()
        : (loc.translate('property') != 'property'
            ? loc.translate('property')
            : 'property');

    final hasParking = vm.parking;
    final hasAmount = vm.totalAmount.trim().isNotEmpty;
    final hasInstallments = vm.numberOfInstallments.trim().isNotEmpty;

    // Build dynamic localized message with fallbacks
    String message = _getLocalizedWithFallback(
            loc, 'welcomeToOffice', 'Welcome to {officeName}!')
        .replaceAll('{officeName}', officeName);
    message += ' ';
    message += _getLocalizedWithFallback(loc, 'quotationIntro',
        'We are pleased to present this comprehensive quotation for');
    message += ' ';

    if (vm.propertyTitle.trim().isNotEmpty) {
      message += _getLocalizedWithFallback(loc, 'namedPremiumProperty',
              '"{propertyTitle}" - a premium {propertyType}')
          .replaceAll('{propertyTitle}', vm.propertyTitle)
          .replaceAll('{propertyType}', propertyType);
    } else {
      message += _getLocalizedWithFallback(
              loc, 'premiumProperty', 'a premium {propertyType}')
          .replaceAll('{propertyType}', propertyType);
    }

    if (hasParking) {
      message += ' ';
      message += _getLocalizedWithFallback(loc, 'withParkingFacilities',
          'featuring dedicated parking facilities');
    }

    if (vm.startDate.trim().isNotEmpty && vm.endDate.trim().isNotEmpty) {
      message += ' ';
      message += _getLocalizedWithFallback(
              loc, 'availableFromTo', 'available from {startDate} to {endDate}')
          .replaceAll('{startDate}', vm.startDate)
          .replaceAll('{endDate}', vm.endDate);
    }

    message += '. ';

    if (hasAmount) {
      message += _getLocalizedWithFallback(
          loc, 'competitivePricing', 'This offer includes competitive pricing');
      if (hasInstallments) {
        message += ' ';
        message += _getLocalizedWithFallback(
            loc, 'flexibleInstallments', 'with flexible installment options');
      }
      message += '. ';
    }

    message += _getLocalizedWithFallback(loc, 'exceptionalService',
        'We are committed to providing exceptional service and look forward to building a successful partnership with you.');

    return message;
  }

  /// Helper function to get localized text with fallback
  String _getLocalizedWithFallback(
      AppLocalizations loc, String key, String fallback) {
    final translated = loc.translate(key);
    return translated == key ? fallback : translated;
  }
}

// ==================== UI COMPONENTS ====================

// One look for the whole form: white section cards on the page, filled fields
// with no border on the cards.

/// The box of this form's own controls (dates, switches, uploads): the same
/// fill as the text fields beside them.
BoxDecoration _fieldBox(ColorScheme colors) => BoxDecoration(
      color: AppInputStyle.fill(colors),
      borderRadius: BorderRadius.circular(AppInputStyle.fieldRadius),
    );

/// The hairline around the fields of one table row.
BoxDecoration _rowGroupBox(ColorScheme colors) => BoxDecoration(
      borderRadius: BorderRadius.circular(AppInputStyle.fieldRadius),
      border: Border.all(
        color: colors.adaptive(AppColors.tilePrimary, colors.outlineVariant),
      ),
    );

/// A switch that is off, in light: the theme's own is drawn in black outline.
Color? _offThumb(ColorScheme colors) =>
    colors.brightness == Brightness.dark ? null : AppColors.white;

Color? _offTrack(ColorScheme colors) =>
    colors.brightness == Brightness.dark ? null : AppColors.inputIcon;

/// Shown instead of the form when an existing Quotation could not be loaded.
class _LoadFailedBody extends StatelessWidget {
  final Future<void> Function() onRetry;
  final AppLocalizations loc;

  const _LoadFailedBody({required this.onRetry, required this.loc});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              loc.translate('quotationLoadFailed'),
              style: AppTextStyles.bodyText,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            TextButton(
              onPressed: onRetry,
              child: Text(loc.translate('retry')),
            ),
          ],
        ),
      ),
    );
  }
}

class _CollapsibleSection extends StatefulWidget {
  final String title;
  final Widget child;
  final VoidCallback? onExpanded; // Add callback for when section is expanded
  const _CollapsibleSection({
    required this.title,
    required this.child,
    this.onExpanded,
  });

  @override
  State<_CollapsibleSection> createState() => _CollapsibleSectionState();
}

class _CollapsibleSectionState extends State<_CollapsibleSection>
    with TickerProviderStateMixin {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    // A Material, so the header's ripple is drawn on the card.
    return Material(
      color: colors.adaptive(AppColors.white, colors.surface),
      borderRadius: BorderRadius.circular(14),
      child: Column(
        children: [
          // Header (tap to expand/collapse)
          InkWell(
            onTap: () {
              setState(() => _expanded = !_expanded);
              // Trigger callback when expanding
              if (_expanded && widget.onExpanded != null) {
                widget.onExpanded!();
              }
            },
            borderRadius: BorderRadius.circular(14),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
              child: Row(
                children: [
                  Expanded(
                      child:
                          Text(widget.title, style: AppTextStyles.appBarTitle)),
                  AnimatedRotation(
                    duration: const Duration(milliseconds: 200),
                    turns: _expanded ? 0.5 : 0.0,
                    child:
                        const Icon(Icons.keyboard_arrow_down_rounded, size: 24),
                  ),
                ],
              ),
            ),
          ),
          // Body
          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeInOut,
            alignment: Alignment.topCenter,
            child: _expanded
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                    child: widget.child,
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  final Widget child;
  const _SectionCard({required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(2),
      child: child,
    );
  }
}

class _Label extends StatelessWidget {
  final String text;
  const _Label(this.text);
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(bottom: 7, start: 2, top: 2),
      child: Text(text, style: AppTextStyles.sectionLabel),
    );
  }
}

class _LabelWithCurrency extends StatelessWidget {
  final String text;
  const _LabelWithCurrency(this.text);
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(bottom: 7, start: 2),
      child: Row(
        children: [
          Flexible(child: Text(text, style: AppTextStyles.sectionLabel)),
          const SizedBox(width: 8),
          Text('(', style: AppTextStyles.sectionLabel),
          Image.asset(
            'assets/images/UAE_Dirham.png',
            width: 16,
            height: 16,
            color: const Color(0xFF8B959A),
          ),
          Text(')', style: AppTextStyles.sectionLabel),
        ],
      ),
    );
  }
}

/// The Quotation form's text field: the shared field in its flat style.
class _TextFieldIcon extends StatelessWidget {
  final String? iconAsset;
  final String hint;
  final String value;
  final ValueChanged<String> onChanged;
  final TextInputType? keyboardType;
  final bool readOnly;
  final VoidCallback? onTap;

  const _TextFieldIcon({
    this.iconAsset,
    required this.hint,
    required this.value,
    required this.onChanged,
    this.keyboardType,
    this.readOnly = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return AppValueTextField(
      style: AppFieldStyle.flat,
      iconAsset: iconAsset,
      hint: hint,
      value: value,
      onChanged: onChanged,
      keyboardType: keyboardType,
      readOnly: readOnly,
      onTap: onTap,
    );
  }
}

class _DatePickerField extends StatefulWidget {
  final String? iconAsset;
  final String hint;
  final String value;
  final ValueChanged<String> onChanged;

  const _DatePickerField({
    this.iconAsset,
    required this.hint,
    required this.value,
    required this.onChanged,
  });

  @override
  State<_DatePickerField> createState() => _DatePickerFieldState();
}

class _DatePickerFieldState extends State<_DatePickerField> {
  late TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.value);
  }

  @override
  void didUpdateWidget(_DatePickerField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value) {
      _controller.text = widget.value;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _selectDate() async {
    // Parse existing date or use current date as default
    DateTime initialDate = DateTime.now();
    if (widget.value.isNotEmpty) {
      try {
        initialDate = DateTime.parse(widget.value);
      } catch (e) {
        // If parsing fails, use current date
        initialDate = DateTime.now();
      }
    }

    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: initialDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2050),
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: Theme.of(context).colorScheme.copyWith(
                  primary: const Color(0xFF02957D), // Calendar header color
                  onPrimary: Colors.white, // Header text color
                  surface: Theme.of(context).colorScheme.surface,
                  onSurface: Theme.of(context).colorScheme.onSurface,
                ),
          ),
          child: child!,
        );
      },
    );

    if (picked != null) {
      // Format date as YYYY-MM-DD
      final formattedDate =
          '${picked.year.toString().padLeft(4, '0')}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';

      _controller.text = formattedDate;
      widget.onChanged(formattedDate);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      constraints: const BoxConstraints(minHeight: 52),
      decoration: _fieldBox(colors),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Row(
        children: [
          if (widget.iconAsset != null)
            SvgPicture.asset(
              widget.iconAsset!,
              width: 24,
              height: 24,
              colorFilter: ColorFilter.mode(
                AppInputStyle.icon(colors, focused: false),
                BlendMode.srcIn,
              ),
            ),
          if (widget.iconAsset != null) const SizedBox(width: 12),
          Expanded(
            child: TextField(
              controller: _controller,
              readOnly: true, // Make field read-only to force date picker usage
              onTap: _selectDate,
              decoration: InputDecoration(
                border: InputBorder.none,
                hintText: widget.hint,
                hintStyle: AppTextStyles.hintText
                    .copyWith(color: AppInputStyle.filledHint(colors)),
              ),
              style: AppTextStyles.bodyText,
            ),
          ),
          _CalendarMark(onTap: _selectDate),
        ],
      ),
    );
  }
}

/// The calendar at the end of a date field. It sits beside the TextField and not
/// in its decoration: a `suffixIcon` pushes the text above the field's centre.
class _CalendarMark extends StatelessWidget {
  const _CalendarMark({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    // The field beside it is what a screen reader reads and opens.
    return ExcludeSemantics(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Icon(
            Icons.calendar_today,
            size: 20,
            color: AppInputStyle.icon(colors, focused: false),
          ),
        ),
      ),
    );
  }
}

class _SmartDatePickerField extends StatefulWidget {
  final String? iconAsset;
  final String hint;
  final String value;
  final ValueChanged<String> onChanged;
  final bool isStartDate;

  const _SmartDatePickerField({
    this.iconAsset,
    required this.hint,
    required this.value,
    required this.onChanged,
    this.isStartDate = false,
  });

  @override
  State<_SmartDatePickerField> createState() => _SmartDatePickerFieldState();
}

class _SmartDatePickerFieldState extends State<_SmartDatePickerField> {
  late TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.value);
  }

  @override
  void didUpdateWidget(_SmartDatePickerField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value) {
      _controller.text = widget.value;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _selectDate() async {
    // Parse existing date or use current date as default
    DateTime initialDate = DateTime.now();
    if (widget.value.isNotEmpty) {
      try {
        initialDate = DateTime.parse(widget.value);
      } catch (e) {
        // If parsing fails, use current date
        initialDate = DateTime.now();
      }
    }

    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: initialDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2050),
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: Theme.of(context).colorScheme.copyWith(
                  primary: AppColors.primary, // Calendar header color
                  onPrimary: Colors.white, // Header text color
                  surface: Theme.of(context).colorScheme.surface,
                  onSurface: Theme.of(context).colorScheme.onSurface,
                ),
          ),
          child: child!,
        );
      },
    );

    if (picked != null) {
      // Format date as YYYY-MM-DD
      final formattedDate =
          '${picked.year.toString().padLeft(4, '0')}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';

      _controller.text = formattedDate;
      widget.onChanged(formattedDate);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      constraints: const BoxConstraints(minHeight: 52),
      decoration: _fieldBox(colors),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Row(
        children: [
          if (widget.iconAsset != null)
            SvgPicture.asset(
              widget.iconAsset!,
              width: 24,
              height: 24,
              colorFilter: ColorFilter.mode(
                AppInputStyle.icon(colors, focused: false),
                BlendMode.srcIn,
              ),
            ),
          if (widget.iconAsset != null) const SizedBox(width: 12),
          Expanded(
            child: TextField(
              controller: _controller,
              readOnly: true, // Make field read-only to force date picker usage
              onTap: _selectDate,
              decoration: InputDecoration(
                border: InputBorder.none,
                hintText: widget.hint,
                hintStyle: AppTextStyles.hintText
                    .copyWith(color: AppInputStyle.filledHint(colors)),
              ),
              style: AppTextStyles.bodyText,
            ),
          ),
          _CalendarMark(onTap: _selectDate),
        ],
      ),
    );
  }
}

class _AutoCalculatedDateField extends StatefulWidget {
  final String? iconAsset;
  final String hint;
  final String value;
  final ValueChanged<String> onChanged;

  const _AutoCalculatedDateField({
    this.iconAsset,
    required this.hint,
    required this.value,
    required this.onChanged,
  });

  @override
  State<_AutoCalculatedDateField> createState() =>
      _AutoCalculatedDateFieldState();
}

class _AutoCalculatedDateFieldState extends State<_AutoCalculatedDateField> {
  late TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.value);
  }

  @override
  void didUpdateWidget(_AutoCalculatedDateField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value) {
      _controller.text = widget.value;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _selectDate() async {
    final loc = AppLocalizations.of(context);
    // Show confirmation dialog for manual override
    final bool? shouldOverride = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(loc.translate('overrideEndDate')),
        content: Text(loc.translate('overrideEndDateMessage')),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(loc.translate('cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(loc.translate('override')),
          ),
        ],
      ),
    );

    if (shouldOverride != true) return;

    // Parse existing date or use current date as default
    DateTime initialDate = DateTime.now();
    if (widget.value.isNotEmpty) {
      try {
        initialDate = DateTime.parse(widget.value);
      } catch (e) {
        initialDate = DateTime.now();
      }
    }

    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: initialDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2050),
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: Theme.of(context).colorScheme.copyWith(
                  primary: AppColors.primary,
                  onPrimary: Colors.white,
                  surface: Theme.of(context).colorScheme.surface,
                  onSurface: Theme.of(context).colorScheme.onSurface,
                ),
          ),
          child: child!,
        );
      },
    );

    if (picked != null) {
      final formattedDate =
          '${picked.year.toString().padLeft(4, '0')}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';

      _controller.text = formattedDate;
      widget.onChanged(formattedDate);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final bool hasValue = widget.value.isNotEmpty;

    return Container(
      constraints: const BoxConstraints(minHeight: 52),
      decoration: _fieldBox(colors),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Row(
        children: [
          if (widget.iconAsset != null)
            SvgPicture.asset(
              widget.iconAsset!,
              width: 24,
              height: 24,
              colorFilter: ColorFilter.mode(
                AppInputStyle.icon(colors, focused: false),
                BlendMode.srcIn,
              ),
            ),
          if (widget.iconAsset != null) const SizedBox(width: 12),
          Expanded(
            child: TextField(
              controller: _controller,
              readOnly: true,
              onTap: _selectDate,
              decoration: InputDecoration(
                border: InputBorder.none,
                hintText: widget.hint,
                hintStyle: AppTextStyles.hintText.copyWith(
                  color: hasValue
                      ? colors.primary.withValues(alpha: 0.7)
                      : AppInputStyle.filledHint(colors),
                  fontSize: hasValue ? 13 : null,
                ),
              ),
              style: AppTextStyles.bodyText.copyWith(
                color: hasValue ? colors.primary : null,
                fontWeight: hasValue ? FontWeight.w500 : null,
              ),
            ),
          ),
          _CalendarMark(onTap: _selectDate),
        ],
      ),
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

class _LogoUploadBox extends StatelessWidget {
  final String uploadedFileName;
  final File? previewFile;
  final String? previewUrl;
  final VoidCallback onTap;
  final VoidCallback? onClear;
  final AppLocalizations localization;

  const _LogoUploadBox({
    required this.uploadedFileName,
    required this.previewFile,
    required this.previewUrl,
    required this.onTap,
    this.onClear,
    required this.localization,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final hasFile = uploadedFileName.isNotEmpty;
    final hasPreview = previewFile != null ||
        (previewUrl != null && previewUrl!.trim().isNotEmpty);

    return Container(
      decoration: _fieldBox(colors),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          if (hasFile && hasPreview)
            Container(
              width: double.infinity,
              height: 132,
              padding: const EdgeInsets.all(12),
              color: colors.onSurface.withOpacity(0.04),
              child: _buildPreview(colors),
            ),
          SizedBox(
            height: 54,
            child: Row(
              children: [
                const SizedBox(width: 16),
                Icon(
                  Icons.attach_file,
                  size: 22,
                  color: AppInputStyle.icon(colors, focused: false),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    hasFile
                        ? uploadedFileName
                        : localization.translate('uploadOfficeLogo'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.hintText
                        .copyWith(color: AppInputStyle.filledHint(colors)),
                  ),
                ),
                if (hasFile && onClear != null) ...[
                  GestureDetector(
                    onTap: onClear,
                    child: Container(
                      margin: const EdgeInsets.all(7),
                      padding: const EdgeInsets.all(7),
                      decoration: BoxDecoration(
                        color: colors.error,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        Icons.clear,
                        color: colors.onError,
                        size: 25,
                      ),
                    ),
                  ),
                ],
                GestureDetector(
                  onTap: onTap,
                  child: Container(
                    margin: const EdgeInsets.all(7),
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      color: colors.brandFill,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: SvgPicture.asset(
                      'assets/icons/upload-media.svg',
                      width: 25,
                      height: 25,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPreview(ColorScheme colors) {
    final file = previewFile;
    if (file != null) {
      return Image.file(
        file,
        fit: BoxFit.contain,
        gaplessPlayback: true,
        errorBuilder: (_, __, ___) =>
            Icon(Icons.image_outlined, color: colors.onSurface.withOpacity(0.55)),
      );
    }

    return Image.network(
      previewUrl!,
      fit: BoxFit.contain,
      gaplessPlayback: true,
      errorBuilder: (_, __, ___) =>
          Icon(Icons.image_outlined, color: colors.onSurface.withOpacity(0.55)),
      loadingBuilder: (context, child, progress) {
        if (progress == null) return child;
        return Center(child: CircularProgressIndicator(semanticsLabel: loadingSemanticsLabel(context), strokeWidth: 2));
      },
    );
  }
}

class _QuotationSaveOverlay extends StatelessWidget {
  const _QuotationSaveOverlay({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Stack(
      fit: StackFit.expand,
      children: [
        ModalBarrier(
          dismissible: false,
          color: colors.scrim.withOpacity(0.24),
        ),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 280),
            child: Material(
              color: colors.surface,
              borderRadius: BorderRadius.circular(12),
              elevation: 4,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(semanticsLabel: loadingSemanticsLabel(context), strokeWidth: 2),
                    ),
                    const SizedBox(width: 14),
                    Flexible(
                      child: Text(
                        message,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: colors.onSurface,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _LogoBackgroundToggle extends StatelessWidget {
  final bool value;
  final bool enabled;
  final bool isProcessing;
  final String title;
  final String subtitle;
  final ValueChanged<bool> onChanged;

  const _LogoBackgroundToggle({
    required this.value,
    required this.enabled,
    required this.isProcessing,
    required this.title,
    required this.subtitle,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: _fieldBox(colors),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: AppTextStyles.bodyText),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  style: AppTextStyles.hintText.copyWith(
                      color: AppInputStyle.filledHint(colors), fontSize: 12),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          if (isProcessing)
            SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(semanticsLabel: loadingSemanticsLabel(context), strokeWidth: 2),
            )
          else
            Switch(
              value: value,
              onChanged: enabled ? onChanged : null,
              inactiveThumbColor: enabled ? _offThumb(colors) : null,
              inactiveTrackColor: enabled ? _offTrack(colors) : null,
              trackOutlineColor:
                  const WidgetStatePropertyAll(Colors.transparent),
            ),
        ],
      ),
    );
  }
}

class _SwitchRow extends StatelessWidget {
  final String labelOn;
  final String labelOff;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _SwitchRow({
    required this.labelOn,
    required this.labelOff,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      constraints: const BoxConstraints(minHeight: 52),
      decoration: _fieldBox(colors),
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Row(
        children: [
          Expanded(
            child:
                Text(value ? labelOn : labelOff, style: AppTextStyles.bodyText),
          ),
          Switch(
            value: value,
            onChanged: onChanged,
            inactiveThumbColor: _offThumb(colors),
            inactiveTrackColor: _offTrack(colors),
            trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
          ),
        ],
      ),
    );
  }
}

class _PaymentTypeChips extends StatelessWidget {
  final String value; // 'cash' | 'cheque' | 'bankTransfer'
  final ValueChanged<String> onChanged;
  final String cashLabel;
  final String chequeLabel;
  final String bankLabel;

  const _PaymentTypeChips({
    required this.value,
    required this.onChanged,
    required this.cashLabel,
    required this.chequeLabel,
    required this.bankLabel,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final options = <String, String>{
      'cash': cashLabel,
      'cheque': chequeLabel,
      'bankTransfer': bankLabel,
    };
    return Wrap(
      spacing: 8,
      children: options.entries.map((e) {
        final selected = value == e.key;
        return ChoiceChip(
          label: Text(e.value),
          selected: selected,
          onSelected: (_) => onChanged(e.key),
          backgroundColor: AppInputStyle.fill(colors),
          selectedColor: colors.brandFill,
          checkmarkColor: colors.onBrandFill,
          labelStyle: TextStyle(
              color: selected ? colors.onBrandFill : colors.onSurface),
          side: BorderSide.none,
          shape: const StadiumBorder(),
        );
      }).toList(),
    );
  }
}

class _HelperLabelRow extends StatelessWidget {
  final List<String> labels;
  const _HelperLabelRow({required this.labels});

  @override
  Widget build(BuildContext context) {
    final style = AppTextStyles.hintText;
    return LayoutBuilder(
      builder: (context, c) {
        return Wrap(
          spacing: 16,
          runSpacing: 6,
          children: labels.map((t) => Text(t, style: style)).toList(),
        );
      },
    );
  }
}

class _DownpaymentRow extends StatelessWidget {
  final int index;
  final String method; // 'cash' | 'cheque' | 'bankTransfer' | 'other'
  final String number;
  final String date; // free-form string for now
  final String amount;

  final ValueChanged<String> onMethodChanged;
  final ValueChanged<String> onNumberChanged;
  final ValueChanged<String> onDateChanged;
  final ValueChanged<String> onAmountChanged;
  final VoidCallback onRemove;

  const _DownpaymentRow({
    required this.index,
    required this.method,
    required this.number,
    required this.date,
    required this.amount,
    required this.onMethodChanged,
    required this.onNumberChanged,
    required this.onDateChanged,
    required this.onAmountChanged,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      decoration: _rowGroupBox(colors),
      padding: const EdgeInsets.all(10),
      child: Column(
        children: [
          // Preserve the 6:2 row while the longest payment label fits. On a
          // narrow/scaled row the same two fields flow vertically, so neither
          // the method nor the auto-number is squeezed into a few characters.
          LayoutBuilder(builder: (context, constraints) {
            final methodField = _DropdownField(
              label: AppLocalizations.of(context).translate('paymentMethod'),
              value: method,
              items: [
                for (final key in const [
                  'cash',
                  'cheque',
                  'bankTransfer',
                  'other',
                ])
                  DropdownMenuItem(
                      value: key,
                      child:
                          Text(AppLocalizations.of(context).translate(key))),
              ],
              onChanged: (v) => onMethodChanged(v ?? 'cash'),
            );
            final numberField = _SmallTextField(
              hint: '1',
              value: number,
              onChanged: onNumberChanged, // will be ignored (readOnly)
              keyboardType: TextInputType.number,
              readOnly: true, // <---- auto-numbered
            );
            var labelWidth = 0.0;
            for (final item in methodField.items) {
              final painter = TextPainter(
                text: TextSpan(
                    text: (item.child as Text).data,
                    style: Theme.of(context).textTheme.titleMedium),
                textDirection: Directionality.of(context),
                textScaler: MediaQuery.textScalerOf(context),
              )..layout();
              if (painter.width > labelWidth) labelWidth = painter.width;
              painter.dispose();
            }
            // Existing 8px gap, 44px trailing space, 12px field insets and
            // 24px dropdown arrow; no viewport breakpoint or text-scale cap.
            final methodWidth = (constraints.maxWidth - 8 - 44) * 6 / 8;
            if (methodWidth < labelWidth + 24 + 24) {
              return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    methodField,
                    const SizedBox(height: 8),
                    numberField
                  ]);
            }
            // The number box lines up with the method box, under its label.
            return Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Expanded(flex: 6, child: methodField),
              const SizedBox(width: 8),
              Expanded(flex: 2, child: numberField),
              const SizedBox(width: 44)
            ]);
          }),
          const SizedBox(height: 8),

          // Second line: date + amount
          LayoutBuilder(
            builder: (context, constraints) {
              final availableWidth = constraints.maxWidth;
              final buttonWidth = 44.0; // Delete button + spacing
              final spacingWidth = 12.0; // SizedBox widths
              final fieldWidth =
                  (availableWidth - buttonWidth - spacingWidth) / 2;

              return Row(
                children: [
                  SizedBox(
                    width: fieldWidth,
                    child: _SmallDateField(
                      hint: 'YYYY-MM-DD',
                      value: date, // prefilled like "2025-"
                      onChanged: onDateChanged,
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: fieldWidth,
                    child: _SmallTextField(
                      hint: AppLocalizations.of(context).translate('amount'),
                      value: amount,
                      onChanged: onAmountChanged,
                      keyboardType: TextInputType.number,
                    ),
                  ),
                  const SizedBox(width: 4),
                  SizedBox(
                    width: 40,
                    child: IconButton(
                      onPressed: onRemove,
                      icon: const Icon(Icons.delete_outline, size: 20),
                      tooltip: AppLocalizations.of(context).translate('remove'),
                      padding: EdgeInsets.zero,
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

// A cell of the Quotation tables. Read-only cells (auto-numbered) are plain text.
class _SmallTextField extends StatelessWidget {
  final String hint;
  final String value;
  final ValueChanged<String> onChanged;
  final TextInputType? keyboardType;
  final bool readOnly;

  const _SmallTextField({
    required this.hint,
    required this.value,
    required this.onChanged,
    this.keyboardType,
    this.readOnly = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    if (readOnly) {
      // For read-only fields (like auto-numbered fields), use simple text display
      return Container(
        constraints: const BoxConstraints(minHeight: 52),
        decoration: _fieldBox(colors),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        alignment: AlignmentDirectional.centerStart,
        child: Text(
          value.isEmpty ? hint : value,
          style: value.isEmpty
              ? AppTextStyles.hintText.copyWith(
                  color: AppInputStyle.filledHint(colors), fontSize: 14)
              : AppTextStyles.bodyText.copyWith(fontSize: 14),
          overflow: TextOverflow.ellipsis,
          maxLines: 1,
        ),
      );
    }

    return AppValueTextField(
      style: AppFieldStyle.compact,
      hint: hint,
      value: value,
      onChanged: onChanged,
      keyboardType: keyboardType,
    );
  }
}

class _SmallDateField extends StatefulWidget {
  final String hint;
  final String value;
  final ValueChanged<String> onChanged;

  const _SmallDateField({
    required this.hint,
    required this.value,
    required this.onChanged,
  });

  @override
  State<_SmallDateField> createState() => _SmallDateFieldState();
}

class _SmallDateFieldState extends State<_SmallDateField> {
  late final TextEditingController _c;

  @override
  void initState() {
    super.initState();
    _c = TextEditingController(text: widget.value);
  }

  @override
  void didUpdateWidget(covariant _SmallDateField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value) _c.text = widget.value;
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _selectDate() async {
    // Parse existing date or use current date as default
    DateTime initialDate = DateTime.now();
    if (widget.value.isNotEmpty) {
      try {
        initialDate = DateTime.parse(widget.value);
      } catch (e) {
        // If parsing fails, use current date
        initialDate = DateTime.now();
      }
    }

    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: initialDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2050),
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: Theme.of(context).colorScheme.copyWith(
                  primary: AppColors.primary, // Calendar header color
                  onPrimary: Colors.white, // Header text color
                  surface: Theme.of(context).colorScheme.surface,
                  onSurface: Theme.of(context).colorScheme.onSurface,
                ),
          ),
          child: child!,
        );
      },
    );

    if (picked != null) {
      // Format date as YYYY-MM-DD
      final formattedDate =
          '${picked.year.toString().padLeft(4, '0')}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';

      _c.text = formattedDate;
      widget.onChanged(formattedDate);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      constraints: const BoxConstraints(minHeight: 52),
      decoration: _fieldBox(colors),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: _selectDate,
          borderRadius: BorderRadius.circular(10),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    _c.text.isEmpty ? widget.hint : _c.text,
                    style: _c.text.isEmpty
                        ? AppTextStyles.hintText.copyWith(
                            color: AppInputStyle.filledHint(colors),
                            fontSize: 14)
                        : AppTextStyles.bodyText.copyWith(fontSize: 14),
                    overflow: TextOverflow.ellipsis,
                    maxLines: 1,
                  ),
                ),
                const SizedBox(width: 4),
                Icon(
                  Icons.calendar_today,
                  size: 14,
                  color: AppInputStyle.icon(colors, focused: false),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DropdownField extends StatelessWidget {
  final String label;
  final String value;
  final List<DropdownMenuItem<String>> items;
  final ValueChanged<String?> onChanged;

  const _DropdownField({
    required this.label,
    required this.value,
    required this.items,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: AppTextStyles.sectionLabel),
        const SizedBox(height: 4),
        Container(
          constraints: const BoxConstraints(minHeight: 52),
          decoration: _fieldBox(colors),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          alignment: AlignmentDirectional.centerStart,
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              value: value.isEmpty ? null : value,
              isExpanded: true,
              itemHeight: null,
              items: items,
              onChanged: onChanged,
            ),
          ),
        ),
      ],
    );
  }
}

class _AdministrativeFeeRow extends StatelessWidget {
  final int index;
  final String title;
  final String amount;
  final Function(int, String) onTitleChanged;
  final Function(int, String) onAmountChanged;
  final VoidCallback onRemove;

  const _AdministrativeFeeRow({
    required this.index,
    required this.title,
    required this.amount,
    required this.onTitleChanged,
    required this.onAmountChanged,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final loc = AppLocalizations.of(context);

    // One column, so each field has the card's full width. The delete action
    // shares the first label's line instead of taking a column of its own.
    return Container(
      decoration: _rowGroupBox(colors),
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(start: 2),
                  child: Text(
                    loc.translate('serviceName'),
                    style: AppTextStyles.sectionLabel,
                  ),
                ),
              ),
              IconButton(
                tooltip: MaterialLocalizations.of(context).deleteButtonTooltip,
                onPressed: onRemove,
                icon: const Icon(Icons.delete_outline),
                color: colors.error,
                iconSize: 20,
                padding: EdgeInsets.zero,
                alignment: AlignmentDirectional.centerEnd,
              ),
            ],
          ),
          _SmallTextField(
            hint: loc.translate('serviceNameHint'),
            value: title,
            onChanged: (v) => onTitleChanged(index, v),
          ),
          const SizedBox(height: 12),
          _LabelWithCurrency(loc.translate('amount')),
          _SmallTextField(
            hint: '0.00',
            value: amount,
            onChanged: (v) => onAmountChanged(index, v),
            keyboardType: TextInputType.number,
          ),
        ],
      ),
    );
  }
}

// Welcome Message Mode Selector Widget
class _WelcomeMessageModeSelector extends StatelessWidget {
  final WelcomeMessageMode mode;
  final ValueChanged<WelcomeMessageMode> onModeChanged;

  const _WelcomeMessageModeSelector({
    required this.mode,
    required this.onModeChanged,
  });

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;

    return Column(
      children: [
        // Auto mode option
        _WelcomeModeOption(
          title: loc.translate('useTemplateMessage'),
          subtitle: loc.translate('autoGenerateWelcomeMessage'),
          isSelected: mode == WelcomeMessageMode.auto,
          onTap: () => onModeChanged(WelcomeMessageMode.auto),
          icon: Icons.auto_awesome,
          colors: colors,
        ),
        const SizedBox(height: 8),

        // Custom mode option
        _WelcomeModeOption(
          title: loc.translate('customMessage'),
          subtitle: loc.translate('writeYourOwnWelcomeMessage'),
          isSelected: mode == WelcomeMessageMode.custom,
          onTap: () => onModeChanged(WelcomeMessageMode.custom),
          icon: Icons.edit,
          colors: colors,
        ),
        const SizedBox(height: 8),

        // Hidden mode option
        _WelcomeModeOption(
          title: loc.translate('hideWelcomeMessage'),
          subtitle: loc.translate('noWelcomeSectionInPdf'),
          isSelected: mode == WelcomeMessageMode.hidden,
          onTap: () => onModeChanged(WelcomeMessageMode.hidden),
          icon: Icons.visibility_off,
          colors: colors,
        ),
      ],
    );
  }
}

// Individual welcome mode option widget
class _WelcomeModeOption extends StatelessWidget {
  final String title;
  final String subtitle;
  final bool isSelected;
  final VoidCallback onTap;
  final IconData icon;
  final ColorScheme colors;

  const _WelcomeModeOption({
    required this.title,
    required this.subtitle,
    required this.isSelected,
    required this.onTap,
    required this.icon,
    required this.colors,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        // Both states keep the same width, so choosing never moves the row.
        border: Border.all(
          color: isSelected ? colors.primary : Colors.transparent,
          width: 2,
        ),
        borderRadius: BorderRadius.circular(AppInputStyle.fieldRadius),
        color: isSelected
            ? colors.primary.withValues(alpha: 0.08)
            : AppInputStyle.fill(colors),
      ),
      child: Material(
          color: Colors.transparent,
          child: ListTile(
            onTap: onTap,
            leading: Icon(
              icon,
              color: isSelected ? colors.primary : colors.onSurfaceVariant,
            ),
            title: Text(
              title,
              style: TextStyle(
                fontSize: 12,
                fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                color: isSelected ? colors.primary : colors.onSurface,
              ),
            ),
            subtitle: Text(
              subtitle,
              style: TextStyle(
                fontSize: 8,
                color: isSelected
                    ? colors.primary.withValues(alpha: 0.7)
                    : colors.onSurfaceVariant,
              ),
            ),
            trailing: isSelected
                ? Icon(Icons.check_circle, color: colors.primary)
                : Icon(Icons.radio_button_unchecked,
                    color: colors.onSurfaceVariant.withValues(alpha: 0.5)),
          )),
    );
  }
}
