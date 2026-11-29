## Hébergement d'une partie par le jeu Godot lui-même (autoload « Host ») : serveur HTTP + WebSocket
## intégré (transport.gd), parties et bots en GDScript (rooms.gd, room.gd, engine.gd, bot.gd).
##   - partie en ligne : le serveur n'écoute que cet ordinateur (127.0.0.1, pour l'interface du jeu) ; les autres
##     joueurs arrivent par Epic Online Services, en P2P (online/online.gd) ;
##   - réseau local : il écoute aussi le Wi-Fi, et sert le client web aux amis qui jouent dans un navigateur.
##
## Arguments utiles (après « -- ») :
##   --host-only            héberger sans interface (avec --headless : petit serveur pour le réseau local)
##   --port=3000            premier port essayé (les 19 suivants si occupé)
##   --bot-delay=1100 --grace-ms=20000   réglages (tests)
extends Node

signal changed ## hébergement démarré ou arrêté

const Rooms = preload("res://scripts/host/rooms.gd")
const Transport = preload("res://scripts/host/transport.gd")
const DEFAULT_PORT := 3000
const PORT_TRIES := 20

var mgr = null
var transport = null
var port := 0
var web_root := ""
## Le serveur écoute aussi le réseau local (sinon : cet ordinateur seulement).
var lan := false

var host_only := false
var preferred_port := DEFAULT_PORT
var _settings := {}
var _quitting := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for a in OS.get_cmdline_user_args():
		if a == "--host-only":
			host_only = true
		elif a.begins_with("--port="):
			preferred_port = int(a.substr(7))
		elif a.begins_with("--bot-delay="):
			var d := int(a.substr(12))
			for k in ["bot_delay", "seven_step_delay", "exchange_delay"]:
				_settings[k] = d
		elif a.begins_with("--grace-ms="):
			_settings["grace_ms"] = int(a.substr(11))
	if host_only:
		Engine.max_fps = 60
		var err := start(preferred_port, true)
		if err != OK:
			printerr("Impossible d'ouvrir le serveur (ports %d à %d occupés ?)." % [preferred_port, preferred_port + PORT_TRIES - 1])
			get_tree().quit(1)
			return
		print("Tock hébergé par Godot : http://localhost:%d  (WebSocket : ws://localhost:%d/ws)" % [port, port])
		print("Client web : ", web_root if web_root != "" else "introuvable (seuls les clients Godot pourront jouer)")
		for u in mgr.lan_urls:
			print("Même Wi-Fi : %s   (Godot : %s/ws)" % [u, u.replace("http", "ws")])


func is_running() -> bool:
	return transport != null


func local_ws_url() -> String:
	return "ws://127.0.0.1:%d/ws" % port


func local_http_url() -> String:
	return "http://localhost:%d" % port


## Démarre le serveur (sans effet s'il tourne déjà). Essaie les ports suivants si le premier est pris.
## `on_lan` : écouter aussi le réseau local (le pare-feu de Windows peut alors demander l'autorisation).
func start(first_port := DEFAULT_PORT, on_lan := true) -> Error:
	if is_running():
		return OK
	mgr = Rooms.new()
	for k in _settings:
		mgr.set(k, _settings[k])
	transport = Transport.new(mgr)
	web_root = find_web_root()
	transport.web_root = web_root
	var bind := "*" if on_lan else "127.0.0.1"
	var err: Error = ERR_CANT_CREATE
	for k in PORT_TRIES:
		err = transport.listen(first_port + k, bind)
		if err == OK:
			break
	if err != OK:
		transport = null
		mgr = null
		return err
	port = transport.port
	lan = on_lan
	mgr.lan_urls = lan_urls() if on_lan else []
	changed.emit()
	return OK


## Ouvre au réseau local un serveur qui n'écoutait que cet ordinateur. Il faut le relancer, ce qui n'est
## possible que sans partie en cours (ERR_BUSY sinon).
func open_lan() -> Error:
	if is_running() and lan:
		return OK
	if is_running():
		if not mgr.rooms.is_empty():
			return ERR_BUSY
		stop()
	return start(preferred_port, true)


func stop() -> void:
	if transport != null:
		transport.stop()
	if mgr != null:
		mgr.close()
	transport = null
	mgr = null
	port = 0
	lan = false
	if not _quitting:
		changed.emit()


func _process(_delta: float) -> void:
	if transport == null:
		return
	transport.poll()
	mgr.poll()


func _exit_tree() -> void:
	_quitting = true
	stop()


# ------------------------------------------------------------------ fichiers du client web
func find_web_root() -> String:
	var cands := []
	var env := OS.get_environment("TOCK_WEB_ROOT")
	if env != "":
		cands.append(env)
	# Jeu exporté : le client web est intégré à l'exe (addons/tock_export), l'exe seul suffit. Il passe avant
	# un dossier « web » posé à côté, qui pourrait venir d'une version plus ancienne du jeu.
	cands.append("res://web")
	# Projet lancé depuis l'éditeur : le dossier web/ du dépôt, à côté du projet Godot.
	var res_dir := ProjectSettings.globalize_path("res://")
	if res_dir != "":
		cands.append(res_dir.path_join("../web").simplify_path())
	cands.append(OS.get_executable_path().get_base_dir().path_join("web"))
	for d in cands:
		if FileAccess.file_exists(d.path_join("index.html")) and FileAccess.file_exists(d.path_join("js/app.js")):
			return d
	return ""


## Adresses du réseau local (Wi-Fi / Ethernet), pour jouer sans Internet.
func lan_urls() -> Array:
	var best := []
	var other := []
	for ip in IP.get_local_addresses():
		if ip.contains(":"):
			continue
		var parts := ip.split(".")
		if parts.size() != 4:
			continue
		var a := int(parts[0])
		var b := int(parts[1])
		var url := "http://%s:%d" % [ip, port]
		if a == 192 and b == 168 and int(parts[2]) != 56:
			best.append(url)
		elif a == 10 or (a == 172 and b >= 16 and b <= 31) or (a == 192 and b == 168):
			other.append(url)
	return best + other
