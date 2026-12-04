extends RefCounted

const Drop := preload("res://world/native_meteor_drop.gd")
const ShadowProjection := preload("res://view/native_actor_shadow.gd")
const Smoke := Drop.Smoke
const CORNERS := [Vector2(-1, -1), Vector2(-1, 1), Vector2(1, -1), Vector2(1, 1)]

var _billboard := ShadowProjection.CAMERA.inverse()
var _additive := CanvasItemMaterial.new()
var _textures: Array[Texture2D] = []
var _vertices := PackedVector3Array()
var _mesh_uv := PackedVector2Array()
var _triangles := PackedInt32Array()
var _screen_vertices := PackedVector2Array()
var _front_triangles := PackedInt32Array()
var _quad := PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])
var _uv := PackedVector2Array([Vector2(1, 0), Vector2(1, 1), Vector2(0, 0), Vector2(0, 1)])
var _indices := PackedInt32Array([0, 1, 2, 2, 1, 3])
var _tint := PackedColorArray([Color.WHITE])
var _smoke_points := PackedVector2Array()
var _smoke_uv := PackedVector2Array()
var _smoke_colors := PackedColorArray()
var _smoke_indices := PackedInt32Array()
var _smoke_palette: Array[PackedColorArray]
var _live: Dictionary[String, bool] = {}
var _seen: Dictionary[String, bool] = {}


func sync(view: SectorView, drops: Array, models: Sacred.Models, pak: Sacred.Pak,
		height_at: Callable, to_port: Callable) -> String:
	if view == null or (_live.is_empty() and drops.is_empty()) \
			or view.native_corpse_fx_target().has("error"): return ""
	_seen.clear()
	for drop: Dictionary in drops:
		var phase: int = drop["phase"]
		if phase == 0: continue
		var raw: Vector2i = drop["point"]
		var height: float = height_at.call(raw, 0)
		if not is_finite(height): continue
		if _textures.is_empty():
			var problem := _load_assets(models, pak)
			if not problem.is_empty(): return problem
		var point := ShadowProjection.lattice_to_native(Vector2(raw))
		var center := Vector3(point.x, point.y, height)
		var key := "meteor:%d" % drop["id"]
		for lane in (2 if phase <= 2 else 1):
			var id := key + ":light" if lane == 1 else key
			_live[id] = true
			var result := view.register_native_corpse_fx({"id": id, "type": 823, "raw_position": raw,
				"support_ref": 0, "layer": 0, "phase_flags20": 0, "age": drop["age"],
				"position": center, "drop": drop, "additive": lane == 1}, _draw, to_port)
			if result.has("error"): return str(result["error"])
			_seen[id] = true
	for id: String in _live:
		if not _seen.has(id): view.remove_native_corpse_fx(id)
	var previous := _live
	_live = _seen
	_seen = previous
	return ""


func clear(view: SectorView) -> void:
	for id: String in _live:
		view.remove_native_corpse_fx(id)
	_live.clear()
	_seen.clear()


func _load_assets(models: Sacred.Models, pak: Sacred.Pak) -> String:
	if models == null or pak == null: return "Meteor FX requires mounted models and textures"
	var index := models.index_of(Drop.ROCK)
	if index < 0: return "Meteor FX lacks " + Drop.ROCK
	var mesh := models.mesh_arrays(index)
	if mesh.is_empty() or mesh["uvs"].is_empty(): return "Meteor FX requires textured rock geometry"
	var textures: Array[Texture2D] = []
	for name: String in Drop.TEXTURES:
		var entry := Sacred.TextureFormat.find_model_texture(pak, name)
		var image := Sacred.TextureFormat.decode_texture(pak, entry) if entry >= 0 else null
		if image == null: return "Meteor FX cannot decode " + name
		# The glow adds RGB without weighting it by the texture's alpha.
		if name == Drop.TEXTURES[4]: image.convert(Image.FORMAT_RGB8)
		textures.append(ImageTexture.create_from_image(image))
	_textures = textures
	_vertices = mesh["positions"]
	_mesh_uv = mesh["uvs"]
	_triangles = mesh["indices"]
	_screen_vertices.resize(_vertices.size())
	_smoke_palette = Smoke.palette()
	_additive.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	return ""


