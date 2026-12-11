package com.remotetunes.remote_tunes

import android.Manifest
import android.annotation.SuppressLint
import android.content.Context
import android.content.pm.PackageManager
import android.location.LocationManager
import android.net.wifi.WifiManager
import android.net.wifi.p2p.WifiP2pConfig
import android.net.wifi.p2p.WifiP2pGroup
import android.net.wifi.p2p.WifiP2pManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.net.Inet4Address
import java.net.NetworkInterface

/**
 * Direct Connect: the phone makes a Wi-Fi network of its own (a Wi-Fi Direct group), which guests join like any other. The phone
 * stays on the Wi-Fi it is on.
 */
@SuppressLint("MissingPermission") // Asked for (or refused with "permission") before anything is done.
class DirectSupport(private val context: Context, messenger: BinaryMessenger) {
    private val methods = MethodChannel(messenger, "remotetunes/direct")
    private val main = Handler(Looper.getMainLooper())
    private val p2p = context.getSystemService(Context.WIFI_P2P_SERVICE) as? WifiP2pManager
    private var line: WifiP2pManager.Channel? = null

    /** Counts the starts and stops: an older start gives up. */
    private var run = 0

    /** Asked for and not stopped since. */
    private var on = false

    init {
        methods.setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> start(call.argument<String>("pass") ?: "", result)
                "stop" -> stop { result.success(null) }
                "state" -> state { result.success(it) }
                else -> result.notImplemented()
            }
        }
    }

    private fun channel(): WifiP2pManager.Channel? =
        line ?: p2p?.initialize(context, Looper.getMainLooper()) { line = null }.also { line = it }

    /** The permission this Android wants and does not have (null: none). */
    private fun missing(): String? {
        val (id, name) = if (Build.VERSION.SDK_INT >= 33) Manifest.permission.NEARBY_WIFI_DEVICES to "nearby" else Manifest.permission.ACCESS_FINE_LOCATION to "location"
        return if (context.checkSelfPermission(id) == PackageManager.PERMISSION_GRANTED) null else name
    }

    private fun start(pass: String, result: MethodChannel.Result) {
        val manager = p2p
        val wifi = context.applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
        val places = context.getSystemService(Context.LOCATION_SERVICE) as? LocationManager
        val lacking = missing()
        val refused = when {
            manager == null || !context.packageManager.hasSystemFeature(PackageManager.FEATURE_WIFI_DIRECT) -> "unsupported"
            lacking != null -> "permission"
            wifi?.isWifiEnabled != true -> "wifi_off"
            Build.VERSION.SDK_INT in 28..32 && places?.isLocationEnabled == false -> "location_off"
            else -> null
        }
        if (refused != null) return result.error(refused, lacking, null)
        val mine = ++run
        on = true
        // One left over from before is taken away first.
        leave { create(manager!!, pass, mine, 4, result) }
    }

    private fun create(manager: WifiP2pManager, pass: String, mine: Int, tries: Int, result: MethodChannel.Result) {
        if (mine != run) return result.error("stopped", null, null)
        val c = channel() ?: return result.error("failed", null, null)
        val done = object : WifiP2pManager.ActionListener {
            override fun onSuccess() = await(mine, 30, result)

            override fun onFailure(reason: Int) {
                if (reason == WifiP2pManager.BUSY && tries > 1) {
                    main.postDelayed({ create(manager, pass, mine, tries - 1, result) }, 800)
                } else {
                    result.error(if (reason == WifiP2pManager.P2P_UNSUPPORTED) "unsupported" else "failed", "$reason", null)
                }
            }
        }
        try {
            if (Build.VERSION.SDK_INT >= 29) {
                manager.createGroup(c, WifiP2pConfig.Builder().setNetworkName("DIRECT-RT-Karaoke").setPassphrase(pass).build(), done)
            } else {
                manager.createGroup(c, done)
            }
        } catch (e: Exception) {
            result.error("failed", e.message, null)
        }
    }

    /** The network is there a moment after it was asked for. */
    private fun await(mine: Int, tries: Int, result: MethodChannel.Result) {
        if (mine != run) return result.error("stopped", null, null)
        state { found ->
            when {
                found != null -> result.success(found)
                tries > 0 -> main.postDelayed({ await(mine, tries - 1, result) }, 300)
                else -> {
                    leave {}
                    result.error("failed", "timeout", null)
                }
            }
        }
    }

    /** The network there is now (null: none). */
    private fun state(then: (Map<String, String>?) -> Unit) {
        val c = channel()
        if (p2p == null || c == null || missing() != null) return then(null)
        try {
            p2p.requestGroupInfo(c) { group -> then(about(group)) }
        } catch (_: Exception) {
            then(null)
        }
    }

    private fun about(group: WifiP2pGroup?): Map<String, String>? {
        if (group == null || !group.isGroupOwner) return null
        val name = group.networkName ?: return null
        val pass = group.passphrase ?: return null
        val ip = try {
            NetworkInterface.getByName(group.`interface`)?.inetAddresses?.toList()?.firstOrNull { it is Inet4Address }?.hostAddress
        } catch (_: Exception) {
            null
        } ?: return null
        return mapOf("ssid" to name, "pass" to pass, "ip" to ip)
    }

    private fun leave(then: () -> Unit) {
        val c = channel()
        if (p2p == null || c == null) return then()
        try {
            p2p.removeGroup(c, object : WifiP2pManager.ActionListener {
                override fun onSuccess() = then()
                override fun onFailure(reason: Int) = then() // There was none.
            })
        } catch (_: Exception) {
            then()
        }
    }

    private fun stop(then: () -> Unit) {
        run++
        if (!on) return then()
        on = false
        leave(then)
    }

    fun dispose() {
        stop {}
        methods.setMethodCallHandler(null)
    }
}
