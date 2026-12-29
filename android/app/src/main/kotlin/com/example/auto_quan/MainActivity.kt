package com.example.auto_quan

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.media.projection.MediaProjectionManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

class MainActivity : FlutterActivity() {

    companion object {
        private const val REQUEST_MEDIA_PROJECTION = 4201
        private const val REQUEST_POST_NOTIFICATIONS = 4202
    }

    private val CHANNEL = "auto_quan/accessibility"
    private var methodChannel: MethodChannel? = null
    private val mainHandler = Handler(Looper.getMainLooper())
    private val encodeExecutor = Executors.newSingleThreadExecutor()
    private var pendingCapturePermissionResult: MethodChannel.Result? = null
    private var pendingNotificationPermissionResult: MethodChannel.Result? = null
    private var overlayListenerRef: ((String) -> Unit)? = null
    private var pendingLaunchCommand: String? = null
    private var dartReady: Boolean = false

    private fun replyOnce(
        result: MethodChannel.Result,
        replied: AtomicBoolean,
        block: (MethodChannel.Result) -> Unit
    ) {
        if (!replied.compareAndSet(false, true)) return
        mainHandler.post {
            try {
                block(result)
            } catch (_: IllegalStateException) {
            }
        }
    }

    private fun launchIntentSafely(intent: Intent): Boolean {
        return try {
            val exempt = AutoAccessibilityService.instance
            if (exempt != null) {
                exempt.startActivity(intent)
            } else {
                startActivity(intent)
            }
            true
        } catch (_: Exception) {
            try {
                startActivity(intent)
                true
            } catch (_: Exception) {
                false
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val cmd = intent.getStringExtra(FloatingOverlayService.EXTRA_PENDING_COMMAND)
        if (!cmd.isNullOrBlank()) {
            if (dartReady && methodChannel != null) {
                mainHandler.post {
                    methodChannel?.invokeMethod("onOverlayCommand", cmd)
                }
            } else {
                pendingLaunchCommand = cmd
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        dartReady = false

        val channel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            CHANNEL
        )
        methodChannel = channel

        val listener: (String) -> Unit = { command ->
            mainHandler.post {
                if (dartReady && methodChannel != null) {
                    methodChannel?.invokeMethod("onOverlayCommand", command)
                } else {
                    pendingLaunchCommand = command
                }
            }
        }
        overlayListenerRef = listener
        FloatingOverlayService.commandListener = listener

        val launchCmd = intent?.getStringExtra(FloatingOverlayService.EXTRA_PENDING_COMMAND)
        if (!launchCmd.isNullOrBlank()) {
            pendingLaunchCommand = launchCmd
            intent?.removeExtra(FloatingOverlayService.EXTRA_PENDING_COMMAND)
        }

        channel.setMethodCallHandler { call, result ->
            val replied = AtomicBoolean(false)

            when (call.method) {

                "openAccessibilitySettings" -> {
                    val ok = try {
                        startActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS))
                        true
                    } catch (_: Exception) {
                        false
                    }
                    result.success(ok)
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
                            val kind = if (x == endX && y == endY) "TAP" else "SWIPE"
                            android.util.Log.i(
                                "TLQLG_STEP",
                                "$kind (${x.toInt()},${y.toInt()})->(${endX.toInt()},${endY.toInt()}) ok=$completed"
                            )
                            replyOnce(result, replied) { it.success(completed) }
                        }
                    }
                }

                "testGameOCR" -> {
                    val service = AutoAccessibilityService.instance
                    val gameIntent = packageManager.getLaunchIntentForPackage(
                        AutoAccessibilityService.GAME_PACKAGE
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
                                    Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED
                            )
                            if (!launchIntentSafely(gameIntent)) {
                                replyOnce(result, replied) {
                                    it.error("OCR_FAILED", "Cannot launch game", null)
                                }
                                return@setMethodCallHandler
                            }
                        }

                        fun tryRecognize(attempt: Int) {
                            if (replied.get()) return
                            service.recognizeGameScreen { detected, failure ->
                                if (detected != null) {
                                    android.util.Log.i(
                                        "TLQLG_OCR",
                                        detected.joinToString(" | ") { item ->
                                            val b = item.bounds
                                            "${item.text}@(${b?.centerX()},${b?.centerY()})"
                                        }
                                    )
                                    replyOnce(result, replied) {
                                        it.success(
                                            detected.map { item -> item.text.trim() }
                                                .filter { text -> text.isNotEmpty() }
                                                .take(40)
                                        )
                                    }
                                } else if (attempt < 10) {
                                    mainHandler.postDelayed({ tryRecognize(attempt + 1) }, 600L)
                                } else {
                                    replyOnce(result, replied) {
                                        it.error("OCR_FAILED", failure, null)
                                    }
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
                        AutoAccessibilityService.GAME_PACKAGE
                    )
                    if (intent == null || service == null) {
                        result.success(false)
                    } else if (service.isGameForeground()) {
                        result.success(true)
                    } else {
                        intent.addFlags(
                            Intent.FLAG_ACTIVITY_NEW_TASK or
                                Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED
                        )
                        result.success(launchIntentSafely(intent))
                    }
                }

                "systemBack" -> {
                    val service = AutoAccessibilityService.instance
                    val ok = if (service == null || service.isOwnAppForeground()) {
                        false
                    } else {
                        try {
                            service.performGlobalAction(
                                android.accessibilityservice.AccessibilityService.GLOBAL_ACTION_BACK
                            )
                        } catch (_: Exception) {
                            false
                        }
                    }
                    result.success(ok)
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
                            try {
                                @Suppress("DEPRECATION")
                                startActivityForResult(
                                    manager.createScreenCaptureIntent(),
                                    REQUEST_MEDIA_PROJECTION
                                )
                            } catch (_: Exception) {
                                pendingCapturePermissionResult = null
                                result.success(false)
                            }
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
                                replyOnce(result, replied) {
                                    it.error("SCAN_FAILED", "Cannot scan game", failure)
                                }
                            } else {
                                val mapped = detected.mapNotNull { item ->
                                    item.bounds?.let { bounds ->
                                        mapOf(
                                            "text" to item.text,
                                            "left" to bounds.left,
                                            "top" to bounds.top,
                                            "right" to bounds.right,
                                            "bottom" to bounds.bottom
                                        )
                                    }
                                }
                                val preview = detected.take(18).joinToString(" | ") { item ->
                                    val b = item.bounds
                                    "${item.text.trim()}@(${b?.centerX()},${b?.centerY()})"
                                }
                                android.util.Log.i("TLQLG_STEP", "SCAN(${detected.size}): $preview")
                                replyOnce(result, replied) { it.success(mapped) }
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
                                replyOnce(result, replied) {
                                    it.error("CAPTURE_FAILED", "Cannot capture game", failure)
                                }
                            } else {
                                encodeExecutor.execute {
                                    try {
                                        val output = ByteArrayOutputStream()
                                        if (bitmap.compress(Bitmap.CompressFormat.PNG, 100, output)) {
                                            val bytes = output.toByteArray()
                                            replyOnce(result, replied) { it.success(bytes) }
                                        } else {
                                            replyOnce(result, replied) {
                                                it.error("ENCODE_FAILED", "Cannot encode image", null)
                                            }
                                        }
                                    } catch (e: Exception) {
                                        replyOnce(result, replied) {
                                            it.error("CAPTURE_ERROR", e.message, null)
                                        }
                                    } finally {
                                        if (!bitmap.isRecycled) bitmap.recycle()
                                    }
                                }
                            }
                        }
                    }
                }

