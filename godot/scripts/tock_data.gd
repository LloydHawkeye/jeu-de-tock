## Données partagées du client : constantes du plateau, couleurs et pouvoirs des cartes.
## Doit correspondre à server/src/engine.js (le serveur reste l'arbitre des règles).
extends RefCounted

const SEATS := 4
const PAWNS := 4
const SEG := 18
const TRACK := 72
const HOME_SIZE := 4
const PIEU_REL := 70 # entrée de la maison : 2 cases avant la case départ
const BASE := -1
const HOME := 100

const SEAT_NAMES := ["Rouge", "Bleu", "Jaune", "Vert"]
const TEAM_NAMES := ["Rouge & Jaune", "Bleu & Vert"]
const SEAT_MAIN := [Color("#e5484d"), Color("#3b82f6"), Color("#f5c211"), Color("#22b067")]
const SEAT_LIGHT := [Color("#ff9a9c"), Color("#9cc3ff"), Color("#ffe58a"), Color("#86e8b4")]
const SEAT_DARK := [Color("#7f1a1f"), Color("#1b3a86"), Color("#7c5f00"), Color("#0c5530")]

const GOLD := Color("#f3c44f")
const GOLD_LIGHT := Color("#ffdf8a")
const TEXT := Color("#eef5ef")
const MUTED := Color("#a4bdb0")
const DANGER := Color("#ff6b6b")

const RANK_NAME := {"A": "As", "J": "Valet", "Q": "Dame", "K": "Roi", "JK": "Joker"}
const RANK_CORNER := {"A": "A", "J": "V", "Q": "D", "K": "R", "JK": ""} # joker : une étoile dessinée

## Pouvoir écrit sur chaque carte (même texte que le client web et CARTES.md).
const CARD_POWERS := {
	"A": {"big": "+1", "pill": "SORTIR", "text": "Sortir un pion", "small": "ou avancer de 1"},
	"2": {"big": "+2", "text": "Avancer de 2"},
	"3": {"big": "+3", "text": "Avancer de 3"},
	"4": {"big": "-4", "text": "Reculer de 4"},
	"5": {"big": "+5", "text": "Avancer de 5"},
	"6": {"big": "+6", "text": "Avancer de 6"},
	"7": {"big": "+7", "ribbon": "MANGE TOUT", "text": "Avancer de 7", "small": "divisible entre tes pions"},
	"8": {"big": "+8", "text": "Avancer de 8"},
	"9": {"big": "+9", "text": "Avancer de 9"},
	"10": {"big": "+10", "text": "Avancer de 10"},
	"J": {"icon": "swap", "pill": "ÉCHANGE", "text": "Échanger", "small": "un de tes pions avec un autre pion"},
	"Q": {"big": "+12", "text": "Avancer de 12"},
	"K": {"big": "+13", "pill": "SORTIR", "text": "Sortir un pion", "small": "ou avancer de 13"},
	# Variante de table : 2 jokers, JKR (rouge) et JKB (noir).
	"JK": {"big": "+18", "ribbon": "PIOCHE + REJOUE", "text": "Sortir un pion", "small": "ou avancer de 18", "note": "puis pioche une carte et rejoue"},
}

