extends SceneTree
## Load-path micro-benchmarks: every startup piece run on its own, without
## launching the game. Each case gets untimed per-repeat setup (fresh readers,
## cleared shared tables) and a timed run; the report is TSV with the median,
## min and max over repeats plus the archive counters of the last repeat.
##
##   godot --headless --path . -s res://tools/load_bench.gd -- --list
##   godot --headless --path . -s res://tools/load_bench.gd -- --only=reader.,texture.
##   godot --path . -s res://tools/load_bench.gd -- --only=texture.upload   (needs a GPU)
##
## Flags: --install=DIR (default: remembered install), --only=PREFIX[,PREFIX]
## (case-name prefixes), --repeat=N (default 5; costly cases cap at 3),
## --all (include slow cases).
##
## Nothing here is preloaded: compile.* cases spawn a fresh process that loads
## one script graph, so this file must not drag that graph in itself.
## Headless runs use the dummy renderer: upload and draw costs are only real
## in a windowed run, and texture.upload refuses to report a headless number.

const START_CELL := Vector2(3236.5, 2511.5)     ## Seraphim opening, as save_restore_check
const START_SECTOR := Vector2i(50, 39)
const PAKS := ["pak/texture.pak", "pak/models.pak", "pak/sound.pak", "pak/mixed.pak",
	"pak/items.pak", "world/static.pak", "world/floor.pak"]
const TEXTURE_SAMPLE := 64
const BODY := "SERAPHIM.GRN"
const CLIPS := 16
const LOOT_SAMPLE := 16
const FX_FRAMES := 120
const PISTOL := 1856        ## gunfire_flash_check's weapon definition

var S                       ## res://sacred.gd, loaded at run time
var install := ""
var ctx: Dictionary = {}    ## lazily opened shared readers, never timed
var cases: Array[Dictionary] = []
var errors := ErrorCount.new()

## A case that logs an engine/script error measured a broken path, not a load.
class ErrorCount extends Logger:
	var count := 0
	var first := ""
	func _log_error(_function: String, _file: String, _line: int, code: String,
			rationale: String, _editor_notify: bool, _error_type: int,
			_script_backtraces: Array[ScriptBacktrace]) -> void:
		count += 1
		if first == "":
			first = rationale if rationale != "" else code


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	for a in args:
		if a.begins_with("--compile-probe="):
			var path := a.trim_prefix("--compile-probe=")
			var t := Time.get_ticks_usec()
			var script := load(path)
			print("compile-probe\t%d\t%s" % [Time.get_ticks_usec() - t, script != null])
			quit(0 if script != null else 1)
			return
	_main(args)


