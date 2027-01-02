(() => {
  'use strict';

  const APP_VERSION = '1.2.0';
  const CACHE_VERSION = 'v3';
  const STORAGE_KEY = 'star-heart-game:state';
  const BOARD_W = 800;
  const BOARD_H = 500;
  const COLS_X = [110, 290, 510, 690];
  const ROWS_Y = [100, 255, 410];
  const MAX_PASSES = 2;

  const STAR_SVG = `
    <svg viewBox="0 0 100 100" aria-hidden="true">
      <path d="M50 8 L62.2 33.4 L90.2 37.1 L69.6 56.6 L74.9 84.5 L50 70.9 L25.1 84.5 L30.4 56.6 L9.8 37.1 L37.8 33.4 Z"
            fill="#fcd34d" stroke="#d97706" stroke-width="5.5" stroke-linejoin="round"/>
      <path d="M50 18 L59 36.8 L79.6 39.5 L64.5 53.8 L68.4 74.2 L50 64.2 L31.6 74.2 L35.5 53.8 L20.4 39.5 L41 36.8 Z"
            fill="#fde68a" opacity="0.55"/>
    </svg>`;

  const HEART_SVG = `
    <svg viewBox="0 0 100 100" aria-hidden="true">
      <path d="M50 87 C48 85 13 60 13 34.5 C13 20 24.5 9.5 37 9.5 C44 9.5 48 14.5 50 20 C52 14.5 56 9.5 63 9.5 C75.5 9.5 87 20 87 34.5 C87 60 52 85 50 87 Z"
            fill="#fb5472" stroke="#be123c" stroke-width="5" stroke-linejoin="round"/>
      <path d="M26 34 C26 25 32 19 40 19 C43 19 46 21 48 24"
            fill="none" stroke="#fecdd3" stroke-width="5" stroke-linecap="round" opacity="0.65"/>
    </svg>`;

  // 12 intersections (4 columns x 3 rows)
  const NODES = {};
  const NODE_IDS = [];
  for (let c = 0; c < 4; c++) {
    for (let r = 0; r < 3; r++) {
      const id = `c${c}r${r}`;
      NODES[id] = { id, col: c, row: r, x: COLS_X[c], y: ROWS_Y[r] };
      NODE_IDS.push(id);
    }
  }

  // Exact 15 edges matching the board layout:
  // Left 2x3 grid (7 edges) + center middle bridge ONLY (1 edge) + Right 2x3 grid (7 edges)
  const EDGES = [
    // Left box verticals
    ['c0r0', 'c0r1'], ['c0r1', 'c0r2'],
    ['c1r0', 'c1r1'], ['c1r1', 'c1r2'],
    // Left box horizontals
    ['c0r0', 'c1r0'], ['c0r1', 'c1r1'], ['c0r2', 'c1r2'],
    // Center bridge (middle row only)
    ['c1r1', 'c2r1'],
    // Right box verticals
    ['c2r0', 'c2r1'], ['c2r1', 'c2r2'],
    ['c3r0', 'c3r1'], ['c3r1', 'c3r2'],
    // Right box horizontals
    ['c2r0', 'c3r0'], ['c2r1', 'c3r1'], ['c2r2', 'c3r2'],
  ];

  const ADJ = {};
  NODE_IDS.forEach((id) => { ADJ[id] = []; });
  EDGES.forEach(([a, b]) => {
    ADJ[a].push(b);
    ADJ[b].push(a);
  });

  const START_NODES = {
    star: ['c0r0', 'c0r1', 'c0r2'],
    heart: ['c3r0', 'c3r1', 'c3r2'],
  };

  const GOAL_NODES = {
    star: ['c3r0', 'c3r1', 'c3r2'],
    heart: ['c0r0', 'c0r1', 'c0r2'],
  };

  const PLAYER_LABEL = {
    star: 'ほし',
    heart: 'ハート',
  };

  function opponent(p) {
    return p === 'star' ? 'heart' : 'star';
  }

  function initialPieces() {
    return [
      { id: 's0', owner: 'star', node: 'c0r0' },
      { id: 's1', owner: 'star', node: 'c0r1' },
      { id: 's2', owner: 'star', node: 'c0r2' },
      { id: 'h0', owner: 'heart', node: 'c3r0' },
      { id: 'h1', owner: 'heart', node: 'c3r1' },
      { id: 'h2', owner: 'heart', node: 'c3r2' },
    ];
  }

  // ---------- Storage ----------
  function loadState() {
    try {
      const raw = localStorage.getItem(STORAGE_KEY);
      if (!raw) return null;
      return JSON.parse(raw);
    } catch (_) {
      return null;
    }
  }

  function isValidPieces(arr) {
    if (!Array.isArray(arr) || arr.length !== 6) return false;
    const seenIds = new Set();
    const seenNodes = new Set();
    let sc = 0;
    let hc = 0;
    for (const p of arr) {
      if (!p || typeof p.id !== 'string' || !NODES[p.node]) return false;
      if (p.owner !== 'star' && p.owner !== 'heart') return false;
      if (seenIds.has(p.id) || seenNodes.has(p.node)) return false;
      seenIds.add(p.id);
      seenNodes.add(p.node);
      if (p.owner === 'star') sc++; else hc++;
    }
    return sc === 3 && hc === 3;
  }

  const saved = loadState();
  const state = {
    firstPlayer: saved && (saved.firstPlayer === 'star' || saved.firstPlayer === 'heart') ? saved.firstPlayer : 'star',
    soundEnabled: saved && typeof saved.soundEnabled === 'boolean' ? saved.soundEnabled : true,
    pieces: initialPieces(),
    turn: 'star',
    passes: { star: 0, heart: 0 },
    moveCount: 0,
    winner: null,
    winReason: '',
    lastMoves: { star: null, heart: null },
    selectedId: null,
    history: [],
    winOverlayHidden: false,
  };
  state.turn = state.firstPlayer;

  function sanitizeLastMove(lm, owner, pieces) {
    if (!lm || typeof lm !== 'object') return null;
    if (typeof lm.pieceId !== 'string' || typeof lm.fromNode !== 'string' || !NODES[lm.fromNode]) return null;
    const p = pieces.find((x) => x.id === lm.pieceId && x.owner === owner);
    if (!p || p.node === lm.fromNode || !ADJ[p.node].includes(lm.fromNode)) return null;
    return { pieceId: lm.pieceId, fromNode: lm.fromNode };
  }

  if (saved && saved.game && isValidPieces(saved.game.pieces)) {
    const g = saved.game;
    state.pieces = g.pieces.map((p) => ({ id: p.id, owner: p.owner, node: p.node }));
    state.turn = (g.turn === 'star' || g.turn === 'heart') ? g.turn : state.firstPlayer;
    state.passes = {
      star: Math.min(MAX_PASSES, Math.max(0, Number(g.passes?.star) || 0)),
      heart: Math.min(MAX_PASSES, Math.max(0, Number(g.passes?.heart) || 0)),
    };
    state.moveCount = Math.max(0, Number(g.moveCount) || 0);
    state.winner = (g.winner === 'star' || g.winner === 'heart') ? g.winner : null;
    state.winReason = typeof g.winReason === 'string' ? g.winReason : '';
    state.lastMoves = {
      star: sanitizeLastMove(g.lastMoves?.star, 'star', state.pieces),
      heart: sanitizeLastMove(g.lastMoves?.heart, 'heart', state.pieces),
    };
  }

  function saveState() {
    try {
      localStorage.setItem(STORAGE_KEY, JSON.stringify({
        firstPlayer: state.firstPlayer,
        soundEnabled: state.soundEnabled,
        game: {
          pieces: state.pieces,
          turn: state.turn,
          passes: state.passes,
          moveCount: state.moveCount,
          winner: state.winner,
          winReason: state.winReason,
          lastMoves: state.lastMoves,
        },
      }));
    } catch (_) {}
  }

  // ---------- Audio (Web Audio API, no external files) ----------
  let audioCtx = null;
  function getAudioCtx() {
    if (!state.soundEnabled) return null;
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

  function playTone(freq, dur = 0.09, type = 'sine', vol = 0.08, delay = 0) {
    const ctx = getAudioCtx();
    if (!ctx) return;
    const now = ctx.currentTime + delay;
    const osc = ctx.createOscillator();
    const gain = ctx.createGain();
    osc.type = type;
    osc.frequency.setValueAtTime(freq, now);
    gain.gain.setValueAtTime(0.0001, now);
    gain.gain.exponentialRampToValueAtTime(vol, now + 0.012);
    gain.gain.exponentialRampToValueAtTime(0.0001, now + dur);
    osc.connect(gain);
    gain.connect(ctx.destination);
    osc.start(now);
    osc.stop(now + dur + 0.02);
  }

  const sfx = {
    select: () => playTone(560, 0.055, 'triangle', 0.05),
    move: () => {
      playTone(440, 0.08, 'triangle', 0.075, 0);
      playTone(620, 0.08, 'sine', 0.055, 0.04);
    },
    pass: () => {
      playTone(300, 0.12, 'sine', 0.07, 0);
      playTone(230, 0.14, 'sine', 0.06, 0.08);
    },
    undo: () => playTone(380, 0.07, 'triangle', 0.05),
    win: () => {
      playTone(523.25, 0.16, 'triangle', 0.08, 0);
      playTone(659.25, 0.16, 'triangle', 0.08, 0.11);
      playTone(783.99, 0.20, 'triangle', 0.085, 0.22);
      playTone(1046.5, 0.38, 'triangle', 0.09, 0.34);
    },
  };

  // ---------- Helpers ----------
  function snapshot() {
    return {
      pieces: state.pieces.map((p) => ({ ...p })),
      turn: state.turn,
      passes: { ...state.passes },
      moveCount: state.moveCount,
      winner: state.winner,
      winReason: state.winReason,
      lastMoves: {
        star: state.lastMoves.star ? { ...state.lastMoves.star } : null,
        heart: state.lastMoves.heart ? { ...state.lastMoves.heart } : null,
      },
    };
  }

  function occupiedSet() {
    return new Set(state.pieces.map((p) => p.node));
  }

  function legalMovesForPiece(piece) {
    if (!piece) return [];
    const occ = occupiedSet();
    const lm = state.lastMoves[piece.owner];
    const blockedNode = (lm && lm.pieceId === piece.id) ? lm.fromNode : null;
    return ADJ[piece.node].filter((nId) => !occ.has(nId) && nId !== blockedNode);
  }

  function blockedPrevNodeForPiece(piece) {
    if (!piece) return null;
    const lm = state.lastMoves[piece.owner];
    if (!lm || lm.pieceId !== piece.id) return null;
    const occ = occupiedSet();
    return (ADJ[piece.node].includes(lm.fromNode) && !occ.has(lm.fromNode)) ? lm.fromNode : null;
  }

  function hasAnyLegalMove(player) {
    return state.pieces.some((p) => p.owner === player && legalMovesForPiece(p).length > 0);
  }

  function checkGoalWin(player) {
    const goal = GOAL_NODES[player];
    const ownedNodes = new Set(state.pieces.filter((p) => p.owner === player).map((p) => p.node));
    return goal.every((gId) => ownedNodes.has(gId));
  }

  function nodePercent(nodeId) {
    const n = NODES[nodeId];
    return {
      left: (n.x / BOARD_W) * 100,
      top: (n.y / BOARD_H) * 100,
    };
  }

  // ---------- DOM Refs ----------
  const el = {
    cardStar: document.getElementById('cardStar'),
    cardHeart: document.getElementById('cardHeart'),
    passMeterStar: document.getElementById('passMeterStar'),
    passMeterHeart: document.getElementById('passMeterHeart'),
    passCountStar: document.getElementById('passCountStar'),
    passCountHeart: document.getElementById('passCountHeart'),
    noticeBar: document.getElementById('noticeBar'),
    boardWrap: document.getElementById('boardWrap'),
    edgesLayer: document.getElementById('edgesLayer'),
    nodesLayer: document.getElementById('nodesLayer'),
    targetsLayer: document.getElementById('targetsLayer'),
    piecesLayer: document.getElementById('piecesLayer'),
    undoBtn: document.getElementById('undoBtn'),
    passBtn: document.getElementById('passBtn'),
    resetBtn: document.getElementById('resetBtn'),
    toast: document.getElementById('toast'),
    winInspectBar: document.getElementById('winInspectBar'),
    winInspectText: document.getElementById('winInspectText'),
    showWinAgainBtn: document.getElementById('showWinAgainBtn'),
    winOverlay: document.getElementById('winOverlay'),
    confettiLayer: document.getElementById('confettiLayer'),
    winEmblem: document.getElementById('winEmblem'),
    winTitle: document.getElementById('winTitle'),
    winReason: document.getElementById('winReason'),
    playAgainBtn: document.getElementById('playAgainBtn'),
    winUndoBtn: document.getElementById('winUndoBtn'),
    viewBoardBtn: document.getElementById('viewBoardBtn'),
    passConfirmModal: document.getElementById('passConfirmModal'),
    passConfirmText: document.getElementById('passConfirmText'),
    passCancelBtn: document.getElementById('passCancelBtn'),
    passConfirmOkBtn: document.getElementById('passConfirmOkBtn'),
    resetConfirmModal: document.getElementById('resetConfirmModal'),
    resetCancelBtn: document.getElementById('resetCancelBtn'),
    resetConfirmOkBtn: document.getElementById('resetConfirmOkBtn'),
    settingsBtn: document.getElementById('settingsBtn'),
    settingsModal: document.getElementById('settingsModal'),
    closeSettingsBtn: document.getElementById('closeSettingsBtn'),
    firstStarBtn: document.getElementById('firstStarBtn'),
    firstHeartBtn: document.getElementById('firstHeartBtn'),
    applyFirstNowWrap: document.getElementById('applyFirstNowWrap'),
    applyFirstNowBtn: document.getElementById('applyFirstNowBtn'),
    soundToggleBtn: document.getElementById('soundToggleBtn'),
    updateBtn: document.getElementById('updateBtn'),
    appVersionText: document.getElementById('appVersionText'),
    updateStatus: document.getElementById('updateStatus'),
  };

  let toastTimer = null;
  function showToast(msg, ms = 1800) {
    el.toast.textContent = msg;
    el.toast.hidden = false;
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => { el.toast.hidden = true; }, ms);
  }

  // ---------- Build Static SVG Board & Persistent Elements ----------
  const SVG_NS = 'http://www.w3.org/2000/svg';
  const edgeEls = {};
  const targetEls = {};
  const pieceEls = {};

  function buildBoard() {
    el.edgesLayer.innerHTML = '';
    el.nodesLayer.innerHTML = '';
    el.targetsLayer.innerHTML = '';
    el.piecesLayer.innerHTML = '';

    EDGES.forEach(([a, b]) => {
      const na = NODES[a];
      const nb = NODES[b];
      const line = document.createElementNS(SVG_NS, 'line');
      line.setAttribute('x1', na.x);
      line.setAttribute('y1', na.y);
      line.setAttribute('x2', nb.x);
      line.setAttribute('y2', nb.y);
      const isBridge = (a === 'c1r1' && b === 'c2r1') || (a === 'c2r1' && b === 'c1r1');
      line.setAttribute('class', isBridge ? 'board-edge board-edge-bridge' : 'board-edge');
      el.edgesLayer.appendChild(line);
      edgeEls[`${a}-${b}`] = line;
      edgeEls[`${b}-${a}`] = line;
    });

    NODE_IDS.forEach((id) => {
      const n = NODES[id];
      const c = document.createElementNS(SVG_NS, 'circle');
      c.setAttribute('cx', n.x);
      c.setAttribute('cy', n.y);
      c.setAttribute('r', '17');
      let cls = 'node-dot';
      if (n.col === 0) cls += ' node-dot-heart-goal';
      if (n.col === 3) cls += ' node-dot-star-goal';
      c.setAttribute('class', cls);
      el.nodesLayer.appendChild(c);

      const t = document.createElement('button');
      t.type = 'button';
      t.className = 'node-target';
      const pos = nodePercent(id);
      t.style.left = `${pos.left}%`;
      t.style.top = `${pos.top}%`;
      t.setAttribute('aria-label', `マス ${n.col + 1}列 ${n.row + 1}行`);
      t.dataset.node = id;
      t.addEventListener('click', () => onNodeTap(id));
      el.targetsLayer.appendChild(t);
      targetEls[id] = t;
    });

    // Create 6 persistent piece buttons so CSS left/top transition slides smoothly
    initialPieces().forEach((p) => {
      const btn = document.createElement('button');
      btn.type = 'button';
      btn.dataset.pieceId = p.id;
      btn.className = `piece piece-${p.owner}`;
      btn.innerHTML = p.owner === 'star' ? STAR_SVG : HEART_SVG;
      btn.setAttribute('aria-label', `${PLAYER_LABEL[p.owner]}のコマ`);
      attachPiecePointer(btn, p.id);
      el.piecesLayer.appendChild(btn);
      pieceEls[p.id] = btn;
    });
  }

  // ---------- Pointer Drag + Tap Handling ----------
  let drag = null;

  function findClosestValidNode(clientX, clientY, validNodes) {
    if (!validNodes.length) return null;
    const rect = el.boardWrap.getBoundingClientRect();
    let best = null;
    let bestDist = Infinity;
    for (const nId of validNodes) {
      const pos = nodePercent(nId);
      const nx = rect.left + (pos.left / 100) * rect.width;
      const ny = rect.top + (pos.top / 100) * rect.height;
      const d = Math.hypot(clientX - nx, clientY - ny);
      if (d < bestDist) {
        bestDist = d;
        best = nId;
      }
    }
    const threshold = rect.width * 0.16;
    return bestDist <= threshold ? best : null;
  }

  function attachPiecePointer(btn, pieceId) {
    btn.addEventListener('pointerdown', (e) => {
      if (state.winner) return;
      const piece = state.pieces.find((p) => p.id === pieceId);
      if (!piece || piece.owner !== state.turn) return;
      if (e.button !== undefined && e.button !== 0) return;

      e.preventDefault();
      e.stopPropagation();

      const wasSelected = state.selectedId === pieceId;
      const valid = legalMovesForPiece(piece);
      if (!wasSelected) {
        state.selectedId = pieceId;
        sfx.select();
        render();
      }

      try { btn.setPointerCapture(e.pointerId); } catch (_) {}

      drag = {
        pieceId,
        pointerId: e.pointerId,
        startX: e.clientX,
        startY: e.clientY,
        moved: false,
        wasSelected,
        valid,
        hoverNode: null,
      };
    });

    btn.addEventListener('pointermove', (e) => {
      if (!drag || drag.pointerId !== e.pointerId || drag.pieceId !== pieceId) return;
      const dx = e.clientX - drag.startX;
      const dy = e.clientY - drag.startY;
      if (!drag.moved && Math.hypot(dx, dy) > 8) {
        drag.moved = true;
        btn.classList.add('dragging');
      }
      if (!drag.moved) return;

      e.preventDefault();
      const rect = el.boardWrap.getBoundingClientRect();
      const px = ((e.clientX - rect.left) / rect.width) * 100;
      const py = ((e.clientY - rect.top) / rect.height) * 100;
      btn.style.left = `${Math.max(4, Math.min(96, px))}%`;
      btn.style.top = `${Math.max(4, Math.min(96, py))}%`;

      const target = findClosestValidNode(e.clientX, e.clientY, drag.valid);
      if (target !== drag.hoverNode) {
        if (drag.hoverNode && targetEls[drag.hoverNode]) {
          targetEls[drag.hoverNode].classList.remove('drop-hover');
        }
        drag.hoverNode = target;
        if (target && targetEls[target]) {
          targetEls[target].classList.add('drop-hover');
        }
      }
    });

    function finishDrag(e, cancelled) {
      if (!drag || drag.pointerId !== e.pointerId || drag.pieceId !== pieceId) return;
      const d = drag;
      drag = null;

      if (d.hoverNode && targetEls[d.hoverNode]) {
        targetEls[d.hoverNode].classList.remove('drop-hover');
      }
      btn.classList.remove('dragging');
      try { btn.releasePointerCapture(e.pointerId); } catch (_) {}

      if (cancelled) {
        render();
        return;
      }

      if (d.moved) {
        const dropNode = findClosestValidNode(e.clientX, e.clientY, d.valid);
        if (dropNode) {
          executeMove(d.pieceId, dropNode);
        } else {
          const piece = state.pieces.find((p) => p.id === d.pieceId);
          const blockedPrev = blockedPrevNodeForPiece(piece);
          if (blockedPrev && findClosestValidNode(e.clientX, e.clientY, [blockedPrev])) {
            showToast('直前に動かしたコマは元の場所に戻せません');
          }
          render();
        }
      } else if (d.wasSelected) {
        state.selectedId = null;
        render();
      }
    }

    btn.addEventListener('pointerup', (e) => finishDrag(e, false));
    btn.addEventListener('pointercancel', (e) => finishDrag(e, true));
  }

  function onNodeTap(nodeId) {
    if (state.winner) return;
    if (!state.selectedId) return;
    const piece = state.pieces.find((p) => p.id === state.selectedId);
    if (!piece || piece.owner !== state.turn) {
      state.selectedId = null;
      render();
      return;
    }
    const valid = legalMovesForPiece(piece);
    if (valid.includes(nodeId)) {
      executeMove(piece.id, nodeId);
    } else if (nodeId === blockedPrevNodeForPiece(piece)) {
      showToast('直前に動かしたコマは元の場所に戻せません');
    } else {
      state.selectedId = null;
      render();
    }
  }

  // ---------- Game Actions ----------
  function executeMove(pieceId, toNode) {
    const piece = state.pieces.find((p) => p.id === pieceId);
    if (!piece || piece.owner !== state.turn || state.winner) return;
    const valid = legalMovesForPiece(piece);
    if (!valid.includes(toNode)) return;

    state.history.push(snapshot());
    const fromNode = piece.node;
    piece.node = toNode;
    state.lastMoves[piece.owner] = { pieceId: piece.id, fromNode };
    state.moveCount++;
    state.selectedId = null;

    if (checkGoalWin(piece.owner)) {
      state.winner = piece.owner;
      state.winReason = '相手の陣地に3つ揃えました！';
      state.winOverlayHidden = false;
      sfx.win();
      saveState();
      render();
      spawnConfetti(piece.owner);
      return;
    }

    state.turn = opponent(state.turn);
    sfx.move();
    saveState();
    render();
  }

  function executePass(isForced = false) {
    if (state.winner) return;
    const p = state.turn;
    state.history.push(snapshot());
    state.selectedId = null;
    state.lastMoves[p] = null;
    state.passes[p] = Math.min(MAX_PASSES, state.passes[p] + 1);

    if (state.passes[p] >= MAX_PASSES) {
      const winner = opponent(p);
      state.winner = winner;
      state.winReason = isForced
        ? `${PLAYER_LABEL[p]}が動かせず、2回パスしたため`
        : `${PLAYER_LABEL[p]}が2回パスしたため`;
      state.winOverlayHidden = false;
      sfx.win();
      saveState();
      render();
      spawnConfetti(winner);
      return;
    }

    state.turn = opponent(p);
    sfx.pass();
    showToast(`${PLAYER_LABEL[p]}がパスしました (${state.passes[p]}/${MAX_PASSES})`);
    saveState();
    render();
  }

  function onPassClick() {
    if (state.winner) return;
    const p = state.turn;
    const canMove = hasAnyLegalMove(p);
    if (state.passes[p] === 0) {
      executePass(!canMove);
    } else {
      if (!canMove) {
        executePass(true);
      } else {
        el.passConfirmText.textContent =
          `${PLAYER_LABEL[p]}の2回目のパスです。ここでパスすると${PLAYER_LABEL[p]}の負け（${PLAYER_LABEL[opponent(p)]}の勝ち）になります。本当にパスしますか？`;
        el.passConfirmModal.hidden = false;
      }
    }
  }

  function undoMove() {
    if (!state.history.length) return;
    const prev = state.history.pop();
    state.pieces = prev.pieces;
    state.turn = prev.turn;
    state.passes = prev.passes;
    state.moveCount = prev.moveCount;
    state.winner = prev.winner;
    state.winReason = prev.winReason;
    state.lastMoves = prev.lastMoves
      ? {
          star: prev.lastMoves.star ? { ...prev.lastMoves.star } : null,
          heart: prev.lastMoves.heart ? { ...prev.lastMoves.heart } : null,
        }
      : { star: null, heart: null };
    state.selectedId = null;
    state.winOverlayHidden = false;
    sfx.undo();
    saveState();
    render();
  }

  function resetGame() {
    state.pieces = initialPieces();
    state.turn = state.firstPlayer;
    state.passes = { star: 0, heart: 0 };
    state.moveCount = 0;
    state.winner = null;
    state.winReason = '';
    state.lastMoves = { star: null, heart: null };
    state.selectedId = null;
    state.history = [];
    state.winOverlayHidden = false;
    el.confettiLayer.innerHTML = '';
    saveState();
    render();
  }

  function spawnConfetti(winner) {
    el.confettiLayer.innerHTML = '';
    const palette = winner === 'star'
      ? ['#fcd34d', '#fbbf24', '#fef08a', '#f59e0b', '#ffffff']
      : ['#fb5472', '#f43f5e', '#fecdd3', '#fb7185', '#ffffff'];
    for (let i = 0; i < 36; i++) {
      const d = document.createElement('span');
      d.className = 'confetti-dot';
      d.style.left = `${Math.random() * 100}%`;
      d.style.background = palette[i % palette.length];
      d.style.width = `${8 + Math.random() * 10}px`;
      d.style.height = `${8 + Math.random() * 10}px`;
      d.style.borderRadius = i % 3 === 0 ? '50%' : '3px';
      d.style.animationDuration = `${2.2 + Math.random() * 1.8}s`;
      d.style.animationDelay = `${Math.random() * 0.45}s`;
      el.confettiLayer.appendChild(d);
    }
  }

  // ---------- Render ----------
  function updatePassMeter(meterEl, countEl, count) {
    countEl.textContent = `${count}/${MAX_PASSES}`;
    const pips = meterEl.querySelectorAll('.pass-pip');
    pips.forEach((pip, idx) => {
      pip.classList.remove('used', 'used-danger');
      if (idx < count) {
        pip.classList.add(count >= MAX_PASSES ? 'used-danger' : 'used');
      }
    });
  }

  function render() {
    const active = state.turn;
    const canMove = !state.winner && hasAnyLegalMove(active);

    // Player cards
    el.cardStar.classList.toggle('active', !state.winner && active === 'star');
    el.cardHeart.classList.toggle('active', !state.winner && active === 'heart');
    updatePassMeter(el.passMeterStar, el.passCountStar, state.passes.star);
    updatePassMeter(el.passMeterHeart, el.passCountHeart, state.passes.heart);

    // Notice bar
    el.noticeBar.className = 'notice-bar';
    if (state.winner) {
      el.noticeBar.textContent = `${PLAYER_LABEL[state.winner]}の勝ち！`;
    } else if (!canMove) {
      if (state.passes[active] === 1) {
        el.noticeBar.textContent = `動かせるコマがありません！2回目のパスで${PLAYER_LABEL[active]}の負けです`;
        el.noticeBar.classList.add('notice-danger');
      } else {
        el.noticeBar.textContent = '動かせるコマがありません！下の「パス」を押してください';
        el.noticeBar.classList.add('notice-warn');
      }
    } else if (state.selectedId) {
      const selP = state.pieces.find((p) => p.id === state.selectedId);
      const selValid = selP ? legalMovesForPiece(selP) : [];
      const selBlockedPrev = selP ? blockedPrevNodeForPiece(selP) : null;
      if (selValid.length === 0 && selBlockedPrev) {
        el.noticeBar.textContent = 'このコマは戻せません（×は直前にいた場所）';
        el.noticeBar.classList.add('notice-warn');
      } else if (selBlockedPrev) {
        el.noticeBar.textContent = '光っている交点へ移動（×は直前にいた場所で不可）';
      } else {
        el.noticeBar.textContent = '光っている交点をタップ（またはドラッグ）して移動';
      }
    } else {
      el.noticeBar.textContent = `${PLAYER_LABEL[active]}の番です（線の上を1つ動かせます）`;
    }

    // Selected piece & valid targets
    const selPiece = state.selectedId ? state.pieces.find((p) => p.id === state.selectedId) : null;
    const validNodes = (selPiece && !state.winner && selPiece.owner === active)
      ? legalMovesForPiece(selPiece)
      : [];

    // Edges highlight
    EDGES.forEach(([a, b]) => {
      const line = edgeEls[`${a}-${b}`];
      const isBridge = (a === 'c1r1' && b === 'c2r1') || (a === 'c2r1' && b === 'c1r1');
      line.setAttribute('class', isBridge ? 'board-edge board-edge-bridge' : 'board-edge');
    });
    if (selPiece) {
      validNodes.forEach((nId) => {
        const line = edgeEls[`${selPiece.node}-${nId}`];
        if (line) {
          line.setAttribute('class', active === 'star'
            ? 'board-edge board-edge-active-star'
            : 'board-edge board-edge-active-heart');
        }
      });
    }

    // Targets highlight
    const blockedPrevNode = (selPiece && !state.winner && selPiece.owner === active)
      ? blockedPrevNodeForPiece(selPiece)
      : null;
    NODE_IDS.forEach((id) => {
      const t = targetEls[id];
      t.classList.remove('valid-star', 'valid-heart', 'blocked-prev');
      if (validNodes.includes(id)) {
        t.classList.add(active === 'star' ? 'valid-star' : 'valid-heart');
      } else if (id === blockedPrevNode) {
        t.classList.add('blocked-prev');
      }
    });

    // Pieces positioning
    state.pieces.forEach((p) => {
      const btn = pieceEls[p.id];
      const pos = nodePercent(p.node);
      btn.style.left = `${pos.left}%`;
      btn.style.top = `${pos.top}%`;
      btn.classList.toggle('selected', state.selectedId === p.id && !state.winner);
      btn.classList.toggle('selectable', !state.winner && p.owner === active);
      btn.classList.toggle('not-turn', !!state.winner || p.owner !== active);
    });

    // Action bar buttons
    el.undoBtn.disabled = state.history.length === 0;

    el.passBtn.className = 'act-btn act-pass';
    el.passBtn.disabled = !!state.winner;
    const pCount = state.passes[active];
    if (state.winner) {
      el.passBtn.textContent = 'パス';
    } else if (pCount === 1) {
      el.passBtn.textContent = `パス (1/${MAX_PASSES}・次で負け)`;
      el.passBtn.classList.add(canMove ? 'pass-caution' : 'pass-must-danger');
    } else {
      el.passBtn.textContent = `パス (${pCount}/${MAX_PASSES})`;
      if (!canMove) el.passBtn.classList.add('pass-must-warn');
    }

    // Victory overlay
    if (state.winner && !state.winOverlayHidden) {
      const card = el.winOverlay.querySelector('.win-card');
      card.className = `win-card win-${state.winner}`;
      el.winEmblem.innerHTML = state.winner === 'star' ? STAR_SVG : HEART_SVG;
      el.winTitle.textContent = `${PLAYER_LABEL[state.winner]}の勝ち！`;
      el.winReason.textContent = state.winReason;
      el.winUndoBtn.disabled = state.history.length === 0;
      el.winOverlay.hidden = false;
      el.winInspectBar.hidden = true;
    } else if (state.winner && state.winOverlayHidden) {
      el.winOverlay.hidden = true;
      el.winInspectText.textContent = `${PLAYER_LABEL[state.winner]}の勝ち！`;
      el.winInspectBar.hidden = false;
    } else {
      el.winOverlay.hidden = true;
      el.winInspectBar.hidden = true;
    }

    // Settings UI sync
    el.firstStarBtn.setAttribute('aria-checked', String(state.firstPlayer === 'star'));
    el.firstHeartBtn.setAttribute('aria-checked', String(state.firstPlayer === 'heart'));
    el.soundToggleBtn.setAttribute('aria-pressed', String(state.soundEnabled));
    el.soundToggleBtn.textContent = state.soundEnabled ? 'ON' : 'OFF';

    const inProgress = state.moveCount > 0 || state.passes.star > 0 || state.passes.heart > 0 || !!state.winner;
    el.applyFirstNowWrap.hidden = !(inProgress && state.firstPlayer !== getFirstOfCurrentOrDiff());
  }

  function getFirstOfCurrentOrDiff() {
    // Show "すぐこの設定で始める" whenever a game is underway and firstPlayer doesn't match turn at start
    if (state.history.length === 0 && !state.winner && state.moveCount === 0 && state.passes.star === 0 && state.passes.heart === 0) {
      return state.firstPlayer;
    }
    return state.firstPlayer === 'star' ? 'heart' : 'star';
  }

  // ---------- Event Wiring ----------
  el.undoBtn.addEventListener('click', undoMove);
  el.winUndoBtn.addEventListener('click', undoMove);
  el.passBtn.addEventListener('click', onPassClick);

  el.resetBtn.addEventListener('click', () => {
    const inProgress = (state.moveCount > 0 || state.passes.star > 0 || state.passes.heart > 0) && !state.winner;
    if (inProgress) {
      el.resetConfirmModal.hidden = false;
    } else {
      resetGame();
    }
  });

  el.playAgainBtn.addEventListener('click', resetGame);
  el.viewBoardBtn.addEventListener('click', () => {
    state.winOverlayHidden = true;
    render();
  });
  el.showWinAgainBtn.addEventListener('click', () => {
    state.winOverlayHidden = false;
    render();
  });

  el.passCancelBtn.addEventListener('click', () => { el.passConfirmModal.hidden = true; });
  el.passConfirmOkBtn.addEventListener('click', () => {
    el.passConfirmModal.hidden = true;
    executePass(false);
  });

  el.resetCancelBtn.addEventListener('click', () => { el.resetConfirmModal.hidden = true; });
  el.resetConfirmOkBtn.addEventListener('click', () => {
    el.resetConfirmModal.hidden = true;
    resetGame();
  });

  el.settingsBtn.addEventListener('click', () => { el.settingsModal.hidden = false; render(); });
  el.closeSettingsBtn.addEventListener('click', () => { el.settingsModal.hidden = true; });

  function setFirstPlayer(p) {
    state.firstPlayer = p;
    const isFresh = state.moveCount === 0 && state.passes.star === 0 && state.passes.heart === 0 && !state.winner;
    if (isFresh) {
      state.turn = p;
      state.selectedId = null;
      showToast(`先攻を「${PLAYER_LABEL[p]}」にしました`);
    }
    saveState();
    render();
  }

  el.firstStarBtn.addEventListener('click', () => setFirstPlayer('star'));
  el.firstHeartBtn.addEventListener('click', () => setFirstPlayer('heart'));
  el.applyFirstNowBtn.addEventListener('click', () => {
    el.settingsModal.hidden = true;
    resetGame();
    showToast(`${PLAYER_LABEL[state.firstPlayer]}先攻で始めました`);
  });

  el.soundToggleBtn.addEventListener('click', () => {
    state.soundEnabled = !state.soundEnabled;
    if (state.soundEnabled) sfx.select();
    saveState();
    render();
  });

  // Close overlays when tapping dimmed backdrop
  [el.settingsModal, el.passConfirmModal, el.resetConfirmModal].forEach((modal) => {
    modal.addEventListener('click', (e) => {
      if (e.target === modal) modal.hidden = true;
    });
  });

  // Deselect when tapping empty board area
  el.boardWrap.addEventListener('click', (e) => {
    if (e.target === el.boardWrap || e.target.closest('svg')) {
      if (state.selectedId) {
        state.selectedId = null;
        render();
      }
    }
  });

  document.addEventListener('keydown', (e) => {
    if (e.key === 'Escape') {
      el.settingsModal.hidden = true;
      el.passConfirmModal.hidden = true;
      el.resetConfirmModal.hidden = true;
    }
  });

  // ---------- Service Worker & Update Check ----------
  let swReg = null;
  let reloadingForSw = false;

  if ('serviceWorker' in navigator) {
    navigator.serviceWorker.register('./sw.js', { scope: './' })
      .then((reg) => {
        swReg = reg;
      })
      .catch(() => {});

    navigator.serviceWorker.addEventListener('controllerchange', () => {
      if (reloadingForSw) return;
      reloadingForSw = true;
      location.reload();
    });
  }

  el.updateBtn.addEventListener('click', async () => {
    if (!('serviceWorker' in navigator) || !swReg) {
      el.updateStatus.textContent = '更新確認はHTTPS公開後に利用できます';
      return;
    }
    el.updateBtn.disabled = true;
    el.updateStatus.textContent = '更新を確認しています…';
    try {
      await swReg.update();
      if (swReg.waiting) {
        el.updateStatus.textContent = '新しいバージョンを適用しています…';
        swReg.waiting.postMessage({ type: 'SKIP_WAITING' });
        return;
      }
      if (swReg.installing) {
        el.updateStatus.textContent = '新しいバージョンを読み込んでいます…';
        const w = swReg.installing;
        w.addEventListener('statechange', () => {
          if (w.state === 'installed' && swReg.waiting) {
            swReg.waiting.postMessage({ type: 'SKIP_WAITING' });
          } else if (w.state === 'activated') {
            el.updateStatus.textContent = '更新が完了しました';
          }
        });
        return;
      }
      el.updateStatus.textContent = '最新バージョンです';
    } catch (_) {
      el.updateStatus.textContent = '更新確認に失敗しました（通信状況を確認してください）';
    } finally {
      el.updateBtn.disabled = false;
    }
  });

  // ---------- Init ----------
  if (el.appVersionText) {
    el.appVersionText.textContent = `バージョン: v${APP_VERSION} (キャッシュ ${CACHE_VERSION})`;
  }
  buildBoard();
  render();
})();
