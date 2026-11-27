/* The archive is untrusted network content. Only reconstructed DOM enters the page. */
(() => {
  'use strict';
  window.readerReady = false;
  const text = value => String(value ?? '').replace(/\r/g, '').replace(/\n{3,}/g, '\n\n').trim();
  const element = (tag, className, value) => {
    const node = document.createElement(tag);
    if (className) node.className = className;
    if (value !== undefined) node.textContent = value;
    return node;
  };
  const safeImage = (src, alt = '帖子图片，点击放大') => {
    try {
      const url = new URL(text(src));
      if (url.protocol !== 'https:' || url.username || url.password) return null;
      const img = element('img', 'post-image');
      img.src = url.href;
      img.alt = text(alt) || '帖子图片，点击放大';
      img.loading = 'lazy';
      img.decoding = 'async';
      img.referrerPolicy = 'no-referrer';
      img.tabIndex = 0;
      img.setAttribute('role', 'button');
      return img;
    } catch { return null; }
  };
  const allowedTags = new Set(['P', 'DIV', 'SPAN', 'BR', 'STRONG', 'B', 'EM', 'I', 'U', 'S', 'BLOCKQUOTE', 'UL', 'OL', 'LI', 'TABLE', 'THEAD', 'TBODY', 'TR', 'TD', 'TH', 'H1', 'H2', 'H3', 'H4', 'HR', 'PRE', 'CODE', 'SUB', 'SUP']);
  const blockedTags = new Set(['SCRIPT', 'STYLE', 'SVG', 'MATH', 'IFRAME', 'OBJECT', 'EMBED', 'LINK', 'META', 'BASE', 'FORM', 'INPUT', 'BUTTON', 'TEXTAREA', 'SELECT', 'VIDEO', 'AUDIO']);
  function sanitizedRich(source) {
    const template = document.createElement('template');
    template.innerHTML = source;
    function copy(node, parent) {
      if (node.nodeType === Node.TEXT_NODE) { parent.append(document.createTextNode(node.data)); return; }
      if (node.nodeType !== Node.ELEMENT_NODE || blockedTags.has(node.tagName)) return;
      if (node.tagName === 'IMG') {
        const img = safeImage(node.getAttribute('src'), node.getAttribute('alt'));
        if (img) parent.append(img);
        return;
      }
      const target = allowedTags.has(node.tagName) ? element(node.tagName) : parent;
      if (target !== parent) parent.append(target);
      for (const child of node.childNodes) copy(child, target);
    }
    const fragment = document.createDocumentFragment();
    for (const node of template.content.childNodes) copy(node, fragment);
    return fragment;
  }
  function plainText(node) {
    if (node.nodeType === Node.TEXT_NODE) return node.data;
    if (node.nodeName === 'BR') return '\n';
    const value = Array.from(node.childNodes, plainText).join('');
    return value + (/^(P|DIV|LI|TR|H[1-4])$/.test(node.nodeName) ? '\n\n' : '');
  }
  function postFromRecord(record) {
    const post = record?.post;
    if (!post || text(post.userName) !== 'ETF拯救世界' || !/^\d+$/.test(text(post.id))) return null;
    const content = post.content || {};
    const detail = Array.isArray(content.contents)
      ? content.contents.map(item => text(item?.detail)).filter(Boolean).join('\n\n') : '';
    const body = element('div', detail ? 'detail' : 'detail rich');
    if (detail) {
      for (const paragraph of detail.split('\n\n').filter(Boolean)) {
        const p = element('p', 'detail-paragraph');
        paragraph.split('\n').forEach((line, index) => {
          if (index) p.append(element('br'));
          p.append(document.createTextNode(line));
        });
        body.append(p);
      }
    } else if (text(post.richContent)) body.append(sanitizedRich(text(post.richContent)));
    const bodyText = detail || text(plainText(body));
    const images = element('div', 'post-images');
    const seen = new Set(Array.from(body.querySelectorAll('img'), img => img.src));
    for (const image of Array.isArray(content.images) ? content.images : []) {
      const src = typeof image === 'string' ? image : image && [image.url, image.imageUrl, image.src, image.originUrl].map(text).find(Boolean);
      const img = safeImage(src);
      if (img && !seen.has(img.src)) { seen.add(img.src); images.append(img); }
    }
    if (images.childElementCount) body.append(images);
    if (!bodyText && !body.querySelector('img')) return null;
    const firstLine = bodyText.split('\n')[0] || `帖子 ${post.id}`;
    return {
      post, record, body, bodyText, id: text(post.id),
      title: text(post.title) || text(content.title) || (firstLine.length > 40 ? firstLine.slice(0, 40) + '...' : firstLine),
      createdAt: text(post.createdAt).replace('T', ' ').replace(/\.\d+$/, ''),
      source: detail ? 'detail' : 'richContent'
    };
  }
  const formatTime = value => text(value).replace('T', ' ').replace(/\.\d+$/, '') || '未知';
  function article(item, index) {
    const { post, record, body, bodyText, id, title, createdAt, source } = item;
    const node = element('article', 'post' + (record.visibility === 'unavailable' ? ' unavailable' : ''));
    node.id = 'post-' + id;
    node.append(element('h2', 'post-title', `${index + 1}. ${title}`));
    const meta = element('div', 'meta');
    for (const value of [`帖子 ID: ${id}`, `发布时间: ${createdAt || '未知'}`, `小组: ${text(post.groupInfo?.groupName) || '未知'}`, `点赞: ${post.likeNum ?? 0}`, `评论: ${post.commentNum ?? 0}`, `正文来源: ${source}`]) meta.append(element('span', '', value));
    node.append(meta);
    if (record.visibility === 'unavailable') node.append(element('div', 'archive-status', `已不可见 · 保留归档（最后可见：${formatTime(record.lastSeenAt)}）`));
    const firstLine = bodyText.split('\n')[0] || '图片发言';
    node.append(element('div', 'post-summary', firstLine.length > 90 ? firstLine.slice(0, 90) + '...' : firstLine));
    const long = bodyText.length > 900 || (bodyText.match(/\n/g) || []).length > 14;
    const shell = element('div', 'detail-shell' + (long ? ' collapsed' : ''));
    shell.append(body);
    if (long) {
      const button = element('button', 'toggle-btn', '展开全文');
      button.type = 'button';
      button.setAttribute('aria-expanded', 'false');
      shell.append(button);
    }
    node.append(shell);
    return node;
  }
  const sidebar = document.getElementById('directory');
  let returnFocus;
  window.toggleDirectory = () => {
    const open = document.body.classList.toggle('directory-open');
    if (open) {
      returnFocus = document.activeElement;
      sidebar.setAttribute('role', 'dialog');
      sidebar.setAttribute('aria-modal', 'true');
      document.getElementById('toc-search').focus();
    } else {
      sidebar.removeAttribute('role');
      sidebar.removeAttribute('aria-modal');
      returnFocus?.focus({ preventScroll: true });
    }
    return open;
  };
  window.handleAndroidBack = () => {
    if (document.getElementById('lightbox').classList.contains('show')) { window.closeLightbox(); return true; }
    if (document.body.classList.contains('directory-open')) { window.toggleDirectory(); return true; }
    return false;
  };
  function scrollToHash(hash, updateHistory = false) {
    const id = String(hash || '').replace(/^#/, '');
    const target = id ? document.getElementById(id) : null;
    if (!target) return false;
    if (updateHistory) history.pushState(null, '', '#' + id);
    requestAnimationFrame(() => target.scrollIntoView({ block: 'start' }));
    return true;
  }
  const restoreHashPosition = () => {
    const hash = decodeURIComponent(window.location.hash || '');
    if (hash) requestAnimationFrame(() => scrollToHash(hash));
  };
  window.addEventListener('hashchange', restoreHashPosition);
  window.addEventListener('popstate', restoreHashPosition);
  window.scrollToPost = id => {
    const postId = 'post-' + String(id).replace(/^post-/, '');
    if (!document.getElementById(postId)) return false;
    if (document.body.classList.contains('directory-open')) window.toggleDirectory();
    return scrollToHash(postId, true);
  };
  document.getElementById('directory-close').addEventListener('click', window.toggleDirectory);
  document.addEventListener('keydown', event => {
    if (event.key === 'Escape') window.handleAndroidBack();
    if ((event.key === 'Enter' || event.key === ' ') && event.target.matches('.post-image')) {
      event.preventDefault();
      event.target.click();
    }
    if (event.key === 'Tab' && document.body.classList.contains('directory-open')) {
      const focusable = Array.from(sidebar.querySelectorAll('button, input, a')).filter(node => node.offsetParent !== null);
      const first = focusable[0], last = focusable[focusable.length - 1];
      if (event.shiftKey && document.activeElement === first) { event.preventDefault(); last.focus(); }
      else if (!event.shiftKey && document.activeElement === last) { event.preventDefault(); first.focus(); }
    }
  });
  fetch('archive.json', { cache: 'no-store' }).then(response => {
    if (!response.ok) throw new Error('读取失败');
    return response.json();
  }).then(archive => {
    if (!archive.posts || typeof archive.posts !== 'object' || Array.isArray(archive.posts)) throw new Error('归档格式无效');
    const posts = Object.values(archive.posts).map(postFromRecord).filter(Boolean)
      .sort((a, b) => b.createdAt.localeCompare(a.createdAt) || b.id.localeCompare(a.id));
    document.querySelector('.summary').textContent = `共整理出 ${posts.length} 篇帖子正文。通过目录搜索标题或帖子 ID，长帖可展开全文。`;
    document.querySelector('.sidebar-note').textContent = `${posts.length} 篇`;
    const nav = document.querySelector('.quick-nav');
    const top = element('a', 'chip', '回到顶部');
    top.href = '#top';
    nav.append(top);
    const toc = document.getElementById('toc-months');
    const content = document.querySelector('.content');
    const months = new Map();
    for (const post of posts) {
      const month = /^\d{4}-\d{2}-\d{2}/.test(post.createdAt) ? post.createdAt.slice(0, 7) : '未知时间';
      if (!months.has(month)) months.set(month, []);
      months.get(month).push(post);
    }
    let index = 0;
    for (const [month, items] of [...months].sort(([a], [b]) => b.localeCompare(a))) {
      const anchor = month === '未知时间' ? 'month-unknown' : 'month-' + month.replace('-', '');
      const chip = element('a', 'chip', `${month} (${items.length})`);
      chip.href = '#' + anchor;
      chip.addEventListener('click', event => {
        event.preventDefault();
        scrollToHash(anchor, true);
      });
      nav.append(chip);
      const section = element('section', 'toc-month open');
      section.dataset.month = month;
      const toggle = element('button', 'toc-month-toggle');
      toggle.type = 'button';
      toggle.setAttribute('aria-expanded', 'true');
      toggle.append(element('span', '', month), element('span', 'count', `${items.length} 篇`));
      const links = element('div', 'toc-posts');
      section.append(toggle, links);
      toc.append(section);
      const heading = element('section', 'month-section');
      heading.id = anchor;
      heading.append(element('h2', 'month-heading', month));
      content.append(heading);
      for (const item of items) {
        const link = element('a', 'toc-post-link', item.title);
        link.href = '#post-' + item.id;
        link.dataset.target = 'post-' + item.id;
        link.dataset.title = item.title.toLowerCase();
        link.dataset.id = item.id;
        link.addEventListener('click', event => {
          event.preventDefault();
          window.scrollToPost(item.id);
        });
        links.append(link);
        content.append(article(item, index++));
      }
    }
    initializeReader();
    window.readerReady = true;
    window.dispatchEvent(new Event('reader-ready'));
    restoreHashPosition();
  }).catch(error => {
    document.querySelector('.summary').textContent = `归档暂时无法读取：${error.message}。请使用顶部更新重试。`;
  });
})();
