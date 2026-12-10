## Plateau du Tock dessiné comme un vrai plateau en bois : piste en étoile (X) dont les pointes
## sont dans les coins, encoches en V au milieu des côtés, cases numérotées 1 à 18, maisons en
## diagonale depuis la pointe (le « pieu », case 16), départ coloré (case 18), enclos le long des bords.
## Le joueur local est en bas à gauche.
extends Control

const D = preload("res://scripts/tock_data.gd")
const CardView = preload("res://scripts/card_view.gd")

signal pawn_clicked(seat: int, idx: int)
signal target_clicked(key: String)
signal hover_changed(pawn_ref: String, target_key: String)
signal animation_done
## Effet sonore à jouer pendant l'animation d'un coup : "hop", "enter", "home", "capture" ou "swap".
signal sfx(sound_name: String)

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
var show_labels := true # étiquettes des joueurs (sans elles : rendu du plateau seul, tests/board_render.tscn)
var marks: Dictionary = {}

var _disp: Array = []
var _lift: Array = []
var _order: Array = []
var _steps: Array = []
var _step_t := 0.0
var _step_started := false
var _final_pawns: Array = []
var _final_fresh: Array = []
var _fx: Array = [] # particules et ondes (pion sorti, mangé, rentré, échangé, confettis) : voir _spawn et _draw_fx
var _shake := 0.0 # secousse du plateau restante (s), quand un pion est mangé
var _shake_off := Vector2.ZERO # décalage du plateau pendant la secousse (unités du plateau)
var _freeze := 0.0 # arrêt sur image restant (s), au moment du choc
var _pops := {} # Vector2i(place, pion) -> temps écoulé : rebond du pion qui vient de sortir
var _spin: Array = [] # rotation des pions (pion mangé éjecté en tournoyant)
var _center_tween: Tween
var _dash := 0.0
var _t := 0.0
var _glow: Texture2D
var _hover_pawn := ""
var _hover_target := ""
var _wood: Texture2D
var _band_outer := PackedVector2Array()
var _band_inner := PackedVector2Array()
var _center_card # CardView (carte jouée en dernier, au centre du plateau)
var _banner: PanelContainer # bandeau « À toi de jouer ! » au milieu du plateau
var _banner_title: Label
var _banner_sub: Label
var _banner_tween: Tween


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = false
	for s in D.SEATS:
		pawns.append([D.BASE, D.BASE, D.BASE, D.BASE])
		fresh.append([false, false, false, false])
		_disp.append([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])
		_lift.append([1.0, 1.0, 1.0, 1.0])
		_spin.append([0.0, 0.0, 0.0, 0.0])
		for i in D.PAWNS:
			_order.append(Vector2i(s, i))
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_make_wood()
	_make_glow()
	_center_card = CardView.new()
	_center_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_center_card.compact = true
	_center_card.visible = false
	add_child(_center_card)
	_build_banner()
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


## Transformation du dessin : celle du plateau, décalée pendant une secousse (pion mangé).
func _draw_xf() -> Transform2D:
	var xf := _xf()
	return xf if _shake_off == Vector2.ZERO else xf.translated(_shake_off * xf.get_scale().x)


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
			_spin[s][i] = 0.0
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
	_center_card.badge_text = D.L.t("reste {0}", [seven_left]) if seven_left > 0 else ""
	_center_card.queue_redraw()
	_layout_center()


func _layout_center() -> void:
	var xf := _draw_xf() # (la carte suit le plateau quand il tremble)
	var sc := xf.get_scale().x
	var w := 92.0 * sc
	_center_card.size = Vector2(w, w * 1.4)
	_center_card.custom_minimum_size = Vector2.ZERO
	_center_card.position = xf * Vector2(500, 500) - _center_card.size * 0.5
	if _banner != null and _banner.visible:
		_banner.position = xf * Vector2(500, 500) - _banner.size * 0.5


# ------------------------------------------------------------------ bandeau
func _build_banner() -> void:
	_banner = PanelContainer.new()
	_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner.visible = false
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.14, 0.1, 0.95)
	sb.set_corner_radius_all(18)
	sb.set_border_width_all(3)
	sb.border_color = D.GOLD
	sb.shadow_color = Color(0, 0, 0, 0.45)
	sb.shadow_size = 16
	sb.shadow_offset = Vector2(0, 4)
	sb.anti_aliasing = true
	sb.content_margin_left = 34
	sb.content_margin_right = 34
	sb.content_margin_top = 12
	sb.content_margin_bottom = 14
	_banner.add_theme_stylebox_override("panel", sb)
	var v := VBoxContainer.new()
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_theme_constant_override("separation", 2)
	_banner.add_child(v)
	_banner_title = Label.new()
	_banner_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_title.add_theme_font_size_override("font_size", 32)
	_banner_title.add_theme_color_override("font_color", D.GOLD_LIGHT)
	v.add_child(_banner_title)
	_banner_sub = Label.new()
	_banner_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_sub.add_theme_font_size_override("font_size", 17)
	_banner_sub.add_theme_color_override("font_color", D.TEXT)
	v.add_child(_banner_sub)
	add_child(_banner)


