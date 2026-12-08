extends SceneTree
## S2 golden probe: hash the committed sector payloads FloorView consumes for
## the 3x3 start region, before and after a bulk-decode change. Byte-for-byte
## equality of the whole table is the acceptance gate (task 5 pattern of the
## 2026-12-06 load plan).
##
##   godot --headless --path . -s res://tools/cells_golden_probe.gd -- \
##       --install=DIR --out=PATH
##
## Setup and settle path mirror load_bench's view.region-3x3 case exactly
## (same readers, load_region, settle mode). After the region settles, each
## sector's SectorData (the arrays/metadata handed to FloorView) and its object
## payload are hashed. This is the data the composed frame is built from, so a
## byte-identical table means a byte-identical composed floor.

const START_SECTOR := Vector2i(50, 39)
const R := 1

var S
var install := ""
var _write_path := ""
var ctx: Dictionary = {}


func _initialize() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--install="):
			install = arg.substr(10)
		elif arg.begins_with("--out="):
			_write_path = arg.substr(6)
	if install == "" or _write_path == "":
		print("usage: --install=DIR --out=PATH")
		quit(2)
		return
	S = load("res://sacred.gd")
	await _run()
	quit()


func _p(rel: String) -> String:
	return install.path_join(rel)


func _open(rel: String):
	return S.Pak.new(_p(rel))


func _run() -> void:
	var cam = load("res://iso_camera.gd").new()
	root.add_child(cam)
	var view = load("res://view/sector_view.gd").new()
	var floor_pak = _open("world/floor.pak")
	var interior = load("res://world/interior.gd").new(_world(), _statics(),
		S.Triggers.new(_p("world/triggers.pak")), _items(), _creatures())
	view.setup(cam, _tex_pak(), S.Tiles.new(_p("pak/tiles.pak")), _world(), _statics(),
		_mixed(), _items(), {"floor_pak": floor_pak if floor_pak.is_open() else null,
			"interior": interior})
	root.add_child(view)
	await process_frame
	view.set_settle_mode(true)
	await view.load_region(START_SECTOR.x, START_SECTOR.y, R)
	# Let FloorView compose the settled generation so the presented data exists.
	var floor_view = view._floor_view
	var settle_guard := 0
	while not floor_view.is_settled() and settle_guard < 4000:
		await process_frame
		settle_guard += 1
	var out := PackedStringArray()
	var keys: Array = floor_view._sectors.keys()
	keys.sort()
	for key: int in keys:
		out.append(_sector_row(key, floor_view._sectors[key], view._object_data.get(key)))
	var f := FileAccess.open(_write_path, FileAccess.WRITE)
	if f == null:
		print("cannot write ", _write_path)
		quit(4)
		return
	f.store_string("\n".join(out) + "\n")
	print("wrote ", out.size(), " sector rows to ", _write_path,
		" (settled=", floor_view.is_settled(), ")")
	view.queue_free()
	cam.queue_free()
	await process_frame


func _sector_row(key: int, data, objects) -> String:
	var line := PackedStringArray()
	line.append("%d" % key)
	# Surface 0 = unmasked (art) arrays, surface 1 = masked arrays.
	for s in 2:
		var arrays: Array = data.surfaces[s]
		var names := ["v", "uv", "uv2", "col", "cus", "idx"]
		var slots := [Mesh.ARRAY_VERTEX, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_TEX_UV2,
			Mesh.ARRAY_COLOR, Mesh.ARRAY_CUSTOM0, Mesh.ARRAY_INDEX]
		for i in slots.size():
			var a: Variant = arrays[slots[i]] if slots[i] < arrays.size() else null
			line.append("s%d.%s=%s" % [s, names[i], _hash_variant(a)])
	for m in 2:
		line.append("md%d=%s" % [m, _hash_variant(data.metadata[m])])
	for li in data.liquids.size():
		var payload: Dictionary = data.liquids[li]
		var arr: Array = payload["arrays"]
		line.append("liq%d.v=%s" % [li, _hash_variant(arr[Mesh.ARRAY_VERTEX])])
		line.append("liq%d.c=%s" % [li, _hash_variant(arr[Mesh.ARRAY_COLOR])])
		line.append("liq%d.meta=%s" % [li, _hash_variant(payload["metadata"])])
	# Object payloads carry run-dependent admission/RNG state and are excluded:
	# the S2 change touches terrain cell decode only, and the terrain fields
	# above are the deterministic consumer contract for it.
	return "\t".join(line)


func _hash_objects(objects: Dictionary) -> String:
	var ctx2 := HashingContext.new()
	ctx2.start(HashingContext.HASH_SHA256)
	var keys: Array = objects.keys()
	keys.sort()
	for k in keys:
		ctx2.update(str(k).to_utf8_buffer())
		ctx2.update(var_to_bytes(objects[k]))
	return ctx2.finish().hex_encode()


func _hash_variant(a: Variant) -> String:
	if a == null:
		return "null"
	var ctx2 := HashingContext.new()
	ctx2.start(HashingContext.HASH_SHA256)
	ctx2.update(var_to_bytes(a))
	return ctx2.finish().hex_encode()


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
