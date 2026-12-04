## IA des bots de la partie hébergée par le jeu (tests : tests/rules_check.gd).
## Comme un joueur, un bot ne voit que ses propres cartes et le plateau (ni les autres mains, ni le paquet).
extends RefCounted

const E = preload("res://scripts/host/engine.gd")

## Niveaux des bots. « expert » joue toujours le meilleur coup qu'il voit. Les autres se
## trompent : bruit ajouté aux scores, et parfois un coup au hasard (étourderie) ; le bot facile donne aussi une
## carte au hasard à son partenaire. `block` : importance du blocage avec un pion protégé sur sa case départ.
const BOT_LEVELS := {
	"facile": {"noise": 30.0, "blunder": 0.3, "block": 0.0, "exchange_noise": 0.0, "random_exchange": true},
	"moyen": {"noise": 10.0, "blunder": 0.1, "block": 4.0, "exchange_noise": 8.0, "random_exchange": false},
	"fort": {"noise": 4.0, "blunder": 0.04, "block": 12.0, "exchange_noise": 3.0, "random_exchange": false},
	"expert": {"noise": 0.6, "blunder": 0.0, "block": 20.0, "exchange_noise": 0.0, "random_exchange": false},
}
const DEFAULT_BOT_LEVEL := "moyen"
## Pas d'une carte qui peuvent faire rentrer un pion au compte exact (As, 2, 3, 5 à 10, Dame, Roi, joker).
const ENTER_STEPS := [1, 2, 3, 5, 6, 7, 8, 9, 10, 12, 13, 18]


static func level_of(level: String) -> Dictionary:
	return BOT_LEVELS.get(level, BOT_LEVELS["expert"])


## Tirage au hasard entre 0 et 1 : `rnd` (générateur imposé, pour les tests) ou randf().
static func _rand(rnd: Callable) -> float:
	return float(rnd.call()) if rnd.is_valid() else randf()


static func pawn_value(b: Dictionary, s: int, i: int) -> float:
	var p: int = b["pawns"][s][i]
	if p == E.BASE:
		return 0.0
	if E.is_home(p):
		return 115.0 + (p - E.HOME) * 4.0
	var to_pieu := posmod(E.PIEU_REL - E.rel(s, p), E.TRACK)
	var v := 20.0 + (E.PIEU_REL - to_pieu)
	if b["fresh"][s][i]:
		v += 4.0
	# Rentrer demande le compte exact : une position d'où beaucoup de cartes font rentrer vaut un peu plus.
	var k := 0
	while k < E.HOME_SIZE and not E.home_occupied(b, s, k):
		if ENTER_STEPS.has(to_pieu + 1 + k):
			v += 2.5
		k += 1
	return v


## Blocage : valeur des pions protégés de l'équipe `team` sur leur case départ.
static func shield_value(b: Dictionary, team: int) -> float:
	var v := 0.0
	for s in E.SEATS:
		if E.team_of(s) != team:
			continue
		for i in E.PAWNS:
			if not b["fresh"][s][i] or int(b["pawns"][s][i]) != E.start_of(s):
				continue
			for os in E.SEATS:
				for oi in E.PAWNS:
					var q: int = b["pawns"][os][oi]
					if not E.is_track(q) or (os == s and oi == i):
						continue
					var d := posmod(E.start_of(s) - q, E.TRACK)
					if d < 1 or d > 18:
						continue
					var w := (19 - d) / 18.0
					if E.team_of(os) == team:
						v -= w # il bloque aussi son équipe
						continue
					# Un blocage vaut surtout contre un pion adverse avancé, et plus encore s'il n'a pas d'autre pion pour jouer.
					var others := 0
					for j in E.PAWNS:
						var pj: int = b["pawns"][os][j]
						if j != oi and E.is_track(pj) and not (b["fresh"][os][j] and pj == E.start_of(os)):
							others += 1
					var progress := float(E.PIEU_REL - posmod(E.PIEU_REL - E.rel(os, q), E.TRACK)) / float(E.PIEU_REL)
					v += w * progress * (0.5 if others > 0 else 2.0)
	return v


static func threat_count(b: Dictionary, s: int, i: int, team: int) -> float:
	var p: int = b["pawns"][s][i]
	if not E.is_track(p) or b["fresh"][s][i]:
		return 0.0
	var threats := 0.0
	for os in E.SEATS:
		if E.team_of(os) == team:
			continue
		for oi in E.PAWNS:
			var q: int = b["pawns"][os][oi]
			if not E.is_track(q):
				continue
			var d := posmod(p - q, E.TRACK)
			if d >= 1 and d <= 13 and d != 11:
				threats += 1.2 if d <= 7 else 1.0
			if posmod(q - p, E.TRACK) == 4:
				threats += 0.8
		if p == E.start_of(os) and b["pawns"][os].has(E.BASE):
			threats += 1.5
	return minf(threats, 3.0)


