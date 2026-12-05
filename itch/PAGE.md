# Page itch.io : textes et réglages

Tout ce qu'il faut remplir sur itch.io (**Dashboard > Create new project**), dans l'ordre du formulaire.
Les textes sont prêts à copier ; le français et l'anglais vont ensemble dans la description, l'anglais d'abord
(itch.io est surtout anglophone).

## Réglages du projet

| Champ | Valeur |
|---|---|
| Title | `Tock! — Card-Driven Ludo` |
| Project URL | `https://<ton-pseudo>.itch.io/tock` |
| Short description or tagline | voir plus bas |
| Classification | **Games** |
| Kind of project | **Downloadable** |
| Release status | **Released** (ou **In development** si tu préfères l'annoncer comme en cours) |
| Pricing | **No payments** : gratuit, sans don. Pas de paiement, donc rien à configurer côté impôts ni versements. |
| Uploads | le zip `build/Tock-<version>-windows.zip`, envoyé à la main (voir [PUBLIER.md](PUBLIER.md)) ; coche **Windows** |
| Genre | **Card Game** |
| Tags | `board-game`, `card-game`, `multiplayer`, `online`, `tabletop`, `ludo`, `team-based`, `french`, `free` |
| AI generation disclosure | **Yes**, puis coche **Graphics** (illustrations des cartes faites avec Gemini) et **Code** (programmé avec Claude). itch.io demande de le déclarer. |
| App store links | rien |
| Custom noun | rien |
| Community | **Comments** (pour les retours des joueurs), ou **Disabled** |
| Visibility & access | **Draft** pour préparer la page, puis **Public** quand tout est prêt |

Captures d'écran : 3 à 5 (accueil avec la liste des parties, salon, partie en cours, règles). Image de
couverture : 630 × 500 (ou plus grand, même rapport), par exemple un plan du plateau avec quelques cartes.

## Short description or tagline (120 caractères au plus)

> The Canadian race game played with cards: team up, race your pawns home and capture everyone in your way.

## Description

Le texte est dans [description.html](description.html) : sur itch.io, passe l'éditeur en mode HTML (bouton `<>`) et colle
tout le fichier. La version française, les crédits et la confidentialité sont repliés.

## Installation instructions (champ « Install instructions », facultatif)

```text
Download the zip, unzip it anywhere, and run Tock.exe. Keep the .dll files next to Tock.exe: they are needed for online play.
Windows may show "Windows protected your PC" the first time (the game isn't signed): click "More info", then "Run anyway".
With the itch.io app, just click Install, then Launch.

Télécharge le zip, décompresse-le où tu veux et lance Tock.exe. Garde les fichiers .dll à côté de Tock.exe : ils servent au jeu en ligne.
Windows peut afficher « Windows a protégé votre ordinateur » la première fois (le jeu n'est pas signé) : clique sur « Informations complémentaires », puis « Exécuter quand même ».
Avec l'application itch.io : Installer, puis Lancer.
```

## Thème de la page (« Edit theme »)

| Champ | Valeur |
|---|---|
| BG | `#123326` |
| BG 2 | `#0B1C15` |
| Text | `#EEF5EF` |
| Link | `#F2C14E` |
| Headers (More options) | `#FFE08A` |
| Buttons (More options) | `#F2C14E` |
| Font / Size | Lato / Large |
| Screenshots | Sidebar |
| Banner | `build/page-itch/banniere-960x300.png` |
| Background | `build/page-itch/fond-motif.png`, répété |
