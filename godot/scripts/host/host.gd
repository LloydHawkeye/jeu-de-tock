## Hébergement d'une partie par le jeu Godot lui-même (autoload « Host ») : serveur HTTP + WebSocket
## intégré (transport.gd), parties et bots en GDScript (rooms.gd, room.gd, engine.gd, bot.gd),
## client web servi aux amis et, en option, tunnel Internet gratuit cloudflared.
##
## Arguments utiles (après « -- ») :
##   --host-only            héberger sans interface (avec --headless : petit serveur dédié)
##   --port=3000            premier port essayé (les 19 suivants si occupé)
##   --tunnel               ouvrir aussi l'accès Internet (cloudflared)
##   --bot-delay=1100 --grace-ms=20000   réglages (tests)
extends Node

signal changed ## état de l'hébergement ou du tunnel modifié

const Rooms = preload("res://scripts/host/rooms.gd")
const Transport = preload("res://scripts/host/transport.gd")
const DEFAULT_PORT := 3000
const PORT_TRIES := 20
const TUNNEL_TIMEOUT_MS := 75000
## Nouveaux essais automatiques quand le service gratuit de Cloudflare refuse ou ne répond pas (secondes).
const TUNNEL_RETRY_DELAYS := [30, 60]
const OLD_PID_FILE := "user://cloudflared.pid"

var mgr = null
var transport = null
var port := 0
var web_root := ""
## off | starting | waiting (nouvel essai programmé) | ready | missing | failed
var tunnel_state := "off"
var tunnel_error := ""
var tunnel_retry_in := 0 # secondes avant le prochain essai (état « waiting »)
var public_url := ""

var host_only := false
var want_tunnel := false
var preferred_port := DEFAULT_PORT
var _settings := {}
var _tunnel_pid := -1
var _tunnel_pipes: Array = [] # sorties de cloudflared (FileAccess non bloquants)
var _tunnel_text := ""
var _tunnel_started_at := 0
var _tunnel_check := 0.0
var _tunnel_attempt := 0
var _retry_at := 0
var _url_re := RegEx.new()
var _quitting := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_url_re.compile("https://(?!api\\.)[a-z0-9-]+\\.trycloudflare\\.com")
	for a in OS.get_cmdline_user_args():
		if a == "--host-only":
			host_only = true
		elif a == "--tunnel":
			want_tunnel = true
		elif a.begins_with("--port="):
			preferred_port = int(a.substr(7))
		elif a.begins_with("--bot-delay="):
			var d := int(a.substr(12))
			for k in ["bot_delay", "seven_step_delay", "exchange_delay"]:
				_settings[k] = d
		elif a.begins_with("--grace-ms="):
			_settings["grace_ms"] = int(a.substr(11))
	_kill_stale_tunnel()
	if host_only:
		Engine.max_fps = 60
		var err := start(preferred_port)
		if err != OK:
			printerr("Impossible d'ouvrir le serveur (ports %d à %d occupés ?)." % [preferred_port, preferred_port + PORT_TRIES - 1])
			get_tree().quit(1)
			return
		print("Tock hébergé par Godot : http://localhost:%d  (WebSocket : ws://localhost:%d/ws)" % [port, port])
		print("Client web : ", web_root if web_root != "" else "introuvable (seuls les clients Godot pourront jouer)")
		for u in mgr.lan_urls:
			print("Même Wi-Fi : %s   (Godot : %s/ws)" % [u, u.replace("http", "ws")])
		if want_tunnel:
			start_tunnel()


func is_running() -> bool:
	return transport != null


func local_ws_url() -> String:
	return "ws://127.0.0.1:%d/ws" % port


func local_http_url() -> String:
	return "http://localhost:%d" % port


