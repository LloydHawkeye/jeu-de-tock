## Carte à jouer : dessinée par le jeu (pouvoir écrit dessus) ou image personnalisée.
extends Control

const D = preload("res://scripts/tock_data.gd")

signal pressed(card_id: String)
signal hovered(card_id: String, on: bool)

var card_id := ""
var texture: Texture2D = null
var playable := false
var pickable := false
var dimmed := false
var selected := false
var given := false
var received := false
var drawn := false # piochée avec un joker
var compact := false
var outline_color := Color(0, 0, 0, 0)
var badge_text := ""
## Décalage vers le bas, en hauteurs de carte (carte qui arrive dans la main à la donne).
var slide := 0.0:
	set(v):
		slide = v
		queue_redraw()
var _hover := false
var _shown: Texture2D # image réduite affichée (voir _draw_image)

const BASE_SIZE := Vector2(96, 134) # taille d'une carte de la main à ×1

## Images de cartes réduites à leur taille exacte à l'écran (voir _draw_image), partagées par toutes les
## cartes : image d'origine par texture, et images réduites par texture et par taille.
static var _sources := {}
static var _fitted := {}


func _init() -> void:
	# Les images sont déjà à la bonne taille (_draw_image) : pas de mipmaps, qui rendraient flou.
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	custom_minimum_size = BASE_SIZE
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_entered.connect(_on_enter)
	mouse_exited.connect(_on_exit)


func setup(id: String, tex: Texture2D = null) -> void:
	card_id = id
	texture = tex
	tooltip_text = "%s — %s" % [D.card_name(id), D.power_text(id)] if id != "" else ""
	queue_redraw()


func _on_enter() -> void:
	_hover = true
	hovered.emit(card_id, true)
	queue_redraw()


func _on_exit() -> void:
	_hover = false
	hovered.emit(card_id, false)
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		pressed.emit(card_id)
		accept_event()


func _box(bg: Color, radius: float) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(int(radius))
	sb.anti_aliasing = true
	return sb


func _draw() -> void:
	var w := size.x
	var h := size.y
	# Soulèvement (carte choisie, survolée, donnée), proportionnel à la taille de la carte.
	var u := h / BASE_SIZE.y
	var lift := 0.0
	if selected:
		lift = -16.0 * u
	elif _hover and (playable or pickable):
		lift = -7.0 * u
	elif given:
		lift = 8.0 * u
	lift += roundf(slide * h)
	var rect := Rect2(0, lift, w, h)
	var radius := w * 0.09
	if outline_color.a > 0.0:
		draw_style_box(_box(outline_color, radius + 5), rect.grow(5))
	if selected:
		draw_style_box(_box(Color(1, 1, 1), radius + 4), rect.grow(4))
	elif playable:
		draw_style_box(_box(D.GOLD, radius + 3), rect.grow(3))
	var body := _box(Color("#fbf5e8"), radius)
	body.shadow_color = Color(0, 0, 0, 0.35)
	body.shadow_size = 5
	body.shadow_offset = Vector2(0, 3)
	draw_style_box(body, rect)
	if card_id == "":
		return
	if texture != null:
		_draw_image(rect)
	else:
		_draw_face(rect)
	if dimmed or given:
		draw_style_box(_box(Color(0.04, 0.09, 0.07, 0.45), radius), rect)
	if (received or drawn) and not compact:
		# Pastille « reçue » (donnée par le partenaire) ou « piochée » (avec un joker).
		var font := get_theme_default_font()
		var fs := int(w * 0.11)
		var label := D.L.t("reçue") if received else D.L.t("piochée")
		var bw := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + fs * 1.0
		var br := Rect2(rect.position.x + w - bw - w * 0.04, rect.position.y + w * 0.04, bw, fs * 1.5)
		draw_style_box(_box(Color("#3b82f6") if received else Color("#7c4dce"), fs), br)
		draw_string(font, Vector2(br.position.x, br.position.y + fs * 1.1), label, HORIZONTAL_ALIGNMENT_CENTER, bw, fs, Color.WHITE)
	if badge_text != "":
		var font2 := get_theme_default_font()
		var fs2 := int(w * 0.16)
		var bw2 := w * 0.9
		var br2 := Rect2(rect.position.x + w * 0.05, rect.position.y - fs2 * 1.7, bw2, fs2 * 1.5)
		draw_style_box(_box(D.GOLD_LIGHT, fs2), br2)
		draw_string(font2, Vector2(br2.position.x, br2.position.y + fs2 * 1.12), badge_text, HORIZONTAL_ALIGNMENT_CENTER, bw2, fs2, Color("#3a2a00"))


