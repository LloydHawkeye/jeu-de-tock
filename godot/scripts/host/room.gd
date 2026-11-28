## Une partie privée hébergée par le jeu Godot (port de la classe Room de server/src/rooms.js).
## Les méthodes qui peuvent refuser une demande renvoient le message d'erreur ("" si tout va bien).
extends RefCounted

const E = preload("res://scripts/host/engine.gd")
const Bot = preload("res://scripts/host/bot.gd")
const BOT_NAMES := ["Gaston", "Ginette", "Réjean", "Huguette", "Lucien", "Pierrette", "Marcel", "Yvette", "Rosaire", "Thérèse"]
const CHAT_HISTORY := 60
const MAX_CHAT := 200
const INF_MS := 1 << 60

var mgr
var code := ""
var host_id := ""
var members: Array = []
var seats: Array = [null, null, null, null] # {kind:"human", client_id, name} | {kind:"bot", name}
var options: Dictionary = {}
var status := "lobby"
var game = null
var chat: Array = []
var timer_at := -1
var timer_fn: Callable
var bot_plans := {}
var disconnected_at := {}
var idle_since := -1


func _init(manager, room_code: String, host: String) -> void:
	mgr = manager
	code = room_code
	host_id = host
	options = E.normalize_options({})


func now() -> int:
	return Time.get_ticks_msec()


func client(id):
	return mgr.clients.get(id)


func is_online(id) -> bool:
	var c = client(id)
	return c != null and c.conn != null


func seat_of(id) -> int:
	for s in 4:
		var st = seats[s]
		if st != null and st["kind"] == "human" and st["client_id"] == id:
			return s
	return -1


func can_host(id) -> bool:
	return id == host_id or (not is_online(host_id) and is_online(id))


func require_host(c) -> String:
	if not can_host(c.id):
		return "Seule la personne qui a créé la partie (l'hôte) peut faire ça."
	host_id = c.id
	return ""


func seat_index(v) -> int:
	if not (v is float or v is int):
		return -1
	var s := int(v)
	if s != v or s < 0 or s > 3:
		return -1
	return s


func bot_name() -> String:
	var used := {}
	for st in seats:
		if st != null:
			used[st["name"]] = true
	for n in BOT_NAMES:
		if not used.has(n):
			return n
	return "Bot %d" % (used.size() + 1)


# ------------------------------------------------------------------ membres
func join(c) -> void:
	if not members.has(c.id):
		members.append(c.id)
	c.room_code = code
	disconnected_at.erase(c.id)
	if host_id == "" or not members.has(host_id):
		host_id = c.id
	var seat := seat_of(c.id)
	if seat >= 0:
		seats[seat]["name"] = c.name
	elif status == "lobby":
		var free := seats.find(null)
		if free >= 0:
			seats[free] = {"kind": "human", "client_id": c.id, "name": c.name}
	mgr.send(c.conn, {"t": "chat_history", "messages": chat})
	system_chat("%s a rejoint la table." % c.name)
	update()


func reconnected(c) -> void:
	disconnected_at.erase(c.id)
	mgr.send(c.conn, {"t": "chat_history", "messages": chat})
	update()


func disconnected(c) -> void:
	disconnected_at[c.id] = now()
	update()


func renamed(c) -> void:
	var seat := seat_of(c.id)
	if seat >= 0:
		seats[seat]["name"] = c.name
	update()


func leave(c, notify: bool) -> void:
	var seat := seat_of(c.id)
	if seat >= 0:
		if status == "lobby":
			seats[seat] = null
		else:
			seats[seat] = {"kind": "bot", "name": bot_name(), "level": Bot.DEFAULT_BOT_LEVEL}
			system_chat("%s a quitté la partie : %s (bot) prend sa place." % [c.name, seats[seat]["name"]])
	members.erase(c.id)
	disconnected_at.erase(c.id)
	c.room_code = null
	if notify:
		mgr.send(c.conn, {"t": "left"})
	if members.is_empty():
		destroy()
		return
	if host_id == c.id:
		host_id = members[0]
		for id in members:
			if is_online(id):
				host_id = id
				break
	if seat < 0 or status == "lobby":
		system_chat("%s a quitté la table." % c.name)
	update()


