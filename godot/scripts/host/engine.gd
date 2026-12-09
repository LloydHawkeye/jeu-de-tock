## Moteur de règles du Tock (REGLES.md) : coups légaux, donnes, échanges, journal. Il sert au jeu qui héberge
## la partie, seul arbitre des règles. Testé par godot/tests/rules_check.gd.
##
## Positions des pions : -1 enclos, 0..71 case de l'anneau, 100..103 maison du propriétaire.
## Les fonctions qui peuvent refuser un coup renvoient un message d'erreur ("" si tout va bien).
extends RefCounted

const SEATS := 4
const PAWNS := 4
const SEG := 18
const TRACK := 72
const HOME_SIZE := 4
const PIEU_REL := 70
const BASE := -1
const HOME := 100
const RANKS := ["A", "2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K"]
const SUITS := ["S", "H", "D", "C"]
const DEAL_SIZES := [5, 4, 4]
const COLOR_NAMES := ["Rouge", "Bleu", "Jaune", "Vert"]
## Variante « jokers » : 2 jokers en plus dans le paquet (rouge et noir). Les donnes distribuent toujours
## 52 cartes par paquet : les 2 qui restent servent aux pioches des jokers (un joker joué = une carte piochée).
const JOKER := "JK"
const JOKERS := ["JKR", "JKB"]
## Option de la table jackMove : le Valet peut aussi avancer de JACK_MOVE cases.
const JACK_MOVE := 11
const POWERS := {
	"A": {"enter": true, "move": 1},
	"2": {"move": 2},
	"3": {"move": 3},
	"4": {"back": 4},
	"5": {"move": 5},
	"6": {"move": 6},
	"7": {"seven": 7},
	"8": {"move": 8},
	"9": {"move": 9},
	"10": {"move": 10},
	"J": {"swap": true},
	"Q": {"move": 12},
	"K": {"enter": true, "move": 13},
	# Joker : sortir un pion ou avancer de 18, puis piocher une carte et rejouer tout de suite ou plus tard.
	"JK": {"enter": true, "move": 18, "joker": true},
}


# ------------------------------------------------------------------ utilitaires
static func start_of(s: int) -> int:
	return s * SEG


static func pieu_of(s: int) -> int:
	return posmod(start_of(s) + PIEU_REL, TRACK)


static func partner_of(s: int) -> int:
	return (s + 2) % SEATS


static func team_of(s: int) -> int:
	return s % 2


static func is_track(p: int) -> bool:
	return p >= 0 and p < TRACK


static func is_home(p: int) -> bool:
	return p >= HOME


static func rel(s: int, p: int) -> int:
	return posmod(p - start_of(s), TRACK)


static func card_rank(c: String) -> String:
	return c.substr(0, c.length() - 1)


static func card_suit(c: String) -> String:
	return c.right(1)


static func normalize_options(o) -> Dictionary:
	var d: Dictionary = o if o is Dictionary else {}
	var eats = d.get("sevenEatsTeam", true)
	var jokers = d.get("jokers", false)
	var jack_move = d.get("jackMove", false)
	var five := str(d.get("fiveMove", ""))
	return {
		"blockedHand": "one" if str(d.get("blockedHand", "")) == "one" else "all",
		"sevenEatsTeam": not (eats is bool and eats == false),
		"dealMode": "five" if str(d.get("dealMode", "")) == "five" else "classic",
		"jokers": jokers is bool and jokers == true,
		# Carte qui mange tout sur son passage : "K", le Roi (règle classique, par défaut), ou "7" (variante).
		"eater": "7" if str(d.get("eater", "")) == "7" else "K",
		# Le Valet peut aussi avancer de 11 (au lieu d'échanger). Désactivé par défaut.
		"jackMove": jack_move is bool and jack_move == true,
		# Le 5 : "own", avance un de ses pions (par défaut) ; "any", n'importe quel pion du plateau (le sien, celui du
		# partenaire ou d'un adversaire) ; "others", seulement les pions des autres joueurs.
		"fiveMove": five if five in ["any", "others"] else "own",
	}


static func full_deck(jokers := false) -> Array:
	var deck := []
	for s in SUITS:
		for r in RANKS:
			deck.append(r + s)
	if jokers:
		deck.append_array(JOKERS)
	return deck


## Nombre de cartes du paquet complet : 52, ou 54 avec les jokers.
static func deck_size(options: Dictionary) -> int:
	return RANKS.size() * SUITS.size() + (JOKERS.size() if options.get("jokers", false) else 0)


## Rang d'une carte pour trier une main : As, 2..10, Valet, Dame, Roi, puis les jokers (rouge, noir).
static func _card_order(c: String) -> int:
	if card_rank(c) == JOKER:
		return RANKS.size() * SUITS.size() + JOKERS.find(c)
	return RANKS.find(card_rank(c)) * SUITS.size() + SUITS.find(card_suit(c))


