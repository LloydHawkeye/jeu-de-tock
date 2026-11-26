## Client Godot du Tock : écrans accueil / salon / partie, connecté au serveur en ligne (dossier ../server).
## Toute l'interface est construite en code pour rester lisible sans l'éditeur.
##
## Arguments utiles (après « -- ») :
##   --server=ws://hote:3000/ws   serveur à utiliser
##   --name=Ginette               nom du joueur
##   --fresh-id                   nouvel identifiant (pour lancer plusieurs fenêtres sur un même PC)
##   --autotest [--join=CODE] [--moves=40] [--screenshot=chemin.png]   partie automatique de test
extends Control

const D = preload("res://scripts/tock_data.gd")
const BoardView = preload("res://scripts/board_view.gd")
const CardView = preload("res://scripts/card_view.gd")

const CONFIG_PATH := "user://tock.cfg"
const DEFAULT_SERVER := "ws://localhost:3000/ws"
const IMAGE_EXT := ["png", "jpg", "jpeg", "webp", "svg"]
const ALIASES := {"ROI": "K", "DAME": "Q", "VALET": "J", "AS": "A", "DOS": "BACK"}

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
var card_textures := {}
var fresh_id := false

# --- test automatique
var autotest := false
var autotest_join := ""
var autotest_limit := 40
var autotest_moves := 0
var screenshot_path := ""
var started_game := false
var finishing := false

# --- noeuds
var screens := {}
var home_name: LineEdit
var home_code: LineEdit
var home_server: LineEdit
var conn_label: Label
var btn_create: Button
var btn_join: Button
var lobby_code: Label
var lobby_seats: GridContainer
var lobby_options: VBoxContainer
var lobby_hint: Label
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
var prompt_actions: HBoxContainer
var hand_box: HBoxContainer
var win_overlay: Control
var win_title: Label
var win_sub: Label
var win_actions: HBoxContainer
var rules_overlay: Control
var toasts: VBoxContainer


func _ready() -> void:
	_load_config()
	_parse_args()
	theme = _make_theme()
	_build_ui()
	Net.connected.connect(_on_connected)
	Net.disconnected.connect(_on_disconnected)
	Net.message_received.connect(_on_message)
	_show_screen("home")
	_render_conn()
	Net.connect_to(server_url)
	_load_local_card_images()
	_load_server_card_images()
	if autotest:
		print("[autotest] serveur : ", server_url)
		get_tree().create_timer(240.0).timeout.connect(func(): _autotest_finish(1, "délai dépassé"))


# ============================================================================ configuration
func _load_config() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(CONFIG_PATH) == OK:
		client_id = str(cfg.get_value("tock", "client_id", ""))
		player_name = str(cfg.get_value("tock", "name", ""))
		server_url = str(cfg.get_value("tock", "server", DEFAULT_SERVER))
	if client_id == "":
		client_id = _random_id()


func _save_config() -> void:
	if autotest or fresh_id:
		return
	var cfg := ConfigFile.new()
	cfg.set_value("tock", "client_id", client_id)
	cfg.set_value("tock", "name", player_name)
	cfg.set_value("tock", "server", server_url)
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
		elif a == "--fresh-id":
			fresh_id = true
		elif a.begins_with("--server="):
			server_url = a.substr(9)
		elif a.begins_with("--name="):
			player_name = a.substr(7)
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
	t.set_stylebox("normal", "Button", bn)
	t.set_stylebox("hover", "Button", bh)
	t.set_stylebox("pressed", "Button", bp)
	t.set_stylebox("disabled", "Button", bd)
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	t.set_color("font_color", "Button", D.TEXT)
	t.set_color("font_hover_color", "Button", Color.WHITE)
	t.set_color("font_pressed_color", "Button", Color.WHITE)
	var le := _sb(Color(0, 0, 0, 0.3), 10, Color(1, 1, 1, 0.14), 1)
	le.set_content_margin_all(9)
	var lf := le.duplicate() as StyleBoxFlat
	lf.border_color = D.GOLD
	t.set_stylebox("normal", "LineEdit", le)
	t.set_stylebox("focus", "LineEdit", lf)
	t.set_color("font_color", "LineEdit", D.TEXT)
	t.set_color("font_placeholder_color", "LineEdit", Color(1, 1, 1, 0.35))
	t.set_color("font_color", "Label", D.TEXT)
	t.set_color("default_color", "RichTextLabel", D.TEXT)
	t.set_color("font_color", "CheckBox", D.TEXT)
	return t


