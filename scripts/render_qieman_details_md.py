#!/usr/bin/env python3

import json
import re
from html import unescape
from html import escape
from html.parser import HTMLParser
from datetime import datetime
from pathlib import Path


INPUT_PATH = Path("/Users/zefeng/developer/e-word/output/qieman-network-responses.json")
ARCHIVE_PATH = Path("/Users/zefeng/developer/e-word/output/qieman-post-archive.json")
OUTPUT_PATH = Path("/Users/zefeng/developer/e-word/output/qieman-post-details.md")
HTML_OUTPUT_PATH = Path("/Users/zefeng/developer/e-word/output/qieman-post-details.html")
INDEX_MD_OUTPUT_PATH = Path("/Users/zefeng/developer/e-word/output/qieman-post-details-index.md")
AUTHOR_NAME = "ETF拯救世界"
TARGET_API = "/pmdj/v2/community/space/userCenterPost/list"


def sanitize(text: str) -> str:
    text = str(text or "").replace("\r", "")
    text = re.sub(r"\n{3,}", "\n\n", text)
    return text.strip()


def extract_detail(contents) -> str:
    if not isinstance(contents, list):
        return ""
    blocks = []
    for item in contents:
        if not isinstance(item, dict):
            continue
        detail = sanitize(item.get("detail", ""))
        if detail:
            blocks.append(detail)
    return "\n\n".join(blocks).strip()


def extract_images(images) -> list[str]:
    if not isinstance(images, list):
        return []
    urls = []
    for item in images:
        if isinstance(item, str):
            url = sanitize(item)
        elif isinstance(item, dict):
            url = first_nonempty(
                item.get("url"),
                item.get("imageUrl"),
                item.get("src"),
                item.get("originUrl"),
            )
        else:
            url = ""
        if url and url not in urls:
            urls.append(url)
    return urls


class RichTextToMarkdown(HTMLParser):
    def __init__(self) -> None:
        super().__init__()
        self.parts = []
        self.pending_cell = False

    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        if tag == "br":
            self.parts.append("\n")
        elif tag in {"p", "div"}:
            if self.parts and not self.parts[-1].endswith("\n\n"):
                self.parts.append("\n\n")
        elif tag == "li":
            if self.parts and not self.parts[-1].endswith("\n"):
                self.parts.append("\n")
            self.parts.append("- ")
        elif tag == "tr":
            if self.parts and not self.parts[-1].endswith("\n"):
                self.parts.append("\n")
        elif tag in {"td", "th"}:
            if self.pending_cell:
                self.parts.append(" | ")
            self.pending_cell = True
        elif tag == "img":
            src = attrs.get("src", "").strip()
            if src:
                self.parts.append(f"\n\n![image]({src})\n\n")

    def handle_endtag(self, tag):
        if tag in {"p", "div"}:
            if not self.parts or not self.parts[-1].endswith("\n\n"):
                self.parts.append("\n\n")
        elif tag == "tr":
            self.parts.append("\n")
            self.pending_cell = False
        elif tag in {"table", "ul", "ol"}:
            self.parts.append("\n\n")

    def handle_data(self, data):
        text = unescape(data)
        if text:
            self.parts.append(text)

    def get_text(self) -> str:
        text = "".join(self.parts)
        text = text.replace("\xa0", " ")
        text = re.sub(r"[ \t]+\n", "\n", text)
        text = re.sub(r"\n{3,}", "\n\n", text)
        return text.strip()


def rich_to_markdown_text(rich_html: str) -> str:
    parser = RichTextToMarkdown()
    parser.feed(rich_html or "")
    return sanitize(parser.get_text())


def first_nonempty(*values) -> str:
    for value in values:
        value = sanitize(value)
        if value:
            return value
    return ""


def post_title(post: dict, detail: str) -> str:
    title = first_nonempty(post.get("title"), post.get("content", {}).get("title"))
    if title:
        return title

    first_line = detail.splitlines()[0].strip() if detail else ""
    if not first_line:
        return f"帖子 {post.get('id', '')}".strip()
    return first_line[:40] + ("..." if len(first_line) > 40 else "")


def fmt_time(value: str) -> str:
    value = sanitize(value)
    if not value:
        return ""
    try:
        return datetime.fromisoformat(value).strftime("%Y-%m-%d %H:%M:%S")
    except ValueError:
        return value


def month_key(post: dict) -> str:
    created_at = post.get("createdAt", "")
    if re.match(r"\d{4}-\d{2}-\d{2}", created_at):
        return created_at[:7]
    return "未知时间"


def month_anchor(key: str) -> str:
    return f"month-{key.replace('-', '')}" if key != "未知时间" else "month-unknown"


def post_anchor(post: dict) -> str:
    post_id = sanitize(post.get("id", ""))
    return f"post-{post_id}" if post_id else "post-unknown"


def is_long_post(post: dict) -> bool:
    body = sanitize(post.get("body", ""))
    return len(body) > 900 or body.count("\n") > 14


def post_summary(post: dict, limit: int = 90) -> str:
    summary = sanitize(post.get("body", "").splitlines()[0])
    if len(summary) > limit:
        return summary[:limit] + "..."
    return summary or "无"


def detail_to_html(text: str) -> str:
    paragraphs = [p.strip() for p in text.split("\n\n") if p.strip()]
    if not paragraphs:
        return ""
    return "\n".join(
        f'<p class="detail-paragraph">{escape(paragraph).replace(chr(10), "<br>")}</p>'
        for paragraph in paragraphs
    )


def rich_to_html_block(rich_html: str) -> str:
    return rich_html or ""


def images_to_markdown(urls: list[str]) -> str:
    if not urls:
        return ""
    return "\n\n".join(f"![image]({url})" for url in urls)


def images_to_html(urls: list[str]) -> str:
    if not urls:
        return ""
    blocks = ['<div class="post-images">']
    for url in urls:
        blocks.append(f'  <img class="post-image" src="{escape(url)}" alt="" loading="lazy" decoding="async">')
    blocks.append("</div>")
    return "\n".join(blocks)


def append_images(markdown_body: str, html_body: str, image_urls: list[str]) -> tuple[str, str]:
    if not image_urls:
        return markdown_body, html_body

    image_md = images_to_markdown(image_urls)
    image_html = images_to_html(image_urls)

    merged_md = markdown_body.strip()
    if image_md:
        merged_md = f"{merged_md}\n\n{image_md}".strip()

    merged_html = html_body.strip()
    if image_html:
        merged_html = f"{merged_html}\n{image_html}".strip()

    return merged_md, merged_html


def load_source_posts() -> tuple[list[dict], bool]:
    """Prefer the append-only archive so posts that disappeared remain readable."""
    if ARCHIVE_PATH.exists():
        archive = json.loads(ARCHIVE_PATH.read_text(encoding="utf-8"))
        archived_posts = archive.get("posts", {})
        posts = []
        for record in archived_posts.values():
            post = record.get("post")
            if not isinstance(post, dict):
                continue
            post_copy = dict(post)
            post_copy["_archive"] = {
                "visibility": record.get("visibility", "active"),
                "missingCount": record.get("missingCount", 0),
                "firstSeenAt": record.get("firstSeenAt", ""),
                "lastSeenAt": record.get("lastSeenAt", ""),
                "unavailableAt": record.get("unavailableAt", ""),
            }
            posts.append(post_copy)
        return posts, True

    raw = json.loads(INPUT_PATH.read_text(encoding="utf-8"))
    posts = []
    for entry in raw:
        url = str(entry.get("url", ""))
        if TARGET_API not in url:
            continue
        body = entry.get("body")
        if isinstance(body, list):
            posts.extend(post for post in body if isinstance(post, dict))
    return posts, False


