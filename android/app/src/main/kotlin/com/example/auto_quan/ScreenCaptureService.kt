package com.example.auto_quan

import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder

/**
 * Keeps MediaProjection alive in the background on Android < 11.
 */
class ScreenCaptureService : Service() {

    companion object {
        const val ACTION_START = "com.example.auto_quan.CAPTURE_START"
        const val ACTION_STOP = "com.example.auto_quan.CAPTURE_STOP"
        const val EXTRA_RESULT_CODE = "result_code"
        const val EXTRA_DATA = "data"
        private const val CHANNEL_ID = "auto_quan_capture"
        private const val NOTIFICATION_ID = 1002

        @Volatile
        var onInitResult: ((Boolean) -> Unit)? = null
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent == null || intent.action == ACTION_STOP) {
            if (intent?.action == ACTION_STOP || !ScreenCaptureHelper.isReady) {
                ScreenCaptureHelper.release()
                stopForegroundCompat()
                stopSelf()
            }
            onInitResult?.invoke(false)
            return START_NOT_STICKY
        }

        ensureChannel()
        val notification = buildNotification()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }

        val resultCode = intent.getIntExtra(EXTRA_RESULT_CODE, Activity.RESULT_CANCELED)
        @Suppress("DEPRECATION")
        val data = intent.getParcelableExtra<Intent>(EXTRA_DATA)
        val ok = if (resultCode == Activity.RESULT_OK && data != null) {
            ScreenCaptureHelper.init(applicationContext, resultCode, data)
        } else {
            false
        }
        if (!ok) {
            stopForegroundCompat()
            stopSelf()
        }
        onInitResult?.invoke(ok)
        return START_NOT_STICKY
    }

    private fun ensureChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            if (manager.getNotificationChannel(CHANNEL_ID) == null) {
                manager.createNotificationChannel(
                    NotificationChannel(
                        CHANNEL_ID,
                        "TLQLG Screen Capture",
                        NotificationManager.IMPORTANCE_LOW
                    )
                )
            }
        }
    }

    private fun buildNotification(): Notification {
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        return builder
            .setContentTitle("TLQLG")
            .setContentText("Đang hỗ trợ chụp màn hình game")
            .setSmallIcon(android.R.drawable.ic_menu_camera)
            .build()
    }

    private fun stopForegroundCompat() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
    }

    override fun onDestroy() {
        ScreenCaptureHelper.release()
        super.onDestroy()
    }
}
