package com.aktarya.flutter_ar_test

import android.Manifest
import android.app.Activity
import android.content.ContentValues
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.provider.MediaStore
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream

class MainActivity : FlutterActivity() {
    companion object {
        const val CHANNEL = "com.aktarya.komutpaneli/native"
        const val EXTRA_COMMAND_ID = "extra_command_id"
        private const val REQ_NOTIF_PERM = 2001
        private const val REQ_PICK_FILES = 2002
    }

    private var methodChannel: MethodChannel? = null
    private var pendingCommandId: String? = null
    private var pendingFilePickerResult: MethodChannel.Result? = null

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

    override fun onDestroy() {
        TaskRuntimeStore.stateListener = null
        TaskRuntimeStore.outputListener = null
        super.onDestroy()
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

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQ_PICK_FILES) {
            val res = pendingFilePickerResult
            pendingFilePickerResult = null
            if (res == null) return

            if (resultCode != Activity.RESULT_OK || data == null) {
                res.success(emptyList<Map<String, Any>>())
                return
            }

            val uris = mutableListOf<Uri>()
            val clip = data.clipData
            if (clip != null) {
                for (i in 0 until clip.itemCount) {
                    clip.getItemAt(i)?.uri?.let { uris.add(it) }
                }
            } else {
                data.data?.let { uris.add(it) }
            }

            val pickedList = mutableListOf<Map<String, Any>>()
            val cacheDir = File(cacheDir, "picked_inputs")
            if (!cacheDir.exists()) cacheDir.mkdirs()

            for (uri in uris) {
                try {
                    val fileName = queryFileName(uri) ?: "dosya_${System.currentTimeMillis()}"
                    val safeName = fileName.replace(Regex("[^a-zA-Z0-9._-]"), "_")
                    val outFile = File(cacheDir, "${System.currentTimeMillis()}_$safeName")
                    contentResolver.openInputStream(uri)?.use { input ->
                        FileOutputStream(outFile).use { output ->
                            input.copyTo(output)
                        }
                    }
                    pickedList.add(
                        mapOf(
                            "fileName" to fileName,
                            "localPath" to outFile.absolutePath,
                            "sizeBytes" to outFile.length().toInt()
                        )
                    )
                } catch (_: Exception) {}
            }
            res.success(pickedList)
        }
    }

    private fun queryFileName(uri: Uri): String? {
        contentResolver.query(uri, null, null, null, null)?.use { cursor ->
            val idx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
            if (idx >= 0 && cursor.moveToFirst()) {
                return cursor.getString(idx)
            }
        }
        return uri.lastPathSegment?.substringAfterLast('/')
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        methodChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)

        TaskRuntimeStore.stateListener = { cmdId, stateMap ->
            try {
                methodChannel?.invokeMethod(
                    "onTaskStateChanged",
                    mapOf("commandId" to cmdId, "state" to stateMap)
                )
            } catch (_: Exception) {}
        }

        TaskRuntimeStore.outputListener = { cmdId ->
            try {
                methodChannel?.invokeMethod("onTaskOutputSaved", cmdId)
            } catch (_: Exception) {}
        }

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
                "syncScheduleAlarm" -> {
                    val cmdJsonStr = call.argument<String>("commandJson") ?: ""
                    try {
                        if (cmdJsonStr.isNotEmpty()) {
                            AlarmReceiver.scheduleForCommand(this, JSONObject(cmdJsonStr))
                        }
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("ALARM_ERR", e.message, null)
                    }
                }
                "cancelScheduleAlarm" -> {
                    val cmdId = call.argument<String>("commandId") ?: ""
                    if (cmdId.isNotEmpty()) {
                        AlarmReceiver.cancelForCommand(this, cmdId)
                    }
                    result.success(true)
                }
                "pickFiles" -> {
                    if (pendingFilePickerResult != null) {
                        result.error("BUSY", "Dosya secici zaten acik", null)
                        return@setMethodCallHandler
                    }
                    pendingFilePickerResult = result
                    val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = "*/*"
                        putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
                    }
                    startActivityForResult(intent, REQ_PICK_FILES)
                }
                "startNativeTask" -> {
                    val cmdJson = call.argument<String>("commandJson") ?: ""
                    val profJson = call.argument<String>("profileJson") ?: ""
                    val inputText = call.argument<String>("inputText") ?: ""
                    val inputFilesJson = call.argument<String>("inputFilesJson") ?: "[]"
                    val sessionId = call.argument<String>("sessionId") ?: ""
                    val actionValue = call.argument<String>("actionValue") ?: ""
                    val svcIntent = Intent(this, CommandForegroundService::class.java).apply {
                        action = CommandForegroundService.ACTION_START_TASK
                        putExtra(CommandForegroundService.EXTRA_COMMAND_JSON, cmdJson)
                        putExtra(CommandForegroundService.EXTRA_PROFILE_JSON, profJson)
                        putExtra(CommandForegroundService.EXTRA_INPUT_TEXT, inputText)
                        putExtra(CommandForegroundService.EXTRA_INPUT_FILES_JSON, inputFilesJson)
                        putExtra(CommandForegroundService.EXTRA_SESSION_ID, sessionId)
                        putExtra(CommandForegroundService.EXTRA_ACTION_VALUE, actionValue)
                    }
                    try {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            startForegroundService(svcIntent)
                        } else {
                            startService(svcIntent)
                        }
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("SVC_ERR", e.message, null)
                    }
                }
                "stopNativeTask" -> {
                    val cmdId = call.argument<String>("commandId") ?: ""
                    val svcIntent = Intent(this, CommandForegroundService::class.java).apply {
                        action = CommandForegroundService.ACTION_STOP_TASK
                        putExtra(CommandForegroundService.EXTRA_COMMAND_ID, cmdId)
                    }
                    try {
                        startService(svcIntent)
                    } catch (_: Exception) {}
                    result.success(true)
                }
                "getActiveStates" -> {
                    result.success(TaskRuntimeStore.allStatesMap())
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
