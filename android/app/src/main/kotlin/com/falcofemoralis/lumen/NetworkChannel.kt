package com.falcofemoralis.lumen

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Log
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * The system's view of the connection (`lumen/network`): `get` returns it, and `changed`
 * is sent to Dart whenever it changes. Both carry `{online, vpn}`.
 *
 * `online` is what expo-network called connected and reachable: the default network
 * gives internet access and Android has checked that it does.
 */
class NetworkChannel private constructor(messenger: BinaryMessenger, context: Context) {
  private val manager = context.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
  private val main = Handler(Looper.getMainLooper())
  private val channel = MethodChannel(messenger, "lumen/network")
  private var registered = false
  private var last: Map<String, Boolean>? = null

  // Called on a system thread. The state comes from the callback itself: asking the
  // manager instead can still return the network that was just lost.
  private val callback = object : ConnectivityManager.NetworkCallback() {
    override fun onCapabilitiesChanged(network: Network, capabilities: NetworkCapabilities) =
      report(state(capabilities))

    // For the default network this means nothing has replaced it.
    override fun onLost(network: Network) = report(state(null))
  }

  init {
    channel.setMethodCallHandler { call, result ->
      if (call.method == "get") result.success(current()) else result.notImplemented()
    }
    try {
      manager.registerDefaultNetworkCallback(callback)
      registered = true
    } catch (error: RuntimeException) {
      Log.w("NetworkChannel", "Connectivity changes are not available", error)
    }
  }

  private fun report(state: Map<String, Boolean>) {
    main.post {
      if (!registered || state == last) return@post
      last = state
      channel.invokeMethod("changed", state)
    }
  }

  private fun current() = state(manager.getNetworkCapabilities(manager.activeNetwork))

  private fun state(capabilities: NetworkCapabilities?): Map<String, Boolean> {
    if (capabilities == null) return mapOf("online" to false, "vpn" to false)
    fun has(capability: Int) = capabilities.hasCapability(capability)
    val suspended = Build.VERSION.SDK_INT >= Build.VERSION_CODES.P &&
      !has(NetworkCapabilities.NET_CAPABILITY_NOT_SUSPENDED)
    // A VPN usually reports the transport below it as well; like the RN app, only one
    // that does not counts as a VPN.
    val vpn = capabilities.hasTransport(NetworkCapabilities.TRANSPORT_VPN) &&
      underlying.none(capabilities::hasTransport)
    return mapOf(
      "online" to (
        has(NetworkCapabilities.NET_CAPABILITY_INTERNET) &&
          has(NetworkCapabilities.NET_CAPABILITY_VALIDATED) &&
          !suspended
        ),
      "vpn" to vpn,
    )
  }

  fun dispose() {
    channel.setMethodCallHandler(null)
    if (!registered) return
    registered = false
    manager.unregisterNetworkCallback(callback)
  }

  companion object {
    private val underlying = listOf(
      NetworkCapabilities.TRANSPORT_CELLULAR,
      NetworkCapabilities.TRANSPORT_WIFI,
      NetworkCapabilities.TRANSPORT_BLUETOOTH,
      NetworkCapabilities.TRANSPORT_ETHERNET,
    )

    fun register(messenger: BinaryMessenger, context: Context) = NetworkChannel(messenger, context)
  }
}