def main() -> None:
    source_posts, using_archive = load_source_posts()
    posts_by_id = {}

    for post in source_posts:
        if sanitize(post.get("userName", "")) != AUTHOR_NAME:
            continue

        detail = extract_detail(post.get("content", {}).get("contents"))
        rich_content = sanitize(post.get("richContent", ""))
        image_urls = extract_images(post.get("content", {}).get("images"))
        if not detail and not rich_content and not image_urls:
            continue

        content_source = "detail"
        markdown_body = detail
        html_body = detail_to_html(detail)

        if not markdown_body and rich_content:
            content_source = "richContent"
            markdown_body = rich_to_markdown_text(rich_content)
            html_body = rich_to_html_block(rich_content)

        markdown_body, html_body = append_images(markdown_body, html_body, image_urls)

        if not markdown_body and not image_urls:
            continue

        archive_meta = post.get("_archive", {})
        post_id = str(post.get("id", ""))
        record = {
            "id": post_id,
            "title": post_title(post, markdown_body),
            "createdAt": fmt_time(post.get("createdAt", "")),
            "modified": fmt_time(post.get("modified", "")),
            "likeNum": post.get("likeNum", 0),
            "commentNum": post.get("commentNum", 0),
            "groupName": sanitize(post.get("groupInfo", {}).get("groupName", "")),
            "intro": sanitize(post.get("content", {}).get("intro", "")),
            "body": markdown_body,
            "htmlBody": html_body,
            "contentSource": content_source,
            "visibility": archive_meta.get("visibility", "active"),
            "unavailableAt": fmt_time(archive_meta.get("unavailableAt", "")),
            "lastSeenAt": fmt_time(archive_meta.get("lastSeenAt", "")),
        }

        existing = posts_by_id.get(post_id)
        if not existing:
            posts_by_id[post_id] = record
            continue

        if len(record["body"]) > len(existing["body"]):
            posts_by_id[post_id] = record

    posts = sorted(
        posts_by_id.values(),
        key=lambda item: (item["createdAt"], item["id"]),
        reverse=True,
    )
    month_groups = {}
    for post in posts:
        key = month_key(post)
        month_groups.setdefault(key, []).append(post)

    lines = [
        f"# {AUTHOR_NAME} 发言整理",
        "",
        f"共整理出 **{len(posts)}** 篇帖子正文，来源：`{'qieman-post-archive.json（含已不可见帖子）' if using_archive else 'qieman-network-responses.json'}`。",
        "",
        "> 说明：标题为空时，使用正文首行作为临时标题；若 `detail` 为空，则回退使用 `richContent` 富文本。",
        "",
        "---",
        "",
    ]

    for index, post in enumerate(posts, start=1):
        lines.extend(
            [
                f"## {index}. {post['title']}",
                "",
                f"- 帖子 ID：`{post['id']}`",
                f"- 发布时间：{post['createdAt'] or '未知'}",
                f"- 最近更新：{post['modified'] or '未知'}",
                f"- 小组：{post['groupName'] or '未知'}",
                f"- 点赞：{post['likeNum']}",
                f"- 评论：{post['commentNum']}",
                f"- 正文来源：`{post['contentSource']}`",
                *([f"- 可见状态：已不可见（最后可见：{post['lastSeenAt'] or '未知'}；确认时间：{post['unavailableAt'] or '未知'}）"] if post["visibility"] == "unavailable" else []),
                "",
                post["body"],
                "",
                "---",
                "",
            ]
        )

    OUTPUT_PATH.write_text("\n".join(lines), encoding="utf-8")
    index_lines = [
        f"# {AUTHOR_NAME} 发言目录索引",
        "",
        f"共整理出 **{len(posts)}** 篇帖子，按月份分组如下。",
        "",
        "## 月份目录",
        "",
    ]

    for key in sorted(month_groups.keys(), reverse=True):
        anchor = month_anchor(key)
        count = len(month_groups[key])
        index_lines.append(f"- [{key}（{count} 篇）](#{anchor})")

    index_lines.extend(["", "---", ""])

    running_index = 1
    for key in sorted(month_groups.keys(), reverse=True):
        anchor = month_anchor(key)
        index_lines.extend([f'## <a id="{anchor}"></a>{key}', ""])
        for post in month_groups[key]:
            summary = post_summary(post, 80)
            html_link = f"./qieman-post-details.html#{post_anchor(post)}"
            index_lines.extend(
                [
                    f"### {running_index}. [{post['title']}]({html_link})",
                    "",
                    f"- 帖子 ID：`{post['id']}`",
                    f"- 发布时间：{post['createdAt'] or '未知'}",
                    f"- 小组：{post['groupName'] or '未知'}",
                    f"- 点赞：{post['likeNum']}",
                    f"- 评论：{post['commentNum']}",
                    f"- 正文来源：`{post['contentSource']}`",
                    f"- 摘要：{summary or '无'}",
                    "",
                ]
            )
            running_index += 1
        index_lines.extend(["---", ""])

    INDEX_MD_OUTPUT_PATH.write_text("\n".join(index_lines), encoding="utf-8")
    html_parts = [
        "<!doctype html>",
        '<html lang="zh-CN">',
        "<head>",
        '  <meta charset="utf-8">',
        '  <meta name="viewport" content="width=device-width, initial-scale=1">',
        f"  <title>{AUTHOR_NAME} 发言整理</title>",
        "  <style>",
        "    :root {",
        "      color-scheme: light dark;",
        "      --bg: #f4efe6;",
        "      --paper: #fffdf8;",
        "      --ink: #1f2937;",
        "      --muted: #6b7280;",
        "      --accent: #c2410c;",
        "      --accent-soft: #fff1e8;",
        "      --line: #eadfce;",
        "      --shadow: 0 16px 40px rgba(120, 53, 15, 0.08);",
        "    }",
        "    * { box-sizing: border-box; }",
        "    html { scroll-behavior: smooth; }",
        "    body { margin: 0; font-family: 'PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei', sans-serif; background: radial-gradient(circle at top, #fff7ed 0%, var(--bg) 45%, #efe7db 100%); color: var(--ink); line-height: 1.8; }",
        "    .page { max-width: 1320px; margin: 0 auto; padding: 24px 20px 80px; }",
        "    .hero { margin-bottom: 18px; }",
        "    h1 { margin: 0 0 10px; font-size: 36px; line-height: 1.2; }",
        "    .summary { color: var(--muted); font-size: 16px; }",
        "    .hero-actions { display: flex; gap: 10px; flex-wrap: wrap; align-items: center; margin-top: 14px; }",
        "    .appearance-toggle { border: 1px solid #e7cdb9; border-radius: 999px; padding: 8px 13px; color: #7c2d12; background: rgba(255,253,248,.78); font: inherit; font-size: 13px; font-weight: 700; cursor: pointer; transition: background .18s ease, border-color .18s ease, transform .18s ease; }",
        "    .appearance-toggle:hover { background: #fff1e8; border-color: #d6a37b; transform: translateY(-1px); }",
        "    .appearance-toggle:focus-visible { outline: 3px solid #d97745; outline-offset: 3px; }",
        "    .quick-nav { display: flex; gap: 10px; flex-wrap: wrap; margin: 16px 0 22px; }",
        "    .chip { display: inline-flex; align-items: center; padding: 8px 12px; border-radius: 999px; text-decoration: none; color: #9a3412; background: rgba(255, 241, 232, 0.95); border: 1px solid #f3c9ae; font-size: 14px; font-weight: 700; }",
        "    .backtop-sticky { position: fixed; top: 14px; right: 20px; z-index: 120; box-shadow: 0 10px 30px rgba(120, 53, 15, 0.14); opacity: 0; transform: translateY(-10px); pointer-events: none; transition: opacity 0.2s ease, transform 0.2s ease; }",
        "    .backtop-sticky.show { opacity: 1; transform: translateY(0); pointer-events: auto; }",
        "    .update-banner { position: fixed; top: 14px; left: 50%; transform: translate(-50%, -20px); z-index: 160; display: flex; align-items: center; gap: 10px; padding: 9px 14px; border-radius: 999px; background: #7c2d12; color: #fffaf5; font-size: 13px; font-weight: 700; box-shadow: 0 14px 36px rgba(120, 53, 15, 0.28); opacity: 0; pointer-events: none; transition: opacity 0.2s ease, transform 0.2s ease; }",
        "    .update-banner.show { opacity: 1; transform: translate(-50%, 0); pointer-events: auto; }",
        "    .update-banner-btn { border: 0; border-radius: 999px; padding: 5px 11px; background: #fff1e8; color: #9a3412; font: inherit; font-size: 12px; font-weight: 800; cursor: pointer; }",
        "    .update-banner-btn:hover { background: #ffffff; }",
        "    .update-banner-dismiss { border: 0; background: transparent; color: rgba(255,250,245,0.8); font-size: 16px; line-height: 1; cursor: pointer; padding: 0 4px; }",
        "    .layout { display: grid; grid-template-columns: 320px minmax(0, 1fr); gap: 22px; align-items: start; }",
        "    .layout.sidebar-hidden { grid-template-columns: minmax(0, 1fr); }",
        "    .layout.sidebar-hidden .sidebar { display: none; }",
        "    .layout.sidebar-hidden .content { max-width: 920px; width: 100%; margin: 0 auto; }",
        "    .sidebar { position: sticky; top: 18px; max-height: calc(100vh - 36px); overflow: auto; background: rgba(255, 253, 248, 0.92); border: 1px solid var(--line); border-radius: 22px; box-shadow: var(--shadow); padding: 16px; }",
        "    .sidebar-head { display: flex; align-items: center; justify-content: space-between; gap: 12px; margin-bottom: 12px; }",
        "    .sidebar-title { margin: 0; font-size: 20px; color: #7c2d12; }",
        "    .sidebar-note { color: var(--muted); font-size: 13px; }",
        "    .search { width: 100%; border: 1px solid #e7cdb9; border-radius: 14px; padding: 11px 14px; background: #fffaf5; font-size: 14px; margin-bottom: 10px; }",
        "    .search-meta { display: none; align-items: center; justify-content: space-between; gap: 8px; margin-bottom: 12px; padding: 6px 10px; border-radius: 12px; background: #fff4eb; border: 1px solid #f2d8c5; font-size: 12px; color: #9a3412; font-weight: 700; }",
        "    .search-meta.show { display: flex; }",
        "    .search-meta-actions { display: inline-flex; gap: 4px; }",
        "    .search-nav-btn { border: 1px solid #e7cdb9; border-radius: 8px; background: #fffdf8; color: #7c2d12; padding: 2px 8px; font: inherit; font-size: 12px; font-weight: 700; cursor: pointer; }",
        "    .search-nav-btn:hover { background: #ffe8d8; }",
        "    .toc-month { border-top: 1px solid #f0e2d6; padding-top: 10px; margin-top: 10px; }",
        "    .toc-month:first-of-type { border-top: 0; padding-top: 0; margin-top: 0; }",
        "    .toc-month-toggle { width: 100%; display: flex; align-items: center; justify-content: space-between; gap: 10px; background: transparent; border: 0; padding: 8px 4px; cursor: pointer; color: #7c2d12; font-size: 15px; font-weight: 800; text-align: left; }",
        "    .toc-month-toggle .count { color: var(--muted); font-size: 12px; font-weight: 700; }",
        "    .toc-posts { display: none; gap: 6px; flex-direction: column; padding: 4px 0 8px 0; }",
        "    .toc-month.open .toc-posts { display: flex; }",
        "    .toc-post-link { display: block; padding: 8px 10px; border-radius: 12px; background: #fff6ef; color: #8a3412; text-decoration: none; font-size: 13px; border: 1px solid #f2d8c5; line-height: 1.45; }",
        "    .toc-post-link:hover, .toc-post-link.active { background: #ffe8d8; border-color: #ecb38d; }",
        "    .content { min-width: 0; }",
        "    .month-section { margin: 30px 0 14px; scroll-margin-top: 20px; }",
        "    .month-heading { margin: 0; font-size: 26px; color: #7c2d12; }",
        "    .post { background: linear-gradient(180deg, rgba(255,255,255,0.98), rgba(255,250,245,0.96)); border: 1px solid var(--line); border-radius: 22px; padding: 24px 26px; margin: 22px 0; box-shadow: var(--shadow); scroll-margin-top: 20px; }",
        "    .post.unavailable { border-color: #d6a37b; background: linear-gradient(180deg, rgba(255,250,245,0.98), rgba(250,244,238,0.96)); }",
        "    .post-title { margin: 0 0 12px; font-size: 24px; line-height: 1.35; }",
        "    .meta { color: var(--muted); font-size: 14px; margin-bottom: 18px; }",
        "    .meta span { margin-right: 14px; white-space: nowrap; }",
        "    .post-summary { color: #9a3412; font-size: 15px; margin: 10px 0 16px; font-weight: 700; }",
        "    .archive-status { display: inline-flex; margin: 0 0 14px; padding: 5px 10px; border-radius: 999px; color: #9a3412; background: #fff0e5; border: 1px solid #efc2a4; font-size: 13px; font-weight: 800; }",
        "    .detail { background: var(--accent-soft); border-left: 6px solid var(--accent); border-radius: 16px; padding: 18px 18px 18px 20px; }",
        "    .detail-shell { position: relative; }",
        "    .detail-shell.collapsed .detail { max-height: 420px; overflow: hidden; }",
        "    .detail-shell.collapsed::after { content: ''; position: absolute; left: 0; right: 0; bottom: 56px; height: 120px; border-radius: 0 0 16px 16px; background: linear-gradient(180deg, rgba(255,241,232,0), rgba(255,241,232,0.92) 55%, rgba(255,241,232,1) 100%); pointer-events: none; }",
        "    .toggle-btn { margin-top: 12px; border: 0; border-radius: 12px; background: #c2410c; color: white; padding: 10px 14px; font-size: 14px; font-weight: 800; cursor: pointer; box-shadow: 0 8px 20px rgba(194, 65, 12, 0.18); }",
        "    .toggle-btn:hover { background: #9a3412; }",
        "    .detail-paragraph { margin: 0 0 14px; color: #7c2d12; font-size: 18px; font-weight: 600; letter-spacing: 0.01em; }",
        "    .detail-paragraph:last-child { margin-bottom: 0; }",
        "    .rich p, .rich li, .rich td, .rich th { color: #7c2d12; font-size: 18px; font-weight: 600; }",
        "    .rich img { max-width: min(100%, 720px); max-height: 480px; width: auto; height: auto; border-radius: 12px; display: block; margin: 14px auto; object-fit: contain; }",
        "    .post-images { display: grid; gap: 14px; margin-top: 18px; }",
        "    .post-image, .rich img { cursor: zoom-in; }",
        "    .post-image { max-width: min(100%, 720px); max-height: 480px; width: auto; height: auto; border-radius: 14px; display: block; margin: 0 auto; object-fit: contain; box-shadow: 0 8px 20px rgba(120, 53, 15, 0.12); }",
        "    .rich table { width: 100%; border-collapse: collapse; margin: 14px 0; background: rgba(255,255,255,0.75); }",
        "    .rich td, .rich th { border: 1px solid #e5c9b8; padding: 8px 10px; vertical-align: top; }",
        "    .rich ul, .rich ol { padding-left: 22px; }",
        "    mark.search-hit { background: #fde047; color: #1f2937; padding: 0 2px; border-radius: 4px; }",
        "    mark.search-hit.current { background: #ea580c; color: #ffffff; box-shadow: 0 0 0 3px rgba(234, 88, 12, 0.28); }",
        "    .empty-tip { display: none; color: var(--muted); font-size: 13px; padding: 8px 2px 2px; }",
        "    .empty-tip.show { display: block; }",
        "    .lightbox { position: fixed; inset: 0; display: none; align-items: center; justify-content: center; padding: 28px; background: rgba(23, 18, 15, 0.86); z-index: 999; }",
        "    .lightbox.show { display: flex; }",
        "    .lightbox-image { max-width: min(88vw, 1600px); max-height: 86vh; border-radius: 18px; box-shadow: 0 30px 80px rgba(0, 0, 0, 0.35); background: white; }",
        "    .lightbox-close { position: absolute; top: 18px; right: 18px; width: 42px; height: 42px; border: 0; border-radius: 999px; background: rgba(255,255,255,0.92); color: #7c2d12; font-size: 24px; cursor: pointer; }",
        "    .lightbox-nav { position: absolute; top: 50%; transform: translateY(-50%); width: 44px; height: 44px; border: 0; border-radius: 999px; background: rgba(255,255,255,0.88); color: #7c2d12; font-size: 22px; font-weight: 800; cursor: pointer; display: inline-flex; align-items: center; justify-content: center; }",
        "    .lightbox-nav:hover { background: #ffffff; }",
        "    .lightbox-nav.hidden { display: none; }",
        "    .lightbox-prev { left: 18px; }",
        "    .lightbox-next { right: 18px; }",
        "    .lightbox-counter { position: absolute; bottom: 18px; left: 50%; transform: translateX(-50%); padding: 5px 12px; border-radius: 999px; background: rgba(0, 0, 0, 0.55); color: #ffffff; font-size: 13px; font-weight: 700; }",
        "    .lightbox-counter.hidden { display: none; }",
        "    :root[data-theme=dark] { --bg: #111820; --paper: #1b252e; --ink: #e8edf1; --muted: #a5b0b8; --accent: #ed8956; --accent-soft: #30251f; --line: #34414b; --shadow: 0 16px 40px rgba(0, 0, 0, 0.22); color-scheme: dark; }",
        "    [data-theme=dark] body { background: radial-gradient(circle at top, #202b33 0%, var(--bg) 48%, #0d1319 100%); }",
        "    [data-theme=dark] .chip, [data-theme=dark] .toc-post-link { color: #ffc09f; background: #30251f; border-color: #604332; }",
        "    [data-theme=dark] .appearance-toggle { color: #ffc09f; background: #252d33; border-color: #47545e; }",
        "    [data-theme=dark] .appearance-toggle:hover { background: #30251f; border-color: #8b5738; }",
        "    [data-theme=dark] .update-banner { background: #b94f25; color: #fff7ed; }",
        "    [data-theme=dark] .update-banner-btn { background: #1b252e; color: #ffc09f; }",
        "    [data-theme=dark] .sidebar { background: rgba(27, 37, 46, 0.94); }",
        "    [data-theme=dark] .sidebar-title, [data-theme=dark] .toc-month-toggle, [data-theme=dark] .month-heading { color: #f0a078; }",
        "    [data-theme=dark] .search { color: var(--ink); background: #141d25; border-color: #47545e; }",
        "    [data-theme=dark] .search::placeholder { color: #89959e; }",
        "    [data-theme=dark] .search-meta { background: #261f1b; border-color: #604332; color: #ffc09f; }",
        "    [data-theme=dark] .search-nav-btn { background: #1b252e; border-color: #47545e; color: #ffc09f; }",
        "    [data-theme=dark] .search-nav-btn:hover { background: #3a2a21; }",
        "    [data-theme=dark] .toc-month { border-color: #34414b; }",
        "    [data-theme=dark] .toc-post-link:hover, [data-theme=dark] .toc-post-link.active { color: #ffe1d0; background: #493326; border-color: #8b5738; }",
        "    [data-theme=dark] .post, [data-theme=dark] .post.unavailable { color: var(--ink); background: linear-gradient(180deg, #202b34, #19232b); border-color: var(--line); }",
        "    [data-theme=dark] .post.unavailable { background: linear-gradient(180deg, #2a2522, #211f1d); border-color: #79573f; }",
        "    [data-theme=dark] .post-summary, [data-theme=dark] .detail-paragraph, [data-theme=dark] .rich p, [data-theme=dark] .rich li, [data-theme=dark] .rich td, [data-theme=dark] .rich th { color: #f0b18e; }",
        "    [data-theme=dark] .archive-status { color: #ffc09f; background: #3a2a21; border-color: #715039; }",
        "    [data-theme=dark] .detail { background: #30251f; }",
        "    [data-theme=dark] .detail-shell.collapsed::after { background: linear-gradient(180deg, rgba(48,37,31,0), rgba(48,37,31,.92) 55%, #30251f 100%); }",
        "    [data-theme=dark] .toggle-btn { background: #b94f25; } [data-theme=dark] .toggle-btn:hover { background: #d56636; }",
        "    [data-theme=dark] .rich table { background: rgba(18, 26, 33, 0.8); } [data-theme=dark] .rich td, [data-theme=dark] .rich th { border-color: #51463f; }",
        "    [data-theme=dark] mark.search-hit { background: #ca8a04; color: #111820; }",
        "    [data-theme=dark] mark.search-hit.current { background: #f97316; color: #ffffff; box-shadow: 0 0 0 3px rgba(249, 115, 22, 0.35); }",
        "    [data-theme=dark] .lightbox-close, [data-theme=dark] .lightbox-nav { color: #f0b18e; background: rgba(32, 40, 46, 0.94); }",
        "    [data-theme=dark] .post-image { box-shadow: 0 8px 20px rgba(0, 0, 0, 0.3); }",
        "    @media (max-width: 980px) { .layout { grid-template-columns: 1fr; } .sidebar { position: relative; top: 0; max-height: none; } }",
        "    @media (max-width: 700px) { .page { padding: 20px 14px 56px; } .backtop-sticky { top: 10px; right: 12px; } h1 { font-size: 28px; } .post { padding: 18px; border-radius: 18px; } .post-title { font-size: 20px; } .detail-paragraph, .rich p, .rich li, .rich td, .rich th { font-size: 17px; } }",
        "  </style>",
        "</head>",
        "<body>",
        '  <div id="update-banner" class="update-banner" role="status" aria-live="polite">',
        '    <span>检测到最新发言已更新</span>',
        '    <button class="update-banner-btn" type="button" onclick="triggerReload()">立即刷新</button>',
        '    <button class="update-banner-dismiss" type="button" aria-label="忽略提示" onclick="dismissUpdateBanner()">×</button>',
        "  </div>",
        '  <a id="backtop-sticky" class="chip backtop-sticky" href="#top">回到顶部</a>',
        '  <main class="page" id="top">',
        '    <section class="hero">',
        f"      <h1>{escape(AUTHOR_NAME)} 发言整理</h1>",
        f'      <div class="summary">共整理出 <strong>{len(posts)}</strong> 篇帖子正文。支持标题与正文全文搜索、按月折叠、长帖展开和图片预览。</div>',
        '      <div class="hero-actions">',
        '        <button id="appearance-toggle" class="appearance-toggle" type="button" onclick="cycleAppearance()">外观：跟随系统</button>',
        '        <button id="toggle-all-posts" class="appearance-toggle" type="button" onclick="toggleAllPosts()">展开全部长文</button>',
        "      </div>",
        '      <div class="quick-nav">',
        '        <a class="chip" href="#top">回到顶部</a>',
    ]

    for key in sorted(month_groups.keys(), reverse=True):
        html_parts.append(f'        <a class="chip" href="#{month_anchor(key)}">{escape(key)} ({len(month_groups[key])})</a>')

    html_parts.extend(
        [
            "      </div>",
            "    </section>",
            '    <section class="layout">',
            '      <aside class="sidebar">',
            '        <div class="sidebar-head">',
            '          <h2 class="sidebar-title">目录导航</h2>',
            f'          <span class="sidebar-note">{len(posts)} 篇</span>',
            "        </div>",
            '        <input id="toc-search" class="search" type="search" placeholder="全文搜索标题、正文或帖子 ID">',
            '        <div id="search-meta" class="search-meta">',
            '          <span id="search-meta-text"></span>',
            '          <span class="search-meta-actions">',
            '            <button class="search-nav-btn" type="button" aria-label="上一个匹配" onclick="readerPrevHit()">↑</button>',
            '            <button class="search-nav-btn" type="button" aria-label="下一个匹配" onclick="readerNextHit()">↓</button>',
            "          </span>",
            "        </div>",
            '        <div id="empty-tip" class="empty-tip">没有匹配结果，换个关键词试试。</div>',
        ]
    )

    for i, key in enumerate(sorted(month_groups.keys(), reverse=True)):
        open_class = "toc-month open" if i < 2 else "toc-month"
        html_parts.extend(
            [
                f'        <section class="{open_class}" data-month="{escape(key)}">',
                f'          <button class="toc-month-toggle" type="button" onclick="toggleMonth(this)">',
                f'            <span>{escape(key)}</span>',
                f'            <span class="count">{len(month_groups[key])} 篇</span>',
                "          </button>",
                '          <div class="toc-posts">',
            ]
        )
        for post in month_groups[key]:
            html_parts.append(
                f'            <a class="toc-post-link" href="#{post_anchor(post)}" data-target="{post_anchor(post)}" data-title="{escape(post["title"]).lower()}" data-id="{escape(post["id"]).lower()}">{escape(post["title"])}</a>'
            )
        html_parts.extend(["          </div>", "        </section>"])

    html_parts.extend(['      </aside>', '      <section class="content">'])

    index = 1
    for key in sorted(month_groups.keys(), reverse=True):
        html_parts.extend([f'        <section class="month-section" id="{month_anchor(key)}">', f'          <h2 class="month-heading">{escape(key)}</h2>', "        </section>"])
        for post in month_groups[key]:
            shell_class = "detail-shell collapsed" if is_long_post(post) else "detail-shell"
            html_parts.extend(
                [
                    f'        <article class="post {"unavailable" if post["visibility"] == "unavailable" else ""}" id="{post_anchor(post)}">',
                    f'          <h2 class="post-title">{index}. {escape(post["title"])}</h2>',
                    '          <div class="meta">',
                    f'            <span>帖子 ID: {escape(post["id"])}</span>',
                    f'            <span>发布时间: {escape(post["createdAt"] or "未知")}</span>',
                    f'            <span>小组: {escape(post["groupName"] or "未知")}</span>',
                    f'            <span>点赞: {post["likeNum"]}</span>',
                    f'            <span>评论: {post["commentNum"]}</span>',
                    f'            <span>正文来源: {escape(post["contentSource"])}</span>',
                    "          </div>",
                    *( [f'          <div class="archive-status">该帖子已不可见，最后可见于 {escape(post["lastSeenAt"] or "未知")}</div>'] if post["visibility"] == "unavailable" else [] ),
                    f'          <div class="post-summary">{escape(post_summary(post, 120))}</div>',
                    f'          <div class="{shell_class}">',
                    f'            <div class="detail rich">{post["htmlBody"]}</div>',
                ]
            )
            if is_long_post(post):
                html_parts.append('            <button class="toggle-btn" type="button" onclick="togglePost(this)">展开全文</button>')
            html_parts.extend(["          </div>", "        </article>"])
            index += 1

    html_parts.extend(
        [
            "      </section>",
            "    </section>",
            "  </main>",
            '  <div id="lightbox" class="lightbox" aria-hidden="true">',
            '    <button class="lightbox-close" type="button" aria-label="关闭预览" onclick="closeLightbox()">×</button>',
            '    <button id="lightbox-prev" class="lightbox-nav lightbox-prev hidden" type="button" aria-label="上一张图片" onclick="stepLightbox(-1)">‹</button>',
            '    <img id="lightbox-image" class="lightbox-image" src="" alt="">',
            '    <button id="lightbox-next" class="lightbox-nav lightbox-next hidden" type="button" aria-label="下一张图片" onclick="stepLightbox(1)">›</button>',
            '    <div id="lightbox-counter" class="lightbox-counter hidden"></div>',
            "  </div>",
            "  <script>",
            "    function postNative(payload) {",
            "      try {",
            "        if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.reader) {",
            "          window.webkit.messageHandlers.reader.postMessage(payload);",
            "        }",
            "      } catch (_) {}",
            "    }",
            "    const root = document.documentElement;",
            "    const systemAppearance = window.matchMedia('(prefers-color-scheme: dark)');",
            "    const appearanceLabels = { system: '跟随系统', dark: '深色', light: '浅色' };",
            "    let appearanceMode = 'system';",
            "    try { appearanceMode = localStorage.getItem('qieman-appearance') || 'system'; } catch (_) {}",
            "    function applyAppearance() {",
            "      root.dataset.theme = appearanceMode === 'system' ? (systemAppearance.matches ? 'dark' : 'light') : appearanceMode;",
            "      const button = document.getElementById('appearance-toggle');",
            "      if (button) {",
            "        button.textContent = `外观：${appearanceLabels[appearanceMode]}`;",
            "        button.setAttribute('aria-label', `当前外观：${appearanceLabels[appearanceMode]}，点击切换`);",
            "      }",
            "      postNative({ type: 'appearance', mode: appearanceMode });",
            "    }",
            "    window.cycleAppearance = () => {",
            "      appearanceMode = appearanceMode === 'system' ? 'dark' : appearanceMode === 'dark' ? 'light' : 'system';",
            "      try { localStorage.setItem('qieman-appearance', appearanceMode); } catch (_) {}",
            "      applyAppearance();",
            "    };",
            "    window.getAppearance = () => appearanceMode;",
            "    window.setAppearance = (mode) => {",
            "      if (!appearanceLabels[mode]) return;",
            "      appearanceMode = mode;",
            "      try { localStorage.setItem('qieman-appearance', appearanceMode); } catch (_) {}",
            "      applyAppearance();",
            "    };",
            "    window.syncAppearance = applyAppearance;",
            "    systemAppearance.addEventListener('change', () => { if (appearanceMode === 'system') applyAppearance(); });",
            "    applyAppearance();",
            "    function togglePost(button) {",
            "      const shell = button.parentElement;",
            "      const collapsed = shell.classList.toggle('collapsed');",
            "      button.textContent = collapsed ? '展开全文' : '收起全文';",
            "      updateToggleAllButton();",
            "    }",
            "    function toggleMonth(button) {",
            "      button.parentElement.classList.toggle('open');",
            "    }",
            "    const layoutEl = document.querySelector('.layout');",
            "    const toggleAllBtn = document.getElementById('toggle-all-posts');",
            "    function updateToggleAllButton() {",
            "      if (!toggleAllBtn) return;",
            "      const collapsedCount = document.querySelectorAll('.detail-shell.collapsed').length;",
            "      toggleAllBtn.textContent = collapsedCount > 0 ? '展开全部长文' : '收起全部长文';",
            "    }",
            "    window.toggleAllPosts = () => {",
            "      const buttons = Array.from(document.querySelectorAll('.toggle-btn'));",
            "      if (!buttons.length) return;",
            "      const shouldExpand = buttons.some((btn) => btn.parentElement.classList.contains('collapsed'));",
            "      buttons.forEach((btn) => {",
            "        const shell = btn.parentElement;",
            "        shell.classList.toggle('collapsed', !shouldExpand);",
            "        btn.textContent = shouldExpand ? '收起全文' : '展开全文';",
            "        btn.setAttribute('aria-expanded', shouldExpand ? 'true' : 'false');",
            "      });",
            "      updateToggleAllButton();",
            "    };",
            "    updateToggleAllButton();",
            "    try {",
            "      if (layoutEl && localStorage.getItem('qieman-sidebar-hidden') === '1') {",
            "        layoutEl.classList.add('sidebar-hidden');",
            "      }",
            "    } catch (_) {}",
            "    window.toggleSidebar = () => {",
            "      if (!layoutEl) return false;",
            "      const hidden = layoutEl.classList.toggle('sidebar-hidden');",
            "      try { localStorage.setItem('qieman-sidebar-hidden', hidden ? '1' : '0'); } catch (_) {}",
            "      return !hidden;",
            "    };",
            "    window.showUpdateBanner = () => {",
            "      const banner = document.getElementById('update-banner');",
            "      if (banner) banner.classList.add('show');",
            "    };",
            "    window.dismissUpdateBanner = () => {",
            "      const banner = document.getElementById('update-banner');",
            "      if (banner) banner.classList.remove('show');",
            "    };",
            "    window.triggerReload = () => {",
            "      if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.reader) {",
            "        postNative({ type: 'reload' });",
            "      } else {",
            "        window.location.reload();",
            "      }",
            "    };",
            "    const searchInput = document.getElementById('toc-search');",
            "    const searchMeta = document.getElementById('search-meta');",
            "    const searchMetaText = document.getElementById('search-meta-text');",
            "    const backtopSticky = document.getElementById('backtop-sticky');",
            "    const emptyTip = document.getElementById('empty-tip');",
            "    const monthSections = Array.from(document.querySelectorAll('.toc-month'));",
            "    const postLinks = Array.from(document.querySelectorAll('.toc-post-link'));",
            "    const posts = Array.from(document.querySelectorAll('.post'));",
            "    const postById = new Map(posts.map((post) => [post.id, post]));",
            "    const contentMonthSections = Array.from(document.querySelectorAll('.month-section'));",
            "    const searchIndex = new Map();",
            "    posts.forEach((post) => {",
            "      const titleEl = post.querySelector('.post-title');",
            "      const detailEl = post.querySelector('.detail');",
            "      const text = `${titleEl ? titleEl.textContent : ''}\\n${post.id}\\n${detailEl ? detailEl.textContent : ''}`.toLowerCase();",
            "      searchIndex.set(post.id, text);",
            "    });",
            "    const MAX_HIGHLIGHTS = 500;",
            "    let searchHits = [];",
            "    let currentHitIndex = -1;",
            "    let activeSearchQuery = '';",
            "    function clearHighlights() {",
            "      if (!searchHits.length) return;",
            "      const parents = new Set();",
            "      searchHits.forEach((mark) => {",
            "        const parent = mark.parentNode;",
            "        if (!parent) return;",
            "        parent.replaceChild(document.createTextNode(mark.textContent || ''), mark);",
            "        parents.add(parent);",
            "      });",
            "      parents.forEach((parent) => parent.normalize());",
            "      searchHits = [];",
            "      currentHitIndex = -1;",
            "    }",
            "    function highlightInElement(container, keyword) {",
            "      if (!container || !keyword || searchHits.length >= MAX_HIGHLIGHTS) return;",
            "      const walker = document.createTreeWalker(container, NodeFilter.SHOW_TEXT, {",
            "        acceptNode(node) {",
            "          if (!node.nodeValue || !node.nodeValue.trim()) return NodeFilter.FILTER_REJECT;",
            "          const parentTag = node.parentNode && node.parentNode.nodeName;",
            "          if (parentTag === 'SCRIPT' || parentTag === 'STYLE' || parentTag === 'MARK' || parentTag === 'BUTTON') return NodeFilter.FILTER_REJECT;",
            "          return node.nodeValue.toLowerCase().includes(keyword) ? NodeFilter.FILTER_ACCEPT : NodeFilter.FILTER_REJECT;",
            "        }",
            "      });",
            "      const textNodes = [];",
            "      while (walker.nextNode()) textNodes.push(walker.currentNode);",
            "      const len = keyword.length;",
            "      for (const textNode of textNodes) {",
            "        if (searchHits.length >= MAX_HIGHLIGHTS) break;",
            "        const original = textNode.nodeValue;",
            "        const lower = original.toLowerCase();",
            "        let pos = 0;",
            "        let idx = lower.indexOf(keyword, pos);",
            "        if (idx === -1) continue;",
            "        const frag = document.createDocumentFragment();",
            "        while (idx !== -1 && searchHits.length < MAX_HIGHLIGHTS) {",
            "          if (idx > pos) frag.appendChild(document.createTextNode(original.slice(pos, idx)));",
            "          const mark = document.createElement('mark');",
            "          mark.className = 'search-hit';",
            "          mark.textContent = original.slice(idx, idx + len);",
            "          frag.appendChild(mark);",
            "          searchHits.push(mark);",
            "          pos = idx + len;",
            "          idx = lower.indexOf(keyword, pos);",
            "        }",
            "        if (pos < original.length) frag.appendChild(document.createTextNode(original.slice(pos)));",
            "        textNode.parentNode.replaceChild(frag, textNode);",
            "      }",
            "    }",
            "    function updateSearchStatusUI(query, matchedPosts) {",
            "      const trimmed = query.trim();",
            "      if (searchMeta && searchMetaText) {",
            "        if (!trimmed) {",
            "          searchMeta.classList.remove('show');",
            "          searchMetaText.textContent = '';",
            "        } else {",
            "          searchMeta.classList.add('show');",
            "          if (searchHits.length > 0) {",
            "            const current = currentHitIndex >= 0 ? currentHitIndex + 1 : 0;",
            "            const capSuffix = searchHits.length >= MAX_HIGHLIGHTS ? '+' : '';",
            "            searchMetaText.textContent = `${matchedPosts} 篇 · ${current}/${searchHits.length}${capSuffix} 处`;",
            "          } else if (matchedPosts > 0) {",
            "            searchMetaText.textContent = `匹配 ${matchedPosts} 篇`;",
            "          } else {",
            "            searchMetaText.textContent = '无匹配结果';",
            "          }",
            "        }",
            "      }",
            "      postNative({",
            "        type: 'searchStatus',",
            "        query,",
            "        matchedPosts,",
            "        totalHits: searchHits.length,",
            "        currentHit: currentHitIndex >= 0 ? currentHitIndex + 1 : 0",
            "      });",
            "    }",
            "    function focusHit(index, matchedPostsCount) {",
            "      if (!searchHits.length) return false;",
            "      if (currentHitIndex >= 0 && searchHits[currentHitIndex]) {",
            "        searchHits[currentHitIndex].classList.remove('current');",
            "      }",
            "      currentHitIndex = ((index % searchHits.length) + searchHits.length) % searchHits.length;",
            "      const target = searchHits[currentHitIndex];",
            "      const shell = target.closest('.detail-shell.collapsed');",
            "      if (shell) {",
            "        shell.classList.remove('collapsed');",
            "        const btn = shell.querySelector('.toggle-btn');",
            "        if (btn) { btn.textContent = '收起全文'; btn.setAttribute('aria-expanded', 'true'); }",
            "        updateToggleAllButton();",
            "      }",
            "      target.classList.add('current');",
            "      target.scrollIntoView({ behavior: 'smooth', block: 'center' });",
            "      const parentPost = target.closest('.post');",
            "      if (parentPost) setActiveLink(parentPost.id);",
            "      updateSearchStatusUI(activeSearchQuery, matchedPostsCount);",
            "      return true;",
            "    }",
            "    let lastMatchedPostsCount = posts.length;",
            "    function runSearch(rawQuery, options = {}) {",
            "      const query = String(rawQuery ?? '');",
            "      activeSearchQuery = query;",
            "      if (!options.fromInput && searchInput && searchInput.value !== query) {",
            "        searchInput.value = query;",
            "      }",
            "      const keyword = query.trim().toLowerCase();",
            "      clearHighlights();",
            "      let visibleCount = 0;",
            "      const matchedPostIds = new Set();",
            "      monthSections.forEach((month) => {",
            "        let monthVisible = 0;",
            "        month.querySelectorAll('.toc-post-link').forEach((link) => {",
            "          const targetId = link.dataset.target;",
            "          const fullText = searchIndex.get(targetId) || '';",
            "          const matched = !keyword || link.dataset.title.includes(keyword) || link.dataset.id.includes(keyword) || fullText.includes(keyword);",
            "          link.style.display = matched ? 'block' : 'none';",
            "          if (matched) {",
            "            monthVisible += 1;",
            "            matchedPostIds.add(targetId);",
            "          }",
            "        });",
            "        month.style.display = monthVisible ? 'block' : 'none';",
            "        if (keyword && monthVisible) month.classList.add('open');",
            "        visibleCount += monthVisible;",
            "      });",
            "      posts.forEach((post) => {",
            "        const matched = !keyword || matchedPostIds.has(post.id);",
            "        post.style.display = matched ? '' : 'none';",
            "        if (keyword && matched) {",
            "          highlightInElement(post.querySelector('.post-title'), keyword);",
            "          highlightInElement(post.querySelector('.detail'), keyword);",
            "        }",
            "      });",
            "      contentMonthSections.forEach((section) => {",
            "        if (!keyword) { section.style.display = ''; return; }",
            "        let sibling = section.nextElementSibling;",
            "        let hasVisiblePost = false;",
            "        while (sibling && !sibling.classList.contains('month-section')) {",
            "          if (sibling.classList.contains('post') && sibling.style.display !== 'none') {",
            "            hasVisiblePost = true;",
            "            break;",
            "          }",
            "          sibling = sibling.nextElementSibling;",
            "        }",
            "        section.style.display = hasVisiblePost ? '' : 'none';",
            "      });",
            "      lastMatchedPostsCount = visibleCount;",
            "      if (emptyTip) emptyTip.classList.toggle('show', visibleCount === 0);",
            "      if (keyword && searchHits.length > 0) {",
            "        if (options.jump) {",
            "          focusHit(0, visibleCount);",
            "        } else {",
            "          currentHitIndex = 0;",
            "          searchHits[0].classList.add('current');",
            "          updateSearchStatusUI(query, visibleCount);",
            "        }",
            "      } else {",
            "        updateSearchStatusUI(query, visibleCount);",
            "      }",
            "    }",
            "    window.readerSearch = (query, opts) => runSearch(query, opts || {});",
            "    window.readerNextHit = () => {",
            "      if (searchHits.length) return focusHit(currentHitIndex + 1, lastMatchedPostsCount);",
            "      return false;",
            "    };",
            "    window.readerPrevHit = () => {",
            "      if (searchHits.length) return focusHit(currentHitIndex - 1, lastMatchedPostsCount);",
            "      return false;",
            "    };",
            "    window.focusReaderSearch = () => {",
            "      if (!searchInput) return;",
            "      if (layoutEl && layoutEl.classList.contains('sidebar-hidden')) window.toggleSidebar();",
            "      searchInput.focus();",
            "      searchInput.select();",
            "    };",
            "    if (searchInput) {",
            "      searchInput.addEventListener('input', () => {",
            "        runSearch(searchInput.value, { fromInput: true, jump: false });",
            "      });",
            "      searchInput.addEventListener('keydown', (event) => {",
            "        if (event.key === 'Enter') {",
            "          event.preventDefault();",
            "          if (event.shiftKey) window.readerPrevHit(); else window.readerNextHit();",
            "        } else if (event.key === 'Escape') {",
            "          searchInput.value = '';",
            "          runSearch('', { fromInput: true });",
            "        }",
            "      });",
            "    }",
            "    postLinks.forEach((link) => {",
            "      link.addEventListener('click', () => {",
            "        postLinks.forEach((item) => item.classList.remove('active'));",
            "        link.classList.add('active');",
            "        const month = link.closest('.toc-month');",
            "        if (month) month.classList.add('open');",
            "      });",
            "    });",
            "    const linkByTarget = new Map(postLinks.map((link) => [link.dataset.target, link]));",
            "    let currentActivePostId = posts.length ? posts[0].id : '';",
            "    function setActiveLink(id) {",
            "      if (!id) return;",
            "      currentActivePostId = id;",
            "      postLinks.forEach((item) => item.classList.remove('active'));",
            "      const activeLink = linkByTarget.get(id);",
            "      if (!activeLink) return;",
            "      activeLink.classList.add('active');",
            "      const month = activeLink.closest('.toc-month');",
            "      if (month) month.classList.add('open');",
            "    }",
            "    const observer = new IntersectionObserver((entries) => {",
            "      const visible = entries",
            "        .filter((entry) => entry.isIntersecting)",
            "        .sort((a, b) => b.intersectionRatio - a.intersectionRatio);",
            "      if (visible.length) setActiveLink(visible[0].target.id);",
            "    }, { rootMargin: '-12% 0px -55% 0px', threshold: [0.15, 0.35, 0.6] });",
            "    posts.forEach((post) => observer.observe(post));",
            "    const initialHash = decodeURIComponent(window.location.hash || '').replace('#', '');",
            "    if (initialHash) {",
            "      setActiveLink(initialHash);",
            "    } else if (posts.length) {",
            "      setActiveLink(posts[0].id);",
            "    }",
            "    window.getReaderState = () => {",
            "      const y = Math.round(window.scrollY || 0);",
            "      let anchorPostId = currentActivePostId;",
            "      for (const post of posts) {",
            "        if (post.style.display === 'none') continue;",
            "        const rect = post.getBoundingClientRect();",
            "        if (rect.bottom > 80) { anchorPostId = post.id; break; }",
            "      }",
            "      return { scrollY: y, postId: anchorPostId || '' };",
            "    };",
            "    window.restoreReaderState = (state) => {",
            "      if (!state || typeof state !== 'object') return;",
            "      const targetPost = state.postId ? postById.get(state.postId) : null;",
            "      const scrollY = Number(state.scrollY) || 0;",
            "      requestAnimationFrame(() => {",
            "        if (targetPost && scrollY > 120) {",
            "          targetPost.scrollIntoView({ behavior: 'instant', block: 'start' });",
            "          setActiveLink(targetPost.id);",
            "        } else if (scrollY > 0) {",
            "          window.scrollTo({ top: scrollY, behavior: 'instant' });",
            "        }",
            "      });",
            "    };",
            "    let positionReportTimer = null;",
            "    function toggleBacktopSticky() {",
            "      if (backtopSticky) backtopSticky.classList.toggle('show', window.scrollY > 220);",
            "      if (!positionReportTimer) {",
            "        positionReportTimer = setTimeout(() => {",
            "          positionReportTimer = null;",
            "          postNative({ type: 'readingPosition', ...window.getReaderState() });",
            "        }, 400);",
            "      }",
            "    }",
            "    window.addEventListener('scroll', toggleBacktopSticky, { passive: true });",
            "    if (backtopSticky) backtopSticky.classList.toggle('show', window.scrollY > 220);",
            "    const lightbox = document.getElementById('lightbox');",
            "    const lightboxImage = document.getElementById('lightbox-image');",
            "    const lightboxPrev = document.getElementById('lightbox-prev');",
            "    const lightboxNext = document.getElementById('lightbox-next');",
            "    const lightboxCounter = document.getElementById('lightbox-counter');",
            "    const allImages = Array.from(document.querySelectorAll('.post-image, .rich img'));",
            "    allImages.forEach((img) => {",
            "      if (!img.getAttribute('loading')) img.setAttribute('loading', 'lazy');",
            "      if (!img.getAttribute('decoding')) img.setAttribute('decoding', 'async');",
            "    });",
            "    let lightboxGallery = [];",
            "    let lightboxIndex = -1;",
            "    function renderLightboxImage() {",
            "      if (lightboxIndex < 0 || lightboxIndex >= lightboxGallery.length) return;",
            "      const src = lightboxGallery[lightboxIndex];",
            "      lightboxImage.src = src;",
            "      const multi = lightboxGallery.length > 1;",
            "      if (lightboxPrev) lightboxPrev.classList.toggle('hidden', !multi);",
            "      if (lightboxNext) lightboxNext.classList.toggle('hidden', !multi);",
            "      if (lightboxCounter) {",
            "        lightboxCounter.classList.toggle('hidden', !multi);",
            "        lightboxCounter.textContent = multi ? `${lightboxIndex + 1} / ${lightboxGallery.length}` : '';",
            "      }",
            "    }",
            "    function openLightbox(src, gallery = null) {",
            "      if (!src) return;",
            "      lightboxGallery = Array.isArray(gallery) && gallery.length ? gallery : [src];",
            "      lightboxIndex = Math.max(0, lightboxGallery.indexOf(src));",
            "      renderLightboxImage();",
            "      lightbox.classList.add('show');",
            "      lightbox.setAttribute('aria-hidden', 'false');",
            "      document.body.style.overflow = 'hidden';",
            "    }",
            "    function stepLightbox(delta) {",
            "      if (lightboxGallery.length <= 1) return;",
            "      lightboxIndex = (lightboxIndex + delta + lightboxGallery.length) % lightboxGallery.length;",
            "      renderLightboxImage();",
            "    }",
            "    function closeLightbox() {",
            "      lightbox.classList.remove('show');",
            "      lightbox.setAttribute('aria-hidden', 'true');",
            "      lightboxImage.src = '';",
            "      lightboxGallery = [];",
            "      lightboxIndex = -1;",
            "      document.body.style.overflow = '';",
            "    }",
            "    window.stepLightbox = stepLightbox;",
            "    window.closeLightbox = closeLightbox;",
            "    allImages.forEach((img) => {",
            "      img.addEventListener('click', () => {",
            "        const post = img.closest('.post');",
            "        const scoped = post ? Array.from(post.querySelectorAll('.post-image, .rich img')) : allImages;",
            "        const gallery = scoped.map((node) => node.currentSrc || node.src).filter(Boolean);",
            "        openLightbox(img.currentSrc || img.src, gallery);",
            "      });",
            "    });",
            "    lightbox.addEventListener('click', (event) => {",
            "      if (event.target === lightbox) closeLightbox();",
            "    });",
            "    document.addEventListener('keydown', (event) => {",
            "      if (!lightbox.classList.contains('show')) return;",
            "      if (event.key === 'Escape') closeLightbox();",
            "      else if (event.key === 'ArrowLeft') { event.preventDefault(); stepLightbox(-1); }",
            "      else if (event.key === 'ArrowRight') { event.preventDefault(); stepLightbox(1); }",
            "    });",
            "  </script>",
            "</body>",
            "</html>",
        ]
    )
    HTML_OUTPUT_PATH.write_text("\n".join(html_parts), encoding="utf-8")
    print(f"Wrote {len(posts)} posts to {OUTPUT_PATH}")
    print(f"Wrote month index to {INDEX_MD_OUTPUT_PATH}")
    print(f"Wrote styled HTML to {HTML_OUTPUT_PATH}")


if __name__ == "__main__":
    main()
