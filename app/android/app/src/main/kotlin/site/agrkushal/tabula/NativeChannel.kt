package site.agrkushal.tabula

import android.Manifest
import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

/**
 * The `tabula/native` channel. Dart → native methods are handled here; native → Dart
 * calls (`onAction`) go out on the same channel.
 */
class NativeChannel(
    private val activity: Activity,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler {
    private val channel = MethodChannel(messenger, NAME)
    private val main = Handler(Looper.getMainLooper())
    private val io = Executors.newSingleThreadExecutor()
    private var launchAction: String? = null
    private val pendingSms = ArrayList<MethodChannel.Result>()
    private val nfc = NfcSync(activity) { text -> channel.invokeMethod("onNfc", text) }

    init {
        channel.setMethodCallHandler(this)
    }

    fun setLaunchAction(action: String?) {
        launchAction = action
    }

    fun sendAction(action: String) {
        channel.invokeMethod("onAction", action)
    }

    fun stopNfc() = nfc.stop()

    fun dispose() {
        nfc.stop()
        channel.setMethodCallHandler(null)
        io.shutdown()
        pendingSms.forEach { it.success(smsStatus()) }
        pendingSms.clear()
    }

    fun onPermissionResult(requestCode: Int) {
        if (requestCode != REQ_SMS) return
        val status = smsStatus()
        pendingSms.forEach { it.success(status) }
        pendingSms.clear()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            handle(call, result)
        } catch (e: Exception) {
            result.error("native_error", e.message, null)
        }
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            // Touch feedback through the vibration motor (Flutter's HapticFeedback is faint on Samsung and
            // silent when the phone's "touch interactions" vibration is off).
            "haptic" -> {
                haptic(call.argument<String>("kind") ?: "tap")
                result.success(true)
            }
            // SMS
            "smsStatus" -> result.success(smsStatus())
            "requestSms" -> requestSms(result)
            "readSms" -> {
                if (smsStatus() != "granted") return result.success(emptyList<Any>())
                val since = (call.argument<Number>("sinceMs") ?: 0).toLong()
                background(result) { SmsReader.read(activity.applicationContext, since) }
            }

            // Notifications
            "notificationStatus" -> result.success(PaymentNotificationListener.isEnabled(activity))
            "openNotificationSettings" -> {
                open(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
                result.success(null)
            }
            "drainNotifications" -> background(result) {
                NotificationQueue.drain(activity.applicationContext)
            }

            // Edge handle
            "overlayStatus" -> result.success(Settings.canDrawOverlays(activity))
            "requestOverlay" -> {
                open(
                    Intent(
                        Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                        Uri.parse("package:${activity.packageName}"),
                    ),
                )
                result.success(null)
            }
            "setEdgeHandle" -> {
                val show = call.argument<Boolean>("show") ?: false
                result.success(EdgeHandleService.setShown(activity, show))
            }

            // Widget
            "updateWidget" -> {
                TabulaWidget.save(
                    activity,
                    call.argument<String>("line") ?: "",
                    call.argument<Boolean>("hidden") ?: false,
                )
                result.success(null)
            }

            // Launch actions
            "getLaunchAction" -> {
                result.success(launchAction)
                launchAction = null
            }

            // Tap to sync (NFC)
            "nfcStatus" -> result.success(nfc.status())
            "nfcSend" -> result.success(nfc.send(call.argument<String>("payload") ?: ""))
            "nfcReceive" -> result.success(nfc.receive())
            "nfcStop" -> {
                nfc.stop()
                result.success(null)
            }
            "openNfcSettings" -> {
                open(Intent(Settings.ACTION_NFC_SETTINGS))
                result.success(null)
            }

            // UPI
            "openUpi" -> result.success(openUpi(call.argument<String>("uri") ?: ""))

            else -> result.notImplemented()
        }
    }

    private fun smsStatus(): String =
        if (activity.checkSelfPermission(Manifest.permission.READ_SMS) ==
            PackageManager.PERMISSION_GRANTED
        ) "granted" else "denied"

    private fun requestSms(result: MethodChannel.Result) {
        if (smsStatus() == "granted") return result.success("granted")
        pendingSms.add(result)
        if (pendingSms.size == 1) {
            activity.requestPermissions(
                arrayOf(Manifest.permission.READ_SMS, Manifest.permission.RECEIVE_SMS),
                REQ_SMS,
            )
        }
    }

    private fun openUpi(uri: String): Boolean {
        if (!uri.startsWith("upi:", ignoreCase = true)) return false
        val view = Intent(Intent.ACTION_VIEW, Uri.parse(uri))
        val handlers = if (Build.VERSION.SDK_INT >= 33) {
            activity.packageManager.queryIntentActivities(
                view,
                PackageManager.ResolveInfoFlags.of(0),
            )
        } else {
            @Suppress("DEPRECATION")
            activity.packageManager.queryIntentActivities(view, 0)
        }
        if (handlers.isEmpty()) return false
        return try {
            activity.startActivity(Intent.createChooser(view, "Pay with"))
            true
        } catch (_: ActivityNotFoundException) {
            false
        }
    }

    private fun open(intent: Intent) {
        try {
            activity.startActivity(intent)
        } catch (_: ActivityNotFoundException) {
            activity.startActivity(Intent(Settings.ACTION_SETTINGS))
        }
    }

    private fun background(result: MethodChannel.Result, work: () -> Any?) {
        io.execute {
            try {
                val value = work()
                main.post { result.success(value) }
            } catch (e: Exception) {
                main.post { result.error("native_error", e.message, null) }
            }
        }
    }

    companion object {
        const val NAME = "tabula/native"
        private const val REQ_SMS = 7301
    }

    private fun vibrator(): Vibrator? {
        val ctx = activity.applicationContext
        return if (Build.VERSION.SDK_INT >= 31) {
            (ctx.getSystemService(VibratorManager::class.java))?.defaultVibrator
        } else {
            @Suppress("DEPRECATION")
            ctx.getSystemService(Vibrator::class.java)
        }
    }

    /** tap: a crisp tick; open: a click; saved: a heavy click; removed: a double click. */
    private fun haptic(kind: String) {
        val v = vibrator() ?: return
        if (!v.hasVibrator()) return
        if (Build.VERSION.SDK_INT >= 29) {
            val effect = when (kind) {
                "open" -> VibrationEffect.EFFECT_CLICK
                "saved" -> VibrationEffect.EFFECT_HEAVY_CLICK
                "removed" -> VibrationEffect.EFFECT_DOUBLE_CLICK
                else -> VibrationEffect.EFFECT_TICK
            }
            v.vibrate(VibrationEffect.createPredefined(effect))
        } else if (Build.VERSION.SDK_INT >= 26) {
            val (ms, amp) = when (kind) {
                "open" -> 15L to 120
                "saved" -> 30L to 255
                "removed" -> 25L to 180
                else -> 8L to 80
            }
            v.vibrate(VibrationEffect.createOneShot(ms, amp))
        }
    }
}
