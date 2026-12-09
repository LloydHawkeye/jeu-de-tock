## Tests des règles (scripts/host/engine.gd) et des bots (scripts/host/bot.gd).
##
##   godot --headless --path godot -s res://tests/rules_check.gd
##
## Chaque test vérifie un point des règles (REGLES.md) ou un choix des bots ; les derniers jouent des parties
## complètes (bots de tous niveaux, coups au hasard, toutes les options) et vérifient à chaque coup que personne
## n'est jamais bloqué sans coup et que le plateau et le paquet restent cohérents.
extends SceneTree

const E = preload("res://scripts/host/engine.gd")
const Bot = preload("res://scripts/host/bot.gd")
const BASE := E.BASE
const HOME := E.HOME

var _test := ""
var _fails := 0
var _checks := 0


func _init() -> void:
	var t0 := Time.get_ticks_msec()
	var tests := [
		["géométrie : 72 cases, pieu 2 cases avant la case départ", t_geometrie],
		["As/Roi sortent un pion sur la case départ, protégé", t_sortie],
		["on ne sort pas si un de ses pions est déjà sur la case départ", t_sortie_occupee],
		["sortir mange le pion adverse posé sur notre case départ", t_sortie_mange],
		["déplacement normal : saute les pions, mange à l'arrivée (adversaire et partenaire)", t_deplacement],
		["on peut s'arrêter sur son propre pion : il est mangé", t_propre_pion],
		["le 7 se joue en entier, même pour rentrer le dernier pion de l'équipe", t_sept_entier_fin],
		["un pion fraîchement sorti bloque tout le monde et ne peut pas être mangé", t_protege_bloque],
		["la protection disparaît dès que le pion a bougé, même s'il revient", t_protection_perdue],
		["entrée en maison au compte exact (pieu 2 cases avant le départ)", t_maison_compte],
		["pas de saut dans la maison : si la maison bloque, le pion continue sur l'anneau", t_maison_bloquee],
		["maison au choix : on peut aussi passer devant et continuer sur la piste", t_maison_au_choix],
		["7 réparti : un pas qui peut rentrer à la maison peut aussi passer devant", t_sept_piste],
		["le 4 recule, jamais dans la maison, et pas depuis la maison", t_quatre],
		["Valet : échange avec un autre pion, pas les protégés, pas maison/enclos", t_valet],
		["le 7 mange tous les pions sur son passage (y compris son équipe)", t_sept_mange_tout],
		["option : le 7 épargne son équipe", t_sept_epargne],
		["Valet : son propre pion protégé peut partir par un échange, jamais vers un pion protégé", t_valet_protege],
		["le Valet n'échange jamais deux de ses propres pions (ancienne option retirée)", t_valet_siens],
		["option « le Valet avance de 11 » : désactivée par défaut ; échanger ou avancer de 11", t_valet_onze],
		["option « le 5 » : ses pions (défaut), n'importe quel pion, ou seulement ceux des autres", t_cinq],
		["règle classique : le Roi mange tout sur son passage, le 7 seulement à l'arrivée", t_roi_mangeur],
		["règle classique : le Roi épargne son équipe si la table le décide", t_roi_epargne],
		["le 7 ne franchit pas un pion protégé", t_sept_protege],
		["le 7 doit être joué en entier, sinon il est injouable", t_sept_injouable],
		["7 réparti : chaque étape garantit qu'on peut finir, et l'annulation restaure", t_sept_etapes],
		["7 : le reste passe aux pions du partenaire quand on vient de tout rentrer", t_sept_partenaire],
		["joueur bloqué : toute la main (défaut) seulement s'il ne peut plus jouer de la donne ; une carte (option)", t_bloque],
		["un joueur qui a tout rentré joue les pions de son partenaire", t_joue_partenaire],
		["victoire quand les 8 pions de l'équipe sont rentrés", t_victoire],
		["le même donneur distribue tout le paquet ; il change quand on rebat, le joueur à sa gauche commence", t_donneur],
		["donnes 5-4-4 (règle classique), échange avec le partenaire", t_donnes_classiques],
		["option « toujours 5 cartes » : donnes de 5, 5 puis 3 avec les cartes restantes", t_donnes_cinq],
		["le bot propose toujours un coup légal et l'échange donne une carte de sa main", t_bot_legal],
		["échange du bot : un partenaire coincé reçoit l'As ou le Roi, même le seul", t_echange_sortie],
		["échange du bot : coincé lui-même, il garde sa seule carte de sortie si le partenaire peut jouer", t_echange_garde],
		["échange du bot : il donne la carte qui fait rentrer un pion du partenaire", t_echange_rentre],
		["échange du bot : partenaire coincé et pas de carte de sortie, il prépare la suite avec le 4", t_echange_quatre],
		["échange du bot : un 7 au partenaire qui a deux adversaires juste devant lui", t_echange_sept],
		["échange du bot : la carte qui fait tomber pile sur un adversaire", t_echange_pile],
		["échange du bot : pas de 7 au partenaire coincé, même avec des adversaires devant sa case départ", t_echange_pas_sept],
		["échange du bot : il garde son 7 quand il ne sert à rien de spécial au partenaire", t_echange_garde_sept],
		["échange du bot : un 4 au partenaire qui vient de sortir un pion", t_echange_quatre_sorti],
		["jokers : option de la table, paquet de 54 cartes", t_jokers_option],
		["joker : sortir un pion ou avancer de 18, puis piocher une carte et rejouer", t_joker_pioche],
		["joker : « Rejouer plus tard » garde les cartes, jouées seul en fin de donne", t_joker_plus_tard],
		["joker : un 7 joué en rejouant peut être annulé sans perdre « Rejouer plus tard »", t_joker_sept_annule],
		["joker : le bot rejoue un bon coup, sinon il garde ses cartes pour plus tard", t_joker_bot],
		["joker : le partenaire coincé reçoit l'As ou le Roi avant le joker, le joker s'il est seul", t_joker_echange],
		["niveaux des bots : coups toujours légaux, et le fort bat nettement le facile", t_niveaux],
		["parties complètes bot contre bot (invariants à chaque coup)", t_parties_bots],
		["jokers : parties complètes bot contre bot, chaque joker pioche bien une carte", t_parties_jokers],
		["parties au hasard, toutes options : jamais de joueur sans coup ni de bot sans plan", t_parties_hasard],
	]
	for t in tests:
		_test = t[0]
		var before := _fails
		var t1 := Time.get_ticks_msec()
		(t[1] as Callable).call()
		var ms := Time.get_ticks_msec() - t1
		print("%s %s%s" % ["ok  " if _fails == before else "ÉCHEC", _test, "  (%d ms)" % ms if ms >= 500 else ""])
	print("Règles et bots (GDScript) : %d tests, %d vérifications, %d échec(s) (%d ms)" % [
		tests.size(), _checks, _fails, Time.get_ticks_msec() - t0])
	quit(0 if _fails == 0 else 1)


# ------------------------------------------------------------------ vérifications
func ok(cond: bool, what := "") -> bool:
	_checks += 1
	if not cond:
		_fails += 1
		printerr("  [%s] échec%s" % [_test, " : " + what if what != "" else ""])
	return cond


