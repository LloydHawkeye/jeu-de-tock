extends RefCounted
## Tutoriel : des leçons jouées pas à pas (positions préparées, un coup à faire, puis l'explication). À la fin, on peut
## lancer une partie normale contre 3 bots faciles.
## Les textes sont ici en français et en anglais, comme les règles (tock_data.gd).

const HOME := 100

## Leçons du tutoriel joué : une position préparée (pions, main), le coup à faire (seul permis), puis l'explication.
## Toi : place 0 (rouge, départ en case 0 de la piste) ; Gaston (1, bleu) et Réjean (3, vert) : adversaires ;
## Ginette (2, jaune) : partenaire. Positions : 0 à 71 sur la piste, BASE (-1) dans l'enclos, HOME + k dans la maison.
## allow : "card" (cette carte), "type" (ce genre de coup), "home" (arrivée dans la maison), "split" (le 7 partagé :
## pas les 7 pas d'un coup sur un seul pion). exchange : échange de cartes.
const LESSONS := [
	{"id": "sortir", "pawns": {}, "hand": ["AH", "3C", "9S", "QD"], "allow": {"card": "AH"}},
	{"id": "avancer", "pawns": {0: [0, -1, -1, -1]}, "fresh": {0: [true, false, false, false]}, "hand": ["8C", "3D", "QS"], "allow": {"card": "8C"}},
	{"id": "bloque", "pawns": {0: [12, -1, -1, -1], 1: [18, -1, -1, -1]}, "fresh": {1: [true, false, false, false]}, "hand": ["9S", "2D"], "allow": {"card": "2D"}},
	{"id": "manger", "pawns": {0: [10, -1, -1, -1], 1: [15, -1, -1, -1]}, "hand": ["5D", "QH"], "allow": {"card": "5D"}},
	{"id": "roi", "pawns": {0: [20, -1, -1, -1], 1: [25, -1, -1, -1], 3: [28, -1, -1, -1]}, "hand": ["KS", "6C"], "allow": {"card": "KS", "type": "move"}},
	{"id": "sept", "pawns": {0: [20, 40, -1, -1]}, "hand": ["7C", "QH"], "allow": {"card": "7C", "split": true}},
	{"id": "valet", "pawns": {0: [5, -1, -1, -1], 3: [50, -1, -1, -1]}, "hand": ["JC", "2H"], "allow": {"type": "swap"}},
	{"id": "quatre", "pawns": {0: [2, -1, -1, -1]}, "hand": ["4S", "9D"], "allow": {"card": "4S"}},
	{"id": "maison", "pawns": {0: [68, -1, -1, -1]}, "hand": ["3H", "10C"], "allow": {"card": "3H", "home": true}},
	{"id": "defausse", "pawns": {}, "hand": ["3C", "6H", "9D"], "allow": {}},
	{"id": "echange", "exchange": true, "hand": ["AH", "4C", "7S", "QD", "9H"], "allow": {}},
]

