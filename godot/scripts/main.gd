## Client Godot du Tock : écrans accueil / salon / partie. Il se connecte à un serveur (Node, dossier
## ../server, ou un autre jeu Godot) ou héberge lui-même la partie (autoload Host, scripts/host/).
## Toute l'interface est construite en code pour rester lisible sans l'éditeur.
##
## Arguments utiles (après « -- ») :
##   --server=ws://hote:3000/ws   serveur à utiliser
##   --name=Ginette               nom du joueur
##   --fresh-id                   nouvel identifiant (pour lancer plusieurs fenêtres sur un même PC)
##   --autotest [--host] [--join=CODE] [--moves=40] [--screenshot=chemin.png] [--tour=dossier]
##              [--table=eater=K,swapOwn=true] [--nudge-ms=3000]
##                                partie automatique de test (--host : ce jeu héberge ; --tour : captures d'écran ;
##                                --table : règles de la table posées par l'hôte avant de lancer la partie ;
##                                --nudge-ms : délai du rappel « c'est ton tour », capturé par la visite)
##   --host-only [--tunnel] [--port=3000]   voir scripts/host/host.gd
extends Control

const D = preload("res://scripts/tock_data.gd")
const L = preload("res://scripts/i18n.gd")
const BoardView = preload("res://scripts/board_view.gd")
const CardView = preload("res://scripts/card_view.gd")
const SoundFx = preload("res://scripts/sound.gd")

const CONFIG_PATH := "user://tock.cfg"
const DEFAULT_SERVER := "ws://localhost:3000/ws"
const IMAGE_EXT := ["png", "jpg", "jpeg", "webp", "svg"]
const ALIASES := {"ROI": "K", "DAME": "Q", "VALET": "J", "AS": "A", "DOS": "BACK", "JOKER": "JK"}
const BOT_LEVELS := ["facile", "moyen", "fort"]
const BASE_SIZE := Vector2i(1280, 800) # taille de référence de l'interface (project.godot)
const HAND_ZOOM := 1.3 # cartes de la main plus grandes que CardView.BASE_SIZE, pour bien se lire
## Hauteur de la main (à ×1) : une carte (134) et la place de la soulever quand elle est choisie (16).
const HAND_HEIGHT := 152.0
## Tailles des cartes de la main au choix du joueur (bouton « Cartes : ... »).
const CARD_SIZES := [[0.85, "petites"], [1.0, "moyennes"], [1.2, "grandes"]]

# --- connexion et état reçu du serveur
var client_id := ""
var player_name := ""
var server_url := DEFAULT_SERVER
var connected := false
var room: Dictionary = {}
var game: Dictionary = {}
var me: Dictionary = {}
var chat_msgs: Array = []

# --- état de l'interface
var sel_card := ""
var sel_pawn := ""
var hover_pawn := ""
var hover_target := ""
var busy := false
var sent_exchange_deal := -1
var sent_act_version := -1
var queue: Array = []
var processing := false
var screen := ""
var chat_tab := "log"
var win_closed_for := ""
var game_serial := 0 # augmente à chaque nouvelle partie reçue
var card_textures := {}
var cards_base := "" # serveur dont les images de cartes ont déjà été demandées
var fresh_id := false
var hover_card := ""
var pending := {} # message à envoyer dès que la connexion au serveur choisi est ouverte
var pending_since := 0
var server_info := {"publicUrl": null, "lanUrls": []}
var want_tunnel := true
var fullscreen := false
var sound_on := true
var lang := "" # langue de l'interface ("fr", "en") ; vide : celle du système
var rules_panel: PanelContainer
var rules_title: Label
var rules_scroll: ScrollContainer
var rules_body: VBoxContainer
var options_overlay: Control
var opt_lang: OptionButton
var opt_sound: CheckButton
var opt_cards: OptionButton
var opt_full: CheckButton
var card_size := 1 # taille des cartes de la main : indice dans CARD_SIZES
var card_scale := HAND_ZOOM # taille des cartes de la main (×1,3 pour un écran de 800 de haut, plus sur un écran plus haut)

# --- test automatique
var autotest := false
var autotest_host := false
var autotest_table := {} # --table=eater=K,swapOwn=true : règles de la table posées avant de lancer la partie

## Rappel « c'est ton tour » (voir _check_nudge) : premier rappel nudge_first_ms après le début de mon tour,
## puis le son toutes les nudge_repeat_ms si je ne touche à rien.
var nudge_first_ms := 10000
var nudge_repeat_ms := 30000
var nudge_since := 0
var nudge_last := 0
var nudge_last_activity := 0
var nudge_count := 0
var nudge_waiting := false
var nudge_glow: Panel # cadre doré qui pulse autour de la ligne d'aide
var nudge_tween: Tween
var autotest_join := ""
var autotest_invite := ""
var autotest_restart_after := 0 # quitter puis relancer une partie après N coups (même hébergement)
var restarted := false
var autotest_limit := 40
var autotest_moves := 0
var screenshot_path := ""
var tour_dir := ""
var tour_done := {}
var tour_busy := false
var started_game := false
var finishing := false

# --- noeuds
var screens := {}
var home_name: LineEdit
var home_code: LineEdit
var home_server: LineEdit
var home_tunnel: CheckBox
var home_host_row: HBoxContainer
var home_host_label: Label
var conn_label: Label
var btn_host: Button
var btn_create: Button
var btn_join: Button
var lobby_code: Label
var lobby_seats: GridContainer
var lobby_options: VBoxContainer
var opt_eats: CheckBox
var opt_eater: OptionButton
var opt_swap_own: CheckBox
var opt_blocked: OptionButton
var opt_deal: OptionButton
var opt_jokers: CheckBox
var opt_note: Label
var lobby_hint: Label
var invite_web: LineEdit
var invite_godot: LineEdit
var invite_hint: Label
var invite_tunnel_btn: Button
var sound: Node
var btn_start: Button
var lobby_chat: RichTextLabel
var game_code: Label
var game_deal: Label
var board
var players_box: VBoxContainer
var log_text: RichTextLabel
var chat_text: RichTextLabel
var chat_row_game: HBoxContainer
var tab_log_btn: Button
var tab_chat_btn: Button
var prompt_label: RichTextLabel
var prompt_wrap: Control # ligne d'aide sous le plateau (texte + boutons d'action)
var game_left: VBoxContainer # colonne du plateau, de la ligne d'aide et de la main
var game_side: VBoxContainer # colonne des joueurs, du journal et de la discussion
var game_box: VBoxContainer # écran de jeu (barre du haut, plateau et panneau, puis ligne d'aide et main en plein écran)
var prompt_actions: HBoxContainer
var hand_box: HBoxContainer
var win_overlay: Control
var win_title: Label
var win_sub: Label
var win_actions: HBoxContainer
var rules_overlay: Control
var quit_overlay: Control
var toasts: VBoxContainer


func _ready() -> void:
	if Host.host_only:
		return # serveur sans interface : tout est géré par l'autoload Host
	_load_config()
	_parse_args()
	# Langue avant de construire l'interface : le dictionnaire vient du client web (res://web ou ../web).
	if lang == "":
		lang = L.default_lang()
	L.set_lang(lang, Host.find_web_root())
	get_window().size_changed.connect(_fit_scale)
	_fit_scale()
	theme = _make_theme()
	sound = SoundFx.new()
	sound.enabled = sound_on
	add_child(sound)
	_build_ui()
	Net.connected.connect(_on_connected)
	Net.disconnected.connect(_on_disconnected)
	Net.message_received.connect(_on_message)
	Host.changed.connect(_on_host_changed)
	_show_screen("home")
	_render_conn()
	_load_local_card_images()
	if fullscreen and not autotest:
		_set_fullscreen(true)
	if autotest:
		get_tree().create_timer(240.0).timeout.connect(func(): _autotest_finish(1, "délai dépassé"))
		if tour_dir != "":
			DirAccess.make_dir_recursive_absolute(tour_dir)
			await _tour_shot("1-accueil")
			_show_options()
			await _tour_shot("1b-options")
			options_overlay.visible = false
	if autotest and autotest_host:
		_on_host()
	elif autotest and autotest_invite != "":
		# Comme un joueur : colle le lien reçu dans la case du code puis clique sur « Rejoindre ».
		home_code.text = autotest_invite
		_on_code_changed(autotest_invite)
		print("[autotest] lien collé : serveur %s, code %s" % [home_server.text, home_code.text])
		_on_join()
	else:
		Net.connect_to(server_url)
		_load_server_card_images()
	_render_conn()
	if autotest:
		print("[autotest] serveur : ", Net.url)


## Netteté : l'interface (prévue pour 1280×800) n'est agrandie que par des facteurs entiers, ×1 en 1080p,
## ×2 en 4K. Elle remplit l'écran en gagnant de la place, dessinée pixel pour pixel, comme la version web à
## 100 %. Agrandie ×1,35 pour remplir un écran 1080p, chaque lettre et chaque bord tombaient entre deux
## pixels : texte flou, comme rogné. Une fenêtre plus petite que 1280×800 est réduite, pour tout montrer.
## Disposition de l'écran de jeu selon le mode de la fenêtre : en plein écran, la ligne d'aide et la main
## passent sous le plateau et le panneau, sur toute la largeur (le panneau de droite n'est pas trop long) ;
## en fenêtré, elles restent sous le plateau et le panneau de droite garde toute la hauteur.
func _apply_game_layout() -> void:
	if game_box == null or game_left == null:
		return
	var mode := get_window().mode
	var full := mode == Window.MODE_FULLSCREEN or mode == Window.MODE_EXCLUSIVE_FULLSCREEN
	var parent: Node = game_box if full else game_left
	if hand_box.get_parent() == parent:
		return
	for n in [prompt_wrap, hand_box]:
		n.reparent(parent, false)
	if screen == "game" and not game.is_empty():
		_render_hand.call_deferred()


func _fit_scale() -> void:
	var win := get_window()
	var s := Vector2(win.size)
	var k := floorf(minf(s.x / BASE_SIZE.x, s.y / BASE_SIZE.y))
	var target := Vector2i((s / k).round()) if k >= 1.0 else BASE_SIZE
	if win.content_scale_size != target:
		win.content_scale_size = target
	# Hauteur de l'interface : celle de la fenêtre à ×1, sinon celle de 1280×800 étendue à la fenêtre.
	var tall := float(target.y) if k >= 1.0 else maxf(BASE_SIZE.y, BASE_SIZE.x * s.y / maxf(s.x, 1.0))
	# Les cartes de la main grandissent avec la hauteur pour rester lisibles (×1,3 en 800 de haut, ×1,75 en 1080p), dessinées à
	# leur vraie taille : nettes.
	var cs := clampf(tall / BASE_SIZE.y, 1.0, 2.0) * HAND_ZOOM * float(CARD_SIZES[card_size][0])
	_apply_game_layout()
	if absf(cs - card_scale) > 0.005:
		card_scale = cs
		if hand_box != null:
			hand_box.custom_minimum_size = Vector2(0, HAND_HEIGHT * card_scale)
			hand_box.add_theme_constant_override("separation", roundi(12.0 * card_scale))
			if screen == "game":
				_render_hand()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var k := event as InputEventKey
		if k.keycode == KEY_F11 or (k.keycode == KEY_ENTER and k.alt_pressed):
			_toggle_fullscreen()
			accept_event()
		elif k.keycode == KEY_ESCAPE:
			if quit_overlay.visible:
				quit_overlay.visible = false
			elif rules_overlay.visible:
				rules_overlay.visible = false
			elif sel_card != "" or sel_pawn != "":
				sel_card = ""
				sel_pawn = ""
				_render_game()
			accept_event()


func _process(_delta: float) -> void:
	if not pending.is_empty() and Time.get_ticks_msec() - pending_since > 10000:
		_toast(_t("Impossible de joindre le serveur {0}. Vérifie l'adresse (ou que la partie est toujours hébergée).", [Net.url]), true)
		pending = {}
	_check_nudge()


## Dernier geste (souris, clavier, toucher) : le son du rappel ne revient que si je n'ai touché à rien.
func _input(event: InputEvent) -> void:
	if event is InputEventMouse or event is InputEventKey or event is InputEventScreenTouch or event is InputEventScreenDrag:
		nudge_last_activity = Time.get_ticks_msec()


## C'est à moi : jouer (mon tour, ou la suite de mon 7), ou donner ma carte à mon partenaire.
func _waiting_for_me() -> bool:
	if screen != "game" or game.is_empty() or me.is_empty() or busy or _seat() < 0:
		return false
	if game.get("phase") == "exchange":
		return me.get("exchangeCard") == null and sent_exchange_deal != _int(game.get("dealNo"))
	return _is_my_turn() and sent_act_version != int(game.get("version", -1)) and not _actions().is_empty()


## Rappel quand c'est à moi de jouer (ou de donner ma carte) depuis 10 s : le son du tour, la ligne d'aide
## qui pulse, et la barre des tâches qui clignote si la fenêtre n'est pas au premier plan. La ligne pulse
## jusqu'à ce que je joue (bouger la souris ne l'efface pas : je ne l'ai peut-être pas vue). Le son revient
## toutes les 30 s, seulement si je n'ai touché à rien depuis le rappel précédent (sans doute loin de l'écran).
func _check_nudge() -> void:
	if not _waiting_for_me():
		nudge_waiting = false
		if nudge_count > 0:
			_stop_nudge()
		return
	var now := Time.get_ticks_msec()
	if not nudge_waiting:
		nudge_waiting = true
		nudge_since = now # le compte part du début de mon tour
	if nudge_count == 0:
		if now - nudge_since < nudge_first_ms:
			return
	elif now - nudge_last < nudge_repeat_ms or nudge_last_activity > nudge_last:
		return
	nudge_count += 1
	nudge_last = now
	sound.play("turn")
	if not get_window().has_focus() and DisplayServer.get_name() != "headless":
		DisplayServer.window_request_attention()
	if nudge_count == 1 and nudge_glow != null:
		nudge_glow.visible = true
		if nudge_tween != null:
			nudge_tween.kill()
		nudge_glow.modulate.a = 0.3
		nudge_tween = create_tween().set_loops()
		nudge_tween.tween_property(nudge_glow, "modulate:a", 1.0, 0.7).set_trans(Tween.TRANS_SINE)
		nudge_tween.tween_property(nudge_glow, "modulate:a", 0.3, 0.7).set_trans(Tween.TRANS_SINE)


func _stop_nudge() -> void:
	nudge_count = 0
	if nudge_tween != null:
		nudge_tween.kill()
		nudge_tween = null
	if nudge_glow != null:
		nudge_glow.visible = false


# ============================================================================ configuration
func _load_config() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(CONFIG_PATH) == OK:
		client_id = str(cfg.get_value("tock", "client_id", ""))
		player_name = str(cfg.get_value("tock", "name", ""))
		server_url = str(cfg.get_value("tock", "server", DEFAULT_SERVER))
		want_tunnel = bool(cfg.get_value("tock", "tunnel", true))
		fullscreen = bool(cfg.get_value("tock", "fullscreen", false))
		sound_on = bool(cfg.get_value("tock", "sound", true))
		lang = str(cfg.get_value("tock", "lang", ""))
		card_size = clampi(int(cfg.get_value("tock", "card_size", 1)), 0, CARD_SIZES.size() - 1)
	if client_id == "":
		client_id = _random_id()


func _save_config() -> void:
	if autotest or fresh_id:
		return
	var cfg := ConfigFile.new()
	cfg.set_value("tock", "client_id", client_id)
	cfg.set_value("tock", "name", player_name)
	cfg.set_value("tock", "server", server_url)
	cfg.set_value("tock", "tunnel", want_tunnel)
	cfg.set_value("tock", "fullscreen", fullscreen)
	cfg.set_value("tock", "sound", sound_on)
	cfg.set_value("tock", "lang", lang)
	cfg.set_value("tock", "card_size", card_size)
	cfg.save(CONFIG_PATH)


