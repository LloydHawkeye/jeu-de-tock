# Publier le jeu sur itch.io

Tout est gratuit : itch.io (page **No payments**), Epic Online Services (pas de frais ni de redevance), Godot (MIT)
et butler, l'outil d'envoi d'itch.io.

Fichiers de ce dossier :

| Fichier | Pour |
|---|---|
| [PAGE.md](PAGE.md) | réglages et textes de la page itch.io (français et anglais) |
| [CONFIDENTIALITE.md](CONFIDENTIALITE.md) | politique de confidentialité (français et anglais), à compléter : contact |
| [CLUF.md](CLUF.md) | contrat de licence utilisateur final (français et anglais), à compléter : contact, droit applicable |
| [LISEZMOI.txt](LISEZMOI.txt) | mode d'emploi glissé dans le dossier du jeu envoyé sur itch.io |

## 1. Portail Epic (dev.epicgames.com/portal) : ce qui est fait, ce qui reste

Fait et vérifié par les tests (connexion, annonce, recherche, partie entre deux jeux) avec les identifiants du
bac à sable **Live** : le produit, le client et sa politique (connexion anonyme, salons et P2P), le déploiement.
Les identifiants sont dans `godot/scripts/online/eos_credentials.gd`, ignoré par git : **ne jamais le publier**
(ni dans un dépôt public, ni dans un message).

À ne pas faire : activer **Epic Account Services**. Le jeu n'en a pas besoin ; sans eux, pas de vérification de
marque ni de formulaire de confidentialité à remplir chez Epic.

## 2. Textes légaux

1. Complète les crochets de [CONFIDENTIALITE.md](CONFIDENTIALITE.md) et [CLUF.md](CLUF.md) : contact (une adresse
   e-mail créée pour le jeu évite de donner la tienne), et le droit applicable dans le contrat de licence.
2. Mets-les en ligne. Le plus simple : à la fin de la description de la page itch.io, sous le titre « Privacy policy
   / License agreement » (la page accepte les longs textes). Autre possibilité : si le dépôt GitHub est public, les
   liens vers ces deux fichiers. Remplace ensuite les deux lignes « <lien vers …> » de la description.

## 3. La page itch.io

1. Crée un compte sur itch.io, puis **Dashboard > Create new project**.
2. Remplis les champs avec [PAGE.md](PAGE.md) : titre, accroche, **Downloadable**, **No payments**, genre, tags,
   déclaration d'IA (**Graphics** et **Code**), description, instructions d'installation.
3. Ajoute 3 à 5 captures d'écran et une image de couverture (630 × 500).
4. Laisse la page en **Draft** jusqu'au premier envoi du jeu (étape 4), puis teste le téléchargement.

## 4. Envoyer le jeu avec butler

Une fois : installe butler (https://itch.io/docs/butler/installing.html), puis connecte-le à ton compte :

```powershell
butler login
```

À chaque version : exporte le jeu, ajoute le mode d'emploi, puis envoie le dossier (remplace `<pseudo>` par ton nom
d'utilisateur itch.io et le numéro par celui de la version, aussi écrit dans `godot/project.godot`,
`application/config/version`) :

```powershell
& "C:\Users\Lloyd\Godot\Godot_v4.6-stable_win64_console.exe" --headless --path godot --export-release "Windows Desktop" ../build/itch/Tock.exe
```

```powershell
Copy-Item itch\LISEZMOI.txt build\itch\
```

```powershell
butler push build/itch <pseudo>/tock:windows --userversion 1.1.0
```

```powershell
butler status <pseudo>/tock:windows
```

Le canal `windows` fait reconnaître le fichier comme jeu Windows. butler n'envoie que ce qui a changé, et
l'application itch.io met le jeu à jour toute seule chez les joueurs.

## 5. Avant de rendre la page publique

- Joue une partie en ligne entre deux ordinateurs (un hébergeur, un invité qui entre le code), puis une partie
  publique trouvée dans la liste.
- Vérifie les crédits (bouton « Crédits ») et la langue anglaise (Options).
- Passe la page en **Public**.
