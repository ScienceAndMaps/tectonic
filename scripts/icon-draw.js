// App icon: a hand-inked stratovolcano (concave flanks, like Mayon) drawn in pen and graphite on paper:
// contour rings (every fourth bold), gullies, hatching on the side away from the light (upper left), and a crater.
// Run in a browser: iconSVG({ scale, bleed, dy }) -> 512x512 SVG string; iconPNG(size, { scale, dy }) -> PNG data URL.
// scale < 1 shrinks the drawing into the centre; dy moves it down (negative = up), in 512 px units after scaling.
// Maskable Android icon: { scale: .76, dy: -9 } (the wide foot makes it look low inside a circle).
window.iconSVG = ({ scale = 1, bleed = true, dy = 0 } = {}) => {
  let seed = 5;
  const rnd = () => { seed = (seed * 16807) % 2147483647; return seed / 2147483647; };
  const j = a => (rnd() - 0.5) * a;
  const INK = '#1d1a15', GRAPH = '#4a453d', PAPER = '#f3eee2';
  const f1 = n => n.toFixed(2);

  // ---- world: x right, y up, z back; cone of radius R and height H ----
  const R = 1, H = 1.5, P = 1.5, CR = .08, CD = .05;
  const prof = r => H * Math.pow(Math.max(0, 1 - r / R), P);
  const HT = prof(CR);
  const rAt = h => R * (1 - Math.pow(Math.min(1, h / H), 1 / P));
  const slope = r => H * P / R * Math.pow(Math.max(1e-4, 1 - r / R), P - 1);     // -dh/dr
  // view from the front, looking down at angle E
  const E = .4, sE = Math.sin(E), cE = Math.cos(E);
  const raw = (x, y, z) => [x, -(y * cE + z * sE)];
  const ext = [raw(-R, 0, 0), raw(R, 0, 0), raw(0, 0, -R), raw(0, HT + .03, 0)];
  const minX = Math.min(...ext.map(p => p[0])), maxX = Math.max(...ext.map(p => p[0]));
  const minY = Math.min(...ext.map(p => p[1])), maxY = Math.max(...ext.map(p => p[1]));
  const M = 44, S = Math.min((512 - 2 * M) / (maxX - minX), (512 - 2 * M) / (maxY - minY));
  // centred a little above the middle: the wide foot makes a truly centred cone look low (especially on Android)
  const O = [256 - S * (minX + maxX) / 2, 240 - S * (minY + maxY) / 2];
  const pr = (x, y, z) => { const r = raw(x, y, z); return [O[0] + S * r[0], O[1] + S * r[1]]; };
  const path = (pts, closed = false, amt = 0) =>
    'M' + pts.map(([x, y]) => `${f1(x + j(amt))} ${f1(y + j(amt))}`).join(' L') + (closed ? ' Z' : '');
  const ring = (r, y, a0 = 0, a1 = 2 * Math.PI, n = 72) =>
    Array.from({ length: n + 1 }, (_, i) => { const a = a0 + (a1 - a0) * i / n; return pr(r * Math.cos(a), y, r * Math.sin(a)); });
  // light from the upper left (and a little from the front)
  const LIGHT = (() => { const l = [-.62, .62, -.48], n = Math.hypot(...l); return l.map(c => c / n); })();
  const lit = (a, g) => { const n = [g * Math.cos(a), 1, g * Math.sin(a)], m = Math.hypot(...n); return (n[0] * LIGHT[0] + n[1] * LIGHT[1] + n[2] * LIGHT[2]) / m; };

  let defs = '', s = '';
  if (bleed) s += `<rect width="512" height="512" fill="${PAPER}"/>`;
  s += `<g transform="translate(256 ${256 + dy}) scale(${scale}) translate(-256 -256)">`;

  // ---- 2. the cone, painted bottom to top so the upper rings hide what's behind them ----
  defs += `<linearGradient id="cone" gradientUnits="userSpaceOnUse" x1="${f1(pr(-R, 0, 0)[0])}" x2="${f1(pr(R, 0, 0)[0])}" y1="0" y2="0">
    <stop offset="0" stop-color="#f6f2e8"/><stop offset=".42" stop-color="#e7e0d2"/><stop offset=".8" stop-color="#c5bcad"/><stop offset="1" stop-color="#a9a092"/></linearGradient>`;
  // each band between two rings is filled as the hull of both ellipses (the frustum as seen), bottom to top
  const hull = pts => {
    const p = pts.slice().sort((a, b) => a[0] - b[0] || a[1] - b[1]);
    const cross = (o, a, b) => (a[0] - o[0]) * (b[1] - o[1]) - (a[1] - o[1]) * (b[0] - o[0]);
    const lo = [], up = [];
    for (const q of p) { while (lo.length > 1 && cross(lo[lo.length - 2], lo[lo.length - 1], q) <= 0) lo.pop(); lo.push(q); }
    for (const q of p.slice().reverse()) { while (up.length > 1 && cross(up[up.length - 2], up[up.length - 1], q) <= 0) up.pop(); up.push(q); }
    return lo.slice(0, -1).concat(up.slice(0, -1));
  };
  const NR = 72;
  let prevRing = ring(R, 0, 0, 2 * Math.PI, 60);
  for (let i = 1; i <= NR; i++) {
    const h = HT * i / NR, cur = ring(rAt(h), h, 0, 2 * Math.PI, 60);
    s += `<path d="${path(hull([...prevRing, ...cur]), true)}" fill="url(#cone)"/>`;
    prevRing = cur;
  }
  // the front of the cone faces the viewer, so its gullies and contours are never hidden: draw them on top
  const gullies = Array.from({ length: 30 }, (_, i) => Math.PI + Math.PI * (i + .5) / 30 + j(.05));
  gullies.forEach((a, k) => {
    const t0 = rnd() * .12, t1 = .55 + rnd() * .42, pts = [];
    for (let i = 0; i <= 24; i++) { const h = HT * (t0 + (t1 - t0) * i / 24), r = rAt(h); pts.push(pr(r * Math.cos(a + Math.sin(i * .6 + k) * .012), h, r * Math.sin(a))); }
    const g = slope(rAt(HT * .3)), dark = Math.max(0, .55 - lit(a, g));
    const op = .16 + .75 * dark + (k % 4 === 0 ? .1 : 0);
    s += `<path d="${path(pts, false, .4)}" fill="none" stroke="${GRAPH}" stroke-opacity="${op.toFixed(2)}" stroke-width="${k % 4 === 0 ? 1.3 : .95}" stroke-linecap="round"/>`;
  });
  // hatching on the shaded (right) flank, following the slope
  for (let k = 0; k < 26; k++) {
    const a = Math.PI * 1.62 + Math.PI * .36 * k / 25, pts = [];
    for (let i = 0; i <= 16; i++) { const h = HT * (.03 + .8 * i / 16), r = rAt(h); pts.push(pr(r * Math.cos(a), h, r * Math.sin(a))); }
    s += `<path d="${path(pts, false, .3)}" fill="none" stroke="${GRAPH}" stroke-opacity="${(.12 + .22 * k / 25).toFixed(2)}" stroke-width=".8"/>`;
  }
  for (let i = 6; i < NR; i += 6) {
    const h = HT * i / NR, bold = (i / 6) % 4 === 0;
    s += `<path d="${path(ring(rAt(h), h, Math.PI, 2 * Math.PI, 50), false, .7)}" fill="none" stroke="${INK}" stroke-opacity="${bold ? .85 : .5}" stroke-width="${bold ? 2.3 : 1.15}"/>`;
  }
  // crater
  s += `<path d="${path(ring(CR, HT, 0, 2 * Math.PI, 40), true)}" fill="#5e564c" stroke="${INK}" stroke-width="2.2"/>`;
  s += `<path d="${path(ring(CR * .55, HT - CD, 0, Math.PI, 20).concat(ring(CR, HT, Math.PI, 0, 20)), true)}" fill="#7a7064"/>`;

  // ---- 3. outline: the top edge of all the rings together (each ring is an ellipse on screen) ----
  const rings = Array.from({ length: 121 }, (_, i) => { const h = HT * i / 120, r = rAt(h), c = pr(0, h, 0); return { cx: c[0], cy: c[1], rx: r * S, ry: r * S * sE }; });
  const xl = pr(-R, 0, 0)[0], xr = pr(R, 0, 0)[0], outlinePts = [];
  for (let i = 0; i <= 200; i++) {
    const x = xl + (xr - xl) * i / 200; let y = Infinity;
    rings.forEach(e => { const d = (x - e.cx) / e.rx; if (Math.abs(d) <= 1) y = Math.min(y, e.cy - e.ry * Math.sqrt(1 - d * d)); });
    if (y < Infinity) outlinePts.push([x, y]);
  }
  s += `<path d="${path(outlinePts, false, .5)}" fill="none" stroke="${INK}" stroke-width="3.8" stroke-linecap="round" stroke-linejoin="round"/>`;
  // the foot of the cone (front half), in ink to close the drawing
  s += `<path d="${path(ring(R, 0, Math.PI, 2 * Math.PI, 60), false, .6)}" fill="none" stroke="${INK}" stroke-width="3.8" stroke-linecap="round"/>`;

  s += `</g>`;
  return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 512 512" width="512" height="512"><defs>${defs}</defs>${s}</svg>`;
};

window.iconPNG = (size, opts) => new Promise((ok, fail) => {
  const img = new Image();
  img.onload = () => {
    const c = document.createElement('canvas'); c.width = c.height = size;
    const x = c.getContext('2d'); x.imageSmoothingQuality = 'high';
    x.drawImage(img, 0, 0, size, size); ok(c.toDataURL('image/png'));
  };
  img.onerror = fail;
  img.src = 'data:image/svg+xml;charset=utf-8,' + encodeURIComponent(iconSVG(opts));
});
