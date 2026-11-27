/**
 * Moteur de règles du Tock (petits chevaux canadiens) — variante « le 7 mange tout ».
 *
 * Module pur, sans dépendance : c'est l'autorité du serveur (les clients web et Godot
 * ne font qu'afficher l'état et choisir parmi les coups légaux calculés ici).
 *
 * Plateau : anneau de 72 cases (18 par joueur). Le joueur s a sa case départ à l'index 18*s.
 * L'entrée de sa maison (le « pieu ») est 2 cases AVANT sa case départ.
 * Encodage d'une position de pion :
 *   -1        → dans l'enclos (BASE)
 *   0..71     → case absolue de l'anneau
 *   100..103  → case 1..4 de la maison de son propriétaire
 */

export const SEATS = 4;
export const PAWNS = 4;
export const SEG = 18;
export const TRACK = SEATS * SEG; // 72
export const HOME_SIZE = 4;
export const PIEU_REL = TRACK - 2; // entrée de maison : 2 cases avant la case départ
export const BASE = -1;
export const HOME = 100;

export const RANKS = ['A', '2', '3', '4', '5', '6', '7', '8', '9', '10', 'J', 'Q', 'K'];
export const SUITS = ['S', 'H', 'D', 'C']; // pique, cœur, carreau, trèfle
export const DEAL_SIZES = [5, 4, 4]; // 5 + 4 + 4 = 13 cartes × 4 joueurs = 52
export const COLOR_NAMES = ['Rouge', 'Bleu', 'Jaune', 'Vert'];
/**
 * Variante « jokers » : 2 jokers en plus dans le paquet (rouge et noir). Les donnes distribuent toujours
 * 52 cartes par paquet : les 2 qui restent servent aux pioches des jokers (un joker joué = une carte piochée).
 */
export const JOKER = 'JK';
export const JOKERS = ['JKR', 'JKB'];

/** Pouvoir de chaque carte (c'est aussi ce qui est écrit dessus). */
export const POWERS = Object.freeze({
  A: { enter: true, move: 1 },
  2: { move: 2 },
  3: { move: 3 },
  4: { back: 4 },
  5: { move: 5 },
  6: { move: 6 },
  7: { seven: 7 },
  8: { move: 8 },
  9: { move: 9 },
  10: { move: 10 },
  J: { swap: true },
  Q: { move: 12 },
  K: { enter: true, move: 13 },
  // Joker : sortir un pion ou avancer de 18, puis piocher une carte et rejouer tout de suite ou plus tard.
  JK: { enter: true, move: 18, joker: true },
});

export const DEFAULT_OPTIONS = Object.freeze({
  /** 'all' : un joueur bloqué qui ne peut plus jouer de la donne défausse toute sa main ; 'one' : une carte. */
  blockedHand: 'all',
  /** true : le 7 mange tous les pions sur son passage, y compris ceux de son équipe. */
  sevenEatsTeam: true,
  /** 'classic' : donnes de 5, 4, 4 cartes ; 'five' : toujours 5 cartes (la dernière donne du paquet en a moins). */
  dealMode: 'classic', // 5, 4, 4 ; 'five' : « toujours 5 cartes » (5, 5 puis 3)
  /** true : 2 jokers en plus dans le paquet (sortir ou avancer de 18, puis piocher et rejouer). */
  jokers: false,
});

export class RuleError extends Error {
  constructor(message) {
    super(message);
    this.name = 'RuleError';
  }
}

// ---------------------------------------------------------------------------
// Petits utilitaires
// ---------------------------------------------------------------------------

export const mod = (a, n) => ((a % n) + n) % n;
export const startOf = (s) => s * SEG;
export const pieuOf = (s) => mod(startOf(s) + PIEU_REL, TRACK);
export const partnerOf = (s) => (s + 2) % SEATS;
export const teamOf = (s) => s % 2;
export const isTrack = (p) => p >= 0 && p < TRACK;
export const isHome = (p) => p >= HOME;
export const rel = (s, p) => mod(p - startOf(s), TRACK);
export const cardRank = (c) => c.slice(0, -1);
export const cardSuit = (c) => c.slice(-1);
const ref = (s, i) => `${s}.${i}`;

