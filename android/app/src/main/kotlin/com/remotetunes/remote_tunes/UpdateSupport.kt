package com.remotetunes.remote_tunes

import android.app.Activity
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageInstaller
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * Self-update helpers: which version is installed, which CPU type this phone
 * has (to pick the right APK), and handing a downloaded APK to Android's own
 * installer. Android always asks the user to confirm the install.
 *
 * The APK goes in through a PackageInstaller session (not the "open this file" screen), so Android says how it went: the
 * outcome goes back to the app as "installResult" (a failure with its reason; a success ends the app, as it is replaced).
 */
/** What [UpdateSupport] says when Android's install screen was opened (update_controller.dart waits for it). */
const val CONFIRM_OPENED = "install screen opened"

class UpdateSupport(
    private val activity: Activity,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler {

    private val channel = MethodChannel(messenger, "remotetunes/update")

    private val main = Handler(Looper.getMainLooper())
    private val statusAction = "${activity.packageName}.UPDATE_INSTALL_STATUS"

    /** What Android says about an install: asks the user first (its confirm screen is opened), then how it ended. */
    private val statusReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            val status = intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)
            if (status == PackageInstaller.STATUS_PENDING_USER_ACTION) {
                @Suppress("DEPRECATION")
                val confirm = if (Build.VERSION.SDK_INT >= 33) {
                    intent.getParcelableExtra(Intent.EXTRA_INTENT, Intent::class.java)
                } else {
                    intent.getParcelableExtra<Intent>(Intent.EXTRA_INTENT)
                }
                if (confirm == null) step("Android asked to confirm but gave no install screen")
                if (confirm != null) {
                    try {
                        activity.startActivity(confirm.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                        step(CONFIRM_OPENED)
                        return
                    } catch (e: Exception) {
                        tell(PackageInstaller.STATUS_FAILURE, "The install screen did not open (${e.message})")
                        return
                    }
                }
            }
            tell(status, intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE))
        }
    }

    /** One step of an install, for the log (a TV that does not install says nothing otherwise). */
    private fun step(text: String) {
        main.post {
            try {
                channel.invokeMethod("installStep", text)
            } catch (_: Exception) {}
        }
    }

    private fun tell(status: Int, message: String?) {
        main.post {
            try {
                channel.invokeMethod("installResult", mapOf("status" to status, "message" to message))
            } catch (_: Exception) {}
        }
    }

    init {
        channel.setMethodCallHandler(this)
        ContextCompat.registerReceiver(activity, statusReceiver, IntentFilter(statusAction), ContextCompat.RECEIVER_NOT_EXPORTED)
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        try {
            activity.unregisterReceiver(statusReceiver)
        } catch (_: Exception) {}
    }

    /** Writes [file] into an install session and commits it (off the main thread: an APK is tens of megabytes). */
    private fun installBySession(file: File, done: (Exception?) -> Unit) {
        Thread {
            val installer = activity.packageManager.packageInstaller
            var id = -1
            try {
                val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL)
                params.setSize(file.length())
                id = installer.createSession(params)
                installer.openSession(id).use { session ->
                    file.inputStream().use { input ->
                        session.openWrite("base.apk", 0, file.length()).use { out ->
                            input.copyTo(out)
                            session.fsync(out)
                        }
                    }
                    // Mutable: Android fills in the outcome. Explicit (this app only), as Android 14 asks of a mutable one.
                    val flags = PendingIntent.FLAG_UPDATE_CURRENT or (if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0)
                    val sender = PendingIntent.getBroadcast(activity, id, Intent(statusAction).setPackage(activity.packageName), flags)
                    session.commit(sender.intentSender)
                }
                step("handed to Android (install session $id, ${file.length()} bytes)")
                main.post { done(null) }
            } catch (e: Exception) {
                if (id >= 0) {
                    try {
                        installer.abandonSession(id)
                    } catch (_: Exception) {}
                }
                main.post { done(e) }
            }
        }.start()
    }

    @Suppress("DEPRECATION")
    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "info" -> {
                    val pm = activity.packageManager
                    val pi = pm.getPackageInfo(activity.packageName, 0)
                    val code = if (Build.VERSION.SDK_INT >= 28) pi.longVersionCode else pi.versionCode.toLong()
                    result.success(
                        mapOf(
                            "version" to (pi.versionName ?: "0.0.0"),
                            "build" to code,
                            "abi" to (Build.SUPPORTED_ABIS.firstOrNull() ?: "arm64-v8a"),
                        ),
                    )
                }
                "freeSpace" -> {
                    // How much room the shared storage has (a TV that is given the songs says it before they are copied).
                    try {
                        val stat = android.os.StatFs(call.argument<String>("path") ?: "/storage/emulated/0")
                        result.success(mapOf("free" to stat.availableBytes, "total" to stat.totalBytes))
                    } catch (e: Exception) {
                        result.success(null)
                    }
                }
                "canWriteAllFiles" -> result.success(
                    when {
                        Build.VERSION.SDK_INT >= 30 -> android.os.Environment.isExternalStorageManager()
                        // Android 6 to 10: the storage permission (asked for at run time).
                        Build.VERSION.SDK_INT >= 23 -> activity.checkSelfPermission(android.Manifest.permission.WRITE_EXTERNAL_STORAGE) ==
                            android.content.pm.PackageManager.PERMISSION_GRANTED
                        else -> true
                    },
                )
                "openAllFilesSettings" -> {
                    if (Build.VERSION.SDK_INT in 23..29) {
                        // Android 6 to 10 have no "All files access" page: the storage permission is asked for here.
                        activity.requestPermissions(
                            arrayOf(android.Manifest.permission.READ_EXTERNAL_STORAGE, android.Manifest.permission.WRITE_EXTERNAL_STORAGE),
                            4711,
                        )
                    } else if (Build.VERSION.SDK_INT >= 30) {
                        val intent = Intent(
                            Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION,
                            Uri.parse("package:${activity.packageName}"),
                        )
                        activity.startActivity(intent)
                    }
                    result.success(null)
                }
                // Before Android 8 there is no per-app switch: the installer itself says if sideloading is off.
                "canInstall" -> result.success(
                    if (Build.VERSION.SDK_INT >= 26) activity.packageManager.canRequestPackageInstalls() else true,
                )
                "openInstallSettings" -> {
                    try {
                        val intent = if (Build.VERSION.SDK_INT >= 26) {
                            Intent(
                                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                Uri.parse("package:${activity.packageName}"),
                            )
                        } else {
                            Intent(Settings.ACTION_SECURITY_SETTINGS)
                        }
                        activity.startActivity(intent)
                    } catch (e: android.content.ActivityNotFoundException) {
                        // Some televisions have no such page of their own.
                        activity.startActivity(Intent(Settings.ACTION_SETTINGS))
                    }
                    result.success(null)
                }
                "install" -> {
                    val path = call.argument<String>("path")
                    if (path == null) {
                        result.error("bad_args", "No file", null)
                        return
                    }
                    val file = File(path)
                    installBySession(file) { problem ->
                        if (problem == null) {
                            result.success(null)
                            return@installBySession
                        }
                        // The session could not be made: Android's "open this file" screen instead (it says nothing back).
                        step("no install session (${problem.message}): Android's open-this-file screen instead")
                        try {
                            val uri = FileProvider.getUriForFile(activity, "${activity.packageName}.updates", file)
                            val intent = Intent(Intent.ACTION_VIEW).apply {
                                setDataAndType(uri, "application/vnd.android.package-archive")
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            activity.startActivity(intent)
                            step(CONFIRM_OPENED)
                            result.success(null)
                        } catch (e: Exception) {
                            result.error("failed", "${problem.message}; ${e.message}", null)
                        }
                    }
                }
                else -> result.notImplemented()
            }
        } catch (e: Exception) {
            result.error("failed", e.message, null)
        }
    }
}
