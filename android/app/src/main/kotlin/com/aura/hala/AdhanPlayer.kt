package com.aura.hala

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.MediaPlayer
import android.os.VibrationEffect
import android.os.Vibrator
import android.provider.Settings
import android.support.v4.media.session.MediaSessionCompat
import android.support.v4.media.session.PlaybackStateCompat
import android.util.Log
import androidx.media.VolumeProviderCompat
import java.io.IOException

/**
 * Native Adhan Player using Android MediaPlayer
 * Plays adhan audio for prayer times
 * Catches volume button presses via ContentObserver to stop adhan on lock screen
 */
object AdhanPlayer {
    private const val TAG = "AdhanPlayer"

    /** The adhan is an alarm: it plays at the alarm volume, not at the media volume (F78). */
    private val ADHAN_ATTRIBUTES: AudioAttributes = AudioAttributes.Builder()
        .setUsage(AudioAttributes.USAGE_ALARM)
        .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
        .build()

    private var mediaPlayer: MediaPlayer? = null
    private var currentPrayer: String? = null
    private var volumeReceiver: BroadcastReceiver? = null
    private var lastVolumeIndex: Int = -1
    private var mediaSession: MediaSessionCompat? = null

    // Adhan audio file names (should be in assets/audio/ or res/raw/)
    private val adhanFiles = mapOf(
        "Fajr" to "adhan_fajr.mp3",
        "Dhuhr" to "adhan_dhuhr.mp3",
        "Zuhr" to "adhan_dhuhr.mp3",
        "Asr" to "adhan_asr.mp3",
        "Maghrib" to "adhan_maghrib.mp3",
        "Isha" to "adhan_isha.mp3"
    )

    private val defaultAdhan = "adhan_default.mp3"

    /**
     * Register volume change receiver to catch volume button presses on lock screen
     */
    private fun registerVolumeReceiver(context: Context) {
        val audioManager = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        lastVolumeIndex = audioManager.getStreamVolume(AudioManager.STREAM_ALARM)

        volumeReceiver = object : BroadcastReceiver() {
            override fun onReceive(ctx: Context, intent: Intent) {
                if (intent.action == "android.media.VOLUME_CHANGED_ACTION") {
                    val streamType = intent.getIntExtra("android.media.EXTRA_VOLUME_STREAM_TYPE", -1)
                    if (streamType == AudioManager.STREAM_ALARM) {
                        val newVolume = audioManager.getStreamVolume(AudioManager.STREAM_ALARM)
                        if (newVolume != lastVolumeIndex) {
                            lastVolumeIndex = newVolume
                            Log.d(TAG, "🔊 [VOLUME] Volume changed to $newVolume — stopping adhan")
                            stop()
                        }
                    }
                }
            }
        }

        val filter = IntentFilter("android.media.VOLUME_CHANGED_ACTION")
        context.registerReceiver(volumeReceiver, filter)
        Log.d(TAG, "✅ [VOLUME RECEIVER] Registered — volume keys will stop adhan")
    }

    /**
     * Set up a MediaSession with a remote VolumeProvider so hardware volume keys
     * stop the adhan regardless of audio output (speaker, wired, Bluetooth, AirPods).
     * Unlike the VOLUME_CHANGED_ACTION receiver (which only sees STREAM_ALARM and
     * misses Bluetooth absolute-volume changes), the VolumeProvider receives the raw
     * key press through the active media session — works for every output device.
     */
    private fun setupMediaSession(context: Context) {
        releaseMediaSession()
        try {
            val session = MediaSessionCompat(context.applicationContext, "AuraAdhan")

            // Mark the session as actively playing so it owns the volume keys
            val state = PlaybackStateCompat.Builder()
                .setState(PlaybackStateCompat.STATE_PLAYING, 0, 1.0f)
                .build()
            session.setPlaybackState(state)

            // Remote volume control → volume key presses come here instead of
            // changing stream volume. Any press stops the adhan.
            val volumeProvider = object : VolumeProviderCompat(
                VOLUME_CONTROL_RELATIVE, 100, 50
            ) {
                override fun onAdjustVolume(direction: Int) {
                    if (direction != 0) {
                        Log.d(TAG, "🔊 [MEDIA_SESSION] Volume key pressed (dir=$direction) — stopping adhan")
                        stop()
                    }
                }

                override fun onSetVolumeTo(volume: Int) {
                    Log.d(TAG, "🔊 [MEDIA_SESSION] Volume set absolute — stopping adhan")
                    stop()
                }
            }
            session.setPlaybackToRemote(volumeProvider)
            session.isActive = true

            mediaSession = session
            Log.d(TAG, "✅ [MEDIA_SESSION] Active — volume keys stop adhan on any output device")
        } catch (e: Exception) {
            Log.e(TAG, "❌ [MEDIA_SESSION] Setup failed: ${e.message}")
        }
    }

