package com.zefeng.eword;

import android.app.Activity;
import android.app.Instrumentation;
import android.app.NotificationManager;
import android.app.job.JobScheduler;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.os.Bundle;
import android.view.View;
import android.view.ViewGroup;
import android.webkit.WebView;
import org.json.JSONObject;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicReference;

/** No test dependencies: run with adb shell am instrument -w .../com.zefeng.eword.SmokeTest. */
public final class SmokeTest extends Instrumentation {
    private Bundle arguments;
    @Override public void onCreate(Bundle args) { arguments = args; start(); }

    @Override public void onStart() {
        Bundle results = new Bundle();
        Context context = getTargetContext();
        SharedPreferences prefs = context.getSharedPreferences("reader", Context.MODE_PRIVATE);
        boolean monitoring = prefs.getBoolean("monitor", true);
        Activity activity = null;
        try {
            prefs.edit().putBoolean("monitor", false).putBoolean("askedNotifications", true).commit();
            check(SyncJobService.schedule(context), "Cancel background checks");
            ArchiveStoreChecks.run(context);
            JSONObject archive = new ArchiveStore(context).read();
            if ("true".equals(arguments.getString("liveSync"))) {
                ArchiveStore.Result sync = new ArchiveStore(context).sync();
                archive = new ArchiveStore(context).read();
                check(archive.getBoolean("androidSyncBaselineComplete"), "Live sync commits baseline");
                results.putString("liveSync", sync.summary());
            }
            activity = startActivitySync(new Intent(context, MainActivity.class).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
            WebView web = findWeb(activity.getWindow().getDecorView());
            check(web != null, "Reader WebView exists");
            for (int i = 0; i < 150 && !"true".equals(js(web, "Boolean(window.readerReady)")); i++) Thread.sleep(100);
            check("true".equals(js(web, "Boolean(window.readerReady)")), "Reader ready");
            int count = Integer.parseInt(js(web, "document.querySelectorAll('article.post').length"));
            check(count > 0 && count <= archive.getJSONObject("posts").length(), "Bundled posts rendered");
            check("false".equals(js(web, "document.documentElement.scrollWidth > innerWidth + 1")), "No horizontal page overflow");
            js(web, "document.querySelectorAll('.quick-nav a')[2].click()");
            Thread.sleep(700);
            check("true".equals(js(web, "Math.abs(document.querySelector(location.hash).getBoundingClientRect().top) < 40")), "Month click keeps target in view");
            js(web, "window.toggleDirectory(); document.querySelectorAll('.toc-post-link')[45].click()");
            Thread.sleep(700);
            check("true".equals(js(web, "Math.abs(document.querySelector(location.hash).getBoundingClientRect().top) < 40")), "Directory click keeps target in view");
            check("true".equals(js(web, "window.toggleDirectory(); window.handleAndroidBack()")), "Directory opens and Back closes it");
            check("true".equals(js(web, "document.querySelector('.toggle-btn').click(); !document.querySelector('.toggle-btn').parentElement.classList.contains('collapsed')")), "Long article expands");
            check("true".equals(js(web, "document.querySelector('.post-image,.rich img').click(); document.getElementById('lightbox').classList.contains('show')")), "Image preview opens");
            check("true".equals(js(web, "window.handleAndroidBack()")), "Back closes image preview");
            check("true".equals(js(web, "document.getElementById('toc-search').value='__no_match_123__'; document.getElementById('toc-search').dispatchEvent(new Event('input')); document.getElementById('empty-tip').classList.contains('show')")), "Search empty state works");
            js(web, "document.getElementById('toc-search').value=''; document.getElementById('toc-search').dispatchEvent(new Event('input'))");

            prefs.edit().putBoolean("monitor", true).commit();
            check(SyncJobService.schedule(context), "Background job schedules");
            check(context.getSystemService(JobScheduler.class).getPendingJob(793413).isPersisted(), "Job survives reboot");
            prefs.edit().putBoolean("monitor", false).commit();
            SyncJobService.schedule(context);
            check(context.getSystemService(JobScheduler.class).getPendingJob(793413) == null, "Background job cancels");

            NotificationManager notifications = context.getSystemService(NotificationManager.class);
            notifications.cancel(793413);
            SyncJobService.notifyChanges(context, new ArchiveStore.Result(archive, 1, 0, 0, true, "1", count));
            check(notifications.getActiveNotifications().length == 0, "Baseline must not notify");
            SyncJobService.notifyChanges(context, new ArchiveStore.Result(archive, 1, 0, 0, false, "1", count));
            if (notifications.areNotificationsEnabled()) {
                boolean visible = false;
                for (int i = 0; i < 20; i++) {
                    if (notifications.getActiveNotifications().length == 1) { visible = true; break; }
                    Thread.sleep(50);
                }
                check(visible, "New post notification appears");
                check(notifications.getActiveNotifications()[0].getNotification().contentIntent != null, "Notification opens reader");
            }
            notifications.cancel(793413);
            results.putString("stream", "Archive merge, WebView reader (" + count + " posts), search, expansion, images, Back, jobs and notifications passed.\n");
            finish(Activity.RESULT_OK, results);
        } catch (Throwable error) {
            results.putString("stream", android.util.Log.getStackTraceString(error));
            finish(Activity.RESULT_CANCELED, results);
        } finally {
            prefs.edit().putBoolean("monitor", monitoring).commit();
            SyncJobService.schedule(context);
            if (activity != null) {
                Activity closing = activity;
                runOnMainSync(closing::finish);
            }
        }
    }

    private String js(WebView web, String script) throws Exception {
        CountDownLatch done = new CountDownLatch(1);
        AtomicReference<String> value = new AtomicReference<>();
        runOnMainSync(() -> web.evaluateJavascript(script, result -> { value.set(result); done.countDown(); }));
        check(done.await(10, TimeUnit.SECONDS), "JavaScript result timeout");
        return value.get();
    }

    private WebView findWeb(View view) {
        if (view instanceof WebView) return (WebView) view;
        if (view instanceof ViewGroup) {
            ViewGroup group = (ViewGroup) view;
            for (int i = 0; i < group.getChildCount(); i++) {
                WebView web = findWeb(group.getChildAt(i));
                if (web != null) return web;
            }
        }
        return null;
    }

    private static void check(boolean condition, String message) {
        if (!condition) throw new AssertionError(message);
    }
}
