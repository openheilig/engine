extends RefCounted
## Gold 8457AC0 draws the falling GRN at scale 4 and a half-size 50 ground
## crater after impact. Both use the same kind823 floor insertion.
const Drop := preload("res://world/native_meteor_drop.gd")
const NativeProjection := preload("res://view/native_actor_shadow.gd")
const CORNERS := [Vector2(-1, -1), Vector2(-1, 1), Vector2(1, -1), Vector2(1, 1)]
const Smoke := Drop.Smoke
var _billboard := NativeProjection.CAMERA.inverse()
var _texture: Array[Texture2D] = []
var _vertices := PackedVector3Array()
var _mesh_uv := PackedVector2Array()
var _mesh_indices := PackedInt32Array()
var _projected := PackedVector2Array()
var _visible := PackedInt32Array()
var _quad := PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])
var _ground_uv := PackedVector2Array([Vector2(1, 0), Vector2(1, 1), Vector2(0, 0), Vector2(0, 1)])
var _quad_indices := PackedInt32Array([0, 1, 2, 2, 1, 3])
var _tint := PackedColorArray([Color.WHITE])
var _smoke_points := PackedVector2Array()
var _smoke_uv := PackedVector2Array()
var _smoke_colors := PackedColorArray()
var _smoke_indices := PackedInt32Array()
var _palette: Array[PackedColorArray]
var _additive := CanvasItemMaterial.new()
var _live: Dictionary[int, String] = {}
var _next: Dictionary[int, String] = {}
var _view_id := 0


func sync(view: SectorView, drops: Array, models: Sacred.Models, pak: Sacred.Pak,
		height_at: Callable, to_port: Callable) -> String:
	if view == null or view.native_corpse_fx_target().has("error"): return ""
	if view.get_instance_id() != _view_id:
		_live.clear()
		_view_id = view.get_instance_id()
	if _live.is_empty() and drops.is_empty(): return ""
	if _texture.is_empty() and not drops.is_empty():
		var reason := _mount(models, pak)
		if not reason.is_empty(): return reason
	_next.clear()
	for drop: Dictionary in drops:
		if drop["phase"] == 0: continue
		var raw: Vector2i = drop["point"]
		var height: float = height_at.call(raw, 0)
		if not is_finite(height): continue
		var native := NativeProjection.lattice_to_native(Vector2(raw))
		var id: int = drop["id"]
		var key: String = _live.get(id, "")
		if key.is_empty(): key = "meteor:%d" % id
		var result := view.register_native_corpse_fx({"id": key, "type": 823, "raw_position": raw,
			"support_ref": 0, "layer": 0, "phase_flags20": 0, "age": drop["age"],
			"position": Vector3(native.x, native.y, height), "state": drop, "light": false}, draw, to_port)
		if result.has("error"): return str(result["error"])
		_next[id] = key
		if drop["phase"] <= 2:
			var light: String = _live.get(-id, "")
			if light.is_empty(): light = key + ":light"
			result = view.register_native_corpse_fx({"id": light, "type": 823, "raw_position": raw,
				"support_ref": 0, "layer": 0, "phase_flags20": 0, "age": drop["age"],
				"position": Vector3(native.x, native.y, height), "state": drop, "light": true}, draw, to_port)
			if result.has("error"): return str(result["error"])
			_next[-id] = light
	for id: int in _live:
		if not _next.has(id): view.remove_native_corpse_fx(_live[id])
	var previous := _live
	_live = _next
	_next = previous
	return ""



func clear(view: SectorView) -> void:
	if view == null:
		return
	for id: int in _live:
		view.remove_native_corpse_fx(_live[id])
	_live.clear()
	if _next != null:
		_next.clear()

func _mount(models: Sacred.Models, pak: Sacred.Pak) -> String:
	if models == null or pak == null: return "Meteor FX needs its mounted GRN and textures"
	var index := models.index_of(Drop.ROCK)
	if index < 0: return "Meteor FX lacks " + Drop.ROCK
	var mesh := models.mesh_arrays(index)
	if mesh.is_empty() or mesh["uvs"].is_empty(): return "Meteor FX needs original textured gibs geometry"
	var loaded: Array[Texture2D] = []
	for name: String in Drop.TEXTURES:
		var entry := Sacred.TextureFormat.find_model_texture(pak, name)
		var image := Sacred.TextureFormat.decode_texture(pak, entry) if entry >= 0 else null
		if image == null: return "Meteor FX cannot decode " + name
		# 84256CC uses ONE/ONE for Glow03, so its alpha lane does not attenuate RGB.
		if name == Drop.TEXTURES[4]: image.convert(Image.FORMAT_RGB8)
		loaded.append(ImageTexture.create_from_image(image))
	_texture = loaded
	_vertices = mesh["positions"]
	_mesh_uv = mesh["uvs"]
	_mesh_indices = mesh["indices"]
	_projected.resize(_vertices.size())
	_palette = Smoke.palette()
	_additive.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	return ""


