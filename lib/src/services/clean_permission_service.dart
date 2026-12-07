import 'package:broker_wallet/src/constants/app_colors.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'dart:io';
import 'package:broker_wallet/src/common/localization/localization_delegate.dart';
import 'package:broker_wallet/src/common/utils/app_notifier.dart';

/// Clean permission service with edge case handling.
///
/// A permission is requested at the moment of use with the system's own
/// dialog only: there is no app-made explanation dialog before it. A
/// permanently denied permission still leads to the Settings dialog, and a
/// denied one to a short message.
///
/// Gallery, video and document selection need no permission here: the
/// system pickers (PHPicker on iOS 14+, the system picker on Android) give
/// the app access to exactly the items the user picks.
class CleanPermissionService {
  static final CleanPermissionService _instance =
      CleanPermissionService._internal();
  factory CleanPermissionService() => _instance;
  CleanPermissionService._internal();

  /// A browser has one location permission, which the plugin names
  /// [Permission.location]; asking it for "when in use" throws there.
  static Permission get _location =>
      kIsWeb ? Permission.location : Permission.locationWhenInUse;

  // ============================================================================
  // 📸 CAMERA PERMISSION
  // ============================================================================

  /// Request camera permission with full flow
  Future<PermissionStatus> requestCameraPermission(BuildContext context) async {
    final loc = AppLocalizations.of(context);

    // Check current status
    final currentStatus = await Permission.camera.status;

    if (currentStatus.isGranted) {
      return currentStatus;
    }

    if (currentStatus.isPermanentlyDenied) {
      await _showSettingsDialog(
        context: context,
        title: loc.translate('cameraPermissionRequired'),
        message: loc.translate('cameraPermissionPermanentlyDenied'),
        settingsMessage: loc.translate('enableCameraInSettings'),
      );
      return currentStatus;
    }

    // Request the permission with the system dialog
    final result = await Permission.camera.request();

    // Handle the result
    if (result.isPermanentlyDenied) {
      await _showSettingsDialog(
        context: context,
        title: loc.translate('cameraPermissionRequired'),
        message: loc.translate('cameraPermissionPermanentlyDenied'),
        settingsMessage: loc.translate('enableCameraInSettings'),
      );
    } else if (result.isDenied) {
      _showPermissionDeniedSnackBar(
          context, loc.translate('cameraPermissionDenied'));
    }

    return result;
  }

  // ============================================================================
  // 📍 LOCATION PERMISSION
  // ============================================================================

  /// Request location permission with full flow
  Future<PermissionStatus> requestLocationPermission(
      BuildContext context) async {
    final loc = AppLocalizations.of(context);

    // Check current status
    final currentStatus = await _location.status;

    if (currentStatus.isGranted) {
      return currentStatus;
    }

    if (currentStatus.isPermanentlyDenied) {
      await _showSettingsDialog(
        context: context,
        title: loc.translate('locationPermissionRequired'),
        message: loc.translate('locationPermissionPermanentlyDenied'),
        settingsMessage: loc.translate('enableLocationInSettings'),
      );
      return currentStatus;
    }

    // Request the permission with the system dialog
    final result = await _location.request();

    // Handle the result
    if (result.isPermanentlyDenied) {
      await _showSettingsDialog(
        context: context,
        title: loc.translate('locationPermissionRequired'),
        message: loc.translate('locationPermissionPermanentlyDenied'),
        settingsMessage: loc.translate('enableLocationInSettings'),
      );
    } else if (result.isDenied) {
      _showPermissionDeniedSnackBar(
          context, loc.translate('locationPermissionDenied'));
    }

    return result;
  }

  // ============================================================================
  // 🎤 MICROPHONE PERMISSION (for video recording)
  // ============================================================================

