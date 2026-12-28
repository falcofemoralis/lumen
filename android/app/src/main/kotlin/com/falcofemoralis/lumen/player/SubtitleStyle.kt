package com.falcofemoralis.lumen.player

import android.graphics.Color
import android.util.Log
import android.view.View
import androidx.media3.common.util.UnstableApi
import androidx.media3.ui.CaptionStyleCompat
import androidx.media3.ui.SubtitleView

/**
 * How the subtitles look, resolved into the values media3 takes. Ported from the RN app's
 * react-native-subtitle-style module; Dart sends the same fields (see `SubtitleStyleRecord`
 * there), and a null style hands the subtitles back to the system captioning settings.
 */
@UnstableApi
data class SubtitleStyle(
  val textSizeFraction: Float,
  val bottomPaddingFraction: Float,
  val captionStyle: CaptionStyleCompat
) {
  companion object {
    private const val TAG = "SubtitleStyle"

    /** media3's own defaults, so a field Dart leaves out draws what the player would. */
    private const val DEFAULT_TEXT_SIZE_FRACTION = 0.0533f
    private const val DEFAULT_BOTTOM_PADDING_FRACTION = 0.08f

    private const val MIN_TEXT_SIZE_FRACTION = 0.02f
    private const val MAX_TEXT_SIZE_FRACTION = 0.25f
    private const val MAX_BOTTOM_PADDING_FRACTION = 0.5f

    private val EDGE_TYPES = mapOf(
      "none" to CaptionStyleCompat.EDGE_TYPE_NONE,
      "outline" to CaptionStyleCompat.EDGE_TYPE_OUTLINE,
      "dropShadow" to CaptionStyleCompat.EDGE_TYPE_DROP_SHADOW,
      "raised" to CaptionStyleCompat.EDGE_TYPE_RAISED,
      "depressed" to CaptionStyleCompat.EDGE_TYPE_DEPRESSED
    )

    fun fromMap(map: Map<*, *>): SubtitleStyle {
      fun float(key: String, fallback: Float) = (map[key] as? Number)?.toFloat() ?: fallback
      fun color(key: String, fallback: Int) = parseColor(map[key] as? String, fallback)

      return SubtitleStyle(
        textSizeFraction = float("textSizeFraction", DEFAULT_TEXT_SIZE_FRACTION)
          .coerceIn(MIN_TEXT_SIZE_FRACTION, MAX_TEXT_SIZE_FRACTION),
        bottomPaddingFraction = float("bottomPaddingFraction", DEFAULT_BOTTOM_PADDING_FRACTION)
          .coerceIn(0f, MAX_BOTTOM_PADDING_FRACTION),
        captionStyle = CaptionStyleCompat(
          color("foregroundColor", Color.WHITE),
          color("backgroundColor", Color.TRANSPARENT),
          color("windowColor", Color.TRANSPARENT),
          EDGE_TYPES[map["edgeType"] as? String] ?: CaptionStyleCompat.EDGE_TYPE_OUTLINE,
          color("edgeColor", Color.BLACK),
          null
        )
      )
    }

    private fun parseColor(color: String?, fallback: Int): Int {
      if (color == null) return fallback

      return try {
        Color.parseColor(color)
      } catch (e: IllegalArgumentException) {
        Log.w(TAG, "Ignoring unparseable colour \"$color\"", e)
        fallback
      }
    }
  }
}

/**
 * Puts a style (or the system one, for null) on a SubtitleView. See the RN
 * SubtitleStylePlugin for why embedded styles are switched off and why the offset is
 * padding rather than `setBottomPaddingFraction`.
 */
@UnstableApi
object SubtitleStyler {
  private val bottomPadding = BottomPadding()

  fun apply(subtitleView: SubtitleView, style: SubtitleStyle?) {
    subtitleView.removeOnLayoutChangeListener(bottomPadding)
    subtitleView.addOnLayoutChangeListener(bottomPadding)

    if (style == null) {
      subtitleView.setApplyEmbeddedStyles(true)
      subtitleView.setApplyEmbeddedFontSizes(true)
      subtitleView.setUserDefaultStyle()
      subtitleView.setUserDefaultTextSize()
      subtitleView.setBottomPaddingFraction(SubtitleView.DEFAULT_BOTTOM_PADDING_FRACTION)
      bottomPadding.fraction = 0f
      bottomPadding.apply(subtitleView)
      return
    }

    subtitleView.setApplyEmbeddedStyles(false)
    subtitleView.setApplyEmbeddedFontSizes(false)
    subtitleView.setStyle(style.captionStyle)
    subtitleView.setFractionalTextSize(style.textSizeFraction)
    subtitleView.setBottomPaddingFraction(0f)

    bottomPadding.fraction = style.bottomPaddingFraction
    bottomPadding.apply(subtitleView)
  }
}

/**
 * Moves the subtitles up by padding the view they are drawn in: WebVTT cues all carry a
 * line position, and media3 ignores the bottom padding fraction for those.
 *
 * The padding follows the height of the picture, which changes with the video's shape, the
 * resize mode and the comments panel. Setting it right in the layout callback is lost: the
 * view drops the new layout request when its current layout ends, so the text stays laid
 * out for the previous padding while being clipped to the new one. Hence the post.
 */
private class BottomPadding : View.OnLayoutChangeListener {
  var fraction: Float = 0f

  override fun onLayoutChange(
    view: View, left: Int, top: Int, right: Int, bottom: Int,
    oldLeft: Int, oldTop: Int, oldRight: Int, oldBottom: Int
  ) {
    if (bottom - top != oldBottom - oldTop) view.post { apply(view) }
  }

  fun apply(view: View) {
    val padding = (view.height * fraction).toInt()
    if (view.paddingBottom == padding) return
    view.setPadding(view.paddingLeft, view.paddingTop, view.paddingRight, padding)
  }
}
