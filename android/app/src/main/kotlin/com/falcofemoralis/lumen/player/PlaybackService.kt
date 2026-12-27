package com.falcofemoralis.lumen.player

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.os.IBinder
import androidx.media3.common.util.UnstableApi
import androidx.media3.session.MediaSession
import androidx.media3.session.MediaSessionService

/**
 * Puts the player into the notification shade and on the lock screen, and keeps the process up
 * while something plays with the app in the background. Media3 does all of that for a session
 * that belongs to a service; the player itself stays with [LumenPlayer].
 *
 * All on the main thread, like the service itself.
 */
@UnstableApi
class PlaybackService : MediaSessionService() {
  companion object {
    private var session: MediaSession? = null
    private var instance: PlaybackService? = null
    private var connection: ServiceConnection? = null

    /** Shows [session] for as long as it has something to play. */
    fun show(context: Context, session: MediaSession) {
      hide(context)
      this.session = session
      // Bound, it lives while the player does; Media3 starts it once there is playback.
      val connection = object : ServiceConnection {
        override fun onServiceConnected(name: ComponentName?, service: IBinder?) = Unit
        override fun onServiceDisconnected(name: ComponentName?) = Unit
      }
      this.connection = connection
      val intent = Intent(context, PlaybackService::class.java).setAction(SERVICE_INTERFACE)
      context.applicationContext.bindService(intent, connection, Context.BIND_AUTO_CREATE)
    }

    /** To be called before the session is released. */
    fun hide(context: Context) {
      val shown = session ?: return
      session = null
      instance?.let {
        if (it.isSessionAdded(shown)) it.removeSession(shown)
        it.stopSelf()
      }
      connection?.let(context.applicationContext::unbindService)
      connection = null
    }
  }

  override fun onCreate() {
    super.onCreate()
    instance = this
    session?.let(::addSession)
  }

  override fun onGetSession(controllerInfo: MediaSession.ControllerInfo): MediaSession? = session

  /** Swiped away from the recent apps: the film is not to go on without a way back to it. */
  override fun onTaskRemoved(rootIntent: Intent?) = pauseAllPlayersAndStopSelf()

  override fun onDestroy() {
    if (instance === this) instance = null
    super.onDestroy()
  }
}
