## Petits effets sonores synthétisés au lancement (aucun fichier audio) : les mêmes que la version web
## (web/js/sound.js). À toi de jouer, pas d'un pion, pion mangé, échange, pion rentré, victoire.
extends Node

const RATE := 22050
const ATTACK := 0.012 # montée du son (s)
const FLOOR := 0.0001 # volume de départ et d'arrivée des rampes, comme dans la version web
const PERIOD := 512 # échantillons d'une période de forme d'onde

## Notes de chaque effet : [fréquence (Hz), durée (s), forme d'onde, volume, départ (s)].
const SOUNDS := {
	"turn": [[660, 0.14, "sine", 0.07, 0.0], [990, 0.2, "sine", 0.07, 0.12]],
	"hop": [[540, 0.05, "sine", 0.025, 0.0]],
	"capture": [[300, 0.12, "square", 0.04, 0.0], [160, 0.22, "square", 0.04, 0.08]],
	"swap": [[440, 0.1, "triangle", 0.07, 0.0], [660, 0.1, "triangle", 0.07, 0.09]],
	"home": [[784, 0.12, "triangle", 0.07, 0.0], [1046, 0.18, "triangle", 0.07, 0.1]],
	"win": [
		[523, 0.28, "triangle", 0.08, 0.0], [659, 0.28, "triangle", 0.08, 0.13], [784, 0.28, "triangle", 0.08, 0.26],
		[1046, 0.28, "triangle", 0.08, 0.39], [1318, 0.28, "triangle", 0.08, 0.52],
	],
}

var enabled := true
var _streams := {}
var _players: Array[AudioStreamPlayer] = []
var _next := 0


func _ready() -> void:
	# Plusieurs lecteurs : les pas d'un pion s'enchaînent vite et peuvent se chevaucher.
	for k in 8:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_players.append(p)
	for sound_name in SOUNDS:
		_streams[sound_name] = _render(SOUNDS[sound_name])


func play(sound_name: String) -> void:
	if not enabled or not _streams.has(sound_name):
		return
	var p := _players[_next]
	_next = (_next + 1) % _players.size()
	p.stream = _streams[sound_name]
	p.play()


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
		var table := _period(str(nt[2]), freq)
		var stop := mini(count, start + int((dur + 0.02) * RATE))
		for k in range(start, stop):
			var t := float(k - start) / RATE
			# Enveloppe : montée puis descente exponentielles (exponentialRampToValueAtTime de la version web).
			var g := FLOOR
			if t < ATTACK:
				g = FLOOR * pow(vol / FLOOR, t / ATTACK)
			elif t < dur:
				g = vol * pow(FLOOR / vol, (t - ATTACK) / (dur - ATTACK))
			var ph := fmod(t * freq, 1.0) * PERIOD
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
			_:
				v = sin(x)
		table[k] = v
		peak = maxf(peak, absf(v))
	for k in PERIOD:
		table[k] /= maxf(peak, 0.000001)
	return table
