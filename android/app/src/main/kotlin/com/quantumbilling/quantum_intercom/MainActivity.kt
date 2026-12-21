package com.quantumbilling.quantum_intercom

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioManager
import android.media.ToneGenerator
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.wifi.WifiManager
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import android.view.KeyEvent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.net.Inet4Address
import java.net.NetworkInterface

/**
 * The app's screen, plus what the Dart side asks of Android over the
 * "quantum_intercom/system" channel (see lib/system.dart).
 */
class MainActivity : FlutterActivity() {
    private var channel: MethodChannel? = null
    private var multicastLock: WifiManager.MulticastLock? = null
    private var tones: ToneGenerator? = null
    private var talkKeys = false
    private var keyDown = false
    private var pendingPermissions: MethodChannel.Result? = null
    private var lanCallback: ConnectivityManager.NetworkCallback? = null
    private val lanNetworks = LinkedHashSet<Network>()
    private var boundNetwork: Network? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "quantum_intercom/system")
        channel = ch
        ch.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "multicastLock" -> {
                        setMulticast(call.arguments == true)
                        result.success(null)
                    }
                    "interfaces" -> result.success(interfaces())
                    "useLan" -> {
                        useLan(call.arguments == true)
                        result.success(null)
                    }
                    "startService" -> {
                        val args = call.arguments as? Map<*, *>
                        val i = Intent(this, IntercomService::class.java)
                            .putExtra("title", args?.get("title") as? String ?: "")
                            .putExtra("text", args?.get("text") as? String ?: "")
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) startForegroundService(i) else startService(i)
                        result.success(null)
                    }
                    "stopService" -> {
                        stopService(Intent(this, IntercomService::class.java))
                        result.success(null)
                    }
                    "batteryRestricted" -> {
                        val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
                        result.success(!pm.isIgnoringBatteryOptimizations(packageName))
                    }
                    "batterySettings" -> {
                        startActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
                        result.success(null)
                    }
                    "ring" -> {
                        val args = call.arguments as? Map<*, *>
                        Ringer.start(this, args?.get("caller") as? String ?: "", args?.get("text") as? String ?: "")
                        showOverLockScreen(true)
                        result.success(null)
                    }
                    "stopRing" -> {
                        Ringer.stop(this)
                        showOverLockScreen(false)
                        result.success(null)
                    }
                    "beep" -> {
                        beep(call.arguments == true)
                        result.success(null)
                    }
                    "talkKeys" -> {
                        talkKeys = call.arguments == true
                        result.success(null)
                    }
                    "permissions" -> {
                        val names = (call.arguments as? List<*>)?.mapNotNull {
                            when (it) {
                                "mic" -> Manifest.permission.RECORD_AUDIO
                                "camera" -> Manifest.permission.CAMERA
                                "notifications" -> if (Build.VERSION.SDK_INT >= 33) Manifest.permission.POST_NOTIFICATIONS else null
                                "lan" -> if (Build.VERSION.SDK_INT >= 37) "android.permission.ACCESS_LOCAL_NETWORK" else null
                                else -> null
                            }
                        } ?: emptyList()
                        val missing = names.filter { checkSelfPermission(it) != PackageManager.PERMISSION_GRANTED }
                        if (missing.isEmpty() || pendingPermissions != null) {
                            result.success(missing.isEmpty())
                        } else {
                            pendingPermissions = result
                            requestPermissions(missing.toTypedArray(), PERMISSIONS)
                        }
                    }
                    "moveToBack" -> {
                        moveTaskToBack(true)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("system", e.message, null)
            }
        }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == PERMISSIONS) {
            pendingPermissions?.success(grantResults.isNotEmpty() && grantResults.all { it == PackageManager.PERMISSION_GRANTED })
            pendingPermissions = null
        }
    }

    /**
     * Each IPv4 address with its real prefix length and broadcast address
     * (Dart's NetworkInterface does not give them), on every network the
     * phone is on: Wi-Fi, its own hotspot, Ethernet.
     */
    private fun interfaces(): List<Map<String, Any>> {
        val out = ArrayList<Map<String, Any>>()
        try {
            for (ni in NetworkInterface.getNetworkInterfaces() ?: return out) {
                if (!ni.isUp || ni.isLoopback) continue
                for (ia in ni.interfaceAddresses) {
                    val a = ia.address as? Inet4Address ?: continue
                    if (a.isLinkLocalAddress) continue
                    val ip = a.hostAddress ?: continue
                    out.add(mapOf(
                        "name" to ni.name,
                        "ip" to ip,
                        "prefix" to ia.networkPrefixLength.toInt(),
                        "broadcast" to (ia.broadcast?.hostAddress ?: ""),
                    ))
                }
            }
        } catch (_: Exception) {
        }
        return out
    }

    /**
     * Sends the app's traffic over the Wi-Fi (or Ethernet) network even when
     * it has no internet. Otherwise Android sends it over mobile data, where
     * the other devices on the Wi-Fi can't be reached. Dart is told whenever
     * the networks change, so it looks for devices again.
     */
    private fun useLan(on: Boolean) {
        val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        lanCallback?.let {
            try {
                cm.unregisterNetworkCallback(it)
            } catch (_: Exception) {
            }
        }
        lanCallback = null
        lanNetworks.clear()
        boundNetwork = null
        cm.bindProcessToNetwork(null)
        if (!on) return
        val request = NetworkRequest.Builder()
            .addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
            .addTransportType(NetworkCapabilities.TRANSPORT_ETHERNET)
            .removeCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
            .build()
        val cb = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                lanNetworks.add(network)
                boundNetwork = network
                cm.bindProcessToNetwork(network)
                changed()
            }

            override fun onLost(network: Network) {
                lanNetworks.remove(network)
                boundNetwork = lanNetworks.lastOrNull()
                cm.bindProcessToNetwork(boundNetwork)
                changed()
            }

            override fun onLinkPropertiesChanged(network: Network, lp: android.net.LinkProperties) = changed()
        }
        try {
            cm.registerNetworkCallback(request, cb)
            lanCallback = cb
        } catch (_: Exception) {
        }
    }

    /**
     * Tells Dart, with the network the app is now bound to. Sockets keep the
     * network they were opened on, so Dart opens new ones when this changes.
     */
    private fun changed() {
        val key = boundNetwork?.networkHandle?.toString() ?: ""
        runOnUiThread { channel?.invokeMethod("networkChanged", key) }
    }

    /** Android drops Wi-Fi broadcasts to save battery unless an app holds this lock. */
    private fun setMulticast(on: Boolean) {
        if (on) {
            if (multicastLock == null) {
                val wifi = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
                multicastLock = wifi.createMulticastLock("quantum-intercom").apply {
                    setReferenceCounted(false)
                    acquire()
                }
            }
        } else {
            multicastLock?.let { if (it.isHeld) it.release() }
            multicastLock = null
        }
    }

    private fun beep(start: Boolean) {
        val t = tones ?: ToneGenerator(AudioManager.STREAM_VOICE_CALL, 60).also { tones = it }
        t.startTone(if (start) ToneGenerator.TONE_PROP_BEEP else ToneGenerator.TONE_PROP_ACK, 120)
    }

    private fun showOverLockScreen(on: Boolean) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(on)
            setTurnScreenOn(on)
        }
    }

    /** The volume keys talk on the channel while the app is open, when that setting is on. */
    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        val code = event.keyCode
        if (talkKeys && (code == KeyEvent.KEYCODE_VOLUME_UP || code == KeyEvent.KEYCODE_VOLUME_DOWN)) {
            when (event.action) {
                KeyEvent.ACTION_DOWN -> if (!keyDown) {
                    keyDown = true
                    channel?.invokeMethod("talkKey", true)
                }
                KeyEvent.ACTION_UP -> if (keyDown) {
                    keyDown = false
                    channel?.invokeMethod("talkKey", false)
                }
            }
            return true
        }
        return super.dispatchKeyEvent(event)
    }

    override fun onPause() {
        if (keyDown) {
            keyDown = false
            channel?.invokeMethod("talkKey", false)
        }
        super.onPause()
    }

    override fun onDestroy() {
        useLan(false)
        setMulticast(false)
        tones?.release()
        tones = null
        Ringer.stop(this)
        stopService(Intent(this, IntercomService::class.java))
        super.onDestroy()
    }

    companion object {
        private const val PERMISSIONS = 7
    }
}
