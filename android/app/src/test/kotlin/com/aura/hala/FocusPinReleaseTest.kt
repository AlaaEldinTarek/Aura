package com.aura.hala

import java.io.File
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Lock task vs the adhan/azkar screens. Spec: docs/designs/fix-lock-task-adhan-focus.md (option A). The alarm
 * receivers unpin the Focus screen just before launching the adhan/azkar activity; the pin returns in
 * FocusModeActivity.onResume. JVM only: lock task needs a device (device checks D1-D4).
 */
class FocusPinReleaseTest {

    private fun source(name: String): String {
        val f = File("src/main/kotlin/com/aura/hala/$name")
        assertTrue("source not found: ${f.absolutePath}", f.exists())
        return f.readText().replace("\r\n", "\n")
    }

    @Test
    fun `the adhan receiver unpins before it starts the adhan screen`() {
        val s = source("PrayerAlarmReceiver.kt")
        val release = s.indexOf("FocusModeActivity.releasePinForOverlay()")
        val launch = s.indexOf("context.startActivity(fullScreenIntent)")
        assertTrue(release in 0 until launch)
    }

    @Test
    fun `the azkar receiver unpins before it starts the azkar screen`() {
        val s = source("AzkarAlarmReceiver.kt")
        val release = s.indexOf("FocusModeActivity.releasePinForOverlay()")
        val launch = s.indexOf("context.startActivity(activityIntent)")
        assertTrue(release in 0 until launch)
    }

    @Test
    fun `the hook only unpins a running, unfinished Focus screen`() {
        val s = source("FocusModeActivity.kt")
        val fn = s.substring(s.indexOf("fun releasePinForOverlay()"))
        assertTrue(fn.contains("current?.get() ?: return false"))
        assertTrue(fn.contains("activity.isTimerFinished || activity.isFinishing"))
        assertTrue(fn.indexOf("stopLockTask()") > fn.indexOf("isTimerFinished"))
    }

    @Test
    fun `the Focus screen registers itself and clears the reference on destroy`() {
        val s = source("FocusModeActivity.kt")
        assertTrue(s.contains("current = java.lang.ref.WeakReference(this)"))
        assertTrue(s.contains("if (current?.get() === this) current = null"))
    }

    @Test
    fun `the pin comes back on resume while the timer runs`() {
        val s = source("FocusModeActivity.kt")
        val resume = s.substring(s.indexOf("override fun onResume()"), s.indexOf("override fun onPause()"))
        assertTrue(resume.contains("!isTimerFinished"))
        assertTrue(resume.contains("startLockTask()"))
    }

    @Test
    fun `the monitor still steps aside for at most MAX_PAUSE_MS and then relaunches Focus`() {
        val s = source("FocusModeService.kt")
        assertTrue(s.contains("now - pausedSince < MAX_PAUSE_MS"))
        assertTrue(s.contains("relaunchActivity()"))
        assertFalse(s.contains("releasePinForOverlay"))
    }
}
