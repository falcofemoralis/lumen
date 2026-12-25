package com.falcofemoralis.lumen.downloads

import android.content.Context
import android.net.ConnectivityManager
import android.os.Handler
import android.os.Looper
import android.util.AtomicFile
import android.util.Log
import org.json.JSONArray
import java.io.File
import java.util.concurrent.Executors

/**
 * The download queue. It belongs to the process rather than to the activity, and
 * [DownloadService] keeps the process alive while anything is active, so films go on
 * downloading with the app in the background or closed. The list is written to disk: a
 * process that was killed continues where it was the next time it starts.
 *
 * What a file is (which film and episode) is only known to Dart, which keeps that in
 * MMKV like the RN app did. A finished task therefore stays listed until Dart has seen it.
 */
class DownloadEngine private constructor(private val context: Context) {
  companion object {
    private const val TAG = "LumenDownloads"
    private const val TICK_MS = 1_000L

    @Volatile private var instance: DownloadEngine? = null

    fun get(context: Context): DownloadEngine = instance ?: synchronized(this) {
      instance ?: DownloadEngine(context.applicationContext).also { instance = it }
    }
  }

  private val lock = Object()
  private val main = Handler(Looper.getMainLooper())
  private val threads = Executors.newCachedThreadPool()
  private val writer = Executors.newSingleThreadExecutor()
  private val store = AtomicFile(File(context.filesDir, "downloads.json"))
  private val tasks = LinkedHashMap<String, DownloadTask>()
  private var maxParallel = 4
  private var ticking = false

  /** Called on the main thread with every task, on changes and once a second. */
  var listener: ((List<Map<String, Any?>>) -> Unit)? = null

  private val tick = object : Runnable {
    override fun run() {
      ticking = hasActive
      publish()
      if (ticking) main.postDelayed(this, TICK_MS)
    }
  }

  init {
    try {
      val json = JSONArray(String(store.readFully()))
      for (i in 0 until json.length()) {
        val task = DownloadTask.fromJson(json.getJSONObject(i))
        if (task.state == DownloadState.RUNNING) task.state = DownloadState.QUEUED
        tasks[task.id] = task
      }
    } catch (_: java.io.FileNotFoundException) {
      // Nothing was ever downloaded.
    } catch (e: Exception) {
      Log.w(TAG, "The download list could not be read", e)
    }
  }

  val hasActive: Boolean get() = synchronized(lock) { tasks.values.any { it.isActive } }

  fun list(): List<Map<String, Any?>> = synchronized(lock) { tasks.values.map { it.toMap() } }

  /** The active films with their progress, for the notification. */
  fun summary(): Pair<String, Int?> = synchronized(lock) {
    val active = tasks.values.filter { it.isActive }
    val titles = active.map { it.title }.distinct()
    val total = active.sumOf { it.total }
    val known = total > 0 && active.none { !it.auxiliary && it.state == DownloadState.RUNNING && it.total == 0L }
    titles.joinToString(", ") to if (known) (active.sumOf { it.downloaded } * 100 / total).toInt().coerceIn(0, 100) else null
  }

  fun setMaxParallel(value: Int) {
    synchronized(lock) { maxParallel = value.coerceIn(1, 16) }
    changed()
  }

  /** Adds a download, or starts one of the same id again, continuing its file. */
  fun enqueue(task: DownloadTask) {
    synchronized(lock) {
      val existing = tasks[task.id]
      if (existing != null && existing.destination == task.destination) {
        existing.url = task.url
        existing.userAgent = task.userAgent
        if (!existing.isActive) queue(existing)
      } else {
        task.downloaded = File(task.destination).length()
        tasks[task.id] = task
      }
    }
    changed()
  }

  private fun queue(task: DownloadTask) {
    task.state = DownloadState.QUEUED
    task.error = null
  }

  fun pause(id: String) {
    synchronized(lock) {
      val task = tasks[id] ?: return
      if (!task.isActive) return
      task.state = DownloadState.PAUSED
      task.transfer?.stop()
    }
    changed()
  }

