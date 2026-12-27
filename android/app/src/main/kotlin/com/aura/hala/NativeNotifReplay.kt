package com.aura.hala

/**
 * F59: pure rule for replaying a saved [NativeNotificationReceiver] alarm after a reboot (Android drops every alarm
 * on reboot, and these alarms are created only from Dart). No Android classes, so it is unit tested.
 * Spec: docs/designs/fix-native-notif-boot-rearm.md, Option A.
 */
object NativeNotifReplay {
    const val DAY_MS = 24 * 60 * 60 * 1000L

    /**
     * The trigger time to re-arm, or null when the record must be dropped.
     * - Trigger still in the future: unchanged.
     * - Trigger passed and the record repeats daily: rolled forward by whole days to the next future time.
     * - Trigger passed and the record is a one-shot: dropped (null).
     */
    fun nextTrigger(triggerAtMs: Long, repeatDaily: Boolean, now: Long): Long? {
        if (triggerAtMs > now) return triggerAtMs
        if (!repeatDaily) return null
        val days = (now - triggerAtMs) / DAY_MS + 1
        return triggerAtMs + days * DAY_MS
    }
}
