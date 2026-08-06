#!/usr/bin/env python3

import json
import subprocess
import sys
from datetime import datetime
from pathlib import Path
from typing import Optional


ROOT = Path("/Users/zefeng/developer/e-word")
SCRIPTS_DIR = ROOT / "scripts"
OUTPUT_DIR = ROOT / "output"
UPDATE_SCRIPT = SCRIPTS_DIR / "update_qieman_all.py"
RESPONSES_PATH = OUTPUT_DIR / "qieman-network-responses.json"
ARCHIVE_PATH = OUTPUT_DIR / "qieman-post-archive.json"
STATE_PATH = OUTPUT_DIR / "qieman-monitor-state.json"
ALERT_PATH = OUTPUT_DIR / "qieman-alert.md"
HTML_PATH = OUTPUT_DIR / "qieman-post-details.html"
AUTHOR_NAME = "ETF拯救世界"
NOTIFIER_TITLE = "且慢监控"
HTML_URL = f"file://{HTML_PATH}"


def sanitize(text: str) -> str:
    return str(text or "").replace("\r", "").strip()


def first_line(text: str, limit: int = 80) -> str:
    line = sanitize(text).splitlines()[0] if sanitize(text) else ""
    return line[:limit] + ("..." if len(line) > limit else "")


def post_anchor(post_id: str) -> str:
    value = sanitize(post_id)
    return f"post-{value}" if value else ""


def parse_iso(value: str) -> datetime:
    try:
        return datetime.fromisoformat(sanitize(value))
    except ValueError:
        return datetime.min


def extract_posts() -> list[dict]:
    if ARCHIVE_PATH.exists():
        archive = json.loads(ARCHIVE_PATH.read_text(encoding="utf-8"))
        raw_posts = [
            {
                **record.get("post", {}),
                "_archive": record,
            }
            for record in archive.get("posts", {}).values()
            if isinstance(record.get("post"), dict)
        ]
    else:
        raw = json.loads(RESPONSES_PATH.read_text(encoding="utf-8"))
        raw_posts = [
            post
            for entry in raw
            if isinstance(entry.get("body"), list)
            for post in entry["body"]
            if isinstance(post, dict)
        ]

    posts_by_id = {}

    for post in raw_posts:
        if sanitize(post.get("userName")) != AUTHOR_NAME:
            continue

        post_id = sanitize(post.get("id"))
        if not post_id:
            continue

        detail_parts = []
        for item in post.get("content", {}).get("contents", []):
            if isinstance(item, dict):
                detail = sanitize(item.get("detail"))
                if detail:
                    detail_parts.append(detail)
        body_text = "\n\n".join(detail_parts).strip() or sanitize(post.get("richContent"))

        archive_meta = post.get("_archive", {})
        record = {
            "id": post_id,
            "title": sanitize(post.get("title")) or first_line(body_text, 40) or f"帖子 {post_id}",
            "createdAt": sanitize(post.get("createdAt")),
            "modified": sanitize(post.get("modified")),
            "groupName": sanitize(post.get("groupInfo", {}).get("groupName")),
            "summary": first_line(body_text, 90),
            "visibility": sanitize(archive_meta.get("visibility")) or "active",
            "unavailableAt": sanitize(archive_meta.get("unavailableAt")),
        }

        existing = posts_by_id.get(post_id)
        if not existing or parse_iso(record["modified"]) >= parse_iso(existing["modified"]):
            posts_by_id[post_id] = record

    return sorted(
        posts_by_id.values(),
        key=lambda item: (parse_iso(item["createdAt"]), item["id"]),
        reverse=True,
    )


def load_state() -> dict:
    if not STATE_PATH.exists():
        return {"posts": {}, "last_checked_at": None}
    return json.loads(STATE_PATH.read_text(encoding="utf-8"))


def save_state(posts: list[dict], archive_backfill_complete: bool = False) -> None:
    state = {
        "last_checked_at": datetime.now().isoformat(timespec="seconds"),
        "archiveBackfillComplete": archive_backfill_complete,
        "posts": {
            post["id"]: {
                "createdAt": post["createdAt"],
                "modified": post["modified"],
                "title": post["title"],
                "visibility": post.get("visibility", "active"),
            }
            for post in posts
        },
    }
    STATE_PATH.write_text(json.dumps(state, ensure_ascii=False, indent=2), encoding="utf-8")


def build_changes(posts: list[dict], state: dict) -> tuple[list[dict], list[dict], list[dict]]:
    previous = state.get("posts", {})
    new_posts = []
    updated_posts = []
    unavailable_posts = []

    for post in posts:
        old = previous.get(post["id"])
        if not old:
            new_posts.append(post)
            continue
        if sanitize(old.get("modified")) != post["modified"]:
            updated_posts.append(post)
        if old.get("visibility", "active") != "unavailable" and post.get("visibility") == "unavailable":
            unavailable_posts.append(post)

    return new_posts, updated_posts, unavailable_posts


