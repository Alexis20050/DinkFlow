package com.sheeshaball.app

import android.content.Context
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.net.Inet4Address
import java.net.NetworkInterface

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "sheeshaball/network")
            .setMethodCallHandler { call, result ->
                if (call.method == "getLanIps") {
                    result.success(getLanIpv4Addresses())
                } else {
                    result.notImplemented()
                }
            }
    }

    private fun getLanIpv4Addresses(): List<String> {
        val ips = LinkedHashSet<String>()
        try {
            val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
            if (cm != null) {
                @Suppress("DEPRECATION")
                val networks = cm.allNetworks
                for (network in networks) {
                    val caps = cm.getNetworkCapabilities(network) ?: continue
                    val isLan = caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) ||
                        caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET)
                    if (!isLan) continue
                    val linkProps = cm.getLinkProperties(network) ?: continue
                    for (linkAddr in linkProps.linkAddresses) {
                        val addr = linkAddr.address
                        if (addr is Inet4Address && !addr.isLoopbackAddress) {
                            val host = addr.hostAddress
                            if (host != null && !host.startsWith("169.254.")) {
                                ips.add(host)
                            }
                        }
                    }
                }
            }
        } catch (_: Throwable) {
        }

        // Also inspect Java NetworkInterface for Mobile Hotspot (ap0 / swlan0 / wlan1)
        try {
            val ifaces = NetworkInterface.getNetworkInterfaces()
            while (ifaces != null && ifaces.hasMoreElements()) {
                val iface = ifaces.nextElement()
                if (!iface.isUp || iface.isLoopback) continue
                val name = iface.name.lowercase()
                val isWifiOrHotspot = name.contains("wlan") ||
                    name.contains("swlan") ||
                    name.contains("ap") ||
                    name.contains("softap") ||
                    name.contains("rndis") ||
                    name.contains("eth")
                if (!isWifiOrHotspot) continue
                val addrs = iface.inetAddresses
                while (addrs.hasMoreElements()) {
                    val addr = addrs.nextElement()
                    if (addr is Inet4Address && !addr.isLoopbackAddress) {
                        val host = addr.hostAddress
                        if (host != null && !host.startsWith("169.254.")) {
                            ips.add(host)
                        }
                    }
                }
            }
        } catch (_: Throwable) {
        }

        return ips.toList()
    }
}
