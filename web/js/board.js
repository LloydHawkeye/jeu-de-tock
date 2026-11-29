/**
 * Plateau SVG dessiné comme un vrai plateau de Tock en bois : piste en étoile (X) dont les
 * pointes sont dans les coins, encoches en V au milieu de chaque côté, cases numérotées 1 à 18,
 * maisons en diagonale depuis la pointe (le « pieu », case 16), départ coloré (case 18),
 * pions de l'enclos alignés le long du bord.
 * La vue est tournée pour que le joueur local soit toujours en bas à gauche.
 */
import { SEATS, PAWNS, TRACK, BASE, HOME, SEAT_COLORS, isHome } from './constants.js';

const NS = 'http://www.w3.org/2000/svg';
const HOLE_R = 13;
const PAWN_R = 16;
const HOP_MS = 115;
const reduceMotion = window.matchMedia?.('(prefers-reduced-motion: reduce)').matches;

// ---------------------------------------------------------------------------------------------
// Gabarit d'un « pétale » (coin haut-gauche). Les 18 cases sont dans l'ordre de la piste :
// numéros 8 → 13 (côté gauche), 14 → 18 autour de la pointe, puis 1 → 7 (côté droit jusqu'au
// fond de l'encoche du haut). Les autres coins sont obtenus par rotation de 90°.
// ---------------------------------------------------------------------------------------------
const UNIT = [
  [362, 468], [326, 446], [286, 430], [244, 418], [200, 408], [156, 398], // 8..13
  [112, 380], [148, 268], [150, 150], [268, 148], [380, 112], // 14..18 (16 = pointe/pieu, 18 = départ)
  [398, 156], [408, 200], [418, 244], [430, 286], [446, 326], [468, 362], [500, 392], // 1..7
];
const UNIT_NUM = [8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 1, 2, 3, 4, 5, 6, 7];
const HOME_PTS = [[195, 195], [229, 229], [263, 263], [297, 297]];
const BASE_PTS = [[104, 46], [150, 46], [196, 46], [242, 46]];
const BASE_ARROW = [286, 46];
const LABEL_PT = [338, 338];

/** Rotation d'un quart de tour (k fois, sens horaire) autour du centre du plateau. */
const rot = ([x, y], k) => (k === 0 ? [x, y] : k === 1 ? [1000 - y, x] : k === 2 ? [1000 - x, 1000 - y] : [y, 1000 - x]);
const add = (a, b, f = 1) => [a[0] + b[0] * f, a[1] + b[1] * f];
const norm = ([x, y]) => {
  const l = Math.hypot(x, y) || 1;
  return [x / l, y / l];
};

function el(tag, attrs = {}, parent = null) {
  const e = document.createElementNS(NS, tag);
  for (const [k, v] of Object.entries(attrs)) e.setAttribute(k, v);
  if (parent) parent.appendChild(e);
  return e;
}
const ease = (t) => (t < 0.5 ? 2 * t * t : 1 - (-2 * t + 2) ** 2 / 2);

/** Courbe lisse fermée (Catmull-Rom → Bézier) passant par les points. */
function smoothClosed(pts) {
  const n = pts.length;
  const f = (p) => `${p[0].toFixed(1)} ${p[1].toFixed(1)}`;
  let d = `M${f(pts[0])}`;
  for (let i = 0; i < n; i++) {
    const p0 = pts[(i - 1 + n) % n];
    const p1 = pts[i];
    const p2 = pts[(i + 1) % n];
    const p3 = pts[(i + 2) % n];
    const c1 = [p1[0] + (p2[0] - p0[0]) / 6, p1[1] + (p2[1] - p0[1]) / 6];
    const c2 = [p2[0] - (p3[0] - p1[0]) / 6, p2[1] - (p3[1] - p1[1]) / 6];
    d += ` C${f(c1)} ${f(c2)} ${f(p2)}`;
  }
  return `${d}Z`;
}