    private fun releaseMediaSession() {
        try {
            mediaSession?.isActive = false
            mediaSession?.release()
        } catch (e: Exception) {
            Log.e(TAG, "❌ [MEDIA_SESSION] Release error: ${e.message}")
        }
        mediaSession = null
    }

    private var appContext: Context? = null

    private fun prepareOutput(context: Context) {
        stop()
        appContext = context.applicationContext
        registerVolumeReceiver(context.applicationContext)
        setupMediaSession(context.applicationContext)
    }

    /**
     * Play adhan for the specified prayer
     * @param context Application context
     * @param prayerName Name of the prayer (Fajr, Dhuhr, Asr, Maghrib, Isha)
     */
    @Synchronized
    fun play(context: Context, prayerName: String) {
        Log.d(TAG, "═════════════════════════════════════")
        Log.d(TAG, "🎵 [ADHAN PLAY] Requested for: $prayerName")
        Log.d(TAG, "🔒 [LOCK] Acquired playback lock")

        val adhanEnabled = FlutterPrefs.getBoolean(context, "adhan_enabled", true)

        if (!adhanEnabled) {
            Log.w(TAG, "❌ [ADHAN] DISABLED - Not playing for $prayerName")
            return
        }
        Log.d(TAG, "✅ [ADHAN] Enabled - Proceeding with playback")

        prepareOutput(context)

        // Resolve selected reciter
        val selectedId = FlutterPrefs.getString(context, "selected_adhan_id", "")
        val reciterFile = AdhanFiles.resolve(selectedId, AdhanFiles.adhansDir(context))
        if (reciterFile != null) {
            Log.d(TAG, "📁 [CUSTOM ADHAN] Resolved: ${reciterFile.path}")
            vibrate(context)
            if (playCustomAdhan(context, reciterFile.path, prayerName)) {
                Log.d(TAG, "✅ [ADHAN] Custom adhan playing successfully")
                return
            }
            Log.w(TAG, "⚠️ [CUSTOM ADHAN] Failed, falling back to built-in")
        } else {
            Log.d(TAG, "📦 [BUILT-IN ADHAN] No custom adhan set (id='$selectedId')")
        }

        // Vibrate before playing adhan
        vibrate(context)

        // Try to play adhan - first specific, then default
        val filesToTry = listOf(
            adhanFiles[prayerName] ?: defaultAdhan,  // Prayer-specific file
            defaultAdhan  // Default adhan as fallback
        ).distinct()  // Remove duplicates if they're the same

        Log.d(TAG, "📋 [FILES] Trying: ${filesToTry.joinToString(", ")}")

        var playedSuccessfully = false

        for (fileName in filesToTry) {
            if (playAdhanFile(context, fileName, prayerName)) {
                playedSuccessfully = true
                break
            }
        }

        // If all files failed, play default notification sound
        if (!playedSuccessfully) {
            Log.e(TAG, "❌ [ADHAN] All files failed - using default notification")
            playDefaultSound(context)
        }

        Log.d(TAG, "✅ [ADHAN PLAY] play() method COMPLETED for $prayerName - playedSuccessfully=$playedSuccessfully")
        Log.d(TAG, "🔓 [LOCK] Releasing playback lock")
        Log.d(TAG, "═════════════════════════════════════")
    }

    @Synchronized
    fun previewAdhan(context: Context, id: String): Boolean {
        if (!FlutterPrefs.getBoolean(context, "adhan_enabled", true)) {
            Log.w(TAG, "❌ [PREVIEW] Adhan disabled — not previewing")
            return false
        }
        val file = AdhanFiles.resolve(id, AdhanFiles.adhansDir(context))
        if (file == null) {
            Log.w(TAG, "⚠️ [PREVIEW] Reciter '$id' not resolved — not previewing")
            return false
        }
        prepareOutput(context)
        vibrate(context)
        return playCustomAdhan(context, file.path, "Fajr")
    }

    /**
     * Play a custom adhan file from storage
     * @return true if successful, false otherwise
     */
    private fun playCustomAdhan(context: Context, filePath: String, prayerName: String): Boolean {
        Log.d(TAG, "📂 [CUSTOM] Attempting: $filePath")

        return try {
            mediaPlayer = MediaPlayer()
            mediaPlayer?.setAudioAttributes(ADHAN_ATTRIBUTES)
            mediaPlayer?.setOnCompletionListener {
                Log.d(TAG, "✅ [CUSTOM] Playback completed for $prayerName")
                releasePlayer()
            }
            mediaPlayer?.setOnErrorListener { _, what, extra ->
                Log.e(TAG, "❌ [CUSTOM] Error - what=$what, extra=$extra")
                releasePlayer()
                true
            }

            mediaPlayer?.setDataSource(filePath)
            mediaPlayer?.prepare()
            mediaPlayer?.start()

            currentPrayer = prayerName
            Log.d(TAG, "✅ [CUSTOM] NOW PLAYING for $prayerName")
            true

        } catch (e: IOException) {
            Log.e(TAG, "❌ [CUSTOM] IO Error: ${e.message}")
            releasePlayer()
            false
        } catch (e: Exception) {
            Log.e(TAG, "❌ [CUSTOM] Error: ${e.message}")
            releasePlayer()
            false
        }
    }

