import 'package:flutter/widgets.dart';

import 'package:broker_wallet/src/services/quota_helper.dart';

/// Records that a PDF was made from pictures. One call is one stored PDF however
/// many pictures went into it, and it is made only after the PDF was saved, so a
/// failed, cancelled or discarded conversion never uses an allowance.
abstract interface class ImagePdfUsageRecorder {
  Future<void> recordConversion(String userId);
}

/// The Images to PDF tool's boundary to the free-plan limit.
///
/// The limit is QuotaHelper's: server-authoritative when
/// `SUBSCRIPTION_BACKEND` is on, and absent when it is off. This gate
/// decides nothing itself - it is the one seam the Images to PDF tool calls, so the
/// whole tool follows whatever quota policy the app is configured for.
///
/// It used to write counters into the legacy Firestore `users/{uid}`
/// document. Those writes were removed on 2026-12-09 with the rest of the
/// obsolete Firebase backend; they had already been throwing and swallowing
/// the error on every call, so no counter was being kept.
abstract interface class ImagePdfUsageGate implements ImagePdfUsageRecorder {
  /// Whether [userId] may start another conversion; shows the plan-limit dialog
  /// and returns false when the limit is reached.
  Future<bool> allowNewConversion(BuildContext context, String userId);
}

/// The gate the tool uses, deferring the whole decision to QuotaHelper.
class LegacyFirestoreImagePdfUsageGate implements ImagePdfUsageGate {
  const LegacyFirestoreImagePdfUsageGate();

  static const String section = 'imageToPdf';

  @override
  Future<bool> allowNewConversion(BuildContext context, String userId) {
    return QuotaHelper.checkAndWarnQuota(
      context: context,
      uid: userId,
      section: section,
      toolName: section,
    );
  }

  @override
  Future<void> recordConversion(String userId) async {
    // Nothing to record on the client: the server counts a creation in
    // the transaction that saves it, and with the subscription backend off
    // there is no counter at all. Kept as the seam the tool already calls.
  }
}