## Image de la carte, nette à toutes les tailles. Réduite par la carte graphique, elle serait floue
## (mipmaps : plus ou moins selon la taille) ou crénelée (sans mipmaps). Elle est donc réduite une fois pour
## toutes à sa taille exacte en pixels d'écran (filtre Lanczos), puis posée pile sur les pixels.
func _draw_image(rect: Rect2) -> void:
	var xf := get_viewport().get_final_transform() * get_global_transform_with_canvas()
	var k := xf.get_scale()
	# Carte tournée, ou qui grandit ou rétrécit (carte posée au centre du plateau) : pas de calage sur les pixels.
	# Une image réduite pour chaque taille de l'animation remplirait le cache pour rien.
	if not is_zero_approx(xf.x.y) or not is_zero_approx(xf.y.x) or k.x <= 0.0 or k.y <= 0.0 or scale != Vector2.ONE:
		_shown = null
		draw_texture_rect(texture, rect, false)
		return
	var px := Vector2i((rect.size * k).round()).maxi(1)
	var pos := xf.affine_inverse() * (xf * rect.position).round()
	# La carte garde son image : si le cache est vidé, elle ne doit pas être libérée tant qu'elle est affichée
	# (la carte deviendrait blanche).
	_shown = _fitted_texture(px)
	draw_texture_rect(_shown, Rect2(pos, Vector2(px) / k), false)


func _fitted_texture(px: Vector2i) -> Texture2D:
	var id := texture.get_instance_id()
	var key := "%d:%d:%d" % [id, px.x, px.y]
	if _fitted.has(key):
		return _fitted[key]
	var src: Image = _sources.get(id)
	if src == null:
		src = texture.get_image()
		if src == null:
			return texture
		if src.is_compressed():
			src.decompress()
		src.clear_mipmaps()
		_sources[id] = src
	var img := Image.new()
	img.copy_from(src)
	img.resize(px.x, px.y, Image.INTERPOLATE_LANCZOS)
	if _fitted.size() > 200: # tailles devenues inutiles (fenêtre redimensionnée, autre réglage)
		_fitted.clear()
	var tex := ImageTexture.create_from_image(img)
	_fitted[key] = tex
	return tex


## Police pour le texte tourné (bandeau penché, coin retourné). Le calage des lettres sur les pixels et le
## lissage ClearType (réglages du projet, pour un texte droit bien net) mettent un texte incliné en escalier :
## cette copie de la police les désactive.
static var _turned: Font


static func _turned_font(font: Font) -> Font:
	if _turned == null:
		var base: Font = font
		if font is FontVariation and (font as FontVariation).base_font != null:
			base = (font as FontVariation).base_font
		if base is FontFile:
			var f := (base as FontFile).duplicate() as FontFile
			f.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
			f.hinting = TextServer.HINTING_NONE
			f.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_ONE_QUARTER
			_turned = f
		else:
			_turned = font
	return _turned


