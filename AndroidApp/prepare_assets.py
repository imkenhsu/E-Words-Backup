#!/usr/bin/env python3
"""Package the existing reader's styling/behavior and the append-only archive."""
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
scripts = re.findall(r"<script>\s*([\s\S]*?)\s*</script>", html)
if len(styles) != 1 or len(scripts) != 1:
    raise SystemExit("Expected one style and script block in the existing reader.")
archive = json.loads((OUTPUT / "qieman-post-archive.json").read_text(encoding="utf-8"))
if not isinstance(archive.get("posts"), dict):
    raise SystemExit("Invalid archive: posts must be an object.")

TARGET.mkdir(parents=True, exist_ok=True)
(TARGET / "reader-base.css").write_text(styles[0] + "\n", encoding="utf-8")
# Keep the original reader as the single source for search, lightbox and toggles.
hooks = """
    document.querySelectorAll('.toggle-btn').forEach(button => {
      button.addEventListener('click', () => {
        togglePost(button);
        button.setAttribute('aria-expanded', !button.parentElement.classList.contains('collapsed'));
      });
    });
    document.querySelectorAll('.toc-month-toggle').forEach(button => {
      button.addEventListener('click', () => {
        toggleMonth(button);
        button.setAttribute('aria-expanded', button.parentElement.classList.contains('open'));
      });
    });
    document.querySelector('.lightbox-close').addEventListener('click', closeLightbox);
"""
(TARGET / "reader-base.js").write_text(
    "function initializeReader() {\n" + scripts[0] + hooks + "}\n", encoding="utf-8"
)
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
  <script src="reader-base.js" defer></script>
  <script src="reader.js" defer></script>
</head>
<body>
  <a id="backtop-sticky" class="chip backtop-sticky" href="#top">回到顶部</a>
  <main class="page" id="top">
    <section class="hero">
      <h1>ETF拯救世界 发言整理</h1>
      <div class="summary" role="status">正在读取本地归档…</div>
      <nav class="quick-nav" aria-label="按月份阅读"></nav>
    </section>
    <section class="layout">
      <aside class="sidebar" id="directory" aria-label="目录导航">
        <div class="sidebar-head">
          <h2 class="sidebar-title">目录导航</h2>
          <span class="sidebar-note"></span>
          <button id="directory-close" type="button" aria-label="关闭目录">×</button>
        </div>
        <label class="search-label" for="toc-search">搜索标题或帖子 ID</label>
        <input id="toc-search" class="search" type="search" placeholder="搜索标题或帖子 ID">
        <div id="empty-tip" class="empty-tip" role="status">没有匹配结果，换个关键词试试。</div>
        <div id="toc-months"></div>
      </aside>
      <section class="content" aria-label="发言正文"></section>
    </section>
  </main>
  <div id="lightbox" class="lightbox" role="dialog" aria-modal="true" aria-label="图片预览" aria-hidden="true">
    <button class="lightbox-close" type="button" aria-label="关闭预览">×</button>
    <img id="lightbox-image" class="lightbox-image" alt="帖子图片预览">
  </div>
</body>
</html>
""", encoding="utf-8")
print(f"Reader assets: {len(archive['posts'])} archived records → {TARGET}")
