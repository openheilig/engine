extends "res://checks/check.gd"
## FloorView's native keyed sorts must reproduce the original comparator order
## exactly (painter's order is the picture). Random data with heavy ties and
## edge values; the reference is the stable merge sort with each comparator.

func _init() -> void:
	super()
	call_deferred("exercise")

func _same(a: Array, b: Array) -> bool:
	if a.size() != b.size():
		return false
	for i in a.size():
		if a[i] is Dictionary:
			if not is_same(a[i], b[i]):
				return false
		elif a[i] != b[i]:
			return false
	return true

func exercise() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1177
	var fv := FloorView.new()
	var g := FloorView.Generation.new()
	fv._build = g
	fv._deadline = 0

	# Terrain quads within one sector: (x + y, x, stack, reference).
	var data := FloorView.SectorData.new()
	for surface in 2:
		var meta := PackedInt32Array()
		for quad in 900:
			meta.append_array([rng.randi_range(3200, 3207), rng.randi_range(2500, 2507), rng.randi_range(0, 3)])
		data.metadata.append(meta)
	data.metadata[0].append_array([0, 0, 0, 8191, 8191, 32767])
	var refs: Array = []
	for surface in 2:
		for quad in data.metadata[surface].size() / 3:
			refs.append((quad << 1) | surface)
	var reference := refs.duplicate()
	await fv._sort(g, reference, data.precedes)
	var keyed := refs.duplicate()
	keyed.sort()
	var keys := PackedInt64Array()
	for ref: int in keyed:
		keys.append(FloorView._quad_key(data.metadata[ref & 1], ref >> 1))
	expect(not keys.has(-1), "edge quads stay inside the key range")
	await fv._sort_by_keys(g, keyed, keys)
	expect(_same(reference, keyed), "terrain quad order matches SectorData.precedes")

	# Ground cells across sectors, duplicates included.
	var sectors: Array[FloorView.SectorData] = []
	var cells: Array = []
	for s in 3:
		var sd := FloorView.SectorData.new()
		for c in 400:
			sd.cells.append_array([rng.randi_range(3190, 3200), rng.randi_range(2490, 2500)])
			cells.append(Vector2i(s, c))
		sectors.append(sd)
	var cell_reference := cells.duplicate()
	await fv._sort(g, cell_reference, FloorView._cell_precedes.bind(sectors))
	var cell_keys := PackedInt64Array()
	for entry: Vector2i in cells:
		cell_keys.append(FloorView._cell_key(sectors, entry))
	var cell_sorted := cells.duplicate()
	await fv._sort_by_keys(g, cell_sorted, cell_keys)
	expect(_same(cell_reference, cell_sorted), "ground cell order matches the cell comparator")

	# Liquids: Vector4i(pass, x + y, x, quad) with equal tuples across payloads.
	var liquids: Array = []
	for i in 1500:
		var x := rng.randi_range(3200, 3203)
		liquids.append({"order": Vector4i(rng.randi_range(0, 1), x + rng.randi_range(2500, 2503), x, rng.randi_range(0, 5))})
	liquids.append({"order": Vector4i(1, 16383, 8191, 16383)})
	var liquid_reference := liquids.duplicate()
	await fv._sort(g, liquid_reference, FloorView._liquid_precedes)
	var liquid_keys := PackedInt64Array()
	for entry: Dictionary in liquids:
		liquid_keys.append(FloorView._liquid_key(entry))
	expect(not liquid_keys.has(-1), "edge liquids stay inside the key range")
	var liquid_sorted := liquids.duplicate()
	await fv._sort_by_keys(g, liquid_sorted, liquid_keys)
	expect(_same(liquid_reference, liquid_sorted), "liquid order matches the liquid comparator")

	# Static objects and shadows: (draw pass, cell order, chain order).
	var objects: Array = []
	for i in 2500:
		var cx := rng.randi_range(3200, 3204)
		var cy := rng.randi_range(2500, 2504)
		objects.append({"order": Vector3i(rng.randi_range(0, 4), (cx + cy) * 6400 + cx, rng.randi_range(0, 9))})
	objects.append({"order": Vector3i(7, (1 << 27) - 1, 4095)})
	var object_reference := objects.duplicate()
	await fv._sort(g, object_reference, FloorView._precedes)
	var object_keys := PackedInt64Array()
	for entry: Dictionary in objects:
		object_keys.append(FloorView._object_key(entry))
	expect(not object_keys.has(-1), "edge objects stay inside the key range")
	var object_sorted := objects.duplicate()
	await fv._sort_by_keys(g, object_sorted, object_keys)
	expect(_same(object_reference, object_sorted), "static object order matches _precedes")

	expect(FloorView._object_key({"order": Vector3i(0, 0, 4096)}) == -1 \
		and FloorView._liquid_key({"order": Vector4i(0, 0, 0, 16384)}) == -1 \
		and FloorView._object_key({"order": Vector3i(1, 1, 1), "phase": 1}) == -1,
		"out-of-range or dynamic entries fall back to the comparator sort")
	fv.free()
	finish()