func _sb(bg: Color, radius: int, border := Color(0, 0, 0, 0), bw := 0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(radius)
	sb.anti_aliasing = true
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
	for k in screens:
		add_child(screens[k])
	_build_win_overlay()
	_build_rules_overlay()
	# Notifications en haut, sous la barre, pour ne pas cacher la main.
	toasts = VBoxContainer.new()
	toasts.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	toasts.grow_horizontal = Control.GROW_DIRECTION_BOTH
	toasts.offset_top = 52
	toasts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(toasts)


func _build_home() -> Control:
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(440, 0)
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
	btn_create = _button("Créer une partie privée", _on_create, true)
	v.add_child(btn_create)
	var or_l := _label("ou rejoindre avec un code", 14, D.MUTED)
	or_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(or_l)
	var row := HBoxContainer.new()
	home_code = LineEdit.new()
	home_code.placeholder_text = "CODE"
	home_code.max_length = 5
	home_code.alignment = HORIZONTAL_ALIGNMENT_CENTER
	home_code.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	home_code.text_changed.connect(_on_code_changed)
	home_code.text_submitted.connect(func(_t): _on_join())
	row.add_child(home_code)
	btn_join = _button("Rejoindre", _on_join)
	row.add_child(btn_join)
	v.add_child(row)
	v.add_child(_label("Serveur", 14, D.MUTED))
	home_server = LineEdit.new()
	home_server.text = server_url
	home_server.text_submitted.connect(func(_t): _on_server_changed())
	home_server.focus_exited.connect(_on_server_changed)
	v.add_child(home_server)
	var foot := HBoxContainer.new()
	foot.add_child(_button("Règles du jeu", _show_rules))
	foot.add_child(_spacer())
	conn_label = _label("Connexion…", 13, D.MUTED)
	foot.add_child(conn_label)
	v.add_child(foot)
	return center


func _build_lobby() -> Control:
	var m := MarginContainer.new()
	m.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		m.add_theme_constant_override(side, 24)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	m.add_child(v)
	var head := HBoxContainer.new()
	v.add_child(head)
	var hv := VBoxContainer.new()
	head.add_child(hv)
	hv.add_child(_label("Partie privée — donne ce code à tes amis", 14, D.MUTED))
	lobby_code = _label("-----", 46, D.GOLD_LIGHT)
	hv.add_child(lobby_code)
	head.add_child(_spacer())
	head.add_child(_button("Copier le code", _copy_code))
	head.add_child(_button("Règles", _show_rules))
	head.add_child(_button("Quitter", func(): Net.send_msg({"t": "leave"})))
	v.add_child(_label("Les partenaires sont face à face : Rouge & Jaune contre Bleu & Vert.", 14, D.MUTED))
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 16)
	v.add_child(body)
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_theme_constant_override("separation", 14)
	body.add_child(left)
	lobby_seats = GridContainer.new()
	lobby_seats.columns = 2
	lobby_seats.add_theme_constant_override("h_separation", 12)
	lobby_seats.add_theme_constant_override("v_separation", 12)
	left.add_child(lobby_seats)
	var op := PanelContainer.new()
	left.add_child(op)
	var opv := VBoxContainer.new()
	opv.add_theme_constant_override("separation", 10)
	op.add_child(opv)
	opv.add_child(_label("RÈGLES DE LA TABLE", 13, D.MUTED))
	lobby_options = VBoxContainer.new()
	opv.add_child(lobby_options)
	var cp := PanelContainer.new()
	cp.custom_minimum_size = Vector2(320, 0)
	body.add_child(cp)
	var cv := VBoxContainer.new()
	cp.add_child(cv)
	cv.add_child(_label("DISCUSSION", 13, D.MUTED))
	lobby_chat = _rich()
	cv.add_child(lobby_chat)
	cv.add_child(_chat_row())
	var foot := HBoxContainer.new()
	v.add_child(foot)
	lobby_hint = _label("", 14, D.MUTED)
	lobby_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lobby_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	foot.add_child(lobby_hint)
	btn_start = _button("Lancer la partie", func(): Net.send_msg({"t": "start"}), true)
	foot.add_child(btn_start)
	return m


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
	top.add_child(_button("Règles", _show_rules))
	top.add_child(_button("Quitter", _on_leave_game))
	var mid := HBoxContainer.new()
	mid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	mid.add_theme_constant_override("separation", 12)
	v.add_child(mid)
	board = BoardView.new()
	board.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	board.size_flags_vertical = Control.SIZE_EXPAND_FILL
	board.pawn_clicked.connect(_on_pawn_clicked)
	board.target_clicked.connect(_on_target_clicked)
	board.hover_changed.connect(_on_board_hover)
	mid.add_child(board)
	var side_box := VBoxContainer.new()
	side_box.custom_minimum_size = Vector2(300, 0)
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
	tab_log_btn = _button("Journal", func(): _set_tab("log"))
	tab_log_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tabs.add_child(tab_log_btn)
	tab_chat_btn = _button("Discussion", func(): _set_tab("chat"))
	tab_chat_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tabs.add_child(tab_chat_btn)
	log_text = _rich()
	jv.add_child(log_text)
	chat_text = _rich()
	chat_text.visible = false
	jv.add_child(chat_text)
	chat_row_game = _chat_row()
	chat_row_game.visible = false
	jv.add_child(chat_row_game)
	var pr := HBoxContainer.new()
	pr.alignment = BoxContainer.ALIGNMENT_CENTER
	pr.add_theme_constant_override("separation", 12)
	pr.custom_minimum_size = Vector2(0, 40)
	v.add_child(pr)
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
	hand_box.custom_minimum_size = Vector2(0, 162)
	hand_box.add_theme_constant_override("separation", 12)
	v.add_child(hand_box)
	return m