func eq(got, want, what := "") -> bool:
	_checks += 1
	if typeof(got) != typeof(want) or got != want:
		_fails += 1
		printerr("  [%s] %sobtenu %s, attendu %s" % [_test, what + " : " if what != "" else "", var_to_str(got), var_to_str(want)])
		return false
	return true


func apply(st: Dictionary, seat: int, key: String) -> void:
	var err := E.apply_action(st, seat, key)
	ok(err == "", "coup %s refusé : %s" % [key, err])


# ------------------------------------------------------------------ outils
## Partie en phase de jeu, plateau vide, au tour de `turn`, avec les mains données. Ces tests de règles ont été
## écrits pour la variante « le 7 mange tout » ; la règle classique (le Roi mange tout, par défaut dans le jeu)
## est testée à part, avec eater: "K".
func setup(hands := [[], [], [], []], turn := 0, options := {}) -> Dictionary:
	var o := {"eater": "7"}
	o.merge(options, true)
	var st := E.create_game(o, 1, 3)
	st["board"] = E.new_board()
	var hs := []
	for h in hands:
		hs.append(h.duplicate())
	st["hands"] = hs
	st["phase"] = "play"
	st["turn"] = turn
	st["exchange"] = [null, null, null, null]
	return st


## Phase d'échange avec des mains choisies et un plateau construit à la main.
func exchange_setup(hands: Array) -> Dictionary:
	var st := setup(hands)
	st["phase"] = "exchange"
	st["turn"] = null
	return st


func place(st: Dictionary, s: int, i: int, pos: int, fresh := false) -> void:
	st["board"]["pawns"][s][i] = pos
	st["board"]["fresh"][s][i] = fresh


func pos(st: Dictionary, s: int, i: int) -> int:
	return int(st["board"]["pawns"][s][i])


func ab(s: int, r: int) -> int:
	return posmod(E.start_of(s) + r, E.TRACK)


func legal(st: Dictionary, seat := -1) -> Array:
	return E.legal_actions(st, int(st["turn"]) if seat < 0 else seat)


func keys(st: Dictionary, seat := -1) -> Array:
	var out := []
	for a in legal(st, seat):
		out.append(a["key"])
	return out


func sorted(arr: Array) -> Array:
	var c := arr.duplicate()
	c.sort()
	return c


## Premier coup légal qui vérifie `pred` ({} : aucun).
func find(st: Dictionary, pred: Callable, seat := -1) -> Dictionary:
	for a in legal(st, seat):
		if pred.call(a):
			return a
	return {}


static func pawn_of(a: Dictionary) -> Array:
	return a.get("pawn", [-1, -1])


static func pairs(acts: Array) -> Array:
	var out := []
	for a in acts:
		out.append("%d.%d>%d.%d" % [a["pawn"][0], a["pawn"][1], a["with"][0], a["with"][1]])
	return out


static func by_type(acts: Array, type: String) -> Array:
	return acts.filter(func(a): return a["type"] == type)


func reset_pawns(st: Dictionary) -> void:
	st["board"]["pawns"] = [[BASE, BASE, BASE, BASE], [BASE, BASE, BASE, BASE], [BASE, BASE, BASE, BASE], [BASE, BASE, BASE, BASE]]


func card_total(st: Dictionary) -> int:
	var n: int = st["deck"].size() + st["discard"].size()
	for h in st["hands"]:
		n += h.size()
	return n


## Suite pseudo-aléatoire reproductible (même formule pour chaque partie d'un test).
static func lcg(seed_value: int, modulo := 4294967296) -> Callable:
	var r := {"v": seed_value}
	return func() -> float:
		r["v"] = (int(r["v"]) * 1103515245 + 12345) % modulo
		return float(r["v"]) / float(modulo)


## Cohérence du plateau et du paquet après un coup ; false (et un message) au premier problème.
func invariants(st: Dictionary) -> bool:
	var seen := {}
	for s in 4:
		var homes := {}
		for i in 4:
			var p := pos(st, s, i)
			if not (p == BASE or E.is_track(p) or (p >= HOME and p < HOME + 4)):
				return ok(false, "position invalide %d" % p)
			if E.is_track(p):
				if seen.has(p):
					return ok(false, "deux pions sur la case %d" % p)
				seen[p] = true
			if E.is_home(p):
				if homes.has(p):
					return ok(false, "deux pions sur la même case de maison")
				homes[p] = true
			if st["board"]["fresh"][s][i] and p != E.start_of(s):
				return ok(false, "pion protégé hors de sa case départ")
	if card_total(st) != E.deck_size(st["options"]):
		return ok(false, "cartes perdues ou dupliquées : %d au lieu de %d" % [card_total(st), E.deck_size(st["options"])])
	return true


## Joue une donne entière (échange, puis chacun joue ou défausse) ; renvoie sa taille, son donneur et qui a commencé.
func play_deal(st: Dictionary) -> Dictionary:
	var deal := {"size": st["cardsThisDeal"], "dealer": st["dealer"]}
	for s in 4:
		E.choose_exchange(st, s, st["hands"][s][0])
	deal["starter"] = st["turn"]
	var deal_no: int = st["dealNo"]
	while st["dealNo"] == deal_no:
		reset_pawns(st)
		var acts := legal(st)
		var pick: Dictionary = acts[0]
		for a in acts:
			if a["type"] == "discard_all":
				pick = a
		apply(st, int(st["turn"]), pick["key"])
	return deal


static func field(arr: Array, k: String) -> Array:
	return arr.map(func(d): return d[k])


# ------------------------------------------------------------------ règles
func t_geometrie() -> void:
	eq(E.TRACK, 72)
	eq(E.pieu_of(0), 70)
	eq(E.pieu_of(1), 16)
	eq(E.start_of(2), 36)


func t_sortie() -> void:
	var st := setup([["AS"], [], [], []])
	var a := find(st, func(x): return x["type"] == "enter")
	if not ok(not a.is_empty(), "pas de sortie"):
		return
	apply(st, 0, a["key"])
	eq(pos(st, 0, 0), 0)
	eq(st["board"]["fresh"][0][0], true)


func t_sortie_occupee() -> void:
	var st := setup([["KS"], [], [], []])
	place(st, 0, 0, 0, true)
	ok(not keys(st).any(func(k): return k.begins_with("enter")))


func t_sortie_mange() -> void:
	var st := setup([["AH"], [], [], []])
	place(st, 1, 0, 0)
	var a := find(st, func(x): return x["type"] == "enter")
	eq(a.get("captures"), [[1, 0]])
	apply(st, 0, a["key"])
	eq(pos(st, 1, 0), BASE)


func t_deplacement() -> void:
	var st := setup([["8S"], [], [], []])
	place(st, 0, 0, 10)
	place(st, 1, 0, 12) # sauté
	place(st, 2, 0, 18) # partenaire sur la case d'arrivée
	var a := find(st, func(x): return x["type"] == "move")
	eq(a.get("to"), 18)
	eq(a.get("captures"), [[2, 0]])
	apply(st, 0, a["key"])
	eq(pos(st, 1, 0), 12)
	eq(pos(st, 2, 0), BASE)


