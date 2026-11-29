# Tock! — Les petits chevaux canadiens

*Tock! — Card-Driven Ludo* en anglais. Le jeu de Tock, jouable **en ligne** (parties publiques, ou privées avec un code à partager), en **réseau local** ou dans un navigateur :

| Version | Dossier | Pour qui |
|---|---|---|
| **Godot** | [`godot/`](godot/) | Le jeu (Windows), publié sur itch.io. **Jeu en ligne** par Epic Online Services, gratuit et sans serveur à héberger ; il peut aussi **héberger lui-même** une partie sur le réseau local. |
| **Web** | [`web/`](web/) | Navigateur, sur ordinateur, tablette ou téléphone. Rien à installer. Servi par le jeu Godot qui héberge sur le réseau local, ou par le serveur Node. |

Les deux versions parlent le même protocole : un joueur sur le web et un joueur sur Godot peuvent être dans **la même partie**, que l'hôte soit le serveur Node ([`server/`](server/)) ou le jeu Godot.

**Règle par défaut :** la règle classique, où le **Roi** mange tous les pions sur son passage. Variante de la table, au choix de l'hôte : c'est le **7** qui mange tout, et le Roi ne mange qu'à l'arrivée. Toutes les règles sont dans [REGLES.md](REGLES.md).

---

## Jouer avec des amis

### En ligne, avec le jeu Godot