func _draw(item: RID, packet: Dictionary, project: Callable) -> Dictionary:
	RenderingServer.canvas_item_clear(item)
	RenderingServer.canvas_item_set_default_texture_filter(item, RenderingServer.CANVAS_ITEM_TEXTURE_FILTER_LINEAR)
	var drop: Dictionary = packet["drop"]
	var center: Vector3 = packet["position"]
	var phase: int = drop["phase"]
	if packet["additive"]:
		RenderingServer.canvas_item_set_material(item, _additive.get_rid())
		if phase == 1:
			var offset: Vector2 = drop["offset"]
			var glow := center + Vector3(offset.x, 0.0, offset.y)
			for i in 4:
				var corner: Vector2 = CORNERS[i] * 30.0
				_quad[i] = project.call(glow + _billboard * Vector3(corner.x, corner.y, 0.0))
			_draw_quad(item, _textures[4], Color(0xb0750aff))
		_draw_smoke(item, center, drop["smoke"], project, 0)
	else:
		if phase == 1:
			_draw_rock(item, center, drop["offset"], drop["angles"], project)
		else:
			for i in 4:
				var corner: Vector2 = CORNERS[i] * 50.0
				_quad[i] = project.call(center + Vector3(corner.x, corner.y, 0.0))
			_draw_quad(item, _textures[3 - int(drop["crater"])], Color(1.0, 1.0, 1.0, Drop.crater_alpha(drop)))
		_draw_smoke(item, center, drop["smoke"], project, 1)
	return {"ok": true}


func _draw_quad(item: RID, texture: Texture2D, color: Color) -> void:
	_tint[0] = color
	RenderingServer.canvas_item_add_triangle_array(item, _indices, _quad, _tint, _uv,
		PackedInt32Array(), PackedFloat32Array(), texture.get_rid())


func _draw_rock(item: RID, center: Vector3, offset: Vector2, angles: Vector2, project: Callable) -> void:
	var rock := center + Vector3(offset.x, 0.0, offset.y)
	var basis := Basis(Vector3.UP, angles.y) * Basis(Vector3.RIGHT, angles.x)
	for i in _vertices.size():
		_screen_vertices[i] = project.call(rock + basis * (_vertices[i] * 4.0))
	_front_triangles.clear()
	for i in range(0, _triangles.size(), 3):
		var a := _triangles[i]
		var b := _triangles[i + 1]
		var c := _triangles[i + 2]
		var p := _screen_vertices[a]
		if (_screen_vertices[b] - p).cross(_screen_vertices[c] - p) > 0.0:
			_front_triangles.append(a)
			_front_triangles.append(b)
			_front_triangles.append(c)
	if not _front_triangles.is_empty():
		_tint[0] = Color.WHITE
		RenderingServer.canvas_item_add_triangle_array(item, _front_triangles, _screen_vertices, _tint,
			_mesh_uv, PackedInt32Array(), PackedFloat32Array(), _textures[1].get_rid())


func _draw_smoke(item: RID, center: Vector3, rows: PackedFloat32Array, project: Callable, style: int) -> void:
	_smoke_points.clear()
	_smoke_uv.clear()
	_smoke_colors.clear()
	_smoke_indices.clear()
	var palette := _smoke_palette[style]
	for row in range(Smoke.HEADER, rows.size(), Smoke.STRIDE):
		var size := rows[row + 7]
		var shade := int(rows[row + 9])
		if int(rows[row + 10]) != style or size <= 0.0 or shade <= 0: continue
		var color := palette[shade]
		if color.a == 0.0: continue
		var point := center + Vector3(rows[row], rows[row + 1], rows[row + 2])
		var start := _smoke_points.size()
		for i in 4:
			var corner: Vector2 = (CORNERS[i] as Vector2).rotated(rows[row + 8]) * size
			_smoke_points.append(project.call(point + _billboard * Vector3(corner.x, corner.y, 0.0)))
			_smoke_colors.append(color)
			_smoke_uv.append(_uv[i])
		for index: int in _indices:
			_smoke_indices.append(start + index)
	if not _smoke_indices.is_empty():
		RenderingServer.canvas_item_add_triangle_array(item, _smoke_indices, _smoke_points, _smoke_colors,
			_smoke_uv, PackedInt32Array(), PackedFloat32Array(), _textures[0].get_rid())
