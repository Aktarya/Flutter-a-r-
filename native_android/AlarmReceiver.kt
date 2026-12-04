package com.aktarya.flutter_ar_test

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import org.json.JSONArray
import org.json.JSONObject
import java.util.Calendar

class AlarmReceiver : BroadcastReceiver() {
    companion object {
        const val ACTION_RUN_SCHEDULED = "com.aktarya.flutter_ar_test.ACTION_RUN_SCHEDULED"
        const val EXTRA_COMMAND_ID = "extra_sched_command_id"

        fun scheduleForCommand(context: Context, cmd: JSONObject) {
            val cmdId = cmd.optString("id", "")
            if (cmdId.isEmpty()) return
            cancelForCommand(context, cmdId)

            val mode = cmd.optString("mode", "")
            val enabled = cmd.optBoolean("scheduleEnabled", false)
            if (mode != "scheduled" || !enabled) return

            val hour = cmd.optInt("scheduleHour", 7).coerceIn(0, 23)
            val minute = cmd.optInt("scheduleMinute", 0).coerceIn(0, 59)
            val daysArr = cmd.optJSONArray("scheduleWeekdays")
            val days = mutableSetOf<Int>()
            if (daysArr != null) {
                for (i in 0 until daysArr.length()) {
                    days.add(daysArr.getInt(i)) // 1=Mon..7=Sun (Dart DateTime weekday)
                }
            }
            if (days.isEmpty()) {
                for (d in 1..7) days.add(d)
            }

            val nextTriggerMs = computeNextTriggerMillis(hour, minute, days)
            val am = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            val pi = buildPendingIntent(context, cmdId)

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, nextTriggerMs, pi)
            } else {
                am.set(AlarmManager.RTC_WAKEUP, nextTriggerMs, pi)
            }
        }

        fun cancelForCommand(context: Context, cmdId: String) {
            val am = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            am.cancel(buildPendingIntent(context, cmdId))
        }

        fun rescheduleAllFromPrefs(context: Context) {
            val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
            val rawCmds = prefs.getString("flutter.cd_commands_v1", null) ?: return
            try {
                val arr = JSONArray(rawCmds)
                for (i in 0 until arr.length()) {
                    val cmd = arr.getJSONObject(i)
                    if (cmd.optString("mode") == "scheduled" && cmd.optBoolean("scheduleEnabled", false)) {
                        scheduleForCommand(context, cmd)
                    }
                }
            } catch (_: Exception) {}
        }

        private fun buildPendingIntent(context: Context, cmdId: String): PendingIntent {
            val intent = Intent(context, AlarmReceiver::class.java).apply {
                action = ACTION_RUN_SCHEDULED
                putExtra(EXTRA_COMMAND_ID, cmdId)
            }
            val reqCode = (cmdId.hashCode() and 0x7FFFFFFF) % 100000 + 5000
            val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            } else {
                PendingIntent.FLAG_UPDATE_CURRENT
            }
            return PendingIntent.getBroadcast(context, reqCode, intent, flags)
        }

        private fun computeNextTriggerMillis(hour: Int, minute: Int, dartWeekdays: Set<Int>): Long {
            val now = Calendar.getInstance()
            val cand = Calendar.getInstance().apply {
                set(Calendar.HOUR_OF_DAY, hour)
                set(Calendar.MINUTE, minute)
                set(Calendar.SECOND, 0)
                set(Calendar.MILLISECOND, 0)
            }
            if (!cand.after(now)) {
                cand.add(Calendar.DAY_OF_YEAR, 1)
            }
            for (offset in 0..7) {
                val calDow = cand.get(Calendar.DAY_OF_WEEK)
                // Convert Java Calendar (Sun=1, Mon=2..Sat=7) -> Dart DateTime (Mon=1..Sun=7)
                val dartDow = if (calDow == Calendar.SUNDAY) 7 else (calDow - 1)
                if (dartWeekdays.contains(dartDow)) {
                    return cand.timeInMillis
                }
                cand.add(Calendar.DAY_OF_YEAR, 1)
            }
            return cand.timeInMillis
        }
    }

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == Intent.ACTION_BOOT_COMPLETED) {
            rescheduleAllFromPrefs(context)
            return
        }
        if (intent.action != ACTION_RUN_SCHEDULED) return

        val cmdId = intent.getStringExtra(EXTRA_COMMAND_ID) ?: return
        val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val rawCmds = prefs.getString("flutter.cd_commands_v1", null) ?: return
        val rawProfs = prefs.getString("flutter.cd_repo_profiles_v1", null) ?: return

        try {
            val cmds = JSONArray(rawCmds)
            var targetCmd: JSONObject? = null
            for (i in 0 until cmds.length()) {
                val c = cmds.getJSONObject(i)
                if (c.optString("id") == cmdId) {
                    targetCmd = c
                    break
                }
            }
            if (targetCmd == null || !targetCmd.optBoolean("scheduleEnabled", false)) return

            // Schedule the NEXT occurrence right away
            scheduleForCommand(context, targetCmd)

            val profId = targetCmd.optString("profileId", "")
            val profs = JSONArray(rawProfs)
            var targetProf: JSONObject? = null
            for (i in 0 until profs.length()) {
                val p = profs.getJSONObject(i)
                if (p.optString("id") == profId) {
                    targetProf = p
                    break
                }
            }
            if (targetProf == null) return

            val defaultInput = targetCmd.optString("scheduleDefaultInput", "")
            val svcIntent = Intent(context, CommandForegroundService::class.java).apply {
                action = CommandForegroundService.ACTION_START_TASK
                putExtra(CommandForegroundService.EXTRA_COMMAND_JSON, targetCmd.toString())
                putExtra(CommandForegroundService.EXTRA_PROFILE_JSON, targetProf.toString())
                putExtra(CommandForegroundService.EXTRA_INPUT_TEXT, defaultInput)
                putExtra(CommandForegroundService.EXTRA_INPUT_FILES_JSON, "[]")
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(svcIntent)
            } else {
                context.startService(svcIntent)
            }
        } catch (_: Exception) {}
    }
}
