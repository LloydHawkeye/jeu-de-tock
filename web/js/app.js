import { Net } from './net.js';
import { Board } from './board.js';
import { renderCard, loadCardImages, cardName, powerText, rankOf, cardImageCount, setCardRules, eaterRank } from './cards.js';
import { SEAT_COLORS, TEAM_NAMES, BASE, isHome, partnerOf, teamOf } from './constants.js';
import { sfx, unlockAudio, isSoundEnabled, setSoundEnabled } from './sound.js';
import { t, tm, setLang, getLang, defaultLang, translatePage, LANGS } from './i18n.js';

// ======================================================================== config
const $ = (sel, root = document) => root.querySelector(sel);
const $$ = (sel, root = document) => [...root.querySelectorAll(sel)];
const params = new URLSearchParams(location.search);
const WS_URL = `${location.protocol === 'https:' ? 'wss' : 'ws'}://${location.host}/ws`;

const store = {
  get(k, d = null) {
    try {
      const v = localStorage.getItem(k);
      return v === null ? d : JSON.parse(v);
    } catch {
      return d;
    }
  },
  set(k, v) {
    try {
      localStorage.setItem(k, JSON.stringify(v));
    } catch {
      /* ignore */
    }
  },
};
const tabStore = {
  get(k) {
    try {
      return sessionStorage.getItem(k);
    } catch {
      return null;
    }
  },
  set(k, v) {
    try {
      sessionStorage.setItem(k, v);
    } catch {
      /* ignore */
    }
  },
};

// ======================================================================== état
const S = {
  clientId: tabStore.get('tock.clientId'),
  name: store.get('tock.name', ''),
  connected: false,
  welcomed: false,
  room: null,
  game: null,
  me: null,
  chat: [],
  autoJoin: (params.get('room') || '').toUpperCase(),
  serverInfo: { lanUrls: [] },
};
const ui = {
  screen: 'home',
  selectedCard: null,
  selectedPawn: null,
  hoverCard: null,
  hoverPawn: null,
  hoverTarget: null,
  busy: false,
  tab: 'log',
  unread: 0,
  sentExchangeDeal: null,
  sentActVersion: -1,
  sentAt: 0, // dernier coup envoyé ; sans réponse au bout de 5 s, on redemande l'état
  autopilotAt: {}, // place → instant où un bot jouera pour ce joueur déconnecté
  awaitedKey: '',
  awaitedSince: 0,
  winShownFor: null,
  gameSerial: 0, // augmente à chaque nouvelle partie reçue
};

const net = new Net(WS_URL);
const board = new Board($('#board'), {
  onPawnClick,
  onPawnHover: (s, i) => {
    ui.hoverPawn = s === null ? null : `${s}.${i}`;
    renderMarks();
  },
  onTargetClick: (key) => {
    const a = actions().find((x) => x.key === key);
    if (a) act(a);
  },
  onTargetHover: (key) => {
    ui.hoverTarget = key;
    renderMarks();
  },
});

// ======================================================================== utilitaires
const esc = (s) => String(s).replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]);
const refStr = (p) => `${p[0]}.${p[1]}`;
const mySeat = () => S.room?.yourSeat ?? null;
const seatName = (s) => S.room?.seats?.[s]?.name || t(SEAT_COLORS[s].name);
/** Message du serveur dans ma langue, avec les noms des joueurs à la place des {pN}. */
const msgOf = (m, fallback = '') => (m ? tm(m) : tm(fallback)).replace(/\{p(\d)\}/g, (_, d) => seatName(Number(d)));
const who = (s) => `<span class="who" style="color:${SEAT_COLORS[s].light}">${esc(seatName(s))}</span>`;
const isMyTurn = () => !!S.game && S.game.phase === 'play' && S.game.turn === mySeat() && mySeat() !== null && !ui.busy;
const actions = () => (isMyTurn() && S.me?.actions) || [];

function toast(text, kind = '') {
  const el = document.createElement('div');
  el.className = `toast ${kind}`;
  el.textContent = text;
  $('#toasts').appendChild(el);
  setTimeout(() => el.remove(), kind === 'error' ? 4200 : 3200);
}

function send(msg) {
  const ok = net.send(msg);
  if (!ok) toast(t('Pas de connexion au serveur… nouvelle tentative en cours.'), 'error');
  return ok;
}

/** Coups proposés pour la sélection en cours (carte choisie, ou 7 en cours). */
/**
 * Valet qui échange deux de ses propres pions (option de la table) : rien ne bouge, ça revient à passer. Il se
 * joue par un bouton, pas en cliquant sur les pions (un clic pour changer de pion jouerait le Valet pour rien).
 */
const isOwnSwap = (a) => a.type === 'swap' && a.with[0] === a.pawn[0];

/** Coups jouables sur le plateau avec la carte choisie (ou la suite d'un 7). */
function choices() {
  const acts = actions();
  if (!acts.length) return [];
  if (S.game.seven) return acts.filter((a) => a.type === 'seven');
  if (!ui.selectedCard) return [];
  return acts.filter((a) => a.card === ui.selectedCard && a.type !== 'discard' && !isOwnSwap(a));
}

// ======================================================================== réseau
net.addEventListener('open', () => {
  S.connected = true;
  renderConn();
  send({ t: 'hello', clientId: S.clientId, name: S.name });
});
net.addEventListener('close', () => {
  S.connected = false;
  renderConn();
});
net.addEventListener('message', (e) => onMessage(e.detail));

function onMessage(msg) {
  switch (msg.t) {
    case 'welcome':
      S.welcomed = true;
      // (Re)connecté : un coup envoyé juste avant la coupure a pu se perdre. L'état qui suit dit s'il est arrivé.
      ui.sentActVersion = -1;
      ui.sentExchangeDeal = null;
      S.clientId = msg.clientId;
      tabStore.set('tock.clientId', msg.clientId);
      if (!msg.roomCode) {
        S.room = S.game = S.me = null;
        render();
        if (S.autoJoin && S.name) {
          send({ t: 'join', code: S.autoJoin, name: S.name });
          S.autoJoin = '';
        }
      }
      break;
    case 'state':
      enqueue(msg);
      break;
    case 'server_info':
      S.serverInfo = { lanUrls: msg.lanUrls || [] };
      if (ui.screen === 'lobby') renderLobby();
      break;
    case 'chat':
      S.chat.push(msg.message);
      if (S.chat.length > 80) S.chat.shift();
      if (ui.screen === 'game' && ui.tab !== 'chat' && !msg.message.system) ui.unread++;
      renderChat();
      break;
    case 'chat_history':
      S.chat = msg.messages || [];
      renderChat();
      break;
    case 'error':
      ui.sentActVersion = -1;
      if (/Aucune partie/.test(msg.message)) {
        S.autoJoin = '';
        history.replaceState(null, '', urlFor(null));
      }
      toast(msgOf(msg.m, msg.message), 'error');
      break;
    case 'closed':
      // L'hôte a arrêté d'héberger, ou fermé son jeu : retour à l'accueil, sans essayer de se reconnecter.
      net.stop();
      S.connected = false;
      S.closedMsg = msg.message || '';
      S.room = S.game = S.me = null;
      S.chat = [];
      forgetSent();
      history.replaceState(null, '', urlFor(null));
      render();
      renderConn();
      toast(msgOf(null, msg.message), 'error');
      break;
    case 'left':
      S.room = S.game = S.me = null;
      S.chat = [];
      forgetSent();
      history.replaceState(null, '', urlFor(null));
      render();
      break;
    default:
      break;
  }
}

