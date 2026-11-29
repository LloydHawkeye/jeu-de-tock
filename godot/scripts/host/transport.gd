## Petit serveur HTTP + WebSocket (RFC 6455) sur un seul port, pour que le jeu Godot héberge
## la partie sans Node : il sert le client web (dossier web/) aux amis et la passerelle /ws
## utilisée par les clients web et Godot. Tout est non bloquant : poll() à chaque image.
extends RefCounted

const WS_GUID := "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
const MAX_HEADER := 16384
const MAX_PAYLOAD := 65536
const MAX_WS_OUT := 8 * 1024 * 1024
const HTTP_TIMEOUT_MS := 15000
const PING_EVERY_MS := 25000
const DEAD_AFTER_MS := 70000
const IMAGE_EXT := ["png", "jpg", "jpeg", "webp", "svg"]
const MIME := {
	"html": "text/html; charset=utf-8",
	"js": "text/javascript; charset=utf-8",
	"mjs": "text/javascript; charset=utf-8",
	"css": "text/css; charset=utf-8",
	"json": "application/json; charset=utf-8",
	"png": "image/png",
	"jpg": "image/jpeg",
	"jpeg": "image/jpeg",
	"webp": "image/webp",
	"svg": "image/svg+xml",
	"ico": "image/x-icon",
	"txt": "text/plain; charset=utf-8",
	"md": "text/markdown; charset=utf-8",
	"woff2": "font/woff2",
}
const REASONS := {
	101: "Switching Protocols", 200: "OK", 400: "Bad Request", 403: "Forbidden", 404: "Not Found",
	405: "Method Not Allowed", 431: "Request Header Fields Too Large",
}
const NO_WEB_PAGE := """<!doctype html><meta charset="utf-8"><title>Tock</title>
<body style="font-family:sans-serif;background:#123326;color:#eef5ef;padding:2em">
<h1>Tock</h1><p>Cette partie est hébergée par le jeu Godot, mais ce jeu ne contient pas le client web
(il a été exporté sans le module addons/tock_export). Les joueurs Godot peuvent quand même se connecter avec l'adresse
<code>wss://…/ws</code> (ou <code>ws://…/ws</code> sur le même Wi-Fi).</p></body>"""


## Une connexion TCP : requête HTTP, puis WebSocket si le client demande /ws.
class Conn:
	extends RefCounted
	var peer: StreamPeerTCP
	var inbuf := PackedByteArray()
	var out := PackedByteArray()
	var ws := false
	var closing := false # fermer dès que tout est envoyé
	var close_frame_at := 0 # WebSocket : heure d'envoi prévue de la trame de fermeture (0 : pas prévue)
	var close_code := 1000
	var close_reason := ""
	var close_sent_at := 0 # WebSocket : trame de fermeture envoyée…
	var close_acked := false # … et celle du client reçue (on peut alors couper la connexion)
	var dead := false
	var client = null # joueur associé (rooms.gd)
	var opened_at := 0
	var last_rx := 0
	var last_ping := 0
	var frag := PackedByteArray()
	var frag_op := 0

	func is_open() -> bool:
		return ws and not closing and not dead

	func send_text(text: String) -> void:
		if is_open():
			frame(1, text.to_utf8_buffer())

	## Ferme la connexion. WebSocket : la trame de fermeture part 0,3 s plus tard (_poll_conn). Arrivée avec le dernier
	## message, le client Godot fermerait dans la même image et jetterait ce message sans l'avoir lu.
	func close(code := 1000, reason := "") -> void:
		if dead or closing:
			return
		closing = true
		if ws:
			close_code = code
			close_reason = reason
			close_frame_at = Time.get_ticks_msec() + 300

	## Ferme tout de suite (réponse à la fermeture du client, arrêt du serveur).
	func close_now(code := 1000, reason := "") -> void:
		close(code, reason)
		if ws and close_sent_at == 0 and not dead:
			send_close_frame()

	func send_close_frame() -> void:
		var p := PackedByteArray([(close_code >> 8) & 0xFF, close_code & 0xFF])
		p.append_array(close_reason.to_utf8_buffer())
		frame(8, p)
		close_sent_at = Time.get_ticks_msec()
		close_frame_at = 0

	func frame(op: int, payload: PackedByteArray) -> void:
		var n := payload.size()
		var h := PackedByteArray([0x80 | op])
		if n < 126:
			h.append(n)
		elif n < 65536:
			h.append_array(PackedByteArray([126, (n >> 8) & 0xFF, n & 0xFF]))
		else:
			h.append(127)
			for k in range(7, -1, -1):
				h.append((n >> (8 * k)) & 0xFF)
		out.append_array(h)
		out.append_array(payload)


