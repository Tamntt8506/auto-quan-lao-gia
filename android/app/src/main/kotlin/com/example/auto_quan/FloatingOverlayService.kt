package com.example.auto_quan

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.drawable.GradientDrawable
import android.net.wifi.WifiManager
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import android.os.SystemClock
import android.provider.Settings
import android.text.InputType
import android.view.Gravity
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.View
import android.view.WindowManager
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputMethodManager
import android.widget.Button
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.TextView
import kotlin.math.abs

class FloatingOverlayService : Service() {

    companion object {
        const val ACTION_SHOW = "com.example.auto_quan.OVERLAY_SHOW"
        const val ACTION_HIDE = "com.example.auto_quan.OVERLAY_HIDE"
        const val ACTION_UPDATE_STATUS = "com.example.auto_quan.OVERLAY_STATUS"
        const val EXTRA_STATUS = "status"
        const val EXTRA_RUNNING = "running"
        const val EXTRA_PENDING_COMMAND = "pending_command"
        private const val CHANNEL_ID = "tlqlg_overlay_channel"
        private const val NOTIFICATION_ID = 4208

        @Volatile
        var isRunning: Boolean = false
            private set

        @Volatile
        private var activeInstance: FloatingOverlayService? = null

        private val mainHandler = android.os.Handler(android.os.Looper.getMainLooper())

        var commandListener: ((String) -> Unit)? = null
        private var currentStatusText: String = "Sẵn sàng"
        private var currentAutoRunning: Boolean = false

        fun canDraw(context: Context): Boolean {
            return Build.VERSION.SDK_INT < Build.VERSION_CODES.M || Settings.canDrawOverlays(context)
        }

        fun updateStatus(status: String, running: Boolean) {
            mainHandler.post {
                val started = running && !currentAutoRunning
                val shouldExpandNotice = !running &&
                    status.isNotBlank() &&
                    status != "Sẵn sàng" &&
                    !status.startsWith("Đã hoàn tất")
                currentStatusText = status
                currentAutoRunning = running
                activeInstance?.let { inst ->
                    if (started) {
                        inst.setExpanded(false)
                    } else if (shouldExpandNotice) {
                        inst.setExpanded(true)
                    }
                    inst.refreshUi()
                }
            }
        }

        fun hideOverlay() {
            mainHandler.post {
                activeInstance?.stopSelf()
            }
        }
    }

