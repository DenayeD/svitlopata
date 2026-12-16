package com.example.svitlopata

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.os.Bundle
import android.widget.RemoteViews
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale
import java.util.TimeZone
import java.util.concurrent.Executors

class ScheduleWidgetProvider : AppWidgetProvider() {
    companion object {
        const val ACTION_REFRESH = "com.example.svitlopata.widget.REFRESH"
        const val ACTION_TICK = "com.example.svitlopata.widget.TICK"
        private const val PREFS = "FlutterSharedPreferences"
        private const val DEFAULT_BASE_URL = "https://desvitlo.netlify.app"
        // Water is supplied on the schedule of subqueue 4.1 (water is on while 4.1 has power).
        private const val WATER_SUBQUEUE = "4.1"
        private const val AUTO_REFRESH_GAP_MS = 15 * 60 * 1000L
        private val KYIV: TimeZone = TimeZone.getTimeZone("Europe/Kyiv")
        private val executor = Executors.newSingleThreadExecutor()

        private val GREEN = Color.parseColor("#2AFF7B")
        private val RED = Color.parseColor("#FF5659")
        private val BLUE = Color.parseColor("#2AD8FF")
        private val GREY = Color.parseColor("#8D8D8D")
        private val YELLOW = Color.parseColor("#F6FF00")
        private val LABEL = Color.parseColor("#F4F6FC")

        fun updateWidgets(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(
                ComponentName(context, ScheduleWidgetProvider::class.java)
            )
            ScheduleWidgetProvider().onUpdate(context, manager, ids)
        }
    }

    private data class Spec(
        val layout: Int,
        val split: Boolean = false,
        val labels: Boolean = true,
        // Timeline height = widget height minus the other rows, at least minDp, at most 50dp.
        val reservedDp: Int = 0,
        val minDp: Int = 0,
    )

