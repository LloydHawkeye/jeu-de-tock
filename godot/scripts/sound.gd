## Effets sonores du jeu : à toi de jouer, pas d'un pion, pion sorti, pion mangé, échange de pions, pion rentré,
## victoire ou défaite, carte jouée, donne (cartes distribuées), carte donnée ou reçue du partenaire.
## Les bruitages sont des fichiers du dossier assets/sounds/ (nom de l'effet, éventuellement suivi de -1, -2… :
## plusieurs variantes, tirées au hasard). Un effet sans fichier est synthétisé au lancement (petits bips).
extends Node

const RATE := 22050
const ATTACK := 0.012 # montée du son (s)
const FLOOR := 0.0001 # volume de départ et d'arrivée des rampes
const PERIOD := 512 # échantillons d'une période de forme d'onde
const DIR := "res://assets/sounds"

## Notes de chaque effet synthétisé : [fréquence (Hz), durée (s), forme d'onde, volume, départ (s)], et en option
## [fréquence d'arrivée (Hz), tenue] : glissade d'une fréquence à l'autre, et son tenu (sinon il s'éteint aussitôt).
## Le bruit (« noise ») fait un petit froissement, pour les cartes.
const SOUNDS := {
	"turn": [[660, 0.14, "sine", 0.52, 0.0], [990, 0.2, "sine", 0.52, 0.12]],
	"hop": [[540, 0.05, "sine", 0.8, 0.0]],
	"enter": [[220, 0.09, "triangle", 0.08, 0.0], [440, 0.09, "triangle", 0.06, 0.05], [660, 0.12, "triangle", 0.05, 0.1]],
	"capture": [[300, 0.12, "square", 0.04, 0.0], [160, 0.22, "square", 0.04, 0.08], [70, 0.25, "sine", 0.12, 0.0]],
	"swap": [[440, 0.12, "triangle", 0.86, 0.0], [660, 0.12, "triangle", 0.86, 0.1], [440, 0.14, "triangle", 0.67, 0.2]],
	"home": [[784, 0.12, "triangle", 0.07, 0.0], [1046, 0.18, "triangle", 0.07, 0.1]],
	"win": [
		[523, 0.28, "triangle", 0.08, 0.0], [659, 0.28, "triangle", 0.08, 0.13], [784, 0.28, "triangle", 0.08, 0.26],
		[1046, 0.28, "triangle", 0.08, 0.39], [1318, 0.28, "triangle", 0.08, 0.52],
	],
	"lose": [
		[659, 0.24, "triangle", 0.08, 0.0], [587, 0.24, "triangle", 0.08, 0.15], [523, 0.24, "triangle", 0.08, 0.3],
		[440, 0.45, "triangle", 0.08, 0.45],
	],
	"card": [[43, 0.07, "noise", 0.05, 0.0]],
	"deal": [[43, 0.04, "noise", 0.03, 0.0]],
	"slide": [[43, 0.14, "noise", 0.03, 0.0]],
	# Pion mangé, renvoyé dans son enclos : un coup grave, puis il « tombe » en glissant vers le grave pendant
	# qu'il y vole.
	"fall": [
		[170, 0.3, "sine", 0.2, 0.0, 55, true],
		[620, 0.5, "triangle", 0.12, 0.08, 130, true], [930, 0.5, "sine", 0.034, 0.08, 195, true],
	],
}

## Effets joués ensemble : le choc du pion mangé, puis sa chute.
const LAYERS := {"capture": ["fall"]}

## Effets qui changent un peu de hauteur à chaque fois (pas, cartes) : moins répétitif.
const VARIED := ["enter", "capture", "card", "deal", "slide"]
## Correction de volume de chaque fichier (dB, par nom de fichier), pour que tous les effets s'entendent au même
## niveau. Mesurée en sonie perçue (pondération K de la norme ITU-R BS.1770, maximum sur 100 ms) : -20 LUFS pour
## les cartes, un peu plus fort pour les moments forts (pion sorti ou rentré, à toi de jouer, échange : -18 ;
## victoire ou défaite : -16 ; pion mangé avec sa chute : -15), un peu moins pour les sons répétés (pas d'un pion : -21,
## cartes distribuées : -22), sans dépasser 0 dB en crête. Les bips synthétisés sont réglés par leur volume (SOUNDS).
## Un nouveau fichier se mesure de la même façon avant d'être ajouté ici.
const GAIN := {
	"capture": -5.4, "win": -3.1, "lose": -2.9, "home": -9.5, "enter-1": -0.5, "enter-2": -0.6, "enter-3": -0.4,
	"card-1": -0.7, "card-2": 2.0, "card-3": 1.1, "card-4": 0.8, "deal": -2.3,
	"slide-1": 0.4, "slide-2": 2.0, "slide-3": 2.3, "slide-4": -0.4,
}

## Volume réglé par le joueur, de 0 (coupé) à 1. Courbe au carré : à 0,5 le son est nettement plus doux
## (-12 dB), comme on l'entend ; en linéaire, la moitié du curseur paraîtrait presque aussi fort que le maximum.
var volume := 0.7
var loaded_files := 0 # fichiers de assets/sounds/ chargés (test --autotest)
var _streams := {} # effet -> [AudioStream, …]
var _gains := {} # effet -> [correction de volume (dB) de chaque variante, …]
var _players: Array[AudioStreamPlayer] = []
var _next := 0
var _stopped := false


