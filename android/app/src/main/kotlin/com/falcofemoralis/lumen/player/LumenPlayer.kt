package com.falcofemoralis.lumen.player

import android.app.Activity
import android.app.ActivityManager
import android.app.PendingIntent
import android.app.PictureInPictureParams
import android.content.Context
import android.graphics.Color
import android.graphics.Rect
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.util.Rational
import android.view.Gravity
import android.view.SurfaceView
import android.view.ViewGroup
import android.widget.FrameLayout
import androidx.annotation.RequiresApi
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.MimeTypes
import androidx.media3.common.PlaybackException
import androidx.media3.common.PlaybackParameters
import androidx.media3.common.Player
import androidx.media3.common.TrackSelectionOverride
import androidx.media3.common.Tracks
import androidx.media3.common.VideoSize
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.datasource.DefaultHttpDataSource
import androidx.media3.exoplayer.DefaultLoadControl
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.analytics.AnalyticsListener
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.session.CommandButton
import androidx.media3.session.MediaSession
import androidx.media3.ui.AspectRatioFrameLayout
import androidx.media3.ui.PlayerView

/**
 * One playback session: an ExoPlayer and the view it draws into.
 *
 * The view is put *under* the Flutter view, into the activity's content frame. Flutter
 * renders into a transparent surface that sits on top of the window (see MainActivity),
 * so whatever the player screen leaves unpainted shows the video, and the controls are
 * ordinary Flutter widgets drawn over it. The video keeps its own SurfaceView, i.e. a
 * hardware overlay with no copy per frame, HDR, and a surface to ask a frame rate of.
 */
