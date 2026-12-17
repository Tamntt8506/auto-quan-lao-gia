package com.example.auto_quan

import android.app.Service
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.IBinder
import android.os.SystemClock
import android.provider.Settings
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.WindowManager
import android.widget.Button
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
                currentStatusText = status
                currentAutoRunning = running
                activeInstance?.refreshUi()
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
    private var panelView: LinearLayout? = null
    private var statusTextView: TextView? = null
    private var startStopButton: Button? = null
    private var params: WindowManager.LayoutParams? = null
    private var expanded = false
    private var lastActionAtMs = 0L

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        isRunning = true
        activeInstance = this
        windowManager = getSystemService(WINDOW_SERVICE) as WindowManager
        buildOverlayView()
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
        return START_NOT_STICKY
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

        val container = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }

        val bubbleBg = GradientDrawable().apply {
            shape = GradientDrawable.OVAL
            setColor(Color.parseColor("#D4A017"))
            setStroke(dp(2), Color.parseColor("#2A1D06"))
        }

        val bubble = TextView(this).apply {
            text = "TLQLG"
            textSize = 11f
            setTextColor(Color.parseColor("#1D1405"))
            typeface = android.graphics.Typeface.DEFAULT_BOLD
            gravity = Gravity.CENTER
            background = bubbleBg
            elevation = dp(6).toFloat()
        }
        val bubbleSize = dp(48)
        container.addView(bubble, LinearLayout.LayoutParams(bubbleSize, bubbleSize))

        val panelBg = GradientDrawable().apply {
            shape = GradientDrawable.RECTANGLE
            cornerRadius = dp(14).toFloat()
            setColor(Color.parseColor("#E6161B26"))
            setStroke(dp(1), Color.parseColor("#DDB66B"))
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
            maxWidth = dp(200)
        }
        statusTextView = status
        panel.addView(status)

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
                if (cmd == "start") {
                    expanded = false
                    panel.visibility = View.GONE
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
                        expanded = !expanded
                        panel.visibility = if (expanded) View.VISIBLE else View.GONE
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

    private fun refreshUi() {
        statusTextView?.text = currentStatusText
        startStopButton?.text = if (currentAutoRunning) "Dừng" else "Chạy"
    }

    override fun onDestroy() {
        isRunning = false
        if (activeInstance === this) {
            activeInstance = null
        }
        rootView?.let {
            try {
                windowManager?.removeView(it)
            } catch (_: Exception) {
            }
        }
        rootView = null
        panelView = null
        statusTextView = null
        startStopButton = null
        super.onDestroy()
    }
}