                "canDrawOverlays" -> {
                    result.success(FloatingOverlayService.canDraw(this))
                }

                "openOverlaySettings" -> {
                    val ok = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                        try {
                            val intent = Intent(
                                Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                                Uri.parse("package:$packageName")
                            )
                            startActivity(intent)
                            true
                        } catch (_: Exception) {
                            false
                        }
                    } else {
                        true
                    }
                    result.success(ok)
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
                        try {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                startForegroundService(intent)
                            } else {
                                startService(intent)
                            }
                            result.success(true)
                        } catch (_: Exception) {
                            try {
                                startService(intent)
                                result.success(true)
                            } catch (_: Exception) {
                                result.success(false)
                            }
                        }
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
                    AutoAccessibilityService.instance?.setKeepScreenOn(running)
                    result.success(true)
                }

                "consumePendingOverlayCommand" -> {
                    dartReady = true
                    val cmd = pendingLaunchCommand
                    pendingLaunchCommand = null
                    result.success(cmd)
                }

                "getAndroidSdkInt" -> {
                    result.success(Build.VERSION.SDK_INT)
                }

                "openAppDetailsSettings" -> {
                    val ok = try {
                        val intent = Intent(
                            Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                            Uri.parse("package:$packageName")
                        ).apply {
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(intent)
                        true
                    } catch (_: Exception) {
                        false
                    }
                    result.success(ok)
                }

                "openUrl" -> {
                    val rawUrl = (call.argument<String>("url") ?: "").trim()
                    val ok = if (rawUrl.startsWith("http://") || rawUrl.startsWith("https://")) {
                        try {
                            val intent = Intent(Intent.ACTION_VIEW, Uri.parse(rawUrl)).apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(intent)
                            true
                        } catch (_: Exception) {
                            false
                        }
                    } else {
                        false
                    }
                    result.success(ok)
                }

                "isIgnoringBatteryOptimizations" -> {
                    val ignoring = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                        val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager
                        pm?.isIgnoringBatteryOptimizations(packageName) ?: true
                    } else {
                        true
                    }
                    result.success(ignoring)
                }

                "openBatteryOptimizationSettings" -> {
                    val ok = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                        try {
                            val req = Intent(
                                Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS,
                                Uri.parse("package:$packageName")
                            ).apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(req)
                            true
                        } catch (_: Exception) {
                            try {
                                startActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
                                true
                            } catch (_: Exception) {
                                try {
                                    startActivity(
                                        Intent(
                                            Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                                            Uri.parse("package:$packageName")
                                        )
                                    )
                                    true
                                } catch (_: Exception) {
                                    false
                                }
                            }
                        }
                    } else {
                        true
                    }
                    result.success(ok)
                }

                "areNotificationsEnabled" -> {
                    val granted = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
                            PackageManager.PERMISSION_GRANTED
                    } else {
                        true
                    }
                    result.success(granted)
                }

                "requestNotificationPermission" -> {
                    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
                        checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
                        PackageManager.PERMISSION_GRANTED
                    ) {
                        result.success(true)
                    } else if (pendingNotificationPermissionResult != null) {
                        result.success(false)
                    } else {
                        pendingNotificationPermissionResult = result
                        try {
                            requestPermissions(
                                arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                                REQUEST_POST_NOTIFICATIONS
                            )
                        } catch (_: Exception) {
                            pendingNotificationPermissionResult = null
                            result.success(false)
                        }
                    }
                }

                "getAppUpdateInfo" -> {
                    try {
                        val pkgInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                            packageManager.getPackageInfo(
                                packageName,
                                PackageManager.PackageInfoFlags.of(0)
                            )
                        } else {
                            @Suppress("DEPRECATION")
                            packageManager.getPackageInfo(packageName, 0)
                        }
                        val vCode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                            pkgInfo.longVersionCode
                        } else {
                            @Suppress("DEPRECATION")
                            pkgInfo.versionCode.toLong()
                        }
                        val abis = Build.SUPPORTED_ABIS ?: emptyArray()
                        val abi = if (abis.any { it.contains("arm64") }) "arm64" else "armv7"
                        result.success(
                            mapOf(
                                "versionName" to (pkgInfo.versionName ?: ""),
                                "versionCode" to vCode,
                                "abi" to abi,
                                "cacheDir" to cacheDir.absolutePath
                            )
                        )
                    } catch (e: Exception) {
                        result.error("UPDATE_INFO_ERROR", e.message, null)
                    }
                }

                "installApk" -> {
                    val path = call.argument<String>("path")
                    if (path.isNullOrBlank()) {
                        result.success("INVALID_PATH")
                    } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                        !packageManager.canRequestPackageInstalls()
                    ) {
                        val settingsIntent = Intent(
                            Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                            Uri.parse("package:$packageName")
                        ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        launchIntentSafely(settingsIntent)
                        result.success("PERMISSION_REQUIRED")
                    } else {
                        try {
                            val file = File(path)
                            val uri = FileProvider.getUriForFile(
                                this,
                                "$packageName.fileprovider",
                                file
                            )
                            val installIntent = Intent(Intent.ACTION_VIEW).apply {
                                setDataAndType(uri, "application/vnd.android.package-archive")
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            }
                            startActivity(installIntent)
                            result.success("LAUNCHED")
                        } catch (e: Exception) {
                            result.success("ERROR:${e.message}")
                        }
                    }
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
                val settled = AtomicBoolean(false)
                val timeoutRunnable = Runnable {
                    if (settled.compareAndSet(false, true)) {
                        ScreenCaptureService.onInitResult = null
                        pending?.success(ScreenCaptureHelper.isReady)
                    }
                }
                ScreenCaptureService.onInitResult = { ok ->
                    mainHandler.post {
                        mainHandler.removeCallbacks(timeoutRunnable)
                        if (settled.compareAndSet(false, true)) {
                            ScreenCaptureService.onInitResult = null
                            pending?.success(ok)
                        }
                    }
                }
                mainHandler.postDelayed(timeoutRunnable, 3000L)

                val serviceIntent = Intent(this, ScreenCaptureService::class.java).apply {
                    action = ScreenCaptureService.ACTION_START
                    putExtra(ScreenCaptureService.EXTRA_RESULT_CODE, resultCode)
                    putExtra(ScreenCaptureService.EXTRA_DATA, data)
                }
                try {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        startForegroundService(serviceIntent)
                    } else {
                        startService(serviceIntent)
                    }
                } catch (_: Exception) {
                    mainHandler.removeCallbacks(timeoutRunnable)
                    if (settled.compareAndSet(false, true)) {
                        ScreenCaptureService.onInitResult = null
                        pending?.success(false)
                    }
                }
            } else {
                pending?.success(false)
            }
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQUEST_POST_NOTIFICATIONS) {
            val pending = pendingNotificationPermissionResult
            pendingNotificationPermissionResult = null
            val granted = grantResults.isNotEmpty() &&
                grantResults[0] == PackageManager.PERMISSION_GRANTED
            pending?.success(granted)
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        dartReady = false
        if (FloatingOverlayService.commandListener === overlayListenerRef) {
            FloatingOverlayService.commandListener = null
        }
        methodChannel?.setMethodCallHandler(null)
        methodChannel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onDestroy() {
        dartReady = false
        mainHandler.removeCallbacksAndMessages(null)
        ScreenCaptureService.onInitResult = null
        pendingCapturePermissionResult?.let {
            try {
                it.success(false)
            } catch (_: Exception) {
            }
        }
        pendingCapturePermissionResult = null
        pendingNotificationPermissionResult?.let {
            try {
                it.success(false)
            } catch (_: Exception) {
            }
        }
        pendingNotificationPermissionResult = null
        if (FloatingOverlayService.commandListener === overlayListenerRef) {
            FloatingOverlayService.commandListener = null
        }
        overlayListenerRef = null
        methodChannel = null
        encodeExecutor.shutdownNow()
        super.onDestroy()
    }
}
