import UIKit
import Flutter
import FirebaseCore
import GoogleMaps
import firebase_messaging
import UserNotifications

// UIScene lifecycle (required when building with Xcode 27 / the iOS 27 SDK).
// Info.plist declares FlutterSceneDelegate, so the storyboard's
// FlutterViewController and its engine are created when the scene connects,
// after application(_:didFinishLaunchingWithOptions:) has returned. Plugins and
// app-level method channels are therefore registered in
// didInitializeImplicitFlutterEngine below, never from `window` at launch.
// https://docs.flutter.dev/release/breaking-changes/uiscenedelegate
@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // 1️⃣ Initialize Firebase
    FirebaseApp.configure()

    // 2️⃣ Initialize Google Maps SDK - USE THE SAME KEY AS ANDROID
    GMSServices.provideAPIKey("AIzaSyCRZjgq_0AxXDWyZ2a44EKnP7wHkFavmtE")

    // 3️⃣ Make Firebase Messaging the notification center delegate now. Apple
    // requires it before launch finishes, and under UIScene the plugin itself
    // only registers later (firebase_messaging 16.5.0 README, "iOS apps using
    // UIScene").
    FLTFirebaseMessagingPlugin.configureNotificationCenterDelegate()

    // 4️⃣ Continue with Flutter's startup
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  // Called once the storyboard's FlutterViewController has created its engine.
  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    // Register all the Flutter plugins
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    // Scanner: mark the Scanner's private folder and working files as excluded
    // from iCloud / device backup (they hold the user's scanned documents).
    let backupChannel = FlutterMethodChannel(
      name: "com.example.broker_wallet/backup_exclusion",
      binaryMessenger: engineBridge.applicationRegistrar.messenger())
    backupChannel.setMethodCallHandler { call, result in
      guard call.method == "excludeFromBackup", let path = call.arguments as? String else {
        result(FlutterMethodNotImplemented)
        return
      }
      var url = URL(fileURLWithPath: path)
      var values = URLResourceValues()
      values.isExcludedFromBackup = true
      do {
        try url.setResourceValues(values)
        result(true)
      } catch {
        result(FlutterError(code: "EXCLUDE_FAILED",
                            message: "Could not exclude the item from backup",
                            details: nil))
      }
    }

    // Notifications: the app icon badge shows the inbox's unread count (0
    // removes it). iOS draws it only while the user allows badges for the app
    // (Settings > Notifications > Broker Wallet > Badges); otherwise the call
    // changes nothing.
    let badgeChannel = FlutterMethodChannel(
      name: "com.example.broker_wallet/app_badge",
      binaryMessenger: engineBridge.applicationRegistrar.messenger())
    badgeChannel.setMethodCallHandler { call, result in
      guard call.method == "setBadgeCount", let count = call.arguments as? Int, count >= 0 else {
        result(FlutterMethodNotImplemented)
        return
      }
      if #available(iOS 16.0, *) {
        UNUserNotificationCenter.current().setBadgeCount(count) { _ in
          DispatchQueue.main.async { result(nil) }
        }
      } else {
        UIApplication.shared.applicationIconBadgeNumber = count
        result(nil)
      }
    }
  }
}