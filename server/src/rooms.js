/**
 * Gestion des parties privées (« rooms ») : un code à 5 caractères, 4 places,
 * des bots pour compléter, reconnexion transparente et pilote automatique
 * quand un joueur est déconnecté depuis trop longtemps.
 */
import { randomUUID, randomInt } from 'node:crypto';
import * as E from './engine.js';
import { botExchange, botPlan, BOT_LEVELS, DEFAULT_BOT_LEVEL } from './bot.js';

const CODE_CHARS = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
const CODE_LEN = 5;
const BOT_NAMES = ['Gaston', 'Ginette', 'Réjean', 'Huguette', 'Lucien', 'Pierrette', 'Marcel', 'Yvette', 'Rosaire', 'Thérèse'];
const MAX_NAME = 16;
const MAX_CHAT = 200;
const CHAT_HISTORY = 60;

export class UserError extends Error {}

export function cleanName(n) {
  return String(n ?? '')
    .replace(/[\u0000-\u001f\u007f<>]/g, '')
    .replace(/\s+/g, ' ')
    .trim()
    .slice(0, MAX_NAME);
}

function send(ws, msg) {
  if (ws && ws.readyState === 1) ws.send(JSON.stringify(msg));
}

export class RoomManager {
  constructor({
    botDelay = 1100, // pause avant qu'un bot joue (laisse le temps de voir les animations)
    sevenStepDelay = 900,
    exchangeDelay = 700,
    graceMs = 30000, // délai avant que le pilote automatique remplace un joueur déconnecté
    roomTtlMs = 30 * 60 * 1000,
    logger = console,
  } = {}) {
    Object.assign(this, { botDelay, sevenStepDelay, exchangeDelay, graceMs, roomTtlMs, logger });
    this.rooms = new Map();
    this.clients = new Map();
    /** Adresses du réseau local, à afficher pour inviter des amis. */
    this.lanUrls = [];
    this.cleanupTimer = setInterval(() => this.cleanup(), 60_000);
    this.cleanupTimer.unref?.();
  }

  // ---------------------------------------------------------------- adresses à partager

  serverInfo() {
    return { t: 'server_info', lanUrls: this.lanUrls };
  }

  // ---------------------------------------------------------------- connexions

  connect(ws) {
    const conn = { ws, client: null };
    ws.on('message', (data) => {
      let msg;
      try {
        msg = JSON.parse(data.toString());
      } catch {
        return send(ws, { t: 'error', message: 'Message illisible.' });
      }
      try {
        this.handle(conn, msg);
      } catch (err) {
        if (err instanceof E.RuleError || err instanceof UserError) send(ws, { t: 'error', message: err.message });
        else {
          this.logger.error(err);
          send(ws, { t: 'error', message: 'Erreur interne du serveur.' });
        }
      }
    });
    ws.on('close', () => this.disconnect(conn));
    ws.on('error', () => {});
    return conn;
  }

  handle(conn, msg) {
    if (!msg || typeof msg.t !== 'string') return;
    if (msg.t === 'hello') return this.hello(conn, msg);
    if (msg.t === 'ping') return send(conn.ws, { t: 'pong', ts: msg.ts });
    const client = conn.client;
    if (!client) throw new UserError('Connexion non initialisée (hello manquant).');
    const room = client.roomCode ? this.rooms.get(client.roomCode) : null;
    switch (msg.t) {
      case 'create':
        return this.createRoom(client, msg);
      case 'join':
        return this.joinRoom(client, msg);
      case 'leave':
        if (room) room.leave(client, true);
        else send(client.ws, { t: 'left' });
        return;
      case 'rename': {
        const name = cleanName(msg.name);
        if (!name) throw new UserError('Nom invalide.');
        client.name = name;
        if (room) room.renamed(client);
        return;
      }
      default:
        if (!room) throw new UserError("Tu n'es dans aucune partie.");
        return room.handle(client, msg);
    }
  }