func destroy() -> void:
	timer_at = -1
	timer_fn = Callable()
	for id in members:
		var c = client(id)
		if c != null and c.room_code == code:
			c.room_code = null
	members.clear()
	mgr.rooms.erase(code)


# ------------------------------------------------------------------ commandes
func handle(c, msg: Dictionary) -> String:
	match str(msg.get("t", "")):
		"sit":
			return sit(c, msg.get("seat"))
		"add_bot":
			return add_bot(c, msg.get("seat"))
		"clear_seat":
			return clear_seat(c, msg.get("seat"))
		"bot_level":
			return set_bot_level(c, msg.get("seat"), msg.get("level"))
		"options":
			return set_options(c, msg.get("options"))
		"start":
			return start(c)
		"to_lobby":
			return to_lobby(c)
		"exchange":
			return exchange(c, str(msg.get("card", "")))
		"act":
			return act(c, str(msg.get("key", "")))
		"chat":
			return say(c, msg.get("text"))
	return "Commande inconnue : %s" % str(msg.get("t", ""))


func sit(c, v) -> String:
	var seat := seat_index(v)
	if seat < 0:
		return "Place invalide."
	var cur := seat_of(c.id)
	if cur == seat:
		return ""
	var target = seats[seat]
	if status == "lobby":
		if target != null:
			return "Cette place est déjà prise."
		if cur >= 0:
			seats[cur] = null
		seats[seat] = {"kind": "human", "client_id": c.id, "name": c.name}
	else:
		if cur >= 0:
			return "Tu as déjà une place dans cette partie."
		if target == null or target["kind"] != "bot":
			return "En cours de partie, on ne peut prendre que la place d'un bot."
		seats[seat] = {"kind": "human", "client_id": c.id, "name": c.name}
		bot_plans.erase(seat)
		system_chat("%s prend la place de %s." % [c.name, target["name"]])
	update()
	return ""


func add_bot(c, v) -> String:
	var err := require_host(c)
	if err != "":
		return err
	if status != "lobby":
		return "Impossible pendant une partie."
	var seat := seat_index(v)
	if seat < 0:
		return "Place invalide."
	if seats[seat] != null:
		return "Cette place est déjà prise."
	seats[seat] = {"kind": "bot", "name": bot_name(), "level": Bot.DEFAULT_BOT_LEVEL}
	update()
	return ""


## Niveau d'un bot (facile, moyen, fort), choisi par l'hôte dans le salon.
func set_bot_level(c, v, level) -> String:
	var err := require_host(c)
	if err != "":
		return err
	if status != "lobby":
		return "Impossible pendant une partie."
	var seat := seat_index(v)
	if seat < 0:
		return "Place invalide."
	var st = seats[seat]
	if st == null or st["kind"] != "bot":
		return "Il n'y a pas de bot à cette place."
	if not (level is String) or not Bot.BOT_LEVELS.has(level):
		return "Niveau inconnu."
	st["level"] = level
	update()
	return ""


func clear_seat(c, v) -> String:
	var err := require_host(c)
	if err != "":
		return err
	if status != "lobby":
		return "Impossible pendant une partie."
	var seat := seat_index(v)
	if seat < 0:
		return "Place invalide."
	var st = seats[seat]
	if st == null:
		return ""
	if st["kind"] == "human" and st["client_id"] == c.id:
		return "Utilise « Quitter » pour libérer ta propre place."
	seats[seat] = null
	update()
	return ""


func set_options(c, opts) -> String:
	var err := require_host(c)
	if err != "":
		return err
	if status != "lobby":
		return "Impossible pendant une partie."
	var merged := options.duplicate()
	if opts is Dictionary:
		merged.merge(opts, true)
	options = E.normalize_options(merged)
	update()
	return ""


