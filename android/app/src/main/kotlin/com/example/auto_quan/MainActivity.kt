package com.example.auto_quan

import android.content.Intent
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    private val CHANNEL = "auto_quan/accessibility"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            CHANNEL
        ).setMethodCallHandler { call, result ->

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

                    if (service == null || x == null || y == null || endX == null || endY == null) {
                        result.success(false)
                    } else {
                        service.gameGesture(x, y, endX, endY) { completed ->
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

                else -> result.notImplemented()
            }
        }
    }
}
