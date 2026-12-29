package com.falcofemoralis.lumen.player

import android.content.Context
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.text.Layout
import android.text.SpannableStringBuilder
import android.text.StaticLayout
import android.text.TextPaint
import android.util.Log
import android.util.TypedValue
import android.view.View
import android.view.ViewGroup
import android.view.accessibility.CaptioningManager
import androidx.media3.common.C
import androidx.media3.common.Format
import androidx.media3.common.MimeTypes
import androidx.media3.common.PlaybackParameters
import androidx.media3.common.Player
import androidx.media3.common.text.Cue
import androidx.media3.common.text.CueGroup
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DataSource
import androidx.media3.datasource.DataSourceUtil
import androidx.media3.datasource.DataSpec
import androidx.media3.extractor.text.CuesWithTiming
import androidx.media3.extractor.text.DefaultSubtitleParserFactory
import androidx.media3.extractor.text.SubtitleParser
import androidx.media3.ui.SubtitleView
import kotlin.concurrent.thread
import kotlin.math.max

/**
 * A second subtitle under or over the one the player shows.
 *
 * ExoPlayer plays one text track at a time, so this one is not a track: the file is read and
 * parsed here (by the same parser) and drawn by a SubtitleView of its own, beside that of the
 * player, at the player's position. What the player does with the main subtitle is not
 * touched, and a file that fails to load does not fail the film.
 */
