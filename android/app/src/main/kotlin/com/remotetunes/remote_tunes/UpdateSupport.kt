package com.remotetunes.remote_tunes

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * Self-update helpers: which version is installed, which CPU type this phone
 * has (to pick the right APK), and handing a downloaded APK to Android's own
 * installer. Android always asks the user to confirm the install.
 */
class UpdateSupport(
    private val activity: Activity,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler {

    private val channel = MethodChannel(messenger, "remotetunes/update")

    init {
        channel.setMethodCallHandler(this)
    }

    fun dispose() = channel.setMethodCallHandler(null)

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
                    val uri = FileProvider.getUriForFile(
                        activity,
                        "${activity.packageName}.updates",
                        file,
                    )
                    val intent = Intent(Intent.ACTION_VIEW).apply {
                        setDataAndType(uri, "application/vnd.android.package-archive")
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                    activity.startActivity(intent)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        } catch (e: Exception) {
            result.error("failed", e.message, null)
        }
    }
}
