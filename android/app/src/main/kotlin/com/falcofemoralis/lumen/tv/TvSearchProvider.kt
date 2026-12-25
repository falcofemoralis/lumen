package com.falcofemoralis.lumen.tv

import android.app.SearchManager
import android.content.ContentProvider
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.database.Cursor
import android.database.MatrixCursor
import android.net.Uri
import android.provider.BaseColumns

/**
 * Answers the TV's global search box with the app's own search (port of the RN app's
 * react-native-tv-search), see
 * https://developer.android.com/training/tv/discovery/searchable
 *
 * Exported and without a permission: requiring GLOBAL_SEARCH would let in the system's
 * search only, and shut out the search apps and launchers most TV boxes come with. What it
 * gives away are public search results.
 *
 * Its authority, `<applicationId>.search`, is also written in the `search_authority`
 * string (build.gradle.kts), which searchable.xml points at.
 */
class TvSearchProvider : ContentProvider() {
  companion object {
    /** As `searchSuggestThreshold` in searchable.xml: titles can be this short. */
    private const val MIN_LENGTH = 2

    /** Search boxes drop an app that takes longer; the results are stored all the same. */
    private const val WAIT_MS = 8_000L
    private const val FRESH_MS = 5L * 60 * 1000
    private const val DEFAULT_LIMIT = 10

    private val COLUMNS = arrayOf(
      BaseColumns._ID,
      SearchManager.SUGGEST_COLUMN_TEXT_1,
      SearchManager.SUGGEST_COLUMN_TEXT_2,
      SearchManager.SUGGEST_COLUMN_RESULT_CARD_IMAGE,
      SearchManager.SUGGEST_COLUMN_CONTENT_TYPE,
      SearchManager.SUGGEST_COLUMN_PRODUCTION_YEAR,
      SearchManager.SUGGEST_COLUMN_IS_LIVE,
      SearchManager.SUGGEST_COLUMN_INTENT_ACTION,
      SearchManager.SUGGEST_COLUMN_INTENT_DATA
    )

    private fun changesUri(context: Context, key: String): Uri = Uri.Builder()
      .scheme("content")
      .authority("${context.packageName}.search")
      .appendPath(SearchManager.SUGGEST_URI_PATH_QUERY)
      .appendPath(key)
      .build()

    /** For a search box still showing the query: its results came in. */
    fun notifyChanged(context: Context, key: String) =
      context.contentResolver.notifyChange(changesUri(context, key), null)
  }

  override fun onCreate(): Boolean = true

  override fun query(
    uri: Uri,
    projection: Array<out String>?,
    selection: String?,
    selectionArgs: Array<out String>?,
    sortOrder: String?
  ): Cursor? {
    val context = context ?: return null
    if (uri.pathSegments.firstOrNull() != SearchManager.SUGGEST_URI_PATH_QUERY) return null

    val cursor = MatrixCursor(COLUMNS)
    val store = TvSearchStore.get(context)
    val query = uri.pathSegments.getOrNull(1) ?: selectionArgs?.firstOrNull() ?: ""
    val key = TvSearchStore.normalize(query)
    if (key.length < MIN_LENGTH || !store.isEnabled) return cursor

    if (!store.isFresh(key, FRESH_MS)) TvSearchQuery.await(context, query.trim(), WAIT_MS)

    val limit = uri.getQueryParameter(SearchManager.SUGGEST_PARAMETER_LIMIT)?.toIntOrNull()?.takeIf { it > 0 }
    store.read(key, limit ?: DEFAULT_LIMIT).forEachIndexed { index, row ->
      cursor.addRow(
        arrayOf<Any?>(
          index,
          row.title,
          row.subtitle,
          row.poster,
          // The search box only takes an app for a source of video by this.
          "video/mp4",
          row.year,
          0,
          Intent.ACTION_VIEW,
          row.link
        )
      )
    }
    cursor.setNotificationUri(context.contentResolver, changesUri(context, key))
    return cursor
  }

  override fun getType(uri: Uri): String? =
    if (uri.pathSegments.firstOrNull() == SearchManager.SUGGEST_URI_PATH_QUERY) SearchManager.SUGGEST_MIME_TYPE else null

  override fun insert(uri: Uri, values: ContentValues?): Uri? = throw UnsupportedOperationException()

  override fun update(uri: Uri, values: ContentValues?, selection: String?, args: Array<out String>?): Int =
    throw UnsupportedOperationException()

  override fun delete(uri: Uri, selection: String?, args: Array<out String>?): Int =
    throw UnsupportedOperationException()
}
