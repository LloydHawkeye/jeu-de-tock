## Jeu du Tock : écrans accueil / salon / partie. On y joue en ligne (Epic Online Services, en P2P :
## autoload Online, scripts/online/) ou sur le réseau local (un des jeux héberge : autoload Host, scripts/host/).
## Toute l'interface est construite en code pour rester lisible sans l'éditeur.
##
## Arguments utiles (après « -- ») :
##   --server=ws://hote:3000/ws   adresse du réseau local à utiliser (jeu qui héberge)
##   --name=Ginette               nom du joueur
##   --fresh-id                   nouvel identifiant de joueur (chaque fenêtre ouverte en même temps sur un PC prend
##                                déjà le sien : voir _other_instance_running) ; --client-id=… : identifiant imposé (test)
##   --autotest [--host] [--join=CODE] [--moves=40] [--screenshot=chemin.png] [--tour=dossier]
##              [--table=eater=K,jackMove=true] [--nudge-ms=3000]
##              [--online-host[=private]] [--online-join=CODE] [--wait-humans=2]
##                                partie automatique de test (--host : ce jeu héberge sur le réseau local ;
##                                --online-host : il héberge une partie en ligne, publique ou privée ;
##                                --online-join : rejoint la partie en ligne de ce code ; --wait-humans : l'hôte
##                                attend ce nombre de joueurs avant de lancer ; --tour : captures d'écran ;
##                                --table : règles de la table posées par l'hôte avant de lancer la partie ;
##                                --nudge-ms : délai du rappel « c'est ton tour », capturé par la visite)
##   --host-only [--port=3000]    voir scripts/host/host.gd ; --eos-cache=nom : voir scripts/online/online.gd
extends Control

const D = preload("res://scripts/tock_data.gd")
const L = preload("res://scripts/i18n.gd")
const BoardView = preload("res://scripts/board_view.gd")
const RESEND_MS := 5000 # coup envoyé sans réponse : on redemande l'état de la partie
const LEAVE_MS := 4000 # « Quitter » sans réponse de l'hôte : on part quand même
const REPLACE_AFTER_MS := 45000 # l'hôte peut remplacer par un bot un joueur attendu depuis ce temps
const CardView = preload("res://scripts/card_view.gd")
const SoundFx = preload("res://scripts/sound.gd")
const DiscordPresence = preload("res://scripts/discord.gd")
const Tuto = preload("res://scripts/tutorial.gd")
const Engine2 = preload("res://scripts/host/engine.gd") # moteur, pour les leçons du tutoriel jouées sans hôte
const Credits = preload("res://scripts/credits.gd")
const Journal = preload("res://scripts/journal.gd")

const CONFIG_PATH := "user://tock.cfg"
## Adresse du réseau local : vide tant que le joueur n'en a pas collé une (jusqu'à la 1.2.2, le serveur Node de
## cet ordinateur, ws://localhost:3000/ws, remplacé à la lecture de tock.cfg par OLD_DEFAULT_SERVER).
const DEFAULT_SERVER := ""
const OLD_DEFAULT_SERVER := "ws://localhost:3000/ws"
const IMAGE_EXT := ["png", "jpg", "jpeg", "webp", "svg"]
const ALIASES := {"ROI": "K", "DAME": "Q", "VALET": "J", "AS": "A", "DOS": "BACK", "JOKER": "JK"}
const BOT_LEVELS := ["facile", "moyen", "fort", "expert"]
const BASE_SIZE := Vector2i(1280, 800) # taille de référence de l'interface (project.godot)
const HAND_ZOOM := 1.3 # cartes de la main plus grandes que CardView.BASE_SIZE, pour bien se lire
## Hauteur de la main (à ×1) : une carte (134) et la place de la soulever quand elle est choisie (16).
const HAND_HEIGHT := 152.0
## Tailles des cartes de la main au choix du joueur (bouton « Cartes : ... »).
const CARD_SIZES := [[0.85, "petites"], [1.0, "moyennes"], [1.2, "grandes"]]
const BG_COLOR := Color("#123326") # fond de l'écran
const WINDOW_COLOR := Color("#0d261c") # fond des fenêtres (règles, options…) et des menus
const GAMES_REFRESH_MS := 20000 # actualisation de la liste des parties publiques
## Une partie en ligne créée il y a quelques secondes met un moment à apparaître chez Epic (7 à 8 s) :
## la recherche par code réessaie pendant ce temps avant de dire qu'elle n'existe pas.
const FIND_RETRY_MS := 12000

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
var jack_choice := {} # Valet +11 qui arrive sur un pion qu'on pourrait aussi échanger : {move, swap}, au joueur de choisir
var hover_pawn := ""
var hover_target := ""
var busy := false
var sent_exchange_deal := -1
var deal_anim := -1 # donne dont les cartes doivent encore arriver une à une dans la main
var deal_times: Array = [] # instants (s) où mes cartes arrivent dans la main, une à une
const DEAL_FIRST := 0.3 # première carte dans la main, après l'annonce de la donne (s)
const DEAL_GAP := 0.11 # d'une carte à la suivante (s)
var deal_t0 := 0 # début de cette distribution (ms)
var recv_card := "" # carte donnée par le partenaire, qui doit encore arriver dans la main
var recv_t0 := 0 # fin de l'échange des cartes (ms)
const RECV_AT := 0.3 # la carte reçue arrive après le départ de la carte donnée (s)
var sent_act_version := -1
var sent_at := 0 # dernier coup (ou carte donnée) envoyé ; sans réponse au bout de RESEND_MS, on redemande l'état
var last_code := "" # dernière partie en ligne rejointe (« Reprendre la partie »), et l'identifiant qu'on y avait
var last_id := ""
var last_ts := 0.0
var btn_resume: Button
var leave_at := 0 # « Quitter » envoyé, pas encore confirmé
var autopilot_at := {} # place → instant où un bot jouera pour ce joueur déconnecté
var absent_banner: PanelContainer # « Ginette a perdu la connexion : un bot joue à sa place dans 24 s »
var absent_text: Label
var absent_button: Button
var absent_seats: Array = []
var top_spacer: Control
var table_rules: PanelContainer # rappel des règles de la table, à gauche du plateau
var table_rules_text: RichTextLabel
var awaited_key := "" # ce qu'on attend (donne, phase, joueur) et depuis quand
var awaited_since := 0
var absent_tick := 0
var queue: Array = []
var processing := false
var screen := ""
var chat_tab := "log"
var win_closed_for := ""
var game_serial := 0 # augmente à chaque nouvelle partie reçue
var card_textures := {}
var card_files := {} # clé de carte → image intégrée au jeu (assets/cards/), décodée à sa première utilisation (_tex)
var fresh_id := false
## Identifiant de joueur gardé dans tock.cfg (pour reprendre sa place après avoir relancé le jeu). Chaque jeu ouvert en
## même temps sur ce PC prend le sien (voir _other_instance_running) : avec le même, deux fenêtres dans une même partie
## se chassaient l'une l'autre sans fin (« Cette session a été ouverte ailleurs »).
var persist_client_id := ""
var instance_file := "" # user://instance-<pid>.txt, mis à jour toutes les 2 s tant que ce jeu est ouvert
var instance_touch_at := 0
var hover_card := ""
var pending := {} # message à envoyer dès que la connexion au serveur choisi est ouverte
var pending_since := 0
var server_info := {"lanUrls": []}
var local_open := false # section « Réseau local » de l'accueil dépliée
var online_public := true # partie en ligne à créer : publique (par défaut, dans la liste) ou privée
var online_busy := false # recherche ou création d'une partie en ligne en cours
var online_info := "" # ce qui est en cours (« Recherche de la partie… »)
var online_ad_pending := false # partie en ligne demandée : l'annoncer dès que son code est connu
var fullscreen := false
var volume := 70 # volume des sons (%), 70 au premier lancement ; 0 : coupé
var lang := "" # langue de l'interface ("fr", "en") ; vide : celle du système
var rules_panel: PanelContainer
var rules_title: Label
var rules_scroll: ScrollContainer
var rules_body: VBoxContainer
var options_overlay: Control
var opt_lang: OptionButton
var opt_volume: HSlider
var opt_volume_text: Label
var volume_preview_ms := 0 # dernier son d'essai du réglage du volume
var opt_cards: OptionButton
var opt_full: CheckButton
var opt_colorblind: CheckButton
var colorblind := false
var opt_discord: CheckButton
var discord_on := true # activité Discord (« Joue à Tock! »)
var discord: Node
var discord_at := 0
var discord_key := ""
var discord_since := 0
# Tutoriel : pages de présentation, puis partie d'initiation contre 3 bots faciles, avec des conseils (tutorial.gd).
var tuto := false # la partie en cours est la partie d'initiation
var tuto_setup := false # salon du tutoriel créé : il reste à asseoir les bots et lancer la partie
var tuto_seen := {}
var tuto_tip := "" # conseil affiché
# Tutoriel joué (bouton « Apprendre à jouer ») : leçons sur des positions préparées, jouées sans réseau ni hôte.
var tuto_play := false
var tuto_state := {} # partie du moteur de la leçon en cours
var tuto_k := 0 # leçon en cours (Tuto.LESSONS.size() : fin)
var tuto_done := false # coup de la leçon joué : explication et « Suivant »
var tuto_ver := 0
var tuto_btns: HFlowContainer
var tuto_box: PanelContainer # conseil, à gauche du plateau
var tuto_title: Label
var tuto_text: RichTextLabel
var card_size := 1 # taille des cartes de la main : indice dans CARD_SIZES
var card_scale := HAND_ZOOM # taille des cartes de la main (×1,3 pour un écran de 800 de haut, plus sur un écran plus haut)

# --- test automatique
var autotest := false
var autotest_host := false
var autotest_fullscreen := false # --check-fullscreen : plein écran puis fenêtré, deux fois (réglages non enregistrés)
var autotest_tuto := false # --tuto : pages du tutoriel puis partie d'initiation
var autotest_table := {} # --table=eater=K,jackMove=true : règles de la table posées avant de lancer la partie

## Rappel « c'est ton tour » (voir _check_nudge) : premier rappel nudge_first_ms après le début de mon tour,
## puis le son toutes les nudge_repeat_ms si je ne touche à rien.
var nudge_first_ms := 20000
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
var autotest_online_host := "" # « public » ou « private » : héberge une partie en ligne
var autotest_online_join := "" # code d'une partie en ligne à rejoindre
var autotest_client_id := "" # --client-id= : identifiant de joueur imposé (test)
var autotest_wait_humans := 1 # l'hôte lance la partie quand ce nombre de joueurs est assis
var autotest_restart_after := 0 # quitter puis relancer une partie après N coups (même hébergement)
var restarted := false
var autotest_limit := 40
var autotest_soak := 0.0 # --soak=SECONDES : parties enchaînées (revanches), avec la mémoire toutes les 30 s (test d'endurance)
var autotest_games := 0
var autotest_moves := 0
var screenshot_path := ""
var tour_dir := ""
var tour_done := {}
var tour_busy := false
var started_game := false
var finishing := false
var finish_pending := false # dernier coup du test joué : fin dans 2 s (une seule attente, voir _autotest_step)

# --- noeuds
var screens := {}
var home_name: LineEdit
var home_code: LineEdit
var home_server: LineEdit
var home_host_row: HBoxContainer
var home_host_label: Label
var conn_label: Label
var btn_host: Button
var btn_create: Button
var btn_join: Button
var online_box: VBoxContainer # section « Jouer en ligne »
var online_status: Label
var online_code: LineEdit
var online_private_check: CheckBox # « Partie privée » ; décochée, la partie est publique (dans la liste)
var btn_online_create: Button
var btn_online_join: Button
var games_box: VBoxContainer # liste des parties publiques
var btn_games_refresh: Button
var local_toggle: Button
var local_box: VBoxContainer # section « Réseau local » (repliée par défaut)
var games_refresh_at := 0 # prochaine actualisation automatique de la liste (ms)
var credits_overlay: Control
var credits_panel: PanelContainer
var credits_body: VBoxContainer
var credits_scroll: ScrollContainer
var credits_title: Label
var credits_legal := false # la fenêtre montre la confidentialité et le contrat de licence
var btn_legal: Button
var lobby_kind: Label # « Partie en ligne publique — code… » au-dessus du code, dans le salon
var lobby_code: Label
var lobby_seats: GridContainer
var lobby_options: VBoxContainer
var opt_eats: CheckBox
var opt_eater: OptionButton
var opt_jack_move: CheckBox
var opt_blocked: OptionButton
var opt_deal: OptionButton
var opt_five: OptionButton
var opt_jokers: CheckBox
var opt_note: Label
var lobby_hint: Label
var invite_addr: LineEdit
var invite_printed := false # test automatique : adresse d'invitation affichée une fois dans la sortie
var invite_rows: VBoxContainer # adresse du réseau local, cachée pour une partie en ligne
var invite_hint: Label
var invite_private: CheckBox # partie en ligne : l'hôte la rend privée, ou publique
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
var confirm_overlay: Control # confirmation : quitter le jeu, arrêter l'hébergement…
var confirm_title: Label
var confirm_sub: Label
var confirm_ok: Button
var confirm_action := Callable()
var autotest_stop_after := 0 # --stop-after=N : l'hôte retourne à l'accueil puis arrête l'hébergement (test)
var stop_requested := false
var autotest_leave_lobby := false # --leave-lobby : l'hôte clique « Quitter » dans son salon (test)
var leave_requested := false
var autotest_acts := 0
var autotest_lose_act := 0 # --lose-act=N : le Nᵉ coup n'est jamais envoyé, comme perdu dans une coupure (test)
var autotest_mute_after := 0 # --mute-after=N --mute-ms=M : après N coups, connexion muette pendant M ms (test)
var autotest_mute_ms := 600000
var autotest_check_lang := false # --check-lang : changer de langue pendant la partie change les cartes (test)
var toasts: VBoxContainer


func _ready() -> void:
	if Host.host_only:
		return # serveur sans interface : tout est géré par l'autoload Host
	_load_config()
	_parse_args()
	if not autotest and not fresh_id:
		_touch_instance_file()
		if _other_instance_running():
			client_id = _random_id() # un autre jeu est déjà ouvert sur ce PC : il garde l'identifiant de tock.cfg
			print("Un autre jeu Tock est déjà ouvert sur ce PC : celui-ci prend son propre identifiant de joueur.")
	# Langue avant de construire l'interface.
	if lang == "":
		lang = L.default_lang()
	L.set_lang(lang)
	get_window().size_changed.connect(_fit_scale)
	_fit_scale()
	theme = _make_theme()
	sound = SoundFx.new()
	sound.volume = volume / 100.0
	add_child(sound)
	discord = DiscordPresence.new()
	discord.enabled = discord_on and not autotest
	add_child(discord)
	_build_ui()
	Net.connected.connect(_on_connected)
	Net.disconnected.connect(_on_disconnected)
	Net.message_received.connect(_on_message)
	Host.changed.connect(_on_host_changed)
	Online.changed.connect(_render_online)
	Online.games_listed.connect(func(_g): _render_games())
	if not autotest:
		Journal.start(L.lang)
	_update_title()
	_show_screen("home")
	_render_conn()
	_render_online()
	_index_card_images()
	if colorblind:
		_set_colorblind(true)
	if fullscreen and not autotest:
		_set_fullscreen(true)
	if autotest:
		if autotest_soak > 0:
			get_tree().create_timer(autotest_soak, true, false, true).timeout.connect(func(): _autotest_finish(0, "endurance : %d partie(s), %d coups" % [autotest_games, autotest_moves]))
			_soak_stats()
		else:
			get_tree().create_timer(240.0).timeout.connect(func(): _autotest_finish(1, "délai dépassé"))
		if tour_dir != "":
			DirAccess.make_dir_recursive_absolute(tour_dir)
			await _tour_shot("1-accueil")
			_show_options()
			await _tour_shot("1b-options")
			options_overlay.visible = false
			_show_credits()
			await _tour_shot("1c-credits")
			_show_credits(true)
			await _tour_shot("1e-confidentialite")
			credits_scroll.scroll_vertical = 100000
			await _tour_shot("1f-licence")
			credits_overlay.visible = false
			var was_open := local_open
			_set_local_open(true, false)
			await _tour_shot("1g-accueil-reseau-local")
			_set_local_open(was_open, false)
			if Online.available() and (autotest_online_host != "" or autotest_online_join != ""):
				# Accueil connecté à Epic, avec la liste des parties publiques.
				if await Online.ensure_ready_async():
					await Online.list_public_async()
				await _tour_shot("1d-accueil-en-ligne")
	if autotest and autotest_online_host != "":
		online_private_check.button_pressed = autotest_online_host == "private"
		_on_create_online()
	elif autotest and autotest_online_join != "":
		# Comme un joueur : tape le code dans « Jouer en ligne » puis clique sur « Rejoindre ».
		online_code.text = autotest_online_join
		_on_join_online()
	elif autotest and autotest_fullscreen:
		_check_fullscreen()
	elif autotest and autotest_tuto:
		_tuto_autotest()
	elif autotest and autotest_host:
		_on_host()
	elif autotest and autotest_invite != "":
		# Comme un joueur : colle le lien reçu dans la case du code puis clique sur « Rejoindre ».
		_set_local_open(true)
		home_code.text = autotest_invite
		_on_code_changed(autotest_invite)
		print("[autotest] lien collé : serveur %s, code %s" % [home_server.text, home_code.text])
		_on_join()
	elif (autotest or local_open) and server_url != "":
		# Adresse de la section « Réseau local » : on s'y connecte quand elle est dépliée.
		Net.connect_to(server_url)
	if not autotest:
		Online.start() # connexion à Epic dès l'accueil : la liste des parties publiques arrive plus vite
	_render_conn()
	if autotest:
		print("[autotest] serveur : ", Net.url)
		print("[autotest] sons : %d fichier(s) chargé(s)" % sound.loaded_files)


