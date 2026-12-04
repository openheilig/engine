extends RefCounted
## Gold 887 draw body, vtable+0x08 (847F7EE through the 00035.c:6401
## renderer): one admitted floor slot, two submissions in authored order --
## the 81083A2 GLOW01 beam strip first (SRC_ALPHA/ONE), then the 84232E8
## GLOW03 particle batch (ONE/ONE, texture alpha ignored). Godot's additive
## canvas path is (SRC_ALPHA, ONE), the native beam factors exactly; the
## shared native_corpse_add shader forces alpha 1 for the native ONE/ONE.
## Both passes use nearest filtering and the existing sorted floor slot.
const NativeProjection := preload("res://view/native_actor_shadow.gd")
const HardHit := preload("res://world/native_hard_hit.gd")
const Additive := preload("res://shaders/native_corpse_add.gdshader")
const GLOW01 := "PARTICLE_GLOW01.TGA"
const GLOW03 := "PARTICLE_GLOW03.TGA"
const DENSITY := 0.699999988079071        # 0x3F333333
const QUAD_HALF := 1.5                    # 0x3FC00000 half-extent
const CORNERS := [Vector2(-1, -1), Vector2(-1, 1), Vector2(1, -1), Vector2(1, 1)]
const QUAD_UV := [Vector2(0, 1), Vector2(0, 0), Vector2(1, 1), Vector2(1, 0)]
const MAX_BEAM := 28 # Rounded world endpoint subtraction can exceed 40 slightly.
const RECORDS := HardHit.RECORDS

var _beam_texture: ImageTexture
var _particle_texture: ImageTexture
var _beam_material := CanvasItemMaterial.new()
var _batch_material := ShaderMaterial.new()
var _billboard := NativeProjection.CAMERA.inverse()
var _live: Dictionary[int, String] = {}
var _next: Dictionary[int, String] = {}
var _view_id := 0
var _beam_points := PackedVector2Array()
var _beam_uv := PackedVector2Array()
var _beam_colors := PackedColorArray()
var _beam_indices := PackedInt32Array()
var _batch_points := PackedVector2Array()
var _batch_colors := PackedColorArray()
var _batch_uv := PackedVector2Array()
var _batch_indices := PackedInt32Array()


## Mirrors the meteor/ritual registration owners: admission stays in
## SectorView/FloorView, the clock and its dt stay with the world state.
func sync(view: SectorView, effects: Array, pak: Sacred.Pak, to_port: Callable) -> String:
	if view == null or view.native_corpse_fx_target().has("error"): return ""
	if view.get_instance_id() != _view_id:
		_live.clear()
		_view_id = view.get_instance_id()
	if _live.is_empty() and effects.is_empty(): return ""
	if _beam_texture == null and not effects.is_empty():
		var reason := _mount(pak)
		if not reason.is_empty(): return reason
	_next.clear()
	for entry: Dictionary in effects:
		var fx: HardHit = entry["fx"]
		if not fx.alive: continue
		var id: int = entry["id"]
		var key: String = _live.get(id, "")
		if key.is_empty(): key = "hard_hit:%d" % id
		var result := view.register_native_corpse_fx({"id": key, "type": 887,
			"raw_position": entry["raw"], "support_ref": 0, "layer": 0,
			"phase_flags20": 0, "age": fx.age, "position": fx.center,
			"state": fx}, draw, to_port)
		if result.has("error"): return str(result["error"])
		_next[id] = key
	for id: int in _live:
		if not _next.has(id): view.remove_native_corpse_fx(_live[id])
	var previous := _live
	_live = _next
	_next = previous
	return ""


func _mount(pak: Sacred.Pak) -> String:
	if pak == null: return "Hard hit FX needs its mounted texture pak"
	var images: Array[Image] = []
	for fixture: Array in [[GLOW01, 16, 14890], [GLOW03, 64, 14892]]:
		var reference: int = Sacred.TextureFormat.find_model_texture(pak, fixture[0])
		var image := Sacred.TextureFormat.decode_texture(pak, reference) if reference == fixture[2] else null
		if image == null or image.get_size() != Vector2i(fixture[1], fixture[1]):
			return "Hard hit FX requires the original %d^2 texture %s" % [fixture[1], fixture[0]]
		images.append(image)
	_beam_texture = ImageTexture.create_from_image(images[0])
	_particle_texture = ImageTexture.create_from_image(images[1])
	_beam_material.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_batch_material.shader = Additive
	_beam_points.resize(MAX_BEAM * 4)
	_beam_uv.resize(MAX_BEAM * 4)
	_beam_colors.resize(MAX_BEAM * 4)
	_beam_indices.resize(MAX_BEAM * 6)
	_batch_points.resize(RECORDS * 4)
	_batch_colors.resize(RECORDS * 4)
	_batch_uv.resize(RECORDS * 4)
	_batch_indices.resize(RECORDS * 6)
	for i in MAX_BEAM:
		for k in 4: _beam_uv[i * 4 + k] = QUAD_UV[k]
		for k in 6: _beam_indices[i * 6 + k] = i * 4 + [0, 1, 2, 2, 1, 3][k]
	for i in RECORDS:
		for k in 4: _batch_uv[i * 4 + k] = QUAD_UV[k]
		for k in 6: _batch_indices[i * 6 + k] = i * 4 + [0, 1, 2, 2, 1, 3][k]
	return ""