func t_propre_pion() -> void:
	var st := setup([["3S"], [], [], []])
	place(st, 0, 0, 10)
	place(st, 0, 1, 13)
	var a := find(st, func(x): return x["type"] == "move" and pawn_of(x)[1] == 0)
	eq(a.get("captures"), [[0, 1]])
	apply(st, 0, a["key"])
	eq(pos(st, 0, 1), BASE)
	eq(pos(st, 0, 0), 13)


func t_sept_entier_fin() -> void:
	var st := setup([["7S"], [], [], []])
	for i in 4:
		place(st, 2, i, HOME + i) # partenaire : tout rentré
	place(st, 0, 1, HOME + 1)
	place(st, 0, 2, HOME + 2)
	place(st, 0, 3, HOME + 3)
	place(st, 0, 0, 66) # 5 pas pour rentrer dans la dernière case libre : il en resterait 2
	var sevens := by_type(legal(st, 0), "seven")
	ok(sevens.size() > 0, "aucun 7")
	ok(sevens.all(func(a): return a["steps"] == 7), str(field(sevens, "key")))


func t_protege_bloque() -> void:
	var st := setup([["5S", "4S"], [], [], []])
	place(st, 1, 0, E.start_of(1), true) # case 18, protégé
	place(st, 0, 0, 15)
	ok(not keys(st).has("move|5S|0.0"), "passer par-dessus est interdit")
	place(st, 0, 0, 13)
	ok(not keys(st).has("move|5S|0.0"), "atterrir dessus est interdit")
	place(st, 0, 0, 20)
	ok(not keys(st).has("move|4S|0.0"), "reculer par-dessus est interdit")


func t_protection_perdue() -> void:
	var st := setup([["4S"], [], [], ["8S"]], 3)
	place(st, 0, 0, 4) # pion rouge sur la case 4… qui recule sur sa case départ
	st["turn"] = 0
	apply(st, 0, "move|4S|0.0")
	eq(pos(st, 0, 0), 0)
	eq(st["board"]["fresh"][0][0], false)
	place(st, 3, 0, 66)
	st["turn"] = 3
	var a := find(st, func(x): return x["type"] == "move", 3)
	eq(a.get("to"), 2, "Vert passe par-dessus le pion rouge non protégé")


func t_maison_compte() -> void:
	var st := setup([["3S", "6H", "8D"], [], [], []])
	place(st, 0, 0, ab(0, 68)) # après un 4 à reculons depuis la case départ
	var k := func(c: String) -> Dictionary: return find(st, func(x): return x["card"] == c)
	eq(k.call("3S").get("to"), HOME + 0)
	eq(k.call("6H").get("to"), HOME + 3)
	eq(k.call("8D").get("to"), ab(0, 4), "le 8 dépasse la maison et refait un tour")


func t_maison_bloquee() -> void:
	var st := setup([["2S"], [], [], []])
	place(st, 0, 0, E.pieu_of(0))
	place(st, 0, 1, HOME + 0)
	eq(find(st, func(x): return pawn_of(x)[1] == 0).get("to"), ab(0, 72)) # case départ (relative 0)
	eq(find(st, func(x): return pawn_of(x)[1] == 1).get("to"), HOME + 2)


func t_maison_au_choix() -> void:
	var st := setup([["3S"], [], [], []])
	place(st, 0, 0, ab(0, 68)) # 2 cases avant le pieu : le 3 tombe pile dans la maison
	eq(sorted(keys(st)), ["move|3S|0.0", "move|3S|0.0|piste"])
	eq(find(st, func(a): return a["key"] == "move|3S|0.0").get("to"), HOME)
	var by_track := find(st, func(a): return a["key"] == "move|3S|0.0|piste")
	eq(by_track.get("to"), ab(0, 71))
	ok(str(by_track.get("label", "")).contains("passe devant sa maison"), str(by_track.get("label")))
	apply(st, 0, "move|3S|0.0|piste")
	eq(pos(st, 0, 0), ab(0, 71))
	ok(st["log"].any(func(l): return str(l["text"]).contains("avance de 3 en passant devant sa maison")), "journal")
	# Maison bloquée au compte : un seul coup possible, sur la piste.
	var st2 := setup([["3S"], [], [], []])
	place(st2, 0, 0, ab(0, 68))
	place(st2, 0, 1, HOME) # première case de la maison occupée…
	place(st2, 0, 2, HOME + 3) # …et ce pion ne peut pas avancer de 3 dans la maison
	eq(keys(st2), ["move|3S|0.0"])
	eq(find(st2, func(a): return a["key"] == "move|3S|0.0").get("to"), ab(0, 71))


func t_sept_piste() -> void:
	var st := setup([["7S"], [], [], []])
	place(st, 0, 0, ab(0, 68))
	place(st, 0, 1, ab(0, 20))
	var ks := keys(st)
	ok(ks.has("seven|7S|0.0|3"), "entrer dans la maison avec 3 pas")
	ok(ks.has("seven|7S|0.0|3|piste"), "ou passer devant avec 3 pas")
	apply(st, 0, "seven|7S|0.0|3|piste")
	eq(pos(st, 0, 0), ab(0, 71))
	eq(st["seven"]["remaining"], 4)
	apply(st, 0, "seven|7S|0.1|4")
	eq(pos(st, 0, 1), ab(0, 24))
	eq(st["seven"], null)


func t_quatre() -> void:
	var st := setup([["4C"], [], [], []])
	place(st, 0, 0, 0, true)
	place(st, 0, 1, HOME + 1)
	var acts := legal(st, 0)
	eq(acts.size(), 1)
	eq(acts[0].get("to"), 68)


func t_valet() -> void:
	var st := setup([["JS"], [], [], []])
	place(st, 0, 0, 5)
	place(st, 0, 1, 7)
	place(st, 1, 0, 30)
	place(st, 2, 0, E.start_of(2), true) # protégé
	place(st, 2, 1, 40) # partenaire : jamais échangé
	place(st, 3, 0, HOME + 3) # maison
	var acts := legal(st, 0)
	eq(sorted(pairs(acts)), ["0.0>1.0", "0.1>1.0"])
	apply(st, 0, acts[0]["key"])
	eq(pos(st, 1, 0), 5)
	eq(pos(st, 0, 0), 30)


func t_sept_mange_tout() -> void:
	var st := setup([["7S"], ["2C"], [], []])
	place(st, 0, 0, 10)
	place(st, 1, 0, 12)
	place(st, 2, 0, 14)
	place(st, 0, 1, 17) # son propre pion, sur la case d'arrivée
	var a := find(st, func(x): return x["type"] == "seven" and pawn_of(x)[1] == 0 and x["steps"] == 7)
	eq(a.get("captures"), [[1, 0], [2, 0], [0, 1]])
	apply(st, 0, a["key"])
	eq(pos(st, 0, 0), 17)
	eq([pos(st, 1, 0), pos(st, 2, 0), pos(st, 0, 1)], [BASE, BASE, BASE])
	eq(st["turn"], 1)
	eq(st["hands"][0], [])


