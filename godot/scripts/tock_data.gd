## Données partagées du client : constantes du plateau, couleurs et pouvoirs des cartes.
## Doit correspondre à scripts/host/engine.gd (l'hôte reste l'arbitre des règles).
extends RefCounted

const L = preload("res://scripts/i18n.gd")

const SEATS := 4
const PAWNS := 4
const SEG := 18
const TRACK := 72
const HOME_SIZE := 4
const PIEU_REL := 70 # entrée de la maison : 2 cases avant la case départ
const BASE := -1
const HOME := 100

const SEAT_NAMES := ["Rouge", "Bleu", "Jaune", "Vert"]
const TEAM_NAMES := ["Rouge & Jaune", "Bleu & Vert"]
const NORMAL_MAIN := [Color("#e5484d"), Color("#3b82f6"), Color("#f5c211"), Color("#22b067")]
const NORMAL_LIGHT := [Color("#ff9a9c"), Color("#9cc3ff"), Color("#ffe58a"), Color("#86e8b4")]
const NORMAL_DARK := [Color("#7f1a1f"), Color("#1b3a86"), Color("#7c5f00"), Color("#0c5530")]
## Mode daltonien : couleurs de la palette d'Okabe et Ito (vermillon, bleu, jaune, vert bleuté), séparées aussi par leur
## clarté, et un symbole par couleur sur les pions et partout où la couleur désigne un joueur.
const CB_MAIN := [Color("#e0601a"), Color("#0a72c0"), Color("#f2e143"), Color("#12a37a")]
const CB_LIGHT := [Color("#ffb07a"), Color("#8fc4f0"), Color("#fff3a0"), Color("#7fe0c2")]
const CB_DARK := [Color("#7a3000"), Color("#033b66"), Color("#7d7200"), Color("#04523c")]
## Symboles : Rouge ▲, Bleu ■, Jaune ●, Vert ◆.
const SEAT_SYMBOLS := ["▲", "■", "●", "◆"]
static var colorblind := false
static var SEAT_MAIN: Array = NORMAL_MAIN
static var SEAT_LIGHT: Array = NORMAL_LIGHT
static var SEAT_DARK: Array = NORMAL_DARK


static func set_colorblind(on: bool) -> void:
	colorblind = on
	SEAT_MAIN = CB_MAIN if on else NORMAL_MAIN
	SEAT_LIGHT = CB_LIGHT if on else NORMAL_LIGHT
	SEAT_DARK = CB_DARK if on else NORMAL_DARK


## Marque d'un joueur dans les textes : un rond, ou son symbole en mode daltonien.
static func seat_mark(s: int) -> String:
	return SEAT_SYMBOLS[s] if colorblind else "●"

const GOLD := Color("#f3c44f")
const GOLD_LIGHT := Color("#ffdf8a")
const TEXT := Color("#eef5ef")
const MUTED := Color("#a4bdb0")
const DANGER := Color("#ff6b6b")

const RANK_NAME := {"A": "As", "J": "Valet", "Q": "Dame", "K": "Roi", "JK": "Joker"}
const RANK_CORNER := {"A": "A", "J": "V", "Q": "D", "K": "R", "JK": ""} # joker : une étoile dessinée

## Pouvoir écrit sur chaque carte (même texte que CARTES.md).
const CARD_POWERS := {
	"A": {"big": "+1", "pill": "SORTIR", "text": "Sortir un pion", "small": "ou avancer de 1"},
	"2": {"big": "+2", "text": "Avancer de 2"},
	"3": {"big": "+3", "text": "Avancer de 3"},
	"4": {"big": "-4", "text": "Reculer de 4"},
	"5": {"big": "+5", "text": "Avancer de 5"},
	"6": {"big": "+6", "text": "Avancer de 6"},
	"7": {"big": "+7", "ribbon": "MANGE TOUT", "text": "Avancer de 7", "small": "divisible entre tes pions"},
	"8": {"big": "+8", "text": "Avancer de 8"},
	"9": {"big": "+9", "text": "Avancer de 9"},
	"10": {"big": "+10", "text": "Avancer de 10"},
	"J": {"icon": "swap", "pill": "ÉCHANGE", "text": "Échanger", "small": "un de tes pions avec un autre pion"},
	"Q": {"big": "+12", "text": "Avancer de 12"},
	"K": {"big": "+13", "pill": "SORTIR", "text": "Sortir un pion", "small": "ou avancer de 13"},
	# Variante de table : 2 jokers, JKR (rouge) et JKB (noir).
	"JK": {"big": "+18", "ribbon": "PIOCHE + REJOUE", "text": "Sortir un pion", "small": "ou avancer de 18", "note": "puis pioche une carte et rejoue"},
}

