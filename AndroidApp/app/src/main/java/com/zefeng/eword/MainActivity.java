package com.zefeng.eword;

import android.annotation.SuppressLint;
import android.Manifest;
import android.app.Activity;
import android.app.AlertDialog;
import android.content.ActivityNotFoundException;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.PackageManager;
import android.graphics.Color;
import android.graphics.Insets;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.provider.Settings;
import android.view.Gravity;
import android.view.View;
import android.view.WindowInsets;
import android.webkit.CookieManager;
import android.webkit.WebResourceRequest;
import android.webkit.WebResourceResponse;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.PopupMenu;
import android.widget.TextView;
import android.widget.Toast;
import android.window.OnBackInvokedDispatcher;

import org.json.JSONObject;
import java.io.ByteArrayInputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.util.Arrays;
import java.util.HashSet;
import java.util.Set;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

public final class MainActivity extends Activity {
    private static final String ORIGIN = "https://appassets.androidplatform.net";
    private static final Set<String> ASSETS = new HashSet<>(Arrays.asList("index.html", "reader.js", "reader-base.js",
            "reader-base.css", "mobile.css"));
    private final ExecutorService io = Executors.newSingleThreadExecutor();
    private volatile byte[] archiveBytes;
    private String loadedArchive = "";
    private String pendingPostId;
    private WebView web;
    private TextView status;
    private Button update;
    private SharedPreferences preferences;
    private boolean syncing;
    private boolean restoreOnLoad;
    private boolean initialLoad = true;

    @Override public void onCreate(Bundle state) {
        super.onCreate(state);
        preferences = getSharedPreferences("reader", MODE_PRIVATE);
        pendingPostId = state == null ? getIntent().getStringExtra("postId") : state.getString("postId");
        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setBackgroundColor(Color.rgb(255, 253, 248));
        if (Build.VERSION.SDK_INT >= 30) {
            getWindow().setDecorFitsSystemWindows(false);
            root.setOnApplyWindowInsetsListener((view, insets) -> {
                Insets padding = insets.getInsets(WindowInsets.Type.systemBars()
                        | WindowInsets.Type.displayCutout() | WindowInsets.Type.ime());
                view.setPadding(padding.left, padding.top, padding.right, padding.bottom);
                return insets;
            });
        } else root.setFitsSystemWindows(true);

        LinearLayout toolbar = new LinearLayout(this);
        toolbar.setGravity(Gravity.CENTER_VERTICAL);
        toolbar.setPadding(dp(8), 0, dp(8), 0);
        TextView title = new TextView(this);
        title.setText(R.string.app_name);
        title.setTextSize(17);
        title.setTextColor(Color.rgb(124, 45, 18));
        toolbar.addView(title, new LinearLayout.LayoutParams(0, -2, 1));
        toolbar.addView(button(R.string.directory, view -> web.evaluateJavascript(
                "window.toggleDirectory && window.toggleDirectory()", null)));
        update = button(R.string.update, view -> updateArchive());
        toolbar.addView(update);
        toolbar.addView(button(R.string.settings, this::showSettings));
        root.addView(toolbar, new LinearLayout.LayoutParams(-1, -2));
        status = new TextView(this);
        status.setText(R.string.loading);
        status.setTextSize(12);
        status.setPadding(dp(16), dp(3), dp(16), dp(7));
        status.setTextColor(Color.rgb(107, 114, 128));
        status.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);
        root.addView(status);