func _random_id() -> String:
	var chars := "abcdefghijklmnopqrstuvwxyz0123456789"
	var s := "gd-"
	for k in 20:
		s += chars[randi() % chars.length()]
	return s


func _parse_args() -> void:
	for a in OS.get_cmdline_user_args():
		if a == "--autotest":
			autotest = true
		elif a == "--host":
			autotest_host = true
		elif a.begins_with("--tour="):
			tour_dir = a.substr(7)
		elif a.begins_with("--lang="):
			lang = a.substr(7)
		elif a.begins_with("--nudge-ms="):
			nudge_first_ms = maxi(1000, int(a.substr(11)))
			nudge_repeat_ms = nudge_first_ms
		elif a.begins_with("--table="):
			for kv in a.trim_prefix("--table=").split(","):
				var p := kv.split("=")
				if p.size() == 2:
					autotest_table[p[0]] = (p[1] == "true") if p[1] == "true" or p[1] == "false" else p[1]
		elif a == "--fresh-id":
			fresh_id = true
		elif a.begins_with("--server="):
			server_url = a.substr(9)
		elif a.begins_with("--name="):
			player_name = a.substr(7)
		elif a.begins_with("--restart-after="):
			autotest_restart_after = int(a.substr(16))
		elif a.begins_with("--invite="):
			autotest_invite = a.substr(9)
		elif a.begins_with("--join="):
			autotest_join = a.substr(7).to_upper()
		elif a.begins_with("--moves="):
			autotest_limit = int(a.substr(8))
		elif a.begins_with("--screenshot="):
			screenshot_path = a.substr(13)
	if autotest or fresh_id:
		client_id = _random_id()
	if autotest and player_name == "":
		player_name = "Godot"
	if autotest:
		want_tunnel = OS.get_cmdline_user_args().has("--tunnel")


# ============================================================================ thème
func _make_theme() -> Theme:
	var t := Theme.new()
	t.default_font_size = 16
	var panel := _sb(Color(0.03, 0.1, 0.075, 0.84), 14, Color(1, 1, 1, 0.1), 1)
	panel.set_content_margin_all(12)
	t.set_stylebox("panel", "PanelContainer", panel)
	var bn := _sb(Color(1, 1, 1, 0.08), 10, Color(1, 1, 1, 0.12), 1)
	bn.content_margin_left = 14
	bn.content_margin_right = 14
	bn.content_margin_top = 7
	bn.content_margin_bottom = 7
	var bh := bn.duplicate() as StyleBoxFlat
	bh.bg_color = Color(1, 1, 1, 0.16)
	var bp := bn.duplicate() as StyleBoxFlat
	bp.bg_color = Color(1, 1, 1, 0.24)
	var bd := bn.duplicate() as StyleBoxFlat
	bd.bg_color = Color(1, 1, 1, 0.03)
	var bph := bp.duplicate() as StyleBoxFlat
	bph.bg_color = Color(1, 1, 1, 0.3)
	# Tous les états sont définis : sinon Godot prend ceux du thème par défaut (fond qui disparaît
	# au survol d'une case cochée, par exemple).
	for type in ["Button", "OptionButton"]:
		t.set_stylebox("normal", type, bn)
		t.set_stylebox("hover", type, bh)
		t.set_stylebox("pressed", type, bp)
		t.set_stylebox("hover_pressed", type, bph)
		t.set_stylebox("disabled", type, bd)
		t.set_stylebox("focus", type, StyleBoxEmpty.new())
		t.set_color("font_color", type, D.TEXT)
		t.set_color("font_hover_color", type, Color.WHITE)
		t.set_color("font_pressed_color", type, Color.WHITE)
		t.set_color("font_hover_pressed_color", type, Color.WHITE)
		t.set_color("font_focus_color", type, D.TEXT)
		t.set_color("font_disabled_color", type, Color(1, 1, 1, 0.35))
	var cb := StyleBoxEmpty.new()
	cb.set_content_margin_all(5)
	var cbh := _sb(Color(1, 1, 1, 0.1), 8)
	cbh.set_content_margin_all(5)
	for st in ["normal", "pressed", "disabled", "focus"]:
		t.set_stylebox(st, "CheckBox", cb)
	for st in ["hover", "hover_pressed"]:
		t.set_stylebox(st, "CheckBox", cbh)
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		t.set_color(c, "CheckBox", D.TEXT)
	t.set_color("font_disabled_color", "CheckBox", Color(1, 1, 1, 0.4))
	t.set_icon("checked", "CheckBox", _svg_icon(CHECK_ON, 1.0))
	t.set_icon("unchecked", "CheckBox", _svg_icon(CHECK_OFF, 1.0))
	t.set_icon("checked_disabled", "CheckBox", _svg_icon(CHECK_ON, 0.45))
	t.set_icon("unchecked_disabled", "CheckBox", _svg_icon(CHECK_OFF, 0.45))
	var pm := _sb(Color("#0d261c"), 10, Color(1, 1, 1, 0.16), 1)
	pm.set_content_margin_all(6)
	t.set_stylebox("panel", "PopupMenu", pm)
	t.set_stylebox("hover", "PopupMenu", _sb(Color(1, 1, 1, 0.14), 6))
	t.set_color("font_color", "PopupMenu", D.TEXT)
	t.set_color("font_hover_color", "PopupMenu", Color.WHITE)
	var tip := _sb(Color("#0d261c"), 8, Color(1, 1, 1, 0.2), 1)
	tip.set_content_margin_all(8)
	t.set_stylebox("panel", "TooltipPanel", tip)
	t.set_color("font_color", "TooltipLabel", D.TEXT)
	var le := _sb(Color(0, 0, 0, 0.3), 10, Color(1, 1, 1, 0.14), 1)
	le.set_content_margin_all(9)
	var lf := le.duplicate() as StyleBoxFlat
	lf.border_color = D.GOLD
	var lr := le.duplicate() as StyleBoxFlat
	lr.bg_color = Color(0, 0, 0, 0.18)
	t.set_stylebox("normal", "LineEdit", le)
	t.set_stylebox("focus", "LineEdit", lf)
	t.set_stylebox("read_only", "LineEdit", lr)
	t.set_color("font_color", "LineEdit", D.TEXT)
	t.set_color("font_uneditable_color", "LineEdit", D.GOLD_LIGHT)
	t.set_color("font_placeholder_color", "LineEdit", Color(1, 1, 1, 0.35))
	t.set_color("font_color", "Label", D.TEXT)
	t.set_color("default_color", "RichTextLabel", D.TEXT)
	return t


const CHECK_ON := """<svg xmlns="http://www.w3.org/2000/svg" width="22" height="22"><rect x="1" y="1" width="20" height="20" rx="5" fill="#f3c44f"/><path d="M5.5 11.5l4 4 7-8.5" fill="none" stroke="#3a2a00" stroke-width="3" stroke-linecap="round" stroke-linejoin="round"/></svg>"""
const CHECK_OFF := """<svg xmlns="http://www.w3.org/2000/svg" width="22" height="22"><rect x="2" y="2" width="18" height="18" rx="4.5" fill="#000" fill-opacity=".25" stroke="#eef5ef" stroke-opacity=".75" stroke-width="2"/></svg>"""


func _svg_icon(svg: String, alpha: float) -> Texture2D:
	var img := Image.new()
	img.load_svg_from_string(svg if alpha >= 1.0 else svg.replace("<svg ", "<svg opacity=\"%s\" " % alpha))
	return ImageTexture.create_from_image(img)


func _sb(bg: Color, radius: int, border := Color(0, 0, 0, 0), bw := 0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(radius)
	sb.anti_aliasing = true
	# Bord adouci sur un demi-pixel seulement : agrandies (plein écran), les bordures fines restent nettes.
	sb.anti_aliasing_size = 0.5
	if bw > 0:
		sb.set_border_width_all(bw)
		sb.border_color = border
	return sb


func _style_primary(b: Button) -> void:
	var n := _sb(D.GOLD, 10)
	n.content_margin_left = 18
	n.content_margin_right = 18
	n.content_margin_top = 9
	n.content_margin_bottom = 9
	var h := n.duplicate() as StyleBoxFlat
	h.bg_color = D.GOLD_LIGHT
	b.add_theme_stylebox_override("normal", n)
	b.add_theme_stylebox_override("hover", h)
	b.add_theme_stylebox_override("pressed", h)
	for c in ["font_color", "font_hover_color", "font_pressed_color"]:
		b.add_theme_color_override(c, Color("#3a2a00"))


# ============================================================================ construction de l'interface
func _label(text: String, fsize := 16, color := D.TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", fsize)
	l.add_theme_color_override("font_color", color)
	return l


func _button(text: String, cb: Callable, primary := false) -> Button:
	var b := Button.new()
	b.text = text
	b.pressed.connect(cb)
	if primary:
		_style_primary(b)
	return b


func _spacer() -> Control:
	var c := Control.new()
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return c


func _rich() -> RichTextLabel:
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.scroll_following = true
	r.size_flags_vertical = Control.SIZE_EXPAND_FILL
	r.add_theme_font_size_override("normal_font_size", 14)
	r.add_theme_font_size_override("bold_font_size", 14)
	return r


func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.color = Color("#123326")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	screens["home"] = _build_home()
	screens["lobby"] = _build_lobby()
	screens["game"] = _build_game()
	_apply_game_layout()
	for k in screens:
		add_child(screens[k])
	_build_win_overlay()
	_build_rules_overlay()
	_build_quit_overlay()
	_build_options_overlay()
	# Notifications en haut, sous la barre, pour ne pas cacher la main.
	toasts = VBoxContainer.new()
	toasts.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	toasts.grow_horizontal = Control.GROW_DIRECTION_BOTH
	toasts.offset_top = 8
	toasts.add_theme_constant_override("separation", 6)
	toasts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(toasts)


func _section(title: String) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	v.add_child(_label(title, 13, D.MUTED))
	return v


func _build_home() -> Control:
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(480, 0)
	center.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	panel.add_child(v)
	var title := _label("TOCK", 64, D.GOLD_LIGHT)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(title)
	var tag := _label("Petits chevaux canadiens · variante « le 7 mange tout »", 15, D.MUTED)
	tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tag.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(tag)
	v.add_child(_label("Ton nom", 15))
	home_name = LineEdit.new()
	home_name.placeholder_text = "Ex. : Ginette"
	home_name.max_length = 16
	home_name.text = player_name
	v.add_child(home_name)

	var host := _section("CRÉER UNE PARTIE (CE JEU L'HÉBERGE)")
	v.add_child(host)
	btn_host = _button("Héberger une partie", _on_host, true)
	host.add_child(btn_host)
	home_tunnel = CheckBox.new()
	home_tunnel.text = "Ouvrir l'accès par Internet (cloudflared)"
	home_tunnel.tooltip_text = "Sans cette case, seuls les joueurs sur le même Wi-Fi peuvent te rejoindre."
	home_tunnel.button_pressed = want_tunnel
	home_tunnel.toggled.connect(_on_tunnel_toggled)
	host.add_child(home_tunnel)
	home_host_row = HBoxContainer.new()
	home_host_label = _label("", 13, D.MUTED)
	home_host_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	home_host_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	home_host_row.add_child(home_host_label)
	home_host_row.add_child(_button("Arrêter", _on_stop_hosting))
	home_host_row.visible = false
	host.add_child(home_host_row)

	var join := _section("REJOINDRE UNE PARTIE")
	v.add_child(join)
	home_server = LineEdit.new()
	home_server.placeholder_text = "Adresse reçue (lien web ou wss://…/ws)"
	home_server.tooltip_text = "Colle ici le lien ou l'adresse que l'hôte t'a donné."
	home_server.text = server_url
	home_server.text_submitted.connect(func(_t): _on_server_changed())
	home_server.focus_exited.connect(_on_server_changed)
	join.add_child(home_server)
	conn_label = _label("Connexion…", 13, D.MUTED)
	join.add_child(conn_label)
	var row := HBoxContainer.new()
	home_code = LineEdit.new()
	home_code.placeholder_text = "CODE"
	home_code.alignment = HORIZONTAL_ALIGNMENT_CENTER
	home_code.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	home_code.text_changed.connect(_on_code_changed)
	home_code.text_submitted.connect(func(_t): _on_join())
	row.add_child(home_code)
	btn_join = _button("Rejoindre", _on_join, true)
	row.add_child(btn_join)
	join.add_child(row)
	btn_create = _button("Créer une partie sur ce serveur", _on_create)
	btn_create.flat = true
	btn_create.add_theme_color_override("font_color", D.MUTED)
	btn_create.alignment = HORIZONTAL_ALIGNMENT_LEFT
	join.add_child(btn_create)

	var foot := HBoxContainer.new()
	foot.add_child(_button("Règles du jeu", _show_rules))
	foot.add_child(_button("Options", _show_options))
	foot.add_child(_spacer())
	var quit := _button("Quitter le jeu", _on_quit_game)
	quit.tooltip_text = "Fermer le jeu (Alt+F4)"
	foot.add_child(quit)
	v.add_child(foot)
	return center


## Son, langue, taille des cartes et plein écran se règlent dans les options (_build_options_overlay).
func _toggle_sound() -> void:
	sound_on = not sound_on
	sound.enabled = sound_on
	_save_config()


func _build_lobby() -> Control:
	var m := MarginContainer.new()
	m.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		m.add_theme_constant_override(side, 18)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	m.add_child(v)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	v.add_child(head)
	var hv := VBoxContainer.new()
	hv.add_theme_constant_override("separation", 0)
	head.add_child(hv)
	hv.add_child(_label("Partie privée — code à donner à tes amis", 14, D.MUTED))
	lobby_code = _label("-----", 42, D.GOLD_LIGHT)
	hv.add_child(lobby_code)
	head.add_child(_spacer())
	for b in [_button("Copier le code", _copy_code), _button("Options", _show_options), _button("Règles", _show_rules), _button("Quitter", func(): Net.send_msg({"t": "leave"}))]:
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		head.add_child(b)

	# Invitation : lien web (navigateur) et adresse pour le client Godot.
	var ip := PanelContainer.new()
	v.add_child(ip)
	var iv := VBoxContainer.new()
	iv.add_theme_constant_override("separation", 5)
	ip.add_child(iv)
	iv.add_child(_label("INVITER DES AMIS", 13, D.MUTED))
	invite_web = _invite_row(iv, "Navigateur", "Copier le lien", "Lien")
	invite_godot = _invite_row(iv, "Jeu Godot", "Copier l'adresse", "Adresse")
	var hint_row := HBoxContainer.new()
	hint_row.add_theme_constant_override("separation", 10)
	iv.add_child(hint_row)
	invite_hint = _label("", 13, D.MUTED)
	invite_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	invite_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint_row.add_child(invite_hint)
	invite_tunnel_btn = _button("Ouvrir l'accès Internet", _on_open_tunnel)
	invite_tunnel_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hint_row.add_child(invite_tunnel_btn)

	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 14)
	v.add_child(body)
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_theme_constant_override("separation", 10)
	body.add_child(left)
	lobby_seats = GridContainer.new()
	lobby_seats.columns = 2
	lobby_seats.add_theme_constant_override("h_separation", 10)
	lobby_seats.add_theme_constant_override("v_separation", 10)
	left.add_child(lobby_seats)
	var op := PanelContainer.new()
	op.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(op)
	var opv := VBoxContainer.new()
	opv.add_theme_constant_override("separation", 6)
	op.add_child(opv)
	opv.add_child(_label("RÈGLES DE LA TABLE", 13, D.MUTED))
	lobby_options = VBoxContainer.new()
	lobby_options.add_theme_constant_override("separation", 6)
	opv.add_child(lobby_options)
	# Deux règles par ligne quand elles vont ensemble : le salon tient dans une fenêtre de 1280×800.
	var eat_row := HBoxContainer.new()
	eat_row.add_theme_constant_override("separation", 18)
	lobby_options.add_child(eat_row)
	opt_eater = _option_row("Mange tout sur son passage :", ["le 7 (variante de la table)", "le Roi (règle classique)"], eat_row)
	opt_eater.item_selected.connect(func(idx): Net.send_msg({"t": "options", "options": {"eater": "K" if idx == 1 else "7"}}))
	opt_eats = CheckBox.new()
	opt_eats.text = "Le 7 mange aussi les pions de ton équipe"
	opt_eats.toggled.connect(func(on): Net.send_msg({"t": "options", "options": {"sevenEatsTeam": on}}))
	eat_row.add_child(opt_eats)
	opt_blocked = _option_row("Si aucune carte n'est jouable, défausser :", ["une carte", "toute sa main s'il n'a aucun pion en jeu"])
	opt_blocked.tooltip_text = "Toute sa main : seulement quand le joueur n'a aucun pion sur la piste (il ne pourrait plus jouer de la donne).\nGêné un moment par un pion, il ne défausse qu'une carte."
	opt_blocked.item_selected.connect(func(idx): Net.send_msg({"t": "options", "options": {"blockedHand": "all" if idx == 1 else "one"}}))
	opt_deal = _option_row("Cartes par donne :", ["toujours 5 (5, 5, 3)", "5, 4, 4 (classique)"])
	opt_deal.tooltip_text = "Toujours 5 : 5 cartes à chaque donne ; la dernière donne du paquet n'en a que 3."
	opt_deal.item_selected.connect(func(idx): Net.send_msg({"t": "options", "options": {"dealMode": "classic" if idx == 1 else "five"}}))
	opt_jokers = CheckBox.new()
	opt_jokers.text = "Jouer avec 2 jokers"
	opt_jokers.tooltip_text = "Joker : sortir un pion ou avancer de 18, puis piocher une carte\net rejouer tout de suite ou plus tard."
	opt_jokers.toggled.connect(func(on): Net.send_msg({"t": "options", "options": {"jokers": on}}))
	var card_row := HBoxContainer.new()
	card_row.add_theme_constant_override("separation", 28)
	lobby_options.add_child(card_row)
	card_row.add_child(opt_jokers)
	opt_swap_own = CheckBox.new()
	opt_swap_own.text = "Le Valet peut échanger deux de tes propres pions"
	opt_swap_own.tooltip_text = "Rien ne bouge (tes pions sont identiques) :\nça revient à passer ton tour avec un Valet."
	opt_swap_own.toggled.connect(func(on): Net.send_msg({"t": "options", "options": {"swapOwn": on}}))
	card_row.add_child(opt_swap_own)
	opt_note = _label("Seul l'hôte peut changer ces règles.", 13, D.MUTED)
	lobby_options.add_child(opt_note)
	var cp := PanelContainer.new()
	cp.custom_minimum_size = Vector2(330, 0)
	body.add_child(cp)
	var cv := VBoxContainer.new()
	cp.add_child(cv)
	cv.add_child(_label("DISCUSSION", 13, D.MUTED))
	lobby_chat = _rich()
	cv.add_child(lobby_chat)
	cv.add_child(_chat_row())
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 12)
	v.add_child(foot)
	lobby_hint = _label("", 14, D.MUTED)
	lobby_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lobby_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	foot.add_child(lobby_hint)
	btn_start = _button("Lancer la partie", func(): Net.send_msg({"t": "start"}), true)
	btn_start.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	foot.add_child(btn_start)
	return m