@UnstableApi
class SecondSubtitles(
  private val player: Player,
  private val mainView: SubtitleView,
  private val dataSourceFactory: DataSource.Factory,
  private val onError: () -> Unit
) {
  private companion object {
    const val TAG = "SecondSubtitles"
    const val MIN_TICK_MS = 16L
    const val MAX_TICK_MS = 500L

    /** How far apart the same line starts in the two files, at least as far as this matters. */
    const val SETTLING_MS = 400L

    /** Of a SubtitleView: what is left free at each side of the text, in text sizes. */
    const val SIDE_PADDING = 0.125f
  }

  private enum class Arrangement { ABOVE, BELOW, TOP }

  private val handler = Handler(Looper.getMainLooper())
  private val view = SubtitleView(mainView.context).apply {
    setApplyEmbeddedStyles(false)
    setApplyEmbeddedFontSizes(false)
    importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
  }

  private var url: String? = null
  private var timeline: List<CuesWithTiming> = emptyList()

  /** The style of the player's own subtitle, null for the system's. Its size is needed here. */
  private var mainStyle: SubtitleStyle? = null
  private var style: SubtitleStyle = SubtitleStyle.fromMap(emptyMap<String, Any>())
  private var arrangement = Arrangement.ABOVE
  private var offset = 0f

  private var text: CharSequence = ""
  private var mainCues: List<Cue> = emptyList()

  /** How far the upper subtitle is lifted, kept while its text is the same. */
  private var lift = 0
  private var liftedText: String? = null
  private var liftedAt = 0L

  private val tick = Runnable { update() }

  private val listener = object : Player.Listener {
    override fun onCues(cueGroup: CueGroup) {
      mainCues = cueGroup.cues
      arrange()
    }

    override fun onIsPlayingChanged(isPlaying: Boolean) = update()

    override fun onPlaybackParametersChanged(playbackParameters: PlaybackParameters) = update()

    override fun onPositionDiscontinuity(
      oldPosition: Player.PositionInfo, newPosition: Player.PositionInfo, reason: Int
    ) = update()
  }

  // The picture changes its size with the resize mode, the comments panel and the small window.
  // Posted: a layout asked for from within a layout is lost.
  private val onLayout = View.OnLayoutChangeListener { v, l, t, r, b, oldL, oldT, oldR, oldB ->
    if (r - l != oldR - oldL || b - t != oldB - oldT) v.post { restack() }
  }

  init {
    (mainView.parent as? ViewGroup)?.let { parent ->
      parent.addView(
        view,
        parent.indexOfChild(mainView) + 1,
        ViewGroup.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
      )
    }
    view.addOnLayoutChangeListener(onLayout)
    player.addListener(listener)
  }

  /** Shows the file at [url], or nothing for null. */
  fun load(url: String?) {
    if (url == this.url) return
    this.url = url
    timeline = emptyList()
    update()
    restack()
    if (url == null) return

    thread(name = "second-subtitles") {
      val loaded = try {
        read(url)
      } catch (e: Exception) {
        Log.w(TAG, "Not loaded", e)
        null
      }
      handler.post {
        // another one was picked meanwhile, or the player is gone
        if (this.url != url) return@post
        if (loaded == null) {
          // so that picking it again tries again
          this.url = null
          restack()
          onError()
        } else {
          timeline = loaded
        }
        update()
      }
    }
  }

  /** The main subtitle was switched on or off. */
  fun onMainChanged() = restack()

  fun setMainStyle(style: SubtitleStyle?) {
    mainStyle = style
    // its padding is what the size of the text is taken from
    view.post { restack() }
  }

  fun setStyle(map: Map<*, *>) {
    style = SubtitleStyle.fromMap(map)
    arrangement = when (map["arrangement"]) {
      "below" -> Arrangement.BELOW
      "top" -> Arrangement.TOP
      else -> Arrangement.ABOVE
    }
    offset = ((map["offset"] as? Number)?.toFloat() ?: 0f).coerceIn(0f, 0.5f)
    view.setStyle(style.captionStyle)
    restack()
  }

  fun release() {
    url = null
    handler.removeCallbacksAndMessages(null)
    player.removeListener(listener)
    view.removeOnLayoutChangeListener(onLayout)
    (view.parent as? ViewGroup)?.removeView(view)
  }

  private fun read(url: String): List<CuesWithTiming> {
    val source = dataSourceFactory.createDataSource()
    val data = try {
      source.open(DataSpec(Uri.parse(url)))
      DataSourceUtil.readToEnd(source)
    } finally {
      DataSourceUtil.closeQuietly(source)
    }
    val result = mutableListOf<CuesWithTiming>()
    // WebVTT, as the main one (see LumenPlayer.setSource)
    val format = Format.Builder().setSampleMimeType(MimeTypes.TEXT_VTT).build()
    DefaultSubtitleParserFactory().create(format)
      .parse(data, SubtitleParser.OutputOptions.allCues()) { result.add(it) }
    return result.sortedBy { it.startTimeUs }
  }

  /** Shows what belongs to the current position, and comes back when that changes. */
  private fun update() {
    handler.removeCallbacks(tick)
    val positionUs = player.currentPosition * 1000
    val index = timeline.binarySearchBy(positionUs) { it.startTimeUs }
      .let { if (it >= 0) it else -it - 2 }
    val current = timeline.getOrNull(index)?.takeIf { positionUs < endOf(it) }

    val now = current?.let(::textOf) ?: ""
    if (now.toString() != text.toString()) {
      text = now
      arrange()
    }

    if (timeline.isEmpty() || !player.isPlaying) return
    val nextUs = current?.let(::endOf)
      ?: timeline.getOrNull(index + 1)?.startTimeUs
      ?: return
    val delay = (nextUs - positionUs) / 1000 / player.playbackParameters.speed
    // not all the way at once: the position is only as good as the clock
    handler.postDelayed(tick, delay.toLong().coerceIn(MIN_TICK_MS, MAX_TICK_MS))
  }

  private fun endOf(cues: CuesWithTiming): Long =
    if (cues.durationUs == C.TIME_UNSET) Long.MAX_VALUE else cues.startTimeUs + cues.durationUs

  /** Everything said at once, as one text: where it goes is up to the settings. */
  private fun textOf(cues: CuesWithTiming): CharSequence {
    val result = SpannableStringBuilder()
    for (cue in cues.cues.sortedBy { it.line }) {
      val text = cue.text?.trim() ?: continue
      if (text.isEmpty()) continue
      if (result.isNotEmpty()) result.append('\n')
      // without the styles of the file
      result.append(text.toString())
    }
    return result
  }

  private fun restack() {
    liftedText = null
    arrange()
  }

  /** Puts both subtitles where they belong, so that neither is over the other. */
  private fun arrange() {
    val height = mainView.height
    if (height == 0) return
    val textSize = style.textSizeFraction * (height - mainView.paddingBottom)
    val gap = (offset * height).toInt()

    view.setFixedTextSize(TypedValue.COMPLEX_UNIT_PX, textSize)
    view.setCues(
      if (text.isEmpty()) emptyList() else listOf(
        Cue.Builder()
          .setText(text)
          .setTextAlignment(Layout.Alignment.ALIGN_CENTER)
          .apply {
            if (arrangement == Arrangement.TOP) {
              setLine(0f, Cue.LINE_TYPE_FRACTION)
              setLineAnchor(Cue.ANCHOR_TYPE_START)
            } else {
              setLine(-1f, Cue.LINE_TYPE_NUMBER)
            }
          }
          .build()
      )
    )

    val bottomCues = mainCues.filter { !it.text.isNullOrEmpty() && isAtBottom(it) }
    val hasMain = player.trackSelectionParameters.disabledTrackTypes.contains(C.TRACK_TYPE_TEXT).not()
    val base = mainView.paddingBottom.toFloat()
    when {
      url == null || arrangement == Arrangement.TOP -> {
        mainView.translationY = 0f
        view.translationY = gap.toFloat()
      }
      arrangement == Arrangement.ABOVE -> {
        mainView.translationY = 0f
        val below = if (hasMain) mainBlock(bottomCues) + gap else 0
        view.translationY = -base - liftOf(text.toString(), below)
      }
      else -> {
        view.translationY = -base
        val below = max(measure(text, textSize).height, lineHeight(textSize)) + gap
        // one at the top of the picture stays there
        mainView.translationY =
          if (bottomCues.isEmpty()) 0f else -liftOf(bottomCues.joinToString("\n") { "${it.text}" }, below).toFloat()
      }
    }
  }

  /**
   * The two rarely come and go together. While the upper one is being read it only makes more
   * room for the lower one, and does not drop when that is gone. Not at once, though: the lower
   * one may still be the line before, about to change too.
   */
  private fun liftOf(upperText: String, needed: Int): Int {
    val now = SystemClock.uptimeMillis()
    if (upperText != liftedText) {
      liftedText = upperText
      liftedAt = now
    }
    lift = if (now - liftedAt < SETTLING_MS) needed else max(lift, needed)
    return lift
  }

  private fun isAtBottom(cue: Cue): Boolean = when {
    cue.line == Cue.DIMEN_UNSET -> true
    cue.lineType == Cue.LINE_TYPE_NUMBER -> cue.line < 0
    else -> cue.line > 0.5f
  }

  /** How high the main subtitle reaches, no less than one line: the next one is on its way. */
  private fun mainBlock(cues: List<Cue>): Int {
    val textSize = mainTextSize()
    val line = lineHeight(textSize)
    val room = mainView.height - mainView.paddingBottom
    return cues.maxOfOrNull { cue ->
      val block = measure(cue.text ?: "", textSize)
      when {
        cue.line == Cue.DIMEN_UNSET -> block.height
        // the last line is -1
        cue.lineType == Cue.LINE_TYPE_NUMBER -> max(block.height, (-(cue.line + 1) * line).toInt())
        cue.lineAnchor == Cue.ANCHOR_TYPE_END -> ((1 - cue.line) * room).toInt() + block.height
        else -> max(block.height, ((1 - cue.line) * room).toInt())
      }
    }.let { max(it ?: 0, line) }
  }

  private fun mainTextSize(): Float {
    val fraction = mainStyle?.textSizeFraction ?: run {
      val captions = mainView.context.getSystemService(Context.CAPTIONING_SERVICE) as? CaptioningManager
      SubtitleView.DEFAULT_TEXT_SIZE_FRACTION * (captions?.takeIf { it.isEnabled }?.fontScale ?: 1f)
    }
    return fraction * (mainView.height - mainView.paddingBottom)
  }

  private fun lineHeight(textSize: Float): Int = measure("A", textSize).height

  /** The text as a SubtitleView lays it out. */
  private fun measure(text: CharSequence, textSize: Float): StaticLayout {
    val width = mainView.width - 2 * (textSize * SIDE_PADDING + 0.5f).toInt()
    val paint = TextPaint(TextPaint.ANTI_ALIAS_FLAG).apply { this.textSize = textSize }
    @Suppress("DEPRECATION")
    return StaticLayout(text, paint, max(width, 1), Layout.Alignment.ALIGN_CENTER, 1f, 0f, true)
  }
}
