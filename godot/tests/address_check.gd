## Vérifie la lecture des liens d'invitation collés dans le client Godot (tock_data.gd, parse_address).
##   godot --headless --path godot -s res://tests/address_check.gd
extends SceneTree

const D = preload("res://scripts/tock_data.gd")

const CASES := [
	["https://life-fuji-punch-shipments.trycloudflare.com/?room=LMEN5", "wss://life-fuji-punch-shipments.trycloudflare.com/ws", "LMEN5"],
	["wss://abc-def.trycloudflare.com/ws", "wss://abc-def.trycloudflare.com/ws", ""],
	["  http://192.168.1.12:3000/?room=ab2cd  ", "ws://192.168.1.12:3000/ws", "AB2CD"],
	["192.168.1.12", "ws://192.168.1.12:3000/ws", ""],
	["192.168.1.12:3001", "ws://192.168.1.12:3001/ws", ""],
	["abc-def.trycloudflare.com", "wss://abc-def.trycloudflare.com/ws", ""],
	["localhost", "ws://localhost:3000/ws", ""],
	["ws://localhost:3000/ws", "ws://localhost:3000/ws", ""],
	["https://amis.example/tock/?server=wss%3A%2F%2Fmon.serveur%2Fws&room=QWERT", "wss://mon.serveur/ws", "QWERT"],
	["http://127.0.0.1:3002/#regles", "ws://127.0.0.1:3002/ws", ""],
	["", "", ""],
]


func _init() -> void:
	var fails := 0
	for c in CASES:
		var r := D.parse_address(c[0])
		if r["ws"] != c[1] or r["code"] != c[2]:
			fails += 1
			printerr("« %s » → %s, %s (attendu %s, %s)" % [c[0], r["ws"], r["code"], c[1], c[2]])
	print("Liens d'invitation : %d cas, %d erreur(s)" % [CASES.size(), fails])
	quit(0 if fails == 0 else 1)
