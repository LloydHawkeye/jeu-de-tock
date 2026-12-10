extends Node
## Activité Discord (Rich Presence) : « Joue à Tock! », où en est la partie, depuis quand.
##
## Le jeu parle directement au Discord ouvert sur le PC, par sa liaison locale (canal nommé discord-ipc-0 à 9), sans
## bibliothèque à installer. Sans Discord, sans identifiant d'application (CLIENT_ID vide) ou ailleurs que sous Windows,
## rien ne se passe. Discord ouvert après le jeu : retrouvé au bout de quelques secondes.
##
## Tout passe par un fil à part : une lecture de la liaison attend la réponse de Discord, le jeu ne doit pas se figer.
## Rien de personnel n'est envoyé : ni nom de joueur, ni code de partie.

## Identifiant de l'application Discord du jeu (portail des développeurs de Discord, « Application ID »). Public.
const CLIENT_ID := "1580676620786868297"
## Nom du jeu, au survol de l'image.
const GAME_NAME := "Tock!"
## Image de l'application (Rich Presence > Art Assets) affichée à côté de l'activité.
const LARGE_IMAGE := "logo"
## Bouton « Télécharger le jeu » sous l'activité ("" : pas de bouton).
const GAME_URL := "https://lloydhawkeye.itch.io/tock"
## Discord accepte 5 changements d'activité toutes les 20 s : on en envoie un toutes les 4 s au plus.
const SEND_GAP_MS := 4000
const RETRY_MS := 20000

var enabled := true
var client_id := CLIENT_ID
var connected := false # liaison établie avec Discord (lu par les tests)

var _thread: Thread = null
var _mutex := Mutex.new()
var _sem := Semaphore.new()
var _want: Dictionary = {}
var _want_v := 0
var _quit := false
var _last: Dictionary = {}
var _nonce := 0


func _ready() -> void:
	if DisplayServer.get_name() != "headless":
		start()


func start() -> void:
	if client_id == "" or OS.get_name() != "Windows" or _thread != null:
		return
	_thread = Thread.new()
	_thread.start(_run)


## Activité à montrer ({} : aucune). Rien n'est envoyé si elle n'a pas changé.
func set_activity(a: Dictionary) -> void:
	if not enabled:
		a = {}
	if a == _last:
		return
	_last = a.duplicate(true)
	_mutex.lock()
	_want = _last
	_want_v += 1
	_mutex.unlock()
	_sem.post()


func set_enabled(on: bool) -> void:
	enabled = on
	if not on:
		set_activity({})


func _exit_tree() -> void:
	if _thread == null:
		return
	_quit = true
	_sem.post()
	# Le fil s'arrête tout de suite, sauf s'il attend une réponse de Discord : on ne bloque pas la sortie pour lui.
	var t0 := Time.get_ticks_msec()
	while _thread.is_alive() and Time.get_ticks_msec() - t0 < 1000:
		OS.delay_msec(20)
	if not _thread.is_alive():
		_thread.wait_to_finish()


# ------------------------------------------------------------------ fil de la liaison
func _run() -> void:
	var f: FileAccess = null
	var sent_v := -1
	while not _quit:
		if f == null:
			f = _open()
			connected = f != null
			if f == null:
				_sleep(RETRY_MS)
				continue
			sent_v = -1
		_mutex.lock()
		var v := _want_v
		var a: Dictionary = _want.duplicate(true)
		_mutex.unlock()
		if v == sent_v:
			_sem.wait() # nouvelle activité ou sortie du jeu
			continue
		if not _send(f, a):
			f = null
			connected = false
			continue
		sent_v = v
		_sleep(SEND_GAP_MS)
	if f != null:
		f.close()


func _sleep(ms: int) -> void:
	var t0 := Time.get_ticks_msec()
	while not _quit and Time.get_ticks_msec() - t0 < ms:
		OS.delay_msec(100)


## Ouvre la liaison avec Discord et se présente (READY attendu). null si Discord n'est pas là.
func _open() -> FileAccess:
	for k in 10:
		# Godot n'ouvre le canal nommé que sous la forme \\?\pipe\… (\\.\pipe\… est refusé).
		var f := FileAccess.open("\\\\?\\pipe\\discord-ipc-%d" % k, FileAccess.READ_WRITE)
		if f == null:
			continue
		if not _write(f, 0, {"v": 1, "client_id": client_id}):
			f.close()
			continue
		var r = _read(f)
		if r is Dictionary and str(r.get("evt", "")) == "READY":
			return f
		if r is Dictionary:
			printerr("[discord] refusé : ", str(r.get("message", r)))
		f.close()
	return null


func _send(f: FileAccess, a: Dictionary) -> bool:
	_nonce += 1
	var args := {"pid": OS.get_process_id(), "activity": a if not a.is_empty() else null}
	if not _write(f, 1, {"cmd": "SET_ACTIVITY", "args": args, "nonce": str(_nonce)}):
		return false
	var r = _read(f)
	if r == null:
		return false
	if r is Dictionary and str(r.get("evt", "")) == "ERROR":
		printerr("[discord] activité refusée : ", JSON.stringify(r.get("data", {})))
	return true


## Trame : code (4 octets), longueur (4 octets), puis le JSON.
func _write(f: FileAccess, op: int, body: Dictionary) -> bool:
	var data := JSON.stringify(body).to_utf8_buffer()
	var hdr := PackedByteArray()
	hdr.resize(8)
	hdr.encode_u32(0, op)
	hdr.encode_u32(4, data.size())
	f.store_buffer(hdr + data)
	f.flush()
	return f.get_error() == OK


## Lit la réponse suivante (les PING de Discord ont leur PONG). null : liaison coupée.
func _read(f: FileAccess):
	while true:
		var hdr := f.get_buffer(8)
		if hdr.size() < 8:
			return null
		var op := hdr.decode_u32(0)
		var n := hdr.decode_u32(4)
		if n > 1 << 20:
			return null
		var body := f.get_buffer(n)
		if body.size() < n:
			return null
		var msg = JSON.parse_string(body.get_string_from_utf8())
		if op == 3: # PING
			if not _write(f, 4, msg if msg is Dictionary else {}):
				return null
			continue
		if op == 2: # fermeture
			if msg is Dictionary:
				printerr("[discord] ", str(msg.get("message", "")))
			return null
		return msg if msg is Dictionary else {}
	return null