func _option_row(text: String, items: Array, parent: Control = null) -> OptionButton:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.add_child(_label(text, 15))
	var ob := OptionButton.new()
	for it in items:
		ob.add_item(str(it))
	row.add_child(ob)
	(parent if parent != null else lobby_options).add_child(row)
	return ob


func _invite_row(parent: Control, title: String, copy_text: String, what: String) -> LineEdit:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	parent.add_child(row)
	var l := _label(title, 14, D.MUTED)
	l.custom_minimum_size = Vector2(96, 0)
	row.add_child(l)
	var e := LineEdit.new()
	e.editable = false
	e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	e.add_theme_font_size_override("font_size", 15)
	row.add_child(e)
	row.add_child(_button(copy_text, func(): _copy_text(e.text, what)))
	return e


func _chat_row() -> HBoxContainer:
	var row := HBoxContainer.new()
	var input := LineEdit.new()
	input.placeholder_text = "Écrire un message…"
	input.max_length = 200
	input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var send_chat := func():
		var t: String = input.text.strip_edges()
		if t != "":
			Net.send_msg({"t": "chat", "text": t})
		input.text = ""
	input.text_submitted.connect(func(_t): send_chat.call())
	row.add_child(input)
	row.add_child(_button("Envoyer", send_chat))
	return row


func _build_game() -> Control:
	var m := MarginContainer.new()
	m.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		m.add_theme_constant_override(side, 10)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	m.add_child(v)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 14)
	v.add_child(top)
	game_code = _label("", 20, D.GOLD_LIGHT)
	top.add_child(game_code)
	game_deal = _label("", 14, D.MUTED)
	top.add_child(game_deal)
	top.add_child(_spacer())
	top.add_child(_button("Options", _show_options))
	top.add_child(_button("Règles", _show_rules))
	top.add_child(_button("Quitter", _on_leave_game))
	# Fenêtré : deux colonnes, à gauche le plateau, la ligne d'aide et la main ; à droite les joueurs, le journal
	# et la discussion sur toute la hauteur (la main, même grande, ne les écrase pas). Plein écran : la ligne
	# d'aide et la main passent sous le plateau et le panneau, sur toute la largeur (voir _apply_game_layout).
	game_box = v
	var mid := HBoxContainer.new()
	mid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	mid.add_theme_constant_override("separation", 12)
	v.add_child(mid)
	game_left = VBoxContainer.new()
	game_left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	game_left.add_theme_constant_override("separation", 6)
	game_left.resized.connect(func():
		if screen == "game" and not game.is_empty():
			_render_hand()
		_fit_prompt())
	mid.add_child(game_left)
	board = BoardView.new()
	board.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	board.size_flags_vertical = Control.SIZE_EXPAND_FILL
	board.pawn_clicked.connect(_on_pawn_clicked)
	board.target_clicked.connect(_on_target_clicked)
	board.hover_changed.connect(_on_board_hover)
	board.sfx.connect(func(sound_name: String): sound.play(sound_name))
	game_left.add_child(board)
	var side_box := VBoxContainer.new()
	side_box.custom_minimum_size = Vector2(300, 0)
	game_side = side_box
	side_box.add_theme_constant_override("separation", 10)
	mid.add_child(side_box)
	var pp := PanelContainer.new()
	side_box.add_child(pp)
	players_box = VBoxContainer.new()
	players_box.add_theme_constant_override("separation", 6)
	pp.add_child(players_box)
	var jp := PanelContainer.new()
	jp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	side_box.add_child(jp)
	var jv := VBoxContainer.new()
	jp.add_child(jv)
	var tabs := HBoxContainer.new()
	jv.add_child(tabs)
	var group := ButtonGroup.new()
	tab_log_btn = _button("Journal", func(): _set_tab("log"))
	tab_chat_btn = _button("Discussion", func(): _set_tab("chat"))
	for tb in [tab_log_btn, tab_chat_btn]:
		tb.toggle_mode = true
		tb.button_group = group
		tb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tabs.add_child(tb)
	tab_log_btn.button_pressed = true
	log_text = _rich()
	jv.add_child(log_text)
	chat_text = _rich()
	chat_text.visible = false
	jv.add_child(chat_text)
	chat_row_game = _chat_row()
	chat_row_game.visible = false
	jv.add_child(chat_row_game)
	# Ligne d'aide sous le plateau : elle ne peut jamais élargir la fenêtre (ce qui dépasserait est coupé).
	# Elle porte aussi les boutons d'action (« Donner 7 », « Rejouer plus tard »...) : sa hauteur doit les
	# contenir en entier, sinon leur bas est coupé.
	var pw := Control.new()
	pw.custom_minimum_size = Vector2(0, 42)
	pw.clip_contents = true
	pw.mouse_filter = Control.MOUSE_FILTER_PASS
	game_left.add_child(pw)
	prompt_wrap = pw
	# Rappel « c'est ton tour » : cadre doré qui pulse derrière la ligne d'aide (voir _check_nudge).
	nudge_glow = Panel.new()
	nudge_glow.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	nudge_glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	nudge_glow.add_theme_stylebox_override("panel", _sb(Color(0.95, 0.77, 0.31, 0.16), 12, D.GOLD, 3))
	nudge_glow.visible = false
	pw.add_child(nudge_glow)
	var pr := HBoxContainer.new()
	pr.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pr.alignment = BoxContainer.ALIGNMENT_CENTER
	pr.add_theme_constant_override("separation", 12)
	pw.add_child(pr)
	prompt_label = RichTextLabel.new()
	prompt_label.bbcode_enabled = true
	prompt_label.fit_content = true
	prompt_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	prompt_label.scroll_active = false
	prompt_label.add_theme_font_size_override("normal_font_size", 17)
	prompt_label.add_theme_font_size_override("bold_font_size", 17)
	prompt_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pr.add_child(prompt_label)
	prompt_actions = HBoxContainer.new()
	prompt_actions.add_theme_constant_override("separation", 6)
	pr.add_child(prompt_actions)
	hand_box = HBoxContainer.new()
	hand_box.alignment = BoxContainer.ALIGNMENT_CENTER
	hand_box.custom_minimum_size = Vector2(0, HAND_HEIGHT * card_scale)
	hand_box.add_theme_constant_override("separation", roundi(12.0 * card_scale))
	game_left.add_child(hand_box)
	return m


## Fond d'une fenêtre par-dessus le jeu (règles, fin de partie) : opaque, pour bien se lire.
func _window_style() -> StyleBoxFlat:
	var sb := _sb(Color("#0d261c"), 16, Color(1, 1, 1, 0.16), 1)
	sb.shadow_color = Color(0, 0, 0, 0.5)
	sb.shadow_size = 24
	sb.content_margin_left = 24
	sb.content_margin_right = 24
	sb.content_margin_top = 18
	sb.content_margin_bottom = 20
	return sb


func _overlay_base() -> Control:
	var o := Control.new()
	o.set_anchors_preset(Control.PRESET_FULL_RECT)
	o.visible = false
	var dim := ColorRect.new()
	dim.color = Color(0.01, 0.04, 0.03, 0.78)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	o.add_child(dim)
	return o


func _build_win_overlay() -> void:
	win_overlay = _overlay_base()
	var cc := CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	win_overlay.add_child(cc)
	var p := PanelContainer.new()
	p.custom_minimum_size = Vector2(420, 0)
	p.add_theme_stylebox_override("panel", _window_style())
	cc.add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	p.add_child(v)
	win_title = _label("Victoire !", 34, D.GOLD_LIGHT)
	win_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(win_title)
	win_sub = _label("", 15, D.MUTED)
	win_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	win_sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(win_sub)
	win_actions = HBoxContainer.new()
	win_actions.alignment = BoxContainer.ALIGNMENT_CENTER
	win_actions.add_theme_constant_override("separation", 8)
	v.add_child(win_actions)
	add_child(win_overlay)


## Fenêtre des règles : sections titrées et tableau des cartes avec leur aperçu (comme le client web). Son contenu
## est refait à chaque ouverture : il suit la langue et les images de cartes chargées.
func _build_rules_overlay() -> void:
	rules_overlay = _overlay_base()
	var cc := CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	rules_overlay.add_child(cc)
	var p := PanelContainer.new()
	p.custom_minimum_size = Vector2(860, 660)
	p.add_theme_stylebox_override("panel", _window_style())
	cc.add_child(p)
	rules_panel = p
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	p.add_child(v)
	var head := HBoxContainer.new()
	v.add_child(head)
	rules_title = _label("", 22, D.GOLD_LIGHT)
	rules_title.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	head.add_child(rules_title)
	head.add_child(_spacer())
	head.add_child(_button("Fermer", func(): rules_overlay.visible = false))
	var line := ColorRect.new()
	line.color = Color(1, 1, 1, 0.12)
	line.custom_minimum_size = Vector2(0, 1)
	v.add_child(line)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(scroll)
	rules_scroll = scroll
	rules_body = VBoxContainer.new()
	rules_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rules_body.add_theme_constant_override("separation", 16)
	scroll.add_child(rules_body)
	add_child(rules_overlay)


## Texte des règles (BBCode), sur plusieurs lignes, déjà dans la bonne langue (pas de traduction automatique).
func _rules_text(bb: String, size := 16) -> RichTextLabel:
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.fit_content = true
	r.scroll_active = false
	r.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	r.mouse_filter = Control.MOUSE_FILTER_PASS
	for k in ["normal_font_size", "bold_font_size", "italics_font_size"]:
		r.add_theme_font_size_override(k, size)
	r.add_theme_constant_override("line_separation", 5)
	r.text = bb
	return r


func _rules_section(parent: Control, title: String, bb: String) -> void:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	parent.add_child(box)
	var t := _label(title, 18, D.GOLD_LIGHT)
	t.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	box.add_child(t)
	box.add_child(_rules_text(bb))


func _fill_rules() -> void:
	var r := D.rules_for(L.lang)
	rules_title.text = r["title"]
	_clear(rules_body)
	for s in r["before"]:
		_rules_section(rules_body, s[0], s[1])
	# Tableau des cartes : aperçu de la carte (image ou dessin), nom et pouvoir.
	var cards := VBoxContainer.new()
	cards.add_theme_constant_override("separation", 6)
	rules_body.add_child(cards)
	var ct := _label(r["cards_title"], 18, D.GOLD_LIGHT)
	ct.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	cards.add_child(ct)
	for c in r["cards"]:
		var card: String = c[0]
		var row := PanelContainer.new()
		var bg := Color(1, 1, 1, 0.04)
		if D.rank_of(card) == D.eater:
			bg = Color(1.0, 0.45, 0.35, 0.10) # la carte qui mange tout
		elif D.rank_of(card) == "JK":
			bg = Color(0.6, 0.45, 1.0, 0.10)
		var sb := _sb(bg, 10)
		sb.content_margin_left = 10
		sb.content_margin_right = 12
		sb.content_margin_top = 8
		sb.content_margin_bottom = 8
		row.add_theme_stylebox_override("panel", sb)
		cards.add_child(row)
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 14)
		row.add_child(h)
		var cv = CardView.new()
		cv.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cv.compact = true
		cv.custom_minimum_size = Vector2(64, 90)
		cv.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		cv.setup(card, _texture_for(card))
		cv.tooltip_text = ""
		h.add_child(cv)
		var txt := VBoxContainer.new()
		txt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		txt.alignment = BoxContainer.ALIGNMENT_CENTER
		txt.add_theme_constant_override("separation", 2)
		h.add_child(txt)
		var name_l := _label(c[1], 17, Color("#ff8a80") if D.rank_of(card) == D.eater else D.TEXT)
		name_l.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		txt.add_child(name_l)
		txt.add_child(_rules_text(c[2], 15))
	for s in r["after"]:
		_rules_section(rules_body, s[0], s[1])


## Options : langue, son, taille des cartes de la main, plein écran (réglages gardés dans tock.cfg).
func _build_options_overlay() -> void:
	options_overlay = _overlay_base()
	var cc := CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	options_overlay.add_child(cc)
	var p := PanelContainer.new()
	p.custom_minimum_size = Vector2(460, 0)
	p.add_theme_stylebox_override("panel", _window_style())
	cc.add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	p.add_child(v)
	var head := HBoxContainer.new()
	v.add_child(head)
	head.add_child(_label("Options", 22, D.GOLD_LIGHT))
	head.add_child(_spacer())
	head.add_child(_button("Fermer", func(): options_overlay.visible = false))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 24)
	grid.add_theme_constant_override("v_separation", 12)
	v.add_child(grid)
	grid.add_child(_label("Langue", 16))
	opt_lang = OptionButton.new()
	opt_lang.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED # chaque langue dans sa langue
	for k in L.LANGS:
		opt_lang.add_item(L.LANGS[k])
	opt_lang.item_selected.connect(func(idx): _apply_lang(L.LANGS.keys()[idx]))
	grid.add_child(opt_lang)
	grid.add_child(_label("Son", 16))
	opt_sound = CheckButton.new()
	opt_sound.toggled.connect(func(on):
		if on != sound_on:
			_toggle_sound())
	grid.add_child(opt_sound)
	grid.add_child(_label("Taille des cartes de la main", 16))
	opt_cards = OptionButton.new()
	for c in CARD_SIZES:
		opt_cards.add_item(str(c[1]))
	opt_cards.item_selected.connect(func(idx):
		card_size = idx
		_save_config()
		_fit_scale())
	grid.add_child(opt_cards)
	grid.add_child(_label("Plein écran", 16))
	opt_full = CheckButton.new()
	opt_full.toggled.connect(func(on):
		if on != fullscreen:
			_toggle_fullscreen())
	grid.add_child(opt_full)
	add_child(options_overlay)


