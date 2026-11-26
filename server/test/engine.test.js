import test from 'node:test';
import assert from 'node:assert/strict';
import * as E from '../src/engine.js';
import { botPlan, botExchange } from '../src/bot.js';

const { BASE, HOME } = E;

/** Partie en phase de jeu, plateau vide, au tour de `turn`, avec les mains données. */
function setup({ hands = [[], [], [], []], turn = 0, options = {} } = {}) {
  const st = E.createGame({ seed: 1, dealer: 3, options });
  st.board = E.newBoard();
  st.hands = hands.map((h) => h.slice());
  st.phase = 'play';
  st.turn = turn;
  st.exchange = [null, null, null, null];
  return st;
}
const place = (st, s, i, pos, fresh = false) => {
  st.board.pawns[s][i] = pos;
  st.board.fresh[s][i] = fresh;
};
const abs = (s, r) => E.mod(E.startOf(s) + r, E.TRACK);
const keys = (st, seat = st.turn) => E.legalActions(st, seat).map((a) => a.key);
const find = (st, pred, seat = st.turn) => E.legalActions(st, seat).find(pred);

test('géométrie : 72 cases, pieu 2 cases avant la case départ', () => {
  assert.equal(E.TRACK, 72);
  assert.equal(E.pieuOf(0), 70);
  assert.equal(E.pieuOf(1), 16);
  assert.equal(E.startOf(2), 36);
});

test('As/Roi sortent un pion sur la case départ, protégé', () => {
  const st = setup({ hands: [['AS'], [], [], []] });
  const a = find(st, (x) => x.type === 'enter');
  assert.ok(a);
  E.applyAction(st, 0, a.key);
  assert.equal(st.board.pawns[0][0], 0);
  assert.equal(st.board.fresh[0][0], true);
});

test('on ne sort pas si un de ses pions est déjà sur la case départ', () => {
  const st = setup({ hands: [['KS'], [], [], []] });
  place(st, 0, 0, 0, true);
  assert.ok(!keys(st).some((k) => k.startsWith('enter')));
});

test('sortir mange le pion adverse posé sur notre case départ', () => {
  const st = setup({ hands: [['AH'], [], [], []] });
  place(st, 1, 0, 0);
  const a = find(st, (x) => x.type === 'enter');
  assert.deepEqual(a.captures, [[1, 0]]);
  E.applyAction(st, 0, a.key);
  assert.equal(st.board.pawns[1][0], BASE);
});

test('déplacement normal : saute les pions, mange à l’arrivée (adversaire et partenaire)', () => {
  const st = setup({ hands: [['8S'], [], [], []] });
  place(st, 0, 0, 10);
  place(st, 1, 0, 12); // sauté
  place(st, 2, 0, 18); // partenaire sur la case d'arrivée
  const a = find(st, (x) => x.type === 'move');
  assert.equal(a.to, 18);
  assert.deepEqual(a.captures, [[2, 0]]);
  E.applyAction(st, 0, a.key);
  assert.equal(st.board.pawns[1][0], 12);
  assert.equal(st.board.pawns[2][0], BASE);
});

test('on ne peut pas s’arrêter sur son propre pion', () => {
  const st = setup({ hands: [['3S'], [], [], []] });
  place(st, 0, 0, 10);
  place(st, 0, 1, 13);
  const acts = E.legalActions(st, 0).filter((a) => a.type === 'move');
  assert.deepEqual(
    acts.map((a) => a.pawn[1]),
    [1],
  );
});

test('un pion fraîchement sorti bloque tout le monde et ne peut pas être mangé', () => {
  const st = setup({ hands: [['5S', '4S'], [], [], []] });
  place(st, 1, 0, E.startOf(1), true); // case 18, protégé
  place(st, 0, 0, 15);
  // 5 : 15 → 20 passerait par 18 ⇒ interdit ; 4 en arrière depuis 20 aussi.
  assert.ok(!keys(st).includes('move|5S|0.0'));
  place(st, 0, 0, 13);
  assert.ok(!keys(st).includes('move|5S|0.0'), 'atterrir dessus est interdit');
  place(st, 0, 0, 20);
  assert.ok(!keys(st).includes('move|4S|0.0'), 'reculer par-dessus est interdit');
});

