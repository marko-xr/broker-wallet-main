import 'package:flutter/widgets.dart';

import 'package:broker_wallet/src/services/quota_helper.dart';
import 'package:broker_wallet/src/services/scanner/scanner_usage_recorder.dart';

/// The Scanner's boundary to the free-plan limit.
///
/// The limit is [QuotaHelper]'s: server-authoritative when
/// `SUBSCRIPTION_BACKEND` is on, and absent when it is off. This gate decides
/// nothing itself — it is the one seam the Scanner calls, so the whole tool
/// follows whatever quota policy the app is configured for.
///
/// It used to write counters into the legacy Firestore `users/{uid}` document
/// (`counts.scanner`, `lifetimeCreated.scanner`). Those writes were removed on
/// 2026-12-09 with the rest of the obsolete Firebase backend; they had already
/// been throwing and swallowing the error on every call, so no counter was
/// being kept. The server counts a creation in the same transaction that saves
/// it, which is why [recordScan] has nothing left to do.
abstract interface class ScannerUsageGate implements ScannerUsageRecorder {
  /// Whether [userId] may start another scan; shows the plan-limit dialog and
  /// returns false when the limit is reached.
  Future<bool> allowNewScan(BuildContext context, String userId);
}

/// The gate the Scanner uses, deferring the whole decision to [QuotaHelper].
class LegacyFirestoreScannerUsageGate implements ScannerUsageGate {
  const LegacyFirestoreScannerUsageGate();

  static const String section = 'scanner';

  @override
  Future<bool> allowNewScan(BuildContext context, String userId) {
    return QuotaHelper.checkAndWarnQuota(
      context: context,
      uid: userId,
      section: section,
      toolName: section,
    );
  }

  @override
  Future<void> recordScan(String userId) async {
    // Nothing to record on the client: the server counts a creation in the
    // transaction that saves it, and with the subscription backend off there
    // is no counter at all. Kept as the seam the Scanner already calls.
  }
}
