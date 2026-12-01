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

    // --- T3: the save in PrayerAlarmReceiver is unchanged (this fix must not move it) ---

    @Test
    fun `the prayer save of the ringer mode is unchanged`() {
        val src = source("PrayerAlarmReceiver.kt")
        assertTrue(src.contains("val currentRingerMode = audioManager.ringerMode"))
        assertTrue(src.contains("silentPrefs.edit().putInt(\"saved_ringer_mode\", currentRingerMode).apply()"))
        assertTrue(src.contains("audioManager.ringerMode = AudioManager.RINGER_MODE_VIBRATE"))
    }
}
