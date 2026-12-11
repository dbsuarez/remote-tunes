package com.remotetunes.remote_tunes

import android.content.Context
import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

/**
 * A small picture of a video, for the list of background videos. Made once and kept in the app's cache (a changed video gets a
 * new one).
 */
class ThumbSupport(context: Context, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "remotetunes/thumbs")
    private val worker = Executors.newFixedThreadPool(2)
    private val main = Handler(Looper.getMainLooper())
    private val folder = File(context.cacheDir, "video_thumbs")

    init {
        channel.setMethodCallHandler { call, result ->
            val path = call.argument<String>("path")
            if (call.method != "video" || path == null) {
                result.notImplemented()
                return@setMethodCallHandler
            }
            worker.execute {
                val made = try {
                    thumb(path)
                } catch (_: Throwable) {
                    null // A video this phone cannot open shows a plain picture instead.
                }
                main.post { result.success(made) }
            }
        }
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        worker.shutdown()
    }

    private fun thumb(path: String): String? {
        val file = File(path)
        val kept = File(folder, "${"$path|${file.length()}|${file.lastModified()}".hashCode().toUInt()}_${file.length()}.jpg")
        if (kept.length() > 0) return kept.path
        val reader = MediaMetadataRetriever()
        try {
            reader.setDataSource(path)
            val ms = reader.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 0L
            // A little way in: the first picture is often black.
            val at = minOf(ms / 4, 8000L) * 1000
            val w = reader.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)?.toIntOrNull() ?: 0
            val h = reader.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)?.toIntOrNull() ?: 0
            val sync = MediaMetadataRetriever.OPTION_CLOSEST_SYNC
            var picture: Bitmap? = null
            if (Build.VERSION.SDK_INT >= 27 && w > 0 && h > 0) {
                picture = reader.getScaledFrameAtTime(at, sync, WIDTH, maxOf(1, WIDTH * h / w))
            }
            picture = picture ?: reader.getFrameAtTime(at, sync) ?: reader.frameAtTime ?: return null
            if (picture.width > WIDTH) {
                picture = Bitmap.createScaledBitmap(picture, WIDTH, maxOf(1, WIDTH * picture.height / picture.width), true)
            }
            folder.mkdirs()
            val part = File.createTempFile("thumb", ".part", folder)
            part.outputStream().use { picture.compress(Bitmap.CompressFormat.JPEG, 80, it) }
            return if (part.renameTo(kept)) kept.path else null
        } finally {
            reader.release()
        }
    }

    companion object {
        private const val WIDTH = 400
    }
}