  hello(conn, msg) {
    const id =
      typeof msg.clientId === 'string' && /^[A-Za-z0-9_-]{8,64}$/.test(msg.clientId) ? msg.clientId : randomUUID();
    let client = this.clients.get(id);
    if (!client) {
      client = { id, name: 'Joueur', ws: null, roomCode: null, lastSeen: Date.now() };
      this.clients.set(id, client);
    }
    if (client.ws && client.ws !== conn.ws) {
      send(client.ws, { t: 'error', message: 'Cette session a été ouverte ailleurs.' });
      try {
        client.ws.close(4000, 'replaced');
      } catch {
        /* déjà fermé */
      }
    }
    if (conn.client && conn.client !== client && conn.client.ws === conn.ws) conn.client.ws = null;
    client.ws = conn.ws;
    client.lastSeen = Date.now();
    conn.client = client;
    const name = cleanName(msg.name);
    if (name) client.name = name;
    let room = client.roomCode ? this.rooms.get(client.roomCode) : null;
    if (client.roomCode && !room) client.roomCode = null;
    send(conn.ws, { t: 'welcome', clientId: id, name: client.name, roomCode: client.roomCode });
    send(conn.ws, this.serverInfo());
    if (room) room.reconnected(client);
  }

  disconnect(conn) {
    const c = conn.client;
    if (!c || c.ws !== conn.ws) return;
    c.ws = null;
    c.lastSeen = Date.now();
    const room = c.roomCode ? this.rooms.get(c.roomCode) : null;
    if (room) room.disconnected(c);
  }

  // ---------------------------------------------------------------- rooms

  newCode() {
    for (;;) {
      let code = '';
      for (let i = 0; i < CODE_LEN; i++) code += CODE_CHARS[randomInt(CODE_CHARS.length)];
      if (!this.rooms.has(code)) return code;
    }
  }

  createRoom(client, msg) {
    const name = cleanName(msg.name);
    if (name) client.name = name;
    this.leaveCurrent(client);
    const room = new Room(this, this.newCode(), client.id);
    if (msg.options) room.options = E.normalizeOptions(msg.options);
    this.rooms.set(room.code, room);
    room.join(client);
    return room;
  }

  joinRoom(client, msg) {
    const code = String(msg.code ?? '')
      .toUpperCase()
      .replace(/[^A-Z0-9]/g, '');
    const room = this.rooms.get(code);
    if (!room) throw new UserError(`Aucune partie ne porte le code « ${code || '?'} ».`);
    const name = cleanName(msg.name);
    if (name) client.name = name;
    if (client.roomCode && client.roomCode !== code) this.leaveCurrent(client);
    room.join(client);
    return room;
  }

  leaveCurrent(client) {
    const r = client.roomCode ? this.rooms.get(client.roomCode) : null;
    if (r) r.leave(client, false);
    client.roomCode = null;
  }

  cleanup(now = Date.now()) {
    for (const room of this.rooms.values()) {
      const anyone = [...room.members].some((id) => this.clients.get(id)?.ws);
      if (anyone) room.idleSince = null;
      else if (!room.idleSince) room.idleSince = now;
      else if (now - room.idleSince > this.roomTtlMs) room.destroy();
    }
    for (const [id, c] of this.clients) {
      if (!c.ws && !c.roomCode && now - c.lastSeen > 2 * 3600_000) this.clients.delete(id);
    }
  }

  close() {
    clearInterval(this.cleanupTimer);
    for (const room of this.rooms.values()) clearTimeout(room.timer);
  }
}

class Room {
  constructor(mgr, code, hostId) {
    this.mgr = mgr;
    this.code = code;
    this.hostId = hostId;
    this.members = new Set();
    this.seats = [null, null, null, null]; // {kind:'human', clientId, name} | {kind:'bot', name}
    this.options = { ...E.DEFAULT_OPTIONS };
    this.status = 'lobby'; // 'lobby' | 'playing' | 'finished'
    this.game = null;
    this.chat = [];
    this.timer = null;
    this.botPlans = new Map(); // seat -> {version, keys}
    this.disconnectedAt = new Map();
    this.idleSince = null;
  }

