package com.aktarya.flutter_ar_test

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import java.io.IOException
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import org.json.JSONArray
import org.json.JSONObject
import java.io.BufferedInputStream
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.text.SimpleDateFormat
import java.time.Instant
import java.util.Date
import java.util.Locale
import java.util.concurrent.Executors
import java.util.zip.ZipInputStream

class CommandForegroundService : Service() {
    companion object {
        const val CHANNEL_ID = "komut_paneli_bg_channel"
        const val RESULT_CHANNEL_ID = "komut_paneli_results"
        const val NOTIF_ID = 1001
        const val ACTION_START_TASK = "ACTION_START_TASK"
        const val ACTION_STOP_TASK = "ACTION_STOP_TASK"
        const val ACTION_STOP_ALL = "ACTION_STOP_ALL"
        const val EXTRA_COMMAND_JSON = "EXTRA_COMMAND_JSON"
        const val EXTRA_PROFILE_JSON = "EXTRA_PROFILE_JSON"
        const val EXTRA_INPUT_TEXT = "EXTRA_INPUT_TEXT"
        const val EXTRA_INPUT_FILES_JSON = "EXTRA_INPUT_FILES_JSON"
        const val EXTRA_SESSION_ID = "EXTRA_SESSION_ID"
        const val EXTRA_ACTION_VALUE = "EXTRA_ACTION_VALUE"
        const val EXTRA_COMMAND_ID = "EXTRA_COMMAND_ID"
    }

