package com.aura.hala

import java.io.File
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Spec: docs/designs/fix-f51f.md, T1 to T4.
 * Source-text tests that pin the Focus Mode vs adhan/azkar overlap fix: the relaunch monitor and the touch
 * blocker must step aside while the adhan or azkar screen is visible. Runtime behaviour is covered by the
 * device checks S28 and S28b.
 */
class FocusAdhanOverlapTest {

    private fun source(name: String): String {
        val f = File("src/main/kotlin/com/aura/hala/$name")
        assertTrue("source not found: ${f.absolutePath}", f.exists())
        return f.readText().replace("\r\n", "\n")
    }

    /** Text of the first `{ ... }` block that follows [signature] (brace matching, no string handling). */
    private fun body(src: String, signature: String): String {
        val start = src.indexOf(signature)
        assertTrue("$signature not found", start >= 0)
        val open = src.indexOf('{', start)
        assertTrue("no body after $signature", open >= 0)
        var depth = 0
        for (i in open until src.length) {
            when (src[i]) {
                '{' -> depth++
                '}' -> {
                    depth--
                    if (depth == 0) return src.substring(open, i + 1)
                }
            }
        }
        throw AssertionError("unbalanced braces after $signature")
    }

    private fun assertVisibilityFlag(file: String) {
        val src = source(file)
        val decl = src.indexOf("var isActivityVisible: Boolean = false")
        assertTrue("$file: isActivityVisible declaration missing", decl >= 0)
        assertTrue(
            "$file: isActivityVisible must have a private setter",
            src.substring(decl, minOf(src.length, decl + 120)).contains("private set")
        )
        assertTrue(
            "$file: onCreate must set isActivityVisible = true",
            body(src, "override fun onCreate(").contains("isActivityVisible = true")
        )
        assertTrue(
            "$file: onResume must set isActivityVisible = true",
            body(src, "override fun onResume(").contains("isActivityVisible = true")
        )
        assertTrue(
            "$file: onPause must set isActivityVisible = false",
            body(src, "override fun onPause(").contains("isActivityVisible = false")
        )
        assertTrue(
            "$file: onDestroy must set isActivityVisible = false",
            body(src, "override fun onDestroy(").contains("isActivityVisible = false")
        )
    }

    // T1 — both overlay screens expose a visibility flag with the right lifecycle
    @Test
    fun `AdhanFullScreenActivity exposes isActivityVisible with the lifecycle pattern`() {
        assertVisibilityFlag("AdhanFullScreenActivity.kt")
    }

    @Test
    fun `AzkarFullScreenActivity exposes isActivityVisible with the lifecycle pattern`() {
        assertVisibilityFlag("AzkarFullScreenActivity.kt")
    }

    // T2 — the monitor asks isAdhanOrAzkarVisible() before relaunching
    @Test
    fun `monitorRunnable checks isAdhanOrAzkarVisible before relaunchActivity`() {
        val src = source("FocusModeService.kt")
        val helper = body(src, "fun isAdhanOrAzkarVisible()")
        assertTrue(
            "helper must read the adhan flag",
            helper.contains("AdhanFullScreenActivity.isActivityVisible")
        )
        assertTrue(
            "helper must read the azkar flag",
            helper.contains("AzkarFullScreenActivity.isActivityVisible")
        )
        val monitor = body(src, "private val monitorRunnable")
        val checkIdx = monitor.indexOf("isAdhanOrAzkarVisible()")
        val relaunchIdx = monitor.indexOf("relaunchActivity()")
        assertTrue("monitorRunnable must call isAdhanOrAzkarVisible()", checkIdx >= 0)
        assertTrue("monitorRunnable must still call relaunchActivity()", relaunchIdx >= 0)
        assertTrue("the visibility check must come before relaunchActivity()", checkIdx < relaunchIdx)
    }

    // T3 — debounce and a capped pause so a stuck flag cannot disable the monitor forever
    @Test
    fun `FocusModeService caps the pause and debounces the relaunch`() {
        val src = source("FocusModeService.kt")
        assertTrue("DEBOUNCE_MS missing", src.contains("DEBOUNCE_MS"))
        assertTrue("MAX_PAUSE_MS missing", src.contains("MAX_PAUSE_MS"))
        assertTrue("pausedSince missing", src.contains("pausedSince"))
        assertTrue(
            "pause timing must use SystemClock.elapsedRealtime()",
            src.contains("SystemClock.elapsedRealtime()")
        )
        val monitor = body(src, "private val monitorRunnable")
        assertTrue("monitor must compare against MAX_PAUSE_MS", monitor.contains("MAX_PAUSE_MS"))
        assertTrue("monitor must compare against DEBOUNCE_MS", monitor.contains("DEBOUNCE_MS"))
    }

    // T4 — the touch blocker turns pass-through in one place and restores its flags
    @Test
    fun `touch blocker pass-through is a single helper using updateViewLayout`() {
        val src = source("FocusModeService.kt")
        val helper = body(src, "private fun setBlockerPassThrough(")
        assertTrue("helper must use updateViewLayout", helper.contains("updateViewLayout"))
        assertTrue(
            "pass-through must use FLAG_NOT_TOUCHABLE",
            src.contains("FLAG_NOT_TOUCHABLE")
        )
        val add = body(src, "private fun addTouchBlocker()")
        assertTrue(
            "addTouchBlocker must honour the current pass-through state",
            add.contains("blockerPassThrough")
        )
        val monitor = body(src, "private val monitorRunnable")
        assertTrue("monitor must drive setBlockerPassThrough", monitor.contains("setBlockerPassThrough("))
        // The original blocking flags stay in the blocker.
        assertTrue(src.contains("FLAG_NOT_FOCUSABLE"))
        assertTrue(src.contains("FLAG_LAYOUT_NO_LIMITS"))
    }
}
