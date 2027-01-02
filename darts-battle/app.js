(() => {
  'use strict';

  const STORAGE_SETTINGS = 'darts-battle:settings';

  // Official dartboard number order clockwise starting at 12 o'clock (20)
  const BOARD_NUMBERS = [20, 1, 18, 4, 13, 6, 10, 15, 2, 17, 3, 19, 7, 16, 8, 11, 14, 9, 12, 5];
  const CRICKET_TARGETS = [20, 19, 18, 17, 16, 15, 25];

  // Normalized radii (double outer edge = 1.0)
  const R_BULL_IN  = 0.062;
  const R_BULL_OUT = 0.125;
  const R_TRP_IN   = 0.56;
  const R_TRP_OUT  = 0.645;
  const R_DBL_IN   = 0.915;
  const R_DBL_OUT  = 1.00;
  const AIM_RANGE  = 1.06; // crosshair sweeps slightly past double ring

  // Meter speeds (half-period ms from edge to edge)
  const SPEED_CONFIG = {
    1: { ms: 1500, label: 'とてもゆっくり' },
    2: { ms: 1000, label: 'ゆっくり' },
    3: { ms: 620,  label: 'ふつう' },
    4: { ms: 340,  label: 'はやい' },
    5: { ms: 150,  label: 'めちゃくちゃ早い' }
  };

  const MODE_INFO = {
    '3turns': {
      name: '3ターン勝負',
      desc: '3投×3ターンを交互に行い、合計点数が高い方の勝利！同点時は延長1Rのサドンデスで決着をつけます。'
    },
    '501': {
      name: '501',
      desc: '501点から減点し、ぴったり0にした方の勝利。バースト時はそのターンの開始点へ戻ります。'
    },
    '301': {
      name: '301',
      desc: '301点から減点するスピード勝負。ぴったり0にした方の勝利です。'
    },
    'cricket': {
      name: 'クリケット',
      desc: '20〜15とBULLに3マークして陣地をクローズ！相手が開いている陣地に当てると加点。全クローズ＆相手以上の得点で勝利です。'
    }
  };

  const OUT_LABEL = {
    open: 'オープンアウト',
    double: 'ダブルアウト',
    master: 'マスターアウト'
  };

  const DEFAULT_SETTINGS = {
    mode: '3turns',
    outRule: 'double',
    speed: 3,
    starter: '0', // '0' | '1' | 'random'
    names: ['P1', 'P2'],
    sound: true
  };

  function loadSettings() {
    try {
      const raw = localStorage.getItem(STORAGE_SETTINGS);
      if (!raw) return deepClone(DEFAULT_SETTINGS);
      const parsed = JSON.parse(raw);
      return {
        mode: MODE_INFO[parsed.mode] ? parsed.mode : '3turns',
        outRule: OUT_LABEL[parsed.outRule] ? parsed.outRule : 'double',
        speed: SPEED_CONFIG[parsed.speed] ? Number(parsed.speed) : 3,
        starter: ['0', '1', 'random'].includes(String(parsed.starter)) ? String(parsed.starter) : '0',
        names: [
          typeof parsed.names?.[0] === 'string' && parsed.names[0].trim() ? parsed.names[0].trim().slice(0, 10) : 'P1',
          typeof parsed.names?.[1] === 'string' && parsed.names[1].trim() ? parsed.names[1].trim().slice(0, 10) : 'P2'
        ],
        sound: parsed.sound !== false
      };
    } catch (_) {
      return deepClone(DEFAULT_SETTINGS);
    }
  }

  function saveSettings(s) {
    try {
      localStorage.setItem(STORAGE_SETTINGS, JSON.stringify(s));
    } catch (_) {}
  }

  // Fallback clone for older Safari
  function deepClone(obj) {
    return JSON.parse(JSON.stringify(obj));
  }

  // ---------------------------------------------------------
  // Web Audio API Sound Effects
  // ---------------------------------------------------------
  let audioCtx = null;
  function ensureAudio() {
    if (!audioCtx) {
      const AC = window.AudioContext || window.webkitAudioContext;
      if (AC) audioCtx = new AC();
    }
    if (audioCtx && audioCtx.state === 'suspended') {
      audioCtx.resume().catch(() => {});
    }
    return audioCtx;
  }

  function playTone(freq, dur, type = 'sine', vol = 0.14, delay = 0, slideTo = null) {
    if (!settings.sound) return;
    const ctx = ensureAudio();
    if (!ctx) return;
    const now = ctx.currentTime + delay;
    const osc = ctx.createOscillator();
    const gain = ctx.createGain();
    osc.type = type;
    osc.frequency.setValueAtTime(freq, now);
    if (slideTo) osc.frequency.exponentialRampToValueAtTime(slideTo, now + dur);
    gain.gain.setValueAtTime(0.0001, now);
    gain.gain.linearRampToValueAtTime(vol, now + 0.01);
    gain.gain.exponentialRampToValueAtTime(0.0001, now + dur);
    osc.connect(gain);
    gain.connect(ctx.destination);
    osc.start(now);
    osc.stop(now + dur + 0.02);
  }

  const sfx = {
    lockY() {
      playTone(540, 0.06, 'triangle', 0.15, 0, 720);
    },
    lockX() {
      playTone(760, 0.06, 'triangle', 0.16, 0, 960);
    },
    thud(kind) {
      // Board thud
      playTone(135, 0.09, 'sine', 0.22, 0, 52);
      if (kind === 'dbull') {
        playTone(523.25, 0.14, 'triangle', 0.16, 0.03);
        playTone(783.99, 0.18, 'triangle', 0.16, 0.09);
        playTone(1046.5, 0.28, 'sine', 0.18, 0.16);
      } else if (kind === 'bull') {
        playTone(440, 0.14, 'triangle', 0.15, 0.03);
        playTone(659.25, 0.2, 'sine', 0.16, 0.1);
      } else if (kind === 'triple') {
        playTone(587.33, 0.12, 'triangle', 0.14, 0.03);
        playTone(880, 0.18, 'sine', 0.14, 0.09);
      } else if (kind === 'double') {
        playTone(493.88, 0.12, 'triangle', 0.12, 0.03);
      } else if (kind === 'miss') {
        playTone(180, 0.14, 'sawtooth', 0.06, 0.02, 110);
      }
    },
    bust() {
      playTone(220, 0.18, 'sawtooth', 0.12, 0, 150);
      playTone(165, 0.28, 'sawtooth', 0.12, 0.14, 95);
    },
    nextTurn() {
      playTone(392, 0.09, 'triangle', 0.1, 0);
      playTone(523.25, 0.12, 'triangle', 0.1, 0.07);
    },
    win() {
      [523.25, 659.25, 783.99, 1046.5].forEach((f, idx) => {
        playTone(f, idx === 3 ? 0.45 : 0.16, 'triangle', 0.16, idx * 0.1);
      });
    },
    undo() {
      playTone(440, 0.08, 'sine', 0.11, 0, 310);
    }
  };

  // ---------------------------------------------------------
  // Hit Calculation
  // ---------------------------------------------------------
  function evaluateHit(xNorm, yNorm) {
    const r = Math.hypot(xNorm, yNorm);
    if (r <= R_BULL_IN) {
      return { mult: 2, num: 25, points: 50, label: 'D-BULL', kind: 'dbull' };
    }
    if (r <= R_BULL_OUT) {
      return { mult: 1, num: 25, points: 25, label: 'S-BULL', kind: 'bull' };
    }
    if (r > R_DBL_OUT) {
      return { mult: 0, num: 0, points: 0, label: 'MISS', kind: 'miss' };
    }

    // Angle from 12 o'clock clockwise in [0, 2*PI)
    let cw = Math.atan2(yNorm, xNorm) + Math.PI / 2;
    if (cw < 0) cw += Math.PI * 2;
    const step = (Math.PI * 2) / 20;
    const idx = Math.floor((cw + step / 2) / step) % 20;
    const num = BOARD_NUMBERS[idx];

    if (r >= R_DBL_IN) {
      return { mult: 2, num, points: num * 2, label: `D${num}`, kind: 'double' };
    }
    if (r >= R_TRP_IN && r <= R_TRP_OUT) {
      return { mult: 3, num, points: num * 3, label: `T${num}`, kind: 'triple' };
    }
    return { mult: 1, num, points: num, label: `S${num}`, kind: 'single' };
  }

  // Checkout suggestion table & solver for 501/301
  const CHECKOUT_CANDIDATES = (() => {
    const list = [];
    for (let n = 20; n >= 1; n--) {
      list.push({ label: `T${n}`, val: n * 3, mult: 3, num: n });
    }
    list.push({ label: 'D-BULL', val: 50, mult: 2, num: 25 });
    for (let n = 20; n >= 1; n--) {
      list.push({ label: `D${n}`, val: n * 2, mult: 2, num: n });
    }
    list.push({ label: 'S-BULL', val: 25, mult: 1, num: 25 });
    for (let n = 20; n >= 1; n--) {
      list.push({ label: `S${n}`, val: n, mult: 1, num: n });
    }
    return list;
  })();

  function isValidFinishDart(d, outRule) {
    if (outRule === 'open') return true;
    if (outRule === 'double') return d.mult === 2;
    if (outRule === 'master') return d.mult >= 2 || d.num === 25;
    return true;
  }

  function getCheckoutHint(score, dartsLeft, outRule) {
    if (score <= 0 || dartsLeft <= 0 || score > 180) return '';
    if (outRule === 'double' && (score > 170 || score === 1)) return '';
    if (outRule === 'master' && score === 1) return '';
    // Only suggest realistic finishable totals
    const finishers = CHECKOUT_CANDIDATES.filter((c) => isValidFinishDart(c, outRule));
    // 1 dart
    for (const f of finishers) {
      if (f.val === score) return f.label;
    }
    if (dartsLeft < 2) return '';
    // 2 darts
    for (const a of CHECKOUT_CANDIDATES) {
      const rem = score - a.val;
      if (rem <= 0) continue;
      for (const f of finishers) {
        if (f.val === rem) return `${a.label} ${f.label}`;
      }
    }
    if (dartsLeft < 3) return '';
    // 3 darts (prefer high treble / bull openings)
    const openers = CHECKOUT_CANDIDATES.filter((c) => c.val >= 25 || c.mult === 3);
    for (const a of openers) {
      const rem1 = score - a.val;
      if (rem1 <= 0 || rem1 > 110) continue;
      for (const b of CHECKOUT_CANDIDATES) {
        const rem2 = rem1 - b.val;
        if (rem2 <= 0) continue;
        for (const f of finishers) {
          if (f.val === rem2) return `${a.label} ${b.label} ${f.label}`;
        }
      }
    }
    return '';
  }

  // ---------------------------------------------------------
  // DOM References
  // ---------------------------------------------------------
  const el = {
    badgeDot: document.getElementById('badgeDot'),
    badgeModeText: document.getElementById('badgeModeText'),
    badgeRound: document.getElementById('badgeRound'),
    badgeSpeed: document.getElementById('badgeSpeed'),
    undoBtn: document.getElementById('undoBtn'),
    settingsBtn: document.getElementById('settingsBtn'),
    resetBtn: document.getElementById('resetBtn'),
    updateBtn: document.getElementById('updateBtn'),
    turnPrompt: document.getElementById('turnPrompt'),
    diffBadge: document.getElementById('diffBadge'),
    cardP: [document.getElementById('cardP0'), document.getElementById('cardP1')],
    nameP: [document.getElementById('nameP0'), document.getElementById('nameP1')],
    statP: [document.getElementById('statP0'), document.getElementById('statP1')],
    scoreP: [document.getElementById('scoreP0'), document.getElementById('scoreP1')],
    slotsP: [document.getElementById('slotsP0'), document.getElementById('slotsP1')],
    hintP: [document.getElementById('hintP0'), document.getElementById('hintP1')],
    roundsP: [document.getElementById('roundsP0'), document.getElementById('roundsP1')],
    cricketBoard: document.getElementById('cricketBoard'),
    ckHeadP0: document.getElementById('ckHeadP0'),
    ckHeadP1: document.getElementById('ckHeadP1'),
    cricketRows: document.getElementById('cricketRows'),
    boardWrap: document.getElementById('boardWrap'),
    boardCanvas: document.getElementById('boardCanvas'),
    calloutLayer: document.getElementById('calloutLayer'),
    actionBtn: document.getElementById('actionBtn'),
    settingsModal: document.getElementById('settingsModal'),
    closeSettingsBtn: document.getElementById('closeSettingsBtn'),
    modeOptions: document.getElementById('modeOptions'),
    modeDesc: document.getElementById('modeDesc'),
    outRuleBlock: document.getElementById('outRuleBlock'),
    outRuleOptions: document.getElementById('outRuleOptions'),
    speedOptions: document.getElementById('speedOptions'),
    speedCaption: document.getElementById('speedCaption'),
    previewCursor: document.getElementById('previewCursor'),
    starterOptions: document.getElementById('starterOptions'),
    inputNameP0: document.getElementById('inputNameP0'),
    inputNameP1: document.getElementById('inputNameP1'),
    soundToggle: document.getElementById('soundToggle'),
    startGameBtn: document.getElementById('startGameBtn'),
    resultModal: document.getElementById('resultModal'),
    resultBadge: document.getElementById('resultBadge'),
    resultTitle: document.getElementById('resultTitle'),
    resultSub: document.getElementById('resultSub'),
    resultScores: document.getElementById('resultScores'),
    suddenDeathBtn: document.getElementById('suddenDeathBtn'),
    rematchBtn: document.getElementById('rematchBtn'),
    resultUndoBtn: document.getElementById('resultUndoBtn'),
    resultSettingsBtn: document.getElementById('resultSettingsBtn'),
    toast: document.getElementById('toast')
  };

  // ---------------------------------------------------------
  // Offscreen Board Cache (crisp rendering at any DPR)
  // ---------------------------------------------------------
  const boardCtx = el.boardCanvas.getContext('2d');
  let staticBoardCanvas = document.createElement('canvas');
  let cachedBoardPx = 0;
  let boardGeom = { size: 600, cx: 300, cy: 300, r: 230 };

  function buildStaticBoard(sizePx) {
    const c = document.createElement('canvas');
    c.width = sizePx;
    c.height = sizePx;
    const ctx = c.getContext('2d');
    const cx = sizePx / 2;
    const cy = sizePx / 2;
    const r = sizePx * 0.398; // leaves clean room for outer numbers ring

    // Soft ambient shadow
    const shGrad = ctx.createRadialGradient(cx, cy, r * 0.9, cx, cy, r * 1.24);
    shGrad.addColorStop(0, 'rgba(0,0,0,0.65)');
    shGrad.addColorStop(1, 'rgba(0,0,0,0)');
    ctx.fillStyle = shGrad;
    ctx.beginPath();
    ctx.arc(cx, cy, r * 1.24, 0, Math.PI * 2);
    ctx.fill();

    // Outer black surround ring
    ctx.fillStyle = '#090c12';
    ctx.beginPath();
    ctx.arc(cx, cy, r * 1.21, 0, Math.PI * 2);
    ctx.fill();

    ctx.strokeStyle = 'rgba(148,163,184,0.22)';
    ctx.lineWidth = Math.max(1.5, sizePx * 0.0025);
    ctx.beginPath();
    ctx.arc(cx, cy, r * 1.205, 0, Math.PI * 2);
    ctx.stroke();

    const step = (Math.PI * 2) / 20;
    const baseOffset = -Math.PI / 2 - step / 2;

    const cream = '#f2e5cb';
    const dark = '#161a22';
    const red = '#dc2626';
    const green = '#16a34a';

    function drawRingSlice(rIn, rOut, a0, a1, color) {
      ctx.fillStyle = color;
      ctx.beginPath();
      ctx.arc(cx, cy, rOut, a0, a1);
      ctx.arc(cx, cy, rIn, a1, a0, true);
      ctx.closePath();
      ctx.fill();
    }

    for (let i = 0; i < 20; i++) {
      const a0 = baseOffset + i * step;
      const a1 = a0 + step;
      const even = i % 2 === 0;
      const sCol = even ? dark : cream;
      const rCol = even ? red : green;

      drawRingSlice(r * R_DBL_IN, r * R_DBL_OUT, a0, a1, rCol);
      drawRingSlice(r * R_TRP_OUT, r * R_DBL_IN, a0, a1, sCol);
      drawRingSlice(r * R_TRP_IN, r * R_TRP_OUT, a0, a1, rCol);
      drawRingSlice(r * R_BULL_OUT, r * R_TRP_IN, a0, a1, sCol);
    }

    // Bulls
    ctx.fillStyle = green;
    ctx.beginPath();
    ctx.arc(cx, cy, r * R_BULL_OUT, 0, Math.PI * 2);
    ctx.fill();

    ctx.fillStyle = red;
    ctx.beginPath();
    ctx.arc(cx, cy, r * R_BULL_IN, 0, Math.PI * 2);
    ctx.fill();

    // Spider wires
    ctx.strokeStyle = 'rgba(203, 213, 225, 0.72)';
    ctx.lineWidth = Math.max(1, sizePx * 0.0022);
    [R_BULL_IN, R_BULL_OUT, R_TRP_IN, R_TRP_OUT, R_DBL_IN, R_DBL_OUT].forEach((rr) => {
      ctx.beginPath();
      ctx.arc(cx, cy, r * rr, 0, Math.PI * 2);
      ctx.stroke();
    });
    for (let i = 0; i < 20; i++) {
      const a = baseOffset + i * step;
      ctx.beginPath();
      ctx.moveTo(cx + Math.cos(a) * r * R_BULL_OUT, cy + Math.sin(a) * r * R_BULL_OUT);
      ctx.lineTo(cx + Math.cos(a) * r * R_DBL_OUT, cy + Math.sin(a) * r * R_DBL_OUT);
      ctx.stroke();
    }

    // Outer numbers
    const fontSize = Math.round(r * 0.132);
    ctx.font = `800 ${fontSize}px -apple-system, BlinkMacSystemFont, "Helvetica Neue", sans-serif`;
    ctx.fillStyle = '#f8fafc';
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    const numR = r * 1.105;
    for (let i = 0; i < 20; i++) {
      const a = -Math.PI / 2 + i * step;
      const nx = cx + Math.cos(a) * numR;
      const ny = cy + Math.sin(a) * numR;
      ctx.fillText(String(BOARD_NUMBERS[i]), nx, ny + fontSize * 0.04);
    }

    staticBoardCanvas = c;
    cachedBoardPx = sizePx;
    boardGeom = { size: sizePx, cx, cy, r };
  }

  function resizeBoard() {
    const rect = el.boardWrap.getBoundingClientRect();
    const cssSize = Math.max(220, Math.floor(Math.min(rect.width, rect.height)));
    const dpr = Math.min(window.devicePixelRatio || 1, 2);
    const px = Math.round(cssSize * dpr);
    el.boardCanvas.style.width = `${cssSize}px`;
    el.boardCanvas.style.height = `${cssSize}px`;
    if (el.boardCanvas.width !== px || el.boardCanvas.height !== px) {
      el.boardCanvas.width = px;
      el.boardCanvas.height = px;
    }
    if (cachedBoardPx !== px) {
      buildStaticBoard(px);
    }
  }

  // ---------------------------------------------------------
  // Game State
  // ---------------------------------------------------------
  let settings = loadSettings();
  let draftSettings = deepClone(settings);
  let gameStarted = false;
  let state = null;
  let undoStack = [];

  // Runtime aim & animation vars
  let aimDir = 1;
  let aimVal = 0; // normalized in [-AIM_RANGE, AIM_RANGE]
  let lastFrameTs = 0;
  let throwAnim = null; // { startTs, dur, xNorm, yNorm, hit, playerIdx }
  let flashY = 0;
  let lockGuardUntil = 0;
  let autoNextTimer = null;
  let previewVal = 0;
  let previewDir = 1;
  let lastPreviewTs = 0;

  function makeInitialPlayer(mode) {
    const startScore = mode === '501' ? 501 : mode === '301' ? 301 : 0;
    const marks = {};
    CRICKET_TARGETS.forEach((t) => { marks[t] = 0; });
    return {
      score: startScore,
      totalScored: 0,
      dartsThrown: 0,
      rounds: [], // each entry: array of hit labels/points sum
      roundTotals: [], // numeric score per completed/in-progress round
      marks,
      effectiveMarks: 0
    };
  }

  function createNewGame(opts) {
    let starter = 0;
    if (opts.starter === '1') starter = 1;
    else if (opts.starter === 'random') starter = Math.random() < 0.5 ? 0 : 1;

    return {
      mode: opts.mode,
      outRule: opts.outRule,
      speed: opts.speed,
      names: [opts.names[0] || 'P1', opts.names[1] || 'P2'],
      starter,
      currentPlayer: starter,
      round: 1, // 1-based round number
      totalRounds: opts.mode === '3turns' ? 3 : 0, // grows on sudden death
      sdCount: 0,
      turnStartScore: opts.mode === '501' ? 501 : opts.mode === '301' ? 301 : 0,
      turnStartTotalScored: 0,
      turnDarts: [], // [{x, y, mult, num, points, label, kind, playerIdx}]
      turnFinished: false,
      busted: false,
      phase: 'aimY', // 'aimY' | 'aimX' | 'throwing' | 'betweenDarts' | 'turnEnd' | 'gameOver'
      lockedY: 0,
      lockedX: 0,
      winner: null, // 0 | 1 | 'draw' | null
      players: [makeInitialPlayer(opts.mode), makeInitialPlayer(opts.mode)],
      turnsTakenInRound: 0
    };
  }

  function clearAutoTimer() {
    if (autoNextTimer) {
      clearTimeout(autoNextTimer);
      autoNextTimer = null;
    }
  }

  function pushUndoSnapshot() {
    undoStack.push(deepClone(state));
    if (undoStack.length > 60) undoStack.shift();
  }

  function restoreUndo() {
    if (!undoStack.length) return;
    clearAutoTimer();
    throwAnim = null;
    state = undoStack.pop();
    // Always cleanly restart aim for the reverted dart
    if (state.phase === 'aimY' || state.phase === 'aimX' || state.phase === 'throwing' || state.phase === 'betweenDarts') {
      state.phase = 'aimY';
    }
    aimVal = 0;
    aimDir = 1;
    el.resultModal.hidden = true;
    sfx.undo();
    renderUI();
    showToast('1投前に戻しました');
  }

  function showToast(msg) {
    el.toast.textContent = msg;
    el.toast.hidden = false;
    clearTimeout(showToast._t);
    showToast._t = setTimeout(() => { el.toast.hidden = true; }, 1900);
  }

  function showCallout(text, cls = '') {
    el.calloutLayer.innerHTML = '';
    const d = document.createElement('div');
    d.className = `callout-pop ${cls}`;
    d.textContent = text;
    el.calloutLayer.appendChild(d);
    clearTimeout(showCallout._t);
    showCallout._t = setTimeout(() => { el.calloutLayer.innerHTML = ''; }, 1000);
  }

  // ---------------------------------------------------------
  // Cricket helpers
  // ---------------------------------------------------------
  function allClosed(player) {
    return CRICKET_TARGETS.every((t) => player.marks[t] >= 3);
  }

  function getMarkSymbol(n) {
    if (n <= 0) return '・';
    if (n === 1) return '／';
    if (n === 2) return '✕';
    return '◯';
  }

  // ---------------------------------------------------------
  // Scoring & Phase Transitions
  // ---------------------------------------------------------
  function applyHit(xNorm, yNorm) {
    const hit = evaluateHit(xNorm, yNorm);
    const pIdx = state.currentPlayer;
    const oIdx = 1 - pIdx;
    const p = state.players[pIdx];
    const opp = state.players[oIdx];

    p.dartsThrown += 1;
    const dartRecord = { ...hit, x: xNorm, y: yNorm, playerIdx: pIdx };
    state.turnDarts.push(dartRecord);

    let calloutText = hit.label === 'MISS' ? 'MISS' : `${hit.label} (${hit.points})`;
    let calloutCls = hit.kind === 'dbull' || hit.kind === 'bull' ? 'bull' : hit.kind;
    let gameWon = false;

    if (state.mode === '3turns') {
      p.score += hit.points;
      p.totalScored += hit.points;
      const rIdx = state.round - 1;
      p.roundTotals[rIdx] = (p.roundTotals[rIdx] || 0) + hit.points;
    } else if (state.mode === '501' || state.mode === '301') {
      const nextScore = p.score - hit.points;
      const invalidFinish =
        nextScore < 0 ||
        (state.outRule !== 'open' && nextScore === 1) ||
        (nextScore === 0 && !isValidFinishDart(hit, state.outRule));

      if (invalidFinish) {
        // Bust!
        state.busted = true;
        p.score = state.turnStartScore;
        p.totalScored = state.turnStartTotalScored;
        const rIdx = state.round - 1;
        p.roundTotals[rIdx] = 0;
        calloutText = 'BUST!';
        calloutCls = 'bust';
        sfx.bust();
      } else {
        p.score = nextScore;
        p.totalScored += hit.points;
        const rIdx = state.round - 1;
        p.roundTotals[rIdx] = (p.roundTotals[rIdx] || 0) + hit.points;
        if (nextScore === 0) {
          gameWon = true;
          calloutText = 'CHECKOUT!';
          calloutCls = 'double';
        }
      }
    } else if (state.mode === 'cricket') {
      const target = hit.num;
      if (CRICKET_TARGETS.includes(target)) {
        const addedMarks = hit.mult;
        const before = p.marks[target];
        const oppClosed = opp.marks[target] >= 3;
        if (before < 3 || !oppClosed) {
          const newTotal = before + addedMarks;
          const needed = Math.max(0, 3 - before);
          const usedForClose = Math.min(needed, addedMarks);
          const overflow = Math.max(0, addedMarks - needed);
          p.marks[target] = Math.min(3, newTotal);
          p.effectiveMarks += usedForClose + (!oppClosed ? overflow : 0);
          if (!oppClosed && overflow > 0) {
            const pts = overflow * target;
            p.score += pts;
            calloutText = `${target === 25 ? 'BULL' : target} +${pts}`;
          } else {
            calloutText = `${target === 25 ? 'BULL' : target} ×${addedMarks}`;
          }
        } else {
          calloutText = 'CLOSED';
          calloutCls = 'miss';
        }
      } else if (hit.label !== 'MISS') {
        calloutText = `${hit.label} (対象外)`;
        calloutCls = 'miss';
      }
      if (allClosed(p) && p.score >= opp.score) {
        gameWon = true;
        calloutText = 'GAME SHOT!';
        calloutCls = 'double';
      }
    }

    // Turn-level milestone callouts (3rd dart)
    if (!gameWon && !state.busted && state.turnDarts.length === 3 && state.mode !== 'cricket') {
      const sum = state.turnDarts.reduce((a, b) => a + b.points, 0);
      const bulls = state.turnDarts.filter((d) => d.num === 25).length;
      if (bulls === 3) {
        calloutText = 'HAT TRICK!';
        calloutCls = 'bull';
      } else if (sum === 180) {
        calloutText = 'TON 80!';
        calloutCls = 'bull';
      } else if (sum >= 151) {
        calloutText = `HIGH TON ${sum}`;
        calloutCls = 'triple';
      } else if (sum >= 100) {
        calloutText = `LOW TON ${sum}`;
        calloutCls = 'double';
      }
    }

    if (!state.busted) {
      sfx.thud(hit.kind);
    }
    showCallout(calloutText, calloutCls);

    if (gameWon) {
      state.winner = pIdx;
      state.phase = 'gameOver';
      sfx.win();
      renderUI();
      setTimeout(openResultModal, 680);
      return;
    }

    // End of turn?
    if (state.busted || state.turnDarts.length >= 3) {
      // Check if 3turns just finished the entire game
      if (state.mode === '3turns' && state.turnsTakenInRound === 1 && state.round >= state.totalRounds) {
        const s0 = state.players[0].score;
        const s1 = state.players[1].score;
        state.winner = s0 > s1 ? 0 : s1 > s0 ? 1 : 'draw';
        state.phase = 'gameOver';
        if (state.winner !== 'draw') sfx.win();
        renderUI();
        setTimeout(openResultModal, 720);
        return;
      }
      state.phase = 'turnEnd';
      state.turnFinished = true;
      lockGuardUntil = performance.now() + 220;
      renderUI();
      return;
    }

    // Next dart within same turn (brief pause then auto-start aiming, tappable to skip)
    state.phase = 'betweenDarts';
    lockGuardUntil = performance.now() + 180;
    renderUI();
    clearAutoTimer();
    autoNextTimer = setTimeout(() => {
      if (state && state.phase === 'betweenDarts') {
        startNextDartAim();
      }
    }, 520);
  }

  function startNextDartAim() {
    clearAutoTimer();
    state.phase = 'aimY';
    aimVal = -AIM_RANGE * 0.85 + Math.random() * 0.25;
    aimDir = 1;
    renderUI();
  }

  function advanceToNextTurn() {
    clearAutoTimer();
    sfx.nextTurn();
    if (state.turnsTakenInRound === 0) {
      state.turnsTakenInRound = 1;
    } else {
      state.turnsTakenInRound = 0;
      state.round += 1;
    }
    state.currentPlayer = 1 - state.currentPlayer;
    state.turnDarts = [];
    state.busted = false;
    state.turnFinished = false;
    state.turnStartScore = state.players[state.currentPlayer].score;
    state.turnStartTotalScored = state.players[state.currentPlayer].totalScored;
    state.phase = 'aimY';
    aimVal = -AIM_RANGE * 0.7;
    aimDir = 1;
    renderUI();
  }

  function handlePrimaryAction() {
    if (!gameStarted || !state || !el.settingsModal.hidden || !el.resultModal.hidden) return;
    const now = performance.now();
    if (now < lockGuardUntil) return;

    ensureAudio();

    if (state.phase === 'aimY') {
      state.lockedY = aimVal;
      state.phase = 'aimX';
      aimVal = 0;
      aimDir = Math.random() < 0.5 ? 1 : -1;
      flashY = 1.0;
      lockGuardUntil = now + 70; // tiny debounce so single press never locks both axes
      sfx.lockY();
      renderUI();
    } else if (state.phase === 'aimX') {
      pushUndoSnapshot();
      state.lockedX = aimVal;
      state.phase = 'throwing';
      sfx.lockX();
      throwAnim = {
        startTs: now,
        dur: 120,
        xNorm: state.lockedX,
        yNorm: state.lockedY,
        playerIdx: state.currentPlayer
      };
      renderUI();
    } else if (state.phase === 'betweenDarts') {
      startNextDartAim();
    } else if (state.phase === 'turnEnd') {
      advanceToNextTurn();
    } else if (state.phase === 'gameOver') {
      openResultModal();
    }
  }

  // ---------------------------------------------------------
  // Sudden Death / Rematch
  // ---------------------------------------------------------
  function startSuddenDeath() {
    el.resultModal.hidden = true;
    state.totalRounds += 1;
    state.sdCount += 1;
    state.round = state.totalRounds;
    state.turnsTakenInRound = 0;
    state.currentPlayer = state.starter;
    state.turnDarts = [];
    state.busted = false;
    state.turnFinished = false;
    state.winner = null;
    state.phase = 'aimY';
    aimVal = -AIM_RANGE * 0.7;
    aimDir = 1;
    showCallout(`SUDDEN DEATH ${state.sdCount}`, 'bull');
    sfx.nextTurn();
    renderUI();
  }

  // ---------------------------------------------------------
  // Rendering Board + Direct Crosshair (NO external meters)
  // ---------------------------------------------------------
  function drawDartPin(ctx, x, y, playerIdx, isLatest, scale = 1) {
    const color = playerIdx === 0 ? '#38bdf8' : '#fb923c';
    const dark = playerIdx === 0 ? '#0369a1' : '#9a3412';
    ctx.save();
    ctx.translate(x, y);
    ctx.scale(scale, scale);

    // Shadow offset
    ctx.strokeStyle = 'rgba(0,0,0,0.45)';
    ctx.lineWidth = 4;
    ctx.beginPath();
    ctx.moveTo(0, 0);
    ctx.lineTo(18, -16);
    ctx.stroke();

    // Hole ring on impact
    ctx.fillStyle = '#0f172a';
    ctx.beginPath();
    ctx.arc(0, 0, isLatest ? 5.5 : 4.2, 0, Math.PI * 2);
    ctx.fill();
    ctx.strokeStyle = isLatest ? '#fef08a' : color;
    ctx.lineWidth = isLatest ? 2.5 : 1.8;
    ctx.stroke();

    // Short angled dart shaft + flight
    ctx.strokeStyle = '#e2e8f0';
    ctx.lineWidth = 2.6;
    ctx.beginPath();
    ctx.moveTo(0, 0);
    ctx.lineTo(18, -22);
    ctx.stroke();

    // Flight vane
    ctx.fillStyle = color;
    ctx.strokeStyle = '#ffffff';
    ctx.lineWidth = 1.4;
    ctx.beginPath();
    ctx.moveTo(11, -13);
    ctx.lineTo(19, -30);
    ctx.lineTo(29, -27);
    ctx.lineTo(22, -14);
    ctx.closePath();
    ctx.fill();
    ctx.stroke();

    ctx.fillStyle = dark;
    ctx.beginPath();
    ctx.moveTo(11, -13);
    ctx.lineTo(22, -14);
    ctx.lineTo(29, -27);
    ctx.lineTo(18, -22);
    ctx.closePath();
    ctx.fill();

    ctx.restore();
  }

  function drawFrame(ts) {
    // Update settings preview cursor if modal open
    if (!el.settingsModal.hidden) {
      if (!lastPreviewTs) lastPreviewTs = ts;
      const pDt = Math.min(ts - lastPreviewTs, 50);
      lastPreviewTs = ts;
      const halfMs = SPEED_CONFIG[draftSettings.speed].ms;
      previewVal += (pDt / halfMs) * 2 * previewDir;
      while (previewVal > 1 || previewVal < -1) {
        if (previewVal > 1) { previewVal = 2 - previewVal; previewDir = -1; }
        else { previewVal = -2 - previewVal; previewDir = 1; }
      }
      const pct = 50 + previewVal * 46;
      el.previewCursor.style.left = `${pct}%`;
    } else {
      lastPreviewTs = 0;
    }

    // Update live aim crosshair
    if (!lastFrameTs) lastFrameTs = ts;
    const dt = Math.min(ts - lastFrameTs, 50);
    lastFrameTs = ts;

    if (state && el.settingsModal.hidden && el.resultModal.hidden && (state.phase === 'aimY' || state.phase === 'aimX')) {
      const halfMs = SPEED_CONFIG[state.speed].ms;
      aimVal += (dt / halfMs) * (AIM_RANGE * 2) * aimDir;
      while (aimVal > AIM_RANGE || aimVal < -AIM_RANGE) {
        if (aimVal > AIM_RANGE) { aimVal = AIM_RANGE * 2 - aimVal; aimDir = -1; }
        else { aimVal = -AIM_RANGE * 2 - aimVal; aimDir = 1; }
      }
    }

    if (flashY > 0) {
      flashY = Math.max(0, flashY - dt / 180);
    }

    // Throw flight completion
    if (throwAnim && ts >= throwAnim.startTs + throwAnim.dur) {
      const t = throwAnim;
      throwAnim = null;
      applyHit(t.xNorm, t.yNorm);
    }

    // Draw board
    const { size, cx, cy, r } = boardGeom;
    boardCtx.clearRect(0, 0, size, size);
    if (staticBoardCanvas.width > 0) {
      boardCtx.drawImage(staticBoardCanvas, 0, 0);
    }

    const dprScale = size / 440;
    if (state) {
      // Existing darts in current turn
      state.turnDarts.forEach((d, idx) => {
        const px = cx + d.x * r;
        const py = cy + d.y * r;
        drawDartPin(boardCtx, px, py, d.playerIdx, idx === state.turnDarts.length - 1, dprScale);
      });

      const activeCol = state.currentPlayer === 0 ? '#38bdf8' : '#fb923c';
      const glowCol = state.currentPlayer === 0 ? 'rgba(56,189,248,0.85)' : 'rgba(251,146,60,0.85)';

      // Phase: aimY (horizontal moving line directly on board)
      if (state.phase === 'aimY') {
        const y = cy + aimVal * r;
        const lineW = Math.max(2.5, size * 0.0055);
        boardCtx.save();
        boardCtx.shadowColor = glowCol;
        boardCtx.shadowBlur = Math.max(10, size * 0.02);
        boardCtx.strokeStyle = activeCol;
        boardCtx.lineWidth = lineW;
        boardCtx.beginPath();
        boardCtx.moveTo(cx - r * 1.18, y);
        boardCtx.lineTo(cx + r * 1.18, y);
        boardCtx.stroke();
        // Crisp inner core
        boardCtx.shadowBlur = 0;
        boardCtx.strokeStyle = 'rgba(255,255,255,0.9)';
        boardCtx.lineWidth = Math.max(1, lineW * 0.38);
        boardCtx.beginPath();
        boardCtx.moveTo(cx - r * 1.16, y);
        boardCtx.lineTo(cx + r * 1.16, y);
        boardCtx.stroke();
        boardCtx.restore();
      }

      // Phase: aimX (locked faint horizontal line + vertical moving line + crosshair dot)
      if (state.phase === 'aimX') {
        const ly = cy + state.lockedY * r;
        const vx = cx + aimVal * r;
        const lineW = Math.max(2.5, size * 0.0055);

        boardCtx.save();
        // Locked horizontal guide
        boardCtx.strokeStyle = flashY > 0 ? '#ffffff' : 'rgba(255,255,255,0.52)';
        boardCtx.lineWidth = Math.max(1.8, lineW * (flashY > 0 ? 1.15 : 0.65));
        boardCtx.setLineDash([8, 6]);
        boardCtx.beginPath();
        boardCtx.moveTo(cx - r * 1.18, ly);
        boardCtx.lineTo(cx + r * 1.18, ly);
        boardCtx.stroke();
        boardCtx.setLineDash([]);

        // Active vertical moving line
        boardCtx.shadowColor = glowCol;
        boardCtx.shadowBlur = Math.max(10, size * 0.02);
        boardCtx.strokeStyle = activeCol;
        boardCtx.lineWidth = lineW;
        boardCtx.beginPath();
        boardCtx.moveTo(vx, cy - r * 1.18);
        boardCtx.lineTo(vx, cy + r * 1.18);
        boardCtx.stroke();

        boardCtx.shadowBlur = 0;
        boardCtx.strokeStyle = 'rgba(255,255,255,0.92)';
        boardCtx.lineWidth = Math.max(1, lineW * 0.38);
        boardCtx.beginPath();
        boardCtx.moveTo(vx, cy - r * 1.16);
        boardCtx.lineTo(vx, cy + r * 1.16);
        boardCtx.stroke();

        // Intersection bullseye crosshair ring
        const cr = Math.max(10, size * 0.024);
        boardCtx.strokeStyle = '#ffffff';
        boardCtx.lineWidth = Math.max(2, size * 0.004);
        boardCtx.beginPath();
        boardCtx.arc(vx, ly, cr, 0, Math.PI * 2);
        boardCtx.stroke();

        boardCtx.fillStyle = activeCol;
        boardCtx.beginPath();
        boardCtx.arc(vx, ly, Math.max(3.5, cr * 0.28), 0, Math.PI * 2);
        boardCtx.fill();
        boardCtx.restore();
      }

      // Throw flight animation
      if (throwAnim) {
        const p = Math.min(1, (ts - throwAnim.startTs) / throwAnim.dur);
        const eased = 1 - Math.pow(1 - p, 2);
        const tx = cx + throwAnim.xNorm * r;
        const ty = cy + throwAnim.yNorm * r;
        const startY = ty + r * 0.35 * (1 - eased);
        const scale = dprScale * (1.85 - 0.85 * eased);
        drawDartPin(boardCtx, tx, startY, throwAnim.playerIdx, true, scale);
      }
    }

    requestAnimationFrame(drawFrame);
  }

  // ---------------------------------------------------------
  // UI Rendering
  // ---------------------------------------------------------
  function renderUI() {
    if (!state) return;

    const pIdx = state.currentPlayer;
    const pName = state.names[pIdx];
    const modeInfo = MODE_INFO[state.mode];

    el.badgeModeText.textContent = modeInfo.name;
    el.badgeDot.style.background = pIdx === 0 ? 'var(--p1)' : 'var(--p2)';
    el.badgeSpeed.textContent = `速度 Lv.${state.speed}`;

    if (state.mode === '3turns') {
      if (state.round > 3) {
        el.badgeRound.textContent = `延長 SD${state.round - 3}`;
      } else {
        el.badgeRound.textContent = `R${state.round} / ${state.totalRounds}`;
      }
    } else {
      el.badgeRound.textContent = `R${state.round}`;
    }

    el.undoBtn.disabled = undoStack.length === 0;

    // Diff badge
    const s0 = state.players[0].score;
    const s1 = state.players[1].score;
    el.diffBadge.className = 'diff-badge';
    if (state.mode === '3turns' || state.mode === 'cricket') {
      const diff = s0 - s1;
      if (diff === 0) el.diffBadge.textContent = '同点';
      else if (diff > 0) {
        el.diffBadge.textContent = `${state.names[0]} +${diff}点`;
        el.diffBadge.classList.add('lead-p0');
      } else {
        el.diffBadge.textContent = `${state.names[1]} +${-diff}点`;
        el.diffBadge.classList.add('lead-p1');
      }
    } else {
      const diff = s1 - s0; // lower score leads in 01
      if (diff === 0) el.diffBadge.textContent = '同点';
      else if (diff > 0) {
        el.diffBadge.textContent = `${state.names[0]} リード`;
        el.diffBadge.classList.add('lead-p0');
      } else {
        el.diffBadge.textContent = `${state.names[1]} リード`;
        el.diffBadge.classList.add('lead-p1');
      }
    }

    // Turn prompt & action button
    el.actionBtn.className = 'action-btn';
    if (state.phase === 'aimY') {
      el.turnPrompt.textContent = `${pName}：上下を止めてください`;
      el.actionBtn.textContent = '上下を止める！';
      el.actionBtn.classList.add(pIdx === 0 ? 'p1-btn' : 'p2-btn');
    } else if (state.phase === 'aimX') {
      el.turnPrompt.textContent = `${pName}：左右を止めてください`;
      el.actionBtn.textContent = '左右を止めて投げる！';
      el.actionBtn.classList.add(pIdx === 0 ? 'p1-btn' : 'p2-btn');
    } else if (state.phase === 'throwing') {
      el.turnPrompt.textContent = `${pName}：投擲中…`;
      el.actionBtn.textContent = '……';
      el.actionBtn.classList.add('waiting-btn');
    } else if (state.phase === 'betweenDarts') {
      const nextNum = state.turnDarts.length + 1;
      el.turnPrompt.textContent = `${pName}：${nextNum}投目へ`;
      el.actionBtn.textContent = `次の投擲（${nextNum}投目）`;
      el.actionBtn.classList.add(pIdx === 0 ? 'p1-btn' : 'p2-btn');
    } else if (state.phase === 'turnEnd') {
      const nextP = state.names[1 - pIdx];
      el.turnPrompt.textContent = state.busted ? `${pName}：BUST！交代` : `${pName}：3投完了`;
      el.actionBtn.textContent = `次のプレイヤーへ（${nextP}）`;
      el.actionBtn.classList.add('next-btn');
    } else if (state.phase === 'gameOver') {
      el.turnPrompt.textContent = '試合終了';
      el.actionBtn.textContent = '結果を見る';
      el.actionBtn.classList.add('next-btn');
    }

    // Player cards
    for (let i = 0; i < 2; i++) {
      const p = state.players[i];
      const active = i === pIdx && state.phase !== 'gameOver';
      el.cardP[i].classList.toggle('active', active);
      el.nameP[i].textContent = state.names[i];
      el.scoreP[i].textContent = String(p.score);

      if (state.mode === 'cricket') {
        const roundsPlayed = p.dartsThrown / 3;
        const mpr = roundsPlayed > 0 ? (p.effectiveMarks / roundsPlayed).toFixed(2) : '0.00';
        el.statP[i].textContent = `MPR ${mpr}`;
      } else {
        const avg = p.dartsThrown > 0 ? (p.totalScored / p.dartsThrown).toFixed(1) : '0.0';
        el.statP[i].textContent = `Avg ${avg}`;
      }

      // 3 dart slots (show only for active player, or clear otherwise)
      const slotEls = el.slotsP[i].children;
      for (let d = 0; d < 3; d++) {
        const sEl = slotEls[d];
        sEl.className = 'slot';
        if (i === pIdx && state.turnDarts[d]) {
          const dt = state.turnDarts[d];
          sEl.textContent = dt.label === 'D-BULL' ? 'DB' : dt.label === 'S-BULL' ? 'SB' : dt.label === 'MISS' ? '×' : dt.label;
          if (dt.kind === 'dbull' || dt.kind === 'bull') sEl.classList.add('filled-bull');
          else if (dt.kind === 'triple') sEl.classList.add('filled-triple');
          else if (dt.kind === 'double') sEl.classList.add('filled-double');
          else if (dt.kind === 'miss') sEl.classList.add('filled-miss');
        } else {
          sEl.textContent = '';
        }
      }

      // Checkout hint for 501 / 301
      if (state.mode === '501' || state.mode === '301') {
        const dartsLeft = i === pIdx ? Math.max(0, 3 - state.turnDarts.length) : 3;
        const hint = getCheckoutHint(p.score, dartsLeft, state.outRule);
        if (hint && state.phase !== 'gameOver') {
          el.hintP[i].textContent = `OUT: ${hint}`;
          el.hintP[i].hidden = false;
        } else {
          el.hintP[i].hidden = true;
        }
      } else {
        el.hintP[i].hidden = true;
      }

      // Round breakdown row
      if (state.mode === '3turns') {
        el.roundsP[i].hidden = false;
        const frag = document.createDocumentFragment();
        const totalCols = Math.max(3, state.totalRounds);
        for (let rIdx = 0; rIdx < totalCols; rIdx++) {
          const cell = document.createElement('div');
          const isCurrent = (i === pIdx) && (rIdx === state.round - 1) && state.phase !== 'gameOver';
          const isSD = rIdx >= 3;
          cell.className = `round-cell${isCurrent ? ' current' : ''}${isSD ? ' sd' : ''}`;
          const lbl = document.createElement('span');
          lbl.className = 'rc-label';
          lbl.textContent = isSD ? `SD${rIdx - 2}` : `R${rIdx + 1}`;
          const val = document.createElement('span');
          val.className = 'rc-val';
          val.textContent = p.roundTotals[rIdx] !== undefined ? String(p.roundTotals[rIdx]) : '-';
          cell.appendChild(lbl);
          cell.appendChild(val);
          frag.appendChild(cell);
        }
        el.roundsP[i].innerHTML = '';
        el.roundsP[i].appendChild(frag);
      } else if (state.mode === '501' || state.mode === '301') {
        el.roundsP[i].hidden = false;
        const frag = document.createDocumentFragment();
        const showCount = 3;
        const startR = Math.max(0, state.round - showCount);
        for (let k = 0; k < showCount; k++) {
          const rIdx = startR + k;
          const cell = document.createElement('div');
          const isCurrent = (i === pIdx) && (rIdx === state.round - 1) && state.phase !== 'gameOver';
          cell.className = `round-cell${isCurrent ? ' current' : ''}`;
          const lbl = document.createElement('span');
          lbl.className = 'rc-label';
          lbl.textContent = `R${rIdx + 1}`;
          const val = document.createElement('span');
          val.className = 'rc-val';
          val.textContent = p.roundTotals[rIdx] !== undefined ? String(p.roundTotals[rIdx]) : '-';
          cell.appendChild(lbl);
          cell.appendChild(val);
          frag.appendChild(cell);
        }
        el.roundsP[i].innerHTML = '';
        el.roundsP[i].appendChild(frag);
      } else {
        el.roundsP[i].hidden = true;
      }
    }

    // Cricket Matrix
    if (state.mode === 'cricket') {
      el.cricketBoard.hidden = false;
      el.ckHeadP0.textContent = state.names[0];
      el.ckHeadP1.textContent = state.names[1];
      const frag = document.createDocumentFragment();
      CRICKET_TARGETS.forEach((t) => {
        const m0 = state.players[0].marks[t];
        const m1 = state.players[1].marks[t];
        const dead = m0 >= 3 && m1 >= 3;
        const row = document.createElement('div');
        row.className = `ck-row${dead ? ' dead' : ''}`;
        const c0 = document.createElement('span');
        c0.className = m0 > 0 ? 'ck-mark-p0' : 'ck-mark-open';
        c0.textContent = getMarkSymbol(m0);
        const ct = document.createElement('span');
        ct.className = 'ck-target';
        ct.textContent = t === 25 ? 'BULL' : String(t);
        const c1 = document.createElement('span');
        c1.className = m1 > 0 ? 'ck-mark-p1' : 'ck-mark-open';
        c1.textContent = getMarkSymbol(m1);
        row.appendChild(c0);
        row.appendChild(ct);
        row.appendChild(c1);
        frag.appendChild(row);
      });
      el.cricketRows.innerHTML = '';
      el.cricketRows.appendChild(frag);
    } else {
      el.cricketBoard.hidden = true;
    }
  }

  function openResultModal() {
    if (!state) return;
    const isDraw = state.winner === 'draw';
    el.resultBadge.textContent = isDraw ? 'DRAW MATCH' : 'GAME SHOT';
    el.resultTitle.textContent = isDraw
      ? '引き分け！'
      : `${state.names[state.winner]} WIN!`;

    if (state.mode === '3turns') {
      el.resultSub.textContent = isDraw
        ? `${state.round}ラウンド終了で同点！サドンデスで決着をつけられます。`
        : `${state.round}ラウンド合計点で勝利しました`;
    } else if (state.mode === 'cricket') {
      el.resultSub.textContent = `全クローズ＆リードで ${state.names[state.winner]} の勝利`;
    } else {
      el.resultSub.textContent = `${OUT_LABEL[state.outRule]}でチェックアウト達成！`;
    }

    el.suddenDeathBtn.hidden = !(state.mode === '3turns' && isDraw);

    const frag = document.createDocumentFragment();
    for (let i = 0; i < 2; i++) {
      const p = state.players[i];
      const box = document.createElement('div');
      box.className = `rs-box${state.winner === i ? ` winner p${i}` : ''}`;
      const avg = p.dartsThrown > 0 ? (p.totalScored / p.dartsThrown).toFixed(1) : '0.0';
      const roundsPlayed = p.dartsThrown / 3;
      const mpr = roundsPlayed > 0 ? (p.effectiveMarks / roundsPlayed).toFixed(2) : '0.00';
      box.innerHTML = `
        <div class="rs-name">${escapeHtml(state.names[i])}</div>
        <div class="rs-val">${p.score}</div>
        <div class="rs-meta">${state.mode === 'cricket' ? `MPR ${mpr}` : `Avg ${avg} / ${p.dartsThrown}投`}</div>
      `;
      frag.appendChild(box);
    }
    el.resultScores.innerHTML = '';
    el.resultScores.appendChild(frag);
    el.resultModal.hidden = false;
  }

  function escapeHtml(str) {
    return String(str).replace(/[&<>"']/g, (c) => ({
      '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;'
    }[c]));
  }

  // ---------------------------------------------------------
  // Settings Modal Controls
  // ---------------------------------------------------------
  function syncSettingsModalUI() {
    el.modeOptions.querySelectorAll('.seg-btn').forEach((b) => {
      b.classList.toggle('selected', b.dataset.mode === draftSettings.mode);
    });
    el.modeDesc.textContent = MODE_INFO[draftSettings.mode].desc;
    el.outRuleBlock.hidden = !(draftSettings.mode === '501' || draftSettings.mode === '301');

    el.outRuleOptions.querySelectorAll('.seg-btn').forEach((b) => {
      b.classList.toggle('selected', b.dataset.out === draftSettings.outRule);
    });

    el.speedOptions.querySelectorAll('.seg-btn').forEach((b) => {
      b.classList.toggle('selected', Number(b.dataset.speed) === draftSettings.speed);
    });
    el.speedCaption.textContent = `Lv.${draftSettings.speed}：${SPEED_CONFIG[draftSettings.speed].label}`;

    el.starterOptions.querySelectorAll('.seg-btn').forEach((b) => {
      b.classList.toggle('selected', b.dataset.starter === String(draftSettings.starter));
    });

    el.inputNameP0.value = draftSettings.names[0];
    el.inputNameP1.value = draftSettings.names[1];

    el.soundToggle.classList.toggle('on', draftSettings.sound);
    el.soundToggle.setAttribute('aria-pressed', String(draftSettings.sound));
    el.soundToggle.textContent = draftSettings.sound ? 'ON' : 'OFF';

    el.closeSettingsBtn.hidden = !gameStarted;
    el.startGameBtn.textContent = gameStarted ? 'この設定で新規ゲーム開始' : 'この設定でスタート！';
  }

  function openSettingsModal() {
    clearAutoTimer();
    draftSettings = deepClone(settings);
    syncSettingsModalUI();
    el.settingsModal.hidden = false;
  }

  function commitSettingsAndStart() {
    draftSettings.names = [
      el.inputNameP0.value.trim().slice(0, 10) || 'P1',
      el.inputNameP1.value.trim().slice(0, 10) || 'P2'
    ];
    settings = deepClone(draftSettings);
    saveSettings(settings);
    clearAutoTimer();
    throwAnim = null;
    undoStack = [];
    gameStarted = true;
    state = createNewGame(settings);
    aimVal = -AIM_RANGE * 0.7;
    aimDir = 1;
    el.settingsModal.hidden = true;
    el.resultModal.hidden = true;
    ensureAudio();
    resizeBoard();
    renderUI();
  }

  el.modeOptions.addEventListener('click', (e) => {
    const btn = e.target.closest('[data-mode]');
    if (!btn) return;
    draftSettings.mode = btn.dataset.mode;
    syncSettingsModalUI();
  });

  el.outRuleOptions.addEventListener('click', (e) => {
    const btn = e.target.closest('[data-out]');
    if (!btn) return;
    draftSettings.outRule = btn.dataset.out;
    syncSettingsModalUI();
  });

  el.speedOptions.addEventListener('click', (e) => {
    const btn = e.target.closest('[data-speed]');
    if (!btn) return;
    draftSettings.speed = Number(btn.dataset.speed);
    previewVal = -1;
    previewDir = 1;
    syncSettingsModalUI();
  });

  el.starterOptions.addEventListener('click', (e) => {
    const btn = e.target.closest('[data-starter]');
    if (!btn) return;
    draftSettings.starter = btn.dataset.starter;
    syncSettingsModalUI();
  });

  el.soundToggle.addEventListener('click', () => {
    draftSettings.sound = !draftSettings.sound;
    syncSettingsModalUI();
  });

  el.startGameBtn.addEventListener('click', commitSettingsAndStart);
  el.closeSettingsBtn.addEventListener('click', () => {
    el.settingsModal.hidden = true;
    renderUI();
  });

  // ---------------------------------------------------------
  // Action & Toolbar Events (pointerdown for zero-latency Lv.5 stop)
  // ---------------------------------------------------------
  el.actionBtn.addEventListener('pointerdown', (e) => {
    e.preventDefault();
    handlePrimaryAction();
  });

  el.boardCanvas.addEventListener('pointerdown', (e) => {
    e.preventDefault();
    handlePrimaryAction();
  });

  // Keyboard support (Space / Enter) for desktop testing
  window.addEventListener('keydown', (e) => {
    if (e.repeat) return;
    if (!el.settingsModal.hidden || !el.resultModal.hidden) return;
    if (e.code === 'Space' || e.code === 'Enter') {
      e.preventDefault();
      handlePrimaryAction();
    } else if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === 'z') {
      e.preventDefault();
      restoreUndo();
    }
  });

  el.undoBtn.addEventListener('click', restoreUndo);
  el.resultUndoBtn.addEventListener('click', restoreUndo);
  el.settingsBtn.addEventListener('click', openSettingsModal);
  el.resultSettingsBtn.addEventListener('click', () => {
    el.resultModal.hidden = true;
    openSettingsModal();
  });

  el.resetBtn.addEventListener('click', () => {
    clearAutoTimer();
    throwAnim = null;
    undoStack = [];
    state = createNewGame(settings);
    aimVal = -AIM_RANGE * 0.7;
    aimDir = 1;
    el.resultModal.hidden = true;
    renderUI();
    showToast('最初からやり直しました');
  });

  el.rematchBtn.addEventListener('click', () => {
    clearAutoTimer();
    throwAnim = null;
    undoStack = [];
    state = createNewGame(settings);
    aimVal = -AIM_RANGE * 0.7;
    aimDir = 1;
    el.resultModal.hidden = true;
    renderUI();
  });

  el.suddenDeathBtn.addEventListener('click', startSuddenDeath);

  // Service Worker registration & update check (strictly ./ scope)
  let swReg = null;
  if ('serviceWorker' in navigator) {
    navigator.serviceWorker.register('./sw.js', { scope: './' })
      .then((reg) => { swReg = reg; })
      .catch(() => {});
  }

  el.updateBtn.addEventListener('click', async () => {
    if (!swReg) {
      showToast('最新状態です');
      return;
    }
    try {
      await swReg.update();
      if (swReg.waiting) {
        swReg.waiting.postMessage({ type: 'SKIP_WAITING' });
        location.reload();
      } else {
        showToast('最新バージョンです');
      }
    } catch (_) {
      showToast('更新確認に失敗しました');
    }
  });

  // Resize observer
  const ro = new ResizeObserver(() => resizeBoard());
  ro.observe(el.boardWrap);
  window.addEventListener('resize', resizeBoard);
  window.addEventListener('load', resizeBoard);
  window.addEventListener('orientationchange', () => setTimeout(resizeBoard, 120));

  // Boot: Always show Settings modal on startup!
  state = createNewGame(settings);
  resizeBoard();
  renderUI();
  syncSettingsModalUI();
  el.settingsModal.hidden = false;
  requestAnimationFrame(drawFrame);
})();
