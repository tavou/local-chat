package com.redlocal.red_chat

import android.content.Context
import android.content.Intent
import android.os.Build
import android.net.wifi.WifiManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var lock: WifiManager.MulticastLock? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val service = Intent(this, KeepAliveService::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            startForegroundService(service)
        } else {
            startService(service)
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "red_chat/net")
            .setMethodCallHandler { call, result ->
                if (call.method == "multicastLock") {
                    if (lock == null) {
                        val wifi = applicationContext
                            .getSystemService(Context.WIFI_SERVICE) as WifiManager
                        lock = wifi.createMulticastLock("red_chat").apply { acquire() }
                    }
                    result.success(null)
                } else {
                    result.notImplemented()
                }
            }
    }

    override fun onDestroy() {
        stopService(Intent(this, KeepAliveService::class.java))
        lock?.release()
        lock = null
        super.onDestroy()
    }
}