func t_sept_epargne() -> void:
	var st := setup([["7S"], [], [], []], 0, {"sevenEatsTeam": false})
	place(st, 0, 0, 10)
	place(st, 1, 0, 12)
	place(st, 2, 0, 14)
	eq(find(st, func(x): return pawn_of(x)[1] == 0 and x.get("steps") == 7).get("captures"), [[1, 0]])


func t_valet_protege() -> void:
	var st := setup([["JS"], ["2C"], [], []])
	place(st, 0, 0, E.start_of(0), true) # mon pion vient de sortir (protégé)
	place(st, 1, 0, 30) # adversaire
	place(st, 3, 0, E.start_of(3), true) # adversaire protégé : jamais visé
	eq(pairs(legal(st, 0)), ["0.0>1.0"])
	apply(st, 0, legal(st, 0)[0]["key"])
	# Échangés, et plus protégés ni l'un ni l'autre.
	eq([pos(st, 0, 0), pos(st, 1, 0)], [30, E.start_of(0)])
	eq([st["board"]["fresh"][0][0], st["board"]["fresh"][1][0]], [false, false])


func t_valet_siens() -> void:
	# Le Valet n'échange jamais deux de ses propres pions (l'ancienne règle de table swapOwn n'existe plus) : sans
	# autre pion sur la piste, il ne peut pas se jouer.
	var st := setup([["JS"], ["2C"], [], []], 0, {"swapOwn": true})
	place(st, 0, 0, 5)
	place(st, 0, 1, 7)
	eq(keys(st), ["discard|JS"])
	eq(E.normalize_options({"swapOwn": true}).has("swapOwn"), false)


func t_valet_onze() -> void:
	var table := func(options: Dictionary) -> Dictionary:
		var s := setup([["JS"], ["2C"], [], []], 0, options)
		place(s, 0, 0, 5)
		place(s, 1, 0, 16) # adversaire, pile 11 cases plus loin
		return s
	# Par défaut (option désactivée) : le Valet ne fait qu'échanger.
	var st0: Dictionary = table.call({})
	ok(not legal(st0, 0).any(func(a): return a["type"] == "move"), "pas de +11 par défaut")
	eq(pairs(legal(st0, 0)), ["0.0>1.0"])
	# Option jackMove : échanger, ou avancer de 11 (ici en mangeant l'adversaire à l'arrivée).
	var st: Dictionary = table.call({"jackMove": true})
	ok(legal(st, 0).any(func(a): return a["type"] == "swap"), "l'échange reste possible")
	var mv := find(st, func(x): return x["type"] == "move")
	eq([mv.get("steps"), mv.get("to"), mv.get("captures")], [11, 16, [[1, 0]]])
	apply(st, 0, mv["key"])
	eq([pos(st, 0, 0), pos(st, 1, 0)], [16, BASE])
	eq(st["turn"], 1)
	ok(str(st["log"][-1]["text"]).contains("Valet : avance de 11"), str(st["log"][-1]["text"]))
	# Sans adversaire à échanger, le Valet se joue quand même en avançant de 11.
	var st2 := setup([["JS"], ["2C"], [], []], 0, {"jackMove": true})
	place(st2, 0, 0, 5)
	eq(keys(st2), ["move|JS|0.0"])
	# Un pion protégé sur le chemin bloque le +11 comme n'importe quelle carte.
	var st3 := setup([["JS"], ["2C"], [], []], 0, {"jackMove": true})
	place(st3, 0, 0, 10)
	place(st3, 1, 0, E.start_of(1), true)
	ok(not legal(st3, 0).any(func(a): return a["type"] == "move"), "bloqué par le pion protégé en %d" % E.start_of(1))


func t_cinq() -> void:
	var table := func(five: String) -> Dictionary:
		var st := setup([["5S"], ["2C"], [], []], 0, {"fiveMove": five} if five != "" else {})
		place(st, 0, 0, 5) # le mien
		place(st, 1, 0, 20) # adversaire
		place(st, 2, 0, 40) # partenaire
		place(st, 3, 0, 25) # adversaire, 5 cases devant le pion bleu
		return st
	var movers := func(st: Dictionary) -> Array:
		var out := []
		for a in legal(st, 0):
			if a["type"] == "move":
				out.append("%d.%d" % [pawn_of(a)[0], pawn_of(a)[1]])
		out.sort()
		return out
	# Par défaut : le 5 n'avance que ses propres pions.
	eq(movers.call(table.call("")), ["0.0"])
	eq(E.normalize_options({})["fiveMove"], "own")
	eq(E.normalize_options({"fiveMove": "n'importe"})["fiveMove"], "own")
	# N'importe quel pion : le mien, le partenaire, les adversaires.
	eq(movers.call(table.call("any")), ["0.0", "1.0", "2.0", "3.0"])
	# Seulement ceux des autres : jamais le mien.
	var st: Dictionary = table.call("others")
	eq(movers.call(st), ["1.0", "2.0", "3.0"])
	# Le pion bleu avancé de 5 mange le vert à l'arrivée ; le tour passe, le journal dit à qui est le pion.
	var a := find(st, func(x): return x["type"] == "move" and pawn_of(x) == [1, 0])
	eq(a.get("captures"), [[3, 0]])
	apply(st, 0, a["key"])
	eq([pos(st, 1, 0), pos(st, 3, 0)], [25, BASE])
	eq(st["turn"], 1)
	ok(str(st["log"][-1]["text"]).contains("pion de"), str(st["log"][-1]["text"]))
	# Ses 4 pions rentrés, on joue ceux du partenaire : « les autres », ce sont alors seulement les adversaires.
	var st2 := setup([["5S"], ["2C"], [], []], 0, {"fiveMove": "others"})
	for i in 4:
		place(st2, 0, i, HOME + i)
	place(st2, 1, 0, 20)
	place(st2, 2, 0, 40)
	eq(movers.call(st2), ["1.0"])
	# Un pion protégé sur sa case départ peut être poussé : il perd sa protection.
	var st3 := setup([["5S"], ["2C"], [], []], 0, {"fiveMove": "any"})
	place(st3, 1, 0, E.start_of(1), true)
	var p := find(st3, func(x): return x["type"] == "move" and pawn_of(x) == [1, 0])
	eq(p.get("to"), E.start_of(1) + 5)
	apply(st3, 0, p["key"])
	eq(st3["board"]["fresh"][1][0], false)
	# Un pion adverse juste avant sa maison : on choisit de le faire rentrer, ou de le faire passer devant.
	var st4 := setup([["5S"], ["2C"], [], []], 0, {"fiveMove": "others"})
	place(st4, 1, 0, posmod(E.pieu_of(1) - 2, 72))
	var ks := keys(st4)
	ok(ks.has("move|5S|1.0") and ks.has("move|5S|1.0|piste"), str(ks))
	# Aucun pion sur la piste mais un 5 en main : pas « toute la main défaussée » (le 5 servira peut-être plus tard).
	eq(keys(setup([["5S", "9C"], ["2C"], [], []], 0, {"fiveMove": "any"})), ["discard|5S", "discard|9C"])
	eq(keys(setup([["5S", "9C"], ["2C"], [], []], 0, {})), ["discard_all"])