export function normalizeOptions(o = {}) {
  return {
    blockedHand: o && o.blockedHand === 'one' ? 'one' : 'all',
    sevenEatsTeam: !(o && o.sevenEatsTeam === false),
    dealMode: o && o.dealMode === 'five' ? 'five' : 'classic',
    jokers: !!(o && o.jokers === true),
  };
}

export function fullDeck(jokers = false) {
  const deck = [];
  for (const s of SUITS) for (const r of RANKS) deck.push(r + s);
  if (jokers) deck.push(...JOKERS);
  return deck;
}

/** Nombre de cartes du paquet complet : 52, ou 54 avec les jokers. */
export const deckSize = (options) => RANKS.length * SUITS.length + (options.jokers ? JOKERS.length : 0);

/** Rang d'une carte pour trier une main : As, 2..10, Valet, Dame, Roi, puis les jokers (rouge, noir). */
const cardOrder = (c) =>
  cardRank(c) === JOKER ? RANKS.length * SUITS.length + JOKERS.indexOf(c) : RANKS.indexOf(cardRank(c)) * SUITS.length + SUITS.indexOf(cardSuit(c));

/** Ordre d'affichage d'une main (As, 2..10, Valet, Dame, Roi, jokers). */
export function sortHand(hand) {
  return hand.slice().sort((a, b) => cardOrder(a) - cardOrder(b));
}

function rankWord(rank) {
  switch (rank) {
    case JOKER:
      return 'un Joker';
    case 'A':
      return 'un As';
    case 'J':
      return 'un Valet';
    case 'Q':
      return 'une Dame';
    case 'K':
      return 'un Roi';
    default:
      return `un ${rank}`;
  }
}

// Générateur pseudo-aléatoire déterministe (mulberry32) : parties reproductibles en test.
function nextRandom(state) {
  let t = (state.rng = (state.rng + 0x6d2b79f5) >>> 0);
  t = Math.imul(t ^ (t >>> 15), t | 1);
  t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
  return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
}

function shuffle(state, arr) {
  for (let i = arr.length - 1; i > 0; i--) {
    const j = Math.floor(nextRandom(state) * (i + 1));
    [arr[i], arr[j]] = [arr[j], arr[i]];
  }
  return arr;
}

// ---------------------------------------------------------------------------
// Plateau
// ---------------------------------------------------------------------------

export function newBoard() {
  return {
    pawns: Array.from({ length: SEATS }, () => Array(PAWNS).fill(BASE)),
    // fresh[s][i] : pion tout juste sorti sur sa case départ → protégé et infranchissable.
    fresh: Array.from({ length: SEATS }, () => Array(PAWNS).fill(false)),
  };
}

export function cloneBoard(b) {
  return { pawns: b.pawns.map((a) => a.slice()), fresh: b.fresh.map((a) => a.slice()) };
}

function occupancy(b) {
  const occ = new Array(TRACK).fill(null);
  for (let s = 0; s < SEATS; s++)
    for (let i = 0; i < PAWNS; i++) {
      const p = b.pawns[s][i];
      if (isTrack(p)) occ[p] = [s, i];
    }
  return occ;
}

const homeOccupied = (b, s, k) => b.pawns[s].includes(HOME + k);
export const allHome = (b, s) => b.pawns[s].every(isHome);
/** Un joueur qui a rentré ses 4 pions joue ceux de son partenaire. */
export const controlledSeat = (b, s) => (allHome(b, s) ? partnerOf(s) : s);
export const teamDone = (b, s) => allHome(b, s) && allHome(b, partnerOf(s));

/**
 * Parcourt n cases de l'anneau à partir de `from` (dir = +1 avance, -1 recule).
 * mode : 'normal'   → saute les pions, mange seulement à l'arrivée (jamais son propre pion) ;
 *        'sevenAll' → mange TOUS les pions croisés et celui de la case d'arrivée ;
 *        'sevenOpp' → mange les adversaires croisés, arrivée comme un coup normal.
 * Un pion protégé (fraîchement sorti) bloque toujours le passage.
 */
