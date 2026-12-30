package com.falcofemoralis.lumen

import android.content.Context
import android.os.Handler
import android.os.Looper
import com.falcofemoralis.lumen.tv.TvChannelsChannel
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * Runs work that only the Dart side can do (the site's pages are parsed there, behind its
 * bot checks and cookies) while the app may be closed: the refresh of the home screen
 * channels and the TV's global search. The RN app used headless JS tasks for it.
 *
 * With the app open its own engine does the work, so the cookies have one owner. Without
 * it a Flutter engine with no UI is started on the `backgroundMain` entry point, and
 * stopped again once nothing has been asked of it for a while.
 *
 * Everything here runs on the main thread. The Dart end of `lumen/background` calls
 * `ready` once it can take work.
 */
object BackgroundDart {
  private const val CHANNEL = "lumen/background"
  private const val ENTRYPOINT = "backgroundMain"
  private const val IDLE_STOP_MS = 30_000L

  /** Answers [onDone] once: with the call's result, or failed ([ok] false). */
  private class Task(val method: String, val arguments: Any?, val onDone: (ok: Boolean, value: Any?) -> Unit) {
    private var done = false
    lateinit var timeout: Runnable

    fun finish(ok: Boolean, value: Any?) {
      if (done) return
      done = true
      main.removeCallbacks(timeout)
      onDone(ok, value)
    }
  }

  /** One engine's end: tasks wait in it until its Dart side is ready. */
  private class Host(messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, CHANNEL)
    private var ready = false
    private val waiting = mutableListOf<Task>()
    private val running = mutableSetOf<Task>()

    val isIdle get() = waiting.isEmpty() && running.isEmpty()

    init {
      channel.setMethodCallHandler { call, result ->
        if (call.method == "ready") {
          ready = true
          val tasks = waiting.toList()
          waiting.clear()
          tasks.forEach(::send)
          result.success(null)
        } else {
          result.notImplemented()
        }
      }
    }

    fun submit(task: Task) {
      if (ready) send(task) else waiting.add(task)
    }

    private fun send(task: Task) {
      running.add(task)
      channel.invokeMethod(task.method, task.arguments, object : MethodChannel.Result {
        override fun success(result: Any?) = end(true, result)
        override fun error(code: String, message: String?, details: Any?) = end(false, null)
        override fun notImplemented() = end(false, null)

        private fun end(ok: Boolean, value: Any?) {
          running.remove(task)
          task.finish(ok, value)
          stopWhenIdle()
        }
      })
    }

    fun drop(task: Task) {
      waiting.remove(task)
      running.remove(task)
    }

    /** The engine is going away: its answers will not come any more. */
    fun close() {
      channel.setMethodCallHandler(null)
      val tasks = waiting + running
      waiting.clear()
      running.clear()
      tasks.forEach { it.finish(false, null) }
    }
  }

  private val main = Handler(Looper.getMainLooper())
  private var app: Host? = null
  private var headless: Host? = null
  private var headlessEngine: FlutterEngine? = null
  private val stop = Runnable { if (headless?.isIdle == true) stopHeadless() }

  /** The app's own engine, from the activity. The returned function takes it back. */
  fun attach(messenger: BinaryMessenger): () -> Unit {
    val host = Host(messenger)
    app = host
    return {
      if (app === host) app = null
      host.close()
    }
  }

  /** Calls [method] on the Dart side; any thread. [onDone] is called on the main thread. */
  fun run(
    context: Context,
    method: String,
    arguments: Any?,
    timeoutMs: Long,
    onDone: (ok: Boolean, value: Any?) -> Unit
  ) {
    main.post {
      main.removeCallbacks(stop)
      val task = Task(method, arguments, onDone)
      val host = app ?: headless ?: startHeadless(context.applicationContext)
      task.timeout = Runnable {
        host.drop(task)
        task.finish(false, null)
        stopWhenIdle()
      }
      main.postDelayed(task.timeout, timeoutMs)
      host.submit(task)
    }
  }

  private fun startHeadless(context: Context): Host {
    val loader = FlutterInjector.instance().flutterLoader()
    loader.startInitialization(context)
    // The app may be opened in this process later, and the renderer is picked here.
    loader.ensureInitializationComplete(context, Renderer.engineFlags(context).toTypedArray())
    val engine = FlutterEngine(context)
    val messenger = engine.dartExecutor.binaryMessenger
    TvChannelsChannel.register(messenger, context, null)
    val host = Host(messenger)
    headlessEngine = engine
    headless = host
    engine.dartExecutor.executeDartEntrypoint(
      DartExecutor.DartEntrypoint(loader.findAppBundlePath(), ENTRYPOINT)
    )
    return host
  }

  private fun stopWhenIdle() {
    if (headless?.isIdle != true) return
    main.removeCallbacks(stop)
    main.postDelayed(stop, IDLE_STOP_MS)
  }

  private fun stopHeadless() {
    headless?.close()
    headless = null
    headlessEngine?.destroy()
    headlessEngine = null
  }
}