## Affiche un court bandeau au milieu du plateau (« À toi de jouer ! », carte reçue…).
func show_banner(title: String, sub := "") -> void:
	_banner_title.text = title
	_banner_sub.text = sub
	_banner_sub.visible = sub != ""
	_banner.visible = true
	_banner.reset_size()
	var sz := _banner.get_combined_minimum_size()
	_banner.size = sz
	_banner.pivot_offset = sz * 0.5
	_banner.position = _xf() * Vector2(500, 500) - sz * 0.5
	if _banner_tween != null:
		_banner_tween.kill()
	_banner.modulate.a = 0.0
	_banner.scale = Vector2(0.86, 0.86)
	_banner_tween = create_tween()
	_banner_tween.tween_property(_banner, "modulate:a", 1.0, 0.16)
	_banner_tween.parallel().tween_property(_banner, "scale", Vector2.ONE, 0.24).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_banner_tween.tween_interval(1.4 if sub == "" else 2.2)
	_banner_tween.tween_property(_banner, "modulate:a", 0.0, 0.35)
	_banner_tween.tween_callback(_hide_banner)


func _hide_banner() -> void:
	_banner.visible = false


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
			# Pions mangés, rangés par case : chacun est éjecté quand le pion passe sur lui (le Roi ou le 7 mange
			# tout sur son passage), pas tous à la fin du déplacement.
			var eaten := {}
			while k + 1 < events.size() and str(events[k + 1].get("type", "")) == "capture":
				k += 1
				var c: Dictionary = events[k]
				var cs := int(c["pawn"][0])
				var ci := int(c["pawn"][1])
				var q := int(c.get("from", D.BASE))
				if not eaten.has(q):
					eaten[q] = []
				eaten[q].append({"s": cs, "i": ci, "to": base_xy(cs, ci)})
			if int(ev["from"]) == D.BASE:
				# Pion sorti : il bondit de l'enclos et retombe lourdement sur sa case départ.
				_steps.append({"tracks": [{"s": s, "i": i, "to": pos_xy(s, i, int(path[-1]))}], "dur": 0.42, "lift": 0.45,
					"end_sfx": "enter", "end_fx": "enter"})
			else:
				var prev := pos_xy(s, i, int(ev["from"]))
				for p in path:
					var to := pos_xy(s, i, int(p))
					var dur := HOP_TIME * clampf(prev.distance_to(to) / 50.0, 1.0, 2.0)
					_steps.append({"tracks": [{"s": s, "i": i, "to": to}], "dur": dur, "lift": 0.28, "sfx": "hop"})
					prev = to
					if eaten.has(int(p)):
						_steps.append({"tracks": eaten[int(p)], "dur": 0.56, "lift": 0.35, "impact": true, "sfx": "capture"})
						eaten.erase(int(p))
				# Pion rentré : un petit carillon quand il se pose dans sa maison.
				if not path.is_empty() and D.is_home(int(path[-1])):
					_steps[-1]["end_sfx"] = "home"
					_steps[-1]["end_fx"] = "home"
					# Les quatre pions de ce joueur sont rentrés : grande gerbe.
					_steps[-1]["full"] = s < final_pawns.size() and (final_pawns[s] as Array).all(func(q): return D.is_home(int(q)))
			# Le reste : pion mangé à la sortie (sur la case départ), ou hors du chemin.
			var tracks := []
			for q in eaten:
				tracks.append_array(eaten[q])
			if not tracks.is_empty():
				_steps.append({"tracks": tracks, "dur": 0.56, "lift": 0.35, "impact": true, "sfx": "capture"})
		elif t == "capture":
			var cs2 := int(ev["pawn"][0])
			var ci2 := int(ev["pawn"][1])
			_steps.append({"tracks": [{"s": cs2, "i": ci2, "to": base_xy(cs2, ci2)}], "dur": 0.56, "lift": 0.35, "impact": true})
		elif t == "swap":
			var a: Array = ev["a"]
			var b: Array = ev["b"]
			_steps.append({"tracks": [
				{"s": int(a[0]), "i": int(a[1]), "to": pos_xy(int(a[0]), int(a[1]), int(ev["bFrom"]))},
				{"s": int(b[0]), "i": int(b[1]), "to": pos_xy(int(b[0]), int(b[1]), int(ev["aFrom"]))},
			], "dur": 0.54, "lift": 0.15, "sfx": "swap", "trail": true})
		k += 1
	if _steps.is_empty():
		set_pawns(final_pawns, final_fresh)
		return false
	_step_started = false
	return true


## Abandonne l'animation en cours (le plateau passe directement à l'état final).
func finish_animation() -> void:
	if _steps.is_empty():
		return
	_steps.clear()
	_fx.clear()
	_pops.clear()
	_shake = 0.0
	_shake_off = Vector2.ZERO
	_layout_center()
	_freeze = 0.0
	_step_started = false
	set_pawns(_final_pawns, _final_fresh)
	animation_done.emit()


