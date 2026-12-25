package com.falcofemoralis.lumen.tv

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import androidx.tvprovider.media.tv.TvContractCompat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

/**
 * The Dart end of [TvChannels]: `lumen/tv_channels`. Also on the engine without a UI, where
 * there is no [activity] and so nothing can be asked of the user.
 */
class TvChannelsChannel private constructor(
  private val context: Context,
  private val activity: Activity?
) : MethodChannel.MethodCallHandler {
  companion object {
    private const val REQUEST_CODE = 4130
    private val io = Executors.newSingleThreadExecutor()

    fun register(messenger: BinaryMessenger, context: Context, activity: Activity?): TvChannelsChannel {
      val channel = TvChannelsChannel(context.applicationContext, activity)
      MethodChannel(messenger, "lumen/tv_channels").setMethodCallHandler(channel)
      return channel
    }
  }

  private val main = Handler(Looper.getMainLooper())
  private var pending: MethodChannel.Result? = null

  override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
    when (call.method) {
      "sync" -> background(result) {
        TvChannels(context).sync(call.arguments<List<Map<String, Any?>>>().orEmpty().map(::channelSpec))
      }
      "removeAll" -> background(result) { TvChannels(context).removeAll() }
      // The ones the launcher does not show yet.
      "hidden" -> background(result) { TvChannels(context).published().filter { !it.isBrowsable }.map { it.id } }
      "requestBrowsable" -> requestBrowsable((call.arguments as Number).toLong(), result)
      "schedule" -> {
        val hours = call.arguments as Int?
        if (hours == null) TvChannelsJobs.cancel(context) else TvChannelsJobs.schedulePeriodic(context, hours)
        result.success(null)
      }
      else -> result.notImplemented()
    }
  }

  /** The provider is another process, and a sync is a few hundred calls to it. */
  private fun background(result: MethodChannel.Result, action: () -> Any?) {
    io.execute {
      val value = runCatching(action)
      main.post {
        value.fold(
          { result.success(if (it == Unit) null else it) },
          { result.error("failed", "${it.javaClass.simpleName}: ${it.message}", null) }
        )
      }
    }
  }

  /** The launcher asks the user in a dialog of its own, one channel at a time. */
  private fun requestBrowsable(id: Long, result: MethodChannel.Result) {
    if (activity == null) {
      result.success(false)
      return
    }
    pending?.success(false)
    pending = result
    val intent = Intent(TvContractCompat.ACTION_REQUEST_CHANNEL_BROWSABLE)
      .putExtra(TvContractCompat.EXTRA_CHANNEL_ID, id)
    try {
      activity.startActivityForResult(intent, REQUEST_CODE)
    } catch (_: ActivityNotFoundException) {
      pending = null
      result.success(false)
    }
  }

  /** Forwarded from the activity; true when the result was this channel's. */
  fun onActivityResult(requestCode: Int, resultCode: Int): Boolean {
    if (requestCode != REQUEST_CODE) return false
    pending?.success(resultCode == Activity.RESULT_OK)
    pending = null
    return true
  }

  private fun channelSpec(map: Map<String, Any?>) = ChannelSpec(
    providerId = map["id"] as String,
    name = map["name"] as String,
    link = map["link"] as String,
    programs = (map["programs"] as List<*>).map { item ->
      val program = item as Map<*, *>
      ProgramSpec(
        providerId = program["id"] as String,
        title = program["title"] as String,
        description = program["description"] as String?,
        link = program["link"] as String,
        poster = program["poster"] as String?,
        isSeries = program["series"] == true
      )
    }
  )
}
