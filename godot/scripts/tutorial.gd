extends RefCounted
## Tutoriel : quelques pages pour découvrir le jeu, puis une partie d'initiation contre 3 bots faciles, où des
## conseils apparaissent la première fois qu'une situation se présente (échange, sortir un pion, le 7, le Valet…).
## Les textes sont ici en français et en anglais, comme les règles (tock_data.gd).

const HOME := 100

## Pages de présentation : titre, texte (BBCode), cartes montrées en exemple.
const PAGES := {
	"fr": [
		{"title": "Le but du jeu", "cards": [], "text": "Le Tock se joue à [b]4[/b], en [b]2 équipes[/b] : toi et ton [b]partenaire[/b], assis en face de toi, contre les deux autres joueurs.\n\nChacun a [b]4 pions[/b]. Ils partent de son [b]enclos[/b], font le tour du plateau dans le sens des aiguilles d'une montre, puis rentrent dans sa [b]maison[/b] (les 4 trous de sa couleur, vers le centre).\n\nVotre équipe gagne quand vos [b]8 pions[/b] sont rentrés."},
		{"title": "Les cartes", "cards": ["3H", "QS", "4C", "7D"], "text": "À ton tour, tu joues [b]une carte[/b] et tu déplaces un pion. La plupart des cartes font avancer d'autant de cases (la [b]Dame[/b] : 12).\n\nQuelques cartes sont spéciales : le [b]4[/b] fait [b]reculer[/b] de 4, le [b]7[/b] peut se [b]partager[/b] entre plusieurs pions (4 + 3, par exemple), et le [b]Valet[/b] [b]échange[/b] un de tes pions avec un pion adverse.\n\nSi tu peux jouer, tu dois jouer. Sinon, tu défausses."},
		{"title": "Sortir un pion", "cards": ["AH", "KS"], "text": "Tes pions commencent dans l'enclos. Pour en [b]sortir[/b] un, il faut un [b]As[/b] ou un [b]Roi[/b] : le pion se pose sur ta [b]case départ[/b] (la case 18, de ta couleur).\n\nUn pion qui vient de sortir est [b]protégé[/b] 🛡 tant qu'il reste sur sa case départ : personne ne peut le manger ni le dépasser, pas même toi. Fais-le avancer pour libérer le passage."},
		{"title": "Manger", "cards": ["KH"], "text": "Si ton pion finit son déplacement sur la case d'un autre pion, ce pion est [b]mangé[/b] : il retourne dans son enclos. Attention, ça marche aussi avec les pions de ton partenaire !\n\nLe [b]Roi[/b] est encore plus fort : il avance de 13 et [b]mange tous les pions qu'il dépasse[/b]."},
		{"title": "Rentrer à la maison", "cards": ["4S"], "text": "Après un tour complet, ton pion arrive devant sa maison (la case 16, au coin) et y entre, [b]au compte exact[/b].\n\nAstuce : juste après la sortie, un [b]4[/b] fait reculer ton pion tout près de sa maison, et lui évite presque tout le tour.\n\nQuand tes 4 pions sont rentrés, tu continues en jouant [b]ceux de ton partenaire[/b]."},
		{"title": "L'échange", "cards": [], "text": "Au début de chaque donne, chaque joueur [b]donne une carte à son partenaire[/b], sans la montrer. Donne-lui ce qui l'aidera : un As ou un Roi s'il n'a pas de pion sorti, par exemple.\n\nVous ne pouvez pas vous parler de vos cartes : à toi de deviner !\n\nC'est parti pour une partie d'initiation contre 3 bots faciles. Des conseils apparaîtront en cours de route."},
	],
	"en": [
		{"title": "The goal", "cards": [], "text": "Tock is played by [b]4[/b], in [b]2 teams[/b]: you and your [b]partner[/b], sitting opposite you, against the other two players.\n\nEveryone has [b]4 pawns[/b]. They start in their [b]pen[/b], go round the board clockwise, then enter their [b]home[/b] (the 4 holes of their colour, towards the centre).\n\nYour team wins when your [b]8 pawns[/b] are home."},
		{"title": "The cards", "cards": ["3H", "QS", "4C", "7D"], "text": "On your turn, you play [b]one card[/b] and move a pawn. Most cards move that many spaces (the [b]Queen[/b]: 12).\n\nA few cards are special: the [b]4[/b] moves [b]back[/b] 4, the [b]7[/b] can be [b]split[/b] between several pawns (4 + 3, for example), and the [b]Jack[/b] [b]swaps[/b] one of your pawns with an opponent's pawn.\n\nIf you can play, you must. Otherwise, you discard."},
		{"title": "Bringing a pawn out", "cards": ["AH", "KS"], "text": "Your pawns start in the pen. To [b]bring one out[/b], you need an [b]Ace[/b] or a [b]King[/b]: the pawn goes onto your [b]start square[/b] (square 18, in your colour).\n\nA pawn that has just come out is [b]protected[/b] 🛡 while it stays on its start square: nobody can capture it or pass it, not even you. Move it on to clear the way."},
		{"title": "Capturing", "cards": ["KH"], "text": "If your pawn ends its move on another pawn's square, that pawn is [b]captured[/b]: it goes back to its pen. Careful, this also works on your partner's pawns!\n\nThe [b]King[/b] is even stronger: it moves 13 and [b]captures every pawn it passes[/b]."},
		{"title": "Going home", "cards": ["4S"], "text": "After a full lap, your pawn reaches its home (square 16, in the corner) and enters it [b]with the exact count[/b].\n\nTip: right after coming out, a [b]4[/b] moves your pawn back close to its home, and saves it almost the whole lap.\n\nOnce your 4 pawns are home, you go on playing [b]your partner's pawns[/b]."},
		{"title": "The exchange", "cards": [], "text": "At the start of each deal, every player [b]gives one card to their partner[/b], face down. Give them what will help: an Ace or a King if they have no pawn out, for example.\n\nYou may not talk about your cards: you have to guess!\n\nLet's play a starter game against 3 easy bots. Tips will show up along the way."},
	],
}