static func evaluate(b: Dictionary, seat: int, block := 0.0) -> float:
	var team := E.team_of(seat)
	var score := 0.0
	for s in E.SEATS:
		var mine := E.team_of(s) == team
		for i in E.PAWNS:
			var v := pawn_value(b, s, i)
			var risk := threat_count(b, s, i, E.team_of(s)) * v * 0.12
			score += (v - risk) if mine else -(v - risk * 0.5)
	if E.team_done(b, seat):
		score += 10000.0
	if block != 0.0:
		score += block * (shield_value(b, team) - shield_value(b, 1 - team))
	return score


static func card_cost(b: Dictionary, seat: int, rank: String) -> float:
	var cs := E.controlled_seat(b, seat)
	var in_base := 0
	for p in b["pawns"][cs]:
		if p == E.BASE:
			in_base += 1
	match rank:
		"A", "K", "JK":
			return 7.0 if in_base > 0 else 1.5
		"7":
			return 4.0
		"4":
			return 3.0
		"J":
			return 2.0
	return 0.0


const SEVEN_KEEP := 6.0
## Un joker vaut plus que son meilleur coup immédiat : il fait aussi piocher une carte et rejouer.
const JOKER_KEEP := 8.0


static func is_entry_card(c: String) -> bool:
	var r := E.card_rank(c)
	return r == "A" or r == "K" or r == E.JOKER


## Le joueur a-t-il un pion sur la piste (sinon seuls un As, un Roi ou un joker lui permettent de jouer) ?
static func has_pawn_on_track(b: Dictionary, seat: int) -> bool:
	for p in b["pawns"][E.controlled_seat(b, seat)]:
		if E.is_track(p):
			return true
	return false


## Coincé : aucun pion sur la piste, mais des pions à sortir de l'enclos.
static func is_stuck(b: Dictionary, seat: int) -> bool:
	return not has_pawn_on_track(b, seat) and b["pawns"][E.controlled_seat(b, seat)].has(E.BASE)


## Ce que `card` rapporterait à l'équipe de `seat` si `seat` la jouait maintenant (meilleur coup),
## ou null si elle ne permet aucun coup (carte morte pour lui).
static func card_gain(board: Dictionary, options: Dictionary, seat: int, card: String, block := 0.0):
	var acts := E.card_actions({"board": board, "options": options}, seat, card)
	if acts.is_empty():
		return null
	var before := evaluate(board, seat, block)
	var best := -INF
	for a in acts:
		if a["type"] == "seven":
			# Le meilleur plan du 7 couvre toutes ses répartitions.
			best = maxf(best, float(best_seven_plan(board, seat, card, 7, [], options, block)["score"]))
			break
		var nb := E.clone_board(board)
		E.apply_action_to_board(nb, a)
		best = maxf(best, evaluate(nb, seat, block))
	return best - before


## Carte donnée au partenaire pendant l'échange : celle qui l'aide le plus en nous coûtant le moins.
## Un partenaire coincé (aucun pion sur la piste) ne peut jouer qu'avec un As, un Roi ou un joker : il en
## reçoit un dès qu'on en a, même le seul (plutôt l'As, puis le Roi : le joker, qui fait rejouer, se garde).
static func bot_exchange(state: Dictionary, seat: int, level := "expert", rnd: Callable = Callable()) -> String:
	var cfg := level_of(level)
	var b: Dictionary = state["board"]
	var opts: Dictionary = state["options"]
	var hand: Array = state["hands"][seat]
	if cfg["random_exchange"]:
		return hand[int(floor(_rand(rnd) * hand.size()))]
	var partner := E.partner_of(seat)
	var partner_seat := E.controlled_seat(b, partner)
	var partner_stuck := is_stuck(b, partner)
	var entries := []
	for c in hand:
		if is_entry_card(c):
			entries.append(c)
	if partner_stuck and not entries.is_empty():
		for wanted in ["A", "K"]:
			for c in entries:
				if E.card_rank(c) == wanted:
					return c
		return entries[0]
	# Partenaire coincé sans qu'on puisse le sortir : aucune carte ne lui sert pour l'instant (un 7 ou une
	# capture devant sa case départ ne lui servent à rien sans pion sorti). Seul un 4 prépare vraiment la
	# suite : une fois sorti, il recule de 4 juste devant sa maison.
	var partner_board := b
	var partner_weight := 1.0
	if partner_stuck:
		var i: int = b["pawns"][partner_seat].find(E.BASE)
		var res = E.sim_enter(b, partner_seat, i)
		if res != null:
			partner_board = E.clone_board(b)
			E.apply_sim(partner_board, partner_seat, i, res, true)
			partner_weight = 0.5
	var me_stuck := is_stuck(b, seat)
	var best: String = hand[0]
	var best_score := -INF
	for c in hand:
		var rank := E.card_rank(c)
		var for_partner = null if partner_stuck and rank != "4" else card_gain(partner_board, opts, partner, c, float(cfg["block"]))
		var for_me = card_gain(b, opts, seat, c, float(cfg["block"]))
		# Le 7 vaut plus que son meilleur coup immédiat (il se répartit), le joker aussi (il fait rejouer) :
		# on ne les donne que s'ils servent vraiment.
		var keep := 0.0
		if for_me != null:
			if rank == "7":
				keep = SEVEN_KEEP
			elif rank == E.JOKER:
				keep = JOKER_KEEP
		var score := partner_weight * (float(for_partner) if for_partner != null else -3.0) - 0.9 * ((float(for_me) if for_me != null else -3.0) + keep)
		# Coincés nous-mêmes avec une seule carte de sortie : on la garde.
		if me_stuck and is_entry_card(c) and entries.size() == 1:
			score -= 40.0
		if float(cfg["exchange_noise"]) > 0.0:
			score += _rand(rnd) * float(cfg["exchange_noise"])
		if score > best_score:
			best_score = score
			best = c
	return best