function urlFor(code) {
  const p = new URLSearchParams();
  if (code) p.set('room', code);
  const q = p.toString();
  return location.pathname + (q ? `?${q}` : '');
}

// File d'attente des états : chaque coup est animé avant d'afficher le suivant.
const queue = [];
let processing = false;
function enqueue(msg) {
  msg.at = Date.now();
  queue.push(msg);
  if (!processing) processQueue();
}
async function processQueue() {
  processing = true;
  while (queue.length) {
    const msg = queue.shift();
    const prev = S.game;
    const prevRoom = S.room;
    S.room = msg.room;
    S.me = msg.me;
    ui.autopilotAt = {};
    S.room?.seats.forEach((st, s) => {
      if (Number.isFinite(st.autopilotIn)) ui.autopilotAt[s] = msg.at + st.autopilotIn;
    });
    if (S.room && (!prevRoom || prevRoom.code !== S.room.code)) {
      history.replaceState(null, '', urlFor(S.room.code));
      store.set('tock.last', { clientId: S.clientId, code: S.room.code, ts: Date.now() });
    }
    board.setView(mySeat());
    const g = msg.game;
    // Nouvelle partie (autre salon, revanche, partie relancée après « Quitter ») : les numéros de donne
    // et de version repartent de zéro, donc on oublie ce qui a été envoyé dans la partie d'avant.
    if (g && (!prev || prevRoom?.code !== S.room?.code || g.version < prev.version)) forgetSent();
    const animate =
      prev &&
      g &&
      g.version === prev.version + 1 &&
      g.events?.length &&
      queue.length < 4 &&
      ui.screen === 'game' &&
      !document.hidden;
    if (animate) {
      ui.busy = true;
      ui.hoverPawn = ui.hoverTarget = null;
      board.setMarks({});
      try {
        await board.play(g.events, g.pawns, g.fresh, sfx);
      } catch (err) {
        console.error(err);
      }
    } else if (g) board.snap(g.pawns, g.fresh);
    S.game = g;
    ui.busy = false;
    afterState(prev);
    render();
  }
  processing = false;
}

const BOT_LEVELS = ['facile', 'moyen', 'fort'];

/** Joueur qui commence la donne en cours (à gauche du donneur ; il change quand le paquet est rebattu). */
const starter = () => (S.game.dealer + 1) % 4;

/** Bandeau au milieu du plateau, qui s'efface tout seul. */
function showBanner(title, sub = '') {
  const el = $('#board-banner');
  el.querySelector('b').textContent = title;
  el.querySelector('span').textContent = sub;
  el.classList.remove('show');
  void el.offsetWidth; // relance l'animation
  el.classList.add('show');
}

function forgetSent() {
  ui.sentExchangeDeal = null;
  ui.sentActVersion = -1;
  ui.gameSerial++;
}

/**
 * La partie a bougé : on oublie la carte et le pion choisis… sauf pendant l'échange, où les quatre joueurs
 * choisissent en même temps. Quand un autre joueur (ou un bot) donne sa carte, ma main ne change pas : la carte
 * que je suis en train de choisir reste choisie jusqu'à ce que je la donne.
 */
function updateSelection(prev) {
  const g = S.game;
  const me = S.me;
  const stillExchanging =
    prev?.phase === 'exchange' &&
    g.phase === 'exchange' &&
    prev.dealNo === g.dealNo &&
    me &&
    !me.exchangeCard &&
    ui.sentExchangeDeal !== g.dealNo;
  if (!stillExchanging || !me.hand.includes(ui.selectedCard)) ui.selectedCard = null;
  ui.selectedPawn = null;
  ui.hoverPawn = ui.hoverTarget = null;
}

function afterState(prev) {
  const g = S.game;
  if (!g) {
    ui.winShownFor = null;
    return;
  }
  if (!prev || prev.version !== g.version) updateSelection(prev);
  const seat = mySeat();
  // Nouvelle donne : qui commencera (il change quand le paquet est rebattu) et paquet rebattu.
  if (g.phase === 'exchange' && (!prev || prev.dealNo !== g.dealNo)) {
    const fresh = g.deckCount + 4 * g.cardsThisDeal === (g.deckSize ?? 52);
    const title = g.dealNo === 1 ? t('Première donne') : fresh ? t('Paquet rebattu') : t('Nouvelle donne');
    showBanner(title, starter() === seat ? t('{0} cartes · tu commences', g.cardsThisDeal) : t('{0} cartes · {1} commence', g.cardsThisDeal, seatName(starter())));
  }
  const got = prev && prev.phase === 'exchange' && g.phase === 'play' && S.me?.received
    ? t("{0} t'a donné : {1}", seatName(partnerOf(seat)), cardName(S.me.received))
    : '';
  if (seat !== null && g.phase === 'play' && g.turn === seat && (!prev || prev.turn !== seat || prev.phase !== 'play')) {
    sfx('turn');
    showBanner(t('À toi de jouer !'), got);
    if (document.hidden) document.title = t('● À toi de jouer ! — Tock');
  } else if (got) showBanner(t('Carte reçue'), got);
  // Joker joué : la carte piochée, et le choix de rejouer tout de suite ou plus tard.
  if (seat !== null && g.replay && g.turn === seat && g.events?.some((e) => e.type === 'draw' && e.seat === seat)) {
    sfx('turn');
    showBanner(t('Joker : tu pioches'), t('{0} · rejoue tout de suite ou plus tard', S.me?.drawn ? cardName(S.me.drawn) : t('paquet vide')));
  }
  if (g.phase === 'over' && prev && prev.phase !== 'over') sfx('win');
}

document.addEventListener('visibilitychange', () => {
  if (!document.hidden) document.title = t('Tock! — Les petits chevaux canadiens');
});

// ======================================================================== rappel « c'est ton tour »
/**
 * Rappel quand c'est à moi de jouer (ou de donner ma carte) depuis 20 s : le son du tour, la ligne d'aide qui
 * pulse, et le titre de l'onglet s'il est caché. La ligne pulse jusqu'à ce que je joue (bouger la souris ne
 * l'efface pas : je ne l'ai peut-être pas vue). Le son revient toutes les 30 s, seulement si je n'ai touché à
 * rien depuis le rappel précédent (sans doute loin de l'écran).
 */
const nudge = { firstMs: 20_000, repeatMs: 30_000, since: 0, lastActivity: Date.now(), last: 0, count: 0, waiting: false };

/** C'est à moi : jouer (mon tour, ou la suite de mon 7), ou donner ma carte à mon partenaire. */
function waitingForMe() {
  const g = S.game;
  const seat = mySeat();
  if (!g || seat === null || ui.screen !== 'game' || ui.busy) return false;
  if (g.phase === 'exchange') return !S.me?.exchangeCard && ui.sentExchangeDeal !== g.dealNo;
  return g.phase === 'play' && g.turn === seat && ui.sentActVersion !== g.version && actions().length > 0;
}

function stopNudge() {
  nudge.count = 0;
  $('#prompt').classList.remove('nudge');
}

for (const type of ['pointermove', 'pointerdown', 'keydown', 'wheel', 'touchstart'])
  window.addEventListener(type, () => (nudge.lastActivity = Date.now()), { passive: true });