function walkTrack(b, occ, s, from, n, dir, mode, landsHere) {
  const path = [];
  const captures = [];
  for (let j = 1; j <= n; j++) {
    const sq = mod(from + dir * j, TRACK);
    const o = occ[sq];
    if (o) {
      const [os, oi] = o;
      if (b.fresh[os][oi]) return null;
      const last = landsHere && j === n;
      if (mode === 'sevenAll') captures.push([os, oi]);
      else if (mode === 'sevenOpp' && teamOf(os) !== teamOf(s)) captures.push([os, oi]);
      else if (last) {
        if (os === s) return null; // on ne s'arrête pas sur son propre pion
        captures.push([os, oi]); // adversaire… ou partenaire !
      }
    }
    path.push(sq);
  }
  return { to: path.length ? path[path.length - 1] : from, path, captures };
}

/** Simule l'avancée du pion (s,i) de n cases. Renvoie {to, path, captures} ou null si impossible. */
/**
 * Avance de n cases. `route` : 'auto' (entre dans la maison si le compte tombe juste, sinon continue sur la
 * piste), 'home' (seulement en entrant dans la maison) ou 'track' (passe devant sa maison et reste sur la piste).
 */
export function simForward(b, s, i, n, mode = 'normal', route = 'auto') {
  const from = b.pawns[s][i];
  if (from === BASE || n <= 0) return null;

  if (isHome(from)) {
    // Dans la maison : compte exact, pas de saut par-dessus un pion.
    const h = from - HOME;
    const t = h + n;
    if (t >= HOME_SIZE) return null;
    const path = [];
    for (let k = h + 1; k <= t; k++) {
      if (homeOccupied(b, s, k)) return null;
      path.push(HOME + k);
    }
    return { to: HOME + t, path, captures: [] };
  }

  const occ = occupancy(b);
  const toPieu = mod(PIEU_REL - rel(s, from), TRACK); // cases à parcourir pour atteindre le pieu
  if (n > toPieu && route !== 'track') {
    // Le pion passe devant son entrée : il peut rentrer s'il a le compte exact (sinon il refait un tour).
    const k = n - toPieu - 1;
    let fits = k < HOME_SIZE;
    for (let h = 0; fits && h <= k; h++) if (homeOccupied(b, s, h)) fits = false;
    if (fits) {
      const res = walkTrack(b, occ, s, from, toPieu, 1, mode, false);
      if (!res) return null;
      for (let h = 0; h <= k; h++) res.path.push(HOME + h);
      res.to = HOME + k;
      return res;
    }
  }
  if (route === 'home') return null;
  return walkTrack(b, occ, s, from, n, 1, mode, true);
}

/**
 * Façons d'avancer de n cases : entrer dans la maison quand le compte tombe juste, et aussi, au choix,
 * passer devant sa maison et continuer sur la piste (piste: true).
 */
export function forwardOptions(b, s, i, n, mode = 'normal') {
  const first = simForward(b, s, i, n, mode);
  if (!first) return [];
  const out = [{ res: first, piste: false }];
  if (isHome(first.to) && !isHome(b.pawns[s][i])) {
    const alt = simForward(b, s, i, n, mode, 'track');
    if (alt) out.push({ res: alt, piste: true });
  }
  return out;
}

/** Simule le recul (carte 4). Interdit dans la maison ; on n'entre jamais en maison à reculons. */
export function simBackward(b, s, i, n) {
  const from = b.pawns[s][i];
  if (!isTrack(from)) return null;
  return walkTrack(b, occupancy(b), s, from, n, -1, 'normal', true);
}

/** Simule la sortie du pion (s,i) de l'enclos (As ou Roi). */
export function simEnter(b, s, i) {
  if (b.pawns[s][i] !== BASE) return null;
  const sq = startOf(s);
  const o = occupancy(b)[sq];
  if (o) {
    if (o[0] === s) return null; // un de ses pions occupe déjà la case départ
    return { to: sq, path: [sq], captures: [o] }; // on mange l'intrus
  }
  return { to: sq, path: [sq], captures: [] };
}

export function applySim(b, s, i, res, entering = false) {
  for (const [cs, ci] of res.captures) {
    b.pawns[cs][ci] = BASE;
    b.fresh[cs][ci] = false;
  }
  b.pawns[s][i] = res.to;
  b.fresh[s][i] = entering;
}