func _ready() -> void:
	# Plusieurs lecteurs : les pas d'un pion s'enchaînent vite et peuvent se chevaucher.
	for k in 10:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_players.append(p)
	add_to_group("sons")
	_load_files()
	for sound_name in SOUNDS:
		if not _streams.has(sound_name):
			_streams[sound_name] = [_render(SOUNDS[sound_name])]
			_gains[sound_name] = [0.0]


func play(sound_name: String) -> void:
	if volume <= 0.0 or _stopped or not _streams.has(sound_name):
		return
	var p := _players[_next]
	_next = (_next + 1) % _players.size()
	var list: Array = _streams[sound_name]
	var k := randi() % list.size()
	p.stream = list[k]
	p.pitch_scale = randf_range(0.93, 1.07) if sound_name in VARIED else 1.0
	p.volume_db = float(_gains[sound_name][k]) + linear_to_db(volume * volume)
	p.play()
	for layer in LAYERS.get(sound_name, []):
		play(layer)


## Le jeu se ferme (Online.quit_game, groupe « sons ») : plus aucun son. Un son encore en lecture au moment de
## quitter resterait en mémoire à la sortie.
func stop_all() -> void:
	_stopped = true
	for p in _players:
		p.stop()
		p.stream = null


func _exit_tree() -> void:
	stop_all()
	_streams.clear()


## Fichiers du dossier assets/sounds/ : « capture.ogg », « hop-1.ogg », « hop-2.ogg »…
func _load_files() -> void:
	var dir := DirAccess.open(DIR)
	if dir == null:
		return
	var files := Array(dir.get_files())
	files.sort()
	for f: String in files:
		var ext := f.get_extension().to_lower()
		if ext != "ogg" and ext != "wav":
			continue
		var path := DIR.path_join(f)
		var stream: AudioStream = AudioStreamOggVorbis.load_from_file(path) if ext == "ogg" else AudioStreamWAV.load_from_file(path)
		if stream == null:
			push_warning("Son illisible : %s" % path)
			continue
		var sound_name := f.get_basename()
		var dash := sound_name.rfind("-")
		if dash > 0 and sound_name.substr(dash + 1).is_valid_int():
			sound_name = sound_name.substr(0, dash)
		if not _streams.has(sound_name):
			_streams[sound_name] = []
			_gains[sound_name] = []
		_streams[sound_name].append(stream)
		_gains[sound_name].append(float(GAIN.get(f.get_basename(), 0.0)))
		loaded_files += 1


## Mixe les notes d'un effet dans un son PCM 16 bits mono.
static func _render(notes: Array) -> AudioStreamWAV:
	var length := 0.0
	for nt in notes:
		length = maxf(length, float(nt[4]) + float(nt[1]) + 0.02)
	var count := int(ceil(length * RATE))
	var mix := PackedFloat32Array()
	mix.resize(count)
	for nt in notes:
		var freq := float(nt[0])
		var dur := float(nt[1])
		var vol := float(nt[3])
		var start := int(float(nt[4]) * RATE)
		var freq2 := float(nt[5]) if nt.size() > 5 else freq
		var held: bool = nt.size() > 6 and bool(nt[6])
		var table := _period(str(nt[2]), maxf(freq, freq2))
		var stop := mini(count, start + int((dur + 0.02) * RATE))
		var phase := 0.0
		for k in range(start, stop):
			var t := float(k - start) / RATE
			# Enveloppe : montée puis descente exponentielles ; son tenu : il reste fort, puis s'efface à la fin.
			var g := FLOOR
			if t < ATTACK:
				g = FLOOR * pow(vol / FLOOR, t / ATTACK)
			elif held:
				g = vol * clampf((dur - t) / (dur * 0.35), 0.0, 1.0)
			elif t < dur:
				g = vol * pow(FLOOR / vol, (t - ATTACK) / (dur - ATTACK))
			# Fréquence : de freq à freq2 (glissade régulière à l'oreille, en exponentielle).
			phase = fmod(phase + freq * pow(freq2 / freq, minf(t / dur, 1.0)) / RATE, 1.0)
			var ph := phase * PERIOD
			var i := int(ph)
			mix[k] += lerpf(table[i], table[(i + 1) % PERIOD], ph - i) * g
	var data := PackedByteArray()
	data.resize(count * 2)
	for k in count:
		data.encode_s16(k * 2, int(clampf(mix[k], -1.0, 1.0) * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.stereo = false
	wav.data = data
	return wav


## Une période de la forme d'onde, sans les harmoniques trop aiguës (elles grésilleraient), crête à 1.
static func _period(wave: String, freq: float) -> PackedFloat32Array:
	var top := int(minf(RATE * 0.45, 8000.0) / freq)
	var table := PackedFloat32Array()
	table.resize(PERIOD)
	var peak := 0.0
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for k in PERIOD:
		var x := TAU * k / PERIOD
		var v := 0.0
		match wave:
			"square":
				for h in range(1, top + 1, 2):
					v += sin(x * h) / h
			"triangle":
				for h in range(1, top + 1, 2):
					v += (1.0 if ((h - 1) >> 1) % 2 == 0 else -1.0) * sin(x * h) / (h * h)
			"noise":
				v = rng.randf_range(-1.0, 1.0)
			_:
				v = sin(x)
		table[k] = v
		peak = maxf(peak, absf(v))
	for k in PERIOD:
		table[k] /= maxf(peak, 0.000001)
	return table