setInterval(() => {
  if (!waitingForMe()) {
    nudge.waiting = false;
    if (nudge.count) stopNudge();
    return;
  }
  const now = Date.now();
  if (!nudge.waiting) {
    nudge.waiting = true;
    nudge.since = now; // le compte part du début de mon tour
  }
  if (!nudge.count) {
    if (now - nudge.since < nudge.firstMs) return;
  } else if (now - nudge.last < nudge.repeatMs || nudge.lastActivity > nudge.last) return;
  nudge.count++;
  nudge.last = now;
  sfx('turn');
  $('#prompt').classList.add('nudge');
  if (document.hidden) document.title = t('● À toi de jouer ! — Tock');
}, 1000);

// ======================================================================== actions joueur
function onPawnClick(s, i) {
  unlockAudio();
  if (!isMyTurn()) return;
  const ch = choices();
  if (!ch.length) {
    if (!S.game.seven && !ui.selectedCard && actions().some((a) => a.card)) toast(t("Choisis d'abord une carte."));
    return;
  }
  const r = `${s}.${i}`;
  if (ui.selectedPawn) {
    const sw = ch.find((a) => a.type === 'swap' && refStr(a.pawn) === ui.selectedPawn && refStr(a.with) === r);
    if (sw) return act(sw);
  }
  const mine = pawnChoices(ch, r);
  if (!mine.length || ui.selectedPawn === r) {
    // Pion qui ne peut pas bouger, ou pion déjà choisi : on le relâche.
    if (ui.selectedPawn) {
      ui.selectedPawn = null;
      renderGame();
    }
    return;
  }
  // Un seul coup possible : il est joué tout de suite. Mais si on regardait les trajets d'un autre pion,
  // cliquer celui-ci montre d'abord les siens (on joue ensuite en cliquant sa case d'arrivée).
  if (!ui.selectedPawn && mine.length === 1 && mine[0].type !== 'swap') return act(mine[0]);
  ui.selectedPawn = r;
  renderGame();
}

/** Coups possibles d'un pion parmi `ch` (pour un pion de l'enclos : la sortie). */
function pawnChoices(ch, r) {
  if (!r) return [];
  const [s, i] = r.split('.').map(Number);
  if (S.game.pawns[s][i] === BASE) return ch.filter((a) => a.type === 'enter' && a.pawn[0] === s);
  return ch.filter((a) => a.pawn && a.type !== 'enter' && refStr(a.pawn) === r);
}

function onCardClick(card) {
  unlockAudio();
  const g = S.game;
  if (!g || mySeat() === null || ui.busy) return;
  if (g.phase === 'exchange') {
    if (S.me.exchangeCard || ui.sentExchangeDeal === g.dealNo) return;
    ui.selectedCard = ui.selectedCard === card ? null : card;
    return renderGame();
  }
  if (!isMyTurn() || g.seven) return;
  const acts = actions();
  if (acts[0]?.type === 'discard') {
    ui.selectedCard = ui.selectedCard === card ? null : card;
    return renderGame();
  }
  if (!acts.some((a) => a.card === card)) return toast(t('Cette carte ne peut pas être jouée maintenant.'));
  ui.selectedCard = ui.selectedCard === card ? null : card;
  ui.selectedPawn = null;
  const ch = choices();
  // Une seule possibilité (ex. sortir un pion) : on la montre, le joueur clique sur le pion.
  if (ch.length && ch.every((a) => a.type === 'enter')) ui.hoverPawn = null;
  renderGame();
}

function act(a) {
  if (!a || !S.game || ui.sentActVersion === S.game.version) return;
  if (!send({ t: 'act', key: a.key, v: S.game.version })) return;
  ui.sentActVersion = S.game.version;
  ui.sentAt = Date.now();
  ui.selectedCard = ui.selectedPawn = ui.hoverPawn = ui.hoverTarget = null;
  renderGame();
}

function giveCard(card) {
  if (!send({ t: 'exchange', card })) return;
  ui.sentExchangeDeal = S.game.dealNo;
  ui.sentAt = Date.now();
  ui.selectedCard = null;
  renderGame();
}

// ======================================================================== rendu
function render() {
  setCardRules(S.room?.options); // la carte qui mange tout (7 ou Roi) change le texte des cartes
  const screen = !S.room ? 'home' : S.room.status === 'lobby' ? 'lobby' : 'game';
  if (screen !== ui.screen) {
    ui.screen = screen;
    for (const s of ['home', 'lobby', 'game']) $(`#screen-${s}`).classList.toggle('hidden', s !== screen);
    window.scrollTo(0, 0);
  }
  if (screen === 'home') renderHome();
  if (screen === 'lobby') renderLobby();
  if (screen === 'game') renderGame();
  renderChat();
}

function renderConn() {
  const el = $('#conn-status');
  el.textContent = S.connected ? t('Connecté au serveur') : S.closedMsg ? tm(S.closedMsg) : t('Connexion au serveur…');
  el.className = `conn ${S.connected ? 'ok' : 'ko'}`;
  $('#btn-create').disabled = !S.connected;
  $('#btn-join').disabled = !S.connected;
}

function renderHome() {
  const nameIn = $('#home-name');
  if (document.activeElement !== nameIn && !nameIn.value) nameIn.value = S.name;
  const codeIn = $('#home-code');
  if (S.autoJoin && !codeIn.value) codeIn.value = S.autoJoin;
  const last = store.get('tock.last');
  const resume = $('#btn-resume');
  const canResume = last && last.clientId && last.clientId !== S.clientId && Date.now() - last.ts < 12 * 3600_000;
  resume.classList.toggle('hidden', !canResume);
  if (canResume) resume.textContent = t('Reprendre la partie {0}', last.code);
  renderConn();
}

// ------------------------------------------------------------------------ invitations
const isLocalPage = () => ['localhost', '127.0.0.1', '[::1]', '::1'].includes(location.hostname);

/** Adresse de base à donner aux amis : celle du réseau local si la page est ouverte sur l'ordinateur qui héberge,
 * sinon celle de la page. */
function inviteBase() {
  return isLocalPage() && S.serverInfo.lanUrls.length ? S.serverInfo.lanUrls[0] : location.origin;
}
function webInviteLink(code) {
  return `${inviteBase()}/?room=${code}`;
}
function godotAddress() {
  return `${inviteBase().replace(/^http/, 'ws')}/ws`;
}
/** Conseil sous les liens, sur l'ordinateur qui héberge. Par Internet, on ne joue qu'avec une partie en ligne (Epic
 * Online Services), créée depuis l'accueil du jeu Godot et réservée à ses joueurs. */
function inviteHint() {
  if (!isLocalPage()) return '';
  const online = t("Pour jouer par Internet, crée une partie en ligne depuis l'accueil du jeu Godot.");
  return S.serverInfo.lanUrls.length ? `${t('Ce lien marche pour les joueurs sur le même Wi-Fi.')} ${online}` : online;
}
async function copyText(text, what) {
  try {
    await navigator.clipboard.writeText(text);
    toast(t('{0} copié !', what), 'good');
  } catch {
    prompt(t('Copie ce texte :'), text);
  }
}

