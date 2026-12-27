package com.aura.hala

import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * F51s. Spec: docs/designs/fix-silent-restore-focus.md, Option A. The end of the prayer vibrate window restores the
 * saved ringer mode only while the phone is still in vibrate. JVM only: the AudioManager call needs a device (device
 * checks D1-D5 read `settings get global mode_ringer` around the window).
 */
class SilentRestoreTest {

    private fun source(name: String): String {
        val f = File("src/main/kotlin/com/aura/hala/$name")
        assertTrue("source not found: ${f.absolutePath}", f.exists())
        return f.readText().replace("\r\n", "\n") // checkout may use CRLF
    }

    // --- T1: the pure decision (Android values: 0 silent, 1 vibrate, 2 normal) ---

    @Test
    fun `vibrate is restored`() {
        assertTrue(SilentModeState.shouldRestoreRingerMode(1))
    }

    @Test
    fun `normal is not touched`() {
        assertFalse(SilentModeState.shouldRestoreRingerMode(2))
    }

    @Test
    fun `silent is not touched`() {
        assertFalse(SilentModeState.shouldRestoreRingerMode(0))
    }

    @Test
    fun `unknown values are not touched`() {
        for (m in listOf(-1, 3, 99)) assertFalse("mode $m", SilentModeState.shouldRestoreRingerMode(m))
    }

    @Test
    fun `the literal matches the Android constant`() {
        assertEquals(android.media.AudioManager.RINGER_MODE_VIBRATE, SilentModeState.RINGER_VIBRATE)
    }

    // --- T2: restoreRingerMode asks the function before it writes the ringer mode ---

    private fun restoreBody(): String {
        val src = source("ToggleSilentModeReceiver.kt")
        val start = src.indexOf("private fun restoreRingerMode(context: Context)")
        assertTrue("restoreRingerMode not found", start >= 0)
        return src.substring(start)
    }

    @Test
    fun `restore checks the current mode before writing`() {
        val body = restoreBody()
        val check = body.indexOf("SilentModeState.shouldRestoreRingerMode(")
        val write = body.indexOf("audioManager.ringerMode = savedRingerMode")
        assertTrue("the check is missing", check >= 0)
        assertTrue("the write is missing", write >= 0)
        assertTrue("the check must come before the write", check < write)
    }

    @Test
    fun `the skip path logs and does not write`() {
        val body = restoreBody()
        val skip = body.indexOf("if (!SilentModeState.shouldRestoreRingerMode(")
        val write = body.indexOf("audioManager.ringerMode = savedRingerMode")
        val skipBlock = body.substring(skip, write)
        assertTrue(skipBlock.contains("Log.d(\"SilentOffReceiver\""))
        assertTrue(skipBlock.contains("return"))
        assertFalse(skipBlock.contains("audioManager.ringerMode ="))
    }

    @Test
    fun `both restore paths still go through the one function`() {
        val src = source("ToggleSilentModeReceiver.kt")
        // "Stop Vibrate" button path and the end-of-window receiver
        assertEquals(2, Regex("""^\s+restoreRingerMode\(context\)""", RegexOption.MULTILINE).findAll(src).count())
    }

    // --- F56: not while a Focus session is still running ---

    @Test
    fun `vibrate is not restored while focus runs`() {
        assertFalse(SilentModeState.shouldRestoreRingerMode(1, focusActive = true))
        assertTrue(SilentModeState.shouldRestoreRingerMode(1, focusActive = false))
    }

    @Test
    fun `other modes are skipped whether or not focus runs`() {
        for (m in listOf(0, 2)) for (f in listOf(true, false)) assertFalse("mode $m focus $f", SilentModeState.shouldRestoreRingerMode(m, f))
    }

    @Test
    fun `focus session active only inside its window`() {
        val start = 1_000_000L
        assertTrue(SilentModeState.isFocusSessionActive(start, 25, start + 60_000L))
        assertFalse(SilentModeState.isFocusSessionActive(start, 25, start + 25 * 60_000L))
        assertFalse("stale state after a crash", SilentModeState.isFocusSessionActive(start, 25, start + 10 * 3_600_000L))
    }

