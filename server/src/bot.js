/**
 * IA simple pour remplir les places vides (et piloter un joueur déconnecté).
 * Elle évalue chaque coup légal en simulant le plateau obtenu :
 * progression de son équipe − progression adverse − pions exposés + valeur des cartes gardées.
 * Comme un joueur, un bot ne voit que ses propres cartes et le plateau (ni les autres mains, ni le paquet).
 */
import * as E from './engine.js';

/**
 * Niveaux des bots. « fort » joue toujours le meilleur coup qu'il voit. « moyen » et « facile » se trompent :
 * leurs estimations sont plus floues (bruit ajouté aux scores) et ils jouent parfois un coup au hasard
 * (étourderie) ; le bot facile donne aussi une carte au hasard à son partenaire.
 */
export const BOT_LEVELS = Object.freeze({
  facile: Object.freeze({ noise: 30, blunder: 0.3, exchangeNoise: 0, randomExchange: true }),
  moyen: Object.freeze({ noise: 10, blunder: 0.1, exchangeNoise: 8, randomExchange: false }),
  fort: Object.freeze({ noise: 0.6, blunder: 0, exchangeNoise: 0, randomExchange: false }),
});
export const BOT_LEVEL_NAMES = Object.freeze(['facile', 'moyen', 'fort']);
export const DEFAULT_BOT_LEVEL = 'moyen';
const levelOf = (level) => BOT_LEVELS[level] ?? BOT_LEVELS.fort;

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
    case E.JOKER:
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

const isEntryCard = (c) => ['A', 'K', E.JOKER].includes(E.cardRank(c));
const SEVEN_KEEP = 6;
/** Un joker vaut plus que son meilleur coup immédiat : il fait aussi piocher une carte et rejouer. */
const JOKER_KEEP = 8;

/** Le joueur a-t-il un pion sur la piste (sinon seuls un As, un Roi ou un joker lui permettent de jouer) ? */
function hasPawnOnTrack(b, seat) {
  return b.pawns[E.controlledSeat(b, seat)].some(E.isTrack);
}

/** Coincé : aucun pion sur la piste, mais des pions à sortir de l'enclos. */
function isStuck(b, seat) {
  return !hasPawnOnTrack(b, seat) && b.pawns[E.controlledSeat(b, seat)].includes(E.BASE);
}

/**
 * Ce que `card` rapporterait à l'équipe de `seat` si `seat` la jouait maintenant (meilleur coup),
 * ou null si elle ne permet aucun coup (carte morte pour lui).
 */
export function cardGain(board, options, seat, card) {
  const acts = E.cardActions({ board, options }, seat, card);
  if (!acts.length) return null;
  const before = evaluate(board, seat);
  let best = -Infinity;
  for (const a of acts) {
    if (a.type === 'seven') {
      // Le meilleur plan du 7 couvre toutes ses répartitions.
      best = Math.max(best, bestSevenPlan(board, seat, card, 7, [], options).score);
      break;
    }
    const nb = E.cloneBoard(board);
    E.applyActionToBoard(nb, a);
    best = Math.max(best, evaluate(nb, seat));
  }
  return best - before;
}

/**
 * Carte donnée au partenaire pendant l'échange : celle qui l'aide le plus en nous coûtant le moins.
 * Un partenaire coincé (aucun pion sur la piste) ne peut jouer qu'avec un As, un Roi ou un joker : il en
 * reçoit un dès qu'on en a, même le seul (plutôt l'As, puis le Roi : le joker, qui fait rejouer, se garde).
 */
