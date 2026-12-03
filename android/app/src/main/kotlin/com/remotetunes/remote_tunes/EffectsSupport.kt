package com.remotetunes.remote_tunes

import android.media.audiofx.AudioEffect
import android.media.audiofx.BassBoost
import android.media.audiofx.PresetReverb
import android.media.audiofx.Virtualizer
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.UUID

/**
 * Android's own bass boost, stereo widening (the virtualizer) and room reverb, attached to a player's audio
 * session. They are kept apart from the equalizer (see DynamicsSupport): nothing is attached while a
 * strength is 0, so a phone where they are never used sounds exactly as before. A phone that refuses
 * one is reported, and that one is left off.
 */
class EffectsSupport(messenger: BinaryMessenger) : MethodChannel.MethodCallHandler {

    private companion object {
        val PRESET_REVERB: UUID = UUID.fromString("47382d60-ddd8-11db-bf3a-0002a5d5c51b")
    }

    private val channel = MethodChannel(messenger, "remotetunes/effects")
    private val boosts = HashMap<Int, BassBoost>() // session -> effect
    private val widens = HashMap<Int, Virtualizer>()
    private val rooms = HashMap<Int, PresetReverb>()

    init {
        channel.setMethodCallHandler(this)
    }

    fun dispose() {
        for (s in boosts.keys.toList()) releaseBoost(s)
        for (s in widens.keys.toList()) releaseWiden(s)
        for (s in rooms.keys.toList()) releaseRoom(s)
        channel.setMethodCallHandler(null)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "supported" -> result.success(supported())
            "set" -> {
                val session = call.argument<Int>("session") ?: 0
                val bass = (call.argument<Int>("bass") ?: 0).coerceIn(0, 1000)
                val width = (call.argument<Int>("width") ?: 0).coerceIn(0, 1000)
                val reverb = (call.argument<Int>("reverb") ?: 0).coerceIn(0, 6)
                result.success(
                    mapOf(
                        "bass" to setBass(session, bass),
                        "width" to setWidth(session, width),
                        "reverb" to setRoom(session, reverb),
                    ),
                )
            }
            "release" -> {
                val session = call.argument<Int>("session") ?: 0
                releaseBoost(session)
                releaseWiden(session)
                releaseRoom(session)
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    /** Which of the two this phone has at all. */
    private fun supported(): Map<String, Boolean> {
        var bass = false
        var width = false
        var reverb = false
        try {
            for (d in AudioEffect.queryEffects() ?: emptyArray()) {
                if (d.type == AudioEffect.EFFECT_TYPE_BASS_BOOST) bass = true
                if (d.type == AudioEffect.EFFECT_TYPE_VIRTUALIZER) width = true
                if (d.type == PRESET_REVERB) reverb = true
            }
        } catch (_: Exception) {
        }
        return mapOf("bass" to bass, "width" to width, "reverb" to reverb)
    }

    /** True when off, or on and working; false when it was asked for and this phone refused. */
    private fun setBass(session: Int, strength: Int): Boolean {
        if (strength == 0) {
            releaseBoost(session)
            return true
        }
        if (session <= 0) return false
        return try {
            var effect = boosts[session]
            if (effect == null) {
                effect = BassBoost(0, session)
                boosts[session] = effect
            }
            if (!effect.strengthSupported) {
                releaseBoost(session)
                return false
            }
            effect.setStrength(strength.toShort())
            effect.enabled = true
            true
        } catch (e: Exception) {
            releaseBoost(session)
            false
        }
    }

    private fun setWidth(session: Int, strength: Int): Boolean {
        if (strength == 0) {
            releaseWiden(session)
            return true
        }
        if (session <= 0) return false
        return try {
            var effect = widens[session]
            if (effect == null) {
                effect = Virtualizer(0, session)
                widens[session] = effect
            }
            if (!effect.strengthSupported) {
                releaseWiden(session)
                return false
            }
            effect.setStrength(strength.toShort())
            effect.enabled = true
            true
        } catch (e: Exception) {
            releaseWiden(session)
            false
        }
    }

    /**
     * A room sound: 1 small room, 2 medium room, 3 large room, 4 medium hall, 5 large hall, 6 plate; 0 is off.
     * Android's preset reverb is made to be an auxiliary effect, so a phone may take it and still play
     * nothing different; that cannot be detected from here.
     */
    private fun setRoom(session: Int, preset: Int): Boolean {
        if (preset == 0) {
            releaseRoom(session)
            return true
        }
        if (session <= 0) return false
        return try {
            var effect = rooms[session]
            if (effect == null) {
                effect = PresetReverb(0, session)
                rooms[session] = effect
            }
            effect.preset = preset.toShort()
            effect.enabled = true
            true
        } catch (e: Exception) {
            releaseRoom(session)
            false
        }
    }

    private fun releaseRoom(session: Int) {
        try {
            rooms.remove(session)?.release()
        } catch (_: Exception) {
        }
    }

    private fun releaseBoost(session: Int) {
        try {
            boosts.remove(session)?.release()
        } catch (_: Exception) {
        }
    }

    private fun releaseWiden(session: Int) {
        try {
            widens.remove(session)?.release()
        } catch (_: Exception) {
        }
    }
}
