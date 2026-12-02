package com.remotetunes.remote_tunes

import android.media.audiofx.AudioEffect
import android.media.audiofx.BassBoost
import android.media.audiofx.Virtualizer
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Android's own bass boost and stereo widening (the virtualizer), attached to a player's audio
 * session. They are kept apart from the equalizer (see DynamicsSupport): nothing is attached while a
 * strength is 0, so a phone where they are never used sounds exactly as before. A phone that refuses
 * one is reported, and that one is left off.
 */
class EffectsSupport(messenger: BinaryMessenger) : MethodChannel.MethodCallHandler {

    private val channel = MethodChannel(messenger, "remotetunes/effects")
    private val boosts = HashMap<Int, BassBoost>() // session -> effect
    private val widens = HashMap<Int, Virtualizer>()

    init {
        channel.setMethodCallHandler(this)
    }

    fun dispose() {
        for (s in boosts.keys.toList()) releaseBoost(s)
        for (s in widens.keys.toList()) releaseWiden(s)
        channel.setMethodCallHandler(null)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "supported" -> result.success(supported())
            "set" -> {
                val session = call.argument<Int>("session") ?: 0
                val bass = (call.argument<Int>("bass") ?: 0).coerceIn(0, 1000)
                val width = (call.argument<Int>("width") ?: 0).coerceIn(0, 1000)
                result.success(
                    mapOf(
                        "bass" to setBass(session, bass),
                        "width" to setWidth(session, width),
                    ),
                )
            }
            "release" -> {
                val session = call.argument<Int>("session") ?: 0
                releaseBoost(session)
                releaseWiden(session)
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    /** Which of the two this phone has at all. */
    private fun supported(): Map<String, Boolean> {
        var bass = false
        var width = false
        try {
            for (d in AudioEffect.queryEffects() ?: emptyArray()) {
                if (d.type == AudioEffect.EFFECT_TYPE_BASS_BOOST) bass = true
                if (d.type == AudioEffect.EFFECT_TYPE_VIRTUALIZER) width = true
            }
        } catch (_: Exception) {
        }
        return mapOf("bass" to bass, "width" to width)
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