/** Texture de bois veiné générée une fois (canvas → image). */
let woodUrl = null;
function woodTexture() {
  if (woodUrl) return woodUrl;
  const size = 700;
  const c = document.createElement('canvas');
  c.width = c.height = size;
  const g = c.getContext('2d');
  const grad = g.createLinearGradient(0, 0, size, size);
  grad.addColorStop(0, '#ecd09f');
  grad.addColorStop(0.55, '#e2bf86');
  grad.addColorStop(1, '#d4a96e');
  g.fillStyle = grad;
  g.fillRect(0, 0, size, size);
  let seed = 11;
  const rnd = () => (seed = (seed * 16807) % 2147483647) / 2147483647;
  for (let k = 0; k < 170; k++) {
    const y0 = rnd() * size;
    const amp = 2 + rnd() * 9;
    const fr = 0.003 + rnd() * 0.01;
    const ph = rnd() * 6.3;
    g.strokeStyle = `rgba(${(115 + rnd() * 40) | 0},${(68 + rnd() * 25) | 0},28,${(0.04 + rnd() * 0.11).toFixed(3)})`;
    g.lineWidth = 0.6 + rnd() * 2.4;
    g.beginPath();
    for (let x = -10; x <= size + 10; x += 7) {
      const y = y0 + Math.sin(x * fr + ph) * amp + Math.sin(x * fr * 3.3 + ph * 1.7) * amp * 0.25;
      if (x < 0) g.moveTo(x, y);
      else g.lineTo(x, y);
    }
    g.stroke();
  }
  for (let k = 0; k < 3; k++) {
    // quelques nœuds dans le bois
    const x = rnd() * size;
    const y = rnd() * size;
    for (let r = 3; r < 26; r += 3) {
      g.strokeStyle = `rgba(110,62,24,${0.12 - r * 0.003})`;
      g.lineWidth = 1.2;
      g.beginPath();
      g.ellipse(x, y, r * 2.4, r, 0, 0, Math.PI * 2);
      g.stroke();
    }
  }
  woodUrl = c.toDataURL('image/jpeg', 0.86);
  return woodUrl;
}

export class Board {
  constructor(svg, handlers = {}) {
    this.svg = svg;
    this.h = handlers;
    this.view = 0;
    this.pawns = Array.from({ length: SEATS }, () => Array(PAWNS).fill(BASE));
    this.fresh = Array.from({ length: SEATS }, () => Array(PAWNS).fill(false));
    this.xy = Array.from({ length: SEATS }, () => Array.from({ length: PAWNS }, () => [500, 500]));
    this.info = { names: ['', '', '', ''], subs: ['', '', '', ''], turn: null };
    this.build();
  }

  // ------------------------------------------------------------ géométrie
  quarter(s) {
    return (((s - this.view - 1) % 4) + 4) % 4;
  }
  trackXY(i) {
    const j = (((i + 10) % TRACK) + TRACK) % TRACK;
    return rot(UNIT[j % 18], this.quarter(Math.floor(j / 18)));
  }
  trackNum(i) {
    return UNIT_NUM[(((i + 10) % TRACK) + TRACK) % TRACK % 18];
  }
  homeXY(s, k) {
    return rot(HOME_PTS[k], this.quarter(s));
  }
  baseXY(s, i) {
    return rot(BASE_PTS[i], this.quarter(s));
  }
  posXY(s, i, pos) {
    if (pos === BASE) return this.baseXY(s, i);
    if (isHome(pos)) return this.homeXY(s, pos - HOME);
    return this.trackXY(pos);
  }
  /** Normale extérieure de la piste à la case i. */
  outward(i) {
    const a = this.trackXY(i - 1);
    const b = this.trackXY(i + 1);
    const d = norm([b[0] - a[0], b[1] - a[1]]);
    return [d[1], -d[0]];
  }

  setView(seat) {
    const v = seat ?? 0;
    if (v === this.view) return;
    this.view = v;
    this.build();
  }

