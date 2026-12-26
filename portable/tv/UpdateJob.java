package org.micro23.micropandora.tv32;

import android.app.job.*;
import android.content.ComponentName;
import android.content.Context;
import android.util.Log;
import java.util.concurrent.atomic.AtomicBoolean;

/** The OS can batch network work and stop it when constraints change. No
 * playback, sign-in, prompts, install sessions or activity launches here. */
public final class UpdateJob extends JobService {
  private static final int JOB = 0x4d5054;
  private AtomicBoolean stopped;

  static void sync(Context context) {
    Context app = context.getApplicationContext();
    Updates.jobs.execute(() -> {
      try {
        JobScheduler scheduler = app.getSystemService(JobScheduler.class);
        JobInfo old = scheduler.getPendingJob(JOB);
        if (!UpdateInstallResult.state(app).getBoolean("auto", true)) {
          if (old != null) scheduler.cancel(JOB);
          return;
        }
        if (old != null && old.getIntervalMillis() == UpdateInstallPolicy.INTERVAL
            && old.isPersisted()) return;
        JobInfo job = new JobInfo.Builder(JOB, new ComponentName(app, UpdateJob.class))
            .setPeriodic(UpdateInstallPolicy.INTERVAL, 60 * 60_000L)
            .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
            .setPersisted(true)
            .setBackoffCriteria(5 * 60_000L, JobInfo.BACKOFF_POLICY_EXPONENTIAL)
            .build();
        if (scheduler.schedule(job) != JobScheduler.RESULT_SUCCESS)
          Log.w("MicroUpdates", "TV deferred scheduled checks");
      } catch (RuntimeException e) {
        // Older TV implementations can restrict persisted jobs. The independent
        // foreground deadline and manual updates remain available.
        Log.w("MicroUpdates", "Scheduled check unavailable: " + e.getClass().getSimpleName());
      }
    });
  }

  @Override public boolean onStartJob(JobParameters params) {
    if (!UpdateInstallResult.state(this).getBoolean("auto", true)) return false;
    Updates current = UpdateInstallResult.running.get();
    if (current != null && current.p.foreground && !current.p.closed) {
      current.check(false);
      return false;
    }
    AtomicBoolean token = stopped = new AtomicBoolean();
    Context app = getApplicationContext();
    Updates.jobs.execute(() -> {
      boolean retry = false;
      try {
        Updates.refresh(app, false, token);
      } catch (Exception e) {
        if (!token.get()) {
          Updates.failedCheck(UpdateInstallResult.state(app));
          Log.w("MicroUpdates", "Background refresh failed: " + e.getClass().getSimpleName());
          retry = true;
        }
      }
      boolean again = retry;
      main.post(() -> {
        if (stopped == token && !token.get()) {
          stopped = null;
          jobFinished(params, again);
        }
      });
    });
    return true;
  }

  private final android.os.Handler main = new android.os.Handler(android.os.Looper.getMainLooper());

  @Override public boolean onStopJob(JobParameters params) {
    if (stopped != null) stopped.set(true);
    return UpdateInstallResult.state(this).getBoolean("auto", true);
  }
}