/** Valet : un de ses pions contre un pion d'une autre couleur, tous deux sur l'anneau et non protégés. */
export function canSwap(b, s, i, os, oi) {
  if (s === os) return false;
  const a = b.pawns[s][i];
  const c = b.pawns[os][oi];
  return isTrack(a) && isTrack(c) && !b.fresh[s][i] && !b.fresh[os][oi];
}

export function applySwap(b, s, i, os, oi) {
  const a = b.pawns[s][i];
  b.pawns[s][i] = b.pawns[os][oi];
  b.pawns[os][oi] = a;
  b.fresh[s][i] = false;
  b.fresh[os][oi] = false;
}

/** Applique une action (move/enter/swap/seven) sur un plateau — utilisé par les bots pour évaluer. */
export function applyActionToBoard(b, a) {
  if (a.type === 'swap') applySwap(b, a.pawn[0], a.pawn[1], a.with[0], a.with[1]);
  else if (a.type === 'enter' || a.type === 'move' || a.type === 'seven')
    applySim(b, a.pawn[0], a.pawn[1], a, a.type === 'enter');
}

// ---------------------------------------------------------------------------
// Le 7 : divisible, doit être joué en entier, mange tout sur son passage
// ---------------------------------------------------------------------------

export const sevenMode = (opts) => (opts.sevenEatsTeam ? 'sevenAll' : 'sevenOpp');
const isUsed = (used, s, i) => used.some(([us, ui]) => us === s && ui === i);

/** Peut-on encore répartir `remaining` pas (chaque pion au plus une fois) ? */
export function canCompleteSeven(b, seat, remaining, used, mode) {
  if (remaining === 0 || teamDone(b, seat)) return true;
  const cs = controlledSeat(b, seat);
  for (let i = 0; i < PAWNS; i++) {
    if (isUsed(used, cs, i)) continue;
    for (let k = remaining; k >= 1; k--) {
      for (const { res } of forwardOptions(b, cs, i, k, mode)) {
        if (k === remaining) return true;
        const nb = cloneBoard(b);
        applySim(nb, cs, i, res, false);
        if (canCompleteSeven(nb, seat, remaining - k, [...used, [cs, i]], mode)) return true;
      }
    }
  }
  return false;
}

/** Prochaines étapes possibles d'un 7 (seulement celles qui permettent de finir le 7). */
export function sevenOptions(b, seat, remaining, used, opts) {
  const mode = sevenMode(opts);
  const cs = controlledSeat(b, seat);
  const out = [];
  for (let i = 0; i < PAWNS; i++) {
    if (isUsed(used, cs, i)) continue;
    for (let k = 1; k <= remaining; k++) {
      for (const { res, piste } of forwardOptions(b, cs, i, k, mode)) {
        if (k < remaining) {
          const nb = cloneBoard(b);
          applySim(nb, cs, i, res, false);
          if (!teamDone(nb, seat) && !canCompleteSeven(nb, seat, remaining - k, [...used, [cs, i]], mode))
            continue;
        }
        out.push({ pawn: [cs, i], steps: k, piste, ...res });
      }
    }
  }
  return out;
}

// ---------------------------------------------------------------------------
// Coups légaux
// ---------------------------------------------------------------------------

function capLabel(captures) {
  if (!captures.length) return '';
  return captures.length === 1 ? ' · mange 1 pion' : ` · mange ${captures.length} pions`;
}

function sevenAction(card, o) {
  return {
    key: `seven|${card}|${ref(o.pawn[0], o.pawn[1])}|${o.steps}${o.piste ? '|piste' : ''}`,
    type: 'seven',
    card,
    pawn: o.pawn,
    steps: o.steps,
    to: o.to,
    path: o.path,
    captures: o.captures,
    label: `${o.steps} pas${isHome(o.to) ? ' → maison' : o.piste ? ' · passe devant sa maison' : ''}${capLabel(o.captures)}`,
  };
}

