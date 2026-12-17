package com.example.auto_quan

import android.accessibilityservice.AccessibilityService
import android.accessibilityservice.GestureDescription
import android.graphics.Path
import android.graphics.Rect
import android.os.Build
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityWindowInfo

class AutoAccessibilityService : AccessibilityService() {

    companion object {
        const val GAME_PACKAGE = "com.szckhd.jwgly.azvn"

        var instance: AutoAccessibilityService? = null
            private set
    }

    private var foregroundPackage: String? = null
    private var textRecognizer: GameTextRecognizer? = null
    private val mainHandler = android.os.Handler(android.os.Looper.getMainLooper())
    private var lastScreenshotAtMs: Long = 0L

    override fun onServiceConnected() {
        super.onServiceConnected()
        foregroundPackage = rootInActiveWindow?.packageName?.toString()
        instance = this
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        if (event == null) return
        val pkg = event.packageName?.toString()
        if (event.eventType == AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED && !pkg.isNullOrBlank()) {
            if (!isTransientSystemPackage(pkg)) {
                foregroundPackage = pkg
            }
        } else if (event.eventType == AccessibilityEvent.TYPE_WINDOWS_CHANGED) {
            detectActiveAppPackage()?.let { active ->
                if (!isTransientSystemPackage(active)) {
                    foregroundPackage = active
                }
            }
        }
    }

    override fun onInterrupt() {
        foregroundPackage = null
    }

    override fun onDestroy() {
        foregroundPackage = null
        textRecognizer?.close()
        textRecognizer = null
        instance = null
        super.onDestroy()
    }

    private fun isTransientSystemPackage(pkg: String): Boolean {
        return pkg == "com.android.systemui" ||
            pkg == "android" ||
            pkg.contains("inputmethod") ||
            pkg.contains("keyboard")
    }

    private fun detectActiveAppPackage(): String? {
        try {
            val activeWindows = windows
            if (!activeWindows.isNullOrEmpty()) {
                for (w in activeWindows) {
                    if (w.type == AccessibilityWindowInfo.TYPE_APPLICATION) {
                        val rootPkg = w.root?.packageName?.toString()
                        if (!rootPkg.isNullOrBlank() && rootPkg != packageName) {
                            return rootPkg
                        }
                    }
                }
            }
        } catch (_: Exception) {
        }
        return rootInActiveWindow?.packageName?.toString()
    }

