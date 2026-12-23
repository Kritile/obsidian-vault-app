package dev.pavelvault.pavel_vault

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews

/** The launcher displays no vault content, so even a locked device reveals nothing. */
class QuickCaptureWidget : AppWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        for (widgetId in appWidgetIds) {
            val views = RemoteViews(context.packageName, R.layout.vellum_quick_capture_widget)
            views.setOnClickPendingIntent(
                R.id.vellum_widget_note,
                launch(context, widgetId, MainActivity.ACTION_QUICK_NOTE),
            )
            views.setOnClickPendingIntent(
                R.id.vellum_widget_scan,
                launch(context, widgetId, MainActivity.ACTION_SCAN_LABEL),
            )
            appWidgetManager.updateAppWidget(widgetId, views)
        }
    }

    private fun launch(context: Context, widgetId: Int, action: String): PendingIntent {
        // Explicit and immutable: the launcher cannot inject alternate data.
        // Each action is itself part of PendingIntent's identity.
        val intent = Intent(context, MainActivity::class.java).apply {
            this.action = action
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        }
        return PendingIntent.getActivity(
            context,
            widgetId,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }
}