func _raise(s: int, i: int) -> void:
	var v := Vector2i(s, i)
	_order.erase(v)
	_order.append(v)


func _process(delta: float) -> void:
	var redraw := false
	if _freeze > 0.0:
		# Arrêt sur image au moment du choc : le coup « porte ».
		_freeze -= delta
		redraw = true
	elif not _steps.is_empty():
		var st: Dictionary = _steps[0]
		if not _step_started:
			_step_started = true
			_step_t = 0.0
			var from := []
			for tr in st["tracks"]:
				from.append(_disp[tr["s"]][tr["i"]])
				_raise(tr["s"], tr["i"])
			st["from"] = from
			if st.has("sfx"):
				sfx.emit(str(st["sfx"]))
			if st.get("impact", false):
				_impact(st)
		_step_t += delta
		var u := clampf(_step_t / float(st["dur"]), 0.0, 1.0)
		var e := u * u * 2.0 if u < 0.5 else 1.0 - pow(-2.0 * u + 2.0, 2.0) / 2.0
		var n := 0
		var impact: bool = st.get("impact", false)
		for tr in st["tracks"]:
			var f: Vector2 = st["from"][n]
			var at := f.lerp(tr["to"], e)
			if impact:
				# Pion mangé : éjecté en cloche vers son enclos, en tournoyant.
				at.y -= sin(PI * u) * clampf(f.distance_to(tr["to"]) * 0.35, 40.0, 140.0)
				_spin[tr["s"]][tr["i"]] = e * TAU * 2.0
			_disp[tr["s"]][tr["i"]] = at
			_lift[tr["s"]][tr["i"]] = 1.0 + sin(PI * u) * float(st["lift"])
			if st.get("trail", false):
				_spawn("dot", at, Vector2.ZERO, D.SEAT_LIGHT[tr["s"]], 0.3, 7.0)
			n += 1
		if u >= 1.0:
			for tr in st["tracks"]:
				_lift[tr["s"]][tr["i"]] = 1.0
				_spin[tr["s"]][tr["i"]] = 0.0
			if st.has("end_sfx"):
				sfx.emit(str(st["end_sfx"]))
			if st.has("end_fx"):
				var last: Dictionary = st["tracks"][-1]
				_landing(str(st["end_fx"]), int(last["s"]), int(last["i"]), last["to"], st.get("full", false))
			_steps.pop_front()
			_step_started = false
			if _steps.is_empty():
				set_pawns(_final_pawns, _final_fresh)
				animation_done.emit()
		redraw = true
	if _shake > 0.0:
		# Le plateau tremble de moins en moins.
		_shake = maxf(0.0, _shake - delta)
		_shake_off = Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * SHAKE_PX * (_shake / SHAKE_TIME)
		_layout_center()
		redraw = true
	if not _pops.is_empty():
		for k in _pops.keys():
			_pops[k] = float(_pops[k]) + delta
			if float(_pops[k]) > POP_TIME:
				_pops.erase(k)
		redraw = true
	if not _fx.is_empty():
		for p in _fx:
			p["a"] = float(p["a"]) + delta
			var v: Vector2 = p["v"]
			v.y += float(p["g"]) * delta
			v *= maxf(0.0, 1.0 - float(p["drag"]) * delta)
			p["v"] = v
			p["p"] = (p["p"] as Vector2) + v * delta
			p["rot"] = float(p["rot"]) + float(p["spin"]) * delta
		_fx = _fx.filter(func(p): return float(p["a"]) < float(p["l"]))
		redraw = true
	if not (marks.get("movable", {}) as Dictionary).is_empty() or not (marks.get("hint", {}) as Dictionary).is_empty() 			or not (marks.get("targets", []) as Array).is_empty() or not (marks.get("swap_targets", {}) as Dictionary).is_empty():
		_dash = fmod(_dash + delta * 1.6, TAU)
		_t = fmod(_t + delta, 1000.0)
		redraw = true
	if redraw:
		queue_redraw()


# ------------------------------------------------------------------ effets
const POP_TIME := 0.3 # rebond d'un pion qui vient de sortir (s)
const SHAKE_TIME := 0.3 # secousse quand un pion est mangé (s)
const SHAKE_PX := 7.0 # amplitude de la secousse (unités du plateau, 1000 de côté)


## Ajoute une particule (coordonnées du plateau). kind : "dot" (point qui s'éteint), "spark" (trait),
## "ring" (onde : rayon r → r1), "confetti" (petit rectangle qui tournoie).
func _spawn(kind: String, p: Vector2, v: Vector2, col: Color, life: float, r: float, extra := {}) -> void:
	var fx := {"k": kind, "p": p, "v": v, "c": col, "l": life, "r": r, "a": 0.0, "g": 0.0, "drag": 0.0, "rot": 0.0, "spin": 0.0, "r1": r, "w": 4.0}
	fx.merge(extra, true)
	_fx.append(fx)