    private val executor = Executors.newCachedThreadPool()
    private var wakeLock: PowerManager.WakeLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        ensureChannels()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent == null || intent.action == null) {
            if (TaskRuntimeStore.activeCount() == 0) {
                releaseWakeLock()
                stopSelf()
            }
            return START_NOT_STICKY
        }
        ensureChannels()
        when (intent.action) {
            ACTION_START_TASK -> {
                val cmdStr = intent.getStringExtra(EXTRA_COMMAND_JSON) ?: return START_NOT_STICKY
                val profStr = intent.getStringExtra(EXTRA_PROFILE_JSON) ?: return START_NOT_STICKY
                val inputText = intent.getStringExtra(EXTRA_INPUT_TEXT) ?: ""
                val inputFilesStr = intent.getStringExtra(EXTRA_INPUT_FILES_JSON) ?: "[]"
                val sessionId = intent.getStringExtra(EXTRA_SESSION_ID) ?: ""
                val actionValue = intent.getStringExtra(EXTRA_ACTION_VALUE) ?: ""
                val cmdJson = JSONObject(cmdStr)
                val profJson = JSONObject(profStr)
                val inputFiles = try { JSONArray(inputFilesStr) } catch (_: Exception) { JSONArray() }
                startTaskWorker(cmdJson, profJson, inputText, inputFiles, sessionId, actionValue)
            }
            ACTION_STOP_TASK -> {
                val cmdId = intent.getStringExtra(EXTRA_COMMAND_ID) ?: return START_NOT_STICKY
                stopSingleTask(cmdId)
            }
            ACTION_STOP_ALL -> {
                stopAllTasks()
            }
        }
        return START_NOT_STICKY
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        if (TaskRuntimeStore.activeCount() == 0) {
            releaseWakeLock()
            stopForeground(STOP_FOREGROUND_REMOVE)
            stopSelf()
        }
        super.onTaskRemoved(rootIntent)
    }

    override fun onDestroy() {
        releaseWakeLock()
        super.onDestroy()
    }

    private fun isNetworkAvailable(): Boolean {
        return try {
            val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                val net = cm.activeNetwork ?: return false
                val caps = cm.getNetworkCapabilities(net) ?: return false
                caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
            } else {
                @Suppress("DEPRECATION")
                cm.activeNetworkInfo?.isConnected == true
            }
        } catch (_: Exception) {
            true
        }
    }

    private fun waitForNetwork(cmdId: String, title: String, st: TaskLiveState, reason: String = "Internet bekleniyor..."): Boolean {
        if (isNetworkAvailable()) return true
        st.statusText = reason
        TaskRuntimeStore.emitState(cmdId)
        updateForegroundOrStop("$title • Internet bekleniyor")
        while (!st.stopRequested && !isNetworkAvailable()) {
            Thread.sleep(5000)
        }
        return !st.stopRequested
    }

    private fun acquireWakeLock() {
        try {
            if (wakeLock == null) {
                val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
                wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "KomutPaneli::BgEngine")
                wakeLock?.setReferenceCounted(false)
            }
            if (wakeLock?.isHeld == false) {
                wakeLock?.acquire(6 * 60 * 60 * 1000L)
            }
        } catch (_: Exception) {}
    }

    private fun releaseWakeLock() {
        try {
            if (wakeLock?.isHeld == true) wakeLock?.release()
        } catch (_: Exception) {}
    }

    private fun startForegroundWithText(detail: String) {
        val count = TaskRuntimeStore.activeCount().coerceAtLeast(1)
        val title = if (count == 1) "Komut Paneli • 1 aktif gorev" else "Komut Paneli • $count aktif gorev"
        val notif = buildForegroundNotification(title, detail)
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(NOTIF_ID, notif, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
            } else {
                startForeground(NOTIF_ID, notif)
            }
        } catch (_: Exception) {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            nm.notify(NOTIF_ID, notif)
        }
    }

    private fun updateForegroundOrStop(detail: String) {
        val count = TaskRuntimeStore.activeCount()
        if (count > 0) {
            val title = if (count == 1) "Komut Paneli • 1 aktif gorev" else "Komut Paneli • $count aktif gorev"
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            nm.notify(NOTIF_ID, buildForegroundNotification(title, detail))
        } else {
            releaseWakeLock()
            stopForeground(STOP_FOREGROUND_REMOVE)
            stopSelf()
        }
    }

    private fun startTaskWorker(
        cmd: JSONObject,
        prof: JSONObject,
        inputText: String,
        inputFiles: JSONArray,
        sessionId: String,
        actionValue: String
    ) {
        val cmdId = cmd.getString("id")
        val existing = TaskRuntimeStore.states[cmdId]
        if (existing != null && existing.isRunning) return

        val title = cmd.optString("title", "Komut")
        val mode = cmd.optString("mode", "oneShot")
        val isContinuation = sessionId.isNotEmpty()
        val isCyclic = !isContinuation && (mode == "cyclic" || mode == "cyclicInput" || mode == "complexCyclic")
        val protocolMode = if (isCyclic) "cyclic" else "once"
        val notifPolicy = cmd.optString("cyclicNotificationPolicy", "everyCycle")
        val intervalSec = cmd.optInt("cycleIntervalSeconds", 15).coerceIn(5, 3600)
        val workflowFile = cmd.optString("workflowFile", "")

        val owner = prof.optString("owner", "").trim()
        val repo = prof.optString("repo", "").trim()
        val branch = prof.optString("branch", "main").trim().ifEmpty { "main" }
        val token = prof.optString("token", "").trim()

        val st = TaskLiveState(
            isRunning = true,
            cyclicActive = isCyclic,
            stopRequested = false,
            activeRunId = null,
            progress = 0.05,
            statusText = if (isContinuation) "Sonraki asama baslatiliyor..." else "GitHub deposuna emir gonderiliyor...",
            cycleCount = 0,
            commandTitle = title,
            owner = owner,
            repo = repo,
            token = token
        )
        TaskRuntimeStore.states[cmdId] = st
        TaskRuntimeStore.emitState(cmdId)

        acquireWakeLock()
        startForegroundWithText("$title baslatiliyor...")

        executor.execute {
            try {
                if (isCyclic) {
                    while (!st.stopRequested) {
                        st.cycleCount++
                        runSingleCycle(
                            cmdId, title, workflowFile, protocolMode, isCyclic, notifPolicy,
                            owner, repo, branch, token, inputText, inputFiles, "", "", st.cycleCount, st
                        )
                        if (st.stopRequested) break

                        for (rem in intervalSec downTo 1) {
                            if (st.stopRequested) break
                            st.progress = 0.0
                            st.statusText = "Tur #${st.cycleCount} bitti • Sonraki tur: ${rem}s"
                            TaskRuntimeStore.emitState(cmdId)
                            if (rem == intervalSec || rem % 10 == 0) {
                                updateForegroundOrStop("$title • Tur #${st.cycleCount} (${rem}s)")
                            }
                            Thread.sleep(1000)
                        }
                    }
                } else {
                    runSingleCycle(
                        cmdId, title, workflowFile, protocolMode, false, notifPolicy,
                        owner, repo, branch, token, inputText, inputFiles, sessionId, actionValue, 1, st
                    )
                }
            } catch (_: InterruptedException) {
            } finally {
                st.isRunning = false
                st.cyclicActive = false
                st.activeRunId = null
                if (st.stopRequested) {
                    st.statusText = "Durduruldu."
                }
                TaskRuntimeStore.emitState(cmdId)
                updateForegroundOrStop("$title tamamlandi")
            }
        }
    }

    private fun stopSingleTask(cmdId: String) {
        val st = TaskRuntimeStore.states[cmdId] ?: return
        st.stopRequested = true
        st.statusText = "Durduruluyor ve aktif is iptal ediliyor..."
        TaskRuntimeStore.emitState(cmdId)

        val runId = st.activeRunId
        val owner = st.owner
        val repo = st.repo
        val token = st.token
        if (runId != null && owner.isNotEmpty() && repo.isNotEmpty() && token.isNotEmpty()) {
            executor.execute {
                try {
                    ghPost("https://api.github.com/repos/$owner/$repo/actions/runs/$runId/cancel", token, null)
                } catch (_: Exception) {}
            }
        }
        st.isRunning = false
        st.cyclicActive = false
        st.activeRunId = null
        st.statusText = "Durduruldu."
        TaskRuntimeStore.emitState(cmdId)
        updateForegroundOrStop("${st.commandTitle} durduruldu")
    }

    private fun stopAllTasks() {
        val ids = TaskRuntimeStore.states.keys.toList()
        for (id in ids) stopSingleTask(id)
        releaseWakeLock()
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    private fun uploadInputFilesToInbox(
        base: String,
        branch: String,
        token: String,
        inputFiles: JSONArray,
        cmdId: String,
        st: TaskLiveState
    ): String {
        if (inputFiles.length() == 0) return ""
        st.progress = 0.06
        st.statusText = "${inputFiles.length()} girdi dosyasi yukleniyor..."
        TaskRuntimeStore.emitState(cmdId)

        // Ensure _cmd_inbox release exists
        var uploadBaseUrl = ""
        val (rCode, rBody) = ghGet("$base/releases/tags/_cmd_inbox", token)
        if (rCode == 200) {
            uploadBaseUrl = JSONObject(rBody).getString("upload_url").substringBefore("{")
        } else {
            val createBody = JSONObject().apply {
                put("tag_name", "_cmd_inbox")
                put("target_commitish", branch)
                put("name", "Komut Paneli Gecici Girdi Kutusu")
                put("body", "Uygulamadan gonderilen gecici dosya girdileri.")
                put("draft", false)
                put("prerelease", true)
            }
            val (cCode, cBody) = ghPostWithBody("$base/releases", token, createBody.toString())
            if (cCode != 201 && cCode != 200) {
                throw Exception("Gecici girdi kutusu (_cmd_inbox) olusturulamadi (HTTP $cCode)")
            }
            uploadBaseUrl = JSONObject(cBody).getString("upload_url").substringBefore("{")
        }

        val uploadedArr = JSONArray()
        for (i in 0 until inputFiles.length()) {
            val item = inputFiles.getJSONObject(i)
            val localPath = item.getString("localPath")
            val origName = item.optString("fileName", "file_$i")
            val file = File(localPath)
            if (!file.exists()) continue

            val safeName = origName.replace(Regex("[^a-zA-Z0-9._-]"), "_")
            val assetName = "in_${System.currentTimeMillis()}_${i}_$safeName"
            val encName = URLEncoder.encode(assetName, "UTF-8")
            val upUrl = "$uploadBaseUrl?name=$encName"

            val conn = (URL(upUrl).openConnection() as HttpURLConnection).apply {
                requestMethod = "POST"
                doOutput = true
                connectTimeout = 20000
                readTimeout = 60000
                setRequestProperty("Authorization", "Bearer $token")
                setRequestProperty("Accept", "application/vnd.github+json")
                setRequestProperty("Content-Type", "application/octet-stream")
                setRequestProperty("Content-Length", file.length().toString())
            }
            try {
                FileInputStream(file).use { input ->
                    conn.outputStream.use { output -> input.copyTo(output) }
                }
                val code = conn.responseCode
                val respStr = (if (code in 200..299) conn.inputStream else conn.errorStream)
                    ?.bufferedReader()?.use { it.readText() } ?: ""
                if (code != 201 && code != 200) {
                    throw Exception("Dosya yuklenemedi ($origName, HTTP $code)")
                }
                val assetJson = JSONObject(respStr)
                uploadedArr.put(JSONObject().apply {
                    put("name", origName)
                    put("asset_name", assetName)
                    put("asset_id", assetJson.getLong("id"))
                    put("url", assetJson.getString("browser_download_url"))
                })
            } finally {
                conn.disconnect()
            }
        }
        return uploadedArr.toString()
    }

    private fun runSingleCycle(
        cmdId: String,
        title: String,
        workflowFile: String,
        protocolMode: String,
        isCyclic: Boolean,
        notifPolicy: String,
        owner: String,
        repo: String,
        branch: String,
        token: String,
        inputText: String,
        inputFiles: JSONArray,
        sessionId: String,
        actionValue: String,
        cycleNum: Int,
        st: TaskLiveState
    ) {
        val base = "https://api.github.com/repos/$owner/$repo"
        try {
            if (!waitForNetwork(cmdId, title, st, "Internet bekleniyor (emir hazir)...")) return
            val uploadedFilesJson = uploadInputFilesToInbox(base, branch, token, inputFiles, cmdId, st)

            val startedMs = System.currentTimeMillis()
            val runTag = "${cmdId}_$startedMs"

            st.progress = 0.08
            st.statusText = if (isCyclic) "Tur #$cycleNum: Emir iletiliyor..." else "Emir iletiliyor..."
            TaskRuntimeStore.emitState(cmdId)
            updateForegroundOrStop("$title (%8)")

            val inputsObj = JSONObject().apply {
                put("user_input", inputText)
                put("mode", protocolMode)
                put("run_tag", runTag)
                if (uploadedFilesJson.isNotEmpty()) {
                    put("input_files_json", uploadedFilesJson)
                }
                if (sessionId.isNotEmpty()) {
                    put("session_id", sessionId)
                    put("action_value", actionValue)
                }
            }
            val dispatchBody = JSONObject().apply {
                put("ref", branch)
                put("inputs", inputsObj)
            }
            val dispCode = ghPost("$base/actions/workflows/$workflowFile/dispatches", token, dispatchBody.toString())
            if (dispCode != 204 && dispCode != 200) {
                throw Exception("Emir gonderilemedi (HTTP $dispCode)")
            }

            var runId: Long? = null
            for (i in 0 until 15) {
                if (st.stopRequested) return
                Thread.sleep(2000)
                runId = findRecentRunId(base, workflowFile, token, startedMs)
                if (runId != null) break
            }
            if (st.stopRequested) return
            if (runId == null) {
                throw Exception("GitHub Actions calistirmasi baslatilamadi (zaman asimi).")
            }
            st.activeRunId = runId

            var conclusion: String? = null
            for (i in 0 until 240) {
                if (st.stopRequested) return
                try {
                    val (status, concl, prog, stepName) = getRunProgress(base, runId, token)
                    conclusion = concl
                    st.progress = prog
                    st.statusText = if (isCyclic) "Tur #$cycleNum • $stepName" else stepName
                    TaskRuntimeStore.emitState(cmdId)
                    val pct = (prog * 100).toInt()
                    updateForegroundOrStop("$title (%$pct)")
                    if (status == "completed") break
                } catch (netErr: IOException) {
                    if (!waitForNetwork(cmdId, title, st, "Baglanti koptu, internet bekleniyor (cikti GitHub'da guvende)...")) return
                    Thread.sleep(3000)
                    continue
                }
                Thread.sleep(3000)
            }
            if (st.stopRequested) return

            st.progress = 0.96
            st.statusText = "Cikti ve dosyalar indiriliyor..."
            TaskRuntimeStore.emitState(cmdId)

            var fetchedEntry: JSONObject? = null
            for (retry in 0 until 60) {
                if (st.stopRequested) return
                try {
                    fetchedEntry = fetchResultArtifact(base, runId, token, cycleNum, conclusion)
                    break
                } catch (netErr: IOException) {
                    if (!waitForNetwork(cmdId, title, st, "Cikti indirmek icin internet bekleniyor...")) return
                    Thread.sleep(4000)
                }
            }
            var entryObj: JSONObject = fetchedEntry ?: throw Exception("Cikti indirilemedi (ag zaman asimi)")
            saveOutputEntryToPrefs(cmdId, entryObj)
            TaskRuntimeStore.emitOutputSaved(cmdId)

            // Async Wake (Kapan-Uyan): if status == "pending" with callback_tag, poll _cmd_inbox for callback_<tag>.zip
            val cbTag = entryObj.optString("callbackTag", "")
            if (entryObj.optString("status") == "pending" && cbTag.isNotEmpty() && !st.stopRequested) {
                val pollSec = entryObj.optInt("pollIntervalSec", 30).coerceIn(10, 300)
                st.progress = 0.5
                st.statusText = "Dis islem bekleniyor ($cbTag)..."
                TaskRuntimeStore.emitState(cmdId)
                updateForegroundOrStop("$title • Dis islem bekleniyor")

                val expectedAsset = "callback_$cbTag.zip"
                for (attempt in 0 until 720) {
                    if (st.stopRequested) return
                    Thread.sleep(pollSec * 1000L)
                    if (st.stopRequested) return
                    val (rCode, rBody) = ghGet("$base/releases/tags/_cmd_inbox", token)
                    if (rCode == 200) {
                        val assets = JSONObject(rBody).optJSONArray("assets")
                        var foundUrl: String? = null
                        if (assets != null) {
                            for (ai in 0 until assets.length()) {
                                val a = assets.getJSONObject(ai)
                                if (a.optString("name") == expectedAsset) {
                                    foundUrl = a.getString("browser_download_url")
                                    break
                                }
                            }
                        }
                        if (foundUrl != null) {
                            st.progress = 0.95
                            st.statusText = "Dis islem sonucu indiriliyor..."
                            TaskRuntimeStore.emitState(cmdId)
                            val zBytes = downloadWithStripAuthRedirect(foundUrl, token)
                            entryObj = parseZipBytesToEntry(zBytes, "cb_${cbTag}_${System.currentTimeMillis()}", cycleNum)
                            saveOutputEntryToPrefs(cmdId, entryObj)
                            TaskRuntimeStore.emitOutputSaved(cmdId)
                            break
                        }
                    }
                }
            }

            st.progress = 1.0
            st.statusText = "Tamamlandi (${entryObj.optString("timestamp")})"
            TaskRuntimeStore.emitState(cmdId)

            val notifyFlag = entryObj.optBoolean("notifyFlag", false)
            val hasNextStep = !entryObj.isNull("nextStep")
            val shouldNotify = if (!isCyclic) {
                true
            } else {
                if (notifPolicy == "everyCycle") true else (notifyFlag || hasNextStep)
            }

            if (shouldNotify) {
                val customMsg = entryObj.optString("notifyMessage", "")
                val summary = entryObj.optString("summary", "")
                val entryTitle = entryObj.optString("title", "Sonuc")
                val body = when {
                    customMsg.isNotEmpty() -> customMsg
                    summary.isNotEmpty() -> summary
                    else -> entryTitle
                }
                val nTitle = if (hasNextStep) {
                    "$title • Onay / Secim Bekliyor"
                } else if (isCyclic) {
                    "$title (Tur #$cycleNum)"
                } else {
                    "$title • Tamamlandi"
                }
                showResultNotification(cmdId, nTitle, body)
            }
        } catch (e: Exception) {
            if (st.stopRequested) return
            val errObj = JSONObject().apply {
                put("id", "err_${System.currentTimeMillis()}")
                put("timestamp", nowShort())
                put("status", "error")
                put("title", "Calistirma Hatasi")
                put("summary", e.message ?: "Bilinmeyen hata")
                put("detailsText", "")
                put("cycleNumber", cycleNum)
                put("notifyFlag", true)
                put("notifyMessage", "")
                put("attachments", JSONArray())
                put("downloadLinks", JSONArray())
            }
            saveOutputEntryToPrefs(cmdId, errObj)
            TaskRuntimeStore.emitOutputSaved(cmdId)
            st.statusText = "Hata olustu"
            TaskRuntimeStore.emitState(cmdId)
            showResultNotification(cmdId, "$title • Hata", e.message ?: "Calistirma hatasi")
        } finally {
            st.activeRunId = null
        }
    }

    private fun findRecentRunId(base: String, workflowFile: String, token: String, startedMs: Long): Long? {
        val (code, body) = ghGet("$base/actions/workflows/$workflowFile/runs?event=workflow_dispatch&per_page=5", token)
        if (code != 200) return null
        val runs = JSONObject(body).optJSONArray("workflow_runs") ?: return null
        for (i in 0 until runs.length()) {
            val r = runs.getJSONObject(i)
            val createdStr = r.optString("created_at", "")
            val createdMs = parseIsoMs(createdStr)
            if (createdMs != null && createdMs >= startedMs - 15000L) {
                return r.getLong("id")
            }
        }
        return null
    }

    private data class ProgressTuple(val status: String, val conclusion: String?, val progress: Double, val step: String)

    private fun getRunProgress(base: String, runId: Long, token: String): ProgressTuple {
        val (code, body) = ghGet("$base/actions/runs/$runId", token)
        if (code != 200) throw Exception("Durum sorgulanamadi ($code)")
        val run = JSONObject(body)
        val status = run.optString("status", "queued")
        val conclusion = if (run.isNull("conclusion")) null else run.optString("conclusion")

        if (status == "completed") {
            val label = when (conclusion) {
                "success" -> "Tamamlandi"
                "cancelled" -> "Iptal edildi"
                else -> "Hata ile bitti ($conclusion)"
            }
            return ProgressTuple(status, conclusion, 1.0, label)
        }

        var prog = if (status == "queued") 0.08 else 0.18
        var stepName = if (status == "queued") "Sunucu sirasinda bekleniyor..." else "Baslatiliyor..."

        val (jCode, jBody) = ghGet("$base/actions/runs/$runId/jobs", token)
        if (jCode == 200) {
            val jobs = JSONObject(jBody).optJSONArray("jobs")
            if (jobs != null && jobs.length() > 0) {
                val steps = jobs.getJSONObject(0).optJSONArray("steps")
                if (steps != null && steps.length() > 0) {
                    var done = 0
                    var active: String? = null
                    for (i in 0 until steps.length()) {
                        val s = steps.getJSONObject(i)
                        val st = s.optString("status", "")
                        if (st == "completed") done++
                        else if (st == "in_progress" && active == null) active = s.optString("name", "")
                    }
                    prog = ((done + if (active != null) 0.5 else 0.0) / steps.length().toDouble()).coerceIn(0.1, 0.95)
                    stepName = active ?: "Adim $done / ${steps.length()}"
                }
            }
        }
        return ProgressTuple(status, conclusion, prog, stepName)
    }

    private fun fetchResultArtifact(
        base: String,
        runId: Long,
        token: String,
        cycleNum: Int,
        conclusion: String?
    ): JSONObject {
        val entryId = "${runId}_${System.currentTimeMillis()}"
        val now = nowShort()

        if (conclusion != "success") {
            return JSONObject().apply {
                put("id", entryId)
                put("timestamp", now)
                put("status", if (conclusion == "cancelled") "warning" else "error")
                put("title", if (conclusion == "cancelled") "Islem Durduruldu" else "Calistirma Hatasi")
                put("summary", "GitHub Actions sonucu: ${conclusion ?: "bilinmiyor"}")
                put("detailsText", "")
                put("cycleNumber", cycleNum)
                put("notifyFlag", conclusion != "cancelled")
                put("notifyMessage", "")
                put("attachments", JSONArray())
                put("downloadLinks", JSONArray())
            }
        }

        val (aCode, aBody) = ghGet("$base/actions/runs/$runId/artifacts", token)
        if (aCode != 200) {
            return basicEntry(entryId, now, "warning", "Tamamlandi", "Cikti paketi okunamadi ($aCode).", cycleNum)
        }
        val arts = JSONObject(aBody).optJSONArray("artifacts")
        if (arts == null || arts.length() == 0) {
            return basicEntry(entryId, now, "ok", "Islem Tamamlandi", "Komut basariyla calisti.", cycleNum)
        }

        var target: JSONObject? = null
        for (i in 0 until arts.length()) {
            val a = arts.getJSONObject(i)
            if (a.optString("name") == "command-result") {
                target = a
                break
            }
        }
        if (target == null) target = arts.getJSONObject(0)

        val dlUrl = target.getString("archive_download_url")
        val zipBytes = downloadWithStripAuthRedirect(dlUrl, token)

        var parsedJson: JSONObject? = null
        val attachmentsArr = JSONArray()
        val flutterDocsDir = File(applicationContext.filesDir.parentFile, "app_flutter")
        val saveDir = File(flutterDocsDir, "cmd_files/$entryId")

        ZipInputStream(ByteArrayInputStream(zipBytes)).use { zis ->
            var ze = zis.nextEntry
            while (ze != null) {
                if (!ze.isDirectory) {
                    val baseName = ze.name.substringAfterLast('/')
                    if (baseName.isNotEmpty()) {
                        val bos = ByteArrayOutputStream()
                        val buf = ByteArray(8192)
                        var len = zis.read(buf)
                        while (len > 0) {
                            bos.write(buf, 0, len)
                            len = zis.read(buf)
                        }
                        val bytes = bos.toByteArray()
                        if (baseName == "result.json" && parsedJson == null) {
                            try {
                                parsedJson = JSONObject(String(bytes, Charsets.UTF_8))
                            } catch (_: Exception) {}
                        } else {
                            if (!saveDir.exists()) saveDir.mkdirs()
                            val outFile = File(saveDir, baseName)
                            FileOutputStream(outFile).use { it.write(bytes) }
                            attachmentsArr.put(JSONObject().apply {
                                put("fileName", baseName)
                                put("localPath", outFile.absolutePath)
                                put("sizeBytes", bytes.size)
                            })
                        }
                    }
                }
                zis.closeEntry()
                ze = zis.nextEntry
            }
        }

        if (parsedJson != null) {
            val pj = parsedJson!!
            var detailsText = ""
            val detObj = pj.opt("details")
            if (detObj is JSONObject) {
                val sb = StringBuilder()
                val keys = detObj.keys()
                while (keys.hasNext()) {
                    val k = keys.next()
                    if (sb.isNotEmpty()) sb.append("\n")
                    sb.append("$k: ${detObj.opt(k)}")
                }
                detailsText = sb.toString()
            } else if (detObj is JSONArray) {
                val sb = StringBuilder()
                for (i in 0 until detObj.length()) {
                    if (sb.isNotEmpty()) sb.append("\n")
                    sb.append("• ${detObj.opt(i)}")
                }
                detailsText = sb.toString()
            } else if (detObj != null && detObj != JSONObject.NULL) {
                detailsText = detObj.toString()
            }

            val linksArr = JSONArray()
            val rawLinks = pj.optJSONArray("download_urls")
            if (rawLinks != null) {
                for (i in 0 until rawLinks.length()) {
                    val item = rawLinks.optJSONObject(i) ?: continue
                    val u = item.optString("url", "")
                    if (u.isNotEmpty()) {
                        linksArr.put(JSONObject().apply {
                            put("label", item.optString("label", "Dosyayi Indir"))
                            put("url", u)
                        })
                    }
                }
            } else {
                val singleUrl = pj.optString("download_url", "")
                if (singleUrl.isNotEmpty()) {
                    linksArr.put(JSONObject().apply {
                        put("label", "Dosyayi Indir")
                        put("url", singleUrl)
                    })
                }
            }

            val nextStepRaw = pj.optJSONObject("next_step")
            val resultObj = JSONObject().apply {
                put("id", entryId)
                put("timestamp", pj.optString("timestamp", now).ifEmpty { now })
                put("status", pj.optString("status", "ok"))
                put("title", pj.optString("title", "Sonuc"))
                put("summary", pj.optString("summary", ""))
                put("detailsText", detailsText)
                put("cycleNumber", cycleNum)
                put("notifyFlag", pj.optBoolean("notify", false))
                put("notifyMessage", pj.optString("notify_message", ""))
                put("attachments", attachmentsArr)
                put("downloadLinks", linksArr)
                if (nextStepRaw != null) {
                    put("nextStep", nextStepRaw)
                }
                val cbTag = pj.optString("callback_tag", "")
                if (cbTag.isNotEmpty()) {
                    put("callbackTag", cbTag)
                    put("pollIntervalSec", pj.optInt("poll_interval_seconds", 30))
                }
            }
            return resultObj
        }

        return JSONObject().apply {
            put("id", entryId)
            put("timestamp", now)
            put("status", "ok")
            put("title", "Dosya Ciktisi Alindi")
            put("summary", "${attachmentsArr.length()} dosya indirildi.")
            put("detailsText", "")
            put("cycleNumber", cycleNum)
            put("notifyFlag", false)
            put("notifyMessage", "")
            put("attachments", attachmentsArr)
            put("downloadLinks", JSONArray())
        }
    }

    private fun parseZipBytesToEntry(zipBytes: ByteArray, entryId: String, cycleNum: Int): JSONObject {
        val now = nowShort()
        var parsedJson: JSONObject? = null
        val attachmentsArr = JSONArray()
        val flutterDocsDir = File(applicationContext.filesDir.parentFile, "app_flutter")
        val saveDir = File(flutterDocsDir, "cmd_files/$entryId")

        ZipInputStream(ByteArrayInputStream(zipBytes)).use { zis ->
            var ze = zis.nextEntry
            while (ze != null) {
                if (!ze.isDirectory) {
                    val baseName = ze.name.substringAfterLast('/')
                    if (baseName.isNotEmpty()) {
                        val bos = ByteArrayOutputStream()
                        val buf = ByteArray(8192)
                        var len = zis.read(buf)
                        while (len > 0) {
                            bos.write(buf, 0, len)
                            len = zis.read(buf)
                        }
                        val bytes = bos.toByteArray()
                        if (baseName == "result.json" && parsedJson == null) {
                            try { parsedJson = JSONObject(String(bytes, Charsets.UTF_8)) } catch (_: Exception) {}
                        } else {
                            if (!saveDir.exists()) saveDir.mkdirs()
                            val outFile = File(saveDir, baseName)
                            FileOutputStream(outFile).use { it.write(bytes) }
                            attachmentsArr.put(JSONObject().apply {
                                put("fileName", baseName)
                                put("localPath", outFile.absolutePath)
                                put("sizeBytes", bytes.size)
                            })
                        }
                    }
                }
                zis.closeEntry()
                ze = zis.nextEntry
            }
        }
        val pj = parsedJson
        if (pj != null) {
            return JSONObject().apply {
                put("id", entryId)
                put("timestamp", pj.optString("timestamp", now).ifEmpty { now })
                put("status", pj.optString("status", "ok"))
                put("title", pj.optString("title", "Dis Islem Tamamlandi"))
                put("summary", pj.optString("summary", ""))
                put("detailsText", pj.opt("details")?.toString() ?: "")
                put("cycleNumber", cycleNum)
                put("notifyFlag", true)
                put("notifyMessage", pj.optString("notify_message", ""))
                put("attachments", attachmentsArr)
                put("downloadLinks", JSONArray())
            }
        }
        return basicEntry(entryId, now, "ok", "Dis Islem Tamamlandi", "${attachmentsArr.length()} dosya alindi.", cycleNum)
    }

    private fun basicEntry(id: String, ts: String, status: String, title: String, summary: String, cycle: Int): JSONObject {
        return JSONObject().apply {
            put("id", id)
            put("timestamp", ts)
            put("status", status)
            put("title", title)
            put("summary", summary)
            put("detailsText", "")
            put("cycleNumber", cycle)
            put("notifyFlag", false)
            put("notifyMessage", "")
            put("attachments", JSONArray())
            put("downloadLinks", JSONArray())
        }
    }

    @Synchronized
    private fun saveOutputEntryToPrefs(commandId: String, newEntry: JSONObject) {
        val prefs = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val key = "flutter.cd_outputs_v2_$commandId"
        val existingRaw = prefs.getString(key, null)
        val newArr = JSONArray()
        newArr.put(newEntry)
        if (!existingRaw.isNullOrEmpty()) {
            try {
                val oldArr = JSONArray(existingRaw)
                val maxKeep = oldArr.length().coerceAtMost(29)
                for (i in 0 until maxKeep) {
                    newArr.put(oldArr.get(i))
                }
            } catch (_: Exception) {}
        }
        prefs.edit().putString(key, newArr.toString()).apply()
    }

    private fun ghGet(urlStr: String, token: String): Pair<Int, String> {
        val conn = (URL(urlStr).openConnection() as HttpURLConnection).apply {
            requestMethod = "GET"
            connectTimeout = 15000
            readTimeout = 20000
            setRequestProperty("Authorization", "Bearer $token")
            setRequestProperty("Accept", "application/vnd.github+json")
            setRequestProperty("X-GitHub-Api-Version", "2022-11-28")
        }
        return try {
            val code = conn.responseCode
            val stream = if (code in 200..299) conn.inputStream else conn.errorStream
            val body = stream?.bufferedReader()?.use { it.readText() } ?: ""
            Pair(code, body)
        } finally {
            conn.disconnect()
        }
    }

    private fun ghPost(urlStr: String, token: String, jsonBody: String?): Int {
        val (code, _) = ghPostWithBody(urlStr, token, jsonBody)
        return code
    }

    private fun ghPostWithBody(urlStr: String, token: String, jsonBody: String?): Pair<Int, String> {
        val conn = (URL(urlStr).openConnection() as HttpURLConnection).apply {
            requestMethod = "POST"
            connectTimeout = 15000
            readTimeout = 20000
            setRequestProperty("Authorization", "Bearer $token")
            setRequestProperty("Accept", "application/vnd.github+json")
            setRequestProperty("X-GitHub-Api-Version", "2022-11-28")
            if (jsonBody != null) {
                doOutput = true
                setRequestProperty("Content-Type", "application/json")
            }
        }
        return try {
            if (jsonBody != null) {
                conn.outputStream.use { it.write(jsonBody.toByteArray(Charsets.UTF_8)) }
            }
            val code = conn.responseCode
            val stream = if (code in 200..299) conn.inputStream else conn.errorStream
            val body = stream?.bufferedReader()?.use { it.readText() } ?: ""
            Pair(code, body)
        } finally {
            conn.disconnect()
        }
    }

    private fun downloadWithStripAuthRedirect(urlStr: String, token: String): ByteArray {
        val conn = (URL(urlStr).openConnection() as HttpURLConnection).apply {
            requestMethod = "GET"
            instanceFollowRedirects = false
            connectTimeout = 20000
            readTimeout = 30000
            setRequestProperty("Authorization", "Bearer $token")
            setRequestProperty("Accept", "application/vnd.github+json")
        }
        try {
            val code = conn.responseCode
            if (code == 301 || code == 302 || code == 307) {
                val loc = conn.getHeaderField("Location") ?: throw Exception("Yonlendirme adresi bos")
                val conn2 = (URL(loc).openConnection() as HttpURLConnection).apply {
                    requestMethod = "GET"
                    connectTimeout = 20000
                    readTimeout = 60000
                }
                return try {
                    if (conn2.responseCode != 200) throw Exception("Artifact indirilemedi (${conn2.responseCode})")
                    BufferedInputStream(conn2.inputStream).use { it.readBytes() }
                } finally {
                    conn2.disconnect()
                }
            }
            if (code == 200) {
                return BufferedInputStream(conn.inputStream).use { it.readBytes() }
            }
            throw Exception("Artifact indirme hatasi ($code)")
        } finally {
            conn.disconnect()
        }
    }

    private fun parseIsoMs(iso: String): Long? {
        if (iso.isEmpty()) return null
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Instant.parse(iso).toEpochMilli()
            } else {
                SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss'Z'", Locale.US).parse(iso)?.time
            }
        } catch (_: Exception) {
            null
        }
    }

    private fun nowShort(): String = SimpleDateFormat("HH:mm:ss", Locale.getDefault()).format(Date())

    private fun ensureChannels() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            val bgCh = NotificationChannel(
                CHANNEL_ID,
                "Arka Plan Komut Servisi",
                NotificationManager.IMPORTANCE_LOW
            )
            bgCh.description = "Aktif ve dongusel komutlarin kesintisiz calismasi icin durum bildirimi."
            nm.createNotificationChannel(bgCh)

            val resCh = NotificationChannel(
                RESULT_CHANNEL_ID,
                "Komut Sonuclari ve Uyarilar",
                NotificationManager.IMPORTANCE_HIGH
            )
            resCh.description = "Komut tamamlandiginda veya onemli bulgu olustugunda gonderilen bildirimler."
            nm.createNotificationChannel(resCh)
        }
    }

    private fun buildForegroundNotification(title: String, text: String): Notification {
        val openIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val piFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT
        }
        val openPending = PendingIntent.getActivity(this, 0, openIntent, piFlags)

        val stopIntent = Intent(this, CommandForegroundService::class.java).apply {
            action = ACTION_STOP_ALL
        }
        val stopPending = PendingIntent.getService(this, 1, stopIntent, piFlags)

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }

        val stopAction = Notification.Action.Builder(
            android.R.drawable.ic_menu_close_clear_cancel,
            "Tumunu Durdur",
            stopPending
        ).build()

        return builder
            .setContentTitle(title)
            .setContentText(text)
            .setSmallIcon(android.R.drawable.ic_popup_sync)
            .setOngoing(true)
            .setContentIntent(openPending)
            .addAction(stopAction)
            .build()
    }

    private fun showResultNotification(commandId: String, title: String, body: String) {
        val openIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            putExtra(MainActivity.EXTRA_COMMAND_ID, commandId)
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
}
