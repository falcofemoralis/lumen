package com.falcofemoralis.lumen

import android.content.Context
import android.widget.Toast
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * Native toasts for Dart's `Messages.show` (the RN app's NotificationStore used them too).
 * A new message replaces the one still on screen instead of queueing behind it.
 */
object ToastChannel {
  private var current: Toast? = null

  fun register(messenger: BinaryMessenger, context: Context) {
    MethodChannel(messenger, "lumen/toast").setMethodCallHandler { call, result ->
      when (call.method) {
        "show" -> {
          val message = call.argument<String>("message") ?: ""
          val long = call.argument<Boolean>("long") ?: false
          current?.cancel()
          current = Toast.makeText(
            context,
            message,
            if (long) Toast.LENGTH_LONG else Toast.LENGTH_SHORT,
          ).also { it.show() }
          result.success(null)
        }
        "hide" -> {
          current?.cancel()
          current = null
          result.success(null)
        }
        else -> result.notImplemented()
      }
    }
  }
}