  fun resume(id: String) {
    synchronized(lock) {
      val task = tasks[id] ?: return
      if (task.isActive || task.state == DownloadState.DONE) return
      queue(task)
    }
    changed()
  }

  /** Stops everything, keeping the files (the system took the service away). */
  fun pauseAll() {
    val ids = synchronized(lock) { tasks.values.filter { it.isActive }.map { it.id } }
    ids.forEach(::pause)
  }

  /**
   * Forgets [ids] and deletes [files], once nothing writes to them any more, then the
   * [folders] this leaves empty. Blocks; not for the main thread.
   */
  fun remove(ids: List<String>, files: List<String>, folders: List<String>): Boolean {
    synchronized(lock) {
      val removed = ids.mapNotNull { tasks.remove(it) }
      removed.forEach { it.transfer?.stop() }
      val deadline = System.currentTimeMillis() + 5_000
      while (removed.any { it.transfer != null }) {
        val left = deadline - System.currentTimeMillis()
        if (left <= 0) break
        lock.wait(left)
      }
    }
    var clean = true
    for (path in files) {
      val file = File(path)
      if (file.isFile && !file.delete()) clean = false
    }
    for (path in folders) {
      val folder = File(path)
      if (folder.list()?.isEmpty() == true) folder.delete()
    }
    changed()
    return clean
  }

  /** Continues what was active when the process went away. */
  fun start() = changed()

  private fun changed() {
    pump()
    save()
    main.post {
      publish()
      if (hasActive) {
        DownloadService.start(context)
        if (!ticking) {
          ticking = true
          main.postDelayed(tick, TICK_MS)
        }
      } else {
        DownloadService.finish()
      }
    }
  }

  private fun publish() {
    listener?.invoke(list())
    DownloadService.update()
  }

  /** Starts what the queue has room for. The small files do not wait for the videos. */
  private fun pump() = synchronized(lock) {
    var running = tasks.values.count { !it.auxiliary && it.transfer != null }
    for (task in tasks.values) {
      // A task paused and resumed at once waits for its old transfer to let go of the file.
      if (task.state != DownloadState.QUEUED || task.transfer != null) continue
      if (!task.auxiliary) {
        if (running >= maxParallel) continue
        running++
      }
      val transfer = DownloadTransfer(task, ::isOnline)
      task.state = DownloadState.RUNNING
      task.transfer = transfer
      threads.execute { run(task, transfer) }
    }
  }

  private fun run(task: DownloadTask, transfer: DownloadTransfer) {
    var error: String? = null
    val done = try {
      transfer.run()
    } catch (e: DownloadException) {
      Log.w(TAG, "Download failed: ${e.code}", e)
      error = e.code
      false
    } catch (e: Exception) {
      Log.w(TAG, "Download failed", e)
      error = "network"
      false
    }
    synchronized(lock) {
      task.transfer = null
      // Unless paused, resumed or removed meanwhile.
      if (task.state == DownloadState.RUNNING) {
        when {
          done -> task.state = DownloadState.DONE
          error != null -> {
            task.state = DownloadState.FAILED
            task.error = error
          }
        }
      } else if (done && task.state == DownloadState.PAUSED) {
        task.state = DownloadState.DONE
      }
      lock.notifyAll()
    }
    changed()
  }

  private fun isOnline(): Boolean {
    val manager = context.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
    return manager.activeNetwork != null
  }

  private fun save() {
    val json = synchronized(lock) { JSONArray(tasks.values.map { it.toJson() }).toString() }
    writer.execute {
      val stream = try {
        store.startWrite()
      } catch (e: java.io.IOException) {
        Log.w(TAG, "The download list could not be saved", e)
        return@execute
      }
      try {
        stream.write(json.toByteArray())
        store.finishWrite(stream)
      } catch (e: java.io.IOException) {
        Log.w(TAG, "The download list could not be saved", e)
        store.failWrite(stream)
      }
    }
  }
}