func _overlay_base() -> Control:
	var o := Control.new()
	o.set_anchors_preset(Control.PRESET_FULL_RECT)
	o.visible = false
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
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


func _build_rules_overlay() -> void:
	rules_overlay = _overlay_base()
	var cc := CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	rules_overlay.add_child(cc)
	var p := PanelContainer.new()
	p.custom_minimum_size = Vector2(720, 560)
	cc.add_child(p)
	var v := VBoxContainer.new()
	p.add_child(v)
	var head := HBoxContainer.new()
	v.add_child(head)
	head.add_child(_label("Règles du Tock — variante « le 7 mange tout »", 20, D.GOLD_LIGHT))
	head.add_child(_spacer())
	head.add_child(_button("Fermer", func(): rules_overlay.visible = false))
	var txt := RichTextLabel.new()
	txt.bbcode_enabled = true
	txt.text = D.RULES_BBCODE
	txt.size_flags_vertical = Control.SIZE_EXPAND_FILL
	txt.add_theme_font_size_override("normal_font_size", 15)
	txt.add_theme_font_size_override("bold_font_size", 15)
	txt.add_theme_font_size_override("italics_font_size", 15)
	v.add_child(txt)
	add_child(rules_overlay)


func _show_rules() -> void:
	rules_overlay.visible = true


func _show_screen(which: String) -> void:
	if which == screen:
		return
	screen = which
	for k in screens:
		screens[k].visible = k == which


func _toast(text: String, error := false) -> void:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", _sb(Color(0.04, 0.08, 0.06, 0.95), 12, D.DANGER if error else Color(1, 1, 1, 0.15), 1))
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var l := _label(text, 15)
	p.add_child(l)
	toasts.add_child(p)
	get_tree().create_timer(4.0 if error else 3.2).timeout.connect(p.queue_free)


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
				if autotest:
					if autotest_join != "":
						Net.send_msg({"t": "join", "code": autotest_join, "name": player_name})
					else:
						Net.send_msg({"t": "create", "name": player_name})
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
			_toast(t, true)
			if autotest:
				print("[autotest] erreur serveur : ", t)
		"left":
			room = {}
			game = {}
			me = {}
			chat_msgs = []
			_render()


func _enqueue(msg: Dictionary) -> void:
	queue.append(msg)
	if not processing:
		_process_queue()


func _process_queue() -> void:
	processing = true
	while not queue.is_empty():
		var msg: Dictionary = queue.pop_front()
		var prev := game
		var r = msg.get("room")
		room = r if r is Dictionary else {}
		var m = msg.get("me")
		me = m if m is Dictionary else {}
		board.set_view(_seat() if _seat() >= 0 else 0)
		var g = msg.get("game")
		if g is Dictionary:
			g["pawns"] = D.to_int_grid(g.get("pawns"))
			g["fresh"] = D.to_bool_grid(g.get("fresh"))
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