static func sort_hand(hand: Array) -> Array:
	var h := hand.duplicate()
	h.sort_custom(func(a, b): return _card_order(a) < _card_order(b))
	return h


## Message traduisible (journal, discussion, erreurs) : modèle français ({0}, {1}… ; {pN} = nom du joueur N,
## remplacé par le client) et ses valeurs : texte gardé tel quel, ou message à traduire lui aussi.
## Le client l'affiche dans la langue du joueur ; msg_text en donne le texte français. Identique au JS.
static func msg(tpl: String, args := []) -> Dictionary:
	return {"tpl": tpl, "args": args}


static func msg_text(m) -> String:
	if not (m is Dictionary):
		return str(m) if m != null else ""
	# En une passe, comme le JS : une valeur insérée n'est jamais relue.
	var tpl: String = m["tpl"]
	var args: Array = m["args"]
	var out := ""
	var i := 0
	while i < tpl.length():
		if tpl[i] == "{":
			var j := tpl.find("}", i)
			var num := tpl.substr(i + 1, j - i - 1) if j > i + 1 else ""
			if num != "" and num.is_valid_int() and not num.begins_with("+") and not num.begins_with("-"):
				var k := int(num)
				out += msg_text(args[k]) if k < args.size() else ""
				i = j + 1
				continue
		out += tpl[i]
		i += 1
	return out


static func rank_word(rank: String) -> Dictionary:
	match rank:
		JOKER:
			return msg("un Joker")
		"A":
			return msg("un As")
		"J":
			return msg("un Valet")
		"Q":
			return msg("une Dame")
		"K":
			return msg("un Roi")
		"8":
			return msg("un 8") # « an 8 » en anglais
	return msg("un {0}", [rank])


# ------------------------------------------------------------------ hasard (mulberry32, identique au JS)
static func _imul(a: int, b: int) -> int:
	a &= 0xFFFFFFFF
	b &= 0xFFFFFFFF
	return ((a & 0xFFFF) * b + ((((a >> 16) * b) & 0xFFFF) << 16)) & 0xFFFFFFFF


static func next_random(state: Dictionary) -> float:
	var t: int = (int(state["rng"]) + 0x6D2B79F5) & 0xFFFFFFFF
	state["rng"] = t
	t = _imul(t ^ (t >> 15), t | 1)
	t = (t ^ ((t + _imul(t ^ (t >> 7), t | 61)) & 0xFFFFFFFF)) & 0xFFFFFFFF
	return float((t ^ (t >> 14)) & 0xFFFFFFFF) / 4294967296.0


static func shuffle(state: Dictionary, arr: Array) -> Array:
	for i in range(arr.size() - 1, 0, -1):
		var j := int(floor(next_random(state) * (i + 1)))
		var tmp = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp
	return arr


# ------------------------------------------------------------------ plateau
static func new_board() -> Dictionary:
	var pawns := []
	var fresh := []
	for s in SEATS:
		pawns.append([BASE, BASE, BASE, BASE])
		fresh.append([false, false, false, false])
	return {"pawns": pawns, "fresh": fresh}


static func clone_board(b: Dictionary) -> Dictionary:
	return {"pawns": b["pawns"].duplicate(true), "fresh": b["fresh"].duplicate(true)}


static func occupancy(b: Dictionary) -> Array:
	var occ := []
	occ.resize(TRACK)
	for s in SEATS:
		for i in PAWNS:
			var p: int = b["pawns"][s][i]
			if is_track(p):
				occ[p] = [s, i]
	return occ


static func home_occupied(b: Dictionary, s: int, k: int) -> bool:
	return b["pawns"][s].has(HOME + k)


static func all_home(b: Dictionary, s: int) -> bool:
	for p in b["pawns"][s]:
		if not is_home(p):
			return false
	return true


static func controlled_seat(b: Dictionary, s: int) -> int:
	return partner_of(s) if all_home(b, s) else s


static func team_done(b: Dictionary, s: int) -> bool:
	return all_home(b, s) and all_home(b, partner_of(s))


## Parcourt n cases (dir +1 avance, -1 recule). Voir walkTrack dans engine.js.
static func walk_track(b: Dictionary, occ: Array, s: int, from: int, n: int, dir: int, mode: String, lands_here: bool):
	var path := []
	var captures := []
	for j in range(1, n + 1):
		var sq := posmod(from + dir * j, TRACK)
		var o = occ[sq]
		if o != null:
			var os: int = o[0]
			var oi: int = o[1]
			if b["fresh"][os][oi]:
				return null
			var last: bool = lands_here and j == n
			if mode == "sevenAll":
				captures.append([os, oi])
			elif mode == "sevenOpp" and team_of(os) != team_of(s):
				captures.append([os, oi])
			elif last:
				captures.append([os, oi]) # adversaire, partenaire… ou son propre pion
		path.append(sq)
	return {"to": path[-1] if not path.is_empty() else from, "path": path, "captures": captures}


