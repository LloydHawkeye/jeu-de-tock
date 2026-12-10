# Tock! — Les petits chevaux canadiens

*Tock! — Card-Driven Ludo* en anglais. Le jeu de Tock pour Windows, fait avec **Godot 4.6** ([`godot/`](godot/)) et publié sur itch.io. On y joue **en ligne** (parties publiques, ou privées avec un code à partager) par Epic Online Services, gratuit et sans serveur à héberger, ou en **réseau local** (même Wi-Fi, sans Internet) : un des jeux héberge la partie, les autres le rejoignent.

**Règle par défaut :** la règle classique, où le **Roi** mange tous les pions sur son passage. Variante de la table, au choix de l'hôte : c'est le **7** qui mange tout, et le Roi ne mange qu'à l'arrivée. Toutes les règles sont dans [REGLES.md](REGLES.md).

> Une version jouable dans un navigateur (client web et serveur Node.js) a existé jusqu'à la 1.2.2. Elle a été retirée en 1.3.0 : seul le jeu Godot est publié, et les règles ne sont plus écrites qu'une fois.

---

## Jouer avec des amis

### En ligne

1. Lance `Tock.exe` (le jeu exporté, voir plus bas), ou ouvre `godot/project.godot` dans **Godot 4.6** et lance le projet (F5).
2. Entre ton nom. Sous **« Jouer en ligne »** :
   - **Créer une partie** : elle est **publique** (dans la liste des parties, tout le monde peut la rejoindre), sauf si tu coches **« Partie privée »** (seuls ceux qui ont le code entrent). Le salon affiche le code à donner aux amis, et l'hôte peut changer d'avis (case « Partie privée » du salon) ;
   - **Rejoindre** : tape le code reçu (5 caractères), ou clique sur « Rejoindre » dans la liste des **parties publiques** (elle s'actualise toute seule).
3. Garde le jeu ouvert pendant la partie : c'est lui qui l'héberge.

Le jeu en ligne passe par **Epic Online Services** (EOS), gratuit : connexion anonyme (un identifiant d'appareil, sans compte ni mot de passe), liste des parties (un salon EOS par partie, qui sert d'annonce), et messages entre les joueurs en **P2P**, toujours par les relais d'Epic : aucun joueur ne voit l'adresse IP des autres. Rien à installer ni à ouvrir dans le pare-feu. Une partie qui vient d'être créée met quelques secondes (7 à 8) à apparaître chez Epic : la recherche par code réessaie pendant ce temps.

### En réseau local (même Wi-Fi, sans Internet)

Déplie **« Réseau local (même Wi-Fi) »** sur l'accueil :

- **Héberger sur le réseau local** : le salon donne une **adresse** à copier (`192.168.x.x:3000/?room=CODE`). Autorise le jeu si le pare-feu Windows le demande.
- **Rejoindre** : colle l'adresse reçue dans cette même section ; le code se remplit tout seul. Une adresse sans code (`192.168.x.x:3000`) marche aussi, avec le code tapé à côté.

Ouverte par erreur dans un navigateur, l'adresse affiche une courte page qui explique comment rejoindre avec le jeu.

**Plein écran** : options ou touche **F11** (Alt+Entrée marche aussi). **Quitter le jeu** : bouton en bas de l'accueil (si le jeu héberge des parties, il demande d'abord confirmation, car elles s'arrêtent pour tout le monde). **Crédits** : bouton en bas de l'accueil (auteur, Godot et sa licence, Epic Online Services, extension EOSG).

**Son** : petits effets sonores (à toi de jouer, pas des pions, pion mangé, échange, pion rentré, victoire), fabriqués par le jeu sans fichier audio.

**Options** (bouton « Options » à l'accueil, au salon et en partie ; les choix sont retenus) : **langue** (français ou anglais), **volume du son** (curseur, à 70 % au premier lancement), **taille des cartes** de la main (petites, moyennes par défaut, ou grandes ; la taille suit aussi la hauteur de l'écran) et plein écran.

**Langues** : français et anglais. Chaque joueur choisit la sienne : le journal, les messages de la table et les erreurs de l'hôte s'affichent dans sa langue, et les cartes illustrées aussi (images anglaises dans `godot/assets/cards/en/`). Le dictionnaire `godot/assets/i18n/en.json` donne la traduction de chaque phrase française ; le test `tests/i18n.test.js` vérifie que chaque phrase du jeu y a sa traduction, et qu'il ne garde pas de traduction inutile (`node tests/support/i18n-keys.js` liste celles qui manquent).

### Préparer le jeu (une fois, après avoir cloné le dépôt)

Le jeu en ligne a besoin de deux choses qui ne sont pas dans git :

1. **L'extension EOSG** (Epic Online Services pour Godot, de 3ddelano, licence MIT), avec le SDK d'Epic : `powershell -ExecutionPolicy Bypass -File tools\installer-eos.ps1`. Le script télécharge la version 3.0.0 (SDK d'Epic 1.20.1.2), vérifie son empreinte SHA-256 et l'installe dans `godot/addons/epic-online-services-godot/`.
2. **Les identifiants du jeu** chez Epic : copier `godot/scripts/online/eos_credentials.example.gd` en `eos_credentials.gd` et le remplir depuis le portail développeur d'Epic. **Ce fichier ne doit jamais être publié** (il est ignoré par git).

Sans eux, le jeu marche toujours, en réseau local seulement (« Jeu en ligne indisponible » sur l'accueil).

### Le jeu exporté (dossier `build/itch/`)

Dans Godot, **Projet > Exporter…**, préréglage **« Windows Desktop »**, puis **Exporter le projet**. On obtient le dossier `build/itch/` : `Tock.exe` (le jeu, avec les images des cartes, les traductions et les textes légaux que le module `godot/addons/tock_export` y ajoute à chaque export) et les trois DLL du jeu en ligne (`libeosg…dll`, `EOSSDK-Win64-Shipping.dll`, `xaudio2_9redist.dll`), à garder **à côté de l'exe**. C'est ce dossier qu'on envoie sur itch.io (voir [itch/PUBLIER.md](itch/PUBLIER.md)). La même chose en ligne de commande :

```powershell
& "C:\chemin\vers\Godot_v4.6-stable_win64_console.exe" --headless --path godot --export-release "Windows Desktop" ../build/itch/Tock.exe
```

L'icône du jeu est `godot/icon.png` (fenêtre et barre des tâches) et `godot/icon.ico` (l'exe : Godot 4.6 l'y met lui-même à l'export, sans outil à installer) ; l'écran de démarrage est `godot/splash.png`. Rendu du plateau seul, par exemple comme modèle d'illustration : `godot --path godot res://tests/board_render.tscn -- --out=plateau.png`.

Il faut les modèles d'export de Godot 4.6, à installer une fois depuis le menu **Éditeur** de Godot. L'exe n'est pas signé : au premier lancement, Windows peut afficher « Windows a protégé votre ordinateur » ; cliquer sur « Informations complémentaires » puis « Exécuter quand même ». Après une modification du jeu, il faut refaire l'export.

> Les parties sont gardées en mémoire par le jeu qui héberge : elles sont perdues s'il s'arrête.

## Parties

- Créer une partie donne un **code à 5 caractères** (ex. `K7QX2`). En ligne, la partie est publique (dans la liste) ou privée (le code seulement) ; en réseau local, le salon donne aussi l'adresse à copier.
- **4 places**, partenaires face à face : **Rouge & Jaune** contre **Bleu & Vert**. Dans le salon, chacun clique **« Rejoindre »** sur une place libre, ou **« Échanger »** sur une place prise pour changer de place (et d'équipe) avec son occupant. L'hôte peut mettre des bots ; au lancement, les places vides sont prises par des bots. On peut donc jouer seul contre 3 bots, ou à 2 contre 2 bots.
- **Niveau des bots**, réglable bot par bot dans le salon par l'hôte (bouton « Niveau ») : **facile** (se trompe souvent), **moyen** (par défaut, se trompe parfois), **fort** (se trompe rarement, bloque souvent) ou **expert** (joue toujours le meilleur coup qu'il voit et bloque dès que ça vaut le coup). Bloquer, c'est laisser un pion protégé sur sa case départ pour barrer la route aux adversaires. On peut par exemple prendre des adversaires faciles et un partenaire expert. Quel que soit son niveau, un bot ne voit que ses propres cartes et le plateau, jamais celles des autres joueurs ni le paquet ; un joueur déconnecté est remplacé par un pilote automatique de niveau fort.
- **Les bots jouent en équipe.** À l'échange, un bot regarde le plateau et donne à son partenaire la carte qui l'aide le plus pour ce qu'elle lui coûte : un As ou un Roi si le partenaire n'a aucun pion en jeu (même son seul), un 7 s'il a des adversaires juste devant lui, la carte qui le fait tomber pile sur un adversaire ou rentrer à la maison, un 4 juste après une sortie…
- **Règles de la table** (choisies par l'hôte dans le salon, rappelées à gauche du plateau pendant la partie quand la place le permet) :
  - **qui mange tout sur son passage** : le **Roi** (règle classique, par défaut ; le 7 ne mange alors qu'à l'arrivée de chaque pion) ou le **7** (variante de la table) ;
  - cette carte mange aussi les pions de son équipe (oui par défaut) ;
  - un joueur bloqué défausse **toute sa main** s'il n'a aucun pion en jeu (il ne pourrait plus jouer de la donne), sinon une carte (défaut) ; ou toujours une seule carte ;
  - cartes par donne : **5, 4, 4** (classique, par défaut), ou toujours 5 (5, 5 puis 3 avec les cartes restantes du paquet) ;
  - **jouer avec 2 jokers** (non par défaut). Un joker sort un pion ou avance de 18, puis le joueur pioche une carte et peut rejouer tout de suite, ou plus tard (bouton « Rejouer plus tard ») ;
  - **le Valet peut échanger deux de ses propres pions** (non par défaut). Rien ne bouge, ses pions étant identiques : ça revient à passer son tour avec un Valet (bouton « Échanger deux de mes pions »).
- **Rappel « c'est ton tour »** : 20 secondes après le début de ton tour (ou de l'échange), le son du tour retentit et la ligne d'aide pulse, jusqu'à ce que tu joues. Le son revient toutes les 30 secondes seulement si tu ne touches à rien (sans doute loin de l'écran). Si le jeu n'est pas au premier plan, la barre des tâches le signale aussi.
- **Déconnexion ou départ** : la place attend son joueur. Il a 30 secondes pour revenir (le compte à rebours s'affiche quand c'est à lui), puis un pilote automatique joue jusqu'à son retour, même bien plus tard. L'accueil propose « Reprendre la partie ». En ligne, une coupure est vue en 10 secondes environ. L'hôte peut aussi remplacer par un bot un joueur déconnecté, ou attendu depuis 45 secondes : la table n'est jamais bloquée.
- En cours de partie, un spectateur peut **prendre la place d'un bot**.
- Il y a une discussion (chat) dans le salon et pendant la partie.

Le même donneur distribue tout le paquet (5, 4, 4 cartes) ; quand on le rebat, le joueur à sa gauche devient donneur, et le premier joueur (à gauche du donneur) change avec lui. À chaque donne, un bandeau sur le plateau l'annonce (« Paquet rebattu · 5 cartes · Gaston commence »), et pendant l'échange il est marqué « commence » sous son nom et dans la liste des joueurs.

Avec un 7 ou un Valet, après avoir choisi le pion, on clique directement sur la case d'arrivée ou sur le pion à échanger. Un trait montre chaque chemin possible, par exemple quand le pion contourne une maison pleine et repart sur la piste. Chaque case traversée porte son nombre de pas, et chaque case d'arrivée aussi, dans son cercle.

Pendant son tour, on clique une carte puis un pion : les pions jouables avec la carte choisie brillent (halo doré qui pulse) et les autres s'estompent. Survoler une carte montre déjà les pions qu'elle peut déplacer. Survoler un pion qui brille montre son trajet numéroté jusqu'à sa case d'arrivée (ou ses trajets, s'il peut entrer dans sa maison ou passer devant). Un clic sur un pion qui n'a qu'un coup possible le joue. Si on regarde déjà les trajets d'un pion, cliquer sur un autre pion montre les siens sans rien jouer : on joue en cliquant sa case d'arrivée. Pour sortir un pion, on peut aussi cliquer directement sur sa case départ. Recliquer sur la carte (ou Échap) annule le choix. Un coup qui mange un de ses propres pions demande confirmation.

## Cartes

Les cartes affichent leur pouvoir. Sans images, le jeu les dessine lui-même. Les cartes illustrées sont dans `godot/assets/cards/` (et `en/` pour l'anglais), intégrées à l'exe à l'export. Noms de fichiers, format et texte à écrire sur chaque carte : voir [CARTES.md](CARTES.md).

## Organisation du code

```
godot/                 jeu Godot 4.6 (GDScript, interface construite en code)
  scripts/host/        hébergement d'une partie : moteur de règles (engine.gd), bots (bot.gd),
                       parties et places (rooms.gd, room.gd), serveur WebSocket (transport.gd)
  scripts/online/      jeu en ligne par Epic Online Services : connexion, annonces des
                       parties, messages en P2P (identifiants : eos_credentials.gd, hors git)
  assets/              images des cartes et traductions (ignoré par l'éditeur : .gdignore)
  addons/              tock_export (cartes, traductions et textes légaux dans l'export) ;
                       EOSG, installée par tools/installer-eos.ps1 (hors git)
  tests/               règles et bots (rules_check.gd), liens d'invitation, textes légaux,
                       jeu en ligne (online_smoke.tscn)
tests/                 tests lancés par Node.js : ils pilotent le jeu Godot (règles, réseau local,
                       jeu en ligne) et vérifient les traductions
tools/installer-eos.ps1  installe l'extension EOSG (version figée, empreinte vérifiée)
itch/                  page itch.io, politique de confidentialité, contrat de licence, publication
REGLES.md              règles complètes (règle classique et règles de la table)
CARTES.md              spécifications pour tes images de cartes
PROTOCOLE.md           messages échangés entre le jeu qui héberge et les joueurs
```

Le jeu qui héberge calcule les coups légaux et arbitre tout. Les autres jeux ne font qu'afficher l'état et proposer les coups reçus : on ne peut pas tricher en modifiant son jeu.

## Tests

Il faut **Node.js 22 ou plus récent** et le chemin de Godot 4.6 dans la variable `GODOT` :

```powershell
cd tests; $env:GODOT = "C:\chemin\Godot_v4.6-stable_win64_console.exe"; npm test
```

- **Règles et bots** (`godot/tests/rules_check.gd`, une cinquantaine de tests) : chaque règle sur des positions construites, les choix d'échange des bots (aider le partenaire), le fort qui bat nettement le facile, des parties complètes bot contre bot, et des parties au hasard avec toutes les options, en vérifiant à chaque coup que personne n'est bloqué sans coup et que le plateau et le paquet restent cohérents. Seul : `godot --headless --path godot -s res://tests/rules_check.gd`.
- **Réseau local** : une partie complète contre le jeu qui héberge (2 humains + 2 bots, erreurs attendues, changements de place, reconnexion, pilote automatique, revanche), joueur absent, lecture des adresses d'invitation collées, changement de langue en partie.
- **Traductions** : chaque phrase du jeu a sa traduction anglaise, sans traduction inutile.
- **Jeu en ligne** (avec en plus `$env:TOCK_EOS = "1"` ; il faut Internet, l'extension EOSG et les identifiants) : connexion, annonce et recherche chez Epic, partie entre deux jeux, coupures (coup perdu, invité muet, jeu tué puis relancé), arrêt de l'hôte.

Test automatique du jeu :

```powershell
godot --path godot -- --autotest --host --moves=20
```

Options : `--host` (le jeu héberge la partie sur le réseau local), `--online-host[=private]` (il héberge une partie en ligne, publique ou privée) et `--wait-humans=N` (il attend N joueurs avant de lancer), `--online-join=CODE` (rejoindre une partie en ligne), `--server=ws://…/ws` et `--join=CODE` (rejoindre une partie sur le réseau local), `--invite=adresse` (colle une adresse d'invitation puis rejoint), `--restart-after=N` (après N coups : Quitter puis nouvelle partie sur le même hébergement), `--tour=dossier` (captures d'écran de chaque écran, hors mode headless), `--screenshot=capture.png`, `--fresh-id` (nouvel identifiant de joueur ; plusieurs fenêtres du jeu ouvertes sur le même PC en prennent déjà chacune un), `--client-id=…` (identifiant imposé, pour tester deux jeux avec le même), `--eos-cache=nom` (cache EOS à part, pour deux jeux en ligne sur le même PC). Hébergement sans interface (réseau local) : `godot --headless --path godot -- --host-only [--port=3000]`.