var mgr # rooms.gd
var server := TCPServer.new()
var conns: Array = []
var web_root := "" # dossier du client web ("" : absent)
var port := 0


func _init(manager) -> void:
	mgr = manager


func listen(p: int, bind := "*") -> Error:
	var err := server.listen(p, bind)
	if err == OK:
		port = server.get_local_port()
	return err


func is_listening() -> bool:
	return server.is_listening()


func stop() -> void:
	for c in conns:
		if not c.dead:
			c.close_now(1001, "arret du serveur")
			_flush(c)
		_drop(c)
	conns.clear()
	server.stop()


func poll() -> void:
	while server.is_connection_available():
		var peer := server.take_connection()
		if peer == null:
			break
		peer.set_no_delay(true)
		var c := Conn.new()
		c.peer = peer
		c.opened_at = Time.get_ticks_msec()
		c.last_rx = c.opened_at
		conns.append(c)
	if conns.is_empty():
		return
	var t := Time.get_ticks_msec()
	var keep := []
	for c in conns:
		if not c.dead:
			_poll_conn(c, t)
		if c.dead:
			_drop(c)
		else:
			keep.append(c)
	conns = keep


func _drop(c: Conn) -> void:
	c.dead = true
	if c.peer != null and c.peer.get_status() != StreamPeerTCP.STATUS_NONE:
		c.peer.disconnect_from_host()
	if c.ws:
		c.ws = false
		mgr.on_close(c)


func _poll_conn(c: Conn, t: int) -> void:
	c.peer.poll()
	if c.peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
		c.dead = true
		return
	var avail := c.peer.get_available_bytes()
	if avail > 0:
		var res: Array = c.peer.get_partial_data(avail)
		if res[0] != OK:
			c.dead = true
			return
		c.inbuf.append_array(res[1])
		c.last_rx = t
	if c.ws:
		_read_frames(c) # en fermeture aussi : on attend la trame de fermeture du client
	elif not c.closing:
		_read_http(c)
	if c.ws and not c.closing:
		if t - c.last_rx > DEAD_AFTER_MS:
			c.dead = true
			return
		if t - c.last_ping > PING_EVERY_MS:
			c.last_ping = t
			c.frame(9, PackedByteArray())
	elif not c.ws and not c.closing and t - c.opened_at > HTTP_TIMEOUT_MS:
		c.dead = true
		return
	if c.ws and c.close_frame_at > 0 and t >= c.close_frame_at:
		c.send_close_frame()
	_flush(c)
	if c.ws and c.out.size() > MAX_WS_OUT:
		c.dead = true # client qui ne lit plus rien
		return
	# WebSocket : on ne coupe qu'après la réponse du client à la fermeture (ou 1,5 s), sinon il perdrait le dernier
	# message (« Cette session a été ouverte ailleurs », par exemple) : Godot vide ses messages reçus si la connexion
	# tombe avant qu'il les ait lus.
	if c.closing and c.out.is_empty() and (not c.ws or c.close_acked or (c.close_sent_at > 0 and t - c.close_sent_at > 1500)):
		c.dead = true


func _flush(c: Conn) -> void:
	for k in 16:
		if c.out.is_empty() or c.peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
			return
		var res: Array = c.peer.put_partial_data(c.out)
		if res[0] != OK:
			c.dead = true
			return
		var sent: int = res[1]
		if sent <= 0:
			return
		c.out = PackedByteArray() if sent >= c.out.size() else c.out.slice(sent)


