function eio(t) {
  return t < 0.5 ? 2 * t * t : -1 + (4 - 2 * t) * t;
}

// ── TYPEWRITER ──
const full = 'SAVE YOUR INTERESTING MOMENTS';
const el = document.getElementById('typed');
let ti = 0;

const audioCtx = new (window.AudioContext || window.webkitAudioContext)();
function playClick() {
  try {
    const buf = audioCtx.createBuffer(1, audioCtx.sampleRate * 0.06, audioCtx.sampleRate);
    const data = buf.getChannelData(0);
    for (let i = 0; i < data.length; i++) {
      const t = i / audioCtx.sampleRate;
      const env = Math.exp(-t * 80);
      data[i] = (Math.random() * 2 - 1) * env * 0.5;
    }
    const src = audioCtx.createBufferSource();
    const filter = audioCtx.createBiquadFilter();
    filter.type = 'bandpass';
    filter.frequency.value = 1200 + Math.random() * 800;
    filter.Q.value = 1.2;
    const gain = audioCtx.createGain();
    gain.gain.value = 0.4;
    src.buffer = buf;
    src.connect(filter);
    filter.connect(gain);
    gain.connect(audioCtx.destination);
    src.start();

    const buf2 = audioCtx.createBuffer(1, audioCtx.sampleRate * 0.04, audioCtx.sampleRate);
    const data2 = buf2.getChannelData(0);
    for (let i = 0; i < data2.length; i++) {
      const t = i / audioCtx.sampleRate;
      const env = Math.exp(-t * 120);
      data2[i] = (Math.random() * 2 - 1) * env * 0.3;
    }
    const src2 = audioCtx.createBufferSource();
    const filter2 = audioCtx.createBiquadFilter();
    filter2.type = 'lowpass';
    filter2.frequency.value = 300 + Math.random() * 200;
    const gain2 = audioCtx.createGain();
    gain2.gain.value = 0.25;
    src2.buffer = buf2;
    src2.connect(filter2);
    filter2.connect(gain2);
    gain2.connect(audioCtx.destination);
    src2.start();
  } catch (e) {}
}

function charDelay(ch) {
  if (ch === ' ') return 120 + Math.random() * 100;
  if (Math.random() < 0.08) return 180 + Math.random() * 200;
  if (Math.random() < 0.15) return 25 + Math.random() * 20;
  return 55 + Math.random() * 70;
}

function typeNext() {
  if (ti >= full.length) return;
  el.textContent = full.slice(0, ti + 1);
  playClick();
  const ch = full[ti];
  ti++;
  setTimeout(typeNext, charDelay(ch));
}
setTimeout(typeNext, 1400);

// ── RATING ──
const SCORES = [
  { score: 1, label: 'Fleeting' },
  { score: 2, label: 'Passing' },
  { score: 3, label: 'Notable' },
  { score: 4, label: 'Memorable' },
  { score: 5, label: 'Significant' },
  { score: 6, label: 'Legendary' },
  { score: 7, label: 'Timeless' },
];
const TICKS = 7;

function tickH(score) {
  return Array.from({ length: TICKS }, (_, i) => {
    if (i < score) {
      const norm = (i + 1) / TICKS;
      return 0.06 + Math.pow(norm, 1.8) * 0.88;
    }
    return 0.04;
  });
}

const rc = document.getElementById('ratingCanvas');
const rctx = rc.getContext('2d');
let csi = 0;
let nsi = 1;
let rtrans = 0;
let rpause = 0;
let barHeights = tickH(SCORES[0].score);

