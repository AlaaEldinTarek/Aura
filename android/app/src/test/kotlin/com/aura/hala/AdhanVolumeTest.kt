package com.aura.hala

import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Spec: docs/designs/fix-f78-adhan-volume.md — T1 to T3.
 * The adhan plays at the alarm volume, and the volume press that stops it changes no volume.
 */
class AdhanVolumeTest {

    private fun source(name: String): String {
        val f = File("src/main/kotlin/com/aura/hala/$name")
        assertTrue("source not found: ${f.absolutePath}", f.exists())
        return f.readText().replace("\r\n", "\n")
    }

    // T1 — every player gets the alarm attributes before prepare()
    @Test
    fun `every MediaPlayer uses the alarm attributes before prepare`() {
        val src = source("AdhanPlayer.kt")
        val players = src.split("= MediaPlayer()").drop(1)
        assertEquals("number of players", 3, players.size)
        players.forEachIndexed { i, afterCreate ->
            val attributes = afterCreate.indexOf("setAudioAttributes(ADHAN_ATTRIBUTES)")
            val prepare = afterCreate.indexOf("prepare()")
            assertTrue("player $i has no alarm attributes before prepare()", attributes in 0 until prepare)
        }
        assertTrue("the attributes must use USAGE_ALARM", src.contains(".setUsage(AudioAttributes.USAGE_ALARM)"))
    }

    // T2 — the backup listener watches the stream the adhan plays on
    @Test
    fun `volume receiver watches the alarm volume`() {
        val src = source("AdhanPlayer.kt")
        assertFalse("STREAM_MUSIC is still used", src.contains("AudioManager.STREAM_MUSIC"))
        assertTrue(src.contains("lastVolumeIndex = audioManager.getStreamVolume(AudioManager.STREAM_ALARM)"))
        assertTrue(src.contains("if (streamType == AudioManager.STREAM_ALARM)"))
        assertTrue(src.contains("val newVolume = audioManager.getStreamVolume(AudioManager.STREAM_ALARM)"))
    }

    // T3 — the press that stops the adhan is consumed until it is released; other presses reach the system
    @Test
    fun `the volume press that stops the adhan is consumed`() {
        val src = source("AdhanFullScreenActivity.kt")
        val down = src.substring(src.indexOf("override fun onKeyDown"), src.indexOf("override fun onKeyUp"))
        val stopBlock = down.substring(down.indexOf("if (AdhanPlayer.isPlaying())"))
        assertTrue(stopBlock.indexOf("AdhanPlayer.stop()") in 0 until stopBlock.indexOf("return true"))
        assertTrue("a held key must not reach the system", down.contains("if (stopKeyHeld && (event?.repeatCount ?: 0) > 0) return true"))
        assertTrue("other presses reach the system", down.contains("return super.onKeyDown(keyCode, event)"))
        val up = src.substring(src.indexOf("override fun onKeyUp")).take(400)
        assertTrue("the release ends the consumed press", up.contains("stopKeyHeld = false"))
        assertTrue(up.contains("return super.onKeyUp(keyCode, event)"))
    }
}
