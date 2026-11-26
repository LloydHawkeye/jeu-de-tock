## Plateau du Tock dessiné comme un vrai plateau en bois : piste en étoile (X) dont les pointes
## sont dans les coins, encoches en V au milieu des côtés, cases numérotées 1 à 18, maisons en
## diagonale depuis la pointe (le « pieu », case 16), départ coloré (case 18), enclos le long des bords.
## Même géométrie que le client web (web/js/board.js). Le joueur local est en bas à gauche.
extends Control

const D = preload("res://scripts/tock_data.gd")
const CardView = preload("res://scripts/card_view.gd")

signal pawn_clicked(seat: int, idx: int)
signal target_clicked(key: String)
signal hover_changed(pawn_ref: String, target_key: String)
signal animation_done

const HOLE_R := 13.0
const PAWN_R := 16.0
const HOP_TIME := 0.115
const INK := Color(0.23, 0.137, 0.05, 0.85)

# Gabarit d'un « pétale » (coin haut-gauche), dans l'ordre de la piste :
# numéros 8 → 13, 14 → 18 autour de la pointe (16 = pieu, 18 = départ), puis 1 → 7.
const UNIT := [
	Vector2(362, 468), Vector2(326, 446), Vector2(286, 430), Vector2(244, 418), Vector2(200, 408), Vector2(156, 398),
	Vector2(112, 380), Vector2(148, 268), Vector2(150, 150), Vector2(268, 148), Vector2(380, 112),
	Vector2(398, 156), Vector2(408, 200), Vector2(418, 244), Vector2(430, 286), Vector2(446, 326), Vector2(468, 362), Vector2(500, 392),
]
const UNIT_NUM := [8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 1, 2, 3, 4, 5, 6, 7]
const HOME_PTS := [Vector2(195, 195), Vector2(229, 229), Vector2(263, 263), Vector2(297, 297)]
const BASE_PTS := [Vector2(104, 46), Vector2(150, 46), Vector2(196, 46), Vector2(242, 46)]
const BASE_ARROW := Vector2(286, 46)
const LABEL_PT := Vector2(338, 338)

var view := 0
var pawns: Array = []
var fresh: Array = []
var names: Array = ["", "", "", ""]
var subs: Array = ["", "", "", ""]
var turn := -1
var marks: Dictionary = {}

var _disp: Array = []
var _lift: Array = []
var _order: Array = []
var _steps: Array = []
var _step_t := 0.0
var _step_started := false
var _final_pawns: Array = []
var _final_fresh: Array = []
var _puffs: Array = []
var _dash := 0.0
var _hover_pawn := ""
var _hover_target := ""
var _wood: Texture2D
var _band_outer := PackedVector2Array()
var _band_inner := PackedVector2Array()
var _center_card # CardView (carte jouée en dernier, au centre du plateau)


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = false
	for s in D.SEATS:
		pawns.append([D.BASE, D.BASE, D.BASE, D.BASE])
		fresh.append([false, false, false, false])
		_disp.append([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])
		_lift.append([1.0, 1.0, 1.0, 1.0])
		for i in D.PAWNS:
			_order.append(Vector2i(s, i))
	_make_wood()
	_center_card = CardView.new()
	_center_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_center_card.compact = true
	_center_card.visible = false
	add_child(_center_card)
	_rebuild_band()
	set_pawns(pawns, fresh)


# ------------------------------------------------------------------ géométrie
static func _rot(p: Vector2, k: int) -> Vector2:
	match k:
		1:
			return Vector2(1000.0 - p.y, p.x)
		2:
			return Vector2(1000.0 - p.x, 1000.0 - p.y)
		3:
			return Vector2(p.y, 1000.0 - p.x)
	return p


func _quarter(s: int) -> int:
	return posmod(s - view - 1, 4)


func track_xy(i: int) -> Vector2:
	var j := posmod(i + 10, D.TRACK)
	return _rot(UNIT[j % 18], _quarter(int(j / 18.0)))


func track_num(i: int) -> int:
	return UNIT_NUM[posmod(i + 10, D.TRACK) % 18]


func home_xy(s: int, k: int) -> Vector2:
	return _rot(HOME_PTS[k], _quarter(s))