export function botExchange(state, seat, level = 'fort', random = Math.random) {
  const cfg = levelOf(level);
  const b = state.board;
  const opts = state.options;
  const hand = state.hands[seat];
  if (cfg.randomExchange) return hand[Math.floor(random() * hand.length)];
  const partner = E.partnerOf(seat);
  const partnerSeat = E.controlledSeat(b, partner);
  const partnerStuck = isStuck(b, partner);
  const entries = hand.filter(isEntryCard);
  if (partnerStuck && entries.length)
    return entries.find((c) => E.cardRank(c) === 'A') ?? entries.find((c) => E.cardRank(c) === 'K') ?? entries[0];

  // Partenaire coincé sans qu'on puisse le sortir : aucune carte ne lui sert pour l'instant (un 7 ou une
  // capture devant sa case départ ne lui servent à rien sans pion sorti). Seul un 4 prépare vraiment la
  // suite : une fois sorti, il recule de 4 juste devant sa maison.
  let partnerBoard = b;
  let partnerWeight = 1;
  if (partnerStuck) {
    const i = b.pawns[partnerSeat].indexOf(E.BASE);
    const res = E.simEnter(b, partnerSeat, i);
    if (res) {
      partnerBoard = E.cloneBoard(b);
      E.applySim(partnerBoard, partnerSeat, i, res, true);
      partnerWeight = 0.5;
    }
  }
  const meStuck = isStuck(b, seat);
  let best = hand[0];
  let bestScore = -Infinity;
  for (const c of hand) {
    const rank = E.cardRank(c);
    const forPartner = partnerStuck && rank !== '4' ? null : cardGain(partnerBoard, opts, partner, c);
    const forMe = cardGain(b, opts, seat, c);
    // Le 7 vaut plus que son meilleur coup immédiat (il se répartit), le joker aussi (il fait rejouer) :
    // on ne les donne que s'ils servent vraiment.
    const keep = forMe === null ? 0 : rank === '7' ? SEVEN_KEEP : rank === E.JOKER ? JOKER_KEEP : 0;
    let score = partnerWeight * (forPartner ?? -3) - 0.9 * ((forMe ?? -3) + keep);
    // Coincés nous-mêmes avec une seule carte de sortie : on la garde.
    if (meStuck && isEntryCard(c) && entries.length === 1) score -= 40;
    if (cfg.exchangeNoise) score += random() * cfg.exchangeNoise;
    if (score > bestScore) {
      bestScore = score;
      best = c;
    }
  }
  return best;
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
        // Entrer dans la maison, ou passer devant (clé « |piste ») quand le compte tombe juste.
        for (const { res, piste } of E.forwardOptions(b, cs, i, k, mode)) {
          const nb = E.cloneBoard(b);
          E.applySim(nb, cs, i, res, false);
          keys.push(`seven|${card}|${cs}.${i}|${k}${piste ? '|piste' : ''}`);
          rec(nb, rem - k, [...usedList, [cs, i]]);
          keys.pop();
        }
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
export function botPlan(state, seat, random = Math.random, level = 'fort') {
  const cfg = levelOf(level);
  const actions = E.legalActions(state, seat);
  if (!actions.length) return [];
  const b = state.board;
  if (actions[0].type === 'discard_all') return ['discard_all'];
  // Étourderie (niveaux facile et moyen) : un coup au hasard parmi les coups possibles.
  if (cfg.blunder > 0 && random() < cfg.blunder) {
    const playable = actions.filter((a) => a.type !== 'seven_cancel');
    return [playable[Math.floor(random() * playable.length)].key];
  }
  if (state.seven) {
    const plan = bestSevenPlan(b, seat, state.seven.card, state.seven.remaining, state.seven.used, state.options);
    return plan.keys.length ? plan.keys : [actions[0].key];
  }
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
    } else if (a.type === 'pass') {
      // Après un joker : garder ses cartes pour plus tard, si aucun coup ne vaut ce qu'il coûte.
      score = evaluate(b, seat);
      keys = [a.key];
    } else {
      const nb = E.cloneBoard(b);
      E.applyActionToBoard(nb, a);
      score = evaluate(nb, seat) - cardCost(b, seat, E.cardRank(a.card));
      keys = [a.key];
    }
    score += random() * cfg.noise;
    if (score > bestScore) {
      bestScore = score;
      bestKeys = keys;
    }
  }
  return bestKeys;
}
