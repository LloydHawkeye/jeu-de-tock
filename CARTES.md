# Cartes personnalisées

En attendant tes images, le jeu **dessine lui-même les cartes**, avec leur pouvoir écrit dessus. Dès que tu ajoutes tes images, elles remplacent ces dessins, sans rien changer au code.

## Où déposer les images

| Dossier | Utilisé par |
|---|---|
| **`web/assets/cards/`** | Le serveur les publie : **le client web et le client Godot** les utilisent tous les deux. C'est l'endroit à privilégier. |
| `godot/assets/cards/` | Facultatif : images intégrées à l'export Godot. Elles passent avant celles du serveur. |

Recharge la page web, ou relance le client Godot, pour voir les nouvelles images.

**Autres langues** : les images d'une langue vont dans un sous-dossier, par exemple `web/assets/cards/en/` pour l'anglais (mêmes noms de fichiers). Un joueur qui a choisi cette langue les voit à la place des images françaises, carte par carte.

## Noms de fichiers

Une image par valeur suffit (la couleur ♠♥♦♣ n'a aucun effet en jeu) :

```
A.png  2.png  3.png  4.png  5.png  6.png  7.png  8.png  9.png  10.png  J.png  Q.png  K.png
```

- Les noms français sont aussi acceptés : `AS.png`, `VALET.png`, `DAME.png`, `ROI.png`.
- Variante avec jokers : `JK.png` (ou `JOKER.png`) pour les deux jokers, ou une image par joker : `JKR.png` (rouge) et `JKB.png` (noir).
- **Facultatif** : une image pour une carte précise, en ajoutant la couleur : `S` = pique, `H` = cœur, `D` = carreau, `C` = trèfle. Exemple : `7H.png` (7 de cœur) est utilisé avant `7.png`.
- Formats acceptés : **PNG**, JPG, WebP (ou SVG).
- **Règle classique** (par défaut : le Roi mange tout) : les images habituelles du 7 (« MANGEUR ») et du Roi sont celles de la variante « le 7 mange tout ». Avec la règle classique, le jeu cherche `7H-classique.webp` (ou `7-classique.webp` pour les 4 couleurs) et `KH-mangeur.webp` (ou `K-mangeur.webp`), dans `web/assets/cards/` et dans `en/`. Sans ces images, il dessine lui-même ces deux cartes avec le bon texte.

## Format conseillé

- Rapport **5 × 7** (largeur × hauteur), par exemple **500 × 700 px** ou 750 × 1050 px.
- L'image remplace **toute la face** de la carte : elle doit donc contenir l'indice de la carte et son pouvoir.
- Dans la main, sur téléphone, une carte peut ne faire que 64 px de large. Prévois un **gros symbole lisible** (par ex. « +13 », « −4 », des flèches d'échange) en plus du texte, et garde l'indice dans le coin en haut à gauche.
- Laisse une petite marge sur les bords : les coins sont arrondis à l'affichage.

## Texte à écrire sur chaque carte

| Fichier | Carte | Pouvoir à écrire | Symbole suggéré |
|---|---|---|---|
| `A.png` | As | **Sortir un pion** ou avancer de 1 | +1 · SORTIR |
| `2.png` | 2 | Avancer de 2 | +2 |
| `3.png` | 3 | Avancer de 3 | +3 |
| `4.png` | 4 | **Reculer** de 4 | −4 |
| `5.png` | 5 | Avancer de 5 | +5 |
| `6.png` | 6 | Avancer de 6 | +6 |
| `7.png` | 7 | Avancer de 7, **divisible entre tes pions** — **mange tous les pions sur son passage** | +7 · MANGE TOUT |
| `8.png` | 8 | Avancer de 8 | +8 |
| `9.png` | 9 | Avancer de 9 | +9 |
| `10.png` | 10 | Avancer de 10 | +10 |
| `J.png` | Valet | **Échanger** un de tes pions avec un autre pion | ⇄ · ÉCHANGE |
| `Q.png` | Dame | Avancer de 12 | +12 |
| `K.png` | Roi | **Sortir un pion** ou avancer de 13 | +13 · SORTIR |
| `JK.png` | Joker (option) | **Sortir un pion** ou avancer de 18, puis **piocher une carte et rejouer** (tout de suite ou plus tard) | +18 · PIOCHE + REJOUE |

> Ce tableau est celui de la variante « le 7 mange tout » : le **Roi ne mange pas** sur son passage, c'est le **7** qui mange tout. Pour la **règle classique** (par défaut), il faut aussi, par couleur (`S`, `H`, `D`, `C`) : `7S-classique.webp`… (le 7 sans « mange tout » : avancer de 7, divisible entre tes pions · +7) et `KS-mangeur.webp`… (le Roi qui mange tout : sortir un pion ou avancer de 13, mange tous les pions sur son passage · +13 · SORTIR · MANGE TOUT).
