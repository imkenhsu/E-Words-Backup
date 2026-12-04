// Run: node AndroidApp/test_reader.cjs (uses scripts' existing Playwright install).
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const http = require('node:http');
const { execFileSync } = require('node:child_process');
const { chromium } = require('../scripts/node_modules/playwright');

const root = __dirname;
const generated = path.join(root, 'app/build/generated/readerAssets');
execFileSync('python3', [path.join(root, 'prepare_assets.py'), generated], { stdio: 'inherit' });
const archive = JSON.parse(fs.readFileSync(path.join(generated, 'archive.json')));
const original = fs.readFileSync(path.join(root, '../output/qieman-post-details.html'), 'utf8');
const expectedCount = (original.match(/<article class="post /g) || []).length;
const image = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jCikAAAAASUVORK5CYII=', 'base64');

(async () => {
  const server = http.createServer((req, res) => {
    const name = new URL(req.url, 'http://localhost').pathname.slice(1) || 'index.html';
    if (name === 'archive.json') {
      res.setHeader('Content-Type', 'application/json');
      res.end(JSON.stringify(archive));
      return;
    }
    if (!/^[\w.-]+$/.test(name)) { res.writeHead(404).end(); return; }
    const file = [generated, path.join(root, 'app/src/main/assets')]
      .map(dir => path.join(dir, name)).find(file => fs.existsSync(file));
    if (!file) { res.writeHead(404).end(); return; }
    res.setHeader('Content-Type', ({ '.html': 'text/html', '.js': 'text/javascript', '.css': 'text/css' })[path.extname(file)] || 'application/octet-stream');
    res.end(fs.readFileSync(file));
  });
  await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
  let browser;
  try {
    browser = await chromium.launch({ headless: true });
    const page = await browser.newPage({ viewport: { width: 390, height: 844 }, deviceScaleFactor: 1 });
    const errors = [];
    page.on('pageerror', error => errors.push(error.message));
    await page.route('https://**', route => route.fulfill({ contentType: 'image/png', body: image }));
    await page.goto(`http://127.0.0.1:${server.address().port}/`);
    await page.waitForFunction(() => window.readerReady === true);

    assert.equal(await page.locator('.post').count(), expectedCount);
    assert.equal(await page.locator('.toc-post-link').count(), expectedCount);
    assert.equal(await page.locator('.archive-status').count(), Object.values(archive.posts).filter(record => record.visibility === 'unavailable').length);
    assert.match(await page.locator('.summary').innerText(), new RegExp(String(expectedCount)));
    assert.equal(await page.locator('.sidebar').isVisible(), false);
    assert.equal(await page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth), true);
    fs.mkdirSync(path.join(root, 'build'), { recursive: true });
    await page.screenshot({ path: path.join(root, 'build/reader-mobile.png') });

    // Scheme A timeline bar: year tabs + month sparkbars
    const yearCount = await page.locator('.timeline-year-btn').count();
    assert.ok(yearCount >= 1, 'Expected at least one year tab');
    assert.ok(await page.locator('.timeline-month .tm-bar-fill').count() >= 1, 'Expected proportional month sparkbars');
    if (yearCount > 1) {
      const secondYearBtn = page.locator('.timeline-year-btn').nth(1);
      const secondYear = await secondYearBtn.getAttribute('data-year');
      await secondYearBtn.click();
      assert.equal(await secondYearBtn.evaluate(el => el.classList.contains('active')), true);
      const firstMonthInSecondYear = await page.locator('.timeline-month').first().getAttribute('data-month');
      assert.ok(firstMonthInSecondYear.startsWith(secondYear), 'Switching year should render that year months');
      await page.locator('.timeline-year-btn').first().click();
    }
    assert.equal(await page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth), true);

    // Appearance toggle (system -> dark -> light -> system) and native-managed mode
    await page.locator('#appearance-toggle').click();
    assert.equal(await page.evaluate(() => document.documentElement.dataset.theme), 'dark');
    assert.match(await page.locator('#appearance-toggle').innerText(), /深色/);
    await page.locator('#appearance-toggle').click();
    assert.equal(await page.evaluate(() => document.documentElement.dataset.theme), 'light');
    await page.locator('#appearance-toggle').click();
    assert.match(await page.locator('#appearance-toggle').innerText(), /跟随系统/);
    await page.evaluate(() => window.setAppearance('dark', true));
    assert.equal(await page.locator('#appearance-toggle').isVisible(), false);
    assert.equal(await page.evaluate(() => document.documentElement.dataset.theme), 'dark');
    await page.evaluate(() => window.setAppearance('light', false));
    assert.equal(await page.locator('#appearance-toggle').isVisible(), true);

    // Expand / collapse all long posts
    const initialCollapsed = await page.locator('.detail-shell.collapsed').count();
    assert.ok(initialCollapsed > 0, 'Expected collapsed long posts initially');
    await page.locator('#toggle-all-posts').click();
    assert.equal(await page.locator('.detail-shell.collapsed').count(), 0);
    assert.equal(await page.locator('#toggle-all-posts').innerText(), '收起全部长文');
    await page.locator('#toggle-all-posts').click();
    assert.equal(await page.locator('.detail-shell.collapsed').count(), initialCollapsed);
    assert.equal(await page.locator('#toggle-all-posts').innerText(), '展开全部长文');

    // Directory search by ID + full-text body search + highlights + hit navigation
    await page.evaluate(() => window.toggleDirectory());
    assert.equal(await page.locator('.sidebar').isVisible(), true);
    const firstId = await page.locator('.toc-post-link').first().getAttribute('data-id');
    await page.locator('#toc-search').fill(firstId);
    assert.equal(await page.locator('.toc-post-link:visible').count(), 1);
    await page.locator('#toc-search').fill('no-match-12345');
    assert.equal(await page.locator('#empty-tip').isVisible(), true);
    await page.locator('#toc-search').fill('');

    const firstMonth = page.locator('.toc-month').first();
    await firstMonth.locator('.toc-month-toggle').click();
    assert.equal(await firstMonth.locator('.toc-posts').isVisible(), false);
    await firstMonth.locator('.toc-month-toggle').click();
    const directoryTarget = page.locator('.toc-post-link').nth(45);
    const directoryTargetId = await directoryTarget.getAttribute('data-target');
    await directoryTarget.click();
    assert.equal(await page.locator('.sidebar').isVisible(), false);
    assert.equal(await page.evaluate(() => window.location.hash), `#${directoryTargetId}`);
    await page.waitForFunction(id => {
      const target = document.getElementById(id);
      return Boolean(target && Math.abs(target.getBoundingClientRect().top) < 40);
    }, directoryTargetId);
    assert.equal(await page.evaluate(() => window.handleAndroidBack()), false);
    await page.evaluate(() => window.toggleDirectory());
    assert.equal(await page.evaluate(() => window.handleAndroidBack()), true);
    assert.equal(await page.locator('.sidebar').isVisible(), false);

    // Full-text search highlighting and next/prev hit navigation
    const searchStatus = JSON.parse(await page.evaluate(() => window.readerSearch('红利', { jump: true })));
    assert.ok(searchStatus.matchedPosts > 0, 'Expected full-text search matches');
    assert.ok(searchStatus.totalHits > 1, 'Expected multiple highlighted hits');
    assert.equal(searchStatus.currentHit, 1);
    assert.equal(await page.locator('mark.search-hit.current').count(), 1);
    const nextStatus = JSON.parse(await page.evaluate(() => window.readerNextHit()));
    assert.equal(nextStatus.currentHit, 2);
    const prevStatus = JSON.parse(await page.evaluate(() => window.readerPrevHit()));
    assert.equal(prevStatus.currentHit, 1);
    await page.evaluate(() => window.readerSearch(''));
    assert.equal(await page.locator('mark.search-hit').count(), 0);

    // Month ordering and Scheme A month jump
    const months = await page.locator('.toc-month').evaluateAll(nodes => nodes.map(node => node.dataset.month));
    assert.deepEqual(months, [...months].sort().reverse());
    const monthChip = page.locator('.quick-nav a').nth(2);
    const monthHash = await monthChip.getAttribute('href');
    await monthChip.click();
    assert.match(await page.evaluate(() => window.location.hash), /^#month-/);
    await page.waitForFunction(hash => {
      const target = document.querySelector(hash);
      return Boolean(target && Math.abs(target.getBoundingClientRect().top) < 40);
    }, monthHash);

    // Reading state serialization
    const readerState = JSON.parse(await page.evaluate(() => window.getReaderStateJson()));
    assert.equal(typeof readerState.scrollY, 'number');
    assert.match(readerState.postId, /^post-\d+$/);

    // Single post expand/collapse & single/multi lightbox
    const collapsedPostId = await page.locator('.post:has(.detail-shell.collapsed)').first().getAttribute('id');
    const expand = page.locator(`#${collapsedPostId} .toggle-btn`);
    await expand.click();
    assert.equal(await expand.innerText(), '收起全文');
    await expand.click();
    assert.equal(await expand.innerText(), '展开全文');
    const photo = page.locator('.post-image, .rich img').first();
    await photo.click();
    assert.equal(await page.locator('#lightbox').isVisible(), true);
    assert.equal(await page.evaluate(() => window.handleAndroidBack()), true);
    assert.equal(await page.locator('#lightbox').isVisible(), false);
    assert.equal(await page.evaluate(id => window.scrollToPost(id), firstId), true);
    assert.equal(await page.evaluate(() => window.scrollToPost('not-a-post')), false);

    // New records + update banner + in-place reload + XSS sanitization + multi-image gallery + version count
    archive.posts['999999'] = {
      visibility: 'active',
      contentVersions: [{ observedAt: '2030-01-01T08:00:00', content: {} }, { observedAt: '2030-01-01T09:00:00', content: {} }],
      post: {
        id: 999999, userName: 'ETF拯救世界', createdAt: '2030-01-01T08:00:00',
        title: '新增测试帖子', content: { contents: [], images: ['javascript:alert(1)', 'https://example.com/new.png'] },
        richContent: '<p onclick="window.injected=true">安全正文<strong>粗体</strong></p><script>window.injected=true</script><img src="https://example.com/x.png" onerror="window.injected=true"><img src="javascript:alert(1)"><a href="javascript:window.injected=true">危险链接</a><a href="https://example.com/safe">安全链接</a><iframe src="https://example.com/"></iframe><svg onload="window.injected=true"></svg>'
      }
    };
    archive.posts['999998'] = {
      visibility: 'unavailable',
      post: {
        id: 999998, userName: 'ETF拯救世界', createdAt: '2030-01-01T07:00:00',
        content: { contents: [{ detail: '优先使用纯文本\n\n<script>window.injected=true</script>\n\n' + '长文测试段落。\n'.repeat(20) + '折叠尾部命中关键词XYZ987' }] },
        richContent: '<p>不应该使用富文本</p>'
      }
    };

    // Show update banner and trigger in-place reload via banner button
    await page.evaluate(() => window.showUpdateBanner('新增 2 篇，点击载入最新内容'));
    assert.equal(await page.locator('#update-banner').evaluate(el => el.classList.contains('show')), true);
    await page.locator('#update-banner-reload').click();
    await page.waitForFunction(expected => document.querySelectorAll('.post').length === expected, expectedCount + 2);
    assert.equal(await page.locator('#update-banner').evaluate(el => el.classList.contains('show')), false);

    assert.equal(await page.locator('.post').first().getAttribute('id'), 'post-999999');
    assert.match(await page.locator('#post-999999 .meta').innerText(), /内容版本: 2/);
    assert.match(await page.locator('#post-999999 .detail').innerText(), /安全正文粗体/);
    assert.equal(await page.locator('#post-999999 script, #post-999999 iframe, #post-999999 svg, #post-999999 [onclick], #post-999999 [onerror]').count(), 0);
    assert.equal(await page.locator('#post-999999 a[href^="javascript:"]').count(), 0);
    assert.equal(await page.locator('#post-999999 a[href="https://example.com/safe"][rel="noopener noreferrer"]').count(), 1);
    assert.equal(await page.locator('#post-999999 img').count(), 2);
    assert.match(await page.locator('#post-999998 .detail').innerText(), /<script>window.injected=true<\/script>/);
    assert.doesNotMatch(await page.locator('#post-999998 .detail').innerText(), /不应该使用富文本/);
    assert.equal(await page.evaluate(() => window.injected), undefined);

    // Multi-image gallery prev/next & counter on post-999999
    await page.locator('#post-999999 img').first().click();
    assert.equal(await page.locator('#lightbox').isVisible(), true);
    assert.equal(await page.locator('#lightbox-counter').innerText(), '1 / 2');
    await page.locator('#lightbox-next').click();
    assert.equal(await page.locator('#lightbox-counter').innerText(), '2 / 2');
    await page.locator('#lightbox-prev').click();
    assert.equal(await page.locator('#lightbox-counter').innerText(), '1 / 2');
    await page.locator('#lightbox-close').click();
    assert.equal(await page.locator('#lightbox').isVisible(), false);

    // Searching inside a collapsed long post automatically expands it on jump
    assert.equal(await page.locator('#post-999998 .detail-shell.collapsed').count(), 1);
    const hiddenHit = JSON.parse(await page.evaluate(() => window.readerSearch('XYZ987', { jump: true })));
    assert.equal(hiddenHit.totalHits, 1);
    assert.equal(await page.locator('#post-999998 .detail-shell.collapsed').count(), 0);
    await page.evaluate(() => window.readerSearch(''));

    assert.equal(await page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth), true);
    assert.equal(await page.locator('[onclick]').count(), 0);
    assert.deepEqual(errors, []);
    console.log(`Reader smoke passed: ${expectedCount} archived posts, Scheme A timeline, full-text search & highlights, dark mode, expand-all, multi-image gallery, update banner, in-place reload, and HTML sanitization.`);
  } finally {
    if (browser) await browser.close();
    await new Promise(resolve => server.close(resolve));
  }
})().catch(error => { console.error(error); process.exitCode = 1; });