  client(id) {
    return this.mgr.clients.get(id);
  }
  isConnected(id) {
    const c = this.client(id);
    return !!c?.ws && c.roomCode === this.code;
  }
  seatOf(id) {
    return this.seats.findIndex((s) => s?.kind === 'human' && s.clientId === id);
  }
  /** Hôte effectif : si l'hôte est absent, n'importe quel membre connecté peut reprendre la main. */
  canHost(clientId) {
    return clientId === this.hostId || (!this.isConnected(this.hostId) && this.isConnected(clientId));
  }
  requireHost(client) {
    if (!this.canHost(client.id)) throw new UserError("Seule la personne qui a créé la partie (l'hôte) peut faire ça.");
    this.hostId = client.id;
  }
  requireLobby() {
    if (this.status !== 'lobby') throw new UserError('Impossible pendant une partie.');
  }
  seatIndex(v) {
    const s = Number(v);
    if (!Number.isInteger(s) || s < 0 || s > 3) throw new UserError('Place invalide.');
    return s;
  }
  botName() {
    const used = new Set(this.seats.filter(Boolean).map((s) => s.name));
    return BOT_NAMES.find((n) => !used.has(n)) ?? `Bot ${used.size + 1}`;
  }

  // ---------------------------------------------------------------- membres

  join(client) {
    this.members.add(client.id);
    client.roomCode = this.code;
    this.disconnectedAt.delete(client.id);
    if (!this.hostId || !this.members.has(this.hostId)) this.hostId = client.id;
    this.takeBackSeat(client);
    const seat = this.seatOf(client.id);
    if (seat >= 0) this.seats[seat].name = client.name;
    else if (this.status === 'lobby') {
      const free = this.seats.findIndex((s) => !s);
      if (free >= 0) this.seats[free] = { kind: 'human', clientId: client.id, name: client.name };
    }
    send(client.ws, { t: 'chat_history', messages: this.chat });
    this.systemChat(`${client.name} a rejoint la table.`);
    this.update();
  }

  /** Remplacé par un bot à la demande de l'hôte, puis revenu : il reprend sa place. */
  takeBackSeat(client) {
    if (this.status !== 'playing' || this.seatOf(client.id) >= 0) return;
    const s = this.seats.findIndex((st) => st?.kind === 'bot' && st.was === client.id);
    if (s < 0) return;
    this.seats[s] = { kind: 'human', clientId: client.id, name: client.name };
    this.botPlans.delete(s);
  }

  /** Place d'un joueur parti (« Quitter ») : elle l'attend jusqu'à la fin de la partie. */
  hasLeft(st) {
    return st?.kind === 'human' && !this.members.has(st.clientId);
  }

  reconnected(client) {
    const wasAway = this.disconnectedAt.delete(client.id);
    if (wasAway) this.takeBackSeat(client);
    send(client.ws, { t: 'chat_history', messages: this.chat });
    if (wasAway && this.status === 'playing' && this.seatOf(client.id) >= 0) this.systemChat(`${client.name} est de retour.`);
    this.update();
  }

  disconnected(client) {
    this.disconnectedAt.set(client.id, Date.now());
    if (this.status === 'playing' && this.seatOf(client.id) >= 0) this.systemChat(`${client.name} a perdu la connexion.`);
    this.update();
  }

  renamed(client) {
    const seat = this.seatOf(client.id);
    if (seat >= 0) this.seats[seat].name = client.name;
    this.update();
  }

  leave(client, notify) {
    const seat = this.seatOf(client.id);
    if (seat >= 0 && this.status === 'lobby') this.seats[seat] = null;
    this.members.delete(client.id);
    this.disconnectedAt.delete(client.id);
    client.roomCode = null;
    const waits = seat >= 0 && this.status === 'playing';
    // Sa place l'attend : même délai qu'une connexion perdue, puis le pilote automatique joue jusqu'à son retour.
    if (waits) this.disconnectedAt.set(client.id, Date.now());
    if (notify) send(client.ws, { t: 'left' });
    if (this.members.size === 0) return this.destroy();
    if (this.hostId === client.id)
      this.hostId = [...this.members].find((id) => this.isConnected(id)) ?? [...this.members][0];
    if (waits) this.systemChat(`${client.name} a quitté la partie : sa place l'attend.`);
    else this.systemChat(`${client.name} a quitté la table.`);
    this.update();
  }

  destroy() {
    clearTimeout(this.timer);
    this.timer = null;
    for (const id of this.members) {
      const c = this.client(id);
      if (c && c.roomCode === this.code) c.roomCode = null;
    }
    this.members.clear();
    this.mgr.rooms.delete(this.code);
  }

