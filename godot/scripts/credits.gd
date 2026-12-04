## Crédits du jeu (fenêtre « Crédits » de l'accueil), en français et en anglais : sections [titre, texte BBCode].
## Les licences à afficher sont celles des logiciels livrés avec le jeu : Godot (MIT, et ses composants :
## FreeType, ENet, mbed TLS…) et l'extension EOSG (MIT) ; Epic Online Services : la mention de ses marques ;
## les sons de Kenney (CC0, crédit facultatif mais mérité).
extends RefCounted

const AUTHOR := "LloydHawkeye"

const LEGAL_FILES := ["CONFIDENTIALITE.md", "CLUF.md"]

const EOSG_LICENSE := """MIT License

Copyright (c) 2022 Delano Lourenco

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE."""


## Sections des crédits dans la langue `l` ("fr" ou "en").
static func sections(l: String) -> Array:
	var version := str(ProjectSettings.get_setting("application/config/version", ""))
	var godot := _esc(Engine.get_license_text())
	var eosg := _esc(EOSG_LICENSE)
	var ft := _freetype_years()
	if l == "en":
		return [
			["Tock! — Card-Driven Ludo", "Version %s. A traditional board game from Quebec, from the Ludo family, played with cards." % version],
			["Game design", AUTHOR],
			["Card art", AUTHOR + ", with Google's Gemini AI"],
			["Programming", AUTHOR + ", with the assistance of Anthropic's Claude AI"],
			["Sounds", "Sound effects and jingles by [b]Kenney[/b] (www.kenney.nl): Casino Audio, Impact Sounds, Interface Sounds and Music Jingles packs, public domain (CC0)."],
			["Game engine", "Made with [b]Godot Engine[/b] (godotengine.org), under the MIT license:\n[font_size=13]%s[/font_size]" % godot],
			["Online play", "[b]Epic Online Services[/b]: anonymous sign-in (no account), game listings and peer-to-peer connections through Epic's relays.\nEpic, Epic Games, Epic Online Services and their logos are trademarks or registered trademarks of Epic Games, Inc. in the United States of America and elsewhere. This game is not developed, endorsed or sponsored by Epic Games.\n\n[b]EOSG[/b] plugin (Epic Online Services for Godot) by Delano Lourenco, under the MIT license:\n[font_size=13]%s[/font_size]" % eosg],
			["Godot components", "Portions of this software are copyright © %s The FreeType Project (www.freetype.org). All rights reserved.\nENet: MIT license. mbed TLS: Apache 2.0 license. The full list is below." % ft],
		]
	return [
		["Tock! — Les petits chevaux canadiens", "Version %s. Jeu de société traditionnel du Québec, de la famille des petits chevaux, qui se joue avec des cartes." % version],
		["Conception du jeu", AUTHOR],
		["Illustrations des cartes", AUTHOR + ", avec l'IA Gemini de Google"],
		["Programmation", AUTHOR + ", avec l'assistance de l'IA Claude d'Anthropic"],
		["Sons", "Bruitages et jingles de [b]Kenney[/b] (www.kenney.nl) : packs Casino Audio, Impact Sounds, Interface Sounds et Music Jingles, domaine public (CC0)."],
		["Moteur de jeu", "Fait avec [b]Godot Engine[/b] (godotengine.org), sous licence MIT (texte original, en anglais) :\n[font_size=13]%s[/font_size]" % godot],
		["Jeu en ligne", "[b]Epic Online Services[/b] : connexion anonyme (sans compte), liste des parties et connexions entre joueurs (P2P) par les relais d'Epic.\nEpic, Epic Games, Epic Online Services et leurs logos sont des marques commerciales ou déposées d'Epic Games, Inc. aux États-Unis et ailleurs. Ce jeu n'est ni développé, ni approuvé, ni parrainé par Epic Games.\n\nExtension [b]EOSG[/b] (Epic Online Services pour Godot) de Delano Lourenco, sous licence MIT :\n[font_size=13]%s[/font_size]" % eosg],
		["Composants de Godot", "Portions of this software are copyright © %s The FreeType Project (www.freetype.org). All rights reserved.\nENet : licence MIT. mbed TLS : licence Apache 2.0. La liste complète est ci-dessous." % ft],
	]


