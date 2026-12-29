package com.example.auto_quan

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import org.json.JSONObject

class BootKeepAliveReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        val action = intent?.action ?: return
        if (action != Intent.ACTION_BOOT_COMPLETED &&
            action != Intent.ACTION_LOCKED_BOOT_COMPLETED &&
            action != Intent.ACTION_MY_PACKAGE_REPLACED
        ) {
            return
        }
        val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val cloudAuto = try {
            val raw = prefs.getString("flutter.tlqlg_cloud_config_v1", null)
            if (raw.isNullOrBlank()) false else JSONObject(raw).optBoolean("autoConnect", false)
        } catch (_: Exception) {
            false
        }
        val schedule247 = try {
            val raw = prefs.getString("flutter.auto_scheduler_v1", null)
            if (raw.isNullOrBlank()) false else JSONObject(raw).optBoolean("autoScheduleEnabled", false)
        } catch (_: Exception) {
            false
        }
        if (!cloudAuto && !schedule247) return

        if (FloatingOverlayService.canDraw(context)) {
            val serviceIntent = Intent(context, FloatingOverlayService::class.java).apply {
                this.action = FloatingOverlayService.ACTION_SHOW
            }
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    context.startForegroundService(serviceIntent)
                } else {
                    context.startService(serviceIntent)
                }
            } catch (_: Exception) {
            }
        }

        val launchIntent = context.packageManager.getLaunchIntentForPackage(context.packageName)?.apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        }
        if (launchIntent != null) {
            try {
                context.startActivity(launchIntent)
            } catch (_: Exception) {
            }
        }
    }
}