func _after_state(prev: Dictionary) -> void:
	if game.is_empty():
		return
	if prev.is_empty() or int(prev.get("version", -1)) != int(game.get("version", -2)):
		sel_card = ""
		sel_pawn = ""
		hover_pawn = ""
		hover_target = ""
	var seat := _seat()
	var my_turn_now: bool = seat >= 0 and game.get("phase") == "play" and _int(game.get("turn")) == seat
	var my_turn_before: bool = not prev.is_empty() and prev.get("phase") == "play" and _int(prev.get("turn")) == seat
	if my_turn_now and not my_turn_before:
		_toast("À toi de jouer !")
		DisplayServer.window_request_attention()
	if not prev.is_empty() and prev.get("phase") == "exchange" and game.get("phase") == "play" and me.get("received") != null:
		_toast("%s t'a donné : %s" % [_seat_name(D.partner_of(seat)), D.card_name(str(me["received"]))])


# ============================================================================ utilitaires
func _int(v) -> int:
	return int(v) if v != null else -1


func _seat() -> int:
	return _int(room.get("yourSeat")) if not room.is_empty() else -1


func _seat_name(s: int) -> String:
	var seats: Array = room.get("seats", [])
	if s >= 0 and s < seats.size():
		var n := str(seats[s].get("name", ""))
		if n != "":
			return n
	return D.SEAT_NAMES[s] if s >= 0 else "?"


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


func _choices() -> Array:
	var acts := _actions()
	if acts.is_empty():
		return []
	if game.get("seven") != null:
		return acts.filter(func(a): return a.get("type") == "seven")
	if sel_card == "":
		return []
	return acts.filter(func(a): return a.get("card") == sel_card and a.get("type") != "discard")


func _texture_for(card: String) -> Texture2D:
	var key := card.to_upper()
	if card_textures.has(key):
		return card_textures[key]
	var r := D.rank_of(card).to_upper()
	if card_textures.has(r):
		return card_textures[r]
	return null


# ============================================================================ actions du joueur
func _on_create() -> void:
	var n := home_name.text.strip_edges()
	if n == "":
		_toast("Entre ton nom pour créer une partie.", true)
		home_name.grab_focus()
		return
	player_name = n
	_save_config()
	Net.send_msg({"t": "create", "name": n})


func _on_join() -> void:
	var n := home_name.text.strip_edges()
	var code := home_code.text.strip_edges().to_upper()
	if n == "":
		_toast("Entre ton nom pour rejoindre une partie.", true)
		home_name.grab_focus()
		return
	if code.length() < 4:
		_toast("Entre le code de la partie (5 caractères).", true)
		home_code.grab_focus()
		return
	player_name = n
	_save_config()
	Net.send_msg({"t": "join", "code": code, "name": n})


func _on_code_changed(t: String) -> void:
	var up := ""
	for ch in t.to_upper():
		if ch in "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789":
			up += ch
	if up != t:
		var caret := home_code.caret_column
		home_code.text = up
		home_code.caret_column = mini(caret, up.length())


func _on_server_changed() -> void:
	var u := home_server.text.strip_edges()
	if u == "" or u == server_url:
		return
	server_url = u
	_save_config()
	Net.connect_to(server_url)
	_load_server_card_images()


func _copy_code() -> void:
	DisplayServer.clipboard_set(str(room.get("code", "")))
	_toast("Code copié !")


func _on_leave_game() -> void:
	Net.send_msg({"t": "leave"})


func _set_tab(t: String) -> void:
	chat_tab = t
	log_text.visible = t == "log"
	chat_text.visible = t == "chat"
	chat_row_game.visible = t == "chat"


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
		_toast("Cette carte ne peut pas être jouée maintenant.")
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
			_toast("Choisis d'abord une carte.")
		return
	var r := "%d.%d" % [s, i]
	if sel_pawn != "":
		for a in ch:
			if a.get("type") == "swap" and _ref(a["pawn"]) == sel_pawn and _ref(a["with"]) == r:
				_act(a)
				return
	if int(game["pawns"][s][i]) == D.BASE:
		for a in ch:
			if a.get("type") == "enter" and int(a["pawn"][0]) == s:
				_act(a)
				return
	var mine := ch.filter(func(a): return a.get("pawn") != null and a.get("type") != "enter" and _ref(a["pawn"]) == r)
	if mine.is_empty():
		if sel_pawn != "":
			sel_pawn = ""
			_render_game()
		return
	if mine.size() == 1 and mine[0].get("type") != "swap":
		_act(mine[0])
		return
	sel_pawn = "" if sel_pawn == r else r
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
	conn_label.text = "● Connecté" if connected else "● Connexion au serveur…"
	conn_label.add_theme_color_override("font_color", Color("#5fd39a") if connected else D.DANGER)
	btn_create.disabled = not connected
	btn_join.disabled = not connected


