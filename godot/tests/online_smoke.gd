## Vérifie le jeu en ligne de bout en bout chez Epic (sans deuxième joueur) : plateforme, connexion anonyme,
## annonce d'une partie (salon EOS), recherche par code et par liste publique, mise à jour, suppression.
##   godot --headless --path godot res://tests/online_smoke.tscn [-- --login-only]
## (une scène et pas « -s » : il faut les autoloads de l'extension EOSG et d'Online)
## Une annonce créée, changée ou supprimée met un moment à se voir dans les recherches : on réessaie.
extends Node

const WAIT_MS := 20000

var fails := 0


func _ready() -> void:
	get_tree().create_timer(150.0).timeout.connect(func(): _done("délai dépassé"))
	_run()


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  ÉCHEC ") + what)
	if not ok:
		fails += 1


func _run() -> void:
	print("État au départ : ", Online.state, " ", Online.error)
	if not Online.available():
		_check(false, "jeu en ligne disponible")
		_done("")
		return
	var t0 := Time.get_ticks_msec()
	var ok: bool = await Online.ensure_ready_async()
	_check(ok, "connexion anonyme à Epic (%d ms) %s" % [Time.get_ticks_msec() - t0, Online.error])
	if not ok or OS.get_cmdline_user_args().has("--login-only"):
		_done("")
		return
	var b = Online.backend
	var code := "Z%04d" % (randi() % 10000)
	var attrs := {"VER": Online.VERSION, "CODE": code, "PUB": 1, "HOST": "Test", "PLAYERS": 1, "STATUS": "lobby", "LANG": "fr", "EATER": "7", "JOKERS": 0}
	t0 = Time.get_ticks_msec()
	var lobby = await b.create_lobby_async(attrs)
	_check(lobby != null, "annonce créée (%d ms) %s" % [Time.get_ticks_msec() - t0, b.error])
	if lobby == null:
		_done("")
		return
	var mine: Dictionary = await _until({"CODE": code}, code, func(l): return not l.is_empty(), "trouvée par son code")
	if not mine.is_empty():
		_check(str(mine["owner"]) == Online.product_user_id, "l'hôte est bien moi")
		_check(int(mine["attrs"].get("PLAYERS", -1)) == 1 and int(mine["attrs"].get("PUB", 0)) == 1, "informations lues : %s" % str(mine["attrs"]))
	await _until({"PUB": 1, "VER": Online.VERSION}, code, func(l): return not l.is_empty(), "dans la liste publique")
	ok = await b.update_lobby_async(lobby, {"PUB": 0, "PLAYERS": 2})
	_check(ok, "annonce mise à jour")
	await _until({"PUB": 1, "VER": Online.VERSION}, code, func(l): return l.is_empty(), "privée : plus dans la liste publique")
	await _until({"CODE": code}, code, func(l): return not l.is_empty() and int(l["attrs"].get("PLAYERS", -1)) == 2, "privée : toujours trouvée par son code, à jour")
	await b.destroy_lobby_async(lobby)
	await _until({"CODE": code}, code, func(l): return l.is_empty(), "annonce supprimée")
	# Pair P2P : la porte de l'hôte s'ouvre (la connexion d'un joueur se teste avec deux jeux).
	var p: MultiplayerPeer = b.new_peer()
	_check(p.call("create_server", b.SOCKET) == OK, "porte P2P de l'hôte ouverte")
	p.close()
	_done("")


## Recherche répétée jusqu'à ce que `cond` soit vrai pour l'annonce `code` ({} si absente).
func _until(where: Dictionary, code: String, cond: Callable, what: String) -> Dictionary:
	var t0 := Time.get_ticks_msec()
	var tries := 0
	while true:
		tries += 1
		var found = await Online.backend.search_async(where)
		var l := _find(found, code)
		if found != null and cond.call(l):
			_check(true, "%s (%d ms, %d recherche(s))" % [what, Time.get_ticks_msec() - t0, tries])
			return l
		if Time.get_ticks_msec() - t0 > WAIT_MS:
			_check(false, "%s (après %d recherche(s))" % [what, tries])
			return l
		await get_tree().create_timer(0.5).timeout
	return {}


func _find(found, code: String) -> Dictionary:
	if found == null:
		return {}
	for l in found:
		if str(l["attrs"].get("CODE", "")) == code:
			return l
	return {}


func _done(why: String) -> void:
	if why != "":
		_check(false, why)
	print("Jeu en ligne (EOS) : %d erreur(s)" % fails)
	get_tree().quit(0 if fails == 0 else 1)