func _show_options() -> void:
	opt_lang.select(maxi(0, L.LANGS.keys().find(L.lang)))
	opt_sound.set_pressed_no_signal(sound_on)
	opt_cards.select(card_size)
	opt_full.set_pressed_no_signal(fullscreen)
	options_overlay.visible = true


## Change la langue : interface (traduite par Godot), règles, images des cartes et textes composés.
func _apply_lang(l: String) -> void:
	if l == L.lang:
		return
	lang = l
	_save_config()
	L.set_lang(l, Host.find_web_root())
	if rules_overlay.visible:
		_fill_rules()
	# Images de la langue : on les recharge (les cartes dessinées par le jeu suivent toutes seules).
	card_textures.clear()
	cards_base = ""
	_load_local_card_images()
	_load_server_card_images()
	_render_conn()
	_render()


## Confirmation avant de quitter quand ce jeu héberge : les parties s'arrêtent pour tout le monde.
func _build_quit_overlay() -> void:
	quit_overlay = _overlay_base()
	var cc := CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	quit_overlay.add_child(cc)
	var p := PanelContainer.new()
	p.custom_minimum_size = Vector2(420, 0)
	p.add_theme_stylebox_override("panel", _window_style())
	cc.add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	p.add_child(v)
	var title := _label("Quitter le jeu ?", 30, D.GOLD_LIGHT)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(title)
	var sub := _label("Ce jeu héberge des parties : en le quittant, elles s'arrêtent pour tous les joueurs.", 15, D.MUTED)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(sub)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 8)
	row.add_child(_button("Quitter le jeu", func(): get_tree().quit(), true))
	row.add_child(_button("Annuler", func(): quit_overlay.visible = false))
	v.add_child(row)
	add_child(quit_overlay)


func _on_quit_game() -> void:
	if Host.is_running():
		quit_overlay.visible = true
	else:
		get_tree().quit()


func _show_rules() -> void:
	# Fenêtre à la hauteur de l'écran (moins une marge), contenu refait, défilement en haut.
	rules_panel.custom_minimum_size = Vector2(860, maxf(420.0, get_viewport().get_visible_rect().size.y - 70.0))
	_fill_rules()
	rules_scroll.scroll_vertical = 0
	rules_overlay.visible = true


func _show_screen(which: String) -> void:
	if which == screen:
		return
	screen = which
	for k in screens:
		screens[k].visible = k == which


## Petite notification en haut au centre (dans la barre du haut, sans cacher le plateau).
func _toast(text: String, error := false) -> void:
	for old in toasts.get_children():
		if old.has_meta("text") and old.get_meta("text") == text and not old.is_queued_for_deletion():
			return
	var p := PanelContainer.new()
	p.set_meta("text", text)
	var sb := _sb(Color("#10291f"), 12, Color(1, 1, 1, 0.16), 1)
	sb.shadow_color = Color(0, 0, 0, 0.4)
	sb.shadow_size = 10
	sb.shadow_offset = Vector2(0, 3)
	sb.content_margin_left = 12
	sb.content_margin_right = 16
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	p.add_theme_stylebox_override("panel", sb)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(row)
	var dot := _label("●", 14, D.DANGER if error else D.GOLD)
	dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(dot)
	var l := _label(text, 15)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var w := get_theme_default_font().get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
	l.custom_minimum_size = Vector2(minf(w + 4.0, 330.0), 0)
	row.add_child(l)
	toasts.add_child(p)
	p.modulate.a = 0.0
	var tw := p.create_tween()
	tw.tween_property(p, "modulate:a", 1.0, 0.15)
	tw.tween_interval(3.6 if error else 2.6)
	tw.tween_property(p, "modulate:a", 0.0, 0.3)
	tw.tween_callback(p.queue_free)


# ============================================================================ réseau
func _on_connected() -> void:
	connected = true
	_render_conn()
	Net.send_msg({"t": "hello", "clientId": client_id, "name": player_name})


func _on_disconnected() -> void:
	connected = false
	_render_conn()


func _on_message(msg: Dictionary) -> void:
	match str(msg.get("t", "")):
		"welcome":
			client_id = str(msg.get("clientId", client_id))
			_save_config()
			if msg.get("roomCode") == null:
				room = {}
				game = {}
				me = {}
				_render()
				if autotest and pending.is_empty() and not started_game:
					if autotest_join != "":
						Net.send_msg({"t": "join", "code": autotest_join, "name": player_name})
					elif not autotest_host:
						Net.send_msg({"t": "create", "name": player_name})
			if not pending.is_empty():
				Net.send_msg(pending)
				pending = {}
		"server_info":
			server_info = {"publicUrl": msg.get("publicUrl"), "lanUrls": msg.get("lanUrls", [])}
			if screen == "lobby":
				_render_invite()
		"state":
			_enqueue(msg)
		"chat":
			chat_msgs.append(msg.get("message", {}))
			if chat_msgs.size() > 80:
				chat_msgs.pop_front()
			_render_chat()
		"chat_history":
			var h = msg.get("messages")
			chat_msgs = h if h is Array else []
			_render_chat()
		"error":
			sent_act_version = -1
			var t := str(msg.get("message", "Erreur"))
			_toast(L.tm(msg.get("m")) if msg.get("m") is Dictionary else L.tm(t), true)
			if autotest:
				print("[autotest] erreur serveur : ", t)
		"left":
			room = {}
			game = {}
			me = {}
			chat_msgs = []
			_forget_sent()
			_render()
			if autotest and restarted and not finishing:
				started_game = false
				Net.send_msg({"t": "create", "name": player_name})


func _enqueue(msg: Dictionary) -> void:
	queue.append(msg)
	if not processing:
		_process_queue()


func _process_queue() -> void:
	processing = true
	while not queue.is_empty():
		var msg: Dictionary = queue.pop_front()
		var prev := game
		var prev_code := str(room.get("code", ""))
		var r = msg.get("room")
		room = r if r is Dictionary else {}
		D.eater = "K" if str(room.get("options", {}).get("eater", "7")) == "K" else "7" # le 7 ou le Roi mange tout
		var m = msg.get("me")
		me = m if m is Dictionary else {}
		board.set_view(_seat() if _seat() >= 0 else 0)
		var g = msg.get("game")
		if g is Dictionary:
			g["pawns"] = D.to_int_grid(g.get("pawns"))
			g["fresh"] = D.to_bool_grid(g.get("fresh"))
			# Nouvelle partie (autre salon, revanche, partie relancée après « Quitter ») : les numéros de donne
			# et de version repartent de zéro, donc on oublie ce qui a été envoyé dans la partie d'avant.
			if prev.is_empty() or str(room.get("code", "")) != prev_code or int(g.get("version", 0)) < int(prev.get("version", 0)):
				_forget_sent()
			var events: Array = g.get("events", [])
			var animate: bool = not prev.is_empty() and int(g.get("version", 0)) == int(prev.get("version", -9)) + 1 \
				and not events.is_empty() and queue.size() < 4 and screen == "game"
			if animate:
				busy = true
				board.set_marks({})
				if board.play(events, g["pawns"], g["fresh"]):
					await board.animation_done
			else:
				board.set_pawns(g["pawns"], g["fresh"])
			game = g
		else:
			game = {}
		busy = false
		_after_state(prev)
		_render()
		if autotest:
			_autotest_step()
	processing = false


func _forget_sent() -> void:
	sent_exchange_deal = -1
	sent_act_version = -1
	game_serial += 1


## La partie a bougé : on oublie la carte et le pion choisis… sauf pendant l'échange, où les quatre joueurs
## choisissent en même temps. Quand un autre joueur (ou un bot) donne sa carte, ma main ne change pas : la
## carte que je suis en train de choisir reste choisie jusqu'à ce que je la donne.
func _update_selection(prev: Dictionary) -> void:
	var deal := _int(game.get("dealNo"))
	var still_exchanging: bool = not prev.is_empty() and prev.get("phase") == "exchange" and game.get("phase") == "exchange" \
		and _int(prev.get("dealNo")) == deal and not me.is_empty() and me.get("exchangeCard") == null and sent_exchange_deal != deal
	if not still_exchanging or not (me.get("hand", []) as Array).has(sel_card):
		sel_card = ""
	sel_pawn = ""
	hover_pawn = ""
	hover_target = ""


func _after_state(prev: Dictionary) -> void:
	if game.is_empty():
		return
	if prev.is_empty() or int(prev.get("version", -1)) != int(game.get("version", -2)):
		_update_selection(prev)
	var seat := _seat()
	var my_turn_now: bool = seat >= 0 and game.get("phase") == "play" and _int(game.get("turn")) == seat
	var my_turn_before: bool = not prev.is_empty() and prev.get("phase") == "play" and _int(prev.get("turn")) == seat
	# Nouvelle donne : qui commencera (il change quand le paquet est rebattu) et paquet rebattu.
	var deal := _int(game.get("dealNo"))
	if game.get("phase") == "exchange" and (prev.is_empty() or _int(prev.get("dealNo")) != deal):
		var n := _int(game.get("cardsThisDeal"))
		var fresh_deck: bool = _int(game.get("deckCount")) + D.SEATS * n == int(game.get("deckSize", 52))
		var title := _t("Première donne") if deal == 1 else (_t("Paquet rebattu") if fresh_deck else _t("Nouvelle donne"))
		var first := _starter()
		board.show_banner(title, _t("{0} cartes · tu commences", [n]) if first == seat else _t("{0} cartes · {1} commence", [n, _seat_name(first)]))
		if tour_dir != "" and not tour_done.has("4a-nouvelle-donne"):
			_tour_later("4a-nouvelle-donne", 0.5)
	var got := ""
	if not prev.is_empty() and prev.get("phase") == "exchange" and game.get("phase") == "play" and me.get("received") != null:
		got = _t("{0} t'a donné : {1}", [_seat_name(D.partner_of(seat)), D.card_name(str(me["received"]))])
	if my_turn_now and not my_turn_before:
		board.show_banner(_t("À toi de jouer !"), got)
		sound.play("turn")
		DisplayServer.window_request_attention()
	elif got != "":
		board.show_banner(_t("Carte reçue"), got)
	# Joker joué : la carte piochée, et le choix de rejouer tout de suite ou plus tard.
	if my_turn_now and game.get("replay", false):
		for ev in game.get("events", []):
			if ev.get("type") == "draw" and _int(ev.get("seat")) == seat:
				var drawn_name := D.card_name(str(me["drawn"])) if me.get("drawn") != null else _t("paquet vide")
				board.show_banner(_t("Joker : tu pioches"), _t("{0} · rejoue tout de suite ou plus tard", [drawn_name]))
				sound.play("turn")
	if game.get("phase") == "over" and not prev.is_empty() and prev.get("phase") != "over":
		sound.play("win")


# ============================================================================ utilitaires
func _int(v) -> int:
	return int(v) if v != null else -1


## Joueur qui commence la donne en cours (à gauche du donneur ; il change quand le paquet est rebattu).
func _starter() -> int:
	return (_int(game.get("dealer")) + 1) % D.SEATS


func _seat() -> int:
	return _int(room.get("yourSeat")) if not room.is_empty() else -1


func _seat_name(s: int) -> String:
	var seats: Array = room.get("seats", [])
	if s >= 0 and s < seats.size():
		var n := str(seats[s].get("name", ""))
		if n != "":
			return n
	return _t(D.SEAT_NAMES[s]) if s >= 0 else "?"


## Phrase dans la langue choisie ({0}, {1}… remplacés par les valeurs).
func _t(s: String, args := []) -> String:
	return L.t(s, args)


## Texte doré de la ligne d'aide.
func _gold(s: String) -> String:
	return "[color=#ffdf8a]%s[/color]" % s


## Noms des joueurs à la place des {pN} d'un message du serveur.
func _names(text: String) -> String:
	var out := text
	for s in D.SEATS:
		out = out.replace("{p%d}" % s, _seat_name(s))
	return out


func _who(s: int) -> String:
	return "[color=#%s][b]%s[/b][/color]" % [Color(D.SEAT_LIGHT[s]).to_html(false), _seat_name(s).replace("[", "(")]


func _is_my_turn() -> bool:
	return not game.is_empty() and game.get("phase") == "play" and _int(game.get("turn")) == _seat() and _seat() >= 0 and not busy


func _actions() -> Array:
	if not _is_my_turn():
		return []
	var a = me.get("actions")
	return a if a is Array else []


func _ref(p) -> String:
	return D.ref_str(p)


## Valet qui échange deux de ses propres pions (option de la table) : rien ne bouge, ça revient à passer. Il se
## joue par un bouton, pas en cliquant sur les pions (un clic pour changer de pion jouerait le Valet pour rien).
func _is_own_swap(a: Dictionary) -> bool:
	return a.get("type") == "swap" and int(a["with"][0]) == int(a["pawn"][0])


## Coups jouables sur le plateau avec la carte choisie (ou la suite d'un 7).
func _choices() -> Array:
	var acts := _actions()
	if acts.is_empty():
		return []
	if game.get("seven") != null:
		return acts.filter(func(a): return a.get("type") == "seven")
	if sel_card == "":
		return []
	return acts.filter(func(a): return a.get("card") == sel_card and a.get("type") != "discard" and not _is_own_swap(a))


## Coups possibles d'un pion parmi `ch` (pour un pion de l'enclos : la sortie).
func _pawn_choices(ch: Array, r: String) -> Array:
	var parts := r.split(".")
	if parts.size() != 2:
		return []
	var s := int(parts[0])
	if int(game["pawns"][s][int(parts[1])]) == D.BASE:
		return ch.filter(func(a): return a.get("type") == "enter" and int(a["pawn"][0]) == s)
	return ch.filter(func(a): return a.get("pawn") != null and a.get("type") != "enter" and _ref(a["pawn"]) == r)


func _texture_for(card: String) -> Texture2D:
	var key := card.to_upper()
	var r := D.rank_of(card).to_upper()
	# Règle classique (le Roi mange tout) : images 7H-classique / 7-classique et KH-mangeur / K-mangeur ; sans
	# elles, le 7 et le Roi sont dessinés par le jeu (les images habituelles disent l'inverse).
	if D.eater == "K" and (r == "7" or r == "K"):
		var variant := "CLASSIQUE" if r == "7" else "MANGEUR"
		for k in [key + "-" + variant, r + "-" + variant]:
			if card_textures.has(k):
				return card_textures[k]
		return null
	if card_textures.has(key):
		return card_textures[key]
	if card_textures.has(r):
		return card_textures[r]
	return null


# ============================================================================ actions du joueur
func _player_name_or_warn(why: String) -> String:
	var n := home_name.text.strip_edges()
	if n == "":
		_toast(why, true)
		home_name.grab_focus()
		return ""
	player_name = n
	_save_config()
	return n


## Envoie `msg` au serveur `url`, en s'y connectant d'abord si besoin.
func _send_to(url: String, msg: Dictionary) -> void:
	if Net.is_open() and Net.url == url:
		Net.send_msg(msg)
		return
	pending = msg
	pending_since = Time.get_ticks_msec()
	connected = false
	Net.connect_to(url)
	_load_server_card_images()
	_render_conn()


