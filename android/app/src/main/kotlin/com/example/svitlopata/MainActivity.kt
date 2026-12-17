package com.example.svitlopata

import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Intent
import android.net.Uri
import android.provider.Settings
import java.io.File
import java.security.MessageDigest
import androidx.core.content.FileProvider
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
            "svitlopata/update"
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "appVersion" -> result.success(
                    packageManager.getPackageInfo(packageName, 0).versionName
                )
                "cacheDir" -> result.success(cacheDir.absolutePath)
                "install" -> {
                    val file = File(call.argument<String>("path")!!)
                    val expected = call.argument<String>("sha256")
                    if (expected != null && sha256(file) != expected.lowercase()) {
                        file.delete()
                        result.error("BAD_FILE", "Файл оновлення пошкоджений, спробуйте ще раз.", null)
                        return@setMethodCallHandler
                    }
                    val uri = FileProvider.getUriForFile(this, "$packageName.update", file)
                    startActivity(
                        Intent(Intent.ACTION_VIEW)
                            .setDataAndType(uri, "application/vnd.android.package-archive")
                            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
                    )
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "svitlopata/widget"
        ).setMethodCallHandler { call, result ->
            if (call.method == "update") {
                // Data is already in SharedPreferences (saveWidgetData in Dart).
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

    private fun sha256(file: File): String {
        val digest = MessageDigest.getInstance("SHA-256")
        file.inputStream().use { input ->
            val buffer = ByteArray(64 * 1024)
            while (true) {
                val read = input.read(buffer)
                if (read < 0) break
                digest.update(buffer, 0, read)
            }
        }
        return digest.digest().joinToString("") { "%02x".format(it) }
    }
}