// ------------------------------------------------------------------------ salon
function renderLobby() {
  const room = S.room;
  // Textes réécrits seulement s'ils changent : sinon l'arrivée d'un joueur effacerait la sélection en cours.
  const setText = (sel, t) => {
    if (changed($(sel), t)) $(sel).textContent = t;
  };
  setText('#lobby-code', room.code);
  setText('#invite-web', webInviteLink(room.code));
  setText('#invite-godot', godotAddress());
  setText('#invite-hint', inviteHint());
  const host = room.youAreHost;
  const order = [0, 2, 1, 3];
  const seatsHtml = order
    .map((s) => {
      const st = room.seats[s];
      const col = SEAT_COLORS[s];
      const btns = [];
      let body;
      if (st.kind === 'empty') {
        body = `<div class="seat-empty">${t('Place libre')}</div>`;
        if (room.yourSeat !== s) btns.push(`<button class="btn small" data-sit="${s}">${t("S'asseoir ici")}</button>`);
        if (host) btns.push(`<button class="btn small" data-bot="${s}">${t('+ Bot')}</button>`);
      } else {
        const tags = [];
        if (st.isYou) tags.push(`<span class="tag gold">${t('toi')}</span>`);
        if (st.isHost) tags.push(`<span class="tag">${t('hôte')}</span>`);
        if (st.kind === 'bot') tags.push(`<span class="tag">${t('bot {0}', esc(t(st.level || 'moyen')))}</span>`);
        if (st.kind === 'human' && !st.connected) tags.push(`<span class="tag off">${t('déconnecté')}</span>`);
        body = `<div class="seat-name">${st.kind === 'bot' ? '🤖 ' : ''}${esc(st.name)} ${tags.join(' ')}</div>`;
        if (host && st.kind === 'bot') {
          // Un clic passe au niveau suivant : facile → moyen → fort.
          const lvl = st.level || 'moyen';
          const next = BOT_LEVELS[(BOT_LEVELS.indexOf(lvl) + 1) % BOT_LEVELS.length];
          btns.push(`<button class="btn small" data-level="${s}" data-next="${next}" title="${esc(t("Facile : se trompe souvent. Moyen : se trompe parfois. Fort : joue toujours le meilleur coup qu'il voit. Un bot ne voit que ses propres cartes et le plateau, jamais les tiennes."))}">${t('Niveau : {0}', t(lvl))}</button>`);
        }
        if (host && !st.isYou) btns.push(`<button class="btn small ghost" data-clear="${s}">${t('Retirer')}</button>`);
      }
      return `<div class="seat-card ${st.kind === 'empty' ? 'empty' : ''} ${st.isYou ? 'you' : ''}" style="--c:${col.main}">
        <div class="seat-top"><span class="seat-color">${t(col.name)}</span><span>${t('Équipe {0}', t(TEAM_NAMES[teamOf(s)]))}</span></div>
        ${body}
        <div class="seat-actions">${btns.join('')}</div>
      </div>`;
    })
    .join('');
  if (changed($('#lobby-seats'), seatsHtml)) $('#lobby-seats').innerHTML = seatsHtml;

  const o = room.options;
  const king = o.eater !== '7';
  const optionsHtml = host
    ? `<div class="opt-group"><b>${t('Qui mange tous les pions sur son passage ?')}</b>
         <div class="choices">
           <label title="${esc(t('Règle classique : le Roi mange tous les pions qu\'il dépasse. Le 7 se divise toujours entre tes pions, mais ne mange qu\'à l\'arrivée de chaque pion.'))}"><input type="radio" name="opt-eater" value="K" ${king ? 'checked' : ''}> ${t('le Roi (règle classique)')}</label>
           <label title="${esc(t('Variante de la table : le 7 mange tous les pions qu\'il dépasse, et se divise entre tes pions. Le Roi ne mange qu\'à son arrivée.'))}"><input type="radio" name="opt-eater" value="7" ${!king ? 'checked' : ''}> ${t('le 7 (variante de la table)')}</label>
         </div></div>
       <label class="opt"><input type="checkbox" id="opt-seven" ${o.sevenEatsTeam ? 'checked' : ''}>
         <span><b>${king ? t('Le Roi mange aussi les pions de ton équipe') : t('Le 7 mange aussi les pions de ton équipe')}</b><small>${king ? t('Décoché : le Roi ne mange que les adversaires qu\'il croise.') : t('Décoché : le 7 ne mange que les adversaires qu\'il croise.')}</small></span></label>
       <div class="opt-group"><b>${t('Si aucune carte n\'est jouable, le joueur défausse…')}</b>
         <div class="choices">
           <label><input type="radio" name="opt-blocked" value="one" ${o.blockedHand === 'one' ? 'checked' : ''}> ${t('une carte')}</label>
           <label title="${esc(t('Seulement quand il n\'a aucun pion sur la piste : il ne pourrait plus jouer de la donne. Gêné un moment par un pion, il ne défausse qu\'une carte.'))}"><input type="radio" name="opt-blocked" value="all" ${o.blockedHand !== 'one' ? 'checked' : ''}> ${t('toute sa main, s\'il n\'a aucun pion en jeu')}</label>
         </div></div>
       <div class="opt-group"><b>${t('Distribution des cartes')}</b>
         <div class="choices">
           <label><input type="radio" name="opt-deal" value="five" ${o.dealMode === 'five' ? 'checked' : ''}> ${t('toujours 5 (la dernière donne du paquet en a 3)')}</label>
           <label><input type="radio" name="opt-deal" value="classic" ${o.dealMode !== 'five' ? 'checked' : ''}> ${t('5, puis 4, puis 4 (classique)')}</label>
         </div></div>
       <label class="opt"><input type="checkbox" id="opt-jokers" ${o.jokers ? 'checked' : ''}>
         <span><b>${t('Jouer avec 2 jokers')}</b><small>${t('Joker : sortir un pion ou avancer de 18, puis piocher une carte et rejouer tout de suite ou plus tard.')}</small></span></label>
       <label class="opt"><input type="checkbox" id="opt-swap-own" ${o.swapOwn ? 'checked' : ''}>
         <span><b>${t('Le Valet peut échanger deux de tes propres pions')}</b><small>${t('Rien ne bouge (tes pions sont identiques) : ça revient à passer ton tour avec un Valet.')}</small></span></label>`
    : `<div class="opt"><span><b>${
        king
          ? o.sevenEatsTeam
            ? t('Le Roi (règle classique) mange tous les pions sur son passage, même ceux de ton équipe')
            : t('Le Roi (règle classique) mange les adversaires sur son passage')
          : o.sevenEatsTeam
            ? t('Le 7 mange tous les pions sur son passage, même ceux de ton équipe')
            : t('Le 7 mange les adversaires sur son passage')
      }</b></span></div>
       <div class="opt"><span><b>${o.blockedHand !== 'one' ? t('Joueur bloqué : il défausse toute sa main s\'il n\'a aucun pion en jeu, sinon une carte') : t('Joueur bloqué : il défausse une carte')}</b></span></div>
       <div class="opt"><span><b>${o.dealMode !== 'five' ? t('Distribution : 5, puis 4, puis 4 cartes') : t('Distribution : toujours 5 cartes')}</b></span></div>
       <div class="opt"><span><b>${o.jokers ? t('Avec 2 jokers (sortir ou avancer de 18, puis piocher et rejouer)') : t('Sans jokers')}</b></span></div>
       <div class="opt"><span><b>${o.swapOwn ? t('Valet : peut aussi échanger deux de tes pions (ça revient à passer)') : t('Valet : échange avec un pion d\'une autre couleur')}</b></span></div>`;
  if (changed($('#lobby-options'), optionsHtml)) $('#lobby-options').innerHTML = optionsHtml;

  const free = room.seats.filter((s) => s.kind === 'empty').length;
  $('#btn-start').classList.toggle('hidden', !host);
  $('#lobby-hint').textContent = host
    ? free > 1
      ? t('{0} places libres : elles seront prises par des bots de niveau moyen.', free)
      : free
        ? t('1 place libre : elle sera prise par un bot de niveau moyen.')
        : t('Tout le monde est là !')
    : t("En attente du lancement de la partie par l'hôte…");
  if (room.spectators?.length) $('#lobby-hint').textContent += ' ' + t('Spectateurs : {0}.', room.spectators.join(', '));
}

