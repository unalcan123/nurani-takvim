package com.example.tvaap_clean

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.appwidget.AppWidgetProviderInfo
import android.os.Bundle
import android.util.SizeF
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.SystemClock
import android.view.View
import android.widget.RemoteViews
import org.json.JSONArray
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Locale

/**
 * A standard Android AppWidget; it never replaces or dismisses the keyguard.
 * Samsung LockStar can host this widget on compatible lock screens.
 * Only the app's cached prayer times are used; no background location/network.
 * Large (4x2): city, date, live countdown, progress and all six times; small: next + countdown.
 */
class NuraniLockWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        refresh(context)
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        when (intent.action) {
            REFRESH, Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_TIME_CHANGED,
            Intent.ACTION_TIMEZONE_CHANGED, Intent.ACTION_DATE_CHANGED,
            Intent.ACTION_MY_PACKAGE_REPLACED -> refresh(context)
        }
    }

    override fun onAppWidgetOptionsChanged(
        context: Context, manager: AppWidgetManager, id: Int, options: Bundle,
    ) {
        refresh(context)
    }

    override fun onDisabled(context: Context) {
        val alarm = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        alarm.cancel(refreshIntent(context))
    }

    companion object {
        private const val REFRESH = "com.example.tvaap_clean.action.REFRESH_LOCK_WIDGET"
        private const val PREFS = "nurani_lock_widget"
        private val locale = Locale("tr", "TR")
        private val prayerKeys = listOf("Imsak", "Gunes", "Ogle", "Ikindi", "Aksam", "Yatsi")
        private val prayerNames = listOf("İmsak", "Güneş", "Öğle", "İkindi", "Akşam", "Yatsı")

        private data class Prayer(val name: String, val timestamp: Long)

        fun sync(context: Context, payload: String) {
            // Validate before persisting a private, versioned data snapshot.
            JSONObject(payload)
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                .edit().putString("snapshot_v1", payload).apply()
            refresh(context)
        }

        private fun refreshIntent(context: Context): PendingIntent {
            return PendingIntent.getBroadcast(
                context, 7318, Intent(context, NuraniLockWidget::class.java).setAction(REFRESH),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
        }

        fun refresh(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(ComponentName(context, NuraniLockWidget::class.java))
            if (ids.isEmpty()) return
            val now = Calendar.getInstance()
            val nowMillis = now.timeInMillis
            val midnight = (now.clone() as Calendar).apply {
                add(Calendar.DAY_OF_YEAR, 1)
                set(Calendar.HOUR_OF_DAY, 0)
                set(Calendar.MINUTE, 0)
                set(Calendar.SECOND, 0)
                set(Calendar.MILLISECOND, 0)
            }.timeInMillis
            val payload = runCatching {
                val raw = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                    .getString("snapshot_v1", null) ?: "{}"
                JSONObject(raw)
            }.getOrElse { JSONObject() }
            val rows = payload.optJSONArray("rows") ?: JSONArray()
            val dateFormat = SimpleDateFormat("dd.MM.yyyy", Locale.ROOT)
            val timeFormat = SimpleDateFormat("HH:mm", locale)
            val todayKey = dateFormat.format(now.time)
            fun dayKey(offset: Int): String {
                val c = (now.clone() as Calendar).apply { add(Calendar.DAY_OF_YEAR, offset) }
                return dateFormat.format(c.time)
            }
            fun rowFor(key: String): JSONObject? {
                for (i in 0 until rows.length()) {
                    val row = rows.optJSONObject(i) ?: continue
                    if (row.optString("MiladiTarihKisaIso8601") == key) return row
                }
                return null
            }
            fun prayers(row: JSONObject?, offset: Int): List<Prayer> {
                if (row == null) return emptyList()
                return prayerKeys.mapIndexedNotNull { index, key ->
                    val rawTime = row.optString(key)
                    val parts = rawTime.split(":")
                    if (parts.size != 2) return@mapIndexedNotNull null
                    val hour = parts[0].toIntOrNull() ?: return@mapIndexedNotNull null
                    val minute = parts[1].toIntOrNull() ?: return@mapIndexedNotNull null
                    if (hour !in 0..23 || minute !in 0..59) return@mapIndexedNotNull null
                    val date = (now.clone() as Calendar).apply {
                        add(Calendar.DAY_OF_YEAR, offset)
                        set(Calendar.HOUR_OF_DAY, hour)
                        set(Calendar.MINUTE, minute)
                        set(Calendar.SECOND, 0)
                        set(Calendar.MILLISECOND, 0)
                    }
                    Prayer(prayerNames[index], date.timeInMillis)
                }.sortedBy { it.timestamp }
            }
            val todaysPrayers = prayers(rowFor(todayKey), 0)
            // Do not guess missing prayer times, even after Isha.
            val completeToday = todaysPrayers.size == prayerKeys.size
            val next = if (completeToday) {
                todaysPrayers.firstOrNull { it.timestamp > nowMillis }
                    ?: prayers(rowFor(dayKey(1)), 1).firstOrNull {
                        it.name == "İmsak" && it.timestamp > nowMillis
                    }
            } else null

            val alarm = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            val exactAllowed = Build.VERSION.SDK_INT < Build.VERSION_CODES.S ||
                alarm.canScheduleExactAlarms()
            val target = minOf(next?.timestamp ?: midnight, midnight, nowMillis + 10 * 60_000L)
            val at = maxOf(target, nowMillis + 1_000L)
            val scheduledExactly = if (exactAllowed) {
                runCatching {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                        alarm.setExactAndAllowWhileIdle(AlarmManager.RTC, at, refreshIntent(context))
                    } else {
                        alarm.setExact(AlarmManager.RTC, at, refreshIntent(context))
                    }
                }.isSuccess
            } else false
            if (!scheduledExactly) {
                // Inexact refresh is enough for the wall clock/time labels.
                alarm.set(AlarmManager.RTC, at, refreshIntent(context))
            }

            val yesterdayPrayers = prayers(rowFor(dayKey(-1)), -1)
            // The prayer whose time we are in (Isha of yesterday before today's Imsak).
            val current = if (completeToday) {
                todaysPrayers.lastOrNull { it.timestamp <= nowMillis }
                    ?: yesterdayPrayers.lastOrNull()
            } else null
            val todayRow = rowFor(todayKey)
            val dateText = buildString {
                append(SimpleDateFormat("d MMMM", locale).format(now.time))
                val hijri = todayRow?.optString("HicriTarihUzun").orEmpty()
                if (hijri.isNotBlank()) append(" · ").append(hijri)
            }
            val state = RenderState(
                city = payload.optString("location").uppercase(locale),
                date = dateText,
                next = next,
                current = current,
                today = if (completeToday) todaysPrayers else emptyList(),
                nowMillis = nowMillis,
                countdown = next != null && scheduledExactly &&
                    Build.VERSION.SDK_INT >= Build.VERSION_CODES.N,
            )
            for (id in ids) {
                manager.updateAppWidget(id, viewsFor(context, manager, id, state, timeFormat))
            }
        }


        private data class RenderState(
            val city: String,
            val date: String,
            val next: Prayer?,
            val current: Prayer?,
            val today: List<Prayer>,
            val nowMillis: Long,
            val countdown: Boolean,
        )

        private val cellIds = intArrayOf(R.id.nw_cell_0, R.id.nw_cell_1, R.id.nw_cell_2,
            R.id.nw_cell_3, R.id.nw_cell_4, R.id.nw_cell_5)
        private val nameIds = intArrayOf(R.id.nw_name_0, R.id.nw_name_1, R.id.nw_name_2,
            R.id.nw_name_3, R.id.nw_name_4, R.id.nw_name_5)
        private val timeIds = intArrayOf(R.id.nw_time_0, R.id.nw_time_1, R.id.nw_time_2,
            R.id.nw_time_3, R.id.nw_time_4, R.id.nw_time_5)

        private fun viewsFor(
            context: Context, manager: AppWidgetManager, id: Int,
            state: RenderState, timeFormat: SimpleDateFormat,
        ): RemoteViews {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                // The launcher picks the layout that fits the widget's current size.
                return RemoteViews(mapOf(
                    SizeF(140f, 54f) to build(context, false, state, timeFormat),
                    SizeF(240f, 105f) to build(context, true, state, timeFormat),
                ))
            }
            val options = manager.getAppWidgetOptions(id)
            val keyguard = options.getInt(AppWidgetManager.OPTION_APPWIDGET_HOST_CATEGORY, -1) ==
                AppWidgetProviderInfo.WIDGET_CATEGORY_KEYGUARD
            val width = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 250)
            val height = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, 110)
            return build(context, !keyguard && width >= 230 && height >= 100, state, timeFormat)
        }

        private fun build(
            context: Context, large: Boolean, state: RenderState, timeFormat: SimpleDateFormat,
        ): RemoteViews {
            val views = RemoteViews(context.packageName,
                if (large) R.layout.nurani_widget_large else R.layout.nurani_lock_widget)
            val next = state.next
            views.setTextViewText(R.id.nw_city, state.city.ifBlank { "NURANÎ TAKVİM" })
            views.setTextViewText(R.id.nw_next_label, when {
                next == null -> "Vakitler güncel değil"
                else -> "${next.name} vaktine kalan"
            })
            views.setTextViewText(R.id.nw_next_time, next?.let { timeFormat.format(it.timestamp) } ?: "")
            views.setViewVisibility(R.id.nw_countdown, if (state.countdown) View.VISIBLE else View.GONE)
            views.setViewVisibility(R.id.nw_fallback, if (state.countdown) View.GONE else View.VISIBLE)
            views.setTextViewText(R.id.nw_fallback, when {
                next == null -> if (large) "Vakitleri güncellemek için uygulamayı açın" else "Uygulamayı açın"
                else -> "${next.name} vakti ${timeFormat.format(next.timestamp)}"
            })
            if (state.countdown && next != null) {
                views.setChronometerCountDown(R.id.nw_countdown, true)
                views.setChronometer(R.id.nw_countdown,
                    SystemClock.elapsedRealtime() + next.timestamp - state.nowMillis,
                    "%s", true)
            } else {
                views.setChronometer(R.id.nw_countdown, SystemClock.elapsedRealtime(), null, false)
            }

            if (large) {
                views.setTextViewText(R.id.nw_date, state.date)
                val current = state.current
                val progress = if (next != null && current != null && next.timestamp > current.timestamp) {
                    ((state.nowMillis - current.timestamp) * 1000 / (next.timestamp - current.timestamp))
                        .toInt().coerceIn(0, 1000)
                } else 0
                views.setViewVisibility(R.id.nw_progress,
                    if (next != null && current != null) View.VISIBLE else View.GONE)
                views.setProgressBar(R.id.nw_progress, 1000, progress, false)
                for (i in prayerNames.indices) {
                    val prayer = state.today.getOrNull(i)
                    views.setTextViewText(nameIds[i], prayerNames[i])
                    views.setTextViewText(timeIds[i], prayer?.let { timeFormat.format(it.timestamp) } ?: "--:--")
                    val isCurrent = prayer != null && prayer == current
                    val isNext = prayer != null && prayer == next
                    views.setInt(cellIds[i], "setBackgroundResource", when {
                        isCurrent -> R.drawable.nurani_widget_cell_current
                        isNext -> R.drawable.nurani_widget_cell_next
                        else -> R.drawable.nurani_widget_cell
                    })
                    // Dark ink on the gold pill of the current prayer.
                    views.setTextColor(nameIds[i], if (isCurrent) 0xCC2A1D05.toInt() else 0x8CE6ECF5.toInt())
                    views.setTextColor(timeIds[i], if (isCurrent) 0xFF1E1505.toInt() else 0xFFFFFFFF.toInt())
                }
            }

            context.packageManager.getLaunchIntentForPackage(context.packageName)?.let { launch ->
                views.setOnClickPendingIntent(R.id.nw_root, PendingIntent.getActivity(
                    context, 7320, launch,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE))
            }
            return views
        }
    }
}
