extends RefCounted
## Adapts WLD v4 ground and overlays to the shared floor painter's quad input.

const Source := preload("res://formats/armalion_source.gd")
const TextureFormat := preload("res://formats/texture.gd")
const CORNERS := [1, 2, 3, 0]
const TIPS := [Vector2(0, 12), Vector2(24, 0), Vector2(0, -12), Vector2(-24, 0)]
const STILL := Color(0, 0, 0, 0)


class Surface:
	var vertices := PackedVector3Array()
	var colors := PackedColorArray()
	var uv := PackedVector2Array()
	var textures := PackedVector2Array()
	var masks := PackedFloat32Array()
	var indices := PackedInt32Array()
	var metadata := PackedInt32Array()

	func add(cell: Vector2i, stack: int, heights: Vector4i, light: Vector4i,
			art: Vector2i, mask: Vector2i) -> void:
		var center := Vector2((cell.x - cell.y) * 24, -(cell.x + cell.y + 1) * 12)
		var uv_art := TextureFormat.slot_uv(art.y)
		var uv_mask := TextureFormat.slot_uv(mask.y) if mask.x >= 0 else PackedVector2Array()
		var i := vertices.size()
		for j in 4:
			var tip: Vector2 = center + TIPS[j]
			var corner: int = CORNERS[j]
			var shade := float(light[corner]) / 255.0
			vertices.append(Vector3(tip.x, tip.y + heights[corner], 0))
			colors.append(Color(shade, shade, shade))
			uv.append(uv_art[j])
			textures.append(Vector2(art.x, 0))
			if mask.x >= 0:
				masks.append_array([uv_mask[j].x, uv_mask[j].y, mask.x, 0.0])
		indices.append_array([i, i + 1, i + 2, i, i + 2, i + 3])
		metadata.append_array([cell.x, cell.y, stack])

	func arrays() -> Array:
		if metadata.is_empty(): return []
		var out: Array = []
		out.resize(Mesh.ARRAY_MAX)
		out[Mesh.ARRAY_VERTEX] = vertices
		out[Mesh.ARRAY_COLOR] = colors
		out[Mesh.ARRAY_TEX_UV] = uv
		out[Mesh.ARRAY_TEX_UV2] = textures
		out[Mesh.ARRAY_INDEX] = indices
		if not masks.is_empty(): out[Mesh.ARRAY_CUSTOM0] = masks
		return out

