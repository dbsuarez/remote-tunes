package com.remotetunes.remote_tunes

import android.app.NotificationChannel
import android.app.NotificationManager
import android.os.Build
import android.content.Intent
import android.content.res.Configuration
import android.os.Bundle
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine

/** The one real screen of the app. The home-screen icons (MainActivity, PartyIcon, AmbienceIcon) open it through IconLauncherActivity. */
class AppActivity : AudioServiceActivity() {
    private var externalMedia: ExternalMediaBridge? = null
    private var groupSupport: GroupSupport? = null
    private var updateSupport: UpdateSupport? = null
    private var visualizerSupport: VisualizerSupport? = null
    private var dynamicsSupport: DynamicsSupport? = null
    private var silenceSupport: SilenceSupport? = null
    private var openWithSupport: OpenWithSupport? = null
    private var effectsSupport: EffectsSupport? = null
    private var loudnessSupport: LoudnessSupport? = null
    private var tvSupport: TvSupport? = null
    private var keepAliveSupport: KeepAliveSupport? = null
    private var screenSupport: ScreenSupport? = null
    private var speechSupport: SpeechSupport? = null
    private var thumbSupport: ThumbSupport? = null
    private var directSupport: DirectSupport? = null
    private var widgetSupport: PlayerWidgetSupport? = null
    private var iconSupport: IconSupport? = null
    private var pipSupport: PipSupport? = null
    private var photoSupport: PhotoSupport? = null

    /** The home-screen icon the app was started from ("party_icon"...), for Dart to ask once (see IconSupport). */
    private var startedFor: String? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        // Read before the app's screen is made, which asks for it.
        startedFor = if (savedInstanceState == null) intent?.getStringExtra("some unique action key") else null
        super.onCreate(savedInstanceState)
        createMediaChannel()
    }

    /**
     * The playback notification's channel. Made here (not by the audio library)
     * so it can have normal importance with no sound or vibration: a "low"
     * channel is hidden from the lock screen on some phones.
     */
    private fun createMediaChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(NotificationManager::class.java) ?: return
        if (manager.getNotificationChannel(MEDIA_CHANNEL_ID) != null) return
        val channel = NotificationChannel(
            MEDIA_CHANNEL_ID,
            "RemoteTunes playback",
            NotificationManager.IMPORTANCE_DEFAULT,
        ).apply {
            setSound(null, null)
            enableVibration(false)
            enableLights(false)
            setShowBadge(false)
            lockscreenVisibility = android.app.Notification.VISIBILITY_PUBLIC
        }
        manager.createNotificationChannel(channel)
    }

    companion object {
        const val MEDIA_CHANNEL_ID = "com.remotetunes.remote_tunes.media"
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Phase 5: control of other music apps (see ExternalMediaBridge).
        externalMedia = ExternalMediaBridge(
            applicationContext,
            flutterEngine.dartExecutor.binaryMessenger,
        )
        // Phase 9: keep-awake / Wi-Fi mode / output route for group play.
        groupSupport = GroupSupport(this, flutterEngine.dartExecutor.binaryMessenger)
        // Self-update from GitHub Releases.
        updateSupport = UpdateSupport(this, flutterEngine.dartExecutor.binaryMessenger)
        visualizerSupport = VisualizerSupport(flutterEngine.dartExecutor.binaryMessenger)
        dynamicsSupport = DynamicsSupport(flutterEngine.dartExecutor.binaryMessenger)
        silenceSupport = SilenceSupport(flutterEngine.dartExecutor.binaryMessenger)
        openWithSupport = OpenWithSupport(this, flutterEngine.dartExecutor.binaryMessenger)
        effectsSupport = EffectsSupport(flutterEngine.dartExecutor.binaryMessenger)
        loudnessSupport = LoudnessSupport(flutterEngine.dartExecutor.binaryMessenger)
        tvSupport = TvSupport(this, flutterEngine.dartExecutor.binaryMessenger)
        keepAliveSupport = KeepAliveSupport(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        screenSupport = ScreenSupport(this, flutterEngine.dartExecutor.binaryMessenger)
        speechSupport = SpeechSupport(this, flutterEngine.dartExecutor.binaryMessenger)
        thumbSupport = ThumbSupport(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        directSupport = DirectSupport(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        widgetSupport = PlayerWidgetSupport(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        pipSupport = PipSupport(this, flutterEngine.dartExecutor.binaryMessenger)
        photoSupport = PhotoSupport(this, flutterEngine.dartExecutor.binaryMessenger)
        iconSupport = IconSupport(applicationContext, flutterEngine.dartExecutor.binaryMessenger) { startedFor.also { startedFor = null } }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        openWithSupport?.onNewIntent(intent)
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        pipSupport?.onUserLeaveHint()
    }

    override fun onPictureInPictureModeChanged(isInPictureInPictureMode: Boolean, newConfig: Configuration) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        pipSupport?.onModeChanged(isInPictureInPictureMode)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        pipSupport?.dispose()
        pipSupport = null
        photoSupport?.dispose()
        photoSupport = null
        externalMedia?.dispose()
        externalMedia = null
        groupSupport?.dispose()
        groupSupport = null
        updateSupport?.dispose()
        updateSupport = null
        visualizerSupport?.dispose()
        visualizerSupport = null
        dynamicsSupport?.dispose()
        dynamicsSupport = null
        silenceSupport?.dispose()
        silenceSupport = null
        openWithSupport?.dispose()
        openWithSupport = null
        effectsSupport?.dispose()
        effectsSupport = null
        loudnessSupport?.dispose()
        loudnessSupport = null
        keepAliveSupport?.dispose()
        keepAliveSupport = null
        screenSupport?.dispose()
        screenSupport = null
        speechSupport?.dispose()
        speechSupport = null
        directSupport?.dispose()
        directSupport = null
        thumbSupport?.dispose()
        thumbSupport = null
        widgetSupport?.dispose()
        widgetSupport = null
        iconSupport?.dispose()
        iconSupport = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