## Règle classique (option de la table eater "K") : c'est le Roi qui mange tout sur son passage, pas le 7.
const KING_EATS_POWERS := {
	"7": {"big": "+7", "text": "Avancer de 7", "small": "divisible entre tes pions"},
	"K": {"big": "+13", "ribbon": "MANGE TOUT", "text": "Sortir un pion", "small": "ou avancer de 13", "note": "mange tous les pions sur son passage"},
}

## Option de la table « le Valet avance de 11 » : ce que dit le Valet (dessiné par le jeu, sans image J?-onze).
const JACK_MOVE_POWER := {"icon": "swap", "pill": "ÉCHANGE OU +11", "text": "Échanger", "small": "un de tes pions avec un autre, ou l'avancer de 11"}
## Règle de la table en cours : le Valet peut aussi avancer de 11.
static var jack_move := false
## Option de la table « le 5 » : "own" (ses pions), "any" (n'importe quel pion), "others" (ceux des autres joueurs).
static var five_move := "own"
const FIVE_POWERS := {
	"any": {"big": "+5", "text": "Avancer de 5", "small": "n'importe quel pion"},
	"others": {"big": "+5", "text": "Avancer de 5", "small": "un pion d'un autre joueur"},
}

## Carte qui mange tout sur son passage avec les règles de la table en cours : "K" (le Roi, règle classique, par
## défaut) ou "7" (variante de la table).
static var eater := "K"


## Pouvoir écrit sur une carte (selon la carte qui mange tout).
static func card_power(r: String) -> Dictionary:
	if jack_move and r == "J":
		return JACK_MOVE_POWER
	if r == "5" and FIVE_POWERS.has(five_move):
		return FIVE_POWERS[five_move]
	if eater == "K" and KING_EATS_POWERS.has(r):
		return KING_EATS_POWERS[r]
	return CARD_POWERS.get(r, {})


