import 'package:broker_wallet/src/constants/app_colors.dart';
import 'package:broker_wallet/src/services/app_access_policy.dart';
import 'package:broker_wallet/src/constants/constants.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:broker_wallet/src/services/legacy_quota_store.dart';
import 'package:broker_wallet/src/common/utils/app_notifier.dart';
import 'package:broker_wallet/src/common/localization/localization_delegate.dart';
import 'package:broker_wallet/src/config/supabase_config.dart';
import 'package:broker_wallet/src/services/subscription/subscription_server_state.dart';
import 'package:broker_wallet/src/viewmodels/subscription_state_controller.dart';
import 'package:broker_wallet/src/views/Screens/home/Profile/SubscriptionPlan/subscription_presentation.dart';
import 'package:provider/provider.dart';

/// Helper class to show quota-related dialogs and handle quota checks
/// FREE PLAN LIMIT: 3 items per section
class QuotaHelper {
  /// Check if user can add an item to a section (FREE = 3 items limit)
  /// Returns true if allowed, false if quota exceeded (and shows dialog)
  /// For toolkit, use toolName to customize the message (e.g., 'Scanner', 'Signature')
  static Future<bool> checkAndWarnQuota({
    required BuildContext context,
    required String uid,
    required String section,
    String?
        toolName, // Optional: for toolkit features like "Scanner", "Signature", etc.
  }) async {
    if (SupabaseConfig.subscriptionBackendEnabled) {
      // Offline read-only, the last state the server confirmed in this session
      // decides, counting every new item started since: a sixth item can never
      // be started without the server, and an unknown state is never Plus.
      if (!AppAccessPolicy.isOnline) {
        final controller = context.read<SubscriptionStateController>();
        return _explain(
          context,
          controller,
          controller.decideWithoutServer(section),
          section,
          toolName,
        );
      }
      return checkOnServer(
        context: context,
        section: section,
        toolName: toolName,
      );
    }
    // OFF-2b-2: offline read-only the legacy quota is not read (no Firestore
    // request); the answer is the one it already gives when it cannot read:
    // allowed, so the local tools keep working.
    if (!AppAccessPolicy.isOnline) return true;
    const freeLimit = 3; // FREE users can add 3 items per section

    try {
      // Get user's plan and current count
      final userDoc =
          await legacyQuotaFirestore().collection('users').doc(uid).get();

      if (!userDoc.exists) return true; // Allow if user doc doesn't exist yet

      final data = userDoc.data() as Map<String, dynamic>;
      final plan = data['plan'] as String? ?? 'free';

      // Premium users have no limits
      if (plan != 'free') return true;

      // FREE users: Check LIFETIME created quota (not current count)
      // This prevents deleting items to add new ones
      final lifetimeCreated =
          data['lifetimeCreated'] as Map<String, dynamic>? ?? {};
      final lifetimeCount = lifetimeCreated[section] as int? ?? 0;

      if (lifetimeCount >= freeLimit) {
        if (context.mounted) {
          await _showQuotaExceededDialog(
            context,
            section,
            lifetimeCount,
            freeLimit,
            toolName: toolName,
          );
        }
        return false;
      }

      return true;
    } catch (e) {
      return true; // Fail open for better UX
    }
  }

  /// The server's fresh decision for one new item. Fails closed: when the
  /// state cannot be verified, nothing new is started and the user is told.
  static Future<bool> checkOnServer({
    required BuildContext context,
    required String section,
    String? toolName,
  }) async {
    final controller = context.read<SubscriptionStateController>();
    final decision = await controller.checkCreate(section);
    if (decision == QuotaDecision.allowed) return true;
    if (!context.mounted) return false;
    return _explain(context, controller, decision, section, toolName);
  }