## Avance de n cases. `route` : "auto" (entre dans la maison si le compte tombe juste, sinon continue sur la
## piste), "home" (seulement en entrant dans la maison) ou "track" (passe devant sa maison et reste sur la piste).
static func sim_forward(b: Dictionary, s: int, i: int, n: int, mode := "normal", route := "auto"):
	var from: int = b["pawns"][s][i]
	if from == BASE or n <= 0:
		return null
	if is_home(from):
		var h := from - HOME
		var t := h + n
		if t >= HOME_SIZE:
			return null
		var hpath := []
		for k in range(h + 1, t + 1):
			if home_occupied(b, s, k):
				return null
			hpath.append(HOME + k)
		return {"to": HOME + t, "path": hpath, "captures": []}
	var occ := occupancy(b)
	var to_pieu := posmod(PIEU_REL - rel(s, from), TRACK)
	if n > to_pieu and route != "track":
		var k2 := n - to_pieu - 1
		var fits := k2 < HOME_SIZE
		var hh := 0
		while fits and hh <= k2:
			if home_occupied(b, s, hh):
				fits = false
			hh += 1
		if fits:
			var res = walk_track(b, occ, s, from, to_pieu, 1, mode, false)
			if res == null:
				return null
			for h2 in range(0, k2 + 1):
				res["path"].append(HOME + h2)
			res["to"] = HOME + k2
			return res
	if route == "home":
		return null
	return walk_track(b, occ, s, from, n, 1, mode, true)


## Façons d'avancer de n cases : entrer dans la maison quand le compte tombe juste, et aussi, au choix,
## passer devant sa maison et continuer sur la piste ("piste": true).
static func forward_options(b: Dictionary, s: int, i: int, n: int, mode := "normal") -> Array:
	var first = sim_forward(b, s, i, n, mode)
	if first == null:
		return []
	var out := [{"res": first, "piste": false}]
	if is_home(int(first["to"])) and not is_home(int(b["pawns"][s][i])):
		var alt = sim_forward(b, s, i, n, mode, "track")
		if alt != null:
			out.append({"res": alt, "piste": true})
	return out


static func sim_backward(b: Dictionary, s: int, i: int, n: int):
	var from: int = b["pawns"][s][i]
	if not is_track(from):
		return null
	return walk_track(b, occupancy(b), s, from, n, -1, "normal", true)


static func sim_enter(b: Dictionary, s: int, i: int):
	if int(b["pawns"][s][i]) != BASE:
		return null
	var sq := start_of(s)
	var o = occupancy(b)[sq]
	if o != null:
		if int(o[0]) == s:
			return null
		return {"to": sq, "path": [sq], "captures": [o]}
	return {"to": sq, "path": [sq], "captures": []}


static func apply_sim(b: Dictionary, s: int, i: int, res: Dictionary, entering := false) -> void:
	for c in res["captures"]:
		b["pawns"][c[0]][c[1]] = BASE
		b["fresh"][c[0]][c[1]] = false
	b["pawns"][s][i] = res["to"]
	b["fresh"][s][i] = entering


## Valet : un de ses pions contre un pion adverse (jamais celui d'un coéquipier), tous deux sur l'anneau. Le pion
## visé ne doit pas être protégé ; le sien peut l'être (il perd alors sa protection).
static func can_swap(b: Dictionary, s: int, i: int, os: int, oi: int) -> bool:
	if team_of(s) == team_of(os):
		return false
	var a: int = b["pawns"][s][i]
	var c: int = b["pawns"][os][oi]
	return is_track(a) and is_track(c) and not b["fresh"][os][oi]


static func apply_swap(b: Dictionary, s: int, i: int, os: int, oi: int) -> void:
	var a: int = b["pawns"][s][i]
	b["pawns"][s][i] = b["pawns"][os][oi]
	b["pawns"][os][oi] = a
	b["fresh"][s][i] = false
	b["fresh"][os][oi] = false


static func apply_action_to_board(b: Dictionary, a: Dictionary) -> void:
	var t := str(a["type"])
	if t == "swap":
		apply_swap(b, a["pawn"][0], a["pawn"][1], a["with"][0], a["with"][1])
	elif t == "enter" or t == "move" or t == "seven":
		apply_sim(b, a["pawn"][0], a["pawn"][1], a, t == "enter")


# ------------------------------------------------------------------ le 7
# Divisible entre plusieurs pions différents (chaque pion au plus une fois), joué en entier ; il mange tout sur
# son passage, sauf avec la règle classique où c'est le Roi qui mange.

## Façon de manger de la carte qui mange tout sur son passage (le 7, ou le Roi avec eater "K").
static func eat_mode(opts: Dictionary) -> String:
	return "sevenAll" if opts.get("sevenEatsTeam", true) else "sevenOpp"


