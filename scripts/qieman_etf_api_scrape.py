#!/usr/bin/env python3

import json
import re
import time
import urllib.error
import urllib.parse
import urllib.request
from collections.abc import Iterable
from pathlib import Path
from datetime import datetime


AUTHOR_NAME = "ETF拯救世界"
SPACE_USER_ID = "793413"
PAGE_SIZE = 10
OUTPUT_DIR = Path.cwd() / "output"
ARCHIVE_PATH = OUTPUT_DIR / "qieman-post-archive.json"
BASE_HEADERS = {
    "User-Agent": (
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) "
        "AppleWebKit/537.36 (KHTML, like Gecko) Chrome/123.0.0.0 Safari/537.36"
    ),
    "Accept": "application/json, text/plain, */*",
    "Referer": f"https://qieman.com/content/user-space?spaceUserId={SPACE_USER_ID}&tabKey=content",
}


def sanitize(text: str) -> str:
    text = str(text or "").replace("\r", " ")
    text = re.sub(r"\n+", "\n", text)
    text = re.sub(r"[ \t]+\n", "\n", text)
    text = re.sub(r"\n{3,}", "\n\n", text)
    return text.strip()


def dig(value, *names):
    if not isinstance(value, dict):
        return ""
    for name in names:
        item = value.get(name)
        if item not in (None, ""):
            return item
    return ""


def looks_like_post(obj: dict) -> bool:
    if not isinstance(obj, dict):
        return False

    joined_keys = " ".join(obj.keys()).lower()
    text_blob = json.dumps(obj, ensure_ascii=False)[:6000]

    if re.search(r"https://content\.qieman\.com/items/\d+", text_blob):
        return True
    if "itemid" in joined_keys and ("title" in joined_keys or "content" in joined_keys):
        return True
    if "postid" in joined_keys and ("title" in joined_keys or "content" in joined_keys):
        return True
    if "articleid" in joined_keys and ("title" in joined_keys or "content" in joined_keys):
        return True
    if "publish" in joined_keys and "title" in joined_keys and "content" in joined_keys:
        return True

    return False


def normalize_post(obj: dict) -> dict:
    raw_url = dig(obj, "shareUrl", "url", "link", "jumpUrl", "schema")
    match = re.search(r"https://content\.qieman\.com/items/\d+", str(raw_url))
    url = match.group(0) if match else ""

    item_id = (
        dig(obj, "itemId", "postId", "articleId", "id", "contentId")
        or (re.search(r"(\d+)$", url).group(1) if re.search(r"(\d+)$", url) else "")
    )

    author = dig(
        obj,
        "authorName",
        "userName",
        "nickname",
        "nickName",
        "publisherName",
        "spaceUserName",
    )
    title = dig(obj, "title", "subject", "name")
    content = dig(obj, "content", "text", "desc", "description", "summary")
    publish_time = dig(
        obj,
        "publishTime",
        "publishedAt",
        "createTime",
        "gmtCreate",
        "postTime",
        "date",
    )

    return {
        "itemId": sanitize(item_id),
        "title": sanitize(title),
        "author": sanitize(author),
        "timeText": sanitize(publish_time),
        "url": sanitize(url),
        "content": sanitize(content),
        "raw": obj,
    }


def walk_json(value) -> Iterable[dict]:
    if isinstance(value, dict):
        yield value
        for nested in value.values():
            yield from walk_json(nested)
    elif isinstance(value, list):
        for nested in value:
            yield from walk_json(nested)


def fetch_json(url: str):
    request = urllib.request.Request(url, headers=BASE_HEADERS)
    with urllib.request.urlopen(request, timeout=30) as response:
        body = response.read().decode("utf-8")
        content_type = response.headers.get("Content-Type", "")
        return {
            "url": url,
            "status": response.status,
            "method": "GET",
            "resourceType": "fetch",
            "contentType": content_type,
            "body": json.loads(body),
        }


def page_url(page_num: int) -> str:
    query = urllib.parse.urlencode(
        {
            "pageNum": page_num,
            "pageSize": PAGE_SIZE,
            "postType": 1,
            "spaceUserId": SPACE_USER_ID,
        }
    )
    return f"https://qieman.com/pmdj/v2/community/space/userCenterPost/list?{query}"


def collect_posts(responses: list[dict]) -> dict[str, dict]:
    candidates = {}
    for entry in responses:
        for obj in walk_json(entry["body"]):
            if not looks_like_post(obj):
                continue
            post = normalize_post(obj)
            if not any([post["itemId"], post["title"], post["url"], post["content"]]):
                continue
            key = post["itemId"] or post["url"] or post["title"]
            if not key:
                continue
            if key not in candidates:
                candidates[key] = post
                continue
            merged = candidates[key]
            for field in ["itemId", "title", "author", "timeText", "url", "content"]:
                if not merged[field] and post[field]:
                    merged[field] = post[field]
    return candidates


def now_iso() -> str:
    return datetime.now().isoformat(timespec="seconds")