## Netteté : l'interface (prévue pour 1280×800) n'est agrandie que par des facteurs entiers, ×1 en 1080p,
## ×2 en 4K. Elle remplit l'écran en gagnant de la place, dessinée pixel pour pixel. Agrandie ×1,35 pour
## remplir un écran 1080p, chaque lettre et chaque bord tombaient entre deux pixels : texte flou, comme rogné. Une fenêtre plus petite que 1280×800 est réduite, pour tout montrer.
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
		elif k.keycode == KEY_F8:
			_copy_report()
			accept_event()
		elif k.keycode == KEY_ESCAPE:
			if confirm_overlay.visible:
				confirm_overlay.visible = false
			elif credits_overlay.visible:
				credits_overlay.visible = false
			elif rules_overlay.visible:
				rules_overlay.visible = false
			elif sel_card != "" or sel_pawn != "":
				sel_card = ""
				sel_pawn = ""
				_render_game()
			accept_event()


func _process(_delta: float) -> void:
	_check_answer()
	if Time.get_ticks_msec() >= discord_at:
		discord_at = Time.get_ticks_msec() + 1000
		_update_discord()
	if not pending.is_empty():
		var eos := Net.url.begins_with(Net.EOS_SCHEME)
		# En ligne, la connexion passe parfois par le relais d'Epic : elle peut prendre un peu plus de temps.
		if Time.get_ticks_msec() - pending_since > (30000 if eos else 10000):
			if eos:
				_toast(_t("Impossible de joindre l'hôte de la partie : son jeu est peut-être fermé, ou ta connexion bloque le jeu en ligne."), true)
				Net.disconnect_from_server()
			else:
				_toast(_t("Impossible de joindre le serveur {0}. Vérifie l'adresse (ou que la partie est toujours hébergée).", [Net.url]), true)
			pending = {}
			_render_conn()
			_render_online()
	# Partie en ligne finie et vide (plus personne) : ce jeu n'a plus rien à héberger. On attend que l'interface ait
	# quitté le salon (message « left » reçu) : arrêté plus tôt, l'hébergement coupait la connexion avant ce message,
	# et l'interface restait sur un salon fantôme.
	if Host.is_running() and not Host.lan and Host.mgr.rooms.is_empty() and room.is_empty() and not online_ad_pending and pending.is_empty() and not online_busy:
		_on_stop_hosting()
	# Liste des parties publiques, actualisée toute seule tant que l'accueil est affiché.
	if screen == "home" and not autotest and Online.is_ready() and not Online.listing and Time.get_ticks_msec() >= games_refresh_at:
		games_refresh_at = Time.get_ticks_msec() + GAMES_REFRESH_MS
		Online.list_public_async()
	if instance_file != "" and Time.get_ticks_msec() >= instance_touch_at:
		_touch_instance_file()
	_check_nudge()


## Dernier geste (souris, clavier, toucher) : le son du rappel ne revient que si je n'ai touché à rien.
func _input(event: InputEvent) -> void:
	if event is InputEventMouse or event is InputEventKey or event is InputEventScreenTouch or event is InputEventScreenDrag:
		nudge_last_activity = Time.get_ticks_msec()


## Messages restés sans réponse (connexion coupée au mauvais moment) : un coup perdu laisserait la table attendre un
## joueur qui croit avoir joué. On redemande l'état, et on peut rejouer. « Quitter » sans réponse : on part quand même.
func _check_answer() -> void:
	var now := Time.get_ticks_msec()
	if leave_at > 0 and now - leave_at > LEAVE_MS:
		leave_at = 0
		if not room.is_empty():
			Journal.add("« Quitter » sans réponse de l'hôte : départ quand même")
			_leave_locally()
	if screen != "game" or game.is_empty() or busy or processing:
		return
	var waiting: bool = sent_act_version == int(game.get("version", -1)) and _is_my_turn()
	if game.get("phase") == "exchange" and not me.is_empty():
		waiting = me.get("exchangeCard") == null and sent_exchange_deal == _int(game.get("dealNo"))
	if waiting and now - sent_at > RESEND_MS and Net.is_open():
		sent_at = now
		print("[réseau] coup sans réponse : on redemande l'état de la partie")
		Journal.add("coup sans réponse : état redemandé, %s" % _where())
		Net.send_msg({"t": "hello", "clientId": client_id, "name": player_name})
	# Compte à rebours d'un joueur absent, et bouton de l'hôte qui apparaît après un moment.
	if now - absent_tick >= 1000:
		absent_tick = now
		_render_absent()


## Places que la partie attend : celle du tour, ou celles qui n'ont pas donné leur carte.
func _awaited_seats() -> Array:
	if room.get("status") != "playing" or game.is_empty():
		return []
	if game.get("phase") == "exchange":
		var out := []
		var ex: Array = game.get("exchanged", [])
		for s in ex.size():
			if not bool(ex[s]):
				out.append(s)
		return out
	return [_int(game.get("turn"))] if game.get("phase") == "play" and game.get("turn") != null else []


## Règles de la table, en lignes courtes : celles qui changent la façon de jouer.
func _fill_table_rules() -> void:
	var o: Dictionary = room.get("options", {})
	var lines := []
	var king := str(o.get("eater", "K")) != "7"
	lines.append(_t("Le Roi mange tout sur son passage") if king else _t("Le 7 mange tout sur son passage"))
	lines.append(_t("Il mange aussi ton équipe") if bool(o.get("sevenEatsTeam", true)) else _t("Il ne mange que les adversaires"))
	lines.append(_t("Donnes de 5, 4, 4 cartes") if str(o.get("dealMode", "classic")) != "five" else _t("Donnes de 5 cartes"))
	lines.append(_t("Bloqué sans pion en jeu : toute la main défaussée") if str(o.get("blockedHand", "all")) == "all" else _t("Bloqué : une carte défaussée"))
	if bool(o.get("jokers", false)):
		lines.append(_t("Avec 2 jokers"))
	if bool(o.get("jackMove", false)):
		lines.append(_t("Valet : échanger ou avancer de 11"))
	if str(o.get("fiveMove", "own")) == "any":
		lines.append(_t("Le 5 avance n'importe quel pion"))
	elif str(o.get("fiveMove", "own")) == "others":
		lines.append(_t("Le 5 avance un pion des autres joueurs"))
	var text := "
".join(PackedStringArray(lines.map(func(l): return "• " + l)))
	if table_rules_text.text != text:
		table_rules_text.text = text
	_place_table_rules()


## Le rappel se place contre le bord gauche de l'écran, dans l'espace libre à gauche du plateau dessiné (un carré
## centré), seulement s'il y tient.
func _place_table_rules() -> void:
	if table_rules == null:
		return
	var left: float = board.global_position.x # du bord de l'écran au bord gauche du contrôle du plateau
	var free: float = left + (board.size.x - minf(board.size.x, board.size.y)) / 2.0
	var w := minf(free - 24.0, 250.0)
	table_rules.visible = w >= 170.0 and not tuto
	if table_rules.visible:
		table_rules.position = Vector2(12.0 - left, 8.0)
		table_rules.size = Vector2(w, 0)
		table_rules.custom_minimum_size = Vector2(w, 0)
	# Conseil du tutoriel : à la place du rappel des règles (par-dessus le bord du plateau s'il manque de place).
	if tuto_box != null and tuto_box.visible:
		var tw := maxf(w, 260.0)
		tuto_box.position = Vector2(12.0 - left, 8.0)
		tuto_box.size = Vector2(tw, 0)
		tuto_box.custom_minimum_size = Vector2(tw, 0)


## Bandeau du joueur absent (d'abord celui qu'on attend) : ce qui se passe, et le bouton de l'hôte pour débloquer la table.
func _render_absent() -> void:
	if absent_banner == null:
		return
	var key := "%s:%s:%s" % [game.get("dealNo"), game.get("phase"), game.get("turn")]
	if key != awaited_key:
		awaited_key = key
		awaited_since = Time.get_ticks_msec()
	absent_seats = []
	var late := -1 # joueur connecté, mais attendu depuis longtemps (hôte seulement)
	var left := 0 # délai le plus court avant qu'un bot joue, parmi les absents attendus (sinon parmi tous)
	var left_awaited := false
	if room.get("status") == "playing" and not game.is_empty():
		var awaited := _awaited_seats()
		for s in D.SEATS:
			var st: Dictionary = room["seats"][s]
			if st.get("kind") != "human" or s == _seat():
				continue
			if not st.get("connected", true):
				absent_seats.append(s)
				var l := int(ceilf((int(autopilot_at.get(s, 0)) - Time.get_ticks_msec()) / 1000.0))
				var aw: bool = awaited.has(s)
				if l > 0 and (left == 0 or (aw and not left_awaited) or (aw == left_awaited and l < left)):
					left = l
					left_awaited = aw
			elif late < 0 and room.get("youAreHost", false) and awaited.has(s) and Time.get_ticks_msec() - awaited_since > REPLACE_AFTER_MS:
				late = s
	var text := ""
	if absent_seats.size() > 1:
		text = _t("{0} joueurs absents · bot dans {1} s", [absent_seats.size(), left]) if left > 0 else _t("{0} joueurs absents · des bots jouent", [absent_seats.size()])
	elif absent_seats.size() == 1:
		var who := _seat_name(absent_seats[0])
		if room["seats"][absent_seats[0]].get("left", false):
			text = _t("{0} a quitté · bot dans {1} s", [who, left]) if left > 0 else _t("{0} a quitté · un bot joue", [who])
		else:
			text = _t("{0} : connexion perdue · bot dans {1} s", [who, left]) if left > 0 else _t("{0} : connexion perdue · un bot joue", [who])
	elif late >= 0:
		absent_seats = [late]
		text = _t("{0} tarde à jouer", [_seat_name(late)])
	absent_banner.visible = not absent_seats.is_empty()
	top_spacer.visible = absent_seats.is_empty()
	absent_button.visible = room.get("youAreHost", false)
	# Sans bouton (invités) : même hauteur, et de la place à droite du texte.
	var box: StyleBoxFlat = absent_banner.get_theme_stylebox("panel")
	box.content_margin_right = 4.0 if absent_button.visible else 18.0
	absent_button.text = "Remplacer par des bots" if absent_seats.size() > 1 else "Remplacer par un bot"
	if absent_text.text != "⚠ " + text:
		absent_text.text = "⚠ " + text


## C'est à moi : jouer (mon tour, ou la suite de mon 7), ou donner ma carte à mon partenaire.
func _waiting_for_me() -> bool:
	if screen != "game" or game.is_empty() or me.is_empty() or busy or _seat() < 0:
		return false
	if game.get("phase") == "exchange":
		return me.get("exchangeCard") == null and sent_exchange_deal != _int(game.get("dealNo"))
	return _is_my_turn() and sent_act_version != int(game.get("version", -1)) and not _actions().is_empty()


## Rappel quand c'est à moi de jouer (ou de donner ma carte) depuis 20 s : le son du tour, la ligne d'aide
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
		if server_url == OLD_DEFAULT_SERVER:
			server_url = DEFAULT_SERVER
		local_open = bool(cfg.get_value("tock", "local_open", false))
		fullscreen = bool(cfg.get_value("tock", "fullscreen", false))
		# Avant la 1.4 : son activé ou coupé. Coupé, il le reste (volume 0) ; sinon, réglage par défaut.
		volume = clampi(int(cfg.get_value("tock", "volume", 70 if bool(cfg.get_value("tock", "sound", true)) else 0)), 0, 100)
		lang = str(cfg.get_value("tock", "lang", ""))
		last_code = str(cfg.get_value("tock", "last_code", ""))
		last_id = str(cfg.get_value("tock", "last_id", ""))
		last_ts = float(cfg.get_value("tock", "last_ts", 0.0))
		if Time.get_unix_time_from_system() - last_ts > 3 * 3600:
			last_code = ""
		card_size = clampi(int(cfg.get_value("tock", "card_size", 1)), 0, CARD_SIZES.size() - 1)
	if client_id == "":
		client_id = _random_id()
	persist_client_id = client_id



## Fichier « ce jeu est ouvert » (user://instance-<pid>.txt) : l'heure, réécrite toutes les 2 s.
func _touch_instance_file() -> void:
	instance_touch_at = Time.get_ticks_msec() + 2000
	if instance_file == "":
		instance_file = "user://instance-%d.txt" % OS.get_process_id()
	var f := FileAccess.open(instance_file, FileAccess.WRITE)
	if f != null:
		f.store_string(str(Time.get_unix_time_from_system()))


## Un autre jeu est-il déjà ouvert sur ce PC (même dossier de réglages) ? Son fichier a été réécrit il y a moins de 6 s.
## Les fichiers laissés par un jeu fermé brutalement sont supprimés au bout d'une minute.
func _other_instance_running() -> bool:
	var dir := DirAccess.open("user://")
	if dir == null:
		return false
	var now := Time.get_unix_time_from_system()
	var other := false
	for f in dir.get_files():
		if not f.begins_with("instance-") or not f.ends_with(".txt") or "user://" + f == instance_file:
			continue
		var age := now - float(FileAccess.get_file_as_string("user://" + f).strip_edges())
		if age < 6.0:
			other = true
		elif age > 60.0:
			dir.remove(f)
	return other


func _exit_tree() -> void:
	if instance_file != "" and FileAccess.file_exists(instance_file):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(instance_file))


func _save_config() -> void:
	if autotest or fresh_id:
		return
	var cfg := ConfigFile.new()
	cfg.set_value("tock", "client_id", persist_client_id)
	cfg.set_value("tock", "name", player_name)
	cfg.set_value("tock", "server", server_url)
	cfg.set_value("tock", "local_open", local_open)
	cfg.set_value("tock", "colorblind", colorblind)
	cfg.set_value("tock", "discord", discord_on)
	cfg.set_value("tock", "fullscreen", fullscreen)
	cfg.set_value("tock", "volume", volume)
	cfg.set_value("tock", "sound", volume > 0) # pour une version plus ancienne du jeu
	cfg.set_value("tock", "lang", lang)
	cfg.set_value("tock", "card_size", card_size)
	cfg.set_value("tock", "last_code", last_code)
	cfg.set_value("tock", "last_id", last_id)
	cfg.set_value("tock", "last_ts", last_ts)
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
		elif a == "--tuto":
			autotest_tuto = true
		elif a == "--check-fullscreen":
			autotest_fullscreen = true
		elif a == "--colorblind":
			colorblind = true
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
		elif a.begins_with("--client-id="):
			autotest_client_id = a.substr(12) # test : deux jeux avec le même identifiant de joueur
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
		elif a.begins_with("--soak="):
			autotest_soak = float(a.substr(7))
			autotest_limit = 1 << 30
		elif a.begins_with("--speed="):
			Engine.time_scale = float(a.substr(8))
		elif a.begins_with("--moves="):
			autotest_limit = int(a.substr(8))
		elif a.begins_with("--screenshot="):
			screenshot_path = a.substr(13)
		elif a == "--online-host" or a.begins_with("--online-host="):
			autotest_online_host = "private" if a == "--online-host=private" else "public"
		elif a.begins_with("--online-join="):
			autotest_online_join = a.substr(14).to_upper()
		elif a.begins_with("--lose-act="):
			autotest_lose_act = int(a.substr(11))
		elif a.begins_with("--mute-after="):
			autotest_mute_after = int(a.substr(13))
		elif a.begins_with("--mute-ms="):
			autotest_mute_ms = int(a.substr(10))
		elif a == "--check-lang":
			autotest_check_lang = true
		elif a == "--leave-lobby":
			autotest_leave_lobby = true
		elif a.begins_with("--stop-after="):
			autotest_stop_after = int(a.substr(13))
		elif a.begins_with("--wait-humans="):
			autotest_wait_humans = clampi(int(a.substr(14)), 1, 4)
	if autotest or fresh_id:
		client_id = _random_id()
	if autotest and autotest_client_id != "":
		client_id = autotest_client_id
	if autotest and player_name == "":
		player_name = "Godot"