        web = new WebView(this);
        web.setBackgroundColor(Color.rgb(244, 239, 230));
        WebSettings settings = web.getSettings();
        settings.setJavaScriptEnabled(true);
        settings.setAllowFileAccess(false);
        settings.setAllowContentAccess(false);
        settings.setMixedContentMode(WebSettings.MIXED_CONTENT_NEVER_ALLOW);
        settings.setCacheMode(WebSettings.LOAD_NO_CACHE);
        settings.setBuiltInZoomControls(true);
        settings.setDisplayZoomControls(false);
        CookieManager.getInstance().setAcceptCookie(false);
        web.setWebViewClient(new WebViewClient() {
            @Override public WebResourceResponse shouldInterceptRequest(WebView view, WebResourceRequest request) {
                Uri uri = request.getUrl();
                if (!isLocal(uri)) {
                    return "https".equals(uri.getScheme()) ? null : response("text/plain", new byte[0]);
                }
                String path = uri.getPath();
                if ("/archive.json".equals(path)) {
                    byte[] snapshot = archiveBytes;
                    return response("application/json", snapshot == null ? "{}".getBytes(StandardCharsets.UTF_8) : snapshot);
                }
                String name = path == null ? "" : path.substring(1);
                if (!ASSETS.contains(name)) return response("text/plain", new byte[0]);
                try {
                    String type = name.endsWith(".js") ? "text/javascript"
                            : name.endsWith(".css") ? "text/css" : "text/html";
                    return new WebResourceResponse(type, "UTF-8", getAssets().open(name));
                } catch (IOException error) {
                    runOnUiThread(() -> status.setText(getString(R.string.read_failed, error.getMessage())));
                    return response("text/plain", new byte[0]);
                }
            }

            @Override public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest request) {
                Uri uri = request.getUrl();
                if (isLocal(uri) && "/index.html".equals(uri.getPath())) return false;
                if (request.isForMainFrame() && request.hasGesture()
                        && ("https".equals(uri.getScheme()) || "http".equals(uri.getScheme()))) {
                    try { startActivity(new Intent(Intent.ACTION_VIEW, uri)); }
                    catch (ActivityNotFoundException error) { toast(R.string.no_browser); }
                }
                return true;
            }

            @Override public void onPageFinished(WebView view, String url) {
                if (restoreOnLoad) {
                    restoreOnLoad = false;
                    restorePosition();
                }
            }
        });
        root.addView(web, new LinearLayout.LayoutParams(-1, 0, 1));
        setContentView(root);
        if (Build.VERSION.SDK_INT >= 33) getOnBackInvokedDispatcher().registerOnBackInvokedCallback(
                OnBackInvokedDispatcher.PRIORITY_DEFAULT, this::handleBack);
        SyncJobService.createChannel(this);
        if (!SyncJobService.schedule(this)) toast(R.string.schedule_failed);
        if (Build.VERSION.SDK_INT >= 33 && !preferences.getBoolean("askedNotifications", false)) {
            preferences.edit().putBoolean("askedNotifications", true).apply();
            if (checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED)
                requestPermissions(new String[]{Manifest.permission.POST_NOTIFICATIONS}, 1);
        }
    }

    private Button button(int label, View.OnClickListener action) {
        Button button = new Button(this, null, android.R.attr.borderlessButtonStyle);
        button.setText(label);
        button.setTextSize(14);
        button.setMinWidth(dp(48));
        button.setMinimumWidth(dp(48));
        button.setPadding(dp(7), 0, dp(7), 0);
        button.setOnClickListener(action);
        return button;
    }

    @Override protected void onResume() {
        super.onResume();
        if (!syncing) readArchive();
    }

    private void readArchive() {
        io.execute(() -> {
            try {
                JSONObject archive = new ArchiveStore(this).read();
                String json = archive.toString();
                runOnUiThread(() -> {
                    if (isDestroyed()) return;
                    showArchive(archive, json);
                    if (initialLoad) {
                        initialLoad = false;
                        if (preferences.getBoolean("monitor", true) && System.currentTimeMillis()
                                - preferences.getLong("lastForegroundSync", 0) > 15 * 60_000L) updateArchive();
                    }
                });
            } catch (Exception error) {
                runOnUiThread(() -> { if (!isDestroyed()) status.setText(getString(R.string.read_failed, error.getMessage())); });
            }
        });
    }

    private void showArchive(JSONObject archive, String json) {
        if (!json.equals(loadedArchive)) {
            loadedArchive = json;
            archiveBytes = json.getBytes(StandardCharsets.UTF_8);
            restoreOnLoad = true;
            web.loadUrl(ORIGIN + "/index.html");
        } else if (pendingPostId != null) restorePosition();
        String updated = archive.optBoolean("androidSyncBaselineComplete")
                ? getString(R.string.last_sync, archive.optString("updatedAt").replace('T', ' '))
                : getString(R.string.bundled_snapshot);
        JSONObject posts = archive.optJSONObject("posts");
        String error = preferences.getString("syncError", "");
        status.setText(error.isEmpty() ? getString(R.string.archive_status, posts == null ? 0 : posts.length(), updated)
                : getString(R.string.background_error, error));
    }

    private void updateArchive() {
        if (syncing) return;
        syncing = true;
        update.setEnabled(false);
        status.setText(R.string.updating);
        io.execute(() -> {
            try {
                ArchiveStore store = new ArchiveStore(this);
                ArchiveStore.Result result = store.sync();
                JSONObject archive = store.read();
                String json = archive.toString();
                preferences.edit().putLong("lastForegroundSync", System.currentTimeMillis()).remove("syncError").apply();
                SyncJobService.notifyChanges(this, result);
                runOnUiThread(() -> {
                    if (isDestroyed()) return;
                    showArchive(archive, json);
                    status.setText(result.summary());
                });
            } catch (Exception error) {
                runOnUiThread(() -> { if (!isDestroyed()) status.setText(getString(R.string.sync_failed, error.getMessage())); });
            } finally {
                runOnUiThread(() -> { syncing = false; if (!isDestroyed()) update.setEnabled(true); });
            }
        });
    }

    private void showSettings(View anchor) {
        PopupMenu menu = new PopupMenu(this, anchor);
        boolean enabled = preferences.getBoolean("monitor", true);
        menu.getMenu().add(enabled ? R.string.background_on : R.string.background_off).setOnMenuItemClickListener(item -> {
            preferences.edit().putBoolean("monitor", !enabled).apply();
            if (!SyncJobService.schedule(this)) toast(R.string.schedule_failed);
            return true;
        });
        menu.getMenu().add(R.string.notification_settings).setOnMenuItemClickListener(item -> {
            startActivity(new Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                    .putExtra(Settings.EXTRA_APP_PACKAGE, getPackageName()));
            return true;
        });
        menu.getMenu().add(R.string.about).setOnMenuItemClickListener(item -> {
            new AlertDialog.Builder(this).setTitle(R.string.about).setMessage(R.string.about_message)
                    .setPositiveButton(android.R.string.ok, null).show();
            return true;
        });
        menu.show();
    }

    private void restorePosition() {
        String postId = pendingPostId;
        pendingPostId = null;
        String action = postId == null ? "window.scrollTo(0," + preferences.getInt("scrollY", 0) + ")"
                : "window.scrollToPost(" + JSONObject.quote(postId) + ")";
        web.evaluateJavascript("(function(){ const restore=()=>{" + action + ";};"
                + "if(window.readerReady) restore(); else window.addEventListener('reader-ready',restore,{once:true}); })()", null);
    }

    @Override protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        setIntent(intent);
        pendingPostId = intent.getStringExtra("postId");
        if (pendingPostId != null) readArchive();
    }

    @Override protected void onPause() {
        if (web != null) web.evaluateJavascript("window.readerReady ? Math.round(window.scrollY) : null", value -> {
            try { preferences.edit().putInt("scrollY", Integer.parseInt(value)).apply(); }
            catch (NumberFormatException ignored) { /* Page has not finished loading. */ }
        });
        super.onPause();
    }

    @Override protected void onSaveInstanceState(Bundle state) {
        state.putString("postId", pendingPostId);
        super.onSaveInstanceState(state);
    }

    private void handleBack() {
        web.evaluateJavascript("Boolean(window.handleAndroidBack && window.handleAndroidBack())", handled -> {
            if (!"true".equals(handled)) {
                if (web.canGoBack()) web.goBack(); else finish();
            }
        });
    }

    // API 33+ uses the registered OnBackInvokedCallback; this is the older-device fallback.
    @SuppressLint("GestureBackNavigation")
    @Override public void onBackPressed() { handleBack(); }

    @Override protected void onDestroy() {
        io.shutdownNow();
        web.destroy();
        super.onDestroy();
    }

    private static boolean isLocal(Uri uri) {
        return "https".equals(uri.getScheme()) && "appassets.androidplatform.net".equals(uri.getHost())
                && uri.getUserInfo() == null && (uri.getPort() == -1 || uri.getPort() == 443);
    }

    private static WebResourceResponse response(String type, byte[] bytes) {
        return new WebResourceResponse(type, "UTF-8", new ByteArrayInputStream(bytes));
    }
    private int dp(int value) { return Math.round(value * getResources().getDisplayMetrics().density); }
    private void toast(int message) { Toast.makeText(this, message, Toast.LENGTH_LONG).show(); }
}
