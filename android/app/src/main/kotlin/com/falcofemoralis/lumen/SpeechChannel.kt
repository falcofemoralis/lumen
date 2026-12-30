package com.falcofemoralis.lumen

import android.Manifest
import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import android.util.Log
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * Voice search (`lumen/speech`). The app listens by itself, with nothing in front of it: the
 * system's own window covers the search page on a TV and looks like a broken keyboard. That
 * window is left for when there is no other way: no access to the microphone, or no service
 * to listen with.
 *
 * `recognize {language}` answers what was said, null when nothing was or it was cancelled, or
 * the errors `unavailable` (the device has no recognizer at all) and `failed`. What is heard
 * so far is told by `words`. `stop` ends the listening and keeps what was said, `cancel` does not.
 */
class SpeechChannel private constructor(messenger: BinaryMessenger, private val activity: Activity) {
  private val channel = MethodChannel(messenger, "lumen/speech")
  private val main = Handler(Looper.getMainLooper())

  private var pending: MethodChannel.Result? = null
  private var language: String? = null
  private var recognizer: SpeechRecognizer? = null
  private var words: String? = null

  /** Nothing more is heard, only the answer is awaited. */
  private var isEnding = false

  /** What to do when the service says nothing any more. */
  private var overdue: Runnable? = null

  init {
    channel.setMethodCallHandler { call, result ->
      when (call.method) {
        "recognize" -> recognize(call.argument<String>("language"), result)
        "stop" -> {
          stop()
          result.success(null)
        }
        "cancel" -> {
          finish(null)
          result.success(null)
        }
        else -> result.notImplemented()
      }
    }
  }

  private fun recognize(language: String?, result: MethodChannel.Result) {
    // a second request while the first one is on answers that with nothing
    finish(null)
    pending = result
    this.language = language
    when {
      !SpeechRecognizer.isRecognitionAvailable(activity) -> openWindow()
      activity.checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED -> listen()
      else -> activity.requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), PERMISSION_REQUEST)
    }
  }

  private fun request() = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
    putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_WEB_SEARCH)
    putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
    language?.let { putExtra(RecognizerIntent.EXTRA_LANGUAGE, it) }
  }

  private fun listen() {
    try {
      recognizer = SpeechRecognizer.createSpeechRecognizer(activity).also {
        it.setRecognitionListener(Listener(it))
        it.startListening(request().putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true))
      }
      expect(START_MS) { openWindow() }
    } catch (e: Exception) {
      Log.w(TAG, "Not started", e)
      openWindow()
    }
  }

  private fun stop() {
    val listening = recognizer ?: return
    listening.stopListening()
    awaitAnswer()
  }

  private fun awaitAnswer() {
    isEnding = true
    expect(ANSWER_MS) { finish(words) }
  }

  private fun expect(withinMs: Long, orElse: () -> Unit) {
    overdue?.let(main::removeCallbacks)
    overdue = Runnable(orElse).also { main.postDelayed(it, withinMs) }
  }

  private fun release() {
    overdue?.let(main::removeCallbacks)
    overdue = null
    words = null
    isEnding = false
    recognizer?.destroy()
    recognizer = null
  }

  private fun finish(text: String?) {
    val result = pending
    pending = null
    release()
    result?.success(text)
  }

  private fun fail(code: String, message: String) {
    val result = pending
    pending = null
    release()
    result?.error(code, message, null)
  }

  /** The system's window: it asks for the microphone itself, so needs no permission. */
  private fun openWindow() {
    release()
    try {
      activity.startActivityForResult(request(), REQUEST_CODE)
    } catch (_: ActivityNotFoundException) {
      fail("unavailable", "No speech recognizer on this device")
    }
  }

  /** [own] tells the answers of an earlier recognizer, which may still be on their way. */
  private inner class Listener(private val own: SpeechRecognizer) : RecognitionListener {
    private var isReady = false

    private fun Bundle?.text() =
      this?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull()?.takeIf { it.isNotBlank() }

    override fun onReadyForSpeech(params: Bundle?) {
      if (recognizer !== own) return
      isReady = true
      expect(SILENCE_MS) { finish(words) }
    }

    override fun onPartialResults(partialResults: Bundle?) {
      if (recognizer !== own) return
      val text = partialResults.text() ?: return
      words = text
      if (!isEnding) expect(SILENCE_MS) { finish(words) }
      channel.invokeMethod("words", text)
    }

    override fun onResults(results: Bundle?) {
      // Some services tell the words on their way and end with none.
      if (recognizer === own) finish(results.text() ?: words)
    }

    override fun onError(error: Int) {
      if (recognizer !== own) return
      Log.i(TAG, "Error $error, ready: $isReady")
      when {
        words != null -> finish(words)
        error == SpeechRecognizer.ERROR_NO_MATCH || error == SpeechRecognizer.ERROR_SPEECH_TIMEOUT -> finish(null)
        // It never listened: this device wants it done the other way.
        !isReady || error == SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS -> openWindow()
        else -> fail("failed", "Error $error")
      }
    }

    override fun onEndOfSpeech() {
      if (recognizer === own) awaitAnswer()
    }

    override fun onBeginningOfSpeech() {}
    override fun onRmsChanged(rmsdB: Float) {}
    override fun onBufferReceived(buffer: ByteArray?) {}
    override fun onEvent(eventType: Int, params: Bundle?) {}
  }

  /** Forwarded from the activity; true when the answer was for this channel. */
  fun onRequestPermissionsResult(requestCode: Int, grantResults: IntArray): Boolean {
    if (requestCode != PERMISSION_REQUEST) return false
    if (pending == null) return true
    if (grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED) listen() else openWindow()
    return true
  }

  /** Forwarded from the activity; true when the result was this channel's. */
  fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
    if (requestCode != REQUEST_CODE) return false
    finish(
      if (resultCode == Activity.RESULT_OK) {
        data?.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)?.firstOrNull()
      } else {
        null
      }
    )
    return true
  }

  /** The app is not to listen from behind another one. The system's window goes on. */
  fun onStop() {
    if (recognizer != null) finish(null)
  }

  fun dispose() {
    pending = null
    release()
    channel.setMethodCallHandler(null)
  }

  companion object {
    private const val TAG = "SpeechChannel"
    private const val REQUEST_CODE = 4127
    private const val PERMISSION_REQUEST = 4135

    /** How long the service may take to start, to hear the next word and to answer. */
    private const val START_MS = 6_000L
    private const val SILENCE_MS = 12_000L
    private const val ANSWER_MS = 5_000L

    fun register(messenger: BinaryMessenger, activity: Activity) = SpeechChannel(messenger, activity)
  }
}