## Tous les composants de Godot et leurs licences (texte original, long), pour le bouton « Toutes les licences ».
static func all_licenses() -> String:
	var out := PackedStringArray()
	for c in Engine.get_copyright_info():
		var lines := PackedStringArray()
		for p in c.get("parts", []):
			for cr in p.get("copyright", []):
				lines.append("© " + str(cr))
			lines.append("License: " + str(p.get("license", "")))
		out.append("[b]%s[/b]\n%s" % [_esc(str(c.get("name", ""))), _esc("\n".join(lines))])
	var lic: Dictionary = Engine.get_license_info()
	for k in lic:
		out.append("[b]%s[/b]\n%s" % [_esc(str(k)), _esc(str(lic[k]))])
	return "\n\n".join(out)


## Politique de confidentialité et contrat de licence dans la langue `l` : sections [titre, texte BBCode]. Les textes
## sont ceux du dossier itch/ du dépôt, que l'export copie dans le jeu (addons/tock_export) : une seule version à tenir.
static func legal_sections(l: String) -> Array:
	var out := []
	for f in LEGAL_FILES:
		var text := _legal_text(f)
		# Chaque fichier contient le texte français, une ligne « --- », puis le texte anglais.
		var halves := text.split("\n---\n")
		if halves.size() == 2:
			out.append_array(_md_sections(halves[1 if l == "en" else 0]))
	return out


static func _legal_text(file: String) -> String:
	for dir in ["res://legal", ProjectSettings.globalize_path("res://").path_join("../itch").simplify_path()]:
		if FileAccess.file_exists(dir.path_join(file)):
			return FileAccess.get_file_as_string(dir.path_join(file)).replace("\r\n", "\n")
	return ""


## Markdown simple (titres, paragraphes, listes, gras, italique) → sections [titre, texte BBCode].
static func _md_sections(md: String) -> Array:
	var out := []
	var item := RegEx.create_from_string("^(- |\\d+\\. )")
	var title := ""
	var blocks := PackedStringArray()
	var new_block := true
	for raw in md.strip_edges().split("\n"):
		var line := raw.strip_edges()
		if line.begins_with("#"):
			if title != "":
				out.append([title, _md_inline("\n".join(blocks))])
			title = line.lstrip("#").strip_edges().get_slice(" (", 0)
			blocks = PackedStringArray()
			new_block = true
		elif line == "":
			new_block = true
		elif new_block or item.search(line) != null:
			blocks.append("• " + line.substr(2) if line.begins_with("- ") else line)
			new_block = false
		else:
			blocks[blocks.size() - 1] += " " + line
	if title != "":
		out.append([title, _md_inline("\n".join(blocks))])
	return out


static func _md_inline(s: String) -> String:
	s = _esc(s).replace("`", "")
	s = RegEx.create_from_string("\\*\\*(.+?)\\*\\*").sub(s, "[b]$1[/b]", true)
	return RegEx.create_from_string("\\*(.+?)\\*").sub(s, "[i]$1[/i]", true)


## Années du copyright de FreeType, telles que Godot les donne (« 1996-2025 »).
static func _freetype_years() -> String:
	for c in Engine.get_copyright_info():
		if str(c.get("name", "")).to_lower() == "freetype":
			for p in c.get("parts", []):
				for cr in p.get("copyright", []):
					return str(cr).get_slice(",", 0).strip_edges()
	return "1996-2025"


## Texte brut dans du BBCode : les crochets ne sont pas lus comme des balises.
static func _esc(s: String) -> String:
	return s.replace("[", "[lb]")