  // ---------------------------------------------------------------- commandes

  handle(client, msg) {
    switch (msg.t) {
      case 'sit':
        return this.sit(client, msg.seat);
      case 'add_bot':
        return this.addBot(client, msg.seat);
      case 'clear_seat':
        return this.clearSeat(client, msg.seat);
      case 'bot_level':
        return this.setBotLevel(client, msg.seat, msg.level);
      case 'replace_by_bot':
        return this.replaceByBot(client, msg.seat);
      case 'options':
        return this.setOptions(client, msg.options);
      case 'start':
        return this.start(client);
      case 'to_lobby':
        return this.toLobby(client);
      case 'exchange':
        return this.exchange(client, msg.card);
      case 'act':
        return this.act(client, msg.key, msg.v);
      case 'chat':
        return this.say(client, msg.text);
      default:
        throw new UserError(`Commande inconnue : ${msg.t}`);
    }
  }

  sit(client, seatV) {
    const seat = this.seatIndex(seatV);
    const cur = this.seatOf(client.id);
    if (cur === seat) return;
    const target = this.seats[seat];
    if (this.status === 'lobby') {
      if (target) throw new UserError('Cette place est déjà prise.');
      if (cur >= 0) this.seats[cur] = null;
      this.seats[seat] = { kind: 'human', clientId: client.id, name: client.name };
    } else {
      if (cur >= 0) throw new UserError('Tu as déjà une place dans cette partie.');
      if (!target || (target.kind !== 'bot' && !this.hasLeft(target))) throw new UserError("En cours de partie, on ne peut prendre que la place d'un bot.");
      this.seats[seat] = { kind: 'human', clientId: client.id, name: client.name };
      this.botPlans.delete(seat);
      this.systemChat(`${client.name} prend la place de ${target.name}.`);
    }
    this.update();
  }

  addBot(client, seatV) {
    this.requireHost(client);
    this.requireLobby();
    const seat = this.seatIndex(seatV);
    if (this.seats[seat]) throw new UserError('Cette place est déjà prise.');
    this.seats[seat] = { kind: 'bot', name: this.botName(), level: DEFAULT_BOT_LEVEL };
    this.update();
  }

  /** Niveau d'un bot (facile, moyen, fort), choisi par l'hôte dans le salon. */
  setBotLevel(client, seatV, level) {
    this.requireHost(client);
    this.requireLobby();
    const seat = this.seatIndex(seatV);
    const st = this.seats[seat];
    if (!st || st.kind !== 'bot') throw new UserError("Il n'y a pas de bot à cette place.");
    if (!Object.hasOwn(BOT_LEVELS, level)) throw new UserError('Niveau inconnu.');
    st.level = level;
    this.update();
  }

  clearSeat(client, seatV) {
    this.requireHost(client);
    this.requireLobby();
    const seat = this.seatIndex(seatV);
    const st = this.seats[seat];
    if (!st) return;
    if (st.kind === 'human' && st.clientId === client.id) throw new UserError('Utilise « Quitter » pour libérer ta propre place.');
    this.seats[seat] = null;
    this.update();
  }

  setOptions(client, options) {
    this.requireHost(client);
    this.requireLobby();
    this.options = E.normalizeOptions({ ...this.options, ...(options || {}) });
    this.update();
  }

  start(client) {
    this.requireHost(client);
    if (this.status === 'playing') throw new UserError('La partie est déjà commencée.');
    for (let s = 0; s < 4; s++) if (!this.seats[s] || this.hasLeft(this.seats[s])) this.seats[s] = { kind: 'bot', name: this.botName(), level: DEFAULT_BOT_LEVEL };
    this.game = E.createGame({ options: this.options });
    this.status = 'playing';
    this.botPlans.clear();
    this.systemChat('La partie commence ! Bonne chance.');
    this.update();
  }

  toLobby(client) {
    this.requireHost(client);
    if (this.status === 'playing') throw new UserError("La partie n'est pas terminée.");
    this.status = 'lobby';
    this.game = null;
    this.seats = this.seats.map((st) => (this.hasLeft(st) ? null : st));
    this.update();
  }

