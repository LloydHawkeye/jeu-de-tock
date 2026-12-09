# Règles du Tock

Ces règles sont celles appliquées par le jeu (`godot/scripts/host/engine.gd`, testé par `godot/tests/rules_check.gd`). Les règles du Tock varient d'une famille et d'un fabricant à l'autre. Les choix faits ici sont signalés par 🔧, et plusieurs sont réglables par l'hôte de la partie. Par défaut, c'est la **règle classique** : le **Roi** mange tous les pions sur son passage. 🔧 Variante de la table : c'est le **7** qui mange tout.

## Matériel et équipes

- **4 joueurs en 2 équipes**, partenaires face à face : **Rouge & Jaune** contre **Bleu & Vert**.
- Chaque joueur a **4 pions**, qui partent de son **enclos** (la rangée de trous le long du bord, avec la flèche).
- **Jeu de 52 cartes** sans jokers. 🔧 Option de la table : **2 jokers** en plus (voir « Les jokers » plus bas).
- Le plateau a la forme d'une étoile : **72 cases** sur la piste, numérotées de 1 à 18 pour chaque joueur.
  - **Case 18** (colorée) : la **case départ** du joueur.
  - **Case 16** (la pointe, dans le coin) : le **pieu**, d'où part la **maison** de 4 trous, en diagonale vers le centre.
  - Les pions tournent dans le sens des aiguilles d'une montre et font tout le tour avant de rentrer.

## But

Être la première équipe à rentrer ses **8 pions** dans les maisons : les 4 du joueur et les 4 de son partenaire.

## Distribution et échange

- Les donnes suivent le cycle classique **5 cartes, puis 4, puis 4**, qui épuise exactement le paquet de 52 ; on le rebat alors. Le **même donneur** distribue tout le paquet : c'est quand on le rebat que le joueur à sa gauche devient donneur (avec les jokers, les 2 cartes non distribuées sont rebattues avec les autres).
  🔧 Option de la table « toujours 5 » : chaque donne fait **5 cartes** ; la dernière donne du paquet n'en fait que **3** (les 12 cartes restantes).
- Au début de chaque donne, chaque joueur **donne une carte face cachée à son partenaire**.
- Le joueur à gauche du donneur commence ; on joue dans le sens des aiguilles d'une montre.

## Le tour

