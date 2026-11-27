## Pendant un export, copie le client web (dossier web/ du dépôt, à côté du projet Godot) dans le jeu
## exporté, sous res://web/. Le jeu qui héberge une partie le sert aux joueurs sur navigateur (Host,
## find_web_root) : l'exe seul suffit, sans dossier « web » à côté.
@tool
extends EditorExportPlugin


func _get_name() -> String:
	return "TockWeb"


func _export_begin(_features: PackedStringArray, _is_debug: bool, _path: String, _flags: int) -> void:
	var src := ProjectSettings.globalize_path("res://").path_join("../web").simplify_path()
	if not FileAccess.file_exists(src.path_join("index.html")):
		push_warning("Client web introuvable (%s) : le jeu exporté ne pourra pas accueillir les joueurs sur navigateur." % src)
		return
	print("Client web intégré au jeu exporté : %d fichiers (%s)" % [_add_dir(src, ""), src])


func _add_dir(root: String, rel: String) -> int:
	var dir := DirAccess.open(root if rel == "" else root.path_join(rel))
	if dir == null:
		return 0
	var n := 0
	for f in dir.get_files():
		if f.begins_with(".") or f == "Thumbs.db":
			continue
		var sub := f if rel == "" else rel + "/" + f
		add_file("res://web/" + sub, FileAccess.get_file_as_bytes(root.path_join(sub)), false)
		n += 1
	for d in dir.get_directories():
		if not d.begins_with("."):
			n += _add_dir(root, d if rel == "" else rel + "/" + d)
	return n