## Démarre le serveur (sans effet s'il tourne déjà). Essaie les ports suivants si le premier est pris.
func start(first_port := DEFAULT_PORT) -> Error:
	if is_running():
		return OK
	mgr = Rooms.new()
	for k in _settings:
		mgr.set(k, _settings[k])
	transport = Transport.new(mgr)
	web_root = find_web_root()
	transport.web_root = web_root
	var err: Error = ERR_CANT_CREATE
	for k in PORT_TRIES:
		err = transport.listen(first_port + k)
		if err == OK:
			break
	if err != OK:
		transport = null
		mgr = null
		return err
	port = transport.port
	mgr.lan_urls = lan_urls()
	changed.emit()
	return OK


func stop() -> void:
	stop_tunnel()
	if transport != null:
		transport.stop()
	if mgr != null:
		mgr.close()
	transport = null
	mgr = null
	port = 0
	if not _quitting:
		changed.emit()


func _process(delta: float) -> void:
	if transport == null:
		return
	transport.poll()
	mgr.poll()
	if _tunnel_pid > 0:
		_drain_tunnel()
	if tunnel_state == "starting" or tunnel_state == "ready":
		_tunnel_check -= delta
		if _tunnel_check <= 0.0:
			_tunnel_check = 0.5 if tunnel_state == "starting" else 3.0
			_check_tunnel()
	elif tunnel_state == "waiting":
		var left := ceili((_retry_at - Time.get_ticks_msec()) / 1000.0)
		if left <= 0:
			_launch_tunnel()
		elif left != tunnel_retry_in:
			tunnel_retry_in = left
			changed.emit()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		stop_tunnel()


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


# ------------------------------------------------------------------ tunnel cloudflared
func find_cloudflared() -> String:
	var win := OS.get_name() == "Windows"
	var exe := "cloudflared.exe" if win else "cloudflared"
	var env := OS.get_environment("CLOUDFLARED")
	if env != "" and FileAccess.file_exists(env):
		return env
	var dirs := [OS.get_executable_path().get_base_dir()]
	var res_dir := ProjectSettings.globalize_path("res://")
	if res_dir != "":
		dirs.append(res_dir)
		dirs.append(res_dir.path_join("..").simplify_path())
	for d in OS.get_environment("PATH").split(";" if win else ":", false):
		dirs.append(d.strip_edges().trim_prefix("\"").trim_suffix("\""))
	if win:
		for v in ["ProgramFiles(x86)", "ProgramFiles", "ProgramW6432"]:
			if OS.get_environment(v) != "":
				dirs.append(OS.get_environment(v).path_join("cloudflared"))
		if OS.get_environment("LOCALAPPDATA") != "":
			dirs.append(OS.get_environment("LOCALAPPDATA").path_join("Microsoft/WinGet/Links"))
	else:
		dirs.append_array(["/usr/local/bin", "/opt/homebrew/bin", "/usr/bin", "/snap/bin"])
	for d in dirs:
		if d == "":
			continue
		var p: String = d.path_join(exe)
		if FileAccess.file_exists(p):
			return p
	return ""


func tunnel_running() -> bool:
	return _tunnel_pid > 0 and OS.is_process_running(_tunnel_pid)


## Ouvre l'accès Internet (tunnel « rapide » gratuit, sans compte ; l'adresse change à chaque fois).
## Si Cloudflare refuse ou ne répond pas, on réessaie tout seul un peu plus tard (TUNNEL_RETRY_DELAYS).
func start_tunnel() -> bool:
	if not is_running():
		return false
	if tunnel_running():
		return true
	_tunnel_attempt = 0
	return _launch_tunnel()