1. Lance `Tock.exe` (le jeu exporté, voir plus bas), ou ouvre `godot/project.godot` dans **Godot 4.6** et lance le projet (F5).
2. Entre ton nom. Sous **« Jouer en ligne »** :
   - **Créer une partie** : elle est **publique** (dans la liste des parties, tout le monde peut la rejoindre), sauf si tu coches **« Partie privée »** (seuls ceux qui ont le code entrent). Le salon affiche le code à donner aux amis, et l'hôte peut changer d'avis (case « Partie privée » du salon) ;
   - **Rejoindre** : tape le code reçu (5 caractères), ou clique sur « Rejoindre » dans la liste des **parties publiques** (elle s'actualise toute seule).
3. Garde le jeu ouvert pendant la partie : c'est lui qui l'héberge.

Le jeu en ligne passe par **Epic Online Services** (EOS), gratuit : connexion anonyme (un identifiant d'appareil, sans compte ni mot de passe), liste des parties (un salon EOS par partie, qui sert d'annonce), et messages entre les joueurs en **P2P**, toujours par les relais d'Epic : aucun joueur ne voit l'adresse IP des autres. Rien à installer ni à ouvrir dans le pare-feu. Une partie qui vient d'être créée met quelques secondes (7 à 8) à apparaître chez Epic : la recherche par code réessaie pendant ce temps.

### En réseau local (même Wi-Fi, sans Internet)

Déplie **« Réseau local (même Wi-Fi) et serveur »** sur l'accueil :

- **Héberger sur le réseau local** : le salon donne un lien **Navigateur** (`http://192.168.x.x:3000/?room=CODE`, les amis l'ouvrent, rien à installer) et une adresse pour le **jeu Godot** (à coller dans cette même section, avec le code). Autorise le jeu si le pare-feu Windows le demande. Le jeu sert le client web : lancé depuis l'éditeur, il prend le dossier `web/` du dépôt ; exporté, il l'a déjà.
- **Rejoindre** : colle le lien ou l'adresse reçus (ou celle d'un serveur Node, `ws://…/ws`), avec le code.

**Plein écran** : options ou touche **F11** (Alt+Entrée marche aussi). **Quitter le jeu** : bouton en bas de l'accueil (si le jeu héberge des parties, il demande d'abord confirmation, car elles s'arrêtent pour tout le monde). **Crédits** : bouton en bas de l'accueil (auteur, Godot et sa licence, Epic Online Services, extension EOSG).

**Son** : les deux versions ont les mêmes petits effets sonores (à toi de jouer, pas des pions, pion mangé, échange, pion rentré, victoire), fabriqués par le jeu sans fichier audio. Bouton 🔊 en haut de la partie sur le web, dans les options dans Godot (le choix est retenu).

**Options** (bouton ⚙ Options sur le web, « Options » dans Godot, à l'accueil, au salon et en partie ; les choix sont retenus) : **langue** (français ou anglais), **son**, **taille des cartes** de la main (petites, moyennes par défaut, ou grandes ; la taille suit aussi la hauteur de l'écran), et dans Godot le plein écran.

**Langues** : français et anglais. Chaque joueur choisit la sienne : le journal, les messages de la table et les erreurs du serveur s'affichent dans sa langue, et les cartes illustrées aussi (images anglaises dans `web/assets/cards/en/`). Le dictionnaire `web/i18n/en.json` (phrase française → traduction) sert au client web et au jeu Godot ; le test `server/test/i18n.test.js` vérifie que chaque phrase du jeu y a sa traduction (`node server/test-support/i18n-keys.js` liste celles qui manquent).

### Préparer le jeu Godot (une fois, après avoir cloné le dépôt)

Le jeu en ligne a besoin de deux choses qui ne sont pas dans git :

1. **L'extension EOSG** (Epic Online Services pour Godot, de 3ddelano, licence MIT), avec le SDK d'Epic : `powershell -ExecutionPolicy Bypass -File tools\installer-eos.ps1`. Le script télécharge la version 2.3.1, vérifie son empreinte SHA-256 et l'installe dans `godot/addons/epic-online-services-godot/`.
2. **Les identifiants du jeu** chez Epic : copier `godot/scripts/online/eos_credentials.example.gd` en `eos_credentials.gd` et le remplir depuis le portail développeur d'Epic. **Ce fichier ne doit jamais être publié** (il est ignoré par git).

Sans eux, le jeu marche toujours, en réseau local seulement (« Jeu en ligne indisponible » sur l'accueil).

### Le jeu exporté (dossier `build/itch/`)

Dans Godot, **Projet > Exporter…**, préréglage **« Windows Desktop »**, puis **Exporter le projet**. On obtient le dossier `build/itch/` : `Tock.exe` (le jeu et le client web, que le module `godot/addons/tock_export` y ajoute à chaque export) et les trois DLL du jeu en ligne (`libeosg…dll`, `EOSSDK-Win64-Shipping.dll`, `xaudio2_9redist.dll`), à garder **à côté de l'exe**. C'est ce dossier qu'on envoie sur itch.io (voir [itch/PUBLIER.md](itch/PUBLIER.md)). La même chose en ligne de commande :

```powershell
& "C:\chemin\vers\Godot_v4.6-stable_win64_console.exe" --headless --path godot --export-release "Windows Desktop" ../build/itch/Tock.exe
```

L'icône du jeu est `godot/icon.png` (fenêtre et barre des tâches) et `godot/icon.ico` (l'exe : Godot 4.6 l'y met lui-même à l'export, sans outil à installer) ; l'écran de démarrage est `godot/splash.png`. Rendu du plateau seul, par exemple comme modèle d'illustration : `godot --path godot res://tests/board_render.tscn -- --out=plateau.png`.

Il faut les modèles d'export de Godot 4.6, à installer une fois depuis le menu **Éditeur** de Godot. L'exe n'est pas signé : au premier lancement, Windows peut afficher « Windows a protégé votre ordinateur » ; cliquer sur « Informations complémentaires » puis « Exécuter quand même ». Après une modification du jeu, il faut refaire l'export.

### Avec le serveur Node (version web seule)

Il faut **Node.js 18 ou plus récent**. Double-clique sur l'un des deux fichiers à la racine :

- **`jouer-en-ligne.bat`** : lance le serveur et un tunnel Cloudflare gratuit (sans compte), puis ouvre le jeu dans le navigateur. Dans le salon, « Copier » donne le lien Internet à envoyer aux amis.
- **`jouer-en-local.bat`** : même chose sans tunnel, pour les joueurs sur le même Wi-Fi.

Ferme la fenêtre noire pour tout arrêter. En ligne de commande : `cd server`, `npm install`, puis `npm start` (local) ou `npm run online` (Internet).

### Serveur permanent

Héberge le dossier `server/` chez un hébergeur Node.js qui accepte les WebSockets (Render, Railway, Fly.io, un VPS…). Exemple avec Render :

- créer un *Web Service* à partir du dépôt, avec le *Root Directory* `server` ;
- *Build Command* : `npm install` ; *Start Command* : `npm start`.

Partage ensuite `https://ton-app.onrender.com`. Dans Godot, colle `wss://ton-app.onrender.com/ws` dans « Réseau local (même Wi-Fi) et serveur ».

> Les parties sont gardées en mémoire : elles sont perdues si le serveur (ou le jeu Godot hôte) s'arrête. Les hébergements gratuits se mettent en veille après un moment d'inactivité, et le premier chargement est alors un peu lent.

## Parties

- Créer une partie donne un **code à 5 caractères** (ex. `K7QX2`). En ligne, la partie est publique (dans la liste) ou privée (le code seulement) ; en réseau local ou sur un serveur, le salon donne aussi les liens d'invitation à copier.
- **4 places**, partenaires face à face : **Rouge & Jaune** contre **Bleu & Vert**. L'hôte peut mettre des bots ; au lancement, les places vides sont prises par des bots. On peut donc jouer seul contre 3 bots, ou à 2 contre 2 bots.
- **Niveau des bots**, réglable bot par bot dans le salon par l'hôte (bouton « Niveau ») : **facile** (se trompe souvent), **moyen** (par défaut, se trompe parfois) ou **fort** (joue toujours le meilleur coup qu'il voit). On peut par exemple prendre des adversaires faciles et un partenaire fort. Quel que soit son niveau, un bot ne voit que ses propres cartes et le plateau, jamais celles des autres joueurs ni le paquet ; un joueur déconnecté est remplacé par un pilote automatique de niveau fort.
- **Les bots jouent en équipe.** À l'échange, un bot regarde le plateau et donne à son partenaire la carte qui l'aide le plus pour ce qu'elle lui coûte : un As ou un Roi si le partenaire n'a aucun pion en jeu (même son seul), un 7 s'il a des adversaires juste devant lui, la carte qui le fait tomber pile sur un adversaire ou rentrer à la maison, un 4 juste après une sortie…
- **Règles de la table** (choisies par l'hôte dans le salon) :
  - **qui mange tout sur son passage** : le **Roi** (règle classique, par défaut ; le 7 ne mange alors qu'à l'arrivée de chaque pion) ou le **7** (variante de la table) ;
  - cette carte mange aussi les pions de son équipe (oui par défaut) ;
  - un joueur bloqué défausse **toute sa main** s'il n'a aucun pion en jeu (il ne pourrait plus jouer de la donne), sinon une carte (défaut) ; ou toujours une seule carte ;
  - cartes par donne : **5, 4, 4** (classique, par défaut), ou toujours 5 (5, 5 puis 3 avec les cartes restantes du paquet) ;
  - **jouer avec 2 jokers** (non par défaut). Un joker sort un pion ou avance de 18, puis le joueur pioche une carte et peut rejouer tout de suite, ou plus tard (bouton « Rejouer plus tard ») ;
  - **le Valet peut échanger deux de ses propres pions** (non par défaut). Rien ne bouge, ses pions étant identiques : ça revient à passer son tour avec un Valet (bouton « Échanger deux de mes pions »).
- **Rappel « c'est ton tour »** : 20 secondes après le début de ton tour (ou de l'échange), le son du tour retentit et la ligne d'aide pulse, jusqu'à ce que tu joues. Le son revient toutes les 30 secondes seulement si tu ne touches à rien (sans doute loin de l'écran). Si le jeu n'est pas au premier plan, l'onglet (web) ou la barre des tâches (Godot) le signale aussi.
- **Déconnexion** : on garde sa place. Après 20 secondes, un pilote automatique joue à sa place jusqu'à son retour. Côté web, un simple rafraîchissement ramène dans la partie, et le bouton « Reprendre la partie » sert si l'onglet a été fermé.
- En cours de partie, un spectateur peut **prendre la place d'un bot**.
- Il y a une discussion (chat) dans le salon et pendant la partie.

Le même donneur distribue tout le paquet (5, 4, 4 cartes) ; quand on le rebat, le joueur à sa gauche devient donneur, et le premier joueur (à gauche du donneur) change avec lui. À chaque donne, un bandeau sur le plateau l'annonce (« Paquet rebattu · 5 cartes · Gaston commence »), et pendant l'échange il est marqué « commence » sous son nom et dans la liste des joueurs.

Avec un 7 ou un Valet, après avoir choisi le pion, on clique directement sur la case d'arrivée ou sur le pion à échanger. Un trait montre chaque chemin possible, par exemple quand le pion contourne une maison pleine et repart sur la piste. Chaque case traversée porte son nombre de pas, et chaque case d'arrivée aussi, dans son cercle.

Pendant son tour, on clique une carte puis un pion : les pions jouables avec la carte choisie brillent (halo doré qui pulse) et les autres s'estompent. Survoler une carte montre déjà les pions qu'elle peut déplacer. Survoler un pion qui brille montre son trajet numéroté jusqu'à sa case d'arrivée (ou ses trajets, s'il peut entrer dans sa maison ou passer devant). Un clic sur un pion qui n'a qu'un coup possible le joue. Si on regarde déjà les trajets d'un pion, cliquer sur un autre pion montre les siens sans rien jouer : on joue en cliquant sa case d'arrivée. Pour sortir un pion, on peut aussi cliquer directement sur sa case départ. Recliquer sur la carte (ou Échap dans Godot) annule le choix.

## Cartes

Les cartes affichent leur pouvoir. Sans images, le jeu les dessine lui-même. Les cartes illustrées sont dans `web/assets/cards/` (et `en/` pour l'anglais) : **les deux versions** les utilisent (le jeu Godot les lit dans le client web qu'il contient, même en ligne, où l'hôte n'a pas de serveur web). Noms de fichiers, format et texte à écrire sur chaque carte : voir [CARTES.md](CARTES.md).

## Organisation du code

```
jouer-en-ligne.bat     serveur Node + tunnel cloudflared (Internet, version web seule)
jouer-en-local.bat     serveur Node seul (même Wi-Fi)
server/                serveur Node.js (autorité de la partie)
  src/engine.js        moteur de règles (pur, testé)
  src/bot.js           IA des bots / pilote automatique
  src/rooms.js         parties privées, places, reconnexion, chat
  src/server.js        HTTP (sert web/) + WebSocket /ws
  src/online.js        serveur + tunnel cloudflared (npm run online)
  test/                tests du moteur, d'une partie en ligne complète et du jeu Godot
web/                   client web (HTML/CSS/JS, sans étape de build)
godot/                 jeu Godot 4.6 (GDScript, interface construite en code)
  scripts/host/        hébergement par Godot : moteur, bots et parties (ports GDScript
                       de server/src), serveur HTTP + WebSocket
  scripts/online/      jeu en ligne par Epic Online Services : connexion, annonces des
                       parties, messages en P2P (identifiants : eos_credentials.gd, hors git)
  addons/              tock_export (client web dans l'export) ; EOSG, installée par
                       tools/installer-eos.ps1 (hors git)
  tests/               comparaison coup par coup des moteurs GDScript et JS, liens d'invitation,
                       jeu en ligne (online_smoke.tscn)
tools/installer-eos.ps1  installe l'extension EOSG (version figée, empreinte vérifiée)
itch/                  page itch.io, politique de confidentialité, contrat de licence, publication
REGLES.md              règles complètes (règle classique et règles de la table)
CARTES.md              spécifications pour tes images de cartes
PROTOCOLE.md           messages échangés client ⇄ serveur (pour d'autres clients)
```

Le serveur (Node ou Godot hôte) calcule les coups légaux et arbitre tout. Les clients web et Godot ne font qu'afficher l'état et proposer les coups reçus : on ne peut pas tricher en modifiant un client.

Le moteur de règles existe en deux exemplaires : `server/src/engine.js` et sa traduction `godot/scripts/host/engine.gd`. Ils utilisent le même hasard et les mêmes clés de coups ; un test rejoue des milliers de coups dans les deux et vérifie qu'ils restent identiques. Une règle modifiée dans l'un doit l'être dans l'autre.

## Tests

```powershell
cd server; npm test
```

Ce sont 34 tests : chaque règle sur des positions construites, les choix d'échange des bots (aider le partenaire), des parties complètes bot contre bot avec vérification des invariants, et une partie en ligne complète (room privée, 2 humains + 2 bots, reconnexion, pilote automatique, revanche).

Avec le chemin de Godot 4.6 dans la variable `GODOT`, trois tests du jeu Godot s'ajoutent : le moteur GDScript et ses bots comparés au moteur JS sur 24 parties (coups légaux, états, cartes données par les bots, évaluations), la lecture des liens d'invitation, et une partie complète contre le jeu Godot qui héberge sur le réseau local. Avec en plus `TOCK_EOS=1` (il faut Internet, l'extension EOSG et les identifiants), deux tests du jeu en ligne : connexion, annonce et recherche chez Epic, puis une partie entre deux jeux, l'un hébergeant et l'autre rejoignant par le code.

```powershell
$env:GODOT = "C:\chemin\Godot_v4.6-stable_win64_console.exe"; $env:TOCK_EOS = "1"; npm test
```

Test automatique du client Godot :

```powershell
godot --path godot -- --autotest --host --moves=20
```

Options : `--host` (le jeu héberge la partie sur le réseau local), `--online-host[=private]` (il héberge une partie en ligne, publique ou privée) et `--wait-humans=N` (il attend N joueurs avant de lancer), `--online-join=CODE` (rejoindre une partie en ligne), `--server=ws://…/ws` et `--join=CODE` (rejoindre une partie sur un serveur), `--invite=lien` (colle un lien d'invitation puis rejoint), `--restart-after=N` (après N coups : Quitter puis nouvelle partie sur le même hébergement), `--tour=dossier` (captures d'écran de chaque écran, hors mode headless), `--screenshot=capture.png`, `--fresh-id` (nouvel identifiant de joueur ; plusieurs fenêtres du jeu ouvertes sur le même PC en prennent déjà chacune un), `--client-id=…` (identifiant imposé, pour tester deux jeux avec le même), `--eos-cache=nom` (cache EOS à part, pour deux jeux en ligne sur le même PC). Serveur Godot sans interface (réseau local) : `godot --headless --path godot -- --host-only [--port=3000]`.
