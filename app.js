{
const VERSION = 3, RELEASED = '28 Dec 2026';   // publish.sh raises these together with sw.js
const $ = id => document.getElementById(id), N = 88, FRAME = 48000;
const css = getComputedStyle(document.documentElement), C = {};
for (const n of ['bg', 'panel', 'line', 'ink', 'mute', 'sel', 'good', 'sharp', 'flat']) C[n] = css.getPropertyValue('--' + n).trim();
const NAMES = ['A', 'A♯', 'B', 'C', 'C♯', 'D', 'D♯', 'E', 'F', 'F♯', 'G', 'G♯'];
const pc = k => (k + 9) % 12, octave = k => Math.floor((k + 9) / 12), isBlack = k => [1, 3, 6, 8, 10].includes(pc(k));
const clamp = (v, a, b) => Math.min(b, Math.max(a, v));
const signed = (v, d = 1) => { const s = Math.abs(v).toFixed(d); return (v < 0 && +s ? '−' : '+') + s; };
const colour = (c, tol = 1) => Math.abs(c) <= tol ? C.good : c > 0 ? C.sharp : C.flat;

// ---- temperaments: how much each fifth from C-G onward is narrowed, in cents
const PY = 23.460, SY = 21.506, rep = (...p) => p.flatMap(([v, n]) => Array(n).fill(v));
const FI = PY / 12, TEMPS = {
  equal: ['Equal', rep([FI, 11])],
  pythag: ['Pythagorean', rep([0, 8], [PY, 1], [0, 2])],
  just: ['Just intonation (one key only)', [0, 0, SY, 0, 0, 0, PY - 2 * SY, 0, 0, 0, SY]],
  meantone3: ['Third-comma meantone', rep([SY / 3, 8], [PY - 11 * SY / 3, 1], [SY / 3, 2])],
  meantone27: ['2/7-comma meantone (Zarlino)', rep([SY * 2 / 7, 8], [PY - 22 * SY / 7, 1], [SY * 2 / 7, 2])],
  meantone4: ['Quarter-comma meantone', rep([SY / 4, 8], [PY - 11 * SY / 4, 1], [SY / 4, 2])],
  meantone5: ['Fifth-comma meantone', rep([SY / 5, 8], [PY - 11 * SY / 5, 1], [SY / 5, 2])],
  meantone6: ['Sixth-comma meantone', rep([SY / 6, 8], [PY - 11 * SY / 6, 1], [SY / 6, 2])],
  werck3: ['Werckmeister III', rep([PY / 4, 3], [0, 2], [PY / 4, 1], [0, 5])],
  werck4: ['Werckmeister IV', [PY / 3, 0, PY / 3, 0, PY / 3, 0, PY / 3, 0, -PY / 3, -PY / 3, PY / 3]],
  werck5: ['Werckmeister V', [0, 0, PY / 4, PY / 4, 0, 0, PY / 4, PY / 4, -PY / 4, 0, 0]],
  kirn2: ['Kirnberger II', [0, 0, SY / 2, SY / 2, 0, 0, PY - SY, 0, 0, 0, 0]],
  kirn3: ['Kirnberger III', rep([SY / 4, 4], [0, 2], [PY - SY, 1], [0, 4])],
  vallotti: ['Vallotti', rep([PY / 6, 5], [0, 6])], young2: ['Young II', rep([PY / 6, 6], [0, 5])],
  kellner: ['Kellner (Bach)', [PY / 5, PY / 5, PY / 5, PY / 5, 0, PY / 5, 0, 0, 0, 0, 0]],
  barnes: ['Barnes (Bach)', [PY / 6, PY / 6, PY / 6, PY / 6, 0, PY / 6, 0, 0, 0, 0, 0]],
  lehman: ['Lehman (Bach)', [PY / 6, PY / 6, PY / 6, PY / 6, 0, 0, 0, FI, FI, FI, -FI]]
};
function offsets(p) {
  if (p.temperament === 'custom') return p.custom.map(v => v - p.custom[9]);
  const o = Array(12).fill(0); let q = p.root || 0, s = 0;
  for (const n of (TEMPS[p.temperament] || TEMPS.equal)[1]) { s += FI - n; q = (q + 7) % 12; o[q] = s; }
  return o.map(v => v - o[9]);
}
const SKEYS = ['oct21', 'oct42', 'oct63', 'oct105', 'twelfth', 'double', 'extraTreble', 'extraBass', 'fourth', 'fifth', 'nineteenth', 'triple'];
const SLABEL = ['2:1 octaves', '4:2 octaves', '6:3 octaves', '10:5 octaves', 'Twelfths', 'Double octaves', 'Extra treble, cents', 'Extra bass, cents', 'Fourths', 'Fifths', 'Nineteenths', 'Triple octaves'];
const SHOWN = ['fourth', 'fifth', 'oct21', 'oct42', 'oct63', 'oct105', 'twelfth', 'double', 'nineteenth', 'triple', 'extraTreble', 'extraBass'];
const mk = (name, ...v) => ({ name, ...Object.fromEntries(SKEYS.map((k, i) => [k, v[i] ?? 0])) });
const STYLES = [mk('Balanced', .6, .8, .8, .3, .5, .5, 0, 0), mk('Gentle', 1, 1, .4, .1, 0, .1, 0, 0), mk('Pure fifths', .15, .2, .3, .1, .2, .1, 0, 0, 0, 1, 0, 0), mk('Pure twelfths', .2, .3, .4, .2, 1, .2, 0, 0), mk('Pure nineteenths', .2, .3, .4, .2, .3, .2, 0, 0, 0, 0, 1, 0), mk('Wide', .4, .6, 1, .7, .7, 1, 3, 3)];

// ---- saved pianos (same file format as the iPhone project)
const now = () => new Date().toISOString().replace(/\.\d+Z/, 'Z');
const uuid = () => { const b = crypto.getRandomValues(new Uint8Array(16)); b[6] = b[6] & 15 | 64; b[8] = b[8] & 63 | 128; return [...b].map((v, i) => ([4, 6, 8, 10].includes(i) ? '-' : '') + v.toString(16).padStart(2, '0')).join('').toUpperCase(); };
const fresh = (name = 'My piano') => ({ id: uuid(), name, notes: '', maker: '', model: '', serial: '', place: '', wound: 28, root: 0, journal: [], sessions: [], created: now(), modified: now(), a4: 440, temperament: 'equal', custom: Array(12).fill(0), style: { ...STYLES[0] }, measuredB: Array(N).fill(0), before: Array(N).fill(null), latest: Array(N).fill(null) });
const num = (v, a, b) => typeof v === 'number' && isFinite(v) && v >= a && v <= b;
// Files from older versions lack the newer fields.
function upgrade(p) {
  if (!p || typeof p !== 'object') return p;
  for (const k of ['maker', 'model', 'serial', 'place']) if (typeof p[k] !== 'string') p[k] = '';
  if (!num(p.wound, 5, 50)) p.wound = 28;
  if (!num(p.root, 0, 11)) p.root = 0; p.root = Math.round(p.root); p.wound = Math.round(p.wound);
  if (p.style && typeof p.style === 'object') for (const k of SKEYS) if (p.style[k] === undefined) p.style[k] = 0;
  const list = a => Array.isArray(a) && a.length === N && a.every(v => v === null || num(v, -2000, 2000));
  p.journal = (Array.isArray(p.journal) ? p.journal : []).filter(e => e && typeof e.text === 'string' && typeof e.at === 'string');
  p.sessions = (Array.isArray(p.sessions) ? p.sessions : []).filter(e => e && typeof e.at === 'string' && num(e.a4, 380, 480) && list(e.before) && list(e.latest) && list(e.curve));
  return p;
}
const valid = p => !!p && typeof p.id === 'string' && /^[\w-]{8,64}$/.test(p.id) && typeof p.name === 'string' && typeof p.notes === 'string' && typeof p.modified === 'string' && num(p.a4, 380, 480)
  && Array.isArray(p.custom) && p.custom.length === 12 && p.custom.every(v => num(v, -100, 100)) && p.style && SKEYS.every(k => num(p.style[k], -50, 50))
  && Array.isArray(p.measuredB) && p.measuredB.length === N && p.measuredB.every(v => num(v, 0, 1))
  && [p.before, p.latest].every(a => Array.isArray(a) && a.length === N && a.every(v => v === null || num(v, -2000, 2000)));
const clone = p => JSON.parse(JSON.stringify(p));
const store = {
  get(k, d) { try { return JSON.parse(localStorage.getItem('keytrue.' + k)) ?? d; } catch { return d; } },
  set(k, v) { try { localStorage.setItem('keytrue.' + k, JSON.stringify(v)); } catch {} }
};
let lib = Object.fromEntries(store.get('pianos', []).map(upgrade).filter(valid).map(p => [p.id, p]));
let piano = lib[store.get('current', '')] || Object.values(lib)[0] || fresh();
let db = null, synced = new Set(store.get('synced', [])), dirty = new Set(), writing = false, saveTimer = 0;

function keepLocal() { store.set('pianos', Object.values(lib)); store.set('current', piano.id); store.set('synced', [...synced]); }
function touched() {               // the open piano changed
  piano.modified = now(); lib[piano.id] = piano; keepLocal(); dirty.add(piano.id);
  clearTimeout(saveTimer); saveTimer = setTimeout(push, 1500);
}
async function push() {            // one write at a time
  if (!db || writing) return;
  writing = true;
  try {
    while (dirty.size) {
      const id = [...dirty][0]; dirty.delete(id);
      try {
        if (lib[id]) { await db.doc('pianos/' + id).set(clone(lib[id])); synced.add(id); }
        else { await db.doc('pianos/' + id).delete(); synced.delete(id); }
      } catch { dirty.add(id); throw 0; }
    }
    $('saved').textContent = 'Saved to your account.';
  } catch { $('saved').textContent = 'Saved on this device. Your account copy will update later.'; setTimeout(push, 20000); }
  writing = false; keepLocal();
}
async function connect() {
  if (!window.claude?.use) { $('saved').textContent = 'Saved on this device only. Use Export now and then to keep a backup.'; return; }
  try { db = await claude.use('db'); } catch {}
  if (!db) { $('saved').textContent = 'Saved on this device.'; return; }
  try {
    const snap = await db.collection('pianos').get(), remote = {};
    for (const d of snap.docs) { const p = upgrade(clone(d.data())); if (valid(p)) remote[p.id] = p; }
    for (const p of Object.values(remote)) {
      if (!lib[p.id] || lib[p.id].modified < p.modified) { lib[p.id] = p; if (piano.id === p.id) piano = p; }
      synced.add(p.id);
    }
    for (const id of Object.keys(lib)) if (!remote[id] || remote[id].modified < lib[id].modified) {
      if (!remote[id] && synced.has(id) && id !== piano.id && !snap.metadata?.fromCache) { delete lib[id]; synced.delete(id); }  // deleted elsewhere
      else dirty.add(id);
    }
    if (!lib[piano.id] && Object.keys(lib).length && !piano.measuredB.some(v => v > 0)) piano = Object.values(lib).sort((a, b) => a.modified < b.modified ? 1 : -1)[0];
    keepLocal(); opened(); push();
  } catch { $('saved').textContent = 'Saved on this device.'; }
}

// ---- state
let activity = 'measure', mode = 'auto', graph = 'curve', key = 48, view = 'tune', reading = null, level = -100, history = [], just = -1;
let raise = false, strength = 1, cap = 20, parts = 4, calib = store.get('calibration', 0), calTone = 0, calRead = null, tonePlaying = false;
let curve = new Float64Array(N), over = new Float64Array(N), B = new Float64Array(N), target = new Float64Array(N);
let W, mem = {}, stale = true;

// ---- engine
async function loadCore() {
  const env = {}; for (const n of ['cos', 'sin', 'exp', 'log', 'pow', 'log2', 'log10', 'sqrt', 'ceil', 'floor', 'atan2']) env[n] = Math[n];
  Object.assign(env, { fabs: Math.abs, fmin: Math.min, fmax: Math.max, fmod: (a, b) => a % b });
  const bytes = Uint8Array.from(atob(KEYTRUE_CORE), c => c.charCodeAt(0));
  W = (await WebAssembly.instantiate(bytes, { env })).instance.exports;
  W.init();
}
const f64 = (p, n) => new Float64Array(W.memory.buffer, p, n), f32 = (p, n) => new Float32Array(W.memory.buffer, p, n);
const shift = () => 1200 * Math.log2(piano.a4 / 440);

function recompute() {
  if (!W) return;
  f64(W.io_ptr(0), N).set(piano.measuredB);
  f64(W.res_ptr(), 12).set(SKEYS.map(k => piano.style[k]));
  W.model();
  const o = offsets(piano);
  B = f64(W.io_ptr(1), N).slice(); curve = f64(W.io_ptr(2), N).slice().map((v, k) => v + o[pc(k)]);
  f64(W.io_ptr(3), N).set(piano.before.map((v, k) => v === null ? NaN : v - shift() - curve[k]));
  W.over(strength, cap, piano.wound); over = f64(W.io_ptr(4), N).slice();
  const next = curve.map((v, k) => v + (raise && activity === 'tune' ? over[k] : 0));
  if (Math.abs(next[key] - target[key]) > .2) W.reset();     // old readings used an older target
  target = next; f64(W.io_ptr(2), N).set(target);
  stale = true;
}
const freq = (k, n = 1) => W ? W.partial(k, n, piano.a4, target[k], B[k]) : 0;

const ring = new Float32Array(FRAME); let at = 0, got = 0;
function feed(x) { for (const v of x) { ring[at] = v; if (++at === FRAME) at = 0; } got += x.length; }
function analyse() {
  if (!W || !ctx || got < 1024 || tonePlaying) return;
  got = 0;
  const input = f32(W.in_ptr(), FRAME); input.set(ring.subarray(at)); input.set(ring.subarray(0, at), FRAME - at);
  if (calTone) {
    const f = W.tone(ctx.sampleRate, calTone); calRead = f > 0 ? 1200 * Math.log2(f / calTone) : null;
    $('calout').textContent = calRead === null ? 'Listening for the tone…' : 'Heard ' + signed(calRead, 2) + '¢ from that.'; $('caluse').disabled = calRead === null; return;
  }
  const lo = mode === 'auto' ? 0 : mode === 'step' ? key - 2 : key, hi = mode === 'auto' ? N - 1 : mode === 'step' ? key + 2 : key;
  const steady = W.analyze(ctx.sampleRate * 2 ** (calib / 1200), piano.a4, lo, hi, mode === 'lock' ? 250 : 60);
  const r = f64(W.res_ptr(), 64).slice(), t = performance.now(); level = r[1]; stale = true;
  if (r[0] < 0) { if (reading && t - reading.t > 1200) spin(0); return; }
  if (mode !== 'lock' && r[0] !== key) select(r[0]);
  const list = []; for (let i = 0; i < r[7]; i++) list.push({ n: r[16 + i], f: r[32 + i], a: r[48 + i] });
  if (graph === 'unison') zoom(r[0], list);
  reading = { key: r[0], cents: r[2], beat: r[3], partial: r[4], freq: r[5], B: r[6], list, t };
  history.push({ t, c: r[2] }); history = history.filter(h => t - h.t < 12000);
  spin(r[3]);
  if (steady) keep(r[0], r[8], r[9]);
}
// Look closely at one strong partial, high enough up that the strings of a unison separate.
let uni = null; const SPANS = [15, 30, 60, 120]; let span = store.get('span', 30);
function zoom(k, list) {
  const good = list.filter(q => q.a > .02), pick = good.filter(q => q.f > 900).sort((a, b) => b.a - a.a)[0] || good[good.length - 1]; if (!pick) return;
  W.zoomed(ctx.sampleRate * 2 ** (calib / 1200), freq(k, pick.n), span);
  const y = f32(W.zoom_ptr(), 241).slice(), at = i => span * (2 * i / 240 - 1), peaks = [];
  for (let i = 1; i < 240; i++) if (y[i] >= y[i - 1] && y[i] > y[i + 1] && y[i] > -14) peaks.push({ c: at(i), y: y[i] });
  uni = { key: k, n: pick.n, y, peaks: peaks.sort((a, b) => b.y - a.y).slice(0, 3).sort((a, b) => a.c - b.c), hz: freq(k, pick.n) };
}
function keep(k, cents, b) {
  const abs = cents + target[k] + shift();
  if (activity === 'measure') { if (!(b > 0)) return; piano.measuredB[k] = Math.min(b, .99); piano.before[k] = abs; }
  else { piano.latest[k] = abs; if (piano.before[k] === null && !raise) piano.before[k] = abs; }
  just = k; recompute(); touched();
}
let sBase = 0, sRate = 0, sTime = performance.now();
const phase = t => { const p = sBase + sRate * (t - sTime) / 1000; return p - Math.floor(p); };
function spin(rate) { const t = performance.now(); sBase = phase(t); sTime = t; sRate = rate; }

// ---- microphone and tone
let ctx, stream, node, oscs = [], bus, wake;
async function listen() {
  const msg = $('msg'); msg.textContent = '';
  try {
    if (!W) await loadCore();
    recompute();
  } catch { msg.textContent = 'The tuning engine could not load. Check your connection and reload the page.'; return; }
  if (!navigator.mediaDevices?.getUserMedia) { msg.textContent = 'This browser gives the page no microphone. Open it in Safari or Chrome.'; return; }
  try {
    ctx ||= new (window.AudioContext || window.webkitAudioContext)({ latencyHint: 'interactive' });
    ctx.resume();
    stream?.getTracks().forEach(t => t.stop());
    stream = await navigator.mediaDevices.getUserMedia({ audio: { echoCancellation: false, noiseSuppression: false, autoGainControl: false, channelCount: 1 } });
    await ctx.resume();
    const src = ctx.createMediaStreamSource(stream), mute = ctx.createGain(); mute.gain.value = 0;
    node?.disconnect();
    try { await ctx.audioWorklet.addModule('mic.js'); node = new AudioWorkletNode(ctx, 'mic'); node.port.onmessage = e => feed(e.data); }
    catch { node = ctx.createScriptProcessor(2048, 1, 1); node.onaudioprocess = e => feed(e.inputBuffer.getChannelData(0)); }
    src.connect(node); node.connect(mute); mute.connect(ctx.destination);
    stream.getTracks()[0].onended = () => pause('The microphone stopped. Tap to start again.');
    $('start').hidden = true; keepAwake();
  } catch (e) {
    msg.textContent = e.name === 'NotFoundError' ? 'No microphone was found.' :
      e.name === 'NotAllowedError' ? 'The microphone is blocked here. Allow it when asked and tap Start again. If iPhone does not ask, check Settings, Apps, Safari, Microphone.' : 'The microphone could not start: ' + e.message;
  }
}
function pause(text) { $('msg').textContent = text || ''; $('start').hidden = false; stopTone(); }
async function keepAwake() { try { wake = await navigator.wakeLock?.request('screen'); } catch {} }
document.addEventListener('visibilitychange', () => {
  if (document.hidden) { stopTone(); keepLocal(); return; }
  if (!stream) return;
  keepAwake();
  if (stream.getTracks()[0].readyState === 'ended') pause('The microphone stopped. Tap to start again.'); else ctx?.resume().catch(() => {});
});
function playTone() {
  if (!W) return;
  ctx ||= new (window.AudioContext || window.webkitAudioContext)(); ctx.resume();
  stopOsc(); bus = ctx.createGain(); bus.gain.setValueAtTime(0, ctx.currentTime); bus.gain.linearRampToValueAtTime(.4, ctx.currentTime + .03); bus.connect(ctx.destination);
  const f = Array.from({ length: parts }, (_, i) => freq(key, i + 1)).filter(v => v < 16000), sum = f.reduce((s, _, i) => s + 1 / (i + 1), 0);
  oscs = f.map((v, i) => { const o = ctx.createOscillator(), g = ctx.createGain(); o.frequency.value = v; g.gain.value = 1 / (i + 1) / sum; o.connect(g).connect(bus); o.start(); return o; });
  tonePlaying = true; paintButtons();
}
function stopOsc() { if (bus) { const b = bus, t = ctx.currentTime; b.gain.cancelScheduledValues(t); b.gain.setTargetAtTime(0, t, .01); oscs.forEach(o => o.stop(t + .1)); bus = null; oscs = []; } }
function stopTone() { stopOsc(); if (tonePlaying) { tonePlaying = false; ring.fill(0); W?.reset(); paintButtons(); } }

// ---- drawing
function fit(c) {
  const d = Math.min(devicePixelRatio || 1, 3), w = c.clientWidth, h = c.clientHeight, g = c.getContext('2d');
  if (c.width !== Math.round(w * d) || c.height !== Math.round(h * d)) { c.width = Math.round(w * d); c.height = Math.round(h * d); }
  g.setTransform(d, 0, 0, d, 0, 0); g.clearRect(0, 0, w, h); g.font = '12px -apple-system,system-ui,sans-serif'; return [g, w, h];
}
const alive = () => reading && reading.key === key && performance.now() - reading.t < 1500;
// The dial: a needle on a scale that is widest around zero, over stripes that run
// clockwise when sharp, anticlockwise when flat, and stand still in tune.
const SWEEP = 78 * Math.PI / 180, angle = c => clamp(Math.asinh(c / 4) / Math.asinh(25), -1.03, 1.03) * SWEEP;
let needle = 0, needleT = 0, dial = store.get('dial', 'both');
function drawStrobe(t) {
  const [g, w, h] = fit($('strobe')), on = alive(), col = on ? colour(reading.cents) : C.line, p = phase(t);
  const R = Math.min(h - 30, (w / 2 - 34) / Math.sin(SWEEP)), dt = Math.min(100, t - needleT); needleT = t;
  if (on) needle += (angle(reading.cents) - needle) * (1 - Math.exp(-dt / 90));   // glides, without lagging behind the pin
  g.save(); g.translate(w / 2, h - 8);
  const arc = (r0, r1, a, b, c) => { g.beginPath(); g.arc(0, 0, r1, a - Math.PI / 2, b - Math.PI / 2); g.arc(0, 0, r0, b - Math.PI / 2, a - Math.PI / 2, true); g.fillStyle = c; g.fill(); };
  if (dial !== 'needle') for (const [r0, r1, n, o] of [[.7, .88, 6, 1], [.5, .66, 12, .55]]) {
    const s = 2 * SWEEP / n; g.globalAlpha = o;
    for (let i = -1; i <= n; i++) { const a = Math.max(-SWEEP, -SWEEP + (i + p) * s), b = Math.min(SWEEP, -SWEEP + (i + p + .5) * s); if (b > a) arc(R * r0, R * r1, a, b, col); }
  }
  g.globalAlpha = 1;
  arc(R - 3, R + 1, -SWEEP, SWEEP, C.line); arc(R - 5, R + 3, angle(-1), angle(1), C.good);
  g.textAlign = 'center'; g.textBaseline = 'middle'; g.fillStyle = C.mute;
  for (const v of [-100, -50, -20, -10, -5, -2, 0, 2, 5, 10, 20, 50, 100]) {
    const a = angle(v); arc(R - 9, R + 1, a - .006, a + .006, C.mute); g.fillStyle = v ? C.mute : C.ink;
    g.fillText(v < 0 ? '−' + -v : v ? '+' + v : '0', Math.sin(a) * (R + 14), -Math.cos(a) * (R + 13));
  }
  if (dial === 'stripes') { g.restore(); return; }
  g.rotate(needle); g.globalAlpha = on ? 1 : .45; g.fillStyle = C.sel;
  g.beginPath(); g.moveTo(0, -R + 6); g.lineTo(5, -6); g.lineTo(-5, -6); g.closePath(); g.shadowColor = C.bg; g.shadowBlur = 6; g.fill();
  g.shadowBlur = 0; g.beginPath(); g.arc(0, 0, 9, 0, 7); g.fill(); g.restore();
}
// Intervals: semitones, then the partial pairs that can beat (lower key's partial : upper key's partial).
const IVL = { Fourths: [5, [[4, 3], [8, 6]]], Fifths: [7, [[3, 2], [6, 4]]], Octaves: [12, [[2, 1], [4, 2], [6, 3], [8, 4], [10, 5]]], Twelfths: [19, [[3, 1], [6, 2]]], 'Double octaves': [24, [[4, 1], [8, 2]]], Nineteenths: [31, [[6, 1]]], 'Triple octaves': [36, [[8, 1]]] };
let ivl = 'Octaves'; const label = k => NAMES[k % 12] + octave(k), gap = (k, d, a, b) => 1200 * Math.log2(freq(k + d, b) / freq(k, a));
function IRANGE(d) { let lo = -4, hi = 4; for (const [a, b] of IVL[ivl][1]) for (let k = 0; k + d < N && freq(k, a) <= 6000; k++) { const v = gap(k, d, a, b); lo = Math.min(lo, v - 2); hi = Math.max(hi, v + 3); } return [Math.max(lo, -60), Math.min(hi, 60)]; }
function plot(lo, hi) {
  const [g, w, h] = fit($('graph')), x = k => (k + .5) * w / N, y = v => h * (1 - clamp((v - lo) / (hi - lo), -.1, 1.1));
  return { g, w, h, x, y,
    grid(v, s) { g.fillStyle = C.line; g.fillRect(0, y(v), w, .75); g.fillStyle = C.mute; g.textAlign = 'left'; g.fillText(s, 5, y(v) - 4); },
    dot(X, Y, r, c, open) { g.beginPath(); g.arc(X, Y, r, 0, 7); if (open) { g.strokeStyle = c; g.lineWidth = 1; g.stroke(); } else { g.fillStyle = c; g.fill(); } },
    line(pts, c, lw = 1.5) { g.beginPath(); pts.forEach(([X, Y], i) => i ? g.lineTo(X, Y) : g.moveTo(X, Y)); g.strokeStyle = c; g.lineWidth = lw; g.stroke(); },
    sel() { g.fillStyle = C.sel; g.globalAlpha = .3; g.fillRect(x(key) - 1.5, 0, 3, h); g.globalAlpha = 1; },
    tags(a) { g.textAlign = 'right'; let X = w - 8; for (const [s, c] of a.reverse()) { g.fillStyle = c; g.fillText(s, X, 16); X -= g.measureText(s).width + 12; } g.textAlign = 'left'; } };
}
const DRAW = {
  curve() {
    const s = shift(), b = piano.before.map(v => v === null ? null : v - s), l = piano.latest.map(v => v === null ? null : v - s), all = [...target, ...b.filter(v => v !== null), ...l.filter(v => v !== null)];
    const lo = Math.min(-30, Math.min(...all) - 5), hi = Math.max(40, Math.max(...all) + 14), p = plot(lo, hi), st = hi - lo > 160 ? 50 : 20;
    for (let v = Math.ceil(lo / st) * st; v < hi; v += st) p.grid(v, v ? signed(v, 0) + '¢' : '0¢');
    p.sel(); p.line([...target].map((v, k) => [p.x(k), p.y(v)]), C.ink);
    b.forEach((v, k) => v !== null && p.dot(p.x(k), p.y(v), 2, C.mute, true)); l.forEach((v, k) => v !== null && p.dot(p.x(k), p.y(v), 2.4, colour(v - target[k], 1.5)));
    p.tags([['Target', C.ink], ['Before', C.mute], ['Now', C.good]]);
  },
  pitch() {
    const far = Math.max(0, ...history.map(h => Math.abs(h.c))), s = far < 4 ? 5 : far < 18 ? 20 : Math.max(60, far * 1.1), p = plot(-s, s), t = performance.now();
    p.g.fillStyle = C.good; p.g.globalAlpha = .15; p.g.fillRect(0, p.y(1), p.w, p.y(-1) - p.y(1)); p.g.globalAlpha = 1;
    for (const f of [-.8, -.4, 0, .4, .8]) p.grid(f * s, f ? signed(f * s, 0) + '¢' : '0¢');
    for (const h of history) p.dot(p.w * (1 - (t - h.t) / 12000), p.y(h.c), 2.6, colour(h.c));
  },
  spectrum() {
    const p = plot(-80, 14), X = f => p.w * Math.log(f / 25) / Math.log(480); for (const v of [-60, -40, -20, 0]) p.grid(v, v + ' dB');
    p.g.textAlign = 'center'; p.g.fillStyle = C.mute; for (const f of [100, 200, 500, 1000, 2000, 5000]) p.g.fillText(f < 1000 ? f : f / 1000 + 'k', X(f), p.h - 6);
    if (!W) return; const b = f32(W.bands_ptr(), 240); p.line([...b].map((v, i) => [p.w * i / 239, p.y(v)]), C.ink, 1);
    let last = -99;
    if (alive()) for (const q of reading.list) { const c = q.n === reading.partial ? C.sel : C.good; p.g.fillStyle = c; p.g.globalAlpha = .4; p.g.fillRect(X(q.f) - .75, 16, 1.5, p.h - 34); p.g.globalAlpha = 1; p.g.textAlign = 'center'; if (X(q.f) - last > 15) { p.g.fillText(q.n, X(q.f), 13); last = X(q.f); } }
  },
  unison() {
    const p = plot(-42, 9), X = c => p.w * (c / span + 1) / 2, st = span > 60 ? 40 : span > 30 ? 20 : span > 15 ? 10 : 5;
    p.g.fillStyle = C.good; p.g.globalAlpha = .18; p.g.fillRect(X(-1), 0, X(1) - X(-1), p.h); p.g.globalAlpha = 1; p.g.textAlign = 'center';
    for (let c = -Math.floor(span / st) * st; c <= span; c += st) { p.g.fillStyle = C.line; p.g.fillRect(X(c), 0, c ? .75 : 1.5, p.h - 20); p.g.fillStyle = C.mute; if (Math.abs(c) < span) p.g.fillText(c ? signed(c, 0) : '0', X(c), p.h - 6); }
    if (!uni || uni.key !== key) { p.g.fillStyle = C.mute; p.g.fillText('Play a key. Each string shows as its own peak.', p.w / 2, p.h / 2); return; }
    p.line([...uni.y].map((v, i) => [p.w * i / 240, p.y(v)]), C.ink);
    for (const q of uni.peaks) { p.g.fillStyle = colour(q.c); p.g.fillText(signed(q.c), clamp(X(q.c), 20, p.w - 20), Math.max(14, p.y(q.y) - 6)); }
    p.g.textAlign = 'left'; p.g.fillStyle = C.mute; p.g.fillText('Partial ' + uni.n, 6, 16);
  },
  intervals() {
    const [d, pairs] = IVL[ivl], p = plot(...IRANGE(d)), [lo, hi] = IRANGE(d), st = hi - lo > 24 ? 10 : hi - lo > 12 ? 5 : 2;
    for (let v = Math.ceil(lo / st) * st; v < hi; v += st) p.grid(v, v ? signed(v, 0) + '¢' : '0, no beats');
    p.sel(); const tags = [];
    pairs.forEach(([a, b], i) => { const c = [C.ink, C.sel, C.flat, C.good, C.sharp][i], pts = []; for (let k = 0; k + d < N; k++) { if (freq(k, a) > 6000) break; pts.push([p.x(k), p.y(gap(k, d, a, b))]); } p.line(pts, c); tags.push([a + ':' + b, c]); });
    p.tags(tags);
    if (key + d < N) { const [a, b] = pairs[0], hz = freq(key + d, b) - freq(key, a); p.g.fillStyle = C.ink; p.g.textAlign = 'left'; p.g.fillText(`${label(key)} to ${label(key + d)}: ${Math.abs(hz).toFixed(1)} beats/s at ${a}:${b}`, 6, p.h - 7); }
  },
  strings() {
    const p = plot(-4.6, -1.0); for (const v of [-4, -3, -2]) p.grid(v, String(10 ** v)); p.sel();
    if (W) p.line([...B].map((v, k) => [p.x(k), p.y(Math.log10(v))]), C.ink);
    piano.measuredB.forEach((v, k) => v > 0 && p.dot(p.x(k), p.y(Math.log10(v)), 2.4, C.good)); p.tags([['Used for the curve', C.ink], ['Measured stiffness', C.good]]);
  }
};
function drawKeys() {
  const [g, w, full] = fit($('keys')), s = w / N, top = 18, h = full - top;
  if (alive()) for (const q of reading.list) if (q.n <= 10) {      // strength of each partial, at its own pitch
    const X = (key + 12 * Math.log2(q.n) + .5) * s, v = clamp(1 + 20 * Math.log10(q.a) / 50, .06, 1) * (top - 2);
    if (X < w) { g.fillStyle = q.n === reading.partial ? C.sel : C.flat; g.fillRect(X - 2, top - 1 - v, 4, v); }
  }
  g.translate(0, top);
  for (let k = 0; k < N; k++) { if (isBlack(k)) { g.fillStyle = C.ink; g.fillRect(k * s, h * .62, s, h); } const b = isBlack(k), done = activity === 'measure' ? piano.before[k] !== null : piano.latest[k] !== null;
    g.fillStyle = k === key ? C.sel : done ? (b ? '#3f8a62' : C.good) : b ? '#0d0406' : C.ink; g.fillRect(k * s, 0, s - .6, b ? h * .62 : h); }
}
function paintText() {
  $('name').innerHTML = NAMES[key % 12] + '<small>' + octave(key) + '</small>';
  const live = reading && reading.key === key, c = $('cents');
  c.textContent = live ? signed(reading.cents) + '¢' : '–'; c.style.color = live ? colour(reading.cents) : C.mute;
  const extra = raise && activity === 'tune' && over[key] >= .1 ? ', aiming ' + over[key].toFixed(0) + '¢ sharp' : '';
  $('detail').textContent = tonePlaying ? 'Playing the target' : !live ? (W ? 'Target ' + freq(key).toFixed(2) + ' Hz' : '') :
    activity === 'measure' && just === key ? 'Measured. Next key.' : reading.freq.toFixed(2) + ' Hz, ' + (extra ? extra.slice(2) : Math.abs(reading.beat).toFixed(1) + ' beats/s');
  const n = activity === 'measure' ? piano.before.filter(v => v !== null).length : piano.latest.filter(v => v !== null).length;
  $('progress').textContent = (raise && activity === 'tune' ? 'Pitch raise, ' : '') + n + ' of 88';
  const k = $('keys'); k.setAttribute('aria-valuenow', key + 1); k.setAttribute('aria-valuetext', NAMES[key % 12] + octave(key));
}
function frame(t) {
  if (view === 'tune' && !document.hidden) { drawStrobe(t); if (stale || graph === 'pitch') { stale = false; DRAW[graph](); drawKeys(); paintText(); } }
  requestAnimationFrame(frame);
}

// ---- controls
function press(id, v) { for (const b of $(id).children) b.setAttribute('aria-pressed', b.dataset.v === v); }
function paintButtons() { press('activity', activity); press('mode', mode); press('gsel', graph); $('ivl').hidden = graph !== 'intervals'; $('span').hidden = graph !== 'unison'; const t = $('tone'); t.textContent = tonePlaying ? 'Stop' : 'Tone'; t.setAttribute('aria-pressed', tonePlaying); stale = true; }
function select(k) { k = clamp(k, 0, N - 1); if (k === key) return; key = k; history = []; just = -1; stale = true; if (tonePlaying) playTone(); }
const seg = (id, f) => $(id).addEventListener('click', e => { const v = e.target.dataset.v; if (v) { f(v); paintButtons(); } });
seg('activity', v => { activity = v; just = -1; recompute(); }); seg('mode', v => { mode = v; W?.reset(); }); seg('gsel', v => graph = v);
$('prev').onclick = () => select(key - 1); $('next').onclick = () => select(key + 1); $('tone').onclick = () => tonePlaying ? stopTone() : playTone();
$('keys').onkeydown = e => { const d = { ArrowLeft: -1, ArrowDown: -1, ArrowRight: 1, ArrowUp: 1 }[e.key]; if (d) { e.preventDefault(); select(key + d); } };
for (const id of ['keys', 'graph']) { const c = $(id), go = e => { if (e.buttons && (id === 'keys' || graph === 'curve' || graph === 'strings' || graph === 'intervals')) select(Math.floor(e.offsetX / c.clientWidth * N)); }; c.onpointerdown = go; c.onpointermove = go; }
$('go').onclick = listen; $('skip').onclick = () => { $('start').hidden = true; };
document.querySelector('nav').onclick = e => { const v = e.target.dataset.v; if (!v) return; if (v === 'tune' && !stream) $('start').hidden = false; show(v); };
function show(v) { view = v; for (const id of ['tune', 'setup', 'history', 'pianos']) $(id).hidden = id !== v; for (const b of document.querySelectorAll('nav button')) b.dataset.v === v ? b.setAttribute('aria-current', 'page') : b.removeAttribute('aria-current'); if (v !== 'setup' && calTone) { calTone = 0; $('calout').textContent = ''; } if (v !== 'tune') fill(); stale = true; }
function ask(text, yes, f) { $('dtext').textContent = text; $('dyes').textContent = yes; $('dyes').onclick = () => { $('dlg').close(); f(); }; $('dno').onclick = () => $('dlg').close(); $('dlg').showModal(); }

const changed = () => { recompute(); touched(); fill(); };
$('a4').onchange = e => { const v = Math.round(+e.target.value * 100) / 100; if (v >= 400 && v <= 480) piano.a4 = v; changed(); };
$('a4s').onclick = e => { if (e.target.tagName === 'BUTTON') { piano.a4 = +e.target.textContent; changed(); } };
$('temp').innerHTML = Object.entries(TEMPS).map(([k, v]) => `<option value="${k}">${v[0]}</option>`).join('') + '<option value="custom">Custom</option>';
$('root').innerHTML = Array.from({ length: 12 }, (_, i) => `<option value="${i}">${NAMES[(i + 3) % 12]}</option>`).join('');
$('root').onchange = e => { piano.root = +e.target.value; changed(); };
$('wound').innerHTML = Array.from({ length: 31 }, (_, i) => `<option value="${i + 14}">${label(i + 14)}</option>`).join('');
$('wound').onchange = e => { piano.wound = +e.target.value; changed(); };
$('dial').value = dial; $('dial').onchange = e => { dial = e.target.value; store.set('dial', dial); };
$('ivl').innerHTML = Object.keys(IVL).map(n => `<option>${n}</option>`).join(''); $('ivl').value = ivl; $('ivl').onchange = e => { ivl = e.target.value; stale = true; };
$('span').innerHTML = SPANS.map(v => `<option value="${v}">±${v}¢</option>`).join(''); $('span').value = span; $('span').onchange = e => { span = +e.target.value; uni = null; store.set('span', span); stale = true; };
$('temp').onchange = e => { piano.temperament = e.target.value; changed(); };
$('custom').innerHTML = Array.from({ length: 12 }, (_, i) => `<label class="f">${NAMES[(i + 3) % 12]}, cents<input type="number" id="cu${i}" data-i="${i}" step="0.5" min="-50" max="50"></label>`).join('');
$('custom').onchange = e => { piano.custom[+e.target.dataset.i] = clamp(+e.target.value || 0, -50, 50); changed(); };
$('style').onchange = e => { const s = STYLES.find(s => s.name === e.target.value); if (s) { piano.style = { ...s }; changed(); } };
const slide = k => { const e = k.startsWith('e'), n = SLABEL[SKEYS.indexOf(k)]; return `<div class="sl"><span>${n}<b id="v-${k}"></b></span><input type="range" id="s-${k}" data-k="${k}" min="${e ? -10 : 0}" max="${e ? 20 : 1}" step="${e ? .5 : .05}" aria-label="${n}"></div>`; };
$('sliders').innerHTML = SHOWN.map(slide).join('');
$('sliders').oninput = e => { piano.style = { ...piano.style, [e.target.dataset.k]: +e.target.value, name: 'Custom' }; changed(); };
$('raise').onchange = e => { raise = e.target.checked; recompute(); fill(); };
$('strength').oninput = e => { strength = +e.target.value; recompute(); fill(); }; $('cap').oninput = e => { cap = +e.target.value; recompute(); fill(); }; $('parts').oninput = e => { parts = +e.target.value; if (tonePlaying) playTone(); fill(); };
$('calgo').onclick = () => { const v = +$('calhz').value; if (!stream) { $('calout').textContent = 'Start listening on the Tune tab first.'; return; } if (v >= 100 && v <= 5000) { stopTone(); calTone = v; $('calout').textContent = 'Listening for the tone…'; } else $('calout').textContent = 'Use a tone between 100 and 5000 Hz.'; };
$('caluse').onclick = () => { calib = -calRead; calTone = 0; store.set('calibration', calib); $('caluse').disabled = true; $('calout').textContent = 'Correction set to ' + signed(calib, 2) + '¢.'; };
$('calreset').onclick = () => { calib = 0; calTone = 0; store.set('calibration', 0); $('caluse').disabled = true; $('calout').textContent = 'No correction.'; };
$('visit').onclick = () => ask('Save this visit to History and start a new one?', 'Start new visit', () => { archive(); piano.before.fill(null); piano.latest.fill(null); just = -1; W?.reset(); changed(); });
$('clear').onclick = () => ask('Clear every measurement of this piano?', 'Clear', () => { piano.measuredB.fill(0); piano.before.fill(null); piano.latest.fill(null); activity = 'measure'; just = -1; W?.reset(); paintButtons(); changed(); });

// Compare the piano's present pitch with the curve and suggest a concert pitch.
const mid = a => { const b = [...a].sort((x, y) => x - y), n = b.length; return n ? (b[n >> 1] + b[(n - 1) >> 1]) / 2 : 0; };
function pitchAdvice() {
  const d = piano.before.map((v, k) => v === null || k < 12 || k > 75 ? null : v - curve[k]).filter(v => v !== null), box = $('advice');
  if (d.length < 6 || !W) { box.textContent = 'Measure at least six keys across the middle of the piano to get a concert pitch suggestion.'; $('advbtn').replaceChildren(); return; }
  const m = mid(d), own = 440 * 2 ** (m / 1200), off = m - shift(), LIMIT = 10, near = 440 * 2 ** ((off < 0 ? m + LIMIT : m - LIMIT) / 1200);
  box.textContent = `This piano sits around A = ${own.toFixed(1)} Hz, ${Math.abs(off).toFixed(0)}¢ ${off < 0 ? 'below' : 'above'} your target. ` +
    (Math.abs(off) <= LIMIT ? 'You can tune straight to the target.' : off < 0 ? 'That is too flat for one pass: do a pitch raise first, or tune to a lower pitch.' : 'That is a large drop, so expect to tune twice.');
  const b = (t, v) => { const e = document.createElement('button'); e.textContent = t + ' ' + v.toFixed(1); e.onclick = () => { piano.a4 = Math.round(v * 10) / 10; changed(); }; return e; };
  $('advbtn').replaceChildren(...(own >= 400 && own <= 480 ? [b('Move strings least:', own), ...(Math.abs(off) > LIMIT ? [b('Closest without a raise:', near)] : [])] : []));
}
function drawTriads() {       // how far each key's major third and fifth are from pure
  const o = offsets(piano), row = i => { const t = 400 + o[(i + 4) % 12] - o[i] - 386.314, f = 700 + o[(i + 7) % 12] - o[i] - 701.955;
    return `<div class="tri"><b>${NAMES[(i + 3) % 12]}</b><i style="--v:${clamp(Math.abs(t) / 42 * 100, 1, 100)}%;--c:${Math.abs(t) < 9 ? C.good : Math.abs(t) < 18 ? C.sel : C.sharp}"></i><span>${signed(t)}</span><span>${signed(f)}</span></div>`; };
  $('triads').innerHTML = '<div class="tri"><b></b><small>Major third, cents from pure</small><small></small><small>Fifth</small></div>' + [0, 7, 2, 9, 4, 11, 6, 1, 8, 3, 10, 5].map(row).join('');
}

// ---- history: visits, a report on the current tuning, and the journal
const r1 = a => a.map(v => v === null ? null : Math.round(v * 10) / 10), when = t => new Date(t).toLocaleDateString(undefined, { day: 'numeric', month: 'short', year: 'numeric' });
function archive() {
  if (![...piano.before, ...piano.latest].some(v => v !== null)) return;
  piano.sessions.push({ at: now(), a4: piano.a4, temperament: piano.temperament, style: piano.style.name, before: r1(piano.before), latest: r1(piano.latest), curve: r1([...curve].map(v => v + shift())) });
  piano.sessions = piano.sessions.slice(-40);
}
const PARTS = [['Bass', 0, 27], ['Middle', 28, 51], ['Treble', 52, 87]];
function report() {
  const goal = [...curve].map(v => v + shift());
  $('report').innerHTML = PARTS.map(([n, a, b]) => { const d = []; for (let k = a; k <= b; k++) if (piano.latest[k] !== null) d.push(Math.abs(piano.latest[k] - goal[k]));
    return `<div class="rep"><b>${n}</b><span>${d.length ? `${d.filter(v => v <= (n === 'Middle' ? 1 : 2)).length} of ${d.length} keys in tune, typically ${mid(d).toFixed(1)}¢ off` : 'Not tuned yet'}</span></div>`; }).join('');
}
function drift(from, to) { return PARTS.map(([n, a, b]) => { const d = []; for (let k = a; k <= b; k++) if (from[k] !== null && to[k] !== null) d.push(to[k] - from[k]); return d.length >= 3 ? `${n.toLowerCase()} ${signed(mid(d))}¢` : ''; }).filter(Boolean).join(', '); }
let shown = -1;
function drawHistory() {
  report();
  const S = piano.sessions, last = S[S.length - 1], text = last ? drift(last.latest.map((v, k) => v ?? last.before[k]), piano.before) : '';
  $('drift').textContent = !last ? 'Finish a tuning, then choose "Start a new tuning visit" in Setup to save it here. Next time you can see how well the piano held.' : text ? `Since ${when(last.at)}: ${text}.` : `Last visit ${when(last.at)}. Measure or tune a few keys to see how much has moved since.`;
  if (shown >= S.length) shown = -1;
  $('visits').replaceChildren(...S.map((v, i) => { const b = document.createElement('button'), m = document.createElement('small'); b.className = 'visit'; b.setAttribute('aria-expanded', i === shown); b.textContent = when(v.at);
    m.textContent = `A = ${v.a4} Hz, ${(TEMPS[v.temperament] || ['Custom'])[0]}, ${v.latest.filter(x => x !== null).length} keys tuned`; b.append(m); b.onclick = () => { shown = shown === i ? -1 : i; drawHistory(); }; return b; }).reverse());
  const c = $('vgraph'); c.hidden = shown < 0; if (shown >= 0) drawVisit(c, S[shown]);
  $('journal').replaceChildren(...piano.journal.map((e, i) => { const d = document.createElement('div'), t = document.createElement('p'), s = document.createElement('small'), x = document.createElement('button'); d.className = 'entry'; t.textContent = e.text; s.textContent = when(e.at); x.textContent = 'Delete';
    x.onclick = () => ask('Delete this note?', 'Delete', () => { piano.journal.splice(i, 1); touched(); drawHistory(); }); d.append(s, t, x); return d; }).reverse());
}
function drawVisit(c, v) {
  const [g, w, h] = fit(c), goal = v.curve, dev = a => a.map((x, k) => x === null ? null : x - goal[k]), b = dev(v.before), l = dev(v.latest), m = Math.max(5, ...[...b, ...l].filter(x => x !== null).map(Math.abs)) * 1.15, y = x => h / 2 - x / m * (h / 2 - 8);
  g.fillStyle = C.line; g.fillRect(0, h / 2, w, 1); g.fillStyle = C.mute; g.fillText('+' + m.toFixed(0) + '¢', 5, 14); g.fillText('−' + m.toFixed(0) + '¢', 5, h - 5);
  for (let k = 0; k < N; k++) { const X = (k + .5) * w / N; if (b[k] !== null) { g.beginPath(); g.arc(X, y(b[k]), 2, 0, 7); g.strokeStyle = C.mute; g.stroke(); } if (l[k] !== null) { g.beginPath(); g.arc(X, y(l[k]), 2.4, 0, 7); g.fillStyle = colour(l[k], 1.5); g.fill(); } }
  g.textAlign = 'right'; g.fillStyle = C.good; g.fillText('After', w - 6, 14); g.fillStyle = C.mute; g.fillText('Before', w - 42, 14); g.textAlign = 'left';
}
$('addnote').onclick = () => { const t = $('jtext').value.trim(); if (!t) return; piano.journal.push({ at: now(), text: t.slice(0, 2000) }); $('jtext').value = ''; touched(); drawHistory(); };

function fill() {
  if (document.activeElement !== $('a4')) $('a4').value = piano.a4;
  $('temp').value = piano.temperament; $('root').value = piano.root; $('rootrow').hidden = ['custom', 'equal'].includes(piano.temperament); $('wound').value = piano.wound; pitchAdvice(); drawTriads(); $('custom').hidden = piano.temperament !== 'custom'; piano.custom.forEach((v, i) => $('cu' + i).value = v);
  $('style').innerHTML = [...STYLES.map(s => s.name), ...(piano.style.name === 'Custom' ? ['Custom'] : [])].map(n => `<option>${n}</option>`).join(''); $('style').value = piano.style.name;
  for (const k of SKEYS) { $('s-' + k).value = piano.style[k]; $('v-' + k).textContent = piano.style[k].toFixed(k.startsWith('e') ? 1 : 2); }
  $('raise').checked = raise; $('raiseopts').hidden = !raise; $('strength').value = strength; $('stv').textContent = Math.round(strength * 100) + '%'; $('cap').value = cap; $('capv').textContent = cap + '¢ sharp'; $('parts').value = parts; $('partv').textContent = parts;
  for (const [id, k] of [['pname', 'name'], ['pnotes', 'notes'], ['pmaker', 'maker'], ['pmodel', 'model'], ['pserial', 'serial'], ['pplace', 'place']]) if (document.activeElement !== $(id)) $(id).value = piano[k];
  $('pstat').textContent = `${piano.measuredB.filter(v => v > 0).length} of 88 strings measured, ${piano.latest.filter(v => v !== null).length} of 88 keys tuned.`;
  if (view === 'pianos') drawList(); if (view === 'history') drawHistory();
}
function drawList() {
  const find = $('find').value.trim().toLowerCase(), all = Object.values(lib); $('find').hidden = all.length < 4;
  $('list').replaceChildren(...all.filter(p => !find || [p.name, p.maker, p.model, p.serial, p.place, p.notes].join(' ').toLowerCase().includes(find)).sort((a, b) => a.modified < b.modified ? 1 : -1).map(p => {
    const d = document.createElement('div'), o = document.createElement('button'), s = document.createElement('small'), c = document.createElement('button'), x = document.createElement('button');
    d.className = 'piano'; o.className = 'open'; o.textContent = p.name || 'Untitled'; s.textContent = (p.id === piano.id ? 'Open now, ' : '') + [p.maker, p.model, p.place].filter(Boolean).map(t => t + ', ').join('') + new Date(p.modified).toLocaleDateString(); o.append(s);
    c.textContent = 'Copy'; x.textContent = 'Delete'; o.onclick = () => open(p);
    c.onclick = () => { const q = { ...clone(p), id: uuid(), name: p.name + ' copy', modified: now() }; lib[q.id] = q; dirty.add(q.id); keepLocal(); drawList(); push(); };
    x.onclick = () => ask('Delete ' + (p.name || 'this piano') + '?', 'Delete', () => { delete lib[p.id]; dirty.add(p.id); if (p.id === piano.id) open(Object.values(lib)[0] || fresh()); keepLocal(); drawList(); push(); });
    d.append(o, c, x); return d;
  }));
}
function open(p) { piano = p; raise = false; opened(); keepLocal(); }
function opened() { activity = piano.measuredB.filter(v => v > 0).length >= 8 ? 'tune' : 'measure'; reading = null; history = []; just = -1; W?.reset(); recompute(); paintButtons(); fill(); }
$('pname').oninput = e => { piano.name = e.target.value; touched(); drawList(); }; $('pnotes').oninput = e => { piano.notes = e.target.value; touched(); };
for (const [id, k] of [['pmaker', 'maker'], ['pmodel', 'model'], ['pserial', 'serial'], ['pplace', 'place']]) $(id).oninput = e => { piano[k] = e.target.value; touched(); };
$('find').oninput = () => drawList();
$('new').onclick = () => { open(fresh('Piano ' + (Object.keys(lib).length + 1))); touched(); fill(); $('pname').focus(); $('pname').select(); };
$('export').onclick = async () => {
  const text = JSON.stringify(piano, null, 2), name = (piano.name.replace(/[^\w -]/g, '').trim() || 'piano') + '.json';
  try {
    const d = window.claude?.use && await claude.use('downloads');
    if (d) await d.save({ filename: name, data: text });
    else { const a = document.createElement('a'); a.href = URL.createObjectURL(new Blob([text], { type: 'application/json' })); a.download = name; a.click(); }
  } catch { $('saved').textContent = 'The export was not saved.'; }
};
$('import').onclick = () => $('file').click();
$('file').onchange = async e => { try { const p = upgrade(JSON.parse(await e.target.files[0].text())); if (!valid(p)) throw 0; if (lib[p.id]) { p.id = uuid(); p.name += ' (imported)'; } lib[p.id] = p; dirty.add(p.id); keepLocal(); drawList(); push(); $('saved').textContent = 'Imported.'; } catch { $('saved').textContent = 'That file is not a KeyTrue piano.'; } e.target.value = ''; };

opened(); show('tune'); requestAnimationFrame(frame); setInterval(analyse, 85);
new ResizeObserver(() => stale = true).observe($('app'));
loadCore().then(recompute).catch(() => {}); connect();
const inClaude = !!window.claude || location.host.includes('claude');
$('ver').textContent = $('ver2').textContent = `Version ${VERSION}, ${RELEASED}`;
$('check').hidden = inClaude;
if (inClaude) $('upd').textContent = 'This page updates by itself.';
else if ('serviceWorker' in navigator) {
  const sw = navigator.serviceWorker, had = !!sw.controller, say = t => { $('upd').textContent = t; };
  let reg = null, done = false;
  const reload = () => { keepLocal(); location.reload(); };
  // A new copy has been stored: switch at once on the start screen, otherwise ask.
  sw.addEventListener('controllerchange', () => {
    if (!had || done) return; done = true; say('New version ready.');
    if (!stream && view === 'tune' && !$('start').hidden) reload(); else $('newver').hidden = false;
  });
  sw.register('sw.js', { updateViaCache: 'none' }).then(v => { reg = v; return sw.ready; }).then(() => { $('offline').textContent = 'Ready to use without internet.'; }).catch(() => {});
  $('reload').onclick = $('later').onclick = e => { $('newver').hidden = true; if (e.target.id === 'reload') reload(); };
  document.addEventListener('visibilitychange', () => { if (!document.hidden) reg?.update().catch(() => {}); });
  $('check').onclick = async () => {
    say('Checking…');
    try {
      const latest = +(await (await fetch('sw.js?t=' + Date.now(), { cache: 'no-store' })).text()).match(/keytrue-(\d+)/)[1];
      if (latest <= VERSION) return say('You have the latest version.');
      say(`Version ${latest} found. Downloading…`); await reg?.update();
      setTimeout(() => { if (!done) say(`Version ${latest} is ready. Close the app fully and open it again.`); }, 20000);
    } catch { say('Could not check. You need to be online.'); }
  };
}
navigator.storage?.persist?.().catch(() => {});   // ask the browser not to clear saved pianos
window.__kt = () => ({ key, reading, activity, piano, target: [...target], B: [...B] });
}