function drawRating() {
  const W = rc.parentElement.offsetWidth;
  const H = rc.parentElement.offsetHeight;
  if (rc.width !== W || rc.height !== H) {
    rc.width = W;
    rc.height = H;
  }
  rctx.clearRect(0, 0, W, H);

  const targetH = tickH(SCORES[nsi].score);
  barHeights = barHeights.map((h, i) => h + (targetH[i] - h) * eio(rtrans));

  const sv = SCORES[csi].score + (SCORES[nsi].score - SCORES[csi].score) * rtrans;
  const cx = W * 0.5;
  const by = H * 0.72;
  const mth = H * 0.38;
  const tw = W * 0.62;
  const sp = tw / (TICKS - 1);
  const sx = cx - tw / 2;

  rctx.fillStyle = 'rgba(100,100,110,0.5)';
  rctx.font = `${W * 0.022}px 'EB Garamond',serif`;
  rctx.textAlign = 'left';
  rctx.fillText('INTERESTING FOR', sx, H * 0.2);

  const sl = rtrans < 0.5 ? SCORES[csi] : SCORES[nsi];
  rctx.fillStyle = 'rgba(232,226,214,0.9)';
  rctx.font = `400 ${W * 0.028}px 'EB Garamond',serif`;
  rctx.textAlign = 'left';
  rctx.fillText(`${sl.score} — ${sl.label}`, sx, H * 0.31);

  barHeights.forEach((h, idx) => {
    const x = sx + idx * sp;
    const barH = Math.max(3, h * mth);
    const isActive = idx < sv;
    const brightness = isActive ? 0.5 + (idx / Math.max(sv - 1, 1)) * 0.45 : 0.1;
    rctx.beginPath();
    rctx.moveTo(x, by);
    rctx.lineTo(x, by - barH);
    rctx.strokeStyle = `rgba(232,226,214,${brightness})`;
    rctx.lineWidth = 3;
    rctx.lineCap = 'round';
    rctx.stroke();
  });
}
let ratingCycles = 0;
let ratingRunning = true;
function animRating() {
  if (!ratingRunning) {
    drawRating();
    requestAnimationFrame(animRating);
    return;
  }
  if (rpause > 0) rpause--;
  else {
    rtrans += 0.055;
    if (rtrans >= 1) {
      rtrans = 0;
      barHeights = tickH(SCORES[nsi].score);
      csi = nsi;
      nsi = (nsi + 1) % SCORES.length;
      rpause = 25;
      if (nsi === 0) ratingCycles++;
      if (ratingCycles >= 2) ratingRunning = false;
    }
  }
  drawRating();
  requestAnimationFrame(animRating);
}
animRating();

const ratingObserver = new IntersectionObserver(
  (entries) => {
    entries.forEach((entry) => {
      if (entry.isIntersecting && !ratingRunning) {
        ratingRunning = true;
        ratingCycles = 0;
        csi = 0;
        nsi = 1;
        rtrans = 0;
        rpause = 0;
        barHeights = tickH(SCORES[0].score);
      }
    });
  },
  { threshold: 0.5 },
);
ratingObserver.observe(document.getElementById('ratingCanvas'));

// ── RANKING ANIMATION — CONVEYOR BELT ──
const rkc = document.getElementById('rankingCanvas');
const rkctx = rkc.getContext('2d');

const RK_CW = 100;
const RK_CH = 130;
const RK_GAP = 20;
const SLOT_W = RK_CW + RK_GAP;
const SCORE_LABELS = ['', 'Fleeting', 'Passing', 'Notable', 'Memorable', 'Significant', 'Legendary', 'Timeless'];

let rkNotes = [];
let rkNextId = 0;
let rkSpawnTimer = 55;
let rkDayCount = 0;
let rkDayTimer = 0;
let rkTimeX = 0;

function rkSpawnNote() {
  const rating = Math.ceil(Math.random() * 7);
  rkNotes.push({
    id: rkNextId++,
    rating,
    decay: 1.0,
    freshness: 1.0,
    x: null,
    targetSlot: 0,
    alive: true,
    age: 0,
  });
}

function rkEffective(n) {
  const fresh = n.freshness * 8;
  return fresh + n.rating * n.decay;
}

function rkGetRanked() {
  return rkNotes.filter((n) => n.alive).sort((a, b) => rkEffective(b) - rkEffective(a));
}