/** Tous les coups possibles avec une carte donnée (hors mode 7 en cours). */
export function cardActions(state, seat, card) {
  const b = state.board;
  const pw = POWERS[cardRank(card)];
  const cs = controlledSeat(b, seat);
  const out = [];
  if (!pw) return out;

  if (pw.enter) {
    const i = b.pawns[cs].indexOf(BASE);
    if (i >= 0) {
      const res = simEnter(b, cs, i);
      if (res)
        out.push({
          key: `enter|${card}`,
          type: 'enter',
          card,
          pawn: [cs, i],
          steps: 0,
          ...res,
          label: `Sortir un pion${capLabel(res.captures)}`,
        });
    }
  }
  if (pw.move) {
    for (let i = 0; i < PAWNS; i++) {
      // Quand le compte tombe juste, deux coups : entrer dans la maison, ou passer devant (clé « |piste »).
      for (const { res, piste } of forwardOptions(b, cs, i, pw.move, 'normal'))
        out.push({
          key: `move|${card}|${ref(cs, i)}${piste ? '|piste' : ''}`,
          type: 'move',
          card,
          pawn: [cs, i],
          steps: pw.move,
          ...res,
          label: `Avancer de ${pw.move}${isHome(res.to) ? ' → maison' : piste ? ' · passe devant sa maison' : ''}${capLabel(res.captures)}`,
        });
    }
  }
  if (pw.back) {
    for (let i = 0; i < PAWNS; i++) {
      const res = simBackward(b, cs, i, pw.back);
      if (res)
        out.push({
          key: `move|${card}|${ref(cs, i)}`,
          type: 'move',
          card,
          pawn: [cs, i],
          steps: -pw.back,
          ...res,
          label: `Reculer de ${pw.back}${capLabel(res.captures)}`,
        });
    }
  }
  if (pw.swap) {
    for (let i = 0; i < PAWNS; i++)
      for (let os = 0; os < SEATS; os++)
        for (let oi = 0; oi < PAWNS; oi++)
          if (canSwap(b, cs, i, os, oi))
            out.push({
              key: `swap|${card}|${ref(cs, i)}|${ref(os, oi)}`,
              type: 'swap',
              card,
              pawn: [cs, i],
              with: [os, oi],
              label: `Échanger avec un pion de {p${os}}`,
            });
  }
  if (pw.seven) {
    for (const o of sevenOptions(b, seat, pw.seven, [], state.options)) out.push(sevenAction(card, o));
  }
  return out;
}

/**
 * Le joueur ne pourra plus rien jouer de toute la donne : aucun pion sur la piste, et personne ne pourra
 * lui en sortir un (il ne joue pas pour son partenaire, et son partenaire ne joue pas ses pions).
 * Un joueur seulement gêné un moment (un pion devant lui) n'est pas dans ce cas.
 */
export function cannotPlayThisDeal(b, seat) {
  return controlledSeat(b, seat) === seat && controlledSeat(b, partnerOf(seat)) !== seat && !b.pawns[seat].some(isTrack);
}

/** Liste des coups légaux du joueur `seat` (vide si ce n'est pas son tour). */
export function legalActions(state, seat) {
  if (state.phase !== 'play' || state.turn !== seat) return [];
  if (state.seven) {
    const sv = state.seven;
    const acts = sevenOptions(state.board, seat, sv.remaining, sv.used, state.options).map((o) =>
      sevenAction(sv.card, o),
    );
    acts.push({ key: 'seven_cancel', type: 'seven_cancel', card: sv.card, label: 'Annuler le 7' });
    return acts;
  }
  const hand = state.hands[seat];
  const acts = [];
  for (const card of hand) acts.push(...cardActions(state, seat, card));
  // Après un joker, rejouer tout de suite est permis, pas obligatoire : on peut garder ses cartes pour plus tard.
  if (state.replay) return [...acts, { key: 'pass', type: 'pass', label: 'Rejouer plus tard' }];
  if (acts.length) return acts;
  // Option « toute la main » : seulement quand il ne pourra plus jouer de la donne ; sinon une carte.
  if (state.options.blockedHand === 'all' && cannotPlayThisDeal(state.board, seat))
    return [{ key: 'discard_all', type: 'discard_all', label: 'Défausser toute ma main' }];
  return hand.map((card) => ({ key: `discard|${card}`, type: 'discard', card, label: 'Défausser cette carte' }));
}

