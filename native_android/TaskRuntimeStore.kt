package com.aktarya.flutter_ar_test

import android.os.Handler
import android.os.Looper
import java.util.concurrent.ConcurrentHashMap

data class TaskLiveState(
    var isRunning: Boolean = false,
    var cyclicActive: Boolean = false,
    @Volatile var stopRequested: Boolean = false,
    @Volatile var activeRunId: Long? = null,
    var progress: Double = 0.0,
    var statusText: String = "",
    var cycleCount: Int = 0,
    var commandTitle: String = "",
    var owner: String = "",
    var repo: String = "",
    var token: String = ""
) {
    fun toMap(): Map<String, Any?> = mapOf(
        "isRunning" to isRunning,
        "cyclicActive" to cyclicActive,
        "progress" to progress,
        "statusText" to statusText,
        "cycleCount" to cycleCount
    )
}

object TaskRuntimeStore {
    val states = ConcurrentHashMap<String, TaskLiveState>()
    private val mainHandler = Handler(Looper.getMainLooper())

    var stateListener: ((String, Map<String, Any?>) -> Unit)? = null
    var outputListener: ((String) -> Unit)? = null

    fun emitState(commandId: String) {
        val st = states[commandId] ?: return
        val snapshot = st.toMap()
        mainHandler.post {
            stateListener?.invoke(commandId, snapshot)
        }
    }

    fun emitOutputSaved(commandId: String) {
        mainHandler.post {
            outputListener?.invoke(commandId)
        }
    }

    fun allStatesMap(): Map<String, Map<String, Any?>> {
        val out = mutableMapOf<String, Map<String, Any?>>()
        for ((k, v) in states) {
            out[k] = v.toMap()
        }
        return out
    }

    fun activeCount(): Int = states.values.count { it.isRunning }
}
