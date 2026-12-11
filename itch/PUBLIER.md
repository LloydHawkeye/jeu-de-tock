# Publier le jeu sur itch.io

Tout est gratuit : itch.io (page **No payments**), Epic Online Services (pas de frais ni de redevance), Godot (MIT).

Fichiers de ce dossier :

| Fichier | Pour |
|---|---|
| [PAGE.md](PAGE.md) | réglages et textes de la page itch.io (français et anglais) |
| [CONFIDENTIALITE.md](CONFIDENTIALITE.md) | politique de confidentialité (français et anglais) |
| [CLUF.md](CLUF.md) | contrat de licence utilisateur final (français et anglais) |
| [LISEZMOI.txt](LISEZMOI.txt) | mode d'emploi glissé dans le dossier du jeu envoyé sur itch.io |

## 1. Portail Epic (dev.epicgames.com/portal) : ce qui est fait, ce qui reste

Fait et vérifié par les tests (connexion, annonce, recherche, partie entre deux jeux) avec les identifiants du
bac à sable **Live** : le produit, le client et sa politique (connexion anonyme, salons et P2P), le déploiement.
Les identifiants sont dans `godot/scripts/online/eos_credentials.gd`, ignoré par git : **ne jamais le publier**
(ni dans un dépôt public, ni dans un message).

À ne pas faire : activer **Epic Account Services**. Le jeu n'en a pas besoin ; sans eux, pas de vérification de
marque ni de formulaire de confidentialité à remplir chez Epic.

## 2. Textes légaux

1. [CONFIDENTIALITE.md](CONFIDENTIALITE.md) et [CLUF.md](CLUF.md) sont complets (modèles à relire, pas un avis
   juridique) : contact par les commentaires de la page itch.io (à garder activés), droit français.
2. Ils sont dans le jeu (**Crédits > Confidentialité et licence**) : l'export les y copie. La page itch.io n'en donne
   qu'un résumé, replié. Après une modification de ces fichiers, il faut refaire l'export.

## 3. La page itch.io

1. Crée un compte sur itch.io, puis **Dashboard > Create new project**.
2. Remplis les champs avec [PAGE.md](PAGE.md) : titre, accroche, **Downloadable**, **No payments**, genre, tags,
   déclaration d'IA (**Graphics** et **Code**), description, instructions d'installation.
3. Ajoute 3 à 5 captures d'écran et une image de couverture (630 × 500).
4. Laisse la page en **Draft** jusqu'au premier envoi du jeu (étape 4), puis teste le téléchargement.

## 4. Envoyer le jeu

À chaque version, le zip est prêt dans `build/` : `Tock-<version>-windows.zip`. Il contient le jeu exporté, ses
bibliothèques et le mode d'emploi `LISEZMOI.txt`. Le numéro de version est celui de `godot/project.godot`,
`application/config/version`.

Envoi à la main, sur la page du jeu (**Edit game**, section **Uploads**) :

1. **Upload files** : choisis `build/Tock-<version>-windows.zip`.
2. Coche **Windows** pour ce fichier (« This file will be played in the browser » reste décoché).
3. Supprime l'ancien zip de la liste (icône corbeille), pour que les joueurs ne téléchargent que la dernière
   version.
4. **Save**, puis vérifie le téléchargement depuis la page publique.
5. Poste le devlog de la version (dossier [devlogs](devlogs)) avec le même zip en fichier lié.

Pour refaire le zip à la main (sinon, il est fait à chaque version) :

```powershell
& "C:\Users\Lloyd\Godot\Godot_v4.6-stable_win64_console.exe" --headless --path godot --export-release "Windows Desktop" ../build/itch/Tock.exe
```

```powershell
Copy-Item itch\LISEZMOI.txt build\itch\
```

```powershell
Compress-Archive -Path build\itch\* -DestinationPath build\Tock-1.7.1-windows.zip -Force
```

butler, l'outil d'envoi en ligne de commande d'itch.io, reste possible si l'envoi à la main devient pénible : il
n'envoie que ce qui a changé (https://itch.io/docs/butler/).

## 5. Avant de rendre la page publique

- Joue une partie en ligne entre deux ordinateurs (un hébergeur, un invité qui entre le code), puis une partie
  publique trouvée dans la liste.
- Vérifie les crédits (bouton « Crédits ») et la langue anglaise (Options).
- Passe la page en **Public**.