- On joue **une carte** et on applique son pouvoir.
- Si au moins une carte est jouable, **on doit jouer**.
- Si aucune carte n'est jouable, on **défausse une carte** de son choix. Mais un joueur qui n'a **aucun pion en jeu** (aucun pion sur la piste, et personne pour lui en sortir un) ne pourrait plus jouer de la donne : il défausse alors **toute sa main** d'un coup. Un joueur seulement gêné un moment par un pion ne défausse toujours qu'une carte. En fin de partie, quand les deux partenaires jouent les mêmes pions (l'un a déjà tout rentré) et qu'aucun n'est sur la piste, il défausse toute sa main seulement si son partenaire n'a pas non plus de quoi en sortir un (ni As, ni Roi, ni joker) ; sinon une carte.
  🔧 Option de la table « une carte » : même sans pion en jeu, on défausse une seule carte par tour.
- Quand plus personne n'a de cartes, on passe à la donne suivante.

## Les cartes (ce qui est écrit dessus)

| Carte | Pouvoir |
|---|---|
| **As** | Sortir un pion de l'enclos **ou** avancer de 1 |
| **2, 3, 5, 6, 8, 9, 10** | Avancer d'autant de cases |
| **4** | **Reculer** de 4 cases |
| **7** | Avancer de 7, **divisible entre plusieurs pions différents** (4 + 3, 3 + 2 + 1 + 1…). 🔧 Variante de la table : le 7 **mange tous les pions sur son passage** |
| **Valet** | Échanger un de ses pions avec un pion adverse (🔧 option : **ou avancer de 11**) |
| **Dame** | Avancer de 12 |
| **Roi** | Sortir un pion de l'enclos **ou** avancer de 13, en **mangeant tous les pions sur son passage** (règle classique ; 🔧 avec la variante du 7, il ne mange qu'à l'arrivée) |

### Le 7

- Les 7 pas peuvent être répartis entre plusieurs pions **différents**, chacun utilisé une seule fois (les règles publiées parlent de « pions différents »). Les morceaux se jouent dans l'ordre choisi. Un même pion ne reçoit donc pas deux morceaux : sinon, en s'arrêtant sur chaque pion de son chemin, n'importe quel 7 mangerait tout ce qu'il croise.
- Le 7 **doit être joué en entier**. S'il est impossible de faire les 7 pas, la carte n'est pas jouable.
- Avec la règle classique (par défaut), chaque pion qui avance avec le 7 saute les autres pions et ne mange que sur sa case d'arrivée, comme avec les autres cartes.
- 🔧 Variante de la table « le 7 mange tout » : chaque pion qui avance avec le 7 **mange tous les pions des cases qu'il traverse et de sa case d'arrivée**, y compris ceux de son équipe. 🔧 Option de la table : il ne mange que les adversaires qu'il croise, et son arrivée suit alors la règle normale.
- Un pion protégé (voir plus bas) arrête le 7 : on ne peut pas le franchir.
- Si le joueur rentre son dernier pion avec une partie du 7, **le reste se joue avec les pions de son partenaire**.
- À l'écran, on joue le 7 étape par étape : on choisit un pion, puis sa case d'arrivée. Seules les étapes qui permettent de finir le 7 sont proposées, et le bouton « Annuler le 7 » remet tout comme avant tant que le 7 n'est pas terminé.

### Le Roi

Règle classique (par défaut) : le **Roi** mange tous les pions qu'il dépasse et celui de sa case d'arrivée, y compris ceux de son équipe (🔧 sauf si la table décide de les épargner). Sortir un pion avec le Roi reste un mouvement normal.

🔧 Variante de la table « le 7 mange tout » : le Roi sort un pion ou avance de 13 comme un déplacement normal. Il saute les autres pions et **ne mange que sur sa case d'arrivée**.

### Les jokers (option de la table) 🔧

- Le paquet compte **54 cartes** : les 52 habituelles et 2 jokers. Les donnes distribuent toujours 52 cartes par paquet (5, 4, 4 ou 5, 5, 3). Les 2 cartes qui restent dans le paquet servent aux pioches des jokers, donc un joker a toujours une carte à piocher.
- Un joker permet de **sortir un pion** ou d'**avancer de 18 cases**, comme un déplacement normal : il saute les pions, mange sur sa case d'arrivée, peut entrer dans la maison au compte exact.
- Dans les deux cas, le joueur **pioche ensuite une carte** du paquet en cours. Il peut alors **rejouer tout de suite**, avec n'importe quelle carte de sa main, ou **garder ses cartes pour plus tard** (bouton « Rejouer plus tard »). Rejouer n'est jamais obligatoire, et on ne défausse rien à ce moment-là.
- Un joueur qui garde sa carte en a une de plus que les autres. En fin de donne, quand les autres n'ont plus de cartes, il continue à jouer seul jusqu'à avoir tout joué.
- Un joker se donne au partenaire comme n'importe quelle carte. Défaussé faute de coup possible, il ne fait pas piocher.

## Déplacements

- On **saute librement** par-dessus les pions, sauf les pions protégés.
- **Manger** : un pion qui termine son déplacement sur une case occupée renvoie l'occupant dans son enclos, **même s'il s'agit du partenaire**. 🔧 On peut aussi s'arrêter sur son propre pion, qui retourne alors dans son enclos : le jeu demande de confirmer ce coup (une stratégie possible, par exemple pour débloquer un autre pion).
- **Sortir un pion** (As ou Roi) : le pion va sur sa case départ. Un pion d'une autre couleur qui s'y trouve est mangé. Impossible si un de ses propres pions occupe déjà la case départ.
- **Pion protégé** 🛡 : un pion qui vient de sortir et qui est encore sur sa case départ ne peut être ni mangé, ni dépassé, ni visé par le Valet d'un autre joueur. Il **bloque tout le monde**, même son propriétaire. Son propriétaire peut, lui, le faire partir avec un Valet (voir plus bas). La protection disparaît dès qu'il bouge, même s'il revient plus tard sur cette case.
- **Le 4** recule sur la piste. On n'entre jamais dans la maison à reculons, et un pion dans la maison ne recule pas.
- **Le Valet** échange un de ses pions avec un pion adverse (jamais avec un pion de son partenaire). Les deux pions doivent être sur la piste. Le pion visé ne doit pas être protégé ; le sien peut l'être : un pion qui vient de sortir peut partir par un échange (il perd alors sa protection, et le pion échangé arrive sur sa case départ sans protection). Les règles publiées le permettent (Wikipédia n'exclut que le pion adverse qui vient de sortir ; La Maison du Billard ne protège ce pion que des adversaires), sauf Tock et Deux de Pique, qui l'interdit. 🔧 Option de la table : il peut aussi échanger deux de ses propres pions. Rien ne bouge (deux pions de la même couleur sont identiques) : ça revient à passer son tour en jouant un Valet.
- 🔧 **Option de la table « le Valet avance de 11 »** (désactivée par défaut) : au lieu d'échanger, le Valet peut aussi faire avancer un de ses pions de 11 cases, comme une carte ordinaire (il ne passe pas un pion protégé, mange à l'arrivée, peut entrer dans la maison).
- 🔧 **Option de la table « le 5 »** (par défaut : il avance un de ses pions) : le 5 peut faire avancer de 5 **n'importe quel pion** du plateau (le sien, celui du partenaire ou d'un adversaire), ou **seulement un pion des autres joueurs** (partenaire et adversaires ; une fois ses 4 pions rentrés, seulement les adversaires). Le pion avancé mange à l'arrivée, peut entrer dans sa maison ou passer devant ; un pion protégé sur sa case départ peut être poussé (il perd sa protection et libère ceux qu'il bloquait). Un 5 en main n'est jamais « injouable pour toute la donne » : on ne défausse pas toute sa main tant qu'on garde un 5. Variante décrite par Board Game Arena (Toc).