func _clear(node: Node) -> void:
	for c in node.get_children():
		node.remove_child(c)
		c.queue_free()


func _render_lobby() -> void:
	lobby_code.text = str(room.get("code", ""))
	var host: bool = room.get("youAreHost", false)
	var seats: Array = room.get("seats", [])
	_clear(lobby_seats)
	for s in [0, 2, 1, 3]:
		var st: Dictionary = seats[s]
		var kind := str(st.get("kind", "empty"))
		var col: Color = D.SEAT_MAIN[s]
		var panel := PanelContainer.new()
		panel.custom_minimum_size = Vector2(0, 118)
		panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var you: bool = st.get("isYou", false)
		var sb := _sb(Color(col, 0.08 if kind == "empty" else 0.2), 14, D.GOLD if you else Color(col, 0.6), 3 if you else 2)
		sb.set_content_margin_all(12)
		panel.add_theme_stylebox_override("panel", sb)
		var v := VBoxContainer.new()
		panel.add_child(v)
		var top := HBoxContainer.new()
		v.add_child(top)
		top.add_child(_label("● " + str(D.SEAT_NAMES[s]), 15, col))
		top.add_child(_spacer())
		top.add_child(_label("Équipe " + str(D.TEAM_NAMES[D.team_of(s)]), 12, D.MUTED))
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
				tags.append("toi")
			if st.get("isHost", false):
				tags.append("hôte")
			if kind == "bot":
				tags.append("bot")
			if kind == "human" and not st.get("connected", true):
				tags.append("déconnecté")
			var txt := str(st.get("name", ""))
			if not tags.is_empty():
				txt += "  (" + ", ".join(PackedStringArray(tags)) + ")"
			v.add_child(_label(txt, 19))
			if host and not you:
				btns.add_child(_button("Retirer", func(): Net.send_msg({"t": "clear_seat", "seat": s})))
		v.add_child(btns)
		lobby_seats.add_child(panel)

	_clear(lobby_options)
	var o: Dictionary = room.get("options", {})
	var eats: bool = o.get("sevenEatsTeam", true)
	var blocked := str(o.get("blockedHand", "one"))
	if host:
		var cb := CheckBox.new()
		cb.text = "Le 7 mange aussi les pions de ton équipe"
		cb.button_pressed = eats
		cb.toggled.connect(func(on): Net.send_msg({"t": "options", "options": {"sevenEatsTeam": on}}))
		lobby_options.add_child(cb)
		var row := HBoxContainer.new()
		row.add_child(_label("Si aucune carte n'est jouable, défausser :", 15))
		var ob := OptionButton.new()
		ob.add_item("une carte")
		ob.add_item("toute sa main")
		ob.selected = 1 if blocked == "all" else 0
		ob.item_selected.connect(func(idx): Net.send_msg({"t": "options", "options": {"blockedHand": "all" if idx == 1 else "one"}}))
		row.add_child(ob)
		lobby_options.add_child(row)
	else:
		lobby_options.add_child(_label("Le 7 " + ("mange tous les pions, même ceux de ton équipe" if eats else "ne mange que les adversaires"), 15))
		lobby_options.add_child(_label("Joueur bloqué : il défausse " + ("toute sa main" if blocked == "all" else "une carte"), 15))

	var free := 0
	for st2 in seats:
		if st2.get("kind") == "empty":
			free += 1
	btn_start.visible = host
	if host:
		lobby_hint.text = ("%d place(s) libre(s) : elles seront prises par des bots." % free) if free > 0 else "Tout le monde est là !"
	else:
		lobby_hint.text = "En attente du lancement de la partie par l'hôte…"


