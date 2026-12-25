package com.falcofemoralis.lumen.downloads

import android.os.SystemClock
import android.system.ErrnoException
import android.system.OsConstants
import android.util.Log
import java.io.File
import java.io.IOException
import java.io.InputStream
import java.io.RandomAccessFile
import java.net.HttpURLConnection
import java.net.URL

/** A failure that trying again will not fix. */
class DownloadException(val code: String, message: String) : Exception(message)

/**
 * Fetches one task's file, on the calling thread, until it is whole, fails for good or is
 * stopped. The file grows at its destination, and whatever is there already is continued
 * from with a range request: after a pause, a dropped connection or an app restart.
 */
class DownloadTransfer(private val task: DownloadTask, private val isOnline: () -> Boolean) {
  companion object {
    private const val TAG = "LumenDownloads"
    private const val BUFFER = 128 * 1024
    private const val MAX_FAILURES = 10
    private const val MAX_WAIT_MS = 30_000L
    private const val OFFLINE_LIMIT_MS = 30 * 60_000L
    private const val MAX_REDIRECTS = 5
    private const val HTTP_RANGE_NOT_SATISFIABLE = 416
  }

  private val monitor = Object()

  @Volatile private var stopped = false
  @Volatile private var connection: HttpURLConnection? = null

  /** Ends the transfer soon; the engine learns of it when [run] returns. */
  fun stop() {
    synchronized(monitor) {
      stopped = true
      monitor.notifyAll()
    }
    // Unblocks a pending read. It may touch the network, hence not on the caller's thread.
    connection?.let { Thread { runCatching { it.disconnect() } }.start() }
  }

  /** True when the file is whole, false when stopped. */
  fun run(): Boolean {
    var failures = 0
    var offlineSince = 0L
    while (!stopped) {
      val before = task.downloaded
      try {
        if (transfer()) return true
        if (stopped) return false
        // Started over from nothing; not a failure of its own unless it keeps happening.
        failures++
      } catch (e: IOException) {
        if (stopped) return false
        Log.w(TAG, "Interrupted at ${task.downloaded}/${task.total}: $e")
        if (task.downloaded > before) failures = 0
        failures++
      }

      if (!isOnline()) {
        val now = SystemClock.elapsedRealtime()
        if (offlineSince == 0L) offlineSince = now
        if (now - offlineSince > OFFLINE_LIMIT_MS) throw DownloadException("network", "Offline for too long")
        failures = 0
        pause(5_000)
        continue
      }
      offlineSince = 0
      if (failures > MAX_FAILURES) throw DownloadException("network", "Too many failures")
      pause(minOf(1_000L shl minOf(failures - 1, 5).coerceAtLeast(0), MAX_WAIT_MS))
    }
    return false
  }

  private fun pause(ms: Long) {
    synchronized(monitor) {
      val end = SystemClock.elapsedRealtime() + ms
      while (!stopped) {
        val left = end - SystemClock.elapsedRealtime()
        if (left <= 0) break
        monitor.wait(left)
      }
    }
  }

  /** One request. False when the partial file was no use and was dropped, or on a stop. */
  private fun transfer(): Boolean {
    val file = File(task.destination)
    file.parentFile?.mkdirs()
    val existing = file.length()
    task.downloaded = existing

    val http = open(existing)
    connection = http
    try {
      if (stopped) return false
      val code = http.responseCode
      val offset: Long
      val total: Long
      when {
        code == HttpURLConnection.HTTP_PARTIAL -> {
          val range = Regex("""bytes (\d+)-\d+/(\d+|\*)""").find(http.getHeaderField("Content-Range") ?: "")
          offset = range?.groupValues?.get(1)?.toLongOrNull() ?: existing
          total = range?.groupValues?.get(2)?.toLongOrNull() ?: 0
          // Another file than the one half here (a renewed link to another encode).
          if (offset != existing || (task.total > 0 && total > 0 && total != task.total)) {
            return restart(file)
          }
        }
        code == HTTP_RANGE_NOT_SATISFIABLE -> {
          val size = (http.getHeaderField("Content-Range") ?: "").substringAfter("*/", "").toLongOrNull()
          if (size != null && size == existing) {
            task.total = size
            return true
          }
          return restart(file)
        }
        code in 200..299 -> {
          offset = 0
          total = http.contentLengthLong.coerceAtLeast(0)
          // A page in place of the film: a login wall or a dead link's error page.
          if (!task.auxiliary && http.contentType.orEmpty().startsWith("text/")) {
            throw DownloadException("link", "Got ${http.contentType}")
          }
        }
        code == 408 || code == 425 || code == 429 || code >= 500 -> throw IOException("HTTP $code")
        else -> throw DownloadException("link", "HTTP $code")
      }

      task.total = total
      task.downloaded = offset
      val free = file.parentFile?.usableSpace ?: 0
      if (total > 0 && free in 1 until (total - offset)) throw DownloadException("space", "No space left")

      http.inputStream.use { copy(it, file, offset) }
      if (stopped) return false
      if (total > 0 && task.downloaded < total) throw IOException("Unexpected end of stream")
      if (task.downloaded == 0L) throw IOException("Empty answer")
      task.total = task.downloaded
      return true
    } finally {
      connection = null
      http.disconnect()
    }
  }

  private fun restart(file: File): Boolean {
    onDisk { RandomAccessFile(file, "rw").use { it.setLength(0) } }
    task.downloaded = 0
    task.total = 0
    return false
  }

  private fun copy(input: InputStream, file: File, offset: Long) {
    val output = onDisk { RandomAccessFile(file, "rw").apply { setLength(offset); seek(offset) } }
    output.use {
      val buffer = ByteArray(BUFFER)
      while (!stopped) {
        val read = input.read(buffer)
        if (read < 0) return
        onDisk { output.write(buffer, 0, read) }
        task.downloaded += read
      }
    }
  }

  /** Tells the disk's failures, which end the download, from the network's. */
  private fun <T> onDisk(action: () -> T): T = try {
    action()
  } catch (e: IOException) {
    val errno = generateSequence(e as Throwable) { it.cause }.filterIsInstance<ErrnoException>().firstOrNull()?.errno
    throw DownloadException(if (errno == OsConstants.ENOSPC) "space" else "file", e.toString())
  }

  private fun open(existing: Long): HttpURLConnection {
    var url = URL(task.url)
    repeat(MAX_REDIRECTS) {
      val http = (url.openConnection() as HttpURLConnection).apply {
        connectTimeout = 15_000
        readTimeout = 30_000
        // By hand: HttpURLConnection does not follow one from http to https.
        instanceFollowRedirects = false
        setRequestProperty("Accept-Encoding", "identity")
        task.userAgent?.let { setRequestProperty("User-Agent", it) }
        if (existing > 0) setRequestProperty("Range", "bytes=$existing-")
      }
      connection = http
      val location = if (http.responseCode in setOf(301, 302, 303, 307, 308)) http.getHeaderField("Location") else null
      if (location == null) return http
      http.disconnect()
      url = URL(url, location)
      if (url.protocol != "http" && url.protocol != "https") throw DownloadException("link", "Redirect to $location")
    }
    throw DownloadException("link", "Too many redirects")
  }
}
