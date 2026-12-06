package site.agrkushal.tabula

import android.app.Notification
import android.content.ComponentName
import android.content.Context
import android.provider.Settings
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

/** Keeps transaction-like notifications from payment and bank apps in a small queue. */
class PaymentNotificationListener : NotificationListenerService() {
    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        sbn ?: return
        val pkg = sbn.packageName ?: return
        if (pkg == packageName || !isPaymentApp(pkg)) return
        val extras = sbn.notification?.extras ?: return
        val title = extras.getCharSequence(Notification.EXTRA_TITLE)?.toString() ?: ""
        val text = (extras.getCharSequence(Notification.EXTRA_BIG_TEXT)
            ?: extras.getCharSequence(Notification.EXTRA_TEXT))?.toString() ?: ""
        if (!TxFilter.looksLikeTransaction("$title\n$text")) return
        try {
            NotificationQueue.add(
                this,
                JSONObject()
                    .put("key", sbn.key ?: "")
                    .put("package", pkg)
                    .put("title", title)
                    .put("text", text)
                    .put("postedAt", sbn.postTime),
            )
        } catch (_: Exception) {
            // Never crash the listener over one notification.
        }
    }

    companion object {
        private val exact = setOf(
            "com.google.android.apps.nbu.paisa.user", // Google Pay
            "com.phonepe.app",
            "net.one97.paytm",
            "in.org.npci.upiapp", // BHIM
            "com.dreamplug.androidapp", // CRED
            "in.amazon.mShop.android.shopping", // Amazon Pay
        )
        private val fragments = listOf("bank", "hdfc", "icici", "sbi", "axis", "kotak")

        fun isPaymentApp(pkg: String): Boolean {
            if (pkg in exact) return true
            val lower = pkg.lowercase()
            return fragments.any { lower.contains(it) }
        }

        fun isEnabled(context: Context): Boolean {
            val flat = Settings.Secure.getString(
                context.contentResolver,
                "enabled_notification_listeners",
            ) ?: return false
            val me = ComponentName(context, PaymentNotificationListener::class.java)
            return flat.split(':').any { ComponentName.unflattenFromString(it) == me }
        }
    }
}

/** JSON-file queue in filesDir, capped at [CAP] items (oldest dropped). */
object NotificationQueue {
    private const val CAP = 1000
    private const val FILE = "tabula_notifications.json"
    private val lock = Any()

    private fun file(context: Context) = File(context.filesDir, FILE)

    private fun load(context: Context): JSONArray = try {
        val f = file(context)
        if (f.exists()) JSONArray(f.readText()) else JSONArray()
    } catch (_: Exception) {
        JSONArray()
    }

    fun add(context: Context, item: JSONObject) {
        synchronized(lock) {
            val arr = load(context)
            // Apps re-post the same notification on update; keep one copy.
            for (i in 0 until arr.length()) {
                val o = arr.optJSONObject(i) ?: continue
                if (o.optString("key") == item.optString("key") &&
                    o.optString("text") == item.optString("text")
                ) return
            }
            arr.put(item)
            val kept = if (arr.length() > CAP) {
                JSONArray().also { t ->
                    for (i in arr.length() - CAP until arr.length()) t.put(arr.get(i))
                }
            } else {
                arr
            }
            file(context).writeText(kept.toString())
        }
    }

    fun drain(context: Context): List<Map<String, Any>> = synchronized(lock) {
        val arr = load(context)
        file(context).delete()
        (0 until arr.length()).mapNotNull { i ->
            val o = arr.optJSONObject(i) ?: return@mapNotNull null
            mapOf(
                "key" to o.optString("key"),
                "package" to o.optString("package"),
                "title" to o.optString("title"),
                "text" to o.optString("text"),
                "postedAt" to o.optLong("postedAt"),
            )
        }
    }
}