  // ------------------------------------------------------------ construction
  build() {
    this.svg.textContent = '';
    this.drawDefs();
    this.gStatic = el('g', {}, this.svg);
    this.gLabels = el('g', { 'pointer-events': 'none' }, this.svg);
    this.gRoutes = el('g', { 'pointer-events': 'none' }, this.svg); // trajets du pion choisi ou survolé, sous les pions
    this.gPawns = el('g', {}, this.svg);
    this.gSteps = el('g', { 'pointer-events': 'none' }, this.svg); // nombres de pas sur les cases traversées
    this.gMarks = el('g', {}, this.svg);
    this.gFx = el('g', { 'pointer-events': 'none' }, this.svg);
    this.targetSig = null;
    this.drawStatic();
    this.createPawns();
    this.drawLabels();
    this.snap();
  }

  drawDefs() {
    const defs = el('defs', {}, this.svg);
    const clip = el('clipPath', { id: 'boardClip' }, defs);
    el('rect', { x: 6, y: 6, width: 988, height: 988, rx: 26 }, clip);
    const hole = el('radialGradient', { id: 'hole', cx: '42%', cy: '38%', r: '70%' }, defs);
    el('stop', { offset: '0%', 'stop-color': '#120a04' }, hole);
    el('stop', { offset: '70%', 'stop-color': '#2b1a0c' }, hole);
    el('stop', { offset: '100%', 'stop-color': '#5a3a1c' }, hole);
    const halo = el('radialGradient', { id: 'halo' }, defs);
    el('stop', { offset: '0%', 'stop-color': '#fff3a8', 'stop-opacity': 1 }, halo);
    el('stop', { offset: '55%', 'stop-color': '#ffd23f', 'stop-opacity': 0.85 }, halo);
    el('stop', { offset: '100%', 'stop-color': '#ffb300', 'stop-opacity': 0 }, halo);
    SEAT_COLORS.forEach((c, s) => {
      const g = el('radialGradient', { id: `pawn${s}`, cx: '36%', cy: '32%', r: '72%' }, defs);
      el('stop', { offset: '0%', 'stop-color': c.light }, g);
      el('stop', { offset: '50%', 'stop-color': c.main }, g);
      el('stop', { offset: '100%', 'stop-color': c.dark }, g);
    });
  }

