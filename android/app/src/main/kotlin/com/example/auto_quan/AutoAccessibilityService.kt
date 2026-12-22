package com.example.auto_quan

import android.accessibilityservice.AccessibilityService
import android.accessibilityservice.GestureDescription
import android.app.KeyguardManager
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Path
import android.graphics.PixelFormat
import android.graphics.Rect
import android.hardware.display.DisplayManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.DisplayMetrics
import android.view.Display
import android.view.Gravity
import android.view.View
import android.view.WindowManager
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo
import android.view.accessibility.AccessibilityWindowInfo
import java.text.Normalizer

class AutoAccessibilityService : AccessibilityService() {

    companion object {
        const val GAME_PACKAGE = "com.szckhd.jwgly.azvn"

        @Volatile
        var instance: AutoAccessibilityService? = null
            private set
    }

    private var foregroundPackage: String? = null
    private var textRecognizer: GameTextRecognizer? = null
    private val mainHandler = Handler(Looper.getMainLooper())
    private var lastScreenshotAtMs: Long = 0L
    private var screenshotInFlight = false
    private val screenshotWaiters = mutableListOf<(Bitmap?, String?) -> Unit>()
    private var keepAwakeView: View? = null

    fun setKeepScreenOn(enabled: Boolean) {
        mainHandler.post {
            val wm = getSystemService(WINDOW_SERVICE) as? WindowManager ?: return@post
            if (enabled) {
                if (keepAwakeView != null) return@post
                try {
                    val v = View(this)
                    val lp = WindowManager.LayoutParams(
                        1,
                        1,
                        WindowManager.LayoutParams.TYPE_ACCESSIBILITY_OVERLAY,
                        WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                            WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE or
                            WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON,
                        PixelFormat.TRANSLUCENT
                    ).apply {
                        gravity = Gravity.TOP or Gravity.START
                        x = 0
                        y = 0
                    }
                    wm.addView(v, lp)
                    keepAwakeView = v
                } catch (_: Exception) {
                }
            } else {
                keepAwakeView?.let { v ->
                    try {
                        wm.removeViewImmediate(v)
                    } catch (_: Exception) {
                    }
                }
                keepAwakeView = null
            }
        }
    }