func _main(args: PackedStringArray) -> void:
	var only := PackedStringArray()
	var repeat := 5
	var list := false
	var slow := false
	for a in args:
		if a.begins_with("--install="): install = a.trim_prefix("--install=")
		elif a.begins_with("--only="): only = a.trim_prefix("--only=").split(",", false)
		elif a.begins_with("--repeat="): repeat = maxi(1, a.trim_prefix("--repeat=").to_int())
		elif a == "--list": list = true
		elif a == "--all": slow = true
	_register()
	OS.add_logger(errors)
	if list:
		for c in cases:
			print("%s%s" % [c["name"], "\t(slow)" if c.get("slow", false) else ""])
		quit()
		return
	S = load("res://sacred.gd")
	if install == "":
		install = S.find_install()
	if install == "":
		printerr("load_bench: no install; pass --install=DIR")
		quit(2)
		return
	var profile = load("res://formats/mod_manifest.gd").new(install, [])
	if not profile.ok() or S.Pak.configure_profile(profile) != "":
		printerr("load_bench: content profile refused: %s" % profile.error_text())
		quit(2)
		return
	# Shared readers are opened once here so no case pays for another's setup.
	for warm in [_tex_pak, _world, _statics, _mixed, _items, _creatures, _body_entry]:
		warm.call()
	await process_frame     # root must be inside the tree for view cases
	print("case\tmedian_ms\tmin_ms\tmax_ms\treads\tread_kb\topens\titems_builds\tnote")
	var failed := false
	for c in cases:
		var name: String = c["name"]
		if not only.is_empty() and not _matches(name, only):
			continue
		if c.get("slow", false) and not slow and only.is_empty():
			continue
		var times: Array[float] = []
		var note: String = c.get("note", "")
		var counters := [0, 0, 0, 0]
		for i in (mini(repeat, 3) if c.get("costly", false) else repeat):
			var state = c["setup"].call() if c.has("setup") else null
			if state is String:     # setup refusal: this case cannot run here
				note = state
				break
			var before := [S.Pak.read_calls, S.Pak.read_bytes, S.Pak.opens, S.Items.builds]
			var errors_before := errors.count
			var t := Time.get_ticks_usec()
			var result = null
			if c.get("async", false):
				result = await c["run"].call(state)
			else:
				result = c["run"].call(state)
			var elapsed := (Time.get_ticks_usec() - t) / 1000.0
			if result is float:     # the case timed itself (child process)
				elapsed = result
			elif result is Dictionary:     # timed itself and reports a breakdown
				elapsed = result["ms"]
				note = "%s; %s" % [c.get("note", ""), result["note"]]
			elif result is String and result != "":
				note = "FAILED: " + result
				failed = true
				break
			if errors.count != errors_before:
				note = "FAILED: logged %s" % errors.first
				errors.first = ""
				failed = true
				break
			times.append(elapsed)
			counters = [S.Pak.read_calls - before[0], (S.Pak.read_bytes - before[1]) / 1024,
				S.Pak.opens - before[2], S.Items.builds - before[3]]
		if times.is_empty():
			print("%s\t-\t-\t-\t-\t-\t-\t-\t%s" % [name, note])
			continue
		times.sort()
		print("%s\t%.2f\t%.2f\t%.2f\t%d\t%d\t%d\t%d\t%s" % [name, times[times.size() / 2],
			times[0], times[-1], counters[0], counters[1], counters[2], counters[3], note])
	quit(1 if failed else 0)


static func _matches(name: String, prefixes: PackedStringArray) -> bool:
	for p in prefixes:
		if name.begins_with(p):
			return true
	return false


func _add(name: String, run: Callable, setup: Callable = Callable(), extra: Dictionary = {}) -> void:
	var c := {"name": name, "run": run}
	if setup.is_valid():
		c["setup"] = setup
	c.merge(extra)
	cases.append(c)


