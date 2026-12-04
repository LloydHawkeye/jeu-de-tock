## Module de l'éditeur : branche l'intégration des cartes et des traductions (assets_export.gd) sur les exports du jeu.
@tool
extends EditorPlugin

const AssetsExport = preload("res://addons/tock_export/assets_export.gd")

var _export: EditorExportPlugin


func _enter_tree() -> void:
	_export = AssetsExport.new()
	add_export_plugin(_export)


func _exit_tree() -> void:
	remove_export_plugin(_export)
	_export = null
