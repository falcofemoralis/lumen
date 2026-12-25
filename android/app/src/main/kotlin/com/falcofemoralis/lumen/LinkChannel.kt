package com.falcofemoralis.lumen

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * Opens links in another app (`lumen/link`, method `open` with the URL): true when some
 * app took it. Many TVs have no browser, so Dart falls back to copying the link. Method
 * `share` offers a text to other apps.
 */
object LinkChannel {
  private const val STUBS_PACKAGE = "com.android.tv.frameworkpackagestubs"

  fun register(messenger: BinaryMessenger, context: Context) {
    MethodChannel(messenger, "lumen/link").setMethodCallHandler { call, result ->
      if (call.method == "share") {
        val send = Intent(Intent.ACTION_SEND)
          .setType("text/plain")
          .putExtra(Intent.EXTRA_TEXT, call.arguments as? String)
        context.startActivity(
          Intent.createChooser(send, null).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        )
        result.success(null)
        return@setMethodCallHandler
      }
      if (call.method != "open") {
        result.notImplemented()
        return@setMethodCallHandler
      }
      val url = call.arguments as? String
      if (url.isNullOrEmpty()) {
        result.success(false)
        return@setMethodCallHandler
      }
      val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
      intent.addCategory(Intent.CATEGORY_BROWSABLE)
      // Asked first: Android TV answers links nothing can open with a stub of its own
      // that only shows a "no app" message, so it does not throw and the link would not
      // be copied. This app's own deep links do not count either.
      val handlers = context.packageManager.queryIntentActivities(intent, 0)
        .map { it.activityInfo.packageName }
        .filter { it != context.packageName && it != STUBS_PACKAGE }
      if (handlers.isEmpty()) {
        result.success(false)
        return@setMethodCallHandler
      }
      try {
        context.startActivity(intent)
        result.success(true)
      } catch (_: ActivityNotFoundException) {
        result.success(false)
      }
    }
  }
}
