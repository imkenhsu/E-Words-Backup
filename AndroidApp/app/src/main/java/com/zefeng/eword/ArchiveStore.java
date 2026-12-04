package com.zefeng.eword;

import android.content.Context;
import android.content.SharedPreferences;
import android.util.AtomicFile;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;
import org.json.JSONTokener;

import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.InterruptedIOException;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Date;
import java.util.Iterator;
import java.util.List;
import java.util.Locale;

/** The Python archive format, kept atomically in app-private storage. */
public final class ArchiveStore {
    private static final String AUTHOR = "ETF拯救世界";
    private static final String BASELINE = "androidSyncBaselineComplete";
    private static final String FULL_SCAN_AT = "androidLastFullScanAt";
    private static final String PREF_RECENT_CHANGES = "recentChanges";
    private static final int MAX_RECENT_CHANGES = 10;
    private static final int FULL_PAGE_SIZE = 100;
    private static final int INCREMENTAL_PAGE_SIZE = 10;
    private static final long FULL_SCAN_INTERVAL_MS = 24 * 60 * 60_000L;
    private static final int MAX_PAGES = 1000;
    private static final int MAX_PAGE_BYTES = 2 * 1024 * 1024;
    private static final int MAX_ARCHIVE_BYTES = 64 * 1024 * 1024;
    // ponytail: one global lock serializes the single archive; use per-account locks if archives multiply.
    private static final Object LOCK = new Object();
    private final Context context;
    private final AtomicFile file;

    public ArchiveStore(Context context) {
        this.context = context.getApplicationContext();
        file = new AtomicFile(new File(this.context.getFilesDir(), "archive.json"));
    }

    public JSONObject read() throws IOException, JSONException {
        synchronized (LOCK) {
            File base = file.getBaseFile();
            boolean committed = base.exists() || new File(base.getPath() + ".bak").exists();
            try (InputStream input = committed ? file.openRead() : context.getAssets().open("archive.json")) {
                Object value = parse(readText(input, MAX_ARCHIVE_BYTES));
                if (!(value instanceof JSONObject)) throw new IOException("存档格式不正确");
                JSONObject archive = (JSONObject) value;
                validateArchive(archive);
                return archive;
            }
        }
    }

    public Result sync() throws Exception {
        return sync(false);
    }

    public Result sync(boolean forceFullScan) throws Exception {
        synchronized (LOCK) {
            checkInterrupted();
            JSONObject archive = read();
            JSONObject current = new JSONObject();
            boolean fullScan = forceFullScan || needsFullScan(archive);
            int pageSize = fullScan ? FULL_PAGE_SIZE : INCREMENTAL_PAGE_SIZE;
            boolean complete = false;
            int responseBytes = 0;
            for (int page = 1; page <= MAX_PAGES; page++) {
                checkInterrupted();
                String body = fetch(page, pageSize);
                responseBytes += body.getBytes(StandardCharsets.UTF_8).length;
                if (responseBytes > MAX_ARCHIVE_BYTES) throw new IOException("同步数据超出安全大小限制");
                Object value = parse(body);
                if (!(value instanceof JSONArray)) throw new IOException("服务器未返回帖子列表");
                JSONArray posts = (JSONArray) value;
                if (posts.length() > pageSize) throw new IOException("服务器分页格式发生变化");
                boolean overlap = false;
                for (int i = 0; i < posts.length(); i++) {
                    JSONObject post = posts.optJSONObject(i);
                    String id = validatePost(post);
                    if (current.has(id)) throw new IOException("分页结果重复，请稍后重新同步");
                    current.put(id, post);
                    if (!fullScan && archive.getJSONObject("posts").has(id)) {
                        overlap = true;
                        break;
                    }
                }
                if (!fullScan && overlap) {
                    complete = true;
                    break;
                }
                if (posts.length() < pageSize) {
                    complete = true;
                    break;
                }
                Thread.sleep(150);
            }
            if (!complete || current.length() == 0) throw new IOException("未取得完整帖子列表，已保留原存档");
            checkInterrupted();
            String observedAt = new SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss", Locale.ROOT).format(new Date());
            Result result = merge(archive, current, observedAt, fullScan);
            if (fullScan) archive.put(FULL_SCAN_AT, System.currentTimeMillis());
            byte[] bytes = archive.toString().getBytes(StandardCharsets.UTF_8);
            if (bytes.length > MAX_ARCHIVE_BYTES) throw new IOException("存档超出安全大小限制");
            checkInterrupted();
            FileOutputStream output = null;
            try {
                output = file.startWrite();
                output.write(bytes);
                checkInterrupted();
                file.finishWrite(output);
            } catch (IOException | RuntimeException error) {
                if (output != null) file.failWrite(output);
                throw error;
            }
            return result;
        }
    }

