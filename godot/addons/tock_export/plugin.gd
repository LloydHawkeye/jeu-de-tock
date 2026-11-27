## Module de l'éditeur : branche l'export du client web (web_export.gd) sur les exports du jeu.
@tool
extends EditorPlugin

const WebExport = preload("res://addons/tock_export/web_export.gd")

var _export: EditorExportPlugin


func _enter_tree() -> void:
	_export = WebExport.new()
	add_export_plugin(_export)


func _exit_tree() -> void:
	remove_export_plugin(_export)
	_export = null
