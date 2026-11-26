import test from 'node:test';
import assert from 'node:assert/strict';
import { createTockServer } from '../src/server.js';
import { extractTunnelUrl } from '../src/online.js';

test('npm run online : repère l’adresse publique dans le journal de cloudflared', () => {
  const line =
    '2026-11-26T10:00:00Z INF |  https://tomato-river-gentle-sample.trycloudflare.com                                |';
  assert.equal(extractTunnelUrl(line), 'https://tomato-river-gentle-sample.trycloudflare.com');
  assert.equal(extractTunnelUrl('2026-11-26T10:00:00Z INF Starting tunnel'), null);
});

/** Petit client de test au-dessus du WebSocket natif de Node (≥ 22). */
class TestClient {
  constructor(url, { clientId, name, autoplay = true } = {}) {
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

test('partie complète en ligne : room privée, 2 humains + 2 bots, reconnexion, pilote auto', async (t) => {
  const app = createTockServer({ botDelay: 1, sevenStepDelay: 1, exchangeDelay: 1, graceMs: 200, logger: { error() {} } });
  const port = await app.listen(0, '127.0.0.1');
  const url = `ws://127.0.0.1:${port}/ws`;
  t.after(() => app.close());

  // Le client web est servi par le même serveur.
  const page = await fetch(`http://127.0.0.1:${port}/api/cards`).then((r) => r.json());
  assert.ok(Array.isArray(page.files));

  const alice = new TestClient(url, { name: 'Alice', autoplay: false });
  await alice.open();
  await alice.waitFor((m) => m.t === 'welcome');
  alice.send({ t: 'create', name: 'Alice' });
  const created = await alice.waitFor((m) => m.t === 'state');
  const code = created.room.code;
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

  // Seul l'hôte lance la partie ; les places vides sont prises par des bots.
  bob.send({ t: 'start' });
  await bob.waitFor((m) => m.t === 'error');
  alice.send({ t: 'options', options: { blockedHand: 'all' } });
  await alice.waitFor((m) => m.t === 'state' && m.room.options.blockedHand === 'all');
  alice.autoplay = bob.autoplay = true;
  alice.send({ t: 'start' });
  const started = await alice.waitFor((m) => m.t === 'state' && m.room.status === 'playing');
  assert.deepEqual(
    started.room.seats.map((s) => s.kind),
    ['human', 'human', 'bot', 'bot'],
  );
  assert.equal(started.me.hand.length, 5);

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
});
