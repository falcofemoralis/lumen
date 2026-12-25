package com.falcofemoralis.lumen

import android.app.Activity
import android.app.SearchManager
import android.content.Intent
import android.provider.MediaStore
import com.falcofemoralis.lumen.tv.TvSearchStore
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

/**
 * What the app was opened with (`lumen/launch`): a link (a film page, a card of a home
 * screen channel) or a search from the TV's search box. `initial` answers the one that
 * started the app, once; `open` is called for each that comes while it runs.
 */
class LaunchChannel private constructor(messenger: BinaryMessenger, private val activity: Activity) {
  companion object {
    fun register(messenger: BinaryMessenger, activity: Activity) = LaunchChannel(messenger, activity)
  }

  private val channel = MethodChannel(messenger, "lumen/launch")
  private val io = Executors.newSingleThreadExecutor()

  /** Dart asked for the initial one, so it is listening. */
  private var isListening = false

  init {
    channel.setMethodCallHandler { call, result ->
      when (call.method) {
        "initial" -> {
          isListening = true
          val intent = activity.intent
          // Reopened from the list of recent apps with the intent of back then.
          val isOld = intent != null && intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0
          result.success(if (isOld) null else intent?.request())
          activity.intent = Intent()
        }
        // The setting, for a provider that answers before there is any Dart to ask.
        "setTvSearch" -> {
          val enabled = call.arguments as Boolean
          val store = TvSearchStore.get(activity)
          store.isEnabled = enabled
          if (!enabled) io.execute { store.clear() }
          result.success(null)
        }
        else -> result.notImplemented()
      }
    }
  }

  fun onNewIntent(intent: Intent) {
    if (isListening) {
      intent.request()?.let { channel.invokeMethod("open", it) }
    } else {
      activity.intent = intent
    }
  }

  fun dispose() = io.shutdown()

  private fun Intent.request(): Map<String, String>? = when (action) {
    Intent.ACTION_VIEW -> dataString?.let { mapOf("link" to it) }
    Intent.ACTION_SEARCH, MediaStore.INTENT_ACTION_MEDIA_SEARCH ->
      getStringExtra(SearchManager.QUERY)?.trim()?.takeIf { it.isNotEmpty() }?.let { mapOf("search" to it) }
    else -> null
  }
}