func draw(item: RID, packet: Dictionary, project: Callable, additive: RID) -> Dictionary:
	RenderingServer.canvas_item_clear(item)
	RenderingServer.canvas_item_clear(additive)
	RenderingServer.canvas_item_set_default_texture_filter(item, RenderingServer.CANVAS_ITEM_TEXTURE_FILTER_NEAREST)
	RenderingServer.canvas_item_set_default_texture_filter(additive, RenderingServer.CANVAS_ITEM_TEXTURE_FILTER_NEAREST)
	RenderingServer.canvas_item_set_material(item, _beam_material.get_rid())
	RenderingServer.canvas_item_set_material(additive, _batch_material.get_rid())
	var fx: HardHit = packet["state"]
	var age: float = packet["age"]
	# 0x847F7FA: the beam exists only while 3*age < 1, alpha 847F817.
	if 3.0 * age < 1.0 and _draw_beam(item, fx, project, age) == 0:
		return {"error": "Hard hit FX beam exceeds the mounted rail extent"}
	_draw_batch(additive, fx, project)
	return {"ok": true}


## 81083A2 truncates len*density without a float32 product store: 40.0 gives
## 27 quads, while rounded endpoints can give 28. 8656176 scales the step
## by f32(1/n). The last quad never reaches P1.
func _draw_beam(item: RID, fx: HardHit, project: Callable, age: float) -> int:
	var p0: Vector3 = fx.p0
	var delta := Vector3(fx.f32(fx.p1.x - p0.x), fx.f32(fx.p1.y - p0.y), fx.f32(fx.p1.z - p0.z))
	var length := fx.f32(sqrt(delta.x * delta.x + delta.y * delta.y + delta.z * delta.z))
	var count := maxi(1, int(length * DENSITY))
	if count > MAX_BEAM: return 0
	var inverse := fx.f32(1.0 / count)
	var step := Vector3(fx.f32(inverse * delta.x), fx.f32(inverse * delta.y), fx.f32(inverse * delta.z))
	var alpha := int((1.0 - 3.0 * age) * 255.0)
	var tint := Color(0xD0 / 255.0, 0xD0 / 255.0, 1.0, float(alpha) / 255.0)
	for i in MAX_BEAM * 4: _beam_colors[i] = tint
	for j in count:
		var center := Vector3(fx.f32(p0.x + fx.f32(float(j) * step.x)),
			fx.f32(p0.y + fx.f32(float(j) * step.y)), fx.f32(p0.z + fx.f32(float(j) * step.z)))
		for k in 4:
			var corner: Vector2 = CORNERS[k]
			_beam_points[j * 4 + k] = project.call(center
				+ _billboard * Vector3(corner.x * QUAD_HALF, corner.y * QUAD_HALF, 0.0))
	# Degenerate zero-area quads at the first corner close the strip without
	# a per-frame allocation; they add no pixels under the additive blend.
	for i in range(count * 4, MAX_BEAM * 4): _beam_points[i] = _beam_points[0]
	RenderingServer.canvas_item_add_triangle_array(item, _beam_indices, _beam_points,
		_beam_colors, _beam_uv, PackedInt32Array(), PackedFloat32Array(), _beam_texture.get_rid())
	return count


## 84232E8: record order 0..29, no depth sort, skip alpha<=0 or size<=0,
## colour = ramp[int(alpha)], quad half-extent = record size with z=0
## corners in authored world space (no batch modelview is installed).
func _draw_batch(item: RID, fx: HardHit, project: Callable) -> void:
	var used := 0
	var anchor := Vector2.ZERO
	for rec: Dictionary in fx.records:
		var alpha: float = rec["alpha"]
		var size: float = rec["size"]
		if alpha <= 0.0 or size <= 0.0: continue
		var pos: Vector3 = rec["pos"]
		var tint := HardHit.ramp_color(int(alpha))
		if used == 0: anchor = project.call(pos)
		for k in 4:
			var corner: Vector2 = CORNERS[k] * size
			_batch_points[used * 4 + k] = project.call(Vector3(pos.x + corner.x, pos.y + corner.y, pos.z))
			_batch_colors[used * 4 + k] = tint
		used += 1
	if used == 0: return
	# Degenerate zero-area quads at the first live particle close the batch
	# without a per-frame index rebuild; they add no pixels.
	for i in range(used * 4, RECORDS * 4): _batch_points[i] = anchor
	RenderingServer.canvas_item_add_triangle_array(item, _batch_indices, _batch_points,
		_batch_colors, _batch_uv, PackedInt32Array(), PackedFloat32Array(), _particle_texture.get_rid())