func _on_host() -> void:
	var n := player_name if autotest else _player_name_or_warn(_t("Entre ton nom pour créer une partie."))
	if n == "":
		return
	if not Host.is_running():
		var err: Error = Host.start(Host.preferred_port)
		if err != OK:
			_toast(_t("Impossible d'héberger : aucun port libre entre {0} et {1}.", [Host.preferred_port, Host.preferred_port + Host.PORT_TRIES - 1]), true)
			return
		if Host.web_root == "":
			_toast(_t("Client web introuvable : seuls les joueurs Godot pourront te rejoindre."), true)
	if want_tunnel and Host.tunnel_state != "starting" and Host.tunnel_state != "ready":
		Host.start_tunnel()
	_send_to(Host.local_ws_url(), {"t": "create", "name": n})


func _on_stop_hosting() -> void:
	var was_local := _is_local_host()
	Host.stop()
	if was_local:
		connected = false
		Net.connect_to(server_url)
		_load_server_card_images()
	_render()


func _on_tunnel_toggled(on: bool) -> void:
	want_tunnel = on
	_save_config()
	if Host.is_running():
		if on:
			Host.start_tunnel()
		else:
			Host.stop_tunnel()


func _on_open_tunnel() -> void:
	want_tunnel = true
	home_tunnel.set_pressed_no_signal(true)
	_save_config()
	Host.start_tunnel()


func _on_host_changed() -> void:
	_render_conn()
	if screen == "lobby":
		_render_invite()


func _is_local_host() -> bool:
	return Host.is_running() and Net.url == Host.local_ws_url()


func _on_create() -> void:
	var n := _player_name_or_warn(_t("Entre ton nom pour créer une partie."))
	if n == "":
		return
	_on_server_changed()
	_send_to(server_url, {"t": "create", "name": n})


func _on_join() -> void:
	var n := _player_name_or_warn(_t("Entre ton nom pour rejoindre une partie."))
	if n == "":
		return
	_on_server_changed()
	var code := home_code.text.strip_edges().to_upper()
	if code.length() < 4:
		_toast(_t("Entre le code de la partie (5 caractères), ou colle le lien reçu."), true)
		home_code.grab_focus()
		return
	_send_to(server_url, {"t": "join", "code": code, "name": n})


func _on_code_changed(t: String) -> void:
	if t.contains("://") or t.contains(".") or t.contains("?"):
		# Lien d'invitation collé dans la case du code : on récupère l'adresse et le code.
		var addr := D.parse_address(t)
		if str(addr["ws"]) != "":
			home_server.text = str(addr["ws"])
		home_code.text = str(addr["code"]).substr(0, 5)
		home_code.caret_column = home_code.text.length()
		return
	var up := ""
	for ch in t.to_upper():
		if ch in "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789":
			up += ch
	up = up.substr(0, 5)
	if up != t:
		var caret := home_code.caret_column
		home_code.text = up
		home_code.caret_column = mini(caret, up.length())


func _on_server_changed() -> void:
	var raw := home_server.text.strip_edges()
	if raw == "":
		home_server.text = server_url
		return
	var addr := D.parse_address(raw)
	if str(addr["code"]) != "":
		home_code.text = str(addr["code"]).substr(0, 5)
	var u := str(addr["ws"])
	if u == "":
		return
	home_server.text = u
	if u == server_url and Net.url == u:
		return
	server_url = u
	_save_config()
	if pending.is_empty() and not _is_local_host():
		connected = false
		Net.connect_to(server_url)
		_load_server_card_images()
		_render_conn()


func _copy_code() -> void:
	_copy_text(str(room.get("code", "")), "Code")


func _copy_text(text: String, what: String) -> void:
	if text == "":
		return
	DisplayServer.clipboard_set(text)
	_toast(_t("{0} copié !", [_t(what)]))


func _toggle_fullscreen() -> void:
	_set_fullscreen(not fullscreen)
	_save_config()


func _set_fullscreen(on: bool) -> void:
	fullscreen = on
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if on else DisplayServer.WINDOW_MODE_WINDOWED)
	# Plein écran : dans les options (et touche F11).
	if opt_full != null:
		opt_full.set_pressed_no_signal(on)


func _on_leave_game() -> void:
	Net.send_msg({"t": "leave"})


func _set_tab(t: String) -> void:
	chat_tab = t
	log_text.visible = t == "log"
	chat_text.visible = t == "chat"
	chat_row_game.visible = t == "chat"
	tab_log_btn.set_pressed_no_signal(t == "log")
	tab_chat_btn.set_pressed_no_signal(t == "chat")


func _on_card_clicked(card: String) -> void:
	if game.is_empty() or _seat() < 0 or busy:
		return
	if game.get("phase") == "exchange":
		if me.get("exchangeCard") != null or sent_exchange_deal == _int(game.get("dealNo")):
			return
		sel_card = "" if sel_card == card else card
		_render_game()
		return
	if not _is_my_turn() or game.get("seven") != null:
		return
	var acts := _actions()
	if not acts.is_empty() and acts[0].get("type") == "discard":
		sel_card = "" if sel_card == card else card
		_render_game()
		return
	if not acts.any(func(a): return a.get("card") == card):
		_toast(_t("Cette carte ne peut pas être jouée maintenant."))
		return
	sel_card = "" if sel_card == card else card
	sel_pawn = ""
	_render_game()


func _on_pawn_clicked(s: int, i: int) -> void:
	if not _is_my_turn():
		return
	var ch := _choices()
	if ch.is_empty():
		if game.get("seven") == null and sel_card == "":
			_toast(_t("Choisis d'abord une carte."))
		return
	var r := "%d.%d" % [s, i]
	if sel_pawn != "":
		for a in ch:
			if a.get("type") == "swap" and _ref(a["pawn"]) == sel_pawn and _ref(a["with"]) == r:
				_act(a)
				return
	var mine := _pawn_choices(ch, r)
	if mine.is_empty() or sel_pawn == r:
		# Pion qui ne peut pas bouger, ou pion déjà choisi : on le relâche.
		if sel_pawn != "":
			sel_pawn = ""
			_render_game()
		return
	# Un seul coup possible : il est joué tout de suite. Mais si on regardait les trajets d'un autre pion,
	# cliquer celui-ci montre d'abord les siens (on joue ensuite en cliquant sa case d'arrivée).
	if sel_pawn == "" and mine.size() == 1 and mine[0].get("type") != "swap":
		_act(mine[0])
		return
	sel_pawn = r
	_render_game()


func _on_target_clicked(key: String) -> void:
	for a in _actions():
		if a.get("key") == key:
			_act(a)
			return


func _on_board_hover(pawn_ref: String, target_key: String) -> void:
	hover_pawn = pawn_ref
	hover_target = target_key
	_render_marks()


func _act(a: Dictionary) -> void:
	if game.is_empty() or sent_act_version == int(game.get("version", -1)):
		return
	sent_act_version = int(game.get("version", -1))
	sel_card = ""
	sel_pawn = ""
	hover_pawn = ""
	hover_target = ""
	Net.send_msg({"t": "act", "key": a["key"]})
	_render_game()


func _give_card(card: String) -> void:
	sent_exchange_deal = _int(game.get("dealNo"))
	sel_card = ""
	Net.send_msg({"t": "exchange", "card": card})
	_render_game()


# ============================================================================ rendu
func _render() -> void:
	var target := "home"
	if not room.is_empty():
		target = "lobby" if room.get("status") == "lobby" else "game"
	_show_screen(target)
	# La fenêtre de fin de partie est posée au-dessus de tous les écrans : hors de la partie (retour au salon,
	# partie quittée), elle doit disparaître avec elle.
	if target != "game":
		win_overlay.visible = false
	match target:
		"home":
			_render_conn()
		"lobby":
			_render_lobby()
		"game":
			_render_game()
	_render_chat()


func _render_conn() -> void:
	if conn_label == null:
		return
	var url := Net.url if Net.url != "" else server_url
	var where := _short_host(url)
	if connected:
		conn_label.text = _t("● Connecté à {0}", [where])
		conn_label.add_theme_color_override("font_color", Color("#5fd39a"))
	elif not pending.is_empty():
		conn_label.text = _t("● Connexion à {0}…", [where])
		conn_label.add_theme_color_override("font_color", D.GOLD_LIGHT)
	elif url.contains("://127.0.0.1:") or url.contains("://localhost:"):
		conn_label.text = "● Aucun serveur sur cet ordinateur"
		conn_label.add_theme_color_override("font_color", D.MUTED)
	else:
		conn_label.text = _t("● Serveur injoignable : {0}", [where])
		conn_label.add_theme_color_override("font_color", D.DANGER)
	conn_label.tooltip_text = url
	btn_host.text = "Créer une autre partie (hébergée ici)" if Host.is_running() else "Héberger une partie"
	home_host_row.visible = Host.is_running()
	if Host.is_running():
		var t := _t("Ce jeu héberge (port {0})", [Host.port])
		match Host.tunnel_state:
			"starting":
				t += " · " + _t("ouverture de l'accès Internet…")
			"waiting":
				t += " · " + L.translate_composed(Host.tunnel_error) + " " + _t("Nouvel essai dans {0} s", [Host.tunnel_retry_in])
			"ready":
				t += " · " + _t("Internet : {0}", [Host.public_url])
			"missing", "failed":
				t += " · " + L.translate_composed(Host.tunnel_error)
		home_host_label.text = t + ". " + _t("Garde le jeu ouvert pendant la partie.")


static func _short_host(url: String) -> String:
	var s := url.replace("wss://", "").replace("ws://", "")
	if s.ends_with("/ws"):
		s = s.substr(0, s.length() - 3)
	if s.begins_with("127.0.0.1:") or s.begins_with("localhost:"):
		s = L.t("cet ordinateur ({0})", [s.get_slice(":", 1)])
	return s if s.length() <= 34 else s.substr(0, 31) + "…"


## Vrai si ce qu'un conteneur doit afficher n'a pas changé depuis la dernière fois (sinon, retient la nouvelle
## version). On ne le redessine alors pas : un état reçu pendant un clic (un autre joueur qui donne sa carte,
## par exemple) ne détruit plus le bouton entre l'appui et le relâchement, ce qui faisait perdre le clic.
func _same_sig(node: Node, sig: String) -> bool:
	if node.get_child_count() > 0 and str(node.get_meta("sig", "")) == sig:
		return true
	node.set_meta("sig", sig)
	return false


func _set_text(c: Control, text: String) -> void:
	if c.get("text") != text:
		c.set("text", text)


func _clear(node: Node) -> void:
	for c in node.get_children():
		node.remove_child(c)
		c.queue_free()


func _render_seats(seats: Array, host: bool) -> void:
	_clear(lobby_seats)
	for s in [0, 2, 1, 3]:
		var st: Dictionary = seats[s]
		var kind := str(st.get("kind", "empty"))
		var col: Color = D.SEAT_MAIN[s]
		var panel := PanelContainer.new()
		panel.custom_minimum_size = Vector2(0, 96)
		panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var you: bool = st.get("isYou", false)
		var sb := _sb(Color(col, 0.08 if kind == "empty" else 0.2), 14, D.GOLD if you else Color(col, 0.6), 3 if you else 2)
		sb.set_content_margin_all(10)
		panel.add_theme_stylebox_override("panel", sb)
		var v := VBoxContainer.new()
		panel.add_child(v)
		var top := HBoxContainer.new()
		v.add_child(top)
		top.add_child(_label("● " + _t(D.SEAT_NAMES[s]), 15, col))
		top.add_child(_spacer())
		top.add_child(_label(_t("Équipe {0}", [_t(D.TEAM_NAMES[D.team_of(s)])]), 12, D.MUTED))
		var btns := HBoxContainer.new()
		if kind == "empty":
			v.add_child(_label("Place libre", 17, D.MUTED))
			if _seat() != s:
				btns.add_child(_button("S'asseoir ici", func(): Net.send_msg({"t": "sit", "seat": s})))
			if host:
				btns.add_child(_button("+ Bot", func(): Net.send_msg({"t": "add_bot", "seat": s})))
		else:
			var tags := []
			if you:
				tags.append(_t("toi"))
			if st.get("isHost", false):
				tags.append(_t("hôte"))
			if kind == "bot":
				tags.append(_t("bot {0}", [_t(str(st.get("level", "moyen")))]))
			if kind == "human" and not st.get("connected", true):
				tags.append(_t("déconnecté"))
			var txt := str(st.get("name", ""))
			if not tags.is_empty():
				txt += "  (" + ", ".join(PackedStringArray(tags)) + ")"
			v.add_child(_label(txt, 19))
			if host and kind == "bot":
				# Un clic passe au niveau suivant : facile → moyen → fort.
				var lvl := str(st.get("level", "moyen"))
				var nxt: String = BOT_LEVELS[(BOT_LEVELS.find(lvl) + 1) % BOT_LEVELS.size()]
				var lb := _button(_t("Niveau : {0}", [_t(lvl)]), func(): Net.send_msg({"t": "bot_level", "seat": s, "level": nxt}))
				lb.tooltip_text = "Facile : se trompe souvent. Moyen : se trompe parfois. Fort : joue toujours le meilleur coup qu'il voit.\nUn bot ne voit que ses propres cartes et le plateau, jamais les tiennes."
				btns.add_child(lb)
			if host and not you:
				btns.add_child(_button("Retirer", func(): Net.send_msg({"t": "clear_seat", "seat": s})))
		v.add_child(btns)
		lobby_seats.add_child(panel)


func _render_lobby() -> void:
	lobby_code.text = str(room.get("code", ""))
	var host: bool = room.get("youAreHost", false)
	var seats: Array = room.get("seats", [])
	# Places : redessinées seulement si elles changent (un clic en cours sur « + Bot » n'est pas perdu).
	if not _same_sig(lobby_seats, str([seats, host, _seat()])):
		_render_seats(seats, host)

	# Règles de la table : contrôles créés une fois (les recréer à chaque message fermerait les menus ouverts).
	var o: Dictionary = room.get("options", {})
	var eats: bool = o.get("sevenEatsTeam", true)
	var one_card := str(o.get("blockedHand", "all")) == "one"
	var five := str(o.get("dealMode", "classic")) == "five"
	var king := str(o.get("eater", "7")) == "K"
	opt_eater.select(1 if king else 0)
	# L'aide décrit la règle choisie (phrases entières : traduites telles quelles).
	if king:
		opt_eater.tooltip_text = "Règle classique : le Roi mange tous les pions qu'il dépasse.\nLe 7 se divise toujours entre tes pions, mais ne mange qu'à l'arrivée de chaque pion."
		opt_eats.text = "Le Roi mange aussi les pions de ton équipe"
		opt_eats.tooltip_text = "Décoché : le Roi ne mange que les adversaires qu'il croise."
	else:
		opt_eater.tooltip_text = "Variante de la table : le 7 mange tous les pions qu'il dépasse, et se divise entre tes pions.\nLe Roi ne mange qu'à son arrivée."
		opt_eats.text = "Le 7 mange aussi les pions de ton équipe"
		opt_eats.tooltip_text = "Décoché : le 7 ne mange que les adversaires qu'il croise."
	opt_eats.set_pressed_no_signal(eats)
	opt_blocked.select(0 if one_card else 1)
	opt_deal.select(0 if five else 1)
	opt_jokers.set_pressed_no_signal(bool(o.get("jokers", false)))
	opt_swap_own.set_pressed_no_signal(bool(o.get("swapOwn", false)))
	for c in [opt_eater, opt_eats, opt_blocked, opt_deal, opt_jokers, opt_swap_own]:
		c.disabled = not host
	opt_note.visible = not host

	var free := 0
	for st2 in seats:
		if st2.get("kind") == "empty":
			free += 1
	btn_start.visible = host
	if host:
		if free > 1:
			lobby_hint.text = _t("{0} places libres : elles seront prises par des bots de niveau moyen.", [free])
		elif free == 1:
			lobby_hint.text = _t("1 place libre : elle sera prise par un bot de niveau moyen.")
		else:
			lobby_hint.text = _t("Tout le monde est là !")
	else:
		lobby_hint.text = _t("En attente du lancement de la partie par l'hôte…")
	var spect: Array = room.get("spectators", [])
	if not spect.is_empty():
		lobby_hint.text += " " + _t("Spectateurs : {0}.", [", ".join(PackedStringArray(spect))])
	_render_invite()


