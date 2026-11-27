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
import android.content.pm.PackageManager;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;

public final class SyncJobService extends JobService {
    private static final int JOB_ID = 793413;
    private static final String CHANNEL = "post-updates";
    private volatile Thread worker;

    public static boolean schedule(Context context) {
        JobScheduler scheduler = context.getSystemService(JobScheduler.class);
        if (!context.getSharedPreferences("reader", MODE_PRIVATE).getBoolean("monitor", true)) {
            scheduler.cancel(JOB_ID);
            return true;
        }
        // Do not reset the periodic window whenever the reader is opened.
        if (scheduler.getPendingJob(JOB_ID) != null) return true;
        return scheduler.schedule(new JobInfo.Builder(JOB_ID, new ComponentName(context, SyncJobService.class))
                .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                .setPeriodic(15 * 60_000L, 5 * 60_000L)
                .setPersisted(true)
                .build()) == JobScheduler.RESULT_SUCCESS;
    }

    public static void createChannel(Context context) {
        NotificationChannel channel = new NotificationChannel(CHANNEL,
                context.getString(R.string.notification_channel), NotificationManager.IMPORTANCE_DEFAULT);
        channel.setDescription(context.getString(R.string.notification_description));
        context.getSystemService(NotificationManager.class).createNotificationChannel(channel);
    }

    public static void notifyChanges(Context context, ArchiveStore.Result result) {
        if (result.firstSync || result.newCount + result.changedCount + result.unavailableCount == 0) return;
        createChannel(context);
        if (Build.VERSION.SDK_INT >= 33 && context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)
                != PackageManager.PERMISSION_GRANTED) return;
        Intent intent = new Intent(context, MainActivity.class)
                .putExtra("postId", result.targetPostId)
                .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP | Intent.FLAG_ACTIVITY_SINGLE_TOP);
        PendingIntent open = PendingIntent.getActivity(context, 0, intent,
                PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
        Notification notification = new Notification.Builder(context, CHANNEL)
                .setSmallIcon(R.drawable.ic_notification)
                .setContentTitle(context.getString(R.string.app_name))
                .setContentText(result.summary())
                .setStyle(new Notification.BigTextStyle().bigText(result.summary()))
                .setContentIntent(open).setAutoCancel(true).build();
        context.getSystemService(NotificationManager.class).notify(JOB_ID, notification);
    }

    @Override public boolean onStartJob(JobParameters params) {
        if (!getSharedPreferences("reader", MODE_PRIVATE).getBoolean("monitor", true)) return false;
        worker = new Thread(() -> {
            boolean retry = false;
            try {
                ArchiveStore.Result result = new ArchiveStore(this).sync();
                getSharedPreferences("reader", MODE_PRIVATE).edit().remove("syncError").apply();
                if (!Thread.currentThread().isInterrupted()) notifyChanges(this, result);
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