  requirePlayer(client) {
    const seat = this.seatOf(client.id);
    if (seat < 0 || !this.game) throw new UserError("Tu n'as pas de place dans cette partie.");
    return seat;
  }

  exchange(client, card) {
    const seat = this.requirePlayer(client);
    E.chooseExchange(this.game, seat, String(card));
    this.gameChanged();
  }

  /** Hôte, en cours de partie : un bot prend la place d'un joueur absent (qui peut la reprendre avec « sit »). */
  replaceByBot(client, seatV) {
    this.requireHost(client);
    const seat = this.seatIndex(seatV);
    if (this.status !== 'playing') throw new UserError("La partie n'est pas en cours.");
    const st = this.seats[seat];
    if (st?.kind !== 'human') throw new UserError("Il n'y a pas de joueur à remplacer à cette place.");
    if (st.clientId === client.id) throw new UserError('Utilise « Quitter » pour libérer ta propre place.');
    this.seats[seat] = { kind: 'bot', name: this.botName(), level: DEFAULT_BOT_LEVEL, was: st.clientId };
    this.botPlans.delete(seat);
    this.systemChat(`La place de ${st.name} est prise par ${this.seats[seat].name} (bot).`);
    this.update();
  }

  /** `v` (facultatif) : version de la partie vue par le joueur ; un coup envoyé deux fois n'est joué qu'une fois. */
  act(client, key, v) {
    const seat = this.requirePlayer(client);
    if (v !== undefined && v !== this.game.version) return this.sendState(client);
    E.applyAction(this.game, seat, String(key));
    this.botPlans.delete(seat);
    this.gameChanged();
  }

  say(client, text) {
    const t = String(text ?? '')
      .replace(/[\u0000-\u001f\u007f]/g, ' ')
      .trim()
      .slice(0, MAX_CHAT);
    if (!t) return;
    const seat = this.seatOf(client.id);
    this.pushChat({ from: client.name, seat: seat >= 0 ? seat : null, text: t, ts: Date.now() });
  }

  systemChat(text) {
    this.pushChat({ from: null, seat: null, text, ts: Date.now(), system: true });
  }

  pushChat(message) {
    this.chat.push(message);
    if (this.chat.length > CHAT_HISTORY) this.chat.shift();
    for (const id of this.members) send(this.client(id)?.ws, { t: 'chat', message });
  }

  // ---------------------------------------------------------------- état & diffusion

  gameChanged() {
    if (this.game?.phase === 'over' && this.status === 'playing') {
      this.status = 'finished';
      const w = this.game.winner;
      this.systemChat(`Victoire de ${this.seats[w].name} et ${this.seats[w + 2].name} !`);
    }
    this.update();
  }

  update() {
    this.broadcast();
    this.schedule();
  }

  fmt(text) {
    return String(text).replace(/\{p(\d)\}/g, (_, d) => this.seats[+d]?.name ?? E.COLOR_NAMES[+d]);
  }

  publicGame() {
    const pub = E.publicState(this.game);
    // text : en français, noms insérés ; m : message traduisible, affiché par le client dans sa langue.
    pub.log = pub.log.map((l) => ({ seat: l.seat, text: this.fmt(l.text), m: l.m }));
    return pub;
  }

  meView(seat) {
    const p = E.privateState(this.game, seat);
    p.actions = p.actions.map((a) => ({ ...a, label: this.fmt(a.label) }));
    return p;
  }

  roomView(clientId, seat) {
    const now = Date.now();
    return {
      code: this.code,
      status: this.status,
      options: { ...this.options },
      youAreHost: this.canHost(clientId),
      yourSeat: seat >= 0 ? seat : null,
      seats: this.seats.map((st) => {
        if (!st) return { kind: 'empty', name: '', connected: false };
        if (st.kind === 'bot') return { kind: 'bot', name: st.name, connected: true, level: st.level ?? DEFAULT_BOT_LEVEL };
        const connected = this.isConnected(st.clientId);
        const since = this.disconnectedAt.get(st.clientId);
        return {
          kind: 'human',
          name: st.name,
          connected,
          isYou: st.clientId === clientId,
          left: this.hasLeft(st),
          isHost: st.clientId === this.hostId,
          autopilot: !connected && this.status === 'playing' && since !== undefined && now - since >= this.mgr.graceMs,
          // Joueur déconnecté : temps (ms) qu'il lui reste pour revenir avant que le pilote automatique joue.
          autopilotIn: !connected && this.status === 'playing' && since !== undefined ? Math.max(0, since + this.mgr.graceMs - now) : null,
        };
      }),
      spectators: [...this.members]
        .filter((id) => this.seatOf(id) < 0)
        .map((id) => this.client(id)?.name ?? '?'),
    };
  }

