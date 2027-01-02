(() => {
  'use strict';

  const APP_VERSION = '1.0.0';
  const CACHE_VERSION = 'v1';
  const STORAGE_KEY = 'reversi:state';
  const SIZE = 8;
  const EMPTY = 0;
  const BLACK = 1;
  const WHITE = 2;

  const DIRS = [
    [-1, -1], [0, -1], [1, -1],
    [-1,  0],          [1,  0],
    [-1,  1], [0,  1], [1,  1]
  ];

  const STARS = new Set(['2,2', '2,6', '6,2', '6,6']);

  const DEFAULT_SETTINGS = {
    firstPlayer: BLACK,
    showGuide: true,
    showFlipCount: false,
    faceToFace: false,
    theme: 'classic',
    sound: true
  };

  let swReg = null;
  let audioCtx = null;
  let toastTimer = null;
  let gameOverTimer = null;
  let confettiRaf = null;
  let resultHiddenByUser = false;

  let state = createInitialState(DEFAULT_SETTINGS);
  let cells = [];

  // DOM References
  const appEl = document.getElementById('app');
  const boardAreaEl = document.getElementById('boardArea');
  const boardFrameEl = document.getElementById('boardFrame');
  const boardEl = document.getElementById('board');
  const blackCardEl = document.getElementById('blackCard');
  const whiteCardEl = document.getElementById('whiteCard');
  const blackScoreEl = document.getElementById('blackScore');
  const whiteScoreEl = document.getElementById('whiteScore');
  const blackTurnEl = document.getElementById('blackTurn');
  const whiteTurnEl = document.getElementById('whiteTurn');
  const undoBtn = document.getElementById('undoBtn');
  const passBtn = document.getElementById('passBtn');
  const passBtnLabel = document.getElementById('passBtnLabel');
  const resetBtn = document.getElementById('resetBtn');
  const settingsBtn = document.getElementById('settingsBtn');
  const passBannerEl = document.getElementById('passBanner');
  const passBannerTextEl = document.getElementById('passBannerText');
  const passBannerBtn = document.getElementById('passBannerBtn');
  const showResultBtn = document.getElementById('showResultBtn');
  const toastEl = document.getElementById('toast');

  const resultModal = document.getElementById('resultModal');
  const resultWinnerDisc = document.getElementById('resultWinnerDisc');
  const resultTitle = document.getElementById('resultTitle');
  const resultReason = document.getElementById('resultReason');
  const resultBlack = document.getElementById('resultBlack');
  const resultWhite = document.getElementById('resultWhite');
  const rematchBtn = document.getElementById('rematchBtn');
  const resultUndoBtn = document.getElementById('resultUndoBtn');
  const peekBoardBtn = document.getElementById('peekBoardBtn');
  const confettiCanvas = document.getElementById('confettiCanvas');

  const confirmResetModal = document.getElementById('confirmResetModal');
  const cancelResetBtn = document.getElementById('cancelResetBtn');
  const confirmResetBtn = document.getElementById('confirmResetBtn');

  const settingsModal = document.getElementById('settingsModal');
  const closeSettingsBtn = document.getElementById('closeSettingsBtn');
  const toggleGuide = document.getElementById('toggleGuide');
  const toggleFlipCount = document.getElementById('toggleFlipCount');
  const toggleFaceToFace = document.getElementById('toggleFaceToFace');
  const toggleSound = document.getElementById('toggleSound');
  const versionText = document.getElementById('versionText');
  const updateBtn = document.getElementById('updateBtn');

  // ---------- Pure Game Logic ----------
  function opponent(player) {
    return player === BLACK ? WHITE : BLACK;
  }

  function playerLabel(player) {
    return player === BLACK ? '黒' : '白';
  }

  function makeInitialBoard() {
    const b = Array.from({ length: SIZE }, () => Array(SIZE).fill(EMPTY));
    b[3][3] = WHITE;
    b[3][4] = BLACK;
    b[4][3] = BLACK;
    b[4][4] = WHITE;
    return b;
  }

  function cloneBoard(b) {
    return b.map((row) => row.slice());
  }

  function createInitialState(settings) {
    const safeSettings = Object.assign({}, DEFAULT_SETTINGS, settings || {});
    return {
      board: makeInitialBoard(),
      turn: safeSettings.firstPlayer === WHITE ? WHITE : BLACK,
      lastMove: null,
      history: [],
      gameOver: false,
      winner: null,
      endReason: '',
      mustPass: false,
      settings: safeSettings
    };
  }

  function inBounds(r, c) {
    return r >= 0 && r < SIZE && c >= 0 && c < SIZE;
  }

  function getFlips(board, r, c, player) {
    if (!inBounds(r, c) || board[r][c] !== EMPTY) return [];
    const opp = opponent(player);
    const allFlips = [];
    for (let i = 0; i < DIRS.length; i++) {
      const dc = DIRS[i][0];
      const dr = DIRS[i][1];
      let nr = r + dr;
      let nc = c + dc;
      const line = [];
      while (inBounds(nr, nc) && board[nr][nc] === opp) {
        line.push([nr, nc]);
        nr += dr;
        nc += dc;
      }
      if (line.length > 0 && inBounds(nr, nc) && board[nr][nc] === player) {
        for (let j = 0; j < line.length; j++) allFlips.push(line[j]);
      }
    }
    return allFlips;
  }

  function getLegalMoves(board, player) {
    const map = new Map();
    for (let r = 0; r < SIZE; r++) {
      for (let c = 0; c < SIZE; c++) {
        const flips = getFlips(board, r, c, player);
        if (flips.length > 0) {
          map.set(r * SIZE + c, flips);
        }
      }
    }
    return map;
  }

  function countDiscs(board) {
    let black = 0;
    let white = 0;
    for (let r = 0; r < SIZE; r++) {
      for (let c = 0; c < SIZE; c++) {
        if (board[r][c] === BLACK) black++;
        else if (board[r][c] === WHITE) white++;
      }
    }
    return { black, white, total: black + white };
  }

  function evaluateEnd(board, black, white, bothBlocked) {
    let reason = '';
    if (black === 0) reason = '黒の石がなくなりました';
    else if (white === 0) reason = '白の石がなくなりました';
    else if (black + white === SIZE * SIZE) reason = '64マスすべて埋まりました';
    else if (bothBlocked) reason = 'どちらも置ける場所がありません';

    let winner = 0;
    if (black > white) winner = BLACK;
    else if (white > black) winner = WHITE;
    return { winner, reason };
  }

  function snapshot() {
    return {
      board: cloneBoard(state.board),
      turn: state.turn,
      lastMove: state.lastMove ? { r: state.lastMove.r, c: state.lastMove.c } : null,
      gameOver: state.gameOver,
      winner: state.winner,
      endReason: state.endReason,
      mustPass: state.mustPass
    };
  }

  // ---------- Persistence ----------
  function saveState() {
    try {
      localStorage.setItem(STORAGE_KEY, JSON.stringify(state));
    } catch (_) {
      // Ignore storage quota errors
    }
  }

  function isValidBoard(b) {
    if (!Array.isArray(b) || b.length !== SIZE) return false;
    for (let r = 0; r < SIZE; r++) {
      if (!Array.isArray(b[r]) || b[r].length !== SIZE) return false;
      for (let c = 0; c < SIZE; c++) {
        if (b[r][c] !== EMPTY && b[r][c] !== BLACK && b[r][c] !== WHITE) return false;
      }
    }
    return true;
  }

  function loadState() {
    try {
      const raw = localStorage.getItem(STORAGE_KEY);
      if (!raw) return null;
      const parsed = JSON.parse(raw);
      if (!parsed || !isValidBoard(parsed.board)) return null;
      const settings = Object.assign({}, DEFAULT_SETTINGS, parsed.settings || {});
      settings.firstPlayer = settings.firstPlayer === WHITE ? WHITE : BLACK;
      settings.theme = settings.theme === 'slate' ? 'slate' : 'classic';
      settings.showGuide = Boolean(settings.showGuide);
      settings.showFlipCount = Boolean(settings.showFlipCount);
      settings.faceToFace = Boolean(settings.faceToFace);
      settings.sound = Boolean(settings.sound);

      const turn = parsed.turn === WHITE ? WHITE : BLACK;
      const history = Array.isArray(parsed.history) ? parsed.history.slice(-128) : [];
      const loaded = {
        board: parsed.board,
        turn,
        lastMove: parsed.lastMove && inBounds(parsed.lastMove.r, parsed.lastMove.c)
          ? { r: parsed.lastMove.r, c: parsed.lastMove.c }
          : null,
        history,
        gameOver: Boolean(parsed.gameOver),
        winner: parsed.winner ?? null,
        endReason: typeof parsed.endReason === 'string' ? parsed.endReason : '',
        mustPass: Boolean(parsed.mustPass),
        settings
      };

      // Re-validate pass / game-over state safely
      const counts = countDiscs(loaded.board);
      const curMoves = getLegalMoves(loaded.board, loaded.turn);
      const oppMoves = getLegalMoves(loaded.board, opponent(loaded.turn));
      if (counts.black === 0 || counts.white === 0 || counts.total === SIZE * SIZE || (curMoves.size === 0 && oppMoves.size === 0)) {
        const res = evaluateEnd(loaded.board, counts.black, counts.white, curMoves.size === 0 && oppMoves.size === 0);
        loaded.gameOver = true;
        loaded.winner = res.winner;
        loaded.endReason = res.reason;
        loaded.mustPass = false;
      } else {
        loaded.gameOver = false;
        loaded.mustPass = curMoves.size === 0;
      }
      return loaded;
    } catch (_) {
      return null;
    }
  }

  // ---------- Sound (Web Audio API) ----------
  function ensureAudio() {
    if (!state.settings.sound) return null;
    if (!audioCtx) {
      const AC = window.AudioContext || window.webkitAudioContext;
      if (!AC) return null;
      audioCtx = new AC();
    }
    if (audioCtx.state === 'suspended') {
      audioCtx.resume().catch(() => {});
    }
    return audioCtx;
  }

  function playTone(freq, endFreq, duration, gainVal, type, startDelay) {
    const ctx = ensureAudio();
    if (!ctx) return;
    const t0 = ctx.currentTime + (startDelay || 0);
    const osc = ctx.createOscillator();
    const gain = ctx.createGain();
    osc.type = type || 'triangle';
    osc.frequency.setValueAtTime(freq, t0);
    if (endFreq && endFreq !== freq) {
      osc.frequency.exponentialRampToValueAtTime(Math.max(40, endFreq), t0 + duration);
    }
    gain.gain.setValueAtTime(0.0001, t0);
    gain.gain.linearRampToValueAtTime(gainVal, t0 + 0.006);
    gain.gain.exponentialRampToValueAtTime(0.0001, t0 + duration);
    osc.connect(gain);
    gain.connect(ctx.destination);
    osc.start(t0);
    osc.stop(t0 + duration + 0.02);
  }

  function playPlaceAndFlip(flipCount) {
    if (!state.settings.sound) return;
    playTone(210, 95, 0.075, 0.16, 'triangle', 0);
    playTone(540, 260, 0.03, 0.07, 'sine', 0);
    const ticks = Math.min(flipCount, 6);
    for (let i = 0; i < ticks; i++) {
      playTone(420 + i * 38, 220, 0.045, 0.055, 'triangle', 0.07 + i * 0.055);
    }
  }

  function playPassSound() {
    if (!state.settings.sound) return;
    playTone(320, 280, 0.1, 0.09, 'sine', 0);
    playTone(240, 200, 0.14, 0.09, 'sine', 0.09);
  }

  function playFinishSound(isDraw) {
    if (!state.settings.sound) return;
    if (isDraw) {
      playTone(392, 392, 0.18, 0.09, 'triangle', 0.02);
      playTone(392, 392, 0.28, 0.09, 'triangle', 0.18);
    } else {
      playTone(523.25, 523.25, 0.14, 0.1, 'triangle', 0.02);
      playTone(659.25, 659.25, 0.14, 0.1, 'triangle', 0.13);
      playTone(783.99, 783.99, 0.34, 0.11, 'triangle', 0.24);
    }
  }

  // ---------- Toast ----------
  function showToast(msg, durationMs) {
    if (toastTimer) clearTimeout(toastTimer);
    toastEl.textContent = msg;
    toastEl.hidden = false;
    toastTimer = setTimeout(() => {
      toastEl.hidden = true;
    }, durationMs || 1800);
  }

  // ---------- Exact Square Board Sizing ----------
  function updateBoardSize() {
    const w = boardAreaEl.clientWidth;
    const h = boardAreaEl.clientHeight;
    if (w > 0 && h > 0) {
      const sz = Math.max(120, Math.floor(Math.min(w, h) - 2));
      boardFrameEl.style.setProperty('--board-size', sz + 'px');
    }
  }

  // ---------- Board DOM Construction & Incremental Render ----------
  function buildBoardDOM() {
    boardEl.innerHTML = '';
    cells = [];
    for (let r = 0; r < SIZE; r++) {
      for (let c = 0; c < SIZE; c++) {
        const idx = r * SIZE + c;
        const btn = document.createElement('button');
        btn.type = 'button';
        btn.className = 'cell';
        if ((r + c) % 2 === 1) btn.classList.add('alt');
        if (STARS.has(r + ',' + c)) btn.classList.add('has-star');
        btn.dataset.r = String(r);
        btn.dataset.c = String(c);
        btn.setAttribute('role', 'gridcell');
        btn.setAttribute('aria-label', `${r + 1}行${c + 1}列`);

        const hint = document.createElement('span');
        hint.className = 'legal-hint';
        hint.hidden = true;
        btn.appendChild(hint);

        btn.addEventListener('click', () => onCellTap(r, c));
        boardEl.appendChild(btn);
        cells.push({ btn, hint, disc: null, discInner: null, idx });
      }
    }
  }

  function ensureDiscElement(cell) {
    if (cell.disc) return cell.disc;
    const disc = document.createElement('div');
    disc.className = 'disc';
    const inner = document.createElement('div');
    inner.className = 'disc-inner';
    const faceB = document.createElement('div');
    faceB.className = 'disc-face face-black';
    const faceW = document.createElement('div');
    faceW.className = 'disc-face face-white';
    inner.appendChild(faceB);
    inner.appendChild(faceW);
    disc.appendChild(inner);
    cell.btn.appendChild(disc);
    cell.disc = disc;
    cell.discInner = inner;
    return disc;
  }

  function render(options) {
    const opts = options || {};
    const skipAnim = Boolean(opts.skipAnim);
    const placedPos = opts.placedPos || null;
    const flippedDelayMap = opts.flippedDelayMap || null;

    if (skipAnim) {
      boardEl.classList.add('no-anim');
    }

    // Apply settings attributes
    appEl.dataset.theme = state.settings.theme;
    appEl.dataset.face = state.settings.faceToFace ? 'on' : 'off';
    boardEl.dataset.turn = String(state.turn);
    boardEl.classList.toggle('show-count', state.settings.showFlipCount);

    const legalMoves = state.gameOver ? new Map() : getLegalMoves(state.board, state.turn);
    const counts = countDiscs(state.board);

    // Scores & Turn indicators
    blackScoreEl.textContent = String(counts.black);
    whiteScoreEl.textContent = String(counts.white);

    const blackTurnActive = !state.gameOver && state.turn === BLACK;
    const whiteTurnActive = !state.gameOver && state.turn === WHITE;
    blackCardEl.classList.toggle('is-turn', blackTurnActive);
    whiteCardEl.classList.toggle('is-turn', whiteTurnActive);
    blackCardEl.classList.toggle('is-pass-needed', blackTurnActive && state.mustPass);
    whiteCardEl.classList.toggle('is-pass-needed', whiteTurnActive && state.mustPass);

    blackTurnEl.textContent = state.mustPass && state.turn === BLACK ? 'パス' : '手番';
    whiteTurnEl.textContent = state.mustPass && state.turn === WHITE ? 'パス' : '手番';

    // Cells & Discs
    for (let r = 0; r < SIZE; r++) {
      for (let c = 0; c < SIZE; c++) {
        const idx = r * SIZE + c;
        const cell = cells[idx];
        const val = state.board[r][c];
        const flips = legalMoves.get(idx);
        const isLast = Boolean(state.lastMove && state.lastMove.r === r && state.lastMove.c === c);

        cell.btn.classList.toggle('last-move', isLast);
        cell.btn.classList.toggle('is-legal', Boolean(flips));

        if (val === EMPTY) {
          if (cell.disc) {
            cell.disc.remove();
            cell.disc = null;
            cell.discInner = null;
          }
          if (flips && state.settings.showGuide) {
            cell.hint.hidden = false;
            cell.hint.textContent = state.settings.showFlipCount ? String(flips.length) : '';
          } else {
            cell.hint.hidden = true;
            cell.hint.textContent = '';
          }
          cell.btn.setAttribute(
            'aria-label',
            flips ? `${r + 1}行${c + 1}列（置ける、${flips.length}枚反転）` : `${r + 1}行${c + 1}列（空）`
          );
        } else {
          cell.hint.hidden = true;
          cell.hint.textContent = '';
          const isNew = !cell.disc;
          const disc = ensureDiscElement(cell);
          const colorClass = val === BLACK ? 'is-black' : 'is-white';
          const prevColorClass = val === BLACK ? 'is-white' : 'is-black';

          if (flippedDelayMap && flippedDelayMap.has(idx)) {
            cell.discInner.style.setProperty('--flip-delay', flippedDelayMap.get(idx) + 'ms');
          } else {
            cell.discInner.style.setProperty('--flip-delay', '0ms');
          }

          if (isNew) {
            disc.classList.add(colorClass);
            if (placedPos && placedPos.r === r && placedPos.c === c && !skipAnim) {
              disc.classList.remove('just-placed');
              void disc.offsetWidth;
              disc.classList.add('just-placed');
            }
          } else {
            disc.classList.remove('just-placed');
            if (disc.classList.contains(prevColorClass)) {
              disc.classList.remove(prevColorClass);
              disc.classList.add(colorClass);
            }
          }
          cell.btn.setAttribute('aria-label', `${r + 1}行${c + 1}列（${val === BLACK ? '黒' : '白'}）`);
        }
      }
    }

    // Controls
    undoBtn.disabled = state.history.length === 0;
    passBtn.disabled = state.gameOver || !state.mustPass;
    passBtn.classList.toggle('needs-pass', !state.gameOver && state.mustPass);
    passBtnLabel.textContent = !state.gameOver && state.mustPass ? 'パス!' : 'パス';

    // Pass Banner
    if (!state.gameOver && state.mustPass) {
      const curName = playerLabel(state.turn);
      const nextName = playerLabel(opponent(state.turn));
      passBannerTextEl.textContent = `${curName}は置ける場所がありません`;
      passBannerBtn.textContent = `${nextName}の番へ`;
      passBannerEl.hidden = false;
    } else {
      passBannerEl.hidden = true;
    }

    // Result peek button
    showResultBtn.hidden = !(state.gameOver && resultHiddenByUser);

    // Sync settings modal UI
    syncSettingsUI();

    if (skipAnim) {
      requestAnimationFrame(() => {
        boardEl.classList.remove('no-anim');
      });
    }

    updateBoardSize();
  }

  function syncSettingsUI() {
    toggleGuide.setAttribute('aria-checked', String(state.settings.showGuide));
    toggleFlipCount.setAttribute('aria-checked', String(state.settings.showFlipCount));
    toggleFaceToFace.setAttribute('aria-checked', String(state.settings.faceToFace));
    toggleSound.setAttribute('aria-checked', String(state.settings.sound));
    document.querySelectorAll('[data-first]').forEach((btn) => {
      btn.classList.toggle('active', Number(btn.dataset.first) === state.settings.firstPlayer);
    });
    document.querySelectorAll('[data-theme]').forEach((btn) => {
      btn.classList.toggle('active', btn.dataset.theme === state.settings.theme);
    });
    versionText.textContent = `バージョン: v${APP_VERSION} (キャッシュ ${CACHE_VERSION})`;
  }

  // ---------- Game Actions ----------
  function clearPendingGameOver() {
    if (gameOverTimer) {
      clearTimeout(gameOverTimer);
      gameOverTimer = null;
    }
  }

  function onCellTap(r, c) {
    if (state.gameOver || state.mustPass) return;
    const flips = getFlips(state.board, r, c, state.turn);
    if (flips.length === 0) return;

    ensureAudio();
    clearPendingGameOver();
    state.history.push(snapshot());
    if (state.history.length > 128) state.history.shift();

    // Place disc & flip captured discs
    const placedColor = state.turn;
    state.board[r][c] = placedColor;
    const flippedDelayMap = new Map();
    let maxDelay = 0;
    for (let i = 0; i < flips.length; i++) {
      const fr = flips[i][0];
      const fc = flips[i][1];
      state.board[fr][fc] = placedColor;
      const dist = Math.max(Math.abs(fr - r), Math.abs(fc - c));
      const delay = Math.min(dist * 55, 330);
      flippedDelayMap.set(fr * SIZE + fc, delay);
      if (delay > maxDelay) maxDelay = delay;
    }
    state.lastMove = { r, c };
    resultHiddenByUser = false;

    const counts = countDiscs(state.board);
    const nextPlayer = opponent(placedColor);
    const nextMoves = getLegalMoves(state.board, nextPlayer);
    const sameMoves = getLegalMoves(state.board, placedColor);

    if (counts.black === 0 || counts.white === 0 || counts.total === SIZE * SIZE) {
      const res = evaluateEnd(state.board, counts.black, counts.white, false);
      state.gameOver = true;
      state.winner = res.winner;
      state.endReason = res.reason;
      state.mustPass = false;
    } else if (nextMoves.size === 0 && sameMoves.size === 0) {
      const res = evaluateEnd(state.board, counts.black, counts.white, true);
      state.gameOver = true;
      state.winner = res.winner;
      state.endReason = res.reason;
      state.mustPass = false;
    } else if (nextMoves.size === 0) {
      state.turn = nextPlayer;
      state.mustPass = true;
    } else {
      state.turn = nextPlayer;
      state.mustPass = false;
    }

    playPlaceAndFlip(flips.length);
    saveState();
    render({ placedPos: { r, c }, flippedDelayMap });

    if (state.gameOver) {
      gameOverTimer = setTimeout(() => {
        showResultModal();
        playFinishSound(state.winner === 0);
      }, Math.max(460, maxDelay + 280));
    } else if (state.mustPass) {
      showToast(`${playerLabel(state.turn)}は置ける場所がありません（パス）`, 2400);
    }
  }

  function doPass() {
    if (state.gameOver || !state.mustPass) return;
    ensureAudio();
    clearPendingGameOver();
    const skippedPlayer = state.turn;
    const nextPlayer = opponent(skippedPlayer);
    const nextMoves = getLegalMoves(state.board, nextPlayer);
    if (nextMoves.size === 0) {
      // Safety fallback: both players have no moves
      const counts = countDiscs(state.board);
      const res = evaluateEnd(state.board, counts.black, counts.white, true);
      state.gameOver = true;
      state.winner = res.winner;
      state.endReason = res.reason;
      state.mustPass = false;
      saveState();
      render({ skipAnim: true });
      showResultModal();
      playFinishSound(state.winner === 0);
      return;
    }
    state.history.push(snapshot());
    state.turn = nextPlayer;
    state.mustPass = false;
    playPassSound();
    saveState();
    render({ skipAnim: true });
    showToast(`${playerLabel(skippedPlayer)}がパス → ${playerLabel(nextPlayer)}の番`, 1800);
  }

  function undo() {
    if (state.history.length === 0) return;
    clearPendingGameOver();
    stopConfetti();
    resultModal.hidden = true;
    resultHiddenByUser = false;
    const prev = state.history.pop();
    state.board = prev.board;
    state.turn = prev.turn;
    state.lastMove = prev.lastMove;
    state.gameOver = prev.gameOver;
    state.winner = prev.winner;
    state.endReason = prev.endReason;
    state.mustPass = prev.mustPass;
    saveState();
    render({ skipAnim: true });
    showToast('1手戻しました', 1100);
  }

  function resetGame() {
    clearPendingGameOver();
    stopConfetti();
    resultModal.hidden = true;
    confirmResetModal.hidden = true;
    resultHiddenByUser = false;
    state = createInitialState(state.settings);
    saveState();
    render({ skipAnim: true });
    showToast(`新しい対局（${playerLabel(state.turn)}が先攻）`, 1400);
  }

  function requestReset() {
    if (state.history.length === 0 || state.gameOver) {
      resetGame();
    } else {
      confirmResetModal.hidden = false;
    }
  }

  // ---------- Result Modal & Confetti ----------
  function showResultModal() {
    const counts = countDiscs(state.board);
    resultBlack.textContent = String(counts.black);
    resultWhite.textContent = String(counts.white);
    resultReason.textContent = state.endReason || '対局終了';
    resultWinnerDisc.className = 'result-winner-disc';

    if (state.winner === BLACK) {
      resultTitle.textContent = '黒の勝ち！';
      resultWinnerDisc.classList.add('win-black');
    } else if (state.winner === WHITE) {
      resultTitle.textContent = '白の勝ち！';
      resultWinnerDisc.classList.add('win-white');
    } else {
      resultTitle.textContent = '引き分け！';
      resultWinnerDisc.classList.add('win-draw');
    }
    resultUndoBtn.disabled = state.history.length === 0;
    resultModal.hidden = false;
    showResultBtn.hidden = true;
    launchConfetti(state.winner);
  }

  function stopConfetti() {
    if (confettiRaf) {
      cancelAnimationFrame(confettiRaf);
      confettiRaf = null;
    }
    const ctx = confettiCanvas.getContext('2d');
    if (ctx) ctx.clearRect(0, 0, confettiCanvas.width, confettiCanvas.height);
  }

  function launchConfetti(winner) {
    stopConfetti();
    const dpr = Math.min(window.devicePixelRatio || 1, 2);
    const w = window.innerWidth;
    const h = window.innerHeight;
    confettiCanvas.width = w * dpr;
    confettiCanvas.height = h * dpr;
    const ctx = confettiCanvas.getContext('2d');
    if (!ctx) return;
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);

    const palettes = {
      [BLACK]: ['#f0b429', '#ffffff', '#cfd6de', '#45505e', '#27a461'],
      [WHITE]: ['#f0b429', '#ffffff', '#a7d7ff', '#dfe6ee', '#27a461'],
      0:       ['#f0b429', '#27a461', '#ffffff', '#52b788', '#cfd6de']
    };
    const colors = palettes[winner] || palettes[0];

    const pieces = Array.from({ length: 68 }, () => ({
      x: Math.random() * w,
      y: -20 - Math.random() * h * 0.4,
      vx: (Math.random() - 0.5) * 2.4,
      vy: 2.0 + Math.random() * 2.8,
      sz: 6 + Math.random() * 7,
      rot: Math.random() * Math.PI * 2,
      vrot: (Math.random() - 0.5) * 0.14,
      color: colors[Math.floor(Math.random() * colors.length)]
    }));

    const start = performance.now();
    function tick(now) {
      const elapsed = now - start;
      ctx.clearRect(0, 0, w, h);
      let alive = false;
      for (let i = 0; i < pieces.length; i++) {
        const p = pieces[i];
        p.x += p.vx;
        p.y += p.vy;
        p.rot += p.vrot;
        if (p.y < h + 24) alive = true;
        ctx.save();
        ctx.translate(p.x, p.y);
        ctx.rotate(p.rot);
        ctx.fillStyle = p.color;
        ctx.globalAlpha = elapsed > 2600 ? Math.max(0, 1 - (elapsed - 2600) / 800) : 1;
        ctx.fillRect(-p.sz / 2, -p.sz / 3, p.sz, p.sz * 0.66);
        ctx.restore();
      }
      if (alive && elapsed < 3500) {
        confettiRaf = requestAnimationFrame(tick);
      } else {
        stopConfetti();
      }
    }
    confettiRaf = requestAnimationFrame(tick);
  }

  // ---------- Event Binding ----------
  undoBtn.addEventListener('click', undo);
  passBtn.addEventListener('click', doPass);
  passBannerBtn.addEventListener('click', doPass);
  resetBtn.addEventListener('click', requestReset);
  settingsBtn.addEventListener('click', () => {
    syncSettingsUI();
    settingsModal.hidden = false;
  });

  showResultBtn.addEventListener('click', () => {
    resultHiddenByUser = false;
    showResultModal();
  });

  rematchBtn.addEventListener('click', resetGame);
  resultUndoBtn.addEventListener('click', undo);
  peekBoardBtn.addEventListener('click', () => {
    stopConfetti();
    resultModal.hidden = true;
    resultHiddenByUser = true;
    showResultBtn.hidden = false;
  });

  cancelResetBtn.addEventListener('click', () => {
    confirmResetModal.hidden = true;
  });
  confirmResetBtn.addEventListener('click', resetGame);
  confirmResetModal.addEventListener('click', (e) => {
    if (e.target === confirmResetModal) confirmResetModal.hidden = true;
  });

  closeSettingsBtn.addEventListener('click', () => {
    settingsModal.hidden = true;
  });
  settingsModal.addEventListener('click', (e) => {
    if (e.target === settingsModal) settingsModal.hidden = true;
  });

  toggleGuide.addEventListener('click', () => {
    state.settings.showGuide = !state.settings.showGuide;
    saveState();
    render({ skipAnim: true });
  });
  toggleFlipCount.addEventListener('click', () => {
    state.settings.showFlipCount = !state.settings.showFlipCount;
    saveState();
    render({ skipAnim: true });
  });
  toggleFaceToFace.addEventListener('click', () => {
    state.settings.faceToFace = !state.settings.faceToFace;
    saveState();
    render({ skipAnim: true });
    requestAnimationFrame(updateBoardSize);
  });
  toggleSound.addEventListener('click', () => {
    state.settings.sound = !state.settings.sound;
    saveState();
    syncSettingsUI();
    if (state.settings.sound) playTone(520, 520, 0.06, 0.08, 'sine', 0);
  });

  document.querySelectorAll('[data-first]').forEach((btn) => {
    btn.addEventListener('click', () => {
      const val = Number(btn.dataset.first) === WHITE ? WHITE : BLACK;
      state.settings.firstPlayer = val;
      if (state.history.length === 0 && !state.gameOver) {
        state.turn = val;
      }
      saveState();
      render({ skipAnim: true });
      showToast(`先攻を「${playerLabel(val)}」に設定しました`, 1600);
    });
  });

  document.querySelectorAll('[data-theme]').forEach((btn) => {
    btn.addEventListener('click', () => {
      state.settings.theme = btn.dataset.theme === 'slate' ? 'slate' : 'classic';
      saveState();
      render({ skipAnim: true });
    });
  });

  // Service Worker & Update check
  if ('serviceWorker' in navigator) {
    navigator.serviceWorker.register('./sw.js', { scope: './' })
      .then((reg) => {
        swReg = reg;
      })
      .catch(() => {});
  }

  updateBtn.addEventListener('click', async () => {
    if (!swReg) {
      showToast('オフラインまたは未登録状態です', 1800);
      return;
    }
    try {
      await swReg.update();
      if (swReg.waiting) {
        swReg.waiting.postMessage({ type: 'SKIP_WAITING' });
        showToast('更新を適用します…', 1000);
        setTimeout(() => location.reload(), 400);
      } else {
        showToast('最新バージョンです', 1500);
      }
    } catch (_) {
      showToast('更新確認に失敗しました', 1800);
    }
  });

  // Resize observers for pixel-perfect maximum square board
  if ('ResizeObserver' in window) {
    const ro = new ResizeObserver(() => updateBoardSize());
    ro.observe(boardAreaEl);
  }
  window.addEventListener('resize', updateBoardSize);
  window.addEventListener('orientationchange', () => {
    setTimeout(updateBoardSize, 60);
    setTimeout(updateBoardSize, 220);
  });

  // Boot
  const loaded = loadState();
  if (loaded) state = loaded;
  buildBoardDOM();
  render({ skipAnim: true });
  requestAnimationFrame(updateBoardSize);
  if (state.gameOver) {
    showResultModal();
  }
})();
