package com.remotetunes.remote_tunes

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioTrack
import android.net.Uri
import android.net.wifi.WifiManager
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * Keeps the app running with the screen locked while another device depends on it (a computer
 * playing this phone's songs, a TV linked to it). A foreground service with a notification, plus
 * the processor and the Wi-Fi kept awake: locks alone are not enough, Android stops the app anyway.
 *
 * Some makers' phones (Infinix, Tecno: XOS and HiOS) freeze even that seconds after it leaves the screen, unless it is playing
 * sound. With a TV the sound is the TV's, so a sound nobody can hear is played here.
 */
class KeepAliveService : Service() {
    private var wakeLock: PowerManager.WakeLock? = null
    private var wifiLock: WifiManager.WifiLock? = null
    private var silence: AudioTrack? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val text = intent?.getStringExtra(TEXT) ?: "Connected to another device"
        val notification = build(text)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK)
        } else {
            startForeground(ID, notification)
        }
        hold()
        // Not started again by itself: what it was keeping alive would be gone.
        return START_NOT_STICKY
    }

    private fun build(text: String): Notification {
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            manager.getNotificationChannel(CHANNEL) == null
        ) {
            manager.createNotificationChannel(
                NotificationChannel(CHANNEL, "Connected devices", NotificationManager.IMPORTANCE_LOW),
            )
        }
        val open = packageManager.getLaunchIntentForPackage(packageName)
        val tap = open?.let { PendingIntent.getActivity(this, 0, it, PendingIntent.FLAG_IMMUTABLE) }
        @Suppress("DEPRECATION")
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL)
        } else {
            Notification.Builder(this)
        }
        return builder
            .setSmallIcon(applicationInfo.icon)
            .setContentTitle("RemoteTunes")
            .setContentText(text)
            .setContentIntent(tap)
            .setOngoing(true)
            .build()
    }

    private fun hold() {
        if (wakeLock?.isHeld != true) {
            val power = getSystemService(Context.POWER_SERVICE) as PowerManager
            wakeLock = power.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "RemoteTunes:keep")
                .apply { setReferenceCounted(false) }
            // A safety limit: let go by itself after 12 hours.
            wakeLock?.acquire(12 * 60 * 60 * 1000L)
        }
        if (wifiLock?.isHeld != true) {
            val wifi = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
            @Suppress("DEPRECATION")
            wifiLock = wifi.createWifiLock(WifiManager.WIFI_MODE_FULL_HIGH_PERF, "RemoteTunes:keep")
                .apply { setReferenceCounted(false) }
            wifiLock?.acquire()
        }
        try {
            if (silence == null) silence = quiet()
            silence?.play()
        } catch (e: Exception) {
            // Without it the phone may freeze the app, nothing worse.
        }
    }

    /** One second, over and over, of a sound far too soft to hear. It does not ask for the audio focus: other music plays on. */
    private fun quiet(): AudioTrack {
        val rate = 48000
        val samples = ShortArray(rate) { if ((it / 1200) % 2 == 0) 1 else -1 }
        val track = AudioTrack.Builder()
            .setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_MEDIA)
                    .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                    .build(),
            )
            .setAudioFormat(
                AudioFormat.Builder()
                    .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                    .setSampleRate(rate)
                    .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                    .build(),
            )
            .setTransferMode(AudioTrack.MODE_STATIC)
            .setBufferSizeInBytes(samples.size * 2)
            .build()
        track.write(samples, 0, samples.size)
        track.setLoopPoints(0, samples.size, -1)
        return track
    }

    override fun onDestroy() {
        if (wakeLock?.isHeld == true) wakeLock?.release()
        if (wifiLock?.isHeld == true) wifiLock?.release()
        silence?.release()
        silence = null
        super.onDestroy()
    }

    /**
     * Swiped away from the recent apps: what was being served is gone with it. The process goes too: left alive, it kept the
     * party's (or the TV link's) door open with nobody behind it, so the next start had to take another port and the guests,
     * who remember the old address, could not get in.
     */
    override fun onTaskRemoved(rootIntent: Intent?) {
        stopSelf()
        android.os.Process.killProcess(android.os.Process.myPid())
    }

    companion object {
        const val TEXT = "text"
        private const val CHANNEL = "com.remotetunes.remote_tunes.keep"
        private const val ID = 4207
    }
}

/** The Dart side: each thing that needs the app alive holds it under its own name. */
class KeepAliveSupport(private val context: Context, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "remotetunes/keepalive")
    private val holders = LinkedHashMap<String, String>()

    init {
        channel.setMethodCallHandler { call, result ->
            val name = call.argument<String>("name") ?: ""
            try {
                when (call.method) {
                    "hold" -> {
                        holders[name] = call.argument<String>("text") ?: ""
                        update()
                        result.success(null)
                    }
                    "release" -> {
                        if (holders.remove(name) != null) update()
                        result.success(null)
                    }
                    "unrestricted" -> {
                        val power = context.getSystemService(Context.POWER_SERVICE) as PowerManager
                        result.success(power.isIgnoringBatteryOptimizations(context.packageName))
                    }
                    "askUnrestricted" -> {
                        ask()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("keep_alive", e.message, null)
            }
        }
    }

    /** Android's question "let this app run in the background?", or its list of apps where a phone has no such question. */
    @Suppress("BatteryLife")
    private fun ask() {
        val question = Intent(
            Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS,
            Uri.parse("package:${context.packageName}"),
        ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        try {
            context.startActivity(question)
        } catch (e: Exception) {
            context.startActivity(
                Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            )
        }
    }

    private fun update() {
        val intent = Intent(context, KeepAliveService::class.java)
        if (holders.isEmpty()) {
            context.stopService(intent)
            return
        }
        intent.putExtra(KeepAliveService.TEXT, holders.values.last())
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            context.startForegroundService(intent)
        } else {
            context.startService(intent)
        }
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
    }
}
