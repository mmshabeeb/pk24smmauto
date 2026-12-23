(() => {
  'use strict';

  const CATEGORY_LABELS = {
    all: 'ഏറ്റവും പുതിയ വാർത്തകൾ',
    kerala: 'കേരളം',
    national: 'ദേശീയം',
    world: 'ലോകം',
    business: 'ബിസിനസ് & വിപണി',
    tech: 'ടെക്നോളജി',
    sports: 'സ്പോർട്സ്',
    entertainment: 'സിനിമ & വിനോദം',
  };

  let allArticles = [];
  let allShorts = [];
  let activeCategory = 'all';
  let searchQuery = '';
  let mobileTab = 'news'; // 'news' | 'videos'

  const esc = (v) =>
    String(v ?? '')
      .replace(/&/g, '&amp;')
      .replace(/</g, '&lt;')
      .replace(/>/g, '&gt;')
      .replace(/"/g, '&quot;');

  const safeUrl = (u) => {
    const s = String(u || '').trim();
    if (!s) return '';
    if (s.startsWith('http://') || s.startsWith('https://') || s.startsWith('/')) return s;
    return '';
  };

  const titleOf = (a) => a.titleMl || a.title_ml || a.titleEn || a.title_en || 'വാർത്ത';
  const summaryOf = (a) => a.summaryMl || a.summary_ml || a.summaryEn || a.summary_en || '';
  const contentOf = (a) => a.contentMl || a.content_ml || a.contentEn || a.content_en || summaryOf(a);
  const catOf = (a) => String(a.category || 'kerala').toLowerCase();
  const imgOf = (a) => safeUrl(a.imageUrl || a.image_url);

  function fallbackPosterHtml(title) {
    return `
      <div class="poster-fallback">
        <img src="./assets/pk24_official_logo.png" alt="Prime Kerala 24x7" />
        <div style="font-family:PK24Headline,sans-serif;font-size:16px;color:#fff;line-height:1.35;">${esc(title)}</div>
      </div>
    `;
  }

  function renderTicker(articles) {
    const track = document.getElementById('tickerTrack');
    if (!track || !articles.length) return;
    const items = articles.slice(0, 10);
    const html = items
      .map((a) => `<span class="ticker-item" data-id="${esc(a.id)}">${esc(titleOf(a))}</span>`)
      .join('');
    // Duplicate for seamless marquee loop
    track.innerHTML = html + html;
    track.querySelectorAll('.ticker-item').forEach((el) => {
      el.addEventListener('click', () => {
        const found = allArticles.find((a) => String(a.id) === el.dataset.id);
        if (found) openArticleModal(found);
      });
    });
  }

  function renderHero(articles) {
    const section = document.getElementById('heroSection');
    if (!section) return;
    if (activeCategory !== 'all' || searchQuery || !articles.length) {
      section.classList.add('hidden');
      return;
    }
    const lead = articles.find((a) => a.isHero) || articles[0];
    const img = imgOf(lead);
    const cat = catOf(lead);

    section.classList.remove('hidden');
    section.innerHTML = `
      <div class="hero-poster-wrap">
        ${img ? `<img src="${esc(img)}" alt="${esc(titleOf(lead))}" onerror="this.parentElement.innerHTML=window.__pk24Fallback('${esc(titleOf(lead)).replace(/'/g, '')}')" />` : fallbackPosterHtml(titleOf(lead))}
      </div>
      <div class="hero-copy">
        <div class="hero-badges">
          ${lead.isHero ? '<span class="badge badge-hero">★ Lead Story</span>' : ''}
          ${lead.isBreaking ? '<span class="badge badge-breaking">Breaking</span>' : ''}
          <span class="badge badge-cat">${esc(CATEGORY_LABELS[cat] || cat)}</span>
        </div>
        <h1 class="hero-headline">${esc(titleOf(lead))}</h1>
        ${summaryOf(lead) ? `<p class="hero-summary">${esc(summaryOf(lead))}</p>` : ''}
        <div class="hero-meta">
          <span>${esc(lead.author || 'PK24 Desk')}</span>
          <span>•</span>
          <span>${esc(lead.publishedAt || 'Just now')}</span>
          ${lead.district ? `<span>•</span><span>${esc(lead.district)}</span>` : ''}
        </div>
        <button class="read-btn" type="button">പൂർണ്ണ വാർത്ത വായിക്കുക →</button>
      </div>
    `;
    section.onclick = () => openArticleModal(lead);
  }

  function renderGrid() {
    const grid = document.getElementById('articlesGrid');
    const titleEl = document.getElementById('gridTitle');
    const countEl = document.getElementById('articleCount');
    if (!grid) return;

    const q = searchQuery.trim().toLowerCase();
    const filtered = allArticles.filter((a) => {
      if (activeCategory !== 'all' && catOf(a) !== activeCategory) return false;
      if (!q) return true;
      return (
        titleOf(a).toLowerCase().includes(q) ||
        summaryOf(a).toLowerCase().includes(q) ||
        catOf(a).includes(q)
      );
    });

    if (titleEl) titleEl.textContent = CATEGORY_LABELS[activeCategory] || activeCategory;
    if (countEl) countEl.textContent = `${filtered.length} വാർത്തകൾ`;

    renderHero(allArticles);

    if (!filtered.length) {
      grid.innerHTML = `<div class="empty-state">ഈ വിഭാഗത്തിൽ നിലവിൽ വാർത്തകൾ ലഭ്യമല്ല. Studio CMS വഴി പുതിയ വാർത്തകൾ പ്രസിദ്ധീകരിക്കാം.</div>`;
      return;
    }

    grid.innerHTML = filtered
      .map((a) => {
        const img = imgOf(a);
        const cat = catOf(a);
        return `
          <article class="poster-card" data-id="${esc(a.id)}">
            <div class="poster-media">
              ${img ? `<img src="${esc(img)}" alt="${esc(titleOf(a))}" loading="lazy" onerror="this.parentElement.innerHTML=window.__pk24Fallback('${esc(titleOf(a)).replace(/'/g, '')}')" />` : fallbackPosterHtml(titleOf(a))}
            </div>
            <div class="poster-body">
              <div class="hero-badges">
                <span class="badge badge-cat">${esc(CATEGORY_LABELS[cat] || cat)}</span>
                ${a.isBreaking ? '<span class="badge badge-breaking">Live</span>' : ''}
              </div>
              <h3 class="poster-title">${esc(titleOf(a))}</h3>
              ${summaryOf(a) ? `<p class="poster-summary">${esc(summaryOf(a))}</p>` : ''}
              <div class="poster-meta">
                <span>${esc(a.district || 'Kerala')}</span>
                <span>${esc(a.publishedAt || 'Just now')}</span>
              </div>
            </div>
          </article>
        `;
      })
      .join('');

    grid.querySelectorAll('.poster-card').forEach((card) => {
      card.addEventListener('click', () => {
        const found = allArticles.find((a) => String(a.id) === card.dataset.id);
        if (found) openArticleModal(found);
      });
    });
  }

  function renderMarkets(data) {
    const strip = document.getElementById('marketsStrip');
    if (!strip || !data || typeof data !== 'object') return;
    const cards = [];
    if (data.gold?.sovereign) {
      cards.push(`
        <div class="market-card">
          <span class="market-label">Kerala Gold (22K Sovereign)</span>
          <span class="market-value gold">₹${Number(data.gold.sovereign).toLocaleString('en-IN')}</span>
          <span class="market-sub">${esc(data.gold.date || 'Live')}</span>
        </div>
      `);
    }
    if (data.gold?.gram) {
      cards.push(`
        <div class="market-card">
          <span class="market-label">Gold (1 Gram)</span>
          <span class="market-value gold">₹${Number(data.gold.gram).toLocaleString('en-IN')}</span>
          <span class="market-sub">${esc(data.gold.change || 'Updated')}</span>
        </div>
      `);
    }
    if (data.fuelForex?.petrolKochi) {
      cards.push(`
        <div class="market-card">
          <span class="market-label">Kochi Petrol</span>
          <span class="market-value">${esc(data.fuelForex.petrolKochi)}</span>
          <span class="market-sub">Diesel: ${esc(data.fuelForex.dieselKochi || '')}</span>
        </div>
      `);
    }
    if (data.fuelForex?.usdInr) {
      cards.push(`
        <div class="market-card">
          <span class="market-label">USD / INR</span>
          <span class="market-value">${esc(data.fuelForex.usdInr)}</span>
          <span class="market-sub">${esc(data.fuelForex.usdInrChange || '')}</span>
        </div>
      `);
    }
    if (cards.length) {
      strip.innerHTML = cards.join('');
      strip.classList.remove('hidden');
    }
  }

  function renderShorts(items) {
    const section = document.getElementById('shortsSection');
    const grid = document.getElementById('shortsGrid');
    if (!section || !grid || !Array.isArray(items) || !items.length) return;
    section.classList.remove('hidden');
    grid.innerHTML = items
      .slice(0, 8)
      .map((s) => {
        const thumb = safeUrl(s.videoThumbnail);
        const title = s.titleMl || s.titleEn || 'Video Short';
        return `
          <div class="short-card" data-video="${esc(safeUrl(s.videoUrl))}" data-title="${esc(title)}">
            ${thumb ? `<img src="${esc(thumb)}" alt="${esc(title)}" loading="lazy" onerror="this.style.display='none'" />` : ''}
            <div class="short-play">▶</div>
            <div class="short-overlay">
              <div class="short-title">${esc(title)}</div>
              <div class="short-meta">${esc(s.channel || 'PK24')} • ${esc(s.views || '')}</div>
            </div>
          </div>
        `;
      })
      .join('');

    grid.querySelectorAll('.short-card').forEach((card) => {
      card.addEventListener('click', () => {
        const url = card.dataset.video;
        if (url) openVideoModal(url, card.dataset.title || 'Video Short');
      });
    });
  }

  function openArticleModal(article) {
    const modal = document.getElementById('articleModal');
    const body = document.getElementById('modalBody');
    if (!modal || !body) return;
    const img = imgOf(article);
    const title = titleOf(article);
    const shareText = encodeURIComponent(`${title}\n${window.location.href}`);
    body.innerHTML = `
      <div class="reader-layout">
        <div>
          ${img ? `<img class="reader-poster" src="${esc(img)}" alt="${esc(title)}" />` : fallbackPosterHtml(title)}
        </div>
        <div class="reader-content">
          <div class="hero-badges">
            <span class="badge badge-cat">${esc(CATEGORY_LABELS[catOf(article)] || catOf(article))}</span>
            ${article.district ? `<span class="badge" style="background:rgba(255,255,255,0.08);color:#e4e4e7;">${esc(article.district)}</span>` : ''}
          </div>
          <h2 id="modalHeadline">${esc(title)}</h2>
          <div class="hero-meta" style="margin-bottom:14px;">
            <span>By ${esc(article.author || 'PK24 Desk')}</span>
            <span>•</span>
            <span>${esc(article.publishedAt || 'Just now')}</span>
          </div>
          ${summaryOf(article) ? `<p class="reader-summary">${esc(summaryOf(article))}</p>` : ''}
          <div class="reader-text">${esc(contentOf(article))}</div>
          <div class="share-row">
            <a class="share-btn wa" href="https://wa.me/?text=${shareText}" target="_blank" rel="noopener">WhatsApp</a>
            <a class="share-btn fb" href="https://www.facebook.com/sharer/sharer.php?u=${encodeURIComponent(window.location.href)}" target="_blank" rel="noopener">Facebook</a>
            <button class="share-btn" type="button" id="copyShareBtn">Copy Link</button>
          </div>
        </div>
      </div>
    `;
    modal.classList.remove('hidden');
    document.body.style.overflow = 'hidden';
    const copyBtn = document.getElementById('copyShareBtn');
    if (copyBtn) {
      copyBtn.onclick = async () => {
        try {
          await navigator.clipboard.writeText(window.location.href);
          copyBtn.textContent = 'Copied ✓';
        } catch {}
      };
    }
  }

  function openVideoModal(url, title) {
    const modal = document.getElementById('videoModal');
    const body = document.getElementById('videoBody');
    if (!modal || !body) return;
    body.innerHTML = `
      <h3 style="font-family:PK24Headline,sans-serif;margin-bottom:12px;">${esc(title)}</h3>
      <video src="${esc(url)}" controls autoplay playsinline style="width:100%;max-height:70vh;border-radius:12px;background:#000;"></video>
    `;
    modal.classList.remove('hidden');
    document.body.style.overflow = 'hidden';
  }

  function setMobileTab(tab) {
    mobileTab = tab === 'videos' ? 'videos' : 'news';
    document.body.classList.toggle('mobile-tab-news', mobileTab === 'news');
    document.body.classList.toggle('mobile-tab-videos', mobileTab === 'videos');
    const track = document.querySelector('.slide-tab-track');
    track?.classList.toggle('videos-active', mobileTab === 'videos');
    document.getElementById('tabNewsBtn')?.classList.toggle('active', mobileTab === 'news');
    document.getElementById('tabVideosBtn')?.classList.toggle('active', mobileTab === 'videos');
    document.getElementById('tabNewsBtn')?.setAttribute('aria-selected', String(mobileTab === 'news'));
    document.getElementById('tabVideosBtn')?.setAttribute('aria-selected', String(mobileTab === 'videos'));
    setBottomNavActive(mobileTab === 'videos' ? 'video' : 'home');
    window.scrollTo({ top: 0, behavior: 'smooth' });
  }

  function setBottomNavActive(id) {
    document.querySelectorAll('.bnav-btn').forEach((b) =>
      b.classList.toggle('active', b.dataset.bnav === id)
    );
  }

  function closeSheet() {
    document.getElementById('mobileSheet')?.classList.add('hidden');
    document.body.style.overflow = '';
  }

  function openSheet(kind) {
    const sheet = document.getElementById('mobileSheet');
    const title = document.getElementById('sheetTitle');
    const body = document.getElementById('sheetBody');
    if (!sheet || !title || !body) return;

    if (kind === 'categories') {
      title.textContent = 'Categories';
      body.innerHTML = `
        <div class="sheet-cat-grid">
          ${Object.entries(CATEGORY_LABELS)
            .map(
              ([k, label]) =>
                `<button class="sheet-cat-btn ${activeCategory === k ? 'active' : ''}" data-scat="${esc(k)}">${esc(label)}</button>`
            )
            .join('')}
        </div>
      `;
      body.querySelectorAll('.sheet-cat-btn').forEach((btn) => {
        btn.addEventListener('click', () => {
          activeCategory = btn.dataset.scat || 'all';
          document.querySelectorAll('.nav-pill').forEach((b) =>
            b.classList.toggle('active', b.dataset.category === activeCategory)
          );
          renderGrid();
          setMobileTab('news');
          closeSheet();
        });
      });
    } else if (kind === 'notifications') {
      title.textContent = 'Breaking Updates';
      const items = allArticles.filter((a) => a.isBreaking || a.isTrending).slice(0, 8);
      const list = items.length ? items : allArticles.slice(0, 6);
      body.innerHTML = list.length
        ? list
            .map(
              (a) =>
                `<div class="sheet-notif-item" data-nid="${esc(a.id)}"><h4>${esc(titleOf(a))}</h4><span>${esc(CATEGORY_LABELS[catOf(a)] || catOf(a))} • ${esc(a.publishedAt || 'Just now')}</span></div>`
            )
            .join('')
        : '<p style="color:#a1a1aa;text-align:center;padding:24px;">No breaking updates yet.</p>';
      body.querySelectorAll('.sheet-notif-item').forEach((el) => {
        el.addEventListener('click', () => {
          const found = allArticles.find((a) => String(a.id) === el.dataset.nid);
          closeSheet();
          if (found) openArticleModal(found);
        });
      });
    } else {
      title.textContent = 'Prime Kerala 24x7';
      body.innerHTML = `
        <div style="text-align:center;padding:10px 4px 16px;">
          <img src="./assets/pk24_official_logo.png" alt="Prime Kerala 24x7" style="height:48px;margin-bottom:12px;" />
          <p style="font-size:13.5px;color:#d4d4d8;margin-bottom:16px;">Manage news, AI posters, video shorts, and live publishing from one unified Studio &amp; CMS login.</p>
          <a href="https://studio.primekerala24x7.com" target="_blank" rel="noopener" class="read-btn" style="margin:0 auto;">Open Studio &amp; CMS Login →</a>
        </div>
      `;
    }
    sheet.classList.remove('hidden');
    document.body.style.overflow = 'hidden';
  }

  function closeModals() {
    document.getElementById('articleModal')?.classList.add('hidden');
    const videoModal = document.getElementById('videoModal');
    if (videoModal) {
      videoModal.classList.add('hidden');
      const v = videoModal.querySelector('video');
      if (v) v.pause();
    }
    closeSheet();
    document.body.style.overflow = '';
  }

  window.__pk24Fallback = fallbackPosterHtml;

  async function init() {
    document.getElementById('yearText').textContent = String(new Date().getFullYear());

    document.querySelectorAll('.nav-pill').forEach((btn) => {
      btn.addEventListener('click', () => {
        activeCategory = btn.dataset.category || 'all';
        document.querySelectorAll('.nav-pill').forEach((b) =>
          b.classList.toggle('active', b.dataset.category === activeCategory)
        );
        renderGrid();
      });
    });

    const searchInput = document.getElementById('searchInput');
    if (searchInput) {
      searchInput.addEventListener('input', (e) => {
        searchQuery = e.target.value || '';
        renderGrid();
      });
    }

    document.getElementById('modalClose')?.addEventListener('click', closeModals);
    document.getElementById('modalBackdrop')?.addEventListener('click', closeModals);
    document.getElementById('videoClose')?.addEventListener('click', closeModals);
    document.getElementById('videoBackdrop')?.addEventListener('click', closeModals);
    document.getElementById('sheetClose')?.addEventListener('click', closeSheet);
    document.getElementById('sheetBackdrop')?.addEventListener('click', closeSheet);
    document.addEventListener('keydown', (e) => {
      if (e.key === 'Escape') closeModals();
    });

    // Mobile slide tabs: News (default) | Videos
    setMobileTab('news');
    document.getElementById('tabNewsBtn')?.addEventListener('click', () => setMobileTab('news'));
    document.getElementById('tabVideosBtn')?.addEventListener('click', () => setMobileTab('videos'));

    // Touch swipe left/right between News and Videos on mobile
    let touchStartX = 0;
    let touchStartY = 0;
    document.addEventListener('touchstart', (e) => {
      if (window.innerWidth > 820) return;
      touchStartX = e.changedTouches[0].clientX;
      touchStartY = e.changedTouches[0].clientY;
    }, { passive: true });
    document.addEventListener('touchend', (e) => {
      if (window.innerWidth > 820) return;
      const dx = e.changedTouches[0].clientX - touchStartX;
      const dy = e.changedTouches[0].clientY - touchStartY;
      if (Math.abs(dx) > 70 && Math.abs(dx) > Math.abs(dy) * 1.6) {
        if (dx < 0 && mobileTab === 'news') setMobileTab('videos');
        if (dx > 0 && mobileTab === 'videos') setMobileTab('news');
      }
    }, { passive: true });

    // Mobile bottom navigation bar (5 tabs matching previous app)
    document.querySelectorAll('.bnav-btn').forEach((btn) => {
      btn.addEventListener('click', () => {
        const id = btn.dataset.bnav;
        setBottomNavActive(id);
        if (id === 'home') {
          activeCategory = 'all';
          renderGrid();
          setMobileTab('news');
        } else if (id === 'video') {
          setMobileTab('videos');
        } else if (id === 'categories' || id === 'notifications' || id === 'profile') {
          openSheet(id);
        }
      });
    });

    try {
      const [artRes, shortsRes, mktRes] = await Promise.allSettled([
        fetch('/api/articles').then((r) => (r.ok ? r.json() : [])),
        fetch('/api/shorts').then((r) => (r.ok ? r.json() : [])),
        fetch('/api/markets').then((r) => (r.ok ? r.json() : null)),
      ]);

      allArticles = artRes.status === 'fulfilled' && Array.isArray(artRes.value) ? artRes.value : [];
      const breakingCount = allArticles.filter((a) => a.isBreaking || a.isTrending).length;
      const badge = document.getElementById('notifBadge');
      if (badge && breakingCount > 0) {
        badge.textContent = String(Math.min(breakingCount, 9));
        badge.classList.remove('hidden');
      }
      renderTicker(allArticles);
      renderGrid();

      if (shortsRes.status === 'fulfilled' && Array.isArray(shortsRes.value)) {
        allShorts = shortsRes.value;
        renderShorts(allShorts);
      }
      if (mktRes.status === 'fulfilled' && mktRes.value) {
        renderMarkets(mktRes.value);
      }
    } catch {
      const grid = document.getElementById('articlesGrid');
      if (grid) grid.innerHTML = `<div class="empty-state">വാർത്തകൾ ലഭ്യമാക്കാൻ കഴിഞ്ഞില്ല. ദയവായി പേജ് റീലോഡ് ചെയ്യുക.</div>`;
    }
  }

  document.addEventListener('DOMContentLoaded', init);
})();
