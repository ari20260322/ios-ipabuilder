(() => {
  'use strict';

  const STORAGE_KEY = 'pwa-test:state';
  const APP_SLUG = 'pwa-test';
  const SCHEMA_VERSION = 1;
  const APP_VERSION = '1.0.0';

  const DEFAULT_STATE = {
    schemaVersion: SCHEMA_VERSION,
    count: 0,
    memo: '',
    soundEnabled: true,
    updatedAt: null,
  };

  let state = loadState();
  let audioCtx = null;
  let swReg = null;
  let toastTimer = null;
  let reloading = false;

  const $ = (id) => document.getElementById(id);

  function loadState() {
    try {
      const raw = localStorage.getItem(STORAGE_KEY);
      if (!raw) return { ...DEFAULT_STATE };
      const parsed = JSON.parse(raw);
      return {
        schemaVersion: SCHEMA_VERSION,
        count: Number.isFinite(Number(parsed.count)) ? Math.trunc(Number(parsed.count)) : 0,
        memo: typeof parsed.memo === 'string' ? parsed.memo : '',
        soundEnabled: parsed.soundEnabled !== false,
        updatedAt: typeof parsed.updatedAt === 'string' ? parsed.updatedAt : null,
      };
    } catch (_) {
      return { ...DEFAULT_STATE };
    }
  }

  function saveState() {
    state.schemaVersion = SCHEMA_VERSION;
    state.updatedAt = formatNow();
    try {
      localStorage.setItem(STORAGE_KEY, JSON.stringify(state));
    } catch (err) {
      showToast(`保存に失敗しました: ${err.message}`);
    }
    render();
  }

  function formatNow() {
    const d = new Date();
    const pad = (n) => String(n).padStart(2, '0');
    return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())} ${pad(d.getHours())}:${pad(d.getMinutes())}:${pad(d.getSeconds())}`;
  }

  function showToast(message) {
    const el = $('toast');
    el.textContent = message;
    el.classList.add('show');
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => el.classList.remove('show'), 2200);
  }

  function setBadge(el, text, kind) {
    el.textContent = text;
    el.className = 'badge' + (kind ? ` ${kind}` : '');
  }

  function render() {
    $('countValue').textContent = String(state.count);
    $('lastSaved').textContent = state.updatedAt ? `最終保存: ${state.updatedAt}` : '未保存';
    if (document.activeElement !== $('memoInput')) {
      $('memoInput').value = state.memo;
    }
    $('soundEnabled').checked = state.soundEnabled;
  }

  function updateNetworkStatus() {
    if (navigator.onLine) {
      setBadge($('netStatus'), 'オンライン', 'ok');
    } else {
      setBadge($('netStatus'), 'オフライン', 'warn');
    }
  }

  function updateDisplayMode() {
    const standalone =
      window.matchMedia('(display-mode: standalone)').matches ||
      window.navigator.standalone === true;
    if (standalone) {
      setBadge($('modeStatus'), 'ホーム画面アプリ', 'ok');
    } else {
      setBadge($('modeStatus'), 'ブラウザ表示', 'warn');
    }
  }

  function playTone(freq = 660, duration = 0.09) {
    if (!state.soundEnabled) return;
    try {
      const AC = window.AudioContext || window.webkitAudioContext;
      if (!AC) return;
      if (!audioCtx) audioCtx = new AC();
      if (audioCtx.state === 'suspended') audioCtx.resume();

      const now = audioCtx.currentTime;
      const osc = audioCtx.createOscillator();
      const gain = audioCtx.createGain();
      osc.type = 'sine';
      osc.frequency.setValueAtTime(freq, now);
      gain.gain.setValueAtTime(0.001, now);
      gain.gain.exponentialRampToValueAtTime(0.14, now + 0.01);
      gain.gain.exponentialRampToValueAtTime(0.001, now + duration);
      osc.connect(gain);
      gain.connect(audioCtx.destination);
      osc.start(now);
      osc.stop(now + duration + 0.02);
    } catch (_) {
      // Ignore audio errors
    }
  }

  function getShareUrl() {
    const url = new URL(window.location.href);
    url.searchParams.set('c', String(state.count));
    return url.toString();
  }

  function checkSharedParam() {
    const url = new URL(window.location.href);
    const raw = url.searchParams.get('c');
    if (raw === null) return;
    const sharedCount = Number(raw);
    if (!Number.isFinite(sharedCount)) return;
    const n = Math.trunc(sharedCount);

    $('sharedBannerText').textContent = `共有URLの値（c=${n}）で開かれました`;
    $('sharedBanner').hidden = false;
    $('applySharedBtn').onclick = () => {
      state.count = n;
      saveState();
      playTone(880, 0.12);
      $('sharedBanner').hidden = true;
      url.searchParams.delete('c');
      history.replaceState(null, '', url.toString());
      showToast(`共有値 ${n} を反映しました`);
    };
  }

  function querySwInfo(worker) {
    if (!worker) return;
    const ch = new MessageChannel();
    ch.port1.onmessage = (e) => {
      if (e.data && e.data.cacheName) {
        $('cacheLabel').textContent = e.data.cacheName;
      }
    };
    worker.postMessage({ type: 'GET_INFO' }, [ch.port2]);
  }

  async function registerSw() {
    if (!('serviceWorker' in navigator)) {
      setBadge($('swStatus'), '非対応', 'err');
      return;
    }
    try {
      swReg = await navigator.serviceWorker.register('./sw.js', { scope: './' });
      const active = swReg.active || swReg.installing || swReg.waiting;
      if (swReg.active) {
        setBadge($('swStatus'), '有効 (Active)', 'ok');
        querySwInfo(swReg.active);
      } else {
        setBadge($('swStatus'), '登録中...', 'warn');
      }

      if (swReg.waiting && navigator.serviceWorker.controller) {
        $('updateBanner').hidden = false;
      }

      swReg.addEventListener('updatefound', () => {
        const next = swReg.installing;
        if (!next) return;
        next.addEventListener('statechange', () => {
          if (next.state === 'installed' && navigator.serviceWorker.controller) {
            $('updateBanner').hidden = false;
          } else if (next.state === 'activated') {
            setBadge($('swStatus'), '有効 (Active)', 'ok');
            querySwInfo(next);
          }
        });
      });

      if (active) {
        active.addEventListener('statechange', () => {
          if (swReg.active) {
            setBadge($('swStatus'), '有効 (Active)', 'ok');
            querySwInfo(swReg.active);
          }
        });
      }

      navigator.serviceWorker.addEventListener('controllerchange', () => {
        if (reloading) return;
        reloading = true;
        window.location.reload();
      });
    } catch (err) {
      setBadge($('swStatus'), '登録失敗', 'err');
      showToast(`SW登録失敗: ${err.message}`);
    }
  }

  $('incBtn').addEventListener('click', () => {
    state.count += 1;
    saveState();
    playTone(660, 0.08);
  });

  $('decBtn').addEventListener('click', () => {
    state.count -= 1;
    saveState();
    playTone(440, 0.08);
  });

  $('resetCountBtn').addEventListener('click', () => {
    state.count = 0;
    saveState();
    playTone(330, 0.1);
    showToast('カウントを0に戻しました');
  });

  $('soundEnabled').addEventListener('change', (e) => {
    state.soundEnabled = e.target.checked;
    saveState();
  });

  $('soundTestBtn').addEventListener('click', () => {
    playTone(587.33, 0.09);
    setTimeout(() => playTone(880, 0.14), 100);
    showToast(state.soundEnabled ? 'テスト音を再生しました' : '音OFFになっています');
  });

  $('saveMemoBtn').addEventListener('click', () => {
    state.memo = $('memoInput').value;
    saveState();
    playTone(784, 0.08);
    showToast('メモを保存しました');
  });

  $('clearMemoBtn').addEventListener('click', () => {
    $('memoInput').value = '';
    state.memo = '';
    saveState();
    showToast('メモを消去しました');
  });

  $('shareBtn').addEventListener('click', async () => {
    const shareUrl = getShareUrl();
    if (navigator.share) {
      try {
        await navigator.share({
          title: 'PWA Test',
          text: `PWA Test (count=${state.count})`,
          url: shareUrl,
        });
        showToast('共有シートを開きました');
        return;
      } catch (err) {
        if (err && err.name === 'AbortError') return;
      }
    }
    try {
      await navigator.clipboard.writeText(shareUrl);
      showToast('共有URLをコピーしました');
    } catch (_) {
      prompt('このURLをコピーしてください:', shareUrl);
    }
  });

  $('copyUrlBtn').addEventListener('click', async () => {
    const shareUrl = getShareUrl();
    try {
      await navigator.clipboard.writeText(shareUrl);
      showToast('URLをコピーしました');
    } catch (_) {
      prompt('このURLをコピーしてください:', shareUrl);
    }
  });

  $('checkUpdateBtn').addEventListener('click', async () => {
    if (!swReg) {
      showToast('Service Worker未登録です');
      return;
    }
    try {
      await swReg.update();
      showToast('更新を確認しました');
    } catch (err) {
      showToast(`更新確認エラー: ${err.message}`);
    }
  });

  $('reloadBtn').addEventListener('click', () => {
    if (swReg && swReg.waiting) {
      swReg.waiting.postMessage({ type: 'SKIP_WAITING' });
      setTimeout(() => {
        if (!reloading) {
          reloading = true;
          window.location.reload();
        }
      }, 600);
    } else {
      window.location.reload();
    }
  });

  $('exportBtn').addEventListener('click', () => {
    const payload = {
      app: APP_SLUG,
      version: APP_VERSION,
      exportedAt: formatNow(),
      state,
    };
    const blob = new Blob([JSON.stringify(payload, null, 2)], { type: 'application/json' });
    const a = document.createElement('a');
    a.href = URL.createObjectURL(blob);
    a.download = `${APP_SLUG}-backup.json`;
    a.click();
    setTimeout(() => URL.revokeObjectURL(a.href), 1000);
    showToast('JSONを書き出しました');
  });

  $('importInput').addEventListener('change', async (e) => {
    const file = e.target.files?.[0];
    e.target.value = '';
    if (!file) return;
    try {
      const parsed = JSON.parse(await file.text());
      const src = parsed && parsed.state ? parsed.state : parsed;
      if (parsed && parsed.app && parsed.app !== APP_SLUG) {
        showToast('別アプリのバックアップです');
        return;
      }
      state = {
        schemaVersion: SCHEMA_VERSION,
        count: Number.isFinite(Number(src.count)) ? Math.trunc(Number(src.count)) : 0,
        memo: typeof src.memo === 'string' ? src.memo : '',
        soundEnabled: src.soundEnabled !== false,
        updatedAt: formatNow(),
      };
      $('memoInput').value = state.memo;
      saveState();
      showToast('JSONから復元しました');
    } catch (err) {
      showToast(`復元エラー: ${err.message}`);
    }
  });

  window.addEventListener('online', updateNetworkStatus);
  window.addEventListener('offline', updateNetworkStatus);

  render();
  updateNetworkStatus();
  updateDisplayMode();
  checkSharedParam();
  registerSw();
})();