function drawRankingFrame() {
  const W = rkc.width;
  const H = rkc.height;
  rkctx.clearRect(0, 0, W, H);
  rkctx.fillStyle = '#0a0a0a';
  rkctx.fillRect(0, 0, W, H);

  const cardY = H * 0.32;
  const timeAxisY = cardY + RK_CH + 40;
  const leftEdge = W * 0.04;

  rkctx.fillStyle = 'rgba(200,194,182,0.85)';
  rkctx.font = `${W * 0.013}px 'EB Garamond', serif`;
  rkctx.textAlign = 'left';
  rkctx.fillText('THE RANKING SYSTEM', leftEdge, H * 0.08);
  rkctx.fillStyle = 'rgba(110,104,96,0.7)';
  rkctx.font = `${W * 0.011}px 'EB Garamond', serif`;
  rkctx.fillText('Every note enters at #1. Rating determines how long it stays near the front.', leftEdge, H * 0.08 + 22);

  rkDayTimer++;
  if (rkDayTimer >= 38) {
    rkDayTimer = 0;
    rkDayCount++;
    rkNotes.forEach((n) => {
      if (!n.alive) return;
      n.age++;
      n.freshness = Math.max(0, n.freshness - 0.28);
      const rate = (0.048 * (8 - n.rating)) / 3.5;
      n.decay = Math.max(0, n.decay - rate);
      if (n.decay <= 0) n.alive = false;
    });
    rkNotes = rkNotes.filter((n) => n.alive);
  }

  rkSpawnTimer++;
  if (rkSpawnTimer >= 65 && rkNotes.filter((n) => n.alive).length < 10) {
    rkSpawnTimer = 0;
    rkSpawnNote();
  }
  if (rkNotes.filter((n) => n.alive).length < 2) {
    for (let i = 0; i < 4; i++) rkSpawnNote();
    rkDayCount = 0;
  }

  const ranked = rkGetRanked();
  ranked.forEach((n, rank) => {
    n.targetSlot = rank;
  });

  for (let r = 0; r < Math.min(ranked.length, 9); r++) {
    const sx = leftEdge + r * SLOT_W;
    rkctx.fillStyle = 'rgba(28,28,28,0.55)';
    rkctx.font = `${W * 0.009}px 'EB Garamond',serif`;
    rkctx.textAlign = 'center';
    rkctx.fillText(`#${r + 1}`, sx + RK_CW * 0.5, cardY - 8);
  }

  const drawOrder = [...rkNotes].filter((n) => n.alive).sort((a, b) => b.targetSlot - a.targetSlot);
  drawOrder.forEach((n) => {
    const tX = leftEdge + n.targetSlot * SLOT_W;
    if (n.x === null) n.x = leftEdge - RK_CW - 30;
    n.x += (tX - n.x) * 0.042;

    const eff = n.rating * n.decay;
    const alpha = 0.08 + (eff / 7) * 0.92;
    const x = n.x;
    const y = cardY;
    if (x > W * 0.98 || x + RK_CW < -20) return;

    rkctx.strokeStyle = `rgba(232,226,214,${alpha * 0.75})`;
    rkctx.lineWidth = 0.75;
    rkctx.beginPath();
    rkctx.roundRect(x, y, RK_CW, RK_CH, 6);
    rkctx.stroke();
    rkctx.fillStyle = `rgba(232,226,214,${alpha * 0.035})`;
    rkctx.beginPath();
    rkctx.roundRect(x, y, RK_CW, RK_CH, 6);
    rkctx.fill();

    rkctx.fillStyle = `rgba(232,226,214,${alpha * 0.92})`;
    rkctx.font = `400 ${W * 0.021}px 'EB Garamond',serif`;
    rkctx.textAlign = 'center';
    rkctx.fillText(`${n.rating}`, x + RK_CW * 0.5, y + RK_CH * 0.28);

    rkctx.fillStyle = `rgba(232,226,214,${alpha * 0.38})`;
    rkctx.font = `${W * 0.0078}px 'EB Garamond',serif`;
    rkctx.fillText(SCORE_LABELS[n.rating], x + RK_CW * 0.5, y + RK_CH * 0.44);

    rkctx.fillStyle = `rgba(232,226,214,${alpha * 0.22})`;
    rkctx.font = `${W * 0.0078}px 'EB Garamond',serif`;
    rkctx.fillText(`day ${n.age}`, x + RK_CW * 0.5, y + RK_CH * 0.6);

    const tc = 7;
    const taw = RK_CW * 0.7;
    const tsp = taw / (tc - 1);
    const tsx = x + RK_CW * 0.15;
    const tby = y + RK_CH * 0.82;
    const mth = RK_CH * 0.13;
    for (let t = 0; t < tc; t++) {
      const tx2 = tsx + t * tsp;
      const norm = (t + 1) / tc;
      const tH = Math.max(2, Math.pow(norm, 1.8) * mth);
      const active = t < n.rating;
      const br = active ? (0.25 + (t / Math.max(n.rating - 1, 1)) * 0.5) * alpha : 0.05;
      rkctx.beginPath();
      rkctx.moveTo(tx2, tby);
      rkctx.lineTo(tx2, tby - tH);
      rkctx.strokeStyle = `rgba(232,226,214,${br})`;
      rkctx.lineWidth = 1.5;
      rkctx.lineCap = 'round';
      rkctx.stroke();
    }

    const dbW = RK_CW * 0.7;
    const dbX = x + RK_CW * 0.15;
    const dbY = y + RK_CH - 12;
    rkctx.fillStyle = 'rgba(232,226,214,0.06)';
    rkctx.fillRect(dbX, dbY, dbW, 1.5);
    rkctx.fillStyle = `rgba(232,226,214,${alpha * 0.5})`;
    rkctx.fillRect(dbX, dbY, dbW * n.decay, 1.5);
  });

  rkctx.strokeStyle = 'rgba(70,68,62,0.8)';
  rkctx.lineWidth = 0.5;
  rkctx.beginPath();
  rkctx.moveTo(leftEdge, timeAxisY);
  rkctx.lineTo(W * 0.96, timeAxisY);
  rkctx.stroke();
  rkTimeX = (rkTimeX + 0.5) % 60;
  rkctx.strokeStyle = 'rgba(60,58,52,0.6)';
  for (let tx = leftEdge - (rkTimeX % 60); tx < W * 0.96; tx += 60) {
    rkctx.beginPath();
    rkctx.moveTo(tx, timeAxisY - 3);
    rkctx.lineTo(tx, timeAxisY + 3);
    rkctx.stroke();
  }
  const pp = (Date.now() % 5000) / 5000;
  const px = leftEdge + pp * (W * 0.92);
  rkctx.beginPath();
  rkctx.arc(px, timeAxisY, 2.5, 0, Math.PI * 2);
  rkctx.fillStyle = 'rgba(232,226,214,0.6)';
  rkctx.fill();
  rkctx.fillStyle = 'rgba(160,154,144,0.65)';
  rkctx.font = `${W * 0.01}px 'EB Garamond',serif`;
  rkctx.textAlign = 'left';
  rkctx.fillText('TIME →', leftEdge, timeAxisY + 15);
  rkctx.textAlign = 'right';
  rkctx.fillText(`DAY ${rkDayCount}`, W * 0.96, timeAxisY + 15);
}