  drawStatic() {
    const g = this.gStatic;
    const ink = '#3b230d';
    // Planche de bois
    el('rect', { x: 2, y: 2, width: 996, height: 996, rx: 30, fill: '#7a4a22' }, g);
    el('image', { href: woodTexture(), x: 6, y: 6, width: 988, height: 988, preserveAspectRatio: 'none', 'clip-path': 'url(#boardClip)' }, g);
    el('rect', { x: 6, y: 6, width: 988, height: 988, rx: 26, fill: 'none', stroke: 'rgba(255,240,210,.35)', 'stroke-width': 3 }, g);
    el('rect', { x: 14, y: 14, width: 972, height: 972, rx: 20, fill: 'none', stroke: 'rgba(90,50,15,.25)', 'stroke-width': 2 }, g);

    // Lignes gravées de part et d'autre de la piste
    const outer = [];
    const inner = [];
    for (let i = 0; i < TRACK; i++) {
      const p = this.trackXY(i);
      const n = this.outward(i);
      outer.push(add(p, n, 26));
      inner.push(add(p, n, -26));
    }
    for (const pts of [outer, inner])
      el('path', { d: smoothClosed(pts), fill: 'none', stroke: ink, 'stroke-width': 2.6, 'stroke-opacity': 0.8, 'stroke-linejoin': 'round' }, g);

    // Inscription dans l'encoche de gauche
    const t = el('text', { x: 108, y: 514, 'text-anchor': 'middle', class: 'board-engrave' }, g);
    t.textContent = 'TOCK!';

    // Maisons : trous peints en diagonale depuis la pointe
    for (let s = 0; s < SEATS; s++) {
      const col = SEAT_COLORS[s];
      const q = this.quarter(s);
      for (let k = 0; k < 4; k++) {
        const [x, y] = this.homeXY(s, k);
        el('circle', { cx: x, cy: y, r: HOLE_R + 2, fill: 'url(#hole)', stroke: col.main, 'stroke-width': 4.5 }, g);
      }
      // Flèche du pieu vers la maison
      const tip = rot([150, 150], q);
      const dir = norm([500 - tip[0], 500 - tip[1]]);
      const perp = [-dir[1], dir[0]];
      const a = add(tip, dir, 38);
      const b1 = add(add(tip, dir, 24), perp, 7);
      const b2 = add(add(tip, dir, 24), perp, -7);
      el('polygon', { points: `${a} ${b1} ${b2}`, fill: ink, 'fill-opacity': 0.85 }, g);
    }

    // Cases de la piste
    for (let i = 0; i < TRACK; i++) {
      const p = this.trackXY(i);
      const num = this.trackNum(i);
      if (num === 14 || num === 16 || num === 18)
        el('circle', { cx: p[0], cy: p[1], r: HOLE_R + 9, fill: 'none', stroke: ink, 'stroke-width': 2.4, 'stroke-opacity': 0.85 }, g);
      if (num === 18) {
        const col = SEAT_COLORS[(((i + 10) % TRACK) / 18) | 0];
        el('circle', { cx: p[0], cy: p[1], r: HOLE_R + 5, fill: col.main, stroke: col.dark, 'stroke-width': 2 }, g);
      }
      el('circle', { cx: p[0], cy: p[1], r: HOLE_R, fill: 'url(#hole)', stroke: 'rgba(60,30,8,.55)', 'stroke-width': 1.5 }, g);
      // Numéro gravé à l'extérieur de la piste. Au fond des encoches c'est étroit : le 6 et le 8
      // passent à l'intérieur, le 7 remonte un peu dans l'encoche.
      const n = this.outward(i);
      const lp = add(p, n, num === 6 || num === 8 ? -36 : num === 7 ? 64 : num === 16 ? 46 : 40);
      const tx = el('text', { x: lp[0].toFixed(1), y: lp[1].toFixed(1), class: 'board-num', 'text-anchor': 'middle', dy: '0.35em' }, g);
      tx.textContent = num;
    }

    // Enclos : 4 trous le long du bord + flèche vers la case départ
    this.pads = [];
    for (let s = 0; s < SEATS; s++) {
      const col = SEAT_COLORS[s];
      const q = this.quarter(s);
      const c1 = rot([80, 22], q);
      const c2 = rot([266, 70], q);
      const x = Math.min(c1[0], c2[0]);
      const y = Math.min(c1[1], c2[1]);
      this.pads[s] = el('rect', {
        x, y, width: Math.abs(c2[0] - c1[0]), height: Math.abs(c2[1] - c1[1]), rx: 22, class: 'base-pad',
        fill: col.main, 'fill-opacity': 0.18, stroke: col.main, 'stroke-opacity': 0.55, 'stroke-width': 2,
      }, g);
      for (let i = 0; i < PAWNS; i++) {
        const [hx, hy] = this.baseXY(s, i);
        el('circle', { cx: hx, cy: hy, r: HOLE_R + 1, fill: 'url(#hole)', stroke: col.dark, 'stroke-width': 2 }, g);
      }
      const ap = rot(BASE_ARROW, q);
      const ad = norm([rot([1, 0], q)[0] - rot([0, 0], q)[0], rot([1, 0], q)[1] - rot([0, 0], q)[1]]);
      const pp = [-ad[1], ad[0]];
      el('polygon', { points: `${add(ap, ad, 12)} ${add(add(ap, ad, -9), pp, 11)} ${add(add(ap, ad, -9), pp, -11)}`, fill: ink, 'fill-opacity': 0.85 }, g);
    }
  }