  /// Shows why a new item may not start. Returns whether it may.
  static Future<bool> _explain(
    BuildContext context,
    SubscriptionStateController controller,
    QuotaDecision decision,
    String section,
    String? toolName,
  ) async {
    if (decision == QuotaDecision.allowed) return true;
    final localization = AppLocalizations.of(context);
    switch (decision) {
      case QuotaDecision.limitReached:
        final category = SubscriptionServerState.categoryOf(section);
        await _showQuotaExceededDialog(
          context,
          section,
          controller.serverState?.created[category] ??
              SubscriptionPolicy.freeCreationsPerCategory,
          SubscriptionPolicy.freeCreationsPerCategory,
          toolName: toolName,
        );
      case QuotaDecision.readOnly:
        AppNotifier.show(
          context,
          localization.translate('quotaAccountReadOnly'),
          isError: true,
        );
      case QuotaDecision.unavailable:
        AppNotifier.show(
          context,
          localization.translate('quotaCheckUnavailable'),
          isError: true,
        );
      case QuotaDecision.allowed:
        break;
    }
    return false;
  }

  /// Translate section or toolkit name to localized version
  static String _translateName(AppLocalizations localization, String name) {
    // Convert to lowercase for case-insensitive matching
    final lowerName = name.toLowerCase();

    // Map of section/toolkit names to translation keys
    final Map<String, String> nameMap = {
      // Sections
      'requests': 'requests',
      'offers': 'offers',
      'owners': 'owners',
      'offices': 'offices',
      'brokers': 'brokers',
      'watchmen': 'watchmen',
      'quotations': 'quotations',
      // Toolkit names
      'scanner': 'scanner',
      'signature': 'signature',
      'image to pdf': 'convertImagesToPdf',
      'imagetopdf': 'convertImagesToPdf',
      'combine pdf': 'combinePdfs',
      'combinepdf': 'combinePdfs',
      'combinepdfs': 'combinePdfs',
    };

    // Try to find matching translation key
    final translationKey = nameMap[lowerName];
    if (translationKey != null) {
      return localization.translate(translationKey);
    }

    // If no match found, return original name
    return name;
  }

  /// Show dialog when quota is exceeded
  static Future<void> _showQuotaExceededDialog(
    BuildContext context,
    String section,
    int currentCount,
    int limit, {
    String? toolName,
  }) async {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final localization = AppLocalizations.of(context);

    // Translate section/toolkit name
    final translatedName = toolName != null
        ? _translateName(localization, toolName)
        : _translateName(localization, section);

    // Customize message based on section
    String message;
    if (toolName != null) {
      // Toolkit message
      message = localization
          .translate('quotaToolkitMessage')
          .replaceAll('{count}', '$currentCount')
          .replaceAll('{toolName}', translatedName)
          .replaceAll('{limit}', '$limit');
    } else {
      // Regular section message
      message = localization
          .translate('quotaSectionMessage')
          .replaceAll('{count}', '$currentCount')
          .replaceAll('{section}', translatedName)
          .replaceAll('{limit}', '$limit');
    }

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        icon: Icon(
          Icons.lock,
          color: colors.error,
          size: 48,
        ),
        title: Text(localization.translate('freePlanLimitReached')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              message,
              style: theme.textTheme.bodyLarge,
            ),
            // The legacy block names old prices and features. The server path
            // links to the plans screen, which shows the approved ones.
            if (!SupabaseConfig.subscriptionBackendEnabled) ...[
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colors.primary.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.workspace_premium,
                          color: colors.primary, size: 20),
                      const SizedBox(width: 8),
                      Text(
                        localization.translate('upgradeToPremium'),
                        style: theme.textTheme.titleSmall!.copyWith(
                          fontWeight: FontWeight.bold,
                          color: colors.primary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                      '✓ ${localization.translate('unlimitedItemsInAllSections')}'),
                  Text('✓ ${localization.translate('prioritySupport')}'),
                  Text('✓ ${localization.translate('advancedAnalytics')}'),
                  const SizedBox(height: 8),
                  Text(
                    localization.translate('premiumPricing'),
                    style: theme.textTheme.labelLarge!.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(localization.translate('notNow')),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(context);
              context.push('/subscription');
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primaryFill,
              foregroundColor: Colors.white,
            ),
            child: Text(
              localization.translate('upgradeNow'),
              style: AppTextStyles.buttonText.copyWith(color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }

  /// Show a success message after adding an item
  static void showSuccessMessage(BuildContext context, String section) {
    AppNotifier.show(context, 'Item added to $section successfully!',
        isError: false, duration: const Duration(seconds: 2));
  }

  /// Show an error message
  static void showErrorMessage(BuildContext context, String message) {
    AppNotifier.show(context, message, isError: true);
  }
}