# ============================================================================ thème
func _make_theme() -> Theme:
	var t := Theme.new()
	t.default_font_size = 16
	# Bordures fines : couleurs opaques, déjà mélangées à leur fond (les panneaux sont posés sur le fond de l'écran).
	# Semi-transparentes, les bandes de lissage se superposaient dans les arrondis : des points plus clairs aux coins.
	var panel_bg := _panel_bg()
	var panel := _sb(panel_bg, 14, _over(panel_bg, Color(1, 1, 1, 0.1)), 1)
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
	# Interrupteurs (son, plein écran) : sans fond, comme les cases à cocher. Le thème par défaut de Godot dessinait une
	# barre grise derrière, aux coins mal lissés.
	for st in ["normal", "pressed", "disabled", "focus"]:
		t.set_stylebox(st, "CheckButton", cb)
	for st in ["hover", "hover_pressed"]:
		t.set_stylebox(st, "CheckButton", cbh)
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		t.set_color(c, "CheckButton", D.TEXT)
	t.set_icon("checked", "CheckButton", _svg_icon(SWITCH_ON, 1.0))
	t.set_icon("unchecked", "CheckButton", _svg_icon(SWITCH_OFF, 1.0))
	t.set_icon("checked_disabled", "CheckButton", _svg_icon(SWITCH_ON, 0.45))
	t.set_icon("unchecked_disabled", "CheckButton", _svg_icon(SWITCH_OFF, 0.45))
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		t.set_color(c, "CheckBox", D.TEXT)
	t.set_color("font_disabled_color", "CheckBox", Color(1, 1, 1, 0.4))
	t.set_icon("checked", "CheckBox", _svg_icon(CHECK_ON, 1.0))
	t.set_icon("unchecked", "CheckBox", _svg_icon(CHECK_OFF, 1.0))
	t.set_icon("checked_disabled", "CheckBox", _svg_icon(CHECK_ON, 0.45))
	t.set_icon("unchecked_disabled", "CheckBox", _svg_icon(CHECK_OFF, 0.45))
	var pm := _sb(WINDOW_COLOR, 10, _over(WINDOW_COLOR, Color(1, 1, 1, 0.16)), 1)
	pm.set_content_margin_all(6)
	t.set_stylebox("panel", "PopupMenu", pm)
	t.set_stylebox("hover", "PopupMenu", _sb(Color(1, 1, 1, 0.14), 6))
	t.set_color("font_color", "PopupMenu", D.TEXT)
	t.set_color("font_hover_color", "PopupMenu", Color.WHITE)
	var tip := _sb(WINDOW_COLOR, 8, _over(WINDOW_COLOR, Color(1, 1, 1, 0.2)), 1)
	tip.set_content_margin_all(8)
	t.set_stylebox("panel", "TooltipPanel", tip)
	t.set_color("font_color", "TooltipLabel", D.TEXT)
	# Champs de saisie : toujours dans un panneau.
	var le := _sb(_over(panel_bg, Color(0, 0, 0, 0.3)), 10, _over(panel_bg, Color(1, 1, 1, 0.14)), 1)
	le.set_content_margin_all(9)
	var lf := le.duplicate() as StyleBoxFlat
	lf.border_color = D.GOLD
	var lr := le.duplicate() as StyleBoxFlat
	lr.bg_color = _over(panel_bg, Color(0, 0, 0, 0.18))
	t.set_stylebox("normal", "LineEdit", le)
	t.set_stylebox("focus", "LineEdit", lf)
	t.set_stylebox("read_only", "LineEdit", lr)
	t.set_color("font_color", "LineEdit", D.TEXT)
	t.set_color("font_uneditable_color", "LineEdit", D.GOLD_LIGHT)
	t.set_color("font_placeholder_color", "LineEdit", Color(1, 1, 1, 0.35))
	t.set_color("font_color", "Label", D.TEXT)
	t.set_color("default_color", "RichTextLabel", D.TEXT)
	return t


## Interrupteur (CheckButton) : allumé, piste dorée et bouton foncé à droite ; éteint, piste sombre bordée, bouton à gauche.
const SWITCH_ON := """<svg xmlns="http://www.w3.org/2000/svg" width="44" height="24"><rect x="1" y="1" width="42" height="22" rx="11" fill="#f3c44f"/><circle cx="32" cy="12" r="7.5" fill="#3a2a00"/></svg>"""
const SWITCH_OFF := """<svg xmlns="http://www.w3.org/2000/svg" width="44" height="24"><rect x="2" y="2" width="40" height="20" rx="10" fill="#000" fill-opacity=".25" stroke="#eef5ef" stroke-opacity=".75" stroke-width="2"/><circle cx="12" cy="12" r="6" fill="#eef5ef" fill-opacity=".8"/></svg>"""
const CHECK_ON := """<svg xmlns="http://www.w3.org/2000/svg" width="22" height="22"><rect x="1" y="1" width="20" height="20" rx="5" fill="#f3c44f"/><path d="M5.5 11.5l4 4 7-8.5" fill="none" stroke="#3a2a00" stroke-width="3" stroke-linecap="round" stroke-linejoin="round"/></svg>"""
const CHECK_OFF := """<svg xmlns="http://www.w3.org/2000/svg" width="22" height="22"><rect x="2" y="2" width="18" height="18" rx="4.5" fill="#000" fill-opacity=".25" stroke="#eef5ef" stroke-opacity=".75" stroke-width="2"/></svg>"""


func _svg_icon(svg: String, alpha: float) -> Texture2D:
	var img := Image.new()
	img.load_svg_from_string(svg if alpha >= 1.0 else svg.replace("<svg ", "<svg opacity=\"%s\" " % alpha))
	return ImageTexture.create_from_image(img)


## Fond de la liste des parties publiques (dans le panneau de l'accueil).
static func _games_bg() -> Color:
	return _over(_panel_bg(), Color(0, 0, 0, 0.18))


## Fond (opaque) des panneaux, posés sur le fond de l'écran.
static func _panel_bg() -> Color:
	return _over(BG_COLOR, Color(0.03, 0.1, 0.075, 0.84))


## Couleur `top` posée sur `under` (opaque) : le même rendu, sans transparence.
static func _over(under: Color, top: Color) -> Color:
	return Color(lerpf(under.r, top.r, top.a), lerpf(under.g, top.g, top.a), lerpf(under.b, top.b, top.a), 1.0)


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
	bg.color = BG_COLOR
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
	_build_confirm_overlay()
	_build_options_overlay()
	_build_credits_overlay()
	# Notifications en haut, sous la barre, pour ne pas cacher la main.
	toasts = VBoxContainer.new()
	toasts.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	toasts.grow_horizontal = Control.GROW_DIRECTION_BOTH
	toasts.offset_top = 8
	toasts.add_theme_constant_override("separation", 6)
	toasts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(toasts)


## Accueil, en deux colonnes : à gauche le nom, le jeu en ligne (créer, rejoindre avec un code) et, repliée,
## la section « Réseau local » ; à droite la liste des parties publiques.
func _build_home() -> Control:
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(900, 0)
	center.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	panel.add_child(v)
	var title := _label("TOCK!", 60, D.GOLD_LIGHT)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(title)
	var tag := _label("Les petits chevaux canadiens", 17, D.MUTED)
	tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(tag)

	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 22)
	v.add_child(cols)
	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(430, 0)
	left.add_theme_constant_override("separation", 10)
	cols.add_child(left)
	var name_row := HBoxContainer.new()
	name_row.add_theme_constant_override("separation", 10)
	left.add_child(name_row)
	var nl := _label("Ton nom", 15)
	name_row.add_child(nl)
	home_name = LineEdit.new()
	home_name.placeholder_text = "Ex. : Ginette"
	home_name.max_length = 16
	home_name.text = player_name
	home_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_row.add_child(home_name)
	# Ce jeu héberge (partie en ligne ou réseau local) : rappel, et bouton pour arrêter.
	home_host_row = HBoxContainer.new()
	home_host_row.add_theme_constant_override("separation", 8)
	home_host_label = _label("", 13, D.GOLD_LIGHT)
	home_host_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	home_host_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	home_host_row.add_child(home_host_label)
	var stop := _button("Arrêter", _ask_stop_hosting)
	stop.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	home_host_row.add_child(stop)
	home_host_row.visible = false
	left.add_child(home_host_row)

	# ---- Jouer en ligne (Epic Online Services)
	online_box = VBoxContainer.new()
	online_box.add_theme_constant_override("separation", 8)
	left.add_child(online_box)
	var oh := HBoxContainer.new()
	online_box.add_child(oh)
	oh.add_child(_label("JOUER EN LIGNE", 13, D.MUTED))
	oh.add_child(_spacer())
	online_status = _label("", 13, D.MUTED)
	online_status.mouse_filter = Control.MOUSE_FILTER_PASS # son aide (l'erreur) s'affiche au survol
	oh.add_child(online_status)
	# Partie en ligne quittée (ou perdue dans une coupure) : la place y attend.
	btn_resume = _button("", func(): _join_online(last_code, ""), true)
	btn_resume.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	btn_resume.visible = false
	online_box.add_child(btn_resume)
	var crow := HBoxContainer.new()
	crow.add_theme_constant_override("separation", 12)
	online_box.add_child(crow)
	btn_online_create = _button("Créer une partie", _on_create_online, true)
	crow.add_child(btn_online_create)
	# Partie publique par défaut (dans la liste) ; cochée, elle est privée (le code seulement).
	online_private_check = CheckBox.new()
	online_private_check.text = "Partie privée"
	online_private_check.tooltip_text = "Cochée : seuls ceux à qui tu donnes le code peuvent rejoindre la partie.\nSinon, elle est publique : elle apparaît dans la liste des parties, et tout le monde peut la rejoindre."
	online_private_check.toggled.connect(func(on: bool): online_public = not on)
	crow.add_child(online_private_check)
	var jrow := HBoxContainer.new()
	online_box.add_child(jrow)
	online_code = LineEdit.new()
	online_code.placeholder_text = "CODE de la partie"
	online_code.alignment = HORIZONTAL_ALIGNMENT_CENTER
	online_code.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	online_code.text_changed.connect(_on_online_code_changed)
	online_code.text_submitted.connect(func(_t): _on_join_online())
	jrow.add_child(online_code)
	btn_online_join = _button("Rejoindre", _on_join_online, true)
	jrow.add_child(btn_online_join)

	# ---- Réseau local : repliée (jouer sans Internet avec les joueurs du même Wi-Fi).
	local_toggle = _button("", func(): _set_local_open(not local_open))
	local_toggle.flat = true
	local_toggle.alignment = HORIZONTAL_ALIGNMENT_LEFT
	local_toggle.add_theme_color_override("font_color", D.MUTED)
	left.add_child(local_toggle)
	local_box = VBoxContainer.new()
	local_box.add_theme_constant_override("separation", 8)
	left.add_child(local_box)
	btn_host = _button("Héberger sur le réseau local", _on_host)
	btn_host.tooltip_text = "Pour jouer sans Internet avec les joueurs du même Wi-Fi.\nLe pare-feu de Windows peut demander d'autoriser le jeu."
	local_box.add_child(btn_host)
	home_server = LineEdit.new()
	home_server.placeholder_text = "Adresse reçue (ex. 192.168.1.12:3000)"
	home_server.tooltip_text = "Colle ici le lien ou l'adresse que l'hôte t'a donné."
	home_server.text = server_url
	home_server.text_submitted.connect(func(_t): _on_server_changed())
	home_server.focus_exited.connect(_on_server_changed)
	local_box.add_child(home_server)
	conn_label = _label("Connexion…", 13, D.MUTED)
	local_box.add_child(conn_label)
	var row := HBoxContainer.new()
	home_code = LineEdit.new()
	home_code.placeholder_text = "CODE"
	home_code.alignment = HORIZONTAL_ALIGNMENT_CENTER
	home_code.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	home_code.text_changed.connect(_on_code_changed)
	home_code.text_submitted.connect(func(_t): _on_join())
	row.add_child(home_code)
	btn_join = _button("Rejoindre", _on_join)
	row.add_child(btn_join)
	local_box.add_child(row)
	btn_create = _button("Créer une partie sur ce serveur", _on_create)
	btn_create.flat = true
	btn_create.add_theme_color_override("font_color", D.MUTED)
	btn_create.alignment = HORIZONTAL_ALIGNMENT_LEFT
	local_box.add_child(btn_create)
	_set_local_open(local_open, false)

	# ---- Parties publiques
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 8)
	cols.add_child(right)
	var gh := HBoxContainer.new()
	right.add_child(gh)
	gh.add_child(_label("PARTIES PUBLIQUES", 13, D.MUTED))
	gh.add_child(_spacer())
	btn_games_refresh = _button("Actualiser", _refresh_games)
	btn_games_refresh.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	gh.add_child(btn_games_refresh)
	var gp := PanelContainer.new()
	gp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var gsb := _sb(_games_bg(), 12, _over(_games_bg(), Color(1, 1, 1, 0.08)), 1)
	gsb.set_content_margin_all(8)
	gp.add_theme_stylebox_override("panel", gsb)
	right.add_child(gp)
	var gs := ScrollContainer.new()
	gs.custom_minimum_size = Vector2(0, 230)
	gs.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	gp.add_child(gs)
	games_box = VBoxContainer.new()
	games_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	games_box.add_theme_constant_override("separation", 6)
	gs.add_child(games_box)

	var foot := HBoxContainer.new()
	var learn := _button("Apprendre à jouer", _show_tutorial, true)
	learn.tooltip_text = "Découvrir le jeu en quelques pages, puis une partie d'initiation contre 3 bots faciles, avec des conseils."
	foot.add_child(learn)
	foot.add_child(_button("Règles du jeu", _show_rules))
	foot.add_child(_button("Options", _show_options))
	foot.add_child(_button("Crédits", func(): _show_credits()))
	foot.add_child(_spacer())
	var quit := _button("Quitter le jeu", _on_quit_game)
	quit.tooltip_text = "Fermer le jeu (Alt+F4)"
	foot.add_child(quit)
	v.add_child(foot)
	return center


## Déplie ou replie la section « Réseau local » ; dépliée, on se connecte au serveur choisi.
func _set_local_open(on: bool, by_user := true) -> void:
	local_open = on
	local_box.visible = on
	if on:
		local_toggle.text = "▾ Réseau local (même Wi-Fi)"
	else:
		local_toggle.text = "▸ Réseau local (même Wi-Fi)"
	if not by_user:
		return
	_save_config()
	if on and server_url != "" and pending.is_empty() and not _is_local_host() and not Net.url.begins_with(Net.EOS_SCHEME) and not Net.is_open():
		connected = false
		Net.connect_to(server_url)
	_render_conn()