@UnstableApi
class LumenPlayer(
  private val activity: Activity,
  options: Map<*, *>,
  private val emit: (Map<String, Any?>) -> Unit
) {
  companion object {
    private const val PROGRESS_INTERVAL_MS = 500L
    /** What the system accepts for a picture-in-picture window. */
    private const val MAX_PIP_RATIO = 2.39
    private const val GB = 1024L * 1024L * 1024L
  }

  private val handler = Handler(Looper.getMainLooper())
  private val headers: Map<String, String>
  private val player: ExoPlayer
  private val playerView: PlayerView
  private val autoFrameRate: AutoFrameRate

  /** Null unless the setting for two subtitles is on. */
  private var secondSubtitles: SecondSubtitles? = null

  /**
   * What headset buttons, the notification shade, the lock screen and the picture-in-picture
   * window control. Phones only.
   */
  private val session: MediaSession?
  private val loudness = LoudnessEffect()
  private var loudnessStrength = LoudnessStrength.OFF

  /** Label of the subtitle to show, null for none. Re-applied whenever the tracks change. */
  private var subtitleLabel: String? = null
  private var subtitleLanguage: String? = null
  private var released = false

  private val progressTick = object : Runnable {
    override fun run() {
      if (released) return
      emitProgress()
      handler.postDelayed(this, PROGRESS_INTERVAL_MS)
    }
  }

  init {
    @Suppress("UNCHECKED_CAST")
    headers = (options["headers"] as? Map<String, String>).orEmpty()

    val bufferSeconds = (options["bufferSeconds"] as? Number)?.toInt()
      ?: defaultBufferSeconds(options["quality"] as? String)
    val backBufferSeconds = minOf((options["backBufferSeconds"] as? Number)?.toInt() ?: 0, bufferSeconds)

    // ExoPlayer refills below minBufferMs up to maxBufferMs; pinning the two together keeps
    // the buffer at the target instead of letting it drain to half (see RN getBufferConfig)
    val bufferMs = bufferSeconds * 1000
    val loadControl = DefaultLoadControl.Builder()
      .setBufferDurationsMs(
        bufferMs,
        bufferMs,
        DefaultLoadControl.DEFAULT_BUFFER_FOR_PLAYBACK_MS,
        DefaultLoadControl.DEFAULT_BUFFER_FOR_PLAYBACK_AFTER_REBUFFER_MS
      )
      .setBackBuffer(backBufferSeconds * 1000, true)
      .build()

    val userAgent = headers.entries.firstOrNull { it.key.equals("User-Agent", true) }?.value
    val httpFactory = DefaultHttpDataSource.Factory()
      .setAllowCrossProtocolRedirects(true)
      .setConnectTimeoutMs(15_000)
      .setReadTimeoutMs(15_000)
      .setDefaultRequestProperties(headers.filterKeys { !it.equals("User-Agent", true) })
      .apply { if (userAgent != null) setUserAgent(userAgent) }

    // DefaultDataSource for the local master playlist of automatic quality, http for the rest
    val dataSourceFactory = DefaultDataSource.Factory(activity, httpFactory)

    val renderersFactory = DefaultRenderersFactory(activity)
      .setEnableDecoderFallback(true)

    val hasSession = options["mediaSession"] == true
    val backwardSeconds = (options["backwardSeconds"] as? Number)?.toInt() ?: 10
    val forwardSeconds = (options["forwardSeconds"] as? Number)?.toInt() ?: 10

    player = ExoPlayer.Builder(activity, renderersFactory)
      .setLoadControl(loadControl)
      .setMediaSourceFactory(DefaultMediaSourceFactory(dataSourceFactory))
      .setAudioAttributes(
        AudioAttributes.Builder()
          .setUsage(C.USAGE_MEDIA)
          .setContentType(C.AUDIO_CONTENT_TYPE_MOVIE)
          .build(),
        // pauses on a call or another app taking the audio; not resumed on regain
        true
      )
      // headphones pulled out: carrying on would play the film out of the speaker
      .setHandleAudioBecomingNoisy(true)
      // of the buttons in the shade, the same as those of the app
      .setSeekBackIncrementMs(backwardSeconds * 1000L)
      .setSeekForwardIncrementMs(forwardSeconds * 1000L)
      // started again from the shade, it goes on with the screen off
      .setWakeMode(if (hasSession) C.WAKE_MODE_NETWORK else C.WAKE_MODE_NONE)
      .build()

    session = if (hasSession) {
      val controlled = if (options["episodeKeys"] == true) {
        EpisodeKeys(player) { direction -> emit(mapOf("type" to "episode", "direction" to direction)) }
      } else {
        player
      }
      createSession(controlled, backwardSeconds, forwardSeconds)
    } else {
      null
    }
    session?.let { PlaybackService.show(activity, it) }

    playerView = PlayerView(activity).apply {
      useController = false
      setShutterBackgroundColor(Color.BLACK)
      setBackgroundColor(Color.BLACK)
      keepScreenOn = true
      isFocusable = false
      isFocusableInTouchMode = false
      descendantFocusability = ViewGroup.FOCUS_BLOCK_DESCENDANTS
      resizeMode = resizeModeOf(options["resizeMode"] as? String)
      player = this@LumenPlayer.player
    }

    playerView.subtitleView?.let { view ->
      (options["secondSubtitleStyle"] as? Map<*, *>)?.let { style ->
        secondSubtitles = SecondSubtitles(player, view, dataSourceFactory) {
          emit(mapOf("type" to "secondSubtitleError"))
        }.also { it.setStyle(style) }
      }
    }
    setSubtitleStyle(options["subtitleStyle"] as? Map<*, *>)

    contentFrame().addView(
      playerView,
      0,
      FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
    )

    autoFrameRate = AutoFrameRate(activity, player) { playerView.videoSurfaceView as? SurfaceView }
    autoFrameRate.isEnabled = options["autoFrameRate"] == true && AutoFrameRate.isSupported(activity)

    setLoudness(options["loudness"] as? String)

    player.addListener(PlayerListener())
    player.addAnalyticsListener(object : AnalyticsListener {
      override fun onAudioSessionIdChanged(eventTime: AnalyticsListener.EventTime, audioSessionId: Int) {
        applyLoudness()
      }
    })

    handler.post(progressTick)
  }

  private fun createSession(controlled: Player, backwardSeconds: Int, forwardSeconds: Int): MediaSession {
    val builder = MediaSession.Builder(activity, controlled)
      .setMediaButtonPreferences(
        listOf(
          CommandButton.Builder(
            when (backwardSeconds) {
              5 -> CommandButton.ICON_SKIP_BACK_5
              10 -> CommandButton.ICON_SKIP_BACK_10
              15 -> CommandButton.ICON_SKIP_BACK_15
              30 -> CommandButton.ICON_SKIP_BACK_30
              else -> CommandButton.ICON_SKIP_BACK
            }
          )
            .setPlayerCommand(Player.COMMAND_SEEK_BACK)
            .setDisplayName("-$backwardSeconds")
            // beside the button to the start, not in place of it
            .setSlots(CommandButton.SLOT_OVERFLOW)
            .build(),
          CommandButton.Builder(
            when (forwardSeconds) {
              5 -> CommandButton.ICON_SKIP_FORWARD_5
              10 -> CommandButton.ICON_SKIP_FORWARD_10
              15 -> CommandButton.ICON_SKIP_FORWARD_15
              30 -> CommandButton.ICON_SKIP_FORWARD_30
              else -> CommandButton.ICON_SKIP_FORWARD
            }
          )
            .setPlayerCommand(Player.COMMAND_SEEK_FORWARD)
            .setDisplayName("+$forwardSeconds")
            .setSlots(CommandButton.SLOT_OVERFLOW)
            .build()
        )
      )
    // a tap on it goes back to the player
    activity.packageManager.getLaunchIntentForPackage(activity.packageName)?.let {
      builder.setSessionActivity(
        PendingIntent.getActivity(
          activity, 0, it, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
      )
    }
    return builder.build()
  }

  fun setSource(args: Map<*, *>) {
    val url = args["url"] as? String ?: return
    val startMs = (args["startMs"] as? Number)?.toLong() ?: 0L

    subtitleLabel = args["subtitleLabel"] as? String
    subtitleLanguage = args["subtitleLanguage"] as? String

    val subtitles = (args["subtitles"] as? List<*>).orEmpty().mapNotNull { item ->
      val subtitle = item as? Map<*, *> ?: return@mapNotNull null
      val subtitleUrl = subtitle["url"] as? String ?: return@mapNotNull null

      MediaItem.SubtitleConfiguration.Builder(Uri.parse(subtitleUrl))
        // every subtitle this app resolves is WebVTT, and the urls carry query strings
        // often enough that sniffing the extension is unreliable
        .setMimeType(MimeTypes.TEXT_VTT)
        .setLabel(subtitle["label"] as? String)
        .setLanguage((subtitle["language"] as? String)?.ifEmpty { null } ?: "und")
        .build()
    }

    val metadata = MediaMetadata.Builder()
      .setTitle(args["title"] as? String)
      // the line under the title in the shade
      .setArtist(args["subtitle"] as? String)
      .setArtworkUri((args["artwork"] as? String)?.let(Uri::parse))
      .build()

    val item = MediaItem.Builder()
      .setUri(url)
      .setSubtitleConfigurations(subtitles)
      .setMediaMetadata(metadata)
      .build()

    player.setMediaItem(item, startMs)
    player.prepare()
    player.playWhenReady = true

    autoFrameRate.onSourceChanged()
    applySubtitle()
    setSecondSubtitle(args["secondSubtitleUrl"] as? String)
    emitProgress()
  }

  fun play() {
    if (player.playbackState == Player.STATE_ENDED) player.seekTo(0)
    player.play()
  }

  fun pause() = player.pause()

  fun seekTo(positionMs: Long) {
    player.seekTo(positionMs.coerceAtLeast(0))
    emitProgress()
  }

  fun setSpeed(speed: Float) {
    player.playbackParameters = PlaybackParameters(speed)
  }

  fun setResizeMode(mode: String?) {
    playerView.resizeMode = resizeModeOf(mode)
  }

  /**
   * Narrows the picture to the left [fraction] of the screen (1 = full width), so a
   * panel drawn by Flutter on the right (comments) does not cover it.
   */
  fun setWidthFraction(fraction: Double) {
    val params = playerView.layoutParams as FrameLayout.LayoutParams
    params.width = if (fraction >= 1.0) {
      ViewGroup.LayoutParams.MATCH_PARENT
    } else {
      (contentFrame().width * fraction.coerceIn(0.1, 1.0)).toInt()
    }
    params.gravity = Gravity.START or Gravity.CENTER_VERTICAL
    playerView.layoutParams = params
  }

  /** Shrinks the app to a small window over the others, showing only the picture. */
  @RequiresApi(Build.VERSION_CODES.O)
  fun enterPictureInPicture(): Boolean {
    val video = player.videoSize
    val ratio = if (video.width > 0 && video.height > 0) {
      (video.width * video.pixelWidthHeightRatio / video.height).toDouble()
    } else {
      16.0 / 9
    }.coerceIn(1 / MAX_PIP_RATIO, MAX_PIP_RATIO)

    val source = Rect()
    playerView.videoSurfaceView?.getGlobalVisibleRect(source)
    val params = PictureInPictureParams.Builder()
      .setAspectRatio(Rational((ratio * 10_000).toInt(), 10_000))
      .setSourceRectHint(source)
      .build()
    return try {
      activity.enterPictureInPictureMode(params)
    } catch (e: IllegalStateException) {
      // switched off for the app in the system settings
      Log.w("LumenPlayer", "No picture in picture", e)
      false
    }
  }

  fun setSubtitle(label: String?, language: String?) {
    subtitleLabel = label
    subtitleLanguage = language
    applySubtitle()
    secondSubtitles?.onMainChanged()
  }

  fun setSubtitleStyle(style: Map<*, *>?) {
    val resolved = style?.let(SubtitleStyle::fromMap)
    playerView.subtitleView?.let { SubtitleStyler.apply(it, resolved) }
    secondSubtitles?.setMainStyle(resolved)
  }

  fun setSecondSubtitle(url: String?) {
    secondSubtitles?.load(url)
  }

  fun setSecondSubtitleStyle(style: Map<*, *>?) {
    if (style != null) secondSubtitles?.setStyle(style)
  }

  fun setAutoFrameRate(enabled: Boolean) {
    autoFrameRate.isEnabled = enabled && AutoFrameRate.isSupported(activity)
  }

  fun autoFrameRateStatus(): Map<String, Any?> = autoFrameRate.status()

  fun setLoudness(strength: String?) {
    loudnessStrength = LoudnessStrength.from(strength)
    applyLoudness()
  }

  fun release() {
    if (released) return
    released = true

    handler.removeCallbacks(progressTick)
    autoFrameRate.release()
    loudness.release()
    secondSubtitles?.release()
    session?.let {
      PlaybackService.hide(activity)
      it.release()
    }
    player.release()
    playerView.player = null
    contentFrame().removeView(playerView)
  }

  private fun applyLoudness() {
    val sessionId = player.audioSessionId
    if (sessionId == C.AUDIO_SESSION_ID_UNSET && loudnessStrength != LoudnessStrength.OFF) return
    loudness.apply(sessionId, loudnessStrength)
  }

  /**
   * Shows the chosen side-loaded subtitle, or none. Text tracks only exist once the source
   * is prepared, so this runs again on every track change; it only writes the parameters
   * when they would change, which is what stops that from looping.
   */
  private fun applySubtitle() {
    val label = subtitleLabel
    val builder = player.trackSelectionParameters.buildUpon()
      .clearOverridesOfType(C.TRACK_TYPE_TEXT)

    if (label == null && subtitleLanguage == null) {
      builder.setTrackTypeDisabled(C.TRACK_TYPE_TEXT, true)
    } else {
      builder.setTrackTypeDisabled(C.TRACK_TYPE_TEXT, false)
      findTextTrack(player.currentTracks)?.let { (group, index) ->
        builder.setOverrideForType(TrackSelectionOverride(group.mediaTrackGroup, index))
      }
    }

    val parameters = builder.build()
    if (parameters != player.trackSelectionParameters) {
      player.trackSelectionParameters = parameters
    }
  }

  private fun findTextTrack(tracks: Tracks): Pair<Tracks.Group, Int>? {
    val textGroups = tracks.groups.filter { it.type == C.TRACK_TYPE_TEXT }

    for (matchLabel in listOf(true, false)) {
      for (group in textGroups) {
        for (i in 0 until group.length) {
          val format = group.getTrackFormat(i)
          val matches = if (matchLabel) {
            subtitleLabel != null && format.label == subtitleLabel
          } else {
            subtitleLanguage != null && format.language == subtitleLanguage
          }
          if (matches) return group to i
        }
      }
    }
    return null
  }

  private fun emitProgress() {
    val duration = player.duration
    emit(
      mapOf(
        "type" to "progress",
        "position" to player.currentPosition,
        "buffered" to player.bufferedPosition,
        "duration" to if (duration == C.TIME_UNSET) 0L else duration
      )
    )
  }

  private fun emitState() {
    emit(
      mapOf(
        "type" to "state",
        "state" to when (player.playbackState) {
          Player.STATE_BUFFERING -> "buffering"
          Player.STATE_READY -> "ready"
          Player.STATE_ENDED -> "ended"
          else -> "idle"
        },
        "isPlaying" to player.isPlaying,
        "playWhenReady" to player.playWhenReady
      )
    )
  }

  private inner class PlayerListener : Player.Listener {
    override fun onPlaybackStateChanged(playbackState: Int) {
      emitState()
      emitProgress()
    }

    override fun onIsPlayingChanged(isPlaying: Boolean) = emitState()

    override fun onPlayWhenReadyChanged(playWhenReady: Boolean, reason: Int) = emitState()

    override fun onTracksChanged(tracks: Tracks) = applySubtitle()

    override fun onVideoSizeChanged(videoSize: VideoSize) {
      if (videoSize.width <= 0 || videoSize.height <= 0) return
      emit(mapOf("type" to "videoSize", "width" to videoSize.width, "height" to videoSize.height))
    }

    override fun onPlayerError(error: PlaybackException) {
      emit(mapOf("type" to "error", "code" to error.errorCodeName, "message" to error.message))
    }
  }

  private fun contentFrame(): ViewGroup = activity.findViewById(android.R.id.content)

  private fun resizeModeOf(mode: String?) = when (mode) {
    "cover" -> AspectRatioFrameLayout.RESIZE_MODE_ZOOM
    "stretch" -> AspectRatioFrameLayout.RESIZE_MODE_FILL
    else -> AspectRatioFrameLayout.RESIZE_MODE_FIT
  }

  /** The RN app's getBufferTime: less buffer for heavy streams on small-memory devices. */
  private fun defaultBufferSeconds(quality: String?): Int {
    val info = ActivityManager.MemoryInfo()
    (activity.getSystemService(Context.ACTIVITY_SERVICE) as? ActivityManager)?.getMemoryInfo(info)
    val total = info.totalMem

    if (total > 0) {
      if (total <= 2.5 * GB && quality in setOf("4K", "2K", "1080p Ultra")) return 30
      if (total <= 4.5 * GB && quality in setOf("4K", "2K")) return 30
      if (total <= 6.5 * GB && quality == "4K") return 30
    }
    return 120
  }
}