## Gerbe de n particules autour de p, vitesses entre v0 et v1, vers le haut si up.
func _burst(kind: String, p: Vector2, n: int, cols: Array, v0: float, v1: float, life: float, r: float, extra := {}, up := false) -> void:
	for k in n:
		var ang := randf_range(-PI * 0.95, -PI * 0.05) if up else randf() * TAU
		var v := Vector2.from_angle(ang) * randf_range(v0, v1)
		_spawn(kind, p + Vector2.from_angle(ang) * PAWN_R * 0.6, v, cols[k % cols.size()], life * randf_range(0.75, 1.15), r * randf_range(0.7, 1.2), extra)


## Pion mangé : choc (arrêt sur image, secousse), éclats aux couleurs du pion mangé.
func _impact(st: Dictionary) -> void:
	_freeze = 0.07
	_shake = SHAKE_TIME
	var n := 0
	for tr in st["tracks"]:
		var at: Vector2 = st["from"][n]
		var s := int(tr["s"])
		_spawn("ring", at, Vector2.ZERO, Color(1, 0.35, 0.3), 0.42, PAWN_R, {"r1": PAWN_R + 52.0, "w": 7.0})
		_spawn("ring", at, Vector2.ZERO, Color(1, 1, 1, 0.9), 0.25, PAWN_R, {"r1": PAWN_R + 30.0, "w": 4.0})
		_burst("dot", at, 14, [D.SEAT_MAIN[s], D.SEAT_DARK[s], D.SEAT_LIGHT[s]], 220.0, 480.0, 0.55, 6.0, {"g": 900.0, "drag": 2.0})
		_burst("spark", at, 8, [Color(1, 0.95, 0.8)], 300.0, 560.0, 0.3, 3.0, {"drag": 4.0})
		n += 1


## Effet à l'arrivée d'un pion : "enter" (sorti de l'enclos), "home" (rentré à la maison).
func _landing(kind: String, s: int, i: int, at: Vector2, full: bool) -> void:
	if kind == "enter":
		_pops[Vector2i(s, i)] = 0.0
		_spawn("ring", at, Vector2.ZERO, D.SEAT_MAIN[s], 0.45, PAWN_R, {"r1": PAWN_R + 42.0, "w": 6.0})
		_burst("dot", at, 14, [D.SEAT_LIGHT[s], Color("#c99a5b"), Color("#e8c890")], 110.0, 260.0, 0.55, 7.0, {"drag": 5.0})
	elif kind == "home":
		var gold := [D.GOLD_LIGHT, D.GOLD, Color(1, 1, 1), D.SEAT_LIGHT[s]]
		_spawn("ring", at, Vector2.ZERO, D.GOLD_LIGHT, 0.5, PAWN_R, {"r1": PAWN_R + 36.0, "w": 5.0})
		_burst("spark", at, 12, gold, 140.0, 300.0, 0.6, 3.0, {"drag": 3.0, "g": 200.0}, true)
		if full:
			_spawn("ring", at, Vector2.ZERO, D.GOLD, 0.8, PAWN_R, {"r1": PAWN_R + 120.0, "w": 8.0})
			_burst("spark", at, 30, gold, 200.0, 520.0, 0.9, 3.5, {"drag": 2.5, "g": 300.0})
			_burst("dot", at, 16, gold, 120.0, 360.0, 0.9, 5.0, {"drag": 2.5, "g": 400.0})


## Victoire : pluie de confettis aux couleurs données (celles de l'équipe gagnante) et gerbe dorée au centre.
func celebrate(colors: Array) -> void:
	var cols := colors.duplicate()
	cols.append(D.GOLD_LIGHT)
	cols.append(Color(1, 1, 1))
	for k in 150:
		var p := Vector2(randf_range(-20.0, 1020.0), randf_range(-150.0, -10.0))
		_spawn("confetti", p, Vector2(randf_range(-70.0, 70.0), randf_range(120.0, 300.0)), cols[k % cols.size()], randf_range(2.8, 3.8),
			randf_range(6.0, 10.0), {"g": 160.0, "drag": 0.6, "rot": randf() * TAU, "spin": randf_range(-9.0, 9.0)})
	var mid := Vector2(500, 500)
	_spawn("ring", mid, Vector2.ZERO, D.GOLD_LIGHT, 0.9, 30.0, {"r1": 260.0, "w": 10.0})
	_burst("spark", mid, 40, [D.GOLD_LIGHT, D.GOLD, Color(1, 1, 1)], 250.0, 650.0, 1.0, 4.0, {"drag": 2.0, "g": 250.0})
	queue_redraw()


