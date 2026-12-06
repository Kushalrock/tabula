package site.agrkushal.tabula

import android.app.PendingIntent
import android.content.Context
import android.content.Intent

/** Intents that open MainActivity, optionally with a `tabula_action` extra. */
object Launch {
    const val EXTRA_ACTION = "tabula_action"
    const val QUICK_ADD = "quick_add"

    fun intent(context: Context, action: String?): Intent =
        Intent(context, MainActivity::class.java).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            if (action != null) {
                putExtra(EXTRA_ACTION, action)
                // A distinct intent action so PendingIntents with and without the extra are not merged.
                setAction("site.agrkushal.tabula.$action")
            } else {
                setAction(Intent.ACTION_MAIN)
                addCategory(Intent.CATEGORY_LAUNCHER)
            }
        }

    fun pending(context: Context, requestCode: Int, action: String?): PendingIntent =
        PendingIntent.getActivity(
            context,
            requestCode,
            intent(context, action),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
}
