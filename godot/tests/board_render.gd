## Rendu du plateau seul (sans étiquettes des joueurs), en image carrée : modèle du vrai plateau, par exemple pour
## faire dessiner une illustration ou une icône qui lui ressemble.
##   godot --path godot res://tests/board_render.tscn -- --out=plateau.png [--size=1024]
extends Node

const BoardView = preload("res://scripts/board_view.gd")


func _ready() -> void:
	var side := 1024
	var out := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.substr(6)
		elif a.begins_with("--size="):
			side = int(a.substr(7))
	var vp := SubViewport.new()
	vp.size = Vector2i(side, side)
	vp.transparent_bg = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(vp)
	var b = BoardView.new()
	b.show_labels = false
	b.size = Vector2(side, side)
	vp.add_child(b)
	# Quelques pions en route, les autres dans leur enclos.
	var no := [false, false, false, false]
	b.set_pawns([[6, -1, -1, -1], [25, 31, -1, -1], [44, -1, -1, -1], [63, 101, -1, -1]], [no, no, no, no])
	for k in 4:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	if out != "":
		vp.get_texture().get_image().save_png(out)
		print("plateau : ", out)
	get_tree().quit()
