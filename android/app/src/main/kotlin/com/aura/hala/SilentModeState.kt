package com.aura.hala

/**
 * Pure decisions about the vibrate-window state kept in the `aura_silent_mode`
 * prefs (`is_silent_active`, `silent_end_time`). No Android classes, so they are
 * unit tested. Spec: docs/designs/fix-boot-start-service.md, section 4.
 *
 * `silent_end_time == 0` with the flag on is a legitimate state, not a stale one:
 * "Keep Vibrate" sets it to mean permanent vibrate (ToggleSilentModeReceiver).
 */
object SilentModeState {
    /** How long after the window ended a flag still counts as normal (the end alarm may be late). */
    const val STALE_GRACE_MS = 5 * 60 * 1000L

    /**
     * True when the flag is stale and may be cleared on app start: the flag is on, the
     * window is a timed one (end time above 0), and it ended more than [graceMs] ago.
     * Permanent vibrate (end time 0) is never stale.
     */
    fun shouldClearStaleSilent(
        isActive: Boolean,
        endTime: Long,
        now: Long,
        graceMs: Long = STALE_GRACE_MS,
    ): Boolean = isActive && endTime > 0 && now >= endTime + graceMs

    /**
     * Whether the adhan screen shows the vibration buttons: the flag is on and either
     * permanent vibrate (end time 0) or the timed window is not over yet. A timed
     * window follows the same rule as the foreground notification
     * (PrayerForegroundService.vibrationButtonsVisible).
     */
    fun adhanButtonsVisible(isActive: Boolean, endTime: Long, now: Long): Boolean =
        isActive && (endTime == 0L || now < endTime)

    /** `AudioManager.RINGER_MODE_VIBRATE`, kept as a literal so this object stays free of Android classes. */
    const val RINGER_VIBRATE = 1

    /**
     * F51s: the end of the vibrate window (and the "Stop Vibrate" button) puts the saved ringer mode back only while
     * the phone is STILL in vibrate, the mode the window itself set. Any other current mode means something else
     * changed it since (Focus Mode restoring its own mode, or the user), and the saved value, which can be a stale
     * silent read taken under Focus Mode's Do Not Disturb, must not overwrite it. F56: it is also skipped while a
     * Focus session is still running ([focusActive]), because that session restores its own mode when it ends.
     * Spec: docs/designs/fix-silent-restore-focus.md, Option A.
     */
    fun shouldRestoreRingerMode(currentRingerMode: Int, focusActive: Boolean = false): Boolean =
        !focusActive && currentRingerMode == RINGER_VIBRATE

    /**
     * F56: a Focus session counts as running when its saved state (prefs `aura_focus_state`, written by
     * FocusModeService, emptied when the session ends) holds a start time and the session has not reached its end.
     * A leftover state from a crashed session past its end time is not active, so it cannot block restores forever.
     * Spec: docs/designs/fix-silent-restore-focus-running.md, Option A.
     */
    fun isFocusSessionActive(startedAt: Long, durationMinutes: Int, now: Long): Boolean =
        startedAt > 0 && durationMinutes > 0 && now < startedAt + durationMinutes * 60_000L

    /**
     * F76: true when Do Not Disturb is on, from `NotificationManager.currentInterruptionFilter` (2 priority, 3 none,
     * 4 alarms; literals, no Android classes here). 1 (all) and 0 (unknown) are not DND. While DND is on the prayer code
     * must not write the ringer mode: Android reads an app moving it from silent to vibrate as "leave DND".
     * Spec: docs/designs/fix-dnd-dropped-at-adhan.md, Option A.
     */
    fun isDndOn(interruptionFilter: Int): Boolean = interruptionFilter in 2..4
}