// ---------------------------------------------------------------------------
// Déroulement de la partie
// ---------------------------------------------------------------------------

function addLog(state, seat, text) {
  state.log.push({ seat, text });
  if (state.log.length > 300) state.log.splice(0, state.log.length - 300);
}

export function createGame({ options = {}, seed, dealer } = {}) {
  const state = {
    options: normalizeOptions(options),
    rng: (seed ?? Math.floor(Math.random() * 2 ** 32)) >>> 0,
    board: newBoard(),
    hands: [[], [], [], []],
    deck: [],
    discard: [],
    dealer: 0,
    cycle: 0,
    dealNo: 0,
    cardsThisDeal: 0,
    phase: 'exchange',
    exchange: [null, null, null, null],
    received: [null, null, null, null],
    turn: null,
    seven: null,
    replay: false, // après un joker : le joueur peut rejouer tout de suite (ou passer)
    drawn: [null, null, null, null], // dernière carte piochée avec un joker, par joueur (pendant la donne)
    winner: null,
    lastPlay: null,
    version: 0,
    events: [],
    log: [],
  };
  state.dealer = Number.isInteger(dealer) ? mod(dealer, SEATS) : Math.floor(nextRandom(state) * SEATS);
  startDeal(state);
  return state;
}

function startDeal(state) {
  // Avec les jokers, le paquet a 54 cartes : les donnes en distribuent 52, les 2 autres servent aux pioches des jokers.
  // Classique : 5, 4, 4 cartes, puis on rebat. « Toujours 5 » : quand le paquet s'épuise, la dernière donne en a moins
  // (52 = 5 + 5 + 3) ; on rebat quand il ne reste plus de quoi donner une carte à chacun.
  const five = state.options.dealMode === 'five';
  if (five ? state.deck.length < SEATS : state.cycle === 0) {
    // Le même donneur distribue tout un paquet ; quand on le rebat, le joueur à sa gauche devient donneur.
    // Le joueur qui commence (à gauche du donneur) change donc avec lui.
    if (state.dealNo > 0) state.dealer = (state.dealer + 1) % SEATS;
    state.deck = shuffle(state, fullDeck(state.options.jokers));
    state.discard = [];
  }
  const n = five ? Math.min(5, Math.floor(state.deck.length / SEATS)) : DEAL_SIZES[state.cycle];
  state.cardsThisDeal = n;
  for (let r = 0; r < n; r++)
    for (let k = 1; k <= SEATS; k++) state.hands[(state.dealer + k) % SEATS].push(state.deck.pop());
  state.dealNo += 1;
  state.phase = 'exchange';
  state.exchange = [null, null, null, null];
  state.received = [null, null, null, null];
  state.drawn = [null, null, null, null];
  state.turn = null;
  state.seven = null;
  state.replay = false;
  state.events.push({ type: 'deal', dealNo: state.dealNo, cards: n });
  addLog(
    state,
    null,
    `Donne n°${state.dealNo} : ${n} cartes chacun (donneur : {p${state.dealer}}). Échangez une carte avec votre partenaire.`,
  );
}

/** Phase d'échange : chaque joueur donne une carte (face cachée) à son partenaire. */
export function chooseExchange(state, seat, card) {
  if (state.phase !== 'exchange') throw new RuleError("Ce n'est pas le moment d'échanger.");
  if (state.exchange[seat]) throw new RuleError('Tu as déjà choisi ta carte.');
  if (!state.hands[seat].includes(card)) throw new RuleError("Tu n'as pas cette carte.");
  state.events = [];
  state.exchange[seat] = card;
  if (state.exchange.every(Boolean)) {
    const given = state.exchange.slice();
    for (let s = 0; s < SEATS; s++) state.hands[s].splice(state.hands[s].indexOf(given[s]), 1);
    for (let s = 0; s < SEATS; s++) {
      state.hands[partnerOf(s)].push(given[s]);
      state.received[partnerOf(s)] = given[s];
    }
    state.phase = 'play';
    state.turn = (state.dealer + 1) % SEATS;
    state.events.push({ type: 'exchange' });
    addLog(state, null, `Cartes échangées. {p${state.turn}} commence.`);
  }
  state.version++;
}