function animRanking() {
  const W = rkc.parentElement.offsetWidth;
  const H = rkc.parentElement.offsetHeight;
  if (rkc.width !== W || rkc.height !== H) {
    rkc.width = W;
    rkc.height = H;
  }
  drawRankingFrame();
  requestAnimationFrame(animRanking);
}
animRanking();

// ── TV TUNE-IN ──
const tvc = document.getElementById('tvCanvas');
const tvctx = tvc.getContext('2d');
const TV_W = 200;
const TV_H = 140;

let logoAngle = 0;
function drawCubist(ctx, alpha) {
  ctx.fillStyle = 'rgba(10,10,10,1)';
  ctx.fillRect(0, 0, TV_W, TV_H);

  const cx = TV_W * 0.5;
  const cy = TV_H * 0.5;
  const outerR = Math.min(TV_W, TV_H) * 0.38;
  const innerR = outerR * 0.42;

  logoAngle += 0.022;

  const lightX = cx + Math.cos(logoAngle) * outerR * 0.6;
  const lightY = cy + Math.sin(logoAngle) * outerR * 0.25;

  ctx.save();

  ctx.beginPath();
  ctx.arc(cx, cy, outerR, 0, Math.PI * 2, false);
  ctx.arc(cx, cy, innerR, 0, Math.PI * 2, true);
  ctx.clip();

  const grad = ctx.createRadialGradient(lightX, lightY, 0, cx, cy, outerR);

  const isTopLight = Math.sin(logoAngle) < 0;
  if (isTopLight) {
    grad.addColorStop(0, `rgba(255,255,255,${alpha})`);
    grad.addColorStop(0.3, `rgba(180,180,180,${alpha})`);
    grad.addColorStop(0.6, `rgba(60,60,60,${alpha})`);
    grad.addColorStop(1, `rgba(0,0,0,${alpha})`);
  } else {
    grad.addColorStop(0, `rgba(240,240,240,${alpha})`);
    grad.addColorStop(0.25, `rgba(140,140,140,${alpha})`);
    grad.addColorStop(0.55, `rgba(30,30,30,${alpha})`);
    grad.addColorStop(1, `rgba(0,0,0,${alpha})`);
  }

  ctx.fillStyle = grad;
  ctx.fillRect(cx - outerR, cy - outerR, outerR * 2, outerR * 2);

  ctx.restore();

  ctx.beginPath();
  ctx.arc(cx, cy, outerR, 0, Math.PI * 2);
  ctx.strokeStyle = `rgba(60,60,60,${alpha * 0.3})`;
  ctx.lineWidth = 0.5;
  ctx.stroke();

  ctx.beginPath();
  ctx.arc(cx, cy, innerR, 0, Math.PI * 2);
  ctx.fillStyle = 'rgba(10,10,10,1)';
  ctx.fill();
  ctx.strokeStyle = `rgba(80,80,80,${alpha * 0.2})`;
  ctx.lineWidth = 0.5;
  ctx.stroke();
}

