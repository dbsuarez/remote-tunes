package com.remotetunes.remote_tunes

import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * The admin's "Hide the other icons": the RemoteTunes and Ambience icons are taken off the home screen and the app drawer
 * (the Party icon stays), and put back. Android keeps the choice, also after an update.
 */
class IconSupport(private val context: Context, messenger: BinaryMessenger, private val startedFor: () -> String? = { null }) {
    private val channel = MethodChannel(messenger, "remotetunes/icons")
    private val others = listOf(".MainActivity", ".AmbienceIcon")

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "setHidden" -> {
                    val hidden = call.argument<Boolean>("hidden") ?: false
                    try {
                        val state = if (hidden) PackageManager.COMPONENT_ENABLED_STATE_DISABLED else PackageManager.COMPONENT_ENABLED_STATE_DEFAULT
                        for (name in others) {
                            context.packageManager.setComponentEnabledSetting(ComponentName(context.packageName, context.packageName + name), state, PackageManager.DONT_KILL_APP)
                        }
                        result.success(true)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                }
                "hidden" -> {
                    val s = context.packageManager.getComponentEnabledSetting(ComponentName(context.packageName, context.packageName + ".MainActivity"))
                    result.success(s == PackageManager.COMPONENT_ENABLED_STATE_DISABLED)
                }
                // Which home-screen icon started the app (asked once, at start), so the first screen can be the right one.
                "startedFor" -> result.success(startedFor())
                else -> result.notImplemented()
            }
        }
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
    }
}
