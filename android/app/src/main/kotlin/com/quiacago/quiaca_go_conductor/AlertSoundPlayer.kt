package com.quiacago.quiaca_go_conductor

import android.content.Context
import android.media.AudioAttributes
import android.media.MediaPlayer

object AlertSoundPlayer {
    private var player: MediaPlayer? = null

    @Synchronized
    fun play(context: Context): Boolean {
        stop()
        val sound = MediaPlayer.create(context.applicationContext, R.raw.quiacago_alert)
            ?: return false
        sound.setAudioAttributes(
            AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_ASSISTANCE_SONIFICATION)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build()
        )
        player = sound
        sound.setOnCompletionListener { completed ->
            completed.release()
            synchronized(this) {
                if (player === completed) player = null
            }
        }
        return try {
            sound.start()
            true
        } catch (_: IllegalStateException) {
            sound.release()
            player = null
            false
        }
    }

    @Synchronized
    private fun stop() {
        player?.runCatching { release() }
        player = null
    }
}
