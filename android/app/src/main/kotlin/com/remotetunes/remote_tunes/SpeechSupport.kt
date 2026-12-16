package com.remotetunes.remote_tunes

import android.app.Activity
import android.os.Handler
import android.os.Looper
import android.speech.tts.TextToSpeech
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** Says a line with the phone's own voice (the party stage announces the next singer). Nothing is downloaded or sent anywhere. */
class SpeechSupport(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "remotetunes/speech")
    private var tts: TextToSpeech? = null
    private var ready = false
    private var waiting: String? = null
    private var answer: ((Boolean) -> Unit)? = null
    private var failed = false

    init {
        channel.setMethodCallHandler { call, result ->
            if (call.method == "say") {
                say(call.arguments as? String ?: "") { result.success(it) }
            } else if (call.method == "idle") {
                idle(System.currentTimeMillis(), false) { result.success(it) }
            } else {
                result.notImplemented()
            }
        }
    }

    /** Tells whether there is a voice to say it with. */
    private fun say(text: String, done: (Boolean) -> Unit) {
        if (text.isBlank()) return done(true)
        val engine = tts
        if (engine == null) {
            waiting = text
            answer = done
            tts = TextToSpeech(activity.applicationContext) { status ->
                ready = status == TextToSpeech.SUCCESS
                val line = waiting
                waiting = null
                val tell = answer
                answer = null
                val said = ready && line != null && tts?.speak(line, TextToSpeech.QUEUE_FLUSH, null, "announce") == TextToSpeech.SUCCESS
                failed = !ready
                tell?.invoke(said)
            }
        } else if (ready) {
            done(engine.speak(text, TextToSpeech.QUEUE_FLUSH, null, "announce") == TextToSpeech.SUCCESS)
        } else if (failed) {
            done(false)
        } else {
            // Still getting ready: the newest is what is said.
            answer?.invoke(true)
            waiting = text
            answer = done
        }
    }

    private val handler = Handler(Looper.getMainLooper())

    /** Answers once the voice is quiet (at most ten seconds): whether it was talking. A line still being got ready counts. */
    private fun idle(since: Long, was: Boolean, done: (Boolean) -> Unit) {
        val talking = waiting != null || (tts?.isSpeaking == true)
        if (!talking || System.currentTimeMillis() - since > 10_000) return done(was || talking)
        handler.postDelayed({ idle(since, true, done) }, 100)
    }

    fun dispose() {
        handler.removeCallbacksAndMessages(null)
        channel.setMethodCallHandler(null)
        tts?.stop()
        tts?.shutdown()
        tts = null
    }
}