## Liens à donner aux amis : tunnel cloudflared, sinon réseau local, sinon l'adresse du serveur.
func _invite_base() -> String:
	var pub = server_info.get("publicUrl")
	if pub != null and str(pub) != "":
		return str(pub).trim_suffix("/")
	var lan: Array = server_info.get("lanUrls", [])
	var local := Net.url.contains("://127.0.0.1:") or Net.url.contains("://localhost:")
	if local and not lan.is_empty():
		return str(lan[0])
	return _http_base()


func _render_invite() -> void:
	if invite_web == null or room.is_empty():
		return
	var base := _invite_base()
	var code := str(room.get("code", ""))
	# Textes réécrits seulement s'ils changent : sinon l'arrivée d'un joueur effacerait la sélection en cours.
	_set_text(invite_web, "%s/?room=%s" % [base, code])
	_set_text(invite_godot, base.replace("https://", "wss://").replace("http://", "ws://") + "/ws")
	var pub = server_info.get("publicUrl")
	var hosting := _is_local_host()
	var local := Net.url.contains("://127.0.0.1:") or Net.url.contains("://localhost:")
	var t := ""
	if pub != null and str(pub) != "":
		t = _t("Lien Internet (tunnel cloudflared) : il marche tant que ce jeu reste ouvert, et change à chaque lancement.") if hosting \
			else _t("Lien Internet (tunnel cloudflared) : il marche tant que le serveur reste ouvert, et change à chaque lancement.")
	elif hosting and Host.tunnel_state == "starting":
		t = _t("Ouverture de l'accès Internet (Cloudflare peut mettre jusqu'à une minute)… En attendant, ce lien marche pour les joueurs sur le même Wi-Fi.")
	elif hosting and Host.tunnel_state == "waiting":
		t = L.translate_composed(Host.tunnel_error) + " " + _t("Nouvel essai automatique dans {0} s. En attendant, ce lien marche pour les joueurs sur le même Wi-Fi.", [Host.tunnel_retry_in])
	elif hosting and (Host.tunnel_state == "missing" or Host.tunnel_state == "failed"):
		t = L.translate_composed(Host.tunnel_error) + " " + _t("En attendant, ce lien marche pour les joueurs sur le même Wi-Fi.")
	elif local and not (server_info.get("lanUrls", []) as Array).is_empty():
		t = _t("Ce lien marche pour les joueurs sur le même Wi-Fi. Pour jouer par Internet, ouvre l'accès Internet.") if hosting else _t("Ce lien marche pour les joueurs sur le même Wi-Fi.")
	elif local:
		t = _t("Aucun réseau local détecté : ouvre l'accès Internet pour inviter des amis.") if hosting else ""
	t += " " + _t("Avec Godot : colle le lien (ou l'adresse) dans « Rejoindre une partie », avec le code {0}.", [code])
	_set_text(invite_hint, t.strip_edges())
	invite_tunnel_btn.visible = hosting and (pub == null or str(pub) == "")
	invite_tunnel_btn.disabled = Host.tunnel_state == "starting"
	match Host.tunnel_state:
		"starting":
			invite_tunnel_btn.text = "Ouverture…"
		"waiting", "failed":
			invite_tunnel_btn.text = "Réessayer maintenant"
		_:
			invite_tunnel_btn.text = "Ouvrir l'accès Internet"


func _render_game() -> void:
	if game.is_empty() or room.is_empty():
		return
	game_code.text = str(room.get("code", ""))
	game_deal.text = _t("Donne n°{0} · {1} cartes", [_int(game.get("dealNo")), _int(game.get("cardsThisDeal"))])
	var seats: Array = room.get("seats", [])
	var names := []
	var subs := []
	var controlled: Array = game.get("controlled", [0, 1, 2, 3])
	for s in D.SEATS:
		var st: Dictionary = seats[s]
		names.append(str(st.get("name", "")))
		var sub := ""
		if st.get("kind") == "human" and not st.get("connected", true):
			sub = _t("pilote auto") if st.get("autopilot", false) else _t("déconnecté")
		elif int(controlled[s]) != s:
			sub = _t("joue {0}", [_t(D.SEAT_NAMES[int(controlled[s])])])
		elif game.get("phase") == "exchange" and s == _starter():
			sub = _t("commence")
		subs.append(sub)
	board.set_info(names, subs, _int(game.get("turn")) if game.get("phase") == "play" else -1)
	var lp = game.get("lastPlay")
	var sv = game.get("seven")
	if lp is Dictionary:
		board.set_center(str(lp["card"]), int(lp["seat"]), int(sv["remaining"]) if sv is Dictionary else 0, _texture_for(str(lp["card"])))
	else:
		board.set_center("", -1, 0, null)
	_render_players()
	_render_log()
	_render_hand()
	_render_prompt()
	_render_marks()
	_render_win()


func _render_players() -> void:
	_clear(players_box)
	var seats: Array = room.get("seats", [])
	var counts: Array = game.get("handCounts", [0, 0, 0, 0])
	var exchanged: Array = game.get("exchanged", [false, false, false, false])
	for team in [0, 1]:
		players_box.add_child(_label(_t("Équipe {0}", [_t(D.TEAM_NAMES[team])]).to_upper(), 12, D.MUTED))
		for s in [team, team + 2]:
			var st: Dictionary = seats[s]
			var row := PanelContainer.new()
			var active: bool = game.get("phase") == "play" and _int(game.get("turn")) == s
			var sb := _sb(Color(D.GOLD, 0.14) if active else Color(1, 1, 1, 0.05), 10, D.GOLD if active else Color(0, 0, 0, 0), 1 if active else 0)
			sb.set_content_margin_all(7)
			row.add_theme_stylebox_override("panel", sb)
			# Deux lignes : le nom, puis « bot moyen · 2 cartes · maison 1/4 » (sur une seule ligne,
			# un nom un peu long avec son niveau de bot était coupé).
			var h := HBoxContainer.new()
			h.add_theme_constant_override("separation", 8)
			row.add_child(h)
			var dot := _label("●", 16, D.SEAT_MAIN[s])
			dot.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			h.add_child(dot)
			var col := VBoxContainer.new()
			col.add_theme_constant_override("separation", -2)
			col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			h.add_child(col)
			var nl := _label(str(st.get("name", _t(D.SEAT_NAMES[s]))) + ("  ◂" if active else ""), 15)
			nl.clip_text = true
			col.add_child(nl)
			var tags := []
			if st.get("isYou", false):
				tags.append(_t("toi"))
			if st.get("kind") == "bot":
				tags.append(_t("bot {0}", [_t(str(st.get("level", "moyen")))]))
			if st.get("kind") == "human" and not st.get("connected", true):
				tags.append(_t("pilote auto") if st.get("autopilot", false) else _t("déconnecté"))
			if game.get("phase") == "exchange" and s == _starter():
				tags.append(_t("commence"))
			var home := 0
			for p in game["pawns"][s]:
				if int(p) >= D.HOME:
					home += 1
			if game.get("phase") == "exchange":
				tags.append(_t("carte donnée ✓") if bool(exchanged[s]) else _t("choisit…"))
			else:
				tags.append(_t("{0} cartes · maison {1}/4", [int(counts[s]), home]))
			var il := _label(" · ".join(PackedStringArray(tags)), 12, D.MUTED)
			il.clip_text = true
			col.add_child(il)
			players_box.add_child(row)


func _render_log() -> void:
	var lines := []
	for l in game.get("log", []):
		var seat = l.get("seat")
		# Chaque ligne dans ma langue (message traduisible m), sinon le texte français du serveur.
		var txt := (_names(L.tm(l["m"])) if l.get("m") is Dictionary else str(l.get("text", ""))).replace("[", "(")
		if seat == null:
			lines.append("[i][color=#a4bdb0]%s[/color][/i]" % txt)
		else:
			lines.append("[color=#%s]▌[/color] %s" % [Color(D.SEAT_MAIN[int(seat)]).to_html(false), txt])
	log_text.text = "\n".join(PackedStringArray(lines))


func _render_chat() -> void:
	var lines := []
	for m in chat_msgs:
		if not (m is Dictionary):
			continue
		var txt := str(m.get("text", "")).replace("[", "(")
		if m.get("system", false):
			# Message de la table (« Lloyd a rejoint la table. ») : dans ma langue. Message d'un joueur : tel quel.
			txt = L.tm(str(m.get("text", ""))).replace("[", "(")
			lines.append("[i][color=#a4bdb0]%s[/color][/i]" % txt)
		else:
			var seat = m.get("seat")
			var col := Color(D.SEAT_LIGHT[int(seat)]).to_html(false) if seat != null else "eef5ef"
			lines.append("[color=#%s][b]%s :[/b][/color] %s" % [col, str(m.get("from", "?")).replace("[", "("), txt])
	var text := "\n".join(PackedStringArray(lines))
	if lobby_chat != null:
		lobby_chat.text = text
	if chat_text != null:
		chat_text.text = text


## Échelle des cartes de la main : celle choisie (card_scale), réduite si les n cartes ne tiennent pas dans
## la largeur de la colonne (ex. 6 cartes grandes, fenêtre étroite).
func _hand_card_scale(n: int) -> float:
	if n <= 0:
		return card_scale
	# Largeur de la colonne, déduite de la fenêtre (pas de game_left.size : une main trop large l'élargit).
	var avail := get_viewport().get_visible_rect().size.x - 20.0
	if hand_box.get_parent() == game_left: # fenêtré : la main est dans la colonne du plateau
		avail -= 12.0 + (maxf(300.0, game_side.size.x) if game_side != null else 300.0)
	var need := n * CardView.BASE_SIZE.x * card_scale + (n - 1) * roundf(12.0 * card_scale)
	if need <= avail:
		return card_scale
	return card_scale * avail / need * 0.98


