## Compare le moteur GDScript (scripts/host/engine.gd) au moteur JavaScript du serveur :
## rejoue les parties enregistrées par make_traces.mjs et vérifie, coup par coup, la liste des
## coups légaux et l'état obtenu.
##
##   node godot/tests/make_traces.mjs
##   godot --headless --path godot -s res://tests/engine_check.gd [-- --traces=chemin.json]
extends SceneTree

const E = preload("res://scripts/host/engine.gd")
const Bot = preload("res://scripts/host/bot.gd")


func _init() -> void:
	var file := ProjectSettings.globalize_path("res://tests/traces.json")
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--traces="):
			file = a.substr(9)
	if not FileAccess.file_exists(file):
		printerr("Traces introuvables : %s (lance d'abord node godot/tests/make_traces.mjs)" % file)
		quit(2)
		return
	var games = JSON.parse_string(FileAccess.get_file_as_string(file))
	var fails := 0
	var steps := 0
	var bot_choices := 0
	var evals := 0
	var t0 := Time.get_ticks_msec()
	for g in games:
		var st := E.create_game(g["options"], int(g["seed"]), int(g["dealer"]))
		# Bots au niveau de la partie, avec la même suite de hasard que côté JS.
		var level := str(g.get("level", "fort"))
		var bot_rng := {"rng": int(g.get("botSeed", 0)) & 0xFFFFFFFF}
		var rnd := func(): return E.next_random(bot_rng)
		var bot_game: bool = int(g.get("botSeed", 0)) != 0
		var n := 0
		for step in g["steps"]:
			n += 1
			steps += 1
			var seat := int(step["s"])
			var err := ""
			if step.has("x"):
				var bx := Bot.bot_exchange(st, seat, level, rnd) if bot_game else Bot.bot_exchange(st, seat)
				bot_choices += 1
				if step.has("bx") and bx != str(step["bx"]):
					fails += 1
					printerr("Partie %d, coup %d : le bot donne %s au partenaire (JS : %s)" % [int(g["seed"]), n, bx, step["bx"]])
					break
				err = E.choose_exchange(st, seat, str(step["x"]))
			else:
				var mine := []
				for a in E.legal_actions(st, seat):
					mine.append(action_text(a))
				var theirs: Array = step["a"]
				if mine != theirs:
					fails += 1
					printerr("Partie %d, coup %d : coups légaux différents" % [int(g["seed"]), n])
					_print_diff(theirs, mine)
					break
				if int(step.get("b", 0)) == 1:
					var plan := Bot.bot_plan(st, seat, level, rnd)
					bot_choices += 1
					if plan.is_empty() or str(plan[0]) != str(step["k"]):
						fails += 1
						printerr("Partie %d, coup %d : le bot (%s) joue %s (JS : %s)" % [int(g["seed"]), n, level, plan[0] if not plan.is_empty() else "rien", step["k"]])
						break
				err = E.apply_action(st, seat, str(step["k"]))
			if err != "":
				fails += 1
				printerr("Partie %d, coup %d : refusé par le moteur GDScript : %s" % [int(g["seed"]), n, err])
				break
			if step.has("ev"):
				evals += 2
				var ev: Array = step["ev"]
				var off := false
				for t in 2:
					if absf(Bot.evaluate(st["board"], t) - float(ev[t])) > 1e-6:
						off = true
				if off:
					fails += 1
					printerr("Partie %d, coup %d : évaluation du bot %s / %s (JS : %s)" % [int(g["seed"]), n, Bot.evaluate(st["board"], 0), Bot.evaluate(st["board"], 1), ev])
					break
			var d := digest(st)
			if d != str(step["d"]):
				fails += 1
				printerr("Partie %d, coup %d : état différent\n  JS : %s\n  GD : %s" % [int(g["seed"]), n, str(step["d"]), d])
				break
	print("Moteur GDScript comparé au moteur JS : %d parties, %d coups, %d choix des bots, %d évaluations, %d écart(s) (%d ms)" % [
		games.size(), steps, bot_choices, evals, fails, Time.get_ticks_msec() - t0])
	quit(0 if fails == 0 else 1)


func _print_diff(js: Array, gd: Array) -> void:
	for k in maxi(js.size(), gd.size()):
		var a: String = str(js[k]) if k < js.size() else "(rien)"
		var b: String = str(gd[k]) if k < gd.size() else "(rien)"
		if a != b:
			printerr("  JS : %s\n  GD : %s" % [a, b])


static func _join(arr: Array, sep: String) -> String:
	var parts := PackedStringArray()
	for v in arr:
		parts.append(str(v))
	return sep.join(parts)


static func _ref(p) -> String:
	return "%d.%d" % [int(p[0]), int(p[1])]


static func action_text(a: Dictionary) -> String:
	var caps := []
	for c in a.get("captures", []):
		caps.append(_ref(c))
	return _join([
		a["key"],
		a["type"],
		a.get("card", ""),
		_ref(a["pawn"]) if a.has("pawn") else "",
		_ref(a["with"]) if a.has("with") else "",
		str(a["steps"]) if a.has("steps") else "",
		str(a["to"]) if a.has("to") else "",
		_join(a.get("path", []), ","),
		_join(caps, ","),
		a.get("label", ""),
	], ">")


static func digest(st: Dictionary) -> String:
	var b: Dictionary = st["board"]
	var pawns := []
	var fresh := []
	for s in E.SEATS:
		pawns.append(_join(b["pawns"][s], ","))
		var f := ""
		for v in b["fresh"][s]:
			f += "1" if v else "0"
		fresh.append(f)
	var hands := []
	for h in st["hands"]:
		hands.append(_join(h, " "))
	var ex := []
	for e in st["exchange"]:
		ex.append(e if e != null else "-")
	var rec := []
	for e in st["received"]:
		rec.append(e if e != null else "-")
	var seven := "-"
	if st["seven"] != null:
		var used := []
		for u in st["seven"]["used"]:
			used.append(_ref(u))
		seven = "%s:%d:%s" % [st["seven"]["card"], int(st["seven"]["remaining"]), _join(used, ",")]
	var drawn := []
	for e in st["drawn"]:
		drawn.append(e if e != null else "-")
	var lp := "-"
	if st["lastPlay"] != null:
		lp = "%d:%s" % [int(st["lastPlay"]["seat"]), st["lastPlay"]["card"]]
	var evs := []
	for e in st["events"]:
		evs.append(e["type"])
	var lines: Array = st["log"]
	return _join([
		st["phase"],
		str(st["turn"]) if st["turn"] != null else "-",
		st["dealer"],
		st["dealNo"],
		st["cycle"],
		st["cardsThisDeal"],
		st["version"],
		st["deck"].size(),
		st["discard"].size(),
		_join(pawns, ";"),
		_join(fresh, ";"),
		_join(hands, "/"),
		_join(ex, " "),
		_join(rec, " "),
		seven,
		"rejoue" if st["replay"] else "-",
		_join(drawn, " "),
		lp,
		str(st["winner"]) if st["winner"] != null else "-",
		_join(evs, ","),
		lines[-1]["text"] if not lines.is_empty() else "",
		_msg_key(lines[-1]["m"]) if not lines.is_empty() else "",
	], "|")


## Message traduisible du journal en texte (même format que msgKey() dans make_traces.mjs).
static func _msg_key(m) -> String:
	if not (m is Dictionary):
		return str(m)
	var parts := []
	for a in m["args"]:
		parts.append(_msg_key(a))
	return "%s(%s)" % [m["tpl"], ", ".join(PackedStringArray(parts))]