## Le 7 mange tout sur son passage ; avec la règle classique (le Roi mange), il mange à l'arrivée.
static func seven_mode(opts: Dictionary) -> String:
	return "normal" if str(opts.get("eater", "7")) == "K" else eat_mode(opts)


## Façon d'avancer d'une carte simple : le Roi mange tout sur son passage avec la règle classique.
static func move_mode(card: String, opts: Dictionary) -> String:
	return eat_mode(opts) if card_rank(card) == "K" and str(opts.get("eater", "7")) == "K" else "normal"


static func is_used(used: Array, s: int, i: int) -> bool:
	for u in used:
		if int(u[0]) == s and int(u[1]) == i:
			return true
	return false


static func can_complete_seven(b: Dictionary, seat: int, remaining: int, used: Array, mode: String) -> bool:
	if remaining == 0:
		return true
	var cs := controlled_seat(b, seat)
	for i in PAWNS:
		if is_used(used, cs, i):
			continue
		for k in range(remaining, 0, -1):
			for fo in forward_options(b, cs, i, k, mode):
				if k == remaining:
					return true
				var nb := clone_board(b)
				apply_sim(nb, cs, i, fo["res"], false)
				var u2 := used.duplicate()
				u2.append([cs, i])
				if can_complete_seven(nb, seat, remaining - k, u2, mode):
					return true
	return false


static func seven_options(b: Dictionary, seat: int, remaining: int, used: Array, opts: Dictionary) -> Array:
	var mode := seven_mode(opts)
	var cs := controlled_seat(b, seat)
	var out := []
	for i in PAWNS:
		if is_used(used, cs, i):
			continue
		for k in range(1, remaining + 1):
			for fo in forward_options(b, cs, i, k, mode):
				var res: Dictionary = fo["res"]
				if k < remaining:
					var nb := clone_board(b)
					apply_sim(nb, cs, i, res, false)
					var u2 := used.duplicate()
					u2.append([cs, i])
					if not can_complete_seven(nb, seat, remaining - k, u2, mode): # le 7 se joue en entier
						continue
				var o := {"pawn": [cs, i], "steps": k, "piste": fo["piste"]}
				o.merge(res)
				out.append(o)
	return out


# ------------------------------------------------------------------ coups légaux
static func cap_label(captures: Array) -> String:
	if captures.is_empty():
		return ""
	return " · mange 1 pion" if captures.size() == 1 else " · mange %d pions" % captures.size()


static func seven_action(card: String, o: Dictionary) -> Dictionary:
	return {
		"key": "seven|%s|%d.%d|%d%s" % [card, o["pawn"][0], o["pawn"][1], o["steps"], "|piste" if o.get("piste", false) else ""],
		"type": "seven",
		"card": card,
		"pawn": o["pawn"],
		"steps": o["steps"],
		"to": o["to"],
		"path": o["path"],
		"captures": o["captures"],
		"label": "%d pas%s%s" % [o["steps"], " → maison" if is_home(o["to"]) else (" · passe devant sa maison" if o.get("piste", false) else ""), cap_label(o["captures"])],
	}


static func card_actions(state: Dictionary, seat: int, card: String) -> Array:
	var b: Dictionary = state["board"]
	var pw: Dictionary = POWERS.get(card_rank(card), {})
	var cs := controlled_seat(b, seat)
	var out := []
	if pw.is_empty():
		return out
	if pw.get("enter", false):
		var i: int = b["pawns"][cs].find(BASE)
		if i >= 0:
			var res = sim_enter(b, cs, i)
			if res != null:
				var a := {"key": "enter|%s" % card, "type": "enter", "card": card, "pawn": [cs, i], "steps": 0}
				a.merge(res)
				a["label"] = "Sortir un pion" + cap_label(res["captures"])
				out.append(a)
	if pw.has("move"):
		var mv: int = pw["move"]
		var mode := move_mode(card, state.get("options", {}))
		for ps in move_seats(state, seat, card):
			for i in PAWNS:
				# Quand le compte tombe juste, deux coups : entrer dans la maison, ou passer devant (clé « |piste »).
				for fo in forward_options(b, ps, i, mv, mode):
					var res: Dictionary = fo["res"]
					var piste: bool = fo["piste"]
					var a := {"key": "move|%s|%d.%d%s" % [card, ps, i, "|piste" if piste else ""], "type": "move", "card": card, "pawn": [ps, i], "steps": mv}
					a.merge(res)
					a["label"] = "Avancer de %d%s%s%s" % [mv, "" if ps == cs else " un pion de {p%d}" % ps, " → maison" if is_home(res["to"]) else (" · passe devant sa maison" if piste else ""), cap_label(res["captures"])]
					out.append(a)
	if pw.has("back"):
		var bk: int = pw["back"]
		for i in PAWNS:
			var res = sim_backward(b, cs, i, bk)
			if res != null:
				var a := {"key": "move|%s|%d.%d" % [card, cs, i], "type": "move", "card": card, "pawn": [cs, i], "steps": -bk}
				a.merge(res)
				a["label"] = "Reculer de %d%s" % [bk, cap_label(res["captures"])]
				out.append(a)
	if pw.get("swap", false):
		for i in PAWNS:
			for os in SEATS:
				for oi in PAWNS:
					if can_swap(b, cs, i, os, oi):
						out.append({
							"key": "swap|%s|%d.%d|%d.%d" % [card, cs, i, os, oi],
							"type": "swap",
							"card": card,
							"pawn": [cs, i],
							"with": [os, oi],
							"label": "Échanger avec un pion de {p%d}" % os,
						})
		# Option de la table : le Valet peut aussi avancer de 11.
		if state.get("options", {}).get("jackMove", false):
			for i in PAWNS:
				for fo in forward_options(b, cs, i, JACK_MOVE, "normal"):
					var res: Dictionary = fo["res"]
					var piste: bool = fo["piste"]
					var a := {"key": "move|%s|%d.%d%s" % [card, cs, i, "|piste" if piste else ""], "type": "move", "card": card, "pawn": [cs, i], "steps": JACK_MOVE}
					a.merge(res)
					a["label"] = "Avancer de %d%s%s" % [JACK_MOVE, " → maison" if is_home(res["to"]) else (" · passe devant sa maison" if piste else ""), cap_label(res["captures"])]
					out.append(a)
	if pw.has("seven"):
		for o in seven_options(b, seat, int(pw["seven"]), [], state["options"]):
			out.append(seven_action(card, o))
	return out