test('la protection disparaît dès que le pion a bougé, même s’il revient', () => {
  const st = setup({ hands: [['4S'], [], [], ['8S']], turn: 3 });
  place(st, 0, 0, 4); // pion rouge revenu sur la case 4… puis recule sur sa case départ
  st.turn = 0;
  E.applyAction(st, 0, 'move|4S|0.0');
  assert.equal(st.board.pawns[0][0], 0);
  assert.equal(st.board.fresh[0][0], false);
  place(st, 3, 0, 66);
  st.turn = 3;
  const a = find(st, (x) => x.type === 'move', 3);
  assert.equal(a.to, 2, 'Vert passe par-dessus le pion rouge non protégé');
});

test('entrée en maison au compte exact (pieu 2 cases avant le départ)', () => {
  const st = setup({ hands: [['3S', '6H', '8D'], [], [], []] });
  place(st, 0, 0, abs(0, 68)); // après un 4 à reculons depuis la case départ
  const k = (c) => find(st, (x) => x.card === c);
  assert.equal(k('3S').to, HOME + 0);
  assert.equal(k('6H').to, HOME + 3);
  // 8 : dépasse la maison ⇒ refait un tour : 68 + 8 = 76 → case relative 4
  assert.equal(k('8D').to, abs(0, 4));
});

test('pas de saut dans la maison : si la maison bloque, le pion continue sur l’anneau', () => {
  const st = setup({ hands: [['2S'], [], [], []] });
  place(st, 0, 0, E.pieuOf(0));
  place(st, 0, 1, HOME + 0);
  const a = find(st, (x) => x.pawn[1] === 0);
  assert.equal(a.to, abs(0, 72)); // case départ (relative 0)
  const b = find(st, (x) => x.pawn[1] === 1);
  assert.equal(b.to, HOME + 2);
});

test('le 4 recule, jamais dans la maison, et pas depuis la maison', () => {
  const st = setup({ hands: [['4C'], [], [], []] });
  place(st, 0, 0, 0, true);
  place(st, 0, 1, HOME + 1);
  const acts = E.legalActions(st, 0);
  assert.equal(acts.length, 1);
  assert.equal(acts[0].to, 68);
});

test('Valet : échange avec un autre pion, pas les protégés, pas maison/enclos', () => {
  const st = setup({ hands: [['JS'], [], [], []] });
  place(st, 0, 0, 5);
  place(st, 0, 1, 7);
  place(st, 1, 0, 30);
  place(st, 2, 0, E.startOf(2), true); // protégé
  place(st, 3, 0, HOME + 3); // maison
  const acts = E.legalActions(st, 0);
  const pairs = acts.map((a) => `${a.pawn.join('.')}>${a.with.join('.')}`).sort();
  assert.deepEqual(pairs, ['0.0>1.0', '0.1>1.0']);
  E.applyAction(st, 0, acts[0].key);
  assert.equal(st.board.pawns[1][0], 5);
  assert.equal(st.board.pawns[0][0], 30);
});

test('le 7 mange tous les pions sur son passage (y compris son équipe)', () => {
  const st = setup({ hands: [['7S'], ['2C'], [], []] });
  place(st, 0, 0, 10);
  place(st, 1, 0, 12);
  place(st, 2, 0, 14);
  place(st, 0, 1, 17); // son propre pion, sur la case d'arrivée
  const a = find(st, (x) => x.type === 'seven' && x.pawn[1] === 0 && x.steps === 7);
  assert.deepEqual(a.captures, [
    [1, 0],
    [2, 0],
    [0, 1],
  ]);
  E.applyAction(st, 0, a.key);
  assert.equal(st.board.pawns[0][0], 17);
  assert.deepEqual([st.board.pawns[1][0], st.board.pawns[2][0], st.board.pawns[0][1]], [BASE, BASE, BASE]);
  assert.equal(st.turn, 1);
  assert.deepEqual(st.hands[0], []);
});

test('option : le 7 épargne son équipe', () => {
  const st = setup({ hands: [['7S'], [], [], []], options: { sevenEatsTeam: false } });
  place(st, 0, 0, 10);
  place(st, 1, 0, 12);
  place(st, 2, 0, 14);
  const a = find(st, (x) => x.pawn[1] === 0 && x.steps === 7);
  assert.deepEqual(a.captures, [[1, 0]]);
});

test('le 7 ne franchit pas un pion protégé', () => {
  const st = setup({ hands: [['7S'], [], [], []] });
  place(st, 0, 0, 15);
  place(st, 1, 0, 18, true);
  // 1 ou 2 pas laisseraient un reste injouable, 3+ franchiraient le pion protégé ⇒ 7 injouable.
  assert.equal(
    find(st, (x) => x.type === 'seven'),
    undefined,
  );
  assert.deepEqual(keys(st), ['discard|7S']);
});

