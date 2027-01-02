(() => {
  'use strict';

  const STORAGE_SETTINGS_KEY = 'shichinarabe:settings';
  const STORAGE_STATE_KEY = 'shichinarabe:state';

  const SUITS = ['S', 'H', 'D', 'C'];
  const SUIT_META = {
    S: { symbol: '♠', name: 'スペード', red: false, order: 0 },
    H: { symbol: '♥', name: 'ハート', red: true, order: 1 },
    D: { symbol: '♦', name: 'ダイヤ', red: true, order: 2 },
    C: { symbol: '♣', name: 'クラブ', red: false, order: 3 },
  };
  const PLAYER_COLORS = ['#e05a47', '#3f95d6', '#d8a63c', '#7f62c9'];

  const DEFAULT_SETTINGS = {
    playerCount: 4,
    maxPasses: 3, // -1 = unlimited
    multiPlay: false,
    allowStrategicPass: true,
    showGuides: true,
    soundEnabled: true,
    playerNames: ['プレイヤー1', 'プレイヤー2', 'プレイヤー3', 'プレイヤー4'],
  };

  let swReg = null;
  let audioCtx = null;
  let toastTimer = null;
  let confirmCallback = null;
  let reviewMode = false;
  let dragState = null;
  let settings = loadSettings();
  let state = loadGameState();

  // DOM Cache
  const $ = (id) => document.getElementById(id);
  const el = {
    titleView: $('titleView'),
    gameView: $('gameView'),
    titleSummary: $('titleSummary'),
    startGameBtn: $('startGameBtn'),
    resumeGameBtn: $('resumeGameBtn'),
    titleSettingsBtn: $('titleSettingsBtn'),
    playersBar: $('playersBar'),
    statusTicker: $('statusTicker'),
    boardWrap: $('boardWrap'),
    board: $('board'),
    dropHint: $('dropHint'),
    activeHandPanel: $('activeHandPanel'),
    currentPlayerDot: $('currentPlayerDot'),
    currentPlayerLabel: $('currentPlayerLabel'),
    handMeta: $('handMeta'),
    handTip: $('handTip'),
    handCards: $('handCards'),
    undoBtn: $('undoBtn'),
    passBtn: $('passBtn'),
    passBtnSub: $('passBtnSub'),
    confirmBtn: $('confirmBtn'),
    confirmBtnSub: $('confirmBtnSub'),
    handoffPanel: $('handoffPanel'),
    facedownDeck: $('facedownDeck'),
    handoffDot: $('handoffDot'),
    handoffPlayerName: $('handoffPlayerName'),
    handoffHint: $('handoffHint'),
    revealHandBtn: $('revealHandBtn'),
    eventPanel: $('eventPanel'),
    eventIcon: $('eventIcon'),
    eventTitle: $('eventTitle'),
    eventMessage: $('eventMessage'),
    eventNextBtn: $('eventNextBtn'),
    resultModal: $('resultModal'),
    resultList: $('resultList'),
    viewBoardBtn: $('viewBoardBtn'),
    backTitleBtn: $('backTitleBtn'),
    playAgainBtn: $('playAgainBtn'),
    boardReviewBar: $('boardReviewBar'),
    showResultAgainBtn: $('showResultAgainBtn'),
    settingsBtn: $('settingsBtn'),
    settingsModal: $('settingsModal'),
    closeSettingsBtn: $('closeSettingsBtn'),
    playerCountSeg: $('playerCountSeg'),
    maxPassesSelect: $('maxPassesSelect'),
    multiPlaySeg: $('multiPlaySeg'),
    allowStrategicPassChk: $('allowStrategicPassChk'),
    showGuidesChk: $('showGuidesChk'),
    soundEnabledChk: $('soundEnabledChk'),
    playerNamesInputs: $('playerNamesInputs'),
    inGameControls: $('inGameControls'),
    restartGameBtn: $('restartGameBtn'),
    quitToTitleBtn: $('quitToTitleBtn'),
    updateBtn: $('updateBtn'),
    updateStatus: $('updateStatus'),
    saveSettingsBtn: $('saveSettingsBtn'),
    rulesBtn: $('rulesBtn'),
    rulesModal: $('rulesModal'),
    closeRulesBtn: $('closeRulesBtn'),
    okRulesBtn: $('okRulesBtn'),
    confirmModal: $('confirmModal'),
    confirmTitle: $('confirmTitle'),
    confirmMessage: $('confirmMessage'),
    confirmCancelBtn: $('confirmCancelBtn'),
    confirmOkBtn: $('confirmOkBtn'),
    toast: $('toast'),
  };

  // Service Worker registration
  if ('serviceWorker' in navigator) {
    navigator.serviceWorker.register('./sw.js', { scope: './' })
      .then((reg) => {
        swReg = reg;
      })
      .catch(() => {});
  }

  // Storage helpers
  function loadSettings() {
    try {
      const raw = JSON.parse(localStorage.getItem(STORAGE_SETTINGS_KEY) || '{}');
      const count = [2, 3, 4].includes(raw.playerCount) ? raw.playerCount : DEFAULT_SETTINGS.playerCount;
      const maxPasses = (typeof raw.maxPasses === 'number' && (raw.maxPasses === -1 || (raw.maxPasses >= 0 && raw.maxPasses <= 10)))
        ? raw.maxPasses
        : DEFAULT_SETTINGS.maxPasses;
      const names = Array.isArray(raw.playerNames) ? raw.playerNames.slice(0, 4) : [];
      while (names.length < 4) {
        names.push(DEFAULT_SETTINGS.playerNames[names.length]);
      }
      return {
        playerCount: count,
        maxPasses,
        multiPlay: Boolean(raw.multiPlay),
        allowStrategicPass: raw.allowStrategicPass !== undefined ? Boolean(raw.allowStrategicPass) : true,
        showGuides: raw.showGuides !== undefined ? Boolean(raw.showGuides) : true,
        soundEnabled: raw.soundEnabled !== undefined ? Boolean(raw.soundEnabled) : true,
        playerNames: names.map((n, i) => (String(n || '').trim() || `プレイヤー${i + 1}`).slice(0, 12)),
      };
    } catch (_) {
      return { ...DEFAULT_SETTINGS, playerNames: [...DEFAULT_SETTINGS.playerNames] };
    }
  }

  function saveSettings() {
    try {
      localStorage.setItem(STORAGE_SETTINGS_KEY, JSON.stringify(settings));
    } catch (_) {}
  }

  function loadGameState() {
    try {
      const raw = JSON.parse(localStorage.getItem(STORAGE_STATE_KEY) || 'null');
      if (!raw || !Array.isArray(raw.players) || !raw.board) return null;
      // On reload, hide any revealed hand so nobody peeks accidentally
      if (raw.phase === 'playing') {
        raw.phase = 'handoff';
        raw.stagedCardIds = [];
      }
      return raw;
    } catch (_) {
      return null;
    }
  }

  function saveGameState() {
    try {
      if (!state || state.phase === 'finished') {
        localStorage.removeItem(STORAGE_STATE_KEY);
      } else {
        localStorage.setItem(STORAGE_STATE_KEY, JSON.stringify(state));
      }
    } catch (_) {}
  }

  function clearGameState() {
    try {
      localStorage.removeItem(STORAGE_STATE_KEY);
    } catch (_) {}
  }

  // Sound helper (Web Audio API, no external files)
  function ensureAudio() {
    if (!settings.soundEnabled) return null;
    try {
      if (!audioCtx) {
        const AC = window.AudioContext || window.webkitAudioContext;
        if (AC) audioCtx = new AC();
      }
      if (audioCtx && audioCtx.state === 'suspended') {
        audioCtx.resume().catch(() => {});
      }
      return audioCtx;
    } catch (_) {
      return null;
    }
  }

  function playTone(freq, duration, type = 'sine', gainVal = 0.08, delay = 0) {
    const ctx = ensureAudio();
    if (!ctx) return;
    try {
      const now = ctx.currentTime + delay;
      const osc = ctx.createOscillator();
      const gain = ctx.createGain();
      osc.type = type;
      osc.frequency.setValueAtTime(freq, now);
      gain.gain.setValueAtTime(0.0001, now);
      gain.gain.exponentialRampToValueAtTime(gainVal, now + 0.012);
      gain.gain.exponentialRampToValueAtTime(0.0001, now + duration);
      osc.connect(gain);
      gain.connect(ctx.destination);
      osc.start(now);
      osc.stop(now + duration + 0.02);
    } catch (_) {}
  }

  const sfx = {
    stage: () => playTone(520, 0.07, 'triangle', 0.08),
    unstage: () => playTone(340, 0.06, 'triangle', 0.06),
    commit: () => {
      playTone(460, 0.08, 'triangle', 0.08, 0);
      playTone(690, 0.1, 'triangle', 0.08, 0.06);
    },
    reveal: () => playTone(600, 0.09, 'sine', 0.06),
    pass: () => {
      playTone(260, 0.1, 'sine', 0.07, 0);
      playTone(210, 0.12, 'sine', 0.06, 0.08);
    },
    error: () => playTone(160, 0.12, 'sawtooth', 0.04),
    bust: () => {
      playTone(300, 0.14, 'sawtooth', 0.05, 0);
      playTone(220, 0.16, 'sawtooth', 0.05, 0.12);
      playTone(150, 0.28, 'sawtooth', 0.05, 0.26);
    },
    finish: () => {
      playTone(523.25, 0.12, 'triangle', 0.09, 0);
      playTone(659.25, 0.12, 'triangle', 0.09, 0.09);
      playTone(783.99, 0.22, 'triangle', 0.09, 0.18);
    },
    gameEnd: () => {
      playTone(523.25, 0.14, 'triangle', 0.09, 0);
      playTone(659.25, 0.14, 'triangle', 0.09, 0.1);
      playTone(783.99, 0.14, 'triangle', 0.09, 0.2);
      playTone(1046.5, 0.34, 'triangle', 0.1, 0.3);
    },
  };

  // Card utilities
  function cardId(suit, rank) {
    return `${suit}${rank}`;
  }

  function parseCard(id) {
    const suit = id[0];
    const rank = Number(id.slice(1));
    return { id, suit, rank };
  }

  function rankLabel(rank) {
    if (rank === 1) return 'A';
    if (rank === 11) return 'J';
    if (rank === 12) return 'Q';
    if (rank === 13) return 'K';
    return String(rank);
  }

  function cardText(id) {
    const { suit, rank } = parseCard(id);
    return `${SUIT_META[suit].symbol}${rankLabel(rank)}`;
  }

  function sortCardIds(ids) {
    return ids.slice().sort((a, b) => {
      const ca = parseCard(a);
      const cb = parseCard(b);
      const sd = SUIT_META[ca.suit].order - SUIT_META[cb.suit].order;
      return sd !== 0 ? sd : ca.rank - cb.rank;
    });
  }

  function shuffle(arr) {
    for (let i = arr.length - 1; i > 0; i--) {
      const j = Math.floor(Math.random() * (i + 1));
      const tmp = arr[i];
      arr[i] = arr[j];
      arr[j] = tmp;
    }
    return arr;
  }

  function createEmptyBoard() {
    const b = {};
    for (const s of SUITS) {
      b[s] = {};
      b[s][7] = true; // Initial four 7s placed on board
    }
    return b;
  }

  function cloneEffectiveBoard(baseBoard, stagedIds) {
    const eff = {};
    for (const s of SUITS) {
      eff[s] = { ...baseBoard[s] };
    }
    for (const id of stagedIds) {
      const { suit, rank } = parseCard(id);
      eff[suit][rank] = true;
    }
    return eff;
  }

  function isPlayableOnBoard(boardMap, suit, rank) {
    if (boardMap[suit][rank]) return false;
    if (rank < 7) return Boolean(boardMap[suit][rank + 1]);
    if (rank > 7) return Boolean(boardMap[suit][rank - 1]);
    return false;
  }

  function formatPassLimit(val) {
    return val === -1 ? '無制限' : `${val}回までOK`;
  }

  function showToast(msg, ms = 1800) {
    el.toast.textContent = msg;
    el.toast.hidden = false;
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => {
      el.toast.hidden = true;
    }, ms);
  }

  // Game creation
  function startNewGame() {
    reviewMode = false;
    el.resultModal.hidden = true;
    el.boardReviewBar.hidden = true;

    const count = settings.playerCount;
    const deck = [];
    for (const s of SUITS) {
      for (let r = 1; r <= 13; r++) {
        if (r === 7) continue; // Remove all four 7s
        deck.push(cardId(s, r));
      }
    }
    shuffle(deck);

    const players = [];
    for (let i = 0; i < count; i++) {
      players.push({
        id: i,
        name: settings.playerNames[i] || `プレイヤー${i + 1}`,
        color: PLAYER_COLORS[i],
        hand: [],
        passes: 0,
        status: 'active', // 'active' | 'finished' | 'busted'
        rank: null,
        finishReason: null, // 'finish' | 'bust' | 'last'
      });
    }

    // Deal equally (4P: 12, 3P: 16, 2P: 24)
    deck.forEach((cid, idx) => {
      players[idx % count].hand.push(cid);
    });
    players.forEach((p) => {
      p.hand = sortCardIds(p.hand);
    });

    state = {
      phase: 'playing', // Player 1 starts immediately visible per spec!
      currentPlayerIndex: 0,
      players,
      board: createEmptyBoard(),
      stagedCardIds: [],
      lastPlayedIds: [],
      bustCardIds: [],
      lastActionText: `ゲーム開始！7を4枚置いた状態で、各${players[0].hand.length}枚ずつ配りました。`,
      rules: {
        maxPasses: settings.maxPasses,
        multiPlay: settings.multiPlay,
        allowStrategicPass: settings.allowStrategicPass,
      },
      pendingEvent: null, // { icon, title, message, nextIndex }
    };

    saveGameState();
    sfx.reveal();
    render();
  }

  function getActivePlayers() {
    return state.players.filter((p) => p.status === 'active');
  }

  function getNextActiveIndex(fromIdx) {
    const n = state.players.length;
    for (let step = 1; step <= n; step++) {
      const idx = (fromIdx + step) % n;
      if (state.players[idx].status === 'active') return idx;
    }
    return -1;
  }

  function getCurrentPlayer() {
    return state.players[state.currentPlayerIndex];
  }

  function getPlayableIdsForCurrent(forEffective = true) {
    const player = getCurrentPlayer();
    if (!player) return [];
    const stagedSet = new Set(state.stagedCardIds);
    const boardToCheck = forEffective
      ? cloneEffectiveBoard(state.board, state.stagedCardIds)
      : state.board;
    return player.hand.filter((id) => {
      if (stagedSet.has(id)) return false;
      const { suit, rank } = parseCard(id);
      return isPlayableOnBoard(boardToCheck, suit, rank);
    });
  }

  function canStageCard(id) {
    if (!state || state.phase !== 'playing') return false;
    const player = getCurrentPlayer();
    if (!player || !player.hand.includes(id)) return false;
    if (state.stagedCardIds.includes(id)) return false;

    const { suit, rank } = parseCard(id);
    if (state.rules.multiPlay) {
      const eff = cloneEffectiveBoard(state.board, state.stagedCardIds);
      return isPlayableOnBoard(eff, suit, rank);
    } else {
      // Single-card mode: playable on committed board (can swap existing staged card)
      return isPlayableOnBoard(state.board, suit, rank);
    }
  }

  function stageCard(id) {
    if (!canStageCard(id)) {
      shakeHandCard(id);
      sfx.error();
      showToast(`${cardText(id)} は今は出せません（場と繋がる数字のみ）`, 1700);
      return false;
    }
    if (state.rules.multiPlay) {
      state.stagedCardIds.push(id);
    } else {
      state.stagedCardIds = [id];
    }
    sfx.stage();
    renderGame();
    return true;
  }

  function unstageCard(id) {
    if (!state || state.phase !== 'playing') return;
    if (!state.stagedCardIds.includes(id)) return;
    const target = parseCard(id);
    if (state.rules.multiPlay) {
      // Cascade remove staged cards of the same suit that depend on this card
      state.stagedCardIds = state.stagedCardIds.filter((sid) => {
        const c = parseCard(sid);
        if (c.suit !== target.suit) return true;
        if (target.rank < 7 && c.rank < 7) return c.rank > target.rank;
        if (target.rank > 7 && c.rank > 7) return c.rank < target.rank;
        return true;
      });
    } else {
      state.stagedCardIds = [];
    }
    sfx.unstage();
    renderGame();
  }

  function shakeHandCard(id) {
    const btn = el.handCards.querySelector(`[data-card-id="${id}"]`);
    if (!btn) return;
    btn.classList.remove('is-shaking');
    void btn.offsetWidth;
    btn.classList.add('is-shaking');
  }

  // Ranking helpers
  function assignFinishRank(player, reason = 'finish') {
    const finishedCount = state.players.filter((p) => p.finishReason === 'finish' || p.finishReason === 'last').length;
    player.status = 'finished';
    player.rank = finishedCount + 1;
    player.finishReason = reason;
  }

  function assignBustRank(player) {
    const bustedCount = state.players.filter((p) => p.status === 'busted').length;
    player.status = 'busted';
    player.rank = state.players.length - bustedCount;
    player.finishReason = 'bust';
  }

  function finalizeIfGameComplete() {
    const active = getActivePlayers();
    if (active.length === 1) {
      const last = active[0];
      // Place remaining cards on the board so the final board is complete
      if (last.hand.length > 0) {
        last.hand.forEach((id) => {
          const { suit, rank } = parseCard(id);
          state.board[suit][rank] = true;
        });
        state.lastPlayedIds = last.hand.slice();
      }
      assignFinishRank(last, 'last');
      state.phase = 'finished';
      state.pendingEvent = null;
      state.stagedCardIds = [];
      saveGameState();
      sfx.gameEnd();
      render();
      return true;
    }
    if (active.length === 0) {
      state.phase = 'finished';
      state.pendingEvent = null;
      state.stagedCardIds = [];
      saveGameState();
      sfx.gameEnd();
      render();
      return true;
    }
    return false;
  }

  // Turn actions
  function commitTurn() {
    if (!state || state.phase !== 'playing' || state.stagedCardIds.length === 0) return;
    const player = getCurrentPlayer();
    const played = sortCardIds(state.stagedCardIds);

    played.forEach((id) => {
      const { suit, rank } = parseCard(id);
      state.board[suit][rank] = true;
    });
    const playedSet = new Set(played);
    player.hand = player.hand.filter((id) => !playedSet.has(id));
    state.lastPlayedIds = played;
    state.stagedCardIds = [];
    const labelStr = played.map(cardText).join('・');
    state.lastActionText = `直前: ${player.name} が ${labelStr} を出しました`;

    if (player.hand.length === 0) {
      assignFinishRank(player, 'finish');
      sfx.finish();
      if (finalizeIfGameComplete()) return;
      const nextIdx = getNextActiveIndex(state.currentPlayerIndex);
      state.phase = 'event_pause';
      state.pendingEvent = {
        icon: '🎉',
        title: `${player.name} ${player.rank}位で上がり！`,
        message: `残りの ${getActivePlayers().length}人 で最後まで順位がつくまで続行します。`,
        nextIndex: nextIdx,
      };
      state.lastActionText = `直前: ${player.name} が ${labelStr} を出して ${player.rank}位で上がり！`;
      saveGameState();
      renderGame();
      return;
    }

    sfx.commit();
    const nextIdx = getNextActiveIndex(state.currentPlayerIndex);
    state.currentPlayerIndex = nextIdx;
    state.phase = 'handoff';
    saveGameState();
    renderGame();
  }

  function requestPass() {
    if (!state || state.phase !== 'playing') return;
    const player = getCurrentPlayer();
    const hasStaged = state.stagedCardIds.length > 0;
    const playableBase = player.hand.filter((id) => {
      const { suit, rank } = parseCard(id);
      return isPlayableOnBoard(state.board, suit, rank);
    });
    const willBust = state.rules.maxPasses !== -1 && player.passes >= state.rules.maxPasses;

    if (!state.rules.allowStrategicPass && playableBase.length > 0) {
      sfx.error();
      showToast('出せるカードがあるためパスできません（設定で戦略パス可に変更できます）', 2400);
      return;
    }

    const nextPassNum = player.passes + 1;
    const maxLabel = state.rules.maxPasses === -1 ? '∞' : state.rules.maxPasses;

    if (willBust) {
      openConfirm(
        '失格（ドボン）の確認',
        `${player.name} はパス上限（${state.rules.maxPasses}回）を超えます。
失格（ドボン）となり、残り手札 ${player.hand.length}枚 がすべて場に出ます。
よろしいですか？`,
        'パスして失格',
        'btn-danger',
        () => executePass(true)
      );
      return;
    }

    let msg = `${player.name} のパス回数: ${player.passes}/${maxLabel} → ${nextPassNum}/${maxLabel}`;
    if (hasStaged) {
      msg = `仮置き中のカードを手札に戻してパスします。
${msg}`;
    } else if (playableBase.length > 0) {
      msg = `出せるカード（${playableBase.length}枚）がありますが、パスしますか？
${msg}`;
    }
    openConfirm('パスの確認', msg, 'パスする', 'btn-warn', () => executePass(false));
  }

  function executePass(isBust) {
    const player = getCurrentPlayer();
    state.stagedCardIds = [];
    player.passes += 1;

    if (isBust) {
      const revealed = sortCardIds(player.hand);
      revealed.forEach((id) => {
        const { suit, rank } = parseCard(id);
        state.board[suit][rank] = true;
      });
      state.bustCardIds = state.bustCardIds.concat(revealed);
      state.lastPlayedIds = revealed;
      player.hand = [];
      assignBustRank(player);
      sfx.bust();
      state.lastActionText = `直前: ${player.name} がドボン（失格・${player.rank}位）！残り${revealed.length}枚が場に出ました`;

      if (finalizeIfGameComplete()) return;

      const nextIdx = getNextActiveIndex(state.currentPlayerIndex);
      state.phase = 'event_pause';
      state.pendingEvent = {
        icon: '💥',
        title: `${player.name} ドボン（失格・${player.rank}位）`,
        message: `パス上限を超えたため、残り手札 ${revealed.length}枚 がすべて場に出ました。残りの ${getActivePlayers().length}人 で続行します。`,
        nextIndex: nextIdx,
      };
      saveGameState();
      renderGame();
      return;
    }

    const maxLabel = state.rules.maxPasses === -1 ? '∞' : state.rules.maxPasses;
    state.lastActionText = `直前: ${player.name} が パスしました（${player.passes}/${maxLabel}）`;
    sfx.pass();
    state.currentPlayerIndex = getNextActiveIndex(state.currentPlayerIndex);
    state.phase = 'handoff';
    saveGameState();
    renderGame();
  }

  // Rendering
  function render() {
    if (!state) {
      el.titleView.hidden = false;
      el.gameView.hidden = true;
      el.resultModal.hidden = true;
      el.boardReviewBar.hidden = true;
      renderTitle();
      return;
    }
    el.titleView.hidden = true;
    el.gameView.hidden = false;
    renderGame();
    if (state.phase === 'finished') {
      if (reviewMode) {
        el.resultModal.hidden = true;
        el.boardReviewBar.hidden = false;
      } else {
        el.boardReviewBar.hidden = true;
        renderResultModal();
      }
    } else {
      el.resultModal.hidden = true;
      el.boardReviewBar.hidden = true;
    }
  }

  function renderTitle() {
    const passStr = formatPassLimit(settings.maxPasses);
    const playStr = settings.multiPlay ? '1ターン複数枚OK' : '1ターン1枚（標準）';
    const guideStr = settings.showGuides ? 'ガイドON' : 'ガイドOFF';
    el.titleSummary.innerHTML = '';
    [`${settings.playerCount}人プレイ`, `パス: ${passStr}`, playStr, guideStr].forEach((txt) => {
      const chip = document.createElement('span');
      chip.className = 'summary-chip';
      chip.textContent = txt;
      el.titleSummary.appendChild(chip);
    });
    const saved = loadGameState();
    el.resumeGameBtn.hidden = !saved;
  }

  function renderGame() {
    renderPlayersBar();
    el.statusTicker.textContent = state.lastActionText || '';
    renderBoard();

    if (state.phase === 'playing') {
      el.activeHandPanel.hidden = false;
      el.handoffPanel.hidden = true;
      el.eventPanel.hidden = true;
      renderActiveHand();
    } else if (state.phase === 'handoff') {
      el.activeHandPanel.hidden = true;
      el.handoffPanel.hidden = false;
      el.eventPanel.hidden = true;
      renderHandoff();
    } else if (state.phase === 'event_pause') {
      el.activeHandPanel.hidden = true;
      el.handoffPanel.hidden = true;
      el.eventPanel.hidden = false;
      renderEventPause();
    } else if (state.phase === 'finished') {
      el.activeHandPanel.hidden = true;
      el.handoffPanel.hidden = true;
      el.eventPanel.hidden = true;
    }
  }

  function renderPlayersBar() {
    el.playersBar.innerHTML = '';
    const maxP = state.rules.maxPasses;
    state.players.forEach((p, idx) => {
      const pill = document.createElement('div');
      pill.className = 'player-pill';
      if (state.phase !== 'finished' && idx === state.currentPlayerIndex && p.status === 'active') {
        pill.classList.add('is-active');
      }
      if (p.status === 'finished') pill.classList.add('is-finished');
      if (p.status === 'busted') pill.classList.add('is-busted');

      const top = document.createElement('div');
      top.className = 'pill-top';
      const nw = document.createElement('div');
      nw.className = 'pill-name-wrap';
      const dot = document.createElement('span');
      dot.className = 'player-dot';
      dot.style.background = p.color;
      const nm = document.createElement('span');
      nm.className = 'pill-name';
      nm.textContent = p.name;
      nw.append(dot, nm);
      top.appendChild(nw);

      if (p.rank !== null) {
        const badge = document.createElement('span');
        badge.className = 'pill-badge';
        if (p.status === 'busted') {
          badge.classList.add('bust');
          badge.textContent = `失格${p.rank}位`;
        } else {
          badge.classList.add(`rank-${p.rank}`);
          badge.textContent = `${p.rank}位`;
        }
        top.appendChild(badge);
      }

      const stats = document.createElement('div');
      stats.className = 'pill-stats';
      const cardsSpan = document.createElement('span');
      cardsSpan.textContent = p.status === 'active' ? `残${p.hand.length}枚` : (p.status === 'finished' ? '上がり' : 'ドボン');

      const passSpan = document.createElement('span');
      passSpan.className = 'pill-pass';
      if (maxP === -1) {
        passSpan.textContent = `パス${p.passes}`;
      } else {
        passSpan.textContent = `パス${p.passes}/${maxP}`;
        if (p.status === 'active') {
          const left = maxP - p.passes;
          if (left <= 0) passSpan.classList.add('danger');
          else if (left === 1) passSpan.classList.add('warn');
        }
      }
      stats.append(cardsSpan, passSpan);
      pill.append(top, stats);
      el.playersBar.appendChild(pill);
    });
  }

  function createCardFaceEl(id, extraClasses = []) {
    const { suit, rank } = parseCard(id);
    const meta = SUIT_META[suit];
    const div = document.createElement('div');
    div.className = 'card-face';
    if (meta.red) div.classList.add('is-red');
    if (rank === 7) div.classList.add('is-seven');
    extraClasses.forEach((c) => div.classList.add(c));

    const rEl = document.createElement('div');
    rEl.className = 'card-rank';
    rEl.textContent = rankLabel(rank);
    const sEl = document.createElement('div');
    sEl.className = 'card-suit';
    sEl.textContent = meta.symbol;
    div.append(rEl, sEl);
    return div;
  }

  function renderBoard() {
    el.board.innerHTML = '';
    const stagedSet = new Set(state.stagedCardIds);
    const lastSet = new Set(state.lastPlayedIds);
    const bustSet = new Set(state.bustCardIds);
    const isPlaying = state.phase === 'playing';
    const guideOpenSet = new Set();

    if (isPlaying && settings.showGuides) {
      getPlayableIdsForCurrent(state.rules.multiPlay).forEach((id) => guideOpenSet.add(id));
    }

    for (const suit of SUITS) {
      const row = document.createElement('div');
      row.className = 'board-row';
      for (let rank = 1; rank <= 13; rank++) {
        const id = cardId(suit, rank);
        const slot = document.createElement('div');
        slot.className = 'board-slot';
        slot.dataset.slotId = id;
        if (rank === 7) slot.classList.add('is-center-7');

        if (stagedSet.has(id)) {
          const face = createCardFaceEl(id, ['is-staged']);
          face.title = `${cardText(id)}（タップで戻す）`;
          face.tabIndex = 0;
          face.setAttribute('role', 'button');
          face.setAttribute('aria-label', `${cardText(id)} 仮置きを取り消す`);
          face.addEventListener('keydown', (e) => {
            if (e.key === 'Enter' || e.key === ' ') {
              e.preventDefault();
              unstageCard(id);
            }
          });
          face.addEventListener('pointerdown', (e) => startStagedDrag(e, id));
          slot.appendChild(face);
        } else if (state.board[suit][rank]) {
          const classes = [];
          if (bustSet.has(id) && rank !== 7) classes.push('is-bust-card');
          if (lastSet.has(id)) classes.push('is-last-played');
          slot.appendChild(createCardFaceEl(id, classes));
        } else {
          if (guideOpenSet.has(id)) {
            slot.classList.add('is-open-guide');
          }
          const lbl = document.createElement('div');
          lbl.className = 'slot-ghost-label';
          lbl.innerHTML = `<span class="s-mark">${SUIT_META[suit].symbol}</span><span>${rankLabel(rank)}</span>`;
          slot.appendChild(lbl);
        }
        row.appendChild(slot);
      }
      el.board.appendChild(row);
    }
  }

  function renderActiveHand() {
    const player = getCurrentPlayer();
    el.currentPlayerDot.style.background = player.color;
    el.currentPlayerLabel.textContent = player.name;

    const stagedSet = new Set(state.stagedCardIds);
    const remaining = player.hand.filter((id) => !stagedSet.has(id));
    const playableNow = getPlayableIdsForCurrent(state.rules.multiPlay);
    const playableSet = new Set(playableNow);
    const isMulti = state.rules.multiPlay;
    const maxP = state.rules.maxPasses;

    if (playableNow.length > 0) {
      el.handMeta.className = 'hand-meta';
      el.handMeta.textContent = `出せるカード: ${playableNow.length}枚`;
    } else if (state.stagedCardIds.length > 0) {
      el.handMeta.className = 'hand-meta';
      el.handMeta.textContent = `${state.stagedCardIds.length}枚仮置き中`;
    } else {
      el.handMeta.className = 'hand-meta none';
      el.handMeta.textContent = '出せるカードなし';
    }

    if (isMulti) {
      el.handTip.textContent = 'ドラッグ/タップで複数枚仮置き可 → 確定';
    } else {
      el.handTip.textContent = 'ドラッグ または タップして出す → 確定';
    }

    el.handCards.innerHTML = '';
    if (remaining.length === 0) {
      const msg = document.createElement('div');
      msg.className = 'empty-hand-msg';
      msg.textContent = '🎉 手札がすべて仮置きされました！「確定」を押すと上がりです！';
      el.handCards.appendChild(msg);
    } else {
      remaining.forEach((id) => {
        const btn = document.createElement('button');
        btn.type = 'button';
        btn.className = 'hand-card-btn';
        if (remaining.length >= 18) btn.classList.add('compact-24');
        btn.dataset.cardId = id;
        btn.draggable = false;
        const canPlay = playableSet.has(id);
        if (canPlay && settings.showGuides) {
          btn.classList.add('is-playable');
        } else if (!canPlay && settings.showGuides) {
          btn.classList.add('is-dimmed');
        }
        btn.setAttribute('aria-label', `${cardText(id)}${canPlay ? ' 出せます' : ' 出せません'}`);
        btn.appendChild(createCardFaceEl(id));
        btn.addEventListener('pointerdown', (e) => startHandDrag(e, id));
        btn.addEventListener('click', (e) => {
          if (e.detail === 0) stageCard(id);
        });
        el.handCards.appendChild(btn);
      });
    }

    // Action bar buttons
    el.undoBtn.hidden = state.stagedCardIds.length === 0;
    el.confirmBtn.disabled = state.stagedCardIds.length === 0;
    el.confirmBtnSub.textContent = state.stagedCardIds.length > 0 ? `(${state.stagedCardIds.length}枚)` : '';

    if (maxP === -1) {
      el.passBtnSub.textContent = `(${player.passes}回目)`;
      el.passBtn.className = 'btn btn-warn action-btn';
    } else {
      const left = maxP - player.passes;
      if (left <= 0) {
        el.passBtnSub.textContent = '(次で失格)';
        el.passBtn.className = 'btn btn-danger action-btn';
      } else {
        el.passBtnSub.textContent = `(残${left}回)`;
        el.passBtn.className = 'btn btn-warn action-btn';
      }
    }
  }

  function renderHandoff() {
    const player = getCurrentPlayer();
    el.handoffDot.style.background = player.color;
    el.handoffPlayerName.textContent = player.name;
    el.handoffHint.textContent = `手札 ${player.hand.length}枚 は伏せられています。交代してからスタートを押してください。`;
    el.facedownDeck.innerHTML = '';
    const count = Math.min(player.hand.length, 16);
    for (let i = 0; i < count; i++) {
      const back = document.createElement('div');
      back.className = 'card-back';
      el.facedownDeck.appendChild(back);
    }
  }

  function renderEventPause() {
    const ev = state.pendingEvent;
    if (!ev) return;
    el.eventIcon.textContent = ev.icon;
    el.eventTitle.textContent = ev.title;
    el.eventMessage.textContent = ev.message;
    const nextPlayer = state.players[ev.nextIndex];
    el.eventNextBtn.textContent = nextPlayer ? `${nextPlayer.name} の番へ` : '次へ';
  }

  function renderResultModal() {
    const sorted = state.players.slice().sort((a, b) => (a.rank || 99) - (b.rank || 99));
    el.resultList.innerHTML = '';
    sorted.forEach((p) => {
      const row = document.createElement('div');
      row.className = 'result-row';
      if (p.rank === 1) row.classList.add('rank-1');
      if (p.status === 'busted') row.classList.add('is-busted');

      const left = document.createElement('div');
      left.className = 'result-left';
      const rk = document.createElement('div');
      rk.className = 'result-rank';
      rk.textContent = `${p.rank}位`;
      const dot = document.createElement('span');
      dot.className = 'player-dot';
      dot.style.background = p.color;
      const nm = document.createElement('div');
      nm.className = 'result-name';
      nm.textContent = p.name;
      left.append(rk, dot, nm);

      const meta = document.createElement('div');
      meta.className = 'result-meta';
      const statusTxt = p.finishReason === 'bust'
        ? '失格（ドボン）'
        : (p.finishReason === 'last' ? '最後まで残り' : '上がり');
      meta.textContent = `${statusTxt} ・ パス ${p.passes}回`;

      row.append(left, meta);
      el.resultList.appendChild(row);
    });
    el.resultModal.hidden = false;
  }

  // Pointer Drag & Tap handling (smooth on iPad Safari, Android, desktop)
  function startHandDrag(e, id) {
    if (state.phase !== 'playing') return;
    if (e.pointerType === 'mouse' && e.button !== 0) return;
    e.preventDefault();
    ensureAudio();

    const originBtn = e.currentTarget;
    dragState = {
      source: 'hand',
      cardId: id,
      pointerId: e.pointerId,
      pointerType: e.pointerType,
      startX: e.clientX,
      startY: e.clientY,
      originEl: originBtn,
      isDragging: false,
      ghostEl: null,
      targetSlotEl: null,
      playable: canStageCard(id),
    };

    window.addEventListener('pointermove', onPointerMove, { passive: false });
    window.addEventListener('pointerup', onPointerUp);
    window.addEventListener('pointercancel', onPointerCancel);
  }

  function startStagedDrag(e, id) {
    if (state.phase !== 'playing') return;
    if (e.pointerType === 'mouse' && e.button !== 0) return;
    e.preventDefault();
    ensureAudio();

    dragState = {
      source: 'board',
      cardId: id,
      pointerId: e.pointerId,
      pointerType: e.pointerType,
      startX: e.clientX,
      startY: e.clientY,
      originEl: e.currentTarget,
      isDragging: false,
      ghostEl: null,
      targetSlotEl: null,
      playable: true,
    };

    window.addEventListener('pointermove', onPointerMove, { passive: false });
    window.addEventListener('pointerup', onPointerUp);
    window.addEventListener('pointercancel', onPointerCancel);
  }

  function onPointerMove(e) {
    if (!dragState || e.pointerId !== dragState.pointerId) return;
    const dx = e.clientX - dragState.startX;
    const dy = e.clientY - dragState.startY;
    const dist = Math.hypot(dx, dy);

    if (!dragState.isDragging && dist > 8) {
      if (!dragState.playable) return;
      dragState.isDragging = true;
      dragState.originEl.classList.add('is-dragging');
      const ghost = document.createElement('div');
      ghost.className = 'drag-ghost';
      ghost.appendChild(createCardFaceEl(dragState.cardId));
      document.body.appendChild(ghost);
      dragState.ghostEl = ghost;

      if (dragState.source === 'hand') {
        const slotEl = el.board.querySelector(`[data-slot-id="${dragState.cardId}"]`);
        if (slotEl) {
          slotEl.classList.add('is-target-slot');
          dragState.targetSlotEl = slotEl;
        }
        el.dropHint.textContent = `場へドロップして ${cardText(dragState.cardId)} を仮置き`;
        el.dropHint.hidden = false;
      } else {
        el.dropHint.textContent = `手札側へドロップして ${cardText(dragState.cardId)} を戻す`;
        el.dropHint.hidden = false;
      }
    }

    if (dragState.isDragging && dragState.ghostEl) {
      e.preventDefault();
      const offsetY = dragState.pointerType === 'touch' ? -46 : -14;
      dragState.ghostEl.style.left = `${e.clientX}px`;
      dragState.ghostEl.style.top = `${e.clientY + offsetY}px`;

      const br = el.boardWrap.getBoundingClientRect();
      const overBoard = e.clientX >= br.left - 18 && e.clientX <= br.right + 18 && e.clientY >= br.top - 18 && e.clientY <= br.bottom + 24;
      el.boardWrap.classList.toggle('is-drop-active', dragState.source === 'hand' && overBoard);
    }
  }

  function cleanupDrag() {
    window.removeEventListener('pointermove', onPointerMove);
    window.removeEventListener('pointerup', onPointerUp);
    window.removeEventListener('pointercancel', onPointerCancel);
    if (!dragState) return;
    if (dragState.ghostEl) dragState.ghostEl.remove();
    if (dragState.originEl) dragState.originEl.classList.remove('is-dragging');
    if (dragState.targetSlotEl) dragState.targetSlotEl.classList.remove('is-target-slot');
    el.boardWrap.classList.remove('is-drop-active');
    el.dropHint.hidden = true;
    dragState = null;
  }

  function onPointerUp(e) {
    if (!dragState || e.pointerId !== dragState.pointerId) return;
    const ds = dragState;
    const x = e.clientX;
    const y = e.clientY;
    cleanupDrag();

    if (ds.isDragging) {
      if (ds.source === 'hand') {
        const br = el.boardWrap.getBoundingClientRect();
        const overBoard = x >= br.left - 24 && x <= br.right + 24 && y >= br.top - 24 && y <= br.bottom + 28;
        if (overBoard) {
          stageCard(ds.cardId);
        }
      } else {
        const hr = el.handDock.getBoundingClientRect();
        if (y >= hr.top - 16) {
          unstageCard(ds.cardId);
        }
      }
    } else {
      // Treated as tap / click
      if (ds.source === 'hand') {
        stageCard(ds.cardId);
      } else {
        unstageCard(ds.cardId);
      }
    }
  }

  function onPointerCancel(e) {
    if (!dragState || e.pointerId !== dragState.pointerId) return;
    cleanupDrag();
  }

  // Confirm modal
  function openConfirm(title, message, okLabel, okClass, callback) {
    el.confirmTitle.textContent = title;
    el.confirmMessage.textContent = message;
    el.confirmOkBtn.textContent = okLabel;
    el.confirmOkBtn.className = `btn ${okClass || 'btn-warn'}`;
    confirmCallback = callback;
    el.confirmModal.hidden = false;
  }

  function closeConfirm() {
    el.confirmModal.hidden = true;
    confirmCallback = null;
  }

  // Settings modal
  let draftSettings = null;

  function openSettings() {
    draftSettings = {
      ...settings,
      playerNames: settings.playerNames.slice(),
    };
    renderSettingsModal();
    el.settingsModal.hidden = false;
  }

  function renderSettingsModal() {
    el.playerCountSeg.querySelectorAll('button').forEach((btn) => {
      btn.classList.toggle('is-selected', Number(btn.dataset.value) === draftSettings.playerCount);
    });
    el.maxPassesSelect.value = String(draftSettings.maxPasses);
    el.multiPlaySeg.querySelectorAll('button').forEach((btn) => {
      const wantMulti = btn.dataset.value === 'multi';
      btn.classList.toggle('is-selected', wantMulti === draftSettings.multiPlay);
    });
    el.allowStrategicPassChk.checked = draftSettings.allowStrategicPass;
    el.showGuidesChk.checked = draftSettings.showGuides;
    el.soundEnabledChk.checked = draftSettings.soundEnabled;

    el.playerNamesInputs.innerHTML = '';
    for (let i = 0; i < draftSettings.playerCount; i++) {
      const wrap = document.createElement('div');
      wrap.className = 'name-field';
      const dot = document.createElement('span');
      dot.className = 'player-dot';
      dot.style.background = PLAYER_COLORS[i];
      const input = document.createElement('input');
      input.type = 'text';
      input.className = 'text-input';
      input.maxLength = 12;
      input.value = draftSettings.playerNames[i] || `プレイヤー${i + 1}`;
      input.placeholder = `プレイヤー${i + 1}`;
      input.addEventListener('input', () => {
        draftSettings.playerNames[i] = input.value;
      });
      wrap.append(dot, input);
      el.playerNamesInputs.appendChild(wrap);
    }

    el.inGameControls.hidden = !state || state.phase === 'finished';
    el.updateStatus.textContent = '';
  }

  function applySettings() {
    const cleanNames = draftSettings.playerNames.map((n, i) => (String(n || '').trim() || `プレイヤー${i + 1}`).slice(0, 12));
    const structuralChanged = state && state.phase !== 'finished' && (
      state.players.length !== draftSettings.playerCount ||
      state.rules.maxPasses !== draftSettings.maxPasses ||
      state.rules.multiPlay !== draftSettings.multiPlay ||
      state.rules.allowStrategicPass !== draftSettings.allowStrategicPass
    );

    settings = {
      ...draftSettings,
      playerNames: cleanNames,
    };
    saveSettings();

    if (state && state.phase !== 'finished') {
      // Update player display names immediately if count didn't change
      if (state.players.length === settings.playerCount) {
        state.players.forEach((p, i) => {
          p.name = settings.playerNames[i];
        });
        saveGameState();
      }
      el.settingsModal.hidden = true;
      if (structuralChanged) {
        openConfirm(
          'ルール変更の適用',
          '人数・パス上限などのルールを変更しました。現在のゲームをやり直して新しい設定を適用しますか？',
          '新しく始める',
          'btn-primary',
          () => startNewGame()
        );
      } else {
        render();
        showToast('設定を保存しました', 1400);
      }
    } else {
      el.settingsModal.hidden = true;
      renderTitle();
      showToast('設定を保存しました', 1400);
    }
  }

  // Wire UI events
  el.startGameBtn.addEventListener('click', () => {
    ensureAudio();
    startNewGame();
  });

  el.resumeGameBtn.addEventListener('click', () => {
    ensureAudio();
    state = loadGameState();
    if (state) {
      reviewMode = false;
      render();
    }
  });

  el.titleSettingsBtn.addEventListener('click', openSettings);
  el.settingsBtn.addEventListener('click', openSettings);
  el.closeSettingsBtn.addEventListener('click', () => { el.settingsModal.hidden = true; });
  el.saveSettingsBtn.addEventListener('click', applySettings);

  el.playerCountSeg.addEventListener('click', (e) => {
    const btn = e.target.closest('button[data-value]');
    if (!btn) return;
    draftSettings.playerCount = Number(btn.dataset.value);
    renderSettingsModal();
  });
  el.maxPassesSelect.addEventListener('change', () => {
    draftSettings.maxPasses = Number(el.maxPassesSelect.value);
  });
  el.multiPlaySeg.addEventListener('click', (e) => {
    const btn = e.target.closest('button[data-value]');
    if (!btn) return;
    draftSettings.multiPlay = btn.dataset.value === 'multi';
    renderSettingsModal();
  });
  el.allowStrategicPassChk.addEventListener('change', () => {
    draftSettings.allowStrategicPass = el.allowStrategicPassChk.checked;
  });
  el.showGuidesChk.addEventListener('change', () => {
    draftSettings.showGuides = el.showGuidesChk.checked;
  });
  el.soundEnabledChk.addEventListener('change', () => {
    draftSettings.soundEnabled = el.soundEnabledChk.checked;
  });

  el.restartGameBtn.addEventListener('click', () => {
    el.settingsModal.hidden = true;
    openConfirm('やり直しの確認', '現在のゲームを終了して、最初から配り直しますか？', 'やり直す', 'btn-warn', () => {
      // Save draft names & rules too
      if (draftSettings) {
        settings = {
          ...draftSettings,
          playerNames: draftSettings.playerNames.map((n, i) => (String(n || '').trim() || `プレイヤー${i + 1}`).slice(0, 12)),
        };
        saveSettings();
      }
      startNewGame();
    });
  });

  el.quitToTitleBtn.addEventListener('click', () => {
    el.settingsModal.hidden = true;
    openConfirm('タイトルへ戻る', 'タイトル画面へ戻りますか？（あとから「前回の続きから再開」できます）', '戻る', 'btn-secondary', () => {
      if (state && state.phase === 'playing') {
        state.phase = 'handoff';
        state.stagedCardIds = [];
        saveGameState();
      }
      state = null;
      render();
    });
  });

  el.rulesBtn.addEventListener('click', () => { el.rulesModal.hidden = false; });
  el.closeRulesBtn.addEventListener('click', () => { el.rulesModal.hidden = true; });
  el.okRulesBtn.addEventListener('click', () => { el.rulesModal.hidden = true; });

  el.confirmCancelBtn.addEventListener('click', closeConfirm);
  el.confirmOkBtn.addEventListener('click', () => {
    const fn = confirmCallback;
    closeConfirm();
    if (fn) fn();
  });

  el.undoBtn.addEventListener('click', () => {
    if (!state || state.phase !== 'playing' || state.stagedCardIds.length === 0) return;
    state.stagedCardIds = [];
    sfx.unstage();
    renderGame();
  });
  el.passBtn.addEventListener('click', requestPass);
  el.confirmBtn.addEventListener('click', commitTurn);

  el.revealHandBtn.addEventListener('click', () => {
    if (!state || state.phase !== 'handoff') return;
    ensureAudio();
    state.phase = 'playing';
    sfx.reveal();
    renderGame();
  });

  el.eventNextBtn.addEventListener('click', () => {
    if (!state || state.phase !== 'event_pause' || !state.pendingEvent) return;
    state.currentPlayerIndex = state.pendingEvent.nextIndex;
    state.pendingEvent = null;
    state.phase = 'handoff';
    saveGameState();
    renderGame();
  });

  el.viewBoardBtn.addEventListener('click', () => {
    reviewMode = true;
    el.resultModal.hidden = true;
    el.boardReviewBar.hidden = false;
  });
  el.showResultAgainBtn.addEventListener('click', () => {
    reviewMode = false;
    el.boardReviewBar.hidden = true;
    renderResultModal();
  });
  el.backTitleBtn.addEventListener('click', () => {
    reviewMode = false;
    clearGameState();
    state = null;
    render();
  });
  el.playAgainBtn.addEventListener('click', () => {
    ensureAudio();
    startNewGame();
  });

  // Update check button (PWA skill requirement)
  el.updateBtn.addEventListener('click', async () => {
    if (!swReg) {
      el.updateStatus.textContent = 'オフラインまたは未登録';
      return;
    }
    el.updateStatus.textContent = '確認中…';
    try {
      await swReg.update();
      if (swReg.waiting) {
        swReg.waiting.postMessage({ type: 'SKIP_WAITING' });
        el.updateStatus.textContent = '更新を適用しています…';
        location.reload();
      } else {
        el.updateStatus.textContent = '最新です';
      }
    } catch (_) {
      el.updateStatus.textContent = '確認に失敗しました';
    }
  });

  // Close modals on backdrop tap (except confirm & result)
  [el.settingsModal, el.rulesModal].forEach((modal) => {
    modal.addEventListener('click', (e) => {
      if (e.target === modal) modal.hidden = true;
    });
  });

  // Initial render: show title screen if no active game (or let user choose resume from title)
  if (state && state.phase !== 'finished') {
    // Keep title screen clean with "前回の続きから再開" button visible!
    state = null;
  }
  render();
})();
