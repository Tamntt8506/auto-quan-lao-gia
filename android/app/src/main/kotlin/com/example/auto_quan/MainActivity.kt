package com.example.auto_quan

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.media.projection.MediaProjectionManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    companion object {
        private const val REQUEST_MEDIA_PROJECTION = 4201
    }

    private val CHANNEL = "auto_quan/accessibility"
    private var methodChannel: MethodChannel? = null
    private val mainHandler = Handler(Looper.getMainLooper())
    private var pendingCapturePermissionResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        val channel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            CHANNEL
        )
        methodChannel = channel

        FloatingOverlayService.commandListener = { command ->
            mainHandler.post {
                methodChannel?.invokeMethod("onOverlayCommand", command)
            }
        }

        channel.setMethodCallHandler { call, result ->

            when (call.method) {

                "openAccessibilitySettings" -> {
                    startActivity(
                        Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS)
                    )
                    result.success(true)
                }

                "isAccessibilityEnabled" -> {
                    result.success(
                        AutoAccessibilityService.instance != null
                    )
                }

                "tap" -> {
                    val x = call.argument<Number>("x")?.toFloat()
                    val y = call.argument<Number>("y")?.toFloat()
                    val service = AutoAccessibilityService.instance

                    if (service == null) {
                        result.error(
                            "SERVICE_DISABLED",
                            "Accessibility service is not enabled",
                            null
                        )
                    } else if (x == null || y == null) {
                        result.error(
                            "INVALID_COORDINATES",
                            "Missing coordinates",
                            null
                        )
                    } else {
                        result.success(service.tap(x, y))
                    }
                }

                "gameGesture" -> {
                    val service = AutoAccessibilityService.instance
                    val x = call.argument<Number>("x")?.toFloat()
                    val y = call.argument<Number>("y")?.toFloat()
                    val endX = call.argument<Number>("endX")?.toFloat() ?: x
                    val endY = call.argument<Number>("endY")?.toFloat() ?: y
                    val durationMs = call.argument<Number>("durationMs")?.toLong()
                    val holdAtEnd = call.argument<Boolean>("holdAtEnd") ?: false

                    if (service == null || x == null || y == null || endX == null || endY == null) {
                        result.success(false)
                    } else {
                        service.gameGesture(x, y, endX, endY, durationMs, holdAtEnd) { completed ->
                            result.success(completed)
                        }
                    }
                }

                "testGameOCR" -> {
                    val service = AutoAccessibilityService.instance
                    val gameIntent = packageManager.getLaunchIntentForPackage(
                        "com.szckhd.jwgly.azvn"
                    )

                    if (service == null || gameIntent == null) {
                        result.error(
                            "NOT_READY",
                            "Game or accessibility unavailable",
                            null
                        )
                    } else {
                        val alreadyForeground = service.isGameForeground()
                        if (!alreadyForeground) {
                            gameIntent.addFlags(
                                Intent.FLAG_ACTIVITY_NEW_TASK or
                                    Intent.FLAG_ACTIVITY_REORDER_TO_FRONT
                            )
                            startActivity(gameIntent)
                        }

                        fun tryRecognize(attempt: Int) {
                            service.recognizeGameScreen { detected, failure ->
                                if (detected != null) {
                                    android.util.Log.i(
                                        "TLQLG_OCR",
                                        detected.joinToString(" | ") { item ->
                                            val b = item.bounds
                                            "${item.text}@(${b?.centerX()},${b?.centerY()})"
                                        }
                                    )
                                    result.success(
                                        detected.map { it.text.trim() }
                                            .filter { it.isNotEmpty() }
                                            .take(40)
                                    )
                                } else if (attempt < 10) {
                                    mainHandler.postDelayed({ tryRecognize(attempt + 1) }, 600L)
                                } else {
                                    result.error(
                                        "OCR_FAILED",
                                        failure,
                                        null
                                    )
                                }
                            }
                        }

                        mainHandler.postDelayed(
                            { tryRecognize(0) },
                            if (alreadyForeground) 900L else 1800L
                        )
                    }
                }
                "openGame" -> {
                    val service = AutoAccessibilityService.instance
                    val intent = packageManager.getLaunchIntentForPackage(
                        "com.szckhd.jwgly.azvn"
                    )
                    if (intent == null || service == null) {
                        result.success(false)
                    } else if (service.isGameForeground()) {
                        result.success(true)
                    } else {
                        intent.addFlags(
                            Intent.FLAG_ACTIVITY_NEW_TASK or
                                Intent.FLAG_ACTIVITY_REORDER_TO_FRONT
                        )
                        try {
                            startActivity(intent)
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }
                }

                "systemBack" -> {
                    val service = AutoAccessibilityService.instance
                    result.success(
                        service?.performGlobalAction(
                            android.accessibilityservice.AccessibilityService.GLOBAL_ACTION_BACK
                        ) == true
                    )
                }

                "needsScreenCapturePermission" -> {
                    result.success(
                        Build.VERSION.SDK_INT < Build.VERSION_CODES.R &&
                            !ScreenCaptureHelper.isReady
                    )
                }

                "requestScreenCapturePermission" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R ||
                        ScreenCaptureHelper.isReady
                    ) {
                        result.success(true)
                    } else if (pendingCapturePermissionResult != null) {
                        result.success(false)
                    } else {
                        val manager = getSystemService(Context.MEDIA_PROJECTION_SERVICE)
                            as? MediaProjectionManager
                        if (manager == null) {
                            result.success(false)
                        } else {
                            pendingCapturePermissionResult = result
                            @Suppress("DEPRECATION")
                            startActivityForResult(
                                manager.createScreenCaptureIntent(),
                                REQUEST_MEDIA_PROJECTION
                            )
                        }
                    }
                }

                "scanGame" -> {
                    val service = AutoAccessibilityService.instance
                    if (service == null) {
                        result.error("NOT_READY", "Service unavailable", null)
                    } else {
                        service.recognizeGameScreen { detected, failure ->
                            if (detected == null) {
                                result.error("SCAN_FAILED", "Cannot scan game", failure)
                            } else {
                                result.success(detected.mapNotNull { item ->
                                    item.bounds?.let { bounds ->
                                        mapOf(
                                            "text" to item.text,
                                            "left" to bounds.left,
                                            "top" to bounds.top,
                                            "right" to bounds.right,
                                            "bottom" to bounds.bottom
                                        )
                                    }
                                })
                            }
                        }
                    }
                }

                "captureGame" -> {
                    val service = AutoAccessibilityService.instance
                    if (service == null) {
                        result.error("NOT_READY", "Service unavailable", null)
                    } else {
                        service.captureGameScreen { bitmap, failure ->
                            if (bitmap == null) {
                                result.error("CAPTURE_FAILED", "Cannot capture game", failure)
                            } else {
                                try {
                                    val output = java.io.ByteArrayOutputStream()
                                    if (bitmap.compress(
                                        android.graphics.Bitmap.CompressFormat.PNG,
                                        100, output
                                    )) {
                                        result.success(output.toByteArray())
                                    } else {
                                        result.error("ENCODE_FAILED", "Cannot encode image", null)
                                    }
                                } catch (e: Exception) {
                                    result.error("CAPTURE_ERROR", e.message, null)
                                } finally {
                                    bitmap.recycle()
                                }
                            }
                        }
                    }
                }

                "canDrawOverlays" -> {
                    result.success(FloatingOverlayService.canDraw(this))
                }

                "openOverlaySettings" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                        val intent = Intent(
                            Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                            Uri.parse("package:$packageName")
                        )
                        startActivity(intent)
                    }
                    result.success(true)
                }

                "isOverlayVisible" -> {
                    result.success(FloatingOverlayService.isRunning)
                }

                "showOverlay" -> {
                    if (!FloatingOverlayService.canDraw(this)) {
                        result.success(false)
                    } else {
                        val intent = Intent(this, FloatingOverlayService::class.java).apply {
                            action = FloatingOverlayService.ACTION_SHOW
                        }
                        startService(intent)
                        result.success(true)
                    }
                }

                "hideOverlay" -> {
                    FloatingOverlayService.hideOverlay()
                    result.success(true)
                }

                "updateOverlayStatus" -> {
                    val status = call.argument<String>("status") ?: "Sẵn sàng"
                    val running = call.argument<Boolean>("running") ?: false
                    FloatingOverlayService.updateStatus(status, running)
                    result.success(true)
                }

                else -> result.notImplemented()
            }
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQUEST_MEDIA_PROJECTION) {
            val pending = pendingCapturePermissionResult
            pendingCapturePermissionResult = null
            if (resultCode == Activity.RESULT_OK && data != null) {
                val serviceIntent = Intent(this, ScreenCaptureService::class.java).apply {
                    action = ScreenCaptureService.ACTION_START
                    putExtra(ScreenCaptureService.EXTRA_RESULT_CODE, resultCode)
                    putExtra(ScreenCaptureService.EXTRA_DATA, data)
                }
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    startForegroundService(serviceIntent)
                } else {
                    startService(serviceIntent)
                }
                pending?.success(true)
            } else {
                pending?.success(false)
            }
        }
    }

    override fun onDestroy() {
        pendingCapturePermissionResult = null
        FloatingOverlayService.commandListener = null
        methodChannel = null
        super.onDestroy()
    }
}