func base_xy(s: int, i: int) -> Vector2:
	return _rot(BASE_PTS[i], _quarter(s))


func pos_xy(s: int, i: int, pos: int) -> Vector2:
	if pos == D.BASE:
		return base_xy(s, i)
	if pos >= D.HOME:
		return home_xy(s, pos - D.HOME)
	return track_xy(pos)


func outward(i: int) -> Vector2:
	var d := (track_xy(i + 1) - track_xy(i - 1)).normalized()
	return Vector2(d.y, -d.x)


func _xf() -> Transform2D:
	var sc := minf(size.x, size.y) / 1000.0
	var off := (size - Vector2(1000, 1000) * sc) * 0.5
	return Transform2D(0.0, Vector2(sc, sc), 0.0, off)


# ------------------------------------------------------------------ état
func set_view(v: int) -> void:
	if v == view:
		return
	view = v
	_rebuild_band()
	set_pawns(pawns, fresh)


func set_pawns(p: Array, f: Array) -> void:
	pawns = p.duplicate(true)
	fresh = f.duplicate(true)
	for s in D.SEATS:
		for i in D.PAWNS:
			_disp[s][i] = pos_xy(s, i, int(pawns[s][i]))
			_lift[s][i] = 1.0
	queue_redraw()


func set_info(n: Array, sb: Array, t: int) -> void:
	names = n
	subs = sb
	turn = t
	queue_redraw()


func set_marks(m: Dictionary) -> void:
	marks = m
	_update_cursor()
	queue_redraw()


func set_center(card: String, seat: int, seven_left: int, tex: Texture2D) -> void:
	_center_card.visible = card != ""
	if card == "":
		return
	_center_card.setup(card, tex)
	_center_card.outline_color = D.SEAT_MAIN[seat] if seat >= 0 else Color(0, 0, 0, 0)
	_center_card.badge_text = ("reste %d" % seven_left) if seven_left > 0 else ""
	_center_card.queue_redraw()
	_layout_center()


func _layout_center() -> void:
	var xf := _xf()
	var sc := xf.get_scale().x
	var w := 92.0 * sc
	_center_card.size = Vector2(w, w * 1.4)
	_center_card.custom_minimum_size = Vector2.ZERO
	_center_card.position = xf * Vector2(500, 500) - _center_card.size * 0.5


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		_layout_center()


# ------------------------------------------------------------------ animations
## Lance l'animation d'un coup. Renvoie false s'il n'y a rien à animer (état appliqué tout de suite).
func play(events: Array, final_pawns: Array, final_fresh: Array) -> bool:
	_final_pawns = final_pawns
	_final_fresh = final_fresh
	_steps.clear()
	var k := 0
	while k < events.size():
		var ev: Dictionary = events[k]
		var t: String = str(ev.get("type", ""))
		if t == "move":
			var s := int(ev["pawn"][0])
			var i := int(ev["pawn"][1])
			var path: Array = ev["path"]
			if int(ev["from"]) == D.BASE:
				_steps.append({"tracks": [{"s": s, "i": i, "to": pos_xy(s, i, int(path[-1]))}], "dur": 0.38, "lift": 0.15})
			else:
				var prev := pos_xy(s, i, int(ev["from"]))
				for p in path:
					var to := pos_xy(s, i, int(p))
					var dur := HOP_TIME * clampf(prev.distance_to(to) / 50.0, 1.0, 2.0)
					_steps.append({"tracks": [{"s": s, "i": i, "to": to}], "dur": dur, "lift": 0.28})
					prev = to
			var tracks := []
			while k + 1 < events.size() and str(events[k + 1].get("type", "")) == "capture":
				k += 1
				var c: Dictionary = events[k]
				var cs := int(c["pawn"][0])
				var ci := int(c["pawn"][1])
				tracks.append({"s": cs, "i": ci, "to": base_xy(cs, ci)})
			if not tracks.is_empty():
				_steps.append({"tracks": tracks, "dur": 0.44, "lift": 0.15, "puff": true})
		elif t == "capture":
			var cs2 := int(ev["pawn"][0])
			var ci2 := int(ev["pawn"][1])
			_steps.append({"tracks": [{"s": cs2, "i": ci2, "to": base_xy(cs2, ci2)}], "dur": 0.44, "lift": 0.15})
		elif t == "swap":
			var a: Array = ev["a"]
			var b: Array = ev["b"]
			_steps.append({"tracks": [
				{"s": int(a[0]), "i": int(a[1]), "to": pos_xy(int(a[0]), int(a[1]), int(ev["bFrom"]))},
				{"s": int(b[0]), "i": int(b[1]), "to": pos_xy(int(b[0]), int(b[1]), int(ev["aFrom"]))},
			], "dur": 0.54, "lift": 0.15})
		k += 1
	if _steps.is_empty():
		set_pawns(final_pawns, final_fresh)
		return false
	_step_started = false
	return true


