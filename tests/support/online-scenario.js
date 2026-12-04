/**
 * Scénario de partie complète par WebSocket, joué contre le jeu Godot qui héberge sur le réseau local
 * (tests/godot.test.js) : les clients de test parlent le protocole de PROTOCOLE.md, comme le jeu d'un invité.
 */
import assert from 'node:assert/strict';

const openClients = new Set();

/** Petit client de test au-dessus du WebSocket natif de Node (≥ 22). */
export class TestClient {
  constructor(url, { clientId, name, autoplay = true } = {}) {
    openClients.add(this);
    this.url = url;
    this.clientId = clientId;
    this.name = name;
    this.autoplay = autoplay;
    this.state = null;
    this.errors = [];
    this.waiters = [];
    this.lastActed = -1;
  }
  open() {
    return new Promise((resolve, reject) => {
      this.ws = new WebSocket(this.url);
      this.ws.onopen = () => {
        this.send({ t: 'hello', clientId: this.clientId, name: this.name });
        resolve();
      };
      this.ws.onerror = reject;
      this.ws.onmessage = (ev) => this.onMessage(JSON.parse(ev.data));
    });
  }
  send(msg) {
    this.ws.send(JSON.stringify(msg));
  }
  close() {
    this.ws.close();
  }
  onMessage(msg) {
    if (msg.t === 'welcome') this.clientId = msg.clientId;
    if (msg.t === 'server_info') this.serverInfo = msg;
    if (msg.t === 'error') this.errors.push(msg.message);
    if (msg.t === 'state') {
      this.state = msg;
      if (this.autoplay) this.play();
    }
    if (msg.t === 'left') this.state = null;
    for (const w of this.waiters.slice()) if (w.pred(msg, this)) {
      this.waiters.splice(this.waiters.indexOf(w), 1);
      w.resolve(msg);
    }
  }
  waitFor(pred, ms = 15000) {
    return new Promise((resolve, reject) => {
      const timer = setTimeout(() => reject(new Error('délai dépassé')), ms);
      this.waiters.push({ pred, resolve: (m) => (clearTimeout(timer), resolve(m)) });
    });
  }
  play() {
    const { game, me } = this.state;
    if (!game || !me || game.version <= this.lastActed) return;
    if (game.phase === 'exchange' && !me.exchangeCard) {
      if (this.exchangedDeal === game.dealNo) return; // déjà envoyé, réponse pas encore reçue
      this.exchangedDeal = game.dealNo;
      this.lastActed = game.version;
      this.send({ t: 'exchange', card: me.hand[0] });
    } else if (game.phase === 'play' && game.turn === me.seat && me.actions.length) {
      this.lastActed = game.version;
      const playable = me.actions.filter((a) => a.type !== 'seven_cancel');
      this.send({ t: 'act', key: playable[Math.floor(Math.random() * playable.length)].key });
    }
  }
}

/**
 * Room privée, 2 humains + 2 bots, erreurs attendues, options, reconnexion, pilote automatique,
 * partie jusqu'à la victoire puis revanche. `base` : adresse HTTP du jeu qui héberge (http://hôte:port).
 */