    @Test
    fun `empty focus state is not active`() {
        assertFalse(SilentModeState.isFocusSessionActive(0L, 0, 5_000_000L))
        assertFalse(SilentModeState.isFocusSessionActive(0L, 25, 5_000_000L))
        assertFalse(SilentModeState.isFocusSessionActive(1_000L, 0, 5_000L))
    }

    @Test
    fun `restore reads the focus state before checking`() {
        val body = restoreBody()
        val prefs = body.indexOf("getSharedPreferences(\"aura_focus_state\"")
        val check = body.indexOf("SilentModeState.shouldRestoreRingerMode(")
        assertTrue("focus prefs not read", prefs >= 0)
        assertTrue(body.contains("SilentModeState.isFocusSessionActive("))
        assertTrue("focus state must be read before the check", prefs < check)
    }

    // --- F76: no ringer write while Do Not Disturb is on. Spec: docs/designs/fix-dnd-dropped-at-adhan.md ---

    @Test
    fun `dnd is on for priority, none and alarms only`() {
        // Android values: 0 unknown, 1 all, 2 priority, 3 none, 4 alarms
        for (v in listOf(2, 3, 4)) assertTrue("filter $v", SilentModeState.isDndOn(v))
        for (v in listOf(-1, 0, 1, 5, 99)) assertFalse("filter $v", SilentModeState.isDndOn(v))
    }

    @Test
    fun `the dnd literals match the Android constants`() {
        assertEquals(0, android.app.NotificationManager.INTERRUPTION_FILTER_UNKNOWN)
        assertEquals(1, android.app.NotificationManager.INTERRUPTION_FILTER_ALL)
        assertEquals(2, android.app.NotificationManager.INTERRUPTION_FILTER_PRIORITY)
        assertEquals(3, android.app.NotificationManager.INTERRUPTION_FILTER_NONE)
        assertEquals(4, android.app.NotificationManager.INTERRUPTION_FILTER_ALARMS)
    }

    @Test
    fun `the prayer window returns on dnd before saving or writing anything`() {
        val src = source("PrayerAlarmReceiver.kt")
        val body = src.substring(src.indexOf("private fun enableSilentModeForPrayer("))
        val guard = body.indexOf("if (SilentModeState.isDndOn(notificationManager.currentInterruptionFilter)) {")
        val save = body.indexOf("putInt(\"saved_ringer_mode\"")
        val write = body.indexOf("audioManager.ringerMode = AudioManager.RINGER_MODE_VIBRATE")
        assertTrue("guard missing", guard >= 0)
        assertTrue("guard must come before the save", guard < save)
        assertTrue("guard must come before the write", guard < write)
        assertTrue("guard must return", body.substring(guard, save).contains("return"))
    }

    @Test
    fun `keep vibrate writes the ringer mode only without dnd`() {
        val src = source("ToggleSilentModeReceiver.kt")
        val body = src.substring(src.indexOf("private fun extendSilentMode("))
        val guard = body.indexOf("if (SilentModeState.isDndOn(notificationManager.currentInterruptionFilter)) {")
        assertTrue("guard missing", guard >= 0)
        val orElse = body.indexOf("} else {", guard)
        val write = body.indexOf("audioManager.ringerMode = AudioManager.RINGER_MODE_VIBRATE")
        assertTrue("the write must be in the else branch", orElse > guard && write > orElse)
    }

    // --- T3: the save in PrayerAlarmReceiver is unchanged (this fix must not move it) ---

    @Test
    fun `the prayer save of the ringer mode is unchanged`() {
        val src = source("PrayerAlarmReceiver.kt")
        assertTrue(src.contains("val currentRingerMode = audioManager.ringerMode"))
        assertTrue(src.contains("silentPrefs.edit().putInt(\"saved_ringer_mode\", currentRingerMode).apply()"))
        assertTrue(src.contains("audioManager.ringerMode = AudioManager.RINGER_MODE_VIBRATE"))
    }
}