## Carte jouée : elle se pose au centre du plateau avec un petit rebond.
func pop_center() -> void:
	if not _center_card.visible:
		return
	if _center_tween != null:
		_center_tween.kill()
	_center_card.pivot_offset = _center_card.size * 0.5
	_center_card.scale = Vector2(1.45, 1.45)
	_center_card.modulate.a = 0.0
	_center_tween = create_tween()
	_center_tween.tween_property(_center_card, "modulate:a", 1.0, 0.1)
	_center_tween.parallel().tween_property(_center_card, "scale", Vector2.ONE, 0.26).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_center_tween.tween_callback(_center_card.queue_redraw) # image de nouveau calée sur les pixels
	_spawn("ring", Vector2(500, 500), Vector2.ZERO, Color(1, 1, 1, 0.6), 0.35, 60.0, {"r1": 110.0, "w": 4.0})


func _draw_fx() -> void:
	for p in _fx:
		var a := float(p["a"]) / float(p["l"])
		var col: Color = p["c"]
		var at: Vector2 = p["p"]
		match str(p["k"]):
			"ring":
				var e := 1.0 - pow(1.0 - a, 3.0)
				draw_arc(at, lerpf(float(p["r"]), float(p["r1"]), e), 0.0, TAU, 40, Color(col, col.a * (1.0 - a)), float(p["w"]) * (1.0 - a * 0.6), true)
			"dot":
				draw_circle(at, maxf(0.5, float(p["r"]) * (1.0 - a * 0.7)), Color(col, col.a * (1.0 - a)), true, -1.0, true)
			"spark":
				var v: Vector2 = p["v"]
				draw_line(at, at - v * 0.045, Color(col, col.a * (1.0 - a)), float(p["r"]) * (1.0 - a * 0.5), true)
			"confetti":
				var w := float(p["r"])
				var h := w * 0.55 * absf(cos(float(p["rot"]) * 0.7)) + 1.0 # il tourne aussi sur lui-même
				var x := Vector2.from_angle(float(p["rot"]))
				var y := Vector2(-x.y, x.x)
				var fade := clampf((1.0 - a) * 5.0, 0.0, 1.0)
				draw_colored_polygon(PackedVector2Array([at - x * w - y * h, at + x * w - y * h, at + x * w + y * h, at - x * w + y * h]), Color(col, fade))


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
	# De la dernière à la première : comme au dessin, la cible ajoutée en dernier est au-dessus
	# (la case d'arrivée du pion choisi passe devant la case départ, si elles se confondent).
	var list: Array = marks.get("targets", [])
	for n in range(list.size() - 1, -1, -1):
		var t: Dictionary = list[n]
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
## Texture de bois veiné générée une fois (veines horizontales ondulées). Assez grande (1024 px, environ 0,2 s)
## pour rester nette en plein écran : en 256 px, elle était agrandie près de 5 fois et paraissait floue. Les
## mipmaps la gardent propre quand la fenêtre est petite.
func _make_wood() -> void:
	var px := 1024
	var k := 256.0 / px # même dessin qu'avant, à une résolution 4 fois plus fine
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
			var n := noise.get_noise_2d(x * k * 0.35, y * k * 2.2)
			var stripe := pow(0.5 + 0.5 * sin(y * k * 0.36 + n * 9.0), 6.0)
			var c := light.lerp(mid, 0.5 + 0.5 * noise.get_noise_2d(x * k * 1.5 + 500.0, y * k * 0.6))
			img.set_pixel(x, y, c.lerp(dark, stripe * 0.42))
	img.generate_mipmaps()
	_wood = ImageTexture.create_from_image(img)


## Halo lumineux (dégradé radial doré) dessiné sous les pions jouables.
func _make_glow() -> void:
	var g := Gradient.new()
	g.set_color(0, Color(1.0, 0.96, 0.7, 1.0))
	g.set_color(1, Color(1.0, 0.75, 0.15, 0.0))
	g.add_point(0.42, Color(1.0, 0.88, 0.4, 0.85))
	var tex := GradientTexture2D.new()
	tex.gradient = g
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	tex.width = 128
	tex.height = 128
	_glow = tex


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
	# Bords adoucis sur environ un pixel d'écran, et coins bien ronds même en grand : dessiné à l'échelle du
	# plateau, l'adoucissement par défaut (une unité du plateau) ne fait qu'un demi-pixel en fenêtre (escalier).
	sb.anti_aliasing_size = clampf(1.0 / maxf(_xf().get_scale().x, 0.01), 0.5, 4.0)
	sb.corner_detail = 24
	if bw > 0:
		sb.set_border_width_all(bw)
		sb.border_color = border
	return sb


## Texte du plateau (centré sur un point du plateau). Il est dessiné à sa vraie taille à l'écran, calé sur
## les pixels : dessiné dans l'échelle du plateau, il serait rendu à une taille puis rétréci, donc flou.
func _text(font: Font, center: Vector2, text: String, fs: int, col: Color, outline := false) -> void:
	var xf := _draw_xf()
	var k := xf.x.x
	var sfs := maxi(1, roundi(fs * k))
	var c := xf * center
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, sfs).x
	var pos := Vector2(roundf(c.x - w * 0.5), roundf(c.y + sfs * 0.35))
	draw_set_transform_matrix(Transform2D.IDENTITY)
	if outline:
		draw_string_outline(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, sfs, maxi(1, roundi(6.0 * k)), Color(0.12, 0.06, 0.01, 0.8))
	draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, sfs, col)
	draw_set_transform_matrix(xf)