  createPawns() {
    this.pawnEls = [];
    for (let s = 0; s < SEATS; s++) {
      this.pawnEls[s] = [];
      for (let i = 0; i < PAWNS; i++) {
        const g = el('g', { class: 'pawn' }, this.gPawns);
        // Halo doré : affiché quand le pion peut être joué avec la carte choisie (ou survolée).
        el('circle', { r: PAWN_R + 24, class: 'p-halo', fill: 'url(#halo)' }, g);
        el('ellipse', { cx: 3, cy: 6, rx: 15, ry: 9, fill: 'rgba(40,20,5,.38)' }, g);
        el('circle', { r: PAWN_R + 8, class: 'p-ring' }, g);
        const body = el('g', { class: 'p-body' }, g);
        el('circle', { r: PAWN_R, fill: `url(#pawn${s})`, stroke: SEAT_COLORS[s].dark, 'stroke-width': 2.5 }, body);
        el('circle', { r: PAWN_R - 6, fill: 'none', stroke: 'rgba(255,255,255,.28)', 'stroke-width': 2 }, body);
        el('circle', { cx: -5, cy: -6, r: 4, fill: 'rgba(255,255,255,.65)' }, body);
        // Pion protégé (il vient de sortir) : petit écu blanc bordé, au cœur de la couleur du joueur.
        const shield = el('g', { class: 'p-shield', transform: 'translate(15 -15) scale(1.3)' }, body);
        const SHIELD = 'M0-9 7-6v5c0 5-3.5 8.5-7 10-3.5-1.5-7-5-7-10v-5z';
        el('path', { d: SHIELD, fill: '#fffaf0', stroke: '#2b1a0c', 'stroke-width': 2, 'stroke-linejoin': 'round' }, shield);
        el('path', { d: SHIELD, fill: SEAT_COLORS[s].main, transform: 'translate(0 0.6) scale(0.5)' }, shield);
        const cross = el('g', { class: 'p-cross', stroke: '#ff3b3b', 'stroke-width': 5, 'stroke-linecap': 'round' }, g);
        el('line', { x1: -9, y1: -9, x2: 9, y2: 9 }, cross);
        el('line', { x1: 9, y1: -9, x2: -9, y2: 9 }, cross);
        g.addEventListener('click', () => this.h.onPawnClick?.(s, i));
        g.addEventListener('pointerenter', () => this.h.onPawnHover?.(s, i));
        g.addEventListener('pointerleave', () => this.h.onPawnHover?.(null));
        this.pawnEls[s][i] = g;
      }
    }
  }

  // ------------------------------------------------------------ étiquettes des joueurs
  setInfo(info) {
    this.info = info;
    this.drawLabels();
  }

  drawLabels() {
    const g = this.gLabels;
    if (!g) return;
    g.textContent = '';
    for (let s = 0; s < SEATS; s++) {
      const [lx, ly] = rot(LABEL_PT, this.quarter(s));
      const name = this.info.names[s] || SEAT_COLORS[s].name;
      const short = name.length > 11 ? `${name.slice(0, 10)}…` : name;
      const active = this.info.turn === s;
      const w = Math.max(90, short.length * 17 + 34);
      el('rect', {
        x: lx - w / 2, y: ly - 22, width: w, height: 42, rx: 21,
        class: `seat-badge${active ? ' active' : ''}`, fill: 'rgba(35,18,4,.62)', stroke: SEAT_COLORS[s].main, 'stroke-width': 3,
      }, g);
      const t = el('text', { x: lx, y: ly, 'text-anchor': 'middle', dy: '0.35em', class: `seat-label${active ? ' active' : ''}` }, g);
      t.textContent = short;
      const sub = this.info.subs[s];
      if (sub) {
        // Du côté du centre du plateau : pour les joueurs du bas, en dessous, elle tombait sur leur maison (pions rentrés).
        const u = el('text', { x: lx, y: ly < 500 ? ly + 38 : ly - 38, 'text-anchor': 'middle', class: 'seat-sub' }, g);
        u.textContent = sub;
      }
      this.pads?.[s]?.classList.toggle('active', active);
    }
  }

  // ------------------------------------------------------------ pions
  place(s, i, x, y, k = 1) {
    this.xy[s][i] = [x, y];
    this.pawnEls[s][i].setAttribute('transform', `translate(${x.toFixed(1)} ${y.toFixed(1)})${k !== 1 ? ` scale(${k.toFixed(3)})` : ''}`);
  }

  snap(pawns = this.pawns, fresh = this.fresh) {
    this.pawns = pawns.map((a) => a.slice());
    this.fresh = fresh.map((a) => a.slice());
    for (let s = 0; s < SEATS; s++)
      for (let i = 0; i < PAWNS; i++) {
        const [x, y] = this.posXY(s, i, this.pawns[s][i]);
        this.place(s, i, x, y);
        this.pawnEls[s][i].classList.toggle('fresh', !!this.fresh[s][i]);
      }
  }