## Native draws halve each rect edge, not the width after subtraction.
## Native flag8 sprites carry the original building's exact storey selector.
class Scenery:
	var positions := PackedVector3Array()
	var uv := PackedVector2Array()
	var layers := PackedVector2Array()
	var animation := PackedColorArray()
	var indices := PackedInt32Array()
	var spans: Array[Dictionary] = []
	var size_groups: Dictionary[Vector2i, int] = {}
	var images: Array[Array] = []
	var layer_arrays: Dictionary[int, Vector2i] = {}
	var sprites: Dictionary[int, Dictionary] = {}
	var projected_materials: Dictionary[int, Vector2i] = {}
	var light_radii: Dictionary[int, int] = {}

	func add(source: Source, cell: Vector2i, head: int, supported: bool) -> String:
		var chain := source.static_chain(head)
		if chain.is_empty(): return "invalid Armalion static chain at %s" % cell
		var building_trigger := source.building_visibility(cell).x if supported else -1
		for chain_index in chain.size():
			var placed := chain[chain_index]
			var flags: int = placed["flags"]
			var projected := (flags & 0x20) != 0
			# 47F1E5 / 49957C still submit ordinary sprites on a building patch.
			if placed["type"] == 0 or (flags not in [0, 8, 0x800] and (not projected or (flags & 0x390) != 0)):
				continue
			var type: int = placed["type"]
			var sequence: Dictionary
			var material := Vector2i(-1, 0)
			var item_flags: int
			if projected:
				if not projected_materials.has(type):
					projected_materials[type] = source.projected_scenery_material(type)
				material = projected_materials[type]
				if material.x < 0: continue
				item_flags = material.y
			else:
				if not sprites.has(type): sprites[type] = source.static_sequence(type)
				sequence = sprites[type]
				if sequence.is_empty(): continue
				item_flags = sequence["item_flags"]
			# Both builds send item flag 0x4 to the list before ordinary scenery.
			# December 49946B sends flag 0x800000 to the list after it, unless 0x4 matched first.
			var draw_pass := 3
			if (item_flags & 4) != 0:
				draw_pass = 2
			elif not projected and source.build == "2001-12-11" and (item_flags & 0x800000) != 0:
				draw_pass = 4
			var conditional := projected or (flags & 8) != 0 or draw_pass != 3
			if conditional and supported and building_trigger < 0: continue
			var pos: Vector2i = placed["position"]
			pos /= 2
			var start := indices.size()
			if projected:
				if not _add_projection(source, Vector2(pos), placed, material.x):
					return "invalid Armalion projection texture %d at %s" % [material.x, cell]
			else:
				var frames: Array[Dictionary] = sequence["frames"]
				for i in frames.size():
					var clock := Color(0, float(i + 1) / 255.0, float(sequence["ticks"]) / 255.0,
						float(frames.size()) / 255.0) if frames.size() > 1 else STILL
					var bad_texture := _add_frame(source, pos, frames[i], clock)
					if bad_texture >= 0: return "invalid Armalion scenery texture %d at %s" % [bad_texture, cell]
			if indices.size() > start:
				var shadow := {}
				var shadow_tile: int = sequence.get("shadow_tile", -1)
				if not projected and (flags & 0x800) == 0 and shadow_tile >= 0 and shadow_tile < 64:
					shadow = _attached_shadow(cell, shadow_tile)
				var span := {"start": start, "end": indices.size(),
					"trigger": building_trigger if conditional else -1, "armalion_state": placed["mask"], "shadow": shadow,
					"static": placed["id"], "mask": placed["mask"],
					"order": Vector3i(draw_pass, (cell.x + cell.y) * 6400 + cell.x, chain_index)}
				if (item_flags & 0x20000) != 0:
					if not light_radii.has(type):
						var item := source.item_definition_by_id(type)
						var bytes: PackedByteArray = item.get("raw", PackedByteArray())
						var offset := 183 if source.build == "2001-12-11" else 363
						light_radii[type] = bytes[offset] if bytes.size() > offset else -1
					var radius := light_radii[type]
					if radius > 0 or (radius == 0 and source.build == "2001-09-20"):
						var native: Vector2i = placed["position"]
						span["armalion_light"] = Vector3i(native.x, native.y, radius)
				spans.append(span)
		return ""

	## Both original painters use the ground patch anchor, not the sprite rect.
	static func _attached_shadow(cell: Vector2i, tile: int) -> Dictionary:
		var x := float((cell.x - cell.y) * 24)
		var y := float(-(cell.x + cell.y + 1) * 12)
		@warning_ignore("integer_division")
		var uv_origin := Vector2(tile % 8, tile / 8) * 0.125
		return {"points": PackedVector3Array([
				Vector3(x + 32.0, y + 128.0, 0), Vector3(x + 224.0, y + 128.0, 0),
				Vector3(x - 88.0, y + 8.0, 0), Vector3(x + 104.0, y + 8.0, 0)]),
			"uv": PackedVector2Array([uv_origin, uv_origin + Vector2(0.125, 0),
				uv_origin + Vector2(0, 0.125), uv_origin + Vector2(0.125, 0.125)])}


	func _add_frame(source: Source, pos: Vector2i, frame: Dictionary, clock: Color) -> int:
		for tile: Dictionary in frame["tiles"]:
			var dst: Rect2i = tile["dst"]
			var a := pos + dst.position / 2
			var b := pos + dst.end / 2
			if a.x >= b.x or a.y >= b.y: continue
			var id: int = tile["tex"]
			if not layer_arrays.has(id):
				var software: Image = frame.get("image")
				if software != null:
					_stage_image(id, software)
				elif not _stage_texture(source, id):
					return id
			_add_quad(a, b, id, tile["src"], clock)
		return -1

	func _add_projection(source: Source, pos: Vector2, placed: Dictionary, texture: int) -> bool:
		var layout: Vector3i = placed["projection"]
		var timing: Vector2i = placed.get("projection_clock", Vector2i.ZERO)
		var clock := STILL
		var angle := 0.0
		var src: Rect2
		if placed.has("projection_clock"):
			if layout.x == 0 or layout.y == 0 or timing.x == 0 or timing.y == 0 or timing.y > layout.x * layout.y:
				return true # malformed authored projection has no safe atlas extent
			src = Rect2(Vector2.ZERO, Vector2.ONE / Vector2(layout.x, layout.y))
			clock = Color(layout.x, layout.y, timing.x, timing.y) / 255.0
			# Native rotates the destination axes in the positive-Y-down plane.
			angle = -float(layout.z) * (TAU / 256.0)
		else:
			if layout.z == 0: return true
			src = Rect2(Vector2(layout.x, layout.y) / 256.0, Vector2(layout.z, layout.z) / 256.0)
		if not layer_arrays.has(texture) and not _stage_texture(source, texture): return false
		_add_quad(pos, pos + src.size * 128.0, texture, src, clock, angle)
		return true

	func _add_quad(a: Vector2, b: Vector2, id: int, src: Rect2, clock: Color, angle := 0.0) -> void:
		var i := positions.size()
		if angle == 0.0:
			positions.append_array([Vector3(a.x, -a.y, 0), Vector3(b.x, -a.y, 0),
				Vector3(b.x, -b.y, 0), Vector3(a.x, -b.y, 0)])
		else:
			var right := Vector2(b.x - a.x, 0).rotated(angle)
			var down := Vector2(0, b.y - a.y).rotated(angle)
			positions.append_array([Vector3(a.x, -a.y, 0), Vector3(a.x + right.x, -a.y - right.y, 0),
				Vector3(a.x + right.x + down.x, -a.y - right.y - down.y, 0), Vector3(a.x + down.x, -a.y - down.y, 0)])
		uv.append_array([src.position, Vector2(src.end.x, src.position.y),
			src.end, Vector2(src.position.x, src.end.y)])
		var layer := Vector2(id, -1)
		layers.append_array([layer, layer, layer, layer])
		animation.append_array([clock, clock, clock, clock])
		indices.append_array([i, i + 1, i + 2, i, i + 2, i + 3])

	func _stage_texture(source: Source, id: int) -> bool:
		if id <= 0 or id >= source.textures.count(): return false
		var image := TextureFormat.decode_texture(source.textures, id, true)
		if image == null: return false
		_stage_image(id, image)
		return true

	func _stage_image(id: int, image: Image) -> void:
		var size := image.get_size()
		if not size_groups.has(size):
			size_groups[size] = images.size()
			var group: Array[Image] = []
			images.append(group)
		var group: int = size_groups[size]
		layer_arrays[id] = Vector2i(group, images[group].size())
		images[group].append(image)

	func finish() -> Dictionary:
		# Small prototype tiles share an array of their own dimensions, never
		# padded to Gold's 256-square page size.
		var textures: Array[Texture2DArray] = []
		for group: Array[Image] in images:
			var texture := Texture2DArray.new()
			if texture.create_from_images(TextureFormat.uniform_layers(group)) != OK:
				return {"error": "could not build an Armalion scenery texture array"}
			textures.append(texture)
		return {"textures": textures, "layer_arrays": layer_arrays, "materials": {},
			"spans": spans, "shadows": [], "pos": positions, "uv": uv,
			"uv2": layers, "animation": animation, "idx": indices}


