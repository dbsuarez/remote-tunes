package com.remotetunes.remote_tunes

import android.app.Activity
import android.speech.tts.TextToSpeech
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** Says a line with the phone's own voice (the party stage announces the next singer). Nothing is downloaded or sent anywhere. */
class SpeechSupport(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "remotetunes/speech")
    private var tts: TextToSpeech? = null
    private var ready = false
    private var waiting: String? = null

    init {
        channel.setMethodCallHandler { call, result ->
            if (call.method == "say") {
                say(call.arguments as? String ?: "")
                result.success(null)
            } else {
                result.notImplemented()
            }
        }
    }

    private fun say(text: String) {
        if (text.isBlank()) return
        val engine = tts
        if (engine == null) {
            waiting = text
            tts = TextToSpeech(activity.applicationContext) { status ->
                ready = status == TextToSpeech.SUCCESS
                val line = waiting
                waiting = null
                if (ready && line != null) tts?.speak(line, TextToSpeech.QUEUE_FLUSH, null, "announce")
            }
        } else if (ready) {
            engine.speak(text, TextToSpeech.QUEUE_FLUSH, null, "announce")
        }
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        tts?.stop()
        tts?.shutdown()
        tts = null
    }
}