func _draw_face(rect: Rect2) -> void:
	var font := get_theme_default_font()
	var w := rect.size.x
	var h := rect.size.y
	var o := rect.position
	var r := D.rank_of(card_id)
	var s := D.suit_of(card_id)
	var joker := r == "JK"
	var red := s == "H" or s == "D" or s == "R" # R : joker rouge
	var ink := Color("#c3262f") if red else Color("#222222")
	var p: Dictionary = D.card_power(r)
	var king_eats := r == "K" and D.eater == "K" # règle classique : le Roi mange tout, bandeau comme le joker
	if r == D.eater: # la carte qui mange tout sur son passage (le 7, ou le Roi)
		draw_style_box(_box(Color("#ffe8cf"), w * 0.09), rect)
	elif joker:
		draw_style_box(_box(Color("#ebe0ff"), w * 0.09), rect)
	# Coins : rang + couleur (haut gauche, et retourné en bas à droite) ; une étoile pour le joker
	var corner: String = D.corner_of(r)
	var fc := int(w * 0.16)
	for k in 2:
		if k == 1:
			draw_set_transform(o + Vector2(w, h), PI, Vector2.ONE)
		var cp := Vector2(w * 0.05, h * 0.03) + (o if k == 0 else Vector2.ZERO)
		if joker:
			_draw_star(cp + Vector2(fc * 0.55, fc * 0.75), fc * 0.62, ink)
		else:
			_draw_corner(cp, corner, s, fc, ink, font if k == 0 else _turned_font(font))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	# Symbole central
	if p.get("icon", "") == "swap":
		_draw_swap(o + Vector2(w * 0.5, h * 0.3), w * 0.24, ink)
	else:
		var big: String = p.get("big", r)
		var fb := int(w * (0.3 if big.length() <= 2 else 0.26))
		draw_string(font, Vector2(o.x, o.y + h * 0.38), big, HORIZONTAL_ALIGNMENT_CENTER, w, fb, ink)
	# Pastille (sortie / échange) ou bandeau du 7
	var text_min := o.y + h * 0.42 # la description ne remonte pas plus haut (sous la pastille ou le bandeau)
	if p.has("pill"):
		var fp := int(w * 0.085)
		var pill: String = D.L.t(p["pill"])
		var pw := w * 0.58
		var pr := Rect2(o.x + (w - pw) * 0.5, o.y + h * 0.46, pw, fp * 1.6)
		draw_style_box(_box(Color("#1f7a4d"), fp), pr)
		draw_string(font, Vector2(pr.position.x, pr.position.y + fp * 1.18), pill, HORIZONTAL_ALIGNMENT_CENTER, pw, fp, Color.WHITE)
		text_min = pr.end.y + h * 0.015
	if p.has("ribbon"):
		var fr := int(w * 0.085)
		# Le texte du joker tient sur 3 lignes : son bandeau monte un peu pour ne pas le cacher.
		draw_set_transform(o + Vector2(w * 0.5, h * (0.47 if joker or king_eats else 0.52)), -0.14, Vector2.ONE)
		# Bandeau penché : un rectangle penché a des bords en escalier, un contour lissé les adoucit.
		var band := Color("#6b3fb5") if joker else Color("#b3261e")
		var pts := PackedVector2Array([Vector2(-w * 0.5, -fr * 0.85), Vector2(w * 0.5, -fr * 0.85), Vector2(w * 0.5, fr * 0.85), Vector2(-w * 0.5, fr * 0.85)])
		draw_colored_polygon(pts, band)
		pts.append(pts[0])
		draw_polyline(pts, band, 1.0, true)
		draw_string(_turned_font(font), Vector2(-w * 0.5, fr * 0.38), D.L.t(p["ribbon"]), HORIZONTAL_ALIGNMENT_CENTER, w, fr, Color.WHITE)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		# Bord bas du bandeau penché, au-dessus du texte (centré sur 66 % de la largeur).
		text_min = o.y + h * (0.47 if joker or king_eats else 0.52) + fr * 0.85 + w * 0.33 * sin(0.14) + h * 0.01
	# Description
	if not compact:
		var ft := int(w * 0.092)
		var text: String = D.L.t(p.get("text", ""))
		if p.has("small"):
			text += "\n" + D.L.t(str(p["small"]))
		var tw := w * 0.66
		var block := font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, tw, ft)
		# Texte trop long (Valet : 4 lignes) : il rétrécit plutôt que de passer sous la pastille.
		while o.y + h * 0.83 - block.y < text_min and ft > int(w * 0.06):
			ft -= 1
			block = font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, tw, ft)
		var top := maxf(o.y + h * 0.83 - block.y, text_min)
		draw_multiline_string(font, Vector2(o.x + (w - tw) * 0.5, top + font.get_ascent(ft)), text, HORIZONTAL_ALIGNMENT_CENTER, tw, ft, -1, Color("#2b2b2b"))