const LESSON_TEXTS := {
	"fr": {
		"sortir": ["Sortir un pion", "Tes 4 pions rouges attendent dans ton [b]enclos[/b], en bas à gauche. Pour en sortir un, il faut un [b]As[/b] ou un [b]Roi[/b].\n\nClique sur l'[b]As[/b] dans ta main, puis sur un de tes pions qui brillent.", "Ton pion est sur ta [b]case départ[/b] (la case 18, rouge). L'écu 🛡 montre qu'il est [b]protégé[/b] : tant qu'il n'a pas bougé, personne ne peut le manger ni passer par-dessus."],
		"avancer": ["Avancer", "La plupart des cartes font avancer un pion d'autant de cases, dans le sens des aiguilles d'une montre.\n\nJoue le [b]8[/b] : clique sur la carte, puis sur ton pion.", "Ton pion a avancé de 8 cases. Il a quitté sa case départ : il n'est plus protégé."],
		"bloque": ["Un pion qui bloque", "Le pion bleu de Gaston vient de sortir : il est [b]protégé[/b] 🛡 sur sa case départ, et [b]personne ne peut le dépasser[/b]. Ton 9 passerait par-dessus : il n'est pas jouable.\n\nJoue ton [b]2[/b].", "Tu t'es arrêté juste derrière lui. Quand Gaston fera avancer son pion, le passage sera libre."],
		"manger": ["Manger un pion", "Si ton pion finit son déplacement [b]sur la case d'un autre pion[/b], il le [b]mange[/b] : ce pion retourne dans son enclos.\n\nLe pion de Gaston est 5 cases devant toi. Joue le [b]5[/b].", "Le pion bleu est retourné dans l'enclos de Gaston : il devra le ressortir. Attention, ça marche aussi avec les pions de ta partenaire Ginette !"],
		"roi": ["Le Roi mange tout", "Le [b]Roi[/b] fait avancer de 13 cases et [b]mange tous les pions qu'il dépasse[/b], même ceux de ton équipe.\n\nDeux adversaires sont devant toi. Joue le [b]Roi[/b] avec ton pion.", "Les deux pions adverses sont retournés dans leur enclos d'un seul coup ! Regarde toujours qui est sur le chemin du Roi."],
		"sept": ["Le 7 se partage", "Le [b]7[/b] peut se [b]partager[/b] entre plusieurs pions : par exemple 4 pour l'un et 3 pour l'autre.\n\nPartage-le entre tes deux pions : clique sur le 7, sur un pion, puis sur une case à moins de 7 pas. Fais ensuite le reste avec ton autre pion.", "Le 7 est partagé entre tes deux pions. Tant qu'il n'est pas fini, « Annuler le 7 » remet tout comme avant."],
		"valet": ["Le Valet échange", "Le [b]Valet[/b] échange un de tes pions avec un [b]pion adverse[/b] (jamais celui de ta partenaire).\n\nLe pion vert de Réjean est bien plus avancé que le tien. Clique sur le Valet, sur ton pion, puis sur le pion vert (cerclé de bleu).", "Les deux pions ont changé de place : ton pion a fait un grand bond, et celui de Réjean recule."],
		"quatre": ["Le 4 recule", "Le [b]4[/b] fait [b]reculer[/b] de 4 cases. Ta maison est juste avant ta case départ : en reculant d'ici, ton pion arrive tout près d'elle.\n\nJoue le [b]4[/b].", "Ton pion est maintenant devant sa maison : il a évité presque tout le tour du plateau !"],
		"maison": ["Rentrer à la maison", "Ta [b]maison[/b], ce sont les 4 trous rouges qui partent du coin (la case 16) vers le centre. Un pion y entre [b]au compte exact[/b].\n\nJoue le [b]3[/b], puis clique sur la case de la maison.", "Ton pion est rentré ! Quand tes 4 pions sont à la maison, tu continues en jouant [b]ceux de ta partenaire[/b]. Votre équipe gagne quand vos 8 pions sont rentrés."],
		"defausse": ["Rien à jouer", "Tous tes pions sont dans l'enclos, et tu n'as ni As ni Roi : aucune carte ne peut servir.\n\nTu dois [b]défausser[/b] : clique sur le bouton sous ta main.", "Sans pion sorti, toute ta main part d'un coup, et tu attends la prochaine donne. Avec un pion sur la piste, tu ne défausses qu'une carte par tour."],
		"echange": ["L'échange", "Au début de chaque donne, chacun [b]donne une carte à son partenaire[/b], sans la montrer. Vous ne pouvez pas vous parler de vos cartes !\n\nChoisis une carte de ta main pour Ginette, puis clique sur « Donner ».", "Ginette t'a donné un [b]Roi[/b] : il porte l'étiquette « reçue ». Pense à aider ta partenaire : un As ou un Roi si elle n'a pas de pion sorti, par exemple."],
		"fin": ["Bravo !", "Tu connais l'essentiel du Tock. Lance une partie contre des bots faciles pour t'entraîner, ou retourne à l'accueil.", ""],
	},
	"en": {
		"sortir": ["Bringing a pawn out", "Your 4 red pawns wait in your [b]pen[/b], bottom left. To bring one out, you need an [b]Ace[/b] or a [b]King[/b].\n\nClick the [b]Ace[/b] in your hand, then one of your glowing pawns.", "Your pawn is on your [b]start square[/b] (square 18, red). The shield 🛡 shows it is [b]protected[/b]: until it moves, nobody can capture it or pass it."],
		"avancer": ["Moving", "Most cards move a pawn that many spaces, clockwise.\n\nPlay the [b]8[/b]: click the card, then your pawn.", "Your pawn moved 8 spaces. It left its start square: it is no longer protected."],
		"bloque": ["A blocking pawn", "Gaston's blue pawn has just come out: it is [b]protected[/b] 🛡 on its start square, and [b]nobody can pass it[/b]. Your 9 would jump over it: it can't be played.\n\nPlay your [b]2[/b].", "You stopped right behind it. Once Gaston moves his pawn on, the way will be clear."],
		"manger": ["Capturing", "If your pawn ends its move [b]on another pawn's square[/b], it [b]captures[/b] it: that pawn goes back to its pen.\n\nGaston's pawn is 5 spaces ahead of you. Play the [b]5[/b].", "The blue pawn went back to Gaston's pen: he'll have to bring it out again. Careful, this also works on your partner Ginette's pawns!"],
		"roi": ["The King captures everything", "The [b]King[/b] moves 13 spaces and [b]captures every pawn it passes[/b], even your team's.\n\nTwo opponents are ahead of you. Play the [b]King[/b] with your pawn.", "Both opposing pawns went back to their pens in one move! Always check who is in the King's way."],
		"sept": ["Splitting the 7", "The [b]7[/b] can be [b]split[/b] between several pawns: for example 4 for one and 3 for the other.\n\nSplit it between your two pawns: click the 7, a pawn, then a square less than 7 steps away. Then do the rest with your other pawn.", "The 7 is split between your two pawns. Until it's finished, \"Cancel the 7\" puts everything back."],
		"valet": ["The Jack swaps", "The [b]Jack[/b] swaps one of your pawns with an [b]opponent's pawn[/b] (never your partner's).\n\nRéjean's green pawn is much further ahead than yours. Click the Jack, your pawn, then the green pawn (circled in blue).", "The two pawns changed places: your pawn made a big jump, and Réjean's went back."],
		"quatre": ["The 4 moves back", "The [b]4[/b] moves [b]back[/b] 4 spaces. Your home is just before your start square: moving back from here brings your pawn right next to it.\n\nPlay the [b]4[/b].", "Your pawn is now in front of its home: it skipped almost the whole lap!"],
		"maison": ["Going home", "Your [b]home[/b] is the 4 red holes going from the corner (square 16) towards the centre. A pawn enters it [b]with the exact count[/b].\n\nPlay the [b]3[/b], then click the home square.", "Your pawn is home! Once your 4 pawns are home, you go on playing [b]your partner's pawns[/b]. Your team wins when your 8 pawns are home."],
		"defausse": ["Nothing to play", "All your pawns are in the pen and you have no Ace or King: no card can be used.\n\nYou must [b]discard[/b]: click the button under your hand.", "With no pawn out, your whole hand goes at once, and you wait for the next deal. With a pawn on the track, you only discard one card per turn."],
		"echange": ["The exchange", "At the start of each deal, everyone [b]gives one card to their partner[/b], face down. You may not talk about your cards!\n\nPick a card from your hand for Ginette, then click \"Give\".", "Ginette gave you a [b]King[/b]: it has the \"received\" tag. Remember to help your partner: an Ace or a King if she has no pawn out, for example."],
		"fin": ["Well done!", "You know the essentials of Tock. Start a game against easy bots to practise, or go back to the home screen.", ""],
	},
}