## Volume, langue, taille des cartes et plein écran se règlent dans les options (_build_options_overlay).
func _set_volume(v: int) -> void:
	volume = clampi(v, 0, 100)
	sound.volume = volume / 100.0
	if opt_volume_text != null:
		opt_volume_text.text = "%d %%" % volume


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
	lobby_kind = _label("Partie privée — code à donner à tes amis", 14, D.MUTED)
	hv.add_child(lobby_kind)
	lobby_code = _label("-----", 42, D.GOLD_LIGHT)
	hv.add_child(lobby_code)
	head.add_child(_spacer())
	for b in [_button("Copier le code", _copy_code), _button("Options", _show_options), _button("Règles", _show_rules), _button("Quitter", _on_leave_game)]:
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		head.add_child(b)

	# Invitation : partie en ligne, le code (et publique ou privée) ; réseau local, l'adresse à coller dans le jeu
	# (elle contient aussi le code).
	var ip := PanelContainer.new()
	v.add_child(ip)
	var iv := VBoxContainer.new()
	iv.add_theme_constant_override("separation", 5)
	ip.add_child(iv)
	iv.add_child(_label("INVITER DES AMIS", 13, D.MUTED))
	invite_rows = VBoxContainer.new()
	invite_rows.add_theme_constant_override("separation", 5)
	iv.add_child(invite_rows)
	invite_addr = _invite_row(invite_rows, "Adresse", "Copier l'adresse", "Adresse")
	var hint_row := HBoxContainer.new()
	hint_row.add_theme_constant_override("separation", 10)
	iv.add_child(hint_row)
	invite_hint = _label("", 13, D.MUTED)
	invite_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	invite_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint_row.add_child(invite_hint)
	invite_private = CheckBox.new()
	invite_private.text = "Partie privée"
	invite_private.tooltip_text = online_private_check.tooltip_text
	invite_private.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	invite_private.toggled.connect(func(on: bool):
		online_public = not on
		online_private_check.set_pressed_no_signal(on)
		Online.set_public(not on))
	hint_row.add_child(invite_private)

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
	opt_eater = _option_row("Mange tout sur son passage :", ["le Roi (règle classique)", "le 7 (variante de la table)"], eat_row)
	opt_eater.item_selected.connect(func(idx): Net.send_msg({"t": "options", "options": {"eater": "7" if idx == 1 else "K"}}))
	opt_eats = CheckBox.new()
	opt_eats.text = "Le Roi mange aussi les pions de ton équipe"
	opt_eats.toggled.connect(func(on): Net.send_msg({"t": "options", "options": {"sevenEatsTeam": on}}))
	eat_row.add_child(opt_eats)
	opt_blocked = _option_row("Si aucune carte n'est jouable, défausser :", ["une carte", "toute sa main s'il n'a aucun pion en jeu"])
	opt_blocked.tooltip_text = "Toute sa main : seulement quand le joueur n'a aucun pion sur la piste (il ne pourrait plus jouer de la donne).\nGêné un moment par un pion, il ne défausse qu'une carte."
	opt_blocked.item_selected.connect(func(idx): Net.send_msg({"t": "options", "options": {"blockedHand": "all" if idx == 1 else "one"}}))
	var deal_row := HBoxContainer.new()
	deal_row.add_theme_constant_override("separation", 18)
	lobby_options.add_child(deal_row)
	opt_deal = _option_row("Cartes par donne :", ["toujours 5 (5, 5, 3)", "5, 4, 4 (classique)"], deal_row)
	opt_deal.tooltip_text = "Toujours 5 : 5 cartes à chaque donne ; la dernière donne du paquet n'en a que 3."
	opt_deal.item_selected.connect(func(idx): Net.send_msg({"t": "options", "options": {"dealMode": "classic" if idx == 1 else "five"}}))
	opt_five = _option_row("Le 5 :", ["avance un de tes pions", "avance n'importe quel pion", "avance un pion des autres"], deal_row)
	opt_five.tooltip_text = "N'importe quel pion : le tien, celui de ton partenaire ou d'un adversaire.\nUn pion des autres : jamais le tien (ton partenaire et tes adversaires).\nLe pion avancé mange à l'arrivée, peut rentrer chez lui ou passer devant sa maison."
	opt_five.item_selected.connect(func(idx): Net.send_msg({"t": "options", "options": {"fiveMove": ["own", "any", "others"][idx]}}))
	opt_jokers = CheckBox.new()
	opt_jokers.text = "Jouer avec 2 jokers"
	opt_jokers.tooltip_text = "Joker : sortir un pion ou avancer de 18, puis piocher une carte\net rejouer tout de suite ou plus tard."
	opt_jokers.toggled.connect(func(on): Net.send_msg({"t": "options", "options": {"jokers": on}}))
	var card_row := HBoxContainer.new()
	card_row.add_theme_constant_override("separation", 28)
	lobby_options.add_child(card_row)
	card_row.add_child(opt_jokers)
	opt_jack_move = CheckBox.new()
	opt_jack_move.text = "Le Valet peut aussi avancer de 11"
	opt_jack_move.tooltip_text = "Avec un Valet : échanger deux pions, ou avancer un de tes pions de 11 cases."
	opt_jack_move.toggled.connect(func(on): Net.send_msg({"t": "options", "options": {"jackMove": on}}))
	card_row.add_child(opt_jack_move)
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
	# Bandeau « Ginette a perdu la connexion… » : entre le code et les boutons, donc sans déplacer le plateau.
	absent_banner = PanelContainer.new()
	var ab := _sb(Color("#5a2d12"), 10, Color("#ff9f4a"), 2)
	ab.set_content_margin_all(4)
	ab.content_margin_left = 16
	absent_banner.add_theme_stylebox_override("panel", ab)
	absent_banner.size_flags_horizontal = Control.SIZE_EXPAND | Control.SIZE_SHRINK_CENTER # juste la place de son texte (court)
	absent_banner.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var ah := HBoxContainer.new()
	ah.add_theme_constant_override("separation", 10)
	absent_banner.add_child(ah)
	absent_text = _label("", 15, Color("#ffe3c4"))
	absent_text.custom_minimum_size = Vector2(0, 34)
	absent_text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	absent_text.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	ah.add_child(absent_text)
	absent_button = _button("Remplacer par un bot", func(): _ask_replace(absent_seats.duplicate()), true)
	absent_button.add_theme_font_size_override("font_size", 14)
	ah.add_child(absent_button)
	absent_banner.visible = false
	top.add_child(absent_banner)
	top_spacer = _spacer()
	top.add_child(top_spacer)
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
	# Rappel des règles de la table, dans l'espace libre à gauche du plateau (caché s'il n'y a pas la place).
	table_rules = PanelContainer.new()
	table_rules.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var trv := VBoxContainer.new()
	trv.add_theme_constant_override("separation", 6)
	table_rules.add_child(trv)
	trv.add_child(_label("RÈGLES DE LA TABLE", 12, D.MUTED))
	table_rules_text = RichTextLabel.new()
	table_rules_text.bbcode_enabled = true
	table_rules_text.fit_content = true
	table_rules_text.scroll_active = false
	table_rules_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	table_rules_text.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	table_rules_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for k in ["normal_font_size", "bold_font_size"]:
		table_rules_text.add_theme_font_size_override(k, 13)
	table_rules_text.add_theme_constant_override("line_separation", 4)
	trv.add_child(table_rules_text)
	board.add_child(table_rules)
	tuto_box = PanelContainer.new()
	tuto_box.visible = false
	var tsb := _window_style()
	tsb.set_content_margin_all(12)
	tuto_box.add_theme_stylebox_override("panel", tsb)
	var tbv := VBoxContainer.new()
	tbv.add_theme_constant_override("separation", 8)
	tuto_box.add_child(tbv)
	tbv.add_child(_label("CONSEIL", 12, D.MUTED))
	tuto_title = _label("", 16, D.GOLD_LIGHT)
	tuto_title.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	tuto_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tbv.add_child(tuto_title)
	tuto_text = RichTextLabel.new()
	tuto_text.bbcode_enabled = true
	tuto_text.fit_content = true
	tuto_text.scroll_active = false
	tuto_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tuto_text.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	for k in ["normal_font_size", "bold_font_size"]:
		tuto_text.add_theme_font_size_override(k, 14)
	tbv.add_child(tuto_text)
	tuto_btns = HFlowContainer.new() # (passe à la ligne si les boutons ne tiennent pas)
	tuto_btns.add_theme_constant_override("h_separation", 8)
	tuto_btns.add_theme_constant_override("v_separation", 8)
	tbv.add_child(tuto_btns)
	board.add_child(tuto_box)
	tuto_box.minimum_size_changed.connect(func(): tuto_box.reset_size())
	board.item_rect_changed.connect(_place_table_rules)
	# Le texte se replie à la largeur du cadre : sa hauteur diminue alors, et le cadre (posé librement, hors
	# conteneur) ne rétrécit pas de lui-même. Sans cela, il restait étiré jusqu'en bas de l'écran.
	table_rules.minimum_size_changed.connect(func(): table_rules.reset_size())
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
	var sb := _sb(WINDOW_COLOR, 16, _over(WINDOW_COLOR, Color(1, 1, 1, 0.16)), 1)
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


## Fenêtre des règles : sections titrées et tableau des cartes avec leur aperçu. Son contenu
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
	# Volume : un petit son d'essai pendant le réglage, pour l'entendre ; enregistré à chaque changement.
	var vol_row := HBoxContainer.new()
	vol_row.add_theme_constant_override("separation", 10)
	opt_volume = HSlider.new()
	opt_volume.min_value = 0
	opt_volume.max_value = 100
	opt_volume.step = 5
	opt_volume.custom_minimum_size = Vector2(170, 0)
	opt_volume.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	opt_volume.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	opt_volume.value_changed.connect(func(v: float):
		_set_volume(roundi(v))
		_save_config()
		if Time.get_ticks_msec() - volume_preview_ms > 150:
			volume_preview_ms = Time.get_ticks_msec()
			sound.play("card"))
	vol_row.add_child(opt_volume)
	opt_volume_text = _label("", 16)
	opt_volume_text.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	opt_volume_text.custom_minimum_size = Vector2(52, 0)
	opt_volume_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	vol_row.add_child(opt_volume_text)
	grid.add_child(vol_row)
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
	grid.add_child(_label("Mode daltonien", 16))
	opt_colorblind = CheckButton.new()
	opt_colorblind.tooltip_text = "Couleurs plus faciles à distinguer, et un symbole par joueur sur les pions :\nRouge ▲, Bleu ■, Jaune ●, Vert ◆."
	opt_colorblind.toggled.connect(func(on):
		_set_colorblind(on)
		_save_config())
	grid.add_child(opt_colorblind)
	grid.add_child(_label("Montrer ma partie sur Discord", 16))
	opt_discord = CheckButton.new()
	opt_discord.tooltip_text = "Tes amis Discord voient « Joue à Tock! » et où en est ta partie (jamais ton nom ni le code de la partie).\nDiscord doit être ouvert sur cet ordinateur."
	opt_discord.toggled.connect(func(on):
		discord_on = on
		discord.set_enabled(on)
		discord_at = 0
		_save_config())
	grid.add_child(opt_discord)
	add_child(options_overlay)


func _show_options() -> void:
	opt_lang.select(maxi(0, L.LANGS.keys().find(L.lang)))
	opt_volume.set_value_no_signal(volume)
	_set_volume(volume)
	opt_cards.select(card_size)
	opt_full.set_pressed_no_signal(fullscreen)
	opt_colorblind.set_pressed_no_signal(colorblind)
	opt_discord.set_pressed_no_signal(discord_on)
	options_overlay.visible = true


## Change la langue : interface (traduite par Godot), règles, images des cartes et textes composés.
func _apply_lang(l: String) -> void:
	if l == L.lang:
		return
	lang = l
	_save_config()
	L.set_lang(l)
	_update_title()
	if rules_overlay.visible:
		_fill_rules()
	if credits_overlay.visible:
		_fill_credits()
	# Images de la langue : on les recharge (les cartes dessinées par le jeu suivent toutes seules).
	card_textures.clear()
	_index_card_images()
	_render_conn()
	_render_online()
	_render()


## Fenêtre de confirmation (quitter le jeu, arrêter l'hébergement…) : titre, explication et bouton choisis par _confirm.
func _build_confirm_overlay() -> void:
	confirm_overlay = _overlay_base()
	var cc := CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	confirm_overlay.add_child(cc)
	var p := PanelContainer.new()
	p.custom_minimum_size = Vector2(420, 0)
	p.add_theme_stylebox_override("panel", _window_style())
	cc.add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	p.add_child(v)
	confirm_title = _label("", 30, D.GOLD_LIGHT)
	confirm_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(confirm_title)
	confirm_sub = _label("", 15, D.MUTED)
	confirm_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	confirm_sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(confirm_sub)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 8)
	confirm_ok = _button("", func():
		confirm_overlay.visible = false
		if confirm_action.is_valid():
			confirm_action.call(), true)
	row.add_child(confirm_ok)
	row.add_child(_button("Annuler", func(): confirm_overlay.visible = false))
	v.add_child(row)
	add_child(confirm_overlay)


## Demande confirmation : textes en français (traduits à l'affichage), puis `action` si le joueur confirme.
func _confirm(title: String, text: String, ok: String, action: Callable) -> void:
	confirm_title.text = title
	confirm_sub.text = text
	confirm_ok.text = ok
	confirm_action = action
	confirm_overlay.visible = true


## Touche F8 : rapport à coller dans un message pour signaler un problème (derniers journaux, sans nom ni discussion).
func _copy_report() -> void:
	Journal.add("rapport copié (F8), écran %s, %s, %s" % [screen, _link(), _where()])
	DisplayServer.clipboard_set(Journal.report())
	_toast(_t("Rapport copié : colle-le dans un message pour signaler le problème."))


## Journal : sorte de connexion, et où en est la partie (sans nom ni adresse).
func _link() -> String:
	if Net.url.begins_with(Net.EOS_SCHEME):
		return "en ligne"
	return "ce jeu héberge" if _is_local_host() else "réseau local ou serveur"


func _where() -> String:
	if room.is_empty():
		return "hors partie"
	return "partie %s (%s), donne %s, %s, tour de la place %s, ma place %s, version %s" % [room.get("code", "?"), room.get("status", "?"), game.get("dealNo", "-"), game.get("phase", "-"), game.get("turn", "-"), _seat(), game.get("version", "-")]


func _ask_replace(list: Array) -> void:
	if list.is_empty():
		return
	var go := func():
		for s in list:
			# Revenu entre-temps : il garde sa place.
			if room["seats"][s].get("kind") == "human" and (list.size() == 1 or not room["seats"][s].get("connected", true)):
				Net.send_msg({"t": "replace_by_bot", "seat": s})
	var title := _t("Remplacer {0} par un bot ?", [_seat_name(list[0])]) if list.size() == 1 else _t("Remplacer {0} joueurs par des bots ?", [list.size()])
	var sub := _t("Cette personne pourra reprendre sa place si elle revient.") if list.size() == 1 else _t("Ces personnes pourront reprendre leur place si elles reviennent.")
	_confirm(title, sub, "Remplacer", go)


## Quand ce jeu héberge, confirmation d'abord : les parties s'arrêtent pour tout le monde (les joueurs encore
## connectés sont prévenus par Online.quit_game, qui retire aussi l'annonce de la partie en ligne).
func _on_quit_game() -> void:
	if Host.is_running():
		_confirm("Quitter le jeu ?", "Ce jeu héberge des parties : en le quittant, elles s'arrêtent pour tous les joueurs.", "Quitter le jeu", func(): Online.quit_game())
	else:
		Online.quit_game()


func _show_rules() -> void:
	# Fenêtre à la hauteur de l'écran (moins une marge), contenu refait, défilement en haut.
	rules_panel.custom_minimum_size = Vector2(860, maxf(420.0, get_viewport().get_visible_rect().size.y - 70.0))
	_fill_rules()
	rules_scroll.scroll_vertical = 0
	rules_overlay.visible = true


## Crédits : auteur, outils, moteur Godot et jeu en ligne, avec les licences à montrer (scripts/credits.gd).
func _build_credits_overlay() -> void:
	credits_overlay = _overlay_base()
	var cc := CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	credits_overlay.add_child(cc)
	var p := PanelContainer.new()
	p.custom_minimum_size = Vector2(760, 600)
	p.add_theme_stylebox_override("panel", _window_style())
	cc.add_child(p)
	credits_panel = p
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	p.add_child(v)
	var head := HBoxContainer.new()
	v.add_child(head)
	credits_title = _label("Crédits", 22, D.GOLD_LIGHT)
	head.add_child(credits_title)
	head.add_child(_spacer())
	btn_legal = _button("Confidentialité et licence", func(): _show_credits(not credits_legal))
	head.add_child(btn_legal)
	head.add_child(_button("Fermer", func(): credits_overlay.visible = false))
	var line := ColorRect.new()
	line.color = Color(1, 1, 1, 0.12)
	line.custom_minimum_size = Vector2(0, 1)
	v.add_child(line)
	credits_scroll = ScrollContainer.new()
	credits_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	credits_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(credits_scroll)
	credits_body = VBoxContainer.new()
	credits_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	credits_body.add_theme_constant_override("separation", 16)
	credits_scroll.add_child(credits_body)
	add_child(credits_overlay)


func _show_credits(legal := false) -> void:
	credits_legal = legal
	credits_panel.custom_minimum_size = Vector2(760, maxf(420.0, get_viewport().get_visible_rect().size.y - 70.0))
	_fill_credits()
	credits_scroll.scroll_vertical = 0
	credits_overlay.visible = true


func _fill_credits() -> void:
	_clear(credits_body)
	credits_title.text = "Confidentialité et licence" if credits_legal else "Crédits"
	btn_legal.text = "Retour aux crédits" if credits_legal else "Confidentialité et licence"
	if credits_legal:
		for s in Credits.legal_sections(L.lang):
			_rules_section(credits_body, s[0], s[1])
		return
	for s in Credits.sections(L.lang):
		_rules_section(credits_body, s[0], s[1])
	# Toutes les licences des composants de Godot : longues, affichées seulement sur demande.
	var more := _button("Toutes les licences", func(): pass)
	more.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	credits_body.add_child(more)
	more.pressed.connect(func():
		more.queue_free()
		credits_body.add_child(_rules_text("[font_size=12]%s[/font_size]" % Credits.all_licenses(), 12)))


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
	var sb := _sb(Color("#10291f"), 12, _over(Color("#10291f"), Color(1, 1, 1, 0.16)), 1)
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
	Journal.add("connecté (%s)" % _link())
	_render_conn()
	Net.send_msg({"t": "hello", "clientId": client_id, "name": player_name})


func _on_disconnected() -> void:
	connected = false
	Journal.add("connexion perdue (%s), %s" % [_link(), _where()])
	_render_conn()
	if not room.is_empty() and not autotest:
		_toast(_t("Pas de connexion au serveur… nouvelle tentative en cours."), true)


