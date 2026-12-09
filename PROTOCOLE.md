# Protocole client ⇄ serveur

Le « serveur » est le jeu qui héberge la partie (`godot/scripts/host/`), le « client » le jeu de chaque joueur (l'hôte compris, pour sa propre interface). Une connexion WebSocket sur `/ws` (ex. `ws://192.168.1.12:3000/ws`, réseau local), ou, pour une partie en ligne, une connexion P2P par Epic Online Services (voir [Jeu en ligne](#jeu-en-ligne-epic-online-services) plus bas). Chaque message est un objet JSON avec un champ `t` (type). Le serveur est l'unique arbitre : il calcule les coups légaux et les envoie au joueur dont c'est le tour. Le client renvoie seulement la **clé** du coup choisi.

## Client → serveur

| `t` | Champs | Effet |
|---|---|---|
| `hello` | `clientId?`, `name?` | Premier message. `clientId` (8 à 64 caractères `[A-Za-z0-9_-]`) permet de retrouver sa place après une déconnexion. |
| `create` | `name`, `options?` | Crée une partie privée ; le créateur en est l'hôte. Refusé à un joueur venu en P2P (jeu en ligne) : il rejoint les parties de l'hôte, il n'en crée pas chez lui. |
| `join` | `code`, `name` | Rejoint une partie par son code. |
| `leave` | — | Quitte la partie. En cours de jeu, la place attend son joueur : même délai qu'une connexion perdue, puis le pilote automatique joue jusqu'à ce qu'il revienne (`join` avec le code). |
| `rename` | `name` | Change de nom. |
| `sit` | `seat` (0 à 3) | Prend une place libre (dans le salon) ou la place d'un bot (en cours de partie). |
| `add_bot` / `clear_seat` | `seat` | Hôte, dans le salon : ajoute un bot (niveau moyen) ou libère une place. |
| `swap_seats` | `a`, `b` (0 à 3) | Dans le salon : échange deux places (joueurs, bots ou place libre), par exemple pour changer d'équipe. Un joueur échange sa propre place ; l'hôte, deux places quelconques. |
| `bot_level` | `seat`, `level: 'facile'\|'moyen'\|'fort'\|'expert'` | Hôte, dans le salon : niveau du bot de cette place. |
| `options` | `options: {blockedHand: 'one'\|'all', sevenEatsTeam: bool, dealMode: 'classic'\|'five', jokers: bool, eater: '7'\|'K', jackMove: bool, fiveMove: 'own'\|'any'\|'others'}` | Hôte, dans le salon. `blockedHand: 'all'` (défaut) : un joueur bloqué défausse toute sa main seulement s'il ne peut plus jouer de la donne (aucun pion sur la piste), sinon une carte ; `'one'` : toujours une carte. `dealMode: 'classic'` (défaut) : 5, 4, 4 ; `'five'` : toujours 5 cartes (donnes 5, 5 puis 3). `jokers: true` : 2 jokers en plus dans le paquet (non par défaut). `eater: 'K'` (défaut) : le Roi mange tous les pions sur son passage (règle classique), le 7 ne mange qu'à l'arrivée ; `'7'` : variante de la table, c'est le 7 qui mange tout. `sevenEatsTeam` s'applique à la carte qui mange tout. `swapOwn: true` : le Valet peut aussi échanger deux de ses propres pions (non par défaut). |
| `replace_by_bot` | `seat` | Hôte, en cours de partie : un bot prend la place d'un autre joueur (absent, ou qui ne joue plus). Ce joueur la reprend s'il revient (`join`, reconnexion) ou avec `sit`. |
| `start` | — | Hôte : lance la partie (les places vides deviennent des bots). Sert aussi pour la revanche. |
| `to_lobby` | — | Hôte, partie terminée : retour au salon. |
| `exchange` | `card` | Phase d'échange : carte donnée au partenaire. |
| `act` | `key`, `v?` | Joue le coup dont la clé figure dans `me.actions`. `v` : `game.version` vue par le joueur ; si elle est dépassée (coup envoyé deux fois après une coupure), le serveur ignore le coup et renvoie l'état. Quand un pion peut entrer dans sa maison, un second coup passe devant elle : même clé suivie de `\|piste` (ex. `move\|5H\|0.2\|piste`, `seven\|7S\|0.2\|3\|piste`). |
| `chat` | `text` | Message dans la discussion. |
| `ping` | `ts?` | Le serveur répond `pong`. |

## Serveur → client

| `t` | Contenu |
|---|---|
| `welcome` | `clientId` (à conserver), `name`, `roomCode` (ou `null`). |
| `server_info` | `lanUrls` (adresses du réseau local, ex. `http://192.168.1.12:3000` ; vide quand le jeu Godot héberge une partie en ligne seulement). Envoyé après `welcome` : sert à afficher les liens d'invitation. |
| `state` | `room`, `game` (ou `null` dans le salon) et `me` (ou `null` pour un spectateur). Envoyé à chaque changement. |
| `closed` | `message` (en français, traduit par le client). Jeu Godot qui héberge : l'hébergement s'arrête (« L'hôte a arrêté la partie. », « L'hôte a fermé le jeu. »). Le client revient à l'accueil et ne se reconnecte pas. |
| `chat` | `message: {from, seat, text, ts, system?}` |
| `chat_history` | `messages: [...]` |
| `error` | `message` (en français, à afficher tel quel). |
| `left` | On a bien quitté la partie. |

### `room`

```jsonc
{
  "code": "K7QX2", "status": "lobby" | "playing" | "finished",
  "options": { "blockedHand": "all", "sevenEatsTeam": true, "dealMode": "classic", "jokers": false, "eater": "7", "jackMove": false, "fiveMove": "own" },
  "youAreHost": true, "yourSeat": 0,
  "seats": [ { "kind": "human" | "bot" | "empty", "name": "Ginette", "connected": true,
               "isYou": true, "isHost": true, "autopilot": false,
               "level": "moyen" /* bots seulement : facile | moyen | fort */ } ],
  "spectators": ["Marcel"]
}
```

### `game` (public)

```jsonc
{
  "version": 42,                     // +1 à chaque changement
  "phase": "exchange" | "play" | "over",
  "dealNo": 3, "cardsThisDeal": 4, "dealer": 1, "turn": 2,
  "pawns": [[-1, 5, 100, 36], ...],  // par place : -1 enclos, 0..71 piste, 100..103 maison
  "fresh": [[false, true, ...], ...],// pion protégé sur sa case départ
  "controlled": [0, 1, 2, 3],        // couleur jouée par chaque place (partenaire quand tout est rentré)
  "handCounts": [4, 4, 3, 4], "exchanged": [true, false, true, true],
  "seven": { "card": "7H", "remaining": 4, "used": [[2, 1]] } | null,
  "replay": false,                   // après un joker : le joueur peut rejouer tout de suite ou passer
  "lastPlay": { "seat": 2, "card": "7H" } | null,
  "deckCount": 14, "deckSize": 52,   // cartes restant dans le paquet / paquet complet (54 avec les jokers)
  "winner": 0 | 1 | null,            // équipe 0 = places 0 et 2, équipe 1 = places 1 et 3
  "events": [ ... ],                 // ce qui vient de se passer (pour animer)
  "log": [ { "seat": 2, "text": "Ginette joue le 7 : avance de 3 et mange Marcel (reste 4).",
             "m": { "tpl": "{0} joue le 7 : {1} (reste {2}).", "args": ["{p2}", { "tpl": "{0} et mange {1}", "args": [{ "tpl": "avance de {0}", "args": ["3"] }, "{p1}"] }, "4"] } } ]
}
```

Événements : `move {pawn, from, path}` · `capture {pawn, from}` · `swap {a, b, aFrom, bFrom}` · `reset` (7 annulé) · `discard {seat, count}` · `draw {seat, count}` (carte piochée après un joker) · `pass {seat}` (« Rejouer plus tard ») · `deal` · `exchange` · `win {team}`.

### `me` (privé)

```jsonc
{
  "seat": 0, "hand": ["AS", "7H", "QD"], "exchangeCard": null, "received": "KC",
  "drawn": null,                     // carte piochée avec un joker pendant cette donne
  "actions": [
    { "key": "enter|AS", "type": "enter", "card": "AS", "pawn": [0, 0], "to": 0, "path": [0], "captures": [], "label": "Sortir un pion" },
    { "key": "move|QD|0.1", "type": "move", "card": "QD", "pawn": [0, 1], "steps": 12, "to": 17, "path": [...], "captures": [[1, 2]], "label": "Avancer de 12 · mange 1 pion" },
    { "key": "swap|JS|0.1|3.0", "type": "swap", "card": "JS", "pawn": [0, 1], "with": [3, 0], "label": "Échanger avec un pion de Réjean" },
    { "key": "seven|7H|0.1|3", "type": "seven", "card": "7H", "pawn": [0, 1], "steps": 3, "to": 8, "path": [...], "captures": [], "label": "3 pas" },
    { "key": "seven_cancel", "type": "seven_cancel" },
    { "key": "discard|9C", "type": "discard", "card": "9C" },
    { "key": "discard_all", "type": "discard_all" },
    { "key": "pass", "type": "pass", "label": "Rejouer plus tard" }
  ]
}
```

Le 7 se joue **étape par étape** : chaque clé `seven|…` déplace un pion. Le serveur ne propose que les étapes qui permettent de finir les 7 pas. Tant qu'il reste des pas, `game.seven` est renseigné et c'est toujours au même joueur.

Un **joker** (`enter|JKR`, `move|JKB|0.1`…) ne termine pas le tour : le joueur pioche une carte (`draw`), `game.replay` passe à `true` et c'est encore à lui. Ses coups sont alors ceux de toutes ses cartes jouables, plus `pass` (« Rejouer plus tard ») qui finit le tour en gardant les cartes. Pas de défausse dans ce cas. Un joueur qui a encore des cartes quand les autres n'en ont plus continue à jouer seul.

Les cartes sont notées `rang + couleur` : rangs `A 2 … 10 J Q K`, couleurs `S` (pique), `H` (cœur), `D` (carreau), `C` (trèfle). Les jokers (option `jokers`) sont `JKR` (rouge) et `JKB` (noir), de rang `JK`.

## HTTP

- `GET /health` : renvoie `ok`.
- Toute autre adresse (par exemple celle d'invitation, `/?room=CODE`, ouverte dans un navigateur) : une courte page qui explique comment rejoindre avec le jeu. Depuis la 1.3.0, le jeu ne sert plus de client web ni d'images de cartes (`/api/cards`) : chaque jeu a les siennes.

**Langues.** Chaque ligne du journal porte, en plus de son texte français (`text`), un message traduisible `m` : un modèle français (`tpl`, avec `{0}`, `{1}`… et `{pN}` pour le nom du joueur N) et ses valeurs (`args` : texte gardé tel quel, ou message à traduire lui aussi). Le client l'affiche dans la langue du joueur avec le dictionnaire `godot/assets/i18n/en.json`. Les erreurs (`message`) et les messages de la table (discussion, `system: true`) restent en français : le client les reconnaît grâce aux modèles du dictionnaire (« {0} a rejoint la table. »).

## Jeu en ligne (Epic Online Services)

Le jeu Godot joue en ligne sans serveur à héberger : l'hôte garde son petit serveur (`godot/scripts/host/`, à l'écoute de cet ordinateur seulement, pour sa propre interface) et les autres joueurs s'y connectent en **P2P** par Epic Online Services (`godot/scripts/online/online.gd`, extension EOSG). Les messages sont exactement ceux des tableaux ci-dessus.

- **Connexion** : anonyme, par un identifiant d'appareil (Connect, *Device ID*), sans compte Epic.
- **Annonce d'une partie** : un salon EOS (bucket `tock:1`, permission *PublicAdvertised*) dont l'hôte est le seul membre ; les joueurs ne s'y inscrivent pas, il sert d'annonce. Attributs : `VER` (version du jeu en ligne, 1), `CODE` (code de la partie), `PUB` (1 : dans la liste publique ; 0 : privée, trouvée par son code seulement), `HOST` (nom de l'hôte), `PLAYERS` (joueurs humains assis), `STATUS` (`lobby`, `playing` ou `finished`), `LANG` (`fr`, `en`), `EATER` (`7` ou `K`), `JOKERS` (1 ou 0). Des nombres plutôt que des booléens : EOS les rend en nombres. L'hôte tient l'annonce à jour (toutes les 2,5 s au plus) et la supprime quand la partie disparaît ou qu'il quitte le jeu.
- **Recherche** : liste publique `PUB = 1` et `VER = 1` ; partie privée `CODE = …`. Une annonce neuve met 7 à 8 s à apparaître dans les recherches (une mise à jour, quelques dixièmes de seconde) : le jeu réessaie la recherche par code pendant 12 s.
- **Connexion à l'hôte** : prise P2P `tock`, vers l'identifiant Epic (*Product User ID*) du propriétaire de l'annonce, toujours par les relais d'Epic (*ForceRelays* : aucun joueur ne voit l'adresse IP des autres). Côté joueur, l'adresse `eos://<identifiant>` remplace `ws://…/ws` (`godot/scripts/net.gd`).
- **Contrôle de présence** : chaque joueur envoie `ping` toutes les 2,5 s et l'hôte répond `pong`. Sans aucun message pendant 10 s, le joueur se reconnecte, et l'hôte coupe le joueur (seulement s'il a déjà envoyé un `ping` : les jeux 1.1 n'en envoient pas). Un coup resté 5 s sans réponse : le joueur renvoie `hello`, l'hôte lui renvoie l'état, et il peut rejouer.
- **Messages** : le JSON en UTF-8, découpé en paquets fiables et ordonnés (un paquet EOS fait au plus 1170 octets, dont 6 pris par l'extension). Chaque paquet : 1 octet (1 : dernier morceau du message ; 0 : la suite arrive), puis au plus 1100 octets du message. Le destinataire recolle les morceaux.