test('le 7 doit être joué en entier, sinon il est injouable', () => {
  const st = setup({ hands: [['7S'], [], [], []] });
  place(st, 0, 0, HOME + 0); // ne peut faire que 3 pas au maximum
  assert.deepEqual(keys(st), ['discard|7S']);
});

test('7 réparti : chaque étape garantit qu’on peut finir, et l’annulation restaure', () => {
  const st = setup({ hands: [['7S', '2C'], [], [], []] });
  place(st, 0, 0, 10);
  place(st, 0, 1, HOME + 1); // peut faire 1 ou 2 pas
  const first = E.legalActions(st, 0).filter((a) => a.type === 'seven');
  assert.ok(first.some((a) => a.pawn[1] === 1 && a.steps === 2));
  E.applyAction(st, 0, 'seven|7S|0.1|2');
  assert.equal(st.seven.remaining, 5);
  const next = E.legalActions(st, 0);
  assert.deepEqual(
    next.map((a) => a.key),
    ['seven|7S|0.0|5', 'seven_cancel'],
  );
  E.applyAction(st, 0, 'seven_cancel');
  assert.equal(st.seven, null);
  assert.equal(st.board.pawns[0][1], HOME + 1);
  assert.equal(st.turn, 0);
  assert.ok(st.hands[0].includes('7S'));
  assert.ok(!keys(st).includes('seven|7S|0.0|3'), 'le reste (4) ne pourrait pas être joué');
  E.applyAction(st, 0, 'seven|7S|0.0|5');
  assert.equal(st.seven.remaining, 2);
  assert.throws(() => E.applyAction(st, 0, 'seven|7S|0.1|1'), E.RuleError);
  E.applyAction(st, 0, 'seven|7S|0.1|2');
  assert.equal(st.seven, null);
  assert.equal(st.board.pawns[0][0], 15);
  assert.equal(st.board.pawns[0][1], HOME + 3);
  assert.equal(st.turn, 0, 'il lui reste le 2 : il rejoue (les autres n’ont pas de cartes)');
});

test('7 : le reste passe aux pions du partenaire quand on vient de tout rentrer', () => {
  const st = setup({ hands: [['7H'], [], [], []] });
  place(st, 0, 0, HOME + 3);
  place(st, 0, 1, HOME + 2);
  place(st, 0, 2, HOME + 1);
  place(st, 0, 3, E.pieuOf(0)); // 1 pas pour la case maison 1
  place(st, 2, 0, 40);
  const a = find(st, (x) => x.pawn[0] === 0 && x.pawn[1] === 3);
  assert.equal(a.steps, 1);
  E.applyAction(st, 0, a.key);
  const next = E.legalActions(st, 0).filter((x) => x.type === 'seven');
  assert.ok(next.length && next.every((x) => x.pawn[0] === 2), 'on joue maintenant le pion jaune');
  E.applyAction(st, 0, next.find((x) => x.steps === 6).key);
  assert.equal(st.board.pawns[2][0], 46);
});

test('joueur bloqué : défausse une carte (défaut) ou toute la main (option)', () => {
  const st = setup({ hands: [['5S', '9H'], ['2C'], [], []] });
  assert.deepEqual(keys(st), ['discard|5S', 'discard|9H']);
  E.applyAction(st, 0, 'discard|9H');
  assert.deepEqual(st.hands[0], ['5S']);
  assert.equal(st.turn, 1);

  const st2 = setup({ hands: [['5S', '9H'], ['2C'], [], []], options: { blockedHand: 'all' } });
  assert.deepEqual(keys(st2), ['discard_all']);
  E.applyAction(st2, 0, 'discard_all');
  assert.deepEqual(st2.hands[0], []);
});

test('un joueur qui a tout rentré joue les pions de son partenaire', () => {
  const st = setup({ hands: [['KS'], [], [], []] });
  for (let i = 0; i < 4; i++) place(st, 0, i, HOME + i);
  const a = find(st, (x) => x.type === 'enter');
  assert.deepEqual(a.pawn, [2, 0]);
  E.applyAction(st, 0, a.key);
  assert.equal(st.board.pawns[2][0], E.startOf(2));
});

