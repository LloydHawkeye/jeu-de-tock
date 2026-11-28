## Langues du jeu (même principe que web/js/i18n.js) : le français est écrit dans le code ; les autres langues
## viennent du dictionnaire « phrase française → traduction » du client web (web/i18n/en.json), partagé.
##
## Les textes fixes de l'interface (étiquettes, boutons, aides) sont traduits automatiquement par Godot dès que
## la langue change. Les textes composés passent par t() :
##   L.t("Au tour de {0}…", [nom])   phrase dans la langue choisie (absente du dictionnaire : reste en français)
##   L.tm(m)                         message du serveur : message structuré {tpl, args} (journal) ou texte français
##                                   déjà composé (erreurs, messages de la table), reconnu grâce aux modèles {0}
extends RefCounted

const LANGS := {"fr": "Français", "en": "English"}

static var lang := "fr"
static var _dict := {}
static var _patterns := [] # [RegEx, numéros des valeurs dans l'ordre, modèle]
static var _translation: Translation


## Langue par défaut : celle du système (français ou anglais).
static func default_lang() -> String:
	return "fr" if OS.get_locale_language() == "fr" else "en"


## Charge la langue depuis le dossier du client web (web_root) et l'applique à toute l'interface.
static func set_lang(l: String, web_root: String) -> void:
	lang = l if LANGS.has(l) else "fr"
	_dict = {}
	if lang != "fr" and web_root != "":
		var raw := FileAccess.get_file_as_string(web_root.path_join("i18n/%s.json" % lang))
		var d = JSON.parse_string(raw) if raw != "" else null
		if d is Dictionary:
			_dict = d
	if _translation != null:
		TranslationServer.remove_translation(_translation)
		_translation = null
	if not _dict.is_empty():
		_translation = Translation.new()
		_translation.locale = lang
		for k in _dict:
			_translation.add_message(k, str(_dict[k]))
		TranslationServer.add_translation(_translation)
	_patterns = []
	for k in _dict:
		var key := str(k)
		if key.find("{0}") < 0 and key.find("{1}") < 0:
			continue
		var re := RegEx.new()
		var nums := []
		var src := "^"
		var parts := key.split("{")
		src += _escape(parts[0])
		for i in range(1, parts.size()):
			var close := parts[i].find("}")
			var num := parts[i].substr(0, close)
			if close > 0 and num.is_valid_int():
				nums.append(int(num))
				src += "([\\s\\S]+?)" + _escape(parts[i].substr(close + 1))
			else:
				src += _escape("{" + parts[i])
		re.compile(src + "$")
		_patterns.append([re, nums, key])
	TranslationServer.set_locale(lang)


static func _escape(s: String) -> String:
	var out := ""
	for ch in s:
		out += ("\\" + ch) if ".*+?^${}()|[]\\/".contains(ch) else ch
	return out


static func _fill(s: String, args: Array) -> String:
	var out := s
	for k in range(args.size() - 1, -1, -1):
		out = out.replace("{%d}" % k, str(args[k]))
	return out


## Phrase dans la langue choisie ; {0}, {1}… sont remplacés par les valeurs.
static func t(s: String, args := []) -> String:
	return _fill(s if lang == "fr" else str(_dict.get(s, s)), args)


## Texte français déjà composé (avec ses valeurs) : traduit si un modèle du dictionnaire le reconnaît.
static func translate_composed(s: String) -> String:
	if lang == "fr" or s == "":
		return s
	if _dict.has(s):
		return str(_dict[s])
	for p in _patterns:
		var m: RegExMatch = (p[0] as RegEx).search(s)
		if m == null:
			continue
		var args := []
		var nums: Array = p[1]
		args.resize(nums.size())
		for i in nums.size():
			if int(nums[i]) >= args.size():
				args.resize(int(nums[i]) + 1)
			args[int(nums[i])] = m.get_string(i + 1)
		return _fill(str(_dict[p[2]]), args)
	return s


## Message du serveur dans la langue choisie (les {pN} restent : le client y met les noms).
static func tm(m) -> String:
	if m == null:
		return ""
	if not (m is Dictionary):
		return translate_composed(str(m))
	var args := []
	for a in m.get("args", []):
		args.append(tm(a) if a is Dictionary else str(a))
	var tpl := str(m.get("tpl", ""))
	return _fill(tpl if lang == "fr" else str(_dict.get(tpl, tpl)), args)
