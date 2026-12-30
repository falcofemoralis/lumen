package com.falcofemoralis.lumen

import android.app.Activity
import android.app.ActivityManager
import android.app.ApplicationExitInfo
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.system.OsConstants
import android.util.Log
import androidx.annotation.RequiresApi
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * What Flutter draws with. By default that is Impeller, on Vulkan where there is a driver for
 * it, and some drivers crash on the first frame or leave pictures out. The compatibility mode
 * is the renderer from before: Skia, on OpenGL ES.
 *
 * It is on where the user turned it on (`lumen/renderer`), on devices known to need it, and
 * after a start that ended in a native crash: the settings cannot be reached then.
 *
 * Flutter takes the choice once per process, so a change needs a restart. It is about this
 * device, hence kept where the system's backup does not look.
 */
object Renderer {
  private const val TAG = "Renderer"

  /** The first frame may be out and the driver still crash on one of the next. */
  private const val SETTLED_MS = 3_000L

  /** Older versions of Android never get Impeller. */
  private val hasChoice = Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q

  private val main = Handler(Looper.getMainLooper())
  private var isCompatible: Boolean? = null
  private var settle: Runnable? = null

  private fun choice(context: Context) = File(context.noBackupFilesDir, "renderer_compatible")

  /** There from the start of the activity until it has drawn for a while. */
  private fun starting(context: Context) = File(context.noBackupFilesDir, "renderer_starting")

  /** For whoever starts the first engine of the process. */
  fun engineFlags(context: Context): List<String> =
    if (isCompatible(context)) listOf("--enable-impeller=false") else emptyList()

  private fun isCompatible(context: Context): Boolean = isCompatible ?: decide(context).also { isCompatible = it }

  private fun decide(context: Context): Boolean {
    if (!hasChoice) return false
    val mark = starting(context)
    if (mark.exists()) {
      val since = mark.lastModified()
      mark.delete()
      if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R || hasCrashed(context, since)) {
        Log.w(TAG, "The last start crashed, turning the compatibility mode on")
        save(context, true)
        return true
      }
    }
    return try {
      choice(context).readText() == "1"
    } catch (_: Exception) {
      isKnownBad()
    }
  }

  /** And was not closed, updated or killed for its memory. */
  @RequiresApi(Build.VERSION_CODES.R)
  private fun hasCrashed(context: Context, since: Long): Boolean = try {
    val manager = context.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
    manager.getHistoricalProcessExitReasons(context.packageName, 0, 5).any {
      // The time of a file may be rounded down to a second, never up.
      it.processName == context.packageName && it.timestamp >= since && when (it.reason) {
        ApplicationExitInfo.REASON_CRASH_NATIVE -> true
        ApplicationExitInfo.REASON_SIGNALED ->
          it.status in setOf(OsConstants.SIGSEGV, OsConstants.SIGABRT, OsConstants.SIGBUS)
        else -> false
      }
    }
  } catch (e: Exception) {
    Log.w(TAG, "No exit reasons", e)
    false
  }

  /** Yandex TV on Android 11: its Mali driver crashes in Vulkan on the first frame. */
  private fun isKnownBad(): Boolean =
    Build.VERSION.SDK_INT <= Build.VERSION_CODES.R &&
      listOf(Build.BRAND, Build.MANUFACTURER).any { it.equals("yandex", ignoreCase = true) }

  private fun save(context: Context, compatible: Boolean) = try {
    choice(context).writeText(if (compatible) "1" else "0")
  } catch (e: Exception) {
    Log.w(TAG, "Not saved", e)
  }

  /** Before the activity's engine starts. */
  fun onStarting(context: Context) {
    if (!hasChoice || isCompatible(context)) return
    try {
      starting(context).writeText("")
    } catch (e: Exception) {
      Log.w(TAG, "Not marked", e)
    }
  }

  fun onFirstFrame(context: Context) {
    val app = context.applicationContext
    settle?.let(main::removeCallbacks)
    settle = Runnable { onSettled(app) }.also { main.postDelayed(it, SETTLED_MS) }
  }

  /** It draws well, or was left by the user. */
  fun onSettled(context: Context) {
    settle?.let(main::removeCallbacks)
    settle = null
    starting(context).delete()
  }

  fun register(messenger: BinaryMessenger, activity: Activity) {
    MethodChannel(messenger, "lumen/renderer").setMethodCallHandler { call, result ->
      when (call.method) {
        // Null where there is nothing to choose.
        "isCompatible" -> result.success(if (hasChoice) isCompatible(activity) else null)
        "setCompatible" -> {
          save(activity, call.arguments as Boolean)
          result.success(null)
          restart(activity)
        }
        else -> result.notImplemented()
      }
    }
  }

  private fun restart(activity: Activity) {
    onSettled(activity)
    activity.startActivity(Intent.makeRestartActivityTask(activity.componentName))
    Runtime.getRuntime().exit(0)
  }
}
