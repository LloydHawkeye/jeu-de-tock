# Tock — petits chevaux canadiens, en ligne

Deux versions du jeu de Tock, jouables **en ligne avec des parties privées** (un code à partager) :

| Version | Dossier | Pour qui |
|---|---|---|
| **Web** | [`web/`](web/) | Navigateur, sur ordinateur, tablette ou téléphone. Rien à installer. |
| **Godot** | [`godot/`](godot/) | Application Godot 4.4+ (Windows, macOS, Linux, exportable). |

Les deux versions se connectent au **même serveur** ([`server/`](server/)) : un joueur sur le web et un joueur sur Godot peuvent être dans **la même partie**.

**Variante jouée :** c'est le **7** qui mange tous les pions sur son passage, pas le Roi. Le Roi sort un pion ou avance de 13, et ne mange qu'à l'arrivée. Toutes les règles sont dans [REGLES.md](REGLES.md).

---

## Démarrer en local (2 minutes)

Il faut **Node.js 18 ou plus récent** (déjà installé sur ce PC).

```powershell
cd server
```
```powershell
npm install
```
```powershell
npm start
```

Ouvre ensuite **http://localhost:3000** : c'est la version web.

Pour la **version Godot** : ouvre `godot/project.godot` dans Godot 4.4 ou plus récent (testé avec 4.5), puis lance le projet (F5). Le champ « Serveur » vaut par défaut `ws://localhost:3000/ws`.

## Jouer avec des amis

1. **Par Internet depuis ton PC, avec cloudflared (le plus simple)** : il faut [cloudflared](https://developers.cloudflare.com/cloudflare-one/connections/connect-networks/downloads/) (`winget install --id Cloudflare.cloudflared`). Ensuite :

   ```powershell
   cd server; npm run online
   ```

   La commande lance le serveur et un tunnel Cloudflare gratuit, sans compte, puis affiche :
   - le **lien à envoyer aux joueurs web** (`https://xxx.trycloudflare.com`) ;
   - l'**adresse à mettre dans le champ « Serveur » du client Godot** (`wss://xxx.trycloudflare.com/ws`).

   L'adresse change à chaque lancement. Laisse la fenêtre ouverte pendant la partie.
2. **Même réseau (Wi-Fi de la maison)** : lance le serveur (`npm start`) et trouve l'adresse IP de ton PC (`ipconfig`, ligne « Adresse IPv4 »). Les joueurs web ouvrent `http://<ton-IP>:3000`, les joueurs Godot mettent `ws://<ton-IP>:3000/ws`. Autorise Node.js si le pare-feu Windows le demande.
3. **Serveur permanent** : héberge le dossier `server/` chez un hébergeur Node.js qui accepte les WebSockets (Render, Railway, Fly.io, un VPS…). Exemple avec Render :
   - créer un *Web Service* à partir du dépôt, avec le *Root Directory* `server` ;
   - *Build Command* : `npm install` ; *Start Command* : `npm start`.

   Partage ensuite `https://ton-app.onrender.com`. Dans Godot, mets `wss://ton-app.onrender.com/ws`.

> Les parties sont gardées en mémoire : elles sont perdues si le serveur redémarre. Les hébergements gratuits se mettent en veille après un moment d'inactivité, et le premier chargement est alors un peu lent.

## Parties privées

- **Créer une partie privée** donne un **code à 5 caractères** (ex. `K7QX2`) et un bouton **Copier le lien**. Les amis entrent le code, ou ouvrent le lien.
- **4 places**, partenaires face à face : **Rouge & Jaune** contre **Bleu & Vert**. L'hôte peut mettre des bots ; au lancement, les places vides sont prises par des bots. On peut donc jouer seul contre 3 bots, ou à 2 contre 2 bots.
- **Règles de la table** (choisies par l'hôte dans le salon) :
  - le 7 mange aussi les pions de son équipe (oui par défaut) ;
  - un joueur bloqué défausse une carte (défaut) ou toute sa main.
- **Déconnexion** : on garde sa place. Après 20 secondes, un pilote automatique joue à sa place jusqu'à son retour. Côté web, un simple rafraîchissement ramène dans la partie, et le bouton « Reprendre la partie » sert si l'onglet a été fermé.
- En cours de partie, un spectateur peut **prendre la place d'un bot**.
- Il y a une discussion (chat) dans le salon et pendant la partie.

## Cartes

Les cartes affichent leur pouvoir. En attendant tes images, le jeu les dessine lui-même. Pour utiliser tes cartes générées, dépose les images dans `web/assets/cards/` : **les deux versions** les utiliseront. Noms de fichiers, format et texte à écrire sur chaque carte : voir [CARTES.md](CARTES.md).

## Organisation du code

```
server/              serveur Node.js (autorité de la partie)
  src/engine.js      moteur de règles (pur, testé)
  src/bot.js         IA des bots / pilote automatique
  src/rooms.js       parties privées, places, reconnexion, chat
  src/server.js      HTTP (sert web/) + WebSocket /ws
  test/              tests du moteur et d'une partie en ligne complète
web/                 client web (HTML/CSS/JS, sans étape de build)
godot/               client Godot 4.4+ (GDScript, interface construite en code)
REGLES.md            règles complètes de la variante
CARTES.md            spécifications pour tes images de cartes
PROTOCOLE.md         messages échangés client ⇄ serveur (pour d'autres clients)
```

Le serveur calcule les coups légaux et arbitre tout. Les clients web et Godot ne font qu'afficher l'état et proposer les coups reçus : on ne peut pas tricher en modifiant un client.

## Tests

```powershell
cd server; npm test
```

Ce sont 25 tests : chaque règle sur des positions construites, des parties complètes bot contre bot avec vérification des invariants, et une partie en ligne complète (room privée, 2 humains + 2 bots, reconnexion, pilote automatique, revanche).

Test automatique du client Godot (serveur lancé) :

```powershell
godot --headless --path godot -- --autotest --moves=20
```

Autres options : `--join=CODE` pour rejoindre une partie existante, `--screenshot=capture.png` (hors mode headless), et `--fresh-id` pour ouvrir plusieurs fenêtres Godot sur le même PC.