    public static void recordRecentChanges(Context context, Result result) {
        if (result == null || result.firstSync || !result.hasChanges() || result.changes.isEmpty()) return;
        SharedPreferences prefs = context.getApplicationContext().getSharedPreferences("reader", Context.MODE_PRIVATE);
        List<ChangeItem> merged = new ArrayList<>(result.changes);
        merged.addAll(readRecentChanges(context));
        if (merged.size() > MAX_RECENT_CHANGES) {
            merged = merged.subList(0, MAX_RECENT_CHANGES);
        }
        JSONArray array = new JSONArray();
        for (ChangeItem item : merged) {
            try {
                array.put(item.toJson());
            } catch (JSONException ignored) { /* Skip malformed item. */ }
        }
        prefs.edit().putString(PREF_RECENT_CHANGES, array.toString()).apply();
    }

    public static List<ChangeItem> readRecentChanges(Context context) {
        SharedPreferences prefs = context.getApplicationContext().getSharedPreferences("reader", Context.MODE_PRIVATE);
        String raw = prefs.getString(PREF_RECENT_CHANGES, "");
        if (raw == null || raw.isEmpty()) return Collections.emptyList();
        List<ChangeItem> items = new ArrayList<>();
        try {
            JSONArray array = new JSONArray(raw);
            for (int i = 0; i < array.length() && items.size() < MAX_RECENT_CHANGES; i++) {
                ChangeItem item = ChangeItem.fromJson(array.optJSONObject(i));
                if (item != null) items.add(item);
            }
        } catch (JSONException ignored) {
            return Collections.emptyList();
        }
        return items;
    }

    private static boolean needsFullScan(JSONObject archive) {
        if (!archive.optBoolean(BASELINE, false)) return true;
        long lastFullScan = archive.optLong(FULL_SCAN_AT, 0);
        long now = System.currentTimeMillis();
        return lastFullScan <= 0 || now < lastFullScan || now - lastFullScan >= FULL_SCAN_INTERVAL_MS;
    }

    private static String fetch(int page, int pageSize) throws IOException {
        URL url = new URL("https://qieman.com/pmdj/v2/community/space/userCenterPost/list?pageNum="
                + page + "&pageSize=" + pageSize + "&postType=1&spaceUserId=793413");
        HttpURLConnection connection = (HttpURLConnection) url.openConnection();
        connection.setConnectTimeout(15000);
        connection.setReadTimeout(15000);
        connection.setInstanceFollowRedirects(false);
        connection.setRequestProperty("Accept", "application/json, text/plain, */*");
        connection.setRequestProperty("User-Agent", "Mozilla/5.0 (Linux; Android) ETFArchive/1.2");
        connection.setRequestProperty("Referer", "https://qieman.com/content/user-space?spaceUserId=793413&tabKey=content");
        try {
            checkInterrupted();
            int status = connection.getResponseCode();
            if (status != HttpURLConnection.HTTP_OK) throw new IOException("同步失败，服务器状态 " + status);
            if (connection.getContentLengthLong() > MAX_PAGE_BYTES) throw new IOException("服务器响应超出安全大小限制");
            try (InputStream input = connection.getInputStream()) {
                return readText(input, MAX_PAGE_BYTES);
            }
        } finally {
            connection.disconnect();
        }
    }

    private static String readText(InputStream input, int limit) throws IOException {
        ByteArrayOutputStream output = new ByteArrayOutputStream();
        byte[] buffer = new byte[8192];
        int count;
        while (true) {
            checkInterrupted();
            count = input.read(buffer);
            if (count == -1) break;
            if (output.size() > limit - count) throw new IOException("数据超出安全大小限制");
            output.write(buffer, 0, count);
        }
        checkInterrupted();
        return output.toString(StandardCharsets.UTF_8.name());
    }

    private static Object parse(String text) throws JSONException, IOException {
        JSONTokener tokener = new JSONTokener(text);
        Object value = tokener.nextValue();
        if (tokener.nextClean() != 0) throw new IOException("数据包含无效内容");
        return value;
    }