## Conseils de la partie d'initiation, dans l'ordre où on les vérifie.
const TIPS := {
	"fr": {
		"echange": ["L'échange", "Choisis une carte à donner à ton partenaire (en face). Tu n'as aucun pion sorti ? Garde tes As et tes Rois pour toi, et donne plutôt une carte qui avance."],
		"sortir": ["Sortir un pion", "Tes pions sont tous dans l'enclos. Joue un [b]As[/b] ou un [b]Roi[/b] : clique sur la carte, puis sur le pion qui brille."],
		"bloque": ["Rien à jouer", "Aucune de tes cartes ne peut servir. Tu dois [b]défausser[/b] : clique sur le bouton sous ta main. Sans pion sorti, toute ta main part d'un coup, et tu attends la prochaine donne."],
		"protege": ["Pion protégé", "Ton pion porte un écu 🛡 : sur sa case départ, il est protégé, mais il [b]bloque[/b] aussi le passage, même pour tes autres pions. Fais-le avancer quand tu peux."],
		"jouer": ["Jouer une carte", "Clique sur une carte de ta main : les pions qu'elle peut déplacer brillent. Clique sur un pion, puis sur sa case d'arrivée si plusieurs sont possibles. Reclique sur la carte pour changer d'avis."],
		"manger": ["Tu peux manger !", "Un de tes coups finit sur le pion d'un adversaire (cerclé de rouge) : il retournerait dans son enclos. Vérifie que ce n'est pas un pion de ton partenaire !"],
		"quatre": ["Le 4 recule", "Le 4 fait [b]reculer[/b] de 4 cases. Juste après la sortie, il amène ton pion tout près de sa maison : un tour presque gratuit !"],
		"sept": ["Le 7 se partage", "Tu peux répartir le 7 entre plusieurs pions : choisis un pion et une case d'arrivée, puis continue avec un autre pion jusqu'à avoir fait les 7 pas. « Annuler le 7 » remet tout comme avant."],
		"valet": ["Le Valet échange", "Le Valet échange un de tes pions avec un pion adverse : clique sur ton pion, puis sur le pion adverse (cerclé de bleu). Pratique pour faire un grand bond ou gêner un adversaire."],
		"roi": ["Le Roi mange tout", "Avec le Roi, ton pion avance de 13 et [b]mange tous les pions qu'il dépasse[/b], ceux de ton partenaire compris. Regarde bien qui est sur le chemin !"],
		"maison": ["Rentrer à la maison", "Un de tes pions peut entrer dans sa maison. Il faut le compte exact : la case d'arrivée te le montre. Tu peux aussi choisir de passer devant pour faire un autre tour."],
		"partenaire": ["Tes pions sont rentrés !", "Bravo ! Tes 4 pions sont à la maison : tu joues maintenant [b]ceux de ton partenaire[/b] pour l'aider à finir."],
	},
	"en": {
		"echange": ["The exchange", "Pick a card to give your partner (opposite you). Have no pawn out? Keep your Aces and Kings, and give a card that moves instead."],
		"sortir": ["Bringing a pawn out", "All your pawns are in the pen. Play an [b]Ace[/b] or a [b]King[/b]: click the card, then the glowing pawn."],
		"bloque": ["Nothing to play", "None of your cards can be used. You must [b]discard[/b]: click the button under your hand. With no pawn out, your whole hand goes at once, and you wait for the next deal."],
		"protege": ["Protected pawn", "Your pawn has a shield 🛡: on its start square it is protected, but it also [b]blocks[/b] the way, even for your other pawns. Move it on when you can."],
		"jouer": ["Playing a card", "Click a card in your hand: the pawns it can move glow. Click a pawn, then its landing square if there are several. Click the card again to change your mind."],
		"manger": ["You can capture!", "One of your moves ends on an opponent's pawn (circled in red): it would go back to its pen. Check it isn't one of your partner's pawns!"],
		"quatre": ["The 4 moves back", "The 4 moves [b]back[/b] 4 spaces. Right after coming out, it brings your pawn close to its home: an almost free lap!"],
		"sept": ["Splitting the 7", "You can split the 7 between several pawns: pick a pawn and a landing square, then go on with another pawn until all 7 steps are done. \"Cancel the 7\" puts everything back."],
		"valet": ["The Jack swaps", "The Jack swaps one of your pawns with an opponent's pawn: click your pawn, then the opponent's pawn (circled in blue). Handy for a big jump, or to hold an opponent back."],
		"roi": ["The King captures everything", "With the King, your pawn moves 13 and [b]captures every pawn it passes[/b], your partner's included. Look at who is in the way!"],
		"maison": ["Going home", "One of your pawns can enter its home. It needs the exact count: the landing square shows it. You may also go past to do another lap."],
		"partenaire": ["Your pawns are home!", "Well done! Your 4 pawns are home: you now play [b]your partner's pawns[/b] to help them finish."],
	},
}