func is_animating() -> bool:
	return not _steps.is_empty()


func _raise(s: int, i: int) -> void:
	var v := Vector2i(s, i)
	_order.erase(v)
	_order.append(v)


func _process(delta: float) -> void:
	var redraw := false
	if not _steps.is_empty():
		var st: Dictionary = _steps[0]
		if not _step_started:
			_step_started = true
			_step_t = 0.0
			var from := []
			for tr in st["tracks"]:
				from.append(_disp[tr["s"]][tr["i"]])
				_raise(tr["s"], tr["i"])
				if st.get("puff", false):
					_puffs.append({"p": _disp[tr["s"]][tr["i"]], "t": 0.0})
			st["from"] = from
		_step_t += delta
		var u := clampf(_step_t / float(st["dur"]), 0.0, 1.0)
		var e := u * u * 2.0 if u < 0.5 else 1.0 - pow(-2.0 * u + 2.0, 2.0) / 2.0
		var n := 0
		for tr in st["tracks"]:
			var f: Vector2 = st["from"][n]
			_disp[tr["s"]][tr["i"]] = f.lerp(tr["to"], e)
			_lift[tr["s"]][tr["i"]] = 1.0 + sin(PI * u) * float(st["lift"])
			n += 1
		if u >= 1.0:
			for tr in st["tracks"]:
				_lift[tr["s"]][tr["i"]] = 1.0
			_steps.pop_front()
			_step_started = false
			if _steps.is_empty():
				set_pawns(_final_pawns, _final_fresh)
				animation_done.emit()
		redraw = true
	if not _puffs.is_empty():
		for p in _puffs:
			p["t"] = float(p["t"]) + delta
		_puffs = _puffs.filter(func(p): return float(p["t"]) < 0.35)
		redraw = true
	if not (marks.get("movable", {}) as Dictionary).is_empty() or not (marks.get("targets", []) as Array).is_empty() or not (marks.get("swap_targets", {}) as Dictionary).is_empty():
		_dash = fmod(_dash + delta * 1.6, TAU)
		redraw = true
	if redraw:
		queue_redraw()


# ------------------------------------------------------------------ souris
func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var bp: Vector2 = _xf().affine_inverse() * (event as InputEventMouseMotion).position
		var t := _target_at(bp)
		var p := "" if t != "" else _pawn_at(bp)
		if t != _hover_target or p != _hover_pawn:
			_hover_target = t
			_hover_pawn = p
			_update_cursor()
			hover_changed.emit(_hover_pawn, _hover_target)
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if not mb.pressed or mb.button_index != MOUSE_BUTTON_LEFT:
			return
		var bp2: Vector2 = _xf().affine_inverse() * mb.position
		var key := _target_at(bp2)
		if key != "":
			target_clicked.emit(key)
			accept_event()
			return
		var r := _pawn_at(bp2)
		if r != "":
			var parts := r.split(".")
			pawn_clicked.emit(int(parts[0]), int(parts[1]))
			accept_event()


func _update_cursor() -> void:
	var clickable := _hover_target != "" or (_hover_pawn != "" and ((marks.get("movable", {}) as Dictionary).has(_hover_pawn) or (marks.get("swap_targets", {}) as Dictionary).has(_hover_pawn)))
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if clickable else Control.CURSOR_ARROW


func _target_at(bp: Vector2) -> String:
	for t in marks.get("targets", []):
		if t.get("ghost", false):
			continue
		if pos_xy(int(t["owner"]), int(t["idx"]), int(t["pos"])).distance_to(bp) <= 25.0:
			return str(t["key"])
	return ""