    private static String validatePost(JSONObject post) throws IOException {
        if (post == null || !AUTHOR.equals(post.optString("userName"))) throw new IOException("帖子作者不匹配");
        String id = post.optString("id", "");
        if (!id.matches("[0-9]{1,20}")) throw new IOException("帖子 ID 无效");
        JSONObject content = post.optJSONObject("content");
        if (content == null) throw new IOException("帖子正文格式不正确");
        Object contents = content.opt("contents");
        if (contents != null && contents != JSONObject.NULL) {
            if (!(contents instanceof JSONArray)) throw new IOException("帖子正文列表格式不正确");
            JSONArray blocks = (JSONArray) contents;
            for (int i = 0; i < blocks.length(); i++) {
                JSONObject block = blocks.optJSONObject(i);
                if (block == null || !optionalString(block.opt("detail"))) throw new IOException("帖子正文段落格式不正确");
            }
        }
        if (!optionalString(post.opt("richContent")) || !optionalString(post.opt("modified"))) {
            throw new IOException("帖子字段格式不正确");
        }
        Object images = content.opt("images");
        if (images != null && images != JSONObject.NULL && !(images instanceof JSONArray)) {
            throw new IOException("帖子图片列表格式不正确");
        }
        return id;
    }

    private static boolean optionalString(Object value) {
        return value == null || value == JSONObject.NULL || value instanceof String;
    }

    private static String cleanString(Object value) {
        if (!(value instanceof String)) return "";
        return ((String) value).replace("\r", "").trim();
    }

    static String extractPostTitle(JSONObject post, String fallbackId) {
        if (post == null) return "帖子 " + fallbackId;
        String title = cleanString(post.opt("title"));
        if (!title.isEmpty()) return title;
        JSONObject content = post.optJSONObject("content");
        if (content != null) {
            String contentTitle = cleanString(content.opt("title"));
            if (!contentTitle.isEmpty()) return contentTitle;
            JSONArray blocks = content.optJSONArray("contents");
            if (blocks != null) {
                for (int i = 0; i < blocks.length(); i++) {
                    JSONObject block = blocks.optJSONObject(i);
                    if (block == null) continue;
                    String detail = cleanString(block.opt("detail"));
                    if (!detail.isEmpty()) {
                        int newline = detail.indexOf('\n');
                        String first = (newline >= 0 ? detail.substring(0, newline) : detail).trim();
                        if (!first.isEmpty()) {
                            return first.length() > 40 ? first.substring(0, 40) + "..." : first;
                        }
                    }
                }
            }
        }
        String rich = cleanString(post.opt("richContent")).replaceAll("<[^>]+>", " ").trim();
        if (!rich.isEmpty()) {
            return rich.length() > 40 ? rich.substring(0, 40) + "..." : rich;
        }
        return "帖子 " + fallbackId;
    }

    private static void validateArchive(JSONObject archive) throws IOException, JSONException {
        if (archive.optInt("schemaVersion") != 1 || !AUTHOR.equals(archive.optString("author"))) {
            throw new IOException("存档版本或作者不匹配");
        }
        JSONObject posts = archive.optJSONObject("posts");
        if (posts == null) throw new IOException("存档缺少帖子列表");
        if (archive.has(BASELINE) && !(archive.opt(BASELINE) instanceof Boolean)) throw new IOException("存档同步状态损坏");
        Iterator<String> ids = posts.keys();
        while (ids.hasNext()) {
            checkInterrupted();
            String id = ids.next();
            JSONObject record = posts.optJSONObject(id);
            if (record == null || !id.equals(validatePost(record.optJSONObject("post")))) throw new IOException("存档帖子 ID 不匹配");
            String visibility = record.optString("visibility", "active");
            if (!visibility.equals("active") && !visibility.equals("unavailable")) throw new IOException("存档可见状态损坏");
            if (record.optInt("missingCount", 0) < 0) throw new IOException("存档缺失计数损坏");
            if (record.has("contentVersions")) {
                JSONArray versions = record.optJSONArray("contentVersions");
                if (versions == null) throw new IOException("存档版本记录损坏");
                for (int i = 0; i < versions.length(); i++) {
                    JSONObject version = versions.optJSONObject(i);
                    if (version == null || version.optJSONObject("content") == null) throw new IOException("存档历史正文损坏");
                }
            }
        }
    }

    static Result merge(JSONObject archive, JSONObject currentPosts, String observedAt) throws IOException, JSONException {
        return merge(archive, currentPosts, observedAt, true);
    }