func _register() -> void:
	for script in ["res://sacred.gd", "res://world/game_session.gd", "res://main.gd"]:
		_add("compile.%s" % script.get_file().get_basename(), _compile.bind(script), Callable(),
			{"costly": true, "note": "fresh process, one script graph"})
	_add("profile.memo", _profile.bind(false))
	_add("profile.refresh", _profile.bind(true), Callable(),
		{"slow": true, "costly": true, "note": "rehashes every install file"})
	_add("install.probe", func(_s): load("res://formats/install_profile.gd").probe(install))
	for rel in PAKS:
		_add("pak.open.%s" % rel.get_file().get_basename(), func(_s): S.Pak.new(_p(rel)))

	_add("reader.world", func(_s): S.World.new(_p("world")))
	_add("reader.tiles", func(_s): S.Tiles.new(_p("pak/tiles.pak")))
	_add("reader.statics", func(pak): S.Statics.new(pak), _open.bind("world/static.pak"))
	_add("reader.mixed", func(pak): S.Mixed.new(pak), _open.bind("pak/mixed.pak"))
	_add("reader.items", func(pak): S.Items.new(pak), _open.bind("pak/items.pak"))
	_add("reader.creatures", func(_s): S.Creatures.new(_p("pak")))
	_add("reader.records", func(_s): load("res://world/record_store.gd").new(_items(), _mixed()))
	_add("reader.footprints", func(_s): S.Footprints.new(_statics(), _items()))
	_add("reader.triggers", func(_s): S.Triggers.new(_p("world/triggers.pak")))
	_add("reader.weapons", func(_s): S.Weapons.new(_p("pak/weapon.pak")))
	_add("reader.armour", func(_s): S.Armour.new(install, _items()))
	_add("reader.balance", func(_s): S.Balance.new(install))
	_add("reader.factions", func(_s): S.Factions.new(install))
	_add("reader.sectors", func(_s): S.Sectors.new(install))
	_add("reader.startcode", func(_s): S.Startcode.new(_p("bin/type_npc_seraphim")))
	_add("reader.funk", func(_s): S.Funk.new(_p("bin/type_npc_seraphim")))
	_add("reader.spawn_levels", func(_s): S.SpawnLevels.new(_p("bin/type_npc_seraphim")))
	_add("reader.resources", func(_s): S.Resources.new(_p("scripts/us/global.res")))
	_add("reader.equipment", func(_s): S.Equipment.new(install))
	_add("reader.wpmod", func(_s): S.Wpmod.new(install))
	_add("reader.sets", func(_s): S.Sets.new(install))
	_add("world.interior", _interior)
	_add("world.walkable", func(_s): load("res://world/walkable.gd").new(_world()))
	_add("world.sector-inflate-3x3", _inflate_sectors)
	_add("hero.templates", _hero_templates, Callable(), {"note": "every template, one items table"})

	_add("texture.read-sample", _read_sample, _open.bind("pak/texture.pak"),
		{"note": "%d spread entries" % TEXTURE_SAMPLE})
	_add("texture.stems", func(pak): S.TextureFormat._stems(pak), _open.bind("pak/texture.pak"))
	# Post-Task-9 the lookup reads the index the stem pass caches, so the case
	# measures it after a stem pass; the cold scan fallback stays covered by
	# cursor_check (cold + warm equivalence against an independent byte scan).
	_add("texture.cursor-scan", _cursor_scan, _cursor_index_setup,
		{"note": "find_named after the stem pass cached the exact-name index"})
	_add("texture.decode-gdscript", _decode_sample.bind(false), _texture_blobs,
		{"note": "inflate + GDScript ARGB4444->RGBA8 / BGRA swap"})
	_add("texture.decode-render", _decode_sample.bind(true), _texture_blobs,
		{"note": "inflate + Image.convert path"})
	_add("texture.display-cache", _display_cache, _texture_blobs,
		{"note": "user:// RGBA8 cache, warm after the first repeat"})
	_add("texture.upload", _upload, _upload_setup)
	_add("image.loading-bmp", _loading_bmp)

	_add("models.index", func(pak): S.Models.new(pak).index_of(BODY), _open.bind("pak/models.pak"))
	_add("models.mesh", func(m): m.mesh_arrays(_body_entry()), _fresh_models)
	_add("models.skeleton", _skeleton, _fresh_models)
	_add("models.clips", _clips, _fresh_models, {"note": "first %d body clips" % CLIPS})
	_add("rig.player", _player_rig, _fresh_models, {"note": "PlayerView; dummy renderer when headless"})

	_add("loot.ground-views", _loot_views, _fresh_models,
		{"note": "%d ground items: GRN + skin + placement, fresh models" % LOOT_SAMPLE})
	_add("loot.hud-icons", _hud_icons, _fresh_models,
		{"note": "%d weapon slot renders (SubViewport)" % LOOT_SAMPLE})
	_add("loot.sparkles-mount", func(_s): load("res://view/native_loot_sparkles.gd").new().configure(_tex_pak(), 2))

	# Spell/effect painters: texture mount (first use), then per-frame floor
	# command cost on a settled view with the effect admitted. Frame cases
	# step the effect state and rebuild the floor's live commands FX_FRAMES
	# times and report milliseconds per frame; GPU time needs a windowed run.
	_add("fx.mount.gunfire", func(_s): return load("res://view/native_gunfire_view.gd").new()._mount(_tex_pak()))
	_add("fx.mount.hard-hit", func(_s): return load("res://view/native_hard_hit_view.gd").new()._mount(_tex_pak()))
	_add("fx.mount.meteor", func(m): return load("res://view/native_meteor_view.gd").new()._mount(m, _tex_pak()), _fresh_models)
	_add("fx.mount.teleport", func(_s): return load("res://view/native_teleport_view.gd").new().mount(_tex_pak(), _billboard()))
	_add("fx.mount.morph-sigil", func(_s): return load("res://view/native_morph_sigil_view.gd").new().mount(_tex_pak()))
	_add("fx.mount.morph-burst", func(_s): return load("res://view/native_morph_burst_view.gd").new().mount(_tex_pak(), _billboard()))
	_add("fx.mount.stargate", _mount_stargate)
	_add("fx.mount.corpse", _mount_corpse)
	_add("fx.mount.ritual", _mount_ritual)

	_add("session.new_game", _new_game, _clear_items, {"costly": true, "note": "fresh items table"})
	_add("view.region-3x3", _view_region, Callable(), {"async": true, "costly": true,
		"note": "SectorView.load_region in settle slices"})
	# Last: the effect scene stays mounted and would tax every later frame.
	for fx in ["baseline", "gunfire", "hard-hit", "teleport", "ritual"]:
		_add("fx.frame.%s" % fx, _fx_frame.bind(fx), Callable(), {"async": true, "costly": true,
			"note": "ms/frame over %d frames%s" % [FX_FRAMES, ", no effect" if fx == "baseline" else ""]})