def extract_author_posts(responses: list[dict]) -> dict[str, dict]:
    """Return the raw post objects so the archive preserves every available field."""
    posts = {}
    for entry in responses:
        body = entry.get("body")
        if not isinstance(body, list):
            continue
        for post in body:
            if not isinstance(post, dict):
                continue
            if sanitize(post.get("userName")) != AUTHOR_NAME:
                continue
            post_id = sanitize(post.get("id"))
            if post_id:
                posts[post_id] = post
    return posts


def content_snapshot(post: dict) -> dict:
    """Ignore counters and comments when deciding whether a post's content changed."""
    content = post.get("content") if isinstance(post.get("content"), dict) else {}
    return {
        "title": post.get("title"),
        "contentTitle": content.get("title"),
        "contents": content.get("contents"),
        "images": content.get("images"),
        "richContent": post.get("richContent"),
    }


def merge_archive(current_posts: dict[str, dict]) -> dict:
    """Keep every seen post and mark posts absent from two full scans unavailable."""
    if ARCHIVE_PATH.exists():
        archive = json.loads(ARCHIVE_PATH.read_text(encoding="utf-8"))
    else:
        archive = {"schemaVersion": 1, "author": AUTHOR_NAME, "posts": {}}

    archive_posts = archive.setdefault("posts", {})
    observed_at = now_iso()
    new_count = 0
    changed_count = 0
    unavailable_count = 0

    for post_id, post in current_posts.items():
        snapshot = content_snapshot(post)
        record = archive_posts.get(post_id)
        if not record:
            archive_posts[post_id] = {
                "post": post,
                "firstSeenAt": observed_at,
                "lastSeenAt": observed_at,
                "visibility": "active",
                "missingCount": 0,
                "unavailableAt": None,
                "contentVersions": [{"observedAt": observed_at, "content": snapshot}],
            }
            new_count += 1
            continue

        previous_snapshot = record.get("contentVersions", [{}])[-1].get("content")
        if previous_snapshot != snapshot:
            record.setdefault("contentVersions", []).append(
                {"observedAt": observed_at, "content": snapshot}
            )
            changed_count += 1

        record["post"] = post
        record["lastSeenAt"] = observed_at
        record["visibility"] = "active"
        record["missingCount"] = 0
        record["unavailableAt"] = None

    for post_id, record in archive_posts.items():
        if post_id in current_posts:
            continue
        record["missingCount"] = int(record.get("missingCount", 0)) + 1
        if record["missingCount"] >= 2 and record.get("visibility") != "unavailable":
            record["visibility"] = "unavailable"
            record["unavailableAt"] = observed_at
            unavailable_count += 1

    archive["updatedAt"] = observed_at
    archive["lastScanVisibleCount"] = len(current_posts)
    ARCHIVE_PATH.write_text(json.dumps(archive, ensure_ascii=False, indent=2), encoding="utf-8")
    return {
        "total": len(archive_posts),
        "new": new_count,
        "changed": changed_count,
        "unavailable": unavailable_count,
    }


def main() -> None:
    OUTPUT_DIR.mkdir(parents=True, exist_ok=True)

    responses = []
    page_num = 1

    while True:
        url = page_url(page_num)
        try:
            entry = fetch_json(url)
        except urllib.error.HTTPError as error:
            raise SystemExit(f"HTTP error on page {page_num}: {error.code} {error.reason}") from error
        except urllib.error.URLError as error:
            raise SystemExit(f"Network error on page {page_num}: {error.reason}") from error

        body = entry["body"]
        if not isinstance(body, list):
            raise SystemExit(f"Unexpected response shape on page {page_num}: expected list, got {type(body).__name__}")

        responses.append(entry)
        print(f"Fetched page {page_num} with {len(body)} posts.")

        if not body or len(body) < PAGE_SIZE:
            break

        page_num += 1
        time.sleep(0.15)

    candidates = collect_posts(responses)
    posts = list(candidates.values())
    archive_stats = merge_archive(extract_author_posts(responses))

    filtered = []
    for post in posts:
        haystack = "\n".join(
            [
                post["author"],
                post["title"],
                post["content"],
                json.dumps(post["raw"], ensure_ascii=False),
            ]
        )
        if AUTHOR_NAME in haystack:
            filtered.append(post)

    raw_path = OUTPUT_DIR / "qieman-network-responses.json"
    raw_path.write_text(json.dumps(responses, ensure_ascii=False, indent=2), encoding="utf-8")

    posts_path = OUTPUT_DIR / "qieman-etf-api-posts.json"
    posts_path.write_text(json.dumps(filtered, ensure_ascii=False, indent=2), encoding="utf-8")

    endpoints = sorted({entry["url"] for entry in responses})
    endpoints_path = OUTPUT_DIR / "qieman-api-endpoints.txt"
    endpoints_path.write_text("\n".join(endpoints), encoding="utf-8")

    print(f"Captured {len(responses)} JSON API responses.")
    print(f"Captured {len(posts)} candidate post objects.")
    print(f"Filtered {len(filtered)} objects related to {AUTHOR_NAME}.")
    print(f"Responses: {raw_path}")
    print(f"Posts:     {posts_path}")
    print(f"Endpoints: {endpoints_path}")
    print(
        "Archive: "
        f"{ARCHIVE_PATH} ({archive_stats['total']} retained, "
        f"{archive_stats['unavailable']} newly unavailable)"
    )


if __name__ == "__main__":
    main()