    /**
     * Try to play a specific adhan file
     * @return true if successful, false otherwise
     */
    private fun playAdhanFile(context: Context, fileName: String, prayerName: String): Boolean {
        Log.d(TAG, "📂 [BUILT-IN] Trying: $fileName for $prayerName")

        try {
            mediaPlayer = MediaPlayer()
            mediaPlayer?.setAudioAttributes(ADHAN_ATTRIBUTES)
            mediaPlayer?.setOnCompletionListener {
                Log.d(TAG, "✅ [BUILT-IN] Playback completed for $prayerName")
                releasePlayer()
            }
            mediaPlayer?.setOnErrorListener { _, what, extra ->
                Log.e(TAG, "❌ [BUILT-IN] Error - what=$what, extra=$extra")
                releasePlayer()
                true
            }

            // Try to load from resources (res/raw folder) first
            val resourceName = fileName.substringBeforeLast('.')
            val resourceId = context.resources.getIdentifier(
                resourceName,
                "raw",
                context.packageName
            )

            if (resourceId != 0) {
                // File found in res/raw
                Log.d(TAG, "✅ [BUILT-IN] Found in res/raw/$fileName")
                val assetFileDescriptor = context.resources.openRawResourceFd(resourceId)
                mediaPlayer?.setDataSource(assetFileDescriptor.fileDescriptor, assetFileDescriptor.startOffset, assetFileDescriptor.declaredLength)
                assetFileDescriptor.close()

                mediaPlayer?.prepare()
                mediaPlayer?.start()

                currentPrayer = prayerName
                Log.d(TAG, "✅ [BUILT-IN] NOW PLAYING for $prayerName from $fileName")
                return true
            } else {
                Log.w(TAG, "❌ [BUILT-IN] NOT FOUND in res/raw: $fileName")
                mediaPlayer?.release()
                mediaPlayer = null
                return false
            }

        } catch (e: IOException) {
            Log.e(TAG, "❌ [BUILT-IN] IO Error loading $fileName: ${e.message}")
            releasePlayer()
            return false
        } catch (e: Exception) {
            Log.e(TAG, "❌ [BUILT-IN] Error playing $fileName: ${e.message}")
            releasePlayer()
            return false
        }
    }

    /**
     * Stop the currently playing adhan
     */
    fun stop() {
        if (mediaPlayer?.isPlaying == true) {
            Log.d(TAG, "⏹️ [ADHAN] STOPPING playback for $currentPrayer")
            mediaPlayer?.stop()
        }
        releasePlayer()
    }

    /**
     * Release the MediaPlayer and volume receiver
     */
    private fun releasePlayer() {
        mediaPlayer?.release()
        mediaPlayer = null
        currentPrayer = null

        // Unregister volume receiver
        try {
            volumeReceiver?.let {
                appContext?.unregisterReceiver(it)
            }
        } catch (e: Exception) {
            Log.e(TAG, "❌ [VOLUME RECEIVER] Unregister error: ${e.message}")
        }
        volumeReceiver = null
        appContext = null

        // Release media session
        releaseMediaSession()
    }

    /**
     * Vibrate device before playing adhan
     */
    private fun vibrate(context: Context) {
        try {
            val vibrator = if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.S) {
                val vibratorManager = context.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as android.os.VibratorManager
                vibratorManager.defaultVibrator
            } else {
                @Suppress("DEPRECATION")
                context.getSystemService(Context.VIBRATOR_SERVICE) as Vibrator
            }

            if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.O) {
                vibrator.vibrate(
                    VibrationEffect.createWaveform(longArrayOf(0, 500, 200, 500), -1)
                )
            } else {
                @Suppress("DEPRECATION")
                vibrator.vibrate(longArrayOf(0, 500, 200, 500), -1)
            }
        } catch (e: Exception) {
            Log.e(TAG, "Error vibrating", e)
        }
    }

    /**
     * Play default notification sound as fallback
     */
    private fun playDefaultSound(context: Context) {
        try {
            val player = MediaPlayer()
            player.setAudioAttributes(ADHAN_ATTRIBUTES)
            player.setDataSource(context, android.provider.Settings.System.DEFAULT_NOTIFICATION_URI)
            player.prepare()
            player.start()
            mediaPlayer = player   // stop() and isPlaying() can now reach the fallback player
            player.setOnCompletionListener {
                if (mediaPlayer == player) mediaPlayer = null
                player.release()
            }
            Log.d(TAG, "Played default notification sound as fallback")
        } catch (e: Exception) {
            Log.e(TAG, "Error playing default sound", e)
        }
    }

    /**
     * Check if adhan is currently playing
     */
    fun isPlaying(): Boolean {
        return mediaPlayer?.isPlaying == true
    }

    /**
     * Get the current prayer name being played
     */
    fun getCurrentPrayer(): String? {
        return currentPrayer
    }
}