func _on_message(msg: Dictionary) -> void:
	match str(msg.get("t", "")):
		"welcome":
			var was := client_id
			client_id = str(msg.get("clientId", client_id))
			if persist_client_id == was:
				persist_client_id = client_id # le serveur a pu donner un nouvel identifiant
			_save_config()
			# (Re)connecté : un coup envoyé juste avant la coupure a pu se perdre. L'état qui suit dit s'il est arrivé.
			sent_act_version = -1
			sent_exchange_deal = -1
			Journal.add("accueilli par l'hôte, partie %s" % str(msg.get("roomCode")))
			if online_info != "":
				online_info = "" # « Connexion à la partie… » : c'est fait
				_render_online()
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
			server_info = {"lanUrls": msg.get("lanUrls", [])}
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
			Journal.add("refus de l'hôte : %s" % t)
			_toast(L.tm(msg.get("m")) if msg.get("m") is Dictionary else L.tm(t), true)
			if autotest:
				print("[autotest] erreur serveur : ", t)
			if t == "Cette session a été ouverte ailleurs.":
				# Une autre fenêtre ou un autre appareil a repris cette place : on ne se reconnecte pas, sinon les deux se
				# chasseraient l'un l'autre sans fin. Retour à l'accueil.
				Net.disconnect_from_server()
				connected = false
				room = {}
				game = {}
				me = {}
				chat_msgs = []
				_forget_sent()
				_render()
		"closed":
			# L'hôte a arrêté d'héberger, ou fermé son jeu : retour à l'accueil, sans essayer de se reconnecter.
			if _is_local_host():
				return # c'est ce jeu qui arrête
			_forget_last_game()
			Net.disconnect_from_server()
			connected = false
			room = {}
			game = {}
			me = {}
			chat_msgs = []
			_forget_sent()
			_render()
			_render_conn()
			_toast(L.tm(str(msg.get("message", ""))), true)
			if autotest:
				print("[autotest] hébergement arrêté par l'hôte : ", msg.get("message"))
				_autotest_finish(0, "hébergement arrêté par l'hôte")
		"left":
			leave_at = 0
			if autotest and stop_requested:
				_stop_hosting_for_everyone.call_deferred()
			room = {}
			game = {}
			me = {}
			chat_msgs = []
			D.eater = "K" # règle par défaut, pour les règles affichées hors partie
			D.jack_move = false
			D.five_move = "own"
			_forget_sent()
			_render()
			if autotest and restarted and not finishing:
				started_game = false
				Net.send_msg({"t": "create", "name": player_name})
			elif Net.url.begins_with(Net.EOS_SCHEME):
				# Partie en ligne quittée : plus besoin de la connexion P2P avec son hôte.
				Net.disconnect_from_server()
				connected = false
				_render_conn()


func _enqueue(msg: Dictionary) -> void:
	msg["at"] = Time.get_ticks_msec()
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
		if str(room.get("code", "")) != prev_code or not (prev.is_empty() == (not (msg.get("game") is Dictionary))):
			Journal.add("salon %s, %s, ma place %s" % [room.get("code", "-"), room.get("status", "-"), _seat()])
		Net.eos_code = str(room.get("code", ""))
		_remember_game()
		autopilot_at = {}
		var sv: Array = room.get("seats", [])
		for s in sv.size():
			if sv[s].get("autopilotIn") != null:
				autopilot_at[s] = int(msg["at"]) + int(sv[s]["autopilotIn"])
		_check_online_ad()
		_check_tuto_setup()
		D.eater = "7" if str(room.get("options", {}).get("eater", "K")) == "7" else "K" # le Roi (règle classique) ou le 7 mange tout
		D.jack_move = bool(room.get("options", {}).get("jackMove", false)) # le Valet peut aussi avancer de 11
		D.five_move = str(room.get("options", {}).get("fiveMove", "own")) # le 5 : ses pions, tous, ou ceux des autres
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
				# Carte jouée (ou défaussée) : on l'entend se poser, puis le pion bouge.
				if _card_played(prev, g):
					sound.play("card")
					_update_center(g)
					board.pop_center()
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


## Partie en ligne d'un autre joueur, où j'ai une place : gardée pour « Reprendre la partie » (jeu fermé, coupure…).
func _remember_game() -> void:
	var code := str(room.get("code", ""))
	if code == "" or not Net.url.begins_with(Net.EOS_SCHEME):
		return
	if room.get("status") == "finished":
		_forget_last_game()
	elif _seat() >= 0 and (code != last_code or client_id != last_id or Time.get_unix_time_from_system() - last_ts > 600):
		last_code = code
		last_id = client_id
		last_ts = Time.get_unix_time_from_system()
		_save_config()


func _forget_last_game() -> void:
	if last_code != "":
		last_code = ""
		last_id = ""
		_save_config()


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
		# Les cartes arrivent une à une dans la main (_render_hand), chacune avec son bruit.
		deal_times = []
		for k in n:
			deal_times.append(DEAL_FIRST + DEAL_GAP * k)
		deal_t0 = Time.get_ticks_msec()
		deal_anim = deal
		if tour_dir != "" and not tour_done.has("4a-nouvelle-donne"):
			_tour_later("4a-nouvelle-donne", 0.5)
	var got := ""
	if not prev.is_empty() and prev.get("phase") == "exchange" and game.get("phase") == "play" and me.get("received") != null:
		got = _t("{0} t'a donné : {1}", [_seat_name(D.partner_of(seat)), D.card_name(str(me["received"]))])
		# Échange fait : ma carte part vers le partenaire, puis la sienne arrive dans la main (_receive_in).
		_send_off()
		recv_card = str(me["received"])
		recv_t0 = Time.get_ticks_msec()
		if tour_dir != "" and not tour_done.has("4b-carte-donnee"):
			_tour_later("4b-carte-donnee", 0.12)
			_tour_later("4c-carte-recue", 0.4)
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
		var team := _int(game.get("winner"))
		# Air joyeux pour l'équipe gagnante (et les spectateurs), plus triste pour l'équipe perdante.
		sound.play("lose" if seat >= 0 and D.team_of(seat) != team else "win")
		board.celebrate([D.SEAT_MAIN[team], D.SEAT_MAIN[team + 2]] if team >= 0 and team < 2 else [D.GOLD])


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


## Coups jouables sur le plateau avec la carte choisie (ou la suite d'un 7).
func _choices() -> Array:
	var acts := _actions()
	if acts.is_empty():
		return []
	if game.get("seven") != null:
		return acts.filter(func(a): return a.get("type") == "seven")
	if sel_card == "":
		return []
	return acts.filter(func(a): return a.get("card") == sel_card and a.get("type") != "discard")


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
			var tv := _tex(k)
			if tv != null:
				return tv
		return null
	# Option « le Valet avance de 11 » : images JH-onze / J-onze (« ÉCHANGE OU +11 ») ; sans elles, dessiné par le jeu.
	if D.jack_move and r == "J":
		for k in [key + "-ONZE", r + "-ONZE"]:
			var tj := _tex(k)
			if tj != null:
				return tj
		return null
	# Option « le 5 » : images 5H-tous / 5-tous (n'importe quel pion) et 5H-autres / 5-autres (pion d'un autre joueur).
	if r == "5" and D.five_move in ["any", "others"]:
		var v5 := "TOUS" if D.five_move == "any" else "AUTRES"
		for k in [key + "-" + v5, r + "-" + v5]:
			var t5 := _tex(k)
			if t5 != null:
				return t5
		return null
	var t := _tex(key)
	return t if t != null else _tex(r)


## Texture d'une clé de carte : déjà chargée, ou décodée depuis les images intégrées au jeu (puis gardée).
func _tex(key: String) -> Texture2D:
	if card_textures.has(key):
		return card_textures[key]
	var path: String = card_files.get(key, "")
	if path == "":
		return null
	card_files.erase(key)
	var tex := _image_texture(FileAccess.get_file_as_bytes(path), path.get_extension())
	if tex != null:
		card_textures[key] = tex
	return tex


## Image (png, jpg, webp, svg) → texture ; null si illisible.
func _image_texture(body: PackedByteArray, ext: String) -> ImageTexture:
	var img := Image.new()
	var err := ERR_FILE_UNRECOGNIZED
	match ext.to_lower():
		"png":
			err = img.load_png_from_buffer(body)
		"jpg", "jpeg":
			err = img.load_jpg_from_buffer(body)
		"webp":
			err = img.load_webp_from_buffer(body)
		"svg":
			err = img.load_svg_from_buffer(body)
	return ImageTexture.create_from_image(img) if err == OK else null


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
	_render_conn()


## Réseau local : ce jeu héberge, et les joueurs du même Wi-Fi le rejoignent avec leur jeu.
func _on_host() -> void:
	var n := player_name if autotest else _player_name_or_warn(_t("Entre ton nom pour créer une partie."))
	if n == "":
		return
	var was_running: bool = Host.is_running() and Host.lan
	var err: Error = Host.open_lan()
	if err == ERR_BUSY:
		_toast(_t("Ce jeu héberge déjà une partie en ligne : arrête-la d'abord pour héberger sur le réseau local."), true)
		return
	if err != OK:
		_toast(_t("Impossible d'héberger : aucun port libre entre {0} et {1}.", [Host.preferred_port, Host.preferred_port + Host.PORT_TRIES - 1]), true)
		return
	_send_to(Host.local_ws_url(), {"t": "create", "name": n})


## « Arrêter » (accueil) : d'autres joueurs encore connectés ? Confirmation d'abord.
func _ask_stop_hosting() -> void:
	if Host.is_running() and Host.mgr != null and Host.mgr.connected_count(client_id) > 0:
		_confirm("Arrêter la partie ?", "D'autres joueurs sont encore connectés : ils seront renvoyés à l'accueil.", "Arrêter", _stop_hosting_for_everyone)
	else:
		_stop_hosting_for_everyone()


## Prévient les joueurs encore connectés (leur jeu revient à l'accueil, sans se reconnecter), leur laisse le temps de
## recevoir le message, puis arrête l'hébergement.
func _stop_hosting_for_everyone() -> void:
	if Host.is_running() and Host.mgr != null and Host.mgr.notify_closed("L'hôte a arrêté la partie.") > 0:
		await get_tree().create_timer(0.8).timeout
	_on_stop_hosting()
	if autotest and stop_requested:
		_autotest_finish(0, "hébergement arrêté")


func _on_stop_hosting() -> void:
	var was_local := _is_local_host()
	online_ad_pending = false
	if was_local and not room.is_empty():
		# Le salon où l'on était était servi par ce jeu : il disparaît avec l'hébergement.
		room = {}
		game = {}
		me = {}
		chat_msgs = []
		_forget_sent()
	Online.host_stop()
	Host.stop()
	if was_local:
		connected = false
		if local_open and server_url != "":
			Net.connect_to(server_url)
		else:
			Net.disconnect_from_server()
	_render()


func _on_host_changed() -> void:
	_render_conn()
	if screen == "lobby":
		_render_invite()


# ---------------------------------------------------------------------------- jeu en ligne (Epic Online Services)
## Crée une partie en ligne : ce jeu l'héberge (serveur réservé à cet ordinateur), ouvre sa porte P2P aux
## joueurs venus par Internet, puis l'annonce chez Epic dès que son code est connu (_check_online_ad).
func _on_create_online() -> void:
	var n := player_name if autotest else _player_name_or_warn(_t("Entre ton nom pour créer une partie."))
	if n == "" or online_busy:
		return
	online_busy = true
	online_info = _t("Connexion à Epic Online Services…")
	_render_online()
	var ok: bool = await Online.ensure_ready_async()
	var err := ""
	if not ok:
		err = L.translate_composed(Online.error) if Online.error != "" else _t("Pas de connexion à Epic Online Services.")
	elif not Host.is_running() and Host.start(Host.preferred_port, false) != OK:
		err = _t("Impossible d'héberger : aucun port libre entre {0} et {1}.", [Host.preferred_port, Host.preferred_port + Host.PORT_TRIES - 1])
	elif not Online.host_start():
		err = L.translate_composed(Online.error)
	online_busy = false
	online_info = ""
	_render_online()
	if err != "":
		_toast(err, true)
		if autotest:
			_autotest_finish(1, "création de la partie en ligne impossible : " + err)
		return
	online_ad_pending = true
	_send_to(Host.local_ws_url(), {"t": "create", "name": n})


## Partie en ligne demandée : dès que son salon arrive (avec son code), on l'annonce chez Epic.
func _check_online_ad() -> void:
	if not online_ad_pending or room.is_empty() or not room.get("youAreHost", false) or not _is_local_host():
		return
	online_ad_pending = false
	Online.advertise(str(room.get("code", "")), online_public, L.lang)
	if autotest:
		print("[autotest] partie en ligne créée : %s (%s)" % [str(room.get("code", "")), "publique" if online_public else "privée"])


func _on_join_online() -> void:
	var n := player_name if autotest else _player_name_or_warn(_t("Entre ton nom pour rejoindre une partie."))
	if n == "":
		return
	var code := online_code.text.strip_edges().to_upper()
	if code.length() != 5:
		_toast(_t("Entre le code de la partie (5 caractères)."), true)
		online_code.grab_focus()
		return
	_join_online(code, "")


## Rejoint la partie en ligne `code` : cherche son hôte chez Epic (sauf s'il est déjà connu, depuis la liste),
## puis s'y connecte en P2P (Net, adresse eos://…).
func _join_online(code: String, owner: String) -> void:
	if online_busy:
		return
	if not autotest and _player_name_or_warn(_t("Entre ton nom pour rejoindre une partie.")) == "":
		return
	if code == last_code and last_id != "" and not autotest:
		client_id = last_id # même identifiant que dans cette partie : la place y est à ce nom-là
	online_busy = true
	online_info = _t("Recherche de la partie {0}…", [code])
	_render_online()
	if owner == "":
		# Une partie qui vient d'être créée met quelques secondes à apparaître chez Epic : on réessaie.
		var t0 := Time.get_ticks_msec()
		var g := {}
		while true:
			g = await Online.find_code_async(code)
			if not g.has("error") or not g.get("retry", true) or not Online.is_ready() or Time.get_ticks_msec() - t0 > FIND_RETRY_MS:
				break
			await get_tree().create_timer(2.0).timeout
		if g.has("error"):
			if code == last_code and g.get("retry", false) and Online.is_ready():
				_forget_last_game() # plus hébergée
			online_busy = false
			online_info = ""
			_render_online()
			_toast(L.translate_composed(str(g["error"])), true)
			if autotest:
				_autotest_finish(1, "partie en ligne introuvable : " + str(g["error"]))
			return
		owner = str(g["owner"])
	online_busy = false
	online_info = _t("Connexion à la partie {0}…", [code])
	_render_online()
	if autotest:
		print("[autotest] partie en ligne %s trouvée : connexion P2P à son hôte" % code)
	_send_to(Net.EOS_SCHEME + owner, {"t": "join", "code": code, "name": player_name})


func _refresh_games() -> void:
	games_refresh_at = Time.get_ticks_msec() + GAMES_REFRESH_MS
	Online.list_public_async()


## Case du code en ligne : majuscules et chiffres seulement. Un lien d'invitation collé ici (réseau local)
## part dans la section « Réseau local ».
func _on_online_code_changed(t: String) -> void:
	if t.contains("://") or t.contains(".") or t.contains("?"):
		online_code.text = ""
		_set_local_open(true)
		home_code.text = t
		_on_code_changed(t)
		return
	var up := ""
	for ch in t.to_upper():
		if ch in "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789":
			up += ch
	up = up.substr(0, 5)
	if up != t:
		var caret := online_code.caret_column
		online_code.text = up
		online_code.caret_column = mini(caret, up.length())


func _is_local_host() -> bool:
	return Host.is_running() and Net.url == Host.local_ws_url()


func _on_create() -> void:
	var n := _player_name_or_warn(_t("Entre ton nom pour créer une partie."))
	if n == "":
		return
	_on_server_changed()
	if not _has_local_address():
		return
	_send_to(server_url, {"t": "create", "name": n})


func _on_join() -> void:
	var n := _player_name_or_warn(_t("Entre ton nom pour rejoindre une partie."))
	if n == "":
		return
	_on_server_changed()
	if not _has_local_address():
		return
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


## Rejoindre ou créer sur le réseau local : il faut d'abord l'adresse donnée par l'hôte.
func _has_local_address() -> bool:
	if server_url != "":
		return true
	_toast(_t("Colle d'abord l'adresse donnée par l'hôte."), true)
	home_server.grab_focus()
	return false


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


# ---------------------------------------------------------------------------- tutoriel
## « Apprendre à jouer » : les pages de présentation, puis la partie d'initiation.
## « Apprendre à jouer » : les leçons, l'une après l'autre, sur le vrai plateau.
func _show_tutorial() -> void:
	if not room.is_empty():
		_toast(_t("Quitte d'abord la partie en cours."), true)
		return
	tuto_play = true
	tuto = false
	tuto_ver = 1
	chat_msgs = []
	_tuto_load(0)


func _tuto_load(k: int) -> void:
	tuto_k = k
	tuto_done = false
	if k >= Tuto.LESSONS.size():
		_update_tuto()
		return
	tuto_ver = int(tuto_state.get("version", tuto_ver)) + 10
	tuto_state = Tuto.lesson_state(Engine2, k, tuto_ver)
	_tuto_push()