func _pawn_at(bp: Vector2) -> String:
	for n in range(_order.size() - 1, -1, -1):
		var v: Vector2i = _order[n]
		if (_disp[v.x][v.y] as Vector2).distance_to(bp) <= PAWN_R + 5.0:
			return "%d.%d" % [v.x, v.y]
	return ""


# ------------------------------------------------------------------ dessin
## Texture de bois veiné générée une fois (veines horizontales ondulées).
func _make_wood() -> void:
	var px := 256
	var img := Image.create_empty(px, px, false, Image.FORMAT_RGB8)
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_PERLIN
	noise.seed = 11
	noise.frequency = 0.02
	noise.fractal_octaves = 3
	var light := Color("#efd4a2")
	var mid := Color("#e0ba80")
	var dark := Color("#b5844e")
	for y in px:
		for x in px:
			var n := noise.get_noise_2d(x * 0.35, y * 2.2)
			var stripe := pow(0.5 + 0.5 * sin(y * 0.36 + n * 9.0), 6.0)
			var c := light.lerp(mid, 0.5 + 0.5 * noise.get_noise_2d(x * 1.5 + 500.0, y * 0.6))
			img.set_pixel(x, y, c.lerp(dark, stripe * 0.42))
	_wood = ImageTexture.create_from_image(img)


static func _catmull(p0: Vector2, p1: Vector2, p2: Vector2, p3: Vector2, t: float) -> Vector2:
	var t2 := t * t
	var t3 := t2 * t
	return 0.5 * ((2.0 * p1) + (p2 - p0) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 + (3.0 * p1 - p0 - 3.0 * p2 + p3) * t3)


