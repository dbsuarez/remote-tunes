package com.remotetunes.remote_tunes

import android.app.Activity
import android.app.PictureInPictureParams
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.util.Rational
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * The small floating window ("picture in picture", Android 8 and later): the karaoke stage keeps playing in it when the app
 * is left. Dart says when it is wanted ("set": go into it by itself on Home, and the shape) and can ask for it at once ("enter");
 * it is told when the window comes and goes ("changed"), and just before it comes ("entering": the stage keeps its full-screen
 * layout, only smaller, instead of being laid out again for a stamp-sized screen). It can ask whether the window is there now
 * ("state": the "changed" notice does not always come on every phone) and come back to the full screen ("expand").
 */
class PipSupport(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "remotetunes/pip")

    /** Go into the small window by itself when Home is pressed. */
    private var auto = false
    private var ratio = Rational(16, 9)

    val available: Boolean
        get() = Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            activity.packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "available" -> result.success(available)
                "set" -> {
                    auto = call.argument<Boolean>("auto") ?: false
                    ratioOf(call.argument<Int>("w"), call.argument<Int>("h"))
                    apply()
                    result.success(null)
                }
                "enter" -> {
                    ratioOf(call.argument<Int>("w"), call.argument<Int>("h"))
                    result.success(enter())
                }
                "state" -> result.success(inPip())
                "expand" -> result.success(expand())
                else -> result.notImplemented()
            }
        }
    }

    /** Android allows shapes between 1:2.39 and 2.39:1 only. */
    private fun ratioOf(w: Int?, h: Int?) {
        if (w == null || h == null || w <= 0 || h <= 0) return
        val r = w.toDouble() / h
        ratio = when {
            r > 2.39 -> Rational(239, 100)
            r < 1 / 2.39 -> Rational(100, 239)
            else -> Rational(w, h)
        }
    }

    private fun params(): PictureInPictureParams? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return null
        val b = PictureInPictureParams.Builder().setAspectRatio(ratio)
        // Android 12 and later go into it by themselves (smoothly, as Home is pressed); older ones are asked in onUserLeaveHint.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) b.setAutoEnterEnabled(auto).setSeamlessResizeEnabled(false)
        return b.build()
    }

    private fun apply() {
        if (!available) return
        try {
            params()?.let { activity.setPictureInPictureParams(it) }
        } catch (_: Exception) {
        }
    }

    private fun enter(): Boolean {
        if (!available) return false
        channel.invokeMethod("entering", null)
        val ok = try {
            params()?.let { activity.enterPictureInPictureMode(it) } ?: false
        } catch (_: Exception) {
            false
        }
        if (!ok) channel.invokeMethod("changed", false)
        return ok
    }

    private fun inPip(): Boolean = Build.VERSION.SDK_INT >= Build.VERSION_CODES.N && activity.isInPictureInPictureMode

    /** Back to the full screen (a tap on the small window that reached the app: some phones give it no menu then). */
    private fun expand(): Boolean {
        if (!inPip()) return false
        return try {
            activity.startActivity(
                Intent(activity, activity.javaClass).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_REORDER_TO_FRONT),
            )
            true
        } catch (_: Exception) {
            false
        }
    }

    /** Home was pressed (or the app was left another way by the user): Android 8 to 11 go into the window here; 12 and later
     *  go by themselves. Either way the stage hears it first. */
    fun onUserLeaveHint() {
        if (!auto || !available) return
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) enter() else channel.invokeMethod("entering", null)
    }

    fun onModeChanged(inPip: Boolean) {
        channel.invokeMethod("changed", inPip)
    }

    fun dispose() {
        auto = false
        apply()
        channel.setMethodCallHandler(null)
    }
}