func _ring(c: Vector2, r: float, col: Color, width: float, dashed: bool) -> void:
	if not dashed:
		draw_arc(c, r, 0.0, TAU, 40, col, width, true)
		return
	for k in 10:
		var a0 := _dash + k * TAU / 10.0
		draw_arc(c, r, a0, a0 + TAU / 10.0 * 0.55, 6, col, width, true)


func _draw() -> void:
	var font := get_theme_default_font()
	draw_set_transform_matrix(_draw_xf())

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
	_text(font, Vector2(108, 500), "TOCK!", 46, INK)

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
		_poly(PackedVector2Array([tip + dir * 38.0, tip + dir * 24.0 + perp * 7.0, tip + dir * 24.0 - perp * 7.0]), INK)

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
		if num == 18 and D.colorblind:
			_draw_symbol(p, int(posmod(i + 10, D.TRACK) / 18.0), 7.0, 1.0, false)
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
		_poly(PackedVector2Array([ap + ad * 12.0, ap - ad * 9.0 + pp * 11.0, ap - ad * 9.0 - pp * 11.0]), INK)

	# Étiquettes des joueurs
	for s in (D.SEATS if show_labels else 0):
		var lp := _rot(LABEL_PT, _quarter(s))
		var nm: String = str(names[s]) if str(names[s]) != "" else D.L.t(D.SEAT_NAMES[s])
		if nm.length() > 11:
			nm = nm.substr(0, 10) + "…"
		var active2 := turn == s
		var tw := font.get_string_size(nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 27).x
		var sym := 28.0 if D.colorblind else 0.0 # mode daltonien : le symbole de la couleur avant le nom
		var bw := maxf(90.0, tw + 34.0 + sym)
		draw_style_box(_sb(Color(0.14, 0.07, 0.016, 0.66), 21, D.GOLD_LIGHT if active2 else D.SEAT_MAIN[s], 5 if active2 else 3), Rect2(lp.x - bw * 0.5, lp.y - 21, bw, 42))
		if D.colorblind:
			_draw_symbol(Vector2(lp.x - tw * 0.5 - 2.0, lp.y), s, 9.0, 1.0, true)
		_text(font, lp + Vector2(sym * 0.5, 0), nm, 27, D.GOLD_LIGHT if active2 else Color.WHITE)
		if str(subs[s]) != "":
			# Du côté du centre du plateau : pour les deux joueurs du bas, en dessous, elle tombait sur leur maison et les
			# pions rentrés la cachaient.
			_text_outline(font, lp + Vector2(0, 38 if lp.y < 500.0 else -38), str(subs[s]), 20, Color("#fff3d6"))

	# Trajets du pion choisi ou survolé : un trait relie le pion à chaque case d'arrivée en suivant les cases
	# traversées (par exemple un 7 qui passe à côté d'une maison pleine et repart sur la piste). Sur chaque case
	# traversée, un petit chiffre donne le nombre de pas (dessiné plus bas, par-dessus les pions) ; les cases
	# d'arrivée ont le leur dans leur cercle. Le trajet de la case d'arrivée survolée ressort en doré.
	var all_paths: Array = marks.get("paths", [])
	var routes := all_paths.filter(func(pm): return pm.get("hot", false))
	routes.append_array(all_paths.filter(func(pm): return not pm.get("hot", false)))
	var arrivals := {}
	for pm in routes:
		var ps0: Array = pm["path"]
		if not ps0.is_empty():
			arrivals[int(ps0[-1])] = true
	var seen := {}
	var passing := []
	for pm in routes:
		var o := int(pm["owner"])
		var ix := int(pm["idx"])
		var ps: Array = pm["path"]
		var hot: bool = pm.get("hot", false)
		var prev_key := "pion"
		var prev: Vector2 = _disp[o][ix]
		for n in ps.size():
			var q := pos_xy(o, ix, int(ps[n]))
			var seg := "%s>%d" % [prev_key, int(ps[n])]
			if not seen.has(seg):
				seen[seg] = true
				if hot:
					draw_line(prev, q, Color(1, 0.84, 0.36, 0.95), 6.0, true)
				else:
					draw_line(prev, q, Color(1, 0.95, 0.72, 0.55), 4.0, true)
			if n < ps.size() - 1 and not seen.has(int(ps[n])):
				seen[int(ps[n])] = true
				if not arrivals.has(int(ps[n])):
					passing.append([q, n + 1])
			prev_key = str(int(ps[n]))
			prev = q

	# Pions
	var movable: Dictionary = marks.get("movable", {})
	var hints: Dictionary = marks.get("hint", {})
	var swap_t: Dictionary = marks.get("swap_targets", {})
	var caps: Dictionary = marks.get("captures", {})
	var selected: String = str(marks.get("selected", ""))
	var calm := _steps.is_empty()
	# Pions jouables : halo doré qui pulse et petit rebond, pour les repérer d'un coup d'œil ;
	# les autres pions s'estompent un peu tant qu'une carte est choisie.
	var dim_others := calm and not movable.is_empty()
	var bobs := {}
	for v in _order:
		var r0 := "%d.%d" % [v.x, v.y]
		# Un pion qui va être mangé (même un des siens, encore jouable) perd son halo : seul le rouge compte.
		var mov0 := movable.has(r0) and calm and not caps.has(r0)
		var strong := mov0 or selected == r0
		if not strong and not (hints.has(r0) and calm):
			continue
		var bob0 := 0.0
		if mov0 and selected != r0:
			bob0 = 0.5 + 0.5 * sin(_t * 6.0 + float(v.x * 4 + v.y) * 0.9)
		bobs[r0] = bob0
		var gr := PAWN_R + (26.0 + 6.0 * bob0 if strong else 17.0)
		var c0: Vector2 = _disp[v.x][v.y]
		draw_texture_rect(_glow, Rect2(c0 - Vector2(gr, gr), Vector2(gr, gr) * 2.0), false, Color(1, 1, 1, 1.0 if strong else 0.7))
	for v in _order:
		var s3: int = v.x
		var i3: int = v.y
		var base_c: Vector2 = _disp[s3][i3]
		var k3: float = _lift[s3][i3]
		var r3 := "%d.%d" % [s3, i3]
		var mov := movable.has(r3) and calm and not caps.has(r3)
		var bob: float = bobs.get(r3, 0.0)
		var keep := mov or selected == r3 or caps.has(r3) or swap_t.has(r3) or hints.has(r3)
		var f := 0.5 if dim_others and not keep else 1.0
		draw_circle(base_c + Vector2(3, 6) * k3, 14.0 * k3, Color(0.16, 0.08, 0.02, 0.38 * f), true, -1.0, true)
		var c := base_c - Vector2(0, 5.0 * bob)
		if selected == r3:
			_ring(c, PAWN_R + 8.0, D.GOLD, 5.0, false)
		elif caps.has(r3):
			# Liseré clair entre le pion et le rouge : le contour reste visible sur un pion rouge.
			_ring(c, PAWN_R + 8.0, Color(1, 0.96, 0.86), 9.0, false)
			_ring(c, PAWN_R + 9.0, Color("#ff3030"), 5.0, false)
		elif swap_t.has(r3):
			_ring(c, PAWN_R + 8.0, Color("#7fe3ff"), 4.0, true)
		elif mov:
			_ring(c, PAWN_R + 7.0, Color("#fff4b0"), 4.5, true)
		var rad := PAWN_R * k3 * (1.0 + 0.07 * bob)
		var pop_t: float = _pops.get(Vector2i(s3, i3), -1.0)
		if pop_t >= 0.0:
			# Pion qui vient de sortir : il s'écrase puis rebondit en se posant.
			var w := pop_t / POP_TIME
			rad *= 1.0 + 0.28 * sin(PI * minf(w * 1.6, 1.0)) * (1.0 - w)
		var spin: float = _spin[s3][i3]
		draw_circle(c, rad, Color(D.SEAT_DARK[s3], f), true, -1.0, true)
		draw_circle(c, rad - 2.5, Color(D.SEAT_MAIN[s3], f), true, -1.0, true)
		draw_circle(c + Vector2(-3, -3).rotated(spin) * k3, rad * 0.55, Color(D.SEAT_LIGHT[s3], 0.55 * f), true, -1.0, true)
		draw_arc(c, rad - 6.0, 0.0, TAU, 24, Color(1, 1, 1, 0.25 * f), 2.0, true)
		draw_circle(c + Vector2(-5, -6).rotated(spin) * k3, 4.0 * k3, Color(1, 1, 1, 0.7 * f), true, -1.0, true)
		if D.colorblind:
			_draw_symbol(c, s3, 9.5 * k3, f, true, spin)
		if bool(fresh[s3][i3]) and _steps.is_empty():
			_draw_shield(c + Vector2(15, -15), s3, f)
		if caps.has(r3):
			draw_line(c + Vector2(-9, -9), c + Vector2(9, 9), Color("#ff3b3b"), 5.0, true)
			draw_line(c + Vector2(9, -9), c + Vector2(-9, 9), Color("#ff3b3b"), 5.0, true)

	# Nombre de pas sur les cases traversées (pas cliquables : on ne peut pas s'y arrêter)
	for ps2 in passing:
		var pq: Vector2 = ps2[0]
		draw_circle(pq, 12.0, Color(0.18, 0.11, 0.04, 0.82), true, -1.0, true)
		draw_arc(pq, 12.0, 0.0, TAU, 24, Color(1, 0.95, 0.72, 0.7), 1.5, true)
		_text(font, pq, str(ps2[1]), 17, Color(1, 0.95, 0.78))

	# Cases d'arrivée possibles
	for t in marks.get("targets", []):
		var tp := pos_xy(int(t["owner"]), int(t["idx"]), int(t["pos"]))
		var ghost: bool = t.get("ghost", false)
		var hot: bool = str(t["key"]) == _hover_target
		draw_circle(tp, PAWN_R + 4.0, Color(D.GOLD, 0.55) if hot else Color(1, 1, 1, 0.12 if ghost else 0.2), true, -1.0, true)
		_ring(tp, PAWN_R + 4.0, D.GOLD_LIGHT if hot else Color(1, 1, 1, 0.8 if ghost else 1.0), 3.0, not hot)
		if str(t.get("label", "")) != "":
			_text_outline(font, tp, str(t["label"]), 22, Color.WHITE)

	# Effets : ondes, éclats, étincelles, confettis
	_draw_fx()

	draw_set_transform_matrix(Transform2D.IDENTITY)


