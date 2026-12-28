package com.falcofemoralis.lumen.tv

import android.content.Context
import com.falcofemoralis.lumen.BackgroundDart
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

/**
 * Runs the app's search for [TvSearchProvider], one at a time: the search box asks on every
 * letter, so a newer query takes the place of the one still waiting.
 *
 * The provider's thread is held until the answer is there. Letting it go and answering
 * later does not work: nothing would keep the process from being frozen meanwhile.
 */
internal object TvSearchQuery {
  /** What Dart gets; the caller waits a lot less. */
  private const val TASK_TIMEOUT_MS = 60_000L

  private val lock = Any()
  private val io = Executors.newSingleThreadExecutor()
  private var running = false
  private var pending: String? = null
  private val waiters = mutableMapOf<String, MutableSet<CountDownLatch>>()

  /** Searches and waits until the results are stored, at most [timeoutMs]. */
  fun await(context: Context, query: String, timeoutMs: Long) {
    val key = TvSearchStore.normalize(query)
    val latch = CountDownLatch(1)
    val dropped = synchronized(lock) {
      waiters.getOrPut(key) { mutableSetOf() }.add(latch)
      pending.also { pending = query }?.let(TvSearchStore::normalize)?.takeIf { it != key }
    }
    dropped?.let(::release)
    next(context.applicationContext)
    try {
      latch.await(timeoutMs, TimeUnit.MILLISECONDS)
    } catch (_: InterruptedException) {
      Thread.currentThread().interrupt()
    } finally {
      synchronized(lock) {
        waiters[key]?.let {
          it.remove(latch)
          if (it.isEmpty()) waiters.remove(key)
        }
      }
    }
  }

  private fun release(key: String) {
    synchronized(lock) { waiters[key]?.toList() }?.forEach { it.countDown() }
  }

  private fun next(context: Context) {
    val query = synchronized(lock) {
      if (running) return
      val query = pending ?: return
      pending = null
      running = true
      query
    }
    BackgroundDart.run(context, "search", query, TASK_TIMEOUT_MS) { ok, value ->
      io.execute {
        val key = TvSearchStore.normalize(query)
        // A failed search stores nothing, so the next letter tries again.
        if (ok) runCatching { store(context, key, value as List<*>?) }
        synchronized(lock) { running = false }
        release(key)
        next(context)
      }
    }
  }

  private fun store(context: Context, key: String, rows: List<*>?) {
    val store = TvSearchStore.get(context)
    if (rows == null) {
      // Switched off, or the app was never set up. Opening the app turns it on again.
      store.isEnabled = false
      return
    }
    store.write(
      key,
      rows.map { item ->
        val row = item as Map<*, *>
        TvSearchRow(
          title = row["title"] as String,
          subtitle = row["subtitle"] as String?,
          poster = row["poster"] as String?,
          link = row["link"] as String,
          year = (row["year"] as Number?)?.toInt()
        )
      }
    )
    TvSearchProvider.notifyChanged(context, key)
  }
}