    private var windowManager: WindowManager? = null
    private var rootView: LinearLayout? = null
    private var bubbleView: TextView? = null
    private var panelView: LinearLayout? = null
    private var statusTextView: TextView? = null
    private var searchInput: EditText? = null
    private var startStopButton: Button? = null
    private var params: WindowManager.LayoutParams? = null
    private var expanded = false
    private var overlayFocusable = false
    private var lastActionAtMs = 0L
    private var wakeLock: PowerManager.WakeLock? = null
    private var wifiLock: WifiManager.WifiLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        isRunning = true
        activeInstance = this
        acquireKeepAliveLocks()
        startOverlayForeground()
        windowManager = getSystemService(WINDOW_SERVICE) as WindowManager
        buildOverlayView()
    }

    private fun acquireKeepAliveLocks() {
        try {
            val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager
            if (pm != null && wakeLock == null) {
                wakeLock = pm.newWakeLock(
                    PowerManager.PARTIAL_WAKE_LOCK,
                    "TLQLG:RunnerKeepAlive"
                ).apply {
                    setReferenceCounted(false)
                    acquire()
                }
            }
        } catch (_: Exception) {
        }
        try {
            val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
            if (wm != null && wifiLock == null) {
                val mode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    WifiManager.WIFI_MODE_FULL_LOW_LATENCY
                } else {
                    @Suppress("DEPRECATION")
                    WifiManager.WIFI_MODE_FULL_HIGH_PERF
                }
                wifiLock = wm.createWifiLock(mode, "TLQLG:RunnerWifiLock").apply {
                    setReferenceCounted(false)
                    acquire()
                }
            }
        } catch (_: Exception) {
        }
    }

    private fun releaseKeepAliveLocks() {
        try {
            wakeLock?.let { if (it.isHeld) it.release() }
        } catch (_: Exception) {
        }
        wakeLock = null
        try {
            wifiLock?.let { if (it.isHeld) it.release() }
        } catch (_: Exception) {
        }
        wifiLock = null
    }

    private fun startOverlayForeground() {
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                if (nm != null && nm.getNotificationChannel(CHANNEL_ID) == null) {
                    val ch = NotificationChannel(
                        CHANNEL_ID,
                        "TLQLG Nút nổi & Cloud Runner",
                        NotificationManager.IMPORTANCE_LOW
                    ).apply {
                        setShowBadge(false)
                    }
                    nm.createNotificationChannel(ch)
                }
            }
            val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Notification.Builder(this, CHANNEL_ID)
            } else {
                @Suppress("DEPRECATION")
                Notification.Builder(this)
            }
            val notification = builder
                .setContentTitle("TLQLG đang sẵn sàng")
                .setContentText(currentStatusText)
                .setSmallIcon(applicationInfo.icon)
                .setOngoing(true)
                .build()
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                startForeground(
                    NOTIFICATION_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE
                )
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
        } catch (_: Exception) {
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_HIDE -> {
                stopSelf()
                return START_NOT_STICKY
            }
            ACTION_UPDATE_STATUS -> {
                currentStatusText = intent.getStringExtra(EXTRA_STATUS) ?: currentStatusText
                currentAutoRunning = intent.getBooleanExtra(EXTRA_RUNNING, currentAutoRunning)
                refreshUi()
            }
            else -> refreshUi()
        }
        return START_STICKY
    }

    private fun dp(value: Int): Int {
        return (value * resources.displayMetrics.density).toInt()
    }

    private fun launchMainActivity(pendingCommand: String? = null) {
        val launchIntent = packageManager.getLaunchIntentForPackage(packageName)?.apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            if (pendingCommand != null) {
                putExtra(EXTRA_PENDING_COMMAND, pendingCommand)
            }
        } ?: return
        try {
            val exempt = AutoAccessibilityService.instance
            if (exempt != null) {
                exempt.startActivity(launchIntent)
            } else {
                startActivity(launchIntent)
            }
        } catch (_: Exception) {
        }
    }

    private fun buildOverlayView() {
        if (!canDraw(this)) {
            stopSelf()
            return
        }

        val layoutType = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
        } else {
            @Suppress("DEPRECATION")
            WindowManager.LayoutParams.TYPE_PHONE
        }

        val layoutParams = WindowManager.LayoutParams(
            WindowManager.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.WRAP_CONTENT,
            layoutType,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN,
            PixelFormat.TRANSLUCENT
        ).apply {
            gravity = Gravity.TOP or Gravity.START
            x = dp(12)
            y = dp(160)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                layoutInDisplayCutoutMode =
                    WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
            }
        }
        params = layoutParams

        val container = object : LinearLayout(this) {
            override fun dispatchKeyEvent(event: KeyEvent): Boolean {
                if (event.keyCode == KeyEvent.KEYCODE_BACK &&
                    event.action == KeyEvent.ACTION_UP &&
                    overlayFocusable
                ) {
                    setOverlayFocusable(false)
                    return true
                }
                return super.dispatchKeyEvent(event)
            }
        }.apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.TOP
        }

        val bubbleBg = GradientDrawable().apply {
            shape = GradientDrawable.OVAL
            setColor(Color.parseColor("#B8D4A017"))
            setStroke(dp(2), Color.parseColor("#A62A1D06"))
        }

        val bubble = TextView(this).apply {
            text = "TLQLG"
            textSize = 11f
            setTextColor(Color.parseColor("#1D1405"))
            typeface = android.graphics.Typeface.DEFAULT_BOLD
            gravity = Gravity.CENTER
            background = bubbleBg
            alpha = 0.72f
            elevation = dp(4).toFloat()
        }
        bubbleView = bubble
        val bubbleSize = dp(48)
        container.addView(bubble, LinearLayout.LayoutParams(bubbleSize, bubbleSize))

        val panelBg = GradientDrawable().apply {
            shape = GradientDrawable.RECTANGLE
            cornerRadius = dp(14).toFloat()
            setColor(Color.parseColor("#B8161B26"))
            setStroke(dp(1), Color.parseColor("#CCDDB66B"))
        }

        val panel = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            background = panelBg
            setPadding(dp(12), dp(10), dp(12), dp(10))
            visibility = View.GONE
        }

        val title = TextView(this).apply {
            text = "TLQLG"
            textSize = 12f
            setTextColor(Color.parseColor("#DDB66B"))
            typeface = android.graphics.Typeface.DEFAULT_BOLD
        }
        panel.addView(title)

        val status = TextView(this).apply {
            text = currentStatusText
            textSize = 12f
            setTextColor(Color.WHITE)
            setPadding(0, dp(4), 0, dp(8))
            maxWidth = dp(240)
            maxLines = 4
        }
        statusTextView = status
        panel.addView(status)

        val searchBg = GradientDrawable().apply {
            shape = GradientDrawable.RECTANGLE
            cornerRadius = dp(8).toFloat()
            setColor(Color.parseColor("#882B3447"))
            setStroke(dp(1), Color.parseColor("#88DDB66B"))
        }

        val queryBox = EditText(this).apply {
            hint = "Tìm tên acc (Quan Phủ)..."
            setHintTextColor(Color.parseColor("#B0B8C8"))
            setTextColor(Color.WHITE)
            textSize = 11f
            isSingleLine = true
            imeOptions = EditorInfo.IME_ACTION_SEARCH
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS
            background = searchBg
            setPadding(dp(8), dp(4), dp(8), dp(4))
            setOnTouchListener { view, event ->
                if (event.action == MotionEvent.ACTION_DOWN) {
                    setOverlayFocusable(true)
                } else if (event.action == MotionEvent.ACTION_UP) {
                    setOverlayFocusable(true)
                    view.requestFocus()
                    view.post { showKeyboard(view) }
                }
                false
            }
        }
        searchInput = queryBox

        fun submitSeatSearch() {
            val now = SystemClock.elapsedRealtime()
            if (now - lastActionAtMs < 500L) return
            lastActionAtMs = now
            val query = queryBox.text?.toString()?.trim().orEmpty()
            setOverlayFocusable(false)
            if (query.isEmpty()) {
                currentStatusText = "Nhập tên acc cần tìm trong Quan Phủ."
                refreshUi()
                return
            }
            if (AutoAccessibilityService.instance == null) {
                currentStatusText = "Trợ năng đang tắt! Bấm 'Mở App' để bật lại."
                setExpanded(true)
                refreshUi()
                return
            }
            currentStatusText = "Đang tìm vị trí: $query..."
            refreshUi()
            val cmd = "find_seat:$query"
            val listener = commandListener
            if (listener != null) {
                listener.invoke(cmd)
            } else {
                launchMainActivity(pendingCommand = cmd)
            }
        }

        queryBox.setOnEditorActionListener { _, actionId, _ ->
            if (actionId == EditorInfo.IME_ACTION_SEARCH ||
                actionId == EditorInfo.IME_ACTION_DONE
            ) {
                submitSeatSearch()
                true
            } else {
                false
            }
        }

        val searchBtn = Button(this).apply {
            text = "Tìm"
            textSize = 11f
            isAllCaps = false
            setTextColor(Color.parseColor("#1D1405"))
            setBackgroundColor(Color.parseColor("#CCDDB66B"))
            setPadding(dp(10), dp(2), dp(10), dp(2))
            setOnClickListener { submitSeatSearch() }
        }

        val searchRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.TOP
        }
        searchRow.addView(queryBox, LinearLayout.LayoutParams(
            dp(168),
            dp(34)
        ).apply { marginEnd = dp(6) })
        searchRow.addView(searchBtn, LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.WRAP_CONTENT,
            dp(34)
        ))
        panel.addView(searchRow, LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.WRAP_CONTENT,
            LinearLayout.LayoutParams.WRAP_CONTENT
        ).apply { bottomMargin = dp(8) })

        val btnRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
        }

        val actionBtn = Button(this).apply {
            text = if (currentAutoRunning) "Dừng" else "Chạy"
            textSize = 11f
            isAllCaps = false
            setTextColor(Color.parseColor("#1D1405"))
            setBackgroundColor(Color.parseColor("#DDB66B"))
            setPadding(dp(10), dp(4), dp(10), dp(4))
            setOnClickListener {
                val now = SystemClock.elapsedRealtime()
                if (now - lastActionAtMs < 500L) return@setOnClickListener
                lastActionAtMs = now
                val cmd = if (currentAutoRunning) "stop" else "start"
                if (cmd == "start" && AutoAccessibilityService.instance == null) {
                    currentStatusText = "Trợ năng đang tắt! Bấm 'Mở App' để bật lại."
                    setExpanded(true)
                    refreshUi()
                    return@setOnClickListener
                }
                if (cmd == "start") {
                    currentStatusText = "Đang khởi động AUTO..."
                    setExpanded(false)
                    refreshUi()
                }
                val listener = commandListener
                if (listener != null) {
                    listener.invoke(cmd)
                } else {
                    launchMainActivity(pendingCommand = cmd)
                }
            }
        }
        startStopButton = actionBtn
        btnRow.addView(actionBtn, LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.WRAP_CONTENT,
            dp(34)
        ).apply { marginEnd = dp(6) })

        val openBtn = Button(this).apply {
            text = "Mở App"
            textSize = 11f
            isAllCaps = false
            setTextColor(Color.WHITE)
            setBackgroundColor(Color.parseColor("#2B3447"))
            setPadding(dp(10), dp(4), dp(10), dp(4))
            setOnClickListener {
                launchMainActivity()
            }
        }
        btnRow.addView(openBtn, LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.WRAP_CONTENT,
            dp(34)
        ).apply { marginEnd = dp(6) })

        val hideBtn = Button(this).apply {
            text = "Ẩn"
            textSize = 11f
            isAllCaps = false
            setTextColor(Color.parseColor("#FF8A80"))
            setBackgroundColor(Color.parseColor("#2B3447"))
            setPadding(dp(10), dp(4), dp(10), dp(4))
            setOnClickListener { stopSelf() }
        }
        btnRow.addView(hideBtn, LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.WRAP_CONTENT,
            dp(34)
        ))

        panel.addView(btnRow)
        panelView = panel
        container.addView(panel, LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.WRAP_CONTENT,
            LinearLayout.LayoutParams.WRAP_CONTENT
        ).apply { marginStart = dp(8) })

        var initialX = 0
        var initialY = 0
        var touchX = 0f
        var touchY = 0f
        var moved = false

        bubble.setOnTouchListener { _, event ->
            val p = params ?: return@setOnTouchListener false
            when (event.action) {
                MotionEvent.ACTION_DOWN -> {
                    initialX = p.x
                    initialY = p.y
                    touchX = event.rawX
                    touchY = event.rawY
                    moved = false
                    true
                }
                MotionEvent.ACTION_MOVE -> {
                    val dx = (event.rawX - touchX).toInt()
                    val dy = (event.rawY - touchY).toInt()
                    if (abs(dx) > 8 || abs(dy) > 8) moved = true
                    val maxX = (resources.displayMetrics.widthPixels - bubbleSize).coerceAtLeast(0)
                    val maxY = (resources.displayMetrics.heightPixels - bubbleSize).coerceAtLeast(0)
                    p.x = (initialX + dx).coerceIn(0, maxX)
                    p.y = (initialY + dy).coerceIn(0, maxY)
                    try {
                        windowManager?.updateViewLayout(container, p)
                    } catch (_: Exception) {
                    }
                    true
                }
                MotionEvent.ACTION_UP -> {
                    if (!moved) {
                        setExpanded(!expanded)
                    }
                    true
                }
                MotionEvent.ACTION_CANCEL -> {
                    moved = false
                    true
                }
                else -> false
            }
        }

        rootView = container
        try {
            windowManager?.addView(container, layoutParams)
        } catch (_: Exception) {
            stopSelf()
        }
    }

    private fun showKeyboard(view: View) {
        val imm = getSystemService(INPUT_METHOD_SERVICE) as? InputMethodManager
        imm?.showSoftInput(view, InputMethodManager.SHOW_IMPLICIT)
    }

    private fun setOverlayFocusable(focusable: Boolean) {
        val p = params ?: return
        val root = rootView ?: return
        if (overlayFocusable == focusable) return
        overlayFocusable = focusable
        if (focusable) {
            p.flags = p.flags and WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE.inv()
            p.softInputMode = WindowManager.LayoutParams.SOFT_INPUT_STATE_VISIBLE
        } else {
            searchInput?.let { input ->
                val imm = getSystemService(INPUT_METHOD_SERVICE) as? InputMethodManager
                imm?.hideSoftInputFromWindow(input.windowToken, 0)
                input.clearFocus()
            }
            p.flags = p.flags or WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE
            p.softInputMode = WindowManager.LayoutParams.SOFT_INPUT_STATE_HIDDEN
        }
        try {
            windowManager?.updateViewLayout(root, p)
        } catch (_: Exception) {
        }
    }

    private fun setExpanded(show: Boolean) {
        expanded = show
        panelView?.visibility = if (show) View.VISIBLE else View.GONE
        bubbleView?.alpha = if (show) 0.88f else 0.72f
        if (!show) {
            setOverlayFocusable(false)
        }
    }

    private fun refreshUi() {
        statusTextView?.text = currentStatusText
        startStopButton?.text = if (currentAutoRunning) "Dừng" else "Chạy"
        try {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Notification.Builder(this, CHANNEL_ID)
            } else {
                @Suppress("DEPRECATION")
                Notification.Builder(this)
            }
            val notification = builder
                .setContentTitle(if (currentAutoRunning) "TLQLG đang chạy AUTO" else "TLQLG Runner 24/7 đang Online")
                .setContentText(currentStatusText)
                .setSmallIcon(applicationInfo.icon)
                .setOngoing(true)
                .build()
            nm?.notify(NOTIFICATION_ID, notification)
        } catch (_: Exception) {
        }
    }

    override fun onDestroy() {
        isRunning = false
        if (activeInstance === this) {
            activeInstance = null
        }
        releaseKeepAliveLocks()
        setOverlayFocusable(false)
        rootView?.let {
            try {
                windowManager?.removeView(it)
            } catch (_: Exception) {
            }
        }
        rootView = null
        bubbleView = null
        panelView = null
        statusTextView = null
        searchInput = null
        startStopButton = null
        super.onDestroy()
    }
}
