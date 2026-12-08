package com.nmodigital.brokerwallet

import android.app.UiModeManager
import android.content.Context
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
