package com.falcofemoralis.lumen.player

import android.app.Activity
import android.content.Context
import android.media.AudioManager
import android.provider.Settings
import android.util.Log
import android.view.WindowManager
import kotlin.math.roundToInt

/** The media volume and the screen brightness, 0..1, for the player's slide gestures. */
class DeviceLevels(private val activity: Activity) {
  private val audio = activity.getSystemService(Context.AUDIO_SERVICE) as AudioManager

  var volume: Double
    get() = audio.getStreamVolume(AudioManager.STREAM_MUSIC).toDouble() / maxVolume
    set(value) {
      val index = (value.coerceIn(0.0, 1.0) * maxVolume).roundToInt()
      if (index == audio.getStreamVolume(AudioManager.STREAM_MUSIC)) return
      try {
        // no flags: the player shows the level itself
        audio.setStreamVolume(AudioManager.STREAM_MUSIC, index, 0)
      } catch (e: SecurityException) {
        Log.w("LumenPlayer", "Do Not Disturb would not let the volume change", e)
      }
    }

  private val maxVolume get() = audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC).coerceAtLeast(1)

  /** The window's own brightness, or the system's while it has none. */
  val brightness: Double
    get() {
      val own = activity.window.attributes.screenBrightness
      if (own >= 0) return own.toDouble()
      return Settings.System.getInt(activity.contentResolver, Settings.System.SCREEN_BRIGHTNESS, 128)
        .div(255.0)
        .coerceIn(0.0, 1.0)
    }

  /** Only for this window, and null hands it back to the system. */
  fun setBrightness(value: Double?) {
    activity.window.attributes = activity.window.attributes.apply {
      screenBrightness = value?.coerceIn(0.0, 1.0)?.toFloat()
        ?: WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE
    }
  }
}
