package com.falcofemoralis.lumen

import android.content.Context
import android.webkit.CookieManager
import android.webkit.WebSettings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * Reads and clears the WebView's cookie store (port of the RN app's
 * react-native-web-cookies module).
 *
 * Needed for Cloudflare: the clearance cookie a WebView earns is HttpOnly, so the page
 * cannot hand it over itself and only the native store has it.
 */
object WebCookiesChannel {
  private const val NAME = "lumen/web_cookies"

  fun register(messenger: BinaryMessenger, context: Context) {
    MethodChannel(messenger, NAME).setMethodCallHandler { call, result ->
      when (call.method) {
        // Every cookie the WebView holds for the URL, HttpOnly included, as a Cookie header.
        "getCookies" -> {
          val url = call.argument<String>("url") ?: ""
          result.success(cookieManager()?.getCookie(url) ?: "")
        }
        "clearCookies" -> {
          val manager = cookieManager()
          manager?.removeAllCookies(null)
          manager?.flush()
          result.success(manager != null)
        }
        // The installed WebView's own user agent: its Chrome version is the one a bot
        // check measures, so it is the version the app has to claim.
        "getDefaultUserAgent" -> {
          val userAgent = try {
            WebSettings.getDefaultUserAgent(context) ?: ""
          } catch (_: Throwable) {
            ""
          }
          result.success(userAgent)
        }
        "flush" -> {
          cookieManager()?.flush()
          result.success(null)
        }
        else -> result.notImplemented()
      }
    }
  }

  /** Null when the WebView package is missing or mid-update (getInstance throws then). */
  private fun cookieManager(): CookieManager? = try {
    CookieManager.getInstance().also { it.setAcceptCookie(true) }
  } catch (_: Throwable) {
    null
  }
}