    private fun isGameWindowTitle(window: AccessibilityWindowInfo): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N) return false
        val title = window.title?.toString()?.trim() ?: return false
        return title.replace(" ", "").equals("TaLàQuanLãoGia", ignoreCase = true)
    }

    fun isGameForeground(): Boolean {
        var sawFullscreenForeignApp = false
        var sawOwnApp = false
        var gameVisibleInWindows = false
        val (maxWidth, maxHeight) = getRealScreenBounds()
        val rect = Rect()
        try {
            val activeWindows = windows
            if (!activeWindows.isNullOrEmpty()) {
                for (w in activeWindows) {
                    val pkg = w.root?.packageName?.toString()
                    if (pkg == GAME_PACKAGE ||
                        (w.type == AccessibilityWindowInfo.TYPE_APPLICATION &&
                            pkg.isNullOrBlank() &&
                            isGameWindowTitle(w))
                    ) {
                        gameVisibleInWindows = true
                        continue
                    }
                    if (w.type != AccessibilityWindowInfo.TYPE_APPLICATION) continue
                    if (pkg == packageName) {
                        sawOwnApp = true
                    } else if (!pkg.isNullOrBlank() && !isTransientSystemPackage(pkg)) {
                        w.getBoundsInScreen(rect)
                        // Ignore small floating chat heads (e.g., Zalo bubble) over the game.
                        val coversScreen =
                            rect.width() >= maxWidth * 0.85f &&
                                rect.height() >= maxHeight * 0.70f
                        if (coversScreen) {
                            sawFullscreenForeignApp = true
                        }
                    }
                }
            }
        } catch (_: Exception) {
        }
        if (gameVisibleInWindows && !sawFullscreenForeignApp) {
            foregroundPackage = GAME_PACKAGE
            return true
        }
        val rootPkg = try {
            rootInActiveWindow?.packageName?.toString()
        } catch (_: Exception) {
            null
        }
        if (rootPkg == GAME_PACKAGE) {
            foregroundPackage = GAME_PACKAGE
            return true
        }
        if (rootPkg == packageName) {
            foregroundPackage = packageName
            return false
        }
        if (sawFullscreenForeignApp || sawOwnApp) {
            return false
        }
        if (rootPkg != null && !isTransientSystemPackage(rootPkg)) {
            if (!gameVisibleInWindows) {
                foregroundPackage = rootPkg
                return false
            }
        }
        return foregroundPackage == GAME_PACKAGE
    }

    private fun getRealScreenBounds(): Pair<Float, Float> {
        val wm = getSystemService(WINDOW_SERVICE) as? android.view.WindowManager
        if (wm != null) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                val bounds = wm.maximumWindowMetrics.bounds
                return bounds.width().toFloat() to bounds.height().toFloat()
            } else {
                val metrics = android.util.DisplayMetrics()
                @Suppress("DEPRECATION")
                wm.defaultDisplay.getRealMetrics(metrics)
                if (metrics.widthPixels > 0 && metrics.heightPixels > 0) {
                    return metrics.widthPixels.toFloat() to metrics.heightPixels.toFloat()
                }
            }
        }
        val dm = resources.displayMetrics
        return dm.widthPixels.toFloat() to dm.heightPixels.toFloat()
    }

    fun captureGameScreen(
        callback: (android.graphics.Bitmap?, String?) -> Unit
    ) = captureGameScreen(retriesLeft = 3, callback = callback)

    private fun captureGameScreen(
        retriesLeft: Int,
        callback: (android.graphics.Bitmap?, String?) -> Unit
    ) {
        if (!isGameForeground()) {
            callback(null, "GAME_NOT_FOREGROUND_BEFORE_CAPTURE")
            return
        }

        if (Build.VERSION.SDK_INT < 30) {
            ScreenCaptureHelper.captureBitmap { bitmap, failure ->
                if (bitmap == null) {
                    callback(null, failure ?: "CAPTURE_UNSUPPORTED")
                } else if (!isGameForeground()) {
                    bitmap.recycle()
                    callback(null, "GAME_NOT_FOREGROUND_AFTER_CAPTURE")
                } else {
                    callback(bitmap, null)
                }
            }
            return
        }

        val elapsed = android.os.SystemClock.elapsedRealtime() - lastScreenshotAtMs
        if (elapsed in 0 until 1050L && retriesLeft > 0) {
            mainHandler.postDelayed({
                captureGameScreen(retriesLeft = retriesLeft - 1, callback = callback)
            }, 1050L - elapsed)
            return
        }

        lastScreenshotAtMs = android.os.SystemClock.elapsedRealtime()
        takeScreenshot(
            android.view.Display.DEFAULT_DISPLAY,
            mainExecutor,
            object : TakeScreenshotCallback {
                override fun onSuccess(result: ScreenshotResult) {
                    lastScreenshotAtMs = android.os.SystemClock.elapsedRealtime()
                    val buffer = result.hardwareBuffer
                    val gameIsForeground = isGameForeground()
                    val bitmap = try {
                        if (gameIsForeground) {
                            android.graphics.Bitmap.wrapHardwareBuffer(
                                buffer, result.colorSpace
                            )?.copy(
                                android.graphics.Bitmap.Config.ARGB_8888,
                                false
                            )
                        } else {
                            null
                        }
                    } catch (_: RuntimeException) {
                        null
                    } finally {
                        buffer.close()
                    }
                    val failure = when {
                        !gameIsForeground -> "GAME_NOT_FOREGROUND_AFTER_CAPTURE"
                        bitmap == null -> "CAPTURE_BITMAP_FAILED"
                        else -> null
                    }
                    callback(bitmap, failure)
                }

                override fun onFailure(errorCode: Int) {
                    if (retriesLeft > 0 && errorCode == ERROR_TAKE_SCREENSHOT_INTERVAL_TIME_SHORT) {
                        mainHandler.postDelayed({
                            captureGameScreen(retriesLeft = retriesLeft - 1, callback = callback)
                        }, 600)
                    } else {
                        callback(null, "ANDROID_SCREENSHOT_ERROR_$errorCode")
                    }
                }
            }
        )
    }

    fun recognizeGameScreen(
        callback: (List<GameTextRecognizer.DetectedText>?, String?) -> Unit
    ) {
        captureGameScreen { bitmap, failure ->
            if (bitmap == null) {
                callback(null, failure)
            } else {
                val ocr = textRecognizer ?: GameTextRecognizer(applicationContext).also {
                    textRecognizer = it
                }

                ocr.recognize(
                    bitmap,
                    onSuccess = { detected ->
                        bitmap.recycle()

                        if (isGameForeground()) {
                            callback(detected, null)
                        } else {
                            callback(null, "GAME_NOT_FOREGROUND_AFTER_OCR")
                        }
                    },
                    onError = {
                        bitmap.recycle()
                        callback(null, "TEXT_RECOGNITION_FAILED")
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
        durationMs: Long? = null,
        holdAtEnd: Boolean = false,
        callback: (Boolean) -> Unit
    ) {
        if (!isGameForeground()) {
            callback(false)
            return
        }
        val (maxWidth, maxHeight) = getRealScreenBounds()
        if (!x.isFinite() || !y.isFinite() || !endX.isFinite() || !endY.isFinite() ||
            x < 0f || x >= maxWidth || endX < 0f || endX >= maxWidth ||
            y < 0f || y >= maxHeight || endY < 0f || endY >= maxHeight
        ) {
            callback(false)
            return
        }
        val isTap = x == endX && y == endY
        val strokeDuration = (durationMs ?: if (isTap) 100L else 350L).coerceIn(50L, 2500L)
        val dragPath = Path().apply {
            moveTo(x, y)
            if (!isTap) lineTo(endX, endY)
        }
        if (!isTap && holdAtEnd && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            // Continuation stroke holds briefly at endX/endY before lifting to stop fling inertia.
            val dragStroke = GestureDescription.StrokeDescription(dragPath, 0, strokeDuration, true)
            val dragGesture = GestureDescription.Builder().addStroke(dragStroke).build()
            val accepted = dispatchGesture(dragGesture, object : GestureResultCallback() {
                override fun onCompleted(gestureDescription: GestureDescription) {
                    val holdPath = Path().apply {
                        moveTo(endX, endY)
                        lineTo(endX, endY)
                    }
                    val holdStroke = dragStroke.continueStroke(holdPath, 0, 140L, false)
                    val holdGesture = GestureDescription.Builder().addStroke(holdStroke).build()
                    val holdAccepted = dispatchGesture(holdGesture, object : GestureResultCallback() {
                        override fun onCompleted(gestureDescription: GestureDescription) {
                            callback(isGameForeground())
                        }

                        override fun onCancelled(gestureDescription: GestureDescription) {
                            callback(false)
                        }
                    }, null)
                    if (!holdAccepted) callback(false)
                }

                override fun onCancelled(gestureDescription: GestureDescription) {
                    callback(false)
                }
            }, null)
            if (!accepted) callback(false)
            return
        }

        val gesture = GestureDescription.Builder()
            .addStroke(GestureDescription.StrokeDescription(dragPath, 0, strokeDuration))
            .build()
        val accepted = dispatchGesture(gesture, object : GestureResultCallback() {
            override fun onCompleted(gestureDescription: GestureDescription) {
                callback(isGameForeground())
            }

            override fun onCancelled(gestureDescription: GestureDescription) {
                callback(false)
            }
        }, null)
        if (!accepted) callback(false)
    }

    fun tap(x: Float, y: Float): Boolean {
        val currentPackage = detectActiveAppPackage() ?: foregroundPackage ?: return false
        if (currentPackage != GAME_PACKAGE && currentPackage != packageName) {
            return false
        }

        if (!x.isFinite() || !y.isFinite() ||
            x < 0 || y < 0
        ) {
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