static func build(source: Source, coordinates: Vector2i) -> Dictionary:
	if not source.has_sector(coordinates):
		return {"error": "Armalion floor has no owned sector at %s" % coordinates}
	var opaque := Surface.new()
	var masked := Surface.new()
	var scenery := Scenery.new()
	var layers: Dictionary[int, int] = {}
	var images: Array[Image] = []
	var origin := coordinates * 64
	for y in 64:
		for x in 64:
			var cell := origin + Vector2i(x, y)
			var patch := source.terrain_tile(cell)
			if patch.is_empty(): return {"error": "invalid Armalion floor at %s" % cell}
			var head: int = patch["static"]
			var supported := (int(patch["flags"]) & 1) != 0
			if head != 0:
				var error := scenery.add(source, cell, head, supported)
				if not error.is_empty(): return {"error": error}
			var art := _layer(source, Vector2i(patch["texture"], patch["slot"]), layers, images)
			if art.x < 0: return {"error": "missing Armalion base atlas at %s" % cell}
			var heights: Vector4i = patch["heights"]
			var light: Vector4i = patch["light"]
			opaque.add(cell, 0, heights, light, art, Vector2i(-1, -1))
			var overlays: PackedInt32Array = patch["overlays"]
			for index in range(0, overlays.size(), 2):
				art = _layer(source, source.terrain_material(overlays[index]), layers, images)
				var mask_id := overlays[index + 1]
				var mask := _layer(source, source.terrain_material(mask_id), layers, images) if mask_id != 0 else Vector2i(-1, -1)
				if art.x < 0 or (mask_id != 0 and mask.x < 0):
					return {"error": "missing Armalion overlay atlas at %s" % cell}
				var surface := masked if mask.x >= 0 else opaque
				surface.add(cell, index / 2 + 1, heights, light, art, mask)
	var texture := Texture2DArray.new()
	if texture.create_from_images(TextureFormat.uniform_layers(images)) != OK:
		return {"error": "could not build the Armalion sector texture array"}
	var objects := scenery.finish()
	if objects.has("error"): return objects
	return {"texture": texture, "opaque": opaque, "masked": masked, "objects": objects}


static func _layer(source: Source, material: Vector2i, layers: Dictionary[int, int],
		images: Array[Image]) -> Vector2i:
	if material.x < 0: return Vector2i(-1, -1)
	if not layers.has(material.x):
		var image := TextureFormat.decode_texture(source.textures, material.x, true)
		if image == null or image.get_size() != Vector2i(256, 256): return Vector2i(-1, -1)
		layers[material.x] = images.size()
		images.append(image)
	return Vector2i(layers[material.x], material.y)
