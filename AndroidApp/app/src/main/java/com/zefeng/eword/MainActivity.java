package com.zefeng.eword;

import android.Manifest;
import android.annotation.SuppressLint;
import android.app.Activity;
import android.app.AlertDialog;
import android.content.ActivityNotFoundException;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.PackageManager;
import android.content.res.Configuration;
import android.graphics.Color;
import android.graphics.Insets;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.print.PrintAttributes;
import android.print.PrintDocumentAdapter;
import android.print.PrintManager;
import android.provider.Settings;
import android.text.Editable;
import android.text.InputType;
import android.text.TextUtils;
import android.text.TextWatcher;
import android.view.ContextThemeWrapper;
import android.view.Gravity;
import android.view.View;
import android.view.WindowInsets;
import android.view.WindowInsetsController;
import android.view.inputmethod.EditorInfo;
import android.view.inputmethod.InputMethodManager;
import android.webkit.CookieManager;
import android.webkit.WebResourceRequest;
import android.webkit.WebResourceResponse;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.Button;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.PopupMenu;
import android.widget.TextView;
import android.widget.Toast;
import android.window.OnBackInvokedDispatcher;

import org.json.JSONException;
import org.json.JSONObject;
import org.json.JSONTokener;

import java.io.ByteArrayInputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.util.Arrays;
import java.util.HashSet;
import java.util.List;
import java.util.Set;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

public final class MainActivity extends Activity {
    private static final String ORIGIN = "https://appassets.androidplatform.net";
    private static final Set<String> ASSETS = new HashSet<>(Arrays.asList(
            "index.html", "reader.js", "reader-base.css", "mobile.css"));
    private static final String PREF_APPEARANCE = "appearance";
    private static final String PREF_TEXT_ZOOM = "textZoom";
    private static final String PREF_CURRENT_POST_ID = "currentPostId";
    private static final int[] TEXT_ZOOM_OPTIONS = {80, 90, 100, 115, 130, 150};

    private final ExecutorService io = Executors.newSingleThreadExecutor();
    private final Handler mainHandler = new Handler(Looper.getMainLooper());
    private Runnable pendingSearchTask;

    private volatile byte[] archiveBytes;
    private String loadedArchive = "";
    private int cachedPostCount;
    private String pendingPostId;

    private LinearLayout root;
    private LinearLayout toolbar;
    private LinearLayout searchBar;
    private View divider;
    private TextView titleView;
    private Button searchBtn;
    private Button directoryBtn;
    private Button updateBtn;
    private Button settingsBtn;
    private EditText searchInput;
    private TextView searchCount;
    private Button searchPrevBtn;
    private Button searchNextBtn;
    private Button searchCloseBtn;
    private TextView status;
    private WebView web;

    private SharedPreferences preferences;
    private boolean syncing;
    private boolean restoreOnLoad;
    private boolean webLoaded;
    private boolean hasPendingUnloadedUpdate;
    private boolean initialLoad = true;
    private String currentSearchQuery = "";

    @Override public void onCreate(Bundle state) {
        super.onCreate(state);
        preferences = getSharedPreferences("reader", MODE_PRIVATE);
        pendingPostId = state == null ? getIntent().getStringExtra("postId") : state.getString("postId");

        root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        if (Build.VERSION.SDK_INT >= 30) {
            getWindow().setDecorFitsSystemWindows(false);
            root.setOnApplyWindowInsetsListener((view, insets) -> {
                Insets padding = insets.getInsets(WindowInsets.Type.systemBars()
                        | WindowInsets.Type.displayCutout() | WindowInsets.Type.ime());
                view.setPadding(padding.left, padding.top, padding.right, padding.bottom);
                return insets;
            });
        } else {
            root.setFitsSystemWindows(true);
        }

        // Top native toolbar
        toolbar = new LinearLayout(this);
        toolbar.setGravity(Gravity.CENTER_VERTICAL);
        toolbar.setPadding(dp(10), 0, dp(6), 0);
        titleView = new TextView(this);
        titleView.setText(R.string.app_name);
        titleView.setTextSize(16);
        titleView.setTypeface(Typeface.DEFAULT_BOLD);
        titleView.setSingleLine(true);
        titleView.setEllipsize(TextUtils.TruncateAt.END);
        toolbar.addView(titleView, new LinearLayout.LayoutParams(0, -2, 1));

        searchBtn = toolbarButton(R.string.search, view -> toggleSearchBar());
        directoryBtn = toolbarButton(R.string.directory, view -> web.evaluateJavascript(
                "window.toggleDirectory && window.toggleDirectory()", null));
        updateBtn = toolbarButton(R.string.update, view -> updateArchive(false, true));
        settingsBtn = toolbarButton(R.string.settings, this::showSettings);
        toolbar.addView(searchBtn);
        toolbar.addView(directoryBtn);
        toolbar.addView(updateBtn);
        toolbar.addView(settingsBtn);
        root.addView(toolbar, new LinearLayout.LayoutParams(-1, -2));

        // Collapsible native full-text search bar
        searchBar = buildSearchBar();
        searchBar.setVisibility(View.GONE);
        root.addView(searchBar, new LinearLayout.LayoutParams(-1, -2));

        // Status subtitle
        status = new TextView(this);
        status.setText(R.string.loading);
        status.setTextSize(12);
        status.setPadding(dp(12), dp(2), dp(12), dp(6));
        status.setSingleLine(true);
        status.setEllipsize(TextUtils.TruncateAt.END);
        status.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);
        root.addView(status, new LinearLayout.LayoutParams(-1, -2));