## Règles affichées dans le jeu (résumé de REGLES.md), par langue :
## sections [titre, texte BBCode] avant et après le tableau des cartes, et cartes [carte montrée, nom, pouvoir].
const RULES := {
	"fr": {
		"title": "Règles du Tock",
		"before": [
			["But", "Être la première équipe à rentrer ses [b]8 pions[/b] (les siens et ceux du partenaire) dans ses maisons. Les partenaires sont face à face : [b]Rouge & Jaune[/b] contre [b]Bleu & Vert[/b]."],
			["Donnes", "5 cartes, puis 4, puis 4 : le paquet de 52 est alors épuisé, et rebattu. Le même donneur distribue tout le paquet ; quand on le rebat, le joueur à sa gauche devient donneur. Le joueur à gauche du donneur commence chaque donne. Au début de chaque donne, chacun donne [b]une carte face cachée à son partenaire[/b].\n[i]Règle de table « toujours 5 » : 5 cartes à chaque donne, la dernière donne du paquet n'en a que 3.[/i]"],
			["Tour", "On joue une carte et on applique son pouvoir. Si une carte est jouable, on est obligé de jouer. Sinon on défausse une carte ; et un joueur qui n'a aucun pion en jeu (il ne pourrait plus jouer de la donne) défausse toute sa main d'un coup.\n[i]Règle de table « une carte » : il ne défausse qu'une carte par tour.[/i]"],
		],
		"cards_title": "Les cartes",
		"cards": [
			["AH", "As", "Sortir un pion de l'enclos [i]ou[/i] avancer de 1"],
			["KS", "Roi", "Sortir un pion [i]ou[/i] avancer de 13. Règle classique (par défaut) : il [b]mange tous les pions sur son passage[/b] ! Avec la variante « le 7 mange tout », il ne mange qu'à l'arrivée."],
			["QH", "Dame", "Avancer de 12"],
			["JD", "Valet", "Échanger un de ses pions avec un pion adverse (jamais celui de son partenaire), sur la piste. Le pion visé ne doit pas être protégé ; le sien peut l'être. Règle de table : le Valet peut aussi [i]avancer de 11[/i] au lieu d'échanger."],
			["7C", "7", "Avancer de 7, [b]divisible[/b] entre plusieurs pions différents (4 + 3, 3 + 2 + 1 + 1…), chaque pion n'en recevant qu'une part. Il doit être joué en entier ; chaque pion ne mange qu'à son arrivée. Variante de la table « le 7 mange tout » : c'est le 7 qui [b]mange tous les pions sur son passage[/b], et le Roi seulement à l'arrivée."],
			["4S", "4", "Reculer de 4"],
			["9D", "2 3 5 6 8 9 10", "Avancer d'autant de cases. Règle de table : le 5 peut faire avancer [i]n'importe quel pion[/i] (le sien, celui du partenaire ou d'un adversaire), ou [i]seulement un pion des autres joueurs[/i]. Le pion avancé mange à l'arrivée, peut rentrer chez lui ou passer devant sa maison ; un pion protégé peut être poussé (il perd sa protection)."],
			["JKR", "Joker", "Variante de table (2 jokers) : sortir un pion [i]ou[/i] avancer de 18, puis [b]piocher une carte[/b] et rejouer tout de suite [i]ou[/i] plus tard."],
		],
		"after": [
			["Jokers (option de la table)", "Le paquet a 54 cartes, mais les donnes n'en distribuent que 52 ; les 2 qui restent servent aux pioches des jokers. Après un joker, on pioche une carte du paquet en cours, puis on rejoue tout de suite, ou on garde ses cartes pour plus tard (bouton « Rejouer plus tard »). En fin de donne, un joueur qui a encore des cartes continue à jouer seul jusqu'à les avoir toutes jouées."],
			["Manger", "Un pion qui termine son déplacement sur un autre pion le renvoie dans son enclos, même celui du partenaire. On peut aussi s'arrêter sur son propre pion (le jeu demande confirmation). On saute librement par-dessus les autres pions."],
			["Qui mange tout sur son passage (règle de la table)", "Le [b]Roi[/b] (règle classique, par défaut), ou le [b]7[/b] (variante de la table). Cette carte mange tous les pions qu'elle dépasse et celui de sa case d'arrivée, y compris ceux de son équipe (sauf si la table décide de les épargner)."],
			["Pion protégé 🛡", "Un pion qui vient de sortir, posé sur sa case départ, ne peut être ni mangé, ni dépassé, ni visé par un Valet tant qu'il n'a pas bougé. Il bloque tout le monde ! Son propriétaire peut, lui, le faire partir avec un Valet : il perd alors sa protection."],
			["Maison", "On y entre depuis le [b]pieu[/b] (la flèche, 2 cases avant sa case départ), au compte exact ; sinon on continue et on refait un tour. Avec le compte exact, on peut aussi choisir de passer devant sa maison et de continuer sur la piste. Pas de saut dans la maison, et jamais à reculons.\n[i]Astuce : sortir un pion puis reculer de 4 le place à 2 cases de sa maison.[/i]"],
			["Partenaire", "Quand tous vos pions sont rentrés, vous jouez ceux de votre partenaire, y compris le reste d'un 7."],
		],
	},
	"en": {
		"title": "Tock rules",
		"before": [
			["Goal", "Be the first team to bring all [b]8 pawns[/b] (yours and your partner's) into their homes. Partners sit face to face: [b]Red & Yellow[/b] against [b]Blue & Green[/b]."],
			["Deals", "5 cards, then 4, then 4: the 52-card deck is then used up and reshuffled. The same dealer deals the whole deck; when it is reshuffled, the player on their left becomes the dealer. The player left of the dealer starts each deal. At the start of each deal, everyone gives [b]one face-down card to their partner[/b].\n[i]Table rule “always 5”: 5 cards each deal, the last deal of the deck has only 3.[/i]"],
			["Turn", "Play a card and apply its power. If a card can be played, you must play. Otherwise discard one card; a player with no pawn in play (who could not play for the rest of the deal) discards their whole hand at once.\n[i]Table rule “one card”: they only discard one card per turn.[/i]"],
		],
		"cards_title": "The cards",
		"cards": [
			["AH", "Ace", "Bring a pawn out of the pen [i]or[/i] move 1"],
			["KS", "King", "Bring a pawn out [i]or[/i] move 13. Classic rule (default): it [b]captures every pawn it passes[/b]! With the house rule “the 7 eats all”, it only captures where it lands."],
			["QH", "Queen", "Move 12"],
			["JD", "Jack", "Swap one of your pawns with an opponent's pawn (never your partner's), on the track. The targeted pawn must not be protected; yours may be. Table rule: the Jack may also [i]move 11[/i] instead of swapping."],
			["7C", "7", "Move 7, [b]split[/b] between several different pawns (4 + 3, 3 + 2 + 1 + 1…), each pawn getting only one part. It must be played in full; each pawn only captures where it lands. House rule “the 7 eats all”: the 7 is the one that [b]captures every pawn it passes[/b], and the King only where it lands."],
			["4S", "4", "Move back 4"],
			["9D", "2 3 5 6 8 9 10", "Move that many spaces. Table rule: the 5 may move [i]any pawn[/i] (yours, your partner's or an opponent's), or [i]only another player's pawn[/i]. The moved pawn captures where it lands, and may enter its home or go past it; a protected pawn can be pushed (it loses its protection)."],
			["JKR", "Joker", "Table option (2 jokers): bring a pawn out [i]or[/i] move 18, then [b]draw a card[/b] and play again right away [i]or[/i] later."],
		],
		"after": [
			["Jokers (table option)", "The deck has 54 cards, but the deals only hand out 52; the 2 left over are used for joker draws. After a joker, you draw a card from the current deck, then play again right away, or keep your cards for later (“Play later” button). At the end of a deal, a player who still has cards keeps playing alone until they have played them all."],
			["Capturing", "A pawn that ends its move on another pawn sends it back to its pen, even your partner's. You may also stop on your own pawn (the game asks you to confirm). You freely jump over the other pawns."],
			["Who captures everything it passes (table rule)", "The [b]King[/b] (classic rule, default), or the [b]7[/b] (house rule). That card captures every pawn it passes and the one where it lands, including your team's (unless the table decides to spare them)."],
			["Protected pawn 🛡", "A pawn that has just come out, standing on its start square, cannot be captured, passed or targeted by a Jack until it has moved. It blocks everyone! Its owner may move it away with a Jack: it then loses its protection."],
			["Home", "You enter it from the [b]stake[/b] (the arrow, 2 squares before your start square), with the exact count; otherwise you keep going and go round again. With the exact count, you may also choose to go past your home and keep going on the track. No jumping inside the home, and never backwards.\n[i]Tip: bringing a pawn out then moving back 4 puts it 2 squares from its home.[/i]"],
			["Partner", "Once all your pawns are home, you play your partner's, including the rest of a 7."],
		],
	},
}


