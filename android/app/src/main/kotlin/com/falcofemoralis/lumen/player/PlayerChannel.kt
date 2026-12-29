package com.falcofemoralis.lumen.player

import android.app.Activity
import android.content.pm.PackageManager
import android.media.audiofx.AudioEffect
import android.os.Build
import android.util.Log
import androidx.media3.common.util.UnstableApi
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.UUID

/**
 * The Dart end of the player: `lumen/player` for commands, `lumen/player/events` for what
 * the player reports. One player at a time - the player screen is the only user, and a
 * second `create` replaces the first.
 */
@UnstableApi
class PlayerChannel private constructor(private val activity: Activity) :
  MethodChannel.MethodCallHandler, EventChannel.StreamHandler {

  companion object {
    private const val TAG = "LumenPlayer"

    /** EFFECT_TYPE_DYNAMICS_PROCESSING / EFFECT_TYPE_LOUDNESS_ENHANCER, see the RN module. */
    private val DYNAMICS_PROCESSING_TYPE = UUID.fromString("7261676f-6d75-7369-6364-28e2fd3ac39e")
    private val LOUDNESS_ENHANCER_TYPE = UUID.fromString("fe3199be-aed0-413f-87bb-11260eb63cf1")

    fun register(messenger: BinaryMessenger, activity: Activity): PlayerChannel {
      val channel = PlayerChannel(activity)
      MethodChannel(messenger, "lumen/player").setMethodCallHandler(channel)
      EventChannel(messenger, "lumen/player/events").setStreamHandler(channel)
      return channel
    }
  }

  private var player: LumenPlayer? = null
  private val levels = DeviceLevels(activity)
  private var events: EventChannel.EventSink? = null

  private val isLoudnessSupported: Boolean by lazy {
    val effects = try {
      AudioEffect.queryEffects()
    } catch (e: RuntimeException) {
      Log.w(TAG, "The audio server would not list its effects", e)
      return@lazy true
    } ?: return@lazy true

    effects.any { it.type == DYNAMICS_PROCESSING_TYPE || it.type == LOUDNESS_ENHANCER_TYPE }
  }

  private val isPipSupported: Boolean
    get() = Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
      activity.packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)

  override fun onListen(arguments: Any?, sink: EventChannel.EventSink?) {
    events = sink
  }

  override fun onCancel(arguments: Any?) {
    events = null
  }

  /** Releases the player when the activity goes away, so nothing keeps playing. */
  fun dispose() {
    player?.release()
    player = null
  }

  override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
    val args = call.arguments as? Map<*, *> ?: emptyMap<String, Any?>()

    if (call.method == "capabilities") {
      result.success(
        mapOf(
          "autoFrameRate" to AutoFrameRate.isSupported(activity),
          "loudness" to isLoudnessSupported,
          "pip" to isPipSupported
        )
      )
      return
    }

    // Not the player's own: handed back while it is being closed.
    when (call.method) {
      "getVolume" -> return result.success(levels.volume)
      "setVolume" -> {
        levels.volume = (args["value"] as Number).toDouble()
        return result.success(null)
      }
      "getBrightness" -> return result.success(levels.brightness)
      "setBrightness" -> {
        levels.setBrightness((args["value"] as? Number)?.toDouble())
        return result.success(null)
      }
    }

    if (call.method == "create") {
      player?.release()
      player = LumenPlayer(activity, args) { event -> events?.success(event) }
      result.success(null)
      return
    }

    if (call.method == "dispose") {
      dispose()
      result.success(null)
      return
    }

    val player = player
    if (player == null) {
      // a command racing the screen's dispose; nothing to act on
      result.success(null)
      return
    }

    when (call.method) {
      "setSource" -> player.setSource(args)
      "play" -> player.play()
      "pause" -> player.pause()
      "seekTo" -> player.seekTo((args["position"] as Number).toLong())
      "setSpeed" -> player.setSpeed((args["speed"] as Number).toFloat())
      "setResizeMode" -> player.setResizeMode(args["mode"] as? String)
      "setWidthFraction" -> player.setWidthFraction((args["fraction"] as Number).toDouble())
      "setSubtitle" -> player.setSubtitle(args["label"] as? String, args["language"] as? String)
      "setSubtitleStyle" -> player.setSubtitleStyle(args["style"] as? Map<*, *>)
      "setSecondSubtitle" -> player.setSecondSubtitle(args["url"] as? String)
      "setSecondSubtitleStyle" -> player.setSecondSubtitleStyle(args["style"] as? Map<*, *>)
      "setAutoFrameRate" -> player.setAutoFrameRate(args["enabled"] == true)
      "autoFrameRateStatus" -> {
        result.success(player.autoFrameRateStatus())
        return
      }
      "enterPip" -> {
        result.success(isPipSupported && player.enterPictureInPicture())
        return
      }
      "setLoudness" -> player.setLoudness(if (isLoudnessSupported) args["strength"] as? String else null)
      else -> {
        result.notImplemented()
        return
      }
    }
    result.success(null)
  }
}
