## Pendant un export, intègre au jeu exporté les images des cartes, les sons et les traductions (dossier assets/ du projet,
## ignoré par l'éditeur grâce à son fichier .gdignore : les images restent telles quelles, sans import), sous
## res://assets/. Copie aussi les textes légaux (dossier itch/ du dépôt) sous res://legal/, affichés par les crédits.
@tool
extends EditorExportPlugin


func _get_name() -> String:
	return "TockAssets"


const LEGAL_FILES := ["CONFIDENTIALITE.md", "CLUF.md"] # voir aussi scripts/credits.gd


func _export_begin(_features: PackedStringArray, _is_debug: bool, _path: String, _flags: int) -> void:
	var itch := ProjectSettings.globalize_path("res://").path_join("../itch").simplify_path()
	for f in LEGAL_FILES:
		if FileAccess.file_exists(itch.path_join(f)):
			add_file("res://legal/" + f, FileAccess.get_file_as_bytes(itch.path_join(f)), false)
		else:
			push_error("Texte légal introuvable (%s) : il manquera dans le jeu exporté." % itch.path_join(f))
	var src := ProjectSettings.globalize_path("res://assets")
	var n := _add_dir(src, "")
	if not FileAccess.file_exists(src.path_join("i18n/en.json")) or not DirAccess.dir_exists_absolute(src.path_join("cards")):
		push_error("Images des cartes ou traductions introuvables (%s) : le jeu exporté en sera privé." % src)
		return
	print("Images des cartes, sons et traductions intégrés au jeu exporté : %d fichiers (%s)" % [n, src])


func _add_dir(root: String, rel: String) -> int:
	var dir := DirAccess.open(root if rel == "" else root.path_join(rel))
	if dir == null:
		return 0
	var n := 0
	for f in dir.get_files():
		if f.begins_with(".") or f == "Thumbs.db":
			continue
		var sub := f if rel == "" else rel + "/" + f
		add_file("res://assets/" + sub, FileAccess.get_file_as_bytes(root.path_join(sub)), false)
		n += 1
	for d in dir.get_directories():
		if not d.begins_with("."):
			n += _add_dir(root, d if rel == "" else rel + "/" + d)
	return n
