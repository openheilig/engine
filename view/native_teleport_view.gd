extends RefCounted
## 84366F0/8436F4C steady orbit: radius30, height bias50 and size7.
const Phase := preload("res://world/native_teleport_phase.gd")
const Additive := preload("res://shaders/native_corpse_add.gdshader")
const PALETTE := [Color(0x5566ffff), Color(0x6655ffff), Color(0x6666ffff), Color(0x5555ffff)]

const NativeProjection := preload("res://view/native_actor_shadow.gd")
const Teleport := preload("res://world/native_positioned_teleport.gd")
const ENDPOINTS := {"source": 774, "target": 775}
var _material := ShaderMaterial.new()
var _spark: ImageTexture
var _points := PackedVector2Array()
var _uv := PackedVector2Array()
var _indices := PackedInt32Array()
var _colors := PackedColorArray()
var _seeds := PackedVector2Array()
var _x: Vector3
var _y: Vector3


var _live := {}
var _next := {}


func sync(view: SectorView, registry: ActorRegistry, textures: Sacred.Pak, height_at: Callable, to_port: Callable) -> String:
	if view == null or view.native_corpse_fx_target().has("error"): return ""
	_next.clear()
	for id: int in registry.ids():
		var actor := registry.get_actor(id)
		var spell: Dictionary = actor.native_runtime.get(Teleport.ACTION, {})
		if spell.is_empty() or spell["phase"].is_empty(): continue
		if _spark == null:
			var reason := mount(textures, NativeProjection.CAMERA.inverse())
			if not reason.is_empty(): return reason
		for endpoint: String in ENDPOINTS:
			var raw: Vector2i = spell[endpoint]
			var height: float = height_at.call(raw, 0)
			if not is_finite(height): continue
			var origin := NativeProjection.lattice_to_native(Vector2(raw))
			var kind: int = ENDPOINTS[endpoint]
			var key := "teleport:%d:%d" % [actor.native_reference, kind]
			var age: float = spell.get("spark_age", 0.0)
			var result := view.register_native_corpse_fx({"id": key, "type": kind, "raw_position": raw,
				"support_ref": 0, "layer": 0, "phase_flags20": 0, "age": age,
				"position": Vector3(origin.x, origin.y, height), "state": {"phase": spell["phase"], "age": age}},
				draw, to_port)
			if result.has("error"): return str(result["error"])
			_next[key] = true
	for key: String in _live:
		if not _next.has(key): view.remove_native_corpse_fx(key)
	var previous := _live
	_live = _next
	_next = previous
	return ""



func clear(view: SectorView) -> void:
	if view == null:
		return
	for key: String in _live:
		view.remove_native_corpse_fx(key)
	_live.clear()
	if typeof(_next) != TYPE_NIL:
		_next.clear()

func mount(pak: Sacred.Pak, billboard: Basis) -> String:
	var entry := Sacred.TextureFormat.find_model_texture(pak, Phase.SPARK)
	var image := Sacred.TextureFormat.decode_texture(pak, entry, false) if entry >= 0 else null
	if image == null or not billboard.is_finite(): return "Teleport FX needs its mounted RGB spark and camera basis"
	_spark = ImageTexture.create_from_image(image)
	_material.shader = Additive
	_x = billboard.x * 7.0
	_y = billboard.y * 7.0
	_points.resize(Phase.PARTICLES * 4)
	_uv.resize(_points.size())
	_colors.resize(_points.size())
	_indices.resize(Phase.PARTICLES * 6)
	_seeds.resize(Phase.PARTICLES)
	# shortcut: fixed presentation-only seed for the steady orbit, until the
	# captured native particle RNG and rare detached sparks can be replayed.
	var rng := RandomNumberGenerator.new()
	rng.seed = 84366
	for i in Phase.PARTICLES:
		var v := i * 4
		var t := i * 6
		var color: Color = PALETTE[i & 3]
		_seeds[i] = Vector2(rng.randf_range(0.0, TAU), rng.randf_range(0.5, 3.0) * (-1 if rng.randi() & 1 else 1))
		_uv[v] = Vector2(0, 1)
		_uv[v + 1] = Vector2(0, 0)
		_uv[v + 2] = Vector2(1, 1)
		_uv[v + 3] = Vector2(1, 0)
		for j in 4: _colors[v + j] = color
		_indices[t] = v
		_indices[t + 1] = v + 1
		_indices[t + 2] = v + 2
		_indices[t + 3] = v + 2
		_indices[t + 4] = v + 1
		_indices[t + 5] = v + 3
	return ""


func draw(item: RID, packet: Dictionary, project: Callable) -> Dictionary:
	if _spark == null or not item.is_valid() or not project.is_valid():
		return {"error": "Teleport FX needs its mounted spark and actual floor command"}
	RenderingServer.canvas_item_clear(item)
	var state: Dictionary = packet["state"]
	var phase: PackedFloat32Array = state["phase"]
	if phase[1] <= 0.0: return {"ok": true}
	var center: Vector3 = packet["position"]
	var age: float = state["age"]
	# Floor projection is affine under orthographic camera (Sacred default).
	# Project center + axes once, then place every particle by linear math.
	var p0: Vector2 = project.call(center)
	var ax: Vector2 = project.call(center + Vector3(1.0, 0.0, 0.0)) - p0
	var ay: Vector2 = project.call(center + Vector3(0.0, 1.0, 0.0)) - p0
	var az: Vector2 = project.call(center + Vector3(0.0, 0.0, 1.0)) - p0
	var cdx := ax * _x.x + ay * _x.y + az * _x.z
	var cdy := ax * _y.x + ay * _y.y + az * _y.z
	var probe := center + Vector3(30.0, 0.0, 50.0)
	var affine := (p0 + ax * (probe.x - center.x) + ay * (probe.y - center.y) + az * (probe.z - center.z)).distance_squared_to(project.call(probe)) < 1.0
	if affine:
		for i in Phase.PARTICLES:
			var seed := _seeds[i]
			var angle := fposmod(age * seed.y, phase[1])
			var dx := 30.0 * cos(angle)
			var dy := 30.0 * sin(angle)
			var dz := 50.0 + sin(seed.x + age) * phase[2]
			var v := i * 4
			var pp := p0 + ax * dx + ay * dy + az * dz
			_points[v] = pp - cdx - cdy
			_points[v + 1] = pp - cdx + cdy
			_points[v + 2] = pp + cdx - cdy
			_points[v + 3] = pp + cdx + cdy
	else:
		for i in Phase.PARTICLES:
			var seed := _seeds[i]
			var angle := fposmod(age * seed.y, phase[1])
			var point := center + Vector3(30.0 * cos(angle), 30.0 * sin(angle), 50.0 + sin(seed.x + age) * phase[2])
			var v := i * 4
			_points[v] = project.call(point - _x - _y)
			_points[v + 1] = project.call(point - _x + _y)
			_points[v + 2] = project.call(point + _x - _y)
			_points[v + 3] = project.call(point + _x + _y)
	RenderingServer.canvas_item_set_material(item, _material.get_rid())
	RenderingServer.canvas_item_set_default_texture_filter(item, RenderingServer.CANVAS_ITEM_TEXTURE_FILTER_LINEAR)
	RenderingServer.canvas_item_add_triangle_array(item, _indices, _points, _colors, _uv,
		PackedInt32Array(), PackedFloat32Array(), _spark.get_rid())
	return {"ok": true}
