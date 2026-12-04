/* Android dynamic reader (V1.2): untrusted archive JSON enters page only via sanitized DOM. */
(() => {
  'use strict';

  window.readerReady = false;

  // MARK: - Appearance
  const root = document.documentElement;
  const systemAppearance = window.matchMedia('(prefers-color-scheme: dark)');
  const appearanceLabels = { system: '跟随系统', dark: '深色', light: '浅色' };
  let appearanceMode = 'system';
  try {
    const saved = localStorage.getItem('qieman-appearance');
    if (saved && appearanceLabels[saved]) appearanceMode = saved;
  } catch (_) {}

  function applyAppearance() {
    root.dataset.theme = appearanceMode === 'system'
      ? (systemAppearance.matches ? 'dark' : 'light')
      : appearanceMode;
    const btn = document.getElementById('appearance-toggle');
    if (btn) {
      btn.textContent = `外观：${appearanceLabels[appearanceMode]}`;
      btn.setAttribute('aria-label', `当前外观：${appearanceLabels[appearanceMode]}，点击切换`);
    }
  }

  window.cycleAppearance = () => {
    appearanceMode = appearanceMode === 'system' ? 'dark' : appearanceMode === 'dark' ? 'light' : 'system';
    try { localStorage.setItem('qieman-appearance', appearanceMode); } catch (_) {}
    applyAppearance();
    return appearanceMode;
  };
  window.getAppearance = () => appearanceMode;
  window.setAppearance = (mode, nativeManaged) => {
    if (nativeManaged !== undefined) {
      root.classList.toggle('native-managed-theme', Boolean(nativeManaged));
    }
    if (appearanceLabels[mode]) {
      appearanceMode = mode;
      try { localStorage.setItem('qieman-appearance', appearanceMode); } catch (_) {}
    }
    applyAppearance();
    return appearanceMode;
  };
  if (typeof systemAppearance.addEventListener === 'function') {
    systemAppearance.addEventListener('change', () => { if (appearanceMode === 'system') applyAppearance(); });
  }
  applyAppearance();

  // MARK: - Sanitized DOM Builders
  const cleanText = (value) => String(value ?? '').replace(/\r/g, '').replace(/\n{3,}/g, '\n\n').trim();
  const formatTime = (value) => cleanText(value).replace('T', ' ').replace(/\.\d+$/, '') || '未知';
  const createEl = (tag, className, textValue) => {
    const node = document.createElement(tag);
    if (className) node.className = className;
    if (textValue !== undefined) node.textContent = textValue;
    return node;
  };

  const safeImage = (src, alt = '帖子图片，点击放大') => {
    try {
      const url = new URL(cleanText(src));
      if (url.protocol !== 'https:' || url.username || url.password) return null;
      const img = createEl('img', 'post-image');
      img.src = url.href;
      img.alt = cleanText(alt) || '帖子图片，点击放大';
      img.loading = 'lazy';
      img.decoding = 'async';
      img.referrerPolicy = 'no-referrer';
      img.tabIndex = 0;
      img.setAttribute('role', 'button');
      return img;
    } catch {
      return null;
    }
  };

  const allowedTags = new Set([
    'P', 'DIV', 'SPAN', 'BR', 'STRONG', 'B', 'EM', 'I', 'U', 'S',
    'BLOCKQUOTE', 'UL', 'OL', 'LI', 'TABLE', 'THEAD', 'TBODY',
    'TR', 'TD', 'TH', 'H1', 'H2', 'H3', 'H4', 'HR', 'PRE', 'CODE', 'SUB', 'SUP'
  ]);
  const blockedTags = new Set([
    'SCRIPT', 'STYLE', 'SVG', 'MATH', 'IFRAME', 'OBJECT', 'EMBED',
    'LINK', 'META', 'BASE', 'FORM', 'INPUT', 'BUTTON', 'TEXTAREA', 'SELECT', 'VIDEO', 'AUDIO'
  ]);

  function sanitizedRich(source) {
    const template = document.createElement('template');
    template.innerHTML = source;
    function copy(node, parent) {
      if (node.nodeType === Node.TEXT_NODE) {
        parent.append(document.createTextNode(node.data));
        return;
      }
      if (node.nodeType !== Node.ELEMENT_NODE || blockedTags.has(node.tagName)) return;
      if (node.tagName === 'IMG') {
        const img = safeImage(node.getAttribute('src'), node.getAttribute('alt'));
        if (img) parent.append(img);
        return;
      }
      if (node.tagName === 'A') {
        const href = cleanText(node.getAttribute('href'));
        try {
          const url = new URL(href);
          if ((url.protocol === 'https:' || url.protocol === 'http:') && !url.username && !url.password) {
            const link = createEl('a');
            link.href = url.href;
            link.rel = 'noopener noreferrer';
            for (const child of node.childNodes) copy(child, link);
            parent.append(link);
            return;
          }
        } catch (_) {}
      }
      const target = allowedTags.has(node.tagName) ? createEl(node.tagName) : parent;
      if (target !== parent) parent.append(target);
      for (const child of node.childNodes) copy(child, target);
    }
    const fragment = document.createDocumentFragment();
    for (const node of template.content.childNodes) copy(node, fragment);
    return fragment;
  }

  function plainTextOf(node) {
    if (node.nodeType === Node.TEXT_NODE) return node.data;
    if (node.nodeName === 'BR') return '\n';
    const value = Array.from(node.childNodes, plainTextOf).join('');
    return value + (/^(P|DIV|LI|TR|H[1-4])$/.test(node.nodeName) ? '\n\n' : '');
  }

  function postFromRecord(record) {
    const post = record && record.post;
    if (!post || cleanText(post.userName) !== 'ETF拯救世界' || !/^\d+$/.test(cleanText(post.id))) return null;
    const content = post.content || {};
    const detail = Array.isArray(content.contents)
      ? content.contents.map((item) => cleanText(item && item.detail)).filter(Boolean).join('\n\n')
      : '';
    const body = createEl('div', detail ? 'detail' : 'detail rich');
    if (detail) {
      for (const paragraph of detail.split('\n\n').filter(Boolean)) {
        const p = createEl('p', 'detail-paragraph');
        paragraph.split('\n').forEach((line, idx) => {
          if (idx) p.append(createEl('br'));
          p.append(document.createTextNode(line));
        });
        body.append(p);
      }
    } else if (cleanText(post.richContent)) {
      body.append(sanitizedRich(cleanText(post.richContent)));
    }
    const bodyText = detail || cleanText(plainTextOf(body));
    const images = createEl('div', 'post-images');
    const seen = new Set(Array.from(body.querySelectorAll('img'), (img) => img.src));
    for (const image of Array.isArray(content.images) ? content.images : []) {
      const src = typeof image === 'string'
        ? image
        : image && [image.url, image.imageUrl, image.src, image.originUrl].map(cleanText).find(Boolean);
      const img = safeImage(src);
      if (img && !seen.has(img.src)) {
        seen.add(img.src);
        images.append(img);
      }
    }
    if (images.childElementCount) body.append(images);
    if (!bodyText && !body.querySelector('img')) return null;

    const firstLine = bodyText.split('\n')[0] || `帖子 ${post.id}`;
    const rawTitle = cleanText(post.title) || cleanText(content.title);
    const title = rawTitle || (firstLine.length > 40 ? firstLine.slice(0, 40) + '...' : firstLine);
    return {
      post,
      record,
      body,
      bodyText,
      id: cleanText(post.id),
      title,
      createdAt: cleanText(post.createdAt).replace('T', ' ').replace(/\.\d+$/, ''),
      source: detail ? 'detail' : 'richContent'
    };
  }

  // MARK: - Elements & Reader State
  const sidebar = document.getElementById('directory');
  const toggleAllBtn = document.getElementById('toggle-all-posts');
  const searchInput = document.getElementById('toc-search');
  const searchMeta = document.getElementById('search-meta');
  const searchMetaText = document.getElementById('search-meta-text');
  const backtopSticky = document.getElementById('backtop-sticky');
  const emptyTip = document.getElementById('empty-tip');
  const lightbox = document.getElementById('lightbox');
  const lightboxImage = document.getElementById('lightbox-image');
  const lightboxPrev = document.getElementById('lightbox-prev');
  const lightboxNext = document.getElementById('lightbox-next');
  const lightboxCounter = document.getElementById('lightbox-counter');

  let monthSections = [];
  let postLinks = [];
  let posts = [];
  let postById = new Map();
  let linkByTarget = new Map();
  let postMonthById = new Map();
  let contentMonthSections = [];
  let searchIndex = new Map();
  let allImages = [];
  let observer = null;
  let currentActivePostId = '';
  let lastMatchedPostsCount = 0;
  let timelineYearGroups = new Map();
  let timelineActiveYear = '';
  let timelineActiveMonth = '';
  let timelineMaxMonthCount = 1;
  let timelineYearsContainer = null;
  let timelineMonthsContainer = null;
  let returnFocus = null;

  const MAX_HIGHLIGHTS = 500;
  let searchHits = [];
  let currentHitIndex = -1;
  let activeSearchQuery = '';

  let lightboxGallery = [];
  let lightboxIndex = -1;
  let touchStartX = 0;
  let touchStartY = 0;

  // MARK: - Long Post & Month Toggles
  function updateToggleAllButton() {
    if (!toggleAllBtn) return;
    const collapsedCount = document.querySelectorAll('.detail-shell.collapsed').length;
    toggleAllBtn.textContent = collapsedCount > 0 ? '展开全部长文' : '收起全部长文';
  }

  function togglePost(button) {
    const shell = button.parentElement;
    const collapsed = shell.classList.toggle('collapsed');
    button.textContent = collapsed ? '展开全文' : '收起全文';
    button.setAttribute('aria-expanded', collapsed ? 'false' : 'true');
    updateToggleAllButton();
  }

  function toggleMonth(button) {
    const open = button.parentElement.classList.toggle('open');
    button.setAttribute('aria-expanded', open ? 'true' : 'false');
  }

  window.toggleAllPosts = () => {
    const buttons = Array.from(document.querySelectorAll('.toggle-btn'));
    if (!buttons.length) return false;
    const shouldExpand = buttons.some((btn) => btn.parentElement.classList.contains('collapsed'));
    buttons.forEach((btn) => {
      btn.parentElement.classList.toggle('collapsed', !shouldExpand);
      btn.textContent = shouldExpand ? '收起全文' : '展开全文';
      btn.setAttribute('aria-expanded', shouldExpand ? 'true' : 'false');
    });
    updateToggleAllButton();
    return shouldExpand;
  };

  // MARK: - Directory Overlay & Update Banner
  window.toggleDirectory = () => {
    const open = document.body.classList.toggle('directory-open');
    if (open) {
      returnFocus = document.activeElement;
      sidebar.setAttribute('role', 'dialog');
      sidebar.setAttribute('aria-modal', 'true');
      searchInput?.focus();
    } else {
      sidebar.removeAttribute('role');
      sidebar.removeAttribute('aria-modal');
      returnFocus?.focus?.({ preventScroll: true });
    }
    return open;
  };

  window.showUpdateBanner = (text) => {
    const banner = document.getElementById('update-banner');
    const label = document.getElementById('update-banner-text');
    if (label && text) label.textContent = text;
    if (banner) banner.classList.add('show');
  };

  window.dismissUpdateBanner = () => {
    const banner = document.getElementById('update-banner');
    if (banner) banner.classList.remove('show');
  };

  // MARK: - Timeline Bar (Scheme A)
  function renderTimelineMonths(year) {
    if (!timelineMonthsContainer) return;
    timelineActiveYear = year;
    if (timelineYearsContainer) {
      timelineYearsContainer.querySelectorAll('.timeline-year-btn').forEach((btn) => {
        const isCurrent = btn.dataset.year === year;
        btn.classList.toggle('active', isCurrent);
        btn.setAttribute('aria-selected', isCurrent ? 'true' : 'false');
        btn.setAttribute('aria-pressed', isCurrent ? 'true' : 'false');
      });
    }
    timelineMonthsContainer.textContent = '';
    const entries = timelineYearGroups.get(year) || [];
    const frag = document.createDocumentFragment();
    for (const entry of entries) {
      const link = createEl('a', 'timeline-month' + (entry.month === timelineActiveMonth ? ' active' : ''));
      link.href = '#' + entry.anchor;
      link.dataset.month = entry.month;
      link.title = `${entry.month} · ${entry.count} 篇发言`;

      const head = createEl('span', 'tm-head');
      head.append(createEl('span', 'tm-label', entry.shortLabel), createEl('span', 'tm-count', String(entry.count)));

      const bar = createEl('span', 'tm-bar');
      const bucket = Math.max(1, Math.min(10, Math.round((entry.count / timelineMaxMonthCount) * 10)));
      bar.append(createEl('span', `tm-bar-fill tm-w-${bucket}`));

      link.append(head, bar);
      link.addEventListener('click', (event) => {
        event.preventDefault();
        const section = document.getElementById(entry.anchor);
        if (section && section.style.display === 'none' && activeSearchQuery.trim()) {
          runSearch('');
        }
        syncTimelineActiveMonth(entry.month);
        scrollToHash(entry.anchor, true);
      });
      frag.append(link);
    }
    timelineMonthsContainer.append(frag);
  }

  function syncTimelineActiveMonth(monthKey) {
    if (!monthKey || !timelineMonthsContainer) return;
    timelineActiveMonth = monthKey;
    const year = /^\d{4}-/.test(monthKey) ? monthKey.slice(0, 4) : '其他';
    if (year !== timelineActiveYear && timelineYearGroups.has(year)) {
      renderTimelineMonths(year);
      return;
    }
    timelineMonthsContainer.querySelectorAll('.timeline-month').forEach((el) => {
      el.classList.toggle('active', el.dataset.month === monthKey);
    });
  }

  function setActiveLink(id) {
    if (!id) return;
    currentActivePostId = id;
    postLinks.forEach((item) => item.classList.remove('active'));
    const activeLink = linkByTarget.get(id);
    if (activeLink) {
      activeLink.classList.add('active');
      const month = activeLink.closest('.toc-month');
      if (month) {
        month.classList.add('open');
        const toggle = month.querySelector('.toc-month-toggle');
        if (toggle) toggle.setAttribute('aria-expanded', 'true');
      }
    }
    const postMonth = postMonthById.get(id);
    if (postMonth) syncTimelineActiveMonth(postMonth);
  }

  // MARK: - Full-Text Search & Highlights
  function clearHighlights() {
    if (!searchHits.length) return;
    const parents = new Set();
    searchHits.forEach((mark) => {
      const parent = mark.parentNode;
      if (!parent) return;
      parent.replaceChild(document.createTextNode(mark.textContent || ''), mark);
      parents.add(parent);
    });
    parents.forEach((parent) => parent.normalize());
    searchHits = [];
    currentHitIndex = -1;
  }

  function highlightInElement(container, keyword) {
    if (!container || !keyword || searchHits.length >= MAX_HIGHLIGHTS) return;
    const walker = document.createTreeWalker(container, NodeFilter.SHOW_TEXT, {
      acceptNode(node) {
        if (!node.nodeValue || !node.nodeValue.trim()) return NodeFilter.FILTER_REJECT;
        const parentTag = node.parentNode && node.parentNode.nodeName;
        if (parentTag === 'SCRIPT' || parentTag === 'STYLE' || parentTag === 'MARK' || parentTag === 'BUTTON') {
          return NodeFilter.FILTER_REJECT;
        }
        return node.nodeValue.toLowerCase().includes(keyword)
          ? NodeFilter.FILTER_ACCEPT
          : NodeFilter.FILTER_REJECT;
      }
    });
    const textNodes = [];
    while (walker.nextNode()) textNodes.push(walker.currentNode);
    const len = keyword.length;
    for (const textNode of textNodes) {
      if (searchHits.length >= MAX_HIGHLIGHTS) break;
      const original = textNode.nodeValue;
      const lower = original.toLowerCase();
      let pos = 0;
      let idx = lower.indexOf(keyword, pos);
      if (idx === -1) continue;
      const frag = document.createDocumentFragment();
      while (idx !== -1 && searchHits.length < MAX_HIGHLIGHTS) {
        if (idx > pos) frag.appendChild(document.createTextNode(original.slice(pos, idx)));
        const mark = document.createElement('mark');
        mark.className = 'search-hit';
        mark.textContent = original.slice(idx, idx + len);
        frag.appendChild(mark);
        searchHits.push(mark);
        pos = idx + len;
        idx = lower.indexOf(keyword, pos);
      }
      if (pos < original.length) frag.appendChild(document.createTextNode(original.slice(pos)));
      textNode.parentNode.replaceChild(frag, textNode);
    }
  }

  function getSearchStatus() {
    return {
      query: activeSearchQuery,
      matchedPosts: lastMatchedPostsCount,
      totalHits: searchHits.length,
      currentHit: currentHitIndex >= 0 ? currentHitIndex + 1 : 0,
      capped: searchHits.length >= MAX_HIGHLIGHTS
    };
  }

  function updateSearchStatusUI(query, matchedPosts) {
    const trimmed = query.trim();
    if (searchMeta && searchMetaText) {
      if (!trimmed) {
        searchMeta.classList.remove('show');
        searchMetaText.textContent = '';
      } else {
        searchMeta.classList.add('show');
        if (searchHits.length > 0) {
          const current = currentHitIndex >= 0 ? currentHitIndex + 1 : 0;
          const capSuffix = searchHits.length >= MAX_HIGHLIGHTS ? '+' : '';
          searchMetaText.textContent = `${matchedPosts} 篇 · ${current}/${searchHits.length}${capSuffix} 处`;
        } else if (matchedPosts > 0) {
          searchMetaText.textContent = `匹配 ${matchedPosts} 篇`;
        } else {
          searchMetaText.textContent = '无匹配结果';
        }
      }
    }
  }

  function focusHit(index, matchedPostsCount) {
    if (!searchHits.length) return false;
    if (document.body.classList.contains('directory-open')) {
      window.toggleDirectory();
    }
    if (currentHitIndex >= 0 && searchHits[currentHitIndex]) {
      searchHits[currentHitIndex].classList.remove('current');
    }
    currentHitIndex = ((index % searchHits.length) + searchHits.length) % searchHits.length;
    const target = searchHits[currentHitIndex];
    const shell = target.closest('.detail-shell.collapsed');
    if (shell) {
      shell.classList.remove('collapsed');
      const btn = shell.querySelector('.toggle-btn');
      if (btn) {
        btn.textContent = '收起全文';
        btn.setAttribute('aria-expanded', 'true');
      }
      updateToggleAllButton();
    }
    target.classList.add('current');
    target.scrollIntoView({ behavior: 'auto', block: 'center' });
    const parentPost = target.closest('.post');
    if (parentPost) setActiveLink(parentPost.id);
    updateSearchStatusUI(activeSearchQuery, matchedPostsCount);
    return true;
  }

  function runSearch(rawQuery, options = {}) {
    const query = String(rawQuery ?? '');
    activeSearchQuery = query;
    if (!options.fromInput && searchInput && searchInput.value !== query) {
      searchInput.value = query;
    }
    const keyword = query.trim().toLowerCase();
    clearHighlights();

    let visibleCount = 0;
    const matchedPostIds = new Set();
    monthSections.forEach((month) => {
      let monthVisible = 0;
      month.querySelectorAll('.toc-post-link').forEach((link) => {
        const targetId = link.dataset.target;
        const fullText = searchIndex.get(targetId) || '';
        const matched = !keyword || link.dataset.title.includes(keyword) || link.dataset.id.includes(keyword) || fullText.includes(keyword);
        link.style.display = matched ? 'block' : 'none';
        if (matched) {
          monthVisible += 1;
          matchedPostIds.add(targetId);
        }
      });
      month.style.display = monthVisible ? 'block' : 'none';
      if (keyword && monthVisible) {
        month.classList.add('open');
        const toggle = month.querySelector('.toc-month-toggle');
        if (toggle) toggle.setAttribute('aria-expanded', 'true');
      }
      visibleCount += monthVisible;
    });

    posts.forEach((post) => {
      const matched = !keyword || matchedPostIds.has(post.id);
      post.style.display = matched ? '' : 'none';
      if (keyword && matched) {
        highlightInElement(post.querySelector('.post-title'), keyword);
        highlightInElement(post.querySelector('.detail'), keyword);
      }
    });

    contentMonthSections.forEach((section) => {
      if (!keyword) {
        section.style.display = '';
        return;
      }
      let sibling = section.nextElementSibling;
      let hasVisiblePost = false;
      while (sibling && !sibling.classList.contains('month-section')) {
        if (sibling.classList.contains('post') && sibling.style.display !== 'none') {
          hasVisiblePost = true;
          break;
        }
        sibling = sibling.nextElementSibling;
      }
      section.style.display = hasVisiblePost ? '' : 'none';
    });

    lastMatchedPostsCount = visibleCount;
    if (emptyTip) emptyTip.classList.toggle('show', visibleCount === 0);

    if (keyword && searchHits.length > 0) {
      if (options.jump) {
        focusHit(0, visibleCount);
      } else {
        currentHitIndex = 0;
        searchHits[0].classList.add('current');
        updateSearchStatusUI(query, visibleCount);
      }
    } else {
      updateSearchStatusUI(query, visibleCount);
    }
    return getSearchStatus();
  }

  window.readerSearch = (query, opts) => JSON.stringify(runSearch(query, opts || {}));
  window.readerNextHit = () => {
    if (searchHits.length) focusHit(currentHitIndex + 1, lastMatchedPostsCount);
    return JSON.stringify(getSearchStatus());
  };
  window.readerPrevHit = () => {
    if (searchHits.length) focusHit(currentHitIndex - 1, lastMatchedPostsCount);
    return JSON.stringify(getSearchStatus());
  };
  window.getSearchStatus = () => JSON.stringify(getSearchStatus());

  // MARK: - Navigation & Reading State
  function scrollToHash(hash, updateHistory = false) {
    const id = String(hash || '').replace(/^#/, '');
    const target = id ? document.getElementById(id) : null;
    if (!target) return false;
    if (updateHistory) history.pushState(null, '', '#' + id);
    requestAnimationFrame(() => target.scrollIntoView({ behavior: 'auto', block: 'start' }));
    return true;
  }

  const restoreHashPosition = () => {
    const hash = decodeURIComponent(window.location.hash || '');
    if (hash) requestAnimationFrame(() => scrollToHash(hash));
  };
  window.addEventListener('hashchange', restoreHashPosition);
  window.addEventListener('popstate', restoreHashPosition);

  window.scrollToPost = (rawId, options = {}) => {
    const postId = 'post-' + String(rawId ?? '').replace(/^post-/, '');
    if (!options.keepSearch && activeSearchQuery.trim()) {
      runSearch('');
    }
    const target = postById.get(postId) || document.getElementById(postId);
    if (!target) return false;
    if (target.style.display === 'none' && activeSearchQuery.trim()) {
      runSearch('');
    }
    if (document.body.classList.contains('directory-open')) window.toggleDirectory();
    setActiveLink(target.id);
    return scrollToHash(postId, true);
  };

  window.getReaderState = () => {
    const y = Math.round(window.scrollY || 0);
    let anchorPostId = currentActivePostId;
    for (const post of posts) {
      if (post.style.display === 'none') continue;
      const rect = post.getBoundingClientRect();
      if (rect.bottom > 80) {
        anchorPostId = post.id;
        break;
      }
    }
    return { scrollY: y, postId: anchorPostId || '' };
  };
  window.getReaderStateJson = () => JSON.stringify(window.getReaderState());

  window.restoreReaderState = (state) => {
    if (!state || typeof state !== 'object') return;
    const apply = () => {
      const targetPost = state.postId ? (postById.get(state.postId) || document.getElementById(state.postId)) : null;
      const scrollY = Number(state.scrollY) || 0;
      requestAnimationFrame(() => {
        if (targetPost && targetPost.style.display !== 'none' && scrollY > 120) {
          targetPost.scrollIntoView({ behavior: 'auto', block: 'start' });
          setActiveLink(targetPost.id);
        } else if (scrollY > 0) {
          window.scrollTo(0, scrollY);
        }
      });
    };
    if (window.readerReady) apply();
    else window.addEventListener('reader-ready', apply, { once: true });
  };

  // MARK: - Multi-Image Lightbox + Touch Swipe
  function renderLightboxImage() {
    if (lightboxIndex < 0 || lightboxIndex >= lightboxGallery.length) return;
    lightboxImage.src = lightboxGallery[lightboxIndex];
    const multi = lightboxGallery.length > 1;
    if (lightboxPrev) lightboxPrev.classList.toggle('hidden', !multi);
    if (lightboxNext) lightboxNext.classList.toggle('hidden', !multi);
    if (lightboxCounter) {
      lightboxCounter.classList.toggle('hidden', !multi);
      lightboxCounter.textContent = multi ? `${lightboxIndex + 1} / ${lightboxGallery.length}` : '';
    }
  }

  function openLightbox(src, gallery = null) {
    if (!src) return;
    lightboxGallery = Array.isArray(gallery) && gallery.length ? gallery : [src];
    lightboxIndex = Math.max(0, lightboxGallery.indexOf(src));
    renderLightboxImage();
    lightbox.classList.add('show');
    lightbox.setAttribute('aria-hidden', 'false');
    document.body.style.overflow = 'hidden';
  }

  function stepLightbox(delta) {
    if (lightboxGallery.length <= 1) return;
    lightboxIndex = (lightboxIndex + delta + lightboxGallery.length) % lightboxGallery.length;
    renderLightboxImage();
  }

  function closeLightbox() {
    lightbox.classList.remove('show');
    lightbox.setAttribute('aria-hidden', 'true');
    lightboxImage.removeAttribute('src');
    lightboxGallery = [];
    lightboxIndex = -1;
    document.body.style.overflow = '';
  }

  window.stepLightbox = stepLightbox;
  window.closeLightbox = closeLightbox;

  window.handleAndroidBack = () => {
    if (lightbox.classList.contains('show')) {
      closeLightbox();
      return true;
    }
    if (document.body.classList.contains('directory-open')) {
      window.toggleDirectory();
      return true;
    }
    return false;
  };

  // MARK: - Render Archive
  function buildArticle(item, index) {
    const { post, record, body, bodyText, id, title, createdAt, source } = item;
    const node = createEl('article', 'post' + (record.visibility === 'unavailable' ? ' unavailable' : ''));
    node.id = 'post-' + id;
    node.append(createEl('h2', 'post-title', `${index + 1}. ${title}`));

    const meta = createEl('div', 'meta');
    const versionCount = Array.isArray(record.contentVersions) ? record.contentVersions.length : 1;
    const metaValues = [
      `帖子 ID: ${id}`,
      `发布时间: ${createdAt || '未知'}`,
      `小组: ${cleanText(post.groupInfo && post.groupInfo.groupName) || '未知'}`,
      `点赞: ${post.likeNum ?? 0}`,
      `评论: ${post.commentNum ?? 0}`,
      `正文来源: ${source}`
    ];
    if (versionCount > 1) metaValues.push(`内容版本: ${versionCount}`);
    for (const value of metaValues) meta.append(createEl('span', '', value));
    node.append(meta);

    if (record.visibility === 'unavailable') {
      node.append(createEl('div', 'archive-status', `该帖子已不可见 · 保留归档（最后可见：${formatTime(record.lastSeenAt)}）`));
    }
    const firstLine = bodyText.split('\n')[0] || '图片发言';
    node.append(createEl('div', 'post-summary', firstLine.length > 90 ? firstLine.slice(0, 90) + '...' : firstLine));

    const isLong = bodyText.length > 900 || (bodyText.match(/\n/g) || []).length > 14;
    const shell = createEl('div', 'detail-shell' + (isLong ? ' collapsed' : ''));
    shell.append(body);
    if (isLong) {
      const btn = createEl('button', 'toggle-btn', '展开全文');
      btn.type = 'button';
      btn.setAttribute('aria-expanded', 'false');
      btn.addEventListener('click', () => togglePost(btn));
      shell.append(btn);
    }
    node.append(shell);
    return node;
  }

  function renderArchive(archive, options = {}) {
    if (!archive || !archive.posts || typeof archive.posts !== 'object' || Array.isArray(archive.posts)) {
      throw new Error('归档格式无效');
    }
    if (observer) observer.disconnect();
    clearHighlights();

    const parsedPosts = Object.values(archive.posts)
      .map(postFromRecord)
      .filter(Boolean)
      .sort((a, b) => b.createdAt.localeCompare(a.createdAt) || b.id.localeCompare(a.id));

    document.querySelector('.summary').textContent =
      `共整理出 ${parsedPosts.length} 篇帖子正文。支持标题与正文全文搜索、按年月跳转、长帖展开和图片画廊预览。`;
    document.querySelector('.sidebar-note').textContent = `${parsedPosts.length} 篇`;

    const nav = document.querySelector('.quick-nav');
    const toc = document.getElementById('toc-months');
    const content = document.querySelector('.content');
    nav.textContent = '';
    toc.textContent = '';
    content.textContent = '';

    const months = new Map();
    postMonthById = new Map();
    for (const post of parsedPosts) {
      const month = /^\d{4}-\d{2}-\d{2}/.test(post.createdAt) ? post.createdAt.slice(0, 7) : '未知时间';
      if (!months.has(month)) months.set(month, []);
      months.get(month).push(post);
      postMonthById.set('post-' + post.id, month);
    }

    const sortedMonths = [...months].sort(([a], [b]) => b.localeCompare(a));

    // Scheme A compact year-switched timeline bar with proportional sparkbars.
    timelineYearGroups = new Map();
    timelineMaxMonthCount = 1;
    for (const [month, items] of sortedMonths) {
      if (items.length > timelineMaxMonthCount) timelineMaxMonthCount = items.length;
      const isDateMonth = /^\d{4}-\d{2}$/.test(month);
      const year = isDateMonth ? month.slice(0, 4) : '其他';
      const shortLabel = isDateMonth ? `${parseInt(month.slice(5, 7), 10)}月` : '未知';
      const anchor = month === '未知时间' ? 'month-unknown' : 'month-' + month.replace('-', '');
      if (!timelineYearGroups.has(year)) timelineYearGroups.set(year, []);
      timelineYearGroups.get(year).push({ month, shortLabel, anchor, count: items.length });
    }

    const yearsWrap = createEl('div', 'timeline-years');
    yearsWrap.setAttribute('role', 'tablist');
    yearsWrap.setAttribute('aria-label', '按年份筛选');
    const sortedYears = [...timelineYearGroups.keys()].sort((a, b) => {
      if (a === '其他') return 1;
      if (b === '其他') return -1;
      return b.localeCompare(a);
    });
    for (const year of sortedYears) {
      const yearTotal = timelineYearGroups.get(year).reduce((sum, item) => sum + item.count, 0);
      const btn = createEl('button', 'timeline-year-btn');
      btn.type = 'button';
      btn.dataset.year = year;
      btn.setAttribute('role', 'tab');
      btn.append(
        createEl('span', '', year),
        createEl('span', 'timeline-year-count', String(yearTotal))
      );
      btn.addEventListener('click', () => renderTimelineMonths(year));
      yearsWrap.append(btn);
    }
    const divider = createEl('span', 'timeline-divider');
    divider.setAttribute('aria-hidden', 'true');
    const monthsWrap = createEl('div', 'timeline-months');
    nav.append(yearsWrap, divider, monthsWrap);
    timelineYearsContainer = yearsWrap;
    timelineMonthsContainer = monthsWrap;
    timelineActiveMonth = sortedMonths.length ? sortedMonths[0][0] : '';
    if (sortedYears.length) renderTimelineMonths(sortedYears[0]);

    let runningIndex = 0;
    let initialOpenPosts = 0;
    const tocFrag = document.createDocumentFragment();
    const contentFrag = document.createDocumentFragment();

    sortedMonths.forEach(([month, items], monthIdx) => {
      const anchor = month === '未知时间' ? 'month-unknown' : 'month-' + month.replace('-', '');
      const initiallyOpen = monthIdx < 2 || initialOpenPosts < 50;
      if (initiallyOpen) initialOpenPosts += items.length;

      const section = createEl('section', initiallyOpen ? 'toc-month open' : 'toc-month');
      section.dataset.month = month;
      const toggle = createEl('button', 'toc-month-toggle');
      toggle.type = 'button';
      toggle.setAttribute('aria-expanded', initiallyOpen ? 'true' : 'false');
      toggle.append(createEl('span', '', month), createEl('span', 'count', `${items.length} 篇`));
      toggle.addEventListener('click', () => toggleMonth(toggle));
      const links = createEl('div', 'toc-posts');
      section.append(toggle, links);
      tocFrag.append(section);

      const heading = createEl('section', 'month-section');
      heading.id = anchor;
      heading.append(createEl('h2', 'month-heading', month));
      contentFrag.append(heading);

      for (const item of items) {
        const link = createEl('a', 'toc-post-link', item.title);
        link.href = '#post-' + item.id;
        link.dataset.target = 'post-' + item.id;
        link.dataset.title = item.title.toLowerCase();
        link.dataset.id = item.id.toLowerCase();
        link.addEventListener('click', (event) => {
          event.preventDefault();
          window.scrollToPost(item.id, { keepSearch: true });
        });
        links.append(link);
        contentFrag.append(buildArticle(item, runningIndex++));
      }
    });

    toc.append(tocFrag);
    content.append(contentFrag);

    monthSections = Array.from(document.querySelectorAll('.toc-month'));
    postLinks = Array.from(document.querySelectorAll('.toc-post-link'));
    posts = Array.from(document.querySelectorAll('.post'));
    postById = new Map(posts.map((post) => [post.id, post]));
    linkByTarget = new Map(postLinks.map((link) => [link.dataset.target, link]));
    contentMonthSections = Array.from(document.querySelectorAll('.month-section'));

    searchIndex = new Map();
    posts.forEach((post) => {
      const titleEl = post.querySelector('.post-title');
      const detailEl = post.querySelector('.detail');
      const text = `${titleEl ? titleEl.textContent : ''}\n${post.id}\n${detailEl ? detailEl.textContent : ''}`.toLowerCase();
      searchIndex.set(post.id, text);
    });
    lastMatchedPostsCount = posts.length;

    allImages = Array.from(document.querySelectorAll('.post-image, .rich img'));
    allImages.forEach((img) => {
      img.addEventListener('click', () => {
        const post = img.closest('.post');
        const scoped = post ? Array.from(post.querySelectorAll('.post-image, .rich img')) : allImages;
        const gallery = scoped.map((node) => node.currentSrc || node.src).filter(Boolean);
        openLightbox(img.currentSrc || img.src, gallery);
      });
    });

    observer = new IntersectionObserver((entries) => {
      const visible = entries
        .filter((entry) => entry.isIntersecting)
        .sort((a, b) => b.intersectionRatio - a.intersectionRatio);
      if (visible.length) setActiveLink(visible[0].target.id);
    }, { rootMargin: '-12% 0px -55% 0px', threshold: [0.15, 0.35, 0.6] });
    posts.forEach((post) => observer.observe(post));

    if (posts.length) setActiveLink(posts[0].id);
    updateToggleAllButton();

    window.readerReady = true;
    window.dispatchEvent(new Event('reader-ready'));

    if (options.searchQuery) {
      runSearch(options.searchQuery, { jump: false });
    }
    if (options.targetPostId) {
      window.scrollToPost(options.targetPostId);
    } else if (options.restoreState) {
      window.restoreReaderState(options.restoreState);
    } else if (options.restoreHash) {
      restoreHashPosition();
    }
  }

  window.reloadArchiveData = (options = {}) => {
    const savedState = options.preservePosition && window.readerReady ? window.getReaderState() : null;
    const savedQuery = options.preservePosition && window.readerReady ? activeSearchQuery : '';
    window.dismissUpdateBanner();
    return fetch('archive.json', { cache: 'no-store' })
      .then((response) => {
        if (!response.ok) throw new Error(`读取失败 (${response.status})`);
        return response.json();
      })
      .then((archive) => {
        renderArchive(archive, {
          restoreState: savedState,
          searchQuery: savedQuery,
          targetPostId: options.targetPostId,
          restoreHash: Boolean(options.initial)
        });
      })
      .catch((error) => {
        document.querySelector('.summary').textContent = `归档暂时无法读取：${error.message}。请使用顶部更新重试。`;
      });
  };

  // MARK: - Static Event Bindings
  document.getElementById('appearance-toggle')?.addEventListener('click', window.cycleAppearance);
  document.getElementById('toggle-all-posts')?.addEventListener('click', window.toggleAllPosts);
  document.getElementById('directory-close')?.addEventListener('click', window.toggleDirectory);
  document.getElementById('search-prev-btn')?.addEventListener('click', window.readerPrevHit);
  document.getElementById('search-next-btn')?.addEventListener('click', window.readerNextHit);
  document.getElementById('update-banner-reload')?.addEventListener('click', () => {
    window.reloadArchiveData({ preservePosition: true });
  });
  document.getElementById('update-banner-dismiss')?.addEventListener('click', window.dismissUpdateBanner);
  document.getElementById('lightbox-close')?.addEventListener('click', closeLightbox);
  lightboxPrev?.addEventListener('click', () => stepLightbox(-1));
  lightboxNext?.addEventListener('click', () => stepLightbox(1));

  if (searchInput) {
    searchInput.addEventListener('input', () => {
      runSearch(searchInput.value, { fromInput: true, jump: false });
    });
    searchInput.addEventListener('keydown', (event) => {
      if (event.key === 'Enter') {
        event.preventDefault();
        if (event.shiftKey) window.readerPrevHit();
        else window.readerNextHit();
      } else if (event.key === 'Escape') {
        searchInput.value = '';
        runSearch('', { fromInput: true });
      }
    });
  }

  function handleScroll() {
    if (backtopSticky) backtopSticky.classList.toggle('show', window.scrollY > 220);
  }
  window.addEventListener('scroll', handleScroll, { passive: true });
  handleScroll();

  lightbox.addEventListener('click', (event) => {
    if (event.target === lightbox) closeLightbox();
  });
  lightbox.addEventListener('touchstart', (event) => {
    if (event.touches.length === 1) {
      touchStartX = event.touches[0].clientX;
      touchStartY = event.touches[0].clientY;
    }
  }, { passive: true });
  lightbox.addEventListener('touchend', (event) => {
    if (lightboxGallery.length <= 1 || !event.changedTouches.length) return;
    const dx = event.changedTouches[0].clientX - touchStartX;
    const dy = event.changedTouches[0].clientY - touchStartY;
    if (Math.abs(dx) > 45 && Math.abs(dx) > Math.abs(dy) * 1.2) {
      stepLightbox(dx < 0 ? 1 : -1);
    }
  }, { passive: true });

  document.addEventListener('keydown', (event) => {
    if (lightbox.classList.contains('show')) {
      if (event.key === 'Escape') { closeLightbox(); return; }
      if (event.key === 'ArrowLeft') { event.preventDefault(); stepLightbox(-1); return; }
      if (event.key === 'ArrowRight') { event.preventDefault(); stepLightbox(1); return; }
      return;
    }
    if (event.key === 'Escape') {
      window.handleAndroidBack();
      return;
    }
    if ((event.key === 'Enter' || event.key === ' ') && event.target && event.target.matches && event.target.matches('.post-image')) {
      event.preventDefault();
      event.target.click();
      return;
    }
    if (event.key === 'Tab' && document.body.classList.contains('directory-open')) {
      const focusable = Array.from(sidebar.querySelectorAll('button, input, a')).filter((node) => node.offsetParent !== null);
      if (!focusable.length) return;
      const first = focusable[0];
      const last = focusable[focusable.length - 1];
      if (event.shiftKey && document.activeElement === first) { event.preventDefault(); last.focus(); }
      else if (!event.shiftKey && document.activeElement === last) { event.preventDefault(); first.focus(); }
    }
  });

  // Initial load
  window.reloadArchiveData({ initial: true });
})();