$('#lobby-seats').addEventListener('click', (e) => {
  const b = e.target.closest('button');
  if (!b) return;
  if (b.dataset.sit) send({ t: 'sit', seat: +b.dataset.sit });
  if (b.dataset.bot) send({ t: 'add_bot', seat: +b.dataset.bot });
  if (b.dataset.clear) send({ t: 'clear_seat', seat: +b.dataset.clear });
  if (b.dataset.level) send({ t: 'bot_level', seat: +b.dataset.level, level: b.dataset.next });
});
$('#lobby-options').addEventListener('change', () => {
  const seven = $('#opt-seven');
  const blocked = $('input[name="opt-blocked"]:checked');
  const deal = $('input[name="opt-deal"]:checked');
  const jokers = $('#opt-jokers');
  const eater = $('input[name="opt-eater"]:checked');
  const swapOwn = $('#opt-swap-own');
  send({
    t: 'options',
    options: {
      eater: eater ? eater.value : 'K',
      swapOwn: swapOwn ? swapOwn.checked : false,
      sevenEatsTeam: seven ? seven.checked : true,
      blockedHand: blocked ? blocked.value : 'all',
      dealMode: deal ? deal.value : 'classic',
      jokers: jokers ? jokers.checked : false,
    },
  });
});

// ------------------------------------------------------------------------ partie
function renderGame() {
  const g = S.game;
  const room = S.room;
  if (!g || !room) return;
  $('#game-code').textContent = room.code;
  $('#game-deal').textContent = t('Donne n°{0} · {1} cartes', g.dealNo, g.cardsThisDeal);
  $('#btn-sound').textContent = isSoundEnabled() ? '🔊' : '🔇';

  board.setInfo({
    names: room.seats.map((s, i) => s.name || t(SEAT_COLORS[i].name)),
    subs: room.seats.map((s, i) => {
      if (s.kind === 'human' && !s.connected) return s.autopilot ? t('pilote auto') : t('déconnecté');
      if (g.phase === 'exchange' && i === starter()) return t('commence');
      return '';
    }),
    turn: g.phase === 'play' ? g.turn : null,
  });
  renderPlayers();
  renderLog();
  renderCenter();
  renderHand();
  renderPrompt();
  renderMarks();
  renderWin();
  renderChatBadge();
}

function renderPlayers() {
  const g = S.game;
  const room = S.room;
  const rows = [0, 1].map((team) => {
    const seats = [team, team + 2];
    return `<div class="team-label">${t('Équipe {0}', t(TEAM_NAMES[team]))}</div>${seats
      .map((s) => {
        const st = room.seats[s];
        const home = g.pawns[s].filter(isHome).length;
        const tags = [];
        if (st.isYou) tags.push(t('toi'));
        if (st.kind === 'bot') tags.push(t('bot {0}', t(st.level || 'moyen')));
        if (st.kind === 'human' && !st.connected) tags.push(st.autopilot ? t('pilote auto') : t('déconnecté'));
        if (g.phase === 'exchange' && s === starter()) tags.push(t('commence'));
        let info = `${g.handCounts[s]} 🂠 · 🏠 ${home}/4`;
        if (g.phase === 'exchange') info = g.exchanged[s] ? t('carte donnée ✓') : t('choisit…');
        const sub = g.controlled[s] !== s ? `<div class="sub">${t('joue les pions de {0}', esc(seatName(g.controlled[s])))}</div>` : '';
        return `<div class="player ${g.phase === 'play' && g.turn === s ? 'active' : ''}" style="--c:${SEAT_COLORS[s].main}">
          <span class="dot"></span>
          <span class="pname">${esc(st.name || t(SEAT_COLORS[s].name))} ${tags.length ? `<small>(${tags.join(', ')})</small>` : ''}</span>
          <span class="pinfo">${info}</span>${sub}
        </div>`;
      })
      .join('')}`;
  });
  $('#players').innerHTML = rows.join('');
}

function renderLog() {
  const box = $('#game-log');
  const atBottom = box.scrollHeight - box.scrollTop - box.clientHeight < 30;
  // Chaque ligne dans ma langue (message traduisible m), sinon le texte français du serveur.
  box.innerHTML = S.game.log
    .map((l) => `<div class="entry ${l.seat === null || l.seat === undefined ? 'sys' : `s${l.seat}`}">${esc(l.m ? msgOf(l.m) : l.text)}</div>`)
    .join('');
  if (atBottom || !box.dataset.init) box.scrollTop = box.scrollHeight;
  box.dataset.init = '1';
}

function renderCenter() {
  const g = S.game;
  const box = $('#center-card');
  box.textContent = '';
  const lp = g.lastPlay;
  if (!lp) return;
  const card = renderCard(lp.card);
  card.classList.add('compact');
  card.style.setProperty('--who', SEAT_COLORS[lp.seat].main);
  card.title = t('Dernière carte jouée par {0}', seatName(lp.seat));
  box.appendChild(card);
  if (g.seven) {
    const r = document.createElement('div');
    r.className = 'seven-left';
    r.textContent = t('reste {0}', g.seven.remaining);
    box.appendChild(r);
  }
}

function renderHand() {
  const hand = $('#hand');
  const g = S.game;
  const me = S.me;
  if (!me) {
    if (!changed(hand, `spectateur:${getLang()}`)) return;
    hand.textContent = '';
    const p = document.createElement('p');
    p.className = 'muted';
    p.textContent = t('Tu regardes la partie en spectateur.');
    hand.appendChild(p);
    return;
  }
  const acts = actions();
  const playable = new Set(acts.filter((a) => a.card && a.type !== 'discard').map((a) => a.card));
  const discardMode = acts[0]?.type === 'discard';
  const exchanging = g.phase === 'exchange' && !me.exchangeCard && ui.sentExchangeDeal !== g.dealNo;
  const cards = me.hand.map((c) => {
    const cls = [];
    if (exchanging || discardMode) cls.push('pickable');
    else if (isMyTurn() && !g.seven) cls.push(playable.has(c) ? 'playable' : 'dim');
    else if (g.seven && g.seven.card === c && g.turn === mySeat()) cls.push('selected');
    if (me.exchangeCard === c) cls.push('given');
    if (ui.selectedCard === c) cls.push('selected');
    const badge = me.received === c && g.phase === 'play' ? 'received' : me.drawn === c ? 'drawn' : '';
    return { c, cls, badge };
  });
  // Main inchangée (ex. un autre joueur vient de donner sa carte) : on garde les cartes affichées.
  if (!changed(hand, JSON.stringify([cards, cardImageCount(), eaterRank(), getLang()]))) return;
  hand.textContent = '';
  for (const { c, cls, badge } of cards) {
    const el = renderCard(c);
    el.classList.add(...new Set(cls));
    if (badge) {
      const b = document.createElement('span');
      b.className = `c-badge${badge === 'drawn' ? ' drawn' : ''}`;
      b.textContent = badge === 'drawn' ? t('piochée') : t('reçue');
      el.appendChild(b);
    }
    el.addEventListener('click', () => onCardClick(c));
    // Survol d'une carte jouable : on montre déjà les pions qu'elle peut déplacer.
    el.addEventListener('pointerenter', () => {
      ui.hoverCard = c;
      renderMarks();
    });
    el.addEventListener('pointerleave', () => {
      if (ui.hoverCard === c) ui.hoverCard = null;
      renderMarks();
    });
    hand.appendChild(el);
  }
}

