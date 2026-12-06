package site.agrkushal.tabula

import android.annotation.SuppressLint
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.IBinder
import android.provider.Settings
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.WindowManager
import android.widget.FrameLayout
import kotlin.math.abs

/**
 * Draws the swipe-in handle over other apps. Android stops background services after a
 * minute, so this runs as a foreground service with a quiet, minimum-importance notice.
 */
class EdgeHandleService : Service() {
    private var view: View? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        goForeground()
        if (!Settings.canDrawOverlays(this)) {
            stopSelf()
            return START_NOT_STICKY
        }
        if (view == null) addHandle()
        return START_STICKY
    }

    override fun onDestroy() {
        view?.let {
            try {
                (getSystemService(WINDOW_SERVICE) as WindowManager).removeView(it)
            } catch (_: Exception) {
            }
        }
        view = null
        super.onDestroy()
    }

    private fun dp(v: Int): Int = (v * resources.displayMetrics.density).toInt()

    @SuppressLint("ClickableViewAccessibility")
    private fun addHandle() {
        val wm = getSystemService(WINDOW_SERVICE) as WindowManager
        val touchW = dp(36)
        val height = dp(72)
        val visibleW = dp(6)

        val bar = View(this).apply {
            background = GradientDrawable().apply {
                setColor(Color.argb(0xB3, 0x1F, 0x3A, 0x2E)) // note-green, 70%
                cornerRadius = visibleW / 2f
            }
        }
        val root = FrameLayout(this).apply {
            contentDescription = "Add to Tabula"
            addView(bar, FrameLayout.LayoutParams(visibleW, height, Gravity.END))
        }

        val slop = dp(8)
        val swipe = dp(24)
        var downX = 0f
        var downY = 0f
        root.setOnTouchListener { v, e ->
            when (e.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    downX = e.rawX
                    downY = e.rawY
                }
                MotionEvent.ACTION_UP -> {
                    val dx = e.rawX - downX
                    val dy = e.rawY - downY
                    val tap = abs(dx) < slop && abs(dy) < slop
                    val swipeLeft = dx < -swipe && abs(dx) > abs(dy)
                    if (tap || swipeLeft) {
                        v.performClick()
                        openQuickAdd()
                    }
                }
            }
            true
        }

        val type = if (Build.VERSION.SDK_INT >= 26) {
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
        } else {
            @Suppress("DEPRECATION")
            WindowManager.LayoutParams.TYPE_PHONE
        }
        val lp = WindowManager.LayoutParams(
            touchW,
            height,
            type,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS,
            PixelFormat.TRANSLUCENT,
        ).apply {
            gravity = Gravity.END or Gravity.TOP
            x = 0
            // Lower third of the screen.
            y = (resources.displayMetrics.heightPixels * 2 / 3) - height / 2
        }
        wm.addView(root, lp)
        view = root
    }

    private fun openQuickAdd() {
        try {
            startActivity(Launch.intent(this, Launch.QUICK_ADD))
        } catch (_: Exception) {
        }
    }

    private fun goForeground() {
        val nm = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= 26) {
            nm.createNotificationChannel(
                NotificationChannel(CHANNEL, "Tabula handle", NotificationManager.IMPORTANCE_MIN)
                    .apply {
                        description = "Keeps the swipe-in handle on screen"
                        setShowBadge(false)
                    },
            )
        }
        val builder = if (Build.VERSION.SDK_INT >= 26) {
            Notification.Builder(this, CHANNEL)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this).setPriority(Notification.PRIORITY_MIN)
        }
        val notification = builder
            .setContentTitle("Tabula handle")
            .setSmallIcon(R.mipmap.ic_launcher)
            .setOngoing(true)
            .setShowWhen(false)
            .setContentIntent(Launch.pending(this, 2, null))
            .build()
        if (Build.VERSION.SDK_INT >= 34) {
            startForeground(NOTE_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        } else {
            startForeground(NOTE_ID, notification)
        }
    }

    companion object {
        private const val CHANNEL = "tabula_handle"
        private const val NOTE_ID = 4101
        private const val PREFS = "tabula_native"
        private const val KEY_SHOW = "edge_handle_show"

        /** Starts or stops the handle and remembers the choice for reboots. Returns true if shown. */
        fun setShown(context: Context, show: Boolean): Boolean {
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                .edit().putBoolean(KEY_SHOW, show).apply()
            val intent = Intent(context, EdgeHandleService::class.java)
            if (!show || !Settings.canDrawOverlays(context)) {
                context.stopService(intent)
                return false
            }
            return try {
                if (Build.VERSION.SDK_INT >= 26) {
                    context.startForegroundService(intent)
                } else {
                    context.startService(intent)
                }
                true
            } catch (_: Exception) {
                false
            }
        }

        fun wanted(context: Context): Boolean =
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getBoolean(KEY_SHOW, false)
    }
}

/** Brings the handle back after a reboot or app update if it was on. */
class EdgeHandleBootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_MY_PACKAGE_REPLACED -> {
                if (EdgeHandleService.wanted(context)) EdgeHandleService.setShown(context, true)
            }
        }
    }
}