let tvPhase = 0;
let tvT = 0;
let tvPause = 0;
const TV_TUNE_DUR = 120;
const TV_HOLD_DUR = 160;
const TV_FADE_DUR = 60;
const TV_STATIC_DUR = 60;

const tvTitle = document.getElementById('tvTitle');
const tvSub = document.getElementById('tvSub');

function drawStatic(intensity) {
  const id = tvctx.createImageData(TV_W, TV_H);
  const d = id.data;
  for (let i = 0; i < d.length; i += 4) {
    const v = Math.random() < intensity ? Math.floor(Math.random() * 80) : 0;
    d[i] = d[i + 1] = d[i + 2] = v;
    d[i + 3] = 255;
  }
  tvctx.putImageData(id, 0, 0);
}

function drawScene(alpha) {
  tvctx.clearRect(0, 0, TV_W, TV_H);
  drawCubist(tvctx, alpha);
}

function drawTuning(progress) {
  const staticAmt = 1 - progress;
  drawScene(progress * 0.9 + 0.1);
  const id = tvctx.getImageData(0, 0, TV_W, TV_H);
  const d = id.data;
  for (let i = 0; i < d.length; i += 4) {
    if (Math.random() < staticAmt * 0.85) {
      const v = Math.floor(Math.random() * 60 * staticAmt);
      d[i] = Math.min(255, d[i] + v);
      d[i + 1] = Math.min(255, d[i + 1] + v);
      d[i + 2] = Math.min(255, d[i + 2] + v);
    }
  }
  tvctx.putImageData(id, 0, 0);

  if (staticAmt > 0.3) {
    const numLines = Math.floor(staticAmt * 8);
    for (let l = 0; l < numLines; l++) {
      const ly = Math.random() * TV_H;
      const lh = 1 + Math.random() * 3;
      tvctx.fillStyle = `rgba(180,160,140,${staticAmt * 0.15})`;
      tvctx.fillRect(0, ly, TV_W, lh);
    }
  }
}

function animTV() {
  if (tvPause > 0) {
    tvPause--;
    requestAnimationFrame(animTV);
    return;
  }

  if (tvPhase === 0) {
    drawStatic(0.7);
    tvT++;
    tvTitle.textContent = 'Make notes visual';
    tvSub.textContent = 'Moment · 6 — Legendary';
    tvTitle.style.opacity = 1;
    tvSub.style.opacity = 1;
    if (tvT >= TV_STATIC_DUR) {
      tvT = 0;
      tvPhase = 1;
    }
  } else if (tvPhase === 1) {
    tvT++;
    const prog = eio(Math.min(tvT / TV_TUNE_DUR, 1));
    drawTuning(prog);
    if (tvT === 1) {
      tvTitle.textContent = 'Make notes visual';
      tvSub.textContent = 'Moment · 6 — Legendary';
      tvTitle.style.opacity = 1;
      tvSub.style.opacity = 1;
    }
    if (tvT >= TV_TUNE_DUR) {
      tvT = 0;
      tvPhase = 2;
    }
  } else if (tvPhase === 2) {
    drawScene(0.95);
    tvT++;
    if (tvT >= TV_HOLD_DUR) {
      tvT = 0;
      tvPhase = 3;
    }
  } else if (tvPhase === 3) {
    tvT++;
    const prog = tvT / TV_FADE_DUR;
    drawTuning(1 - prog * 0.9);
    tvTitle.style.opacity = Math.max(0, 1 - prog * 2);
    tvSub.style.opacity = Math.max(0, 1 - prog * 2);
    if (tvT >= TV_FADE_DUR) {
      tvT = 0;
      tvPhase = 0;
      tvPause = 10;
    }
  }
  requestAnimationFrame(animTV);
}