/**
 * Vrai si ce qu'un élément doit afficher a changé depuis la dernière fois (et le retient). Sinon on ne le
 * redessine pas : un état reçu pendant un clic (un autre joueur qui donne sa carte, par exemple) ne recrée
 * plus la carte ou le bouton entre l'appui et le relâchement, ce qui faisait perdre le clic.
 */
function changed(el, sig) {
  if (el.tockSig === sig) return false;
  el.tockSig = sig;
  return true;
}

function button(label, onClick, kind = '') {
  const b = document.createElement('button');
  b.type = 'button';
  b.className = `btn ${kind}`;
  b.textContent = label;
  b.addEventListener('click', () => {
    unlockAudio();
    onClick();
  });
  return b;
}

/** Places que la partie attend : celle du tour, ou celles qui n'ont pas donné leur carte. */
function awaitedSeats() {
  const g = S.game;
  if (!g || S.room?.status !== 'playing') return [];
  if (g.phase === 'exchange') return g.exchanged.map((done, s) => (done ? -1 : s)).filter((s) => s >= 0);
  return g.phase === 'play' && g.turn !== null ? [g.turn] : [];
}

/** Joueur attendu qui a perdu la connexion : ce qui va se passer. */
function absentNote() {
  for (const s of awaitedSeats()) {
    const left = Math.ceil(((ui.autopilotAt[s] ?? 0) - Date.now()) / 1000);
    if (left > 0) return ` <span class="absent">${t("{0} n'est pas là : un bot joue à sa place dans {1} s.", esc(seatName(s)), left)}</span>`;
  }
  return '';
}

// Coup resté sans réponse (perdu dans une coupure) : on redemande l'état, et on peut rejouer. Compte à rebours d'un absent.
setInterval(() => {
  const g = S.game;
  if (ui.screen !== 'game' || !g || !S.room || ui.busy) return;
  const waiting =
    g.phase === 'exchange' ? S.me && !S.me.exchangeCard && ui.sentExchangeDeal === g.dealNo : g.turn === mySeat() && ui.sentActVersion === g.version;
  if (waiting && Date.now() - ui.sentAt > 5000) {
    ui.sentAt = Date.now();
    send({ t: 'hello', clientId: S.clientId, name: S.name });
  }
  if (awaitedSeats().length && (Object.keys(ui.autopilotAt).length || S.room.youAreHost)) renderPrompt();
}, 1000);

function renderPrompt() {
  const g = S.game;
  const me = S.me;
  const seat = mySeat();
  const text = $('#prompt-text');
  const box = $('#prompt-actions');
  let html = '';
  let mine = false;
  const btns = [];
  const add = (label, onClick, kind = '') => btns.push({ label, onClick, kind });

  if (g.phase === 'over') {
    html = t("Victoire de l'équipe {0} &amp; {1} !", who(g.winner), who(g.winner + 2));
    // Fenêtre de fin fermée pour regarder le plateau (« Voir le plateau ») : on peut quand même relancer d'ici.
    if (S.room.youAreHost) {
      add(t('Rejouer'), () => send({ t: 'start' }), 'primary');
      add(t('Retour au salon'), () => send({ t: 'to_lobby' }));
    } else html += ' ' + t("L'hôte peut relancer une partie.");
  } else if (seat === null) {
    html = g.phase === 'exchange' ? t('Échange des cartes entre partenaires… puis {0} commence.', who(starter())) : t('Au tour de {0}…', who(g.turn));
  } else if (g.phase === 'exchange') {
    const next = starter() === seat ? ' ' + t('Ensuite, <b>c’est toi</b> qui commences.') : ' ' + t('Ensuite, {0} commence.', who(starter()));
    if (me.exchangeCard || ui.sentExchangeDeal === g.dealNo) html = t('Carte donnée à {0}.', who(partnerOf(seat))) + next;
    else {
      mine = true;
      html = t('Choisis une carte à donner à ton partenaire {0}.', who(partnerOf(seat))) + next;
      if (ui.selectedCard) add(t('Donner {0}', cardName(ui.selectedCard)), () => giveCard(ui.selectedCard), 'primary');
    }
  } else if (g.turn !== seat) {
    html = g.seven ? t('Au tour de {0} (répartit son 7)…', who(g.turn)) : t('Au tour de {0}…', who(g.turn));
  } else if (ui.busy || ui.sentActVersion === g.version) {
    html = '…';
  } else {
    mine = true;
    const acts = me.actions;
    if (g.seven) {
      html = ui.selectedPawn
        ? t('Reste <b>{0}</b> pas : clique sur la case d’arrivée (le chiffre = nombre de pas).', g.seven.remaining)
        : t('7 en cours : il reste <b>{0}</b> pas à répartir. Clique sur un pion.', g.seven.remaining);
      const cancel = acts.find((a) => a.type === 'seven_cancel');
      if (cancel) add(t('Annuler le 7'), () => act(cancel), 'ghost');
    } else if (g.replay && !ui.selectedCard) {
      // Après un joker : rejouer tout de suite, ou garder ses cartes pour plus tard.
      const drew = me.drawn ? ' ' + t('Tu as pioché : <b>{0}</b>.', esc(cardName(me.drawn))) : '';
      html = acts.some((a) => a.type !== 'pass')
        ? t('Joker !') + drew + ' ' + t('Rejoue tout de suite en choisissant une carte, ou garde tes cartes pour plus tard.')
        : t('Joker !') + drew + ' ' + t("Aucune carte n'est jouable pour l'instant : garde-les pour plus tard.");
    } else if (acts[0]?.type === 'discard_all') {
      html = t('Aucune carte jouable…');
      add(t('Défausser ma main'), () => act(acts[0]), 'primary');
    } else if (acts[0]?.type === 'discard') {
      html = t('Aucune carte jouable : choisis une carte à défausser.');
      if (ui.selectedCard) add(t('Défausser {0}', cardName(ui.selectedCard)), () => act(acts.find((a) => a.card === ui.selectedCard)), 'primary');
    } else if (!ui.selectedCard) {
      html = t('À toi de jouer ! Choisis une carte.');
    } else {
      const ch = choices();
      const card = ui.selectedCard;
      if (ui.selectedPawn) {
        const sel = pawnChoices(ch, ui.selectedPawn);
        if (sel[0]?.type === 'swap') html = t('Valet : clique sur le pion à échanger (cerclé de bleu).');
        else if (sel[0]?.type === 'enter') html = t('{0} : clique sur ta case départ pour sortir un pion.', cardName(card));
        else if (rankOf(card) === '7') html = t('7 : clique sur la case d’arrivée (le chiffre = nombre de pas).');
        else if (sel.length > 1) html = t('{0} : clique sur la case d’arrivée (entrer dans la maison, ou passer devant et continuer).', cardName(card));
        else html = t('{0} : clique sur la case d’arrivée pour jouer ce pion (ou choisis-en un autre).', cardName(card));
      } else if (rankOf(card) === 'J') html = t('{0} : choisis un de tes pions à échanger.', cardName(card));
      else if (rankOf(card) === '7') html = t('{0} : choisis le premier pion à avancer (le 7 se répartit).', cardName(card));
      else html = t('{0} — {1} : clique sur un pion en surbrillance.', cardName(card), powerText(card));
      // Option de la table : échanger deux de ses propres pions (rien ne bouge, ça revient à passer).
      const own = acts.find((a) => a.card === card && isOwnSwap(a));
      if (own) {
        if (!ch.length) html = t('Valet : aucun autre pion à échanger. Tu peux échanger deux de tes pions : rien ne bouge, ça revient à passer ton tour.');
        add(t('Échanger deux de mes pions'), () => act(own), ch.length ? '' : 'primary');
      }
    }
    // Après un joker, on peut toujours garder ses cartes pour plus tard (sauf au milieu d'un 7).
    const pass = !g.seven && acts.find((a) => a.type === 'pass');
    if (pass) add(t('Rejouer plus tard'), () => act(pass), acts.length === 1 ? 'primary' : '');
  }
  html += absentNote();
  // L'hôte peut toujours débloquer la table : remplacer par un bot un joueur déconnecté, ou attendu depuis longtemps.
  const key = `${g.dealNo}:${g.phase}:${g.turn}`;
  if (key !== ui.awaitedKey) {
    ui.awaitedKey = key;
    ui.awaitedSince = Date.now();
  }
  if (S.room.youAreHost)
    for (const s of awaitedSeats()) {
      const st = S.room.seats[s];
      if (st.kind !== 'human' || s === seat) continue;
      if (!st.connected || Date.now() - ui.awaitedSince > 45_000)
        add(t('Remplacer {0} par un bot', seatName(s)), () => {
          if (confirm(t('Remplacer {0} par un bot ?', seatName(s)))) send({ t: 'replace_by_bot', seat: s });
        });
    }
  // Spectateur (revenu après avoir été remplacé, par exemple) : il peut prendre la place d'un bot.
  if (seat === null && S.room.status === 'playing')
    S.room.seats.forEach((st, s) => (st.kind === 'bot' || st.left) && add(t('Prendre la place de {0}', seatName(s)), () => send({ t: 'sit', seat: s })));
  if (changed(text, html)) text.innerHTML = html;
  if (changed(box, JSON.stringify(btns.map((b) => [b.label, b.kind])))) {
    box.textContent = '';
    for (const b of btns) box.appendChild(button(b.label, b.onClick, b.kind));
  }
  $('#prompt').classList.toggle('mine', mine);
}