func t_roi_mangeur() -> void:
	var layout := func(options: Dictionary) -> Dictionary:
		var s := setup([["KS", "7S"], ["2C"], [], []], 0, options)
		place(s, 0, 0, 10)
		place(s, 1, 0, 12) # adversaire
		place(s, 2, 0, 14) # partenaire
		place(s, 0, 1, 23) # son propre pion, sur la case d'arrivée du Roi (10 + 13)
		return s
	var is_king := func(x): return x["card"] == "KS" and pawn_of(x)[1] == 0
	# Variante du 7 : le Roi ne mange qu'à l'arrivée (ici son propre pion).
	eq(find(layout.call({}), is_king).get("captures"), [[0, 1]])
	var st: Dictionary = layout.call({"eater": "K"})
	var k := find(st, is_king)
	eq(k.get("captures"), [[1, 0], [2, 0], [0, 1]])
	# Le 7 saute les pions et ne mange qu'à l'arrivée de chaque pion.
	eq(find(st, func(x): return x["type"] == "seven" and pawn_of(x)[1] == 0 and x["steps"] == 7).get("captures"), [])
	var s2 := find(st, func(x): return x["type"] == "seven" and pawn_of(x)[1] == 0 and x["steps"] == 2)
	eq(s2.get("captures"), [[1, 0]])
	# Divisible entre pions différents : un pion déjà avancé par ce 7 ne reçoit pas d'autre part.
	apply(st, 0, s2["key"])
	eq(pos(st, 1, 0), BASE)
	ok(not legal(st, 0).any(func(a): return a["type"] == "seven" and pawn_of(a)[1] == 0), "le pion 0 a déjà avancé")
	ok(legal(st, 0).any(func(a): return a["type"] == "seven" and pawn_of(a)[1] == 1 and a["steps"] == 5), "5 pas pour le pion 1")
	# Le Roi mange tout sur son passage, puis se pose sur la case d'arrivée.
	var st2: Dictionary = layout.call({"eater": "K"})
	apply(st2, 0, k["key"])
	eq(pos(st2, 0, 0), 23)
	eq([pos(st2, 1, 0), pos(st2, 2, 0), pos(st2, 0, 1)], [BASE, BASE, BASE])


func t_roi_epargne() -> void:
	var st := setup([["KS"], [], [], []], 0, {"eater": "K", "sevenEatsTeam": false})
	place(st, 0, 0, 10)
	place(st, 1, 0, 12)
	place(st, 2, 0, 14)
	var k := find(st, func(x): return x["card"] == "KS" and pawn_of(x)[1] == 0)
	eq(k.get("captures"), [[1, 0]])
	eq(k.get("to"), 23)


func t_sept_protege() -> void:
	var st := setup([["7S"], [], [], []])
	place(st, 0, 0, 15)
	place(st, 1, 0, 18, true)
	# 1 ou 2 pas laisseraient un reste injouable, 3+ franchiraient le pion protégé ⇒ 7 injouable.
	ok(find(st, func(x): return x["type"] == "seven").is_empty(), "aucun 7")
	eq(keys(st), ["discard|7S"])


func t_sept_injouable() -> void:
	# Défausse d'une seule carte, pour voir que c'est bien le 7 qui est injouable.
	var st := setup([["7S"], [], [], []], 0, {"blockedHand": "one"})
	place(st, 0, 0, HOME + 0) # ne peut faire que 3 pas au maximum
	eq(keys(st), ["discard|7S"])


func t_sept_etapes() -> void:
	var st := setup([["7S", "2C"], [], [], []])
	place(st, 0, 0, 10)
	place(st, 0, 1, HOME + 1) # peut faire 1 ou 2 pas
	ok(by_type(legal(st, 0), "seven").any(func(a): return a["pawn"][1] == 1 and a["steps"] == 2), "2 pas pour le pion 1")
	apply(st, 0, "seven|7S|0.1|2")
	eq(st["seven"]["remaining"], 5)
	eq(keys(st, 0), ["seven|7S|0.0|5", "seven_cancel"])
	apply(st, 0, "seven_cancel")
	eq(st["seven"], null)
	eq(pos(st, 0, 1), HOME + 1)
	eq(st["turn"], 0)
	ok(st["hands"][0].has("7S"), "le 7 revient dans la main")
	ok(not keys(st).has("seven|7S|0.0|3"), "le reste (4) ne pourrait pas être joué")
	apply(st, 0, "seven|7S|0.0|5")
	eq(st["seven"]["remaining"], 2)
	ok(E.apply_action(st, 0, "seven|7S|0.1|1") != "", "1 pas sur 2 : refusé")
	apply(st, 0, "seven|7S|0.1|2")
	eq(st["seven"], null)
	eq(pos(st, 0, 0), 15)
	eq(pos(st, 0, 1), HOME + 3)
	eq(st["turn"], 0, "il lui reste le 2 : il rejoue (les autres n'ont pas de cartes)")


func t_sept_partenaire() -> void:
	var st := setup([["7H"], [], [], []])
	place(st, 0, 0, HOME + 3)
	place(st, 0, 1, HOME + 2)
	place(st, 0, 2, HOME + 1)
	place(st, 0, 3, E.pieu_of(0)) # 1 pas pour la case maison 1
	place(st, 2, 0, 40)
	var a := find(st, func(x): return pawn_of(x) == [0, 3])
	eq(a.get("steps"), 1)
	apply(st, 0, a["key"])
	var nxt := by_type(legal(st, 0), "seven")
	ok(nxt.size() > 0 and nxt.all(func(x): return x["pawn"][0] == 2), "on joue maintenant le pion jaune")
	apply(st, 0, nxt.filter(func(x): return x["steps"] == 6)[0]["key"])
	eq(pos(st, 2, 0), 46)


func t_bloque() -> void:
	# Option « une carte » : il défausse une carte à chaque tour.
	var st := setup([["5S", "9H"], ["2C"], [], []], 0, {"blockedHand": "one"})
	eq(keys(st), ["discard|5S", "discard|9H"])
	apply(st, 0, "discard|9H")
	eq(st["hands"][0], ["5S"])
	eq(st["turn"], 1)
	# Par défaut : aucun pion sur la piste et pas de quoi sortir, il ne jouera plus de la donne, il défausse tout.
	var st2 := setup([["5S", "9H"], ["2C"], [], []])
	eq(st2["options"]["blockedHand"], "all")
	eq(keys(st2), ["discard_all"])
	apply(st2, 0, "discard_all")
	eq(st2["hands"][0], [])
	# Seulement gêné un moment (le pion protégé de sa partenaire lui barre la route) : une seule carte.
	var st3 := setup([["5S"], ["2C"], [], []], 0, {"blockedHand": "all"})
	place(st3, 0, 0, E.start_of(2) - 2)
	place(st3, 2, 0, E.start_of(2), true)
	eq(keys(st3), ["discard|5S"])
	# Fin de partie : il a tout rentré et joue les pions de sa partenaire (encore à l'enclos). Elle a un Roi et
	# peut en sortir un entre-temps → une seule carte.
	var st4 := setup([["5S"], ["2C"], ["KH", "3D"], []], 0, {"blockedHand": "all"})
	for i in 4:
		place(st4, 0, i, HOME + i)
	eq(keys(st4), ["discard|5S"])
	# Ni l'un ni l'autre n'a de quoi sortir un pion (ni As, ni Roi, ni joker) : la donne est finie pour eux, il
	# défausse toute sa main.
	var st4b := setup([["5S", "8C"], ["2C"], ["3D", "QH"], []], 0, {"blockedHand": "all"})
	for i in 4:
		place(st4b, 0, i, HOME + i)
	eq(keys(st4b), ["discard_all"])
	# Sa partenaire a tout rentré et peut sortir ses pions à lui avec son joker : une seule carte.
	var st5 := setup([["5S"], ["2C"], ["JKR"], []], 0, {"blockedHand": "all", "jokers": true})
	for i in 4:
		place(st5, 2, i, HOME + i)
	eq(keys(st5), ["discard|5S"])
	# Elle n'a rien pour sortir un pion non plus : toute la main.
	var st5b := setup([["5S"], ["2C"], ["9H"], []], 0, {"blockedHand": "all"})
	for i in 4:
		place(st5b, 2, i, HOME + i)
	eq(keys(st5b), ["discard_all"])
	# Option « une carte » : toujours une seule carte, même là.
	var st5c := setup([["5S"], ["2C"], ["9H"], []], 0, {"blockedHand": "one"})
	for i in 4:
		place(st5c, 2, i, HOME + i)
	eq(keys(st5c), ["discard|5S"])