## Places dont `card` peut faire avancer les pions : celles que joue le joueur, sauf le 5 avec l'option fiveMove
## (« any » : toutes ; « others » : celles des autres joueurs, partenaire compris tant qu'on ne joue pas ses pions).
static func move_seats(state: Dictionary, seat: int, card: String) -> Array:
	var cs := controlled_seat(state["board"], seat)
	if card_rank(card) != "5":
		return [cs]
	match str(state.get("options", {}).get("fiveMove", "own")):
		"any":
			return range(SEATS)
		"others":
			return range(SEATS).filter(func(x): return x != seat and x != cs)
	return [cs]


## Le joueur ne pourra plus rien jouer de toute la donne : aucun pion sur la piste parmi ceux qu'il joue, et
## personne ne pourra en sortir un. Lui n'a pas de quoi (sinon il jouerait). En fin de partie, quand les deux
## partenaires jouent les mêmes pions (l'un a tout rentré), il faut aussi que l'autre n'ait ni As, ni Roi, ni joker.
static func cannot_play_this_deal(state: Dictionary, seat: int) -> bool:
	var b: Dictionary = state["board"]
	var cs := controlled_seat(b, seat)
	for p in b["pawns"][cs]:
		if is_track(p):
			return false
	# Option du 5 sur les pions des autres : un 5 en main pourra servir dès qu'un autre pion sera sur la piste.
	if str(state.get("options", {}).get("fiveMove", "own")) != "own":
		for c in state["hands"][seat]:
			if card_rank(c) == "5":
				return false
	var partner := partner_of(seat)
	if controlled_seat(b, partner) == cs:
		for c in state["hands"][partner]:
			if card_rank(c) in ["A", "K", JOKER]:
				return false
	return true


static func legal_actions(state: Dictionary, seat: int) -> Array:
	if state["phase"] != "play" or state["turn"] == null or int(state["turn"]) != seat:
		return []
	if state["seven"] != null:
		var sv: Dictionary = state["seven"]
		var acts := []
		for o in seven_options(state["board"], seat, sv["remaining"], sv["used"], state["options"]):
			acts.append(seven_action(sv["card"], o))
		acts.append({"key": "seven_cancel", "type": "seven_cancel", "card": sv["card"], "label": "Annuler le 7"})
		return acts
	var hand: Array = state["hands"][seat]
	var acts2 := []
	for card in hand:
		acts2.append_array(card_actions(state, seat, card))
	# Après un joker, rejouer tout de suite est permis, pas obligatoire : on peut garder ses cartes pour plus tard.
	if state.get("replay", false):
		acts2.append({"key": "pass", "type": "pass", "label": "Rejouer plus tard"})
		return acts2
	if not acts2.is_empty():
		return acts2
	# Option « toute la main » : seulement quand il ne pourra plus jouer de la donne ; sinon une carte.
	if state["options"]["blockedHand"] == "all" and cannot_play_this_deal(state, seat):
		return [{"key": "discard_all", "type": "discard_all", "label": "Défausser toute ma main"}]
	var out := []
	for card in hand:
		out.append({"key": "discard|%s" % card, "type": "discard", "card": card, "label": "Défausser cette carte"})
	return out