  /// Request microphone permission
  Future<PermissionStatus> requestMicrophonePermission(
      BuildContext context) async {
    final loc = AppLocalizations.of(context);

    final currentStatus = await Permission.microphone.status;

    if (currentStatus.isGranted) {
      return currentStatus;
    }

    if (currentStatus.isPermanentlyDenied) {
      await _showSettingsDialog(
        context: context,
        title: loc.translate('microphonePermissionRequired'),
        message: loc.translate('microphonePermissionPermanentlyDenied'),
        settingsMessage: loc.translate('enableMicrophoneInSettings'),
      );
      return currentStatus;
    }

    final result = await Permission.microphone.request();

    if (result.isPermanentlyDenied) {
      await _showSettingsDialog(
        context: context,
        title: loc.translate('microphonePermissionRequired'),
        message: loc.translate('microphonePermissionPermanentlyDenied'),
        settingsMessage: loc.translate('enableMicrophoneInSettings'),
      );
    } else if (result.isDenied) {
      _showPermissionDeniedSnackBar(
          context, loc.translate('microphonePermissionDenied'));
    }

    return result;
  }

  // ============================================================================
  // 🎥 CAMERA + MICROPHONE (for video recording)
  // ============================================================================

  /// Request both camera and microphone for video recording
  Future<Map<Permission, PermissionStatus>>
      requestCameraAndMicrophonePermissions(BuildContext context) async {
    // Check current statuses
    final cameraStatus = await Permission.camera.status;
    final micStatus = await Permission.microphone.status;

    Map<Permission, PermissionStatus> results = {
      Permission.camera: cameraStatus,
      Permission.microphone: micStatus,
    };

    if (cameraStatus.isGranted && micStatus.isGranted) {
      return results;
    }

    // Request permissions individually to handle each result properly
    if (!cameraStatus.isGranted) {
      final newCameraStatus = await requestCameraPermission(context);
      results[Permission.camera] = newCameraStatus;
    }

    if (!micStatus.isGranted) {
      final newMicStatus = await requestMicrophonePermission(context);
      results[Permission.microphone] = newMicStatus;
    }

    return results;
  }

  // ============================================================================
  // ✅ PERMISSION CHECKING UTILITIES
  // ============================================================================

  /// Check if camera permission is granted
  Future<bool> hasCameraPermission() async {
    final status = await Permission.camera.status;
    return status.isGranted;
  }

  /// Check if storage/media permissions are granted
  Future<bool> hasStoragePermission() async {
    if (Platform.isAndroid) {
      final photosStatus = await Permission.photos.status;
      final videosStatus = await Permission.videos.status;
      return photosStatus.isGranted ||
          photosStatus.isLimited ||
          videosStatus.isGranted ||
          videosStatus.isLimited;
    } else {
      final photosStatus = await Permission.photos.status;
      return photosStatus.isGranted || photosStatus.isLimited;
    }
  }

  /// Check if location permission is granted
  Future<bool> hasLocationPermission() async {
    final status = await _location.status;
    return status.isGranted;
  }

  // ============================================================================
  // 🎨 UI HELPER METHODS
  // ============================================================================

  /// Show settings dialog when permission is permanently denied
  Future<void> _showSettingsDialog({
    required BuildContext context,
    required String title,
    required String message,
    required String settingsMessage,
  }) async {
    final loc = AppLocalizations.of(context);

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext context) {
        return AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.orange.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.settings,
                  color: Colors.orange,
                  size: 28,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                message,
                style: TextStyle(
                  fontSize: 16,
                  color: Colors.grey[700],
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.wash(
                      Colors.orange[50]!, Colors.orange),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Theme.of(context).colorScheme.adaptive(Colors.orange[200]!,
                      Colors.orange.withValues(alpha: 0.5))),
                ),
                child: Row(
                  children: [
                    Icon(Icons.arrow_forward,
                        color: Colors.orange[600], size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        settingsMessage,
                        style: TextStyle(
                          fontSize: 14,
                          color: Theme.of(context).colorScheme.adaptive(
                              Colors.orange[800]!, Colors.orange[200]!),
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(
                loc.translate('cancel'),
                style: TextStyle(
                  color: Colors.grey[600],
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            ElevatedButton(
              onPressed: () {
                Navigator.of(context).pop();
                openAppSettings();
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.orange,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              child: Text(
                loc.translate('openSettings'),
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ],
        );
      },
    );
  }

  /// Show snackbar for permission denied
  void _showPermissionDeniedSnackBar(BuildContext context, String message) {
    AppNotifier.show(context, message, isError: false);
  }
}