## Envoie la leçon à l'affichage comme un état reçu de l'hôte : seul le coup demandé est jouable.
func _tuto_push() -> void:
	var names := [player_name.strip_edges() if player_name.strip_edges() != "" else _t("Toi"), "Gaston", "Ginette", "Réjean"]
	var fmt := func(t: String) -> String:
		for d in 4:
			t = t.replace("{p%d}" % d, names[d])
		return t
	var pub: Dictionary = Engine2.public_state(tuto_state)
	var lines := []
	for l in pub["log"]:
		lines.append({"seat": l["seat"], "text": fmt.call(l["text"]), "m": l.get("m")})
	pub["log"] = lines
	var mv: Dictionary = Engine2.private_state(tuto_state, 0)
	var acts := []
	if not tuto_done:
		for a in mv["actions"]:
			if Tuto.allowed(tuto_k, a):
				var a2: Dictionary = a.duplicate()
				a2["label"] = fmt.call(str(a.get("label", "")))
				acts.append(a2)
	mv["actions"] = acts
	var seats := [{"kind": "human", "name": names[0], "connected": true, "isYou": true, "isHost": true, "left": false, "autopilot": false, "autopilotIn": null}]
	for d in [1, 2, 3]:
		seats.append({"kind": "bot", "name": names[d], "connected": true, "level": "facile"})
	var rv := {"code": "TUTO", "status": "playing", "options": tuto_state["options"].duplicate(), "youAreHost": true, "yourSeat": 0, "seats": seats, "spectators": []}
	_enqueue({"t": "state", "room": rv, "game": pub, "me": mv})


func _tuto_apply(key: String) -> void:
	if not tuto_play:
		return
	var err: String = Engine2.apply_action(tuto_state, 0, key)
	if err != "":
		_toast(_t(err), true)
		return
	if tuto_state["seven"] == null:
		tuto_done = true # (un 7 pas fini : on continue la même leçon)
	_tuto_push()


## Leçon de l'échange : tu donnes ta carte, puis les bots ; Ginette te donne un Roi.
func _tuto_give(card: String) -> void:
	if not tuto_play:
		return
	Engine2.choose_exchange(tuto_state, 0, card)
	for d in [1, 3, 2]:
		var h: Array = tuto_state["hands"][d]
		Engine2.choose_exchange(tuto_state, d, "KS" if d == 2 else str(h[0]))
	tuto_done = true
	_tuto_push()


## Fin des leçons : une partie contre 3 bots faciles, avec les conseils.
func _tuto_to_game() -> void:
	_tuto_quit()
	_start_tuto_game()


func _tuto_quit() -> void:
	tuto_play = false
	tuto_state = {}
	_leave_locally()


## Gras du tutoriel en couleur : la police grasse se lisait mal sur le fond sombre.
func _tuto_rich(t: String) -> String:
	return t.replace("[b]", "[color=#ffdf8a]").replace("[/b]", "[/color]")


func _tuto_buttons(list: Array) -> void:
	_clear(tuto_btns)
	for b in list:
		tuto_btns.add_child(b)


## Partie d'initiation : un salon sur ce jeu (pas ouvert au réseau), 3 bots faciles, règles par défaut.
func _start_tuto_game() -> void:
	if not room.is_empty():
		_toast(_t("Quitte d'abord la partie en cours."), true)
		return
	if not Host.is_running() and Host.start(Host.preferred_port, false) != OK:
		_toast(_t("Impossible d'héberger : aucun port libre entre {0} et {1}.", [Host.preferred_port, Host.preferred_port + Host.PORT_TRIES - 1]), true)
		return
	tuto = true
	tuto_setup = true
	tuto_seen = {}
	tuto_tip = ""
	var n := player_name.strip_edges()
	_send_to(Host.local_ws_url(), {"t": "create", "name": n if n != "" else _t("Toi")})


## Le salon du tutoriel est là : 3 bots faciles, puis la partie commence.
func _check_tuto_setup() -> void:
	if room.is_empty():
		if tuto and not tuto_setup:
			tuto = false # partie d'initiation quittée
		return
	if not tuto_setup or room.get("status") != "lobby" or not room.get("youAreHost", false):
		return
	tuto_setup = false
	for s in [1, 2, 3]:
		Net.send_msg({"t": "add_bot", "seat": s})
		Net.send_msg({"t": "bot_level", "seat": s, "level": "facile"})
	Net.send_msg({"t": "start"})


## Conseil du moment (partie d'initiation) : le premier qui s'applique et n'a pas encore été lu.
func _update_tuto() -> void:
	if tuto_box == null:
		return
	if tuto_play:
		var n := Tuto.LESSONS.size()
		var fin := tuto_k >= n
		var tx := Tuto.lesson_text(L.lang, "fin" if fin else str(Tuto.LESSONS[tuto_k]["id"]))
		tuto_title.text = tx[0] if fin else _t("Leçon {0}/{1}", [tuto_k + 1, n]) + " · " + tx[0]
		tuto_text.text = _tuto_rich(tx[1] if fin or not tuto_done else tx[2])
		var sig := "%d|%s" % [tuto_k, tuto_done]
		if str(tuto_btns.get_meta("sig", "")) != sig:
			tuto_btns.set_meta("sig", sig)
			var list := []
			if tuto_k > 0:
				list.append(_button("Précédent", func(): _tuto_load(tuto_k - 1)))
			if fin:
				list.append_array([_button("Jouer contre des bots", _tuto_to_game, true), _button("Accueil", _tuto_quit)])
			elif tuto_done:
				list.append(_button("Suivant", func(): _tuto_load(tuto_k + 1), true))
			else:
				list.append(_button("Passer cette leçon", func(): _tuto_load(tuto_k + 1)))
			_tuto_buttons(list)
		tuto_box.visible = true
		_place_table_rules()
		return
	if not tuto or game.is_empty():
		tuto_box.visible = false
		return
	if tuto_tip == "":
		tuto_tip = Tuto.next_tip(game, me, _seat(), _is_my_turn(), _actions(), tuto_seen)
	tuto_box.visible = tuto_tip != ""
	if tuto_box.visible:
		var tp := Tuto.tip(L.lang, tuto_tip)
		tuto_title.text = tp[0]
		tuto_text.text = _tuto_rich(tp[1])
		if str(tuto_btns.get_meta("sig", "")) != "tip":
			tuto_btns.set_meta("sig", "tip")
			_tuto_buttons([_button("Compris", func():
				tuto_seen[tuto_tip] = true
				tuto_tip = ""
				_update_tuto(), true)])
		if autotest:
			# Test : chaque conseil est capturé (visite) puis lu, comme si le joueur cliquait sur « Compris ».
			var id := tuto_tip
			print("[autotest] conseil : ", id)
			_tuto_autotest_read.call_deferred(id)
	_place_table_rules()


func _check_fullscreen() -> void:
	var start := DisplayServer.window_get_size()
	print("[autotest] départ : %s à %s" % [start, DisplayServer.window_get_position()])
	var ok := true
	for k in 2:
		_set_fullscreen(true)
		await get_tree().create_timer(1.0).timeout
		print("[autotest] plein écran : %s" % DisplayServer.window_get_size())
		_set_fullscreen(false)
		await get_tree().create_timer(1.0).timeout
		print("[autotest] fenêtré : %s à %s" % [DisplayServer.window_get_size(), DisplayServer.window_get_position()])
		ok = ok and DisplayServer.window_get_size() == start
	_autotest_finish(0 if ok else 1, "fenêtre rendue à sa taille" if ok else "fenêtre pas rendue à sa taille")


## Test --tuto : chaque leçon jouée (premier coup permis), capturée avant et après, puis la fin.
func _tuto_autotest() -> void:
	_show_tutorial()
	var n := Tuto.LESSONS.size()
	for k in n:
		await get_tree().create_timer(1.2).timeout
		var id := str(Tuto.LESSONS[k]["id"])
		await _tour_shot("tuto-%02d-%s-a" % [k + 1, id])
		var guard := 0
		while not tuto_done and guard < 8:
			guard += 1
			var t0 := Time.get_ticks_msec()
			while (busy or not queue.is_empty()) and Time.get_ticks_msec() - t0 < 8000:
				await get_tree().process_frame # animation du coup d'avant (le Roi qui mange deux pions…)
			if game.get("phase") == "exchange":
				_give_card(str(me.get("hand", [""])[0]))
			else:
				var acts := _actions().filter(func(a): return a.get("type") != "seven_cancel")
				if acts.is_empty():
					print("[autotest] leçon %s : aucun coup permis " % id)
					_autotest_finish(1, "leçon bloquée")
					return
				_act(acts[0])
			await get_tree().create_timer(1.5).timeout
		var t1 := Time.get_ticks_msec()
		while (busy or not queue.is_empty()) and Time.get_ticks_msec() - t1 < 8000:
			await get_tree().process_frame
		await get_tree().create_timer(0.4).timeout
		print("[autotest] leçon %d/%d %s : %s" % [k + 1, n, id, "jouée" if tuto_done else "PAS JOUÉE"])
		await _tour_shot("tuto-%02d-%s-b" % [k + 1, id])
		if not tuto_done:
			_autotest_finish(1, "leçon pas jouée")
			return
		_tuto_load(k + 1)
	await get_tree().create_timer(0.8).timeout
	await _tour_shot("tuto-fin")
	# « Précédent » depuis la fin : la leçon 10 (défausse) revient, à rejouer.
	_tuto_load(n - 2)
	await get_tree().create_timer(1.2).timeout
	var back_ok := tuto_k == n - 2 and not tuto_done and not _actions().is_empty()
	print("[autotest] précédent : leçon %d, coups permis %d" % [tuto_k + 1, _actions().size()])
	await _tour_shot("tuto-precedent")
	if not back_ok:
		_autotest_finish(1, "précédent ne remet pas la leçon")
		return
	print("[autotest] tutoriel joué en entier ; « Jouer contre des bots »")
	_tuto_to_game() # la suite : la partie contre les bots, jouée par l'autotest (--moves)


func _tuto_autotest_read(id: String) -> void:
	await _tour_shot("tuto-conseil-" + id)
	if tuto_tip == id:
		tuto_seen[id] = true
		tuto_tip = ""
		_update_tuto()


## Activité Discord : écran (menu, salon, partie), type de partie, donne et pions rentrés de l'équipe, nombre de
## joueurs humains. Ni nom ni code de partie. Discord n'en reçoit une nouvelle que si elle a changé.
func _update_discord() -> void:
	if discord == null or not discord.enabled:
		return
	# « Joue à Tock! » vient du nom de l'application Discord. En partie : la donne et les pions rentrés de l'équipe.
	var details := _t("Dans le menu")
	var state := ""
	if screen == "lobby" and not room.is_empty():
		details = _t("Au salon")
	elif screen == "game" and not game.is_empty():
		details = _t("Apprend à jouer") if tuto_play else _t("Donne n°{0}", [int(game.get("dealNo", 1))])
		if room.get("status") == "finished" or game.get("phase") == "over":
			state = _t("Partie terminée")
		else:
			var s := _seat()
			var home := 0
			for t in ([s, (s + 2) % 4] if s >= 0 else []):
				for p in game["pawns"][t]:
					if int(p) >= D.HOME:
						home += 1
			state = _t("{0}/8 pions rentrés", [home])
	var since_key := screen + "|" + str(room.get("code", ""))
	if since_key != discord_key:
		discord_key = since_key
		discord_since = int(Time.get_unix_time_from_system())
	var a := {
		"type": 0,
		"details": details,
		"timestamps": {"start": discord_since},
		"assets": {"large_image": DiscordPresence.LARGE_IMAGE, "large_text": DiscordPresence.GAME_NAME},
	}
	if state != "":
		a["state"] = state
	if DiscordPresence.GAME_URL != "":
		a["buttons"] = [{"label": _t("Télécharger Tock!"), "url": DiscordPresence.GAME_URL}]
	discord.set_activity(a)


## Mode daltonien : autres couleurs des joueurs et symboles (pions, étiquettes, liste des joueurs, journal).
func _set_colorblind(on: bool) -> void:
	colorblind = on
	D.set_colorblind(on)
	if board != null:
		board.queue_redraw()
	if not room.is_empty():
		_render()


func _set_fullscreen(on: bool) -> void:
	fullscreen = on
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if on else DisplayServer.WINDOW_MODE_WINDOWED)
	# Plein écran : dans les options (et touche F11).
	if opt_full != null:
		opt_full.set_pressed_no_signal(on)


## Quitte la partie (ou le salon). Sans connexion (l'hôte a fermé son jeu…), on la quitte de notre côté.
func _on_leave_game() -> void:
	if tuto_play:
		_tuto_quit()
		return
	if Net.send_msg({"t": "leave"}):
		if not _is_local_host():
			leave_at = Time.get_ticks_msec() # sans réponse, on part quand même (_check_answer)
		return
	_leave_locally()


func _leave_locally() -> void:
	leave_at = 0
	if Net.url.begins_with(Net.EOS_SCHEME):
		Net.disconnect_from_server()
	room = {}
	game = {}
	me = {}
	chat_msgs = []
	_forget_sent()
	_render()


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
	jack_choice = {}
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
	jack_choice = {}
	if sel_pawn != "":
		for a in ch:
			if a.get("type") == "swap" and _ref(a["pawn"]) == sel_pawn and _ref(a["with"]) == r:
				# Le Valet pourrait aussi avancer de 11 pile sur ce pion (et le manger) : on demande.
				for mv in ch:
					if not _swap_on_arrival(mv).is_empty() and _swap_on_arrival(mv)["key"] == a["key"]:
						jack_choice = {"move": mv, "swap": a}
						_render_game()
						return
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
			# Valet +11 qui tombe sur un pion adverse qu'il pourrait aussi échanger : manger ou échanger ?
			var sw := _swap_on_arrival(a)
			if not sw.is_empty():
				jack_choice = {"move": a, "swap": sw}
				_render_game()
				return
			_act(a)
			return


## Valet +11 (option de la table) dont la case d'arrivée porte un pion qu'on peut aussi échanger avec ce Valet : cet
## échange (sinon {}).
func _swap_on_arrival(a: Dictionary) -> Dictionary:
	if a.get("type") != "move" or D.rank_of(str(a.get("card", ""))) != "J" or game.is_empty():
		return {}
	for x in _choices():
		if x.get("type") == "swap" and x.get("card") == a.get("card") and _ref(x["pawn"]) == _ref(a["pawn"]) \
				and int(game["pawns"][int(x["with"][0])][int(x["with"][1])]) == int(a["to"]):
			return x
	return {}


func _on_board_hover(pawn_ref: String, target_key: String) -> void:
	hover_pawn = pawn_ref
	hover_target = target_key
	_render_marks()


func _act(a: Dictionary, confirmed := false) -> void:
	if game.is_empty() or sent_act_version == int(game.get("version", -1)):
		return
	# Manger un pion de sa propre couleur est permis (stratégie), mais rarement voulu : on demande d'abord.
	if not confirmed and not autotest and _eats_own(a):
		var go := func(): _act(a, true)
		_confirm(_t("Manger un pion de la même couleur ?"), _t("Ce pion retournera dans son enclos."), "Jouer ce coup", go)
		return
	var msg := {"t": "act", "key": a["key"], "v": int(game.get("version", -1))}
	autotest_acts += 1
	if autotest_acts == autotest_lose_act:
		print("[autotest] coup perdu exprès (jamais envoyé)")
	elif tuto_play:
		_tuto_apply.call_deferred(str(a["key"]))
	elif not Net.send_msg(msg):
		_toast(_t("Pas de connexion au serveur… nouvelle tentative en cours."), true)
		return
	sent_act_version = int(game.get("version", -1))
	sent_at = Time.get_ticks_msec()
	sel_card = ""
	sel_pawn = ""
	jack_choice = {}
	hover_pawn = ""
	hover_target = ""
	_render_game()


func _give_card(card: String) -> void:
	if tuto_play:
		_tuto_give.call_deferred(card)
	elif not Net.send_msg({"t": "exchange", "card": card}):
		_toast(_t("Pas de connexion au serveur… nouvelle tentative en cours."), true)
		return
	sent_exchange_deal = _int(game.get("dealNo"))
	sent_at = Time.get_ticks_msec()
	sound.play("slide")
	sel_card = ""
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


## Accueil : état du serveur de la section « Réseau local », et rappel quand ce jeu héberge.
func _render_conn() -> void:
	if conn_label == null:
		return
	var eos := Net.url.begins_with(Net.EOS_SCHEME)
	var url := server_url if eos or Net.url == "" else Net.url
	var where := _short_host(url)
	if connected and not eos:
		conn_label.text = _t("● Connecté à {0}", [where])
		conn_label.add_theme_color_override("font_color", Color("#5fd39a"))
	elif not pending.is_empty() and not eos:
		conn_label.text = _t("● Connexion à {0}…", [where])
		conn_label.add_theme_color_override("font_color", D.GOLD_LIGHT)
	elif eos or not Net.is_active():
		conn_label.text = "● Pas connecté"
		conn_label.add_theme_color_override("font_color", D.MUTED)
	elif url.contains("://127.0.0.1:") or url.contains("://localhost:"):
		conn_label.text = "● Aucun serveur sur cet ordinateur"
		conn_label.add_theme_color_override("font_color", D.MUTED)
	else:
		conn_label.text = _t("● Serveur injoignable : {0}", [where])
		conn_label.add_theme_color_override("font_color", D.DANGER)
	conn_label.tooltip_text = url
	if Host.is_running() and Host.lan:
		btn_host.text = "Créer une autre partie sur le réseau local"
	else:
		btn_host.text = "Héberger sur le réseau local"
	home_host_row.visible = Host.is_running()
	btn_create.visible = server_url != "" and not _is_local_host()
	if Host.is_running():
		var parts := []
		if Online.is_hosting():
			if Online.ad_code != "":
				parts.append(_t("Ce jeu héberge ta partie en ligne {0} ({1})", [Online.ad_code, _t("publique") if Online.ad_public else _t("privée")]))
			else:
				parts.append(_t("Ce jeu héberge une partie en ligne"))
		if Host.lan:
			parts.append(_t("Ce jeu héberge sur le réseau local (port {0})", [Host.port]))
		if parts.is_empty():
			parts.append(_t("Ce jeu héberge (port {0})", [Host.port]))
		home_host_label.text = " · ".join(PackedStringArray(parts)) + ". " + _t("Garde le jeu ouvert pendant la partie.")