const RULES_BBCODE := """[b]But :[/b] être la première équipe à rentrer ses [b]8 pions[/b] (les siens et ceux du partenaire). Partenaires face à face : [b]Rouge & Jaune[/b] contre [b]Bleu & Vert[/b].

[b]Donnes :[/b] 5 cartes, puis 4, puis 4 : le paquet de 52 est alors épuisé, et rebattu. Le même donneur distribue tout le paquet ; quand on le rebat, le joueur à sa gauche devient donneur. Le joueur à gauche du donneur commence chaque donne. Règle de table « toujours 5 » : 5 cartes à chaque donne, la dernière donne du paquet n'en a que 3 (les cartes restantes). Au début de chaque donne, chacun donne [b]une carte face cachée à son partenaire[/b].

[b]Tour :[/b] on joue une carte et on applique son pouvoir. Si une carte est jouable, on doit jouer. Sinon on défausse une carte ; et un joueur qui n'a aucun pion en jeu (il ne pourrait plus jouer de la donne) défausse toute sa main d'un coup. Règle de table « une carte » : il ne défausse qu'une carte par tour.

[b]As[/b] : sortir un pion [i]ou[/i] avancer de 1
[b]Roi[/b] : sortir un pion [i]ou[/i] avancer de 13 (mange seulement à l'arrivée)
[b]Dame[/b] : avancer de 12
[b]Valet[/b] : échanger un de ses pions avec un pion d'une autre couleur (sur l'anneau, non protégé)
[color=#ff8a80][b]7[/b] : avancer de 7, divisible entre plusieurs pions (4+3, 3+2+1+1…). Il doit être joué en entier et [b]mange tous les pions sur son passage[/b] ![/color]
[b]4[/b] : reculer de 4
[b]2 3 5 6 8 9 10[/b] : avancer d'autant de cases
[color=#c9a8ff][b]Joker[/b] (option de la table, 2 jokers) : sortir un pion [i]ou[/i] avancer de 18, puis [b]piocher une carte[/b] et rejouer tout de suite [i]ou[/i] plus tard.[/color]

[b]Jokers :[/b] le paquet a 54 cartes, mais les donnes n'en distribuent que 52 ; les 2 qui restent servent aux pioches des jokers. Après un joker, on pioche une carte du paquet en cours, puis on rejoue tout de suite, ou on garde ses cartes pour plus tard (bouton « Rejouer plus tard »). En fin de donne, un joueur qui a encore des cartes continue à jouer seul jusqu'à les avoir toutes jouées.

[b]Manger :[/b] un pion qui termine son déplacement sur un autre pion le renvoie dans son enclos (même celui du partenaire). On ne s'arrête jamais sur son propre pion ; on saute librement les autres.

[b]Pion protégé :[/b] un pion qui vient de sortir sur sa case départ ne peut être ni mangé, ni dépassé, ni échangé tant qu'il n'a pas bougé.

[b]Maison :[/b] on y entre depuis le pieu (la flèche, 2 cases avant sa case départ), au compte exact ; sinon on refait un tour. Avec le compte exact, on peut aussi choisir de passer devant sa maison et de continuer sur la piste. Pas de saut dans la maison, jamais à reculons. [i]Astuce : sortir puis reculer de 4 place le pion à 2 cases de sa maison.[/i]

[b]Partenaire :[/b] quand tous vos pions sont rentrés, vous jouez ceux de votre partenaire (y compris le reste d'un 7)."""


static func rank_of(card: String) -> String:
	return card.substr(0, card.length() - 1)


static func suit_of(card: String) -> String:
	return card.right(1)


static func card_name(card: String) -> String:
	var r := rank_of(card)
	return RANK_NAME.get(r, r)


static func power_text(card: String) -> String:
	var p: Dictionary = CARD_POWERS.get(rank_of(card), {})
	var t: String = p.get("text", "")
	if p.has("small"):
		t += " " + p["small"]
	if p.has("note"):
		t += ", " + p["note"]
	return t


static func pieu_of(s: int) -> int:
	return (s * SEG + PIEU_REL) % TRACK


static func partner_of(s: int) -> int:
	return (s + 2) % SEATS


static func team_of(s: int) -> int:
	return s % 2


static func is_home(p: int) -> bool:
	return p >= HOME


## Convertit les tableaux JSON (nombres flottants) en entiers.
static func to_int_grid(a) -> Array:
	var out := []
	if a == null:
		return out
	for row in a:
		var r := []
		for v in row:
			r.append(int(v))
		out.append(r)
	return out


static func to_bool_grid(a) -> Array:
	var out := []
	if a == null:
		return out
	for row in a:
		var r := []
		for v in row:
			r.append(bool(v))
		out.append(r)
	return out


static func ref_str(p) -> String:
	return "%d.%d" % [int(p[0]), int(p[1])]


## Lit une adresse saisie ou collée : lien web d'invitation (https://….trycloudflare.com/?room=CODE),
## adresse WebSocket (wss://…/ws), adresse locale (192.168.1.12:3000)… → {"ws": url, "code": code}.
static func parse_address(text: String) -> Dictionary:
	var t := text.strip_edges()
	var params := {}
	var q := t.find("?")
	if q >= 0:
		for part in t.substr(q + 1).split("&", false):
			var kv := part.split("=", true, 1)
			if kv.size() == 2:
				params[kv[0]] = kv[1]
		t = t.substr(0, q)
	var code := str(params.get("room", "")).to_upper()
	if params.has("server"):
		var inner := parse_address(str(params["server"]).uri_decode())
		if code != "":
			inner["code"] = code
		return inner
	var frag_at := t.find("#")
	if frag_at >= 0:
		t = t.substr(0, frag_at)
	var scheme := ""
	var rest := t
	var si := t.find("://")
	if si >= 0:
		scheme = t.substr(0, si).to_lower()
		rest = t.substr(si + 3)
	var slash := rest.find("/")
	var hostport := rest if slash < 0 else rest.substr(0, slash)
	if hostport == "":
		return {"ws": "", "code": code}
	var secure := scheme == "https" or scheme == "wss"
	if scheme == "":
		# Sans préfixe : un nom de domaine passe par Internet (wss), une adresse locale sans port prend 3000.
		var hname := hostport.split(":")[0]
		var local: bool = hname == "localhost" or hname.is_valid_ip_address() or not hname.contains(".")
		secure = not local
		if local and not hostport.contains(":"):
			hostport += ":3000"
	return {"ws": ("wss://" if secure else "ws://") + hostport + "/ws", "code": code}
