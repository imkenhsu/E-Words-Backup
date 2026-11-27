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
    assert.equal(await page.evaluate(id => {
      const target = document.getElementById(id);
      return Boolean(target && Math.abs(target.getBoundingClientRect().top) < 40);
    }, directoryTargetId), true);
    assert.equal(await page.evaluate(() => window.handleAndroidBack()), false);
    await page.evaluate(() => window.toggleDirectory());
    assert.equal(await page.evaluate(() => window.handleAndroidBack()), true);
    assert.equal(await page.locator('.sidebar').isVisible(), false);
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
    assert.equal(await page.evaluate(hash => {
      const target = document.querySelector(hash);
      return Boolean(target && Math.abs(target.getBoundingClientRect().top) < 40);
    }, monthHash), true);

    const expand = page.locator('.toggle-btn').first();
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

    archive.posts['999999'] = { visibility: 'active', post: {
      id: 999999, userName: 'ETF拯救世界', createdAt: '2030-01-01T08:00:00',
      title: '新增测试帖子', content: { contents: [], images: ['javascript:alert(1)', 'https://example.com/new.png'] },
      richContent: '<p onclick="window.injected=true">安全正文<strong>粗体</strong></p><script>window.injected=true</script><img src="https://example.com/x.png" onerror="window.injected=true"><img src="javascript:alert(1)"><a href="javascript:window.injected=true">危险链接</a><iframe src="https://example.com/"></iframe><svg onload="window.injected=true"></svg>'
    } };
    archive.posts['999998'] = { visibility: 'unavailable', post: {
      id: 999998, userName: 'ETF拯救世界', createdAt: '2030-01-01T07:00:00',
      content: { contents: [{ detail: '优先使用纯文本\n\n<script>window.injected=true</script>' }] },
      richContent: '<p>不应该使用富文本</p>'
    } };
    await page.reload();
    await page.waitForFunction(() => window.readerReady === true);
    assert.equal(await page.locator('.post').count(), expectedCount + 2);
    assert.equal(await page.locator('.post').first().getAttribute('id'), 'post-999999');
    assert.match(await page.locator('#post-999999 .detail').innerText(), /安全正文粗体/);
    assert.equal(await page.locator('#post-999999 script, #post-999999 iframe, #post-999999 svg, #post-999999 a, #post-999999 [onclick], #post-999999 [onerror]').count(), 0);
    assert.equal(await page.locator('#post-999999 img').count(), 2);
    assert.match(await page.locator('#post-999998 .detail').innerText(), /<script>window.injected=true<\/script>/);
    assert.doesNotMatch(await page.locator('#post-999998 .detail').innerText(), /不应该使用富文本/);
    assert.equal(await page.evaluate(() => window.injected), undefined);
    assert.equal(await page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth), true);
    assert.equal(await page.locator('[onclick]').count(), 0);
    assert.deepEqual(errors, []);
    console.log(`Reader smoke passed: ${expectedCount} archived posts, navigation, search, expansion, lightbox, mobile layout, new records and HTML sanitization.`);
  } finally {
    if (browser) await browser.close();
    await new Promise(resolve => server.close(resolve));
  }
})().catch(error => { console.error(error); process.exitCode = 1; });