# --- shared, untimed state ------------------------------------------------

func _p(rel: String) -> String:
	return install.path_join(rel)

func _open(rel: String):
	return S.Pak.new(_p(rel))

func _tex_pak():
	if not ctx.has("tex"): ctx["tex"] = _open("pak/texture.pak")
	return ctx["tex"]

func _world():
	if not ctx.has("world"): ctx["world"] = S.World.new(_p("world"))
	return ctx["world"]

func _statics():
	if not ctx.has("statics"): ctx["statics"] = S.Statics.new(_open("world/static.pak"))
	return ctx["statics"]

func _mixed():
	if not ctx.has("mixed"): ctx["mixed"] = S.Mixed.new(_open("pak/mixed.pak"))
	return ctx["mixed"]

func _items():
	if not ctx.has("items"): ctx["items"] = S.Items.new(_open("pak/items.pak"))
	return ctx["items"]

func _creatures():
	if not ctx.has("creatures"): ctx["creatures"] = S.Creatures.new(_p("pak"))
	return ctx["creatures"]

func _fresh_models():
	return S.Models.new(_open("pak/models.pak"))

func _body_entry() -> int:
	if not ctx.has("body"): ctx["body"] = _fresh_models().index_of(BODY)
	return ctx["body"]

func _clear_items():
	S.Items._shared.clear()
	return null

## Deterministic texture sample spread over the whole archive, read once.
func _texture_blobs() -> Array:
	if ctx.has("tex_blobs"):
		return ctx["tex_blobs"]
	var pak = _tex_pak()
	var out := []
	for id in range(1, pak.count(), maxi(1, pak.count() / TEXTURE_SAMPLE)):
		var buf: PackedByteArray = pak.blob(id, 80)
		if buf.size() >= 37 and buf.decode_u16(32) * buf.decode_u16(34) > 0:
			out.append([id, buf])
	ctx["tex_blobs"] = out
	return out


# --- case bodies ----------------------------------------------------------

## Compile time of one script graph in a fresh process: the in-process cache
## cannot be bypassed reliably (CACHE_MODE_IGNORE_DEEP measured 10 s, then 0.1 s).
func _compile(_s, script: String):
	var out := []
	var code := OS.execute(OS.get_executable_path(), ["--headless", "--path",
		ProjectSettings.globalize_path("res://"), "-s", "res://tools/load_bench.gd", "--",
		"--compile-probe=" + script], out, true)
	for line: String in "".join(out).split("\n"):
		if line.begins_with("compile-probe\t"):
			return line.split("\t")[1].to_float() / 1000.0
	return "compile probe failed (exit %d)" % code

func _profile(_s, refresh: bool) -> void:
	if refresh:
		OS.set_environment("OPENHEILIG_PROFILE_REFRESH", "1")
	load("res://formats/mod_manifest.gd").new(install, [])
	if refresh:
		OS.unset_environment("OPENHEILIG_PROFILE_REFRESH")

func _interior(_s) -> void:
	load("res://world/interior.gd").new(_world(), _statics(),
		S.Triggers.new(_p("world/triggers.pak")), _items(), _creatures())

func _inflate_sectors(_s) -> void:
	var w = _world()
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			w.sector(START_SECTOR.x + dx, START_SECTOR.y + dy)