    private data class State(
        val status: String,
        val color: Int,
        val countdown: String,
        val nextChange: String,
        val water: String,
        val light: List<IntArray>,
        val waterIntervals: List<IntArray>?,
        val minute: Int,
        val hasSchedule: Boolean,
    )

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        val state = readState(context)
        for (appWidgetId in appWidgetIds) {
            val options = appWidgetManager.getAppWidgetOptions(appWidgetId)
            updateOne(context, appWidgetManager, appWidgetId, options, state)
        }
        if (appWidgetIds.isNotEmpty()) {
            scheduleTick(context)
        }
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: Bundle
    ) {
        updateOne(context, appWidgetManager, appWidgetId, newOptions, readState(context))
    }

    override fun onDisabled(context: Context) {
        context.getSystemService(AlarmManager::class.java)?.cancel(tickIntent(context))
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        when (intent.action) {
            ACTION_TICK -> updateWidgets(context)
            ACTION_REFRESH -> {
                val pending = goAsync()
                executor.execute {
                    try {
                        refresh(context)
                    } catch (_: Exception) {
                        // No network: keep the saved schedule.
                    } finally {
                        updateWidgets(context)
                        pending.finish()
                    }
                }
            }
        }
    }

    // Redraw every minute so the countdown and the "now" marker stay current.
    // RTC (not RTC_WAKEUP): never wakes a sleeping phone.
    private fun scheduleTick(context: Context) {
        val alarm = context.getSystemService(AlarmManager::class.java) ?: return
        val next = (System.currentTimeMillis() / 60_000 + 1) * 60_000 + 500
        alarm.set(AlarmManager.RTC, next, tickIntent(context))
    }

    private fun tickIntent(context: Context): PendingIntent = PendingIntent.getBroadcast(
        context,
        0,
        Intent(context, ScheduleWidgetProvider::class.java).setAction(ACTION_TICK),
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
    )

    private fun specFor(options: Bundle): Spec {
        // Portrait size: min width x max height.
        val width = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH)
        val height = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT)
        val columns = when {
            width < 110 -> 1
            width < 180 -> 2
            width < 250 -> 3
            else -> 4
        }
        val tall = height >= 110
        return when {
            columns == 1 -> Spec(R.layout.schedule_widget_1x1)
            columns == 2 && !tall -> Spec(R.layout.schedule_widget_2x1)
            columns == 2 -> Spec(R.layout.schedule_widget_2x2, labels = false, reservedDp = 999, minDp = 28)
            columns == 3 && !tall -> Spec(R.layout.schedule_widget_3x1, reservedDp = 56, minDp = 24)
            columns == 3 -> Spec(R.layout.schedule_widget_3x2, split = true, reservedDp = 160, minDp = 30)
            !tall -> Spec(R.layout.schedule_widget_4x1, split = true, reservedDp = 56, minDp = 24)
            else -> Spec(R.layout.schedule_widget_4x2, split = true, reservedDp = 160, minDp = 30)
        }
    }

    private fun updateOne(
        context: Context,
        manager: AppWidgetManager,
        appWidgetId: Int,
        options: Bundle,
        state: State
    ) {
        val spec = specFor(options)
        val views = RemoteViews(context.packageName, spec.layout)
        views.setInt(
            R.id.widget_root,
            "setBackgroundResource",
            when (state.color) {
                GREEN -> R.drawable.widget_background
                RED -> R.drawable.widget_background_off
                else -> R.drawable.widget_background_unknown
            }
        )
        views.setInt(R.id.widget_icon, "setColorFilter", state.color)
        views.setTextViewText(R.id.widget_status, state.status)
        views.setTextViewText(R.id.widget_countdown, state.countdown)
        views.setTextViewText(R.id.widget_short, state.countdown.ifEmpty { state.status })
        views.setTextViewText(R.id.widget_next_change, state.nextChange)
        views.setTextViewText(R.id.widget_water, state.water)
        val updated = prefs(context).getString("flutter.widget_updated", null)
        views.setTextViewText(
            R.id.widget_updated,
            if (updated.isNullOrBlank()) "Дані ще не оновлювались"
            else "Останнє оновлення даних: $updated"
        )

        if (spec.minDp > 0) {
            val heightDp = (options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT) - spec.reservedDp)
                .coerceIn(spec.minDp, 50)
            val density = context.resources.displayMetrics.density
            val widthDp = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH)
            var timelineDp = (widthDp - 28).toFloat()
            if (spec.split) {
                // Matches layout_weight 2 (clock) : 3 (status) and the 17dp divider.
                timelineDp = (timelineDp - 17) * 0.6f
            }
            views.setImageViewBitmap(
                R.id.widget_timeline,
                timelineBitmap(
                    state,
                    (timelineDp.coerceAtLeast(60f) * density).toInt(),
                    (heightDp * density).toInt(),
                    // Below 34dp the hour labels would be unreadable.
                    spec.labels && heightDp >= 34
                )
            )
        }

        val launchIntent = context.packageManager
            .getLaunchIntentForPackage(context.packageName)
            ?.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        if (launchIntent != null) {
            views.setOnClickPendingIntent(
                R.id.widget_root,
                PendingIntent.getActivity(
                    context,
                    appWidgetId,
                    launchIntent,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
            )
        }
        views.setOnClickPendingIntent(
            R.id.widget_refresh,
            PendingIntent.getBroadcast(
                context,
                appWidgetId + 1000,
                Intent(context, ScheduleWidgetProvider::class.java).setAction(ACTION_REFRESH),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
        )
        manager.updateAppWidget(appWidgetId, views)
    }

    private fun prefs(context: Context): SharedPreferences =
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    private fun parseIntervals(value: String?): List<IntArray> =
        value.orEmpty().split(',').mapNotNull { item ->
            val parts = item.split(':')
            val start = parts.getOrNull(0)?.toIntOrNull()
            val end = parts.getOrNull(1)?.toIntOrNull()
            if (parts.size == 2 && start != null && end != null && end > start) {
                intArrayOf(start, end)
            } else {
                null
            }
        }.sortedBy { it[0] }

    private fun isOff(intervals: List<IntArray>, minute: Int) =
        intervals.any { minute >= it[0] && minute < it[1] }

    /** Minute of the next on/off switch after [minute], or null if none today. */
    private fun nextSwitch(intervals: List<IntArray>, minute: Int): Int? {
        val current = intervals.firstOrNull { minute >= it[0] && minute < it[1] }
            ?: return intervals.firstOrNull { it[0] > minute }?.get(0)
        var end = current[1]
        // Back-to-back intervals are one outage.
        while (true) {
            end = intervals.firstOrNull { it[0] <= end && it[1] > end }?.get(1) ?: break
        }
        return if (end >= 1440) null else end
    }

    private fun formatMinute(minute: Int) =
        String.format(Locale.US, "%02d:%02d", minute / 60, minute % 60)

    private fun formatCountdown(minutes: Int): String {
        val hours = minutes / 60
        val rest = minutes % 60
        return when {
            hours == 0 -> "${rest}хв"
            rest == 0 -> "$hours год"
            else -> "$hours год ${rest}хв"
        }
    }

    private fun readState(context: Context): State {
        val preferences = prefs(context)
        val now = Calendar.getInstance(KYIV)
        val minute = now.get(Calendar.HOUR_OF_DAY) * 60 + now.get(Calendar.MINUTE)
        val today = SimpleDateFormat("yyyy-MM-dd", Locale.US)
            .apply { timeZone = KYIV }
            .format(now.time)
        val date = preferences.getString("flutter.widget_date", null)
        val statusCode = preferences.getString("flutter.widget_status_code", null)

        if (date != today || statusCode == null) {
            maybeAutoRefresh(context, preferences)
            return State(
                status = "Світлопата",
                color = GREY,
                countdown = "",
                nextChange = "Оновіть графік",
                water = "",
                light = emptyList(),
                waterIntervals = null,
                minute = minute,
                hasSchedule = false
            )
        }

        val waterCode = preferences.getString("flutter.widget_water_status_code", null)
        val water = if (waterCode == "on" || waterCode == "off") {
            parseIntervals(preferences.getString("flutter.widget_water_timeline", null))
        } else {
            null
        }
        val waterText = when {
            water == null -> ""
            isOff(water, minute) -> "Вода: планове відключення"
            else -> "Вода: є"
        }
        if (statusCode != "on" && statusCode != "off") {
            return State(
                status = if (statusCode == "unpublished") "Графік не опубліковано" else "Статус невідомий",
                color = GREY,
                countdown = "",
                nextChange = "",
                water = waterText,
                light = emptyList(),
                waterIntervals = water,
                minute = minute,
                hasSchedule = false
            )
        }

        val light = parseIntervals(preferences.getString("flutter.widget_timeline", null))
        val off = isOff(light, minute)
        val next = nextSwitch(light, minute)
        return State(
            status = if (off) "Світла немає" else "Світло є",
            color = if (off) RED else GREEN,
            countdown = if (next == null) "" else formatCountdown(next - minute),
            nextChange = when {
                next == null -> "Змін до кінця доби немає"
                off -> "Увімкнення о ${formatMinute(next)}"
                else -> "Вимкнення о ${formatMinute(next)}"
            },
            water = waterText,
            light = light,
            waterIntervals = water,
            minute = minute,
            hasSchedule = true
        )
    }

    private fun maybeAutoRefresh(context: Context, preferences: SharedPreferences) {
        val last = preferences.getLong("widget_last_auto_refresh", 0)
        val nowMs = System.currentTimeMillis()
        if (nowMs - last < AUTO_REFRESH_GAP_MS) {
            return
        }
        preferences.edit().putLong("widget_last_auto_refresh", nowMs).apply()
        executor.execute {
            try {
                refresh(context)
                updateWidgets(context)
            } catch (_: Exception) {
                // No network: keep showing "Оновіть графік".
            }
        }
    }

    private fun timelineBitmap(state: State, width: Int, height: Int, labels: Boolean): Bitmap {
        val bitmap = Bitmap.createBitmap(
            width.coerceAtLeast(1),
            height.coerceAtLeast(1),
            Bitmap.Config.ARGB_8888
        )
        val canvas = Canvas(bitmap)
        // Drawn in "units": the bitmap is 50 units tall with time labels, 28 without.
        val unit = height / if (labels) 50f else 28f
        val water = state.waterIntervals
        val top = (if (labels) 13f else 6f) * unit
        val rowHeight = (if (labels) 11f else 8f) * unit * (if (water == null) 1.6f else 1f)
        val bottom = top + rowHeight * (if (water == null) 1 else 2)
        val inset = 3f * unit
        val trackWidth = width - inset * 2
        fun xOf(minute: Int) = inset + trackWidth * minute / 1440f

        val fill = Paint(Paint.ANTI_ALIAS_FLAG)
        canvas.save()
        canvas.clipPath(Path().apply {
            addRoundRect(
                RectF(inset, top, inset + trackWidth, bottom),
                4f * unit,
                4f * unit,
                Path.Direction.CW
            )
        })
        fun row(intervals: List<IntArray>, rowTop: Float, on: Int, off: Int) {
            fill.color = on
            canvas.drawRect(inset, rowTop, inset + trackWidth, rowTop + rowHeight, fill)
            fill.color = off
            for (interval in intervals) {
                canvas.drawRect(xOf(interval[0]), rowTop, xOf(interval[1]), rowTop + rowHeight, fill)
            }
        }
        if (state.hasSchedule) {
            row(state.light, top, GREEN, RED)
        } else {
            row(emptyList(), top, GREY, GREY)
        }
        if (water != null) {
            row(water, top + rowHeight, BLUE, GREY)
        }
        canvas.restore()

        val tick = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.WHITE
            strokeWidth = 0.6f * unit
        }
        val text = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = LABEL
            textSize = 8.5f * unit
        }
        fun marks(intervals: List<IntArray>, above: Boolean) {
            val minutes = intervals.flatMap { listOf(it[0], it[1]) }
                .filter { it in 1..1439 }
                .distinct()
                .sorted()
            var lastRight = Float.NEGATIVE_INFINITY
            for (minute in minutes) {
                val x = xOf(minute)
                if (above) {
                    canvas.drawLine(x, top - 3f * unit, x, top + rowHeight, tick)
                } else {
                    canvas.drawLine(x, bottom - rowHeight, x, bottom + 3f * unit, tick)
                }
                if (!labels) continue
                val label = formatMinute(minute)
                val labelWidth = text.measureText(label)
                val left = (x - labelWidth / 2).coerceIn(0f, width - labelWidth)
                // Skip a label that would overlap its neighbour; the tick still shows.
                if (left < lastRight + 2f * unit) continue
                lastRight = left + labelWidth
                canvas.drawText(
                    label,
                    left,
                    if (above) top - 4f * unit else bottom + 12f * unit,
                    text
                )
            }
        }
        marks(state.light, above = true)
        if (water != null) {
            marks(water, above = false)
        }

        if (state.hasSchedule || water != null) {
            val x = xOf(state.minute)
            val marker = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = YELLOW
                strokeWidth = 1.8f * unit
            }
            val dotY = top - 4f * unit
            canvas.drawLine(x, dotY, x, bottom, marker)
            canvas.drawCircle(x, dotY, 2.6f * unit, marker)
        }
        return bitmap
    }

    private fun refresh(context: Context) {
        val preferences = prefs(context)
        val savedLocations = preferences.getString("flutter.saved_locations_v1", null) ?: return
        val locations = JSONArray(savedLocations)
        var subqueue: String? = null
        for (index in 0 until locations.length()) {
            val location = locations.optJSONObject(index) ?: continue
            if (subqueue == null || location.optBoolean("isPrimary")) {
                subqueue = location.optString("subqueue")
            }
            if (location.optBoolean("isPrimary")) break
        }
        if (subqueue.isNullOrBlank() || subqueue == "0") {
            return
        }

        val date = SimpleDateFormat("yyyy-MM-dd", Locale.US)
            .apply { timeZone = KYIV }
            .format(Date())
        val baseUrl = preferences.getString("flutter.widget_base_url", null) ?: DEFAULT_BASE_URL
        val subqueues = if (subqueue == WATER_SUBQUEUE) subqueue else "$subqueue,$WATER_SUBQUEUE"
        val connection = URL(
            "$baseUrl/api/v1/schedules?subqueues=$subqueues&date=$date"
        ).openConnection() as HttpURLConnection
        try {
            connection.connectTimeout = 12_000
            connection.readTimeout = 20_000
            connection.setRequestProperty("Accept", "application/json")
            if (connection.responseCode !in 200..299) {
                return
            }
            val results = JSONObject(connection.inputStream.bufferedReader().use { it.readText() })
                .optJSONArray("results") ?: return
            var light: JSONObject? = null
            var water: JSONObject? = null
            for (index in 0 until results.length()) {
                val item = results.optJSONObject(index) ?: continue
                val schedule = item.optJSONObject("schedule") ?: continue
                val itemSubqueue = item.optString("subqueue")
                if (itemSubqueue == subqueue) light = schedule
                if (itemSubqueue == WATER_SUBQUEUE) water = schedule
            }
            val lightSchedule = light ?: return
            fun intervals(json: JSONObject): String {
                val array = json.optJSONArray("intervals") ?: JSONArray()
                return (0 until array.length()).mapNotNull { array.optJSONObject(it) }
                    .joinToString(",") { "${it.optInt("startMinute")}:${it.optInt("endMinute")}" }
            }
            fun code(json: JSONObject) = when (json.optString("statusCode")) {
                "on" -> "on"
                "off" -> "off"
                "unpublished", "not_published" -> "unpublished"
                else -> "unknown"
            }
            val editor = preferences.edit()
                .putString("flutter.widget_date", lightSchedule.optString("date", date))
                .putString("flutter.widget_status_code", code(lightSchedule))
                .putString("flutter.widget_timeline", intervals(lightSchedule))
                .putString(
                    "flutter.widget_updated",
                    formatFetchedAt(lightSchedule.optString("fetchedAt"))
                )
            if (water != null) {
                editor.putString("flutter.widget_water_timeline", intervals(water))
                    .putString("flutter.widget_water_status_code", code(water))
            } else {
                editor.remove("flutter.widget_water_timeline")
                    .remove("flutter.widget_water_status_code")
            }
            editor.apply()
        } finally {
            connection.disconnect()
        }
    }

    private fun formatFetchedAt(value: String): String {
        val parser = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss", Locale.US).apply {
            timeZone = TimeZone.getTimeZone("UTC")
        }
        val parsed = try {
            parser.parse(value.take(19))
        } catch (_: Exception) {
            null
        } ?: Date()
        return SimpleDateFormat("yyyy/MM/dd   HH:mm", Locale.US)
            .apply { timeZone = KYIV }
            .format(parsed)
    }
}