func _launch_tunnel() -> bool:
	var bin := find_cloudflared()
	if bin == "":
		tunnel_state = "missing"
		tunnel_error = "cloudflared est introuvable. Installe-le avec : winget install --id Cloudflare.cloudflared"
		changed.emit()
		return false
	# La sortie de cloudflared est lue en direct : c'est là qu'il écrit l'adresse… et ses erreurs.
	var args := PackedStringArray(["tunnel", "--no-autoupdate", "--url", "http://127.0.0.1:%d" % port])
	var info := OS.execute_with_pipe(bin, args, false)
	_tunnel_pid = int(info.get("pid", -1))
	if info.is_empty() or _tunnel_pid <= 0:
		_tunnel_pid = -1
		tunnel_state = "failed"
		tunnel_error = "Impossible de lancer cloudflared (%s)." % bin
		changed.emit()
		return false
	_tunnel_pipes = [info.get("stdio"), info.get("stderr")]
	_tunnel_text = ""
	var f := FileAccess.open(_pid_file(OS.get_process_id()), FileAccess.WRITE)
	if f != null:
		f.store_string(str(_tunnel_pid))
		f.close()
	tunnel_state = "starting"
	tunnel_error = ""
	public_url = ""
	_tunnel_started_at = Time.get_ticks_msec()
	_tunnel_check = 0.5
	changed.emit()
	return true


## Lit ce que cloudflared a écrit (sans attendre) ; à faire souvent, sinon il se bloquerait en écrivant.
func _drain_tunnel() -> void:
	for f in _tunnel_pipes:
		if f == null:
			continue
		for k in 8:
			var chunk: PackedByteArray = f.get_buffer(8192)
			if chunk.is_empty():
				break
			_tunnel_text += chunk.get_string_from_utf8()
	if _tunnel_text.length() > 40000:
		_tunnel_text = _tunnel_text.substr(_tunnel_text.length() - 20000)


func _kill_tunnel_process() -> void:
	if _tunnel_pid > 0:
		if OS.is_process_running(_tunnel_pid):
			OS.kill(_tunnel_pid)
		var pf := _pid_file(OS.get_process_id())
		if FileAccess.file_exists(pf):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(pf))
	_tunnel_pid = -1
	_tunnel_pipes = []


func stop_tunnel() -> void:
	_kill_tunnel_process()
	if tunnel_state != "off" or public_url != "":
		tunnel_state = "off"
		tunnel_error = ""
		public_url = ""
		if mgr != null:
			mgr.set_public_url(null)
		if not _quitting:
			changed.emit()


func _check_tunnel() -> void:
	var alive := tunnel_running()
	if tunnel_state == "starting":
		_drain_tunnel()
		var m := _url_re.search(_tunnel_text)
		if m != null:
			public_url = m.get_string()
			tunnel_state = "ready"
			_tunnel_attempt = 0
			mgr.set_public_url(public_url)
			print("Accès Internet ouvert : %s   (Godot : %s/ws)" % [public_url, public_url.replace("https:", "wss:")])
			changed.emit()
		elif not alive or Time.get_ticks_msec() - _tunnel_started_at > TUNNEL_TIMEOUT_MS:
			var why := tunnel_failure_reason(_tunnel_text, alive)
			var detail := _last_error_line(_tunnel_text)
			if detail != "":
				printerr("cloudflared : ", detail)
			_kill_tunnel_process()
			if why["transient"] and _tunnel_attempt < TUNNEL_RETRY_DELAYS.size():
				var delay: int = TUNNEL_RETRY_DELAYS[_tunnel_attempt]
				_tunnel_attempt += 1
				tunnel_state = "waiting"
				tunnel_error = why["text"]
				tunnel_retry_in = delay
				_retry_at = Time.get_ticks_msec() + delay * 1000
				printerr("%s Nouvel essai dans %d s." % [tunnel_error, delay])
			else:
				tunnel_state = "failed"
				tunnel_error = why["text"] + (" Réessaie dans quelques minutes." if why["transient"] else "")
				printerr(tunnel_error)
			changed.emit()
	elif tunnel_state == "ready" and not alive:
		_kill_tunnel_process()
		public_url = ""
		mgr.set_public_url(null)
		tunnel_state = "failed"
		tunnel_error = "Le tunnel cloudflared s'est arrêté (l'adresse Internet ne marche plus)."
		changed.emit()