def write_alert(new_posts: list[dict], updated_posts: list[dict], unavailable_posts: list[dict], total_posts: int) -> None:
    now_text = datetime.now().strftime("%Y-%m-%d %H:%M:%S")
    lines = [
        f"# {NOTIFIER_TITLE} 更新提醒",
        "",
        f"- 检查时间：{now_text}",
        f"- 当前总帖数：{total_posts}",
        f"- 新增帖子：{len(new_posts)}",
        f"- 更新帖子：{len(updated_posts)}",
        f"- 已不可见帖子：{len(unavailable_posts)}",
        "",
        f"- 阅读入口：[qieman-post-details.html]({HTML_PATH})",
        "",
    ]

    if new_posts:
        lines.extend(["## 新增帖子", ""])
        for post in new_posts[:10]:
            lines.extend(
                [
                    f"### {post['title']}",
                    "",
                    f"- 帖子 ID：`{post['id']}`",
                    f"- 发布时间：{post['createdAt'] or '未知'}",
                    f"- 小组：{post['groupName'] or '未知'}",
                    f"- 摘要：{post['summary'] or '无'}",
                    "",
                ]
            )

    if updated_posts:
        lines.extend(["## 更新帖子", ""])
        for post in updated_posts[:10]:
            lines.extend(
                [
                    f"### {post['title']}",
                    "",
                    f"- 帖子 ID：`{post['id']}`",
                    f"- 最近更新时间：{post['modified'] or '未知'}",
                    f"- 摘要：{post['summary'] or '无'}",
                    "",
                ]
            )

    if unavailable_posts:
        lines.extend(["## 已不可见帖子", ""])
        for post in unavailable_posts[:10]:
            lines.extend(
                [
                    f"### {post['title']}",
                    "",
                    f"- 帖子 ID：`{post['id']}`",
                    f"- 最后可见时间：{post['unavailableAt'] or '未知'}",
                    f"- 摘要：{post['summary'] or '无'}",
                    "",
                ]
            )

    ALERT_PATH.write_text("\n".join(lines), encoding="utf-8")


def notify(summary: str, subtitle: str, open_url: Optional[str] = None) -> None:
    target_url = open_url or HTML_URL
    terminal_notifier = subprocess.run(
        ["which", "terminal-notifier"],
        capture_output=True,
        text=True,
        check=False,
    ).stdout.strip()

    if terminal_notifier:
        subprocess.run(
            [
                terminal_notifier,
                "-title",
                NOTIFIER_TITLE,
                "-subtitle",
                subtitle,
                "-message",
                summary,
                "-open",
                target_url,
                "-group",
                "qieman-monitor",
                "-sound",
                "Glass",
            ],
            check=False,
        )
        return

    script = (
        f'display notification "{summary.replace(chr(34), chr(92) + chr(34))}" '
        f'with title "{NOTIFIER_TITLE}" subtitle "{subtitle.replace(chr(34), chr(92) + chr(34))}" '
        'sound name "Glass"'
    )
    subprocess.run(["osascript", "-e", script], check=False)


def main() -> None:
    OUTPUT_DIR.mkdir(parents=True, exist_ok=True)

    result = subprocess.run([sys.executable, str(UPDATE_SCRIPT)], cwd=str(ROOT), check=False)
    if result.returncode != 0:
        notify("抓取失败，请查看日志。", "更新未完成")
        raise SystemExit(result.returncode)

    posts = extract_posts()
    state = load_state()
    is_first_run = not state.get("posts")
    is_archive_backfill = ARCHIVE_PATH.exists() and not state.get("archiveBackfillComplete")
    new_posts, updated_posts, unavailable_posts = build_changes(posts, state)
    save_state(posts, archive_backfill_complete=ARCHIVE_PATH.exists())

    if is_first_run:
        notify(f"已建立监控基线，当前 {len(posts)} 篇帖子。", "后续仅提醒新增或更新", HTML_URL)
        print("Initialized monitor baseline.")
        return

    if is_archive_backfill:
        notify(f"已迁移历史档案，当前保留 {len(posts)} 篇帖子。", "后续会提醒新增、编辑和已不可见帖子", HTML_URL)
        print("Initialized archive monitoring baseline.")
        return

    if not new_posts and not updated_posts and not unavailable_posts:
        print("No new or updated posts.")
        return

    write_alert(new_posts, updated_posts, unavailable_posts, len(posts))
    summary = f"新增 {len(new_posts)} 篇，更新 {len(updated_posts)} 篇，已不可见 {len(unavailable_posts)} 篇"
    target_post = (new_posts or updated_posts or unavailable_posts)[0]
    subtitle = first_line(target_post["title"], 36)
    anchor = post_anchor(target_post["id"])
    open_url = f"{HTML_URL}#{anchor}" if anchor else HTML_URL
    notify(summary, subtitle or "ETF拯救世界", open_url)
    print(summary)
    print(f"Alert: {ALERT_PATH}")


if __name__ == "__main__":
    main()
