package com.example.auto_quan

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    private val CHANNEL = "auto_quan/accessibility"
    private var methodChannel: MethodChannel? = null
    private val mainHandler = Handler(Looper.getMainLooper())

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
                        startActivity(gameIntent)

                        android.os.Handler(
                            android.os.Looper.getMainLooper()
                        ).postDelayed({
                            service.recognizeGameScreen { detected, failure ->
                                if (detected == null) {
                                    result.error(
                                        "OCR_FAILED",
                                        failure,
                                        null
                                    )
                                } else {
                                    val words = detected.map {
                                        it.text.trim().lowercase(java.util.Locale.ROOT)
                                    }
                                    val labels = listOf(
                                        "Đăng nhập tài khoản game", "Quên mật khẩu",
                                        "Đăng nhập Facebook", "Đăng nhập Google",
                                        "Đăng ký", "Đăng nhập"
                                    )
                                    result.success(labels.filter { label ->
                                        val target = label.lowercase(java.util.Locale.ROOT)
                                        words.any { it == target || it.endsWith(" $target") }
                                    })
                                }
                            }
                        }, 20000)
                    }
                }
                "openGame" -> {
                    val intent = packageManager.getLaunchIntentForPackage(
                        "com.szckhd.jwgly.azvn"
                    )
                    if (intent == null ||
                        AutoAccessibilityService.instance == null) {
                        result.success(false)
                    } else {
                        startActivity(intent)
                        result.success(true)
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
                    val intent = Intent(this, FloatingOverlayService::class.java).apply {
                        action = FloatingOverlayService.ACTION_HIDE
                    }
                    startService(intent)
                    result.success(true)
                }

                "updateOverlayStatus" -> {
                    val status = call.argument<String>("status") ?: "Sẵn sàng"
                    val running = call.argument<Boolean>("running") ?: false
                    if (FloatingOverlayService.isRunning) {
                        val intent = Intent(this, FloatingOverlayService::class.java).apply {
                            action = FloatingOverlayService.ACTION_UPDATE_STATUS
                            putExtra(FloatingOverlayService.EXTRA_STATUS, status)
                            putExtra(FloatingOverlayService.EXTRA_RUNNING, running)
                        }
                        startService(intent)
                    }
                    result.success(true)
                }

                else -> result.notImplemented()
            }
        }
    }

    override fun onDestroy() {
        FloatingOverlayService.commandListener = null
        methodChannel = null
        super.onDestroy()
    }
}
