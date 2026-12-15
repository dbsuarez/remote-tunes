package com.remotetunes.remote_tunes

import android.app.Activity
import android.content.Intent
import android.media.MediaScannerConnection
import android.net.Uri
import androidx.core.content.FileProvider
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * The party photos: shared with another app ("share": a copy of each goes in the app's cache, handed over through the file
 * provider), and the phone's gallery told about kept or deleted ones ("scan").
 */
class PhotoSupport(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "remotetunes/photos")

    init {
        channel.setMethodCallHandler { call, result ->
            val paths = call.argument<List<String>>("paths") ?: emptyList()
            when (call.method) {
                "share" -> result.success(share(paths))
                "scan" -> {
                    if (paths.isNotEmpty()) {
                        MediaScannerConnection.scanFile(activity.applicationContext, paths.toTypedArray(), null, null)
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun share(paths: List<String>): Boolean {
        return try {
            val dir = File(activity.cacheDir, "shared").apply { mkdirs() }
            // What was shared before is not needed any more.
            dir.listFiles()?.forEach { it.delete() }
            val uris = ArrayList<Uri>()
            for (p in paths) {
                val from = File(p)
                if (!from.exists()) continue
                val copy = File(dir, from.name)
                from.copyTo(copy, overwrite = true)
                uris.add(FileProvider.getUriForFile(activity, "${activity.packageName}.updates", copy))
            }
            if (uris.isEmpty()) return false
            val send = if (uris.size == 1) {
                Intent(Intent.ACTION_SEND).putExtra(Intent.EXTRA_STREAM, uris[0])
            } else {
                Intent(Intent.ACTION_SEND_MULTIPLE).putParcelableArrayListExtra(Intent.EXTRA_STREAM, uris)
            }
            send.type = "image/jpeg"
            send.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            activity.startActivity(Intent.createChooser(send, "Share the photos").addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION))
            true
        } catch (_: Exception) {
            false
        }
    }

    fun dispose() = channel.setMethodCallHandler(null)
}
