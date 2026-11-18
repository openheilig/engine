extends SceneTree
## Calls the existing production resolver without entering Main's scene lifecycle.

func _init() -> void:
	var output: String = ""
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--output="):
			output = arg.trim_prefix("--output=")
	var install: String = Sacred.find_install()
	if output.is_empty() or install.is_empty():
		quit(1)
		return
	var app: Node = load("res://main.gd").new()
	var world: Sacred.World = Sacred.World.new(install.path_join("world"))
	var rows: Array[Dictionary] = []
	var failed: bool = not world.is_open()
	for campaign: String in ["", "underworld"]:
		var directory: String = "bin" if campaign.is_empty() else "bin/addon"
		for class_directory: String in Sacred.Hero.TYPE_DIR.values():
			app.set("_start_class", class_directory)
			app.set("_campaign", campaign)
			var ok: bool = app.call("_apply_retail_start", install)
			if not ok:
				failed = true
				rows.append({"class_directory": class_directory, "campaign": campaign, "resolved": false})
				continue
			var template_name: String = app.get("_start_template")
			var template_path: String = install.path_join("templates").path_join(template_name)
			var hero: Sacred.Hero = Sacred.Hero.new(template_path)
			var position: Vector2i = app.get("_retail_start")
			var same_class: bool = hero.found and hero.class_dir() == class_directory
			var sector_present: bool = world.has_sector(position.x / 64, position.y / 64)
			failed = failed or not same_class or not sector_present
			var start_path: String = install.path_join(directory).path_join(class_directory).path_join("startcode.bin")
			rows.append({"class_directory": class_directory, "campaign": "ancaria" if campaign.is_empty() else campaign,
				"resolved": true, "same_class": same_class, "character_type": hero.character_type,
				"template": template_name, "template_sha256": FileAccess.get_sha256(template_path), "template_level": hero.level,
				"model": app.get("_player_model"), "start_cell": [position.x, position.y], "start_layer": app.get("_retail_start_layer"),
				"startcode_sha256": FileAccess.get_sha256(start_path), "sector_present": sector_present})
	app.free()
	failed = failed or rows.size() != 16
	var result: Dictionary = {"class": "measured", "scope": "production start resolver component only; Main never added to tree, no menu/render/gameplay/native launch", "rows": rows,
		"source_sha256": {"main.gd": FileAccess.get_sha256("res://main.gd"), "formats/hero.gd": FileAccess.get_sha256("res://formats/hero.gd"), "formats/startcode.gd": FileAccess.get_sha256("res://formats/startcode.gd")},
		"world_key_sha256": FileAccess.get_sha256(install.path_join("world/sectors.keyx")), "all_resolved": not failed}
	var file: FileAccess = FileAccess.open(output, FileAccess.WRITE)
	if file == null:
		quit(1)
		return
	file.store_string(JSON.stringify(result) + "\n")
	file.close()
	print("census-class-flow\trows=%d\tall_resolved=%s\tordinary_menu_verified=false" % [rows.size(), not failed])
	quit(1 if failed else 0)
