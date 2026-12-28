package com.falcofemoralis.lumen.downloads

import org.json.JSONObject
import java.io.File

enum class DownloadState { QUEUED, RUNNING, PAUSED, FAILED, DONE }

/**
 * One file to download. Guarded by the engine's lock, except the byte counters, which
 * the transfer writes and everyone may read.
 */
class DownloadTask(
  val id: String,
  var url: String,
  val destination: String,
  /** What the notification calls it. */
  val title: String,
  /** A poster or a subtitle: not listed, not held in the queue behind the videos. */
  val auxiliary: Boolean,
  var userAgent: String?
) {
  var state = DownloadState.QUEUED

  /** Why it failed: `link`, `space`, `file` or `network`. */
  var error: String? = null

  @Volatile var downloaded = 0L
  @Volatile var total = 0L

  /** The transfer of this task, also while it is still winding down after a stop. */
  var transfer: DownloadTransfer? = null

  val isActive get() = state == DownloadState.QUEUED || state == DownloadState.RUNNING

  fun toMap(): Map<String, Any?> = mapOf(
    "id" to id,
    "url" to url,
    "destination" to destination,
    "auxiliary" to auxiliary,
    "state" to state.name.lowercase(),
    "error" to error,
    "downloaded" to downloaded,
    "total" to total
  )

  fun toJson(): JSONObject = JSONObject()
    .put("id", id)
    .put("url", url)
    .put("destination", destination)
    .put("title", title)
    .put("auxiliary", auxiliary)
    .put("userAgent", userAgent)
    .put("state", state.name)
    .put("error", error)
    .put("total", total)

  companion object {
    fun fromJson(json: JSONObject) = DownloadTask(
      id = json.getString("id"),
      url = json.getString("url"),
      destination = json.getString("destination"),
      title = json.optString("title"),
      auxiliary = json.optBoolean("auxiliary"),
      userAgent = json.optString("userAgent").ifEmpty { null }
    ).apply {
      state = DownloadState.valueOf(json.getString("state"))
      error = json.optString("error").ifEmpty { null }
      total = json.optLong("total")
      // The file itself is the record of how far it got.
      downloaded = File(destination).length()
    }
  }
}
