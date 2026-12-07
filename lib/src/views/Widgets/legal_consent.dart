import 'package:broker_wallet/src/common/localization/localization_delegate.dart';
import 'package:broker_wallet/src/constants/app_colors.dart';
import 'package:broker_wallet/src/constants/constants.dart';
import 'package:broker_wallet/src/views/Screens/home/Profile/legal_information_view.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

/// The sentence at [textKey] with its `{terms}` and `{privacy}` places turned
/// into links that open the two documents.
///
/// It is used signed out, so the pages are pushed directly: their routes are
/// protected and would send a visitor back to Welcome.
class LegalLinksText extends StatefulWidget {
  const LegalLinksText(this.textKey,
      {super.key, this.style, this.textAlign = TextAlign.start});

  final String textKey;
  final TextStyle? style;
  final TextAlign textAlign;

  @override
  State<LegalLinksText> createState() => _LegalLinksTextState();
}

class _LegalLinksTextState extends State<LegalLinksText> {
  late final TapGestureRecognizer _terms = TapGestureRecognizer()
    ..onTap = () => _open(const TermsConditionsView());
  late final TapGestureRecognizer _privacy = TapGestureRecognizer()
    ..onTap = () => _open(const PrivacyPolicyView());

  void _open(Widget page) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
  }

  @override
  void dispose() {
    _terms.dispose();
    _privacy.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final theme = Theme.of(context);
    // The darker brand green on light backgrounds: small link text needs it.
    final linkStyle = TextStyle(
      color: theme.brightness == Brightness.dark
          ? theme.colorScheme.primary
          : AppColors.primaryFill,
      fontWeight: FontWeight.w600,
      decoration: TextDecoration.underline,
    );

    final spans = <InlineSpan>[];
    loc.translate(widget.textKey).splitMapJoin(
      RegExp(r'\{(terms|privacy)\}'),
      onMatch: (match) {
        final terms = match[1] == 'terms';
        spans.add(TextSpan(
          text: loc.translate(terms ? 'termsConditions' : 'privacyPolicy'),
          style: linkStyle,
          recognizer: terms ? _terms : _privacy,
        ));
        return '';
      },
      onNonMatch: (words) {
        if (words.isNotEmpty) spans.add(TextSpan(text: words));
        return '';
      },
    );

    return Text.rich(
      TextSpan(children: spans),
      style: widget.style ?? AppTextStyles.bodyText,
      textAlign: widget.textAlign,
    );
  }
}

/// The agreement an account cannot be created without: a checkbox, the sentence
/// with its two links, and the message shown when someone tries to continue
/// without it.
class TermsAgreementField extends StatelessWidget {
  const TermsAgreementField({
    super.key,
    required this.value,
    required this.onChanged,
    this.showError = false,
  });

  final bool value;
  final ValueChanged<bool> onChanged;
  final bool showError;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // The whole row ticks the box; the links keep their own tap.
        InkWell(
          onTap: () => onChanged(!value),
          borderRadius: BorderRadius.circular(12),
          child: Row(
            children: [
              Checkbox(
                value: value,
                onChanged: (v) => onChanged(v ?? false),
                activeColor: AppColors.primaryFill,
                isError: showError,
                semanticLabel: loc
                    .translate('agreeToTermsLabel')
                    .replaceAll('{terms}', loc.translate('termsConditions'))
                    .replaceAll('{privacy}', loc.translate('privacyPolicy')),
              ),
              const SizedBox(width: 4),
              const Expanded(
                child: Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: LegalLinksText('agreeToTermsLabel'),
                ),
              ),
            ],
          ),
        ),
        if (showError)
          Semantics(
            liveRegion: true,
            child: Padding(
              padding: const EdgeInsetsDirectional.only(start: 12, top: 4),
              child: Text(
                loc.translate('termsRequired'),
                style: AppTextStyles.bodyText.copyWith(
                  color: colors.error,
                  fontSize: 12,
                ),
              ),
            ),
          ),
      ],
    );
  }
}
