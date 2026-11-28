/**
 * Enregistre des parties jouées au hasard par le moteur JavaScript (server/src/engine.js) :
 * à chaque coup, la liste exacte des coups légaux, le coup choisi et un résumé de l'état,
 * ainsi que les décisions déterministes du bot (carte donnée au partenaire, évaluation du plateau).
 * godot/tests/engine_check.gd rejoue ces parties avec le moteur GDScript et compare tout.
 *
 *   node godot/tests/make_traces.mjs [fichier.json] [parties] [coups]
 */
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import * as E from '../../server/src/engine.js';
import { botPlan, botExchange, evaluate } from '../../server/src/bot.js';

const here = path.dirname(fileURLToPath(import.meta.url));
const out = process.argv[2] || path.join(here, 'traces.json');
const GAMES = Number(process.argv[3]) || 24;
const MAX_STEPS = Number(process.argv[4]) || 1500;

function rng(seed) {
  let a = seed >>> 0;
  return () => {
    a = (a + 0x6d2b79f5) >>> 0;
    let t = a;
    t = Math.imul(t ^ (t >>> 15), t | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

/** Résumé de l'état : même format que digest() dans engine_check.gd. */
export function digest(st) {
  const b = st.board;
  const last = st.log.length ? st.log[st.log.length - 1].text : '';
  return [
    st.phase,
    st.turn ?? '-',
    st.dealer,
    st.dealNo,
    st.cycle,
    st.cardsThisDeal,
    st.version,
    st.deck.length,
    st.discard.length,
    b.pawns.map((r) => r.join(',')).join(';'),
    b.fresh.map((r) => r.map((f) => (f ? 1 : 0)).join('')).join(';'),
    st.hands.map((h) => h.join(' ')).join('/'),
    st.exchange.map((e) => e ?? '-').join(' '),
    st.received.map((e) => e ?? '-').join(' '),
    st.seven ? `${st.seven.card}:${st.seven.remaining}:${st.seven.used.map((u) => u.join('.')).join(',')}` : '-',
    st.replay ? 'rejoue' : '-',
    st.drawn.map((e) => e ?? '-').join(' '),
    st.lastPlay ? `${st.lastPlay.seat}:${st.lastPlay.card}` : '-',
    st.winner ?? '-',
    st.events.map((e) => e.type).join(','),
    last,
    st.log.length ? msgKey(st.log[st.log.length - 1].m) : '',
  ].join('|');
}

/** Message traduisible du journal en texte (même format que _msg_key() dans engine_check.gd). */
function msgKey(m) {
  if (m === null || typeof m !== 'object') return String(m);
  return `${m.tpl}(${m.args.map(msgKey).join(', ')})`;
}

/** Un coup légal en texte : même format que action_text() dans engine_check.gd. */
export function actionText(a) {
  return [
    a.key,
    a.type,
    a.card ?? '',
    a.pawn ? a.pawn.join('.') : '',
    a.with ? a.with.join('.') : '',
    a.steps ?? '',
    a.to ?? '',
    (a.path || []).join(','),
    (a.captures || []).map((c) => c.join('.')).join(','),
    a.label,
  ].join('>');
}

/** Même générateur que nextRandom() du moteur (et E.next_random côté Godot) : les bots tirent la même suite. */
function seeded(seed) {
  const st = { rng: seed >>> 0 };
  return () => {
    let t = (st.rng = (st.rng + 0x6d2b79f5) >>> 0);
    t = Math.imul(t ^ (t >>> 15), t | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}
const LEVELS = ['fort', 'moyen', 'facile'];

const games = [];
for (let g = 0; g < GAMES; g++) {
  // Une partie sur huit garde les règles de la table par défaut : les deux moteurs doivent avoir les mêmes.
  const options =
    g % 8 === 7
      ? {}
      : {
          blockedHand: g & 2 ? 'all' : 'one',
          sevenEatsTeam: !(g & 4),
          dealMode: g & 8 ? 'five' : 'classic',
          jokers: g % 3 === 2, // une partie sur trois avec les 2 jokers (pioche, rejouer tout de suite ou plus tard)
          eater: g % 5 < 2 ? 'K' : '7', // règle classique : le Roi mange tout sur son passage, le 7 à l'arrivée
          swapOwn: g % 7 < 3, // le Valet peut aussi échanger deux de ses propres pions
        };
  const seed = 1000 + g * 7919;
  const dealer = g % 4;
  const pick = rng(seed ^ 0x5bd1e995);
  // Une partie sur deux est jouée surtout par les bots, à tour de rôle fort, moyen, facile, avec un hasard
  // reproductible (botSeed) : le bot Godot doit faire exactement les mêmes choix.
  const level = LEVELS[Math.floor(g / 2) % LEVELS.length];
  const botSeed = seed * 31 + 7;
  const botRandom = seeded(botSeed);
  const st = E.createGame({ options, seed, dealer });
  const steps = [];
  for (let n = 0; n < MAX_STEPS && st.phase !== 'over'; n++) {
    if (st.phase === 'exchange') {
      const seat = [0, 1, 2, 3].find((s) => !st.exchange[s]);
      const hand = st.hands[seat];
      const bx = g % 2 === 1 ? botExchange(st, seat, level, botRandom) : botExchange(st, seat);
      const card = g % 2 === 1 ? bx : hand[Math.floor(pick() * hand.length)];
      E.chooseExchange(st, seat, card);
      steps.push({ s: seat, x: card, bx, d: digest(st) });
      continue;
    }
    const seat = st.turn;
    const acts = E.legalActions(st, seat);
    let key;
    let byBot = 0;
    if (g % 2 === 1 && pick() < 0.9) {
      // Une partie sur deux est jouée surtout par le bot, pour aller jusqu'à la victoire (pions rentrés, partenaire joué…).
      key = botPlan(st, seat, botRandom, level)[0];
      byBot = 1;
    } else {
      let choices = acts.filter((a) => a.type !== 'seven_cancel');
      if (acts.some((a) => a.type === 'seven_cancel') && pick() < 0.06) choices = acts.filter((a) => a.type === 'seven_cancel');
      key = choices[Math.floor(pick() * choices.length)].key;
    }
    E.applyAction(st, seat, key);
    steps.push({ s: seat, k: key, b: byBot, a: acts.map(actionText), d: digest(st), ev: [evaluate(st.board, 0), evaluate(st.board, 1)] });
  }
  games.push({ options, seed, dealer, level: g % 2 === 1 ? level : 'fort', botSeed: g % 2 === 1 ? botSeed : 0, steps });
}

fs.writeFileSync(out, JSON.stringify(games));
const total = games.reduce((n, g) => n + g.steps.length, 0);
const won = games.filter((g) => g.steps.at(-1).d.startsWith('over|')).length;
console.log(`${games.length} parties (${won} jusqu'à la victoire), ${total} coups enregistrés dans ${out}`);
