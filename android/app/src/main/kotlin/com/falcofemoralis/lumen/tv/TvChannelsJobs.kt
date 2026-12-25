package com.falcofemoralis.lumen.tv

import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import androidx.tvprovider.media.tv.TvContractCompat
import com.falcofemoralis.lumen.BackgroundDart

/** The jobs that refresh the channels while the app is closed. */
object TvChannelsJobs {
  private const val PERIODIC_ID = 7311
  private const val ONCE_ID = 7312

  private fun scheduler(context: Context) = context.getSystemService(JobScheduler::class.java)

  /** Left alone when it is there already: scheduling it again would start its period over. */
  fun schedulePeriodic(context: Context, hours: Int) {
    val scheduler = scheduler(context) ?: return
    val interval = hours * 60L * 60 * 1000
    if (scheduler.getPendingJob(PERIODIC_ID)?.intervalMillis == interval) return
    scheduler.schedule(job(context, PERIODIC_ID).setPersisted(true).setPeriodic(interval).build())
  }

  /** As soon as there is a network. */
  fun scheduleOnce(context: Context) {
    scheduler(context)?.schedule(job(context, ONCE_ID).build())
  }

  fun cancel(context: Context) {
    val scheduler = scheduler(context) ?: return
    scheduler.cancel(PERIODIC_ID)
    scheduler.cancel(ONCE_ID)
  }

  private fun job(context: Context, id: Int) =
    JobInfo.Builder(id, ComponentName(context, TvChannelsJobService::class.java))
      .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
}

class TvChannelsJobService : JobService() {
  private companion object {
    /** Well before the ten minutes after which the system kills a job. */
    const val TIMEOUT_MS = 5L * 60 * 1000
  }

  private val stopped = HashSet<Int>()

  override fun onStartJob(params: JobParameters): Boolean {
    stopped.remove(params.jobId)
    BackgroundDart.run(this, "syncChannels", null, TIMEOUT_MS) { _, _ ->
      if (!stopped.remove(params.jobId)) jobFinished(params, false)
    }
    return true
  }

  /** Cut short (the network went away): run it again. */
  override fun onStopJob(params: JobParameters): Boolean {
    stopped.add(params.jobId)
    return true
  }
}

/** The launcher sends this once after an install or update, asking for the channels. */
class TvChannelsInitializeReceiver : BroadcastReceiver() {
  override fun onReceive(context: Context, intent: Intent) {
    if (intent.action == TvContractCompat.ACTION_INITIALIZE_PROGRAMS) TvChannelsJobs.scheduleOnce(context)
  }
}
