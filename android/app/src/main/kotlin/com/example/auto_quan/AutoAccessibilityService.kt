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
    ) = captureGameScreen(retryOnInterval = true, callback = callback)

    private fun captureGameScreen(
        retryOnInterval: Boolean,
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
                    if (retryOnInterval && errorCode == ERROR_TAKE_SCREENSHOT_INTERVAL_TIME_SHORT) {
                        android.os.Handler(android.os.Looper.getMainLooper()).postDelayed({
                            captureGameScreen(retryOnInterval = false, callback = callback)
                        }, 400)
                    } else {
                        callback(null)
                    }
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
    fun gameGesture(
        x: Float,
        y: Float,
        endX: Float,
        endY: Float,
        callback: (Boolean) -> Unit
    ) {
        val gamePackage = "com.szckhd.jwgly.azvn"
        if (foregroundPackage != gamePackage) {
            callback(false)
            return
        }
        val bounds = resources.displayMetrics
        if (x !in 0f..<bounds.widthPixels.toFloat() ||
            endX !in 0f..<bounds.widthPixels.toFloat() ||
            y !in 0f..<bounds.heightPixels.toFloat() ||
            endY !in 0f..<bounds.heightPixels.toFloat()
        ) {
            callback(false)
            return
        }
        val isTap = x == endX && y == endY
        val path = Path().apply {
            moveTo(x, y)
            if (!isTap) lineTo(endX, endY)
        }
        val gesture = GestureDescription.Builder()
            .addStroke(GestureDescription.StrokeDescription(path, 0, if (isTap) 100 else 350))
            .build()
        val accepted = dispatchGesture(gesture, object : GestureResultCallback() {
            override fun onCompleted(gestureDescription: GestureDescription) {
                callback(foregroundPackage == gamePackage)
            }

            override fun onCancelled(gestureDescription: GestureDescription) {
                callback(false)
            }
        }, null)
        if (!accepted) callback(false)
    }

    fun tap(x: Float, y: Float): Boolean {
        val currentPackage = foregroundPackage ?: return false
        if (currentPackage != "com.szckhd.jwgly.azvn" && currentPackage != packageName) {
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