func start(c) -> String:
	var err := require_host(c)
	if err != "":
		return err
	if status == "playing":
		return "La partie est déjà commencée."
	for s in 4:
		if seats[s] == null:
			seats[s] = {"kind": "bot", "name": bot_name(), "level": Bot.DEFAULT_BOT_LEVEL}
	game = E.create_game(options)
	status = "playing"
	bot_plans.clear()
	system_chat("La partie commence ! Bonne chance.")
	update()
	return ""


func to_lobby(c) -> String:
	var err := require_host(c)
	if err != "":
		return err
	if status == "playing":
		return "La partie n'est pas terminée."
	status = "lobby"
	game = null
	update()
	return ""


func exchange(c, card: String) -> String:
	var seat := seat_of(c.id)
	if seat < 0 or game == null:
		return "Tu n'as pas de place dans cette partie."
	var err := E.choose_exchange(game, seat, card)
	if err != "":
		return err
	game_changed()
	return ""


func act(c, key: String) -> String:
	var seat := seat_of(c.id)
	if seat < 0 or game == null:
		return "Tu n'as pas de place dans cette partie."
	var err := E.apply_action(game, seat, key)
	if err != "":
		return err
	bot_plans.erase(seat)
	game_changed()
	return ""


func say(c, text) -> String:
	var t := str(text if text != null else "")
	var clean := ""
	for ch in t:
		clean += " " if ch.unicode_at(0) < 32 or ch.unicode_at(0) == 127 else ch
	clean = clean.strip_edges().substr(0, MAX_CHAT)
	if clean == "":
		return ""
	var seat := seat_of(c.id)
	push_chat({"from": c.name, "seat": seat if seat >= 0 else null, "text": clean, "ts": int(Time.get_unix_time_from_system() * 1000)})
	return ""


func system_chat(text: String) -> void:
	push_chat({"from": null, "seat": null, "text": text, "ts": int(Time.get_unix_time_from_system() * 1000), "system": true})


func push_chat(message: Dictionary) -> void:
	chat.append(message)
	if chat.size() > CHAT_HISTORY:
		chat.pop_front()
	for id in members:
		var c = client(id)
		if c != null:
			mgr.send(c.conn, {"t": "chat", "message": message})


# ------------------------------------------------------------------ état et diffusion
func game_changed() -> void:
	if game != null and game["phase"] == "over" and status == "playing":
		status = "finished"
		var w: int = game["winner"]
		system_chat("Victoire de %s et %s !" % [seats[w]["name"], seats[w + 2]["name"]])
	update()


func update() -> void:
	broadcast()
	schedule()


func fmt(text: String) -> String:
	for d in 4:
		var st = seats[d]
		text = text.replace("{p%d}" % d, st["name"] if st != null else E.COLOR_NAMES[d])
	return text


func public_game() -> Dictionary:
	var pub := E.public_state(game)
	var lines := []
	for l in pub["log"]:
		# text : en français, noms insérés ; m : message traduisible, affiché par le client dans sa langue.
		lines.append({"seat": l["seat"], "text": fmt(l["text"]), "m": l.get("m")})
	pub["log"] = lines
	return pub


func me_view(seat: int) -> Dictionary:
	var p := E.private_state(game, seat)
	var acts := []
	for a in p["actions"]:
		var a2: Dictionary = a.duplicate()
		a2["label"] = fmt(str(a.get("label", "")))
		acts.append(a2)
	p["actions"] = acts
	return p


func room_view(id, seat: int) -> Dictionary:
	var t := now()
	var seat_views := []
	for st in seats:
		if st == null:
			seat_views.append({"kind": "empty", "name": "", "connected": false})
		elif st["kind"] == "bot":
			seat_views.append({"kind": "bot", "name": st["name"], "connected": true, "level": st.get("level", Bot.DEFAULT_BOT_LEVEL)})
		else:
			var online := is_online(st["client_id"])
			var since = disconnected_at.get(st["client_id"])
			seat_views.append({
				"kind": "human",
				"name": st["name"],
				"connected": online,
				"isYou": st["client_id"] == id,
				"isHost": st["client_id"] == host_id,
				"autopilot": not online and status == "playing" and since != null and t - int(since) >= mgr.grace_ms,
			})
	var spectators := []
	for mid in members:
		if seat_of(mid) < 0:
			var c = client(mid)
			spectators.append(c.name if c != null else "?")
	return {
		"code": code,
		"status": status,
		"options": options.duplicate(),
		"youAreHost": can_host(id),
		"yourSeat": seat if seat >= 0 else null,
		"seats": seat_views,
		"spectators": spectators,
	}