## Ligne d'aide : si le texte et les boutons ne tiennent pas dans la largeur, le texte rapetisse (jusqu'à 12)
## au lieu d'être coupé.
func _fit_prompt() -> void:
	if prompt_label == null or prompt_wrap == null or prompt_wrap.size.x <= 0.0:
		return
	var font := get_theme_default_font()
	var text_w := font.get_string_size(prompt_label.get_parsed_text(), HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x * 1.06
	var avail := prompt_wrap.size.x - prompt_actions.get_combined_minimum_size().x - 24.0
	var fs := 17
	if text_w > avail:
		fs = clampi(floori(17.0 * avail / maxf(text_w, 1.0)), 12, 17)
	prompt_label.add_theme_font_size_override("normal_font_size", fs)
	prompt_label.add_theme_font_size_override("bold_font_size", fs)


func _render_hand() -> void:
	if me.is_empty():
		if not _same_sig(hand_box, "spectateur"):
			_clear(hand_box)
			hand_box.add_child(_label("Tu regardes la partie en spectateur.", 15, D.MUTED))
		return
	var acts := _actions()
	var playable := {}
	for a in acts:
		if a.get("card") != null and a.get("type") != "discard":
			playable[str(a["card"])] = true
	var discard_mode: bool = not acts.is_empty() and acts[0].get("type") == "discard"
	var exchanging: bool = game.get("phase") == "exchange" and me.get("exchangeCard") == null and sent_exchange_deal != _int(game.get("dealNo"))
	var sv = game.get("seven")
	var specs := []
	for c in me.get("hand", []):
		var card := str(c)
		var sp := {"card": card, "tex": _texture_for(card) != null, "pickable": false, "playable": false, "dimmed": false, "selected": false}
		if exchanging or discard_mode:
			sp["pickable"] = true
		elif _is_my_turn() and sv == null:
			sp["playable"] = playable.has(card)
			sp["dimmed"] = not playable.has(card)
		elif sv is Dictionary and str(sv.get("card", "")) == card and _int(game.get("turn")) == _seat():
			sp["selected"] = true
		sp["selected"] = sp["selected"] or sel_card == card
		sp["given"] = me.get("exchangeCard") == card
		sp["received"] = me.get("received") == card and game.get("phase") == "play"
		sp["drawn"] = me.get("drawn") == card
		specs.append(sp)
	# Main inchangée (ex. un autre joueur vient de donner sa carte) : on garde les cartes affichées.
	var cs := _hand_card_scale(specs.size())
	if _same_sig(hand_box, str([specs, cs, D.eater])):
		return
	_clear(hand_box)
	hand_box.add_theme_constant_override("separation", roundi(12.0 * cs))
	for sp in specs:
		var card: String = sp["card"]
		var cv = CardView.new()
		cv.custom_minimum_size = (CardView.BASE_SIZE * cs).round() # taille entière : image nette
		cv.size_flags_vertical = Control.SIZE_SHRINK_END
		cv.setup(card, _texture_for(card))
		cv.pickable = sp["pickable"]
		cv.playable = sp["playable"]
		cv.dimmed = sp["dimmed"]
		cv.selected = sp["selected"]
		cv.given = sp["given"]
		cv.received = sp["received"]
		cv.drawn = sp["drawn"]
		cv.pressed.connect(_on_card_clicked)
		cv.hovered.connect(_on_card_hover)
		hand_box.add_child(cv)


## Survol d'une carte de la main : ses pions jouables s'allument déjà sur le plateau.
func _on_card_hover(card: String, on: bool) -> void:
	if on:
		hover_card = card
	elif hover_card == card:
		hover_card = ""
	_render_marks()


func _render_prompt() -> void:
	var btns := [] # [texte, action, principal]
	var seat := _seat()
	var html := ""
	var phase := str(game.get("phase", ""))
	var turn := _int(game.get("turn"))
	var sv = game.get("seven")
	if phase == "over":
		var w := _int(game.get("winner"))
		html = _t("Victoire de l'équipe {0} & {1} !", [_who(w), _who(w + 2)])
	elif seat < 0:
		html = _t("Échange des cartes entre partenaires… puis {0} commence.", [_who(_starter())]) if phase == "exchange" else _t("Au tour de {0}…", [_who(turn)])
	elif phase == "exchange":
		var next := " " + (_t("Ensuite, [b]c'est toi[/b] qui commences.") if _starter() == seat else _t("Ensuite, {0} commence.", [_who(_starter())]))
		if me.get("exchangeCard") != null or sent_exchange_deal == _int(game.get("dealNo")):
			html = _t("Carte donnée à {0}.", [_who(D.partner_of(seat))]) + next
		else:
			html = _gold(_t("Choisis une carte à donner à ton partenaire {0}.", [_who(D.partner_of(seat))])) + next
			if sel_card != "":
				var card := sel_card
				btns.append([_t("Donner {0}", [D.card_name(card)]), func(): _give_card(card), true])
	elif turn != seat:
		html = _t("Au tour de {0} (répartit son 7)…", [_who(turn)]) if sv is Dictionary else _t("Au tour de {0}…", [_who(turn)])
	elif busy or sent_act_version == int(game.get("version", -1)):
		html = "…"
	else:
		var acts: Array = me.get("actions", [])
		if sv is Dictionary:
			if sel_pawn == "":
				html = _gold(_t("7 en cours : il reste [b]{0}[/b] pas à répartir.", [int(sv["remaining"])])) + " " + _t("Clique sur un pion.")
			else:
				html = _gold(_t("Reste [b]{0}[/b] pas : clique sur la case d'arrivée", [int(sv["remaining"])])) + " " + _t("(le chiffre = nombre de pas).")
			for a in acts:
				if a.get("type") == "seven_cancel":
					var cancel_a: Dictionary = a
					btns.append([_t("Annuler le 7"), func(): _act(cancel_a), false])
		elif game.get("replay", false) and sel_card == "":
			# Après un joker : rejouer tout de suite, ou garder ses cartes pour plus tard.
			var drew := ""
			if me.get("drawn") != null:
				drew = " " + _t("Tu as pioché : [b]{0}[/b].", [D.card_name(str(me["drawn"]))])
			if acts.any(func(x): return x.get("type") != "pass"):
				html = _gold(_t("Joker !")) + drew + " " + _t("Rejoue tout de suite en choisissant une carte, ou garde tes cartes pour plus tard.")
			else:
				html = _gold(_t("Joker !")) + drew + " " + _t("Aucune carte n'est jouable pour l'instant : garde-les pour plus tard.")
		elif not acts.is_empty() and acts[0].get("type") == "discard_all":
			html = _gold(_t("Aucune carte jouable…"))
			var all_a: Dictionary = acts[0]
			btns.append([_t("Défausser ma main"), func(): _act(all_a), true])
		elif not acts.is_empty() and acts[0].get("type") == "discard":
			html = _gold(_t("Aucune carte jouable : choisis une carte à défausser."))
			if sel_card != "":
				for a in acts:
					if a.get("card") == sel_card:
						var d_a: Dictionary = a
						btns.append([_t("Défausser {0}", [D.card_name(sel_card)]), func(): _act(d_a), true])
		elif sel_card == "":
			html = _gold(_t("À toi de jouer ! Choisis une carte."))
		else:
			var ch := _choices()
			var cn := D.card_name(sel_card)
			if sel_pawn != "":
				var sel := _pawn_choices(ch, sel_pawn)
				if not sel.is_empty() and sel[0].get("type") == "swap":
					html = _gold(_t("Valet : clique sur le pion à échanger")) + " " + _t("(cerclé de bleu).")
				elif not sel.is_empty() and sel[0].get("type") == "enter":
					html = _gold(_t("{0} : clique sur ta case départ pour sortir un pion.", [cn]))
				elif D.rank_of(sel_card) == "7":
					html = _gold(_t("7 : clique sur la case d'arrivée")) + " " + _t("(le chiffre = nombre de pas).")
				elif sel.size() > 1:
					html = _gold(_t("{0} : clique sur la case d'arrivée", [cn])) + " " + _t("(entrer dans la maison, ou passer devant et continuer).")
				else:
					html = _gold(_t("{0} : clique sur la case d'arrivée pour jouer ce pion", [cn])) + " " + _t("(ou choisis-en un autre).")
			elif D.rank_of(sel_card) == "J":
				html = _gold(_t("{0} : clique sur un de tes pions (qui brillent), puis sur le pion à échanger.", [cn]))
			elif D.rank_of(sel_card) == "7":
				html = _gold(_t("7 : clique sur le premier pion à avancer (le 7 se répartit)."))
			else:
				html = _gold(_t("{0} — {1} : clique sur un pion qui brille.", [cn, D.power_text(sel_card)]))
			html += " [color=#a4bdb0]%s[/color]" % _t("(reclique la carte pour changer)")
			# Option de la table : échanger deux de ses propres pions (rien ne bouge, ça revient à passer).
			for a in acts:
				if a.get("card") == sel_card and _is_own_swap(a):
					var own_a: Dictionary = a
					if ch.is_empty():
						html = _gold(_t("Valet : aucun autre pion à échanger.")) + " " + _t("Tu peux échanger deux de tes pions : rien ne bouge, ça revient à passer ton tour.")
					btns.append([_t("Échanger deux de mes pions"), func(): _act(own_a), ch.is_empty()])
					break
		# Après un joker, on peut toujours garder ses cartes pour plus tard (sauf au milieu d'un 7).
		if sv == null:
			for a in acts:
				if a.get("type") == "pass":
					var pass_a: Dictionary = a
					btns.append([_t("Rejouer plus tard"), func(): _act(pass_a), acts.size() == 1])
	if prompt_label.text != html:
		prompt_label.text = html
	var sig := ""
	for b in btns:
		sig += "%s|%s;" % [b[0], b[2]]
	if not _same_sig(prompt_actions, sig):
		_clear(prompt_actions)
		for b in btns:
			prompt_actions.add_child(_button(str(b[0]), b[1], bool(b[2])))
	_fit_prompt.call_deferred()



func _render_marks() -> void:
	if busy or game.is_empty():
		board.set_marks({})
		return
	var m := {"movable": {}, "hint": {}, "selected": sel_pawn, "swap_targets": {}, "captures": {}, "targets": [], "paths": []}
	var ch := _choices()
	_pawns_of(ch, m["movable"])
	# Sortie possible : la case départ devient une cible cliquable (en plus des pions de l'enclos).
	for a in ch:
		if a.get("type") == "enter":
			m["targets"].append({"key": a["key"], "owner": int(a["pawn"][0]), "idx": int(a["pawn"][1]), "pos": int(a["to"]), "label": "", "ghost": false})
	if sel_card == "" and game.get("seven") == null and hover_card != "":
		_pawns_of(_actions().filter(func(a): return a.get("card") == hover_card and a.get("type") != "discard" and not _is_own_swap(a)), m["hint"])
	# Trajets montrés : ceux du pion survolé (aperçu : ses cases d'arrivée ne sont pas cliquables), sinon ceux
	# du pion choisi. Chaque case traversée porte son nombre de pas, chaque case d'arrivée aussi (dans son cercle).
	var shown := sel_pawn
	var ghost := false
	if hover_target == "" and hover_pawn != "" and hover_pawn != sel_pawn and not _pawn_choices(ch, hover_pawn).is_empty():
		shown = hover_pawn
		ghost = true
	var list: Array = _pawn_choices(ch, shown) if shown != "" else []
	for a in list:
		if a.get("type") == "swap":
			if not ghost:
				m["swap_targets"][_ref(a["with"])] = true
		elif a.get("type") != "enter":
			var path: Array = a.get("path", [])
			m["targets"].append({"key": a["key"], "owner": int(a["pawn"][0]), "idx": int(a["pawn"][1]), "pos": int(a["to"]), "label": str(path.size()), "ghost": ghost})
			m["paths"].append({"owner": int(a["pawn"][0]), "idx": int(a["pawn"][1]), "path": path, "hot": a["key"] == hover_target})
	# Pions mangés : ceux du coup dont on survole la case d'arrivée, ou du seul coup possible du pion montré.
	var preview = null
	if hover_target != "":
		for a in ch:
			if a.get("key") == hover_target:
				preview = a
	elif list.size() == 1:
		preview = list[0]
	if preview is Dictionary:
		for c in preview.get("captures", []):
			m["captures"][_ref(c)] = true
	board.set_marks(m)


## Pions concernés par une liste de coups (pour une sortie : tous les pions de l'enclos).
func _pawns_of(list: Array, into: Dictionary) -> void:
	for a in list:
		if a.get("type") == "enter":
			var s := int(a["pawn"][0])
			for j in D.PAWNS:
				if int(game["pawns"][s][j]) == D.BASE:
					into["%d.%d" % [s, j]] = true
		elif a.get("pawn") != null:
			into[_ref(a["pawn"])] = true


func _render_win() -> void:
	var show: bool = game.get("phase") == "over" and win_closed_for != "%d:%d" % [game_serial, int(game.get("version", 0))]
	win_overlay.visible = show
	if not show:
		return
	var team := _int(game.get("winner"))
	var seat := _seat()
	win_title.text = "Partie terminée" if seat < 0 else ("Victoire !" if D.team_of(seat) == team else "Défaite…")
	win_sub.text = _t("L'équipe {0} & {1} a rentré ses 8 pions.", [_seat_name(team), _seat_name(team + 2)])
	if _same_sig(win_actions, "hôte" if room.get("youAreHost", false) else "invité"):
		return
	_clear(win_actions)
	if room.get("youAreHost", false):
		win_actions.add_child(_button("Rejouer", func(): Net.send_msg({"t": "start"}), true))
		win_actions.add_child(_button("Retour au salon", func(): Net.send_msg({"t": "to_lobby"})))
	else:
		win_actions.add_child(_label("L'hôte peut relancer une partie.", 14, D.MUTED))
	win_actions.add_child(_button("Voir le plateau", _close_win))


func _close_win() -> void:
	win_closed_for = "%d:%d" % [game_serial, int(game.get("version", 0))]
	_render_win()


# ============================================================================ images de cartes
func _card_key(file_name: String) -> String:
	var key := file_name.get_basename().to_upper()
	for alias in ALIASES:
		if key.begins_with(alias) and key.length() <= alias.length() + 1:
			return ALIASES[alias] + key.substr(alias.length())
	return key


## Images déposées dans res://assets/cards/ (importées par l'éditeur).
func _load_local_card_images() -> void:
	var dir := DirAccess.open("res://assets/cards")
	if dir == null:
		return
	for f in dir.get_files():
		var fname := f.trim_suffix(".import").trim_suffix(".remap")
		if not IMAGE_EXT.has(fname.get_extension().to_lower()):
			continue
		var tex = load("res://assets/cards/" + fname)
		if tex is Texture2D:
			card_textures[_card_key(fname)] = tex


func _http_base() -> String:
	var s := (Net.url if Net.url != "" else server_url).replace("wss://", "https://").replace("ws://", "http://")
	if s.ends_with("/ws"):
		s = s.substr(0, s.length() - 3)
	return s


## Images déposées sur le serveur (web/assets/cards/) : partagées par les clients web et Godot.
func _load_server_card_images() -> void:
	var base := _http_base()
	if not base.begins_with("http") or base == cards_base:
		return
	cards_base = base
	var req := HTTPRequest.new()
	add_child(req)
	req.request_completed.connect(_on_card_list.bind(req, base))
	req.request(base + "/api/cards")


func _on_card_list(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray, req: HTTPRequest, base: String) -> void:
	req.queue_free()
	if autotest:
		print("[autotest] liste des cartes du serveur : résultat %d, HTTP %d, %s" % [result, code, body.get_string_from_utf8()])
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		return
	var data = JSON.parse_string(body.get_string_from_utf8())
	if not (data is Dictionary):
		return
	# Images de web/assets/cards/, remplacées carte par carte par celles de la langue choisie (assets/cards/en/).
	var wanted := {} # clé de carte → [nom du fichier, adresse]
	for f in data.get("files", []):
		wanted[_card_key(str(f))] = [str(f), base + str(data.get("base", "/assets/cards/")) + str(f).uri_encode()]
	var langs = data.get("langs", {})
	if L.lang != "fr" and langs is Dictionary and langs.get(L.lang) is Dictionary:
		var ld: Dictionary = langs[L.lang]
		for f in ld.get("files", []):
			wanted[_card_key(str(f))] = [str(f), base + str(ld.get("base", "")) + str(f).uri_encode()]
	for key in wanted:
		if card_textures.has(key):
			continue
		var fname: String = wanted[key][0]
		var url: String = wanted[key][1]
		var dl := HTTPRequest.new()
		add_child(dl)
		dl.request_completed.connect(_on_card_image.bind(dl, fname, key))
		var err := dl.request(url)
		if autotest:
			print("[autotest] téléchargement %s : code %d" % [url, err])


func _on_card_image(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray, req: HTTPRequest, fname: String, key: String) -> void:
	req.queue_free()
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		if autotest:
			print("[autotest] image %s : échec (résultat %d, HTTP %d)" % [fname, result, code])
		return
	var img := Image.new()
	var err := ERR_FILE_UNRECOGNIZED
	match fname.get_extension().to_lower():
		"png":
			err = img.load_png_from_buffer(body)
		"jpg", "jpeg":
			err = img.load_jpg_from_buffer(body)
		"webp":
			err = img.load_webp_from_buffer(body)
		"svg":
			err = img.load_svg_from_buffer(body)
	if err != OK:
		push_warning("Image de carte illisible : %s (erreur %d)" % [fname, err])
		return
	card_textures[key] = ImageTexture.create_from_image(img)
	if autotest:
		print("[autotest] image de carte chargée depuis le serveur : %s -> %s" % [fname, key])
	if screen == "game":
		_render_game()


# ============================================================================ test automatique
func _autotest_step() -> void:
	if room.is_empty() or finishing or tour_busy:
		return
	if room.get("status") == "lobby":
		if room.get("youAreHost", false) and not started_game and autotest_join == "":
			started_game = true
			print("[autotest] partie créée : ", room.get("code"))
			if not autotest_table.is_empty():
				Net.send_msg({"t": "options", "options": autotest_table})
			if tour_dir != "":
				tour_busy = true
				await _tour_lobby()
				tour_busy = false
			Net.send_msg({"t": "start"})
		return
	if game.is_empty() or me.is_empty():
		return
	if game.get("phase") == "over":
		_autotest_finish(0, "partie terminée")
		return
	if game.get("phase") == "exchange":
		if me.get("exchangeCard") == null and sent_exchange_deal != _int(game.get("dealNo")):
			var hand: Array = me.get("hand", [])
			_on_card_clicked(str(hand[0]))
			if tour_dir != "" and not tour_done.has("4-echange"):
				tour_busy = true
				await _tour_hold_exchange(str(hand[0]))
				await _tour_shot("4-echange")
				tour_busy = false
			print("[autotest] carte donnée au partenaire (partie %s, donne %d)" % [str(room.get("code", "")), _int(game.get("dealNo"))])
			_give_card(str(hand[0]))
		return
	if not _is_my_turn():
		return
	var acts := _actions().filter(func(x): return x.get("type") != "seven_cancel")
	if acts.is_empty():
		return
	# Visite (--nudge-ms) : le rappel « c'est ton tour » apparaît, et reste malgré un geste (jusqu'au coup).
	if tour_dir != "" and not tour_done.has("rappel-tour") and nudge_first_ms < 10000:
		tour_busy = true
		var t0 := Time.get_ticks_msec()
		while nudge_count == 0 and _is_my_turn() and Time.get_ticks_msec() - t0 < nudge_first_ms + 3000:
			await get_tree().process_frame
		if nudge_count > 0:
			await get_tree().create_timer(0.7).timeout # cadre au plus fort de sa pulsation
			await _tour_shot("rappel-tour")
			var ev := InputEventMouseMotion.new()
			ev.position = get_viewport().get_visible_rect().get_center()
			Input.parse_input_event(ev)
			await get_tree().process_frame
			await get_tree().process_frame
			print("[autotest] rappel du tour : apparu après %d ms ; après un geste : %s" % [
				Time.get_ticks_msec() - t0, "toujours là" if nudge_glow.visible else "EFFACÉ"])
		else:
			tour_done["rappel-tour"] = true
			print("[autotest] rappel du tour : JAMAIS APPARU")
		tour_busy = false
		if not _is_my_turn():
			return
	# Règle de table « échanger ses propres pions » : la visite montre l'invite et le bouton du Valet, puis le joue.
	if tour_dir != "" and not tour_done.has("valet-ses-pions"):
		for x in acts:
			if _is_own_swap(x):
				tour_busy = true
				_on_card_clicked(str(x["card"]))
				await _tour_shot("valet-ses-pions")
				var labels := []
				for b in prompt_actions.get_children():
					if b is Button:
						labels.append((b as Button).text)
				print("[autotest] Valet : invite « %s » ; boutons %s ; pions jouables %d" % [prompt_label.get_parsed_text(), labels, _choices().size()])
				tour_busy = false
				if not _is_my_turn():
					return
				autotest_moves += 1
				print("[autotest] coup %d : %s" % [autotest_moves, x.get("label", x.get("key"))])
				_act(x)
				return
	var a: Dictionary = acts[randi() % acts.size()]
	if tour_dir != "":
		tour_busy = true
		a = await _tour_turn(acts, a)
		tour_busy = false
		if not _is_my_turn():
			return
	# Passe par l'interface comme un joueur : sélection de la carte puis du pion quand c'est possible.
	if a.has("card") and sel_card != str(a["card"]) and game.get("seven") == null and a.get("type") != "discard" and a.get("type") != "discard_all":
		_on_card_clicked(str(a["card"]))
	autotest_moves += 1
	print("[autotest] coup %d : %s" % [autotest_moves, a.get("label", a.get("key"))])
	_act(a)
	if autotest_restart_after > 0 and not restarted and autotest_moves >= autotest_restart_after:
		restarted = true
		print("[autotest] Quitter puis nouvelle partie, sans arrêter l'hébergement")
		Net.send_msg({"t": "leave"})
		return
	if autotest_moves >= autotest_limit:
		await get_tree().create_timer(2.0).timeout
		_autotest_finish(0, "%d coups joués" % autotest_moves)


## Visite : le bug signalé. Pendant l'échange, on garde une carte choisie sans la donner ; quand un autre
## joueur donne la sienne, elle doit rester choisie, et ni la main ni le bouton « Donner » ne sont recréés
## (un clic en cours serait perdu).
func _tour_hold_exchange(card: String) -> void:
	var v0 := int(game.get("version", 0))
	var first_card: Node = hand_box.get_child(0) if hand_box.get_child_count() > 0 else null
	var give_btn: Node = prompt_actions.get_child(0) if prompt_actions.get_child_count() > 0 else null
	var t0 := Time.get_ticks_msec()
	while int(game.get("version", 0)) == v0 and Time.get_ticks_msec() - t0 < 8000:
		await get_tree().process_frame
	await get_tree().process_frame
	if int(game.get("version", 0)) == v0:
		print("[autotest] échange : personne n'a donné de carte pendant l'attente")
		return
	var same_hand := hand_box.get_child_count() > 0 and hand_box.get_child(0) == first_card
	var same_btn := prompt_actions.get_child_count() > 0 and prompt_actions.get_child(0) == give_btn
	print("[autotest] échange : un autre joueur a donné sa carte ; ma carte choisie %s ; main %s ; bouton « Donner » %s" % [
		"reste choisie" if sel_card == card else "a été effacée",
		"inchangée" if same_hand else "recréée", "inchangé" if same_btn else "recréé"])


## Capture d'écran de la visite guidée (--tour=dossier), une seule fois par nom.
func _tour_shot(shot: String) -> void:
	if tour_dir == "" or tour_done.has(shot) or DisplayServer.get_name() == "headless":
		return
	tour_done[shot] = true
	for k in 3:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	if img != null and img.save_png(tour_dir.path_join(shot + ".png")) == OK:
		print("[autotest] capture : ", shot)


func _tour_later(shot: String, delay: float) -> void:
	await get_tree().create_timer(delay).timeout
	await _tour_shot(shot)


func _hover_at(c: Control) -> void:
	var ev := InputEventMouseMotion.new()
	ev.position = c.get_global_rect().get_center()
	ev.global_position = ev.position
	get_viewport().push_input(ev)


func _tour_lobby() -> void:
	# Deux bots de niveaux différents, pour voir le réglage du niveau.
	Net.send_msg({"t": "add_bot", "seat": 1})
	Net.send_msg({"t": "add_bot", "seat": 2})
	Net.send_msg({"t": "bot_level", "seat": 1, "level": "facile"})
	Net.send_msg({"t": "bot_level", "seat": 2, "level": "fort"})
	Net.send_msg({"t": "options", "options": {"jokers": true}})
	await get_tree().create_timer(0.5).timeout
	await _tour_shot("2-salon")
	if want_tunnel:
		# Résultat du tunnel Internet (adresse obtenue, ou explication si Cloudflare refuse).
		var t0 := Time.get_ticks_msec()
		while Host.tunnel_state == "starting" and Time.get_ticks_msec() - t0 < 80000:
			await get_tree().create_timer(0.5).timeout
		await _tour_shot("2b-salon-tunnel")
	# Le bogue signalé : survoler la case cochée faisait disparaître son fond.
	_hover_at(opt_eats)
	await _tour_shot("3-salon-survol-case")
	for st in ["normal", "hover", "pressed", "hover_pressed"]:
		var sb := opt_eats.get_theme_stylebox(st)
		print("[autotest] case à cocher, style %s : %s" % [st, sb.get_class() + (" " + str((sb as StyleBoxFlat).bg_color) if sb is StyleBoxFlat else "")])
	var o: Dictionary = room.get("options", {})
	print("[autotest] règles par défaut : donnes %s, joueur bloqué %s" % [o.get("dealMode"), o.get("blockedHand")])
	await get_tree().create_timer(0.4).timeout


func _tour_turn(acts: Array, a: Dictionary) -> Dictionary:
	if game.get("seven") != null:
		if not tour_done.has("8-sept-pas"):
			var counts := {}
			for x in acts:
				if x.get("type") == "seven":
					counts[_ref(x["pawn"])] = int(counts.get(_ref(x["pawn"]), 0)) + 1
			var best := ""
			for r in counts:
				if best == "" or int(counts[r]) > int(counts[best]):
					best = r
			if best != "":
				var parts: PackedStringArray = best.split(".")
				_on_pawn_clicked(int(parts[0]), int(parts[1]))
				await _tour_shot("8-sept-pas")
		return a
	var sevens := acts.filter(func(x): return x.get("type") == "seven")
	if not sevens.is_empty() and not tour_done.has("7-sept-choisi"):
		_on_card_clicked(str(sevens[0]["card"]))
		await _tour_shot("7-sept-choisi")
		# Un pas partiel, pour voir ensuite la répartition du reste du 7.
		var partial := sevens.filter(func(x): return int(x["steps"]) < 7)
		return partial[0] if not partial.is_empty() else sevens[0]
	if not tour_done.has("6-carte-choisie") and (a.get("type") == "move" or a.get("type") == "enter"):
		_on_card_hover(str(a["card"]), true)
		await _tour_shot("5-survol-carte")
		_on_card_hover(str(a["card"]), false)
		_on_card_clicked(str(a["card"]))
		await _tour_shot("6-carte-choisie")
	return a


## Visite : le cas signalé, joué à la souris comme un joueur. Un 3 avec deux pions jouables : l'un peut
## entrer dans sa maison ou passer devant (deux trajets), l'autre n'a qu'un trajet. Survoler un pion montre
## son trajet numéroté ; cliquer l'autre pion pendant qu'on regarde le premier doit le choisir, pas le jouer.
func _tour_routes() -> void:
	var E = load("res://scripts/host/engine.gd")
	var seat := maxi(_seat(), 0)
	var st := 18 * seat
	var pawns := []
	var fr := []
	for s in D.SEATS:
		pawns.append([D.BASE, D.BASE, D.BASE, D.BASE])
		fr.append([false, false, false, false])
	pawns[seat] = [(st + 68) % D.TRACK, (st + 14) % D.TRACK, D.HOME + 3, D.BASE]
	pawns[(seat + 1) % D.SEATS] = [(st + 30) % D.TRACK, (st + 44) % D.TRACK, D.BASE, D.BASE]
	pawns[(seat + 2) % D.SEATS] = [(st + 52) % D.TRACK, D.BASE, D.BASE, D.BASE]
	var hand := ["2D", "3S"]
	var hands := [[], [], [], []]
	hands[seat] = hand
	var state := {"phase": "play", "turn": seat, "seven": null, "hands": hands, "board": {"pawns": pawns, "fresh": fr}, "options": E.normalize_options({})}
	game["phase"] = "play"
	game["turn"] = seat
	game["seven"] = null
	game["pawns"] = pawns
	game["fresh"] = fr
	me["hand"] = hand
	me["actions"] = E.legal_actions(state, seat)
	busy = false
	sent_act_version = -2
	sel_card = ""
	sel_pawn = ""
	hover_pawn = ""
	hover_target = ""
	board.set_pawns(pawns, fr)
	_render_game()
	_on_card_clicked("3S")
	await _tour_shot("14-carte-3")
	await _tour_mouse_at(board.pos_xy(seat, 1, pawns[seat][1]), false)
	await _tour_shot("15-survol-pion")
	await _tour_mouse_at(board.pos_xy(seat, 0, pawns[seat][0]), true)
	print("[autotest] clic sur le pion à deux trajets : choisi %s" % sel_pawn)
	await _tour_shot("16-deux-trajets")
	await _tour_mouse_at(board.pos_xy(seat, 1, pawns[seat][1]), false)
	await _tour_shot("17-survol-autre-pion")
	await _tour_mouse_at(board.pos_xy(seat, 1, pawns[seat][1]), true)
	print("[autotest] clic sur l'autre pion pendant qu'un pion est choisi : choisi %s, coup joué : %s" % [sel_pawn, "oui" if sent_act_version != -2 else "non"])
	await _tour_shot("18-autre-pion-choisi")
	# Retour au premier pion, puis survol de sa case d'arrivée dans la maison : ce trajet ressort.
	await _tour_mouse_at(board.pos_xy(seat, 0, pawns[seat][0]), true)
	for a in _pawn_choices(_choices(), "%d.0" % seat):
		if D.is_home(int(a["to"])):
			await _tour_mouse_at(board.pos_xy(seat, 0, int(a["to"])), false)
	print("[autotest] survol de la case d'arrivée : %s" % hover_target)
	await _tour_shot("19-survol-arrivee")
	await _tour_joker()


## Visite : la variante avec jokers. Juste après un joker (ici : un pion sorti), la carte piochée est
## marquée « piochée », un bandeau l'annonce, et on peut rejouer tout de suite ou plus tard.
func _tour_joker() -> void:
	var E = load("res://scripts/host/engine.gd")
	var seat := maxi(_seat(), 0)
	var st := 18 * seat
	var pawns := []
	var fr := []
	for s in D.SEATS:
		pawns.append([D.BASE, D.BASE, D.BASE, D.BASE])
		fr.append([false, false, false, false])
	pawns[seat] = [(st + 68) % D.TRACK, st, D.HOME + 3, D.BASE]
	fr[seat][1] = true
	pawns[(seat + 1) % D.SEATS] = [(st + 30) % D.TRACK, (st + 44) % D.TRACK, D.BASE, D.BASE]
	pawns[(seat + 2) % D.SEATS] = [(st + 52) % D.TRACK, D.BASE, D.BASE, D.BASE]
	var hand := ["5S", "9C", "JKB"]
	var hands := [[], [], [], []]
	hands[seat] = hand
	var state := {"phase": "play", "turn": seat, "seven": null, "replay": true, "hands": hands, "board": {"pawns": pawns, "fresh": fr}, "options": E.normalize_options({"jokers": true})}
	game["phase"] = "play"
	game["turn"] = seat
	game["seven"] = null
	game["replay"] = true
	game["pawns"] = pawns
	game["fresh"] = fr
	game["lastPlay"] = {"seat": seat, "card": "JKR"}
	game["events"] = [{"type": "draw", "seat": seat, "count": 1}]
	me["hand"] = hand
	me["drawn"] = "9C"
	me["received"] = null
	me["actions"] = E.legal_actions(state, seat)
	busy = false
	sent_act_version = -2
	sel_card = ""
	sel_pawn = ""
	hover_pawn = ""
	hover_target = ""
	board.set_pawns(pawns, fr)
	_render_game()
	_after_state(game)
	var ks := []
	for a in me["actions"]:
		ks.append(str(a["key"]))
	print("[autotest] après un joker : %s" % ", ".join(PackedStringArray(ks)))
	await get_tree().create_timer(0.7).timeout
	await _tour_shot("20-joker-rejouer")
	await _tour_end()


## Visite : partie gagnée, puis retour au salon. La fenêtre de fin de partie ne doit pas rester par-dessus le salon.
func _tour_end() -> void:
	game["phase"] = "over"
	game["winner"] = D.team_of(maxi(_seat(), 0))
	game["replay"] = false
	win_closed_for = ""
	_render()
	await _tour_shot("21-fin-de-partie")
	room["status"] = "lobby"
	_render()
	print("[autotest] retour au salon : fenêtre de fin de partie %s" % ("encore affichée" if win_overlay.visible else "fermée"))
	await _tour_shot("22-retour-au-salon")
	# Retour à l'accueil, puis « Quitter le jeu » : ce jeu héberge, donc il demande d'abord confirmation.
	if Host.is_running():
		room = {}
		game = {}
		me = {}
		_render()
		_on_quit_game()
		print("[autotest] quitter le jeu pendant l'hébergement : %s" % ("confirmation demandée" if quit_overlay.visible else "aucune confirmation"))
		await _tour_shot("23-quitter-le-jeu")
		quit_overlay.visible = false


## Visite : amène la vraie souris sur un point du plateau (et clique), comme un joueur.
func _tour_mouse_at(bp: Vector2, click: bool) -> void:
	var gp: Vector2 = board.get_global_transform_with_canvas() * (board._xf() * bp)
	var mv := InputEventMouseMotion.new()
	mv.position = gp
	mv.global_position = gp
	get_viewport().push_input(mv)
	if click:
		for pressed in [true, false]:
			var ev := InputEventMouseButton.new()
			ev.button_index = MOUSE_BUTTON_LEFT
			ev.pressed = pressed
			ev.position = gp
			ev.global_position = gp
			get_viewport().push_input(ev)
	await get_tree().process_frame


func _autotest_finish(code: int, why: String) -> void:
	if finishing:
		return
	finishing = true
	print("[autotest] fin (%d) : %s" % [code, why])
	if tour_dir != "":
		_set_tab("chat")
		await _tour_shot("9-partie-discussion")
		_show_rules()
		await _tour_shot("10-regles")
		await get_tree().process_frame
		rules_scroll.scroll_vertical = 430 # le tableau des cartes, avec leur aperçu
		await _tour_shot("10b-regles-cartes")
		rules_overlay.visible = false
		win_overlay.visible = false
		# Pions protégés (écu) sur chaque case départ, puis le bandeau « À toi de jouer ! ».
		# (On se déconnecte d'abord : sinon la partie qui continue redessine le plateau.)
		Net.disconnect_from_server()
		queue.clear()
		board.finish_animation()
		await get_tree().create_timer(0.3).timeout
		var fr := []
		for s in D.SEATS:
			fr.append([true, false, false, false])
		board.set_marks({})
		board.set_pawns([[0, -1, -1, -1], [18, -1, -1, -1], [36, -1, -1, -1], [54, -1, -1, -1]], fr)
		await _tour_shot("11-pions-proteges")
		board.show_banner("À toi de jouer !", "Ginette t'a donné : Roi")
		await get_tree().create_timer(0.5).timeout
		await _tour_shot("12-bandeau")
		# Le cas signalé : un 7 sur un pion à 2 cases du pieu, maison pleine au fond (6 et 7 repartent
		# sur la piste) ; et une ligne d'aide bien trop longue, qui ne doit plus élargir la fenêtre.
		await get_tree().create_timer(2.5).timeout
		board.set_pawns([[68, 103, -1, -1], [-1, -1, -1, -1], [-1, -1, -1, -1], [-1, -1, -1, -1]], fr)
		var routes := [[69], [69, 70], [69, 70, 100], [69, 70, 100, 101], [69, 70, 100, 101, 102], [69, 70, 71, 0, 1, 2], [69, 70, 71, 0, 1, 2, 3]]
		var tm := {"movable": {}, "selected": "0.0", "targets": [], "paths": []}
		for k in routes.size():
			var r: Array = routes[k]
			tm["targets"].append({"key": "t%d" % k, "owner": 0, "idx": 0, "pos": int(r[-1]), "label": str(k + 1), "ghost": false})
			tm["paths"].append({"owner": 0, "idx": 0, "path": r})
		board.set_marks(tm)
		prompt_label.text = "[color=#ffdf8a]7 : clique sur la case d'arrivée[/color] (le chiffre = nombre de pas). Un texte beaucoup trop long pour tenir sur la ligne, exprès."
		for k in 9:
			prompt_actions.add_child(_button("%d pas · mange 1 · maison" % (k + 1), func(): pass))
		await _tour_shot("13-chemins-du-7")
		_clear(prompt_actions)
		await _tour_routes()
	if screenshot_path != "" and DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		if img != null and img.save_png(screenshot_path) == OK:
			print("[autotest] capture : ", screenshot_path)
	get_tree().quit(code)