## Accueil, « Jouer en ligne » : connexion à Epic, ce qui est en cours, boutons, liste des parties publiques.
func _render_online() -> void:
	if online_status == null:
		return
	var col := D.MUTED
	match Online.state:
		"off":
			online_status.text = "● Jeu en ligne indisponible"
			col = D.DANGER
		"idle", "starting":
			online_status.text = "● Connexion à Epic Online Services…"
			col = D.GOLD_LIGHT
		"ready":
			online_status.text = "● En ligne"
			col = Color("#5fd39a")
		_:
			online_status.text = "● Hors ligne"
			col = D.DANGER
	if online_info != "":
		online_status.text = "● " + online_info
		col = D.GOLD_LIGHT
	online_status.add_theme_color_override("font_color", col)
	online_status.tooltip_text = L.translate_composed(Online.error) if Online.error != "" else ""
	var off := Online.state == "off"
	btn_resume.visible = last_code != "" and not Online.is_hosting()
	btn_resume.text = _t("Reprendre la partie {0}", [last_code])
	btn_resume.disabled = off or online_busy
	btn_online_create.disabled = off or online_busy
	btn_online_join.disabled = off or online_busy
	online_private_check.disabled = off
	btn_games_refresh.disabled = off or Online.listing or Online.state == "starting"
	if Online.is_hosting() and Online.ad_code != "":
		btn_online_create.text = "Créer une autre partie"
	else:
		btn_online_create.text = "Créer une partie"
	_render_games()
	_render_conn()
	if screen == "lobby":
		_render_invite()


func _render_games() -> void:
	if games_box == null:
		return
	if _same_sig(games_box, str([Online.state, Online.games, Online.listing, Online.error, online_busy])):
		return
	_clear(games_box)
	var note := ""
	match Online.state:
		"off":
			note = L.translate_composed(Online.error) + " " + _t("Le jeu en réseau local marche toujours.")
		"failed":
			note = _t("Pas de connexion à Epic Online Services.") + " " + L.translate_composed(Online.error)
		"idle", "starting":
			note = _t("Connexion à Epic Online Services…")
		_:
			if Online.games.is_empty():
				note = _t("Recherche des parties…") if Online.listing else _t("Aucune partie trouvée.")
	if note != "":
		var l := _label(note, 14, D.MUTED)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		games_box.add_child(l)
		if Online.state == "failed":
			var b := _button("Réessayer", func(): Online.start())
			b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			games_box.add_child(b)
		return
	for g in Online.games:
		games_box.add_child(_game_row(g))


## Une partie publique dans la liste : hôte, joueurs, règles, et le bouton pour la rejoindre.
func _game_row(g: Dictionary) -> Control:
	var p := PanelContainer.new()
	var sb := _sb(_over(_games_bg(), Color(1, 1, 1, 0.05)), 10, _over(_games_bg(), Color(1, 1, 1, 0.08)), 1)
	sb.set_content_margin_all(8)
	p.add_theme_stylebox_override("panel", sb)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	p.add_child(h)
	var info := VBoxContainer.new()
	info.add_theme_constant_override("separation", 0)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(info)
	var who := str(g.get("host", ""))
	var title := _label(_t("Partie de {0}", [who]) if who != "" else _t("Partie {0}", [str(g.get("code", ""))]), 16)
	title.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED # le nom du joueur reste tel quel
	info.add_child(title)
	var bits := [_t("{0}/4 joueurs", [int(g.get("players", 0))])]
	match str(g.get("status", "lobby")):
		"lobby":
			bits.append(_t("en attente"))
		"playing":
			bits.append(_t("partie en cours"))
		_:
			bits.append(_t("partie terminée"))
	bits.append(_t("le 7 mange tout") if str(g.get("eater", "K")) == "7" else _t("le Roi mange tout"))
	if g.get("jokers", false):
		bits.append(_t("jokers"))
	if str(g.get("lang", "")) != "":
		bits.append(str(g["lang"]).to_upper())
	var sub := _label(" · ".join(PackedStringArray(bits)), 12, D.MUTED)
	sub.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	info.add_child(sub)
	var b := _button("Rejoindre", func(): _join_online(str(g.get("code", "")), str(g.get("owner", ""))))
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.disabled = online_busy
	h.add_child(b)
	return p


## Titre de la fenêtre, dans la langue choisie.
func _update_title() -> void:
	if DisplayServer.get_name() != "headless":
		get_window().title = _t("Tock! — Les petits chevaux canadiens")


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
	sig = L.lang + "|" + str(D.colorblind) + "|" + sig # langue changée en cours de partie : tout est redessiné (cartes, boutons)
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
		# Couleurs opaques (les places sont posées sur le fond de l'écran) : coins nets.
		var sb := _sb(_over(BG_COLOR, Color(col, 0.08 if kind == "empty" else 0.2)), 14, D.GOLD if you else _over(BG_COLOR, Color(col, 0.6)), 3 if you else 2)
		sb.set_content_margin_all(10)
		panel.add_theme_stylebox_override("panel", sb)
		var v := VBoxContainer.new()
		panel.add_child(v)
		var top := HBoxContainer.new()
		v.add_child(top)
		top.add_child(_label(D.seat_mark(s) + " " + _t(D.SEAT_NAMES[s]), 15, col))
		top.add_child(_spacer())
		top.add_child(_label(_t("Équipe {0}", [_t(D.TEAM_NAMES[D.team_of(s)])]), 12, D.MUTED))
		var btns := HBoxContainer.new()
		if kind == "empty":
			v.add_child(_label("Place libre", 17, D.MUTED))
			if _seat() != s:
				btns.add_child(_button("Rejoindre", func(): Net.send_msg({"t": "sit", "seat": s})))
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
				# Un clic passe au niveau suivant : facile → moyen → fort → expert.
				var lvl := str(st.get("level", "moyen"))
				var nxt: String = BOT_LEVELS[(BOT_LEVELS.find(lvl) + 1) % BOT_LEVELS.size()]
				var lb := _button(_t("Niveau : {0}", [_t(lvl)]), func(): Net.send_msg({"t": "bot_level", "seat": s, "level": nxt}))
				lb.tooltip_text = "Facile : se trompe souvent. Moyen : se trompe parfois. Fort : se trompe rarement et bloque souvent. Expert : joue toujours le meilleur coup qu'il voit et bloque dès que ça vaut le coup.\nBloquer : laisser un pion protégé sur sa case départ pour barrer la route aux adversaires.\nUn bot ne voit que ses propres cartes et le plateau, jamais les tiennes."
				btns.add_child(lb)
			# Changer de place (d'équipe, par exemple) : on échange sa place avec celle-ci.
			if not you and _seat() >= 0:
				btns.add_child(_button("Échanger", func(): Net.send_msg({"t": "swap_seats", "a": _seat(), "b": s})))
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
	var king := str(o.get("eater", "K")) != "7"
	opt_eater.select(0 if king else 1)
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
	opt_five.select(maxi(0, ["own", "any", "others"].find(str(o.get("fiveMove", "own")))))
	opt_jokers.set_pressed_no_signal(bool(o.get("jokers", false)))
	opt_jack_move.set_pressed_no_signal(bool(o.get("jackMove", false)))
	for c in [opt_eater, opt_eats, opt_blocked, opt_deal, opt_five, opt_jokers, opt_jack_move]:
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


## Liens à donner aux amis (réseau local ou serveur) : l'adresse du réseau local sur l'ordinateur qui héberge,
## sinon celle du serveur.
func _invite_base() -> String:
	var lan: Array = server_info.get("lanUrls", [])
	var local := Net.url.contains("://127.0.0.1:") or Net.url.contains("://localhost:")
	if local and not lan.is_empty():
		return str(lan[0])
	return _http_base()


## Salon, « Inviter des amis ». Partie en ligne : le code, et pour l'hôte la case « publique ». Réseau local :
## l'adresse à coller dans le jeu (192.168.1.12:3000/?room=CODE : elle remplit aussi le code).
func _render_invite() -> void:
	if invite_addr == null or room.is_empty():
		return
	var code := str(room.get("code", ""))
	var hosting := _is_local_host()
	var online_host := hosting and Online.is_hosting() and Online.ad_code == code
	var online_guest := Net.url.begins_with(Net.EOS_SCHEME)
	invite_rows.visible = not (online_host or online_guest)
	invite_private.visible = online_host
	var t := ""
	if online_host:
		invite_private.set_pressed_no_signal(not Online.ad_public)
		if Online.ad_public:
			lobby_kind.text = "Partie en ligne publique — code"
			t = _t("Ta partie est dans la liste des parties publiques : n'importe qui peut la rejoindre. Tes amis peuvent aussi taper le code {0} dans « Jouer en ligne ».", [code])
		else:
			lobby_kind.text = "Partie en ligne privée — code à donner à tes amis"
			t = _t("Partie privée : donne le code {0} à tes amis. Ils le tapent dans « Jouer en ligne », sur l'accueil du jeu.", [code])
		if not Online.is_advertised():
			t += " " + (L.translate_composed(Online.error) if Online.error != "" else _t("(annonce de la partie chez Epic en cours…)"))
		t += " " + _t("Garde le jeu ouvert : la partie s'arrête quand tu le fermes.")
	elif online_guest:
		lobby_kind.text = "Partie en ligne — code"
		t = _t("Partie en ligne : tes amis la rejoignent avec le code {0}, dans « Jouer en ligne ».", [code])
	else:
		if hosting:
			lobby_kind.text = "Partie en réseau local — code"
		else:
			lobby_kind.text = "Partie privée — code à donner à tes amis"
		var base := _invite_base()
		# Textes réécrits seulement s'ils changent : sinon l'arrivée d'un joueur effacerait la sélection en cours.
		_set_text(invite_addr, "%s/?room=%s" % [base.trim_prefix("http://"), code])
		if autotest and not invite_printed:
			invite_printed = true
			print("[autotest] adresse d'invitation du salon : ", invite_addr.text)
		var local := Net.url.contains("://127.0.0.1:") or Net.url.contains("://localhost:")
		if local and hosting and (server_info.get("lanUrls", []) as Array).is_empty():
			t = _t("Aucun réseau local détecté. Pour jouer avec des amis à distance, crée plutôt une partie en ligne depuis l'accueil.")
		else:
			t = _t("Tes amis du même Wi-Fi collent cette adresse dans « Réseau local (même Wi-Fi) », sur l'accueil du jeu : le code se remplit tout seul.")
	_set_text(invite_hint, t.strip_edges())


func _render_game() -> void:
	if game.is_empty() or room.is_empty():
		return
	game_code.text = str(room.get("code", ""))
	_fill_table_rules()
	_update_tuto()
	game_deal.text = _t("Donne n°{0} · {1} cartes", [_int(game.get("dealNo")), _int(game.get("cardsThisDeal"))])
	var seats: Array = room.get("seats", [])
	var names := []
	var subs := []
	for s in D.SEATS:
		var st: Dictionary = seats[s]
		names.append(str(st.get("name", "")))
		var sub := ""
		if st.get("kind") == "human" and not st.get("connected", true):
			sub = _t("pilote auto") if st.get("autopilot", false) else _t("déconnecté")
		elif game.get("phase") == "exchange" and s == _starter():
			sub = _t("commence")
		subs.append(sub)
	board.set_info(names, subs, _int(game.get("turn")) if game.get("phase") == "play" else -1)
	_update_center(game)
	_render_players()
	_render_log()
	_render_hand()
	_render_prompt()
	_render_marks()
	_render_win()


## Carte jouée en dernier, au centre du plateau.
func _update_center(g: Dictionary) -> void:
	var lp = g.get("lastPlay")
	var sv = g.get("seven")
	if lp is Dictionary:
		board.set_center(str(lp["card"]), int(lp["seat"]), int(sv["remaining"]) if sv is Dictionary else 0, _texture_for(str(lp["card"])))
	else:
		board.set_center("", -1, 0, null)


## Une carte vient d'être jouée (nouvelle carte au centre) ou défaussée entre l'état d'avant et celui-ci.
## Les pas suivants d'un 7 gardent la même carte au centre : elle ne se repose pas à chaque pion.
static func _card_played(prev: Dictionary, g: Dictionary) -> bool:
	var lp = g.get("lastPlay")
	if lp is Dictionary and str(lp) != str(prev.get("lastPlay")):
		return true
	return (g.get("events", []) as Array).any(func(ev): return ev is Dictionary and ev.get("type") == "discard")


func _render_players() -> void:
	_clear(players_box)
	_render_absent()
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
			var dot := _label(D.seat_mark(s), 16, D.SEAT_MAIN[s])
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
			if st.get("kind") == "human" and not st.get("connected", true):
				il.add_theme_color_override("font_color", Color("#ffb066"))
				sb.border_color = Color("#ff9f4a")
				sb.set_border_width_all(1)
			# Spectateur (revenu après avoir été remplacé, par exemple) : il peut prendre la place d'un bot.
			if _seat() < 0 and room.get("status") == "playing" and (st.get("kind") == "bot" or st.get("left", false)):
				var bs: int = s
				var bt := _button("Jouer ici", func(): Net.send_msg({"t": "sit", "seat": bs}))
				bt.tooltip_text = _t("Prendre la place de {0}", [_seat_name(s)])
				bt.add_theme_font_size_override("font_size", 13)
				bt.size_flags_vertical = Control.SIZE_SHRINK_CENTER
				h.add_child(bt)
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
			lines.append("[color=#%s]%s[/color] %s" % [Color(D.SEAT_MAIN[int(seat)]).to_html(false), D.seat_mark(int(seat)) if D.colorblind else "▌", txt])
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
	if deal_anim == _int(game.get("dealNo")) and game.get("phase") == "exchange":
		_deal_in()
	if recv_card != "":
		_receive_in()


## Nouvelle donne : les cartes de la main arrivent une à une (deal_times) ; elles glissent du haut en apparaissant.
## Si la main est refaite pendant la distribution (carte choisie…), les cartes pas encore arrivées restent cachées
## jusqu'à leur tour.
func _deal_in() -> void:
	var elapsed := (Time.get_ticks_msec() - deal_t0) / 1000.0
	if deal_times.is_empty() or elapsed > float(deal_times[-1]) + 0.3:
		deal_anim = -1 # distribution terminée
		return
	var k := 0
	for cv in hand_box.get_children():
		if not cv is CardView:
			continue
		var at: float = (float(deal_times[k]) if k < deal_times.size() else float(deal_times[-1])) - elapsed
		k += 1
		if at <= 0.0:
			continue # déjà arrivée
		cv.modulate.a = 0.0
		cv.slide = -0.35
		var tw := cv.create_tween()
		tw.tween_interval(maxf(0.0, at - 0.06))
		tw.tween_callback(Callable(sound, "play").bind("deal"))
		tw.tween_property(cv, "modulate:a", 1.0, 0.1)
		tw.parallel().tween_property(cv, "slide", 0.0, 0.2).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## Échange des cartes terminé : la carte que j'ai donnée quitte la main vers le haut (vers le partenaire) en
## s'effaçant. La main affichée est encore l'ancienne (la carte n'y est pas forcément marquée « donnée » : le
## partenaire avait peut-être déjà donné la sienne) ; refaite juste après, sans elle : c'est une copie qui s'en va.
func _send_off() -> void:
	var hand: Array = me.get("hand", [])
	for cv in hand_box.get_children():
		if not (cv is CardView and cv.is_visible_in_tree()) or hand.has(cv.card_id):
			continue
		var ghost = CardView.new()
		ghost.setup(cv.card_id, cv.texture)
		ghost.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ghost.tooltip_text = ""
		add_child(ghost)
		ghost.top_level = true
		ghost.custom_minimum_size = cv.size
		ghost.size = cv.size
		ghost.global_position = cv.global_position
		ghost.slide = 8.0 / CardView.BASE_SIZE.y if cv.given else 0.0 # même place (la carte donnée est abaissée)
		var tw: Tween = ghost.create_tween()
		tw.tween_property(ghost, "slide", -0.7, 0.3).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tw.parallel().tween_property(ghost, "modulate:a", 0.0, 0.3).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tw.tween_callback(ghost.queue_free)
		return


