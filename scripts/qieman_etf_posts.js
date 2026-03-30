#!/usr/bin/env node

const fs = require('fs');
const path = require('path');
const readline = require('readline');
const { chromium } = require('playwright');

const SPACE_URL =
  'https://qieman.com/content/user-space?spaceUserId=793413&tabKey=content';
const AUTHOR_NAME = 'ETF拯救世界';
const OUTPUT_DIR = path.resolve(process.cwd(), 'output');

function sleep(ms) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

function sanitize(text) {
  return String(text || '')
    .replace(/\r/g, ' ')
    .replace(/\n+/g, '\n')
    .replace(/[ \t]+\n/g, '\n')
    .replace(/\n{3,}/g, '\n\n')
    .trim();
}

function csvCell(value) {
  const text = String(value ?? '');
  return `"${text.replace(/"/g, '""')}"`;
}

async function waitForEnter(prompt) {
  const rl = readline.createInterface({
    input: process.stdin,
    output: process.stdout,
  });

  await new Promise((resolve) => {
    rl.question(prompt, () => {
      rl.close();
      resolve();
    });
  });
}

async function autoScroll(page) {
  let stableRounds = 0;
  let lastHeight = 0;

  while (stableRounds < 4) {
    const currentHeight = await page.evaluate(() => {
      window.scrollTo(0, document.body.scrollHeight);
      return document.body.scrollHeight;
    });

    await sleep(1800);

    if (currentHeight === lastHeight) {
      stableRounds += 1;
    } else {
      stableRounds = 0;
      lastHeight = currentHeight;
    }
  }
}

async function collectItemLinks(page) {
  await page.goto(SPACE_URL, { waitUntil: 'domcontentloaded' });
  await sleep(2500);

  console.log(`Opened user space page: ${SPACE_URL}`);
  console.log('If the page requires login or manual interaction, finish it in the browser.');
  await waitForEnter('Press Enter here after the list is visible...');

  await autoScroll(page);

  const links = await page.evaluate(() => {
    const urlSet = new Set();

    for (const a of document.querySelectorAll('a[href]')) {
      const href = a.href || '';
      if (/https:\/\/content\.qieman\.com\/items\/\d+/.test(href)) {
        urlSet.add(href);
      }
    }

    return Array.from(urlSet).sort((a, b) => {
      const ida = Number(a.match(/(\d+)$/)?.[1] || 0);
      const idb = Number(b.match(/(\d+)$/)?.[1] || 0);
      return ida - idb;
    });
  });

  return links;
}

async function extractPost(page, url) {
  await page.goto(url, { waitUntil: 'domcontentloaded' });
  await sleep(1200);

  const data = await page.evaluate((authorName) => {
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
        ? paragraphs.join('\n')
        : (contentRoot.innerText || '').trim();

    return {
      title,
      author,
      timeText,
      description: byMeta('og:description') || byMeta('description'),
      content,
    };
  }, AUTHOR_NAME);

  return {
    url,
    itemId: url.match(/(\d+)$/)?.[1] || '',
    title: sanitize(data.title),
    author: sanitize(data.author),
    timeText: sanitize(data.timeText),
    description: sanitize(data.description),
    content: sanitize(data.content),
  };
}

async function main() {
  fs.mkdirSync(OUTPUT_DIR, { recursive: true });

  const browser = await chromium.launch({
    headless: false,
  });

  const context = await browser.newContext();
  const listPage = await context.newPage();

  try {
    const links = await collectItemLinks(listPage);

    console.log(`Found ${links.length} candidate item links.`);

    const detailPage = await context.newPage();
    const posts = [];

    for (let i = 0; i < links.length; i += 1) {
      const url = links[i];
      console.log(`[${i + 1}/${links.length}] Scraping ${url}`);
      const post = await extractPost(detailPage, url);
      posts.push(post);
      await sleep(500);
    }

    const filtered = posts.filter((post) => {
      if (post.author === AUTHOR_NAME) return true;
      return (
        post.title.includes(AUTHOR_NAME) ||
        post.description.includes(AUTHOR_NAME) ||
        post.content.includes(AUTHOR_NAME)
      );
    });

    const jsonPath = path.join(OUTPUT_DIR, 'qieman-etf-posts.json');
    const csvPath = path.join(OUTPUT_DIR, 'qieman-etf-posts.csv');

    fs.writeFileSync(jsonPath, JSON.stringify(filtered, null, 2), 'utf8');

    const csv = [
      ['itemId', 'title', 'author', 'timeText', 'url', 'description', 'content']
        .map(csvCell)
        .join(','),
      ...filtered.map((post) =>
        [
          post.itemId,
          post.title,
          post.author,
          post.timeText,
          post.url,
          post.description,
          post.content,
        ]
          .map(csvCell)
          .join(',')
      ),
    ].join('\n');

    fs.writeFileSync(csvPath, csv, 'utf8');

    console.log(`Saved ${filtered.length} filtered posts.`);
    console.log(`JSON: ${jsonPath}`);
    console.log(`CSV:  ${csvPath}`);
  } finally {
    await browser.close();
  }
}

main().catch((error) => {
  console.error(error);
  process.exit(1);
});
