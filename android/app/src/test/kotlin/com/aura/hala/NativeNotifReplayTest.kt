package com.aura.hala

import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * F59. Spec: docs/designs/fix-native-notif-boot-rearm.md, Option A. Saved NativeNotificationReceiver alarms are
 * replayed at boot: repeating records roll forward by whole days, one-shot records in the past are dropped.
 * JVM only: the AlarmManager calls need a device (device check D1-D3).
 */
class NativeNotifReplayTest {

    private val day = NativeNotifReplay.DAY_MS
    private val now = 1_000_000_000_000L

    private fun source(name: String): String {
        val f = File("src/main/kotlin/com/aura/hala/$name")
        assertTrue("source not found: ${f.absolutePath}", f.exists())
        return f.readText().replace("\r\n", "\n") // checkout may use CRLF
    }

    // --- pure rule ---

    @Test
    fun `future trigger is kept as is`() {
        assertEquals(now + 5_000, NativeNotifReplay.nextTrigger(now + 5_000, repeatDaily = true, now = now))
        assertEquals(now + 5_000, NativeNotifReplay.nextTrigger(now + 5_000, repeatDaily = false, now = now))
    }

    @Test
    fun `past one-shot is dropped`() {
        assertNull(NativeNotifReplay.nextTrigger(now - 5_000, repeatDaily = false, now = now))
    }

    @Test
    fun `past repeating trigger rolls forward to the next future time`() {
        val trigger = now - 5_000
        assertEquals(trigger + day, NativeNotifReplay.nextTrigger(trigger, repeatDaily = true, now = now))
    }

    @Test
    fun `repeating trigger several days old rolls forward by whole days`() {
        val trigger = now - 3 * day - 1_000
        val next = NativeNotifReplay.nextTrigger(trigger, repeatDaily = true, now = now)!!
        assertEquals(trigger + 4 * day, next)
        assertTrue(next > now && next - now <= day)
    }

    @Test
    fun `trigger exactly now is treated as passed`() {
        assertNull(NativeNotifReplay.nextTrigger(now, repeatDaily = false, now = now))
        assertEquals(now + day, NativeNotifReplay.nextTrigger(now, repeatDaily = true, now = now))
    }

    // --- wiring (source text) ---

    @Test
    fun `schedule saves a record after the alarm is armed`() {
        val src = source("NativeNotificationReceiver.kt")
        val armed = src.indexOf("alarmManager.setExactAndAllowWhileIdle(")
        val saved = src.indexOf("saveRecord(\n                context, notificationId")
        assertTrue(armed >= 0 && saved > armed)
    }

    @Test
    fun `cancel removes the record`() {
        val src = source("NativeNotificationReceiver.kt")
        val cancel = src.indexOf("fun cancel(context: Context, notificationId: Int)")
        assertTrue(cancel >= 0)
        assertTrue(src.substring(cancel).contains("removeRecord(context, notificationId)"))
    }

    @Test
    fun `logout cleanup clears the records`() {
        assertTrue(source("AlarmCleanup.kt").contains("NativeNotificationReceiver.clearRecords(app)"))
    }

    @Test
    fun `boot replays after the session gate`() {
        val src = source("PrayerBootReceiver.kt")
        val gate = src.indexOf("SessionState.isSessionActive(context, \"boot\")")
        val replay = src.indexOf("NativeNotificationReceiver.replayAll(context)")
        assertTrue(gate >= 0 && replay > gate)
    }
}
