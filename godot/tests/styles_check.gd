## Banc d'essai des bordures arrondies (StyleBoxFlat) : la même bordure fine dessinée de plusieurs façons, pour
## comparer les coins à la loupe. Capture : godot --path godot res://tests/styles_check.tscn -- --out=chemin.png
extends Control

const BG := Color("#123326")
const PANEL := Color("#0d261c")


func _ready() -> void:
	var bg := ColorRect.new()
	bg.color = BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var win := Panel.new()
	win.position = Vector2(20, 20)
	win.size = Vector2(900, 520)
	win.add_theme_stylebox_override("panel", _box(PANEL, 16, Color(1, 1, 1, 0.16), 1, 0.5, 8))
	add_child(win)
	# [titre, fond, bordure, lissage, finesse des coins]
	var variants := [
		["actuel : demi-pixel, transparent", Color(1, 1, 1, 0.08), Color(1, 1, 1, 0.12), 0.5, 8],
		["lissage 1 px", Color(1, 1, 1, 0.08), Color(1, 1, 1, 0.12), 1.0, 8],
		["coins plus fins (16)", Color(1, 1, 1, 0.08), Color(1, 1, 1, 0.12), 0.5, 16],
		["lissage 1 px + coins 16", Color(1, 1, 1, 0.08), Color(1, 1, 1, 0.12), 1.0, 16],
		["couleurs opaques", _over(PANEL, Color(1, 1, 1, 0.08)), _over(PANEL, Color(1, 1, 1, 0.19)), 0.5, 8],
		["opaques + lissage 1 px + 16", _over(PANEL, Color(1, 1, 1, 0.08)), _over(PANEL, Color(1, 1, 1, 0.19)), 1.0, 16],
	]
	for k in variants.size():
		var v: Array = variants[k]
		var p := Panel.new()
		p.position = Vector2(40 + (k % 3) * 290, 50 + (k / 3) * 120)
		p.size = Vector2(110, 40)
		p.add_theme_stylebox_override("panel", _box(v[1], 10, v[2], 1, v[3], v[4]))
		add_child(p)
		var l := Label.new()
		l.text = v[0]
		l.position = p.position + Vector2(0, 46)
		l.add_theme_font_size_override("font_size", 13)
		add_child(l)
	for k in 2:
		var w := Panel.new()
		w.position = Vector2(40 + k * 300, 300)
		w.size = Vector2(260, 150)
		w.add_theme_stylebox_override("panel", _box(PANEL, 16, Color(1, 1, 1, 0.16) if k == 0 else _over(Color("#0a1f17"), Color(1, 1, 1, 0.16)), 1, 0.5 if k == 0 else 1.0, 8 if k == 0 else 16))
		add_child(w)
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			get_viewport().get_texture().get_image().save_png(a.substr(6))
	get_tree().quit()


func _box(bg: Color, radius: int, border: Color, bw: int, aa: float, detail: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(radius)
	sb.anti_aliasing = true
	sb.anti_aliasing_size = aa
	sb.corner_detail = detail
	sb.set_border_width_all(bw)
	sb.border_color = border
	return sb


## Couleur `top` posée sur `under` (opaque) : même rendu, sans transparence.
static func _over(under: Color, top: Color) -> Color:
	return Color(lerpf(under.r, top.r, top.a), lerpf(under.g, top.g, top.a), lerpf(under.b, top.b, top.a), 1.0)
