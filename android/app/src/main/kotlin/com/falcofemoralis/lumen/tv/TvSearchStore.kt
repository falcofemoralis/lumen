package com.falcofemoralis.lumen.tv

import android.content.ContentValues
import android.content.Context
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper

class TvSearchRow(
  val title: String,
  val subtitle: String?,
  val poster: String?,
  val link: String,
  val year: Int?
)

/**
 * What the TV search was last answered with, by query, so that typing the same thing again
 * (or a search that took too long the first time) is answered at once.
 */
class TvSearchStore private constructor(context: Context) :
  SQLiteOpenHelper(context, "tv_search_results.db", null, 1) {

  companion object {
    private const val MAX_QUERIES = 50
    private val WHITESPACE = Regex("\\s+")

    @Volatile
    private var instance: TvSearchStore? = null

    fun get(context: Context): TvSearchStore = instance ?: synchronized(this) {
      instance ?: TvSearchStore(context.applicationContext).also { instance = it }
    }

    /** One entry for "Avatar" and " avatar ". */
    fun normalize(query: String): String = query.trim().replace(WHITESPACE, " ").lowercase()
  }

  private val preferences = context.getSharedPreferences("tv_search", Context.MODE_PRIVATE)

  /**
   * The setting, kept where the provider can read it without starting Dart. On until told
   * otherwise, so the search works right after an update; a search on an app that is not
   * set up yet turns it off (see TvSearchQuery).
   */
  var isEnabled: Boolean
    get() = preferences.getBoolean("enabled", true)
    set(value) = preferences.edit().putBoolean("enabled", value).apply()

  override fun onCreate(db: SQLiteDatabase) {
    db.execSQL(
      "CREATE TABLE results (query TEXT NOT NULL, position INTEGER NOT NULL, title TEXT NOT NULL, " +
        "subtitle TEXT, poster TEXT, link TEXT NOT NULL, year INTEGER, PRIMARY KEY (query, position))"
    )
    db.execSQL("CREATE TABLE queries (query TEXT PRIMARY KEY, updated_at INTEGER NOT NULL)")
  }

  override fun onUpgrade(db: SQLiteDatabase, oldVersion: Int, newVersion: Int) {
    db.execSQL("DROP TABLE IF EXISTS results")
    db.execSQL("DROP TABLE IF EXISTS queries")
    onCreate(db)
  }

  fun read(key: String, limit: Int): List<TvSearchRow> {
    val rows = mutableListOf<TvSearchRow>()
    readableDatabase.query(
      "results",
      arrayOf("title", "subtitle", "poster", "link", "year"),
      "query = ?",
      arrayOf(key),
      null,
      null,
      "position",
      "$limit"
    ).use {
      while (it.moveToNext()) {
        rows.add(
          TvSearchRow(
            title = it.getString(0),
            subtitle = it.getString(1),
            poster = it.getString(2),
            link = it.getString(3),
            year = if (it.isNull(4)) null else it.getInt(4)
          )
        )
      }
    }
    return rows
  }

  /** An empty list is stored too: it was searched, and there is nothing. */
  fun write(key: String, rows: List<TvSearchRow>) = transaction { db ->
    db.delete("results", "query = ?", arrayOf(key))
    rows.forEachIndexed { index, row ->
      db.insert(
        "results",
        null,
        ContentValues().apply {
          put("query", key)
          put("position", index)
          put("title", row.title)
          put("subtitle", row.subtitle)
          put("poster", row.poster)
          put("link", row.link)
          put("year", row.year)
        }
      )
    }
    db.insertWithOnConflict(
      "queries",
      null,
      ContentValues().apply {
        put("query", key)
        put("updated_at", System.currentTimeMillis())
      },
      SQLiteDatabase.CONFLICT_REPLACE
    )
    val kept = "SELECT query FROM queries ORDER BY updated_at DESC LIMIT $MAX_QUERIES"
    db.execSQL("DELETE FROM results WHERE query NOT IN ($kept)")
    db.execSQL("DELETE FROM queries WHERE query NOT IN ($kept)")
  }

  fun isFresh(key: String, ttlMs: Long): Boolean =
    readableDatabase.query("queries", arrayOf("updated_at"), "query = ?", arrayOf(key), null, null, null).use {
      it.moveToFirst() && System.currentTimeMillis() - it.getLong(0) < ttlMs
    }

  fun clear() = transaction { db ->
    db.delete("results", null, null)
    db.delete("queries", null, null)
  }

  private fun transaction(action: (SQLiteDatabase) -> Unit) {
    val db = writableDatabase
    db.beginTransaction()
    try {
      action(db)
      db.setTransactionSuccessful()
    } finally {
      db.endTransaction()
    }
  }
}
