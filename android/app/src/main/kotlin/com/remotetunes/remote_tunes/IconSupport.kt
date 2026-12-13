package com.remotetunes.remote_tunes

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ShortcutInfo
import android.content.pm.ShortcutManager
import android.graphics.drawable.Icon
import android.os.Build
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
                // The admin puts an icon on the home screen again (Android asks the person first). False: this phone cannot.
                "pin" -> result.success(pin(call.argument<String>("which") ?: "app"))
                // Which home-screen icon started the app (asked once, at start), so the first screen can be the right one.
                "startedFor" -> result.success(startedFor())
                else -> result.notImplemented()
            }
        }
    }

    private fun pin(which: String): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
        return try {
            val manager = context.getSystemService(ShortcutManager::class.java) ?: return false
            if (!manager.isRequestPinShortcutSupported) return false
            val (alias, label, icon) = when (which) {
                "ambience" -> Triple(".AmbienceIcon", "Ambience", R.mipmap.ic_ambience)
                "party" -> Triple(".PartyIcon", "Party", R.mipmap.ic_party)
                else -> Triple(".MainActivity", "RemoteTunes", R.mipmap.ic_launcher)
            }
            val intent = Intent(Intent.ACTION_MAIN)
                .addCategory(Intent.CATEGORY_LAUNCHER)
                .setComponent(ComponentName(context.packageName, context.packageName + alias))
            val info = ShortcutInfo.Builder(context, "pin_$which")
                .setShortLabel(label)
                .setIcon(Icon.createWithResource(context, icon))
                .setIntent(intent)
                .build()
            manager.requestPinShortcut(info, null)
        } catch (e: Exception) {
            false
        }
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
    }
}
