package com.falcofemoralis.lumen.tv

import android.content.Context
import android.database.Cursor
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.drawable.BitmapDrawable
import android.net.Uri
import android.provider.BaseColumns
import androidx.core.content.edit
import androidx.core.content.pm.PackageInfoCompat
import androidx.tvprovider.media.tv.ChannelLogoUtils
import androidx.tvprovider.media.tv.PreviewChannel
import androidx.tvprovider.media.tv.PreviewChannelHelper
import androidx.tvprovider.media.tv.PreviewProgram
import androidx.tvprovider.media.tv.TvContractCompat
import androidx.tvprovider.media.tv.TvContractCompat.PreviewProgramColumns

/** One row of the home screen. [providerId] is what a later sync recognizes it by. */
class ChannelSpec(
  val providerId: String,
  val name: String,
  val link: String,
  val programs: List<ProgramSpec>
)

/** One card of a row; [providerId] is unique within its channel. */
class ProgramSpec(
  val providerId: String,
  val title: String,
  val description: String?,
  val link: String,
  val poster: String?,
  val isSeries: Boolean
)

class PublishedChannel(val id: Long, val providerId: String?, val isBrowsable: Boolean)

/**
 * The recommendation channels on the Android TV home screen (port of the RN app's
 * react-native-tv-channels), see
 * https://developer.android.com/training/tv/discovery/recommendations-channel
 *
 * Channels are read straight from the provider and not through `PreviewChannelHelper`: its
 * reads crash on a row without a display name, and report no channel as browsable.
 */
class TvChannels(private val context: Context) {
  private companion object {
    const val LOGO_SIZE = 320
    const val PREFS = "tv_channels"
    const val LOGO_VERSION = "logo_version"
    val PROJECTION = arrayOf(
      BaseColumns._ID,
      TvContractCompat.BaseTvColumns.COLUMN_PACKAGE_NAME,
      TvContractCompat.Channels.COLUMN_INTERNAL_PROVIDER_ID,
      TvContractCompat.Channels.COLUMN_BROWSABLE
    )
  }

  private val helper = PreviewChannelHelper(context)

  fun published(): List<PublishedChannel> {
    val channels = mutableListOf<PublishedChannel>()
    context.contentResolver.query(TvContractCompat.Channels.CONTENT_URI, PROJECTION, null, null, null)?.use {
      while (it.moveToNext()) {
        val owner = it.text(1)
        if (owner != null && owner != context.packageName) continue
        channels.add(PublishedChannel(it.getLong(0), it.text(2), !it.isNull(3) && it.getInt(3) == 1))
      }
    }
    return channels
  }

  /** Makes the published channels and their cards the same as [specs]. */
  fun sync(specs: List<ChannelSpec>) {
    val existing = published()
    val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
    val version = PackageInfoCompat.getLongVersionCode(context.packageManager.getPackageInfo(context.packageName, 0))
    // An update of the app may have brought a new icon.
    val newLogo = prefs.getLong(LOGO_VERSION, 0) != version
    specs.forEachIndexed { index, spec ->
      val known = existing.firstOrNull { it.providerId == spec.providerId }
      val id = if (known != null) {
        // Without the logo, which would be uploaded again every time.
        context.contentResolver.update(
          TvContractCompat.buildChannelUri(known.id),
          channel(spec, withLogo = false).toContentValues(),
          null,
          null
        )
        if (newLogo) ChannelLogoUtils.storeChannelLogo(context, known.id, appIcon())
        known.id
      } else if (existing.isEmpty() && index == 0) {
        // The first channel of an app is shown without asking the user.
        helper.publishDefaultChannel(channel(spec, withLogo = true))
      } else {
        helper.publishChannel(channel(spec, withLogo = true))
      }
      if (id != -1L) syncPrograms(id, spec.programs)
    }
    val kept = specs.map { it.providerId }
    existing.filter { it.providerId != null && it.providerId !in kept }.forEach { helper.deletePreviewChannel(it.id) }
    prefs.edit { putLong(LOGO_VERSION, version) }
  }

  fun removeAll() = published().forEach { helper.deletePreviewChannel(it.id) }

  private fun channel(spec: ChannelSpec, withLogo: Boolean): PreviewChannel {
    val builder = PreviewChannel.Builder()
      .setDisplayName(spec.name)
      .setInternalProviderId(spec.providerId)
      .setAppLinkIntentUri(Uri.parse(spec.link))
    if (withLogo) builder.setLogo(appIcon())
    return builder.build()
  }

  /** Known cards are updated in place, so they keep their position and cached poster. */
  private fun syncPrograms(channelId: Long, specs: List<ProgramSpec>) {
    val existing = programs(channelId)
    specs.forEachIndexed { index, spec ->
      val builder = PreviewProgram.Builder()
        .setChannelId(channelId)
        .setInternalProviderId(spec.providerId)
        .setType(if (spec.isSeries) PreviewProgramColumns.TYPE_TV_SERIES else PreviewProgramColumns.TYPE_MOVIE)
        .setTitle(spec.title)
        .setIntentUri(Uri.parse(spec.link))
        .setPosterArtAspectRatio(PreviewProgramColumns.ASPECT_RATIO_MOVIE_POSTER)
        // the heaviest comes first
        .setWeight(specs.size - index)
      spec.description?.let { builder.setDescription(it) }
      spec.poster?.let { builder.setPosterArtUri(Uri.parse(it)) }
      val known = existing[spec.providerId]
      if (known == null) {
        helper.publishPreviewProgram(builder.build())
      } else {
        helper.updatePreviewProgram(known, builder.build())
      }
    }
    val kept = specs.mapTo(HashSet()) { it.providerId }
    existing.filterKeys { it !in kept }.values.forEach { helper.deletePreviewProgram(it) }
  }

  private fun programs(channelId: Long): Map<String, Long> {
    val programs = mutableMapOf<String, Long>()
    // The provider refuses a WHERE clause; the channel is part of the uri instead.
    val uri = TvContractCompat.buildPreviewProgramsUriForChannel(channelId)
    context.contentResolver.query(uri, null, null, null, null)?.use {
      while (it.moveToNext()) {
        val program = PreviewProgram.fromCursor(it)
        program.internalProviderId?.let { id -> programs[id] = program.id }
      }
    }
    return programs
  }

  private fun appIcon(): Bitmap {
    val icon = context.packageManager.getApplicationIcon(context.packageName)
    (icon as? BitmapDrawable)?.bitmap?.let { return it }
    val bitmap = Bitmap.createBitmap(LOGO_SIZE, LOGO_SIZE, Bitmap.Config.ARGB_8888)
    icon.setBounds(0, 0, LOGO_SIZE, LOGO_SIZE)
    icon.draw(Canvas(bitmap))
    return bitmap
  }

  private fun Cursor.text(index: Int): String? = if (isNull(index)) null else getString(index)
}