# ------------------------------------------------------------------ déroulement
## Ligne du journal : texte français, et message traduisible (m) pour les clients.
static func add_log(state: Dictionary, seat, m: Dictionary) -> void:
	state["log"].append({"seat": seat, "text": msg_text(m), "m": m})
	if state["log"].size() > 300:
		state["log"] = state["log"].slice(state["log"].size() - 300)


static func create_game(options := {}, rng_seed := -1, dealer := -1) -> Dictionary:
	var state := {
		"options": normalize_options(options),
		"rng": (rng_seed if rng_seed >= 0 else randi()) & 0xFFFFFFFF,
		"board": new_board(),
		"hands": [[], [], [], []],
		"deck": [],
		"discard": [],
		"dealer": 0,
		"cycle": 0,
		"dealNo": 0,
		"cardsThisDeal": 0,
		"phase": "exchange",
		"exchange": [null, null, null, null],
		"received": [null, null, null, null],
		"turn": null,
		"seven": null,
		"replay": false, # après un joker : le joueur peut rejouer tout de suite (ou passer)
		"drawn": [null, null, null, null], # dernière carte piochée avec un joker, par joueur (pendant la donne)
		"winner": null,
		"lastPlay": null,
		"version": 0,
		"events": [],
		"log": [],
	}
	state["dealer"] = posmod(dealer, SEATS) if dealer >= 0 else int(floor(next_random(state) * SEATS))
	start_deal(state)
	return state


static func start_deal(state: Dictionary) -> void:
	# Avec les jokers, le paquet a 54 cartes : les donnes en distribuent 52, les 2 autres servent aux pioches des jokers.
	# Classique : 5, 4, 4 cartes, puis on rebat. « Toujours 5 » : quand le paquet s'épuise, la dernière donne en a moins
	# (52 = 5 + 5 + 3) ; on rebat quand il ne reste plus de quoi donner une carte à chacun.
	var jokers: bool = state["options"].get("jokers", false)
	var five: bool = state["options"]["dealMode"] == "five"
	if (state["deck"].size() < SEATS) if five else (int(state["cycle"]) == 0):
		# Le même donneur distribue tout un paquet ; quand on le rebat, le joueur à sa gauche devient donneur.
		# Le joueur qui commence (à gauche du donneur) change donc avec lui.
		if int(state["dealNo"]) > 0:
			state["dealer"] = (int(state["dealer"]) + 1) % SEATS
		state["deck"] = shuffle(state, full_deck(jokers))
		state["discard"] = []
	var n: int = mini(5, int(floor(state["deck"].size() / float(SEATS)))) if five else int(DEAL_SIZES[int(state["cycle"])])
	state["cardsThisDeal"] = n
	for r in n:
		for k in range(1, SEATS + 1):
			state["hands"][(int(state["dealer"]) + k) % SEATS].append(state["deck"].pop_back())
	state["dealNo"] = int(state["dealNo"]) + 1
	state["phase"] = "exchange"
	state["exchange"] = [null, null, null, null]
	state["received"] = [null, null, null, null]
	state["drawn"] = [null, null, null, null]
	state["turn"] = null
	state["seven"] = null
	state["replay"] = false
	state["events"].append({"type": "deal", "dealNo": state["dealNo"], "cards": n})
	add_log(state, null, msg("Donne n°{0} : {1} cartes chacun (donneur : {2}). Échangez une carte avec votre partenaire.", [str(state["dealNo"]), str(n), "{p%d}" % state["dealer"]]))


## Phase d'échange : chaque joueur donne une carte (face cachée) à son partenaire.
static func choose_exchange(state: Dictionary, seat: int, card: String) -> String:
	if state["phase"] != "exchange":
		return "Ce n'est pas le moment d'échanger."
	if state["exchange"][seat] != null:
		return "Tu as déjà choisi ta carte."
	if not state["hands"][seat].has(card):
		return "Tu n'as pas cette carte."
	state["events"] = []
	state["exchange"][seat] = card
	var ready := true
	for e in state["exchange"]:
		if e == null:
			ready = false
	if ready:
		var given: Array = state["exchange"].duplicate()
		for s in SEATS:
			state["hands"][s].erase(given[s])
		for s in SEATS:
			state["hands"][partner_of(s)].append(given[s])
			state["received"][partner_of(s)] = given[s]
		state["phase"] = "play"
		state["turn"] = (int(state["dealer"]) + 1) % SEATS
		state["events"].append({"type": "exchange"})
		add_log(state, null, msg("Cartes échangées. {0} commence.", ["{p%d}" % state["turn"]]))
	state["version"] = int(state["version"]) + 1
	return ""


static func play_card(state: Dictionary, seat: int, card: String) -> void:
	state["hands"][seat].erase(card)
	state["discard"].append(card)
	state["lastPlay"] = {"seat": seat, "card": card}


