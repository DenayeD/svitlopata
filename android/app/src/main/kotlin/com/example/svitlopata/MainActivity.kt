package com.example.svitlopata

import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "svitlopata/settings"
        ).setMethodCallHandler { call, result ->
            if (call.method == "openNotificationSettings") {
                val intent = Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
                    putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                startActivity(intent)
                result.success(true)
            } else if (call.method == "openAppSettings") {
                val intent = Intent(
                    Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                    Uri.parse("package:$packageName")
                ).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                startActivity(intent)
                result.success(true)
            } else {
                result.notImplemented()
            }
        }
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "svitlopata/widget"
        ).setMethodCallHandler { call, result ->
            if (call.method == "update") {
                val arguments = call.arguments as? Map<*, *>
                val preferences = getSharedPreferences(
                    "FlutterSharedPreferences",
                    Context.MODE_PRIVATE
                )
                val editor = preferences.edit()
                editor.putString("flutter.widget_status", arguments?.get("status") as? String ?: "")
                editor.putString("flutter.widget_next_change", arguments?.get("nextChange") as? String ?: "")
                editor.putString("flutter.widget_detail", arguments?.get("detail") as? String ?: "")
                editor.putString("flutter.widget_updated", arguments?.get("updated") as? String ?: "")
                editor.putString("flutter.widget_timeline", arguments?.get("timeline") as? String ?: "")
                editor.apply()

                val manager = AppWidgetManager.getInstance(this)
                val component = ComponentName(this, ScheduleWidgetProvider::class.java)
                val ids = manager.getAppWidgetIds(component)
                val updateIntent = Intent(
                    AppWidgetManager.ACTION_APPWIDGET_UPDATE
                ).apply {
                    putExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS, ids)
                    setComponent(component)
                }
                sendBroadcast(updateIntent)
                result.success(true)
            } else {
                result.notImplemented()
            }
        }
    }
}