func _hero_templates(_s) -> void:
	var dir: String = S.Pak.resolve(_p("templates"))
	for f in DirAccess.get_files_at(dir):
		if f.get_extension().to_lower() == "ptx":
			S.Hero.new(dir.path_join(f), _items())

func _read_sample(pak) -> void:
	for id in range(1, pak.count(), maxi(1, pak.count() / TEXTURE_SAMPLE)):
		pak.blob(id, 80)

func _cursor_scan(pak) -> void:
	var cursor = load("res://view/cursor.gd")
	cursor.find_named(pak, cursor.NAME)

func _cursor_index_setup():
	var pak = _open("pak/texture.pak")
	S.TextureFormat._stems(pak)
	return pak

func _decode_sample(blobs: Array, render: bool) -> void:
	for pair in blobs:
		var buf: PackedByteArray = pair[1]
		S.TextureFormat._decode(buf, pair[0], buf.decode_u16(32), buf.decode_u16(34),
			buf.decode_u8(36), render)

func _display_cache(blobs: Array) -> void:
	for pair in blobs:
		S.TextureFormat.decode_texture(_tex_pak(), pair[0], false, pair[1])

func _upload_setup():
	if RenderingServer.get_rendering_device() == null:
		return "skipped: needs a windowed (non-headless) run"
	if not ctx.has("tex_images"):
		var images := []
		for pair in _texture_blobs():
			var img = S.TextureFormat.decode_texture(_tex_pak(), pair[0], false, pair[1])
			if img != null:
				images.append(img)
		ctx["tex_images"] = images
	return ctx["tex_images"]

func _upload(images: Array) -> void:
	for img in images:
		ImageTexture.create_from_image(img)

func _loading_bmp(_s) -> void:
	Image.new().load_bmp_from_buffer(FileAccess.get_file_as_bytes(S.Pak.resolve(_p("pak/loading0.bmp"))))

func _skeleton(m) -> void:
	var e := _body_entry()
	m.bones(e)
	m.bind_poses(e)
	m.mesh_weights(e)

func _clips(m) -> void:
	for clip in m.clip_catalogue(BODY.get_basename()).slice(0, CLIPS):
		m.clip(int(clip["entry"]))

func _player_rig(m) -> void:
	var view = load("res://view/player_view.gd").new(m, BODY, _tex_pak(), -1)
	if view.node != null:
		view.node.free()

func _new_game(_s) -> String:
	return load("res://world/game_session.gd").new_game(install, START_CELL, "", "", 0).error

## Times only load_region: views and the interior are built untimed first.
func _view_region(_s):
	var cam = load("res://iso_camera.gd").new()
	root.add_child(cam)
	var view = load("res://view/sector_view.gd").new()
	var floor_pak = _open("world/floor.pak")
	var interior = load("res://world/interior.gd").new(_world(), _statics(),
		S.Triggers.new(_p("world/triggers.pak")), _items(), _creatures())
	view.setup(cam, _tex_pak(), S.Tiles.new(_p("pak/tiles.pak")), _world(), _statics(), _mixed(),
		_items(), {"floor_pak": floor_pak if floor_pak.is_open() else null, "interior": interior})
	root.add_child(view)
	view.set_settle_mode(true)
	view.stage_timing = true
	var t := Time.get_ticks_usec()
	await view.load_region(START_SECTOR.x, START_SECTOR.y, 1)
	var elapsed := (Time.get_ticks_usec() - t) / 1000.0
	# Stage CPU of the last repeat: sector stages are inside "stream".
	var split: Dictionary = view.stage_usec
	var stages := split.keys()
	stages.sort_custom(func(a, b): return split[a] > split[b])
	var parts := PackedStringArray()
	for stage in stages:
		parts.append("%s=%.0f" % [stage, split[stage] / 1000.0])
	view.queue_free()
	cam.queue_free()
	await process_frame
	return {"ms": elapsed, "note": "split ms (last repeat): " + " ".join(parts)}


# --- loot -------------------------------------------------------------------

