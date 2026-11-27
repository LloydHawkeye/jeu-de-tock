import { Net } from './net.js';
import { Board } from './board.js';
import { renderCard, loadCardImages, cardName, powerText, rankOf, cardImageCount } from './cards.js';
import { SEAT_COLORS, TEAM_NAMES, BASE, isHome, partnerOf, teamOf } from './constants.js';
import { sfx, unlockAudio, isSoundEnabled, setSoundEnabled } from './sound.js';

// ======================================================================== config
const $ = (sel, root = document) => root.querySelector(sel);
const $$ = (sel, root = document) => [...root.querySelectorAll(sel)];
const params = new URLSearchParams(location.search);
const SERVER = params.get('server'); // ex. ?server=wss://mon-serveur.example/ws
const WS_URL = SERVER || `${location.protocol === 'https:' ? 'wss' : 'ws'}://${location.host}/ws`;
const HTTP_BASE = SERVER ? SERVER.replace(/^ws/, 'http').replace(/\/ws\/?$/, '') : '';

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
  serverInfo: { publicUrl: null, lanUrls: [] },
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
const seatName = (s) => S.room?.seats?.[s]?.name || SEAT_COLORS[s].name;
const who = (s) => `<span class="who" style="color:${SEAT_COLORS[s].light}">${esc(seatName(s))}</span>`;
const isMyTurn = () => !!S.game && S.game.phase === 'play' && S.game.turn === mySeat() && mySeat() !== null && !ui.busy;
const actions = () => (isMyTurn() && S.me?.actions) || [];

function toast(text, kind = '') {
  const t = document.createElement('div');
  t.className = `toast ${kind}`;
  t.textContent = text;
  $('#toasts').appendChild(t);
  setTimeout(() => t.remove(), kind === 'error' ? 4200 : 3200);
}

function send(msg) {
  if (!net.send(msg)) toast('Pas de connexion au serveur… nouvelle tentative en cours.', 'error');
}

/** Coups proposés pour la sélection en cours (carte choisie, ou 7 en cours). */
function choices() {
  const acts = actions();
  if (!acts.length) return [];
  if (S.game.seven) return acts.filter((a) => a.type === 'seven');
  if (!ui.selectedCard) return [];
  return acts.filter((a) => a.card === ui.selectedCard && a.type !== 'discard');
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
      S.serverInfo = { publicUrl: msg.publicUrl || null, lanUrls: msg.lanUrls || [], host: msg.host || 'node' };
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
      toast(msg.message, 'error');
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
  if (SERVER) p.set('server', SERVER);
  const q = p.toString();
  return location.pathname + (q ? `?${q}` : '');
}

// File d'attente des états : chaque coup est animé avant d'afficher le suivant.
const queue = [];
let processing = false;
function enqueue(msg) {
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
    const title = g.dealNo === 1 ? 'Première donne' : fresh ? 'Paquet rebattu' : 'Nouvelle donne';
    showBanner(title, `${g.cardsThisDeal} cartes · ${starter() === seat ? 'tu commences' : `${seatName(starter())} commence`}`);
  }
  const got = prev && prev.phase === 'exchange' && g.phase === 'play' && S.me?.received
    ? `${seatName(partnerOf(seat))} t'a donné : ${cardName(S.me.received)}`
    : '';
  if (seat !== null && g.phase === 'play' && g.turn === seat && (!prev || prev.turn !== seat || prev.phase !== 'play')) {
    sfx('turn');
    showBanner('À toi de jouer !', got);
    if (document.hidden) document.title = '● À toi de jouer ! — Tock';
  } else if (got) showBanner('Carte reçue', got);
  // Joker joué : la carte piochée, et le choix de rejouer tout de suite ou plus tard.
  if (seat !== null && g.replay && g.turn === seat && g.events?.some((e) => e.type === 'draw' && e.seat === seat)) {
    sfx('turn');
    showBanner('Joker : tu pioches', `${S.me?.drawn ? cardName(S.me.drawn) : 'paquet vide'} · rejoue tout de suite ou plus tard`);
  }
  if (g.phase === 'over' && prev && prev.phase !== 'over') sfx('win');
}

document.addEventListener('visibilitychange', () => {
  if (!document.hidden) document.title = 'Tock — petits chevaux canadiens';
});

