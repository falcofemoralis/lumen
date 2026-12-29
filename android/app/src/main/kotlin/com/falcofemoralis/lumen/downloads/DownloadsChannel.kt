package com.falcofemoralis.lumen.downloads

import android.Manifest
import android.app.Activity
import android.app.DownloadManager
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import androidx.annotation.RequiresApi
import com.falcofemoralis.lumen.SystemStubs
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.util.concurrent.Executors

/** The Dart end of the downloads: `lumen/downloads`, and every task on `.../events`. */
class DownloadsChannel private constructor(private val activity: Activity) :
  MethodChannel.MethodCallHandler, EventChannel.StreamHandler {

  companion object {
    private const val PERMISSION_REQUEST = 4128
    private const val ACCESS_REQUEST = 4134

    fun register(messenger: BinaryMessenger, activity: Activity): DownloadsChannel {
      val channel = DownloadsChannel(activity)
      MethodChannel(messenger, "lumen/downloads").setMethodCallHandler(channel)
      EventChannel(messenger, "lumen/downloads/events").setStreamHandler(channel)
      return channel
    }
  }

  private val engine = DownloadEngine.get(activity)
  private val main = Handler(Looper.getMainLooper())
  private val io = Executors.newSingleThreadExecutor()
  private var listener: ((List<Map<String, Any?>>) -> Unit)? = null
  private var permission: Pair<String, MethodChannel.Result>? = null
  private var access: MethodChannel.Result? = null
  private var accessToAny = false

  override fun onListen(arguments: Any?, sink: EventChannel.EventSink) {
    val own: (List<Map<String, Any?>>) -> Unit = { sink.success(it) }
    listener = own
    engine.listener = own
    engine.start()
  }

  override fun onCancel(arguments: Any?) = unlisten()

  /** Not the listener of an activity that replaced this one. */
  private fun unlisten() {
    if (engine.listener === listener) engine.listener = null
    listener = null
  }

  fun dispose() {
    unlisten()
    io.shutdown()
  }

  override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
    when (call.method) {
      "directories" -> result.success(directories())
      "prepare" -> prepare(call.argument<String>("path")!!, result)
      "access" -> access(call.argument<Boolean>("ask") == true, call.argument<Boolean>("anyFile") == true, result)
      "setMaxParallel" -> {
        engine.setMaxParallel(call.argument<Int>("value")!!)
        result.success(null)
      }
      "enqueue" -> {
        engine.enqueue(
          DownloadTask(
            id = call.argument<String>("id")!!,
            url = call.argument<String>("url")!!,
            destination = call.argument<String>("destination")!!,
            title = call.argument<String>("title").orEmpty(),
            auxiliary = call.argument<Boolean>("auxiliary") == true,
            userAgent = call.argument<String>("userAgent")
          )
        )
        result.success(null)
      }
      "pause" -> {
        engine.pause(call.argument<String>("id")!!)
        result.success(null)
      }
      "resume" -> {
        engine.resume(call.argument<String>("id")!!)
        result.success(null)
      }
      "remove" -> background(result) {
        engine.remove(
          call.argument<List<String>>("ids").orEmpty(),
          call.argument<List<String>>("files").orEmpty(),
          call.argument<List<String>>("folders").orEmpty()
        )
      }
      "openFolder" -> result.success(openFolder())
      else -> result.notImplemented()
    }
  }

  private fun background(result: MethodChannel.Result, action: () -> Any?) {
    io.execute {
      val value = runCatching(action)
      main.post {
        value.fold(result::success) { result.error("failed", it.message, null) }
      }
    }
  }

  /**
   * The Downloads folder of every storage (RN getDownloadsDirectories). Before Android 11
   * an app may only write to its own folder on an SD card or a USB drive.
   */
  private fun directories(): List<Map<String, Any?>> =
    activity.getExternalFilesDirs(null).filterNotNull().map { own ->
      val root = own.absolutePath.substringBefore("/Android/")
      val primary = Environment.isExternalStorageEmulated(own)
      val shared = primary || Build.VERSION.SDK_INT >= Build.VERSION_CODES.R
      mapOf(
        "path" to if (shared) "$root/${Environment.DIRECTORY_DOWNLOADS}" else "$own/${Environment.DIRECTORY_DOWNLOADS}",
        "removable" to Environment.isExternalStorageRemovable(own),
        "primary" to primary,
        "free" to own.usableSpace
      )
    }

  /** Answers whether files can be written to a folder, asking for the permission first. */
  private fun prepare(path: String, result: MethodChannel.Result) {
    val granted = Build.VERSION.SDK_INT > Build.VERSION_CODES.Q ||
      activity.checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) == PackageManager.PERMISSION_GRANTED
    if (granted) {
      probe(path, result)
      return
    }
    permission?.second?.success(false)
    permission = path to result
    activity.requestPermissions(arrayOf(Manifest.permission.WRITE_EXTERNAL_STORAGE), PERMISSION_REQUEST)
  }

  /** Forwarded from the activity; true when the answer was for this channel. */
  fun onRequestPermissionsResult(requestCode: Int): Boolean {
    if (requestCode == ACCESS_REQUEST) return answerAccess()
    if (requestCode != PERMISSION_REQUEST) return false
    val (path, result) = permission ?: return true
    permission = null
    // Granted or not: the app's own folder needs no permission.
    probe(path, result)
    return true
  }

  /** Forwarded from the activity as well: the settings page was left. */
  fun onActivityResult(requestCode: Int): Boolean = requestCode == ACCESS_REQUEST && answerAccess()

  private fun answerAccess(): Boolean {
    access?.success(canRead(accessToAny))
    access = null
    return true
  }

  /** The videos at least, for a device without the settings page for all files. */
  private val readPermission: String
    get() = when {
      Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU -> Manifest.permission.READ_MEDIA_VIDEO
      Build.VERSION.SDK_INT >= Build.VERSION_CODES.R -> Manifest.permission.READ_EXTERNAL_STORAGE
      // Reading comes with it.
      else -> Manifest.permission.WRITE_EXTERNAL_STORAGE
    }

  /** [anyFile]: not only videos, which since Android 11 only the access to all files gives. */
  private fun canRead(anyFile: Boolean): Boolean {
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
      if (Environment.isExternalStorageManager()) return true
      if (anyFile) return false
    }
    return activity.checkSelfPermission(readPermission) == PackageManager.PERMISSION_GRANTED
  }

  /**
   * Answers whether files of other apps can be read, which those from before a reinstall of
   * this one are too. Since Android 11 that takes a visit to the settings.
   */
  private fun access(ask: Boolean, anyFile: Boolean, result: MethodChannel.Result) {
    if (canRead(anyFile) || !ask) {
      result.success(canRead(anyFile))
      return
    }
    access?.success(false)
    access = result
    accessToAny = anyFile
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
      if (openAllFilesSettings()) return
      // The permission there is to ask for would not do.
      if (anyFile) {
        answerAccess()
        return
      }
    }
    activity.requestPermissions(arrayOf(readPermission), ACCESS_REQUEST)
  }

  @RequiresApi(Build.VERSION_CODES.R)
  private fun openAllFilesSettings(): Boolean = listOf(
    Intent(Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION, Uri.parse("package:${activity.packageName}")),
    Intent(Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION)
  ).any { intent ->
    if (!hasRealActivity(intent)) return@any false
    try {
      activity.startActivityForResult(intent, ACCESS_REQUEST)
      true
    } catch (_: ActivityNotFoundException) {
      false
    } catch (_: SecurityException) {
      false
    }
  }

  /** Android TV has stubs that only say nothing can open it. */
  private fun hasRealActivity(intent: Intent): Boolean {
    val handler = activity.packageManager.resolveActivity(intent, 0)?.activityInfo?.packageName
    return handler != null && !SystemStubs.isStub(handler)
  }

  private fun probe(path: String, result: MethodChannel.Result) = background(result) {
    val folder = File(path)
    folder.mkdirs()
    val file = File(folder, "lumen-${System.nanoTime()}.tmp")
    try {
      file.createNewFile() && file.delete()
    } catch (_: IOException) {
      false
    }
  }

  private fun openFolder(): Boolean {
    val intent = Intent(DownloadManager.ACTION_VIEW_DOWNLOADS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    if (!hasRealActivity(intent)) return false
    return try {
      activity.startActivity(intent)
      true
    } catch (_: ActivityNotFoundException) {
      false
    } catch (_: SecurityException) {
      false
    }
  }
}