## Item definitions whose model resolves in models.pak, spread over the table.
func _loot_definitions(weapons_only: bool) -> PackedInt32Array:
	var key := "loot_weapons" if weapons_only else "loot_all"
	if ctx.has(key):
		return ctx[key]
	var items = _items()
	var models = _fresh_models()
	var found := PackedInt32Array()
	for definition in range(1, items.record_count()):
		if weapons_only and items.weapon_row_of(definition) <= 0:
			continue
		if items.has_definition(definition) and models.index_of(items.name_of(definition)) >= 0:
			found.append(definition)
	var out := PackedInt32Array()
	for i in mini(LOOT_SAMPLE, found.size()):
		out.append(found[i * found.size() / mini(LOOT_SAMPLE, found.size())])
	ctx[key] = out
	return out

func _loot_views(models):
	var items = _items()
	var defs := _loot_definitions(false)
	if defs.is_empty():
		return "no item definition resolves to a models.pak entry"
	var script = load("res://view/ground_loot_view.gd")
	for definition in defs:
		var view = script.new(models, items, definition, _tex_pak())
		if view.node == null:
			return "definition %d built no node" % definition
		if not view.place_object(START_CELL, Vector2.RIGHT, 0.0, items.category_of(definition)):
			return "definition %d refused placement" % definition
		view.node.free()
	return null

func _hud_icons(models):
	var defs := _loot_definitions(true)
	if defs.is_empty():
		return "no weapon definition resolves to a models.pak entry"
	if not ctx.has("weapons"):
		ctx["weapons"] = S.Weapons.new(_p("pak/weapon.pak"))
	var render = load("res://view/hud_item_render.gd").new()
	root.add_child(render)
	for definition in defs:
		render.show_item(models, _tex_pak(), _items(), ctx["weapons"], definition)
	render.free()
	return null


# --- effect painters ------------------------------------------------------

func _billboard() -> Basis:
	return load("res://view/native_actor_shadow.gd").CAMERA.inverse()

func _noop(_a = null, _b = null, _c = null) -> void:
	pass

func _mount_stargate(_s):
	var images = load("res://world/native_stargate.gd").mount(_tex_pak())
	if images.is_empty():
		return "stargate textures are not mounted"
	load("res://view/native_stargate_view.gd").new(images)
	return null

func _mount_corpse(_s):
	var result: Dictionary = load("res://view/native_corpse_fx_view.gd").new().configure(_tex_pak(), Callable(self, "_noop"))
	return null if result.get("ok", false) else str(result.get("error", result))

## The ritual painter mounts inside sync(); this is its first-use texture set.
func _mount_ritual(_s):
	var ritual = load("res://view/native_ritual_view.gd")
	for name in [ritual.GLOW, ritual.RAYS, ritual.SPARK, ritual.HELLGATE]:
		var entry: int = S.TextureFormat.find_model_texture(_tex_pak(), name)
		var image = S.TextureFormat.decode_texture(_tex_pak(), entry, false) if entry >= 0 else null
		if image == null:
			return "ritual texture missing: " + name
		ImageTexture.create_from_image(image)
	return null

## One settled view around the opening hero, shared by every fx.frame case
## (mirrors native_hard_hit_check's scene). Built untimed on first use.
func _fx_scene() -> Dictionary:
	if ctx.has("fx_scene"):
		return ctx["fx_scene"]
	var shadow = load("res://view/native_actor_shadow.gd")
	var movement = load("res://world/movement.gd")
	var session = load("res://world/game_session.gd").new_game(install, START_CELL, "", "", 0)
	if session.error != "":
		return {"error": session.error}
	var interior = load("res://world/interior.gd").new(_world(), _statics(),
		S.Triggers.new(_p("world/triggers.pak")), session._native_items, session._native_creatures)
	session.sim.interior = interior
	var camera = load("res://iso_camera.gd").new()
	var view = load("res://view/sector_view.gd").new()
	view.setup(camera, _tex_pak(), S.Tiles.new(_p("pak/tiles.pak")), _world(), interior._statics, null,
		session.native_items(), {"objects": false, "interior": interior})
	view.set_settle_mode(true)
	root.add_child(camera)
	camera.set_zoom_index(1)
	root.add_child(view)
	var hero = session.registry.get_actor(session.player_id)
	var raw: Vector2i = hero.native_movement.world_position
	camera.follow_world(raw)
	for _frame in 600:
		view.stream(0.0)
		await process_frame
		if view.is_settled() and not view.native_corpse_fx_target().has("error"):
			break
	if not view.is_settled() or view.native_corpse_fx_target().has("error"):
		return {"error": "effect scene did not settle"}
	var height: float = shadow.support_height_native(raw, interior.cell_data(movement.native_cell(raw), 0), 0, 0)
	var native: Vector2 = shadow.lattice_to_native(Vector2(raw))
	var projection = shadow.model_to_port()
	ctx["fx_scene"] = {"session": session, "view": view, "hero": hero, "raw": raw,
		"center": Vector3(native.x, native.y, height), "models": _fresh_models(),
		"to_port": func(point: Vector3) -> Vector3: return projection * point,
		"height_at": func(at: Vector2i, support: int) -> float:
			return shadow.support_height_native(at, interior.cell_data(movement.native_cell(at), support), 0, 0)}
	return ctx["fx_scene"]

