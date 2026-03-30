#!/usr/bin/env python3

import asyncio
import csv
import json
import re
from pathlib import Path

from playwright.async_api import async_playwright


SPACE_URL = "https://qieman.com/content/user-space?spaceUserId=793413&tabKey=content"
AUTHOR_NAME = "ETF拯救世界"
OUTPUT_DIR = Path.cwd() / "output"


def sanitize(text: str) -> str:
    text = str(text or "").replace("\r", " ")
    text = re.sub(r"\n+", "\n", text)
    text = re.sub(r"[ \t]+\n", "\n", text)
    text = re.sub(r"\n{3,}", "\n\n", text)
    return text.strip()


async def auto_scroll(page) -> None:
    stable_rounds = 0
    last_height = 0

    while stable_rounds < 4:
        current_height = await page.evaluate(
            """
            () => {
              window.scrollTo(0, document.body.scrollHeight);
              return document.body.scrollHeight;
            }
            """
        )
        await page.wait_for_timeout(1800)

        if current_height == last_height:
            stable_rounds += 1
        else:
            stable_rounds = 0
            last_height = current_height


async def collect_item_links(page) -> list[str]:
    await page.goto(SPACE_URL, wait_until="domcontentloaded")
    await page.wait_for_timeout(2500)

    print(f"Opened user space page: {SPACE_URL}")
    print("If the page requires login or manual interaction, finish it in the browser.")
    input("Press Enter here after the list is visible...")

    await auto_scroll(page)

    links = await page.evaluate(
        """
        () => {
          const items = new Set();
          for (const a of document.querySelectorAll('a[href]')) {
            const href = a.href || '';
            if (/https:\\/\\/content\\.qieman\\.com\\/items\\/\\d+/.test(href)) {
              items.add(href);
            }
          }
          return Array.from(items).sort((a, b) => {
            const ida = Number(a.match(/(\\d+)$/)?.[1] || 0);
            const idb = Number(b.match(/(\\d+)$/)?.[1] || 0);
            return ida - idb;
          });
        }
        """
    )

    return links


async def extract_post(page, url: str) -> dict:
    await page.goto(url, wait_until="domcontentloaded")
    await page.wait_for_timeout(1200)

    data = await page.evaluate(
        """
        (authorName) => {
          const byMeta = (name) =>
            document.querySelector(`meta[property="${name}"]`)?.content ||
            document.querySelector(`meta[name="${name}"]`)?.content ||
            '';

          const firstText = (selectors) => {
            for (const selector of selectors) {
              const el = document.querySelector(selector);
              const text = el?.textContent?.trim();
              if (text) return text;
            }
            return '';
          };

          const title =
            firstText(['h1', '[class*="title"]']) ||
            byMeta('og:title') ||
            document.title;

          const timeText = firstText(['time', '[class*="time"]', '[class*="date"]']);
          const author =
            firstText(['[class*="author"]', '[class*="user"]']) ||
            (document.body.innerText.includes(authorName) ? authorName : '');

          const contentRoot =
            document.querySelector('article') ||
            document.querySelector('[class*="content"]') ||
            document.querySelector('main') ||
            document.body;

          const paragraphs = Array.from(contentRoot.querySelectorAll('p'))
            .map((p) => p.textContent?.trim() || '')
            .filter(Boolean);

          const content =
            paragraphs.length > 0
              ? paragraphs.join('\\n')
              : (contentRoot.innerText || '').trim();

          return {
            title,
            author,
            timeText,
            description: byMeta('og:description') || byMeta('description'),
            content,
          };
        }
        """,
        AUTHOR_NAME,
    )

    return {
        "url": url,
        "itemId": re.search(r"(\\d+)$", url).group(1) if re.search(r"(\\d+)$", url) else "",
        "title": sanitize(data.get("title", "")),
        "author": sanitize(data.get("author", "")),
        "timeText": sanitize(data.get("timeText", "")),
        "description": sanitize(data.get("description", "")),
        "content": sanitize(data.get("content", "")),
    }


async def main() -> None:
    OUTPUT_DIR.mkdir(parents=True, exist_ok=True)

    async with async_playwright() as pw:
        browser = await pw.chromium.launch(headless=False)
        context = await browser.new_context()
        list_page = await context.new_page()

        try:
          links = await collect_item_links(list_page)
          print(f"Found {len(links)} candidate item links.")

          detail_page = await context.new_page()
          posts = []

          for index, url in enumerate(links, start=1):
              print(f"[{index}/{len(links)}] Scraping {url}")
              posts.append(await extract_post(detail_page, url))
              await detail_page.wait_for_timeout(500)

          filtered = []
          for post in posts:
              if post["author"] == AUTHOR_NAME:
                  filtered.append(post)
                  continue

              haystack = "\n".join(
                  [post["title"], post["description"], post["content"]]
              )
              if AUTHOR_NAME in haystack:
                  filtered.append(post)

          json_path = OUTPUT_DIR / "qieman-etf-posts.json"
          csv_path = OUTPUT_DIR / "qieman-etf-posts.csv"

          json_path.write_text(
              json.dumps(filtered, ensure_ascii=False, indent=2),
              encoding="utf-8",
          )

          with csv_path.open("w", encoding="utf-8-sig", newline="") as handle:
              writer = csv.DictWriter(
                  handle,
                  fieldnames=[
                      "itemId",
                      "title",
                      "author",
                      "timeText",
                      "url",
                      "description",
                      "content",
                  ],
              )
              writer.writeheader()
              writer.writerows(filtered)

          print(f"Saved {len(filtered)} filtered posts.")
          print(f"JSON: {json_path}")
          print(f"CSV:  {csv_path}")
        finally:
            await browser.close()


if __name__ == "__main__":
    asyncio.run(main())