## Règles dans la langue choisie (français par défaut).
static func rules_for(l: String) -> Dictionary:
	return RULES.get(l, RULES["fr"])


static func rank_of(card: String) -> String:
	return card.substr(0, card.length() - 1)


static func suit_of(card: String) -> String:
	return card.right(1)


## Nom de la carte dans la langue choisie (As, Valet… ; Ace, Jack…).
static func card_name(card: String) -> String:
	var r := rank_of(card)
	return L.t(RANK_NAME[r]) if RANK_NAME.has(r) else r


## Pouvoir de la carte dans la langue choisie.
static func power_text(card: String) -> String:
	var p: Dictionary = card_power(rank_of(card))
	var t: String = L.t(p.get("text", ""))
	if p.has("small"):
		t += " " + L.t(p["small"])
	if p.has("note"):
		t += ", " + L.t(p["note"])
	return t


## Lettre du coin : V, D, R en français ; J, Q, K en anglais.
static func corner_of(r: String) -> String:
	if L.lang == "fr":
		return RANK_CORNER.get(r, r)
	return "" if r == "JK" else r


static func pieu_of(s: int) -> int:
	return (s * SEG + PIEU_REL) % TRACK


static func partner_of(s: int) -> int:
	return (s + 2) % SEATS


static func team_of(s: int) -> int:
	return s % 2


static func is_home(p: int) -> bool:
	return p >= HOME


## Convertit les tableaux JSON (nombres flottants) en entiers.
static func to_int_grid(a) -> Array:
	var out := []
	if a == null:
		return out
	for row in a:
		var r := []
		for v in row:
			r.append(int(v))
		out.append(r)
	return out


static func to_bool_grid(a) -> Array:
	var out := []
	if a == null:
		return out
	for row in a:
		var r := []
		for v in row:
			r.append(bool(v))
		out.append(r)
	return out


static func ref_str(p) -> String:
	return "%d.%d" % [int(p[0]), int(p[1])]


## Lit une adresse saisie ou collée : lien web d'invitation (http://192.168.1.12:3000/?room=CODE),
## adresse WebSocket (ws://…/ws), adresse ou nom d'un ordinateur du réseau local (192.168.1.12:3000, monpc.local)…
## → {"ws": url, "code": code}.
static func parse_address(text: String) -> Dictionary:
	var t := text.strip_edges()
	var params := {}
	var q := t.find("?")
	if q >= 0:
		for part in t.substr(q + 1).split("&", false):
			var kv := part.split("=", true, 1)
			if kv.size() == 2:
				params[kv[0]] = kv[1]
		t = t.substr(0, q)
	var code := str(params.get("room", "")).to_upper()
	var frag_at := t.find("#")
	if frag_at >= 0:
		t = t.substr(0, frag_at)
	var scheme := ""
	var rest := t
	var si := t.find("://")
	if si >= 0:
		scheme = t.substr(0, si).to_lower()
		rest = t.substr(si + 3)
	var slash := rest.find("/")
	var hostport := rest if slash < 0 else rest.substr(0, slash)
	if hostport == "":
		return {"ws": "", "code": code}
	var secure := scheme == "https" or scheme == "wss"
	if scheme == "" and not hostport.contains(":"):
		hostport += ":3000" # sans préfixe ni port : le port par défaut du serveur
	return {"ws": ("wss://" if secure else "ws://") + hostport + "/ws", "code": code}