## Explique en français pourquoi cloudflared n'a pas donné d'adresse ; « transient » : ça peut marcher
## en réessayant un peu plus tard (service gratuit saturé, Internet coupé un instant…).
static func tunnel_failure_reason(text: String, still_running := false) -> Dictionary:
	var t := text.to_lower()
	if t.contains("no such host") or t.contains("dial tcp") or t.contains("connectex") or t.contains("network is unreachable"):
		return {"text": "cloudflared n'arrive pas à joindre Cloudflare : vérifie ta connexion Internet.", "transient": true}
	if t.contains("failed to request quick tunnel") or t.contains("failed to unmarshal quick tunnel") \
			or t.contains("context deadline exceeded") or t.contains("timeout") or t.contains("429") \
			or t.contains("too many requests") or t.contains("1015") or still_running:
		return {"text": "Le service gratuit de Cloudflare (trycloudflare.com) est saturé ou refuse les demandes en ce moment.", "transient": true}
	if t.strip_edges() == "":
		return {"text": "cloudflared s'est arrêté sans rien afficher.", "transient": false}
	var lines := text.split("\n", false)
	for k in range(lines.size() - 1, -1, -1):
		var l := lines[k].strip_edges()
		if l.contains(" ERR ") or l.contains("error") or l.contains("failed") or l.contains("Incorrect"):
			var i := l.find(" ERR ")
			return {"text": "cloudflared : " + (l.substr(i + 5) if i >= 0 else l).substr(0, 180), "transient": false}
	return {"text": "Le service gratuit de Cloudflare (trycloudflare.com) n'a pas donné d'adresse.", "transient": true}


## Dernière ligne d'erreur de cloudflared (pour la console), sans l'horodatage.
static func _last_error_line(text: String) -> String:
	var lines := text.split("\n", false)
	for k in range(lines.size() - 1, -1, -1):
		var l := lines[k].strip_edges()
		if l.contains(" ERR ") or l.contains("failed") or l.contains("error"):
			var i := l.find(" ERR ")
			return (l.substr(i + 5) if i >= 0 else l).substr(0, 240)
	return ""


static func _pid_file(owner_pid: int) -> String:
	return "user://cloudflared-%d.pid" % owner_pid


## Nom du programme qui porte ce numéro de processus ("" s'il n'existe pas), en minuscules.
## (OS.is_process_running ne connaît que les processus lancés par ce jeu : on demande au système.)
static func _process_name(pid: int) -> String:
	if pid <= 0:
		return ""
	var out := []
	if OS.get_name() == "Windows":
		OS.execute("tasklist", ["/FI", "PID eq %d" % pid, "/FO", "CSV", "/NH"], out)
		var csv := str(out[0]) if not out.is_empty() else ""
		return csv.get_slice("\"", 1).to_lower() if csv.contains("\"%d\"" % pid) else ""
	OS.execute("ps", ["-p", str(pid), "-o", "comm="], out)
	return str(out[0]).strip_edges().to_lower() if not out.is_empty() else ""


## cloudflared laissés par un jeu arrêté brutalement (bouton Stop de l'éditeur, plantage) : on les ferme.
## Ceux d'un autre jeu encore ouvert sur ce PC (deuxième fenêtre pour tester) sont laissés tranquilles.
func _kill_stale_tunnel() -> void:
	var dir := DirAccess.open("user://")
	if dir == null:
		return
	for fname in dir.get_files():
		if fname.begins_with("cloudflared-") and fname.ends_with(".log"):
			dir.remove(fname) # journaux d'une ancienne version
			continue
		var owner_pid := -1
		if fname.begins_with("cloudflared-") and fname.ends_with(".pid"):
			owner_pid = int(fname.trim_prefix("cloudflared-").trim_suffix(".pid"))
		elif fname != OLD_PID_FILE.get_file():
			continue
		if owner_pid == OS.get_process_id():
			continue
		if owner_pid > 0 and _process_name(owner_pid).contains("godot"):
			continue
		var pid := int(FileAccess.get_file_as_string("user://" + fname).strip_edges())
		dir.remove(fname)
		if pid > 0 and _process_name(pid).contains("cloudflared"):
			OS.kill(pid)