## Steps one effect FX_FRAMES times through its real painter sync and the
## floor's live-command rebuild; returns ms per frame.
func _fx_frame(_s, fx: String):
	var scene: Dictionary = await _fx_scene()
	if scene.has("error"):
		return scene["error"]
	var view = scene["view"]
	var floor = view._floor_view
	var state := _fx_start(fx, scene)
	var t := Time.get_ticks_usec()
	for frame in FX_FRAMES:
		var problem := _fx_step(fx, scene, state, frame / 60.0)
		if problem != "":
			return problem
		if frame == 0 and fx != "baseline" and floor._native_corpse_fx.is_empty():
			return "%s was not admitted to the floor" % fx
		floor._refresh_actor_commands(floor._displayed.rect)
		if floor.native_corpse_fx_error != "":
			return floor.native_corpse_fx_error
	var elapsed := (Time.get_ticks_usec() - t) / 1000.0 / FX_FRAMES
	for key in floor._native_corpse_fx.keys():
		view.remove_native_corpse_fx(key)
	scene["hero"].native_runtime.erase(load("res://world/native_positioned_teleport.gd").ACTION)
	return elapsed

func _fx_start(fx: String, scene: Dictionary) -> Dictionary:
	match fx:
		"gunfire":
			return {"painter": load("res://view/native_gunfire_view.gd").new(), "flash": {
				"id": "gunfire:bench", "raw_position": scene["raw"], "position": scene["center"],
				"direction": Vector3(0.8, 0.6, 0.0).normalized(), "weapon": PISTOL,
				"texture_index": 0, "age": 0.05, "alive": true}}
		"hard-hit":
			var hit = load("res://world/native_hard_hit.gd").new()
			hit.apply_event104(scene["center"], Vector3.RIGHT)
			hit.reset()
			return {"painter": load("res://view/native_hard_hit_view.gd").new(), "fx": hit}
		"teleport":
			return {"painter": load("res://view/native_teleport_view.gd").new()}
		"ritual":
			return {"painter": load("res://view/native_ritual_view.gd").new()}
	return {}

func _fx_step(fx: String, scene: Dictionary, state: Dictionary, age: float) -> String:
	var view = scene["view"]
	var pak = _tex_pak()
	match fx:
		"gunfire":
			return state["painter"].sync(view, [state["flash"]], pak, scene["to_port"])
		"hard-hit":
			state["fx"].update(1.0 / 60.0)
			return state["painter"].sync(view, [{"id": 11, "raw": scene["raw"], "fx": state["fx"]}],
				pak, scene["to_port"])
		"teleport":
			var raw: Vector2i = scene["raw"]
			scene["hero"].native_runtime[load("res://world/native_positioned_teleport.gd").ACTION] = {
				"phase": PackedFloat32Array([1.0, TAU, 10.0]), "source": raw,
				"target": raw + Vector2i(256, 0), "spark_age": age}
			return state["painter"].sync(view, scene["session"].registry, pak, scene["height_at"], scene["to_port"])
		"ritual":
			var rows := []
			for selector in [0, 1, 3]:
				rows.append({"raw": scene["raw"], "support": 0, "layer": 0, "ref": 900 + selector,
					"selector": selector, "age": age})
			return state["painter"].sync(view, rows, {}, scene["models"], pak, scene["height_at"], scene["to_port"])
	return ""