static func check_win(state: Dictionary) -> bool:
	for s in [0, 1]:
		if team_done(state["board"], s):
			state["winner"] = team_of(s)
			state["phase"] = "over"
			state["turn"] = null
			state["seven"] = null
			state["events"].append({"type": "win", "team": state["winner"]})
			add_log(state, null, msg("Victoire de l'équipe {0} et {1} !", ["{p%d}" % s, "{p%d}" % partner_of(s)]))
			return true
	return false


## Joker : le joueur pioche une carte du paquet en cours (les 2 cartes que les donnes laissent dans le paquet
## suffisent toujours), puis il peut rejouer tout de suite ou garder ses cartes pour plus tard.
static func joker_draw(state: Dictionary, seat: int) -> void:
	var card = null
	if not state["deck"].is_empty():
		card = state["deck"].pop_back()
		state["hands"][seat].append(card)
		state["drawn"][seat] = card
	state["replay"] = true
	state["events"].append({"type": "draw", "seat": seat, "count": 1 if card != null else 0})
	if card != null:
		add_log(state, seat, msg("{0} pioche une carte et peut rejouer tout de suite ou plus tard.", ["{p%d}" % seat]))
	else:
		add_log(state, seat, msg("Le paquet est vide : {0} ne pioche rien, mais peut rejouer tout de suite ou plus tard.", ["{p%d}" % seat]))


static func end_turn(state: Dictionary) -> void:
	state["replay"] = false
	if check_win(state):
		return
	for k in range(1, SEATS + 1):
		var s := (int(state["turn"]) + k) % SEATS
		if not state["hands"][s].is_empty():
			state["turn"] = s
			return
	# Plus personne n'a de cartes : nouvelle donne (le donneur ne change que quand le paquet est rebattu).
	state["cycle"] = (int(state["cycle"]) + 1) % DEAL_SIZES.size()
	start_deal(state)


static func move_text(seat: int, cs: int, a: Dictionary) -> Dictionary:
	var m: Dictionary
	if a["type"] == "enter":
		m = msg("sort un pion")
	elif int(a["steps"]) < 0:
		m = msg("recule de {0}", [str(-int(a["steps"]))])
	else:
		m = msg("avance de {0}", [str(int(a["steps"]))])
	if cs != seat:
		m = msg("{0} (pion de {1})", [m, "{p%d}" % cs])
	if is_home(int(a["to"])):
		m = msg("{0} et rentre à la maison", [m])
	elif str(a.get("key", "")).ends_with("|piste"):
		m = msg("{0} en passant devant sa maison", [m])
	var caps: Array = a["captures"]
	if not caps.is_empty():
		var names := []
		for c in caps:
			names.append("{p%d}" % c[0])
		m = msg("{0} et mange {1}", [m, ", ".join(PackedStringArray(names))])
	return m