  raise(s, i) {
    this.gPawns.appendChild(this.pawnEls[s][i]);
  }

  tween(ms, fn) {
    if (reduceMotion || ms <= 0 || document.hidden) {
      fn(1);
      return Promise.resolve();
    }
    return new Promise((resolve) => {
      let done = false;
      const t0 = performance.now();
      const finish = () => {
        if (done) return;
        done = true;
        fn(1);
        resolve();
      };
      const step = (now) => {
        if (done) return;
        const t = Math.min(1, (now - t0) / ms);
        fn(t);
        if (t < 1) requestAnimationFrame(step);
        else finish();
      };
      requestAnimationFrame(step);
      // requestAnimationFrame est suspendu dans un onglet en arrière-plan : on termine quand même.
      setTimeout(finish, ms + 150);
    });
  }

  async hop(s, i, points, sfx) {
    this.raise(s, i);
    let from = this.xy[s][i];
    for (const to of points) {
      const [x0, y0] = from;
      // Les grands écarts autour des pointes sont parcourus un peu plus lentement.
      const dist = Math.hypot(to[0] - x0, to[1] - y0);
      sfx?.('hop');
      await this.tween(HOP_MS * Math.min(2, Math.max(1, dist / 50)), (t) => {
        const e = ease(t);
        this.place(s, i, x0 + (to[0] - x0) * e, y0 + (to[1] - y0) * e, 1 + Math.sin(Math.PI * t) * 0.28);
      });
      from = to;
    }
  }

  async glide(s, i, to, ms) {
    this.raise(s, i);
    const [x0, y0] = this.xy[s][i];
    await this.tween(ms, (t) => {
      const e = ease(t);
      this.place(s, i, x0 + (to[0] - x0) * e, y0 + (to[1] - y0) * e, 1 + Math.sin(Math.PI * t) * 0.15);
    });
  }

  async puff(x, y) {
    const c = el('circle', { cx: x, cy: y, r: PAWN_R, class: 'puff' }, this.gFx);
    await this.tween(320, (t) => {
      c.setAttribute('r', PAWN_R + 26 * t);
      c.setAttribute('stroke-opacity', 1 - t);
    });
    c.remove();
  }

  /** Anime les événements d'un coup, puis aligne tout sur l'état final. */
  async play(events, pawns, fresh, sfx) {
    for (let k = 0; k < events.length; k++) {
      const ev = events[k];
      if (ev.type === 'move') {
        const [s, i] = ev.pawn;
        const pts = ev.path.map((p) => this.posXY(s, i, p));
        if (ev.from === BASE) await this.glide(s, i, pts[pts.length - 1], 380);
        else await this.hop(s, i, pts, sfx);
        if (isHome(ev.path[ev.path.length - 1])) sfx?.('home');
        const caps = [];
        while (events[k + 1]?.type === 'capture') caps.push(events[++k]);
        if (caps.length) {
          sfx?.('capture');
          await Promise.all(
            caps.map(async (c) => {
              const [cs, ci] = c.pawn;
              await this.puff(...this.xy[cs][ci]);
              await this.glide(cs, ci, this.baseXY(cs, ci), 440);
            }),
          );
        }
      } else if (ev.type === 'capture') {
        const [cs, ci] = ev.pawn;
        await this.glide(cs, ci, this.baseXY(cs, ci), 440);
      } else if (ev.type === 'swap') {
        sfx?.('swap');
        const [as, ai] = ev.a;
        const [bs, bi] = ev.b;
        await Promise.all([
          this.glide(as, ai, this.posXY(as, ai, ev.bFrom), 540),
          this.glide(bs, bi, this.posXY(bs, bi, ev.aFrom), 540),
        ]);
      }
    }
    this.snap(pawns, fresh);
  }