func _draw_corner(pos: Vector2, corner: String, suit: String, fs: int, ink: Color, font: Font) -> void:
	draw_string(font, pos + Vector2(0, fs), corner, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, ink)
	var tw := font.get_string_size(corner, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	_draw_suit(pos + Vector2(tw * 0.5, fs * 1.55), fs * 0.38, suit, ink)


## Dessine pique / cœur / carreau / trèfle (sans dépendre d'une police).
func _draw_suit(c: Vector2, sz: float, suit: String, col: Color) -> void:
	match suit:
		"D":
			_poly(PackedVector2Array([c + Vector2(0, -sz), c + Vector2(sz * 0.72, 0), c + Vector2(0, sz), c + Vector2(-sz * 0.72, 0)]), col)
		"H":
			draw_circle(c + Vector2(-sz * 0.45, -sz * 0.25), sz * 0.52, col, true, -1.0, true)
			draw_circle(c + Vector2(sz * 0.45, -sz * 0.25), sz * 0.52, col, true, -1.0, true)
			_poly(PackedVector2Array([c + Vector2(-sz * 0.96, -sz * 0.05), c + Vector2(sz * 0.96, -sz * 0.05), c + Vector2(0, sz)]), col)
		"S":
			draw_circle(c + Vector2(-sz * 0.45, sz * 0.2), sz * 0.5, col, true, -1.0, true)
			draw_circle(c + Vector2(sz * 0.45, sz * 0.2), sz * 0.5, col, true, -1.0, true)
			_poly(PackedVector2Array([c + Vector2(-sz * 0.94, sz * 0.12), c + Vector2(sz * 0.94, sz * 0.12), c + Vector2(0, -sz)]), col)
			_poly(PackedVector2Array([c + Vector2(0, sz * 0.3), c + Vector2(sz * 0.32, sz * 1.05), c + Vector2(-sz * 0.32, sz * 1.05)]), col)
		_:
			draw_circle(c + Vector2(0, -sz * 0.45), sz * 0.42, col, true, -1.0, true)
			draw_circle(c + Vector2(-sz * 0.47, sz * 0.12), sz * 0.42, col, true, -1.0, true)
			draw_circle(c + Vector2(sz * 0.47, sz * 0.12), sz * 0.42, col, true, -1.0, true)
			_poly(PackedVector2Array([c + Vector2(0, sz * 0.1), c + Vector2(sz * 0.3, sz * 1.05), c + Vector2(-sz * 0.3, sz * 1.05)]), col)


## Étoile à 5 branches (coin du joker).
func _draw_star(c: Vector2, radius: float, col: Color) -> void:
	var pts := PackedVector2Array()
	for k in 10:
		var a := -PI / 2.0 + k * PI / 5.0
		pts.append(c + Vector2(cos(a), sin(a)) * (radius if k % 2 == 0 else radius * 0.45))
	_poly(pts, col)


func _draw_swap(c: Vector2, sz: float, col: Color) -> void:
	var wl := sz * 0.22
	draw_line(c + Vector2(-sz, -sz * 0.35), c + Vector2(sz * 0.7, -sz * 0.35), col, wl, true)
	_poly(PackedVector2Array([c + Vector2(sz, -sz * 0.35), c + Vector2(sz * 0.45, -sz * 0.8), c + Vector2(sz * 0.45, sz * 0.1)]), col)
	draw_line(c + Vector2(sz, sz * 0.45), c + Vector2(-sz * 0.7, sz * 0.45), col, wl, true)
	_poly(PackedVector2Array([c + Vector2(-sz, sz * 0.45), c + Vector2(-sz * 0.45, 0.0), c + Vector2(-sz * 0.45, sz * 0.9)]), col)

## Polygone plein au contour lissé (draw_colored_polygon seul laisse des bords en escalier).
func _poly(pts: PackedVector2Array, col: Color) -> void:
	draw_colored_polygon(pts, col)
	var loop := pts.duplicate()
	loop.append(pts[0])
	draw_polyline(loop, col, 1.0, true)
