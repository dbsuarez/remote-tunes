package com.remotetunes.remote_tunes

import android.media.AudioFormat
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.nio.ByteOrder
import java.util.concurrent.Executors
import kotlin.math.PI
import kotlin.math.log10
import kotlin.math.pow
import kotlin.math.tan

/**
 * Measures how loud a song is (integrated loudness in LUFS, ITU-R BS.1770 / EBU R128: K-weighting,
 * 400 ms blocks, quiet parts left out), for songs whose files carry no Replay Gain tag. The file is only
 * read and decoded; nothing is changed or sent anywhere. One file at a time, off the main thread.
 */
class LoudnessSupport(messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "remotetunes/loudness")
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    init {
        channel.setMethodCallHandler { call, result ->
            val path = call.argument<String>("path")
            if (call.method != "measure" || path == null) {
                result.notImplemented()
                return@setMethodCallHandler
            }
            worker.execute {
                val lufs = try {
                    measure(path)
                } catch (_: Exception) {
                    null // A file that cannot be read this way is simply left without a measurement.
                }
                main.post { result.success(lufs) }
            }
        }
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        worker.shutdown()
    }

    /** One second-order filter section (direct form II transposed). */
    private class Biquad(val b0: Double, val b1: Double, val b2: Double, val a1: Double, val a2: Double) {
        private var z1 = 0.0
        private var z2 = 0.0

        fun next(x: Double): Double {
            val y = b0 * x + z1
            z1 = b1 * x - a1 * y + z2
            z2 = b2 * x - a2 * y
            return y
        }
    }

    /** The two K-weighting stages for one channel at [rate] Hz. */
    private fun kWeighting(rate: Int): Pair<Biquad, Biquad> {
        // Stage 1: the head's high shelf.
        var g = 3.999843853973347
        var q = 0.7071752369554196
        var k = tan(PI * 1681.9744509555319 / rate)
        val vh = 10.0.pow(g / 20.0)
        val vb = vh.pow(0.4996667741545416)
        var a0 = 1.0 + k / q + k * k
        val shelf = Biquad(
            (vh + vb * k / q + k * k) / a0,
            2.0 * (k * k - vh) / a0,
            (vh - vb * k / q + k * k) / a0,
            2.0 * (k * k - 1.0) / a0,
            (1.0 - k / q + k * k) / a0,
        )
        // Stage 2: a high-pass that leaves out the very low notes.
        q = 0.5003270373253953
        k = tan(PI * 38.13547087613982 / rate)
        a0 = 1.0 + k / q + k * k
        val high = Biquad(1.0, -2.0, 1.0, 2.0 * (k * k - 1.0) / a0, (1.0 - k / q + k * k) / a0)
        return Pair(shelf, high)
    }

    /** LUFS of the whole file, or null for silence or a file that could not be decoded in time. */
    private fun measure(path: String): Double? {
        val extractor = MediaExtractor()
        try {
            extractor.setDataSource(path)
            val track = (0 until extractor.trackCount).firstOrNull {
                extractor.getTrackFormat(it).getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true
            } ?: return null
            val format = extractor.getTrackFormat(track)
            extractor.selectTrack(track)
            val codec = MediaCodec.createDecoderByType(format.getString(MediaFormat.KEY_MIME)!!)
            try {
                codec.configure(format, null, null, 0)
                codec.start()
                return decode(extractor, codec, format)
            } finally {
                codec.release()
            }
        } finally {
            extractor.release()
        }
    }

    private fun decode(extractor: MediaExtractor, codec: MediaCodec, format: MediaFormat): Double? {
        val info = MediaCodec.BufferInfo()
        var rate = format.getInteger(MediaFormat.KEY_SAMPLE_RATE)
        var channels = format.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
        var floats = false
        var filters = Array(channels) { kWeighting(rate) }
        // How much each channel counts: surround channels a little more, the bass channel not at all.
        fun weight(c: Int) = if (channels < 6) 1.0 else when (c) { 3 -> 0.0; 4, 5 -> 1.41; else -> 1.0 }
        var step = rate / 10 // one tenth of a second
        var inStep = 0
        var sum = 0.0
        val steps = ArrayList<Double>() // the weighted energy of each tenth of a second
        var inputDone = false
        val deadline = SystemClock.elapsedRealtime() + 180_000
        while (SystemClock.elapsedRealtime() < deadline) {
            if (!inputDone) {
                val i = codec.dequeueInputBuffer(5_000)
                if (i >= 0) {
                    val size = extractor.readSampleData(codec.getInputBuffer(i)!!, 0)
                    if (size < 0) {
                        codec.queueInputBuffer(i, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                        inputDone = true
                    } else {
                        codec.queueInputBuffer(i, 0, size, extractor.sampleTime, 0)
                        extractor.advance()
                    }
                }
            }
            val o = codec.dequeueOutputBuffer(info, 5_000)
            if (o == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                val out = codec.outputFormat
                rate = out.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                channels = out.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                floats = out.containsKey(MediaFormat.KEY_PCM_ENCODING) &&
                    out.getInteger(MediaFormat.KEY_PCM_ENCODING) == AudioFormat.ENCODING_PCM_FLOAT
                filters = Array(channels) { kWeighting(rate) }
                step = rate / 10
            } else if (o >= 0) {
                if (info.size > 0) {
                    val buffer = codec.getOutputBuffer(o)!!.order(ByteOrder.nativeOrder())
                    buffer.position(info.offset)
                    buffer.limit(info.offset + info.size)
                    val shorts = if (floats) null else buffer.asShortBuffer()
                    val reals = if (floats) buffer.asFloatBuffer() else null
                    val count = (shorts?.limit() ?: reals!!.limit()) / channels
                    for (n in 0 until count) {
                        var frame = 0.0
                        for (c in 0 until channels) {
                            val raw = if (shorts != null) shorts.get(n * channels + c) / 32768.0 else reals!!.get(n * channels + c).toDouble()
                            val y = filters[c].second.next(filters[c].first.next(raw))
                            frame += weight(c) * y * y
                        }
                        sum += frame
                        if (++inStep == step) {
                            steps.add(sum / step)
                            sum = 0.0
                            inStep = 0
                        }
                    }
                }
                codec.releaseOutputBuffer(o, false)
                if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) return integrated(steps)
            }
        }
        return null // Took too long: better to leave the song as it is.
    }

    /** Integrated loudness from the energies of tenths of a second: 400 ms blocks, then the two gates. */
    private fun integrated(steps: List<Double>): Double? {
        if (steps.size < 4) return null
        fun lufs(energy: Double) = -0.691 + 10.0 * log10(energy)
        val blocks = ArrayList<Double>()
        for (i in 0..steps.size - 4) {
            blocks.add((steps[i] + steps[i + 1] + steps[i + 2] + steps[i + 3]) / 4.0)
        }
        // Silence and very quiet parts do not count.
        val loud = blocks.filter { it > 0.0 && lufs(it) > -70.0 }
        if (loud.isEmpty()) return null
        val relative = lufs(loud.average()) - 10.0
        val kept = loud.filter { lufs(it) > relative }
        if (kept.isEmpty()) return null
        return lufs(kept.average())
    }
}