function renderMarks() {
  if (ui.busy || !S.game) return board.setMarks({});
  const g = S.game;
  const m = { movable: new Set(), hint: new Set(), selected: ui.selectedPawn, swapTargets: new Set(), captures: new Set(), targets: [], paths: [] };
  const ch = choices();
  const pawnsOf = (list, set) => {
    for (const a of list) {
      if (a.type === 'enter') g.pawns[a.pawn[0]].forEach((p, j) => p === BASE && set.add(`${a.pawn[0]}.${j}`));
      else if (a.pawn) set.add(refStr(a.pawn));
    }
  };
  pawnsOf(ch, m.movable);
  // Sortie possible : la case départ devient une cible cliquable (en plus des pions de l'enclos).
  for (const a of ch)
    if (a.type === 'enter') m.targets.push({ key: a.key, owner: a.pawn[0], idx: a.pawn[1], pos: a.to, label: '' });
  if (!ui.selectedCard && !g.seven && ui.hoverCard)
    pawnsOf(actions().filter((a) => a.card === ui.hoverCard && a.type !== 'discard' && !isOwnSwap(a)), m.hint);
  // Trajets montrés : ceux du pion survolé (aperçu : ses cases d'arrivée ne sont pas cliquables), sinon ceux
  // du pion choisi. Chaque case traversée porte son nombre de pas, chaque case d'arrivée aussi (dans son cercle).
  let shown = ui.selectedPawn;
  let ghost = false;
  if (!ui.hoverTarget && ui.hoverPawn && ui.hoverPawn !== ui.selectedPawn && pawnChoices(ch, ui.hoverPawn).length) {
    shown = ui.hoverPawn;
    ghost = true;
  }
  const list = pawnChoices(ch, shown);
  for (const a of list) {
    if (a.type === 'swap') {
      if (!ghost) m.swapTargets.add(refStr(a.with));
    } else if (a.type !== 'enter') {
      const path = a.path || [];
      m.targets.push({ key: a.key, owner: a.pawn[0], idx: a.pawn[1], pos: a.to, label: String(path.length), ghost });
      m.paths.push({ owner: a.pawn[0], idx: a.pawn[1], path, hot: a.key === ui.hoverTarget });
    }
  }
  // Pions mangés : ceux du coup dont on survole la case d'arrivée, ou du seul coup possible du pion montré.
  const preview = ui.hoverTarget ? ch.find((a) => a.key === ui.hoverTarget) : list.length === 1 ? list[0] : null;
  for (const c of preview?.captures || []) m.captures.add(refStr(c));
  board.setMarks(m);
}

function renderWin() {
  const g = S.game;
  const ov = $('#overlay-win');
  const show = g.phase === 'over' && ui.winShownFor !== `${ui.gameSerial}:${g.version}:closed`;
  ov.classList.toggle('hidden', !show);
  if (!show) return;
  const team = g.winner;
  const seat = mySeat();
  $('#win-title').textContent = seat === null ? t('Partie terminée') : teamOf(seat) === team ? t('Victoire !') : t('Défaite…');
  $('#win-sub').textContent = t("L'équipe {0} & {1} a rentré ses 8 pions.", seatName(team), seatName(team + 2));
  const box = $('#win-actions');
  if (!changed(box, `${S.room.youAreHost ? 'hôte' : 'invité'}:${getLang()}`)) return;
  box.textContent = '';
  if (S.room.youAreHost) {
    box.appendChild(button(t('Rejouer'), () => send({ t: 'start' }), 'primary'));
    box.appendChild(button(t('Retour au salon'), () => send({ t: 'to_lobby' })));
  } else {
    const p = document.createElement('p');
    p.className = 'muted small';
    p.textContent = t("L'hôte peut relancer une partie.");
    box.appendChild(p);
  }
  box.appendChild(button(t('Voir le plateau'), () => {
    ui.winShownFor = `${ui.gameSerial}:${S.game.version}:closed`;
    renderWin();
  }, 'ghost'));
}

