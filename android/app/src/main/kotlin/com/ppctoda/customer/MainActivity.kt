package com.ppctoda.customer

import android.content.Intent
import android.os.Handler
import android.os.Looper
import android.os.Messenger
import android.os.Process
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import android.util.Log
import io.flutter.embedding.android.FlutterActivity

class MainActivity : FlutterActivity() {
    private var foreground = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.ppctoda.customer/ota")
            .setMethodCallHandler { call, result ->
                if (call.method != "restart") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val patch = call.arguments as? Int
                if (!foreground || isFinishing || patch == null || patch <= 0) {
                    result.success(false)
                    return@setMethodCallHandler
                }
                // Avoid restarting repeatedly if the engine cannot boot a patch.
                val prefs = getSharedPreferences("ota_restart", MODE_PRIVATE)
                val key = packageManager.getPackageInfo(packageName, 0).lastUpdateTime.toString()
                if (prefs.getInt(key, 0) == patch) {
                    result.success(false)
                    return@setMethodCallHandler
                }
                val stop = Messenger(Handler(Looper.getMainLooper()) {
                    prefs.edit().putInt(key, patch).commit()
                    Log.i("ClientOTA", "Restarting for patch $patch")
                    Process.killProcess(Process.myPid())
                    true
                })
                startActivity(Intent(this, PatchRestartActivity::class.java).putExtra("stop", stop))
                result.success(true)
            }
    }

    override fun onResume() {
        super.onResume()
        foreground = true
    }

    override fun onPause() {
        foreground = false
        super.onPause()
    }
}