## Meilleure façon de répartir un 7 : {"score", "keys"}.
static func best_seven_plan(board: Dictionary, seat: int, card: String, remaining: int, used: Array, opts: Dictionary, block := 0.0) -> Dictionary:
	var best := {"score": -INF, "keys": []}
	_seven_rec(board, seat, card, remaining, used, [], best, E.seven_mode(opts), block)
	return best


static func _seven_rec(b: Dictionary, seat: int, card: String, rem: int, used: Array, keys: Array, best: Dictionary, mode: String, block: float) -> void:
	if rem == 0:
		var sc := evaluate(b, seat, block)
		if sc > float(best["score"]):
			best["score"] = sc
			best["keys"] = keys.duplicate()
		return
	var cs := E.controlled_seat(b, seat)
	for i in E.PAWNS:
		if E.is_used(used, cs, i):
			continue
		for k in range(1, rem + 1):
			# Entrer dans la maison, ou passer devant (clé « |piste ») quand le compte tombe juste.
			for fo in E.forward_options(b, cs, i, k, mode):
				var nb := E.clone_board(b)
				E.apply_sim(nb, cs, i, fo["res"], false)
				keys.append("seven|%s|%d.%d|%d%s" % [card, cs, i, k, "|piste" if fo["piste"] else ""])
				var u2 := used.duplicate()
				u2.append([cs, i])
				_seven_rec(nb, seat, card, rem - k, u2, keys, best, mode, block)
				keys.pop_back()


## Plan du bot pour son tour : clés d'actions à jouer dans l'ordre (plusieurs pour un 7 réparti).
static func bot_plan(state: Dictionary, seat: int, level := "expert", rnd: Callable = Callable()) -> Array:
	var cfg := level_of(level)
	var actions := E.legal_actions(state, seat)
	if actions.is_empty():
		return []
	var b: Dictionary = state["board"]
	if actions[0]["type"] == "discard_all":
		return ["discard_all"]
	# Étourderie (niveaux facile et moyen) : un coup au hasard parmi les coups possibles.
	if float(cfg["blunder"]) > 0.0 and _rand(rnd) < float(cfg["blunder"]):
		var playable := actions.filter(func(x): return x["type"] != "seven_cancel")
		return [playable[int(floor(_rand(rnd) * playable.size()))]["key"]]
	if state["seven"] != null:
		var sv: Dictionary = state["seven"]
		var plan := best_seven_plan(b, seat, sv["card"], sv["remaining"], sv["used"], state["options"], float(cfg["block"]))
		return plan["keys"] if not plan["keys"].is_empty() else [actions[0]["key"]]
	if actions[0]["type"] == "discard":
		var best_a: Dictionary = actions[0]
		var best_cost := INF
		for a in actions:
			var c := card_cost(b, seat, E.card_rank(a["card"])) + _rand(rnd) * 0.1
			if c < best_cost:
				best_cost = c
				best_a = a
		return [best_a["key"]]
	var best_keys: Array = [actions[0]["key"]]
	var best_score := -INF
	var seven_done := {}
	for a in actions:
		var score := 0.0
		var keys: Array = []
		if a["type"] == "seven":
			if seven_done.has(a["card"]):
				continue
			seven_done[a["card"]] = true
			var plan2 := best_seven_plan(b, seat, a["card"], 7, [], state["options"], float(cfg["block"]))
			if plan2["keys"].is_empty():
				continue
			score = float(plan2["score"]) - card_cost(b, seat, "7")
			keys = plan2["keys"]
		elif a["type"] == "pass":
			# Après un joker : garder ses cartes pour plus tard, si aucun coup ne vaut ce qu'il coûte.
			score = evaluate(b, seat, float(cfg["block"]))
			keys = [a["key"]]
		else:
			var nb := E.clone_board(b)
			E.apply_action_to_board(nb, a)
			score = evaluate(nb, seat, float(cfg["block"])) - card_cost(b, seat, E.card_rank(a["card"]))
			keys = [a["key"]]
		score += _rand(rnd) * float(cfg["noise"])
		if score > best_score:
			best_score = score
			best_keys = keys
	return best_keys
