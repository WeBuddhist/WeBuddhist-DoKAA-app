package org.pecha.app

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.net.Uri
import android.os.Bundle
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetPlugin
import es.antonborri.home_widget.HomeWidgetProvider
import java.util.Calendar
import java.util.GregorianCalendar
import java.util.Locale

/**
 * Home screen widget with today's Verse of the day.
 *
 * The app feeds it through `home_widget` (lib/features/home/presentation/utils/verse_home_widget.dart):
 * each time it loads the week of verses it saves today's verse and the labels, in the app language,
 * and asks for an update. The widget never calls the API. A saved verse from an earlier day gives
 * way to "Today's verse is ready" from local midnight, until the app runs again.
 */
class VerseWidgetProvider : HomeWidgetProvider() {

  override fun onUpdate(
      context: Context,
      appWidgetManager: AppWidgetManager,
      appWidgetIds: IntArray,
      widgetData: SharedPreferences,
  ) {
    for (id in appWidgetIds) {
      render(context, appWidgetManager, id, widgetData)
    }
    scheduleMidnightUpdate(context)
  }

  override fun onAppWidgetOptionsChanged(
      context: Context,
      appWidgetManager: AppWidgetManager,
      appWidgetId: Int,
      newOptions: Bundle,
  ) {
    super.onAppWidgetOptionsChanged(context, appWidgetManager, appWidgetId, newOptions)
    render(context, appWidgetManager, appWidgetId, HomeWidgetPlugin.getData(context))
  }

  override fun onDisabled(context: Context) {
    super.onDisabled(context)
    alarmManager(context)?.cancel(midnightIntent(context))
  }

  private fun render(
      context: Context,
      manager: AppWidgetManager,
      id: Int,
      data: SharedPreferences,
  ) {
    val text = data.getString(KEY_TEXT, null)?.takeIf { it.isNotBlank() }
    val source = data.getString(KEY_SOURCE, null).orEmpty()
    val stale = text == null || data.getString(KEY_DATE, null) != todayKey()

    val views = RemoteViews(context.packageName, R.layout.verse_widget).apply {
      setTextViewText(
          R.id.verse_label,
          data.getString(KEY_LABEL, null) ?: context.getString(R.string.verse_widget_label),
      )
      setViewVisibility(R.id.verse_content, if (stale) View.GONE else View.VISIBLE)
      setViewVisibility(R.id.verse_stale, if (stale) View.VISIBLE else View.GONE)
      if (!stale) {
        // The layout auto-sizes the verse to the widget's size, so it needs no line limit here.
        setTextViewText(R.id.verse_text, text)
        setTextViewText(R.id.verse_source, source)
        setViewVisibility(R.id.verse_source, if (source.isNotBlank()) View.VISIBLE else View.GONE)
      } else {
        setTextViewText(
            R.id.verse_ready,
            data.getString(KEY_READY, null) ?: context.getString(R.string.verse_widget_ready),
        )
        setTextViewText(
            R.id.verse_open,
            data.getString(KEY_OPEN, null) ?: context.getString(R.string.verse_widget_open),
        )
      }
      setOnClickPendingIntent(
          R.id.verse_root,
          HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java, Uri.parse(TAP_URL)),
      )
    }
    manager.updateAppWidget(id, views)
  }

  /** Redraws at the next local midnight, so yesterday's verse turns into the "ready" prompt. */
  private fun scheduleMidnightUpdate(context: Context) {
    val midnight =
        Calendar.getInstance().apply {
          add(Calendar.DAY_OF_YEAR, 1)
          set(Calendar.HOUR_OF_DAY, 0)
          set(Calendar.MINUTE, 0)
          set(Calendar.SECOND, 5)
          set(Calendar.MILLISECOND, 0)
        }
    // Inexact and not waking the device: nobody sees the widget while the screen is off.
    alarmManager(context)?.set(AlarmManager.RTC, midnight.timeInMillis, midnightIntent(context))
  }

  private fun midnightIntent(context: Context): PendingIntent {
    val ids =
        AppWidgetManager.getInstance(context)
            .getAppWidgetIds(ComponentName(context, VerseWidgetProvider::class.java))
    val intent =
        Intent(context, VerseWidgetProvider::class.java)
            .setAction(AppWidgetManager.ACTION_APPWIDGET_UPDATE)
            .putExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS, ids)
    return PendingIntent.getBroadcast(
        context,
        0,
        intent,
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
    )
  }

  private fun alarmManager(context: Context) =
      context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager

  companion object {
    // Keep in step with VerseHomeWidgetKeys in the Dart code.
    private const val KEY_TEXT = "verse_text"
    private const val KEY_SOURCE = "verse_source"
    private const val KEY_DATE = "verse_date"
    private const val KEY_LABEL = "verse_label"
    private const val KEY_READY = "verse_ready"
    private const val KEY_OPEN = "verse_open"

    /** Opens the Home tab through the app's first-party link handler; `homeWidget` marks it for analytics. */
    private const val TAP_URL = "https://webuddhist.com/open/verse?homeWidget"

    /**
     * `YYYY-MM-DD` of the device's today, as the app saves `verse_date`: Gregorian, whatever
     * calendar the user chose.
     */
    private fun todayKey(): String {
      val now = GregorianCalendar()
      return String.format(
          Locale.US,
          "%04d-%02d-%02d",
          now.get(Calendar.YEAR),
          now.get(Calendar.MONTH) + 1,
          now.get(Calendar.DAY_OF_MONTH),
      )
    }
  }
}
