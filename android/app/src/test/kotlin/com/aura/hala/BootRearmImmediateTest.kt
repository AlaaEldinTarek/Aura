package com.aura.hala

import java.io.File
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Boot re-arm, option B. Spec: docs/designs/fix-boot-rearm-frozen-process.md. The prayer alarms and the cheap
 * re-arms run at once in the boot receiver (not behind the 30 s timer the Android 14 freezer can stop), and the
 * prayer re-arm no longer needs a dataSync foreground service (not allowed from a boot receiver on Android 15+).
 * JVM only: the alarms need a device (device checks D1-D4).
 */
class BootRearmImmediateTest {

    private fun source(name: String): String {
        val f = File("src/main/kotlin/com/aura/hala/$name")
        assertTrue("source not found: ${f.absolutePath}", f.exists())
        return f.readText().replace("\r\n", "\n") // checkout may use CRLF
    }

    private val boot get() = source("PrayerBootReceiver.kt")

    @Test
    fun `the immediate pass starts before the 30 s timer and holds the receiver open`() {
        val s = boot
        val goAsync = s.indexOf("goAsync()")
        val immediate = s.indexOf("rearmAlarms(context)", goAsync)
        val timer = s.indexOf("postDelayed")
        assertTrue(goAsync >= 0 && immediate > goAsync && timer > immediate)
        assertTrue(s.contains("pending.finish()"))
    }

    @Test
    fun `the immediate pass re-arms alarms behind the session gate`() {
        val s = boot
        val body = s.substring(s.indexOf("private fun rearmAlarms"), s.indexOf("private fun rearmDeferred"))
        val gate = body.indexOf("SessionState.isSessionActive(context, \"boot\")")
        assertTrue(gate >= 0)
        for (call in listOf(
            "reschedulePrayerAlarms(context)",
            "rescheduleDailySummary(context)",
            "rescheduleJumuahReminder(context)",
            "DailyRecalcReceiver.schedule(context)",
            "NativeNotificationReceiver.replayAll(context)"
        )) {
            assertTrue("missing or before the gate: $call", body.indexOf(call) > gate)
        }
    }

    @Test
    fun `the 30 s pass runs the same re-arm and adds the service and the worker`() {
        val s = boot
        val timer = s.substring(s.indexOf("postDelayed"), s.indexOf("private fun rearmAlarms"))
        assertTrue(timer.contains("rearmDeferred(context)"))
        val deferred = s.substring(s.indexOf("private fun rearmDeferred"), s.indexOf("private fun reschedulePrayerAlarms"))
        assertTrue(deferred.contains("rearmAlarms(context)"))
        assertTrue(deferred.indexOf("restartForegroundService(context)") > deferred.indexOf("SessionState.isSessionActive"))
        assertTrue(deferred.indexOf("PrayerRecalcWorker.schedule(context)") > deferred.indexOf("SessionState.isSessionActive"))
    }

    @Test
    fun `the boot receiver no longer starts the dataSync reschedule service`() {
        val s = boot
        assertFalse(s.contains("PrayerRescheduleService"))
        assertTrue(s.contains("PrayerRescheduler.rescheduleFromSavedTimes(context)"))
    }

    @Test
    fun `the service and the receiver share one re-arm`() {
        assertTrue(source("PrayerRescheduleService.kt").contains("PrayerRescheduler.rescheduleFromSavedTimes(this)"))
        val r = source("PrayerRescheduler.kt")
        assertTrue(r.contains("PrayerAlarmReceiver.schedulePrayerAlarm"))
        assertTrue(r.contains("scheduled == 0"))
    }

    @Test
    fun `the silent state restore stays before any re-arm`() {
        val s = boot
        assertTrue(s.indexOf("Restored ringer mode") < s.indexOf("goAsync()"))
    }
}
