## Vérifie la lecture des textes légaux (dossier itch/) affichés par les crédits (credits.gd, legal_sections).
##   godot --headless --path godot -s res://tests/legal_check.gd
extends SceneTree

const Credits = preload("res://scripts/credits.gd")


func _init() -> void:
	var fails := 0
	for l in ["fr", "en"]:
		var sections := Credits.legal_sections(l)
		var all := ""
		for s in sections:
			all += str(s[0]) + " " + str(s[1]) + " "
		var law := "French law" if l == "en" else "droit français"
		var other := "droit français" if l == "en" else "French law"
		for ok in [sections.size() > 8, all.contains(law), not all.contains(other), not all.contains("**"), all.contains("[b]")]:
			if not ok:
				fails += 1
	print("Textes légaux : %d erreur(s)" % fails)
	quit(0 if fails == 0 else 1)