func t_joue_partenaire() -> void:
	var st := setup([["KS"], [], [], []])
	for i in 4:
		place(st, 0, i, HOME + i)
	var a := find(st, func(x): return x["type"] == "enter")
	eq(a.get("pawn"), [2, 0])
	apply(st, 0, a["key"])
	eq(pos(st, 2, 0), E.start_of(2))


func t_victoire() -> void:
	var st := setup([["AS"], ["2S"], ["3S"], ["4S"]])
	for i in 4:
		place(st, 0, i, HOME + i)
	for i in 3:
		place(st, 2, i, HOME + 3 - i)
	place(st, 2, 3, E.pieu_of(2))
	apply(st, 0, "move|AS|2.3")
	eq(st["phase"], "over")
	eq(st["winner"], 0)
	eq(st["turn"], null)


# ------------------------------------------------------------------ donnes
func t_donneur() -> void:
	# Classique : 5, 4, 4 cartes par le même donneur (0), puis paquet rebattu : le joueur 1 distribue, le 2 commence.
	var st := E.create_game({"dealMode": "classic"}, 5, 0)
	var deals := []
	for k in 7:
		deals.append(play_deal(st))
	eq(field(deals, "size"), [5, 4, 4, 5, 4, 4, 5])
	eq(field(deals, "dealer"), [0, 0, 0, 1, 1, 1, 2])
	eq(field(deals, "starter"), [1, 1, 1, 2, 2, 2, 3])
	# Avec les jokers (54 cartes) : les 2 cartes non distribuées sont rebattues avec les autres, même rotation.
	var sj := E.create_game({"dealMode": "classic", "jokers": true}, 6, 3)
	var dj := []
	for k in 4:
		dj.append(play_deal(sj))
	eq(field(dj, "dealer"), [3, 3, 3, 0])
	eq(field(dj, "starter"), [0, 0, 0, 1])


func t_donnes_classiques() -> void:
	var d := E.normalize_options({})
	eq(d, {"blockedHand": "all", "sevenEatsTeam": true, "dealMode": "classic", "jokers": false, "eater": "K", "jackMove": false, "fiveMove": "own"}, "options par défaut")
	eq(E.normalize_options({"eater": "7", "jackMove": true})["eater"], "7")
	eq(E.normalize_options({"eater": "7", "jackMove": true})["jackMove"], true)
	eq(E.normalize_options({"eater": "Q", "jackMove": "oui"})["eater"], "K")
	eq(E.normalize_options({"eater": "Q", "jackMove": "oui"})["jackMove"], false)
	eq(E.normalize_options({"dealMode": "five", "blockedHand": "one"})["dealMode"], "five")
	eq(E.normalize_options({"dealMode": "five", "blockedHand": "one"})["blockedHand"], "one")
	var st := E.create_game({"dealMode": "classic"}, 42, 0)
	eq(st["hands"].map(func(h): return h.size()), [5, 5, 5, 5])
	eq(st["phase"], "exchange")
	var given := [0, 1, 2, 3].map(func(s): return st["hands"][s][0])
	for s in 4:
		E.choose_exchange(st, s, given[s])
	eq(st["phase"], "play")
	eq(st["turn"], 1)
	for s in 4:
		ok(st["hands"][s].has(given[E.partner_of(s)]), "carte reçue du partenaire")
		eq(st["received"][s], given[E.partner_of(s)])
	# Tout le monde défausse jusqu'à la fin de la donne.
	st["options"]["blockedHand"] = "all"
	reset_pawns(st)
	while st["dealNo"] == 1:
		var acts := legal(st)
		var pick: Dictionary = acts[0]
		for a in acts:
			if a["type"] == "discard_all":
				pick = a
		apply(st, int(st["turn"]), pick["key"])
	eq(st["dealer"], 0, "même donneur pour tout le paquet")
	eq(st["hands"].map(func(h): return h.size()), [4, 4, 4, 4])


func t_donnes_cinq() -> void:
	var sf := E.create_game({"dealMode": "five"}, 9, 0)
	var df := []
	for k in 5:
		df.append(play_deal(sf))
	eq(field(df, "dealer"), [0, 0, 0, 1, 1], "le donneur change quand le paquet est rebattu")
	var st := E.create_game({"dealMode": "five"}, 9, 0)
	st["options"]["blockedHand"] = "all"
	var sizes := []
	while sizes.size() < 5:
		sizes.append(st["hands"][0].size())
		eq(E.public_state(st)["cardsThisDeal"], sizes[-1])
		var deal: int = st["dealNo"]
		for s in 4:
			E.choose_exchange(st, s, st["hands"][s][0])
		reset_pawns(st)
		while st["dealNo"] == deal:
			var acts := legal(st)
			var pick: Dictionary = acts[0]
			for a in acts:
				if a["type"] == "discard_all":
					pick = a
			apply(st, int(st["turn"]), pick["key"])
			if card_total(st) != 52:
				eq(card_total(st), 52)
				return
	eq(sizes, [5, 5, 3, 5, 5])


# ------------------------------------------------------------------ bots
func t_bot_legal() -> void:
	var st := E.create_game({}, 7)
	for s in 4:
		var c := Bot.bot_exchange(st, s)
		ok(st["hands"][s].has(c), "carte donnée absente de la main")
		E.choose_exchange(st, s, c)
	var plan := Bot.bot_plan(st, int(st["turn"]))
	ok(plan.size() >= 1, "pas de plan")
	ok(keys(st).has(plan[0]), "coup du bot illégal")