func _render_game() -> void:
	if game.is_empty() or room.is_empty():
		return
	game_code.text = str(room.get("code", ""))
	game_deal.text = "Donne n°%d · %d cartes" % [_int(game.get("dealNo")), _int(game.get("cardsThisDeal"))]
	var seats: Array = room.get("seats", [])
	var names := []
	var subs := []
	var controlled: Array = game.get("controlled", [0, 1, 2, 3])
	for s in D.SEATS:
		var st: Dictionary = seats[s]
		names.append(str(st.get("name", "")))
		var sub := ""
		if st.get("kind") == "human" and not st.get("connected", true):
			sub = "pilote auto" if st.get("autopilot", false) else "déconnecté"
		elif int(controlled[s]) != s:
			sub = "joue " + str(D.SEAT_NAMES[int(controlled[s])])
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
		players_box.add_child(_label("ÉQUIPE " + str(D.TEAM_NAMES[team]).to_upper(), 12, D.MUTED))
		for s in [team, team + 2]:
			var st: Dictionary = seats[s]
			var row := PanelContainer.new()
			var active: bool = game.get("phase") == "play" and _int(game.get("turn")) == s
			var sb := _sb(Color(D.GOLD, 0.14) if active else Color(1, 1, 1, 0.05), 10, D.GOLD if active else Color(0, 0, 0, 0), 1 if active else 0)
			sb.set_content_margin_all(7)
			row.add_theme_stylebox_override("panel", sb)
			var h := HBoxContainer.new()
			row.add_child(h)
			h.add_child(_label("●", 16, D.SEAT_MAIN[s]))
			var nm := str(st.get("name", D.SEAT_NAMES[s]))
			var tags := []
			if st.get("isYou", false):
				tags.append("toi")
			if st.get("kind") == "bot":
				tags.append("bot")
			if st.get("kind") == "human" and not st.get("connected", true):
				tags.append("pilote auto" if st.get("autopilot", false) else "déconnecté")
			if not tags.is_empty():
				nm += " (" + ", ".join(PackedStringArray(tags)) + ")"
			var nl := _label(nm + ("  ◂" if active else ""), 15)
			nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			nl.clip_text = true
			h.add_child(nl)
			var home := 0
			for p in game["pawns"][s]:
				if int(p) >= D.HOME:
					home += 1
			var info := "%d cartes · maison %d/4" % [int(counts[s]), home]
			if game.get("phase") == "exchange":
				info = "carte donnée ✓" if bool(exchanged[s]) else "choisit…"
			h.add_child(_label(info, 12, D.MUTED))
			players_box.add_child(row)


func _render_log() -> void:
	var lines := []
	for l in game.get("log", []):
		var seat = l.get("seat")
		var txt := str(l.get("text", "")).replace("[", "(")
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


func _render_hand() -> void:
	_clear(hand_box)
	if me.is_empty():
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
	for c in me.get("hand", []):
		var card := str(c)
		var cv = CardView.new()
		cv.size_flags_vertical = Control.SIZE_SHRINK_END
		cv.setup(card, _texture_for(card))
		if exchanging or discard_mode:
			cv.pickable = true
		elif _is_my_turn() and sv == null:
			if playable.has(card):
				cv.playable = true
			else:
				cv.dimmed = true
		elif sv is Dictionary and str(sv.get("card", "")) == card and _int(game.get("turn")) == _seat():
			cv.selected = true
		cv.given = me.get("exchangeCard") == card
		cv.selected = cv.selected or sel_card == card
		cv.received = me.get("received") == card and game.get("phase") == "play"
		cv.pressed.connect(_on_card_clicked)
		hand_box.add_child(cv)


