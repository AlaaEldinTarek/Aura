package com.aura.hala

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import android.util.Log
import kotlin.math.abs

/**
 * BroadcastReceiver for Focus Mode.
 *
 * Uses notification with fullScreenIntent (same pattern as Adhan)
 * to reliably show over lock screen on ALL devices including Huawei/EMUI.
 * Also starts FocusModeService for guaranteed persistence.
 */
class FocusModeReceiver : BroadcastReceiver() {

    companion object {
        private const val TAG = "FocusModeReceiver"
        const val EXTRA_TASK_ID = "task_id"
        const val EXTRA_TASK_TITLE = "task_title"
        const val EXTRA_TASK_DESC = "task_desc"
        const val EXTRA_DURATION_MINUTES = "duration_minutes"
        const val EXTRA_LANGUAGE = "language"

        private const val ACTION_FOCUS_ALARM = "com.aura.hala.FOCUS_MODE_ALARM"

        private const val REQUEST_CODE_BASE = 5000
        private const val REQUEST_CODE_SLOTS = 10_000

        fun scheduleFocusAlarm(
            context: Context,
            taskId: String,
            taskTitle: String,
            taskDesc: String,
            triggerTimeMillis: Long,
            durationMinutes: Int,
            language: String
        ) {
            val requestCode = REQUEST_CODE_BASE + abs(taskId.hashCode() % REQUEST_CODE_SLOTS)

            val intent = Intent(context, FocusModeReceiver::class.java).apply {
                action = ACTION_FOCUS_ALARM
                putExtra(EXTRA_TASK_ID, taskId)
                putExtra(EXTRA_TASK_TITLE, taskTitle)
                putExtra(EXTRA_TASK_DESC, taskDesc)
                putExtra(EXTRA_DURATION_MINUTES, durationMinutes)
                putExtra(EXTRA_LANGUAGE, language)
            }

            val pendingIntent = PendingIntent.getBroadcast(
                context,
                requestCode,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )

            val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager

            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    alarmManager.setExactAndAllowWhileIdle(
                        AlarmManager.RTC_WAKEUP,
                        triggerTimeMillis,
                        pendingIntent
                    )
                } else {
                    alarmManager.setExact(
                        AlarmManager.RTC_WAKEUP,
                        triggerTimeMillis,
                        pendingIntent
                    )
                }
            } catch (e: SecurityException) {
                Log.e(TAG, "❌ [FOCUS] Exact alarm not allowed for '$taskTitle': ${e.message}")
                return
            }

            Log.d(TAG, "🎯 [FOCUS] Scheduled alarm for '$taskTitle' at $triggerTimeMillis (duration=${durationMinutes}min)")
        }

        /** F70 cancel table: request code 5000 + abs(taskId.hashCode() % 10000), so 5000-14999, with ACTION_FOCUS_ALARM. */
        internal fun cancelSpecs(): List<CancelSpec> =
            (0 until REQUEST_CODE_SLOTS).map { CancelSpec(FocusModeReceiver::class.java, ACTION_FOCUS_ALARM, REQUEST_CODE_BASE + it) }

        fun cancelFocusAlarm(context: Context, taskId: String) {
            val requestCode = REQUEST_CODE_BASE + abs(taskId.hashCode() % REQUEST_CODE_SLOTS)
            val intent = Intent(context, FocusModeReceiver::class.java).apply {
                action = ACTION_FOCUS_ALARM
            }
            val pendingIntent = PendingIntent.getBroadcast(
                context,
                requestCode,
                intent,
                PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE
            )
            if (pendingIntent != null) {
                val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
                alarmManager.cancel(pendingIntent)
                pendingIntent.cancel()
                Log.d(TAG, "🗑️ [FOCUS] Cancelled alarm for task $taskId")
            }
        }
    }

    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            ACTION_FOCUS_ALARM -> {
                val taskId = intent.getStringExtra(EXTRA_TASK_ID) ?: return
                val taskTitle = intent.getStringExtra(EXTRA_TASK_TITLE) ?: "Focus Mode"
                val taskDesc = intent.getStringExtra(EXTRA_TASK_DESC) ?: ""
                val durationMinutes = intent.getIntExtra(EXTRA_DURATION_MINUTES, 25)
                val language = intent.getStringExtra(EXTRA_LANGUAGE) ?: "en"

                Log.d(TAG, "🎯 [FOCUS] Alarm triggered for task: $taskTitle")

                // 1. Start the foreground service for monitoring
                FocusModeService.start(
                    context, taskId, taskTitle, taskDesc, durationMinutes, language
                )

                // 2. Launch the activity with ring timer
                val focusIntent = Intent(context, FocusModeActivity::class.java).apply {
                    putExtra(FocusModeActivity.EXTRA_TASK_ID, taskId)
                    putExtra(FocusModeActivity.EXTRA_TASK_TITLE, taskTitle)
                    putExtra(FocusModeActivity.EXTRA_TASK_DESC, taskDesc)
                    putExtra(FocusModeActivity.EXTRA_DURATION_MINUTES, durationMinutes)
                    putExtra(FocusModeActivity.EXTRA_LANGUAGE, language)
                    flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                            Intent.FLAG_ACTIVITY_CLEAR_TASK or
                            Intent.FLAG_ACTIVITY_SINGLE_TOP
                }
                try {
                    context.startActivity(focusIntent)
                    Log.d(TAG, "✅ [FOCUS] FocusModeActivity launched")
                } catch (e: Exception) {
                    Log.e(TAG, "❌ [FOCUS] Activity launch failed: ${e.message}")
                }
            }
        }
    }
}