# ------------------------------------------------------------------ HTTP
func _read_http(c: Conn) -> void:
	var raw := c.inbuf.get_string_from_ascii()
	var end := raw.find("\r\n\r\n")
	if end < 0:
		if c.inbuf.size() > MAX_HEADER:
			_reply(c, 431, "text/plain; charset=utf-8", "En-têtes trop longs.".to_utf8_buffer())
		return
	var head := c.inbuf.slice(0, end).get_string_from_utf8()
	c.inbuf = c.inbuf.slice(end + 4)
	var lines := head.split("\r\n")
	var first := lines[0].split(" ", false)
	if first.size() < 2:
		_reply(c, 400, "text/plain; charset=utf-8", "Requête invalide.".to_utf8_buffer())
		return
	var method := first[0].to_upper()
	var target := first[1]
	var headers := {}
	for k in range(1, lines.size()):
		var idx := lines[k].find(":")
		if idx > 0:
			headers[lines[k].substr(0, idx).strip_edges().to_lower()] = lines[k].substr(idx + 1).strip_edges()
	var path := target
	var q := path.find("?")
	if q >= 0:
		path = path.substr(0, q)
	if path == "/ws":
		var key := str(headers.get("sec-websocket-key", ""))
		if str(headers.get("upgrade", "")).to_lower() == "websocket" and key != "":
			_upgrade(c, key)
		else:
			_reply(c, 400, "text/plain; charset=utf-8", "WebSocket attendu.".to_utf8_buffer())
		return
	_serve(c, method, path)


func _upgrade(c: Conn, key: String) -> void:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA1)
	ctx.update((key + WS_GUID).to_utf8_buffer())
	var accept := Marshalls.raw_to_base64(ctx.finish())
	var resp := "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: %s\r\n\r\n" % accept
	c.out.append_array(resp.to_utf8_buffer())
	c.ws = true
	c.last_rx = Time.get_ticks_msec()
	c.last_ping = c.last_rx
	mgr.on_open(c)
	if not c.inbuf.is_empty():
		_read_frames(c)


func _reply(c: Conn, code: int, mime: String, body: PackedByteArray, head_only := false, cache := "no-cache") -> void:
	var h := "HTTP/1.1 %d %s\r\nContent-Type: %s\r\nContent-Length: %d\r\nAccess-Control-Allow-Origin: *\r\nCache-Control: %s\r\nConnection: close\r\n\r\n" % [
		code, REASONS.get(code, "OK"), mime, body.size(), cache]
	c.out.append_array(h.to_utf8_buffer())
	if not head_only:
		c.out.append_array(body)
	c.closing = true


func _serve(c: Conn, method: String, path: String) -> void:
	if method != "GET" and method != "HEAD":
		_reply(c, 405, "text/plain; charset=utf-8", "Méthode non prise en charge.".to_utf8_buffer())
		return
	var head_only := method == "HEAD"
	if path == "/health":
		_reply(c, 200, "text/plain", "ok".to_utf8_buffer(), head_only)
		return
	if path == "/api/cards":
		# Images d'une autre langue (assets/cards/en/) : elles remplacent les premières carte par carte.
		var langs := {}
		for lang in ["en"]:
			var lf := card_files("assets/cards/" + lang)
			if not lf.is_empty():
				langs[lang] = {"base": "/assets/cards/%s/" % lang, "files": lf}
		_reply(c, 200, "application/json", JSON.stringify({"base": "/assets/cards/", "files": card_files(), "langs": langs}, "", false).to_utf8_buffer(), head_only)
		return
	if web_root == "":
		if path == "/" or path == "/index.html":
			_reply(c, 200, MIME["html"], NO_WEB_PAGE.to_utf8_buffer(), head_only)
		else:
			_reply(c, 404, "text/plain; charset=utf-8", "Introuvable".to_utf8_buffer(), head_only)
		return
	var rel := percent_decode(path)
	for seg in rel.split("/"):
		if seg == ".." or seg.contains("\\") or seg.contains(":"):
			_reply(c, 403, "text/plain; charset=utf-8", "Interdit".to_utf8_buffer(), head_only)
			return
	var file := web_root.path_join(rel.trim_prefix("/"))
	if rel.ends_with("/") or DirAccess.dir_exists_absolute(file):
		file = file.path_join("index.html")
	if not FileAccess.file_exists(file):
		_reply(c, 404, "text/plain; charset=utf-8", "Introuvable".to_utf8_buffer(), head_only)
		return
	var ext := file.get_extension().to_lower()
	var cache := "no-cache" if ext in ["html", "js", "css"] else "public, max-age=3600"
	_reply(c, 200, MIME.get(ext, "application/octet-stream"), FileAccess.get_file_as_bytes(file), head_only, cache)