// ======================================================================== actions joueur
function onPawnClick(s, i) {
  unlockAudio();
  if (!isMyTurn()) return;
  const ch = choices();
  if (!ch.length) {
    if (!S.game.seven && !ui.selectedCard && actions().some((a) => a.card)) toast("Choisis d'abord une carte.");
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
  if (!acts.some((a) => a.card === card)) return toast('Cette carte ne peut pas être jouée maintenant.');
  ui.selectedCard = ui.selectedCard === card ? null : card;
  ui.selectedPawn = null;
  const ch = choices();
  // Une seule possibilité (ex. sortir un pion) : on la montre, le joueur clique sur le pion.
  if (ch.length && ch.every((a) => a.type === 'enter')) ui.hoverPawn = null;
  renderGame();
}

function act(a) {
  if (!a || !S.game || ui.sentActVersion === S.game.version) return;
  ui.sentActVersion = S.game.version;
  ui.selectedCard = ui.selectedPawn = ui.hoverPawn = ui.hoverTarget = null;
  send({ t: 'act', key: a.key });
  renderGame();
}

function giveCard(card) {
  ui.sentExchangeDeal = S.game.dealNo;
  ui.selectedCard = null;
  send({ t: 'exchange', card });
  renderGame();
}

// ======================================================================== rendu
function render() {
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
  el.textContent = S.connected ? 'Connecté au serveur' : 'Connexion au serveur…';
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
  if (canResume) resume.textContent = `Reprendre la partie ${last.code}`;
  renderConn();
}

// ------------------------------------------------------------------------ invitations
const isLocalPage = () => ['localhost', '127.0.0.1', '[::1]', '::1'].includes(location.hostname);

/** Adresse de base à donner aux amis : tunnel cloudflared, sinon réseau local, sinon la page actuelle. */
function inviteBase() {
  if (S.serverInfo.publicUrl) return S.serverInfo.publicUrl.replace(/\/$/, '');
  if (!SERVER && isLocalPage() && S.serverInfo.lanUrls.length) return S.serverInfo.lanUrls[0];
  return SERVER ? HTTP_BASE : location.origin;
}
function webInviteLink(code) {
  if (SERVER && !S.serverInfo.publicUrl)
    return `${location.origin}${location.pathname}?server=${encodeURIComponent(SERVER)}&room=${code}`;
  return `${inviteBase()}/?room=${code}`;
}
function godotAddress() {
  if (SERVER && !S.serverInfo.publicUrl) return SERVER;
  return `${inviteBase().replace(/^http/, 'ws')}/ws`;
}
async function copyText(text, what) {
  try {
    await navigator.clipboard.writeText(text);
    toast(`${what} copié !`, 'good');
  } catch {
    prompt('Copie ce texte :', text);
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
  setText('#invite-hint', S.serverInfo.publicUrl
    ? `Lien Internet (tunnel cloudflared) : il marche tant que ${S.serverInfo.host === 'godot' ? "le jeu Godot de l'hôte" : 'la fenêtre du serveur'} reste ouvert${S.serverInfo.host === 'godot' ? '' : 'e'}, et change à chaque lancement.`
    : isLocalPage() && !SERVER
      ? S.serverInfo.lanUrls.length
        ? `Ce lien marche pour les joueurs sur le même Wi-Fi. Pour jouer par Internet, ${S.serverInfo.host === 'godot' ? "ouvre l'accès Internet dans le jeu Godot" : 'lance jouer-en-ligne.bat'}.`
        : 'Pour inviter des amis, lance jouer-en-ligne.bat (Internet) ou jouer-en-local.bat (même Wi-Fi).'
      : '');
  const host = room.youAreHost;
  const order = [0, 2, 1, 3];
  const seatsHtml = order
    .map((s) => {
      const st = room.seats[s];
      const col = SEAT_COLORS[s];
      const btns = [];
      let body;
      if (st.kind === 'empty') {
        body = '<div class="seat-empty">Place libre</div>';
        if (room.yourSeat !== s) btns.push(`<button class="btn small" data-sit="${s}">S'asseoir ici</button>`);
        if (host) btns.push(`<button class="btn small" data-bot="${s}">+ Bot</button>`);
      } else {
        const tags = [];
        if (st.isYou) tags.push('<span class="tag gold">toi</span>');
        if (st.isHost) tags.push('<span class="tag">hôte</span>');
        if (st.kind === 'bot') tags.push(`<span class="tag">bot ${esc(st.level || 'moyen')}</span>`);
        if (st.kind === 'human' && !st.connected) tags.push('<span class="tag off">déconnecté</span>');
        body = `<div class="seat-name">${st.kind === 'bot' ? '🤖 ' : ''}${esc(st.name)} ${tags.join(' ')}</div>`;
        if (host && st.kind === 'bot') {
          // Un clic passe au niveau suivant : facile → moyen → fort.
          const lvl = st.level || 'moyen';
          const next = BOT_LEVELS[(BOT_LEVELS.indexOf(lvl) + 1) % BOT_LEVELS.length];
          btns.push(`<button class="btn small" data-level="${s}" data-next="${next}" title="Facile : se trompe souvent. Moyen : se trompe parfois. Fort : joue toujours le meilleur coup qu'il voit. Un bot ne voit que ses propres cartes et le plateau, jamais les tiennes.">Niveau : ${lvl}</button>`);
        }
        if (host && !st.isYou) btns.push(`<button class="btn small ghost" data-clear="${s}">Retirer</button>`);
      }
      return `<div class="seat-card ${st.kind === 'empty' ? 'empty' : ''} ${st.isYou ? 'you' : ''}" style="--c:${col.main}">
        <div class="seat-top"><span class="seat-color">${col.name}</span><span>Équipe ${TEAM_NAMES[teamOf(s)]}</span></div>
        ${body}
        <div class="seat-actions">${btns.join('')}</div>
      </div>`;
    })
    .join('');
  if (changed($('#lobby-seats'), seatsHtml)) $('#lobby-seats').innerHTML = seatsHtml;

  const o = room.options;
  const optionsHtml = host
    ? `<label class="opt"><input type="checkbox" id="opt-seven" ${o.sevenEatsTeam ? 'checked' : ''}>
         <span><b>Le 7 mange aussi les pions de ton équipe</b><small>Décoché : le 7 ne mange que les adversaires qu'il croise.</small></span></label>
       <div class="opt-group"><b>Si aucune carte n'est jouable, le joueur défausse…</b>
         <div class="choices">
           <label><input type="radio" name="opt-blocked" value="one" ${o.blockedHand === 'one' ? 'checked' : ''}> une carte</label>
           <label title="Seulement quand il n'a aucun pion sur la piste : il ne pourrait plus jouer de la donne. Gêné un moment par un pion, il ne défausse qu'une carte."><input type="radio" name="opt-blocked" value="all" ${o.blockedHand !== 'one' ? 'checked' : ''}> toute sa main, s'il n'a aucun pion en jeu</label>
         </div></div>
       <div class="opt-group"><b>Distribution des cartes</b>
         <div class="choices">
           <label><input type="radio" name="opt-deal" value="five" ${o.dealMode === 'five' ? 'checked' : ''}> toujours 5 (la dernière donne du paquet en a 3)</label>
           <label><input type="radio" name="opt-deal" value="classic" ${o.dealMode !== 'five' ? 'checked' : ''}> 5, puis 4, puis 4 (classique)</label>
         </div></div>
       <label class="opt"><input type="checkbox" id="opt-jokers" ${o.jokers ? 'checked' : ''}>
         <span><b>Jouer avec 2 jokers</b><small>Joker : sortir un pion ou avancer de 18, puis piocher une carte et rejouer tout de suite ou plus tard.</small></span></label>`
    : `<div class="opt"><span><b>Le 7 ${o.sevenEatsTeam ? 'mange tous les pions, même ceux de ton équipe' : 'ne mange que les adversaires'}</b></span></div>
       <div class="opt"><span><b>Joueur bloqué : il défausse ${o.blockedHand !== 'one' ? "toute sa main s'il n'a aucun pion en jeu, sinon une carte" : 'une carte'}</b></span></div>
       <div class="opt"><span><b>Distribution : ${o.dealMode !== 'five' ? '5, puis 4, puis 4 cartes' : 'toujours 5 cartes'}</b></span></div>
       <div class="opt"><span><b>${o.jokers ? 'Avec 2 jokers (sortir ou avancer de 18, puis piocher et rejouer)' : 'Sans jokers'}</b></span></div>`;
  if (changed($('#lobby-options'), optionsHtml)) $('#lobby-options').innerHTML = optionsHtml;

  const free = room.seats.filter((s) => s.kind === 'empty').length;
  $('#btn-start').classList.toggle('hidden', !host);
  $('#lobby-hint').textContent = host
    ? free
      ? `${free} place${free > 1 ? 's' : ''} libre${free > 1 ? 's' : ''} : ${free > 1 ? 'elles seront prises' : 'elle sera prise'} par des bots de niveau moyen.`
      : 'Tout le monde est là !'
    : "En attente du lancement de la partie par l'hôte…";
  if (room.spectators?.length) $('#lobby-hint').textContent += ` Spectateurs : ${room.spectators.join(', ')}.`;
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
  send({
    t: 'options',
    options: {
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
  $('#game-deal').textContent = `Donne n°${g.dealNo} · ${g.cardsThisDeal} cartes`;
  $('#btn-sound').textContent = isSoundEnabled() ? '🔊' : '🔇';

  board.setInfo({
    names: room.seats.map((s, i) => s.name || SEAT_COLORS[i].name),
    subs: room.seats.map((s, i) => {
      if (s.kind === 'human' && !s.connected) return s.autopilot ? 'pilote auto' : 'déconnecté';
      if (g.controlled[i] !== i) return `joue ${SEAT_COLORS[g.controlled[i]].name}`;
      if (g.phase === 'exchange' && i === starter()) return 'commence';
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
    return `<div class="team-label">Équipe ${TEAM_NAMES[team]}</div>${seats
      .map((s) => {
        const st = room.seats[s];
        const home = g.pawns[s].filter(isHome).length;
        const tags = [];
        if (st.isYou) tags.push('toi');
        if (st.kind === 'bot') tags.push(`bot ${st.level || 'moyen'}`);
        if (st.kind === 'human' && !st.connected) tags.push(st.autopilot ? 'pilote auto' : 'déconnecté');
        if (g.phase === 'exchange' && s === starter()) tags.push('commence');
        let info = `${g.handCounts[s]} 🂠 · 🏠 ${home}/4`;
        if (g.phase === 'exchange') info = g.exchanged[s] ? 'carte donnée ✓' : 'choisit…';
        const sub = g.controlled[s] !== s ? `<div class="sub">joue les pions de ${esc(seatName(g.controlled[s]))}</div>` : '';
        return `<div class="player ${g.phase === 'play' && g.turn === s ? 'active' : ''}" style="--c:${SEAT_COLORS[s].main}">
          <span class="dot"></span>
          <span class="pname">${esc(st.name || SEAT_COLORS[s].name)} ${tags.length ? `<small>(${tags.join(', ')})</small>` : ''}</span>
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
  box.innerHTML = S.game.log
    .map((l) => `<div class="entry ${l.seat === null || l.seat === undefined ? 'sys' : `s${l.seat}`}">${esc(l.text)}</div>`)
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
  card.title = `Dernière carte jouée par ${seatName(lp.seat)}`;
  box.appendChild(card);
  if (g.seven) {
    const r = document.createElement('div');
    r.className = 'seven-left';
    r.textContent = `reste ${g.seven.remaining}`;
    box.appendChild(r);
  }
}

function renderHand() {
  const hand = $('#hand');
  const g = S.game;
  const me = S.me;
  if (!me) {
    if (!changed(hand, 'spectateur')) return;
    hand.textContent = '';
    const p = document.createElement('p');
    p.className = 'muted';
    p.textContent = 'Tu regardes la partie en spectateur.';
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
    const badge = me.received === c && g.phase === 'play' ? 'reçue' : me.drawn === c ? 'piochée' : '';
    return { c, cls, badge };
  });
  // Main inchangée (ex. un autre joueur vient de donner sa carte) : on garde les cartes affichées.
  if (!changed(hand, JSON.stringify([cards, cardImageCount()]))) return;
  hand.textContent = '';
  for (const { c, cls, badge } of cards) {
    const el = renderCard(c);
    el.classList.add(...new Set(cls));
    if (badge) {
      const b = document.createElement('span');
      b.className = `c-badge${badge === 'piochée' ? ' drawn' : ''}`;
      b.textContent = badge;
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
    html = `Victoire de l'équipe ${who(g.winner)} &amp; ${who(g.winner + 2)} !`;
  } else if (seat === null) {
    html = g.phase === 'exchange' ? `Échange des cartes entre partenaires… puis ${who(starter())} commence.` : `Au tour de ${who(g.turn)}…`;
  } else if (g.phase === 'exchange') {
    const next = starter() === seat ? ' Ensuite, <b>c’est toi</b> qui commences.' : ` Ensuite, ${who(starter())} commence.`;
    if (me.exchangeCard || ui.sentExchangeDeal === g.dealNo) html = `Carte donnée à ${who(partnerOf(seat))}.${next}`;
    else {
      mine = true;
      html = `Choisis une carte à donner à ton partenaire ${who(partnerOf(seat))}.${next}`;
      if (ui.selectedCard) add(`Donner ${cardName(ui.selectedCard)}`, () => giveCard(ui.selectedCard), 'primary');
    }
  } else if (g.turn !== seat) {
    html = `Au tour de ${who(g.turn)}${g.seven ? ' (répartit son 7)' : ''}…`;
  } else if (ui.busy || ui.sentActVersion === g.version) {
    html = '…';
  } else {
    mine = true;
    const acts = me.actions;
    if (g.seven) {
      html = ui.selectedPawn
        ? `Reste <b>${g.seven.remaining}</b> pas : clique sur la case d’arrivée (le chiffre = nombre de pas).`
        : `7 en cours : il reste <b>${g.seven.remaining}</b> pas à répartir. Clique sur un pion.`;
      const cancel = acts.find((a) => a.type === 'seven_cancel');
      if (cancel) add('Annuler le 7', () => act(cancel), 'ghost');
    } else if (g.replay && !ui.selectedCard) {
      // Après un joker : rejouer tout de suite, ou garder ses cartes pour plus tard.
      const drew = me.drawn ? ` Tu as pioché : <b>${esc(cardName(me.drawn))}</b>.` : '';
      html = acts.some((a) => a.type !== 'pass')
        ? `Joker !${drew} Rejoue tout de suite en choisissant une carte, ou garde tes cartes pour plus tard.`
        : `Joker !${drew} Aucune carte n'est jouable pour l'instant : garde-les pour plus tard.`;
    } else if (acts[0]?.type === 'discard_all') {
      html = 'Aucune carte jouable…';
      add('Défausser ma main', () => act(acts[0]), 'primary');
    } else if (acts[0]?.type === 'discard') {
      html = 'Aucune carte jouable : choisis une carte à défausser.';
      if (ui.selectedCard) add(`Défausser ${cardName(ui.selectedCard)}`, () => act(acts.find((a) => a.card === ui.selectedCard)), 'primary');
    } else if (!ui.selectedCard) {
      html = 'À toi de jouer ! Choisis une carte.';
    } else {
      const ch = choices();
      const card = ui.selectedCard;
      if (ui.selectedPawn) {
        const sel = pawnChoices(ch, ui.selectedPawn);
        if (sel[0]?.type === 'swap') html = 'Valet : clique sur le pion à échanger (cerclé de bleu).';
        else if (sel[0]?.type === 'enter') html = `${cardName(card)} : clique sur ta case départ pour sortir un pion.`;
        else if (rankOf(card) === '7') html = '7 : clique sur la case d’arrivée (le chiffre = nombre de pas).';
        else if (sel.length > 1) html = `${cardName(card)} : clique sur la case d’arrivée (entrer dans la maison, ou passer devant et continuer).`;
        else html = `${cardName(card)} : clique sur la case d’arrivée pour jouer ce pion (ou choisis-en un autre).`;
      } else if (rankOf(card) === 'J') html = `${cardName(card)} : choisis un de tes pions à échanger.`;
      else if (rankOf(card) === '7') html = `${cardName(card)} : choisis le premier pion à avancer (le 7 se répartit).`;
      else html = `${cardName(card)} — ${powerText(card)} : clique sur un pion en surbrillance.`;
    }
    // Après un joker, on peut toujours garder ses cartes pour plus tard (sauf au milieu d'un 7).
    const pass = !g.seven && acts.find((a) => a.type === 'pass');
    if (pass) add('Rejouer plus tard', () => act(pass), acts.length === 1 ? 'primary' : '');
  }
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
    pawnsOf(actions().filter((a) => a.card === ui.hoverCard && a.type !== 'discard'), m.hint);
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
  $('#win-title').textContent = seat === null ? 'Partie terminée' : teamOf(seat) === team ? 'Victoire !' : 'Défaite…';
  $('#win-sub').textContent = `L'équipe ${seatName(team)} & ${seatName(team + 2)} a rentré ses 8 pions.`;
  const box = $('#win-actions');
  if (!changed(box, S.room.youAreHost ? 'hôte' : 'invité')) return;
  box.textContent = '';
  if (S.room.youAreHost) {
    box.appendChild(button('Rejouer', () => send({ t: 'start' }), 'primary'));
    box.appendChild(button('Retour au salon', () => send({ t: 'to_lobby' })));
  } else {
    const p = document.createElement('p');
    p.className = 'muted small';
    p.textContent = "L'hôte peut relancer une partie.";
    box.appendChild(p);
  }
  box.appendChild(button('Voir le plateau', () => {
    ui.winShownFor = `${ui.gameSerial}:${S.game.version}:closed`;
    renderWin();
  }, 'ghost'));
}

// ------------------------------------------------------------------------ discussion
function chatHtml() {
  return S.chat
    .map((m) => {
      if (m.system) return `<div class="msg system">${esc(m.text)}</div>`;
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
    return toast('Entre ton nom pour créer une partie.');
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
    return toast('Entre ton nom pour rejoindre une partie.');
  }
  if (code.length < 4) {
    $('#home-code').focus();
    return toast('Entre le code de la partie (5 caractères).');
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
$('#btn-copy-web').addEventListener('click', () => copyText(webInviteLink(S.room.code), 'Lien'));
$('#btn-copy-godot').addEventListener('click', () => copyText(godotAddress(), 'Adresse Godot'));
$('#btn-start').addEventListener('click', () => send({ t: 'start' }));
$('#btn-leave-lobby').addEventListener('click', () => send({ t: 'leave' }));
$('#btn-leave-game').addEventListener('click', () => {
  const playing = S.room?.status === 'playing' && mySeat() !== null;
  if (!playing || confirm('Quitter la partie ? Un bot prendra ta place.')) send({ t: 'leave' });
});
// Taille des cartes de la main (réglage gardé par le navigateur).
const CARD_SIZES = [
  { zoom: 0.85, name: 'petites' },
  { zoom: 1, name: 'moyennes' },
  { zoom: 1.2, name: 'grandes' },
];
let cardSize = Math.min(Math.max(Number(store.get('tock.cardSize', 1)) || 0, 0), CARD_SIZES.length - 1);
function applyCardSize() {
  const c = CARD_SIZES[cardSize];
  document.documentElement.style.setProperty('--card-zoom', String(c.zoom));
  $('#btn-card-size').title = `Taille des cartes : ${c.name} (cliquer pour changer)`;
}
applyCardSize();
$('#btn-card-size').addEventListener('click', () => {
  cardSize = (cardSize + 1) % CARD_SIZES.length;
  store.set('tock.cardSize', cardSize);
  applyCardSize();
});
$('#btn-sound').addEventListener('click', () => {
  setSoundEnabled(!isSoundEnabled());
  unlockAudio();
  $('#btn-sound').textContent = isSoundEnabled() ? '🔊' : '🔇';
});
for (const b of $$('[data-open-rules]')) b.addEventListener('click', () => $('#rules-dialog').showModal());
$('#rules-dialog').addEventListener('click', (e) => {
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
    for (const t of $$('.tab')) t.classList.toggle('active', t === tab);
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

// Accès console pour les tests (le serveur reste seul juge des coups).
window.tockDebug = { S, ui, actions, act, giveCard, send, board, renderGame };

// ======================================================================== démarrage
$('#home-name').value = S.name;
renderConn();
// Les images arrivent après le premier affichage : la main et la carte du centre sont alors redessinées.
loadCardImages(HTTP_BASE).then(() => {
  if (ui.screen === 'game') renderGame();
});
net.connect();
