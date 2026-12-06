package site.agrkushal.tabula

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.widget.RemoteViews

/** Home-screen widget: one sentence and a round "+" that opens quick add. */
class TabulaWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        render(context, manager, ids)
    }

    companion object {
        private const val PREFS = "tabula_native"
        private const val KEY_LINE = "widget_line"
        private const val KEY_HIDDEN = "widget_hidden"

        /** Stores the line from Dart and refreshes every widget on the home screen. */
        fun save(context: Context, line: String, hidden: Boolean) {
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
                .putString(KEY_LINE, line)
                .putBoolean(KEY_HIDDEN, hidden)
                .apply()
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(ComponentName(context, TabulaWidget::class.java))
            if (ids.isNotEmpty()) render(context, manager, ids)
        }

        private fun render(context: Context, manager: AppWidgetManager, ids: IntArray) {
            val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            val line = prefs.getString(KEY_LINE, null)
            val hidden = prefs.getBoolean(KEY_HIDDEN, false)
            val text = when {
                hidden -> "Tabula"
                line.isNullOrBlank() -> context.getString(R.string.widget_initial_line)
                else -> line
            }
            for (id in ids) {
                val views = RemoteViews(context.packageName, R.layout.tabula_widget).apply {
                    setTextViewText(R.id.widget_line, text)
                    setOnClickPendingIntent(R.id.widget_root, Launch.pending(context, 10, null))
                    setOnClickPendingIntent(
                        R.id.widget_add,
                        Launch.pending(context, 11, Launch.QUICK_ADD),
                    )
                }
                manager.updateAppWidget(id, views)
            }
        }
    }
}