tvTitle.style.opacity = 0;
tvSub.style.opacity = 0;

let tvStarted = false;
function drawGrey() {
  tvctx.fillStyle = '#1a1a1a';
  tvctx.fillRect(0, 0, TV_W, TV_H);
}
drawGrey();
tvTitle.textContent = 'Make notes visual';
tvSub.textContent = 'Moment · 6 — Legendary';
tvTitle.style.opacity = 1;
tvSub.style.opacity = 1;

const tvObserver = new IntersectionObserver(
  (entries) => {
    entries.forEach((entry) => {
      if (entry.isIntersecting && !tvStarted) {
        tvStarted = true;
        tvPause = 30;
        animTV();
        tvObserver.disconnect();
      }
    });
  },
  { threshold: 0.5 },
);
tvObserver.observe(document.getElementById('tvCanvas'));

// ── COLLECTION CARDS ──
const cardData = [
  { title: 'Collection One', sub: '4 moments', isCollection: true },
  { title: 'Moment One', sub: '', isCollection: false },
  { title: 'Moment Two', sub: '', isCollection: false },
  { title: 'Moment Three', sub: '', isCollection: false },
];
const scene2 = document.getElementById('collectionScene');
const cardEls = cardData.map((data, idx) => {
  const card = document.createElement('div');
  card.className = 'ccard';
  card.style.zIndex = cardData.length - idx;

  const imgDiv = document.createElement('div');
  imgDiv.className = 'ccard-image';
  imgDiv.style.background = '#111';
  card.appendChild(imgDiv);

  const body = document.createElement('div');
  body.className = 'ccard-body';
  body.innerHTML = `<div class="ccard-title">${data.title}</div>${data.sub ? `<div class="ccard-sub">${data.sub}</div>` : ''}`;
  card.appendChild(body);

  scene2.appendChild(card);
  return card;
});

const sX = [0, 6, 12, 18];
const sY = [0, 0, 0, 0];
const sR = [0, 0, 0, 0];
const sS = [1, 1, 1, 1];
const spX = [0, 160, 220, 260];
const spY = [0, 0, 0, 0];
const spR = [0, 0, 0, 0];
const spS = [1, 1, 1, 1];
let cphase = 0;
let cphaseT = 0;
let cpause = 0;
function easeOut(t) {
  return 1 - Math.pow(1 - t, 3);
}
function applyCard(el, x, y, r, s) {
  el.style.transform = `translate(${x}px, ${y}px) rotate(${r}deg) scale(${s})`;
}
function animCards() {
  if (cpause > 0) {
    cpause--;
    requestAnimationFrame(animCards);
    return;
  }
  if (cphase === 0) {
    cardEls.forEach((el, i) => applyCard(el, sX[i], sY[i], sR[i], sS[i]));
    cphase = 1;
    cpause = 40;
    cphaseT = 0;
  } else if (cphase === 1) {
    cphaseT += 0.03;
    cardEls.forEach((el, i) => {
      const delay = i * 0.07;
      const p = easeOut(Math.max(0, Math.min((cphaseT - delay) / 0.55, 1)));
      applyCard(el, sX[i] + (spX[i] - sX[i]) * p, 0, 0, 1);
    });
    if (cphaseT >= 1.1) {
      cphase = 2;
      cpause = 130;
      cphaseT = 0;
    }
  } else if (cphase === 2) {
    cphase = 3;
    cphaseT = 0;
  } else if (cphase === 3) {
    cphaseT += 0.015;
    cardEls.forEach((el, i) => {
      const delay = (cardData.length - 1 - i) * 0.18;
      const p = 1 - easeOut(Math.max(0, Math.min((cphaseT - delay) / 0.7, 1)));
      applyCard(el, sX[i] + (spX[i] - sX[i]) * p, 0, 0, 1);
    });
    if (cphaseT >= 1.6) {
      cphase = 0;
      cpause = 90;
      cphaseT = 0;
    }
  }
  requestAnimationFrame(animCards);
}
cardEls.forEach((el, i) => applyCard(el, sX[i], sY[i], sR[i], sS[i]));
setTimeout(animCards, 800);
