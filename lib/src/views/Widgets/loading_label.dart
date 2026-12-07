import 'package:broker_wallet/src/common/localization/localization_delegate.dart';
import 'package:flutter/widgets.dart';

/// The spoken name of a progress indicator ("Loading"), for TalkBack and
/// VoiceOver: a spinner has no text of its own. Null when the subtree has no
/// app localization, which leaves the indicator as it was.
String? loadingSemanticsLabel(BuildContext context) =>
    Localizations.of<AppLocalizations>(context, AppLocalizations)
        ?.translate('loading');
