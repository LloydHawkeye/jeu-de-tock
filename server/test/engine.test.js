import test from 'node:test';
import assert from 'node:assert/strict';
import * as E from '../src/engine.js';
import { botPlan, botExchange } from '../src/bot.js';

const { BASE, HOME } = E;

/** Partie en phase de jeu, plateau vide, au tour de `turn`, avec les mains données. */
function setup({ hands = [[], [], [], []], turn = 0, options = {} } = {}) {
  // Ces tests de règles ont été écrits pour la variante « le 7 mange tout » ; la règle classique (le Roi mange
  // tout, par défaut dans le jeu) est testée à part, avec eater: 'K'.
  const st = E.createGame({ seed: 1, dealer: 3, options: { eater: '7', ...options } });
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

test('maison au choix : on peut aussi passer devant et continuer sur la piste', () => {
  const st = setup({ hands: [['3S'], [], [], []] });
  place(st, 0, 0, abs(0, 68)); // 2 cases avant le pieu : le 3 tombe pile dans la maison
  assert.deepEqual(keys(st).sort(), ['move|3S|0.0', 'move|3S|0.0|piste']);
  assert.equal(find(st, (a) => a.key === 'move|3S|0.0').to, HOME);
  const pass = find(st, (a) => a.key === 'move|3S|0.0|piste');
  assert.equal(pass.to, abs(0, 71));
  assert.match(pass.label, /passe devant sa maison/);
  E.applyAction(st, 0, 'move|3S|0.0|piste');
  assert.equal(st.board.pawns[0][0], abs(0, 71));
  assert.ok(st.log.some((l) => /avance de 3 en passant devant sa maison/.test(l.text)));

  // Maison bloquée au compte : un seul coup possible, sur la piste.
  const st2 = setup({ hands: [['3S'], [], [], []] });
  place(st2, 0, 0, abs(0, 68));
  place(st2, 0, 1, HOME); // première case de la maison occupée…
  place(st2, 0, 2, HOME + 3); // …et ce pion ne peut pas avancer de 3 dans la maison
  assert.deepEqual(keys(st2), ['move|3S|0.0']);
  assert.equal(find(st2, (a) => a.key === 'move|3S|0.0').to, abs(0, 71));
});

test('7 réparti : un pas qui peut rentrer à la maison peut aussi passer devant', () => {
  const st = setup({ hands: [['7S'], [], [], []] });
  place(st, 0, 0, abs(0, 68));
  place(st, 0, 1, abs(0, 20));
  const ks = keys(st);
  assert.ok(ks.includes('seven|7S|0.0|3'), 'entrer dans la maison avec 3 pas');
  assert.ok(ks.includes('seven|7S|0.0|3|piste'), 'ou passer devant avec 3 pas');
  E.applyAction(st, 0, 'seven|7S|0.0|3|piste');
  assert.equal(st.board.pawns[0][0], abs(0, 71));
  assert.equal(st.seven.remaining, 4);
  E.applyAction(st, 0, 'seven|7S|0.1|4');
  assert.equal(st.board.pawns[0][1], abs(0, 24));
  assert.equal(st.seven, null);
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

test('Valet : son propre pion protégé peut partir par un échange, jamais vers un pion protégé', () => {
  const st = setup({ hands: [['JS'], ['2C'], [], []] });
  place(st, 0, 0, E.startOf(0), true); // mon pion vient de sortir (protégé)
  place(st, 1, 0, 30); // adversaire
  place(st, 3, 0, E.startOf(3), true); // adversaire protégé : jamais visé
  const pairs = E.legalActions(st, 0).map((a) => `${a.pawn.join('.')}>${a.with.join('.')}`);
  assert.deepEqual(pairs, ['0.0>1.0']);
  E.applyAction(st, 0, E.legalActions(st, 0)[0].key);
  // Échangés, et plus protégés ni l'un ni l'autre.
  assert.deepEqual([st.board.pawns[0][0], st.board.pawns[1][0]], [30, E.startOf(0)]);
  assert.deepEqual([st.board.fresh[0][0], st.board.fresh[1][0]], [false, false]);
});

test('option « échanger ses propres pions » : le Valet échange aussi deux de ses pions, rien ne bouge', () => {
  const table = (options) => {
    const st = setup({ hands: [['JS'], ['2C'], [], []], options });
    place(st, 0, 0, 5);
    place(st, 0, 1, 7);
    place(st, 0, 2, 9, true); // protégé : jamais échangé
    return st;
  };
  // Par défaut, interdit : sans autre pion sur la piste, le Valet ne peut pas se jouer.
  assert.deepEqual(keys(table({})), ['discard|JS']);
  const st = table({ swapOwn: true });
  const acts = E.legalActions(st, 0);
  assert.deepEqual(acts.map((a) => `${a.pawn.join('.')}>${a.with.join('.')}`).sort(), ['0.0>0.1', '0.1>0.0']);
  assert.match(acts[0].label, /deux de ses pions/);
  E.applyAction(st, 0, acts[0].key);
  // Deux pions de la même couleur sont identiques : le plateau ne change pas, le Valet est joué, le tour passe.
  assert.deepEqual(st.board.pawns[0].slice(0, 3), [7, 5, 9]);
  assert.deepEqual(st.hands[0], []);
  assert.equal(st.turn, 1);
  assert.match(st.log.at(-1).text, /échange deux de ses pions/);
});

test('règle classique (eater K) : le Roi mange tout sur son passage, le 7 seulement à l’arrivée', () => {
  const layout = (options) => {
    const st = setup({ hands: [['KS', '7S'], ['2C'], [], []], options });
    place(st, 0, 0, 10);
    place(st, 1, 0, 12); // adversaire
    place(st, 2, 0, 14); // partenaire
    place(st, 0, 1, 23); // son propre pion, sur la case d'arrivée du Roi (10 + 13)
    return st;
  };
  // Variante (défaut) : le Roi ne mange qu'à l'arrivée, et ne s'arrête pas sur son propre pion.
  assert.equal(find(layout({}), (x) => x.card === 'KS' && x.pawn[1] === 0), undefined);
  const st = layout({ eater: 'K' });
  const k = find(st, (x) => x.card === 'KS' && x.pawn[1] === 0);
  assert.deepEqual(k.captures, [
    [1, 0],
    [2, 0],
    [0, 1],
  ]);
  // Le 7 saute les pions et ne mange qu'à l'arrivée de chaque pion.
  assert.deepEqual(find(st, (x) => x.type === 'seven' && x.pawn[1] === 0 && x.steps === 7).captures, []);
  const s2 = find(st, (x) => x.type === 'seven' && x.pawn[1] === 0 && x.steps === 2);
  assert.deepEqual(s2.captures, [[1, 0]]);
  // Divisible entre pions différents : un pion déjà avancé par ce 7 ne reçoit pas d'autre part.
  E.applyAction(st, 0, s2.key);
  assert.equal(st.board.pawns[1][0], BASE);
  assert.ok(!E.legalActions(st, 0).some((a) => a.type === 'seven' && a.pawn[1] === 0));
  assert.ok(E.legalActions(st, 0).some((a) => a.type === 'seven' && a.pawn[1] === 1 && a.steps === 5));

  // Le Roi mange tout sur son passage, puis se pose sur la case d'arrivée.
  const st2 = layout({ eater: 'K' });
  E.applyAction(st2, 0, k.key);
  assert.equal(st2.board.pawns[0][0], 23);
  assert.deepEqual([st2.board.pawns[1][0], st2.board.pawns[2][0], st2.board.pawns[0][1]], [BASE, BASE, BASE]);
});

test('règle classique : le Roi épargne son équipe si la table le décide', () => {
  const st = setup({ hands: [['KS'], [], [], []], options: { eater: 'K', sevenEatsTeam: false } });
  place(st, 0, 0, 10);
  place(st, 1, 0, 12);
  place(st, 2, 0, 14);
  const k = find(st, (x) => x.card === 'KS' && x.pawn[1] === 0);
  assert.deepEqual(k.captures, [[1, 0]]);
  assert.equal(k.to, 23);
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
  // Défausse d'une seule carte, pour voir que c'est bien le 7 qui est injouable.
  const st = setup({ hands: [['7S'], [], [], []], options: { blockedHand: 'one' } });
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

test('joueur bloqué : toute la main (défaut) seulement s’il ne peut plus jouer de la donne ; une carte (option)', () => {
  // Option « une carte » : il défausse une carte à chaque tour.
  const st = setup({ hands: [['5S', '9H'], ['2C'], [], []], options: { blockedHand: 'one' } });
  assert.deepEqual(keys(st), ['discard|5S', 'discard|9H']);
  E.applyAction(st, 0, 'discard|9H');
  assert.deepEqual(st.hands[0], ['5S']);
  assert.equal(st.turn, 1);

  // Par défaut : aucun pion sur la piste et pas de quoi sortir, il ne jouera plus de la donne, il défausse tout.
  const st2 = setup({ hands: [['5S', '9H'], ['2C'], [], []] });
  assert.equal(st2.options.blockedHand, 'all');
  assert.deepEqual(keys(st2), ['discard_all']);
  E.applyAction(st2, 0, 'discard_all');
  assert.deepEqual(st2.hands[0], []);

  // Seulement gêné un moment (le pion protégé de sa partenaire lui barre la route) : une seule carte.
  const st3 = setup({ hands: [['5S'], ['2C'], [], []], options: { blockedHand: 'all' } });
  place(st3, 0, 0, E.startOf(2) - 2);
  place(st3, 2, 0, E.startOf(2), true);
  assert.deepEqual(keys(st3), ['discard|5S']);

  // Fin de partie : il a tout rentré et joue les pions de sa partenaire (encore à l'enclos) → une seule carte,
  // car elle peut en sortir un entre-temps.
  const st4 = setup({ hands: [['5S'], ['2C'], [], []], options: { blockedHand: 'all' } });
  for (let i = 0; i < 4; i++) place(st4, 0, i, HOME + i);
  assert.deepEqual(keys(st4), ['discard|5S']);

  // Sa partenaire a tout rentré et peut sortir ses pions à lui : une seule carte.
  const st5 = setup({ hands: [['5S'], ['2C'], [], []], options: { blockedHand: 'all' } });
  for (let i = 0; i < 4; i++) place(st5, 2, i, HOME + i);
  assert.deepEqual(keys(st5), ['discard|5S']);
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

/** Joue une donne entière (échange, puis chacun joue ou défausse) ; renvoie sa taille, son donneur et qui a commencé. */
function playDeal(st) {
  const deal = { size: st.cardsThisDeal, dealer: st.dealer };
  for (let s = 0; s < 4; s++) E.chooseExchange(st, s, st.hands[s][0]);
  deal.starter = st.turn;
  const dealNo = st.dealNo;
  while (st.dealNo === dealNo) {
    st.board.pawns = st.board.pawns.map(() => [BASE, BASE, BASE, BASE]);
    const acts = E.legalActions(st, st.turn);
    E.applyAction(st, st.turn, (acts.find((a) => a.type === 'discard_all') || acts[0]).key);
  }
  return deal;
}

test('le même donneur distribue tout le paquet ; il change quand on rebat, et le joueur à sa gauche commence', () => {
  // Classique : 5, 4, 4 cartes par le même donneur (0), puis paquet rebattu : le joueur 1 distribue, le 2 commence.
  const st = E.createGame({ seed: 5, dealer: 0, options: { dealMode: 'classic' } });
  const deals = [];
  for (let k = 0; k < 7; k++) deals.push(playDeal(st));
  assert.deepEqual(deals.map((d) => d.size), [5, 4, 4, 5, 4, 4, 5]);
  assert.deepEqual(deals.map((d) => d.dealer), [0, 0, 0, 1, 1, 1, 2]);
  assert.deepEqual(deals.map((d) => d.starter), [1, 1, 1, 2, 2, 2, 3]);
  // Avec les jokers (54 cartes) : les 2 cartes non distribuées sont rebattues avec les autres, même rotation.
  const sj = E.createGame({ seed: 6, dealer: 3, options: { dealMode: 'classic', jokers: true } });
  const dj = [];
  for (let k = 0; k < 4; k++) dj.push(playDeal(sj));
  assert.deepEqual(dj.map((d) => d.dealer), [3, 3, 3, 0]);
  assert.deepEqual(dj.map((d) => d.starter), [0, 0, 0, 1]);
});

test('donnes 5-4-4 (règle classique), échange avec le partenaire', () => {
  assert.equal(E.normalizeOptions({}).dealMode, 'classic', 'donnes 5-4-4 par défaut');
  assert.deepEqual(E.normalizeOptions({}), { ...E.DEFAULT_OPTIONS }, 'options par défaut');
  assert.equal(E.normalizeOptions({}).eater, 'K', 'le Roi mange tout par défaut (règle classique)');
  assert.equal(E.normalizeOptions({}).swapOwn, false, 'pas d’échange entre ses propres pions par défaut');
  assert.equal(E.normalizeOptions({ eater: '7', swapOwn: true }).eater, '7');
  assert.equal(E.normalizeOptions({ eater: 'Q', swapOwn: 'oui' }).eater, 'K');
  assert.equal(E.normalizeOptions({ eater: 'Q', swapOwn: 'oui' }).swapOwn, false);
  assert.equal(E.normalizeOptions({ dealMode: 'five', blockedHand: 'one' }).dealMode, 'five');
  assert.equal(E.normalizeOptions({ dealMode: 'five', blockedHand: 'one' }).blockedHand, 'one');
  const st = E.createGame({ seed: 42, dealer: 0, options: { dealMode: 'classic' } });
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
  assert.equal(st.dealer, 0, 'même donneur pour tout le paquet');
  assert.deepEqual(
    st.hands.map((h) => h.length),
    [4, 4, 4, 4],
  );
});

test('option « toujours 5 cartes » : donnes de 5, 5 puis 3 avec les cartes restantes', () => {
  const sf = E.createGame({ seed: 9, dealer: 0, options: { dealMode: 'five' } });
  const df = [];
  for (let k = 0; k < 5; k++) df.push(playDeal(sf));
  assert.deepEqual(df.map((d) => d.dealer), [0, 0, 0, 1, 1], 'le donneur change quand le paquet est rebattu');
  const st = E.createGame({ seed: 9, dealer: 0, options: { dealMode: 'five' } });
  st.options.blockedHand = 'all';
  const sizes = [];
  while (sizes.length < 5) {
    sizes.push(st.hands[0].length + (st.exchange[0] ? 0 : 0));
    assert.equal(E.publicState(st).cardsThisDeal, sizes[sizes.length - 1]);
    const deal = st.dealNo;
    for (let s = 0; s < 4; s++) E.chooseExchange(st, s, st.hands[s][0]);
    st.board.pawns = st.board.pawns.map(() => [BASE, BASE, BASE, BASE]);
    while (st.dealNo === deal) {
      const acts = E.legalActions(st, st.turn);
      E.applyAction(st, st.turn, (acts.find((a) => a.type === 'discard_all') || acts[0]).key);
      const total = st.deck.length + st.discard.length + st.hands.reduce((n, h) => n + h.length, 0);
      assert.equal(total, 52);
    }
  }
  assert.deepEqual(sizes, [5, 5, 3, 5, 5]);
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
  assert.equal(total, E.deckSize(st.options), 'cartes perdues ou dupliquées');
}

/** Phase d'échange avec des mains choisies et un plateau construit à la main. */
function exchangeSetup(hands) {
  const st = setup({ hands });
  st.phase = 'exchange';
  st.turn = null;
  return st;
}

test('échange du bot : un partenaire coincé reçoit l’As ou le Roi, même le seul', () => {
  // Début de partie, personne n'est sorti : le bot (place 0) donne sa seule carte de sortie au partenaire (place 2).
  let st = exchangeSetup([['2S', '3H', 'KD', '9C', '6S'], [], [], []]);
  assert.equal(botExchange(st, 0), 'KD');
  // Avec un As et un Roi : il donne l'As et garde le Roi (qui peut aussi avancer de 13).
  st = exchangeSetup([['KD', '2S', 'AH', '9C', '6S'], [], [], []]);
  assert.equal(botExchange(st, 0), 'AH');
  // Même chose quand le bot a déjà un pion en jeu.
  st = exchangeSetup([['2S', 'KD', '9C', '6S', '5H'], [], [], []]);
  place(st, 0, 0, abs(0, 20));
  assert.equal(botExchange(st, 0), 'KD');
});

test('échange du bot : coincé lui-même, il garde sa seule carte de sortie si le partenaire peut jouer', () => {
  const st = exchangeSetup([['2S', 'KD', '9C', '6S', '5H'], [], [], []]);
  place(st, 2, 0, abs(2, 30));
  assert.notEqual(botExchange(st, 0), 'KD');
});

test('échange du bot : il donne la carte qui fait rentrer un pion du partenaire', () => {
  const st = exchangeSetup([['2S', '9D', '5H', '3C', 'QS'], [], [], []]);
  place(st, 0, 0, abs(0, 20));
  place(st, 2, 0, abs(2, 66)); // 4 cases avant l'entrée de sa maison : le 5 le fait rentrer
  assert.equal(botExchange(st, 0), '5H');
});

test('échange du bot : partenaire coincé et pas de carte de sortie, il prépare la suite avec le 4', () => {
  // Sortir puis reculer de 4 place le pion juste devant sa maison.
  const st = exchangeSetup([['2H', '9D', '4S', '3C', '6S'], [], [], []]);
  place(st, 0, 0, abs(0, 20));
  assert.equal(botExchange(st, 0), '4S');
});

test('échange du bot : un 7 au partenaire qui a deux adversaires juste devant lui', () => {
  const st = exchangeSetup([['7H', '2S', '9C', '3D', '6S'], [], [], []]);
  place(st, 0, 0, abs(0, 30));
  place(st, 2, 0, abs(2, 20));
  place(st, 1, 0, abs(2, 22)); // deux adversaires 2 et 5 cases devant le partenaire :
  place(st, 3, 0, abs(2, 25)); // le 7 les mange tous les deux
  assert.equal(botExchange(st, 0), '7H');
});

test('échange du bot : la carte qui fait tomber pile sur un adversaire', () => {
  const st = exchangeSetup([['2S', '9C', '6D', '3H', '10S'], [], [], []]);
  place(st, 0, 0, abs(0, 30));
  place(st, 2, 0, abs(2, 20));
  place(st, 1, 0, abs(2, 26)); // adversaire 6 cases devant le partenaire
  assert.equal(botExchange(st, 0), '6D');
});

test('échange du bot : pas de 7 au partenaire coincé, même avec des adversaires devant sa case départ', () => {
  // Sans pion sorti, il ne pourrait pas jouer ce 7.
  const st = exchangeSetup([['7H', '2S', '9C', '3D', '6S'], [], [], []]);
  place(st, 0, 0, abs(0, 30));
  place(st, 1, 0, abs(2, 2));
  place(st, 3, 0, abs(2, 5));
  assert.notEqual(botExchange(st, 0), '7H');
});

test('échange du bot : il garde son 7 quand il ne sert à rien de spécial au partenaire', () => {
  const st = exchangeSetup([['7H', '2S', '9C', '3D', '6S'], [], [], []]);
  place(st, 0, 0, abs(0, 30));
  place(st, 2, 0, abs(2, 30));
  assert.notEqual(botExchange(st, 0), '7H');
});

test('échange du bot : un 4 au partenaire qui vient de sortir un pion', () => {
  // Reculer de 4 depuis la case départ place le pion juste devant sa maison.
  const st = exchangeSetup([['2H', '9D', '4S', '3C', '10S'], [], [], []]);
  place(st, 0, 0, abs(0, 30));
  place(st, 2, 0, abs(2, 0), true);
  assert.equal(botExchange(st, 0), '4S');
});

test('niveaux des bots : coups toujours légaux, et le fort bat nettement le facile', () => {
  let fortWins = 0;
  const N = 60;
  for (let g = 0; g < N; g++) {
    const fortTeam = g % 2;
    const st = E.createGame({ seed: 4242 + g, dealer: g % 4 });
    let rnd = 99 + g;
    const random = () => ((rnd = (rnd * 1103515245 + 12345) % 2147483648) / 2147483648);
    for (let n = 0; n < 4000 && st.phase !== 'over'; n++) {
      if (st.phase === 'exchange') {
        for (let s = 0; s < 4; s++) {
          if (st.exchange[s] || st.phase !== 'exchange') continue;
          const c = botExchange(st, s, E.teamOf(s) === fortTeam ? 'fort' : 'facile', random);
          assert.ok(st.hands[s].includes(c));
          E.chooseExchange(st, s, c);
        }
        continue;
      }
      const seat = st.turn;
      const lvl = E.teamOf(seat) === fortTeam ? 'fort' : 'facile';
      const plan = botPlan(st, seat, random, lvl);
      assert.ok(keys(st).includes(plan[0]), `coup illégal du bot ${lvl}`);
      E.applyAction(st, seat, plan[0]);
    }
    assert.equal(st.phase, 'over');
    if (st.winner === fortTeam) fortWins++;
  }
  assert.ok(fortWins >= N * 0.75, `le bot fort ne gagne que ${fortWins}/${N} parties contre le facile`);
});

test('parties complètes bot contre bot (invariants à chaque coup)', () => {
  let finished = 0;
  for (let g = 0; g < 12; g++) {
    const options = {
      blockedHand: g % 3 === 0 ? 'all' : 'one',
      sevenEatsTeam: g % 4 !== 1,
      dealMode: g % 2 ? 'five' : 'classic',
      eater: g % 3 === 1 ? 'K' : '7',
      swapOwn: g % 2 === 0,
    };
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

// ---------------------------------------------------------------------------- variante « jokers »

test('jokers : option de la table, paquet de 54 cartes', () => {
  assert.equal(E.normalizeOptions({}).jokers, false);
  assert.equal(E.normalizeOptions({ jokers: true }).jokers, true);
  assert.equal(E.normalizeOptions({ jokers: 'oui' }).jokers, false);
  assert.equal(E.fullDeck().length, 52);
  assert.deepEqual(E.fullDeck(true).slice(-2), ['JKR', 'JKB']);
  const st = E.createGame({ seed: 3, dealer: 0, options: { jokers: true } });
  assert.equal(st.deck.length + st.hands.flat().length, 54);
  assert.equal(E.publicState(st).deckSize, 54);
  assert.equal(E.publicState(E.createGame({ seed: 3 })).deckSize, 52);
  // Les jokers se rangent après le Roi dans la main affichée.
  assert.deepEqual(E.sortHand(['JKB', 'KS', 'JKR', 'AS']), ['AS', 'KS', 'JKR', 'JKB']);
});

test('joker : sortir un pion ou avancer de 18, puis piocher une carte et rejouer', () => {
  const st = setup({ hands: [['JKR', '5S'], ['2H'], ['3H'], ['4H']], options: { jokers: true } });
  place(st, 0, 0, 10);
  st.deck.push('9C');
  assert.ok(keys(st).includes('enter|JKR'));
  assert.equal(find(st, (a) => a.key === 'move|JKR|0.0').to, 28);
  E.applyAction(st, 0, 'move|JKR|0.0');
  assert.equal(st.board.pawns[0][0], 28);
  assert.equal(st.turn, 0, 'le joker ne termine pas le tour');
  assert.equal(st.replay, true);
  assert.deepEqual(st.hands[0], ['5S', '9C']);
  assert.equal(E.privateState(st, 0).drawn, '9C');
  assert.equal(E.publicState(st).replay, true);
  assert.ok(st.events.some((e) => e.type === 'draw' && e.seat === 0 && e.count === 1));
  // Rejouer tout de suite (n'importe quelle carte jouable) ou plus tard.
  assert.deepEqual(keys(st), ['move|5S|0.0', 'move|9C|0.0', 'pass']);
  E.applyAction(st, 0, 'move|9C|0.0');
  assert.equal(st.replay, false);
  assert.equal(st.turn, 1);
});

test('joker : « Rejouer plus tard » garde les cartes, jouées seul en fin de donne', () => {
  const st = setup({ hands: [['JKB', '5S'], ['2H'], ['3H'], ['4H']], options: { jokers: true } });
  place(st, 0, 0, 10);
  for (const s of [1, 2, 3]) place(st, s, 0, abs(s, 5));
  st.deck.push('9C');
  E.applyAction(st, 0, 'move|JKB|0.0');
  E.applyAction(st, 0, 'pass');
  assert.equal(st.replay, false);
  assert.equal(st.turn, 1);
  assert.deepEqual(st.hands[0], ['5S', '9C']);
  for (const s of [1, 2, 3]) E.applyAction(st, s, E.legalActions(st, s)[0].key);
  // Les autres n'ont plus de cartes : Rouge joue les siennes, seul.
  const dealNo = st.dealNo;
  assert.equal(st.turn, 0);
  E.applyAction(st, 0, 'move|5S|0.0');
  assert.equal(st.turn, 0);
  assert.equal(st.phase, 'play');
  E.applyAction(st, 0, 'move|9C|0.0');
  assert.equal(st.phase, 'exchange');
  assert.equal(st.dealNo, dealNo + 1);
  assert.deepEqual(st.drawn, [null, null, null, null]);
});

test('joker : un 7 joué en rejouant peut être annulé sans perdre « Rejouer plus tard »', () => {
  const st = setup({ hands: [['JKR', '7S'], ['2H'], ['3H'], ['4H']], options: { jokers: true } });
  place(st, 0, 0, 10);
  st.deck.push('9C');
  E.applyAction(st, 0, 'enter|JKR');
  assert.equal(st.board.pawns[0][1], 0);
  const step = find(st, (a) => a.type === 'seven' && a.pawn[1] === 0 && a.steps === 3);
  E.applyAction(st, 0, step.key);
  assert.ok(!keys(st).includes('pass'), 'au milieu du 7 : le finir ou l’annuler');
  E.applyAction(st, 0, 'seven_cancel');
  assert.equal(st.replay, true);
  assert.ok(keys(st).includes('pass'));
});

test('joker : le bot rejoue un bon coup, sinon il garde ses cartes pour plus tard', () => {
  const st = setup({ hands: [['4S'], [], [], []], options: { jokers: true } });
  place(st, 0, 0, abs(0, 40));
  st.replay = true;
  assert.deepEqual(botPlan(st, 0, () => 0.5), ['pass'], 'reculer de 4 ne vaut pas la peine');
  st.hands[0] = ['5S'];
  assert.deepEqual(botPlan(st, 0, () => 0.5), ['move|5S|0.0']);
});

test('joker : le partenaire coincé reçoit l’As ou le Roi avant le joker, le joker s’il est seul', () => {
  const st = exchangeSetup([['JKR', 'KS', '9C', '2D', '3D'], [], [], []]);
  place(st, 0, 0, abs(0, 30));
  assert.equal(botExchange(st, 0), 'KS');
  st.hands[0] = ['JKR', '9C', '2D', '3D', '5D'];
  assert.equal(botExchange(st, 0), 'JKR');
});

test('jokers : parties complètes bot contre bot, chaque joker pioche bien une carte', () => {
  let finished = 0;
  let draws = 0;
  for (let g = 0; g < 6; g++) {
    const options = { jokers: true, dealMode: g % 2 ? 'five' : 'classic', blockedHand: g % 3 === 0 ? 'all' : 'one' };
    const st = E.createGame({ seed: 7000 + g, options });
    let rng = 777 + g;
    const random = () => ((rng = (rng * 1103515245 + 12345) >>> 0) / 2 ** 32);
    let plan = [];
    for (let steps = 0; st.phase !== 'over' && steps < 20000; steps++) {
      if (st.phase === 'exchange') {
        for (let s = 0; s < 4; s++) if (!st.exchange[s]) E.chooseExchange(st, s, botExchange(st, s));
      } else {
        const seat = st.turn;
        if (!plan.length) plan = botPlan(st, seat, random, ['fort', 'moyen', 'facile'][g % 3]);
        E.applyAction(st, seat, plan.shift());
        if (!st.seven) plan = [];
        for (const ev of st.events)
          if (ev.type === 'draw') {
            assert.equal(ev.count, 1, 'le paquet ne doit jamais être vide pour un joker');
            draws++;
          }
      }
      checkInvariants(st);
    }
    if (st.phase === 'over') finished++;
  }
  assert.equal(finished, 6);
  assert.ok(draws > 20, `seulement ${draws} jokers joués`);
});