func draw(item: RID, packet: Dictionary, project: Callable) -> Dictionary:
	RenderingServer.canvas_item_clear(item)
	RenderingServer.canvas_item_set_default_texture_filter(item, RenderingServer.CANVAS_ITEM_TEXTURE_FILTER_LINEAR)
	var drop: Dictionary = packet["state"]
	var center: Vector3 = packet["position"]
	if packet["light"]:
		RenderingServer.canvas_item_set_material(item, _additive.get_rid())
		if drop["phase"] == 1:
			var offset: Vector2 = drop["offset"]
			var light := center + Vector3(offset.x, 0.0, offset.y)
			for i in 4:
				var corner: Vector2 = CORNERS[i] * 30.0
				_quad[i] = project.call(light + _billboard * Vector3(corner.x, corner.y, 0.0))
			_tint[0] = Color(0xb0750aff)
			RenderingServer.canvas_item_add_triangle_array(item, _quad_indices, _quad, _tint, _ground_uv,
				PackedInt32Array(), PackedFloat32Array(), _texture[4].get_rid())
		_draw_smoke(item, center, drop["smoke"], project, 0)
		return {"ok": true}
	if drop["phase"] == 1:
		var offset: Vector2 = drop["offset"]
		var angles: Vector2 = drop["angles"]
		var rock := center + Vector3(offset.x, 0.0, offset.y)
		var basis := Basis(Vector3.UP, angles.y) * Basis(Vector3.RIGHT, angles.x)
		for i in _vertices.size():
			_projected[i] = project.call(rock + basis * (_vertices[i] * 4.0))
		_visible.clear()
		for i in range(0, _mesh_indices.size(), 3):
			var a := _mesh_indices[i]
			var b := _mesh_indices[i + 1]
			var c := _mesh_indices[i + 2]
			if (_projected[b] - _projected[a]).cross(_projected[c] - _projected[a]) <= 0.0: continue
			_visible.append(a)
			_visible.append(b)
			_visible.append(c)
		if not _visible.is_empty():
			_tint[0] = Color.WHITE
			RenderingServer.canvas_item_add_triangle_array(item, _visible, _projected, _tint, _mesh_uv,
				PackedInt32Array(), PackedFloat32Array(), _texture[1].get_rid())
	else:
		for i in 4:
			var corner: Vector2 = CORNERS[i] * 50.0
			_quad[i] = project.call(center + Vector3(corner.x, corner.y, 0.0))
		var alpha := Drop.crater_alpha(drop)
		_tint[0] = Color(1.0, 1.0, 1.0, alpha)
		var texture: Texture2D = _texture[3 - int(drop["crater"])]
		RenderingServer.canvas_item_add_triangle_array(item, _quad_indices, _quad, _tint, _ground_uv,
			PackedInt32Array(), PackedFloat32Array(), texture.get_rid())
	_draw_smoke(item, center, drop["smoke"], project, 1)
	return {"ok": true}

func _draw_smoke(item: RID, center: Vector3, rows: PackedFloat32Array, project: Callable, style: int) -> void:
	_smoke_points.clear()
	_smoke_uv.clear()
	_smoke_colors.clear()
	_smoke_indices.clear()
	for i in range(Smoke.HEADER, rows.size(), Smoke.STRIDE):
		if int(rows[i + 10]) != style or rows[i + 9] <= 0.0 or rows[i + 7] <= 0.0: continue
		var tint := _palette[style][int(rows[i + 9])]
		if tint.a == 0.0: continue
		var world := center + Vector3(rows[i], rows[i + 1], rows[i + 2])
		var origin := _smoke_points.size()
		for k in 4:
			var corner: Vector2 = (CORNERS[k] as Vector2).rotated(rows[i + 8]) * rows[i + 7]
			_smoke_points.append(project.call(world + _billboard * Vector3(corner.x, corner.y, 0.0)))
			_smoke_colors.append(tint)
			_smoke_uv.append(_ground_uv[k])
		for index: int in _quad_indices: _smoke_indices.append(origin + index)
	if not _smoke_indices.is_empty():
		RenderingServer.canvas_item_add_triangle_array(item, _smoke_indices, _smoke_points, _smoke_colors, _smoke_uv,
			PackedInt32Array(), PackedFloat32Array(), _texture[0].get_rid())