    static Result merge(JSONObject archive, JSONObject currentPosts, String observedAt, boolean fullScan)
            throws IOException, JSONException {
        checkInterrupted();
        validateArchive(archive);
        Iterator<String> ids = currentPosts.keys();
        while (ids.hasNext()) {
            String id = ids.next();
            if (!id.equals(validatePost(currentPosts.optJSONObject(id)))) throw new IOException("同步帖子 ID 不匹配");
        }
        checkInterrupted();
        boolean firstSync = !archive.optBoolean(BASELINE, false);
        JSONObject savedPosts = archive.getJSONObject("posts");
        int added = 0, changed = 0, unavailable = 0;
        String addedTarget = "", changedTarget = "", unavailableTarget = "";
        String addedTitle = "", changedTitle = "", unavailableTitle = "";
        List<ChangeItem> changes = new ArrayList<>();
        ids = currentPosts.keys();
        while (ids.hasNext()) {
            String id = ids.next();
            JSONObject post = new JSONObject(currentPosts.getJSONObject(id).toString());
            JSONObject snapshot = snapshot(post);
            String title = extractPostTitle(post, id);
            JSONObject record = savedPosts.optJSONObject(id);
            if (record == null) {
                record = new JSONObject().put("firstSeenAt", observedAt)
                        .put("contentVersions", new JSONArray().put(new JSONObject().put("observedAt", observedAt).put("content", snapshot)));
                savedPosts.put(id, record);
                added++;
                if (addedTarget.isEmpty()) {
                    addedTarget = id;
                    addedTitle = title;
                }
                changes.add(new ChangeItem(id, title, ChangeItem.KIND_ADDED, observedAt));
            } else {
                JSONArray versions = record.optJSONArray("contentVersions");
                if (versions == null || versions.length() == 0) {
                    versions = new JSONArray().put(new JSONObject().put("observedAt", record.optString("lastSeenAt", observedAt))
                            .put("content", snapshot(record.getJSONObject("post"))));
                    record.put("contentVersions", versions);
                }
                boolean edited = !sameJson(versions.getJSONObject(versions.length() - 1).getJSONObject("content"), snapshot);
                if (edited) versions.put(new JSONObject().put("observedAt", observedAt).put("content", snapshot));
                if (edited || !record.getJSONObject("post").optString("modified", "").equals(post.optString("modified", ""))) {
                    changed++;
                    if (changedTarget.isEmpty()) {
                        changedTarget = id;
                        changedTitle = title;
                    }
                    changes.add(new ChangeItem(id, title, ChangeItem.KIND_CHANGED, observedAt));
                }
            }
            record.put("post", post).put("lastSeenAt", observedAt).put("visibility", "active")
                    .put("missingCount", 0).put("unavailableAt", JSONObject.NULL);
        }
        if (fullScan) {
            ids = savedPosts.keys();
            while (ids.hasNext()) {
                String id = ids.next();
                if (currentPosts.has(id)) continue;
                JSONObject record = savedPosts.getJSONObject(id);
                int missing = Math.min(record.optInt("missingCount", 0), Integer.MAX_VALUE - 1) + 1;
                record.put("missingCount", missing);
                if (missing >= 2 && !record.optString("visibility").equals("unavailable")) {
                    record.put("visibility", "unavailable").put("unavailableAt", observedAt);
                    unavailable++;
                    String title = extractPostTitle(record.optJSONObject("post"), id);
                    if (unavailableTarget.isEmpty()) {
                        unavailableTarget = id;
                        unavailableTitle = title;
                    }
                    changes.add(new ChangeItem(id, title, ChangeItem.KIND_UNAVAILABLE, observedAt));
                }
            }
        }
        archive.put("updatedAt", observedAt).put(BASELINE, true);
        if (fullScan) archive.put("lastScanVisibleCount", currentPosts.length());
        String target = !addedTarget.isEmpty() ? addedTarget : !changedTarget.isEmpty() ? changedTarget : unavailableTarget;
        String targetTitle = !addedTarget.isEmpty() ? addedTitle : !changedTarget.isEmpty() ? changedTitle : unavailableTitle;
        return new Result(archive, added, changed, unavailable, firstSync, fullScan, target, targetTitle,
                observedAt, savedPosts.length(), changes);
    }

    private static JSONObject snapshot(JSONObject post) throws JSONException {
        JSONObject content = post.getJSONObject("content");
        return new JSONObject().put("title", post.opt("title") == null ? JSONObject.NULL : post.opt("title"))
                .put("contentTitle", content.opt("title") == null ? JSONObject.NULL : content.opt("title"))
                .put("contents", content.opt("contents") == null ? JSONObject.NULL : content.opt("contents"))
                .put("images", content.opt("images") == null ? JSONObject.NULL : content.opt("images"))
                .put("richContent", post.opt("richContent") == null ? JSONObject.NULL : post.opt("richContent"));
    }

