package com.example.tvaap_clean

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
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
        private data class Verse(val label: String, val meal: String)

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
            val previous = if (completeToday) {
                (prayers(rowFor(dayKey(-1)), -1) + todaysPrayers).lastOrNull {
                    it.timestamp <= nowMillis
                }
            } else null
            val next = if (completeToday) {
                todaysPrayers.firstOrNull { it.timestamp > nowMillis }
                    ?: prayers(rowFor(dayKey(1)), 1).firstOrNull {
                        it.name == "İmsak" && it.timestamp > nowMillis
                    }
            } else null

            val alarm = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            val exactAllowed = Build.VERSION.SDK_INT < Build.VERSION_CODES.S ||
                alarm.canScheduleExactAlarms()
            val target = minOf(next?.timestamp ?: midnight, midnight)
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

            val views = RemoteViews(context.packageName, R.layout.nurani_lock_widget)
            val location = payload.optString("location").trim()
            views.setTextViewText(R.id.nurani_widget_location,
                if (location.isEmpty()) "Nuranî Takvim" else location)
            views.setTextViewText(R.id.nurani_widget_current, if (previous != null) {
                "${previous.name}  ${timeFormat.format(previous.timestamp)}"
            } else "—")
            views.setTextViewText(R.id.nurani_widget_next, if (next != null) {
                "${next.name}  ${timeFormat.format(next.timestamp)}"
            } else "Vakitleri güncelle")
            val supportsCountdown = next != null && scheduledExactly &&
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.N
            views.setViewVisibility(R.id.nurani_widget_countdown,
                if (supportsCountdown) View.VISIBLE else View.GONE)
            if (supportsCountdown && next != null) {
                views.setChronometerCountDown(R.id.nurani_widget_countdown, true)
                views.setChronometer(R.id.nurani_widget_countdown,
                    SystemClock.elapsedRealtime() + next.timestamp - nowMillis, "%s kaldı", true)
            } else {
                views.setChronometer(R.id.nurani_widget_countdown,
                    SystemClock.elapsedRealtime(), null, false)
            }

            val verse = if (payload.optBoolean("showAyet", true)) verseForDate(context, now) else null
            views.setViewVisibility(R.id.nurani_widget_verse_group,
                if (verse != null) View.VISIBLE else View.GONE)
            if (verse != null) {
                views.setTextViewText(R.id.nurani_widget_verse_ref, verse.label)
                views.setTextViewText(R.id.nurani_widget_verse, verse.meal)
            }
            // No launch intent, full-screen overlay, wake lock or keyguard dismissal.
            manager.updateAppWidget(ids, views)
        }

        private fun verseForDate(context: Context, date: Calendar): Verse? {
            return runCatching {
                val json = context.assets.open("flutter_assets/assets/data/ayetler.json")
                    .bufferedReader(Charsets.UTF_8).use { it.readText() }
                val entries = JSONObject(json).getJSONArray("tr")
                if (entries.length() == 0) return null
                // Match the existing Flutter repository's start-of-year duration selection,
                // using local midnight (also during daylight saving time).
                val start = (date.clone() as Calendar).apply {
                    set(Calendar.DAY_OF_YEAR, 1)
                    set(Calendar.HOUR_OF_DAY, 0)
                    set(Calendar.MINUTE, 0)
                    set(Calendar.SECOND, 0)
                    set(Calendar.MILLISECOND, 0)
                }
                val today = (date.clone() as Calendar).apply {
                    set(Calendar.HOUR_OF_DAY, 0)
                    set(Calendar.MINUTE, 0)
                    set(Calendar.SECOND, 0)
                    set(Calendar.MILLISECOND, 0)
                }
                val day = ((today.timeInMillis - start.timeInMillis) / 86_400_000L).toInt()
                val verse = entries.getJSONObject(day % entries.length())
                val ref = "${verse.optString("sureAdi")} ${verse.optInt("sureNo")}:${verse.optString("ayetNo")}"
                val sample = if (verse.optBoolean("isSampleData", true)) " · Örnek içerik" else ""
                Verse(ref + sample, verse.getString("meal"))
            }.getOrNull()
        }
    }
}
