package com.remotetunes.remote_tunes

import android.app.UiModeManager
import android.content.Context
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.os.Build
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** Says whether this device is a television (Android TV / Google TV), and what it is called, for the TV screen mode. */
class TvSupport(private val context: Context, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "remotetunes/tv")

    init {
        channel.setMethodCallHandler { call, result ->
            if (call.method != "info") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val ui = context.getSystemService(Context.UI_MODE_SERVICE) as? UiModeManager
            val tv = context.packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK) ||
                ui?.currentModeType == Configuration.UI_MODE_TYPE_TELEVISION
            result.success(mapOf("tv" to tv, "name" to Build.MODEL))
        }
    }
}