## La maison

- On entre dans sa maison depuis son **pieu** (case 16), donc **2 cases avant sa case départ**.
- Il faut le **compte exact**. Si le déplacement dépasse le fond de la maison, ou s'il faudrait sauter un pion déjà rentré, le pion continue sur la piste et **refait un tour**.
- Entrer n'est **pas obligatoire** : avec le compte exact, on peut aussi choisir de **passer devant sa maison** et de continuer sur la piste (par exemple pour manger un pion un peu plus loin). Ça vaut aussi pour chaque pion d'un 7 réparti.
- Dans la maison, on peut encore avancer, au compte exact et sans sauter de pion.
- **Astuce classique** : sortir un pion puis **reculer de 4**. Il se retrouve à 2 cases de son pieu, donc tout près de sa maison.

## Jouer pour son partenaire

Quand ses 4 pions sont rentrés, un joueur continue à jouer ses cartes, mais **avec les pions de son partenaire** : il les sort, les avance, les échange avec des pions adverses…

## Fin de partie

La partie s'arrête dès qu'une équipe a ses 8 pions dans ses maisons. Le 7 se joue toujours en entier : on ne peut pas rentrer le dernier pion de l'équipe avec une partie du 7 et laisser le reste. L'hôte peut alors relancer une partie.

---

### Sources et choix

Les règles de base (cartes, échange entre partenaires, protection de la case départ, compte exact pour rentrer, partenaire qu'on peut manger) suivent les règles courantes du Tock / Toc. Les donnes font 5-4-4 cartes, comme dans les règles classiques ; l'option « toujours 5 » distribue 5 cartes à chaque donne. La géométrie (pieu en case 16, départ en case 18) suit les plateaux classiques. La règle classique, où c'est le Roi qui « prend le ou les pions dépassés, y compris les siens », est la règle par défaut ; le 7 qui mange tout, à la place du Roi, est une variante de la table. Le 7 se divise entre « pions différents », comme dans les règles publiées. Aucune règle publiée trouvée n'interdit ni n'autorise en toutes lettres d'échanger deux de ses propres pions avec le Valet : c'est une option de la table (non par défaut).
