package com.redlocal.red_chat

import android.content.Context
import android.content.Intent
import android.media.MediaPlayer
import android.net.Uri
import java.io.File
import android.os.Build
import android.os.VibrationEffect
import android.os.Vibrator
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
                } else if (call.method == "buzz") {
                    vibrate()
                    val custom = call.arguments as? String
                    val player = if (custom != null) {
                        MediaPlayer.create(this, Uri.fromFile(File(custom)))
                    } else {
                        MediaPlayer.create(this, R.raw.buzz)
                    }
                    player?.apply {
                        setOnCompletionListener { it.release() }
                        start()
                    }
                    result.success(null)
                } else {
                    result.notImplemented()
                }
            }
    }

    @Suppress("DEPRECATION")
    private fun vibrate() {
        val vibrator = getSystemService(Context.VIBRATOR_SERVICE) as Vibrator
        val pattern = longArrayOf(0, 180, 80, 180, 80, 300)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            vibrator.vibrate(VibrationEffect.createWaveform(pattern, -1))
        } else {
            vibrator.vibrate(pattern, -1)
        }
    }

    override fun onDestroy() {
        stopService(Intent(this, KeepAliveService::class.java))
        lock?.release()
        lock = null
        super.onDestroy()
    }
}