function playCard(state, seat, card) {
  const hand = state.hands[seat];
  const idx = hand.indexOf(card);
  if (idx >= 0) hand.splice(idx, 1);
  state.discard.push(card);
  state.lastPlay = { seat, card };
}

function checkWin(state) {
  for (const s of [0, 1]) {
    if (teamDone(state.board, s)) {
      state.winner = teamOf(s);
      state.phase = 'over';
      state.turn = null;
      state.seven = null;
      state.events.push({ type: 'win', team: state.winner });
      addLog(state, null, `Victoire de l'équipe {p${s}} et {p${partnerOf(s)}} !`);
      return true;
    }
  }
  return false;
}

/**
 * Joker : le joueur pioche une carte du paquet en cours (les 2 cartes que les donnes laissent dans le paquet
 * suffisent toujours), puis il peut rejouer tout de suite ou garder ses cartes pour plus tard.
 */
function jokerDraw(state, seat) {
  const card = state.deck.length ? state.deck.pop() : null;
  if (card) {
    state.hands[seat].push(card);
    state.drawn[seat] = card;
  }
  state.replay = true;
  state.events.push({ type: 'draw', seat, count: card ? 1 : 0 });
  addLog(
    state,
    seat,
    card
      ? `{p${seat}} pioche une carte et peut rejouer tout de suite ou plus tard.`
      : `Le paquet est vide : {p${seat}} ne pioche rien, mais peut rejouer tout de suite ou plus tard.`,
  );
}

function endTurn(state) {
  state.replay = false;
  if (checkWin(state)) return;
  for (let k = 1; k <= SEATS; k++) {
    const s = (state.turn + k) % SEATS;
    if (state.hands[s].length > 0) {
      state.turn = s;
      return;
    }
  }
  // Plus personne n'a de cartes : nouvelle donne (le donneur ne change que quand le paquet est rebattu).
  state.cycle = (state.cycle + 1) % DEAL_SIZES.length;
  startDeal(state);
}

function moveText(seat, cs, a) {
  let t = '';
  if (a.type === 'enter') t = 'sort un pion';
  else if (a.steps < 0) t = `recule de ${-a.steps}`;
  else t = `avance de ${a.steps}`;
  if (cs !== seat) t += ` (pion de {p${cs}})`;
  if (isHome(a.to)) t += ' et rentre à la maison';
  else if (a.key.endsWith('|piste')) t += ' en passant devant sa maison';
  if (a.captures.length) t += ` et mange ${a.captures.map(([s]) => `{p${s}}`).join(', ')}`;
  return t;
}