func t_echange_sortie() -> void:
	# Début de partie, personne n'est sorti : le bot (place 0) donne sa seule carte de sortie au partenaire (place 2).
	var st := exchange_setup([["2S", "3H", "KD", "9C", "6S"], [], [], []])
	eq(Bot.bot_exchange(st, 0), "KD")
	# Avec un As et un Roi : il donne l'As et garde le Roi (qui peut aussi avancer de 13).
	st = exchange_setup([["KD", "2S", "AH", "9C", "6S"], [], [], []])
	eq(Bot.bot_exchange(st, 0), "AH")
	# Même chose quand le bot a déjà un pion en jeu.
	st = exchange_setup([["2S", "KD", "9C", "6S", "5H"], [], [], []])
	place(st, 0, 0, ab(0, 20))
	eq(Bot.bot_exchange(st, 0), "KD")


func t_echange_garde() -> void:
	var st := exchange_setup([["2S", "KD", "9C", "6S", "5H"], [], [], []])
	place(st, 2, 0, ab(2, 30))
	ok(Bot.bot_exchange(st, 0) != "KD", "il garde son Roi")


func t_echange_rentre() -> void:
	var st := exchange_setup([["2S", "9D", "5H", "3C", "QS"], [], [], []])
	place(st, 0, 0, ab(0, 20))
	place(st, 2, 0, ab(2, 66)) # 4 cases avant l'entrée de sa maison : le 5 le fait rentrer
	eq(Bot.bot_exchange(st, 0), "5H")


func t_echange_quatre() -> void:
	# Sortir puis reculer de 4 place le pion juste devant sa maison.
	var st := exchange_setup([["2H", "9D", "4S", "3C", "6S"], [], [], []])
	place(st, 0, 0, ab(0, 20))
	eq(Bot.bot_exchange(st, 0), "4S")


func t_echange_sept() -> void:
	var st := exchange_setup([["7H", "2S", "9C", "3D", "6S"], [], [], []])
	place(st, 0, 0, ab(0, 30))
	place(st, 2, 0, ab(2, 20))
	place(st, 1, 0, ab(2, 22)) # deux adversaires 2 et 5 cases devant le partenaire :
	place(st, 3, 0, ab(2, 25)) # le 7 les mange tous les deux
	eq(Bot.bot_exchange(st, 0), "7H")


func t_echange_pile() -> void:
	var st := exchange_setup([["2S", "9C", "6D", "3H", "10S"], [], [], []])
	place(st, 0, 0, ab(0, 30))
	place(st, 2, 0, ab(2, 20))
	place(st, 1, 0, ab(2, 26)) # adversaire 6 cases devant le partenaire
	eq(Bot.bot_exchange(st, 0), "6D")


func t_echange_pas_sept() -> void:
	# Sans pion sorti, il ne pourrait pas jouer ce 7.
	var st := exchange_setup([["7H", "2S", "9C", "3D", "6S"], [], [], []])
	place(st, 0, 0, ab(0, 30))
	place(st, 1, 0, ab(2, 2))
	place(st, 3, 0, ab(2, 5))
	ok(Bot.bot_exchange(st, 0) != "7H", "pas de 7")


func t_echange_garde_sept() -> void:
	var st := exchange_setup([["7H", "2S", "9C", "3D", "6S"], [], [], []])
	place(st, 0, 0, ab(0, 30))
	place(st, 2, 0, ab(2, 30))
	ok(Bot.bot_exchange(st, 0) != "7H", "il garde son 7")


func t_echange_quatre_sorti() -> void:
	# Reculer de 4 depuis la case départ place le pion juste devant sa maison.
	var st := exchange_setup([["2H", "9D", "4S", "3C", "10S"], [], [], []])
	place(st, 0, 0, ab(0, 30))
	place(st, 2, 0, ab(2, 0), true)
	eq(Bot.bot_exchange(st, 0), "4S")


# ------------------------------------------------------------------ jokers
func t_jokers_option() -> void:
	eq(E.normalize_options({})["jokers"], false)
	eq(E.normalize_options({"jokers": true})["jokers"], true)
	eq(E.normalize_options({"jokers": "oui"})["jokers"], false)
	eq(E.full_deck().size(), 52)
	eq(E.full_deck(true).slice(-2), ["JKR", "JKB"])
	var st := E.create_game({"jokers": true}, 3, 0)
	eq(card_total(st), 54)
	eq(E.public_state(st)["deckSize"], 54)
	eq(E.public_state(E.create_game({}, 3))["deckSize"], 52)
	# Les jokers se rangent après le Roi dans la main affichée.
	eq(E.sort_hand(["JKB", "KS", "JKR", "AS"]), ["AS", "KS", "JKR", "JKB"])


func t_joker_pioche() -> void:
	var st := setup([["JKR", "5S"], ["2H"], ["3H"], ["4H"]], 0, {"jokers": true})
	place(st, 0, 0, 10)
	st["deck"].append("9C")
	ok(keys(st).has("enter|JKR"), "le joker sort un pion")
	eq(find(st, func(a): return a["key"] == "move|JKR|0.0").get("to"), 28)
	apply(st, 0, "move|JKR|0.0")
	eq(pos(st, 0, 0), 28)
	eq(st["turn"], 0, "le joker ne termine pas le tour")
	eq(st["replay"], true)
	eq(st["hands"][0], ["5S", "9C"])
	eq(E.private_state(st, 0)["drawn"], "9C")
	eq(E.public_state(st)["replay"], true)
	ok(st["events"].any(func(e): return e["type"] == "draw" and e.get("seat") == 0 and e.get("count") == 1), "pioche annoncée")
	# Rejouer tout de suite (n'importe quelle carte jouable) ou plus tard.
	eq(keys(st), ["move|5S|0.0", "move|9C|0.0", "pass"])
	apply(st, 0, "move|9C|0.0")
	eq(st["replay"], false)
	eq(st["turn"], 1)


func t_joker_plus_tard() -> void:
	var st := setup([["JKB", "5S"], ["2H"], ["3H"], ["4H"]], 0, {"jokers": true})
	place(st, 0, 0, 10)
	for s in [1, 2, 3]:
		place(st, s, 0, ab(s, 5))
	st["deck"].append("9C")
	apply(st, 0, "move|JKB|0.0")
	apply(st, 0, "pass")
	eq(st["replay"], false)
	eq(st["turn"], 1)
	eq(st["hands"][0], ["5S", "9C"])
	for s in [1, 2, 3]:
		apply(st, s, legal(st, s)[0]["key"])
	# Les autres n'ont plus de cartes : Rouge joue les siennes, seul.
	var deal_no: int = st["dealNo"]
	eq(st["turn"], 0)
	apply(st, 0, "move|5S|0.0")
	eq(st["turn"], 0)
	eq(st["phase"], "play")
	apply(st, 0, "move|9C|0.0")
	eq(st["phase"], "exchange")
	eq(st["dealNo"], deal_no + 1)
	eq(st["drawn"], [null, null, null, null])


func t_joker_sept_annule() -> void:
	var st := setup([["JKR", "7S"], ["2H"], ["3H"], ["4H"]], 0, {"jokers": true})
	place(st, 0, 0, 10)
	st["deck"].append("9C")
	apply(st, 0, "enter|JKR")
	eq(pos(st, 0, 1), 0)
	var step := find(st, func(a): return a["type"] == "seven" and a["pawn"][1] == 0 and a["steps"] == 3)
	apply(st, 0, step["key"])
	ok(not keys(st).has("pass"), "au milieu du 7 : le finir ou l'annuler")
	apply(st, 0, "seven_cancel")
	eq(st["replay"], true)
	ok(keys(st).has("pass"), "« Rejouer plus tard » revient")