export async function playFullOnlineGame(t, base) {
  const url = `${base.replace(/^http/, 'ws')}/ws`;
  t.after(() => {
    for (const c of openClients) if (c.ws && c.ws.readyState <= 1) c.ws.close();
  });

  // Une adresse ouverte dans un navigateur explique comment rejoindre avec le jeu.
  const html = await fetch(`${base}/?room=ABCDE`).then((r) => r.text());
  assert.match(html, /<!doctype html>[\s\S]*Réseau local \(même Wi-Fi\)/i);
  assert.equal(await fetch(`${base}/health`).then((r) => r.text()), 'ok');

  const alice = new TestClient(url, { name: 'Alice', autoplay: false });
  await alice.open();
  await alice.waitFor((m) => m.t === 'welcome');
  // Adresses du réseau local à partager.
  const info = alice.serverInfo ?? (await alice.waitFor((m) => m.t === 'server_info'));
  assert.ok(Array.isArray(info.lanUrls));
  alice.send({ t: 'create', name: 'Alice' });
  const created = await alice.waitFor((m) => m.t === 'state');
  const code = created.room.code;
  // Règles de la table par défaut : donnes 5-4-4, et un joueur qui ne peut plus jouer défausse toute sa main.
  assert.equal(created.room.options.dealMode, 'classic');
  assert.equal(created.room.options.blockedHand, 'all');
  assert.match(code, /^[A-Z0-9]{5}$/);
  assert.equal(created.room.yourSeat, 0);
  assert.equal(created.room.youAreHost, true);

  const bob = new TestClient(url, { name: 'Bob', autoplay: false });
  await bob.open();
  bob.send({ t: 'join', code: 'zzzzz' });
  await bob.waitFor((m) => m.t === 'error');
  bob.send({ t: 'join', code: code.toLowerCase(), name: 'Bob' });
  const joined = await bob.waitFor((m) => m.t === 'state' && m.room.yourSeat === 1);
  assert.equal(joined.room.youAreHost, false);

  // Niveau des bots : choisi par l'hôte, place par place (moyen par défaut).
  alice.send({ t: 'add_bot', seat: 2 });
  const withBot = await alice.waitFor((m) => m.t === 'state' && m.room.seats[2].kind === 'bot');
  assert.equal(withBot.room.seats[2].level, 'moyen');
  alice.send({ t: 'bot_level', seat: 2, level: 'facile' });
  await alice.waitFor((m) => m.t === 'state' && m.room.seats[2].level === 'facile');
  bob.send({ t: 'bot_level', seat: 2, level: 'fort' });
  await bob.waitFor((m) => m.t === 'error');
  alice.send({ t: 'bot_level', seat: 2, level: 'champion' });
  await alice.waitFor((m) => m.t === 'error');
  alice.errors.length = 0;

  // Seul l'hôte lance la partie ; les places vides sont prises par des bots.
  bob.send({ t: 'start' });
  await bob.waitFor((m) => m.t === 'error');
  // Règles de la table : la variante avec 2 jokers (pioche, rejouer ou passer) ; le reste ne change pas.
  alice.send({ t: 'options', options: { jokers: true } });
  const withJokers = await alice.waitFor((m) => m.t === 'state' && m.room.options.jokers === true);
  assert.equal(withJokers.room.options.blockedHand, 'all');
  assert.equal(withJokers.room.options.dealMode, 'classic');
  alice.autoplay = bob.autoplay = true;
  alice.send({ t: 'start' });
  const started = await alice.waitFor((m) => m.t === 'state' && m.room.status === 'playing');
  assert.deepEqual(
    started.room.seats.map((s) => s.kind),
    ['human', 'human', 'bot', 'bot'],
  );
  assert.equal(started.me.hand.length, 5);
  assert.equal(started.game.deckSize, 54);

  // Bob se déconnecte puis revient avec le même identifiant : il retrouve sa place.
  await bob.waitFor((m) => m.t === 'state' && m.game.dealNo >= 2, 20000);
  const bobId = bob.clientId;
  bob.close();
  const bob2 = new TestClient(url, { clientId: bobId, name: 'Bob' });
  await bob2.open();
  const back = await bob2.waitFor((m) => m.t === 'state');
  assert.equal(back.room.yourSeat, 1);
  assert.equal(back.room.code, code);

  // Bob part pour de bon (déconnexion) : le pilote automatique joue à sa place après le délai de grâce.
  await bob2.waitFor((m) => m.t === 'state' && m.game.dealNo >= 3, 20000);
  bob2.close();
  const end = await alice.waitFor((m) => m.t === 'state' && m.room.status === 'finished', 60000);
  assert.ok(end.game.winner === 0 || end.game.winner === 1);
  assert.equal(end.game.phase, 'over');
  assert.deepEqual(alice.errors, [], `erreurs inattendues : ${alice.errors.join(' | ')}`);

  // Revanche
  alice.autoplay = false;
  alice.send({ t: 'start' });
  const again = await alice.waitFor((m) => m.t === 'state' && m.room.status === 'playing' && m.game.dealNo === 1);
  assert.equal(again.game.winner, null);
}

/**
 * Joueur absent : délai de retour annoncé, coup en double ignoré, remplacement par un bot à la demande de l'hôte (même
 * d'un joueur connecté qui ne joue pas : la table n'est jamais bloquée), et retour à sa place.
 */
