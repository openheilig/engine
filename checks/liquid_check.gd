extends "res://checks/check.gd"
## liquid_check.gd -- the ONE runnable check for the animated liquid pass
## (row 1008).
##
##   godot --headless --path . --script res://checks/liquid_check.gd
##
## WHAT THIS PROTECTS. Liquid is drawn from a 14-entry material table read out
## of the retail binary's own unrolled initialiser, and a table read that way
## has two ways to be wrong that no crash would reveal: a name could be
## mistyped, or the whole sequence could be off by a slot. Neither shows up as
## an error -- the sea just animates with the wrong skin, or silently stops
## being drawn at all, which is the state this fix was written to end.
##
## So the assertions are about the properties that make the pass sound:
##
##   1. EVERY name in the table resolves to real frames in texture.pak. A
##      mistyped stem or a slot that drifted off the end is caught here.
##   2. The sets are ANIMATIONS, not stills -- more than one frame each.
##   3. The high nibble9/10 remains a rendering selector, independent of the
##      low-class movement predicate (bridge_check covers actual traversal).
##   4. Building a sector retains one water quad per selected cell, reflection
##      first, in the shared canvas payload and never a spatial mesh surface.
##   5. Actual corner geometry, UVs, light and depth alpha reach that payload
##      unchanged. Global terrain/water/sprite FIFO is a rendered-consumer gate.
const LiquidScript := preload("res://view/liquid.gd")

## A sector measured to be 4096/4096 liquid. If the marker ever changes meaning
## this is the first thing that stops being true.
const SEA := Vector2i(47, 67)


func _init() -> void:
	super()
	allow_frames(120000)
	_run.call_deferred()


