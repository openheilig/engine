extends RefCounted

const Phase := preload("res://world/native_teleport_phase.gd")
const ShadowProjection := preload("res://view/native_actor_shadow.gd")
const Additive := preload("res://shaders/native_corpse_add.gdshader")
const ENDPOINTS := {"source": 774, "target": 775}
const COLORS := [Color(0x5566ffff), Color(0x6655ffff), Color(0x6666ffff), Color(0x5555ffff)]
const UV := [Vector2(0, 1), Vector2(0, 0), Vector2(1, 1), Vector2(1, 0)]
const QUAD := [0, 1, 2, 2, 1, 3]

var _spark: Texture2D
var _material := ShaderMaterial.new()
var _billboard := ShadowProjection.CAMERA.inverse()
var _points := PackedVector2Array()
var _uv := PackedVector2Array()
var _colors := PackedColorArray()
var _indices := PackedInt32Array()
var _orbit := PackedVector2Array()
var _live: Dictionary[String, bool] = {}
var _seen: Dictionary[String, bool] = {}


func sync(view: SectorView, registry: ActorRegistry, textures: Sacred.Pak,
		height_at: Callable, to_port: Callable) -> String:
	if view == null or view.native_corpse_fx_target().has("error"): return ""
	_seen.clear()
	for id: int in registry.ids():
		var actor := registry.get_actor(id)
		var spell: Variant = actor.native_runtime.get(GameSession.PositionedTeleport.ACTION)
		if spell == null or spell["phase"].is_empty(): continue
		if _spark == null and not _load_spark(textures):
			return "Teleport FX requires its mounted spark texture"
		for endpoint: String in ENDPOINTS:
			var raw: Vector2i = spell[endpoint]
			var height: float = height_at.call(raw, 0)
			if not is_finite(height): continue
			var point := ShadowProjection.lattice_to_native(Vector2(raw))
			var kind: int = ENDPOINTS[endpoint]
			var key := "teleport:%d:%d" % [actor.native_reference, kind]
			var age: float = spell.get("spark_age", 0.0)
			_live[key] = true
			var result := view.register_native_corpse_fx({"id": key, "type": kind,
				"raw_position": raw, "support_ref": 0, "layer": 0, "phase_flags20": 0,
				"position": Vector3(point.x, point.y, height), "age": age, "phase": spell["phase"]},
				_draw, to_port)
			if result.has("error"): return str(result["error"])
			_seen[key] = true
	for key: String in _live:
		if not _seen.has(key): view.remove_native_corpse_fx(key)
	var previous := _live
	_live = _seen
	_seen = previous
	return ""


func clear(view: SectorView) -> void:
	for key: String in _live:
		view.remove_native_corpse_fx(key)
	_live.clear()
	_seen.clear()


func _load_spark(pak: Sacred.Pak) -> bool:
	if pak == null: return false
	var entry := Sacred.TextureFormat.find_model_texture(pak, Phase.SPARK)
	var image := Sacred.TextureFormat.decode_texture(pak, entry, false) if entry >= 0 else null
	if image == null: return false
	_spark = ImageTexture.create_from_image(image)
	_material.shader = Additive
	_points.resize(Phase.PARTICLES * 4)
	# shortcut: stable visual-only orbits until native particle RNG and detached sparks are known.
	var rng := RandomNumberGenerator.new()
	rng.seed = 84366
	for i in Phase.PARTICLES:
		var angle := rng.randf_range(0.0, TAU)
		var speed := rng.randf_range(0.5, 3.0)
		_orbit.append(Vector2(angle, -speed if (rng.randi() & 1) != 0 else speed))
		for uv: Vector2 in UV:
			_uv.append(uv)
			_colors.append(COLORS[i & 3])
		for index: int in QUAD:
			_indices.append(i * 4 + index)
	return true


func _draw(item: RID, packet: Dictionary, project: Callable) -> Dictionary:
	RenderingServer.canvas_item_clear(item)
	var phase: PackedFloat32Array = packet["phase"]
	if phase[1] <= 0.0: return {"ok": true}
	var origin: Vector3 = packet["position"]
	var age: float = packet["age"]
	var right := _billboard.x * 7.0
	var up := _billboard.y * 7.0
	for i in Phase.PARTICLES:
		var orbit := _orbit[i]
		var angle := fposmod(age * orbit.y, phase[1])
		var center := origin + Vector3(30.0 * cos(angle), 30.0 * sin(angle),
			50.0 + sin(orbit.x + age) * phase[2])
		var vertex := i * 4
		_points[vertex] = project.call(center - right - up)
		_points[vertex + 1] = project.call(center - right + up)
		_points[vertex + 2] = project.call(center + right - up)
		_points[vertex + 3] = project.call(center + right + up)
	RenderingServer.canvas_item_set_material(item, _material.get_rid())
	RenderingServer.canvas_item_set_default_texture_filter(item, RenderingServer.CANVAS_ITEM_TEXTURE_FILTER_LINEAR)
	RenderingServer.canvas_item_add_triangle_array(item, _indices, _points, _colors, _uv,
		PackedInt32Array(), PackedFloat32Array(), _spark.get_rid())
	return {"ok": true}
