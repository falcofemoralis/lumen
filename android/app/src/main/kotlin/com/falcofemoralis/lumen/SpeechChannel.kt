package com.falcofemoralis.lumen

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.speech.RecognizerIntent
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * Voice search through the system's speech recognizer (RecognizerIntent): it brings its
 * own listening UI and asks for the microphone itself, so the app needs no permission.
 * The RN app used expo-speech-recognition for the same thing.
 *
 * `recognize {language}` answers the best transcript, null when the user cancelled, or
 * the error `unavailable` when the device has no recognizer.
 */
class SpeechChannel private constructor(private val activity: Activity) {
  private var pending: MethodChannel.Result? = null

  private fun recognize(language: String?, result: MethodChannel.Result) {
    // a second request while the recognizer is up answers the first one with nothing
    pending?.success(null)
    pending = result

    val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
      putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_WEB_SEARCH)
      putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
      language?.let { putExtra(RecognizerIntent.EXTRA_LANGUAGE, it) }
    }

    try {
      activity.startActivityForResult(intent, REQUEST_CODE)
    } catch (_: ActivityNotFoundException) {
      pending = null
      result.error("unavailable", "No speech recognizer on this device", null)
    }
  }

  /** Forwarded from the activity; true when the result was this channel's. */
  fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
    if (requestCode != REQUEST_CODE) return false
    val result = pending ?: return true
    pending = null
    val text = if (resultCode == Activity.RESULT_OK) {
      data?.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)?.firstOrNull()
    } else {
      null
    }
    result.success(text)
    return true
  }

  companion object {
    private const val REQUEST_CODE = 4127

    fun register(messenger: BinaryMessenger, activity: Activity): SpeechChannel {
      val channel = SpeechChannel(activity)
      MethodChannel(messenger, "lumen/speech").setMethodCallHandler { call, result ->
        when (call.method) {
          "recognize" -> channel.recognize(call.argument<String>("language"), result)
          else -> result.notImplemented()
        }
      }
      return channel
    }
  }
}
