package com.remotetunes.remote_tunes

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * After the app updated itself, Android has closed it (and on a TV its install screen went with it). When the update was
 * started from the app (update_controller.dart sets "update_reopen"), the app opens again by itself. Android 10 and up may
 * not let it open from here: then it is opened by hand as before, and says it was updated.
 */
class UpdatedReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_MY_PACKAGE_REPLACED) return
        val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        if (!prefs.getBoolean("flutter.update_reopen", false)) return
        prefs.edit().putBoolean("flutter.update_reopen", false).apply()
        val pm = context.packageManager
        val open = pm.getLeanbackLaunchIntentForPackage(context.packageName)
            ?: pm.getLaunchIntentForPackage(context.packageName)
            ?: return
        try {
            context.startActivity(open.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        } catch (_: Exception) {
        }
    }
}
