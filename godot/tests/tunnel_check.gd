## Vérifie les explications données quand cloudflared n'ouvre pas de tunnel (host.gd, tunnel_failure_reason).
##   godot --headless --path godot -s res://tests/tunnel_check.gd
extends SceneTree

const Host = preload("res://scripts/host/host.gd")


func _init() -> void:
	var cases := [
		# [sortie de cloudflared, toujours lancé, début attendu du message, nouvel essai possible]
		["2026-11-26T15:52:14Z INF Requesting new quick Tunnel on trycloudflare.com...\nfailed to request quick Tunnel: Post \"https://api.trycloudflare.com/tunnel\": context deadline exceeded (Client.Timeout exceeded while awaiting headers)", false, "Le service gratuit", true],
		["INF Requesting new quick Tunnel on trycloudflare.com...\nfailed to unmarshal quick Tunnel: invalid character 'e' looking for beginning of value", false, "Le service gratuit", true],
		["INF Requesting new quick Tunnel on trycloudflare.com...", true, "Le service gratuit", true],
		["failed to request quick Tunnel: Post \"https://api.trycloudflare.com/tunnel\": dial tcp: lookup api.trycloudflare.com: no such host", false, "cloudflared n'arrive pas", true],
		["", false, "cloudflared s'est arrêté", false],
		["Incorrect Usage. flag provided but not defined: -option-inconnue", false, "cloudflared : Incorrect", false],
	]
	var fails := 0
	for c in cases:
		var r: Dictionary = Host.tunnel_failure_reason(c[0], c[1])
		if not str(r["text"]).begins_with(c[2]) or bool(r["transient"]) != c[3]:
			fails += 1
			printerr("« %s » → %s (%s)" % [str(c[0]).substr(0, 60), r["text"], r["transient"]])
	print("Explications du tunnel : %d cas, %d erreur(s)" % [cases.size(), fails])
	quit(0 if fails == 0 else 1)
