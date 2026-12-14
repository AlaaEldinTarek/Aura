package com.aura.hala

import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * EMUI never delivers BOOT_COMPLETED to Aura, so the home-screen widgets re-arm the prayer alarms when the
 * launcher rebinds them after a boot. Spec: docs/designs/fix-emui-boot-rearm.md (option A). JVM only:
 * whether EMUI delivers onUpdate to a stopped app needs the nova 5T (device check D1).
 */
class EmuiWidgetRearmTest {

    private fun source(name: String): String {
        val f = File("src/main/kotlin/com/aura/hala/$name")
        assertTrue("source not found: ${f.absolutePath}", f.exists())
        return f.readText().replace("\r\n", "\n")
    }

    @Test
    fun `needsRearm is true only for a future prayer without an alarm`() {
        assertTrue(PrayerRescheduler.needsRearm(listOf(true, true), listOf(true, false)))
        assertFalse(PrayerRescheduler.needsRearm(listOf(true, true), listOf(true, true)))
        // a prayer whose time has passed needs no alarm
        assertFalse(PrayerRescheduler.needsRearm(listOf(false, true), listOf(false, true)))
        // nothing saved (fresh install): nothing to re-arm here
        assertFalse(PrayerRescheduler.needsRearm(listOf(false, false), listOf(false, false)))
        // a missing flag counts as not armed
        assertTrue(PrayerRescheduler.needsRearm(listOf(true), emptyList()))
    }

    @Test
    fun `the re-arm is behind the session gate and the missing check, on a worker thread`() {
        val s = source("PrayerRescheduler.kt")
        val fn = s.substring(s.indexOf("fun rearmIfMissingAsync"), s.indexOf("private fun alarmsMissing"))
        val gate = fn.indexOf("SessionState.isSessionActive(app, caller)")
        val missing = fn.indexOf("alarmsMissing(app)")
        val rearm = fn.indexOf("rescheduleFromSavedTimes(app)")
        assertTrue(gate in 0 until missing && missing < rearm)
        assertTrue(fn.contains("Thread {"))
        assertTrue(fn.contains("pending?.finish()"))
    }

    @Test
    fun `the missing check looks the alarm up without creating it`() {
        val s = source("PrayerRescheduler.kt")
        val fn = s.substring(s.indexOf("private fun alarmsMissing"), s.indexOf("internal fun needsRearm"))
        assertTrue(fn.contains("PendingIntent.FLAG_NO_CREATE"))
        assertTrue(fn.contains("PrayerAlarmReceiver.getNotificationId(name)"))
    }

    @Test
    fun `every widget provider calls the re-arm from onUpdate`() {
        val expected = mapOf(
            "PrayerWidgets.kt" to "widget_prayers",
            "DailyContentWidget.kt" to "widget_daily",
            "TasksWidget.kt" to "widget_tasks",
        )
        for ((file, tag) in expected) {
            assertTrue(file, source(file).contains("PrayerRescheduler.rearmIfMissingAsync(context, goAsync(), \"$tag\")"))
        }
        assertTrue(source("TasksWidget.kt").contains("\"widget_next_task\""))
        assertEquals(
            1,
            Regex("rearmIfMissingAsync").findAll(source("PrayerWidgets.kt")).count()
        )
    }
}
