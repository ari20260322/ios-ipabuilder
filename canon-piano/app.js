(() => {
  'use strict';

  const STORAGE_KEY = 'canon-piano:settings';

  const NOTE_NAMES = ['C', 'C#', 'D', 'D#', 'E', 'F', 'F#', 'G', 'G#', 'A', 'A#', 'B'];
  const DOREMI_NAMES = ['ド', 'ド#', 'レ', 'レ#', 'ミ', 'ファ', 'ファ#', 'ソ', 'ソ#', 'ラ', 'ラ#', 'シ'];
  const WHITE_PCS = new Set([0, 2, 4, 5, 7, 9, 11]);

  const COLOR_THEMES = {
    amber: {
      rh: '#f59e0b', rhInk: '#141414', rhSoft: 'rgba(245, 158, 11, 0.24)',
      lh: '#38bdf8', lhInk: '#0c1926', lhSoft: 'rgba(56, 189, 248, 0.24)',
    },
    cyan: {
      rh: '#06b6d4', rhInk: '#082026', rhSoft: 'rgba(6, 182, 212, 0.24)',
      lh: '#f59e0b', lhInk: '#141414', lhSoft: 'rgba(245, 158, 11, 0.24)',
    },
    emerald: {
      rh: '#10b981', rhInk: '#052e16', rhSoft: 'rgba(16, 185, 129, 0.24)',
      lh: '#a78bfa', lhInk: '#1e1b4b', lhSoft: 'rgba(167, 139, 250, 0.26)',
    },
    rose: {
      rh: '#f43f5e', rhInk: '#ffffff', rhSoft: 'rgba(244, 63, 94, 0.24)',
      lh: '#38bdf8', lhInk: '#0c1926', lhSoft: 'rgba(56, 189, 248, 0.24)',
    },
  };

  const CHORD_C_MAP = {
    D: 'C',
    A: 'G',
    Bm: 'Am',
    'F#m': 'Em',
    G: 'F',
  };

  const LEVEL_META = {
    beginner: { label: '初級', defaultTempo: 60, next: 'intermediate', hasLH: false },
    intermediate: { label: '中級', defaultTempo: 72, next: 'advanced', hasLH: true },
    advanced: { label: '上級', defaultTempo: 84, next: null, hasLH: true },
  };

  const DEFAULT_SETTINGS = {
    level: 'beginner',
    key: 'D',
    guideEnabled: true,
    guideColor: 'amber',
    splitHand: true,
    showLane: true,
    waitMode: true,
    labelMode: 'doremi',
    tempo: 60,
    tone: 'piano',
  };

  function n2m(name) {
    const isSharp = name.includes('#');
    const pcStr = isSharp ? name.slice(0, 2) : name.slice(0, 1);
    const oct = parseInt(name.slice(isSharp ? 2 : 1), 10);
    return (oct + 1) * 12 + NOTE_NAMES.indexOf(pcStr);
  }

  function isWhiteMidi(midi) {
    return WHITE_PCS.has(midi % 12);
  }

  function midiToFreq(midi) {
    return 440 * Math.pow(2, (midi - 69) / 12);
  }

  function formatNote(midi, mode, withOctave = true) {
    if (mode === 'none') return '';
    const pc = midi % 12;
    const oct = Math.floor(midi / 12) - 1;
    const base = mode === 'cde' ? NOTE_NAMES[pc] : DOREMI_NAMES[pc];
    return withOctave ? `${base}${oct}` : base;
  }

  function buildScores() {
    // Base key: D major (authentic Pachelbel's Canon)
    const c1 = [
      ['D', ['F#5']], ['A', ['E5']], ['Bm', ['D5']], ['F#m', ['C#5']],
      ['G', ['B4']], ['D', ['A4']], ['G', ['B4']], ['A', ['C#5']],
    ];
    const c2 = [
      ['D', ['D5']], ['A', ['C#5']], ['Bm', ['B4']], ['F#m', ['A4']],
      ['G', ['G4']], ['D', ['F#4']], ['G', ['G4']], ['A', ['E4']],
    ];

    // 初級: 右手メロディ（第1主題・第2主題・やさしい4分音符変奏・フィナーレ）
    const beginner = [];
    let b = 0;
    for (const [chord, rh] of c1) {
      beginner.push({ beat: b, dur: 2, chord, section: '第1主題', rh: rh.map(n2m), lh: [] });
      b += 2;
    }
    for (const [chord, rh] of c2) {
      beginner.push({ beat: b, dur: 2, chord, section: '第2主題', rh: rh.map(n2m), lh: [] });
      b += 2;
    }
    const c3Beg = [
      ['D', ['F#4', 'A4']], ['A', ['E4', 'A4']], ['Bm', ['D4', 'F#4']], ['F#m', ['C#5', 'A4']],
      ['G', ['B4', 'G4']], ['D', ['A4', 'F#4']], ['G', ['B4', 'D5']], ['A', ['C#5', 'E5']],
    ];
    for (const [chord, notes] of c3Beg) {
      for (const n of notes) {
        beginner.push({ beat: b, dur: 1, chord, section: 'やさしい変奏', rh: [n2m(n)], lh: [] });
        b += 1;
      }
    }
    beginner.push({ beat: b, dur: 4, chord: 'D', section: 'フィナーレ', rh: [n2m('D5')], lh: [] });

    // 中級: 両手（左手ベース + 右手主題〜4分・8分音符変奏）
    const lhMid = ['D3', 'A3', 'B3', 'F#3', 'G3', 'D3', 'G3', 'A3'].map(n2m);
    const intermediate = [];
    b = 0;
    c1.forEach(([chord, rh], i) => {
      intermediate.push({ beat: b, dur: 2, chord, section: '第1主題', rh: rh.map(n2m), lh: [lhMid[i]] });
      b += 2;
    });
    c2.forEach(([chord, rh], i) => {
      intermediate.push({ beat: b, dur: 2, chord, section: '第2主題', rh: rh.map(n2m), lh: [lhMid[i]] });
      b += 2;
    });
    const c3Mid = [
      ['D', ['F#5', 'A4']], ['A', ['E5', 'C#5']], ['Bm', ['D5', 'B4']], ['F#m', ['C#5', 'A4']],
      ['G', ['B4', 'G4']], ['D', ['A4', 'F#4']], ['G', ['B4', 'D5']], ['A', ['C#5', 'E5']],
    ];
    c3Mid.forEach(([chord, notes], i) => {
      intermediate.push({ beat: b, dur: 1, chord, section: '変奏1（4分音符）', rh: [n2m(notes[0])], lh: [lhMid[i]] });
      intermediate.push({ beat: b + 1, dur: 1, chord, section: '変奏1（4分音符）', rh: [n2m(notes[1])], lh: [] });
      b += 2;
    });
    const c4Mid = [
      ['D', ['F#5', 'E5', 'F#5', 'D5']],
      ['A', ['E5', 'D5', 'E5', 'C#5']],
      ['Bm', ['D5', 'C#5', 'D5', 'B4']],
      ['F#m', ['C#5', 'B4', 'C#5', 'A4']],
      ['G', ['B4', 'A4', 'G4', 'B4']],
      ['D', ['A4', 'G4', 'F#4', 'A4']],
      ['G', ['B4', 'D5', 'G5', 'D5']],
      ['A', ['C#5', 'E5', 'G5', 'E5']],
    ];
    c4Mid.forEach(([chord, notes], i) => {
      notes.forEach((n, j) => {
        intermediate.push({
          beat: b + j * 0.5, dur: 0.5, chord, section: '変奏2（8分音符）',
          rh: [n2m(n)], lh: j === 0 ? [lhMid[i]] : [],
        });
      });
      b += 2;
    });
    intermediate.push({ beat: b, dur: 4, chord: 'D', section: 'フィナーレ', rh: [n2m('D5'), n2m('F#5')], lh: [n2m('D3')] });

    // 上級: 本格両手（重音主題 + 下降ベースアルペジオ + 跳躍変奏 + クライマックス）
    const lhAdvArp = [
      ['D3', 'A3', 'D4', 'A3'],
      ['A2', 'E3', 'A3', 'E3'],
      ['B2', 'F#3', 'B3', 'F#3'],
      ['F#2', 'C#3', 'F#3', 'C#3'],
      ['G2', 'D3', 'G3', 'D3'],
      ['D3', 'A3', 'D4', 'A3'],
      ['G2', 'D3', 'G3', 'D3'],
      ['A2', 'E3', 'A3', 'E3'],
    ].map((arr) => arr.map(n2m));
    const advanced = [];
    b = 0;
    const c1Adv = [
      ['D', ['F#5', 'D5']], ['A', ['E5', 'C#5']], ['Bm', ['D5', 'B4']], ['F#m', ['C#5', 'A4']],
      ['G', ['B4', 'G4']], ['D', ['A4', 'F#4']], ['G', ['B4', 'G4']], ['A', ['C#5', 'A4']],
    ];
    c1Adv.forEach(([chord, rhPair], i) => {
      const arp = lhAdvArp[i];
      for (let j = 0; j < 4; j++) {
        advanced.push({
          beat: b + j * 0.5, dur: 0.5, chord, section: '第1主題（重音）',
          rh: j === 0 ? rhPair.map(n2m) : [], lh: [arp[j]],
        });
      }
      b += 2;
    });
    const c2Adv = [
      ['D', ['F#5', 'E5', 'D5', 'A4']],
      ['A', ['E5', 'D5', 'C#5', 'A4']],
      ['Bm', ['D5', 'C#5', 'B4', 'F#4']],
      ['F#m', ['C#5', 'B4', 'A4', 'F#4']],
      ['G', ['B4', 'A4', 'G4', 'D5']],
      ['D', ['A4', 'G4', 'F#4', 'D5']],
      ['G', ['B4', 'D5', 'G5', 'D5']],
      ['A', ['C#5', 'E5', 'A5', 'E5']],
    ];
    c2Adv.forEach(([chord, notes], i) => {
      const arp = lhAdvArp[i];
      for (let j = 0; j < 4; j++) {
        advanced.push({
          beat: b + j * 0.5, dur: 0.5, chord, section: '変奏1（旋律＋分散和音）',
          rh: [n2m(notes[j])], lh: [arp[j]],
        });
      }
      b += 2;
    });
    const c3Adv = [
      ['D', ['F#5', 'D5', 'A5', 'F#5']],
      ['A', ['E5', 'C#5', 'A5', 'E5']],
      ['Bm', ['D5', 'B4', 'F#5', 'D5']],
      ['F#m', ['C#5', 'A4', 'F#5', 'C#5']],
      ['G', ['B4', 'G4', 'D5', 'G5']],
      ['D', ['A4', 'F#4', 'D5', 'F#5']],
      ['G', ['B4', 'D5', 'G5', 'B4']],
      ['A', ['C#5', 'E5', 'A5', 'G5']],
    ];
    c3Adv.forEach(([chord, notes], i) => {
      const arp = lhAdvArp[i];
      for (let j = 0; j < 4; j++) {
        advanced.push({
          beat: b + j * 0.5, dur: 0.5, chord, section: '変奏2（跳躍）',
          rh: [n2m(notes[j])], lh: [arp[j]],
        });
      }
      b += 2;
    });
    const c4Adv = [
      ['D', ['F#5', 'E5', 'D5', 'F#5']],
      ['A', ['E5', 'D5', 'C#5', 'E5']],
      ['Bm', ['D5', 'C#5', 'B4', 'D5']],
      ['F#m', ['C#5', 'B4', 'A4', 'C#5']],
      ['G', ['B4', 'A4', 'G4', 'B4']],
      ['D', ['A4', 'G4', 'F#4', 'A4']],
      ['G', ['G4', 'B4', 'D5', 'G5']],
      ['A', ['A4', 'C#5', 'E5', 'G5']],
    ];
    c4Adv.forEach(([chord, notes], i) => {
      const arp = lhAdvArp[i];
      for (let j = 0; j < 4; j++) {
        advanced.push({
          beat: b + j * 0.5, dur: 0.5, chord, section: 'クライマックス',
          rh: [n2m(notes[j])], lh: [arp[j]],
        });
      }
      b += 2;
    });
    advanced.push({ beat: b, dur: 4, chord: 'D', section: 'フィナーレ', rh: [n2m('D5'), n2m('F#5'), n2m('A5')], lh: [n2m('D3'), n2m('A3')] });

    return { beginner, intermediate, advanced };
  }

  const BASE_SCORES = buildScores();

  function getActiveScore(level, key) {
    const shift = key === 'C' ? -2 : 0;
    return BASE_SCORES[level].map((ev) => ({
      beat: ev.beat,
      dur: ev.dur,
      chord: key === 'C' ? (CHORD_C_MAP[ev.chord] || ev.chord) : ev.chord,
      section: ev.section,
      rh: ev.rh.map((m) => m + shift),
      lh: ev.lh.map((m) => m + shift),
    }));
  }

  function getKeyboardRange(score) {
    let minM = Infinity;
    let maxM = -Infinity;
    for (const ev of score) {
      for (const m of ev.rh) {
        if (m < minM) minM = m;
        if (m > maxM) maxM = m;
      }
      for (const m of ev.lh) {
        if (m < minM) minM = m;
        if (m > maxM) maxM = m;
      }
    }
    // Snap outward to white keys so no clipped black key appears at either edge
    const startMidi = isWhiteMidi(minM) ? minM : minM - 1;
    const endMidi = isWhiteMidi(maxM) ? maxM : maxM + 1;
    const whiteMidis = [];
    const blackMidis = [];
    for (let m = startMidi; m <= endMidi; m++) {
      if (isWhiteMidi(m)) {
        whiteMidis.push(m);
      } else if (m > startMidi && m < endMidi) {
        blackMidis.push(m);
      }
    }
    return { startMidi, endMidi, whiteMidis, blackMidis };
  }

  // Web Audio Synthesizer (zero external audio files, iOS Safari friendly)
  class SynthEngine {
    constructor() {
      this.ctx = null;
      this.master = null;
      this.unlocked = false;
    }

    ensure() {
      const AC = window.AudioContext || window.webkitAudioContext;
      if (!AC) return null;
      if (!this.ctx) {
        this.ctx = new AC();
        this.master = this.ctx.createGain();
        this.master.gain.value = 0.72;
        const comp = this.ctx.createDynamicsCompressor();
        comp.threshold.value = -18;
        comp.knee.value = 12;
        comp.ratio.value = 4;
        this.master.connect(comp);
        comp.connect(this.ctx.destination);
      }
      if (this.ctx.state === 'suspended') {
        this.ctx.resume().catch(() => {});
      }
      if (!this.unlocked) {
        try {
          const buf = this.ctx.createBuffer(1, 1, 22050);
          const src = this.ctx.createBufferSource();
          src.buffer = buf;
          src.connect(this.ctx.destination);
          src.start(0);
          this.unlocked = true;
        } catch (_) {}
      }
      return this.ctx;
    }

    playNote(midi, durationSec = 1.1, velocity = 0.75, tone = 'piano') {
      const ctx = this.ensure();
      if (!ctx || !this.master) return;
      const now = ctx.currentTime;
      const freq = midiToFreq(midi);
      const dur = Math.max(0.22, Math.min(durationSec, 3.6));

      const voiceGain = ctx.createGain();
      const filter = ctx.createBiquadFilter();
      filter.type = 'lowpass';

      const osc1 = ctx.createOscillator();
      const osc2 = ctx.createOscillator();
      const g1 = ctx.createGain();
      const g2 = ctx.createGain();

      if (tone === 'musicbox') {
        osc1.type = 'sine';
        osc2.type = 'triangle';
        osc1.frequency.setValueAtTime(freq, now);
        osc2.frequency.setValueAtTime(freq * 3, now);
        g1.gain.value = 0.45 * velocity;
        g2.gain.value = 0.08 * velocity;
        filter.frequency.setValueAtTime(Math.min(7200, freq * 8), now);
        voiceGain.gain.setValueAtTime(0.0001, now);
        voiceGain.gain.linearRampToValueAtTime(0.9, now + 0.004);
        voiceGain.gain.exponentialRampToValueAtTime(0.0001, now + dur * 1.45);
      } else if (tone === 'epiano') {
        osc1.type = 'sine';
        osc2.type = 'triangle';
        osc1.frequency.setValueAtTime(freq, now);
        osc2.frequency.setValueAtTime(freq * 2, now);
        g1.gain.value = 0.48 * velocity;
        g2.gain.value = 0.14 * velocity;
        filter.frequency.setValueAtTime(Math.min(4800, freq * 6), now);
        filter.frequency.exponentialRampToValueAtTime(Math.max(500, freq * 1.8), now + dur);
        voiceGain.gain.setValueAtTime(0.0001, now);
        voiceGain.gain.linearRampToValueAtTime(0.85, now + 0.008);
        voiceGain.gain.exponentialRampToValueAtTime(0.18, now + dur * 0.45);
        voiceGain.gain.exponentialRampToValueAtTime(0.0001, now + dur + 0.45);
      } else {
        // Grand-piano inspired warm tone
        osc1.type = 'triangle';
        osc2.type = 'sawtooth';
        osc1.frequency.setValueAtTime(freq, now);
        osc2.frequency.setValueAtTime(freq, now);
        osc2.detune.setValueAtTime(2.5, now);
        g1.gain.value = 0.46 * velocity;
        g2.gain.value = 0.16 * velocity;
        const startCutoff = Math.min(6200, Math.max(1200, freq * 7.5));
        filter.frequency.setValueAtTime(startCutoff, now);
        filter.frequency.exponentialRampToValueAtTime(Math.max(380, freq * 1.6), now + Math.min(dur * 0.9, 1.4));
        voiceGain.gain.setValueAtTime(0.0001, now);
        voiceGain.gain.linearRampToValueAtTime(0.95, now + 0.007);
        voiceGain.gain.exponentialRampToValueAtTime(0.28, now + 0.18);
        voiceGain.gain.exponentialRampToValueAtTime(0.0001, now + dur + 0.45);
      }

      osc1.connect(g1);
      osc2.connect(g2);
      g1.connect(filter);
      g2.connect(filter);
      filter.connect(voiceGain);
      voiceGain.connect(this.master);

      const stopAt = now + (tone === 'musicbox' ? dur * 1.55 : dur + 0.55);
      osc1.start(now);
      osc2.start(now);
      osc1.stop(stopAt);
      osc2.stop(stopAt);
    }
  }

  // App state
  let settings = loadSettings();
  let score = [];
  let keyRange = null;
  let keyEls = new Map();
  let keyGeom = new Map(); // midi -> { xRatio, wRatio, isWhite }
  let currentStep = 0;
  let stepRemaining = new Set();
  let stepSatisfied = new Set();
  let mistakes = 0;
  let totalTargetHits = 0;
  let practiceStartMs = 0;
  let isCompleted = false;
  let isDemoPlaying = false;
  let demoStartMs = 0;
  let demoNextIdx = 0;
  let demoActiveTimers = [];
  let demoHighlightMap = new Map(); // midi -> 'rh' | 'lh'
  let activePointers = new Map(); // pointerId -> midi
  let pressedMidis = new Set();
  let wrongTimers = new Map();
  let rafId = 0;
  let swReg = null;
  let lastCanvasSize = { w: 0, h: 0, dpr: 1 };

  const synth = new SynthEngine();

  // DOM refs
  const $ = (id) => document.getElementById(id);
  const pianoEl = $('piano');
  const whiteKeysEl = $('whiteKeys');
  const blackKeysEl = $('blackKeys');
  const laneWrapEl = $('laneWrap');
  const canvasEl = $('noteCanvas');
  const ctx2d = canvasEl.getContext('2d');
  const levelBadgeBtn = $('levelBadgeBtn');
  const keyBadgeEl = $('keyBadge');
  const sectionLabelEl = $('sectionLabel');
  const chordBadgeEl = $('chordBadge');
  const nextHintEl = $('nextHint');
  const progressTextEl = $('progressText');
  const progressFillEl = $('progressFill');
  const handLegendEl = $('handLegend');
  const rotateHintEl = $('rotateHint');
  const demoBtn = $('demoBtn');
  const resetBtn = $('resetBtn');
  const settingsBtn = $('settingsBtn');
  const settingsModal = $('settingsModal');
  const closeSettingsBtn = $('closeSettingsBtn');
  const completeModal = $('completeModal');
  const closeCompleteBtn = $('closeCompleteBtn');
  const replayBtn = $('replayBtn');
  const nextLevelBtn = $('nextLevelBtn');
  const optGuideEnabled = $('optGuideEnabled');
  const optSplitHand = $('optSplitHand');
  const optShowLane = $('optShowLane');
  const optWaitMode = $('optWaitMode');
  const optTempo = $('optTempo');
  const tempoValueEl = $('tempoValue');
  const tempoDefaultBtn = $('tempoDefaultBtn');
  const guideColorRow = $('guideColorRow');
  const splitHandRow = $('splitHandRow');
  const levelDescEl = $('levelDesc');
  const updateBtn = $('updateBtn');
  const resetSettingsBtn = $('resetSettingsBtn');
  const swStatusEl = $('swStatus');

  function loadSettings() {
    try {
      const raw = localStorage.getItem(STORAGE_KEY);
      if (!raw) return { ...DEFAULT_SETTINGS };
      const parsed = JSON.parse(raw);
      return {
        ...DEFAULT_SETTINGS,
        ...parsed,
      };
    } catch (_) {
      return { ...DEFAULT_SETTINGS };
    }
  }

  function saveSettings() {
    try {
      localStorage.setItem(STORAGE_KEY, JSON.stringify(settings));
    } catch (_) {}
  }

  function applyTheme() {
    const theme = COLOR_THEMES[settings.guideColor] || COLOR_THEMES.amber;
    const root = document.documentElement.style;
    root.setProperty('--rh-color', theme.rh);
    root.setProperty('--rh-ink', theme.rhInk);
    root.setProperty('--rh-soft', theme.rhSoft);
    root.setProperty('--lh-color', theme.lh);
    root.setProperty('--lh-ink', theme.lhInk);
    root.setProperty('--lh-soft', theme.lhSoft);
    pianoEl.classList.toggle('guide-off', !settings.guideEnabled);
    pianoEl.classList.toggle('key-label-off', settings.labelMode === 'none');
    laneWrapEl.hidden = !settings.showLane;
  }

  function rebuildSongAndKeyboard() {
    stopDemo();
    score = getActiveScore(settings.level, settings.key);
    keyRange = getKeyboardRange(score);
    buildKeyboardDOM();
    resetPractice();
    syncSettingsUI();
    updateResponsiveLayout();
    requestDraw();
  }

  function buildKeyboardDOM() {
    whiteKeysEl.innerHTML = '';
    blackKeysEl.innerHTML = '';
    keyEls = new Map();
    keyGeom = new Map();

    const { whiteMidis, blackMidis } = keyRange;
    const nWhite = whiteMidis.length;
    const wPct = 100 / nWhite;
    const bPct = wPct * 0.62;

    const whiteIndexByMidi = new Map();
    whiteMidis.forEach((midi, idx) => {
      whiteIndexByMidi.set(midi, idx);
      const el = document.createElement('div');
      el.className = 'key key-white';
      el.dataset.midi = String(midi);

      const dot = document.createElement('span');
      dot.className = 'key-dot';
      el.appendChild(dot);

      const label = document.createElement('span');
      label.className = 'key-label';
      const base = formatNote(midi, settings.labelMode, false);
      const oct = Math.floor(midi / 12) - 1;
      label.innerHTML = `${base}<span class="key-sub">${oct}</span>`;
      el.appendChild(label);

      whiteKeysEl.appendChild(el);
      keyEls.set(midi, el);
      keyGeom.set(midi, { xRatio: idx / nWhite, wRatio: 1 / nWhite, isWhite: true });
    });

    blackMidis.forEach((midi) => {
      const leftWhiteIdx = whiteIndexByMidi.get(midi - 1);
      if (leftWhiteIdx === undefined) return;
      const centerPct = (leftWhiteIdx + 1) * wPct;
      const leftPct = centerPct - bPct / 2;

      const el = document.createElement('div');
      el.className = 'key key-black';
      el.dataset.midi = String(midi);
      el.style.left = `${leftPct}%`;
      el.style.width = `${bPct}%`;

      const dot = document.createElement('span');
      dot.className = 'key-dot';
      el.appendChild(dot);

      const label = document.createElement('span');
      label.className = 'key-label';
      label.textContent = formatNote(midi, settings.labelMode, false);
      el.appendChild(label);

      blackKeysEl.appendChild(el);
      keyEls.set(midi, el);
      keyGeom.set(midi, {
        xRatio: leftPct / 100,
        wRatio: bPct / 100,
        isWhite: false,
      });
    });
  }

  function updateKeyLabels() {
    for (const [midi, el] of keyEls.entries()) {
      const label = el.querySelector('.key-label');
      if (!label) continue;
      if (isWhiteMidi(midi)) {
        const base = formatNote(midi, settings.labelMode, false);
        const oct = Math.floor(midi / 12) - 1;
        label.innerHTML = `${base}<span class="key-sub">${oct}</span>`;
      } else {
        label.textContent = formatNote(midi, settings.labelMode, false);
      }
    }
    pianoEl.classList.toggle('key-label-off', settings.labelMode === 'none');
  }

  function updateResponsiveLayout() {
    const nWhite = keyRange ? keyRange.whiteMidis.length : 11;
    const width = pianoEl.clientWidth || window.innerWidth;
    const whitePx = width / Math.max(1, nWhite);

    pianoEl.classList.remove('keys-xs', 'keys-sm', 'keys-md', 'keys-lg');
    if (whitePx < 20) {
      pianoEl.classList.add('keys-xs');
    } else if (whitePx < 30) {
      pianoEl.classList.add('keys-sm');
    } else if (whitePx < 42) {
      pianoEl.classList.add('keys-md');
    } else {
      pianoEl.classList.add('keys-lg');
    }

    rotateHintEl.hidden = !(nWhite >= 18 && window.innerWidth < 560 && window.innerHeight > window.innerWidth);
    resizeCanvas();
    requestDraw();
  }

  function resizeCanvas() {
    if (laneWrapEl.hidden) return;
    const rect = laneWrapEl.getBoundingClientRect();
    const w = Math.max(1, Math.floor(rect.width));
    const h = Math.max(1, Math.floor(rect.height));
    const dpr = Math.min(window.devicePixelRatio || 1, 2);
    if (lastCanvasSize.w === w && lastCanvasSize.h === h && lastCanvasSize.dpr === dpr) return;
    lastCanvasSize = { w, h, dpr };
    canvasEl.width = Math.floor(w * dpr);
    canvasEl.height = Math.floor(h * dpr);
    ctx2d.setTransform(dpr, 0, 0, dpr, 0, 0);
  }

  function loadStep(idx) {
    currentStep = Math.max(0, Math.min(idx, score.length - 1));
    const ev = score[currentStep];
    stepRemaining = new Set([...ev.rh, ...ev.lh]);
    stepSatisfied = new Set();
    renderStepUI();
    applyKeyVisuals();
    requestDraw();
  }

  function resetPractice() {
    stopDemo();
    mistakes = 0;
    totalTargetHits = 0;
    practiceStartMs = 0;
    isCompleted = false;
    completeModal.hidden = true;
    loadStep(0);
  }

  function getHandClass(hand) {
    if (hand === 'lh' && settings.splitHand) return 'lh';
    return 'rh';
  }

  function applyKeyVisuals() {
    for (const el of keyEls.values()) {
      el.classList.remove('is-target-rh', 'is-target-lh', 'is-satisfied', 'is-demo-rh', 'is-demo-lh');
    }

    if (isDemoPlaying) {
      for (const [midi, hand] of demoHighlightMap.entries()) {
        const el = keyEls.get(midi);
        if (el) el.classList.add(getHandClass(hand) === 'lh' ? 'is-demo-lh' : 'is-demo-rh');
      }
      return;
    }

    if (!isCompleted && score[currentStep]) {
      const ev = score[currentStep];
      const showGuide = settings.guideEnabled;
      if (showGuide) {
        ev.lh.forEach((m) => {
          const el = keyEls.get(m);
          if (!el) return;
          if (stepSatisfied.has(m)) el.classList.add('is-satisfied');
          else el.classList.add(getHandClass('lh') === 'lh' ? 'is-target-lh' : 'is-target-rh');
        });
        ev.rh.forEach((m) => {
          const el = keyEls.get(m);
          if (!el) return;
          if (stepSatisfied.has(m)) el.classList.add('is-satisfied');
          else el.classList.add('is-target-rh');
        });
      }
    }
  }

  function renderStepUI() {
    const meta = LEVEL_META[settings.level];
    levelBadgeBtn.textContent = meta.label;
    keyBadgeEl.textContent = settings.key === 'C' ? 'C長調' : 'D長調';

    const hasSplit = meta.hasLH && settings.splitHand && settings.guideEnabled;
    handLegendEl.hidden = !hasSplit;

    const ev = score[currentStep];
    if (!ev) return;
    sectionLabelEl.textContent = ev.section;
    chordBadgeEl.textContent = ev.chord;
    progressTextEl.textContent = `${isCompleted ? score.length : currentStep + 1} / ${score.length}`;
    const pct = isCompleted ? 100 : (currentStep / Math.max(1, score.length - 1)) * 100;
    progressFillEl.style.width = `${Math.min(100, Math.max(0, pct))}%`;

    nextHintEl.innerHTML = '';
    if (!settings.guideEnabled) {
      const span = document.createElement('span');
      span.className = 'hint-off';
      span.textContent = 'ガイド色OFF';
      nextHintEl.appendChild(span);
      return;
    }

    const labelMode = settings.labelMode === 'none' ? 'doremi' : settings.labelMode;
    const addChips = (notes, hand) => {
      for (const m of notes) {
        const chip = document.createElement('span');
        const hClass = getHandClass(hand);
        chip.className = `hint-chip ${hClass}${stepSatisfied.has(m) ? ' done' : ''}`;
        const prefix = meta.hasLH ? (hand === 'lh' ? '左 ' : '右 ') : '';
        chip.textContent = `${prefix}${formatNote(m, labelMode, true)}`;
        nextHintEl.appendChild(chip);
      }
    };
    addChips(ev.lh, 'lh');
    addChips(ev.rh, 'rh');
  }

  function triggerKeyFeedbackWrong(midi) {
    const el = keyEls.get(midi);
    if (!el) return;
    el.classList.add('is-wrong');
    const prev = wrongTimers.get(midi);
    if (prev) clearTimeout(prev);
    wrongTimers.set(midi, setTimeout(() => {
      el.classList.remove('is-wrong');
      wrongTimers.delete(midi);
    }, 260));
  }

  function handleNotePress(midi, isSlide = false) {
    const beatSec = 60 / settings.tempo;
    synth.playNote(midi, Math.max(0.85, beatSec * 1.35), 0.78, settings.tone);

    if (isDemoPlaying || isCompleted) return;
    if (!settings.waitMode) return;

    if (!practiceStartMs) practiceStartMs = performance.now();

    if (stepRemaining.has(midi)) {
      stepRemaining.delete(midi);
      stepSatisfied.add(midi);
      totalTargetHits += 1;

      if (stepRemaining.size === 0) {
        if (currentStep + 1 < score.length) {
          loadStep(currentStep + 1);
        } else {
          finishPractice();
        }
      } else {
        renderStepUI();
        applyKeyVisuals();
        requestDraw();
      }
    } else if (!isSlide && !stepSatisfied.has(midi)) {
      mistakes += 1;
      triggerKeyFeedbackWrong(midi);
    }
  }

  function finishPractice() {
    isCompleted = true;
    applyKeyVisuals();
    renderStepUI();
    requestDraw();

    const elapsedSec = practiceStartMs ? Math.max(1, Math.round((performance.now() - practiceStartMs) / 1000)) : 0;
    const mm = Math.floor(elapsedSec / 60);
    const ss = String(elapsedSec % 60).padStart(2, '0');
    const totalAttempts = totalTargetHits + mistakes;
    const acc = totalAttempts > 0 ? Math.round((totalTargetHits / totalAttempts) * 100) : 100;

    $('completeSub').textContent = `カノン（${LEVEL_META[settings.level].label}・${settings.key === 'C' ? 'C長調' : 'D長調'}）`;
    $('statAccuracy').textContent = `${acc}%`;
    $('statMistakes').textContent = String(mistakes);
    $('statTime').textContent = `${mm}:${ss}`;

    const nextLvl = LEVEL_META[settings.level].next;
    nextLevelBtn.hidden = !nextLvl;
    if (nextLvl) nextLevelBtn.textContent = `${LEVEL_META[nextLvl].label}へ進む`;
    completeModal.hidden = false;
  }

  // Demo playback
  function startDemo() {
    if (isDemoPlaying) {
      stopDemo();
      return;
    }
    synth.ensure();
    isDemoPlaying = true;
    completeModal.hidden = true;
    if (isCompleted) {
      currentStep = 0;
      isCompleted = false;
    }
    demoBtn.textContent = '停止';
    demoBtn.classList.add('is-playing');
    demoNextIdx = currentStep;
    demoHighlightMap.clear();

    const startBeat = score[currentStep] ? score[currentStep].beat : 0;
    const msPerBeat = (60 / settings.tempo) * 1000;
    demoStartMs = performance.now() - startBeat * msPerBeat;

    applyKeyVisuals();
    tickDemo();
  }

  function stopDemo() {
    if (!isDemoPlaying && demoActiveTimers.length === 0) return;
    isDemoPlaying = false;
    demoBtn.textContent = 'お手本';
    demoBtn.classList.remove('is-playing');
    demoActiveTimers.forEach((id) => clearTimeout(id));
    demoActiveTimers = [];
    demoHighlightMap.clear();
    if (rafId) {
      cancelAnimationFrame(rafId);
      rafId = 0;
    }
    if (!isCompleted && score[currentStep]) {
      loadStep(currentStep);
    } else {
      applyKeyVisuals();
      renderStepUI();
      requestDraw();
    }
  }

  function tickDemo() {
    if (!isDemoPlaying) return;
    const now = performance.now();
    const beatSec = 60 / settings.tempo;
    const playBeat = (now - demoStartMs) / (beatSec * 1000);

    while (demoNextIdx < score.length && score[demoNextIdx].beat <= playBeat + 0.02) {
      const ev = score[demoNextIdx];
      currentStep = demoNextIdx;
      stepRemaining = new Set();
      stepSatisfied = new Set();
      const noteSec = Math.max(0.45, ev.dur * beatSec * 1.15);

      ev.lh.forEach((m) => {
        synth.playNote(m, noteSec, 0.56, settings.tone);
        demoHighlightMap.set(m, 'lh');
        const tid = setTimeout(() => {
          if (demoHighlightMap.get(m) === 'lh') demoHighlightMap.delete(m);
          if (isDemoPlaying) applyKeyVisuals();
        }, Math.max(180, ev.dur * beatSec * 850));
        demoActiveTimers.push(tid);
      });
      ev.rh.forEach((m) => {
        synth.playNote(m, noteSec, 0.78, settings.tone);
        demoHighlightMap.set(m, 'rh');
        const tid = setTimeout(() => {
          if (demoHighlightMap.get(m) === 'rh') demoHighlightMap.delete(m);
          if (isDemoPlaying) applyKeyVisuals();
        }, Math.max(180, ev.dur * beatSec * 850));
        demoActiveTimers.push(tid);
      });

      renderStepUI();
      applyKeyVisuals();
      demoNextIdx += 1;
    }

    drawLane(playBeat);

    const lastEv = score[score.length - 1];
    const endBeat = lastEv ? lastEv.beat + lastEv.dur : 0;
    if (playBeat >= endBeat) {
      stopDemo();
      loadStep(0);
      return;
    }
    rafId = requestAnimationFrame(tickDemo);
  }

  function requestDraw() {
    if (isDemoPlaying || laneWrapEl.hidden) return;
    if (rafId) cancelAnimationFrame(rafId);
    rafId = requestAnimationFrame(() => {
      rafId = 0;
      const curBeat = score[currentStep] ? score[currentStep].beat : 0;
      drawLane(curBeat);
    });
  }

  function drawRoundedRect(ctx, x, y, w, h, r) {
    const rad = Math.min(r, w / 2, h / 2);
    ctx.beginPath();
    ctx.moveTo(x + rad, y);
    ctx.arcTo(x + w, y, x + w, y + h, rad);
    ctx.arcTo(x + w, y + h, x, y + h, rad);
    ctx.arcTo(x, y + h, x, y, rad);
    ctx.arcTo(x, y, x + w, y, rad);
    ctx.closePath();
    ctx.fill();
  }

  function drawLane(curBeat) {
    if (laneWrapEl.hidden || !keyRange) return;
    resizeCanvas();
    const w = lastCanvasSize.w;
    const h = lastCanvasSize.h;
    if (w <= 0 || h <= 0) return;

    ctx2d.clearRect(0, 0, w, h);

    // Subtle vertical white-key lane guides
    const nWhite = keyRange.whiteMidis.length;
    ctx2d.strokeStyle = 'rgba(255, 255, 255, 0.045)';
    ctx2d.lineWidth = 1;
    ctx2d.beginPath();
    for (let i = 1; i < nWhite; i++) {
      const x = Math.round((i / nWhite) * w) + 0.5;
      ctx2d.moveTo(x, 0);
      ctx2d.lineTo(x, h);
    }
    ctx2d.stroke();

    const visibleBeats = 6;
    const pxPerBeat = h / visibleBeats;
    const theme = COLOR_THEMES[settings.guideColor] || COLOR_THEMES.amber;

    // Horizontal beat/chord lines + chord names
    const firstChordBeat = Math.floor(curBeat / 2) * 2;
    const chordAtBeat = new Map();
    for (const ev of score) {
      if (ev.beat % 2 === 0 && !chordAtBeat.has(ev.beat)) chordAtBeat.set(ev.beat, ev.chord);
    }

    ctx2d.font = '600 11px -apple-system, BlinkMacSystemFont, sans-serif';
    ctx2d.textBaseline = 'bottom';
    for (let bt = firstChordBeat; bt <= curBeat + visibleBeats + 1; bt += 1) {
      const y = h - (bt - curBeat) * pxPerBeat;
      if (y < 0 || y > h) continue;
      const isChord = bt % 2 === 0;
      ctx2d.strokeStyle = isChord ? 'rgba(255, 255, 255, 0.14)' : 'rgba(255, 255, 255, 0.05)';
      ctx2d.beginPath();
      ctx2d.moveTo(0, Math.round(y) + 0.5);
      ctx2d.lineTo(w, Math.round(y) + 0.5);
      ctx2d.stroke();

      if (isChord && chordAtBeat.has(bt)) {
        ctx2d.fillStyle = 'rgba(243, 243, 243, 0.5)';
        ctx2d.fillText(chordAtBeat.get(bt), 6, y - 3);
      }
    }

    // Draw note blocks
    const drawBlock = (midi, ev, hand) => {
      const geom = keyGeom.get(midi);
      if (!geom) return;
      const startOffset = ev.beat - curBeat;
      const endOffset = startOffset + ev.dur;
      if (endOffset < -0.1 || startOffset > visibleBeats + 0.5) return;

      const x = geom.xRatio * w + 1;
      const bw = Math.max(4, geom.wRatio * w - 2);
      const yBottom = h - startOffset * pxPerBeat;
      const yTop = h - endOffset * pxPerBeat;
      const bh = Math.max(10, yBottom - yTop - 2);

      const isCurrent = !isDemoPlaying && ev === score[currentStep];
      const satisfied = isCurrent && stepSatisfied.has(midi);
      const isLH = hand === 'lh' && settings.splitHand;
      ctx2d.globalAlpha = satisfied ? 0.35 : (settings.guideEnabled ? (isCurrent ? 1 : 0.82) : 0.25);
      ctx2d.fillStyle = settings.guideEnabled ? (isLH ? theme.lh : theme.rh) : '#71717a';
      drawRoundedRect(ctx2d, x, yBottom - bh - 1, bw, bh, 4);

      if (bw >= 20 && bh >= 16 && settings.labelMode !== 'none' && settings.guideEnabled) {
        ctx2d.globalAlpha = satisfied ? 0.45 : 0.95;
        ctx2d.fillStyle = isLH ? theme.lhInk : theme.rhInk;
        ctx2d.font = `700 ${Math.min(11, Math.max(8, Math.floor(bw * 0.38)))}px -apple-system, BlinkMacSystemFont, sans-serif`;
        ctx2d.textAlign = 'center';
        ctx2d.textBaseline = 'middle';
        ctx2d.fillText(formatNote(midi, settings.labelMode, false), x + bw / 2, yBottom - bh / 2 - 1);
        ctx2d.textAlign = 'start';
      }
      ctx2d.globalAlpha = 1;
    };

    for (const ev of score) {
      if (ev.beat + ev.dur < curBeat - 0.2) continue;
      if (ev.beat > curBeat + visibleBeats + 0.5) break;
      ev.lh.forEach((m) => drawBlock(m, ev, 'lh'));
      ev.rh.forEach((m) => drawBlock(m, ev, 'rh'));
    }
  }

  // Multi-touch pointer handling on piano
  function getMidiFromPoint(x, y) {
    const el = document.elementFromPoint(x, y);
    if (!el) return null;
    const keyEl = el.closest('.key[data-midi]');
    if (!keyEl || !pianoEl.contains(keyEl)) return null;
    return parseInt(keyEl.dataset.midi, 10);
  }

  function updatePressedVisual(midi) {
    const el = keyEls.get(midi);
    if (!el) return;
    el.classList.toggle('is-pressed', pressedMidis.has(midi));
  }

  function syncPressedSet() {
    const next = new Set(activePointers.values());
    for (const m of pressedMidis) {
      if (!next.has(m)) {
        pressedMidis.delete(m);
        updatePressedVisual(m);
      }
    }
    for (const m of next) {
      if (!pressedMidis.has(m)) {
        pressedMidis.add(m);
        updatePressedVisual(m);
      }
    }
  }

  pianoEl.addEventListener('pointerdown', (e) => {
    e.preventDefault();
    const midi = getMidiFromPoint(e.clientX, e.clientY);
    if (midi === null) return;
    activePointers.set(e.pointerId, midi);
    syncPressedSet();
    handleNotePress(midi, false);
  });

  pianoEl.addEventListener('pointermove', (e) => {
    if (!activePointers.has(e.pointerId)) return;
    e.preventDefault();
    const midi = getMidiFromPoint(e.clientX, e.clientY);
    const prev = activePointers.get(e.pointerId);
    if (midi === prev) return;
    if (midi === null) {
      activePointers.delete(e.pointerId);
      syncPressedSet();
      return;
    }
    activePointers.set(e.pointerId, midi);
    syncPressedSet();
    handleNotePress(midi, true);
  });

  function releasePointer(e) {
    if (!activePointers.has(e.pointerId)) return;
    activePointers.delete(e.pointerId);
    syncPressedSet();
  }

  window.addEventListener('pointerup', releasePointer);
  window.addEventListener('pointercancel', releasePointer);
  pianoEl.addEventListener('contextmenu', (e) => e.preventDefault());

  // Settings Modal UI sync
  function syncSettingsUI() {
    document.querySelectorAll('.segmented').forEach((seg) => {
      const prop = seg.dataset.setting;
      seg.querySelectorAll('button').forEach((btn) => {
        btn.classList.toggle('is-active', String(settings[prop]) === btn.dataset.value);
      });
    });

    optGuideEnabled.checked = settings.guideEnabled;
    optSplitHand.checked = settings.splitHand;
    optShowLane.checked = settings.showLane;
    optWaitMode.checked = settings.waitMode;
    optTempo.value = String(settings.tempo);
    tempoValueEl.textContent = String(settings.tempo);

    document.querySelectorAll('#guideColorGroup .swatch').forEach((sw) => {
      sw.classList.toggle('is-active', sw.dataset.color === settings.guideColor);
    });

    guideColorRow.classList.toggle('is-disabled', !settings.guideEnabled);
    splitHandRow.classList.toggle('is-disabled', !settings.guideEnabled);

    const nWhite = keyRange ? keyRange.whiteMidis.length : 0;
    const descMap = {
      beginner: `右手メロディのみ（第1主題〜やさしい変奏・${nWhite}白鍵 / ${score.length}ステップ）`,
      intermediate: `両手演奏・左手ベース＋変奏2種（${nWhite}白鍵 / ${score.length}ステップ）`,
      advanced: `両手本格・重音＋分散和音＋クライマックス（${nWhite}白鍵 / ${score.length}ステップ）`,
    };
    levelDescEl.textContent = descMap[settings.level] || '';
    applyTheme();
  }

  function openSettings() {
    syncSettingsUI();
    settingsModal.hidden = false;
  }

  function closeSettings() {
    settingsModal.hidden = true;
  }

  settingsBtn.addEventListener('click', openSettings);
  levelBadgeBtn.addEventListener('click', openSettings);
  closeSettingsBtn.addEventListener('click', closeSettings);
  settingsModal.addEventListener('click', (e) => {
    if (e.target === settingsModal) closeSettings();
  });

  document.querySelectorAll('.segmented').forEach((seg) => {
    const prop = seg.dataset.setting;
    seg.addEventListener('click', (e) => {
      const btn = e.target.closest('button[data-value]');
      if (!btn) return;
      const val = btn.dataset.value;
      if (settings[prop] === val) return;
      settings[prop] = val;
      if (prop === 'level') {
        settings.tempo = LEVEL_META[val].defaultTempo;
        saveSettings();
        rebuildSongAndKeyboard();
        return;
      }
      if (prop === 'key') {
        saveSettings();
        rebuildSongAndKeyboard();
        return;
      }
      if (prop === 'labelMode') {
        saveSettings();
        updateKeyLabels();
        renderStepUI();
        syncSettingsUI();
        requestDraw();
        return;
      }
      saveSettings();
      syncSettingsUI();
    });
  });

  $('guideColorGroup').addEventListener('click', (e) => {
    const btn = e.target.closest('button[data-color]');
    if (!btn) return;
    settings.guideColor = btn.dataset.color;
    saveSettings();
    syncSettingsUI();
    renderStepUI();
    applyKeyVisuals();
    requestDraw();
  });

  optGuideEnabled.addEventListener('change', () => {
    settings.guideEnabled = optGuideEnabled.checked;
    saveSettings();
    syncSettingsUI();
    renderStepUI();
    applyKeyVisuals();
    requestDraw();
  });

  optSplitHand.addEventListener('change', () => {
    settings.splitHand = optSplitHand.checked;
    saveSettings();
    syncSettingsUI();
    renderStepUI();
    applyKeyVisuals();
    requestDraw();
  });

  optShowLane.addEventListener('change', () => {
    settings.showLane = optShowLane.checked;
    saveSettings();
    syncSettingsUI();
    updateResponsiveLayout();
  });

  optWaitMode.addEventListener('change', () => {
    settings.waitMode = optWaitMode.checked;
    saveSettings();
    syncSettingsUI();
  });

  optTempo.addEventListener('input', () => {
    settings.tempo = parseInt(optTempo.value, 10);
    tempoValueEl.textContent = String(settings.tempo);
    saveSettings();
  });

  tempoDefaultBtn.addEventListener('click', () => {
    settings.tempo = LEVEL_META[settings.level].defaultTempo;
    saveSettings();
    syncSettingsUI();
  });

  resetSettingsBtn.addEventListener('click', () => {
    settings = { ...DEFAULT_SETTINGS };
    saveSettings();
    rebuildSongAndKeyboard();
    swStatusEl.textContent = '設定を初期値に戻しました';
  });

  demoBtn.addEventListener('click', startDemo);
  resetBtn.addEventListener('click', resetPractice);

  closeCompleteBtn.addEventListener('click', () => { completeModal.hidden = true; });
  completeModal.addEventListener('click', (e) => {
    if (e.target === completeModal) completeModal.hidden = true;
  });
  replayBtn.addEventListener('click', resetPractice);
  nextLevelBtn.addEventListener('click', () => {
    const nextLvl = LEVEL_META[settings.level].next;
    if (!nextLvl) return;
    settings.level = nextLvl;
    settings.tempo = LEVEL_META[nextLvl].defaultTempo;
    saveSettings();
    completeModal.hidden = true;
    rebuildSongAndKeyboard();
  });

  // Keyboard shortcuts for desktop convenience
  window.addEventListener('keydown', (e) => {
    if (e.key === 'Escape') {
      closeSettings();
      completeModal.hidden = true;
      return;
    }
    if (!settingsModal.hidden || !completeModal.hidden) return;
    if (e.code === 'Space') {
      e.preventDefault();
      startDemo();
    } else if (e.key === 'r' || e.key === 'R') {
      resetPractice();
    }
  });

  window.addEventListener('resize', () => {
    updateResponsiveLayout();
  });

  window.addEventListener('orientationchange', () => {
    setTimeout(updateResponsiveLayout, 120);
  });

  // Service Worker registration + manual update check
  if ('serviceWorker' in navigator) {
    navigator.serviceWorker.register('./sw.js', { scope: './' })
      .then((reg) => { swReg = reg; })
      .catch(() => {});
  }

  updateBtn.addEventListener('click', async () => {
    if (!swReg) {
      swStatusEl.textContent = 'オフラインまたはService Worker未対応環境です';
      return;
    }
    swStatusEl.textContent = '更新を確認中...';
    try {
      await swReg.update();
      if (swReg.waiting) {
        swStatusEl.textContent = '新しいバージョンを適用します';
        swReg.waiting.postMessage({ type: 'SKIP_WAITING' });
        location.reload();
      } else {
        swStatusEl.textContent = '最新バージョンです';
      }
    } catch (_) {
      swStatusEl.textContent = '更新確認に失敗しました';
    }
  });

  // Boot
  rebuildSongAndKeyboard();
})();