  broadcast() {
    const game = this.game ? this.publicGame() : null;
    for (const id of this.members) this.sendState(this.client(id), game);
  }

  sendState(client, game = this.game ? this.publicGame() : null) {
    if (!client?.ws) return;
    const seat = this.seatOf(client.id);
    send(client.ws, {
      t: 'state',
      room: this.roomView(client.id, seat),
      game,
      me: this.game && seat >= 0 ? this.meView(seat) : null,
    });
  }

  // ---------------------------------------------------------------- bots & pilote automatique

  /** Niveau de jeu d'une place : celui du bot, ou « fort » pour le pilote automatique d'un joueur absent. */
  botLevel(seat) {
    const st = this.seats[seat];
    return st?.kind === 'bot' ? st.level ?? DEFAULT_BOT_LEVEL : 'fort';
  }

  /** Instant à partir duquel la place est jouée automatiquement (Infinity : humain présent). */
  autoAt(seat, now) {
    const st = this.seats[seat];
    if (!st || st.kind === 'bot') return now;
    if (this.isConnected(st.clientId)) return Infinity;
    return (this.disconnectedAt.get(st.clientId) ?? now) + this.mgr.graceMs;
  }

  schedule() {
    clearTimeout(this.timer);
    this.timer = null;
    const g = this.game;
    if (!g || g.phase === 'over' || this.status !== 'playing') return;
    const now = Date.now();
    if (g.phase === 'exchange') {
      let wait = Infinity;
      const ready = [];
      for (let s = 0; s < 4; s++) {
        if (g.exchange[s]) continue;
        const t = this.autoAt(s, now);
        if (t <= now) ready.push(s);
        else wait = Math.min(wait, t - now);
      }
      if (ready.length) this.timer = setTimeout(() => this.runExchange(ready, g.version), this.mgr.exchangeDelay);
      else if (wait < Infinity) this.timer = setTimeout(() => this.update(), wait + 20);
      return;
    }
    const seat = g.turn;
    const t = this.autoAt(seat, now);
    if (t === Infinity) return;
    const base = g.seven ? this.mgr.sevenStepDelay : this.mgr.botDelay;
    const delay = Math.max(base, t - now);
    const version = g.version;
    this.timer = setTimeout(() => this.runBot(seat, version), delay);
  }

  runExchange(seats, version) {
    this.timer = null;
    const g = this.game;
    if (!g || g.version !== version || g.phase !== 'exchange') return this.schedule();
    for (const s of seats) if (!g.exchange[s] && g.phase === 'exchange') E.chooseExchange(g, s, botExchange(g, s, this.botLevel(s)));
    this.gameChanged();
  }

  runBot(seat, version) {
    this.timer = null;
    const g = this.game;
    if (!g || g.version !== version || g.turn !== seat || g.phase !== 'play') return this.schedule();
    try {
      let plan = this.botPlans.get(seat);
      let keys = plan && plan.version === version ? plan.keys : botPlan(g, seat, Math.random, this.botLevel(seat));
      try {
        E.applyAction(g, seat, keys[0]);
      } catch {
        // Plan vide ou refusé : le premier coup permis, pour ne jamais bloquer la table.
        keys = [E.legalActions(g, seat)[0].key];
        E.applyAction(g, seat, keys[0]);
      }
      if (keys.length > 1 && g.turn === seat && g.seven) this.botPlans.set(seat, { version: g.version, keys: keys.slice(1) });
      else this.botPlans.delete(seat);
    } catch (err) {
      this.mgr.logger.error('Erreur du bot', err);
      return;
    }
    this.gameChanged();
  }
}