// ------------------------------------------------------------------------ discussion
function chatHtml() {
  return S.chat
    .map((m) => {
      // Message de la table (« Lloyd a rejoint la table. ») : dans ma langue. Message d'un joueur : tel quel.
      if (m.system) return `<div class="msg system">${esc(msgOf(m.m, m.text))}</div>`;
      const color = m.seat !== null && m.seat !== undefined ? SEAT_COLORS[m.seat].light : 'var(--text)';
      return `<div class="msg"><b style="color:${color}">${esc(m.from)} :</b>${esc(m.text)}</div>`;
    })
    .join('');
}
function renderChat() {
  for (const box of [$('#lobby-chat'), $('#game-chat')]) {
    box.innerHTML = chatHtml();
    box.scrollTop = box.scrollHeight;
  }
  renderChatBadge();
}
function renderChatBadge() {
  const b = $('#chat-badge');
  b.classList.toggle('hidden', ui.unread === 0);
  b.textContent = ui.unread;
}

// ======================================================================== événements DOM
$('#btn-create').addEventListener('click', () => {
  unlockAudio();
  const name = $('#home-name').value.trim();
  if (!name) {
    $('#home-name').focus();
    return toast(t('Entre ton nom pour créer une partie.'));
  }
  S.name = name;
  store.set('tock.name', name);
  send({ t: 'create', name });
});
$('#join-form').addEventListener('submit', (e) => {
  e.preventDefault();
  unlockAudio();
  const name = $('#home-name').value.trim();
  const code = $('#home-code').value.trim().toUpperCase();
  if (!name) {
    $('#home-name').focus();
    return toast(t('Entre ton nom pour rejoindre une partie.'));
  }
  if (code.length < 4) {
    $('#home-code').focus();
    return toast(t('Entre le code de la partie (5 caractères).'));
  }
  S.name = name;
  store.set('tock.name', name);
  send({ t: 'join', code, name });
});
$('#home-code').addEventListener('input', (e) => {
  e.target.value = e.target.value.toUpperCase().replace(/[^A-Z0-9]/g, '');
});
$('#btn-resume').addEventListener('click', () => {
  const last = store.get('tock.last');
  if (!last) return;
  tabStore.set('tock.clientId', last.clientId);
  location.href = urlFor(null);
});
$('#btn-copy-web').addEventListener('click', () => copyText(webInviteLink(S.room.code), t('Lien')));
$('#btn-copy-godot').addEventListener('click', () => copyText(godotAddress(), t('Adresse Godot')));
$('#btn-start').addEventListener('click', () => send({ t: 'start' }));
$('#btn-leave-lobby').addEventListener('click', () => send({ t: 'leave' }));
$('#btn-leave-game').addEventListener('click', () => {
  const playing = S.room?.status === 'playing' && mySeat() !== null;
  if (!playing || confirm(t('Quitter la partie ? Ta place t’attend si tu reviens ; en attendant, un bot jouera pour toi.'))) send({ t: 'leave' });
});
$('#btn-sound').addEventListener('click', () => {
  setSoundEnabled(!isSoundEnabled());
  unlockAudio();
  $('#btn-sound').textContent = isSoundEnabled() ? '🔊' : '🔇';
  renderOptions();
});
/** Tableau des cartes des règles : un aperçu de chaque carte (image de la langue choisie, ou dessin du jeu). */
function renderRulesCards() {
  for (const tr of $$('.rules-cards tr[data-card]')) {
    tr.classList.toggle('hl', rankOf(tr.dataset.card) === eaterRank()); // la carte qui mange tout
    tr.querySelector('td.rc-card')?.remove();
    const td = document.createElement('td');
    td.className = 'rc-card';
    const card = renderCard(tr.dataset.card);
    card.classList.add('compact');
    card.removeAttribute('title');
    td.appendChild(card);
    tr.prepend(td);
  }
}
for (const b of $$('[data-open-rules]'))
  b.addEventListener('click', () => {
    renderRulesCards();
    $('#rules-dialog').showModal();
  });
for (const dlg of [$('#rules-dialog'), $('#options-dialog')])
  dlg.addEventListener('click', (e) => {
    if (e.target === e.currentTarget) e.currentTarget.close();
  });
for (const form of $$('[data-chat]')) {
  form.addEventListener('submit', (e) => {
    e.preventDefault();
    const input = form.querySelector('input');
    const text = input.value.trim();
    if (text) send({ t: 'chat', text });
    input.value = '';
  });
}
for (const tab of $$('.tab')) {
  tab.addEventListener('click', () => {
    ui.tab = tab.dataset.tab;
    for (const other of $$('.tab')) other.classList.toggle('active', other === tab);
    $('#tab-log').classList.toggle('hidden', ui.tab !== 'log');
    $('#tab-chat').classList.toggle('hidden', ui.tab !== 'chat');
    if (ui.tab === 'chat') ui.unread = 0;
    renderChat();
  });
}
document.addEventListener('keydown', (e) => {
  if (e.key === 'Escape' && (ui.selectedCard || ui.selectedPawn)) {
    ui.selectedCard = ui.selectedPawn = null;
    renderGame();
  }
});

// ------------------------------------------------------------------------ options (⚙)
// Langue, son et taille des cartes de la main : réglages gardés par le navigateur.
const CARD_SIZES = [0.85, 1, 1.2]; // petites, moyennes (défaut), grandes
let cardSize = Math.min(Math.max(Number(store.get('tock.cardSize', 1)) || 0, 0), CARD_SIZES.length - 1);
function applyCardSize() {
  document.documentElement.style.setProperty('--card-zoom', String(CARD_SIZES[cardSize]));
}

function renderOptions() {
  $('#opt-lang').value = getLang();
  $('#opt-sound').checked = isSoundEnabled();
  for (const r of $$('input[name="opt-card-size"]')) r.checked = Number(r.value) === cardSize;
}

/** Change la langue : textes de la page, cartes (images de la langue) et écran en cours. */
async function applyLang(l) {
  await setLang(l);
  store.set('tock.lang', getLang());
  translatePage();
  await loadCardImages(getLang());
  renderOptions();
  if (ui.screen === 'home') renderHome();
  render();
}

for (const b of $$('[data-open-options]'))
  b.addEventListener('click', () => {
    renderOptions();
    $('#options-dialog').showModal();
  });
$('#opt-lang').innerHTML = Object.entries(LANGS)
  .map(([k, name]) => `<option value="${k}">${name}</option>`)
  .join('');
$('#opt-lang').addEventListener('change', (e) => applyLang(e.target.value));
$('#opt-sound').addEventListener('change', (e) => {
  setSoundEnabled(e.target.checked);
  unlockAudio();
  $('#btn-sound').textContent = isSoundEnabled() ? '🔊' : '🔇';
});
for (const r of $$('input[name="opt-card-size"]'))
  r.addEventListener('change', () => {
    cardSize = Number(r.value);
    store.set('tock.cardSize', cardSize);
    applyCardSize();
  });

// Accès console pour les tests (le serveur reste seul juge des coups).
window.tockDebug = { S, ui, actions, act, giveCard, send, board, renderGame, nudge, applyLang };

// ======================================================================== démarrage
// Langue d'abord (textes de la page traduits avant tout affichage), puis connexion.
await setLang(store.get('tock.lang', defaultLang()));
translatePage();
applyCardSize();
$('#home-name').value = S.name;
renderConn();
// Les images arrivent après le premier affichage : la main et la carte du centre sont alors redessinées.
loadCardImages(getLang()).then(() => {
  if (ui.screen === 'game') renderGame();
});
net.connect();
