package com.remotetunes.remote_tunes

import android.app.Activity
import android.content.Intent
import android.os.Bundle

/**
 * The home-screen icons: RemoteTunes (named MainActivity, so icons already on home screens keep working), Party and Ambience.
 * Each is an alias of this tiny screen, which hands on to the one real screen (AppActivity) and goes away. An icon that is
 * an alias of AppActivity itself would start a second copy of the app beside the first; and an icon of its own can be hidden
 * (the admin's "Hide the other icons") without hiding the app.
 */
class IconLauncherActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val name = intent?.component?.className ?: ""
        val type = when {
            name.endsWith("PartyIcon") -> "party_icon"
            name.endsWith("AmbienceIcon") -> "ambience_icon"
            else -> null
        }
        val open = Intent(this, AppActivity::class.java)
            .setAction(intent?.action ?: Intent.ACTION_MAIN)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        // What came with it goes on (a held-icon shortcut's choice comes this way).
        intent?.extras?.let { open.putExtras(it) }
        // The key the shortcuts library (quick_actions) reads, so Dart hears it like any other shortcut.
        if (type != null) open.setAction(Intent.ACTION_RUN).putExtra("some unique action key", type)
        startActivity(open)
        finish()
        overridePendingTransition(0, 0)
    }
}