func _render_prompt() -> void:
	_clear(prompt_actions)
	var seat := _seat()
	var html := ""
	var phase := str(game.get("phase", ""))
	var turn := _int(game.get("turn"))
	var sv = game.get("seven")
	if phase == "over":
		var w := _int(game.get("winner"))
		html = "Victoire de l'équipe %s & %s !" % [_who(w), _who(w + 2)]
	elif seat < 0:
		html = "Échange des cartes entre partenaires…" if phase == "exchange" else "Au tour de %s…" % _who(turn)
	elif phase == "exchange":
		if me.get("exchangeCard") != null or sent_exchange_deal == _int(game.get("dealNo")):
			html = "Carte donnée à %s. En attente des autres…" % _who(D.partner_of(seat))
		else:
			html = "[color=#ffdf8a]Choisis une carte à donner à ton partenaire[/color] %s." % _who(D.partner_of(seat))
			if sel_card != "":
				var card := sel_card
				prompt_actions.add_child(_button("Donner " + D.card_name(card), func(): _give_card(card), true))
	elif turn != seat:
		html = "Au tour de %s%s…" % [_who(turn), " (répartit son 7)" if sv is Dictionary else ""]
	elif busy or sent_act_version == int(game.get("version", -1)):
		html = "…"
	else:
		var acts: Array = me.get("actions", [])
		if sv is Dictionary:
			html = "[color=#ffdf8a]7 en cours : il reste [b]%d[/b] pas à répartir.[/color] Choisis un pion." % int(sv["remaining"])
			if sel_pawn != "":
				for a in acts:
					if a.get("type") == "seven" and _ref(a["pawn"]) == sel_pawn:
						var act_a: Dictionary = a
						prompt_actions.add_child(_button(str(a.get("label", "")), func(): _act(act_a)))
			for a in acts:
				if a.get("type") == "seven_cancel":
					var cancel_a: Dictionary = a
					prompt_actions.add_child(_button("Annuler le 7", func(): _act(cancel_a)))
		elif not acts.is_empty() and acts[0].get("type") == "discard_all":
			html = "[color=#ffdf8a]Aucune carte jouable…[/color]"
			var all_a: Dictionary = acts[0]
			prompt_actions.add_child(_button("Défausser ma main", func(): _act(all_a), true))
		elif not acts.is_empty() and acts[0].get("type") == "discard":
			html = "[color=#ffdf8a]Aucune carte jouable : choisis une carte à défausser.[/color]"
			if sel_card != "":
				for a in acts:
					if a.get("card") == sel_card:
						var d_a: Dictionary = a
						prompt_actions.add_child(_button("Défausser " + D.card_name(sel_card), func(): _act(d_a), true))
		elif sel_card == "":
			html = "[color=#ffdf8a]À toi de jouer ! Choisis une carte.[/color]"
		else:
			var ch := _choices()
			if sel_pawn != "":
				var sel := ch.filter(func(a): return a.get("pawn") != null and _ref(a["pawn"]) == sel_pawn)
				if not sel.is_empty() and sel[0].get("type") == "swap":
					html = "[color=#ffdf8a]Valet : clique sur le pion à échanger.[/color]"
					for a in sel:
						var sw: Dictionary = a
						prompt_actions.add_child(_button("<-> " + str(D.SEAT_NAMES[int(a["with"][0])]), func(): _act(sw)))
				else:
					html = "[color=#ffdf8a]7 : combien de pas pour ce pion ?[/color]"
					for a in sel:
						var st_a: Dictionary = a
						prompt_actions.add_child(_button(str(a.get("label", "")), func(): _act(st_a)))
			elif D.rank_of(sel_card) == "J":
				html = "[color=#ffdf8a]%s : choisis un de tes pions à échanger.[/color]" % D.card_name(sel_card)
			elif D.rank_of(sel_card) == "7":
				html = "[color=#ffdf8a]7 : choisis le premier pion à avancer (le 7 se répartit).[/color]"
			else:
				html = "[color=#ffdf8a]%s — %s : clique sur un pion.[/color]" % [D.card_name(sel_card), D.power_text(sel_card)]
			prompt_actions.add_child(_button("Changer de carte", _unselect_card))
	prompt_label.text = html


func _unselect_card() -> void:
	sel_card = ""
	sel_pawn = ""
	_render_game()


func _render_marks() -> void:
	if busy or game.is_empty():
		board.set_marks({})
		return
	var m := {"movable": {}, "selected": sel_pawn, "swap_targets": {}, "captures": {}, "targets": [], "path": null}
	var ch := _choices()
	for a in ch:
		if a.get("type") == "enter":
			var s := int(a["pawn"][0])
			for j in D.PAWNS:
				if int(game["pawns"][s][j]) == D.BASE:
					m["movable"]["%d.%d" % [s, j]] = true
		elif a.get("pawn") != null:
			m["movable"][_ref(a["pawn"])] = true
	if sel_pawn != "":
		for a in ch:
			if a.get("pawn") == null or _ref(a["pawn"]) != sel_pawn:
				continue
			if a.get("type") == "swap":
				m["swap_targets"][_ref(a["with"])] = true
			elif a.get("type") != "enter":
				m["targets"].append({"key": a["key"], "owner": int(a["pawn"][0]), "idx": int(a["pawn"][1]), "pos": int(a["to"]), "label": str(int(a["steps"])) if a.get("type") == "seven" else "", "ghost": false})
	var preview = null
	if hover_target != "":
		for a in ch:
			if a.get("key") == hover_target:
				preview = a
	elif hover_pawn != "":
		var parts := hover_pawn.split(".")
		var hs := int(parts[0])
		var hi := int(parts[1])
		if sel_pawn != "":
			for a in ch:
				if a.get("type") == "swap" and _ref(a["pawn"]) == sel_pawn and _ref(a["with"]) == hover_pawn:
					preview = a
		else:
			var list := []
			for a in ch:
				if int(game["pawns"][hs][hi]) == D.BASE:
					if a.get("type") == "enter" and int(a["pawn"][0]) == hs:
						list.append(a)
				elif a.get("pawn") != null and a.get("type") != "enter" and _ref(a["pawn"]) == hover_pawn:
					list.append(a)
			if list.size() == 1 and list[0].get("type") != "swap":
				preview = list[0]
	if preview is Dictionary and preview.get("type") != "swap":
		m["path"] = {"owner": int(preview["pawn"][0]), "idx": int(preview["pawn"][1]), "path": preview.get("path", [])}
		var exists := false
		for t in m["targets"]:
			if t["key"] == preview["key"]:
				exists = true
		if not exists:
			m["targets"].append({"key": preview["key"], "owner": int(preview["pawn"][0]), "idx": int(preview["pawn"][1]), "pos": int(preview["to"]), "label": "", "ghost": true})
		for c in preview.get("captures", []):
			m["captures"][_ref(c)] = true
	board.set_marks(m)


