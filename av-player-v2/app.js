(() => {
  'use strict';

  const ALLOWED_DOMAINS = ['supjav.com'];
  const HOME_URL = 'https://supjav.com/';
  const SANDBOX_STRICT = 'allow-scripts allow-same-origin allow-forms allow-presentation';

  const $ = (id) => document.getElementById(id);

  let currentUrl = HOME_URL;
  // 動画プレイヤーが sandbox 属性を検知して拒否するため、初期状態は無制限（sandboxなし）
  let strictSandbox = false;
  let toastTimer = null;
  let swReg = null;

  function showToast(msg) {
    const el = $('toast');
    el.textContent = msg;
    el.hidden = false;
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => {
      el.hidden = true;
    }, 1500);
  }

  function isAllowedUrl(urlObj) {
    if (urlObj.protocol !== 'https:' && urlObj.protocol !== 'http:') return false;
    const host = urlObj.hostname.toLowerCase();
    return ALLOWED_DOMAINS.some((d) => host === d || host.endsWith('.' + d));
  }

  function parseInputUrl(raw) {
    const trimmed = String(raw || '').trim();
    if (!trimmed) return null;
    const candidate = /^[a-z][a-z0-9+.-]*:/i.test(trimmed) ? trimmed : `https://${trimmed}`;
    try {
      return new URL(candidate);
    } catch (_) {
      return null;
    }
  }

  function updateUiState() {
    $('currentUrlLabel').textContent = currentUrl;
    $('urlInput').value = currentUrl;
    $('openExternalBtn').href = currentUrl;

    const badge = $('sandboxBadge');
    const toggleBtn = $('sandboxToggleBtn');
    if (strictSandbox) {
      badge.textContent = 'sandbox制限: ON';
      badge.classList.add('restricted');
      toggleBtn.textContent = 'sandbox制限: ON';
    } else {
      badge.textContent = '通常 (sandboxなし)';
      badge.classList.remove('restricted');
      toggleBtn.textContent = 'sandbox制限: OFF';
    }
  }

  function mountFrame(targetUrl) {
    const host = $('frameHost');
    host.innerHTML = '';

    const iframe = document.createElement('iframe');
    iframe.className = 'viewer-frame';
    iframe.title = 'AV player';
    iframe.setAttribute('allow', 'autoplay; fullscreen; picture-in-picture; encrypted-media');
    iframe.setAttribute('allowfullscreen', '');
    iframe.setAttribute('webkitallowfullscreen', '');
    iframe.setAttribute('referrerpolicy', 'no-referrer-when-downgrade');

    if (strictSandbox) {
      // 手動でONにしたときのみ sandbox を付与（プレイヤーによっては再生拒否される）
      iframe.setAttribute('sandbox', SANDBOX_STRICT);
    }

    iframe.src = targetUrl;
    host.appendChild(iframe);
  }

  function openUrl(rawUrl, silent) {
    const parsed = parseInputUrl(rawUrl);
    if (!parsed) {
      showToast('遮断: 不正なURL');
      return false;
    }
    if (!isAllowedUrl(parsed)) {
      const target = parsed.hostname || parsed.protocol.replace(':', '');
      showToast(`遮断: ${target}`);
      return false;
    }
    currentUrl = parsed.href;
    updateUiState();
    mountFrame(currentUrl);
    if (!silent) showToast('読み込み中');
    return true;
  }

  function setPanelOpen(open) {
    $('controlPanel').hidden = !open;
    $('panelBackdrop').hidden = !open;
    $('menuToggle').setAttribute('aria-expanded', String(open));
    if (open) {
      updateUiState();
    }
  }

  function registerServiceWorker() {
    if (!('serviceWorker' in navigator)) return;
    navigator.serviceWorker.register('./sw.js', { scope: './' })
      .then((reg) => {
        swReg = reg;
      })
      .catch(() => {});
  }

  function bindEvents() {
    $('menuToggle').addEventListener('click', () => {
      const willOpen = $('controlPanel').hidden;
      setPanelOpen(willOpen);
    });

    $('closePanel').addEventListener('click', () => setPanelOpen(false));
    $('panelBackdrop').addEventListener('click', () => setPanelOpen(false));

    $('goUrlBtn').addEventListener('click', () => {
      if (openUrl($('urlInput').value, false)) {
        setPanelOpen(false);
      }
    });

    $('urlInput').addEventListener('keydown', (e) => {
      if (e.key === 'Enter') {
        e.preventDefault();
        if (openUrl($('urlInput').value, false)) {
          setPanelOpen(false);
        }
      }
    });

    $('homeBtn').addEventListener('click', () => {
      openUrl(HOME_URL, false);
      setPanelOpen(false);
    });

    $('reloadBtn').addEventListener('click', () => {
      mountFrame(currentUrl);
      setPanelOpen(false);
      showToast('再読込');
    });

    $('sandboxToggleBtn').addEventListener('click', () => {
      strictSandbox = !strictSandbox;
      updateUiState();
      mountFrame(currentUrl);
      showToast(strictSandbox ? 'sandbox制限ON' : '通常表示（sandboxなし）');
    });

    $('updateSwBtn').addEventListener('click', async () => {
      if (!swReg) {
        showToast('Service Worker未登録');
        return;
      }
      try {
        await swReg.update();
        if (swReg.waiting) {
          swReg.waiting.postMessage({ type: 'SKIP_WAITING' });
          showToast('更新を適用しました');
          setTimeout(() => location.reload(), 500);
        } else {
          showToast('最新です');
        }
      } catch (_) {
        showToast('更新確認に失敗');
      }
    });
  }

  bindEvents();
  updateUiState();
  mountFrame(HOME_URL);
  registerServiceWorker();
})();