## Joue le coup `key` pour `seat`. Renvoie "" ou le message d'erreur.
static func apply_action(state: Dictionary, seat: int, key: String) -> String:
	var a = null
	for x in legal_actions(state, seat):
		if x["key"] == key:
			a = x
			break
	if a == null:
		return "Coup impossible." if state["turn"] != null and int(state["turn"]) == seat else "Ce n'est pas ton tour."
	state["events"] = []
	var b: Dictionary = state["board"]
	match str(a["type"]):
		"enter", "move":
			var s: int = a["pawn"][0]
			var i: int = a["pawn"][1]
			var from: int = b["pawns"][s][i]
			var cap_from := []
			for c in a["captures"]:
				cap_from.append(b["pawns"][c[0]][c[1]])
			play_card(state, seat, a["card"])
			apply_sim(b, s, i, a, a["type"] == "enter")
			state["events"].append({"type": "move", "pawn": a["pawn"], "from": from, "path": a["path"]})
			for k in a["captures"].size():
				state["events"].append({"type": "capture", "pawn": a["captures"][k], "from": cap_from[k]})
			add_log(state, seat, msg("{0} joue {1} : {2}.", ["{p%d}" % seat, rank_word(card_rank(a["card"])), move_text(seat, s, a)]))
			if card_rank(a["card"]) == JOKER:
				# Le joker ne termine pas le tour : on pioche, puis on rejoue tout de suite ou plus tard.
				if not check_win(state):
					joker_draw(state, seat)
			else:
				end_turn(state)
		"pass":
			state["events"].append({"type": "pass", "seat": seat})
			add_log(state, seat, msg("{0} garde ses cartes pour plus tard.", ["{p%d}" % seat]))
			end_turn(state)
		"swap":
			var s2: int = a["pawn"][0]
			var i2: int = a["pawn"][1]
			var os: int = a["with"][0]
			var oi: int = a["with"][1]
			var a_from: int = b["pawns"][s2][i2]
			var b_from: int = b["pawns"][os][oi]
			play_card(state, seat, a["card"])
			apply_swap(b, s2, i2, os, oi)
			state["events"].append({"type": "swap", "a": a["pawn"], "b": a["with"], "aFrom": a_from, "bFrom": b_from})
			var p := "{p%d}" % seat
			if s2 == seat:
				add_log(state, seat, msg("{0} joue un Valet : échange un pion avec un pion de {1}.", [p, "{p%d}" % os]))
			else:
				add_log(state, seat, msg("{0} joue un Valet : échange un pion (pion de {1}) avec un pion de {2}.", [p, "{p%d}" % s2, "{p%d}" % os]))
			end_turn(state)
		"seven":
			if state["seven"] == null:
				state["seven"] = {"card": a["card"], "remaining": 7, "used": [], "snapshot": clone_board(b)}
				state["lastPlay"] = {"seat": seat, "card": a["card"]}
			var s3: int = a["pawn"][0]
			var i3: int = a["pawn"][1]
			var from3: int = b["pawns"][s3][i3]
			var cap_from3 := []
			for c in a["captures"]:
				cap_from3.append(b["pawns"][c[0]][c[1]])
			apply_sim(b, s3, i3, a, false)
			var sv: Dictionary = state["seven"]
			sv["remaining"] = int(sv["remaining"]) - int(a["steps"])
			sv["used"].append([s3, i3])
			state["events"].append({"type": "move", "pawn": a["pawn"], "from": from3, "path": a["path"]})
			for k in a["captures"].size():
				state["events"].append({"type": "capture", "pawn": a["captures"][k], "from": cap_from3[k]})
			var rest: int = sv["remaining"]
			var as_move: Dictionary = a.duplicate()
			as_move["type"] = "move"
			if rest != 0:
				add_log(state, seat, msg("{0} joue le 7 : {1} (reste {2}).", ["{p%d}" % seat, move_text(seat, s3, as_move), str(rest)]))
			else:
				add_log(state, seat, msg("{0} joue le 7 : {1}.", ["{p%d}" % seat, move_text(seat, s3, as_move)]))
			if rest == 0:
				var card: String = sv["card"]
				state["seven"] = null
				play_card(state, seat, card)
				end_turn(state)
		"seven_cancel":
			state["board"] = state["seven"]["snapshot"]
			state["seven"] = null
			state["events"].append({"type": "reset"})
			add_log(state, seat, msg("{0} annule son 7.", ["{p%d}" % seat]))
		"discard":
			play_card(state, seat, a["card"])
			state["lastPlay"] = null
			state["events"].append({"type": "discard", "seat": seat, "count": 1})
			add_log(state, seat, msg("{0} ne peut rien jouer et défausse une carte.", ["{p%d}" % seat]))
			end_turn(state)
		"discard_all":
			var n: int = state["hands"][seat].size()
			state["discard"].append_array(state["hands"][seat])
			state["hands"][seat] = []
			state["events"].append({"type": "discard", "seat": seat, "count": n})
			add_log(state, seat, msg("{0} ne peut rien jouer et défausse sa main ({1} cartes).", ["{p%d}" % seat, str(n)]))
			end_turn(state)
		_:
			return "Coup inconnu."
	state["version"] = int(state["version"]) + 1
	return ""


# ------------------------------------------------------------------ vues envoyées aux clients
static func public_state(state: Dictionary, log_count := 40) -> Dictionary:
	var b: Dictionary = state["board"]
	var controlled := []
	var hand_counts := []
	var exchanged := []
	for s in SEATS:
		controlled.append(controlled_seat(b, s))
		hand_counts.append(state["hands"][s].size())
		exchanged.append(state["exchange"][s] != null)
	var seven = null
	if state["seven"] != null:
		seven = {"card": state["seven"]["card"], "remaining": state["seven"]["remaining"], "used": state["seven"]["used"].duplicate(true)}
	var lines: Array = state["log"]
	return {
		"version": state["version"],
		"phase": state["phase"],
		"dealNo": state["dealNo"],
		"cardsThisDeal": state["cardsThisDeal"],
		"dealer": state["dealer"],
		"turn": state["turn"],
		"pawns": b["pawns"].duplicate(true),
		"fresh": b["fresh"].duplicate(true),
		"controlled": controlled,
		"handCounts": hand_counts,
		"exchanged": exchanged,
		"seven": seven,
		"replay": state["replay"],
		"lastPlay": state["lastPlay"],
		"deckCount": state["deck"].size(),
		"deckSize": deck_size(state["options"]),
		"discardCount": state["discard"].size(),
		"winner": state["winner"],
		"options": state["options"].duplicate(),
		"events": state["events"],
		"log": lines.slice(maxi(0, lines.size() - log_count)),
	}


static func private_state(state: Dictionary, seat: int) -> Dictionary:
	return {
		"seat": seat,
		"hand": sort_hand(state["hands"][seat]),
		"exchangeCard": state["exchange"][seat],
		"received": state["received"][seat],
		"drawn": state["drawn"][seat],
		"actions": legal_actions(state, seat),
	}
