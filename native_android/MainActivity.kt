package com.aktarya.flutter_ar_test

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.provider.MediaStore
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream

class MainActivity : FlutterActivity() {
    companion object {
        const val CHANNEL = "com.aktarya.komutpaneli/native"
        const val RESULT_CHANNEL_ID = "komut_paneli_results"
        const val EXTRA_COMMAND_ID = "extra_command_id"
        private const val REQ_NOTIF_PERM = 2001
    }

    private var methodChannel: MethodChannel? = null
    private var pendingCommandId: String? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        extractCommandIdFromIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val cmdId = extractCommandIdFromIntent(intent)
        if (cmdId != null) {
            methodChannel?.invokeMethod("onNotificationTap", cmdId)
        }
    }

    private fun extractCommandIdFromIntent(intent: Intent?): String? {
        val cmdId = intent?.getStringExtra(EXTRA_COMMAND_ID)
        if (!cmdId.isNullOrEmpty()) {
            pendingCommandId = cmdId
            intent.removeExtra(EXTRA_COMMAND_ID)
            return cmdId
        }
        return null
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        ensureResultChannel()

        methodChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
        methodChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "getInitialCommandId" -> {
                    val id = pendingCommandId
                    pendingCommandId = null
                    result.success(id)
                }
                "requestNotificationPermission" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        if (checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), REQ_NOTIF_PERM)
                        }
                    }
                    result.success(true)
                }
                "startForegroundService" -> {
                    val title = call.argument<String>("title") ?: "Komut Paneli"
                    val text = call.argument<String>("text") ?: "Calisiyor..."
                    val svcIntent = Intent(this, CommandForegroundService::class.java).apply {
                        action = CommandForegroundService.ACTION_START
                        putExtra(CommandForegroundService.EXTRA_TITLE, title)
                        putExtra(CommandForegroundService.EXTRA_TEXT, text)
                    }
                    try {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            startForegroundService(svcIntent)
                        } else {
                            startService(svcIntent)
                        }
                        result.success(true)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                }
                "updateForegroundService" -> {
                    val title = call.argument<String>("title") ?: "Komut Paneli"
                    val text = call.argument<String>("text") ?: "Calisiyor..."
                    val svcIntent = Intent(this, CommandForegroundService::class.java).apply {
                        action = CommandForegroundService.ACTION_UPDATE
                        putExtra(CommandForegroundService.EXTRA_TITLE, title)
                        putExtra(CommandForegroundService.EXTRA_TEXT, text)
                    }
                    try {
                        startService(svcIntent)
                        result.success(true)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                }
                "stopForegroundService" -> {
                    val svcIntent = Intent(this, CommandForegroundService::class.java).apply {
                        action = CommandForegroundService.ACTION_STOP
                    }
                    try {
                        startService(svcIntent)
                    } catch (_: Exception) {}
                    result.success(true)
                }
                "showResultNotification" -> {
                    val commandId = call.argument<String>("commandId") ?: ""
                    val title = call.argument<String>("title") ?: "Komut Sonucu"
                    val body = call.argument<String>("body") ?: ""
                    showResultNotification(commandId, title, body)
                    result.success(true)
                }
                "saveToDownloads" -> {
                    val sourcePath = call.argument<String>("sourcePath") ?: ""
                    val fileName = call.argument<String>("fileName") ?: "dosya"
                    val openAfter = call.argument<Boolean>("openAfter") ?: false
                    try {
                        val savedInfo = saveFileToDownloads(sourcePath, fileName, openAfter)
                        result.success(savedInfo)
                    } catch (e: Exception) {
                        result.error("SAVE_ERR", e.message, null)
                    }
                }
                "openUrl" -> {
                    val url = call.argument<String>("url") ?: ""
                    try {
                        val i = Intent(Intent.ACTION_VIEW, Uri.parse(url)).apply {
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(i)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("URL_ERR", e.message, null)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun ensureResultChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            val ch = NotificationChannel(
                RESULT_CHANNEL_ID,
                "Komut Sonuclari ve Uyarilar",
                NotificationManager.IMPORTANCE_HIGH
            )
            ch.description = "Komut tamamlandiginda veya onemli bulgu olustugunda gonderilen bildirimler."
            nm.createNotificationChannel(ch)
        }
    }

    private fun showResultNotification(commandId: String, title: String, body: String) {
        val openIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            putExtra(EXTRA_COMMAND_ID, commandId)
        }
        val reqCode = (System.currentTimeMillis() % 100000).toInt()
        val piFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT
        }
        val pending = PendingIntent.getActivity(this, reqCode, openIntent, piFlags)

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, RESULT_CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }

        val notif = builder
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setSmallIcon(android.R.drawable.stat_notify_more)
            .setAutoCancel(true)
            .setContentIntent(pending)
            .build()

        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        nm.notify(reqCode + 2000, notif)
    }

    private fun guessMime(fileName: String): String {
        val lower = fileName.lowercase()
        return when {
            lower.endsWith(".pdf") -> "application/pdf"
            lower.endsWith(".png") -> "image/png"
            lower.endsWith(".jpg") || lower.endsWith(".jpeg") -> "image/jpeg"
            lower.endsWith(".webp") -> "image/webp"
            lower.endsWith(".gif") -> "image/gif"
            lower.endsWith(".apk") -> "application/vnd.android.package-archive"
            lower.endsWith(".csv") -> "text/csv"
            lower.endsWith(".json") -> "application/json"
            lower.endsWith(".txt") || lower.endsWith(".log") -> "text/plain"
            lower.endsWith(".zip") -> "application/zip"
            else -> "application/octet-stream"
        }
    }

    private fun saveFileToDownloads(sourcePath: String, fileName: String, openAfter: Boolean): String {
        val srcFile = File(sourcePath)
        if (!srcFile.exists()) throw Exception("Kaynak dosya bulunamadi")
        val mime = guessMime(fileName)

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val values = ContentValues().apply {
                put(MediaStore.Downloads.DISPLAY_NAME, fileName)
                put(MediaStore.Downloads.MIME_TYPE, mime)
                put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS + "/KomutPaneli")
                put(MediaStore.Downloads.IS_PENDING, 1)
            }
            val resolver = contentResolver
            val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                ?: throw Exception("Downloads kaydi olusturulamadi")

            resolver.openOutputStream(uri)?.use { out ->
                FileInputStream(srcFile).use { input ->
                    input.copyTo(out)
                }
            }
            values.clear()
            values.put(MediaStore.Downloads.IS_PENDING, 0)
            resolver.update(uri, values, null, null)

            if (openAfter) {
                try {
                    val viewIntent = Intent(Intent.ACTION_VIEW).apply {
                        setDataAndType(uri, mime)
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                    startActivity(viewIntent)
                } catch (_: Exception) {}
            }
            return "Indirilenler/KomutPaneli/$fileName"
        } else {
            val dlDir = File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS), "KomutPaneli")
            if (!dlDir.exists()) dlDir.mkdirs()
            val outFile = File(dlDir, fileName)
            FileInputStream(srcFile).use { input ->
                FileOutputStream(outFile).use { out ->
                    input.copyTo(out)
                }
            }
            return outFile.absolutePath
        }
    }
}
