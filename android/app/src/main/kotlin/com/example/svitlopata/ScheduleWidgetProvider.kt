package com.example.svitlopata

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.os.Bundle
import android.widget.RemoteViews
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.text.SimpleDateFormat
import java.util.Locale
import java.util.concurrent.Executors

class ScheduleWidgetProvider : AppWidgetProvider() {
    companion object {
        const val ACTION_REFRESH = "com.example.svitlopata.widget.REFRESH"
        private const val PREFS = "FlutterSharedPreferences"
        private const val DEFAULT_BASE_URL = "https://desvitlo.netlify.app"
        private val executor = Executors.newSingleThreadExecutor()

        fun updateWidgets(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val component = android.content.ComponentName(
                context,
                ScheduleWidgetProvider::class.java
            )
            val ids = manager.getAppWidgetIds(component)
            val provider = ScheduleWidgetProvider()
            provider.onUpdate(context, manager, ids)
        }
    }

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        for (appWidgetId in appWidgetIds) {
            val options = appWidgetManager.getAppWidgetOptions(appWidgetId)
            updateOne(context, appWidgetManager, appWidgetId, options)
        }
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: Bundle
    ) {
        updateOne(context, appWidgetManager, appWidgetId, newOptions)
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        if (intent.action == ACTION_REFRESH) {
            executor.execute {
                refresh(context)
                updateWidgets(context)
            }
        }
    }

    private fun updateOne(
        context: Context,
        manager: AppWidgetManager,
        appWidgetId: Int,
        options: Bundle
    ) {
        val width = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH)
        val height = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT)
        val layout = when {
            width < 120 || height < 120 -> R.layout.schedule_widget_1x1
            height < 120 -> R.layout.schedule_widget_2x1
            width < 180 -> R.layout.schedule_widget_2x2
            else -> R.layout.schedule_widget_3x2
        }
        val preferences = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val status = preferences.getString("flutter.widget_status", null)
            ?: "Світлопата"
        val nextChange = preferences.getString("flutter.widget_next_change", null)
            ?: "Відкрийте застосунок"
        val detail = preferences.getString("flutter.widget_detail", null)
            ?: "Щоб оновити графік"
        val updated = preferences.getString("flutter.widget_updated", null)
        val timeline = preferences.getString("flutter.widget_timeline", null).orEmpty()

        val views = RemoteViews(context.packageName, layout)
        views.setTextViewText(R.id.widget_status, status)
        views.setTextViewText(R.id.widget_next_change, nextChange)
        views.setTextViewText(R.id.widget_detail, detail)
        views.setTextViewText(
            R.id.widget_updated,
            if (updated.isNullOrBlank()) "Ще не оновлено" else "Оновлено $updated"
        )
        if (layout != R.layout.schedule_widget_1x1) {
            views.setImageViewBitmap(R.id.widget_timeline, timelineBitmap(timeline))
        }

        val launchIntent = context.packageManager
            .getLaunchIntentForPackage(context.packageName)
            ?.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        if (launchIntent != null) {
            val openPendingIntent = PendingIntent.getActivity(
                context,
                appWidgetId,
                launchIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            views.setOnClickPendingIntent(R.id.widget_root, openPendingIntent)
        }

        val refreshIntent = Intent(context, ScheduleWidgetProvider::class.java).apply {
            action = ACTION_REFRESH
        }
        val refreshPendingIntent = PendingIntent.getBroadcast(
            context,
            appWidgetId + 1000,
            refreshIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        views.setOnClickPendingIntent(R.id.widget_refresh, refreshPendingIntent)
        manager.updateAppWidget(appWidgetId, views)
    }

    private fun timelineBitmap(value: String): Bitmap {
        val bitmap = Bitmap.createBitmap(720, 48, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        val trackTop = 14f
        val trackHeight = 20f
        canvas.drawRoundRect(
            0f,
            trackTop,
            bitmap.width.toFloat(),
            trackTop + trackHeight,
            10f,
            10f,
            Paint().apply {
                color = Color.parseColor("#69D7A5")
                isAntiAlias = true
            }
        )
        val offPaint = Paint().apply {
            color = Color.parseColor("#FF7B7B")
            isAntiAlias = true
        }
        val boundaryPaint = Paint().apply {
            color = Color.WHITE
            strokeWidth = 3f
        }
        value.split(',').forEach { item ->
            val parts = item.split(':')
            if (parts.size != 2) {
                return@forEach
            }
            val start = parts[0].toIntOrNull() ?: return@forEach
            val end = parts[1].toIntOrNull() ?: return@forEach
            val startX = bitmap.width * start / 1440f
            val endX = bitmap.width * end / 1440f
            canvas.drawRect(startX, trackTop, endX, trackTop + trackHeight, offPaint)
            if (start > 0) {
                canvas.drawLine(startX, trackTop - 4, startX, trackTop + trackHeight + 4, boundaryPaint)
            }
            if (end < 1440) {
                canvas.drawLine(endX, trackTop - 4, endX, trackTop + trackHeight + 4, boundaryPaint)
            }
        }
        return bitmap
    }

    private fun refresh(context: Context) {
        val preferences = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val savedLocations = preferences.getString("flutter.saved_locations_v1", null)
            ?: return
        val locations = JSONArray(savedLocations)
        var subqueue: String? = null
        for (index in 0 until locations.length()) {
            val location = locations.optJSONObject(index) ?: continue
            if (location.optBoolean("isPrimary")) {
                subqueue = location.optString("subqueue")
                break
            }
        }
        if (subqueue.isNullOrBlank() || subqueue == "0") {
            return
        }

        val dateFormatter = SimpleDateFormat("yyyy-MM-dd", Locale.US).apply {
            timeZone = java.util.TimeZone.getTimeZone("Europe/Kyiv")
        }
        val date = dateFormatter.format(java.util.Date())
        val baseUrl = preferences.getString("flutter.widget_base_url", null)
            ?: DEFAULT_BASE_URL
        val url = URL(
            "$baseUrl/api/v1/schedule?subqueue=$subqueue&date=$date&includeImage=false"
        )
        val connection = url.openConnection() as HttpURLConnection
        try {
            connection.connectTimeout = 12_000
            connection.readTimeout = 20_000
            connection.requestMethod = "GET"
            connection.setRequestProperty("Accept", "application/json")
            if (connection.responseCode !in 200..299) {
                return
            }
            val json = JSONObject(connection.inputStream.bufferedReader().use { it.readText() })
            val intervals = json.optJSONArray("intervals") ?: JSONArray()
            val timeline = buildString {
                for (index in 0 until intervals.length()) {
                    val interval = intervals.optJSONObject(index) ?: continue
                    if (isNotEmpty()) {
                        append(',')
                    }
                    append(interval.optInt("startMinute"))
                    append(':')
                    append(interval.optInt("endMinute"))
                }
            }
            val statusCode = json.optString("statusCode")
            val status = when (statusCode) {
                "on" -> "Світло є"
                "off" -> "Світла немає"
                "unpublished" -> "Графік не опубліковано"
                else -> "Статус невідомий"
            }
            val next = json.optJSONObject("nextChange")
            val nextChange = if (next == null) {
                "Наступної зміни немає"
            } else {
                "Зміна о ${next.optString("time")}"
            }
            val fetchedAt = json.optString("fetchedAt")
            val editor = preferences.edit()
            editor.putString("flutter.widget_status", status)
            editor.putString("flutter.widget_next_change", nextChange)
            editor.putString("flutter.widget_detail", "Підчерга $subqueue")
            editor.putString("flutter.widget_timeline", timeline)
            editor.putString("flutter.widget_updated", fetchedAt.take(16).replace('T', ' '))
            editor.putString("schedule:$subqueue:$date", json.toString())
            editor.apply()
        } finally {
            connection.disconnect()
        }
    }
}