    private static boolean sameJson(Object first, Object second) throws JSONException {
        if (first instanceof JSONObject && second instanceof JSONObject) {
            JSONObject left = (JSONObject) first, right = (JSONObject) second;
            if (left.length() != right.length()) return false;
            Iterator<String> keys = left.keys();
            while (keys.hasNext()) {
                String key = keys.next();
                if (!right.has(key) || !sameJson(left.get(key), right.get(key))) return false;
            }
            return true;
        }
        if (first instanceof JSONArray && second instanceof JSONArray) {
            JSONArray left = (JSONArray) first, right = (JSONArray) second;
            if (left.length() != right.length()) return false;
            for (int i = 0; i < left.length(); i++) if (!sameJson(left.get(i), right.get(i))) return false;
            return true;
        }
        return first == second || (first != null && first.equals(second));
    }

    private static void checkInterrupted() throws InterruptedIOException {
        if (Thread.currentThread().isInterrupted()) throw new InterruptedIOException("同步已取消");
    }

    public static final class ChangeItem {
        public static final String KIND_ADDED = "新增";
        public static final String KIND_CHANGED = "更新";
        public static final String KIND_UNAVAILABLE = "已不可见";

        public final String postId;
        public final String title;
        public final String kind;
        public final String observedAt;

        public ChangeItem(String postId, String title, String kind, String observedAt) {
            this.postId = postId == null ? "" : postId;
            this.title = title == null ? "" : title;
            this.kind = kind == null ? KIND_CHANGED : kind;
            this.observedAt = observedAt == null ? "" : observedAt;
        }

        public JSONObject toJson() throws JSONException {
            return new JSONObject()
                    .put("postId", postId)
                    .put("title", title)
                    .put("kind", kind)
                    .put("observedAt", observedAt);
        }

        public static ChangeItem fromJson(JSONObject obj) {
            if (obj == null) return null;
            String id = obj.optString("postId", "");
            if (id.isEmpty()) return null;
            return new ChangeItem(id, obj.optString("title", "帖子 " + id),
                    obj.optString("kind", KIND_CHANGED), obj.optString("observedAt", ""));
        }
    }

    public static final class Result {
        public final JSONObject archive;
        public final int newCount, changedCount, unavailableCount, total;
        public final boolean firstSync;
        public final boolean fullScan;
        public final String targetPostId;
        public final String targetPostTitle;
        public final String observedAt;
        public final List<ChangeItem> changes;

        Result(JSONObject archive, int newCount, int changedCount, int unavailableCount,
               boolean firstSync, String targetPostId, int total) {
            this(archive, newCount, changedCount, unavailableCount, firstSync, false,
                    targetPostId, "", "", total, Collections.emptyList());
        }

        Result(JSONObject archive, int newCount, int changedCount, int unavailableCount,
               boolean firstSync, boolean fullScan, String targetPostId, String targetPostTitle,
               String observedAt, int total, List<ChangeItem> changes) {
            this.archive = archive;
            this.newCount = newCount;
            this.changedCount = changedCount;
            this.unavailableCount = unavailableCount;
            this.firstSync = firstSync;
            this.fullScan = fullScan;
            this.targetPostId = targetPostId == null ? "" : targetPostId;
            this.targetPostTitle = targetPostTitle == null ? "" : targetPostTitle;
            this.observedAt = observedAt == null ? "" : observedAt;
            this.total = total;
            this.changes = changes == null ? Collections.emptyList() : Collections.unmodifiableList(new ArrayList<>(changes));
        }

        public boolean hasChanges() {
            return newCount + changedCount + unavailableCount > 0;
        }

        public String summary() {
            if (firstSync) return "已建立同步基线，共 " + total + " 篇；后续新增或更新会提醒";
            if (!hasChanges()) {
                return fullScan ? "完整核对完成，已是最新（共 " + total + " 篇）" : "已是最新，共 " + total + " 篇";
            }
            List<String> parts = new ArrayList<>(3);
            if (newCount > 0) parts.add("新增 " + newCount + " 篇");
            if (changedCount > 0) parts.add("更新 " + changedCount + " 篇");
            if (unavailableCount > 0) parts.add("已不可见 " + unavailableCount + " 篇");
            return String.join("，", parts);
        }
    }
}