static func _smooth_closed(pts: Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	var n := pts.size()
	for i in n:
		var p0: Vector2 = pts[posmod(i - 1, n)]
		var p1: Vector2 = pts[i]
		var p2: Vector2 = pts[(i + 1) % n]
		var p3: Vector2 = pts[(i + 2) % n]
		for k in 8:
			out.append(_catmull(p0, p1, p2, p3, k / 8.0))
	out.append(out[0])
	return out


func _rebuild_band() -> void:
	var outer := []
	var inner := []
	for i in D.TRACK:
		var p := track_xy(i)
		var nrm := outward(i)
		outer.append(p + nrm * 26.0)
		inner.append(p - nrm * 26.0)
	_band_outer = _smooth_closed(outer)
	_band_inner = _smooth_closed(inner)


func _sb(bg: Color, radius: float, border := Color(0, 0, 0, 0), bw := 0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(int(radius))
	sb.anti_aliasing = true
	if bw > 0:
		sb.set_border_width_all(bw)
		sb.border_color = border
	return sb


func _text(font: Font, center: Vector2, text: String, fs: int, col: Color) -> void:
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	draw_string(font, Vector2(center.x - w * 0.5, center.y + fs * 0.35), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)


func _ring(c: Vector2, r: float, col: Color, width: float, dashed: bool) -> void:
	if not dashed:
		draw_arc(c, r, 0.0, TAU, 40, col, width, true)
		return
	for k in 10:
		var a0 := _dash + k * TAU / 10.0
		draw_arc(c, r, a0, a0 + TAU / 10.0 * 0.55, 6, col, width, true)


func _draw() -> void:
	var font := get_theme_default_font()
	draw_set_transform_matrix(_xf())

	# Planche de bois
	draw_style_box(_sb(Color("#e0bb82"), 30), Rect2(2, 2, 996, 996))
	if _wood != null:
		draw_texture_rect(_wood, Rect2(14, 14, 972, 972), false)
	var frame := _sb(Color(0, 0, 0, 0), 30, Color("#7a4a22"), 14)
	frame.draw_center = false
	draw_style_box(frame, Rect2(2, 2, 996, 996))

	# Lignes gravées de la piste
	draw_polyline(_band_outer, INK, 2.6, true)
	draw_polyline(_band_inner, INK, 2.6, true)
	_text(font, Vector2(108, 500), "TOCK", 46, INK)

	# Maisons et flèches des pieux
	for s in D.SEATS:
		var q := _quarter(s)
		for k in D.HOME_SIZE:
			var hp := home_xy(s, k)
			draw_circle(hp, HOLE_R + 2.0, Color("#2b1a0c"), true, -1.0, true)
			draw_arc(hp, HOLE_R + 2.0, 0.0, TAU, 32, D.SEAT_MAIN[s], 4.5, true)
		var tip := _rot(Vector2(150, 150), q)
		var dir := (Vector2(500, 500) - tip).normalized()
		var perp := Vector2(-dir.y, dir.x)
		draw_colored_polygon(PackedVector2Array([tip + dir * 38.0, tip + dir * 24.0 + perp * 7.0, tip + dir * 24.0 - perp * 7.0]), INK)

	# Cases de la piste
	for i in D.TRACK:
		var p := track_xy(i)
		var num := track_num(i)
		if num == 14 or num == 16 or num == 18:
			draw_arc(p, HOLE_R + 9.0, 0.0, TAU, 40, INK, 2.4, true)
		if num == 18:
			var owner := int(posmod(i + 10, D.TRACK) / 18.0)
			draw_circle(p, HOLE_R + 5.0, D.SEAT_MAIN[owner], true, -1.0, true)
		draw_circle(p, HOLE_R, Color("#2b1a0c"), true, -1.0, true)
		draw_arc(p, HOLE_R, 0.0, TAU, 24, Color(0.4, 0.24, 0.1, 0.6), 1.5, true)
		# Au fond des encoches c'est étroit : le 6 et le 8 passent à l'intérieur, le 7 remonte dans l'encoche.
		var off := 40.0
		if num == 6 or num == 8:
			off = -36.0
		elif num == 7:
			off = 64.0
		elif num == 16:
			off = 46.0
		_text(font, p + outward(i) * off, str(num), 19, Color(0.23, 0.137, 0.05, 0.72))

	# Enclos le long des bords
	for s in D.SEATS:
		var q2 := _quarter(s)
		var c1 := _rot(Vector2(80, 22), q2)
		var c2 := _rot(Vector2(266, 70), q2)
		var pad := Rect2(Vector2(minf(c1.x, c2.x), minf(c1.y, c2.y)), (c2 - c1).abs())
		var active := turn == s
		var col: Color = D.SEAT_MAIN[s]
		draw_style_box(_sb(Color(col, 0.3 if active else 0.18), 22, D.GOLD_LIGHT if active else Color(col, 0.55), 5 if active else 2), pad)
		for i in D.PAWNS:
			var bp := base_xy(s, i)
			draw_circle(bp, HOLE_R + 1.0, Color("#2b1a0c"), true, -1.0, true)
			draw_arc(bp, HOLE_R + 1.0, 0.0, TAU, 24, D.SEAT_DARK[s], 2.0, true)
		var ap := _rot(BASE_ARROW, q2)
		var ad := (_rot(Vector2(1, 0), q2) - _rot(Vector2.ZERO, q2)).normalized()
		var pp := Vector2(-ad.y, ad.x)
		draw_colored_polygon(PackedVector2Array([ap + ad * 12.0, ap - ad * 9.0 + pp * 11.0, ap - ad * 9.0 - pp * 11.0]), INK)

	# Étiquettes des joueurs
	for s in D.SEATS:
		var lp := _rot(LABEL_PT, _quarter(s))
		var nm: String = str(names[s]) if str(names[s]) != "" else str(D.SEAT_NAMES[s])
		if nm.length() > 11:
			nm = nm.substr(0, 10) + "…"
		var active2 := turn == s
		var tw := font.get_string_size(nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 27).x
		var bw := maxf(90.0, tw + 34.0)
		draw_style_box(_sb(Color(0.14, 0.07, 0.016, 0.66), 21, D.GOLD_LIGHT if active2 else D.SEAT_MAIN[s], 5 if active2 else 3), Rect2(lp.x - bw * 0.5, lp.y - 21, bw, 42))
		_text(font, lp, nm, 27, D.GOLD_LIGHT if active2 else Color.WHITE)
		if str(subs[s]) != "":
			_text_outline(font, lp + Vector2(0, 38), str(subs[s]), 20, Color("#fff3d6"))

	# Chemin prévisualisé
	var path_m = marks.get("path")
	if path_m is Dictionary:
		var ps: Array = path_m["path"]
		for n in range(0, ps.size() - 1):
			draw_circle(pos_xy(int(path_m["owner"]), int(path_m["idx"]), int(ps[n])), 5.0, Color(1, 1, 1, 0.8), true, -1.0, true)

	# Pions
	var movable: Dictionary = marks.get("movable", {})
	var swap_t: Dictionary = marks.get("swap_targets", {})
	var caps: Dictionary = marks.get("captures", {})
	var selected: String = str(marks.get("selected", ""))
	for v in _order:
		var s3: int = v.x
		var i3: int = v.y
		var c: Vector2 = _disp[s3][i3]
		var k3: float = _lift[s3][i3]
		var r3 := "%d.%d" % [s3, i3]
		draw_circle(c + Vector2(3, 6) * k3, 14.0 * k3, Color(0.16, 0.08, 0.02, 0.38), true, -1.0, true)
		if selected == r3:
			_ring(c, PAWN_R + 8.0, D.GOLD, 5.0, false)
		elif caps.has(r3):
			_ring(c, PAWN_R + 8.0, Color("#ff4545"), 5.0, false)
		elif swap_t.has(r3):
			_ring(c, PAWN_R + 8.0, Color("#7fe3ff"), 4.0, true)
		elif movable.has(r3):
			_ring(c, PAWN_R + 8.0, Color.WHITE, 3.5, true)
		var rad := PAWN_R * k3
		draw_circle(c, rad, D.SEAT_DARK[s3], true, -1.0, true)
		draw_circle(c, rad - 2.5, D.SEAT_MAIN[s3], true, -1.0, true)
		draw_circle(c + Vector2(-3, -3) * k3, rad * 0.55, Color(D.SEAT_LIGHT[s3], 0.55), true, -1.0, true)
		draw_arc(c, rad - 6.0, 0.0, TAU, 24, Color(1, 1, 1, 0.25), 2.0, true)
		draw_circle(c + Vector2(-5, -6) * k3, 4.0 * k3, Color(1, 1, 1, 0.7), true, -1.0, true)
		if bool(fresh[s3][i3]) and _steps.is_empty():
			var sh := c + Vector2(13, -14)
			draw_colored_polygon(PackedVector2Array([sh + Vector2(0, -9), sh + Vector2(7, -6), sh + Vector2(7, 0), sh + Vector2(0, 9), sh + Vector2(-7, 0), sh + Vector2(-7, -6)]), Color.WHITE)
		if caps.has(r3):
			draw_line(c + Vector2(-9, -9), c + Vector2(9, 9), Color("#ff3b3b"), 5.0, true)
			draw_line(c + Vector2(9, -9), c + Vector2(-9, 9), Color("#ff3b3b"), 5.0, true)

	# Cases d'arrivée possibles
	for t in marks.get("targets", []):
		var tp := pos_xy(int(t["owner"]), int(t["idx"]), int(t["pos"]))
		var ghost: bool = t.get("ghost", false)
		var hot: bool = str(t["key"]) == _hover_target
		draw_circle(tp, PAWN_R + 4.0, Color(D.GOLD, 0.55) if hot else Color(1, 1, 1, 0.12 if ghost else 0.2), true, -1.0, true)
		_ring(tp, PAWN_R + 4.0, D.GOLD_LIGHT if hot else Color(1, 1, 1, 0.8 if ghost else 1.0), 3.0, not hot)
		if str(t.get("label", "")) != "":
			_text_outline(font, tp, str(t["label"]), 22, Color.WHITE)

	# Bouffées (pions mangés)
	for p in _puffs:
		var a := float(p["t"]) / 0.35
		draw_arc(p["p"], PAWN_R + 26.0 * a, 0.0, TAU, 32, Color(1, 0.35, 0.35, 1.0 - a), 5.0, true)

	draw_set_transform_matrix(Transform2D.IDENTITY)


func _text_outline(font: Font, center: Vector2, text: String, fs: int, col: Color) -> void:
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var pos := Vector2(center.x - w * 0.5, center.y + fs * 0.35)
	draw_string_outline(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 6, Color(0.12, 0.06, 0.01, 0.8))
	draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
