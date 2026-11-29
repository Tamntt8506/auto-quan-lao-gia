package com.example.auto_quan

import android.accessibilityservice.AccessibilityService
import android.accessibilityservice.GestureDescription
import android.graphics.Path
import android.view.accessibility.AccessibilityEvent

class AutoAccessibilityService : AccessibilityService() {

    companion object {
        var instance: AutoAccessibilityService? = null
            private set
    }

    private val allowedPackages = setOf(
        "com.szckhd.jwgly.azvn",
        "com.example.auto_quan"
    )

    private var foregroundPackage: String? = null

    override fun onServiceConnected() {
        super.onServiceConnected()
        foregroundPackage = null
        instance = this
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        if (event?.eventType ==
            AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED) {
            foregroundPackage = event.packageName?.toString()
        }
    }

    override fun onInterrupt() {
        foregroundPackage = null
    }

    override fun onDestroy() {
        foregroundPackage = null
        instance = null
        super.onDestroy()
    }

    fun captureGameScreen(
        callback: (android.graphics.Bitmap?) -> Unit
    ) {
        if (android.os.Build.VERSION.SDK_INT < 30 ||
            foregroundPackage != "com.szckhd.jwgly.azvn") {
            callback(null)
            return
        }

        takeScreenshot(
            android.view.Display.DEFAULT_DISPLAY,
            mainExecutor,
            object : TakeScreenshotCallback {
                override fun onSuccess(result: ScreenshotResult) {
                    val buffer = result.hardwareBuffer
                    val bitmap = try {
                        if (foregroundPackage == "com.szckhd.jwgly.azvn") {
                            android.graphics.Bitmap.wrapHardwareBuffer(
                                buffer, result.colorSpace
                            )?.copy(
                                android.graphics.Bitmap.Config.ARGB_8888,
                                false
                            )
                        } else {
                            null
                        }
                    } finally {
                        buffer.close()
                    }
                    callback(bitmap)
                }

                override fun onFailure(errorCode: Int) {
                    callback(null)
                }
            }
        )
    }
    fun recognizeGameScreen(
        callback: (List<GameTextRecognizer.DetectedText>?) -> Unit
    ) {
        captureGameScreen { bitmap ->
            if (bitmap == null) {
                callback(null)
            } else {
                val ocr = GameTextRecognizer()

                ocr.recognize(
                    bitmap,
                    onSuccess = { detected ->
                        ocr.close()
                        bitmap.recycle()

                        if (foregroundPackage == "com.szckhd.jwgly.azvn") {
                            callback(detected)
                        } else {
                            callback(null)
                        }
                    },
                    onError = {
                        ocr.close()
                        bitmap.recycle()
                        callback(null)
                    }
                )
            }
        }
    }
    fun tap(x: Float, y: Float): Boolean {
        if (foregroundPackage !in allowedPackages) {
            return false
        }

        if (!x.isFinite() || !y.isFinite() ||
            x < 0 || y < 0) {
            return false
        }

        val path = Path().apply {
            moveTo(x, y)
        }

        val gesture = GestureDescription.Builder()
            .addStroke(
                GestureDescription.StrokeDescription(
                    path, 0, 100
                )
            )
            .build()

        return dispatchGesture(gesture, null, null)
    }
}


