package com.falcofemoralis.lumen.player

import android.app.Activity
import android.app.UiModeManager
import android.content.Context
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.view.Surface
import android.view.SurfaceView
import androidx.media3.common.C
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.video.VideoFrameMetadataListener
import kotlin.math.abs

/**
 * Matches the display's refresh rate to the frame rate of what is playing. The logic of the
 * RN app's AutoFrameRatePlugin, bound to the one player this app owns instead of polling
 * react-native-video's views: measure the frame rate from rendered frames (the streams
 * rarely declare one), then ask the window for a display mode that is a whole multiple of
 * it, falling back to `Surface.setFrameRate` on Android 12+.
 */
@UnstableApi
class AutoFrameRate(
  private val activity: Activity,
  private val player: ExoPlayer,
  private val surfaceView: () -> SurfaceView?
) {
  companion object {
    const val OUTCOME_IDLE = "idle"
    const val OUTCOME_SWITCHED = "switched"
    const val OUTCOME_ALREADY_MATCHED = "alreadyMatched"
    const val OUTCOME_SURFACE_REQUESTED = "surfaceRequested"
    const val OUTCOME_NO_MATCH = "noMatch"
    const val OUTCOME_MEASURING = "measuring"
    const val OUTCOME_NO_FRAME_RATE = "noFrameRate"
    const val OUTCOME_UNSUPPORTED = "unsupported"

    private const val TAG = "AutoFrameRate"
    private const val POLL_INTERVAL_MS = 1000L
    private const val FRAME_RATE_EPSILON = 0.005f

    /** A TV feature: a phone panel has a fixed refresh rate there is no point matching. */
    fun isSupported(context: Context): Boolean {
      if (!DisplayModeSwitcher.isAvailable()) return false
      if (context.packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK)) return true
      val uiModeManager = context.getSystemService(Context.UI_MODE_SERVICE) as? UiModeManager
      return uiModeManager?.currentModeType == Configuration.UI_MODE_TYPE_TELEVISION
    }
  }

  var isEnabled: Boolean = false
    set(value) {
      if (field == value) return
      field = value
      if (value) start() else stop()
    }

  var contentFrameRate: Float? = null
    private set
  var appliedRefreshRate: Float? = null
    private set
  var outcome: String = OUTCOME_IDLE
    private set

  private val handler = Handler(Looper.getMainLooper())
  private var estimator: FrameRateEstimator? = null
  private var frameListener: VideoFrameMetadataListener? = null

  private val poll = object : Runnable {
    override fun run() {
      if (!isEnabled) return
      sync()
      handler.postDelayed(this, POLL_INTERVAL_MS)
    }
  }

  /** A new source: whatever was measured belongs to the previous one. */
  fun onSourceChanged() {
    if (!isEnabled) return
    startMeasuring()
    contentFrameRate = null
  }

  fun status(): Map<String, Any?> = mapOf(
    "isEnabled" to isEnabled,
    "contentFrameRate" to contentFrameRate?.toDouble(),
    "appliedRefreshRate" to appliedRefreshRate?.toDouble(),
    "displayRefreshRate" to DisplayModeSwitcher.currentMode(activity)?.refreshRate?.toDouble(),
    "outcome" to outcome
  )

  fun release() {
    isEnabled = false
  }

  private fun start() {
    // media3 only ever asks for a seamless change, which no TV can make between 60Hz and
    // 24Hz; off, so there is one voice asking for a rate instead of two disagreeing
    player.setVideoChangeFrameRateStrategy(C.VIDEO_CHANGE_FRAME_RATE_STRATEGY_OFF)
    startMeasuring()
    handler.removeCallbacks(poll)
    poll.run()
  }

  private fun stop() {
    handler.removeCallbacks(poll)
    try {
      player.setVideoChangeFrameRateStrategy(C.VIDEO_CHANGE_FRAME_RATE_STRATEGY_ONLY_IF_SEAMLESS)
      frameListener?.let { player.clearVideoFrameMetadataListener(it) }
    } catch (e: IllegalStateException) {
      Log.d(TAG, "Player was already gone", e)
    }
    frameListener = null
    estimator = null
    contentFrameRate = null
    appliedRefreshRate = null
    outcome = OUTCOME_IDLE
    DisplayModeSwitcher.clear(activity)
  }

  private fun startMeasuring() {
    frameListener?.let { player.clearVideoFrameMetadataListener(it) }

    val estimator = FrameRateEstimator()
    val listener = VideoFrameMetadataListener { presentationTimeUs, _, _, _ ->
      estimator.onFrameRendered(presentationTimeUs)
    }

    this.estimator = estimator
    frameListener = listener
    player.setVideoFrameMetadataListener(listener)
  }

  private fun sync() {
    val frameRate = player.videoFormat?.frameRate?.takeIf { it > 0f } ?: estimator?.frameRate

    if (frameRate == null) {
      outcome = if (estimator?.hasEnoughSamples == true) OUTCOME_NO_FRAME_RATE else OUTCOME_MEASURING
      return
    }

    val previous = contentFrameRate
    if (previous != null && abs(frameRate - previous) / previous < FRAME_RATE_EPSILON) return

    contentFrameRate = frameRate
    apply(frameRate)
  }

  private fun apply(frameRate: Float) {
    val current = DisplayModeSwitcher.currentMode(activity)

    if (current == null) {
      outcome = OUTCOME_UNSUPPORTED
      return
    }

    val match = FrameRateMatcher.match(
      modes = DisplayModeSwitcher.supportedModes(activity),
      current = current,
      contentFrameRate = frameRate
    )

    outcome = when (match) {
      is FrameRateMatch.Switch -> {
        DisplayModeSwitcher.apply(activity, match.mode.id)
        appliedRefreshRate = match.mode.refreshRate
        OUTCOME_SWITCHED
      }

      FrameRateMatch.AlreadyMatched -> {
        appliedRefreshRate = current.refreshRate
        OUTCOME_ALREADY_MATCHED
      }

      FrameRateMatch.NoMatch ->
        if (requestSurfaceFrameRate(frameRate)) OUTCOME_SURFACE_REQUESTED else OUTCOME_NO_MATCH

      FrameRateMatch.UnknownFrameRate -> OUTCOME_NO_FRAME_RATE
    }

    Log.d(TAG, "Content at ${frameRate}fps on a ${current.refreshRate}Hz display: $outcome")
  }

  private fun requestSurfaceFrameRate(frameRate: Float): Boolean {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return false

    val surface: Surface = surfaceView()?.holder?.surface ?: return false
    if (!surface.isValid) return false

    return try {
      surface.setFrameRate(
        frameRate,
        Surface.FRAME_RATE_COMPATIBILITY_FIXED_SOURCE,
        Surface.CHANGE_FRAME_RATE_ALWAYS
      )
      true
    } catch (e: IllegalStateException) {
      Log.w(TAG, "Surface refused the frame rate request", e)
      false
    }
  }
}