test('victoire quand les 8 pions de l’équipe sont rentrés', () => {
  const st = setup({ hands: [['AS'], ['2S'], ['3S'], ['4S']] });
  for (let i = 0; i < 4; i++) place(st, 0, i, HOME + i);
  for (let i = 0; i < 3; i++) place(st, 2, i, HOME + 3 - i);
  place(st, 2, 3, E.pieuOf(2));
  E.applyAction(st, 0, 'move|AS|2.3');
  assert.equal(st.phase, 'over');
  assert.equal(st.winner, 0);
  assert.equal(st.turn, null);
});

test('donnes 5-4-4, échange avec le partenaire et rotation du donneur', () => {
  const st = E.createGame({ seed: 42, dealer: 0 });
  assert.deepEqual(
    st.hands.map((h) => h.length),
    [5, 5, 5, 5],
  );
  assert.equal(st.phase, 'exchange');
  const given = [0, 1, 2, 3].map((s) => st.hands[s][0]);
  for (let s = 0; s < 4; s++) E.chooseExchange(st, s, given[s]);
  assert.equal(st.phase, 'play');
  assert.equal(st.turn, 1);
  for (let s = 0; s < 4; s++) {
    assert.ok(st.hands[s].includes(given[E.partnerOf(s)]));
    assert.equal(st.received[s], given[E.partnerOf(s)]);
  }
  // Tout le monde défausse jusqu'à la fin de la donne.
  st.options.blockedHand = 'all';
  st.board.pawns = st.board.pawns.map(() => [BASE, BASE, BASE, BASE]);
  while (st.dealNo === 1) {
    const acts = E.legalActions(st, st.turn);
    const discard = acts.find((a) => a.type === 'discard_all') || acts[0];
    E.applyAction(st, st.turn, discard.key);
  }
  assert.equal(st.dealer, 1);
  assert.deepEqual(
    st.hands.map((h) => h.length),
    [4, 4, 4, 4],
  );
});

test('le bot propose toujours un coup légal et l’échange donne une carte de sa main', () => {
  const st = E.createGame({ seed: 7 });
  for (let s = 0; s < 4; s++) {
    const c = botExchange(st, s);
    assert.ok(st.hands[s].includes(c));
    E.chooseExchange(st, s, c);
  }
  const plan = botPlan(st, st.turn);
  assert.ok(plan.length >= 1);
  assert.ok(keys(st).includes(plan[0]));
});

/** Vérifie la cohérence du plateau et du paquet après chaque coup. */
function checkInvariants(st) {
  const seen = new Set();
  for (let s = 0; s < 4; s++) {
    const homes = new Set();
    for (let i = 0; i < 4; i++) {
      const p = st.board.pawns[s][i];
      assert.ok(p === BASE || E.isTrack(p) || (p >= HOME && p < HOME + 4), `position invalide ${p}`);
      if (E.isTrack(p)) {
        assert.ok(!seen.has(p), `deux pions sur la case ${p}`);
        seen.add(p);
      }
      if (E.isHome(p)) {
        assert.ok(!homes.has(p), 'deux pions sur la même case de maison');
        homes.add(p);
      }
      if (st.board.fresh[s][i]) assert.equal(p, E.startOf(s), 'pion protégé hors de sa case départ');
    }
  }
  const total = st.deck.length + st.discard.length + st.hands.reduce((n, h) => n + h.length, 0);
  assert.equal(total, 52, 'cartes perdues ou dupliquées');
}

test('parties complètes bot contre bot (invariants à chaque coup)', () => {
  let finished = 0;
  for (let g = 0; g < 12; g++) {
    const options = { blockedHand: g % 3 === 0 ? 'all' : 'one', sevenEatsTeam: g % 4 !== 1 };
    const st = E.createGame({ seed: 1000 + g, options });
    let rng = 12345 + g;
    const random = () => ((rng = (rng * 1103515245 + 12345) >>> 0) / 2 ** 32);
    let steps = 0;
    let plan = [];
    while (st.phase !== 'over' && steps < 20000) {
      if (st.phase === 'exchange') {
        for (let s = 0; s < 4; s++) if (!st.exchange[s]) E.chooseExchange(st, s, botExchange(st, s));
      } else {
        const seat = st.turn;
        if (!plan.length) plan = botPlan(st, seat, random);
        E.applyAction(st, seat, plan.shift());
        if (!st.seven) plan = [];
      }
      checkInvariants(st);
      steps++;
    }
    if (st.phase === 'over') finished++;
  }
  assert.ok(finished >= 10, `seulement ${finished} parties terminées sur 12`);
});