    override fun onServiceConnected() {
        super.onServiceConnected()
        val root = try {
            rootInActiveWindow
        } catch (_: Exception) {
            null
        }
        foregroundPackage = root?.packageName?.toString()
        recycleNodeCompat(root)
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

    override fun onUnbind(intent: Intent?): Boolean {
        cleanupServiceState()
        return super.onUnbind(intent)
    }

    override fun onDestroy() {
        cleanupServiceState()
        super.onDestroy()
    }

    private fun cleanupServiceState() {
        mainHandler.removeCallbacksAndMessages(null)
        keepAwakeView?.let { v ->
            try {
                (getSystemService(WINDOW_SERVICE) as? WindowManager)?.removeViewImmediate(v)
            } catch (_: Exception) {
            }
        }
        keepAwakeView = null
        foregroundPackage = null
        textRecognizer?.close()
        textRecognizer = null
        val pending = screenshotWaiters.toList()
        screenshotWaiters.clear()
        screenshotInFlight = false
        for (waiter in pending) {
            waiter(null, "SERVICE_STOPPED")
        }
        instance = null
    }

    @Suppress("DEPRECATION")
    private fun recycleNodeCompat(node: AccessibilityNodeInfo?) {
        if (node != null && Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            try {
                node.recycle()
            } catch (_: Exception) {
            }
        }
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
                        val root = w.root
                        val rootPkg = root?.packageName?.toString()
                        recycleNodeCompat(root)
                        if (!rootPkg.isNullOrBlank() && rootPkg != packageName) {
                            return rootPkg
                        }
                        if (rootPkg.isNullOrBlank() && isGameWindowTitle(w)) {
                            return GAME_PACKAGE
                        }
                    }
                }
            }
        } catch (_: Exception) {
        }
        val root = try {
            rootInActiveWindow
        } catch (_: Exception) {
            null
        }
        val pkg = root?.packageName?.toString()
        recycleNodeCompat(root)
        return pkg
    }

    private fun isGameWindowTitle(window: AccessibilityWindowInfo): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N) return false
        val raw = window.title?.toString()?.trim() ?: return false
        val folded = Normalizer.normalize(raw, Normalizer.Form.NFD)
            .replace(Regex("\\p{InCombiningDiacriticalMarks}+"), "")
            .replace("đ", "d", ignoreCase = true)
            .replace(Regex("[^a-zA-Z0-9]"), "")
            .lowercase()
        return folded == "talaquanlaogia"
    }

    fun isOwnAppForeground(): Boolean {
        val root = try {
            rootInActiveWindow
        } catch (_: Exception) {
            null
        }
        val pkg = root?.packageName?.toString()
        recycleNodeCompat(root)
        return pkg == packageName
    }

    fun isGameForeground(): Boolean {
        val km = getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager
        if (km?.isKeyguardLocked == true) {
            android.util.Log.w("TLQLG_FG", "Blocked: keyguard locked")
            return false
        }

        var sawBlockingWindow = false
        var gameVisibleInWindows = false
        var gameActiveOrFocused = false
        var gameLayer = -1
        var sawAnyWindows = false
        val (maxWidth, maxHeight) = getRealScreenBounds()
        val rect = Rect()
        val debugSummary = StringBuilder()
        try {
            val activeWindows = windows
            if (!activeWindows.isNullOrEmpty()) {
                sawAnyWindows = true
                val metaList = activeWindows.map { w ->
                    val root = try { w.root } catch (_: Exception) { null }
                    val pkg = root?.packageName?.toString()
                    recycleNodeCompat(root)
                    val isGame = pkg == GAME_PACKAGE ||
                        (w.type == AccessibilityWindowInfo.TYPE_APPLICATION &&
                            isGameWindowTitle(w))
                    if (isGame) {
                        gameVisibleInWindows = true
                        if (w.isActive || w.isFocused) gameActiveOrFocused = true
                        if (w.layer > gameLayer) gameLayer = w.layer
                    }
                    Triple(w, pkg, isGame)
                }

                for ((w, pkg, isGame) in metaList) {
                    w.getBoundsInScreen(rect)
                    debugSummary.append(
                        "[t=${w.type} pkg=$pkg title=${w.title} l=${w.layer} a=${w.isActive} f=${w.isFocused} r=${rect.width()}x${rect.height()}] "
                    )
                    if (isGame) continue
                    if (w.type == AccessibilityWindowInfo.TYPE_SYSTEM &&
                        pkg == "com.android.systemui"
                    ) {
                        val titleLower = w.title?.toString()?.lowercase() ?: ""
                        // Never treat Android 15/16 Bubbles! container or ScreenDecor as blocking.
                        if (titleLower.contains("bubble") || titleLower.contains("decor")) {
                            continue
                        }
                        // Only treat SystemUI as blocking when actively focused (notification shade/dialog).
                        val isActiveOverlay = w.isActive || w.isFocused
                        if (isActiveOverlay &&
                            rect.height() >= maxHeight * 0.50f &&
                            rect.width() >= maxWidth * 0.70f
                        ) {
                            sawBlockingWindow = true
                        }
                        continue
                    }
                    if (w.type != AccessibilityWindowInfo.TYPE_APPLICATION) continue
                    // A window layered behind the visible game (e.g., HONOR UniHomeLauncher) cannot cover it.
                    if (gameVisibleInWindows && gameLayer >= 0 && w.layer <= gameLayer) {
                        continue
                    }
                    val aboveGame = w.isActive || w.isFocused ||
                        (!gameActiveOrFocused && gameLayer >= 0 && w.layer > gameLayer)
                    if (pkg == packageName) {
                        val ownFullscreen =
                            rect.width() >= maxWidth * 0.70f &&
                                rect.height() >= maxHeight * 0.60f
                        if (ownFullscreen && aboveGame) {
                            sawBlockingWindow = true
                        }
                    } else if (!pkg.isNullOrBlank() && !isTransientSystemPackage(pkg)) {
                        val pkgLower = pkg.lowercase()
                        val titleLower = w.title?.toString()?.lowercase() ?: ""
                        // Ignore home launchers behind the game and floating chat-head bubbles (e.g., ZaloBubbleActivity).
                        if (gameVisibleInWindows &&
                            (pkgLower.contains("launcher") || titleLower.contains("bubble"))
                        ) {
                            continue
                        }
                        val coversMeaningfulArea =
                            rect.width() >= maxWidth * 0.45f &&
                                rect.height() >= maxHeight * 0.30f
                        if (coversMeaningfulArea && aboveGame) {
                            sawBlockingWindow = true
                        }
                    }
                }
            }
        } catch (_: Exception) {
        }

        if (sawBlockingWindow) {
            android.util.Log.w("TLQLG_FG", "Blocked by window: $debugSummary")
            return false
        }
        if (gameVisibleInWindows) {
            foregroundPackage = GAME_PACKAGE
            return true
        }

        val root = try {
            rootInActiveWindow
        } catch (_: Exception) {
            null
        }
        val rootPkg = root?.packageName?.toString()
        recycleNodeCompat(root)

        if (rootPkg == GAME_PACKAGE) {
            foregroundPackage = GAME_PACKAGE
            return true
        }
        if (rootPkg != null && !isTransientSystemPackage(rootPkg)) {
            foregroundPackage = rootPkg
            android.util.Log.w("TLQLG_FG", "Not game rootPkg=$rootPkg windows=$debugSummary")
            return false
        }
        val fallback = !sawAnyWindows && foregroundPackage == GAME_PACKAGE
        if (!fallback) {
            android.util.Log.w("TLQLG_FG", "Game not found sawAny=$sawAnyWindows fg=$foregroundPackage windows=$debugSummary")
        }
        return fallback
    }

    private fun getRealScreenBounds(): Pair<Float, Float> {
        val dm = getSystemService(Context.DISPLAY_SERVICE) as? DisplayManager
        val display = dm?.getDisplay(Display.DEFAULT_DISPLAY)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R && display != null) {
            val displayContext = createDisplayContext(display)
            val wm = displayContext.getSystemService(WindowManager::class.java)
            if (wm != null) {
                val bounds = wm.maximumWindowMetrics.bounds
                return bounds.width().toFloat() to bounds.height().toFloat()
            }
        }
        val wm = getSystemService(WINDOW_SERVICE) as? WindowManager
        if (wm != null) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                val bounds = wm.maximumWindowMetrics.bounds
                return bounds.width().toFloat() to bounds.height().toFloat()
            } else {
                val metrics = DisplayMetrics()
                @Suppress("DEPRECATION")
                wm.defaultDisplay.getRealMetrics(metrics)
                if (metrics.widthPixels > 0 && metrics.heightPixels > 0) {
                    return metrics.widthPixels.toFloat() to metrics.heightPixels.toFloat()
                }
            }
        }
        val metrics = resources.displayMetrics
        return metrics.widthPixels.toFloat() to metrics.heightPixels.toFloat()
    }

    fun captureGameScreen(
        callback: (Bitmap?, String?) -> Unit
    ) {
        if (!isGameForeground()) {
            callback(null, "GAME_NOT_FOREGROUND_BEFORE_CAPTURE")
            return
        }
        screenshotWaiters.add(callback)
        if (screenshotInFlight) return
        screenshotInFlight = true
        captureGameScreenInternal(retriesLeft = 3)
    }

    private fun finishScreenshotWaiters(bitmap: Bitmap?, failure: String?) {
        screenshotInFlight = false
        val waiters = screenshotWaiters.toList()
        screenshotWaiters.clear()
        if (waiters.isEmpty()) {
            bitmap?.recycle()
            return
        }
        if (bitmap == null || waiters.size == 1) {
            waiters.forEach { it(bitmap, failure) }
            return
        }
        // Give each waiter its own copy so callers can recycle independently.
        for (i in waiters.indices) {
            val cb = waiters[i]
            if (i == waiters.lastIndex) {
                cb(bitmap, failure)
            } else {
                val copy = try {
                    bitmap.copy(Bitmap.Config.ARGB_8888, false)
                } catch (_: Exception) {
                    null
                }
                cb(copy, if (copy == null) "CAPTURE_BITMAP_FAILED" else null)
            }
        }
    }

    private fun captureGameScreenInternal(retriesLeft: Int) {
        if (!isGameForeground()) {
            finishScreenshotWaiters(null, "GAME_NOT_FOREGROUND_BEFORE_CAPTURE")
            return
        }

        if (Build.VERSION.SDK_INT < 30) {
            ScreenCaptureHelper.captureBitmap { bitmap, failure ->
                if (bitmap == null) {
                    finishScreenshotWaiters(null, failure ?: "CAPTURE_UNSUPPORTED")
                } else if (!isGameForeground()) {
                    bitmap.recycle()
                    finishScreenshotWaiters(null, "GAME_NOT_FOREGROUND_AFTER_CAPTURE")
                } else {
                    finishScreenshotWaiters(bitmap, null)
                }
            }
            return
        }

        val elapsed = SystemClock.elapsedRealtime() - lastScreenshotAtMs
        if (elapsed in 0 until 1050L && retriesLeft > 0) {
            mainHandler.postDelayed({
                captureGameScreenInternal(retriesLeft = retriesLeft - 1)
            }, 1050L - elapsed)
            return
        }

        try {
            takeScreenshot(
                Display.DEFAULT_DISPLAY,
                mainExecutor,
                object : TakeScreenshotCallback {
                    override fun onSuccess(result: ScreenshotResult) {
                        lastScreenshotAtMs = SystemClock.elapsedRealtime()
                        val buffer = result.hardwareBuffer
                        val gameIsForeground = isGameForeground()
                        var wrapped: Bitmap? = null
                        val bitmap = try {
                            if (gameIsForeground) {
                                wrapped = Bitmap.wrapHardwareBuffer(buffer, result.colorSpace)
                                wrapped?.copy(Bitmap.Config.ARGB_8888, false)
                            } else {
                                null
                            }
                        } catch (_: RuntimeException) {
                            null
                        } finally {
                            wrapped?.recycle()
                            buffer.close()
                        }
                        val failure = when {
                            !gameIsForeground -> "GAME_NOT_FOREGROUND_AFTER_CAPTURE"
                            bitmap == null -> "CAPTURE_BITMAP_FAILED"
                            else -> null
                        }
                        finishScreenshotWaiters(bitmap, failure)
                    }

                    override fun onFailure(errorCode: Int) {
                        if (retriesLeft > 0 && errorCode == ERROR_TAKE_SCREENSHOT_INTERVAL_TIME_SHORT) {
                            lastScreenshotAtMs = SystemClock.elapsedRealtime()
                            mainHandler.postDelayed({
                                captureGameScreenInternal(retriesLeft = retriesLeft - 1)
                            }, 1050L)
                        } else {
                            finishScreenshotWaiters(null, "ANDROID_SCREENSHOT_ERROR_$errorCode")
                        }
                    }
                }
            )
        } catch (_: Exception) {
            finishScreenshotWaiters(null, "CAPTURE_EXCEPTION")
        }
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
                        if (!bitmap.isRecycled) bitmap.recycle()

                        if (isGameForeground()) {
                            callback(detected, null)
                        } else {
                            callback(null, "GAME_NOT_FOREGROUND_AFTER_OCR")
                        }
                    },
                    onError = {
                        if (!bitmap.isRecycled) bitmap.recycle()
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
            val dragStroke = GestureDescription.StrokeDescription(dragPath, 0, strokeDuration, true)
            val dragGesture = GestureDescription.Builder().addStroke(dragStroke).build()
            val accepted = dispatchGesture(dragGesture, object : GestureResultCallback() {
                override fun onCompleted(gestureDescription: GestureDescription) {
                    if (!isGameForeground()) {
                        callback(false)
                        return
                    }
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
        if (!isGameForeground() && !isOwnAppForeground()) {
            return false
        }

        val (maxWidth, maxHeight) = getRealScreenBounds()
        if (!x.isFinite() || !y.isFinite() ||
            x < 0f || y < 0f || x >= maxWidth || y >= maxHeight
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
