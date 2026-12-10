import 'package:flutter/widgets.dart';

import 'package:broker_wallet/src/services/quota_helper.dart';

/// Records that a signed document was saved. One call is one signed document
/// however many items it carries, and it is made only after the document was
/// stored, so a failed or cancelled save never uses an allowance.
abstract interface class SignatureUsageRecorder {
  Future<void> recordSignedDocument(String userId);
}

/// The Signature tool's boundary to the free-plan limit.
///
/// The limit is QuotaHelper's: server-authoritative when
/// `SUBSCRIPTION_BACKEND` is on, and absent when it is off. This gate
/// decides nothing itself - it is the one seam the Signature tool calls, so the
/// whole tool follows whatever quota policy the app is configured for.
///
/// It used to write counters into the legacy Firestore `users/{uid}`
/// document. Those writes were removed on 2026-12-09 with the rest of the
/// obsolete Firebase backend; they had already been throwing and swallowing
/// the error on every call, so no counter was being kept.
abstract interface class SignatureUsageGate implements SignatureUsageRecorder {
  /// Whether [userId] may save another signed document; shows the plan-limit
  /// dialog and returns false when the limit is reached.
  Future<bool> allowNewSignedDocument(BuildContext context, String userId);
}

/// The gate the tool uses, deferring the whole decision to QuotaHelper.
class LegacyFirestoreSignatureUsageGate implements SignatureUsageGate {
  const LegacyFirestoreSignatureUsageGate();

  static const String section = 'signature';

  @override
  Future<bool> allowNewSignedDocument(BuildContext context, String userId) {
    return QuotaHelper.checkAndWarnQuota(
      context: context,
      uid: userId,
      section: section,
      toolName: section,
    );
  }

  @override
  Future<void> recordSignedDocument(String userId) async {
    // Nothing to record on the client: the server counts a creation in
    // the transaction that saves it, and with the subscription backend off
    // there is no counter at all. Kept as the seam the tool already calls.
  }
}
