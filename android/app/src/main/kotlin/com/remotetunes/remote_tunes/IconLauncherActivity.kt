package com.remotetunes.remote_tunes

import android.app.Activity
import android.content.Intent
import android.os.Bundle

/**
 * The extra home-screen icons ("Party" and "Ambience"). Each is an alias of this tiny screen, which hands the choice
 * to the one real screen (MainActivity) the same way a held-icon shortcut does, and goes away. Starting MainActivity
 * itself keeps one app running: an alias of it would start a second copy beside the first.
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
        val open = Intent(this, MainActivity::class.java)
            .setAction(Intent.ACTION_RUN)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        // The key the shortcuts library (quick_actions) reads, so Dart hears it like any other shortcut.
        if (type != null) open.putExtra("some unique action key", type)
        startActivity(open)
        finish()
        overridePendingTransition(0, 0)
    }
}
