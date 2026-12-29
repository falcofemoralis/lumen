package com.falcofemoralis.lumen

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.provider.OpenableColumns
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.IOException
import java.util.concurrent.Executors

/**
 * Backup files through the system's file picker (`lumen/documents`): `create {name, text}`
 * answers the name the file was saved under, `open` the text of the picked one; null when
 * the user backed out, the error `unavailable` when there is no picker (Android TV).
 */
class DocumentsChannel private constructor(private val activity: Activity) {
  companion object {
    private const val CREATE_CODE = 4132
    private const val OPEN_CODE = 4133
    private const val MIME_TYPE = "application/json"

    /** A picker that is gone sooner than this, and was never seen, was none. */
    private const val STUB_MS = 5000L

    /** Nothing this app writes comes close; keeps a film picked by mistake out of memory. */
    private const val MAX_BYTES = 32 * 1024 * 1024

    fun register(messenger: BinaryMessenger, activity: Activity): DocumentsChannel {
      val channel = DocumentsChannel(activity)
      MethodChannel(messenger, "lumen/documents").setMethodCallHandler(channel::onMethodCall)
      return channel
    }
  }

  private val main = Handler(Looper.getMainLooper())
  private val io = Executors.newSingleThreadExecutor()
  private var pending: MethodChannel.Result? = null
  private var text: String? = null
  private var startedAt = 0L

  /** Whether the picker has covered the app. */
  private var isShown = false

  private fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
    when (call.method) {
      "create" -> {
        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT)
          .setType(MIME_TYPE)
          .putExtra(Intent.EXTRA_TITLE, call.argument<String>("name"))
        if (start(intent, CREATE_CODE, result)) text = call.argument("text")
      }
      "open" -> {
        // Not every app that keeps files knows this one for JSON.
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT)
          .setType("*/*")
          .putExtra(Intent.EXTRA_MIME_TYPES, arrayOf(MIME_TYPE, "text/plain", "application/octet-stream"))
        start(intent, OPEN_CODE, result)
      }
      else -> result.notImplemented()
    }
  }

  private fun start(intent: Intent, code: Int, result: MethodChannel.Result): Boolean {
    intent.addCategory(Intent.CATEGORY_OPENABLE)
    // Android TV has a stub in the picker's place that only says there is none.
    val handler = activity.packageManager.resolveActivity(intent, 0)?.activityInfo?.packageName
    if (handler != null && !SystemStubs.isStub(handler)) {
      try {
        activity.startActivityForResult(intent, code)
        pending?.success(null)
        pending = result
        startedAt = SystemClock.elapsedRealtime()
        isShown = false
        return true
      } catch (_: ActivityNotFoundException) {
        // as if there was none
      }
    }
    unavailable(result)
    return false
  }

  private fun unavailable(result: MethodChannel.Result) =
    result.error("unavailable", "No file picker on this device", null)

  /** Forwarded from the activity. */
  fun onStop() {
    isShown = true
  }

  /** Forwarded from the activity; true when the result was this channel's. */
  fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
    if (requestCode != CREATE_CODE && requestCode != OPEN_CODE) return false
    val result = pending ?: return true
    pending = null
    val content = text
    text = null
    val uri = data?.data
    if (resultCode != Activity.RESULT_OK || uri == null) {
      // A stub this app does not know by name: nobody has backed out of anything.
      val isStub = !isShown && SystemClock.elapsedRealtime() - startedAt < STUB_MS
      if (isStub) unavailable(result) else result.success(null)
      return true
    }
    io.execute {
      val value = runCatching { if (requestCode == CREATE_CODE) write(uri, content.orEmpty()) else read(uri) }
      main.post { value.fold(result::success) { result.error("failed", it.message, null) } }
    }
    return true
  }

  private fun write(uri: Uri, content: String): String {
    val stream = activity.contentResolver.openOutputStream(uri) ?: throw IOException("Cannot write the file")
    stream.use { it.write(content.toByteArray()) }
    return name(uri) ?: uri.lastPathSegment.orEmpty()
  }

  private fun read(uri: Uri): String {
    val stream = activity.contentResolver.openInputStream(uri) ?: throw IOException("Cannot read the file")
    return stream.use {
      val bytes = java.io.ByteArrayOutputStream()
      val buffer = ByteArray(64 * 1024)
      while (true) {
        val count = it.read(buffer)
        if (count < 0) break
        bytes.write(buffer, 0, count)
        // Not a backup: what was read so far will not parse as one either.
        if (bytes.size() > MAX_BYTES) return ""
      }
      bytes.toString("UTF-8")
    }
  }

  private fun name(uri: Uri): String? =
    activity.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use {
      if (it.moveToFirst()) it.getString(0) else null
    }

  fun dispose() = io.shutdown()
}