static func pages(lang: String) -> Array:
	return PAGES.get(lang, PAGES["fr"])


static func tip(lang: String, id: String) -> Array:
	return TIPS.get(lang, TIPS["fr"]).get(id, ["", ""])


static func _rank(card: String) -> String:
	if card.begins_with("JK"):
		return "JK"
	return card.substr(0, card.length() - 1)


## Prochain conseil à montrer ("" : aucun). `seen` : conseils déjà montrés. `acts` : coups possibles (si c'est mon tour).
static func next_tip(game: Dictionary, me: Dictionary, seat: int, my_turn: bool, acts: Array, seen: Dictionary) -> String:
	if seat < 0 or game.is_empty():
		return ""
	var phase := str(game.get("phase", ""))
	if phase == "exchange" and me.get("exchangeCard") == null and not seen.has("echange"):
		return "echange"
	var pawns: Array = game.get("pawns", [])
	if pawns.size() < 4:
		return ""
	var mine: Array = pawns[seat]
	var all_home := mine.all(func(p): return int(p) >= HOME)
	if all_home and not seen.has("partenaire"):
		return "partenaire"
	var fresh: Array = game.get("fresh", [])
	if fresh.size() > seat and (fresh[seat] as Array).any(func(x): return bool(x)) and not seen.has("protege"):
		return "protege"
	if not my_turn or phase != "play" or acts.is_empty() or game.get("seven") != null:
		return ""
	var discard_only := acts.all(func(a): return str(a.get("type", "")).begins_with("discard") or a.get("type") == "pass")
	if discard_only:
		return "" if seen.has("bloque") else "bloque"
	var on_track := mine.any(func(p): return int(p) >= 0 and int(p) < HOME)
	var hand: Array = me.get("hand", [])
	var ranks := hand.map(func(c): return _rank(str(c)))
	var types := {}
	for a in acts:
		types[str(a.get("type", ""))] = true
	if not on_track and not all_home and types.has("enter") and not seen.has("sortir"):
		return "sortir"
	if not seen.has("jouer"):
		return "jouer"
	for a in acts:
		var caps: Array = a.get("captures", [])
		for c in caps:
			if c is Array and c.size() == 2 and int(c[0]) % 2 != seat % 2 and not seen.has("manger"):
				return "manger"
	for a in acts:
		if a.get("type") == "move" and a.get("to") != null and int(a["to"]) >= HOME and not seen.has("maison"):
			return "maison"
	if "4" in ranks and acts.any(func(a): return _rank(str(a.get("card", ""))) == "4") and not seen.has("quatre"):
		return "quatre"
	if "7" in ranks and acts.any(func(a): return _rank(str(a.get("card", ""))) == "7") and not seen.has("sept"):
		return "sept"
	if "J" in ranks and types.has("swap") and not seen.has("valet"):
		return "valet"
	if "K" in ranks and on_track and acts.any(func(a): return _rank(str(a.get("card", ""))) == "K" and a.get("type") == "move") and not seen.has("roi"):
		return "roi"
	return ""