func t_joker_bot() -> void:
	var st := setup([["4S"], [], [], []], 0, {"jokers": true})
	place(st, 0, 0, ab(0, 40))
	st["replay"] = true
	var half := func() -> float: return 0.5
	eq(Bot.bot_plan(st, 0, "expert", half), ["pass"], "reculer de 4 ne vaut pas la peine")
	st["hands"][0] = ["5S"]
	eq(Bot.bot_plan(st, 0, "expert", half), ["move|5S|0.0"])


func t_joker_echange() -> void:
	var st := exchange_setup([["JKR", "KS", "9C", "2D", "3D"], [], [], []])
	place(st, 0, 0, ab(0, 30))
	eq(Bot.bot_exchange(st, 0), "KS")
	st["hands"][0] = ["JKR", "9C", "2D", "3D", "5D"]
	eq(Bot.bot_exchange(st, 0), "JKR")


# ------------------------------------------------------------------ parties complètes
func t_niveaux() -> void:
	var fort_wins := 0
	var n_games := 60
	for g in n_games:
		var fort_team := g % 2
		var st := E.create_game({}, 4242 + g, g % 4)
		var random := lcg(99 + g, 2147483648)
		var n := 0
		while n < 4000 and st["phase"] != "over":
			n += 1
			if st["phase"] == "exchange":
				for s in 4:
					if st["exchange"][s] != null or st["phase"] != "exchange":
						continue
					var c := Bot.bot_exchange(st, s, "fort" if E.team_of(s) == fort_team else "facile", random)
					if not ok(st["hands"][s].has(c), "carte donnée absente de la main"):
						return
					E.choose_exchange(st, s, c)
				continue
			var seat := int(st["turn"])
			var lvl := "fort" if E.team_of(seat) == fort_team else "facile"
			var plan := Bot.bot_plan(st, seat, lvl, random)
			if not ok(not plan.is_empty() and keys(st).has(plan[0]), "coup illégal du bot %s" % lvl):
				return
			apply(st, seat, plan[0])
		if not eq(st["phase"], "over", "partie %d non terminée" % g):
			return
		if st["winner"] == fort_team:
			fort_wins += 1
	ok(fort_wins >= n_games * 0.75, "le bot fort ne gagne que %d/%d parties contre le facile" % [fort_wins, n_games])


func t_parties_bots() -> void:
	var finished := 0
	for g in 12:
		var options := {
			"blockedHand": "all" if g % 3 == 0 else "one",
			"sevenEatsTeam": g % 4 != 1,
			"dealMode": "five" if g % 2 else "classic",
			"eater": "K" if g % 3 == 1 else "7",
			"jackMove": g % 2 == 0,
			"fiveMove": ["own", "any", "others"][g % 3],
		}
		var st := E.create_game(options, 1000 + g)
		var random := lcg(12345 + g)
		var steps := 0
		var plan := []
		while st["phase"] != "over" and steps < 20000:
			if st["phase"] == "exchange":
				for s in 4:
					if st["exchange"][s] == null and st["phase"] == "exchange":
						E.choose_exchange(st, s, Bot.bot_exchange(st, s))
			else:
				var seat := int(st["turn"])
				if plan.is_empty():
					plan = Bot.bot_plan(st, seat, "expert", random)
				apply(st, seat, plan.pop_front())
				if st["seven"] == null:
					plan = []
			if not invariants(st):
				return
			steps += 1
		if st["phase"] == "over":
			finished += 1
	ok(finished >= 10, "seulement %d parties terminées sur 12" % finished)


func t_parties_jokers() -> void:
	var finished := 0
	var draws := 0
	for g in 6:
		var options := {"jokers": true, "dealMode": "five" if g % 2 else "classic", "blockedHand": "all" if g % 3 == 0 else "one"}
		var st := E.create_game(options, 7000 + g)
		var random := lcg(777 + g)
		var plan := []
		var steps := 0
		while st["phase"] != "over" and steps < 20000:
			steps += 1
			if st["phase"] == "exchange":
				for s in 4:
					if st["exchange"][s] == null and st["phase"] == "exchange":
						E.choose_exchange(st, s, Bot.bot_exchange(st, s))
			else:
				var seat := int(st["turn"])
				if plan.is_empty():
					plan = Bot.bot_plan(st, seat, ["fort", "moyen", "facile"][g % 3], random)
				apply(st, seat, plan.pop_front())
				if st["seven"] == null:
					plan = []
				for ev in st["events"]:
					if ev["type"] == "draw":
						if not eq(ev.get("count"), 1, "le paquet ne doit jamais être vide pour un joker"):
							return
						draws += 1
			if not invariants(st):
				return
		if st["phase"] == "over":
			finished += 1
	eq(finished, 6)
	ok(draws > 20, "seulement %d jokers joués" % draws)


## Toutes les options tirées au hasard ; les coups viennent des bots (tous niveaux) ou d'un « humain » qui joue
## n'importe quel coup légal (le 7 commencé par lui peut être fini par un bot, comme quand un bot le remplace).
func t_parties_hasard() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261204
	var random := func() -> float: return rng.randf()
	var games := 0
	var states := 0
	while games < 40:
		games += 1
		var options := {
			"eater": "7" if rng.randf() < 0.5 else "K",
			"sevenEatsTeam": rng.randf() < 0.5,
			"blockedHand": "all" if rng.randf() < 0.5 else "one",
			"dealMode": "five" if rng.randf() < 0.5 else "classic",
			"jokers": rng.randf() < 0.5,
			"jackMove": rng.randf() < 0.5,
			"fiveMove": ["own", "any", "others"][rng.randi() % 3],
		}
		var st := E.create_game(options, rng.randi() & 0x7FFFFFFF)
		var human := rng.randf()
		var n := 0
		while st["phase"] != "over" and n < 4000:
			n += 1
			if st["phase"] == "exchange":
				for s in 4:
					if st["phase"] == "exchange" and st["exchange"][s] == null:
						E.choose_exchange(st, s, Bot.bot_exchange(st, s, "moyen", random))
				continue
			states += 1
			var seat := int(st["turn"])
			var acts := legal(st, seat)
			if not ok(not acts.is_empty(), "aucun coup (options %s, mains %s, 7 %s)" % [options, st["hands"], st["seven"]]):
				return
			var lvl: String = ["facile", "moyen", "fort", "expert"][n % 4]
			var plan := Bot.bot_plan(st, seat, lvl, random)
			if not ok(not plan.is_empty() and acts.any(func(a): return a["key"] == plan[0]), "bot %s sans plan (%s)" % [lvl, plan]):
				return
			var key: String = acts[rng.randi() % acts.size()]["key"] if rng.randf() < human * 0.6 else plan[0]
			apply(st, seat, key)
			if not invariants(st):
				return
		ok(st["phase"] == "over", "partie %d non terminée en 4000 coups (options %s)" % [games, options])
	ok(states > 1000, "seulement %d coups joués" % states)
