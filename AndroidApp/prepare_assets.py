#!/usr/bin/env python3
"""Package the shared base stylesheet, dynamic HTML shell, and append-only archive."""
import json
import re
import shutil
import sys
from pathlib import Path


ROOT = Path(__file__).resolve().parent
OUTPUT = ROOT.parent / "output"
TARGET = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "app/build/generated/readerAssets"

html = (OUTPUT / "qieman-post-details.html").read_text(encoding="utf-8")
styles = re.findall(r"<style>\s*([\s\S]*?)\s*</style>", html)
if len(styles) != 1:
    raise SystemExit(f"Expected one <style> block in {OUTPUT / 'qieman-post-details.html'}, got {len(styles)}.")
archive = json.loads((OUTPUT / "qieman-post-archive.json").read_text(encoding="utf-8"))
if not isinstance(archive.get("posts"), dict):
    raise SystemExit("Invalid archive: posts must be an object.")

TARGET.mkdir(parents=True, exist_ok=True)
stale_base_js = TARGET / "reader-base.js"
if stale_base_js.exists():
    stale_base_js.unlink()

(TARGET / "reader-base.css").write_text(styles[0] + "\n", encoding="utf-8")
shutil.copyfile(OUTPUT / "qieman-post-archive.json", TARGET / "archive.json")
(TARGET / "index.html").write_text("""<!doctype html>
<html lang="zh-CN">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'self'; style-src 'self'; img-src https: data:; connect-src 'self'; object-src 'none'; base-uri 'none'; form-action 'none'">
  <meta name="referrer" content="no-referrer">
  <title>ETF拯救世界 发言整理</title>
  <link rel="stylesheet" href="reader-base.css">
  <link rel="stylesheet" href="mobile.css">
  <script src="reader.js" defer></script>
</head>
<body>
  <div id="update-banner" class="update-banner" role="status" aria-live="polite">
    <span id="update-banner-text">检测到最新发言已更新</span>
    <button id="update-banner-reload" class="update-banner-btn" type="button">立即载入</button>
    <button id="update-banner-dismiss" class="update-banner-dismiss" type="button" aria-label="忽略提示">×</button>
  </div>
  <a id="backtop-sticky" class="chip backtop-sticky" href="#top">回到顶部</a>
  <main class="page" id="top">
    <section class="hero">
      <h1>ETF拯救世界 发言整理</h1>
      <div class="summary" role="status">正在读取本地归档…</div>
      <div class="hero-actions">
        <button id="appearance-toggle" class="appearance-toggle" type="button">外观：跟随系统</button>
        <button id="toggle-all-posts" class="appearance-toggle" type="button">展开全部长文</button>
      </div>
      <nav class="quick-nav timeline-bar" aria-label="按年月阅读"></nav>
    </section>
    <section class="layout">
      <aside class="sidebar" id="directory" aria-label="目录导航">
        <div class="sidebar-head">
          <h2 class="sidebar-title">目录导航</h2>
          <span class="sidebar-note"></span>
          <button id="directory-close" type="button" aria-label="关闭目录">×</button>
        </div>
        <label class="search-label" for="toc-search">全文搜索标题、正文或帖子 ID</label>
        <input id="toc-search" class="search" type="search" placeholder="全文搜索标题、正文或帖子 ID">
        <div id="search-meta" class="search-meta">
          <span id="search-meta-text"></span>
          <span class="search-meta-actions">
            <button id="search-prev-btn" class="search-nav-btn" type="button" aria-label="上一个匹配">↑</button>
            <button id="search-next-btn" class="search-nav-btn" type="button" aria-label="下一个匹配">↓</button>
          </span>
        </div>
        <div id="empty-tip" class="empty-tip" role="status">没有匹配结果，换个关键词试试。</div>
        <div id="toc-months"></div>
      </aside>
      <section class="content" aria-label="发言正文"></section>
    </section>
  </main>
  <div id="lightbox" class="lightbox" role="dialog" aria-modal="true" aria-label="图片预览" aria-hidden="true">
    <button id="lightbox-close" class="lightbox-close" type="button" aria-label="关闭预览">×</button>
    <button id="lightbox-prev" class="lightbox-nav lightbox-prev hidden" type="button" aria-label="上一张图片">‹</button>
    <img id="lightbox-image" class="lightbox-image" alt="帖子图片预览">
    <button id="lightbox-next" class="lightbox-nav lightbox-next hidden" type="button" aria-label="下一张图片">›</button>
    <div id="lightbox-counter" class="lightbox-counter hidden"></div>
  </div>
</body>
</html>
""", encoding="utf-8")
print(f"Reader assets: {len(archive['posts'])} archived records → {TARGET}")