func _render_win() -> void:
	var show: bool = game.get("phase") == "over" and win_closed_for != "%s:%d" % [str(room.get("code", "")), int(game.get("version", 0))]
	win_overlay.visible = show
	if not show:
		return
	var team := _int(game.get("winner"))
	var seat := _seat()
	win_title.text = "Partie terminée" if seat < 0 else ("Victoire !" if D.team_of(seat) == team else "Défaite…")
	win_sub.text = "L'équipe %s & %s a rentré ses 8 pions." % [_seat_name(team), _seat_name(team + 2)]
	_clear(win_actions)
	if room.get("youAreHost", false):
		win_actions.add_child(_button("Rejouer", func(): Net.send_msg({"t": "start"}), true))
		win_actions.add_child(_button("Retour au salon", func(): Net.send_msg({"t": "to_lobby"})))
	else:
		win_actions.add_child(_label("L'hôte peut relancer une partie.", 14, D.MUTED))
	win_actions.add_child(_button("Voir le plateau", _close_win))


func _close_win() -> void:
	win_closed_for = "%s:%d" % [str(room.get("code", "")), int(game.get("version", 0))]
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
	var s := server_url.replace("wss://", "https://").replace("ws://", "http://")
	if s.ends_with("/ws"):
		s = s.substr(0, s.length() - 3)
	return s


## Images déposées sur le serveur (web/assets/cards/) : partagées par les clients web et Godot.
func _load_server_card_images() -> void:
	var base := _http_base()
	if not base.begins_with("http"):
		return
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
	for f in data.get("files", []):
		var fname := str(f)
		var key := _card_key(fname)
		if card_textures.has(key):
			continue
		var dl := HTTPRequest.new()
		add_child(dl)
		dl.request_completed.connect(_on_card_image.bind(dl, fname, key))
		var url := base + str(data.get("base", "/assets/cards/")) + fname.uri_encode()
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
	if room.is_empty() or finishing:
		return
	if room.get("status") == "lobby":
		if room.get("youAreHost", false) and not started_game and autotest_join == "":
			started_game = true
			print("[autotest] partie créée : ", room.get("code"))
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
			_give_card(str(hand[0]))
		return
	if not _is_my_turn():
		return
	var acts := _actions().filter(func(a): return a.get("type") != "seven_cancel")
	if acts.is_empty():
		return
	var a: Dictionary = acts[randi() % acts.size()]
	# Passe par l'interface comme un joueur : sélection de la carte puis du pion quand c'est possible.
	if a.has("card") and game.get("seven") == null and a.get("type") != "discard" and a.get("type") != "discard_all":
		_on_card_clicked(str(a["card"]))
	autotest_moves += 1
	print("[autotest] coup %d : %s" % [autotest_moves, a.get("label", a.get("key"))])
	_act(a)
	if autotest_moves >= autotest_limit:
		await get_tree().create_timer(2.0).timeout
		_autotest_finish(0, "%d coups joués" % autotest_moves)


func _autotest_finish(code: int, why: String) -> void:
	if finishing:
		return
	finishing = true
	print("[autotest] fin (%d) : %s" % [code, why])
	if screenshot_path != "" and DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		if img != null and img.save_png(screenshot_path) == OK:
			print("[autotest] capture : ", screenshot_path)
	get_tree().quit(code)
