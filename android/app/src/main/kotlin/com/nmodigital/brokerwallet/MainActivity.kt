package com.nmodigital.brokerwallet

import android.app.UiModeManager
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity: FlutterActivity() {
    
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
    }
    
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        FileSaverPlugin.registerWith(flutterEngine, this)
        flutterEngine.plugins.add(ScanLifecycleGuard())
        MultiMediaSharePlugin.registerWith(flutterEngine, this)
        registerAppearance(flutterEngine)
        registerMapsConfig(flutterEngine)
    }

    // Google Maps: tells the app whether this build carries a Maps key, and for
    // which environment (both injected into the manifest by
    // android/app/build.gradle). The key itself is never sent to Dart.
    // docs/GOOGLE_MAPS_KEYS.md
    private fun registerMapsConfig(flutterEngine: FlutterEngine) {
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.nmodigital.brokerwallet/maps_config")
            .setMethodCallHandler { call, result ->
                if (call.method != "status") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val metaData = try {
                    @Suppress("DEPRECATION")
                    packageManager.getApplicationInfo(packageName, PackageManager.GET_META_DATA).metaData
                } catch (e: PackageManager.NameNotFoundException) {
                    null
                }
                val key = metaData?.getString("com.google.android.geo.API_KEY").orEmpty()
                val environment = metaData?.getString("com.nmodigital.brokerwallet.MAPS_ENVIRONMENT").orEmpty()
                result.success(
                    mapOf(
                        "environment" to environment,
                        "keyConfigured" to key.isNotBlank()
                    )
                )
            }
    }

    // The app's light/dark choice, handed to Android so that the launch screen
    // it draws next time matches. Before Android 12 there is no such setting.
    private fun registerAppearance(flutterEngine: FlutterEngine) {
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "broker_wallet/appearance")
            .setMethodCallHandler { call, result ->
                if (call.method != "setNightMode") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    val manager = getSystemService(Context.UI_MODE_SERVICE) as UiModeManager
                    manager.setApplicationNightMode(
                        when (call.arguments as? String) {
                            "light" -> UiModeManager.MODE_NIGHT_NO
                            "dark" -> UiModeManager.MODE_NIGHT_YES
                            // No override: the app follows the phone again.
                            else -> UiModeManager.MODE_NIGHT_AUTO
                        }
                    )
                }
                result.success(null)
            }
    }
}
