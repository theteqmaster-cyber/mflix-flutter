package com.mphatic.mflix_flutter

import android.content.Context
import android.content.Intent
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.Uri
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Bundle
import android.view.WindowManager
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.net.Inet4Address
import java.net.NetworkInterface

class MainActivity : FlutterActivity() {

    private val CHANNEL = "com.mphatic.mflix/system"

    private var multicastLock: WifiManager.MulticastLock? = null
    private var wifiLock: WifiManager.WifiLock? = null
    private var wifiNetworkCallback: ConnectivityManager.NetworkCallback? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        // Acquire MulticastLock & High-Perf WifiLock to prevent Android packet filtering on Galaxy A17
        try {
            val wifi = applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
            multicastLock = wifi?.createMulticastLock("mflix_multicast_lock")?.apply {
                setReferenceCounted(false)
                acquire()
            }
            val lockMode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                WifiManager.WIFI_MODE_FULL_LOW_LATENCY
            } else {
                @Suppress("DEPRECATION")
                WifiManager.WIFI_MODE_FULL_HIGH_PERF
            }
            wifiLock = wifi?.createWifiLock(lockMode, "mflix_activity_wifi_lock")?.apply {
                setReferenceCounted(false)
                acquire()
            }
        } catch (_: Exception) {}

        ensureLocalWifiRouting()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "getLocalIps" -> {
                    result.success(getLocalIpAddresses())
                }
                "openInExternalPlayer" -> {
                    val url = call.argument<String>("url")
                    val title = call.argument<String>("title") ?: "MFlix Video"
                    val isLocalFile = call.argument<Boolean>("is_local") ?: false

                    if (url.isNullOrEmpty()) {
                        result.error("INVALID_ARGS", "Video URL is missing", null)
                        return@setMethodCallHandler
                    }

                    try {
                        val intent = Intent(Intent.ACTION_VIEW)
                        val uri = if (isLocalFile) {
                            val file = File(url)
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                                FileProvider.getUriForFile(
                                    applicationContext,
                                    "${applicationContext.packageName}.fileprovider",
                                    file
                                )
                            } else {
                                Uri.fromFile(file)
                            }
                        } else {
                            Uri.parse(url)
                        }

                        intent.setDataAndType(uri, "video/*")
                        intent.putExtra(Intent.EXTRA_TITLE, title)
                        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)

                        val chooser = Intent.createChooser(intent, "Play with external player (VLC, MX Player...)")
                        chooser.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        startActivity(chooser)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("INTENT_ERROR", e.message, null)
                    }
                }
                "setKeepScreenOn" -> {
                    val keepOn = call.argument<Boolean>("keepOn") ?: false
                    runOnUiThread {
                        if (keepOn) {
                            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        } else {
                            window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        }
                        result.success(true)
                    }
                }
                "setScreenBrightness" -> {
                    val brightness = call.argument<Double>("brightness")?.toFloat() ?: -1f
                    runOnUiThread {
                        val lp = window.attributes
                        lp.screenBrightness = if (brightness < 0) WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE else brightness.coerceIn(0.01f, 1.0f)
                        window.attributes = lp
                        result.success(true)
                    }
                }
                "getScreenBrightness" -> {
                    val lp = window.attributes
                    val b = if (lp.screenBrightness < 0) 0.5 else lp.screenBrightness.toDouble()
                    result.success(b)
                }
                else -> {
                    result.notImplemented()
                }
            }
        }
    }

    override fun onResume() {
        super.onResume()
        ensureLocalWifiRouting()
    }

    private fun ensureLocalWifiRouting(): Boolean {
        try {
            val cm = applicationContext.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
                ?: return false

            var candidateWifi: Network? = null
            @Suppress("DEPRECATION")
            for (net in cm.allNetworks) {
                val caps = cm.getNetworkCapabilities(net) ?: continue
                if (caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) ||
                    caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET)
                ) {
                    candidateWifi = net
                    break
                }
            }

            if (candidateWifi != null) {
                val activeNet = cm.activeNetwork
                val activeCaps = if (activeNet != null) cm.getNetworkCapabilities(activeNet) else null
                val activeIsWifi = activeCaps?.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) == true
                if (!activeIsWifi) {
                    cm.bindProcessToNetwork(candidateWifi)
                }
                registerWifiCleanupCallback(cm)
                return true
            } else {
                cm.bindProcessToNetwork(null)
            }
        } catch (_: Exception) {}
        return false
    }

    private fun registerWifiCleanupCallback(cm: ConnectivityManager) {
        if (wifiNetworkCallback != null) return
        try {
            val req = NetworkRequest.Builder()
                .addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
                .build()
            val cb = object : ConnectivityManager.NetworkCallback() {
                override fun onAvailable(network: Network) {
                    ensureLocalWifiRouting()
                }

                override fun onLost(network: Network) {
                    try {
                        cm.bindProcessToNetwork(null)
                    } catch (_: Exception) {}
                }
            }
            wifiNetworkCallback = cb
            cm.registerNetworkCallback(req, cb)
        } catch (_: Exception) {}
    }

    private fun getLocalIpAddresses(): List<String> {
        val ips = linkedSetOf<String>()
        try {
            val cm = applicationContext.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
            if (cm != null) {
                @Suppress("DEPRECATION")
                for (net in cm.allNetworks) {
                    val caps = cm.getNetworkCapabilities(net) ?: continue
                    if (caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) ||
                        caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET)
                    ) {
                        val props = cm.getLinkProperties(net) ?: continue
                        for (linkAddr in props.linkAddresses) {
                            val addr = linkAddr.address
                            if (addr is Inet4Address && !addr.isLoopbackAddress) {
                                val host = addr.hostAddress
                                if (!host.isNullOrEmpty() && (host.startsWith("192.168.") || host.startsWith("10.") || host.startsWith("172."))) {
                                    ips.add(host)
                                }
                            }
                        }
                    }
                }
            }
        } catch (_: Exception) {}

        try {
            val interfaces = NetworkInterface.getNetworkInterfaces() ?: return ips.toList()
            for (intf in interfaces) {
                if (!intf.isUp || intf.isLoopback) continue
                val name = intf.name.lowercase()
                if (name.startsWith("rmnet") || name.startsWith("ccmni") || name.startsWith("tun") || name.startsWith("ppp") || name.startsWith("dummy")) {
                    continue
                }
                for (addr in intf.inetAddresses) {
                    if (addr is Inet4Address && !addr.isLoopbackAddress) {
                        val ip = addr.hostAddress ?: continue
                        if (ip.startsWith("192.168.") || ip.startsWith("10.") || ip.startsWith("172.")) {
                            ips.add(ip)
                        }
                    }
                }
            }
        } catch (_: Exception) {}

        return ips.toList()
    }

    override fun onDestroy() {
        try {
            val cm = applicationContext.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
            wifiNetworkCallback?.let { cm?.unregisterNetworkCallback(it) }
            wifiNetworkCallback = null
        } catch (_: Exception) {}
        try {
            multicastLock?.let { if (it.isHeld) it.release() }
            wifiLock?.let { if (it.isHeld) it.release() }
        } catch (_: Exception) {}
        super.onDestroy()
    }
}
