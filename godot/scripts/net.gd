## Connexion au serveur du Tock (autoload « Net »), avec reconnexion automatique :
##   ws://… ou wss://…   WebSocket (serveur Node, jeu Godot qui héberge sur le réseau local, ou ce jeu lui-même) ;
##   eos://<identifiant> partie en ligne : P2P avec l'hôte par Epic Online Services (online.gd).
## Les messages sont les mêmes dans les deux cas (PROTOCOLE.md).
extends Node

signal connected
signal disconnected
signal message_received(msg: Dictionary)

const EOS_SCHEME := "eos://"

var url := ""
var socket := WebSocketPeer.new()
var _state := WebSocketPeer.STATE_CLOSED
var _want := false
var _retry_delay := 0.5
var _retry_timer := 0.0
var _eos := false # url en eos:// : la connexion passe par Online
var _eos_up := false
var _attempt := 0
var _online_hooked := false
## Code de la partie en ligne : si l'hôte reste injoignable, on le cherche par ce code (son identifiant Epic a pu changer).
var eos_code := ""
var _eos_fails := 0


func connect_to(new_url: String) -> void:
	url = new_url.strip_edges()
	_want = true
	_retry_delay = 0.5
	_retry_timer = 0.0
	_open()


func disconnect_from_server() -> void:
	_want = false
	_attempt += 1
	if _eos:
		_eos_up = false
		Online.client_close()
	socket.close()


## Une connexion est voulue (et se refait toute seule si elle tombe).
func is_active() -> bool:
	return _want


func is_open() -> bool:
	if _eos:
		return _eos_up and Online.client_is_open()
	return socket.get_ready_state() == WebSocketPeer.STATE_OPEN


func send_msg(msg: Dictionary) -> bool:
	if not is_open():
		return false
	if _eos:
		return Online.client_send(JSON.stringify(msg))
	socket.send_text(JSON.stringify(msg))
	return true


## Partie en ligne (eos://…) : identifiant Epic de l'hôte, sinon "".
static func eos_host(u: String) -> String:
	return u.substr(EOS_SCHEME.length()) if u.begins_with(EOS_SCHEME) else ""


func _open() -> void:
	_attempt += 1
	if socket.get_ready_state() != WebSocketPeer.STATE_CLOSED:
		socket.close()
	_state = WebSocketPeer.STATE_CLOSED
	if _eos:
		_eos_up = false
		Online.client_close()
	_eos = url.begins_with(EOS_SCHEME)
	if _eos:
		_open_eos(_attempt)
		return
	socket = WebSocketPeer.new()
	socket.inbound_buffer_size = 1 << 20
	socket.outbound_buffer_size = 1 << 16
	if socket.connect_to_url(url) != OK:
		_schedule_retry()


func _open_eos(attempt: int) -> void:
	if not _online_hooked:
		_online_hooked = true
		Online.client_connected.connect(_on_eos_connected)
		Online.client_disconnected.connect(_on_eos_disconnected)
		Online.client_message.connect(_on_eos_message)
	var ok: bool = await Online.ensure_ready_async()
	if attempt != _attempt or not _want:
		return # autre connexion demandée entre-temps
	if ok and _eos_fails >= 2 and eos_code != "":
		_eos_fails = 0
		var g: Dictionary = await Online.find_code_async(eos_code)
		if attempt != _attempt or not _want:
			return
		if not g.has("error"):
			url = EOS_SCHEME + str(g["owner"])
	if not ok or not Online.client_open(eos_host(url)):
		_schedule_retry()


func _on_eos_connected() -> void:
	if not _eos:
		return
	_eos_up = true
	_eos_fails = 0
	_retry_delay = 0.5
	connected.emit()


func _on_eos_disconnected() -> void:
	if not _eos:
		return
	var was_up := _eos_up
	_eos_up = false
	if was_up:
		disconnected.emit()
	else:
		_eos_fails += 1
	_schedule_retry()


func _on_eos_message(text: String) -> void:
	if not _eos:
		return
	var data = JSON.parse_string(text)
	if data is Dictionary:
		message_received.emit(data)


func _schedule_retry() -> void:
	if not _want:
		return
	_retry_timer = _retry_delay
	_retry_delay = minf(_retry_delay * 2.0, 8.0)


func _process(delta: float) -> void:
	if _retry_timer > 0.0:
		_retry_timer -= delta
		if _retry_timer <= 0.0 and _want:
			_open()
		return
	if _eos:
		return # Online lit les paquets et prévient par ses signaux
	socket.poll()
	var st := socket.get_ready_state()
	var prev := _state
	_state = st
	if st != prev and st == WebSocketPeer.STATE_OPEN:
		_retry_delay = 0.5
		connected.emit()
	# Messages reçus, y compris ceux arrivés juste avant une fermeture (le serveur envoie souvent une erreur, puis ferme).
	while socket.get_available_packet_count() > 0:
		var data = JSON.parse_string(socket.get_packet().get_string_from_utf8())
		if data is Dictionary:
			message_received.emit(data)
	if st != prev and st == WebSocketPeer.STATE_CLOSED:
		if prev == WebSocketPeer.STATE_OPEN or prev == WebSocketPeer.STATE_CLOSING:
			disconnected.emit()
		_schedule_retry()