export async function playAbsentPlayer(t, base) {
  const url = `${base.replace(/^http/, 'ws')}/ws`;
  const alice = new TestClient(url, { name: 'Alice' });
  const bob = new TestClient(url, { name: 'Bob', autoplay: false });
  t.after(() => [alice, bob].forEach((c) => c.ws?.readyState <= 1 && c.ws.close()));
  await alice.open();
  alice.autoplay = false;
  alice.send({ t: 'create', name: 'Alice' });
  const code = (await alice.waitFor((m) => m.t === 'state')).room.code;
  await bob.open();
  bob.send({ t: 'join', code, name: 'Bob' });
  await bob.waitFor((m) => m.t === 'state' && m.room.yourSeat === 1);
  // Changer de place : un joueur échange la sienne (« Échanger ») ; seul l'hôte échange celles des autres.
  bob.send({ t: 'swap_seats', a: 2, b: 3 });
  await bob.waitFor((m) => m.t === 'error');
  bob.send({ t: 'swap_seats', a: 1, b: 0 });
  await bob.waitFor((m) => m.t === 'state' && m.room.yourSeat === 0);
  alice.send({ t: 'swap_seats', a: 0, b: 1 });
  await bob.waitFor((m) => m.t === 'state' && m.room.yourSeat === 1);
  alice.send({ t: 'replace_by_bot', seat: 1 });
  await alice.waitFor((m) => m.t === 'error'); // pas dans le salon
  alice.autoplay = true;
  alice.send({ t: 'start' });

  // Coup d'une version dépassée (envoyé deux fois) : pas joué, pas d'erreur, l'état est renvoyé.
  const mine = await (async () => {
    for (;;) {
      const s = bob.state;
      if (s?.game?.phase === 'exchange' && s.me && !s.me.exchangeCard) bob.send({ t: 'exchange', card: s.me.hand[0] });
      if (s?.game?.phase === 'play' && s.game.turn === 1 && s.me.actions.length) return s;
      await bob.waitFor((m) => m.t === 'state', 20000);
    }
  })();
  bob.errors.length = 0;
  const resent = bob.waitFor((m) => m.t === 'state');
  bob.send({ t: 'act', key: mine.me.actions[0].key, v: mine.game.version - 1 });
  assert.equal((await resent).game.version, mine.game.version);
  assert.deepEqual(bob.errors, []);

  // Bob, connecté, ne joue pas : seul l'hôte peut le remplacer, et la partie repart.
  bob.send({ t: 'replace_by_bot', seat: 0 });
  await bob.waitFor((m) => m.t === 'error');
  const replaced = bob.waitFor((m) => m.t === 'state' && m.room.yourSeat === null);
  alice.send({ t: 'replace_by_bot', seat: 1 });
  await replaced;
  await alice.waitFor((m) => m.t === 'state' && m.game.version > mine.game.version + 2, 20000);

  // Bob revient avec le code : il reprend sa place, à lui.
  bob.send({ t: 'leave' });
  await bob.waitFor((m) => m.t === 'left');
  bob.send({ t: 'join', code, name: 'Bob' });
  await bob.waitFor((m) => m.t === 'state' && m.room.yourSeat === 1);

  // Bob quitte en pleine partie : sa place l'attend (délai, puis pilote automatique), et il la retrouve.
  const gone = alice.waitFor((m) => m.t === 'state' && m.room.seats[1].left === true);
  bob.send({ t: 'leave' });
  await bob.waitFor((m) => m.t === 'left');
  const g = await gone;
  assert.equal(g.room.seats[1].kind, 'human');
  assert.equal(g.room.seats[1].connected, false);
  assert.ok(g.room.seats[1].autopilotIn >= 0);
  await alice.waitFor((m) => m.t === 'state' && m.game.version > g.game.version + 4, 30000); // la partie continue sans lui
  bob.send({ t: 'join', code, name: 'Bob' });
  const back = await bob.waitFor((m) => m.t === 'state' && m.room.yourSeat === 1);
  assert.equal(back.room.seats[1].left, false);
  assert.ok(back.me.hand);

  // Bob perd la connexion : le temps qu'il lui reste pour revenir est annoncé.
  bob.close();
  const away = await alice.waitFor((m) => m.t === 'state' && m.room.seats[1].connected === false);
  assert.ok(away.room.seats[1].autopilotIn >= 0);
}