func _run() -> void:
	var install := Sacred.find_install()
	var tex := Sacred.Pak.new(install.path_join("pak/texture.pak"))
	expect(tex.is_open(), "texture.pak did not open -- is the install present?")
	var world := Sacred.World.new(install.path_join("world"))
	expect(world.is_open(), "world did not open")
	if not tex.is_open() or not world.is_open():
		finish(1)
		return

	# (1) and (2): the table against the shipped images.
	var liquid := LiquidScript.new(tex)
	# Cancel after decoding part of a set. The next ordinary request below
	# must still return its complete animation, not a cached failure/fragment.
	var checkpoints := [0]
	var cancel_partial := func() -> bool:
		checkpoints[0] += 1
		return checkpoints[0] < 4
	expect(await liquid.material_for(0, cancel_partial) == null,
		"cancelled liquid request published a partial animation")
	expect(LiquidScript.MATERIALS.size() == 14,
		"the liquid table has %d entries, expected 14" % LiquidScript.MATERIALS.size())
	var frames := PackedStringArray()
	for id in LiquidScript.MATERIALS.size():
		var mat: ShaderMaterial = await liquid.material_for(id)
		if not expect(mat != null, "liquid %d (%s) built no material -- the name does not resolve in texture.pak"
				% [id, LiquidScript.MATERIALS[id]]):
			continue
		var n: float = mat.get_shader_parameter(&"frame_count")
		if id == 0:
			expect(int(n) == 50, "request after cancellation must recover all 50 B_WATER frames")
		expect(n > 1.0, "liquid %d (%s) has %d frame(s); an animation needs more than one"
			% [id, LiquidScript.MATERIALS[id], int(n)])
		# THE ORDER PIN (row 1011). The pak carries exactly two 20-frame sets,
		# and the binary's initialiser hardcodes 0x14 at records 6 and 7 -- so
		# the shipped frame counts land on those indices only under the true
		# record order. Row 1008's table was one slot off (it missed the second
		# adjacent B_WATER block) and every OTHER assertion here passed anyway;
		# this is the one that would have caught it.
		expect((int(n) == 20) == (id == 6 or id == 7),
			"liquid %d (%s) has %d frames; only records 6 (C_LAVA) and 7 (A_SCHWEFEL) are 20-frame sets, so the table order is off" % [
				id, LiquidScript.MATERIALS[id], int(n)])
		frames.append("%s=%d" % [LiquidScript.MATERIALS[id], int(n)])

	# (3) the marker, counted straight off the file rather than through the
	# renderer, so a builder that silently drops cells cannot also define what
	# the right answer is.
	var cells := world.entries(SEA.x, SEA.y)
	expect(not cells.is_empty(), "sector %s is absent" % SEA)
	var want := 0
	for i in Sacred.SECT * Sacred.SECT:
		var nib := cells[i * Sacred.CELL + 0x1f] >> 4
		if nib == 9 or nib == 10:
			want += 1
	expect(want == Sacred.SECT * Sacred.SECT,
		"sector %s is %d/%d liquid, expected all of it -- pick a new sample sector"
			% [SEA, want, Sacred.SECT * Sacred.SECT])

	# The renderer and the sim must read the SAME cells. Two independent
	# readings of one nibble is how a field drifts out of agreement with itself,
	# which is why Walkable.is_liquid is public in the first place.
	var walk := Walkable.new(world)
	var disagree := 0
	for i in Sacred.SECT * Sacred.SECT:
		var nib := cells[i * Sacred.CELL + 0x1f] >> 4
		var cx := SEA.x * Sacred.SECT + i % Sacred.SECT
		var cy := SEA.y * Sacred.SECT + i / Sacred.SECT
		if (nib == 9 or nib == 10) != walk.is_liquid(cx, cy):
			disagree += 1
	expect(disagree == 0,
		"the renderer's liquid test disagrees with Walkable.is_liquid on %d cell(s)" % disagree)

	# (4) the geometry.
	var view := SectorView.new()
	view._world = world
	view._tex_pak = tex
	view._tiles = Sacred.Tiles.new(install.path_join("pak/tiles.pak"))
	view._liquid = liquid
	root.add_child(view)
	await view.load_region(SEA.x, SEA.y, 0)
	var mi: MeshInstance3D = view._loaded.get(SEA.y * 100 + SEA.x)
	if not expect(mi != null, "sector %s built no mesh at all" % SEA):
		finish(1)
		return
	var got: int = mi.get_meta("liquid_quads", 0)
	expect(got == want, "sector %s has %d liquid cells but emitted %d liquid quad(s)"
		% [SEA, want, got])
	_check_payload(view, SEA, cells, liquid, want)
	# The actual opening bridge includes liquid-marked deck beneath static art.
	# Verify that the normal streamed producer uses the same canvas contract.
	var bridge_sector := Vector2i(50, 39)
	var bridge_cells := world.entries(bridge_sector.x, bridge_sector.y)
	var bridge_water := 0
	for i in Sacred.SECT * Sacred.SECT:
		if (bridge_cells[i * Sacred.CELL + 31] >> 4) in [9, 10]:
			bridge_water += 1
	await view.load_region(bridge_sector.x, bridge_sector.y, 0)
	_check_payload(view, bridge_sector, bridge_cells, liquid, bridge_water)

	# (4c) THE PER-SECTOR MATERIAL ID (row 1010): keyx record bytes 736/737,
	# the embedded environment block's +0xF7/+0xF8. Every record must index
	# the 14-entry table -- one out-of-range byte means the offset drifted,
	# and the fallback would silently paint that sector B_WATER.
	var kf := FileAccess.open(install.path_join("world/sectors.keyx"), FileAccess.READ)
	expect(kf != null, "sectors.keyx did not open")
	if kf != null:
		kf.seek(4)
		var nrec := kf.get_32()
		kf.seek(256)
		var keys := kf.get_buffer(nrec * 768)
		var out_of_range := 0
		for i in nrec:
			if keys[i * 768 + 736] >= 14 or keys[i * 768 + 737] >= 14:
				out_of_range += 1
		expect(out_of_range == 0,
			"%d of %d keyx records carry a liquid id outside 0..13 -- the environment-block offset moved" % [
				out_of_range, nrec])
	# The open sea reads B_WATER through the public path -- id 0, the value
	# measured on this exact sector when the offset was found.
	expect(world.liquid_id(SEA.x, SEA.y, 9) == 0,
		"sea sector %s reads liquid id %d for nibble 9, expected 0 (B_WATER)" % [
			SEA, world.liquid_id(SEA.x, SEA.y, 9)])


	print("liquid_check\tOK\tmaterials=%d\tsea=%s\tquads=%d" % [
		LiquidScript.MATERIALS.size(), SEA, got])
	print("liquid_check\tframes\t%s" % " ".join(frames))
	view.free()
	finish(0)

