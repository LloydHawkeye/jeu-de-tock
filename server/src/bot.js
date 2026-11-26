/**
 * IA simple pour remplir les places vides (et piloter un joueur déconnecté).
 * Elle évalue chaque coup légal en simulant le plateau obtenu :
 * progression de son équipe − progression adverse − pions exposés + valeur des cartes gardées.
 */
import * as E from './engine.js';

function pawnValue(b, s, i) {
  const p = b.pawns[s][i];
  if (p === E.BASE) return 0;
  if (E.isHome(p)) return 115 + (p - E.HOME) * 4; // plus profond = mieux (on remplit par le fond)
  const toPieu = E.mod(E.PIEU_REL - E.rel(s, p), E.TRACK);
  let v = 20 + (E.PIEU_REL - toPieu); // 20 (vient de sortir) … 90 (devant sa maison)
  if (b.fresh[s][i]) v += 4; // protégé
  return v;
}

function threatCount(b, s, i, team) {
  const p = b.pawns[s][i];
  if (!E.isTrack(p) || b.fresh[s][i]) return 0;
  let threats = 0;
  for (let os = 0; os < E.SEATS; os++) {
    if (E.teamOf(os) === team) continue;
    for (let oi = 0; oi < E.PAWNS; oi++) {
      const q = b.pawns[os][oi];
      if (!E.isTrack(q)) continue;
      const d = E.mod(p - q, E.TRACK); // l'adversaire est d cases derrière
      if (d >= 1 && d <= 13 && d !== 11) threats += d <= 7 ? 1.2 : 1;
      if (E.mod(q - p, E.TRACK) === 4) threats += 0.8; // un 4 adverse peut reculer dessus
    }
    if (p === E.startOf(os) && b.pawns[os].includes(E.BASE)) threats += 1.5; // sortie adverse
  }
  return Math.min(threats, 3);
}

/** Score du plateau du point de vue de l'équipe de `seat`. */
export function evaluate(b, seat) {
  const team = E.teamOf(seat);
  let score = 0;
  for (let s = 0; s < E.SEATS; s++) {
    const mine = E.teamOf(s) === team;
    for (let i = 0; i < E.PAWNS; i++) {
      const v = pawnValue(b, s, i);
      const risk = threatCount(b, s, i, E.teamOf(s)) * v * 0.12;
      score += mine ? v - risk : -(v - risk * 0.5);
    }
  }
  if (E.teamDone(b, seat)) score += 10000;
  return score;
}

function cardCost(b, seat, rank) {
  const cs = E.controlledSeat(b, seat);
  const inBase = b.pawns[cs].filter((p) => p === E.BASE).length;
  switch (rank) {
    case 'A':
    case 'K':
      return inBase ? 7 : 1.5;
    case '7':
      return 4;
    case '4':
      return 3;
    case 'J':
      return 2;
    default:
      return 0;
  }
}

/** Carte donnée au partenaire pendant l'échange. */
export function botExchange(state, seat) {
  const b = state.board;
  const hand = state.hands[seat];
  const mineInBase = b.pawns[E.controlledSeat(b, seat)].filter((p) => p === E.BASE).length;
  const partnerInBase = b.pawns[E.controlledSeat(b, E.partnerOf(seat))].filter((p) => p === E.BASE).length;
  const entries = hand.filter((c) => ['A', 'K'].includes(E.cardRank(c)));
  if (partnerInBase > 0 && (entries.length >= 2 || (entries.length === 1 && mineInBase === 0))) return entries[0];
  const keep = (c) => {
    const r = E.cardRank(c);
    if (r === 'A' || r === 'K') return mineInBase ? 10 : 4;
    if (r === '7') return 8;
    if (r === '4') return 6;
    if (r === 'J') return 5;
    return 1 + (Number(r) || 12) / 20;
  };
  return hand.slice().sort((x, y) => keep(x) - keep(y))[0];
}

/** Meilleure façon de répartir un 7 : renvoie {score, keys}. */
export function bestSevenPlan(board, seat, card, remaining, used, opts) {
  const mode = E.sevenMode(opts);
  let best = { score: -Infinity, keys: [] };
  const keys = [];
  const rec = (b, rem, usedList) => {
    if (rem === 0 || E.teamDone(b, seat)) {
      const sc = evaluate(b, seat);
      if (sc > best.score) best = { score: sc, keys: keys.slice() };
      return;
    }
    const cs = E.controlledSeat(b, seat);
    for (let i = 0; i < E.PAWNS; i++) {
      if (usedList.some(([s, j]) => s === cs && j === i)) continue;
      for (let k = 1; k <= rem; k++) {
        const res = E.simForward(b, cs, i, k, mode);
        if (!res) continue;
        const nb = E.cloneBoard(b);
        E.applySim(nb, cs, i, res, false);
        keys.push(`seven|${card}|${cs}.${i}|${k}`);
        rec(nb, rem - k, [...usedList, [cs, i]]);
        keys.pop();
      }
    }
  };
  rec(board, remaining, used);
  return best;
}

/**
 * Plan du bot pour son tour : une liste de clés d'actions à jouer dans l'ordre
 * (plusieurs clés seulement pour un 7 réparti entre plusieurs pions).
 */
export function botPlan(state, seat, random = Math.random) {
  const actions = E.legalActions(state, seat);
  if (!actions.length) return [];
  const b = state.board;
  if (state.seven) {
    const plan = bestSevenPlan(b, seat, state.seven.card, state.seven.remaining, state.seven.used, state.options);
    return plan.keys.length ? plan.keys : [actions[0].key];
  }
  if (actions[0].type === 'discard_all') return ['discard_all'];
  if (actions[0].type === 'discard') {
    let best = actions[0];
    let bestCost = Infinity;
    for (const a of actions) {
      const c = cardCost(b, seat, E.cardRank(a.card)) + random() * 0.1;
      if (c < bestCost) {
        bestCost = c;
        best = a;
      }
    }
    return [best.key];
  }
  let bestKeys = [actions[0].key];
  let bestScore = -Infinity;
  const sevenDone = new Set();
  for (const a of actions) {
    let score;
    let keys;
    if (a.type === 'seven') {
      if (sevenDone.has(a.card)) continue;
      sevenDone.add(a.card);
      const plan = bestSevenPlan(b, seat, a.card, 7, [], state.options);
      if (!plan.keys.length) continue;
      score = plan.score - cardCost(b, seat, '7');
      keys = plan.keys;
    } else {
      const nb = E.cloneBoard(b);
      E.applyActionToBoard(nb, a);
      score = evaluate(nb, seat) - cardCost(b, seat, E.cardRank(a.card));
      keys = [a.key];
    }
    score += random() * 0.6;
    if (score > bestScore) {
      bestScore = score;
      bestKeys = keys;
    }
  }
  return bestKeys;
}