## Contour d'un écu (bord du haut légèrement bombé, côtés arrondis jusqu'à la pointe).
static func _shield_points(c: Vector2, w: float, h: float) -> PackedVector2Array:
	var hw := w * 0.5
	var top := c.y - h * 0.5
	var side := c.y + h * 0.02
	var tip := Vector2(c.x, c.y + h * 0.5)
	var pts := PackedVector2Array()
	pts.append(Vector2(c.x - hw, top + h * 0.06))
	pts.append(Vector2(c.x - hw * 0.5, top + h * 0.02))
	pts.append(Vector2(c.x, top - h * 0.03))
	pts.append(Vector2(c.x + hw * 0.5, top + h * 0.02))
	pts.append(Vector2(c.x + hw, top + h * 0.06))
	pts.append(Vector2(c.x + hw, side))
	for k in range(1, 8):
		var t := k / 8.0
		pts.append(_qbez(Vector2(c.x + hw, side), Vector2(c.x + hw, tip.y - h * 0.12), tip, t))
	pts.append(tip)
	for k in range(1, 8):
		var t := k / 8.0
		pts.append(_qbez(tip, Vector2(c.x - hw, tip.y - h * 0.12), Vector2(c.x - hw, side), t))
	pts.append(Vector2(c.x - hw, side))
	return pts