## Décode les %XX d'un chemin d'URL (String.uri_decode ignore les minuscules et change « + » en espace).
static func percent_decode(s: String) -> String:
	var src := s.to_utf8_buffer()
	var out := PackedByteArray()
	var i := 0
	while i < src.size():
		if src[i] == 37 and i + 2 < src.size():
			var hx := src.slice(i + 1, i + 3).get_string_from_ascii()
			if hx.is_valid_hex_number():
				out.append(hx.hex_to_int())
				i += 3
				continue
		out.append(src[i])
		i += 1
	return out.get_string_from_utf8()


## Images de cartes personnalisées déposées dans web/assets/cards/.
func card_files(sub := "assets/cards") -> Array:
	var out := []
	if web_root == "":
		return out
	var dir := DirAccess.open(web_root.path_join(sub))
	if dir == null:
		return out
	for f in dir.get_files():
		if IMAGE_EXT.has(f.get_extension().to_lower()):
			out.append(f)
	return out


# ------------------------------------------------------------------ WebSocket
func _read_frames(c: Conn) -> void:
	while not c.dead and not c.close_acked:
		var b := c.inbuf
		var n := b.size()
		if n < 2:
			return
		var fin := (b[0] & 0x80) != 0
		var op := b[0] & 0x0F
		var masked := (b[1] & 0x80) != 0
		var plen := b[1] & 0x7F
		var pos := 2
		if plen == 126:
			if n < 4:
				return
			plen = (b[2] << 8) | b[3]
			pos = 4
		elif plen == 127:
			if n < 10:
				return
			plen = 0
			for k in 8:
				plen = (plen << 8) | b[2 + k]
			pos = 10
		if plen > MAX_PAYLOAD or plen < 0:
			c.close(1009, "message trop long")
			return
		if not masked:
			c.close(1002, "message non masque")
			return
		if n < pos + 4 + plen:
			return
		var mask := b.slice(pos, pos + 4)
		pos += 4
		var payload := b.slice(pos, pos + plen)
		for k in plen:
			payload[k] = payload[k] ^ mask[k & 3]
		c.inbuf = b.slice(pos + plen)
		c.last_rx = Time.get_ticks_msec()
		if c.closing and op != 8:
			continue # en fermeture : seule compte la réponse du client à la fermeture
		match op:
			0:
				if c.frag_op == 0:
					c.close(1002, "suite inattendue")
					return
				c.frag.append_array(payload)
				if c.frag.size() > MAX_PAYLOAD:
					c.close(1009, "message trop long")
					return
				if fin:
					var data := c.frag
					c.frag = PackedByteArray()
					c.frag_op = 0
					mgr.on_message(c, data.get_string_from_utf8())
			1, 2:
				if fin:
					mgr.on_message(c, payload.get_string_from_utf8())
				else:
					c.frag_op = op
					c.frag = payload
			8:
				c.close_now(1000, "") # réponse tout de suite (sans effet si c'est la réponse à notre fermeture)
				c.close_acked = true
				return
			9:
				c.frame(10, payload)
			10:
				pass
			_:
				c.close(1002, "type inconnu")
				return