func broadcast() -> void:
	var pub = public_game() if game != null else null
	for id in members:
		var c = client(id)
		if c == null or c.conn == null:
			continue
		var seat := seat_of(id)
		mgr.send(c.conn, {
			"t": "state",
			"room": room_view(id, seat),
			"game": pub,
			"me": me_view(seat) if game != null and seat >= 0 else null,
		})


# ------------------------------------------------------------------ bots et pilote automatique
## Niveau de jeu d'une place : celui du bot, ou « fort » pour le pilote automatique d'un joueur absent.
func bot_level(seat: int) -> String:
	var st = seats[seat]
	if st != null and st["kind"] == "bot":
		return str(st.get("level", Bot.DEFAULT_BOT_LEVEL))
	return "fort"


func auto_at(seat: int, t: int) -> int:
	var st = seats[seat]
	if st == null or st["kind"] == "bot":
		return t
	if is_online(st["client_id"]):
		return INF_MS
	return int(disconnected_at.get(st["client_id"], t)) + int(mgr.grace_ms)


func _set_timer(ms: int, fn: Callable) -> void:
	timer_at = now() + ms
	timer_fn = fn


func schedule() -> void:
	timer_at = -1
	if game == null or game["phase"] == "over" or status != "playing":
		return
	var t := now()
	if game["phase"] == "exchange":
		var ready := []
		var wait := INF_MS
		for s in 4:
			if game["exchange"][s] != null:
				continue
			var at := auto_at(s, t)
			if at <= t:
				ready.append(s)
			else:
				wait = mini(wait, at - t)
		var v: int = game["version"]
		if not ready.is_empty():
			_set_timer(int(mgr.exchange_delay), func(): run_exchange(ready, v))
		elif wait < INF_MS:
			_set_timer(wait + 20, update)
		return
	var seat: int = game["turn"]
	var at2 := auto_at(seat, t)
	if at2 == INF_MS:
		return
	var base: int = mgr.seven_step_delay if game["seven"] != null else mgr.bot_delay
	var version: int = game["version"]
	_set_timer(maxi(base, at2 - t), func(): run_bot(seat, version))


func run_exchange(seat_list: Array, version: int) -> void:
	if game == null or int(game["version"]) != version or game["phase"] != "exchange":
		schedule()
		return
	for s in seat_list:
		if game["exchange"][s] == null and game["phase"] == "exchange":
			E.choose_exchange(game, s, Bot.bot_exchange(game, s, bot_level(s)))
	game_changed()


func run_bot(seat: int, version: int) -> void:
	if game == null or int(game["version"]) != version or game["phase"] != "play" or game["turn"] == null or int(game["turn"]) != seat:
		schedule()
		return
	var plan = bot_plans.get(seat)
	var keys: Array = plan["keys"] if plan != null and int(plan["version"]) == version else Bot.bot_plan(game, seat, bot_level(seat))
	if keys.is_empty():
		return
	var err := E.apply_action(game, seat, keys[0])
	if err != "":
		keys = Bot.bot_plan(game, seat, bot_level(seat))
		if keys.is_empty() or E.apply_action(game, seat, keys[0]) != "":
			push_error("Bot bloqué (place %d)" % seat)
			return
	if keys.size() > 1 and game["turn"] != null and int(game["turn"]) == seat and game["seven"] != null:
		bot_plans[seat] = {"version": game["version"], "keys": keys.slice(1)}
	else:
		bot_plans.erase(seat)
	game_changed()
