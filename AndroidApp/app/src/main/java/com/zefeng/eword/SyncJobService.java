package com.zefeng.eword;

import android.Manifest;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.job.JobInfo;
import android.app.job.JobParameters;
import android.app.job.JobScheduler;
import android.app.job.JobService;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.PackageManager;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;

public final class SyncJobService extends JobService {
    private static final int JOB_ID = 793413;
    private static final String CHANNEL = "post-updates";
    public static final int[] SUPPORTED_INTERVALS = {15, 30, 60, 120};
    public static final String PREF_CHECK_INTERVAL = "checkIntervalMinutes";
    public static final String PREF_PENDING_BANNER = "pendingBannerText";
    private volatile Thread worker;

    public static int getCheckIntervalMinutes(Context context) {
        int saved = context.getApplicationContext()
                .getSharedPreferences("reader", MODE_PRIVATE)
                .getInt(PREF_CHECK_INTERVAL, 15);
        for (int supported : SUPPORTED_INTERVALS) {
            if (supported == saved) return saved;
        }
        return 15;
    }

    public static boolean schedule(Context context) {
        return schedule(context, false);
    }

    public static boolean schedule(Context context, boolean forceReschedule) {
        JobScheduler scheduler = context.getSystemService(JobScheduler.class);
        if (scheduler == null) return false;
        SharedPreferences prefs = context.getSharedPreferences("reader", MODE_PRIVATE);
        if (!prefs.getBoolean("monitor", true)) {
            scheduler.cancel(JOB_ID);
            return true;
        }
        long periodMs = getCheckIntervalMinutes(context) * 60_000L;
        long flexMs = Math.max(5 * 60_000L, Math.min(15 * 60_000L, periodMs / 3));
        JobInfo existing = scheduler.getPendingJob(JOB_ID);
        // Do not reset the periodic window whenever the reader is opened unless interval changed.
        if (!forceReschedule && existing != null && existing.getIntervalMillis() == periodMs) {
            return true;
        }
        return scheduler.schedule(new JobInfo.Builder(JOB_ID, new ComponentName(context, SyncJobService.class))
                .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                .setPeriodic(periodMs, flexMs)
                .setPersisted(true)
                .build()) == JobScheduler.RESULT_SUCCESS;
    }

    public static void createChannel(Context context) {
        NotificationChannel channel = new NotificationChannel(CHANNEL,
                context.getString(R.string.notification_channel), NotificationManager.IMPORTANCE_DEFAULT);
        channel.setDescription(context.getString(R.string.notification_description));
        NotificationManager manager = context.getSystemService(NotificationManager.class);
        if (manager != null) manager.createNotificationChannel(channel);
    }

    public static void notifyChanges(Context context, ArchiveStore.Result result) {
        if (result == null || result.firstSync || !result.hasChanges()) return;
        createChannel(context);
        if (Build.VERSION.SDK_INT >= 33 && context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)
                != PackageManager.PERMISSION_GRANTED) return;
        Intent intent = new Intent(context, MainActivity.class)
                .putExtra("postId", result.targetPostId)
                .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP | Intent.FLAG_ACTIVITY_SINGLE_TOP);
        PendingIntent open = PendingIntent.getActivity(context, 0, intent,
                PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);

        String summary = result.summary();
        String contentText = result.targetPostTitle != null && !result.targetPostTitle.isEmpty()
                ? summary + "：" + result.targetPostTitle
                : summary;
        StringBuilder bigText = new StringBuilder(summary);
        int shown = 0;
        for (ArchiveStore.ChangeItem change : result.changes) {
            if (shown >= 3) break;
            bigText.append("\n• [").append(change.kind).append("] ").append(change.title);
            shown++;
        }
        if (shown == 0 && result.targetPostTitle != null && !result.targetPostTitle.isEmpty()) {
            bigText.append('\n').append(result.targetPostTitle);
        }

        Notification notification = new Notification.Builder(context, CHANNEL)
                .setSmallIcon(R.drawable.ic_notification)
                .setContentTitle(context.getString(R.string.app_name))
                .setContentText(contentText)
                .setStyle(new Notification.BigTextStyle().bigText(bigText.toString()))
                .setContentIntent(open)
                .setAutoCancel(true)
                .build();
        NotificationManager manager = context.getSystemService(NotificationManager.class);
        if (manager != null) manager.notify(JOB_ID, notification);
    }

    @Override public boolean onStartJob(JobParameters params) {
        if (!getSharedPreferences("reader", MODE_PRIVATE).getBoolean("monitor", true)) return false;
        worker = new Thread(() -> {
            boolean retry = false;
            try {
                ArchiveStore.Result result = new ArchiveStore(this).sync();
                SharedPreferences.Editor editor = getSharedPreferences("reader", MODE_PRIVATE).edit()
                        .remove("syncError");
                if (!Thread.currentThread().isInterrupted() && !result.firstSync && result.hasChanges()) {
                    ArchiveStore.recordRecentChanges(this, result);
                    editor.putString(PREF_PENDING_BANNER,
                            getString(R.string.banner_update_suffix, result.summary()));
                    notifyChanges(this, result);
                }
                editor.apply();
            } catch (Exception error) {
                retry = true;
                if (!Thread.currentThread().isInterrupted()) {
                    getSharedPreferences("reader", MODE_PRIVATE).edit()
                            .putString("syncError", error.getMessage()).apply();
                }
            }
            Thread completed = Thread.currentThread();
            boolean needsRetry = retry;
            new Handler(Looper.getMainLooper()).post(() -> {
                if (worker == completed) {
                    worker = null;
                    jobFinished(params, needsRetry);
                }
            });
        }, "archive-background-sync");
        worker.start();
        return true;
    }

    @Override public boolean onStopJob(JobParameters params) {
        if (worker != null) worker.interrupt();
        worker = null;
        return getSharedPreferences("reader", MODE_PRIVATE).getBoolean("monitor", true);
    }

    @Override public void onDestroy() {
        if (worker != null) worker.interrupt();
        worker = null;
        super.onDestroy();
    }
}
