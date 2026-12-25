package com.falcofemoralis.lumen.downloads

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.wifi.WifiManager
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat

/** Keeps the app's process, the CPU and the Wi-Fi up while [DownloadEngine] is busy. */
class DownloadService : Service() {
  companion object {
    private const val TAG = "LumenDownloads"
    private const val CHANNEL = "downloads"
    private const val NOTIFICATION = 7301

    private var instance: DownloadService? = null

    /** All on the main thread, like the service itself. */
    fun start(context: Context) {
      if (instance != null) return
      try {
        ContextCompat.startForegroundService(context, Intent(context, DownloadService::class.java))
      } catch (e: IllegalStateException) {
        // Not allowed from the background; it goes on for as long as the process lives.
        Log.w(TAG, "The download service could not start", e)
      }
    }

    fun update() {
      instance?.showProgress()
    }

    /** A service still starting has no instance yet: it checks for itself. */
    fun finish() {
      instance?.end()
    }
  }

  private var wakeLock: PowerManager.WakeLock? = null
  private var wifiLock: WifiManager.WifiLock? = null
  private var shown: Pair<String, Int?>? = null

  override fun onBind(intent: Intent?): IBinder? = null

  override fun onCreate() {
    super.onCreate()
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
      getSystemService(NotificationManager::class.java).createNotificationChannel(
        NotificationChannel(CHANNEL, "Downloads", NotificationManager.IMPORTANCE_LOW)
      )
    }
    wakeLock = (getSystemService(Context.POWER_SERVICE) as PowerManager)
      .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "lumen:downloads")
      .apply { acquire() }
    @Suppress("DEPRECATION")
    wifiLock = (applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager)
      ?.createWifiLock(WifiManager.WIFI_MODE_FULL_HIGH_PERF, "lumen:downloads")
      ?.apply { acquire() }
  }

  override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
    val engine = DownloadEngine.get(this)
    // Always, even if there is nothing left to do: Android demands it of a service
    // started this way.
    try {
      ServiceCompat.startForeground(
        this,
        NOTIFICATION,
        notification(engine.summary()),
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC else 0
      )
    } catch (e: IllegalStateException) {
      Log.w(TAG, "Not allowed in the foreground", e)
      stopSelf()
      return START_NOT_STICKY
    }
    instance = this
    if (engine.hasActive) {
      // Restarted by the system after it killed the process.
      if (intent == null) engine.start()
    } else {
      end()
    }
    return START_STICKY
  }

  /** Android 15 gives this kind of service six hours a day in the background. */
  override fun onTimeout(startId: Int, fgsType: Int) {
    DownloadEngine.get(this).pauseAll()
    end()
  }

  private fun end() {
    instance = null
    ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
    stopSelf()
  }

  override fun onDestroy() {
    if (instance === this) instance = null
    wakeLock?.takeIf { it.isHeld }?.release()
    wifiLock?.takeIf { it.isHeld }?.release()
    super.onDestroy()
  }

  private fun showProgress() {
    val summary = DownloadEngine.get(this).summary()
    if (summary == shown || summary.first.isEmpty()) return
    getSystemService(NotificationManager::class.java).notify(NOTIFICATION, notification(summary))
  }

  private fun notification(summary: Pair<String, Int?>): Notification {
    shown = summary
    val (title, percent) = summary
    val open = packageManager.getLaunchIntentForPackage(packageName)?.let {
      PendingIntent.getActivity(this, 0, it, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
    }
    return NotificationCompat.Builder(this, CHANNEL)
      .setSmallIcon(android.R.drawable.stat_sys_download)
      .setContentTitle(title.ifEmpty { applicationInfo.loadLabel(packageManager) })
      .setContentText(percent?.let { "$it%" })
      .setProgress(100, percent ?: 0, percent == null)
      .setContentIntent(open)
      .setOngoing(true)
      .setOnlyAlertOnce(true)
      .setCategory(NotificationCompat.CATEGORY_PROGRESS)
      .build()
  }
}
