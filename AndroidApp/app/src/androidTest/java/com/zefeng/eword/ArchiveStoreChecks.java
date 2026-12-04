package com.zefeng.eword;

import android.content.Context;
import android.content.SharedPreferences;

import org.json.JSONArray;
import org.json.JSONObject;

import java.util.List;

/** Run on Android so these checks exercise the same JSON implementation as the app. */
public final class ArchiveStoreChecks {
    public static void run(Context context) throws Exception {
        JSONObject archive = new JSONObject("{\"schemaVersion\":1,\"author\":\"ETF拯救世界\",\"posts\":{}}");
        JSONObject current = new JSONObject().put("1", post(1, "正文", "2026-09-01T10:00:00"));
        ArchiveStore.Result result = ArchiveStore.merge(archive, current, "2026-09-01T11:00:00");
        check(result.firstSync && result.total == 1 && result.fullScan, "First sync must establish a notification baseline");
        check(archive.getBoolean("androidSyncBaselineComplete"), "Baseline must commit with archive");

        current.put("2", post(2, "新增发言标题", "2026-09-02T10:00:00"));
        result = ArchiveStore.merge(archive, current, "2026-09-02T11:00:00");
        check(!result.firstSync && result.newCount == 1 && result.targetPostId.equals("2"), "New post must be counted and linked");
        check(result.targetPostTitle.equals("新增发言标题"), "New post title must be extracted");
        check(result.changes.size() == 1 && result.changes.get(0).kind.equals(ArchiveStore.ChangeItem.KIND_ADDED), "Added change item must be recorded");
        check(result.summary().equals("新增 1 篇"), "Summary must omit zero counts");
        check(result.changedCount == 0 && result.unavailableCount == 0, "Unchanged posts must not alert");

        // Reordering JSON keys and changing counters must not create a content version.
        current.put("1", new JSONObject("{\"likeNum\":900,\"modified\":\"2026-09-01T10:00:00\",\"content\":{\"contents\":[{\"detail\":\"正文\"}]},\"id\":1,\"userName\":\"ETF拯救世界\"}"));
        result = ArchiveStore.merge(archive, current, "2026-09-03T11:00:00");
        check(result.changedCount == 0 && versions(archive, "1") == 1, "Counters/key order must not produce content changes");
        check(result.summary().contains("完整核对完成"), "No-change full scan summary must distinguish full verification");
        check(record(archive, "1").getJSONObject("post").getInt("likeNum") == 900, "Latest counters must be retained");

        current.put("1", post(1, "修改后的正文", "2026-09-04T10:00:00"));
        result = ArchiveStore.merge(archive, current, "2026-09-04T11:00:00");
        check(result.changedCount == 1 && versions(archive, "1") == 2, "Edited content must preserve previous version");
        check(result.changes.size() == 1 && result.changes.get(0).kind.equals(ArchiveStore.ChangeItem.KIND_CHANGED), "Changed item must be recorded");
        check(record(archive, "1").getJSONArray("contentVersions").getJSONObject(0).getJSONObject("content")
                .getJSONArray("contents").getJSONObject(0).getString("detail").equals("正文"), "Previous version must remain readable");

        current.put("1", post(1, "修改后的正文", "2026-09-05T10:00:00"));
        result = ArchiveStore.merge(archive, current, "2026-09-05T11:00:00");
        check(result.changedCount == 1 && versions(archive, "1") == 2, "Modified timestamp must notify without inventing a content version");

        current.remove("1");
        result = ArchiveStore.merge(archive, current, "2026-09-06T11:00:00");
        check(result.unavailableCount == 0 && record(archive, "1").getString("visibility").equals("active"), "One missing scan must not mark unavailable");
        result = ArchiveStore.merge(archive, current, "2026-09-07T11:00:00");
        check(result.unavailableCount == 1 && result.total == 2 && result.targetPostId.equals("1"), "Two missing scans must retain and mark the post");
        check(result.changes.size() == 1 && result.changes.get(0).kind.equals(ArchiveStore.ChangeItem.KIND_UNAVAILABLE), "Unavailable change item must be recorded");
        check(record(archive, "1").getString("unavailableAt").equals("2026-09-07T11:00:00"), "Store first confirmed unavailable time");
        result = ArchiveStore.merge(archive, current, "2026-09-08T11:00:00");
        check(result.unavailableCount == 0, "Already unavailable posts must not repeatedly notify");

        current.put("1", post(1, "修改后的正文", "2026-09-05T10:00:00"));
        ArchiveStore.merge(archive, current, "2026-09-09T11:00:00");
        check(record(archive, "1").getString("visibility").equals("active")
                && record(archive, "1").getInt("missingCount") == 0 && record(archive, "1").isNull("unavailableAt"), "Reappearing posts must recover");

        // Verify recent changes persistence and cap
        SharedPreferences prefs = context.getSharedPreferences("reader", Context.MODE_PRIVATE);
        String originalRecent = prefs.getString("recentChanges", "");
        try {
            prefs.edit().remove("recentChanges").commit();
            ArchiveStore.Result changeRes = ArchiveStore.merge(archive,
                    new JSONObject().put("1", post(1, "再次编辑正文", "2026-09-10T09:00:00")), "2026-09-10T10:00:00", false);
            ArchiveStore.recordRecentChanges(context, changeRes);
            List<ArchiveStore.ChangeItem> saved = ArchiveStore.readRecentChanges(context);
            check(saved.size() == 1 && saved.get(0).postId.equals("1") && saved.get(0).title.equals("再次编辑正文"),
                    "Recent changes must persist and read back");
        } finally {
            prefs.edit().putString("recentChanges", originalRecent).commit();
        }

        String before = archive.toString();
        try {
            ArchiveStore.merge(archive, new JSONObject().put("bad", post(3, "坏数据", "")), "2026-09-10T11:00:00");
            throw new AssertionError("Mismatched IDs must reject a scan");
        } catch (java.io.IOException expected) {
            check(before.equals(archive.toString()), "Invalid scans must not mutate the archive");
        }
        Thread.currentThread().interrupt();
        try {
            ArchiveStore.merge(archive, current, "2026-09-10T11:00:00");
            throw new AssertionError("Cancelled sync must stop before merge");
        } catch (java.io.InterruptedIOException expected) {
            check(before.equals(archive.toString()), "Cancelled scans must not mutate the archive");
        } finally {
            Thread.interrupted();
        }

        check(new ArchiveStore(context).read().getJSONObject("posts").length() > 0, "Bundled archive must remain readable");
    }

    private static JSONObject post(int id, String text, String modified) throws Exception {
        return new JSONObject().put("id", id).put("userName", "ETF拯救世界").put("modified", modified)
                .put("content", new JSONObject().put("contents", new JSONArray().put(new JSONObject().put("detail", text))));
    }

    private static JSONObject record(JSONObject archive, String id) throws Exception {
        return archive.getJSONObject("posts").getJSONObject(id);
    }

    private static int versions(JSONObject archive, String id) throws Exception {
        return record(archive, id).getJSONArray("contentVersions").length();
    }

    private static void check(boolean condition, String message) {
        if (!condition) throw new AssertionError(message);
    }
}
