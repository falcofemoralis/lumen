package com.falcofemoralis.lumen

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File

/** A class of its own: a plugin may declare the plain FileProvider as well. */
class ApkFileProvider : FileProvider()

/**
 * Installs an update (`lumen/install`). `allow` answers whether the app may install
 * packages, sending the user to that setting first when it may not; `install` hands the
 * downloaded file to the system's installer.
 */
class InstallChannel private constructor(private val activity: Activity) {
  companion object {
    private const val REQUEST_CODE = 4131

    fun register(messenger: BinaryMessenger, activity: Activity): InstallChannel {
      val channel = InstallChannel(activity)
      MethodChannel(messenger, "lumen/install").setMethodCallHandler { call, result ->
        when (call.method) {
          "allow" -> channel.allow(result)
          "install" -> channel.install(call.arguments as String, result)
          else -> result.notImplemented()
        }
      }
      return channel
    }
  }

  private var pending: MethodChannel.Result? = null

  // Android 7 has one switch for all apps, which the installer itself points to.
  private val isAllowed: Boolean
    get() = Build.VERSION.SDK_INT < Build.VERSION_CODES.O || activity.packageManager.canRequestPackageInstalls()

  private fun allow(result: MethodChannel.Result) {
    if (isAllowed) {
      result.success(true)
      return
    }
    pending?.success(false)
    pending = result
    val own = Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:${activity.packageName}"))
    try {
      activity.startActivityForResult(own, REQUEST_CODE)
    } catch (_: ActivityNotFoundException) {
      pending = null
      // Nowhere to allow it: let the installer say what it needs.
      result.success(true)
    }
  }

  /** Forwarded from the activity; true when the result was this channel's. */
  fun onActivityResult(requestCode: Int): Boolean {
    if (requestCode != REQUEST_CODE) return false
    pending?.success(isAllowed)
    pending = null
    return true
  }

  private fun install(path: String, result: MethodChannel.Result) {
    try {
      val uri = FileProvider.getUriForFile(activity, "${activity.packageName}.apk", File(path))
      activity.startActivity(
        Intent(Intent.ACTION_VIEW)
          .setDataAndType(uri, "application/vnd.android.package-archive")
          .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
      )
      result.success(null)
    } catch (e: Exception) {
      result.error("failed", e.message, null)
    }
  }
}