/** Joue le coup identifié par `key` pour le joueur `seat`. Lève RuleError si le coup est illégal. */
export function applyAction(state, seat, key) {
  const actions = legalActions(state, seat);
  const a = actions.find((x) => x.key === key);
  if (!a) throw new RuleError(state.turn === seat ? 'Coup impossible.' : "Ce n'est pas ton tour.");
  state.events = [];
  const b = state.board;

  switch (a.type) {
    case 'enter':
    case 'move': {
      const [s, i] = a.pawn;
      const from = b.pawns[s][i];
      const capFrom = a.captures.map(([cs, ci]) => b.pawns[cs][ci]);
      playCard(state, seat, a.card);
      applySim(b, s, i, a, a.type === 'enter');
      state.events.push({ type: 'move', pawn: a.pawn, from, path: a.path });
      a.captures.forEach((c, k) => state.events.push({ type: 'capture', pawn: c, from: capFrom[k] }));
      addLog(state, seat, `{p${seat}} joue ${rankWord(cardRank(a.card))} : ${moveText(seat, s, a)}.`);
      if (cardRank(a.card) === JOKER) {
        // Le joker ne termine pas le tour : on pioche, puis on rejoue tout de suite ou plus tard.
        if (!checkWin(state)) jokerDraw(state, seat);
        break;
      }
      endTurn(state);
      break;
    }
    case 'pass': {
      state.events.push({ type: 'pass', seat });
      addLog(state, seat, `{p${seat}} garde ses cartes pour plus tard.`);
      endTurn(state);
      break;
    }
    case 'swap': {
      const [s, i] = a.pawn;
      const [os, oi] = a.with;
      const aFrom = b.pawns[s][i];
      const bFrom = b.pawns[os][oi];
      playCard(state, seat, a.card);
      applySwap(b, s, i, os, oi);
      state.events.push({ type: 'swap', a: a.pawn, b: a.with, aFrom, bFrom });
      const who = s === seat ? '' : ` (pion de {p${s}})`;
      addLog(state, seat, `{p${seat}} joue un Valet : échange un pion${who} avec un pion de {p${os}}.`);
      endTurn(state);
      break;
    }
    case 'seven': {
      if (!state.seven) {
        state.seven = { card: a.card, remaining: 7, used: [], snapshot: cloneBoard(b) };
        state.lastPlay = { seat, card: a.card };
      }
      const [s, i] = a.pawn;
      const from = b.pawns[s][i];
      const capFrom = a.captures.map(([cs, ci]) => b.pawns[cs][ci]);
      applySim(b, s, i, a, false);
      state.seven.remaining -= a.steps;
      state.seven.used.push(a.pawn.slice());
      state.events.push({ type: 'move', pawn: a.pawn, from, path: a.path });
      a.captures.forEach((c, k) => state.events.push({ type: 'capture', pawn: c, from: capFrom[k] }));
      const rest = state.seven.remaining;
      addLog(
        state,
        seat,
        `{p${seat}} joue le 7 : ${moveText(seat, s, { ...a, type: 'move' })}${rest ? ` (reste ${rest})` : ''}.`,
      );
      if (rest === 0 || teamDone(b, seat)) {
        const card = state.seven.card;
        state.seven = null;
        playCard(state, seat, card);
        endTurn(state);
      }
      break;
    }
    case 'seven_cancel': {
      state.board = state.seven.snapshot;
      state.seven = null;
      state.events.push({ type: 'reset' });
      addLog(state, seat, `{p${seat}} annule son 7.`);
      break;
    }
    case 'discard': {
      playCard(state, seat, a.card);
      state.lastPlay = null;
      state.events.push({ type: 'discard', seat, count: 1 });
      addLog(state, seat, `{p${seat}} ne peut rien jouer et défausse une carte.`);
      endTurn(state);
      break;
    }
    case 'discard_all': {
      const n = state.hands[seat].length;
      state.discard.push(...state.hands[seat]);
      state.hands[seat] = [];
      state.events.push({ type: 'discard', seat, count: n });
      addLog(state, seat, `{p${seat}} ne peut rien jouer et défausse sa main (${n} cartes).`);
      endTurn(state);
      break;
    }
    default:
      throw new RuleError('Coup inconnu.');
  }
  state.version++;
  return a;
}

// ---------------------------------------------------------------------------
// Vues envoyées aux clients
// ---------------------------------------------------------------------------

export function publicState(state, logCount = 40) {
  return {
    version: state.version,
    phase: state.phase,
    dealNo: state.dealNo,
    cardsThisDeal: state.cardsThisDeal,
    dealer: state.dealer,
    turn: state.turn,
    pawns: state.board.pawns.map((a) => a.slice()),
    fresh: state.board.fresh.map((a) => a.slice()),
    controlled: [0, 1, 2, 3].map((s) => controlledSeat(state.board, s)),
    handCounts: state.hands.map((h) => h.length),
    exchanged: state.exchange.map(Boolean),
    seven: state.seven
      ? { card: state.seven.card, remaining: state.seven.remaining, used: state.seven.used.map((u) => u.slice()) }
      : null,
    replay: state.replay,
    lastPlay: state.lastPlay,
    deckCount: state.deck.length,
    deckSize: deckSize(state.options),
    discardCount: state.discard.length,
    winner: state.winner,
    options: { ...state.options },
    events: state.events,
    log: state.log.slice(-logCount),
  };
}

export function privateState(state, seat) {
  return {
    seat,
    hand: sortHand(state.hands[seat]),
    exchangeCard: state.exchange[seat],
    received: state.received[seat],
    drawn: state.drawn[seat],
    actions: legalActions(state, seat),
  };
}
