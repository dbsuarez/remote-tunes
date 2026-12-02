package com.remotetunes.remote_tunes

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.provider.OpenableColumns
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * "Open with": an audio file another app handed to RemoteTunes. A `content://` address cannot be
 * played directly, so the file is copied to the app's cache and Dart gets the path of the copy.
 */
class OpenWithSupport(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "remotetunes/open_with")

    /** Set when the app was started by the file, until Dart asks for it. */
    private var pending: String? = null

    init {
        channel.setMethodCallHandler { call, result ->
            if (call.method == "initial") {
                result.success(pending)
                pending = null
            } else {
                result.notImplemented()
            }
        }
        pending = copyOf(activity.intent)
    }

    /** The app was already running when the file was opened. */
    fun onNewIntent(intent: Intent) {
        val path = copyOf(intent) ?: return
        channel.invokeMethod("opened", path)
    }

    private fun copyOf(intent: Intent?): String? {
        if (intent == null || intent.action != Intent.ACTION_VIEW) return null
        val uri = intent.data ?: return null
        // Handled once: not again when the screen is turned or the app comes back.
        intent.action = Intent.ACTION_MAIN
        return try {
            val folder = File(activity.cacheDir, "opened")
            folder.deleteRecursively()
            folder.mkdirs()
            val target = File(folder, safeName(uri))
            val input = activity.contentResolver.openInputStream(uri) ?: return null
            input.use { source -> target.outputStream().use { source.copyTo(it) } }
            target.absolutePath
        } catch (e: Exception) {
            null
        }
    }

    private fun safeName(uri: Uri): String {
        var name: String? = null
        if (uri.scheme == "content") {
            activity.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use {
                if (it.moveToFirst()) name = it.getString(0)
            }
        }
        val raw = name ?: uri.lastPathSegment ?: "song"
        val clean = raw.substringAfterLast('/').replace(Regex("[\\:*?\"<>|]"), "_").trim()
        return if (clean.isEmpty()) "song" else clean
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
    }
}