## La carte reçue du partenaire arrive dans la main comme à la donne (glisse du haut en apparaissant), avec son
## bruit de carte. Si la main est refaite entre-temps, elle reste cachée jusqu'à son arrivée.
func _receive_in() -> void:
	var at := RECV_AT - (Time.get_ticks_msec() - recv_t0) / 1000.0
	if at <= 0.0 or game.get("phase") != "play":
		recv_card = "" # déjà arrivée
		return
	for cv in hand_box.get_children():
		if cv is CardView and cv.card_id == recv_card:
			cv.modulate.a = 0.0
			cv.slide = -0.35
			var tw := cv.create_tween()
			tw.tween_interval(at)
			tw.tween_callback(Callable(sound, "play").bind("slide"))
			tw.tween_property(cv, "modulate:a", 1.0, 0.12)
			tw.parallel().tween_property(cv, "slide", 0.0, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			return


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
		# Fenêtre de fin fermée pour regarder le plateau (« Voir le plateau ») : on peut quand même relancer d'ici.
		# Tant qu'elle est ouverte, ses propres boutons suffisent.
		if room.get("youAreHost", false):
			if win_closed_for == "%d:%d" % [game_serial, int(game.get("version", 0))]:
				btns.append([_t("Rejouer"), func(): Net.send_msg({"t": "start"}), true])
				btns.append([_t("Retour au salon"), func(): Net.send_msg({"t": "to_lobby"}), false])
		else:
			html += " " + _t("L'hôte peut relancer une partie.")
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
			if not jack_choice.is_empty() and ch.any(func(x): return x.get("key") == jack_choice["move"]["key"]):
				html = _gold(_t("Valet : avancer de 11 et manger ce pion, ou l'échanger avec lui ?"))
				var mv_a: Dictionary = jack_choice["move"]
				var sw_a: Dictionary = jack_choice["swap"]
				btns.append([_t("Avancer de 11 et manger"), func(): _act(mv_a), true])
				btns.append([_t("Échanger"), func(): _act(sw_a), false])
			elif sel_pawn != "":
				var sel := _pawn_choices(ch, sel_pawn)
				var swaps := sel.any(func(x): return x.get("type") == "swap")
				if swaps and sel.any(func(x): return x.get("type") == "move"):
					html = _gold(_t("Valet : clique sur le pion à échanger")) + " " + _t("(cerclé de bleu), ou sur la case d'arrivée pour avancer de 11.")
				elif swaps:
					html = _gold(_t("Valet : clique sur le pion à échanger")) + " " + _t("(cerclé de bleu).")
				elif not sel.is_empty() and sel[0].get("type") == "enter":
					html = _gold(_t("{0} : clique sur ta case départ pour sortir un pion.", [cn]))
				elif D.rank_of(sel_card) == "7":
					html = _gold(_t("7 : clique sur la case d'arrivée")) + " " + _t("(le chiffre = nombre de pas).")
				elif sel.size() > 1:
					html = _gold(_t("{0} : clique sur la case d'arrivée", [cn])) + " " + _t("(entrer dans la maison, ou passer devant et continuer).")
				else:
					html = _gold(_t("{0} : clique sur la case d'arrivée pour jouer ce pion", [cn])) + " " + _t("(ou choisis-en un autre).")
			elif D.rank_of(sel_card) == "J" and ch.any(func(x): return x.get("type") == "move"):
				html = _gold(_t("{0} : clique sur un de tes pions (qui brillent), puis sur le pion à échanger ou sur sa case d'arrivée (+11).", [cn]))
			elif D.rank_of(sel_card) == "J":
				html = _gold(_t("{0} : clique sur un de tes pions (qui brillent), puis sur le pion à échanger.", [cn]))
			elif D.rank_of(sel_card) == "7":
				html = _gold(_t("7 : clique sur le premier pion à avancer (le 7 se répartit)."))
			else:
				html = _gold(_t("{0} — {1} : clique sur un pion qui brille.", [cn, D.power_text(sel_card)]))
			html += " [color=#a4bdb0]%s[/color]" % _t("(reclique la carte pour changer)")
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
		_pawns_of(_actions().filter(func(a): return a.get("card") == hover_card and a.get("type") != "discard"), m["hint"])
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
	_render_prompt() # « Rejouer » et « Retour au salon » passent dans la ligne d'aide


func _eats_own(a: Dictionary) -> bool:
	var p = a.get("pawn")
	for c in a.get("captures", []):
		if p is Array and int(c[0]) == int(p[0]):
			return true
	return false


# ============================================================================ images de cartes
func _card_key(file_name: String) -> String:
	var key := file_name.get_basename().to_upper()
	for alias in ALIASES:
		if key.begins_with(alias) and key.length() <= alias.length() + 1:
			return ALIASES[alias] + key.substr(alias.length())
	return key


## Images des cartes intégrées au jeu (assets/cards/, remplacées carte par carte par celles de la langue :
## assets/cards/en/). On ne fait ici que la liste des fichiers ; chaque image est décodée à sa première utilisation.
func _index_card_images() -> void:
	card_files.clear()
	var subs := ["res://assets/cards"]
	if L.lang != "fr":
		subs.append("res://assets/cards/" + L.lang)
	for sub in subs:
		var dir := DirAccess.open(sub)
		if dir == null:
			continue
		for f in dir.get_files():
			if IMAGE_EXT.has(f.get_extension().to_lower()):
				card_files[_card_key(f)] = sub.path_join(f)


func _http_base() -> String:
	var s := (Net.url if Net.url != "" else server_url).replace("wss://", "https://").replace("ws://", "http://")
	if s.ends_with("/ws"):
		s = s.substr(0, s.length() - 3)
	return s


# ============================================================================ test automatique
func _autotest_step() -> void:
	if room.is_empty() or finishing or tour_busy or tuto_play:
		return
	if room.get("status") == "lobby":
		if tuto:
			return # partie d'initiation : _check_tuto_setup assoit les bots et la lance
		if autotest_online_join != "" and tour_dir != "" and not tour_done.has("2c-salon-invite"):
			tour_busy = true
			await get_tree().create_timer(0.5).timeout
			await _tour_shot("2c-salon-invite") # salon d'une partie en ligne, vu par un invité
			tour_busy = false
			_autotest_step.call_deferred() # la partie a pu commencer pendant la capture
			return
		if autotest_leave_lobby and room.get("youAreHost", false):
			if not leave_requested:
				leave_requested = true
				print("[autotest] l'hôte clique sur « Quitter » dans son salon")
				_on_leave_game()
				get_tree().create_timer(3.0).timeout.connect(_check_left_lobby)
			return
		if room.get("youAreHost", false) and not started_game and autotest_join == "" and autotest_online_join == "":
			# Partie en ligne de test : on attend que les autres jeux de test soient assis.
			var humans := 0
			for st in room.get("seats", []):
				if st is Dictionary and str(st.get("kind", "")) == "human":
					humans += 1
			if humans < autotest_wait_humans:
				return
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
	if game.get("phase") == "over" and autotest_soak > 0:
		if room.get("status") == "finished" and room.get("youAreHost", false):
			autotest_games += 1
			await get_tree().create_timer(1.0).timeout
			Net.send_msg({"t": "start"})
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
	if autotest_check_lang:
		_check_lang_switch()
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
	# Règle de table « le 5 » sur les pions des autres : la visite choisit le 5 (les pions qu'il peut avancer brillent).
	if tour_dir != "" and not tour_done.has("cinq-autres"):
		for x in acts:
			if x.get("type") == "move" and D.rank_of(str(x.get("card", ""))) == "5" and int(x["pawn"][0]) != _seat():
				tour_busy = true
				_on_card_clicked(str(x["card"]))
				await _tour_shot("cinq-autres")
				var owners := {}
				for c in _choices():
					owners[int(c["pawn"][0])] = true
				print("[autotest] 5 : invite « %s » ; places des pions jouables %s" % [prompt_label.get_parsed_text(), owners.keys()])
				tour_busy = false
				if not _is_my_turn():
					return
				autotest_moves += 1
				print("[autotest] coup %d : %s" % [autotest_moves, x.get("label", x.get("key"))])
				_act(x)
				return
	# Règle de table « le Valet avance de 11 » : la visite choisit le Valet et le pion, montre l'invite, puis joue +11.
	if tour_dir != "" and not tour_done.has("valet-11"):
		for x in acts:
			if x.get("type") == "move" and D.rank_of(str(x.get("card", ""))) == "J":
				tour_busy = true
				_on_card_clicked(str(x["card"]))
				sel_pawn = _ref(x["pawn"])
				_render_game()
				await _tour_shot("valet-11")
				print("[autotest] Valet +11 : invite « %s » ; cibles %d" % [prompt_label.get_parsed_text(), _pawn_choices(_choices(), sel_pawn).size()])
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
	if autotest_mute_after > 0 and autotest_moves >= autotest_mute_after:
		print("[autotest] connexion muette pendant %d ms, à mon tour" % autotest_mute_ms)
		autotest_mute_after = 0
		Online.debug_mute_until = Time.get_ticks_msec() + autotest_mute_ms
	autotest_moves += 1
	print("[autotest] coup %d : %s" % [autotest_moves, a.get("label", a.get("key"))])
	_act(a)
	if autotest_restart_after > 0 and not restarted and autotest_moves >= autotest_restart_after:
		restarted = true
		print("[autotest] Quitter puis nouvelle partie, sans arrêter l'hébergement")
		Net.send_msg({"t": "leave"})
		return
	if autotest_stop_after > 0 and not stop_requested and autotest_moves >= autotest_stop_after:
		stop_requested = true
		print("[autotest] l'hôte retourne à l'accueil puis arrête l'hébergement")
		Net.send_msg({"t": "leave"})
		return
	if autotest_moves >= autotest_limit and not finish_pending:
		# Les bots jouent encore pendant ces 2 s : sans ce garde-fou, chaque coup relancerait une attente,
		# toujours en cours quand le jeu se ferme (fuite signalée à la sortie).
		finish_pending = true
		await get_tree().create_timer(2.0).timeout
		_autotest_finish(0, "%d coups joués" % autotest_moves)


## Test --check-lang : à mon tour, je passe à l'autre langue ; chaque carte de la main doit suivre (image et aide).
func _check_lang_switch() -> void:
	autotest_check_lang = false
	var before := []
	for cv in hand_box.get_children():
		before.append([cv.texture, cv.tooltip_text])
	var first := L.lang
	_apply_lang("en" if first == "fr" else "fr")
	await get_tree().process_frame
	await get_tree().process_frame
	var old := 0
	var k := 0
	for cv in hand_box.get_children():
		if cv.texture == null or cv.texture != _texture_for(cv.card_id) or cv.texture == before[k][0] or cv.tooltip_text == before[k][1]:
			old += 1
		k += 1
	print("[autotest] langue %s → %s : %d carte(s), %d restée(s) dans l'ancienne" % [first, L.lang, k, old])
	_autotest_finish(0 if k > 0 and old == 0 else 1, "langue changée en partie")


## Test --soak : mémoire et objets, toutes les 30 s (temps réel).
func _soak_stats() -> void:
	var t0 := Time.get_ticks_msec()
	while true:
		await get_tree().create_timer(30.0, true, false, true).timeout
		if "--force-renew" in OS.get_cmdline_user_args():
			Online._on_logged_out() # comme si Epic avait coupé la connexion : elle doit se renouveler sans gêner la partie
		print("[endurance] %d s, %d partie(s), %d coups, mémoire %.1f Mo, objets %d, nœuds %d, orphelins %d, ressources %d, connecté %s" % [(Time.get_ticks_msec() - t0) / 1000, autotest_games, autotest_moves,
			Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0, Performance.get_monitor(Performance.OBJECT_COUNT), Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
			Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT), Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT), "oui" if connected else "non"])


## Test --leave-lobby : 3 s après « Quitter », on doit être à l'accueil, sans salon fantôme.
func _check_left_lobby() -> void:
	var ok := screen == "home" and room.is_empty()
	print("[autotest] après « Quitter » : écran %s, salon %s, hébergement %s" % [screen, "aucun" if room.is_empty() else str(room.get("code", "?")), "actif" if Host.is_running() else "arrêté"])
	_autotest_finish(0 if ok else 1, "retour à l'accueil" if ok else "salon fantôme")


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
	# Deux bots de niveaux différents, pour voir le réglage du niveau (sur des places libres : en ligne, un
	# autre jeu de test peut déjà être assis).
	var free := []
	var seats: Array = room.get("seats", [])
	for s in [1, 2, 3]:
		if s < seats.size() and seats[s] is Dictionary and str(seats[s].get("kind", "empty")) == "empty":
			free.append(s)
	for k in mini(2, free.size()):
		Net.send_msg({"t": "add_bot", "seat": free[k]})
		Net.send_msg({"t": "bot_level", "seat": free[k], "level": "facile" if k == 0 else "expert"})
	Net.send_msg({"t": "options", "options": {"jokers": true}})
	await get_tree().create_timer(0.5).timeout
	await _tour_shot("2-salon")
	if Online.is_hosting():
		# Partie en ligne : le salon une fois la partie annoncée chez Epic.
		var t0 := Time.get_ticks_msec()
		while not Online.is_advertised() and Time.get_ticks_msec() - t0 < 20000:
			await get_tree().create_timer(0.5).timeout
		await _tour_shot("2b-salon-en-ligne")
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
	await _tour_valet_choice()
	await _tour_joker()


## Visite : option « le Valet avance de 11 ». Le +11 tombe pile sur un pion adverse que le Valet pourrait aussi
## échanger : cliquer sa case d'arrivée demande « manger ou échanger ? » (deux boutons).
func _tour_valet_choice() -> void:
	var E = load("res://scripts/host/engine.gd")
	var seat := maxi(_seat(), 0)
	var st := 18 * seat
	var pawns := []
	var fr := []
	for s in D.SEATS:
		pawns.append([D.BASE, D.BASE, D.BASE, D.BASE])
		fr.append([false, false, false, false])
	pawns[seat] = [(st + 5) % D.TRACK, D.BASE, D.BASE, D.BASE]
	pawns[(seat + 1) % D.SEATS] = [(st + 16) % D.TRACK, D.BASE, D.BASE, D.BASE] # adversaire pile 11 cases plus loin
	var hand := ["JH", "2C"]
	var hands := [[], [], [], []]
	hands[seat] = hand
	var state := {"phase": "play", "turn": seat, "seven": null, "replay": false, "hands": hands, "board": {"pawns": pawns, "fresh": fr}, "options": E.normalize_options({"jackMove": true})}
	var was_jack := D.jack_move
	D.jack_move = true
	game["phase"] = "play"
	game["turn"] = seat
	game["seven"] = null
	game["replay"] = false
	game["pawns"] = pawns
	game["fresh"] = fr
	game["events"] = []
	me["hand"] = hand
	me["drawn"] = null
	me["received"] = null
	me["actions"] = E.legal_actions(state, seat)
	busy = false
	sent_act_version = -2
	hover_pawn = ""
	hover_target = ""
	board.set_pawns(pawns, fr)
	sel_card = ""
	_on_card_clicked("JH")
	sel_pawn = "%d.0" % seat
	var mv := {}
	for a in me["actions"]:
		if a.get("type") == "move" and a.get("card") == "JH":
			mv = a
	# (la case d'arrivée porte un pion échangeable : le clic ouvre le choix, rien ne part au serveur)
	if not mv.is_empty():
		_on_target_clicked(str(mv["key"]))
	var labels := []
	for b in prompt_actions.get_children():
		if b is Button:
			labels.append((b as Button).text)
	print("[autotest] Valet +11 sur un pion échangeable : invite « %s » ; boutons %s" % [prompt_label.get_parsed_text(), labels])
	await get_tree().create_timer(0.5).timeout
	await _tour_shot("20a-valet-manger-ou-echanger")
	jack_choice = {}
	sel_card = ""
	sel_pawn = ""
	D.jack_move = was_jack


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
	_close_win() # « Voir le plateau » : la ligne d'aide garde de quoi relancer
	await _tour_shot("21b-fin-voir-plateau")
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
		print("[autotest] quitter le jeu pendant l'hébergement : %s" % ("confirmation demandée" if confirm_overlay.visible else "aucune confirmation"))
		await _tour_shot("23-quitter-le-jeu")
		confirm_overlay.visible = false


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
	if tour_dir != "" and not tuto_play: # (les leçons du tutoriel ont leurs propres captures)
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
		# Maisons pleines et étiquettes sous les noms (« pilote auto »…) : elles ne passent plus sous les pions rentrés.
		var home4 := [100, 101, 102, 103]
		board.set_pawns([home4, home4, home4, home4], [[false, false, false, false], [false, false, false, false], [false, false, false, false], [false, false, false, false]])
		board.set_info(["Ginette", "Gaston", "Snametr", "Réjean"], [_t("déconnecté"), _t("commence"), _t("pilote auto"), _t("pilote auto")], -1)
		await _tour_shot("11c-etiquettes")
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
	Online.quit_game(code) # retire l'annonce d'une partie en ligne, puis quitte