        divider = new View(this);
        root.addView(divider, new LinearLayout.LayoutParams(-1, Math.max(1, dp(1))));

        // Sandboxed WebView (no JS->native bridge, no file/content access, strict HTTPS/local intercept)
        web = new WebView(this);
        WebSettings settings = web.getSettings();
        settings.setJavaScriptEnabled(true);
        settings.setAllowFileAccess(false);
        settings.setAllowContentAccess(false);
        settings.setMixedContentMode(WebSettings.MIXED_CONTENT_NEVER_ALLOW);
        settings.setCacheMode(WebSettings.LOAD_NO_CACHE);
        settings.setBuiltInZoomControls(true);
        settings.setDisplayZoomControls(false);
        settings.setTextZoom(getSavedTextZoom());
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
                    try {
                        startActivity(new Intent(Intent.ACTION_VIEW, uri));
                    } catch (ActivityNotFoundException error) {
                        toast(R.string.no_browser);
                    }
                }
                return true;
            }

            @Override public void onPageFinished(WebView view, String url) {
                webLoaded = true;
                syncWebAppearance();
                if (restoreOnLoad) {
                    restoreOnLoad = false;
                    restorePosition();
                }
            }
        });
        root.addView(web, new LinearLayout.LayoutParams(-1, 0, 1));
        setContentView(root);
        applyNativeTheme();

        if (Build.VERSION.SDK_INT >= 33) {
            getOnBackInvokedDispatcher().registerOnBackInvokedCallback(
                    OnBackInvokedDispatcher.PRIORITY_DEFAULT, this::handleBack);
        }
        SyncJobService.createChannel(this);
        if (!SyncJobService.schedule(this)) toast(R.string.schedule_failed);
        if (Build.VERSION.SDK_INT >= 33 && !preferences.getBoolean("askedNotifications", false)) {
            preferences.edit().putBoolean("askedNotifications", true).apply();
            if (checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                requestPermissions(new String[]{Manifest.permission.POST_NOTIFICATIONS}, 1);
            }
        }
    }

    private LinearLayout buildSearchBar() {
        LinearLayout bar = new LinearLayout(this);
        bar.setOrientation(LinearLayout.HORIZONTAL);
        bar.setGravity(Gravity.CENTER_VERTICAL);
        bar.setPadding(dp(10), dp(4), dp(6), dp(6));

        searchInput = new EditText(this);
        searchInput.setHint(R.string.search_hint);
        searchInput.setTextSize(14);
        searchInput.setSingleLine(true);
        searchInput.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS);
        searchInput.setImeOptions(EditorInfo.IME_ACTION_SEARCH);
        searchInput.setImportantForAutofill(View.IMPORTANT_FOR_AUTOFILL_NO);
        searchInput.setPadding(dp(10), dp(8), dp(10), dp(8));
        searchInput.setMinHeight(dp(40));
        searchInput.addTextChangedListener(new TextWatcher() {
            @Override public void beforeTextChanged(CharSequence s, int start, int count, int after) {}
            @Override public void onTextChanged(CharSequence s, int start, int before, int count) {}
            @Override public void afterTextChanged(Editable s) {
                String query = s == null ? "" : s.toString();
                if (pendingSearchTask != null) mainHandler.removeCallbacks(pendingSearchTask);
                pendingSearchTask = () -> runSearchInWebView(query, false);
                mainHandler.postDelayed(pendingSearchTask, 120);
            }
        });
        searchInput.setOnEditorActionListener((v, actionId, event) -> {
            if (actionId == EditorInfo.IME_ACTION_SEARCH || actionId == EditorInfo.IME_NULL) {
                String query = searchInput.getText() == null ? "" : searchInput.getText().toString();
                if (pendingSearchTask != null) mainHandler.removeCallbacks(pendingSearchTask);
                if (!query.equals(currentSearchQuery)) {
                    runSearchInWebView(query, true);
                } else {
                    navigateSearchHit(true);
                }
                hideKeyboard(searchInput);
                return true;
            }
            return false;
        });
        LinearLayout.LayoutParams inputLp = new LinearLayout.LayoutParams(0, -2, 1);
        inputLp.setMarginEnd(dp(6));
        bar.addView(searchInput, inputLp);

        searchCount = new TextView(this);
        searchCount.setTextSize(12);
        searchCount.setPadding(dp(2), 0, dp(4), 0);
        searchCount.setSingleLine(true);
        searchCount.setVisibility(View.GONE);
        bar.addView(searchCount);

        searchPrevBtn = iconButton("↑", getString(R.string.search_prev), view -> navigateSearchHit(false));
        searchPrevBtn.setEnabled(false);
        searchNextBtn = iconButton("↓", getString(R.string.search_next), view -> navigateSearchHit(true));
        searchNextBtn.setEnabled(false);
        searchCloseBtn = iconButton("×", getString(R.string.search_close), view -> closeSearchBar());
        bar.addView(searchPrevBtn);
        bar.addView(searchNextBtn);
        bar.addView(searchCloseBtn);
        return bar;
    }

    private Button toolbarButton(int label, View.OnClickListener action) {
        Button button = new Button(this, null, android.R.attr.borderlessButtonStyle);
        button.setText(label);
        button.setTextSize(14);
        button.setAllCaps(false);
        button.setMinWidth(dp(44));
        button.setMinimumWidth(dp(44));
        button.setMinHeight(dp(46));
        button.setMinimumHeight(dp(46));
        button.setPadding(dp(6), 0, dp(6), 0);
        button.setOnClickListener(action);
        return button;
    }

    private Button iconButton(String symbol, String description, View.OnClickListener action) {
        Button button = new Button(this, null, android.R.attr.borderlessButtonStyle);
        button.setText(symbol);
        button.setContentDescription(description);
        button.setTextSize(16);
        button.setMinWidth(dp(40));
        button.setMinimumWidth(dp(40));
        button.setMinHeight(dp(40));
        button.setMinimumHeight(dp(40));
        button.setPadding(dp(4), 0, dp(4), 0);
        button.setOnClickListener(action);
        return button;
    }

    // MARK: - Search Controls
    private void toggleSearchBar() {
        if (searchBar.getVisibility() == View.VISIBLE) {
            closeSearchBar();
        } else {
            searchBar.setVisibility(View.VISIBLE);
            searchInput.requestFocus();
            showKeyboard(searchInput);
        }
    }

    private void closeSearchBar() {
        if (pendingSearchTask != null) mainHandler.removeCallbacks(pendingSearchTask);
        hideKeyboard(searchInput);
        searchBar.setVisibility(View.GONE);
        if (!TextUtils.isEmpty(searchInput.getText()) || !currentSearchQuery.isEmpty()) {
            searchInput.setText("");
            runSearchInWebView("", false);
        } else {
            updateSearchStatusViews(0, 0, 0, false, "");
        }
    }

    private void runSearchInWebView(String query, boolean jumpToFirst) {
        currentSearchQuery = query == null ? "" : query;
        if (!webLoaded) return;
        String js = "window.readerSearch && window.readerSearch(" + JSONObject.quote(currentSearchQuery)
                + ", { jump: " + (jumpToFirst ? "true" : "false") + " })";
        web.evaluateJavascript(js, this::handleSearchStatusResult);
    }

    private void navigateSearchHit(boolean forward) {
        if (!webLoaded) return;
        String fn = forward ? "window.readerNextHit" : "window.readerPrevHit";
        web.evaluateJavascript(fn + " && " + fn + "()", this::handleSearchStatusResult);
    }

    private void handleSearchStatusResult(String raw) {
        JSONObject obj = parseJsJsonObject(raw);
        if (obj == null) return;
        updateSearchStatusViews(
                obj.optInt("matchedPosts", 0),
                obj.optInt("totalHits", 0),
                obj.optInt("currentHit", 0),
                obj.optBoolean("capped", false),
                obj.optString("query", "")
        );
    }

    private void updateSearchStatusViews(int matchedPosts, int totalHits, int currentHit, boolean capped, String query) {
        boolean hasQuery = query != null && !query.trim().isEmpty();
        if (!hasQuery) {
            searchCount.setText("");
            searchCount.setVisibility(View.GONE);
            searchPrevBtn.setEnabled(false);
            searchNextBtn.setEnabled(false);
            return;
        }
        searchCount.setVisibility(View.VISIBLE);
        if (totalHits > 0) {
            searchCount.setText(getString(R.string.search_hits_status,
                    currentHit, totalHits, capped ? "+" : "", matchedPosts));
            searchPrevBtn.setEnabled(true);
            searchNextBtn.setEnabled(true);
        } else if (matchedPosts > 0) {
            searchCount.setText(getString(R.string.search_posts_status, matchedPosts));
            searchPrevBtn.setEnabled(false);
            searchNextBtn.setEnabled(false);
        } else {
            searchCount.setText(R.string.search_no_match);
            searchPrevBtn.setEnabled(false);
            searchNextBtn.setEnabled(false);
        }
    }

    // MARK: - Appearance & Native Theme
    private String getSavedAppearance() {
        String mode = preferences.getString(PREF_APPEARANCE, "system");
        return ("dark".equals(mode) || "light".equals(mode)) ? mode : "system";
    }

    private boolean isSystemDarkMode() {
        return (getResources().getConfiguration().uiMode & Configuration.UI_MODE_NIGHT_MASK)
                == Configuration.UI_MODE_NIGHT_YES;
    }

    private boolean isDarkTheme() {
        String mode = getSavedAppearance();
        return "dark".equals(mode) || ("system".equals(mode) && isSystemDarkMode());
    }

    private String getAppearanceLabel(String mode) {
        if ("dark".equals(mode)) return getString(R.string.appearance_dark);
        if ("light".equals(mode)) return getString(R.string.appearance_light);
        return getString(R.string.appearance_system);
    }

    private void applyNativeTheme() {
        boolean dark = isDarkTheme();
        int bgColor = dark ? Color.rgb(17, 24, 32) : Color.rgb(255, 253, 248);
        int barColor = dark ? Color.rgb(27, 37, 46) : Color.rgb(255, 253, 248);
        int webBg = dark ? Color.rgb(17, 24, 32) : Color.rgb(244, 239, 230);
        int titleColor = dark ? Color.rgb(240, 160, 120) : Color.rgb(124, 45, 18);
        int buttonColor = dark ? Color.rgb(255, 192, 159) : Color.rgb(154, 52, 18);
        int mutedColor = dark ? Color.rgb(165, 176, 184) : Color.rgb(107, 114, 128);
        int lineColor = dark ? Color.rgb(52, 65, 75) : Color.rgb(234, 223, 206);
        int inputBg = dark ? Color.rgb(20, 29, 37) : Color.rgb(255, 250, 245);
        int inputBorder = dark ? Color.rgb(71, 84, 94) : Color.rgb(231, 205, 185);
        int inputText = dark ? Color.rgb(232, 237, 241) : Color.rgb(31, 41, 55);
        int hintColor = dark ? Color.rgb(137, 149, 158) : Color.rgb(148, 126, 112);

        root.setBackgroundColor(bgColor);
        toolbar.setBackgroundColor(barColor);
        searchBar.setBackgroundColor(barColor);
        status.setBackgroundColor(barColor);
        status.setTextColor(mutedColor);
        divider.setBackgroundColor(lineColor);
        web.setBackgroundColor(webBg);

        titleView.setTextColor(titleColor);
        searchBtn.setTextColor(buttonColor);
        directoryBtn.setTextColor(buttonColor);
        updateBtn.setTextColor(buttonColor);
        settingsBtn.setTextColor(buttonColor);
        searchCount.setTextColor(mutedColor);
        searchPrevBtn.setTextColor(buttonColor);
        searchNextBtn.setTextColor(buttonColor);
        searchCloseBtn.setTextColor(mutedColor);

        GradientDrawable inputDrawable = new GradientDrawable();
        inputDrawable.setColor(inputBg);
        inputDrawable.setCornerRadius(dp(12));
        inputDrawable.setStroke(Math.max(1, dp(1)), inputBorder);
        searchInput.setBackground(inputDrawable);
        searchInput.setTextColor(inputText);
        searchInput.setHintTextColor(hintColor);

        applySystemBarAppearance(dark, barColor);
        syncWebAppearance();
    }

    @SuppressWarnings("deprecation")
    private void applySystemBarAppearance(boolean dark, int barColor) {
        if (Build.VERSION.SDK_INT >= 30) {
            WindowInsetsController controller = getWindow().getInsetsController();
            if (controller != null) {
                int mask = WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS
                        | WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS;
                controller.setSystemBarsAppearance(dark ? 0 : mask, mask);
            }
        } else {
            getWindow().setStatusBarColor(barColor);
            int flags = getWindow().getDecorView().getSystemUiVisibility();
            if (dark) {
                flags &= ~View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR;
                if (Build.VERSION.SDK_INT >= 27) flags &= ~View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR;
            } else {
                flags |= View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR;
                if (Build.VERSION.SDK_INT >= 27) {
                    flags |= View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR;
                    getWindow().setNavigationBarColor(barColor);
                }
            }
            getWindow().getDecorView().setSystemUiVisibility(flags);
        }
    }

    private void syncWebAppearance() {
        if (!webLoaded) return;
        web.evaluateJavascript("window.setAppearance && window.setAppearance("
                + JSONObject.quote(getSavedAppearance()) + ", true)", null);
    }

    private ContextThemeWrapper dialogContext() {
        int theme = isDarkTheme()
                ? android.R.style.Theme_Material_Dialog_Alert
                : android.R.style.Theme_Material_Light_Dialog_Alert;
        return new ContextThemeWrapper(this, theme);
    }

    private int getSavedTextZoom() {
        int saved = preferences.getInt(PREF_TEXT_ZOOM, 100);
        return Math.max(80, Math.min(160, saved));
    }

    // MARK: - Archive Loading & Synchronization
    @Override protected void onResume() {
        super.onResume();
        applyNativeTheme();
        if (!syncing) readArchive();
    }

    private void readArchive() {
        io.execute(() -> {
            try {
                JSONObject archive = new ArchiveStore(this).read();
                String json = archive.toString();
                runOnUiThread(() -> {
                    if (isDestroyed()) return;
                    String bannerText = preferences.getString(SyncJobService.PREF_PENDING_BANNER, "");
                    boolean hasBanner = webLoaded && !bannerText.isEmpty() && pendingPostId == null && !json.equals(loadedArchive);
                    if (!bannerText.isEmpty()) {
                        preferences.edit().remove(SyncJobService.PREF_PENDING_BANNER).apply();
                    }
                    showArchive(archive, json, hasBanner, bannerText);
                    if (initialLoad) {
                        initialLoad = false;
                        boolean monitor = preferences.getBoolean("monitor", true);
                        boolean baseline = archive.optBoolean("androidSyncBaselineComplete", false);
                        long intervalMs = SyncJobService.getCheckIntervalMinutes(this) * 60_000L;
                        long elapsed = System.currentTimeMillis() - preferences.getLong("lastForegroundSync", 0);
                        if (monitor && (!baseline || elapsed >= intervalMs)) {
                            updateArchive(false, false);
                        }
                    }
                });
            } catch (Exception error) {
                runOnUiThread(() -> {
                    if (!isDestroyed()) status.setText(getString(R.string.read_failed, error.getMessage()));
                });
            }
        });
    }

    private void showArchive(JSONObject archive, String json, boolean showBannerOnly, String bannerText) {
        JSONObject posts = archive.optJSONObject("posts");
        cachedPostCount = posts == null ? 0 : posts.length();

        if (!webLoaded) {
            loadedArchive = json;
            archiveBytes = json.getBytes(StandardCharsets.UTF_8);
            hasPendingUnloadedUpdate = false;
            restoreOnLoad = true;
            web.loadUrl(ORIGIN + "/index.html");
        } else if (!json.equals(loadedArchive) || (hasPendingUnloadedUpdate && !showBannerOnly)) {
            loadedArchive = json;
            archiveBytes = json.getBytes(StandardCharsets.UTF_8);
            if (showBannerOnly && pendingPostId == null) {
                hasPendingUnloadedUpdate = true;
                String msg = (bannerText == null || bannerText.isEmpty()) ? "检测到最新发言已更新，点击载入" : bannerText;
                web.evaluateJavascript("window.showUpdateBanner && window.showUpdateBanner("
                        + JSONObject.quote(msg) + ")", null);
            } else {
                hasPendingUnloadedUpdate = false;
                reloadWebViewInPlace(pendingPostId == null, pendingPostId);
                pendingPostId = null;
            }
        } else if (pendingPostId != null) {
            restorePosition();
        }

        String updated = archive.optBoolean("androidSyncBaselineComplete")
                ? getString(R.string.last_sync, archive.optString("updatedAt").replace('T', ' '))
                : getString(R.string.bundled_snapshot);
        String error = preferences.getString("syncError", "");
        status.setText(error.isEmpty()
                ? getString(R.string.archive_status, cachedPostCount, updated)
                : getString(R.string.background_error, error));
    }

    private void reloadWebViewInPlace(boolean preservePosition, String targetPostId) {
        try {
            JSONObject opts = new JSONObject().put("preservePosition", preservePosition);
            if (targetPostId != null && !targetPostId.isEmpty()) {
                opts.put("targetPostId", targetPostId);
            }
            web.evaluateJavascript("window.reloadArchiveData && window.reloadArchiveData(" + opts + ")", null);
        } catch (JSONException ignored) {
            restoreOnLoad = true;
            web.loadUrl(ORIGIN + "/index.html");
        }
    }

    private void updateArchive(boolean forceFullScan, boolean initiatedByUser) {
        if (syncing) return;
        syncing = true;
        updateBtn.setEnabled(false);
        status.setText(forceFullScan ? R.string.full_updating : R.string.updating);
        io.execute(() -> {
            try {
                ArchiveStore store = new ArchiveStore(this);
                ArchiveStore.Result result = store.sync(forceFullScan);
                JSONObject archive = store.read();
                String json = archive.toString();
                preferences.edit()
                        .putLong("lastForegroundSync", System.currentTimeMillis())
                        .remove("syncError")
                        .remove(SyncJobService.PREF_PENDING_BANNER)
                        .apply();
                if (!result.firstSync && result.hasChanges()) {
                    ArchiveStore.recordRecentChanges(this, result);
                }
                SyncJobService.notifyChanges(this, result);
                runOnUiThread(() -> {
                    if (isDestroyed()) return;
                    boolean showBannerOnly = !initiatedByUser && !result.firstSync && result.hasChanges() && webLoaded;
                    String bannerText = getString(R.string.banner_update_suffix, result.summary());
                    showArchive(archive, json, showBannerOnly, bannerText);
                    status.setText(result.summary());
                });
            } catch (Exception error) {
                runOnUiThread(() -> {
                    if (!isDestroyed()) status.setText(getString(R.string.sync_failed, error.getMessage()));
                });
            } finally {
                runOnUiThread(() -> {
                    syncing = false;
                    if (!isDestroyed()) updateBtn.setEnabled(true);
                });
            }
        });
    }

    // MARK: - Settings Menu & Dialogs
    private void showSettings(View anchor) {
        ContextThemeWrapper themed = new ContextThemeWrapper(this,
                isDarkTheme() ? android.R.style.Theme_Material : android.R.style.Theme_Material_Light);
        PopupMenu menu = new PopupMenu(themed, anchor);

        String appearance = getSavedAppearance();
        menu.getMenu().add(getString(R.string.appearance_menu, getAppearanceLabel(appearance)))
                .setOnMenuItemClickListener(item -> { showAppearanceDialog(); return true; });

        menu.getMenu().add(getString(R.string.text_size_menu, getSavedTextZoom()))
                .setOnMenuItemClickListener(item -> { showTextZoomDialog(); return true; });

        menu.getMenu().add(R.string.toggle_all_posts)
                .setOnMenuItemClickListener(item -> {
                    web.evaluateJavascript("window.toggleAllPosts && window.toggleAllPosts()", null);
                    return true;
                });

        menu.getMenu().add(R.string.full_sync)
                .setEnabled(!syncing)
                .setOnMenuItemClickListener(item -> { updateArchive(true, true); return true; });

        List<ArchiveStore.ChangeItem> changes = ArchiveStore.readRecentChanges(this);
        String recentTitle = changes.isEmpty()
                ? getString(R.string.recent_changes)
                : getString(R.string.recent_changes_count, changes.size());
        menu.getMenu().add(recentTitle)
                .setOnMenuItemClickListener(item -> { showRecentChangesDialog(changes); return true; });

        boolean enabled = preferences.getBoolean("monitor", true);
        menu.getMenu().add(enabled ? R.string.background_on : R.string.background_off)
                .setOnMenuItemClickListener(item -> {
                    preferences.edit().putBoolean("monitor", !enabled).apply();
                    if (!SyncJobService.schedule(this, true)) toast(R.string.schedule_failed);
                    return true;
                });

        int interval = SyncJobService.getCheckIntervalMinutes(this);
        menu.getMenu().add(getString(R.string.check_interval_menu, interval))
                .setOnMenuItemClickListener(item -> { showIntervalDialog(); return true; });

        menu.getMenu().add(R.string.notification_settings)
                .setOnMenuItemClickListener(item -> {
                    startActivity(new Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                            .putExtra(Settings.EXTRA_APP_PACKAGE, getPackageName()));
                    return true;
                });

        menu.getMenu().add(R.string.print_pdf)
                .setOnMenuItemClickListener(item -> { printReaderDocument(); return true; });

        menu.getMenu().add(R.string.about)
                .setOnMenuItemClickListener(item -> { showAboutDialog(); return true; });

        menu.show();
    }

    private void showAppearanceDialog() {
        String[] modes = {"system", "dark", "light"};
        String[] labels = {
                getString(R.string.appearance_system),
                getString(R.string.appearance_dark),
                getString(R.string.appearance_light)
        };
        String current = getSavedAppearance();
        int checked = 0;
        for (int i = 0; i < modes.length; i++) {
            if (modes[i].equals(current)) { checked = i; break; }
        }
        new AlertDialog.Builder(dialogContext())
                .setTitle(R.string.appearance_title)
                .setSingleChoiceItems(labels, checked, (dialog, which) -> {
                    preferences.edit().putString(PREF_APPEARANCE, modes[which]).apply();
                    applyNativeTheme();
                    dialog.dismiss();
                })
                .setNegativeButton(android.R.string.cancel, null)
                .show();
    }

    private void showTextZoomDialog() {
        int current = getSavedTextZoom();
        String[] labels = new String[TEXT_ZOOM_OPTIONS.length];
        int checked = 2;
        for (int i = 0; i < TEXT_ZOOM_OPTIONS.length; i++) {
            int pct = TEXT_ZOOM_OPTIONS[i];
            labels[i] = pct == 100 ? pct + "%（默认）" : pct + "%";
            if (pct == current) checked = i;
        }
        new AlertDialog.Builder(dialogContext())
                .setTitle(R.string.text_size_title)
                .setSingleChoiceItems(labels, checked, (dialog, which) -> {
                    int pct = TEXT_ZOOM_OPTIONS[which];
                    preferences.edit().putInt(PREF_TEXT_ZOOM, pct).apply();
                    web.getSettings().setTextZoom(pct);
                    dialog.dismiss();
                })
                .setNegativeButton(android.R.string.cancel, null)
                .show();
    }

    private void showIntervalDialog() {
        int current = SyncJobService.getCheckIntervalMinutes(this);
        int[] intervals = SyncJobService.SUPPORTED_INTERVALS;
        String[] labels = new String[intervals.length];
        int checked = 0;
        for (int i = 0; i < intervals.length; i++) {
            labels[i] = getString(R.string.check_interval_item, intervals[i]);
            if (intervals[i] == current) checked = i;
        }
        new AlertDialog.Builder(dialogContext())
                .setTitle(R.string.check_interval_title)
                .setSingleChoiceItems(labels, checked, (dialog, which) -> {
                    preferences.edit().putInt(SyncJobService.PREF_CHECK_INTERVAL, intervals[which]).apply();
                    if (!SyncJobService.schedule(this, true)) toast(R.string.schedule_failed);
                    dialog.dismiss();
                })
                .setNegativeButton(android.R.string.cancel, null)
                .show();
    }

    private void showRecentChangesDialog(List<ArchiveStore.ChangeItem> changes) {
        if (changes.isEmpty()) {
            new AlertDialog.Builder(dialogContext())
                    .setTitle(R.string.recent_changes)
                    .setMessage(R.string.recent_changes_empty)
                    .setPositiveButton(android.R.string.ok, null)
                    .show();
            return;
        }
        String[] labels = new String[changes.size()];
        for (int i = 0; i < changes.size(); i++) {
            ArchiveStore.ChangeItem item = changes.get(i);
            String time = item.observedAt.length() >= 16
                    ? " · " + item.observedAt.replace('T', ' ').substring(5, 16)
                    : "";
            labels[i] = "[" + item.kind + "] " + item.title + time;
        }
        new AlertDialog.Builder(dialogContext())
                .setTitle(getString(R.string.recent_changes_count, changes.size()))
                .setItems(labels, (dialog, which) -> {
                    String postId = changes.get(which).postId;
                    if (!postId.isEmpty()) {
                        if (searchBar.getVisibility() == View.VISIBLE) closeSearchBar();
                        jumpToPost(postId);
                    }
                })
                .setNegativeButton(android.R.string.cancel, null)
                .show();
    }

    private void printReaderDocument() {
        PrintManager printManager = (PrintManager) getSystemService(PRINT_SERVICE);
        if (printManager == null) {
            toast(R.string.print_unavailable);
            return;
        }
        String jobName = getString(R.string.app_name);
        PrintDocumentAdapter adapter = web.createPrintDocumentAdapter(jobName);
        printManager.print(jobName, adapter, new PrintAttributes.Builder().build());
    }

    private void showAboutDialog() {
        String version = "1.2.0";
        try {
            version = getPackageManager().getPackageInfo(getPackageName(), 0).versionName;
        } catch (PackageManager.NameNotFoundException ignored) { /* Fallback to default. */ }
        boolean enabled = preferences.getBoolean("monitor", true);
        int interval = SyncJobService.getCheckIntervalMinutes(this);
        String bgStatus = enabled
                ? getString(R.string.background_status_on, interval)
                : getString(R.string.background_status_off);
        new AlertDialog.Builder(dialogContext())
                .setTitle(getString(R.string.about_title, version))
                .setMessage(getString(R.string.about_message, cachedPostCount, bgStatus))
                .setPositiveButton(android.R.string.ok, null)
                .show();
    }

    // MARK: - Reading Position & Lifecycle
    private void jumpToPost(String postId) {
        String action = "window.scrollToPost && window.scrollToPost(" + JSONObject.quote(postId) + ")";
        web.evaluateJavascript("(function(){ const go=()=>{" + action + ";};"
                + "if(window.readerReady) go(); else window.addEventListener('reader-ready',go,{once:true}); })()", null);
    }

    private void restorePosition() {
        String postId = pendingPostId;
        pendingPostId = null;
        if (postId != null && !postId.isEmpty()) {
            jumpToPost(postId);
            return;
        }
        int savedScrollY = preferences.getInt("scrollY", 0);
        String savedPostId = preferences.getString(PREF_CURRENT_POST_ID, "");
        if (savedScrollY <= 0 && savedPostId.isEmpty()) return;
        try {
            JSONObject state = new JSONObject().put("scrollY", savedScrollY);
            if (!savedPostId.isEmpty()) state.put("postId", savedPostId);
            web.evaluateJavascript("window.restoreReaderState && window.restoreReaderState(" + state + ")", null);
        } catch (JSONException ignored) { /* Ignore serialization error. */ }
    }

    @Override protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        setIntent(intent);
        pendingPostId = intent.getStringExtra("postId");
        if (pendingPostId != null) readArchive();
    }

    @Override protected void onPause() {
        if (web != null && webLoaded) {
            web.evaluateJavascript("window.readerReady && window.getReaderStateJson ? window.getReaderStateJson() : null", raw -> {
                JSONObject state = parseJsJsonObject(raw);
                if (state == null) return;
                SharedPreferences.Editor editor = preferences.edit()
                        .putInt("scrollY", state.optInt("scrollY", 0));
                String postId = state.optString("postId", "");
                if (!postId.isEmpty()) editor.putString(PREF_CURRENT_POST_ID, postId);
                editor.apply();
            });
        }
        super.onPause();
    }

    @Override protected void onSaveInstanceState(Bundle state) {
        state.putString("postId", pendingPostId);
        super.onSaveInstanceState(state);
    }

    private void handleBack() {
        web.evaluateJavascript("Boolean(window.handleAndroidBack && window.handleAndroidBack())", handled -> {
            if (!"true".equals(handled)) {
                if (searchBar.getVisibility() == View.VISIBLE) {
                    closeSearchBar();
                } else if (web.canGoBack()) {
                    web.goBack();
                } else {
                    finish();
                }
            }
        });
    }

    // API 33+ uses the registered OnBackInvokedCallback; this is the older-device fallback.
    @SuppressLint("GestureBackNavigation")
    @Override public void onBackPressed() { handleBack(); }

    @Override protected void onDestroy() {
        if (pendingSearchTask != null) mainHandler.removeCallbacks(pendingSearchTask);
        io.shutdownNow();
        web.destroy();
        super.onDestroy();
    }

    private void showKeyboard(View view) {
        InputMethodManager imm = (InputMethodManager) getSystemService(INPUT_METHOD_SERVICE);
        if (imm != null) imm.showSoftInput(view, InputMethodManager.SHOW_IMPLICIT);
    }

    private void hideKeyboard(View view) {
        InputMethodManager imm = (InputMethodManager) getSystemService(INPUT_METHOD_SERVICE);
        if (imm != null) imm.hideSoftInputFromWindow(view.getWindowToken(), 0);
    }

    private static JSONObject parseJsJsonObject(String raw) {
        if (raw == null || "null".equals(raw) || "undefined".equals(raw)) return null;
        try {
            Object value = new JSONTokener(raw).nextValue();
            if (value instanceof JSONObject) return (JSONObject) value;
            if (value instanceof String) {
                Object inner = new JSONTokener((String) value).nextValue();
                if (inner instanceof JSONObject) return (JSONObject) inner;
            }
        } catch (Exception ignored) { /* Ignore malformed JS return. */ }
        return null;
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