func _check_payload(view: SectorView, sector: Vector2i, cells: PackedByteArray,
		liquid: RefCounted, want: int) -> void:
	var key := sector.y * 100 + sector.x
	var mi: MeshInstance3D = view._loaded.get(key)
	if not expect(mi != null, "actual liquid sector must be retained: %s" % sector):
		return
	var payloads: Array[Dictionary] = view._floor_view._sectors[key].liquids
	var water_quads := 0
	var reflection_quads := 0
	var seen_water := false
	for payload: Dictionary in payloads:
		var reflection: bool = payload["reflection"]
		expect(not reflection or not seen_water, "reflection payloads must precede water payloads")
		seen_water = seen_water or not reflection
		var arrays: Array = payload["arrays"]
		var metadata: PackedInt32Array = payload["metadata"]
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var count := indices.size() / 6
		expect(metadata.size() == count * 3 and vertices.size() == count * 4
			and uvs.size() == vertices.size() and colors.size() == vertices.size(),
			"liquid arrays and absolute cell metadata must have matching quad cardinality")
		for quad in count:
			var x := metadata[quad * 3]
			var y := metadata[quad * 3 + 1]
			var offset := ((y - sector.y * Sacred.SECT) * Sacred.SECT + x - sector.x * Sacred.SECT) * Sacred.CELL
			var nib := cells[offset + 31] >> 4
			expect(nib in [9, 10] and metadata[quad * 3 + 2] == 0,
				"only actual liquid cells contribute one unstacked quad")
			var id: int = liquid.material_id(view._world, sector.x, sector.y, nib)
			expect(not reflection or LiquidScript.REFLECTIVE[id], "only reflective records emit reflection")
			var px := float(x - y) * SectorView.HW
			var py := -float(x + y + 1) * SectorView.HH
			var z := float(x + y) * SectorView.DEPTH_STEP
			var expected := PackedVector3Array([Vector3(px, py + SectorView.HH, z),
				Vector3(px + SectorView.HW, py, z), Vector3(px, py - SectorView.HH, z),
				Vector3(px - SectorView.HW, py, z)])
			var period := 2 if reflection else 4
			var step := 1.0 / period
			var origin := Vector2(x & (period - 1), y & (period - 1)) * step
			var uv := [origin, origin + Vector2(step, 0), origin + Vector2(step, step),
				origin + Vector2(0, step)]
			for corner in 4:
				var index := quad * 4 + corner
				var source_corner: int = [1, 2, 3, 0][corner]
				var depth := cells.decode_s8(offset + 16 + source_corner)
				var multiplier: int = -8 if reflection else LiquidScript.ALPHA_MULT[id]
				var light := 1.0 if reflection else float(cells[offset + 20 + source_corner]) / 255.0
				var alpha := float(clampi(multiplier * depth, 0, 255)) / 255.0
				expect(vertices[index] == expected[corner], "liquid quad stays flat at the native water table")
				if uvs[index] != uv[corner]:
					expect(false, "liquid sector %s cell %s must use its authored %dx%d UV tile" % [
						sector, Vector2i(x, y), period, period])
					return
				expect(colors[index].is_equal_approx(Color(light, light, light, alpha)),
					"water stores its corner light; reflections use only signed depth and the live solar factor")
		if reflection:
			reflection_quads += count
		else:
			water_quads += count
	expect(water_quads == want, "shared compositor payload must include every actual liquid cell")
	var wanted_reflections := 0
	for i in Sacred.SECT * Sacred.SECT:
		var nib := cells[i * Sacred.CELL + 31] >> 4
		if nib in [9, 10]:
			var id: int = liquid.material_id(view._world, sector.x, sector.y, nib)
			if LiquidScript.REFLECTIVE[id]:
				wanted_reflections += 1
	expect(reflection_quads == wanted_reflections,
		"only and every actual reflective liquid cell must reach the consumer")