static func lesson_text(lang: String, id: String) -> Array:
	return LESSON_TEXTS.get(lang, LESSON_TEXTS["fr"]).get(id, ["", "", ""])


## Partie du moteur pour la leçon `k` : ta main, celle des bots (quelques cartes, pour que la donne ne finisse pas),
## les pions placés. C'est à toi de jouer (le donneur est Réjean, à ta droite).
static func lesson_state(E, k: int, version: int) -> Dictionary:
	var l: Dictionary = LESSONS[k]
	var st: Dictionary = E.create_game({}, 7, 3)
	var pawns := []
	var fresh := []
	for s in 4:
		pawns.append((l.get("pawns", {}) as Dictionary).get(s, [-1, -1, -1, -1]).duplicate())
		fresh.append((l.get("fresh", {}) as Dictionary).get(s, [false, false, false, false]).duplicate())
	st["board"]["pawns"] = pawns
	st["board"]["fresh"] = fresh
	st["hands"] = [l["hand"].duplicate(), ["2C", "5H", "8D", "10S", "6C"], ["KS", "3D", "4H", "9C", "QC"], ["2S", "6D", "10H", "3S", "8H"]]
	st["dealNo"] = 1
	st["cardsThisDeal"] = l["hand"].size()
	st["log"] = []
	st["events"] = []
	st["lastPlay"] = null
	st["seven"] = null
	st["exchange"] = [null, null, null, null]
	st["received"] = [null, null, null, null]
	st["version"] = version
	if l.get("exchange", false):
		st["phase"] = "exchange"
		st["turn"] = null
		st["cardsThisDeal"] = 5
	else:
		st["phase"] = "play"
		st["turn"] = 0
	return st


## Le coup `a` est-il celui que la leçon `k` demande ?
static func allowed(k: int, a: Dictionary) -> bool:
	var al: Dictionary = LESSONS[k]["allow"]
	if al.has("card") and str(a.get("card", "")) != al["card"]:
		return false
	if al.has("type") and str(a.get("type", "")) != al["type"]:
		return false
	if al.get("split", false) and str(a.get("type", "")) == "seven" and int(a.get("steps", 0)) >= 7:
		return false
	if al.get("home", false) and not (a.get("to") != null and int(a["to"]) >= HOME):
		return false
	return true