static func _qbez(a: Vector2, b: Vector2, e: Vector2, t: float) -> Vector2:
	return a.lerp(b, t).lerp(b.lerp(e, t), t)


## Mode daltonien : symbole de la couleur `s` (Rouge ▲, Bleu ■, Jaune ●, Vert ◆), centré en `c`, de rayon `r`.
## `boxed` : blanc cerné de foncé (sur un pion ou une étiquette) ; sinon de la couleur claire du joueur (au fond d'une case).
func _draw_symbol(c: Vector2, s: int, r: float, f: float, boxed: bool, rot := 0.0) -> void:
	var pts := PackedVector2Array()
	match s:
		0:
			for k in 3:
				pts.append(c + Vector2(0, -r * 1.12).rotated(TAU * k / 3.0) + Vector2(0, r * 0.12))
		1:
			for k in 4:
				pts.append(c + Vector2(r * 0.86, r * 0.86).rotated(TAU * k / 4.0))
		2:
			for k in 20:
				pts.append(c + Vector2(r * 0.9, 0).rotated(TAU * k / 20.0))
		_:
			for k in 4:
				pts.append(c + Vector2(0, -r * 1.15).rotated(TAU * k / 4.0))
	if rot != 0.0:
		for k in pts.size():
			pts[k] = c + (pts[k] - c).rotated(rot)
	if boxed:
		var out := PackedVector2Array(pts)
		out.append(pts[0])
		draw_polyline(out, Color(0.1, 0.05, 0.0, 0.85 * f), 4.0, true)
		_poly(pts, Color(1, 1, 1, 0.95 * f))
	else:
		_poly(pts, Color(D.SEAT_LIGHT[s], 0.9 * f))


## Pion protégé (il vient de sortir) : petit écu blanc bordé, au cœur de la couleur du joueur.
func _draw_shield(c: Vector2, seat: int, f: float) -> void:
	_poly(_shield_points(c + Vector2(1.5, 2.5), 22.0, 26.0), Color(0, 0, 0, 0.3 * f))
	_poly(_shield_points(c, 22.0, 26.0), Color(0.16, 0.1, 0.04, f))
	_poly(_shield_points(c, 17.0, 21.0), Color(1, 0.98, 0.93, f))
	_poly(_shield_points(c + Vector2(0, 0.5), 10.0, 13.0), Color(D.SEAT_MAIN[seat], f))


func _text_outline(font: Font, center: Vector2, text: String, fs: int, col: Color) -> void:
	_text(font, center, text, fs, col, true)

## Polygone plein au contour lissé (draw_colored_polygon seul laisse des bords en escalier).
func _poly(pts: PackedVector2Array, col: Color) -> void:
	draw_colored_polygon(pts, col)
	var loop := pts.duplicate()
	loop.append(pts[0])
	draw_polyline(loop, col, 1.0, true)