  // ------------------------------------------------------------ surbrillances
  /**
   * m = { movable:Set<"s.i">, selected:"s.i", swapTargets:Set, captures:Set,
   *       targets:[{key, owner, idx, pos, label, ghost}], paths:[{owner, idx, path:[pos], hot}] }
   */
  setMarks(m = {}) {
    // Tant qu'une carte est choisie, les pions qui ne peuvent pas bouger s'estompent.
    this.gPawns.classList.toggle('choosing', (m.movable?.size ?? 0) > 0);
    for (let s = 0; s < SEATS; s++)
      for (let i = 0; i < PAWNS; i++) {
        const r = `${s}.${i}`;
        const cl = this.pawnEls[s][i].classList;
        cl.toggle('movable', !!m.movable?.has(r));
        cl.toggle('hint', !!m.hint?.has(r) && !m.movable?.has(r));
        cl.toggle('selected', m.selected === r);
        cl.toggle('swap-target', !!m.swapTargets?.has(r));
        cl.toggle('capture', !!m.captures?.has(r));
      }
    // Trajets du pion choisi ou survolé : un trait relie le pion à chaque case d'arrivée en suivant les cases
    // traversées (par exemple un 7 qui passe à côté d'une maison pleine et repart sur la piste). Sur chaque case
    // traversée, un petit chiffre donne le nombre de pas ; les cases d'arrivée ont le leur dans leur cercle.
    // Le trajet de la case d'arrivée survolée ressort en doré (tracé en premier, il garde sa couleur).
    this.gRoutes.textContent = '';
    this.gSteps.textContent = '';
    const routes = [...(m.paths ?? [])].sort((a, b) => Number(!!b.hot) - Number(!!a.hot));
    const arrivals = new Set(routes.filter((r) => r.path.length).map((r) => r.path[r.path.length - 1]));
    const seen = new Set();
    for (const { owner, idx, path, hot } of routes) {
      let prevKey = 'pion';
      let prev = this.posXY(owner, idx, this.pawns[owner][idx]);
      path.forEach((p, n) => {
        const q = this.posXY(owner, idx, p);
        const seg = `${prevKey}>${p}`;
        if (!seen.has(seg)) {
          seen.add(seg);
          el('line', { x1: prev[0], y1: prev[1], x2: q[0], y2: q[1], class: hot ? 'route hot' : 'route' }, this.gRoutes);
        }
        if (n < path.length - 1 && !seen.has(p)) {
          seen.add(p);
          if (!arrivals.has(p)) {
            const g = el('g', { class: 'route-step', transform: `translate(${q[0].toFixed(1)} ${q[1].toFixed(1)})` }, this.gSteps);
            el('circle', { r: 12 }, g);
            const tx = el('text', { 'text-anchor': 'middle', dy: '0.35em' }, g);
            tx.textContent = String(n + 1);
          }
        }
        prevKey = String(p);
        prev = q;
      });
    }
    // Les cibles ne sont reconstruites que si elles changent : recréer l'élément survolé
    // entre l'appui et le relâchement du bouton empêcherait le clic.
    const sig = (m.targets ?? []).map((t) => `${t.key}|${t.ghost ? 1 : 0}|${t.label}|${t.pos}`).join(',');
    if (sig === this.targetSig) return;
    this.targetSig = sig;
    const g = this.gMarks;
    g.textContent = '';
    for (const t of m.targets ?? []) {
      const [x, y] = this.posXY(t.owner, t.idx, t.pos);
      const tg = el('g', { class: `target${t.ghost ? ' ghost' : ''}`, transform: `translate(${x.toFixed(1)} ${y.toFixed(1)})` }, g);
      el('circle', { r: 26, class: 't-hit' }, tg);
      el('circle', { r: PAWN_R + 4, class: 't-ring' }, tg);
      if (t.label) {
        const tx = el('text', { 'text-anchor': 'middle', dy: '0.35em' }, tg);
        tx.textContent = t.label;
      }
      if (t.ghost) tg.setAttribute('pointer-events', 'none');
      else {
        tg.addEventListener('click', (e) => {
          e.stopPropagation();
          this.h.onTargetClick?.(t.key);
        });
        tg.addEventListener('pointerenter', () => this.h.onTargetHover?.(t.key));
        tg.addEventListener('pointerleave', () => this.h.onTargetHover?.(null));
      }
    }
  }
}
