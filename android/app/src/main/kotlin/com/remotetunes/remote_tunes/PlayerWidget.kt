package com.remotetunes.remote_tunes

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.view.KeyEvent
import android.widget.RemoteViews
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * The home-screen player: the song playing, its cover, and previous / play or pause / next. The app tells it what plays
 * (PlayerWidgetSupport); its buttons go to the app's media session, as a headset's would. When the app is not running the
 * widget opens it instead (a media button would have nothing to play).
 */
class PlayerWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) = draw(context, manager, ids)

    override fun onReceive(context: Context, intent: Intent) {
        val key = when (intent.action) {
            ACTION_PREV -> KeyEvent.KEYCODE_MEDIA_PREVIOUS
            ACTION_PLAY -> KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE
            ACTION_NEXT -> KeyEvent.KEYCODE_MEDIA_NEXT
            else -> null
        }
        if (key == null) {
            super.onReceive(context, intent)
            return
        }
        if (!alive) {
            // The app was closed since the widget was drawn: it is shown as closed, and a tap opens it.
            redraw(context)
            try {
                context.startActivity(openApp(context).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            } catch (_: Exception) {
            }
            return
        }
        for (action in intArrayOf(KeyEvent.ACTION_DOWN, KeyEvent.ACTION_UP)) {
            val button = Intent(Intent.ACTION_MEDIA_BUTTON)
                .setComponent(ComponentName(context, "com.ryanheise.audioservice.MediaButtonReceiver"))
                .putExtra(Intent.EXTRA_KEY_EVENT, KeyEvent(action, key))
            context.sendBroadcast(button)
        }
    }

    companion object {
        private const val ACTION_PREV = "com.remotetunes.widget.PREV"
        private const val ACTION_PLAY = "com.remotetunes.widget.PLAY"
        private const val ACTION_NEXT = "com.remotetunes.widget.NEXT"

        /** The app runs in this process and has told the widget what plays. */
        @Volatile var alive = false
        private var title = ""
        private var artist = ""
        private var playing = false
        private var art: String? = null

        fun show(context: Context, title: String, artist: String, playing: Boolean, art: String?) {
            alive = true
            this.title = title
            this.artist = artist
            this.playing = playing
            this.art = art
            redraw(context)
        }

        fun redraw(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(ComponentName(context, PlayerWidget::class.java))
            if (ids.isNotEmpty()) draw(context, manager, ids)
        }

        private fun openApp(context: Context): Intent =
            context.packageManager.getLaunchIntentForPackage(context.packageName) ?: Intent(context, MainActivity::class.java)

        private fun pending(context: Context, action: String, code: Int): PendingIntent =
            PendingIntent.getBroadcast(
                context, code,
                Intent(context, PlayerWidget::class.java).setAction(action),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )

        private fun cover(path: String?): Bitmap? {
            if (path == null || !File(path).exists()) return null
            return try {
                val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                BitmapFactory.decodeFile(path, bounds)
                var sample = 1
                while (bounds.outWidth / (sample * 2) >= 160 && bounds.outHeight / (sample * 2) >= 160) sample *= 2
                BitmapFactory.decodeFile(path, BitmapFactory.Options().apply { inSampleSize = sample })
            } catch (_: Exception) {
                null
            }
        }

        private fun draw(context: Context, manager: AppWidgetManager, ids: IntArray) {
            val views = RemoteViews(context.packageName, R.layout.player_widget)
            val open = PendingIntent.getActivity(context, 10, openApp(context), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
            views.setOnClickPendingIntent(R.id.widget_text, open)
            views.setOnClickPendingIntent(R.id.widget_art, open)
            val known = alive && title.isNotEmpty()
            views.setTextViewText(R.id.widget_title, if (known) title else "RemoteTunes")
            views.setTextViewText(R.id.widget_artist, if (known) artist else if (alive) "Nothing is playing" else "Tap to open")
            views.setImageViewResource(R.id.widget_play, if (known && playing) android.R.drawable.ic_media_pause else android.R.drawable.ic_media_play)
            val bitmap = if (known) cover(art) else null
            if (bitmap != null) views.setImageViewBitmap(R.id.widget_art, bitmap) else views.setImageViewResource(R.id.widget_art, R.mipmap.ic_launcher)
            // With the app closed the buttons open it: a media button would have nothing to play.
            views.setOnClickPendingIntent(R.id.widget_prev, if (alive) pending(context, ACTION_PREV, 11) else open)
            views.setOnClickPendingIntent(R.id.widget_play, if (alive) pending(context, ACTION_PLAY, 12) else open)
            views.setOnClickPendingIntent(R.id.widget_next, if (alive) pending(context, ACTION_NEXT, 13) else open)
            manager.updateAppWidget(ids, views)
        }
    }
}

/** Tells the widget what plays ("show": title, artist, playing, art). */
class PlayerWidgetSupport(private val context: Context, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "remotetunes/widget")

    init {
        channel.setMethodCallHandler { call, result ->
            if (call.method != "show") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            try {
                PlayerWidget.show(
                    context,
                    call.argument<String>("title") ?: "",
                    call.argument<String>("artist") ?: "",
                    call.argument<Boolean>("playing") ?: false,
                    call.argument<String>("art"),
                )
            } catch (_: Exception) {
            }
            result.success(null)
        }
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
    }
}
