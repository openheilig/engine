class_name FloorView
extends Node3D
## Encoded-space painter: floor passes, globally ordered sprites, actor shadows
## and cropped model render targets. SectorView owns native admission/order;
## this node owns the shared composition sequence, including reflection/water.

const CANVAS_SHADER: Shader = preload("res://shaders/floor_canvas.gdshader")
const DISPLAY_SHADER: Shader = preload("res://shaders/floor_display.gdshader")
const OBJECT_SHADER: Shader = preload("res://shaders/object.gdshader")
const SHADOW_SHADER: Shader = preload("res://shaders/static_shadow.gdshader")
const MODEL_SHADER: Shader = preload("res://shaders/model_canvas.gdshader")
const ADDITIVE_MODEL_SHADER: Shader = preload("res://shaders/native_corpse_add.gdshader")
const ACTOR_SHADOW_SHADER: Shader = preload("res://shaders/actor_shadow_canvas.gdshader")
const ArmalionFloor := preload("res://view/armalion_floor.gd")
const ArmalionSource := preload("res://formats/armalion_source.gd")
var SHADOW_INDICES := PackedInt32Array([0, 1, 2, 2, 1, 3])
var QUAD_INDICES := PackedInt32Array([0, 1, 2, 0, 2, 3])


class SectorData extends RefCounted:
	var texture: Texture2DArray
	var surfaces: Array[Array] = []
	var metadata: Array[PackedInt32Array] = []
	var liquids: Array[Dictionary] = []
	# A reference is (quad_index << 1) | masked. Cells index consecutive spans
	# in refs, sorted by (cell_x + cell_y, cell_x, stack_index).
	var refs := PackedInt32Array()
	var cells := PackedInt32Array()  # interleaved absolute x, y
	var starts := PackedInt32Array()  # includes the final end sentinel
	var bounds := PackedVector3Array()  # min, max per cell, including all overlays
	var blocks: Array[AABB] = []
	var sector_bounds := AABB()
	# One terrain material per sector: art/mask layers travel per vertex.
	var ground_material: ShaderMaterial

	func precedes(a: int, b: int) -> bool:
		var ma: PackedInt32Array = metadata[a & 1]
		var mb: PackedInt32Array = metadata[b & 1]
		var ia := (a >> 1) * 3
		var ib := (b >> 1) * 3
		var da := ma[ia] + ma[ia + 1]
		var db := mb[ib] + mb[ib + 1]
		if da != db:
			return da < db
		if ma[ia] != mb[ib]:
			return ma[ia] < mb[ib]
		if ma[ia + 2] != mb[ib + 2]:
			return ma[ia + 2] < mb[ib + 2]
		return a < b

	var indexed := false


## The root stays hidden until every command is ready. Resource snapshots live
## as long as their RIDs, including while an old generation is being retired.
class Generation extends RefCounted:
	var root := RID()
	var items: Array[RID] = []
	var last_material := RID()
	var sectors: Array[SectorData] = []
	var objects: Array[Dictionary] = []
	var actors: Array[Dictionary] = []
	var shadow_material: ShaderMaterial
	var order_max := PackedInt64Array()
	var armalion_light_spans: Array[Dictionary] = []
	# Item ranges are independently gated native spans, including their attached
	# shadows. RIDs remain owned only by items and retire through that one list.
	var admission_slots: Array[Dictionary] = []
	var material_13_items: Array[RID] = []
	var light_spans: Array[Dictionary] = []
	var admission_revision := -1
	var pre_object_items := 0
	var animated := false
	var revision := 0
	var epoch := 0
	# Pending terrain run: consecutive quads sharing a sector material become
	# one triangle array (one draw) in their exact painter order.
	var ground_material: ShaderMaterial
	var ground_points := PackedVector2Array()
	var ground_colors := PackedColorArray()
	var ground_uvs := PackedVector2Array()
	var ground_indices := PackedInt32Array()
	var ready := false
	var camera_transform := Transform3D()
	var inverse_camera := Transform3D()
	var projection := Projection()
	var rect := Rect2()
	var size := Vector2i()
	var viewport := RID()
	var anchor := Vector2.ZERO
	var planes: Array[Plane] = []
	# Only diagonal affine XY projection admits monotone support-corner bounds.
	# Other projections keep the existing exact per-quad screen-only path.
	var object_bounds_supported := false

	func project(point: Vector3) -> Vector2:
		var local := inverse_camera * point
		var clip := projection * Vector4(local.x, local.y, local.z, 1.0)
		var screen := Vector2(clip.x / clip.w * 0.5 + 0.5, 0.5 - clip.y / clip.w * 0.5) * rect.size
		return (screen - rect.position) * Vector2(size) / rect.size


var _camera: Camera3D
var _sectors: Dictionary[int, SectorData] = {}
var _target: SubViewport
var _canvas: Node2D
var _plane: MeshInstance3D
var _quad: QuadMesh
var _display_material: ShaderMaterial
var _sky := Vector4.INF
var _items: Array[RID] = []
signal _build_tick
const BUILD_SLICE_USEC := 3000
const PAN_SLICE_MAX_USEC := 8000
## Boot/load only (the loading screen covers the world): composition may use
## the same per-frame allowance SectorView uses while settling.
const SETTLE_SLICE_USEC := 40000
var settle_mode := false
## Written by SectorView.stream() every frame: true while sector intake owns
## decode/build work. Settle mode defers floor composition while this is true:
## nothing is presented until the settle pump returns, so a build started
## against a still-growing sector set is cancelled and discarded by the next
## arrival instead of contributing to the final image.
var sector_stream_busy := false
## Set by SectorView.stage_timing (--boot-phases / load_bench): composition
## time accumulates into the owner's stage dictionary under "floor-compose".
var stage_timing := false
var stage_usec: Dictionary[String, int] = {}
var stream_budget_credit_usec := 0
var _deadline := 0
var _revision := 0
var _epoch := 0
var _admission_revision := 0
var _material_13_hidden := false
var _build: Generation
var _displayed: Generation
var _retired: Array[Generation] = []
var _last_slice_frame := -1
var _rendered: Generation
var _dirty := true
## Observation actually submitted for the displayed root, not its build
## snapshot. Readiness also requires the post-draw witness for that root.
var _submitted_transform := Transform3D()
var _submitted_projection := Projection()
var _submitted_rect := Rect2()
var _submitted_viewport := RID()
var _submitted_anchor := Vector2.ZERO
## Retain a border of commands so orthographic pans translate the canvas
## instead of projecting and allocating every visible quad every frame.
const PAN_MARGIN := 384.0
const PAN_LEAD := 96.0
const CELLS_PER_CULL_BLOCK := 32
var _motion_anchor := Vector2(NAN, NAN)
var _object_sectors: Dictionary[int, Dictionary] = {}
var _shadow_material: ShaderMaterial
var _armalion_shadow_alpha := 255
## Native static order does not depend on camera or raw admission. Retain one
## geometry-revision snapshot across pan and admission changes.
var _object_order: Array = []
var _object_order_revision := -1
var _animated := false
var _armalion_capture_clock_ms := -1
var _armalion_triggers: RefCounted
var _actors: Dictionary[int, Dictionary] = {}
var _actor_commands: Array[Dictionary] = []
var pick_revision := 0
var enemy_rings: Dictionary[int, Dictionary] = {}
var _ring_fill: Texture2D
var _ring_border: Texture2D
var _ring_basis := Basis.IDENTITY
## Per static item: the largest (pass, cell, chain) order key it drew.
## Actor groups binary-search their insertion gap; every phase/shadow/body
## stays inside that group regardless of the number of grid aliases.
var _static_order_max: PackedInt64Array = PackedInt64Array()
const ACTOR_INDEX_STRIDE := 16
var _actor_order: Array[Dictionary] = []
var _actor_order_dirty := true
## Persistent actor canvas items (item RID -> actor entry), freed individually
## so actor movement never touches static commands.
var _actor_items: Dictionary[RID, Dictionary] = {}
var _actor_groups: Array[RID] = []
## Ground/masked item count at the last static rebuild -- the actor draw-index
## base. -1 before the first rebuild (no actors can be registered yet).
var _pre_object_items := -1
## Source FX join the same dynamic phase stream; no ModelView/capture surrogate.
var _native_corpse_fx: Dictionary[String, Dictionary] = {}
var native_corpse_fx_error := ""
var _loot_sparkles := preload("res://view/native_loot_sparkles.gd").new()


func configure_loot_sparkles(pak: Sacred.Pak, detail: int) -> void:
	_loot_sparkles.configure(pak, detail)


## One model target may occur in several native phases (aliased support grids).
## Phase triples are (pass, support ordinal or -1 for base, category partition).
## Sequence is the placement serial; newest placement is first in a cell chain.
func set_actor(model: Node3D, capture: Node3D, cell_order: int, sequence: int,
		phases: Array[Vector3i]) -> void:
	var id := model.get_instance_id()
	var actor: Dictionary = _actors.get(id, {})
	if actor.is_empty():
		var material := ShaderMaterial.new()
		if model.has_meta(&"native_additive_crop"):
			material.shader = ADDITIVE_MODEL_SHADER
		else:
			material.shader = MODEL_SHADER
			material.set_shader_parameter(&"image", capture.texture())
		actor = {"model": model, "capture": capture, "material": material,
			"rect": Rect2i(), "phases": [], "cell": -1, "sequence": -1,
			"shadow_material": null, "shadow_texture": null}
		_actors[id] = actor
		# A late-created capture must draw before this already-active consumer.
		# Its new viewport activation has dirtied the renderer's cached sort.
		if _target != null and is_inside_tree():
			capture.bind_render_parent(_target.get_viewport_rid())
	if actor["cell"] == cell_order and actor["sequence"] == sequence and actor["phases"] == phases:
		return
	actor["cell"] = cell_order
	actor["sequence"] = sequence
	actor["phases"] = phases.duplicate()
	# Movement re-sorts only the actor stream; the ~35k static commands stay
	# cached. The actor's own canvas items are re-created on the next submit.
	_actor_order_dirty = true


func has_actor_phase(model_id: int) -> bool:
	return _actors.has(model_id) and not _actors[model_id]["phases"].is_empty()


func remove_actor(id: int) -> void:
	if not _actors.has(id):
		return
	var actor: Dictionary = _actors[id]
	# A Dictionary retains a freed Object as a Variant. Guard before assigning
	# it to a Node type, otherwise assignment aborts before RID/entry cleanup.
	var capture: Variant = actor["capture"]
	if is_instance_valid(capture):
		capture.bind_render_parent(RID())
	for rid: RID in _actor_items.keys():
		if is_same(_actor_items[rid]["actor"], actor):
			RenderingServer.free_rid(rid)
			_actor_items.erase(rid)
	for index in range(_actor_commands.size() - 1, -1, -1):
		if is_same(_actor_commands[index]["actor"], actor):
			_actor_commands.remove_at(index)
	for index in range(_actor_order.size() - 1, -1, -1):
		if is_same(_actor_order[index]["actor"], actor):
			_actor_order.remove_at(index)
	_actors.erase(id)
	_actor_order_dirty = true
	pick_revision += 1


func set_native_corpse_fx(effect: Dictionary, cell_order: int, sequence: int,
		phases: Array[Vector3i], draw: Callable, to_port: Callable) -> Dictionary:
	if _displayed == null or not _displayed.ready or _pre_object_items < 0 \
			or not draw.is_valid() or not to_port.is_valid():
		return {"error": "native corpse FX requires a complete displayed floor generation and real painter"}
	var id: String = effect["id"]
	var state: Dictionary = _native_corpse_fx.get(id, {})
	var newly_admitted := state.is_empty()
	if state.is_empty():
		state = {"effect": effect, "cell": cell_order, "sequence": sequence,
			"phases": phases.duplicate(), "draw": draw, "to_port": to_port}
		_native_corpse_fx[id] = state
		_actor_order_dirty = true
	else:
		if state["cell"] != cell_order or state["sequence"] != sequence or state["phases"] != phases:
			_actor_order_dirty = true
		state["effect"] = effect
		state["cell"] = cell_order
		state["sequence"] = sequence
		if state["phases"] != phases: state["phases"] = phases.duplicate()
		state["draw"] = draw
		state["to_port"] = to_port
	# A new event gets actual displayed items before acknowledgement. Existing
	# geometry updates reuse those owned slots until the ordinary frame sync;
	# do not redraw the entire shared stream once for every live FX each tick.
	if newly_admitted:
		native_corpse_fx_error = ""
		_refresh_actor_order(_displayed.rect)
		if not native_corpse_fx_error.is_empty():
			return {"error": native_corpse_fx_error}
	return {"ok": true}


func remove_native_corpse_fx(id: String) -> void:
	if not _native_corpse_fx.has(id): return
	var state: Dictionary = _native_corpse_fx[id]
	for rid: RID in _actor_items.keys():
		if is_same(_actor_items[rid]["actor"], state):
			RenderingServer.free_rid(rid)
			_actor_items.erase(rid)
	for index in range(_actor_commands.size() - 1, -1, -1):
		if is_same(_actor_commands[index]["actor"], state): _actor_commands.remove_at(index)
	for index in range(_actor_order.size() - 1, -1, -1):
		if is_same(_actor_order[index]["actor"], state): _actor_order.remove_at(index)
	_native_corpse_fx.erase(id)
	_actor_order_dirty = true
	pick_revision += 1


func native_corpse_fx_target() -> Dictionary:
	if _displayed == null or not _displayed.ready:
		return {"error": "native corpse FX has no complete displayed floor target"}
	return {"ok": true, "epoch": _displayed.epoch, "revision": _displayed.revision,
		"root": _displayed.root, "project": Callable(_displayed, "project")}


func _project_native_corpse_fx(point: Vector3, to_port: Callable) -> Vector2:
	return _displayed.project(to_port.call(point))


## This is a rendering dependency, not Node reparenting or viewport ownership.
## Only creation/output/tree lifecycle changes bind; ordinary sync never does.
func _bind_actor_render_parents(parent: RID) -> void:
	for actor: Dictionary in _actors.values():
		var capture: Variant = actor["capture"]
		if is_instance_valid(capture):
			capture.bind_render_parent(parent)


func _sync_actor_targets() -> bool:
	pick_revision += 1
	var active := false
	for id: int in _actors.keys():
		var actor: Dictionary = _actors[id]
		if not is_instance_valid(actor["model"]) or not is_instance_valid(actor["capture"]):
			if is_instance_valid(actor["capture"]):
				actor["capture"].queue_free()
			remove_actor(id)
			continue
		var capture: Node3D = actor["capture"]
		if actor["phases"].is_empty() or not actor["model"].is_visible_in_tree():
			capture.set_active(false)
			actor["rect"] = Rect2i()
			continue
		var model := actor["model"] as ModelView
		if model != null:
			model.prepare_crop_pose()
		else:
			actor["model"].prepare_render()
		capture.set_active(true)
		var rect: Rect2i = capture.sync(_camera)
		if rect.has_area() and model != null:
			model.upload_crop_palette()
		actor["rect"] = rect
		if FrameTiming.enabled:
			FrameTiming.counters[FrameTiming.Lane.CROP_PIXELS] += rect.get_area()
		active = active or rect.has_area()
	return active


## Static chain entries precede every dynamic phase at the same visited cell.
static func _precedes(a: Dictionary, b: Dictionary) -> bool:
	var ao: Vector3i = a["order"]
	var bo: Vector3i = b["order"]
	if ao.x != bo.x:
		return ao.x < bo.x
	if ao.y != bo.y:
		return ao.y < bo.y
	var ap: int = a.get("phase", 0)
	var bp: int = b.get("phase", 0)
	if ap != bp:
		return ap < bp
	if ap != 0:
		if a["support"] != b["support"]:
			return a["support"] < b["support"]
		if a["category"] != b["category"]:
			return a["category"] < b["category"]
	return ao.z < bo.z


## May be called before either node enters the tree. Rendering waits for sync().
func configure(camera: Camera3D, shadow_texture: Texture2D) -> void:
	_camera = camera
	if shadow_texture != null: _bind_shadow_atlas(shadow_texture)
	_epoch += 1
	_revision += 1
	_dirty = true
	if is_inside_tree() and not RenderingServer.frame_pre_draw.is_connected(sync):
		RenderingServer.frame_pre_draw.connect(sync)

func available_stream_budget() -> int:
	return BUILD_SLICE_USEC if not _dirty and _build == null and _retired.is_empty() else 0



func _bind_shadow_atlas(texture: Texture2D) -> void:
	_shadow_material = ShaderMaterial.new()
	_shadow_material.shader = SHADOW_SHADER
	_shadow_material.set_shader_parameter(&"shadow_tex", texture)


func set_armalion_shadow_alpha(alpha: int) -> void:
	if _armalion_triggers == null or _shadow_material == null or alpha == _armalion_shadow_alpha: return
	_armalion_shadow_alpha = alpha
	_shadow_material.set_shader_parameter(&"shadow_opacity", alpha / 255.0)
	if _target != null: _target.render_target_update_mode = SubViewport.UPDATE_ONCE


func configure_enemy_rings(pak: Sacred.Pak, projection: Basis) -> void:
	_ring_basis = projection
	_ring_fill = _ring_texture(pak, "UI_DISPLAY_GROUNDSYMBOL01.TGA")
	_ring_border = _ring_texture(pak, "UI_DISPLAY_GROUNDSYMBOL02.TGA")


static func _ring_texture(pak: Sacred.Pak, name: String) -> Texture2D:
	var index := Sacred.TextureFormat.find_model_texture(pak, name)
	var image := Sacred.TextureFormat.decode_texture(pak, index, false) if index >= 0 else null
	return ImageTexture.create_from_image(image) if image != null else null


## Replaces a sector atomically. Metadata has (absolute x, y, stack) per quad;
## stack 0 is ground. Arrays contain four N,E,S,W vertices per quad, with scalar
## corner light in COLOR.rgb and a constant art/mask layer within each quad.
## Empty arrays are accepted when their corresponding metadata is empty.
func set_sector(key: int, texture: Texture2DArray, arrays: Array, masked_arrays: Array,
		metadata: PackedInt32Array, masked_metadata: PackedInt32Array,
		liquids: Array[Dictionary] = []) -> void:
	assert(metadata.size() % 3 == 0 and masked_metadata.size() % 3 == 0)
	if metadata.is_empty() and masked_metadata.is_empty() and liquids.is_empty():
		remove_sector(key)
		return
	assert(texture != null)
	var data := SectorData.new()
	data.texture = texture
	# Duplicate only the Array shells. Packed payloads remain copy-on-write.
	data.surfaces = [arrays.duplicate(), masked_arrays.duplicate()]
	data.metadata = [metadata, masked_metadata]
	data.liquids.assign(liquids)
	if _sectors.has(key):
		_epoch += 1
	_sectors[key] = data
	_revision += 1
	_dirty = true


func set_armalion_sector(source: ArmalionSource, coordinates: Vector2i, triggers: RefCounted = null) -> String:
	var terrain := ArmalionFloor.build(source, coordinates)
	if terrain.has("error"): return terrain["error"]
	if _armalion_triggers == null or (triggers != null and triggers != _armalion_triggers):
		var owner := triggers if triggers != null else source.open_trigger_state()
		if owner == null: return "Armalion building art requires the original trigger owner"
		var shadow_id := 2148 if source.build == "2001-09-20" else 2772
		var shadow := Sacred.TextureFormat.decode_texture(source.textures, shadow_id)
		if shadow == null or shadow.get_size() != Vector2i(256, 256):
			return "invalid original Armalion shadow atlas"
		_bind_shadow_atlas(ImageTexture.create_from_image(shadow))
		if _armalion_triggers != null:
			_armalion_triggers.state_changed.disconnect(_armalion_building_storey_changed)
		_armalion_triggers = owner
		_armalion_triggers.state_changed.connect(_armalion_building_storey_changed)
	var opaque: ArmalionFloor.Surface = terrain["opaque"]
	var masked: ArmalionFloor.Surface = terrain["masked"]
	var key := coordinates.y * 100 + coordinates.x
	set_sector(key, terrain["texture"], opaque.arrays(), masked.arrays(), opaque.metadata, masked.metadata)
	set_objects(key, terrain["objects"])
	return ""


func armalion_light_publication() -> Vector3i:
	if _armalion_triggers == null or _displayed == null or not _displayed.ready:
		return Vector3i(-1, -1, -1)
	return Vector3i(_displayed.epoch, _displayed.revision, _displayed.admission_revision)


func armalion_lights(origin: Vector2i, scale := 1.0) -> Array[Vector3i]:
	var lights: Array[Vector3i] = []
	if _displayed == null or _armalion_triggers == null: return lights
	for span: Dictionary in _displayed.armalion_light_spans:
		var trigger: int = span["trigger"]
		if trigger >= 0 and (not _armalion_triggers.has_trigger(trigger) \
				or _armalion_triggers.state(trigger) != span["armalion_state"]): continue
		var lamp: Vector3i = span["armalion_light"]
		var point := Vector2i(Vector2(Vector2i(lamp.x, lamp.y) - origin - Vector2i(512, 384)) * scale) + Vector2i(512, 384)
		if not Rect2i(-512, -512, 2048, 1792).has_point(point): continue
		lights.append(Vector3i(point.x, point.y, int(lamp.z * scale)))
		if lights.size() == 1024: break
	return lights


func _armalion_building_storey_changed(_id: int, _before: int, _state: int) -> void:
	invalidate_objects()


## Pin an original capture's counter without changing Gold or the live clock.
func set_armalion_capture_clock_ms(milliseconds: int) -> bool:
	if milliseconds < -1 or milliseconds > 0x7fffffff:
		return false
	if milliseconds == _armalion_capture_clock_ms: return true
	_armalion_capture_clock_ms = milliseconds
	for data: Dictionary in _object_sectors.values():
		if not data.has("layer_arrays"): continue
		for material: ShaderMaterial in data["materials"].values():
			material.set_shader_parameter(&"armalion_capture_clock_ms", milliseconds)
	return true


func set_objects(key: int, data: Dictionary) -> void:
	if _object_sectors.has(key):
		_epoch += 1
	_object_sectors[key] = data
	_revision += 1
	_dirty = true


func set_material_13_hidden(hidden: bool) -> void:
	if _material_13_hidden != hidden:
		_material_13_hidden = hidden
		invalidate_objects()


## Raw trigger changes preserve geometry and order, but invalidate cached pixels.
func invalidate_objects() -> void:
	_admission_revision += 1
	# Only admission changed. Geometry/coverage work remains valid, but neither
	# the old image nor a post-draw callback before submission can qualify it.
	_rendered = null


## Removal only advances the revision: streaming unloads sectors behind a
## walking hero every few seconds, and bumping the epoch cancelled every
## in-flight prefetch until the camera ran out of margin and forced a
## synchronous complete rebuild (~0.6-0.8 s freezes). An in-flight snapshot
## that still holds the off-screen sector publishes, is not settled
## (revision differs) and is replaced by the next build. Displayed and
## snapshot resources survive until their retired commands are released.
func remove_sector(key: int) -> void:
	if not _sectors.has(key) and not _object_sectors.has(key):
		return
	_revision += 1
	_sectors.erase(key)
	_object_sectors.erase(key)
	_dirty = true


## Releases all floor data and GPU output, retaining the configured camera.
func clear() -> void:
	_release_output()
	_sectors.clear()
	_object_sectors.clear()
	_actor_order_dirty = true
	_epoch += 1
	_revision += 1
	_dirty = true


## sync is the sole coroutine driver. Only its bounded slice writes to the
## building root; live actors continue using the complete displayed root.
const FrameTiming := preload("res://frame_sampler.gd")

func sync() -> void:
	var started := FrameTiming.begin()
	var stage_started := Time.get_ticks_usec() if stage_timing else 0
	_sync_frame()
	FrameTiming.elapsed(FrameTiming.Lane.FLOOR_SYNC, started)
	if stage_started != 0:
		stage_usec["floor-compose"] = stage_usec.get("floor-compose", 0) \
			+ Time.get_ticks_usec() - stage_started

func _sync_frame() -> void:
	if not is_inside_tree() or not is_instance_valid(_camera) or not _camera.is_inside_tree():
		return
	var frame := Engine.get_process_frames()
	if frame == _last_slice_frame:
		return
	_last_slice_frame = frame
	_deadline = Time.get_ticks_usec() + BUILD_SLICE_USEC
	if _sectors.is_empty() and _object_sectors.is_empty():
		_cancel_build()
		_retire_displayed()
		if _plane != null:
			_plane.hide()
		_retire_slice()
		if _retired.is_empty():
			_release_output()
		_dirty = false
		return
	var viewport := _camera.get_viewport()
	var rect := viewport.get_visible_rect()
	if rect.size.x < 2.0 or rect.size.y < 2.0:
		_cancel_build()
		if _plane != null:
			_plane.hide()
		_dirty = true
		_retire_slice()
		return
	var transform := _camera.get_camera_transform()
	var projection := _camera.get_camera_projection()
	var viewport_rid := viewport.get_viewport_rid()
	var anchor := _camera.unproject_position(Vector3.ZERO)
	var motion := anchor - _motion_anchor if _motion_anchor.is_finite() else Vector2.ZERO
	var panning := motion != Vector2.ZERO
	_motion_anchor = anchor
	# The retained border is a presentation deadline, even while streaming
	# has changed the data epoch. Outside it, the old world-space display
	# plane no longer covers this camera: disabling its target leaves a
	# healthy old image shifted into a grey, uncovered main viewport.
	# Finish a complete replacement before this draw rather than publishing
	# partial commands, moving the stale image, or pretending it is settled.
	var complete_before_draw := _displayed != null \
		and not _can_reuse(_displayed, transform, projection, rect, viewport_rid, anchor)
	var slice_usec := SETTLE_SLICE_USEC if settle_mode else BUILD_SLICE_USEC
	if _dirty or stream_budget_credit_usec < 0:
		slice_usec = maxi(0, slice_usec + stream_budget_credit_usec)
	stream_budget_credit_usec = 0
	var retirement_usec := 500
	if _displayed != null and _camera.projection == Camera3D.PROJECTION_ORTHOGONAL \
			and projection == _displayed.projection and rect == _displayed.rect \
			and viewport_rid == _displayed.viewport \
			and transform.basis == _displayed.camera_transform.basis \
			and absf((transform.origin - _displayed.camera_transform.origin).dot(transform.basis.z)) < 0.0001:
		var next_pan := (anchor - _displayed.anchor).abs() + motion.abs()
		var runway := maxf(1.0, PAN_MARGIN - maxf(next_pan.x, next_pan.y))
		var urgency := PAN_MARGIN / runway
		slice_usec = maxi(slice_usec, ceili(float(BUILD_SLICE_USEC) * urgency))
		retirement_usec = ceili(float(retirement_usec) * urgency)
	# Zero is the emergency complete-world budget; covered frames stay sliced.
	_deadline = 0 if complete_before_draw else Time.get_ticks_usec() + slice_usec
	# A camera-only snapshot adds no coverage while the presented root still
	# fits. Don't publish and retire a second copy before building new data.
	var obsolete_prefetch := _build != null and _displayed != null and not complete_before_draw \
		and _build.revision == _displayed.revision and _build.revision != _revision
	if _build != null and (obsolete_prefetch or _build.epoch != _epoch \
			or not _can_reuse(_build, transform, projection, rect, viewport_rid, anchor)):
		_cancel_build()
	# Reserve retirement progress even under repeated camera cancellation.
	var retire_t := Time.get_ticks_usec() if stage_timing else 0
	_retire_slice(0 if complete_before_draw else mini(_deadline, Time.get_ticks_usec() + 500))
	if retire_t != 0:
		stage_usec["floor-retire"] = stage_usec.get("floor-retire", 0) \
			+ Time.get_ticks_usec() - retire_t
	var reusable := _displayed != null \
		and _can_reuse(_displayed, transform, projection, rect, viewport_rid, anchor)
	var remaining := 0 if complete_before_draw else maxi(0, _deadline - Time.get_ticks_usec())
	var actor_t := Time.get_ticks_usec() if stage_timing else 0
	var actors_active := _sync_actor_targets()
	if actor_t != 0:
		stage_usec["floor-actors"] = stage_usec.get("floor-actors", 0) \
			+ Time.get_ticks_usec() - actor_t
	var actor_order_changed := _actor_order_dirty
	if reusable:
		var admission_changed := false
		if _displayed.epoch == _epoch and _displayed.revision == _revision:
			var admission_t := Time.get_ticks_usec() if stage_timing else 0
			admission_changed = _apply_admission(_displayed)
			if admission_t != 0:
				stage_usec["floor-admission"] = stage_usec.get("floor-admission", 0) \
					+ Time.get_ticks_usec() - admission_t
		var pan := anchor - _displayed.anchor
		var moved := _canvas.position != pan
		_canvas.position = pan
		if moved:
			_position_display(rect, transform)
			_rendered = null
		var order_t := Time.get_ticks_usec() if stage_timing else 0
		var shadows_active := _refresh_actor_order(rect)
		if order_t != 0:
			stage_usec["floor-actors"] = stage_usec.get("floor-actors", 0) \
				+ Time.get_ticks_usec() - order_t
		if _animated or actors_active or shadows_active:
			_target.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		elif admission_changed or moved or _target.render_target_update_mode == SubViewport.UPDATE_ALWAYS:
			_target.render_target_update_mode = SubViewport.UPDATE_ONCE
		_plane.show()
		_record_submission(transform, projection, rect, viewport_rid, anchor,
			admission_changed or actor_order_changed or _animated or actors_active or shadows_active)
	elif _target != null:
		_target.render_target_update_mode = SubViewport.UPDATE_DISABLED
	# Existing live actor capture/composition is independent of static rebuild
	# work. A busy actor frame must not starve the static coroutine forever.
	_deadline = 0 if complete_before_draw else Time.get_ticks_usec() + remaining
	# Don't replace a generation while the camera is approaching its lead
	# anchor. Start rolling it forward once the camera moves away again.
	var offset_from_lead := anchor - _displayed.anchor if reusable else Vector2.ZERO
	var prefetch := reusable and (motion.x != 0.0 and offset_from_lead.x * motion.x >= 0.0 \
		or motion.y != 0.0 and offset_from_lead.y * motion.y >= 0.0)
	# Do not accumulate snapshots/RIDs behind a fast rolling camera. When
	# retirement owes work, the existing remainder drains it before building.
	var build_t := Time.get_ticks_usec() if stage_timing else 0
	# Settle deferral: while the stream still owns sector intake, starting a
	# build only burns slices the next arrival discards. _dirty stays set, so
	# the final compose starts as soon as the stream quiets. Play-time paths
	# (settle_mode off) and an in-flight build (ticked above/below) are
	# untouched; is_settled() still gates on the composed generation.
	if _build == null and _retired.is_empty() and (_dirty or not reusable or prefetch) \
			and not (settle_mode and sector_stream_busy):
		if not _sectors.is_empty() or _displayed != null:
			var build_transform := transform
			var build_anchor := anchor
			if panning and _camera.projection == Camera3D.PROJECTION_ORTHOGONAL:
				# Keep room on both sides: a route can turn before this build publishes.
				var lead := Vector2(signf(motion.x), signf(motion.y)) * PAN_LEAD
				var center := rect.get_center()
				var offset := _camera.project_position(center + lead, _camera.near) \
					- _camera.project_position(center, _camera.near)
				build_transform.origin -= offset
				build_anchor += lead
			_start_build(rect, build_transform, projection, viewport_rid, build_anchor)
		else:
			_dirty = false
	elif _build != null:
		_build_tick.emit()
	if _build != null and _build.ready:
		_publish_build(rect, transform, anchor, actors_active)
	if build_t != 0:
		stage_usec["floor-build"] = stage_usec.get("floor-build", 0) \
			+ Time.get_ticks_usec() - build_t
	var tail_retire_t := Time.get_ticks_usec() if stage_timing else 0
	_retire_slice()
	if tail_retire_t != 0:
		stage_usec["floor-retire"] = stage_usec.get("floor-retire", 0) \
			+ Time.get_ticks_usec() - tail_retire_t


func is_settled() -> bool:
	if _dirty:
		return false
	if _displayed == null:
		return _build == null and _retired.is_empty()
	if not _displayed.ready or _displayed.epoch != _epoch or _displayed.revision != _revision:
		return false
	if _displayed.admission_revision != _admission_revision:
		return false
	if not is_instance_valid(_camera) or not _camera.is_inside_tree() or _actor_order_dirty:
		return false
	for actor: Dictionary in _actors.values():
		if not actor["phases"].is_empty() and is_instance_valid(actor["capture"]) \
				and not actor["capture"].color_ready():
			return false
	var viewport := _camera.get_viewport()
	var transform := _camera.get_camera_transform()
	var projection := _camera.get_camera_projection()
	var rect := viewport.get_visible_rect()
	var viewport_rid := viewport.get_viewport_rid()
	var anchor := _camera.unproject_position(Vector3.ZERO)
	if transform != _submitted_transform or projection != _submitted_projection \
			or rect != _submitted_rect or viewport_rid != _submitted_viewport \
			or anchor != _submitted_anchor:
		return false
	if not _can_reuse(_displayed, transform, projection, rect, viewport_rid, anchor):
		return false
	# A hidden same-data replacement does not invalidate a complete presented
	# root. New data/admission, uncovered pixels and unsubmitted actors still
	# fail closed. Retired roots are already hidden before their RIDs drain.
	if _build != null and (_build.epoch != _epoch or _build.revision != _revision \
			or not _can_reuse(_build, transform, projection, rect, viewport_rid, anchor)):
		return false
	return _rendered == _displayed or DisplayServer.get_name() == "headless"


func set_world_sky(night: float, weather: Vector3, seconds: float) -> void:
	if _display_material == null: return
	var sky := Vector4(weather.x, weather.y, weather.z, night)
	if sky != _sky:
		_display_material.set_shader_parameter(&"night", night)
		_display_material.set_shader_parameter(&"weather", weather)
		_sky = sky
	if weather != Vector3.ZERO:
		_display_material.set_shader_parameter(&"weather_time", fmod(seconds, 4096.0))


func _on_frame_post_draw() -> void:
	_rendered = _displayed


func _record_submission(transform: Transform3D, projection: Projection,
		rect: Rect2, viewport: RID, anchor: Vector2, changed: bool) -> void:
	# A redundant static sync is not a new image. Dynamic targets/order or
	# any changed camera observation still require another post-draw witness.
	if changed or transform != _submitted_transform or projection != _submitted_projection \
			or rect != _submitted_rect or viewport != _submitted_viewport \
			or anchor != _submitted_anchor:
		_rendered = null
	_submitted_transform = transform
	_submitted_projection = projection
	_submitted_rect = rect
	_submitted_viewport = viewport
	_submitted_anchor = anchor


func _can_reuse(g: Generation, transform: Transform3D, projection: Projection,
		rect: Rect2, viewport: RID, anchor: Vector2) -> bool:
	if projection != g.projection or rect != g.rect or viewport != g.viewport:
		return false
	if transform == g.camera_transform:
		return true
	var translation := transform.origin - g.camera_transform.origin
	var pan := (anchor - g.anchor).abs()
	return _camera.projection == Camera3D.PROJECTION_ORTHOGONAL \
		and transform.basis == g.camera_transform.basis \
		and absf(translation.dot(transform.basis.z)) < 0.0001 \
		and pan.x < PAN_MARGIN and pan.y < PAN_MARGIN


func _start_build(rect: Rect2, transform: Transform3D, projection: Projection,
		viewport: RID, anchor: Vector2) -> void:
	_ensure_output()
	var g := Generation.new()
	g.sectors.assign(_sectors.values())
	g.objects.assign(_object_sectors.values())
	g.shadow_material = _shadow_material
	g.revision = _revision
	g.epoch = _epoch
	g.camera_transform = transform
	g.inverse_camera = transform.affine_inverse()
	g.projection = projection
	g.rect = rect
	g.size = Vector2i(ceil(rect.size.x), ceil(rect.size.y))
	g.viewport = viewport
	g.anchor = anchor
	g.object_bounds_supported = _camera.projection == Camera3D.PROJECTION_ORTHOGONAL \
		and projection.x.w == 0.0 and projection.y.w == 0.0 and projection.z.w == 0.0 \
		and projection.w.w != 0.0 \
		and projection.y.x == 0.0 and projection.z.x == 0.0 \
		and projection.x.y == 0.0 and projection.z.y == 0.0
	g.planes = _camera.get_frustum()
	var translation := transform.origin - _camera.get_camera_transform().origin
	var margin_world := _camera.project_position(Vector2(PAN_MARGIN, 0), _camera.near) \
		.distance_to(_camera.project_position(Vector2.ZERO, _camera.near))
	for i in g.planes.size():
		g.planes[i].d += g.planes[i].normal.dot(translation)
		if absf(g.planes[i].normal.dot(_camera.global_basis.z)) < 0.5:
			g.planes[i].d += margin_world
	g.root = RenderingServer.canvas_item_create()
	RenderingServer.canvas_item_set_parent(g.root, _canvas.get_canvas_item())
	RenderingServer.canvas_item_set_visible(g.root, false)
	_build = g
	_build_commands(g)


func _publish_build(rect: Rect2, transform: Transform3D, anchor: Vector2,
		actors_active: bool) -> void:
	var g := _build
	_build = null
	_retire_displayed()
	_apply_admission(g)
	_displayed = g
	_items = g.items
	_static_order_max = g.order_max
	_pre_object_items = g.pre_object_items
	_animated = g.animated
	_canvas.position = anchor - g.anchor
	_target.size = g.size
	_position_display(rect, transform)
	_actor_order_dirty = true
	var shadows_active := _refresh_actor_order(rect)
	RenderingServer.canvas_item_set_visible(g.root, true)
	_target.render_target_update_mode = SubViewport.UPDATE_ALWAYS \
		if _animated or actors_active or shadows_active else SubViewport.UPDATE_ONCE
	_plane.show()
	_record_submission(transform, g.projection, rect, g.viewport, anchor, true)
	# Publish additive snapshots rather than restarting on every streamed sector.
	_dirty = g.revision != _revision


func _cancel_build() -> void:
	if _build == null:
		return
	var old := _build
	_build = null
	_build_tick.emit()
	_retired.append(old)


func _retire_displayed() -> void:
	pick_revision += 1
	if _displayed == null:
		return
	RenderingServer.canvas_item_set_visible(_displayed.root, false)
	# Actors share the same root/depth ordering, and their materials must live
	# until these hidden RIDs have also been released by the retirement slice.
	_displayed.items.append_array(_actor_groups)
	for rid: RID in _actor_items:
		_displayed.items.append(rid)
	_displayed.actors = _actor_commands
	_actor_items.clear()
	_actor_groups.clear()
	_actor_commands = []
	_actor_order_dirty = true
	_retired.append(_displayed)
	_displayed = null
	_rendered = null
	_items = []
	_static_order_max = PackedInt64Array()
	_pre_object_items = -1


func _budget(g: Generation) -> bool:
	if _deadline > 0 and Time.get_ticks_usec() >= _deadline:
		await _build_tick
	return _build == g


func _retire_slice(until: int = -1) -> void:
	var limit := _deadline if until < 0 else until
	while not _retired.is_empty() and (limit == 0 or Time.get_ticks_usec() < limit):
		var g := _retired[0]
		if not g.items.is_empty():
			RenderingServer.free_rid(g.items.pop_back())
		else:
			RenderingServer.free_rid(g.root)
			_retired.pop_front()


func _ensure_output() -> void:
	if _target != null:
		return
	_target = SubViewport.new()
	_target.name = "FloorCanvas"
	_target.disable_3d = true
	_target.use_hdr_2d = false
	_target.transparent_bg = true
	_target.gui_disable_input = true
	_target.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	_target.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_target)
	# Consumer activation dirties viewport sorting, including retained captures
	# whose previous consumer was released. Bind before the first actual draw.
	_bind_actor_render_parents(_target.get_viewport_rid())
	_canvas = Node2D.new()
	_target.add_child(_canvas)
	_quad = QuadMesh.new()
	_display_material = ShaderMaterial.new()
	_display_material.shader = DISPLAY_SHADER
	_display_material.set_shader_parameter(&"image", _target.get_texture())
	_plane = MeshInstance3D.new()
	_plane.name = "FloorDisplay"
	_plane.mesh = _quad
	_plane.material_override = _display_material
	_plane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_plane.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_plane.ignore_occlusion_culling = true
	add_child(_plane)
	_plane.top_level = true
	_plane.hide()


func _position_display(rect: Rect2, camera_transform: Transform3D) -> void:
	# A real opaque plane, just inside the camera's far limit, cannot overwrite
	# nearer opaque objects even when Godot reorders the opaque draw queue.
	var depth := lerpf(_camera.near, _camera.far, 0.999)
	var top_left := _camera.project_position(rect.position, depth)
	var top_right := _camera.project_position(Vector2(rect.end.x, rect.position.y), depth)
	var bottom_left := _camera.project_position(Vector2(rect.position.x, rect.end.y), depth)
	_quad.size = Vector2(top_left.distance_to(top_right), top_left.distance_to(bottom_left))
	_plane.global_transform = Transform3D(camera_transform.basis, (top_right + bottom_left) * 0.5)
	# sync may run in frame_pre_draw, after the scene-tree transform flush.
	# Publish the matching display plane now, not one frame after its canvas.
	_plane.force_update_transform()


## Sorting is sliced too: sorting an entire static stream must not become the
## next frame stall after projection and command creation have been bounded.
func _sort(g: Generation, values: Array, precedes: Callable) -> bool:
	var scratch: Array = []
	scratch.resize(values.size())
	var width := 1
	while width < values.size():
		for start in range(0, values.size(), width * 2):
			var middle := mini(start + width, values.size())
			var end := mini(start + width * 2, values.size())
			var left := start
			var right := middle
			for out in range(start, end):
				if not await _budget(g):
					return false
				if left < middle and (right >= end or not precedes.call(values[right], values[left])):
					scratch[out] = values[left]
					left += 1
				else:
					scratch[out] = values[right]
					right += 1
		for i in values.size():
			if not await _budget(g):
				return false
			values[i] = scratch[i]
		width *= 2
	return true


## Every floor comparator is lexicographic over small bounded integers. Callers
## encode those fields (< 2^42) in `keys`; the input position fills the low
## KEY_INDEX_BITS so equal fields keep their input order, exactly like the
## stable merge sort above. PackedInt64Array.sort runs natively: it replaced
## per-comparison GDScript calls that made each floor rebuild ~180 ms of CPU.
const KEY_INDEX_BITS := 21

## Ground cell visiting order: (x + y, x). -1 when outside the key range.
static func _cell_key(sectors: Array[SectorData], entry: Vector2i) -> int:
	var cells: PackedInt32Array = sectors[entry.x].cells
	var x := cells[entry.y * 2]
	var y := cells[entry.y * 2 + 1]
	if x < 0 or y < 0 or x >= 8192 or y >= 8192:
		return -1
	return ((x + y) << 13) | x

## `sectors` is last: the fallback sort binds it after the two compared cells.
static func _cell_precedes(a: Vector2i, b: Vector2i, sectors: Array[SectorData]) -> bool:
	var ca: PackedInt32Array = sectors[a.x].cells
	var cb: PackedInt32Array = sectors[b.x].cells
	var ax := ca[a.y * 2]
	var bx := cb[b.y * 2]
	var da := ax + ca[a.y * 2 + 1]
	var db := bx + cb[b.y * 2 + 1]
	return da < db if da != db else ax < bx

## SectorData.precedes without its final reference tie (callers feed refs in
## ascending order, so the stable input tie is that same reference order).
static func _quad_key(metadata: PackedInt32Array, quad: int) -> int:
	var x := metadata[quad * 3]
	var y := metadata[quad * 3 + 1]
	var stack := metadata[quad * 3 + 2]
	if x < 0 or y < 0 or x >= 8192 or y >= 8192 or stack < 0 or stack >= 32768:
		return -1
	return ((((x + y) << 13) | x) << 15) | stack

## Liquid order Vector4i(pass, x + y, x, quad), lexicographic.
static func _liquid_key(entry: Dictionary) -> int:
	var order: Vector4i = entry["order"]
	if order.x < 0 or order.x > 1 or order.y < 0 or order.y >= 16384 \
			or order.z < 0 or order.z >= 8192 or order.w < 0 or order.w >= 16384:
		return -1
	return (((((order.x << 14) | order.y) << 13) | order.z) << 14) | order.w

static func _liquid_precedes(a: Dictionary, b: Dictionary) -> bool:
	var ao: Vector4i = a["order"]
	var bo: Vector4i = b["order"]
	for axis in 4:
		if ao[axis] != bo[axis]:
			return ao[axis] < bo[axis]
	return false

## Static object order: _precedes for phase-less entries is the
## (draw pass, cell order, chain order) triple.
static func _object_key(entry: Dictionary) -> int:
	var o: Vector3i = entry["order"]
	if entry.has("phase") or o.x < 0 or o.x >= 8 or o.y < 0 or o.y >= (1 << 27) \
			or o.z < 0 or o.z >= 4096:
		return -1
	return (((o.x << 27) | o.y) << 12) | o.z

func _sort_by_keys(g: Generation, values: Array, keys: PackedInt64Array) -> bool:
	var count := values.size()
	assert(keys.size() == count and count < (1 << KEY_INDEX_BITS))
	for i in count:
		if (i & 255) == 0 and not await _budget(g):
			return false
		keys[i] = (keys[i] << KEY_INDEX_BITS) | i
	keys.sort()
	var sorted: Array = []
	sorted.resize(count)
	var mask := (1 << KEY_INDEX_BITS) - 1
	for i in count:
		if (i & 255) == 0 and not await _budget(g):
			return false
		sorted[i] = values[keys[i] & mask]
	for i in count:
		values[i] = sorted[i]
	return true


func _index_sector(g: Generation, data: SectorData) -> bool:
	if data.indexed:
		return true
	var order: Array = []
	for surface in 2:
		for quad in data.metadata[surface].size() / 3:
			if not await _budget(g):
				return false
			order.append((quad << 1) | surface)
	# precedes() breaks its final tie on the reference itself; ascending
	# input makes the keyed sort's input-order tie identical.
	order.sort()
	var keys := PackedInt64Array()
	keys.resize(order.size())
	var keyed := order.size() < (1 << KEY_INDEX_BITS)
	for i in order.size():
		var ref: int = order[i]
		keys[i] = _quad_key(data.metadata[ref & 1], ref >> 1)
		if keys[i] < 0:
			keyed = false
			break
	if keyed:
		if not await _sort_by_keys(g, order, keys):
			return false
	elif not await _sort(g, order, data.precedes):
		return false
	var refs := PackedInt32Array(order)
	var cells := PackedInt32Array()
	var starts := PackedInt32Array()
	var bounds := PackedVector3Array()
	var last_cell := Vector2i()
	var box := AABB()
	var sector_box := AABB()
	var blocks: Array[AABB] = []
	for i in refs.size():
		if not await _budget(g):
			return false
		var ref := refs[i]
		var surface := ref & 1
		var quad := ref >> 1
		var meta: PackedInt32Array = data.metadata[surface]
		var cell := Vector2i(meta[quad * 3], meta[quad * 3 + 1])
		var vertices: PackedVector3Array = data.surfaces[surface][Mesh.ARRAY_VERTEX]
		if i == 0 or cell != last_cell:
			if i > 0:
				bounds.append(box.position)
				bounds.append(box.end)
			cells.append(cell.x)
			cells.append(cell.y)
			starts.append(i)
			box = AABB(vertices[quad * 4], Vector3.ZERO)
			last_cell = cell
		for corner in 4:
			box = box.expand(vertices[quad * 4 + corner])
	if not refs.is_empty():
		bounds.append(box.position)
		bounds.append(box.end)
		for i in range(0, bounds.size(), CELLS_PER_CULL_BLOCK * 2):
			var block := AABB(bounds[i], Vector3.ZERO)
			for j in range(i + 1, mini(i + CELLS_PER_CULL_BLOCK * 2, bounds.size())):
				block = block.expand(bounds[j])
			if not await _budget(g):
				return false
			# Round outward before coarse rejection at large float32 world coordinates.
			block = block.grow(0.125)
			blocks.append(block)
			sector_box = block if blocks.size() == 1 else sector_box.merge(block)
	starts.append(refs.size())
	data.refs = refs
	data.cells = cells
	data.starts = starts
	data.bounds = bounds
	data.blocks = blocks
	data.sector_bounds = sector_box
	data.indexed = true
	return true


func _build_commands(g: Generation) -> void:
	var visible: Array = []
	for s in g.sectors.size():
		var data := g.sectors[s]
		if not await _index_sector(g, data):
			return
		if not _intersects_view(data.sector_bounds, g.planes):
			continue
		for index in data.blocks.size():
			if not await _budget(g):
				return
			if not _intersects_view(data.blocks[index], g.planes):
				continue
			var first := index * CELLS_PER_CULL_BLOCK
			for cell in range(first, mini(first + CELLS_PER_CULL_BLOCK, data.starts.size() - 1)):
				if not await _budget(g):
					return
				var lo := data.bounds[cell * 2]
				var hi := data.bounds[cell * 2 + 1]
				if _intersects_view(AABB(lo, hi - lo), g.planes):
					visible.append(Vector2i(s, cell))
	var cell_keys := PackedInt64Array()
	cell_keys.resize(visible.size())
	var cells_keyed := visible.size() < (1 << KEY_INDEX_BITS)
	for i in visible.size():
		cell_keys[i] = _cell_key(g.sectors, visible[i])
		if cell_keys[i] < 0:
			cells_keyed = false
			break
	if cells_keyed:
		if not await _sort_by_keys(g, visible, cell_keys):
			return
	elif not await _sort(g, visible, _cell_precedes.bind(g.sectors)):
		return
	var cursors := PackedInt32Array()
	cursors.resize(visible.size())
	for i in visible.size():
		if not await _budget(g):
			return
		var cell: Vector2i = visible[i]
		var data := g.sectors[cell.x]
		var cursor := data.starts[cell.y]
		var ref := data.refs[cursor]
		if data.metadata[ref & 1][(ref >> 1) * 3 + 2] == 0:
			_submit_quad(g, data, ref)
			cursor += 1
		cursors[i] = cursor
	var masked := 1
	while true:
		var pending := false
		for i in visible.size():
			if not await _budget(g):
				return
			var cell: Vector2i = visible[i]
			var data := g.sectors[cell.x]
			var cursor := cursors[i]
			var end := data.starts[cell.y + 1]
			while cursor < end:
				if not await _budget(g):
					return
				var ref := data.refs[cursor]
				if (ref & 1) != masked:
					pending = true
					break
				_submit_quad(g, data, ref)
				cursor += 1
			cursors[i] = cursor
		if not pending:
			break
		masked = 1 - masked
	_flush_ground(g)
	if not await _build_liquids(g):
		return
	if not await _build_objects(g):
		return
	g.ready = true

## Native reflection and water are complete global passes, after every terrain
## overlay and before even pass-0 object/model commands. Spatial transparency
## cannot express this order relative to the far-plane completed floor image.
func _build_liquids(g: Generation) -> bool:
	var visible: Array = []
	for sector in g.sectors.size():
		var data := g.sectors[sector]
		for surface in data.liquids.size():
			var payload: Dictionary = data.liquids[surface]
			var metadata: PackedInt32Array = payload["metadata"]
			var arrays: Array = payload["arrays"]
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			assert(metadata.size() % 3 == 0 and vertices.size() == metadata.size() / 3 * 4)
			# Whole off-screen water payloads skip per-quad projection; the
			# box is the payload's own vertices, tested like terrain cells.
			if not payload.has("bounds") and not vertices.is_empty():
				var box := AABB(vertices[0], Vector3.ZERO)
				for vertex in vertices:
					box = box.expand(vertex)
				payload["bounds"] = box
			if payload.has("bounds") and not _intersects_view(payload["bounds"], g.planes):
				continue
			for quad in metadata.size() / 3:
				if not await _budget(g):
					return false
				var points := _project_quad(g, vertices, quad * 4)
				if not points.is_empty():
					visible.append({"order": Vector4i(0 if payload["reflection"] else 1,
						metadata[quad * 3] + metadata[quad * 3 + 1], metadata[quad * 3], quad),
						"payload": payload, "first": quad * 4, "points": points})
	var liquid_keys := PackedInt64Array()
	liquid_keys.resize(visible.size())
	var liquids_keyed := visible.size() < (1 << KEY_INDEX_BITS)
	for i in visible.size():
		liquid_keys[i] = _liquid_key(visible[i])
		if liquid_keys[i] < 0:
			liquids_keyed = false
			break
	if liquids_keyed:
		if not await _sort_by_keys(g, visible, liquid_keys):
			return false
	elif not await _sort(g, visible, _liquid_precedes):
		return false
	# Do not merge liquid commands with a preceding terrain command even if
	# a future material cache shares a RID across those semantic passes.
	g.last_material = RID()
	var last_controlled := false
	for entry: Dictionary in visible:
		if not await _budget(g):
			return false
		var payload: Dictionary = entry["payload"]
		var arrays: Array = payload["arrays"]
		var first: int = entry["first"]
		var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
		var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var controlled := int(payload.get("material_id", -1)) == 13
		if controlled != last_controlled:
			g.last_material = RID()
			last_controlled = controlled
		var previous_count := g.items.size()
		var item := _command(g, payload["material"])
		if controlled and g.items.size() != previous_count:
			g.material_13_items.append(item)
		RenderingServer.canvas_item_add_triangle_array(item,
			QUAD_INDICES, entry["points"], colors.slice(first, first + 4),
			uvs.slice(first, first + 4))
		g.animated = true
	g.last_material = RID()
	return true



func _build_objects(g: Generation) -> bool:
	g.pre_object_items = g.items.size()
	var order := _object_order
	if _object_order_revision != g.revision:
		order = []
		for data: Dictionary in g.objects:
			for shadow: Dictionary in data["shadows"]:
				if not await _budget(g):
					return false
				order.append({"order": shadow["order"], "shadow": shadow, "data": data})
			for span: Dictionary in data["spans"]:
				if not await _budget(g):
					return false
				order.append({"order": span["order"], "span": span, "data": data})
		# Static entries carry no dynamic phase: _precedes reduces to the
		# (draw pass, cell order, chain order) triple with a stable tie.
		var object_keys := PackedInt64Array()
		object_keys.resize(order.size())
		var objects_keyed := order.size() < (1 << KEY_INDEX_BITS)
		for i in order.size():
			object_keys[i] = _object_key(order[i])
			if object_keys[i] < 0:
				objects_keyed = false
				break
		if objects_keyed:
			if not await _sort_by_keys(g, order, object_keys):
				return false
		elif not await _sort(g, order, _precedes):
			return false
		_object_order = order
		_object_order_revision = g.revision
	# Whole off-screen object sectors skip projection/submission. Their entries
	# still advance the same cell/gate bookkeeping, so material runs and actor
	# insertion gaps match a build that culled each entry individually.
	if g.object_bounds_supported:
		for data: Dictionary in g.objects:
			data["floor_visible"] = _object_data_visible(g, data)
	var last_cell := Vector2i(-1, -1)
	var last_gated := false
	for entry: Dictionary in order:
		if not await _budget(g):
			return false
		var entry_order: Vector3i = entry["order"]
		var cell := Vector2i(entry_order.x, entry_order.y)
		# A conditional span may share both cell and material with unrelated
		# geometry. End its run at either edge, even when it is initially hidden.
		var gated := entry.has("span") and int(entry["span"].get("trigger", 0)) >= 0
		if gated or last_gated:
			g.last_material = RID()
		last_gated = gated
		if cell != last_cell:
			# An actor may move into any visited cell without a static rebuild.
			# Keep its insertion gap even when adjacent cells share a material.
			g.last_material = RID()
			last_cell = cell
		if g.object_bounds_supported and not entry["data"].get("floor_visible", true):
			continue
		if entry.has("shadow"):
			_submit_shadow(g, entry["shadow"], _pack_order(entry["order"]))
			continue
		var span: Dictionary = entry["span"]
		var first_item := g.items.size()
		if not await _build_object_span(g, entry):
			return false
		if gated and g.items.size() > first_item:
			g.admission_slots.append({"span": span, "start": first_item, "end": g.items.size()})
	return true


## Conservative for the screen-only object tests: one box over every body
## vertex and shadow corner of the sector, against the margin-shifted SIDE
## planes only (object culling deliberately ignores depth/near/far).
func _object_data_visible(g: Generation, data: Dictionary) -> bool:
	if not data.has("view_bounds"):
		var vertices: PackedVector3Array = data["pos"]
		var box := AABB()
		var empty := true
		var points: Array[PackedVector3Array] = [vertices]
		for shadow: Dictionary in data["shadows"]:
			points.append(shadow["points"])
		for span: Dictionary in data["spans"]:
			if not span["shadow"].is_empty():
				points.append(span["shadow"]["points"])
		for list in points:
			for point in list:
				box = AABB(point, Vector3.ZERO) if empty else box.expand(point)
				empty = false
		data["view_bounds"] = box if not empty else null
	var bounds: Variant = data["view_bounds"]
	if bounds == null:
		return false
	var box: AABB = bounds
	var center := box.get_center()
	var half := box.size * 0.5
	var view_z := g.camera_transform.basis.z
	for plane in g.planes:
		if absf(plane.normal.dot(view_z)) >= 0.5:
			continue
		if plane.distance_to(center) > plane.normal.abs().dot(half):
			return false
	return true


func _build_object_span(g: Generation, entry: Dictionary) -> bool:
	var span: Dictionary = entry["span"]
	var packed := _pack_order(entry["order"])
	if not span["shadow"].is_empty():
		_submit_shadow(g, span["shadow"], packed)
	var data: Dictionary = entry["data"]
	var indices: PackedInt32Array = data["idx"]
	var vertices: PackedVector3Array = data["pos"]
	if g.object_bounds_supported:
		if not await _index_object_span(g, span, indices, vertices):
			return false
		# Attached and independent shadows keep their native position before
		# body culling. Hidden bodies use the same retained coverage as visible ones.
		if not _object_span_visible(g, span):
			return true
	var uvs: PackedVector2Array = data["uv"]
	var layers: PackedVector2Array = data["uv2"]
	var colors: PackedColorArray = data["animation"]
	# Composite tiles in one span keep their authored order. Submit each
	# contiguous material run once instead of copying a server command per tile.
	var batch_layer := -1
	var batch_points := PackedVector2Array()
	var batch_colors := PackedColorArray()
	var batch_uvs := PackedVector2Array()
	var batch_indices := PackedInt32Array()
	for index in range(span["start"], span["end"], 6):
		if not await _budget(g):
			return false
		var first := indices[index]
		var points := _project_quad(g, vertices, first)
		if points.is_empty():
			continue
		var layer := int(layers[first].x)
		if batch_layer != layer and not batch_points.is_empty():
			_submit_object_batch(g, data, batch_layer, packed,
				batch_indices, batch_points, batch_colors, batch_uvs)
			batch_indices.clear()
			batch_points.clear()
			batch_colors.clear()
			batch_uvs.clear()
		batch_layer = layer
		g.animated = g.animated or colors[first].r > 0.0 or colors[first].g > 0.0
		var offset := batch_points.size()
		batch_points.append_array(points)
		batch_colors.append_array(colors.slice(first, first + 4))
		batch_uvs.append_array(uvs.slice(first, first + 4))
		for vertex: int in QUAD_INDICES:
			batch_indices.append(offset + vertex)
	if not batch_points.is_empty():
		if span.has("armalion_light"): g.armalion_light_spans.append(span)
		if span.has("light"): g.light_spans.append(span)
		_submit_object_batch(g, data, batch_layer, packed,
			batch_indices, batch_points, batch_colors, batch_uvs)
	return true


func _submit_object_batch(g: Generation, data: Dictionary, layer: int, order: int,
		indices: PackedInt32Array, points: PackedVector2Array,
		colors: PackedColorArray, uvs: PackedVector2Array) -> void:
	var material: ShaderMaterial = data["materials"].get(layer)
	if material == null:
		material = ShaderMaterial.new()
		material.shader = OBJECT_SHADER
		if data.has("layer_arrays"):
			var atlas: Vector2i = data["layer_arrays"][layer]
			material.set_shader_parameter(&"tex", data["textures"][atlas.x])
			material.set_shader_parameter(&"layer", atlas.y)
			material.set_shader_parameter(&"armalion_capture_clock_ms", _armalion_capture_clock_ms)
		else:
			material.set_shader_parameter(&"tex", data["texture"])
			material.set_shader_parameter(&"layer", layer)
		data["materials"][layer] = material
	var item := _command(g, material)
	RenderingServer.canvas_item_add_triangle_array(item, indices, points, colors, uvs)
	g.order_max[g.items.size() - 1] = maxi(g.order_max[g.items.size() - 1], order)


## Apply complete current source admission only to this generation's isolated
## item ranges. Submission/readiness keeps geometry identity separate.
func _apply_admission(g: Generation) -> bool:
	if g.admission_revision == _admission_revision:
		return false
	for slot: Dictionary in g.admission_slots:
		var span: Dictionary = slot["span"]
		var admitted: bool
		if span.has("armalion_state"):
			var trigger: int = span["trigger"]
			admitted = _armalion_triggers != null and _armalion_triggers.has_trigger(trigger) \
				and _armalion_triggers.state(trigger) == span["armalion_state"]
		else:
			admitted = span["admitted"]
		for index in range(slot["start"], slot["end"]):
			RenderingServer.canvas_item_set_visible(g.items[index], admitted)
	for item in g.material_13_items:
		RenderingServer.canvas_item_set_visible(item, not _material_13_hidden)
	g.admission_revision = _admission_revision
	return true


func _rebuild_actor_order() -> void:
	_actor_order.clear()
	for actor: Dictionary in _actors.values():
		for phase: Vector3i in actor["phases"]:
			_actor_order.append({"order": Vector3i(phase.x, actor["cell"], -actor["sequence"]),
				"phase": 2 if phase.y < 0 else 1, "support": phase.y,
				"category": phase.z, "actor": actor})
	for effect: Dictionary in _native_corpse_fx.values():
		for phase: Vector3i in effect["phases"]:
			_actor_order.append({"order": Vector3i(phase.x, effect["cell"], -effect["sequence"]),
				"phase": 2 if phase.y < 0 else 1, "support": phase.y,
				"category": phase.z, "actor": effect, "kind": "native_corpse_fx"})
	_actor_order.sort_custom(_precedes)


## A changed placement serial need not change the composed order.
func _actor_submission_matches(pre_object_items: int) -> bool:
	if _actor_commands.size() != _actor_order.size() or _actor_commands.is_empty():
		return false
	for index in _actor_order.size():
		var next := _actor_order[index]
		var current := _actor_commands[index]
		if not is_same(next["actor"], current["actor"]) or next["phase"] != current["phase"] \
				or next["support"] != current["support"] or next["category"] != current["category"] \
				or _actor_draw_index(_pack_order(next["order"]), pre_object_items) != current["slot"]:
			return false
		var actor: Dictionary = next["actor"]
		if next.get("kind", "") == "native_corpse_fx":
			if current.has("additive_item") != (actor["effect"]["type"] in [802, 866]):
				return false
		elif current.has("loot_sparkle_item") != (_loot_sparkles.material != null \
				and is_instance_valid(actor["model"]) and actor["model"].has_meta(&"loot_sparkle_mesh")):
			return false
	for index in _actor_order.size():
		_actor_commands[index]["order"] = _actor_order[index]["order"]
	return true

func _submit_actor_commands(pre_object_items: int) -> void:
	if _actor_submission_matches(pre_object_items):
		return
	pick_revision += 1
	for rid: RID in _actor_items:
		RenderingServer.free_rid(rid)
	for rid: RID in _actor_groups:
		RenderingServer.free_rid(rid)
	_actor_groups.clear()
	_actor_items.clear()
	_actor_commands.clear()
	var group := RID()
	var last_slot := -1
	var child_index := 0
	for entry: Dictionary in _actor_order:
		var actor: Dictionary = entry["actor"]
		var key := _pack_order(entry["order"])
		# One subtree per static insertion gap. Its children preserve the full
		# native phase/category/placement stream without crossing a later
		# static item when a cell has arbitrarily many support-grid aliases.
		var slot := _actor_draw_index(key, pre_object_items)
		entry["slot"] = slot
		if slot != last_slot:
			group = RenderingServer.canvas_item_create()
			RenderingServer.canvas_item_set_parent(group, _displayed.root)
			RenderingServer.canvas_item_set_draw_index(group, slot)
			_actor_groups.append(group)
			last_slot = slot
			child_index = 0
		if entry.get("kind", "") == "native_corpse_fx":
			var item := RenderingServer.canvas_item_create()
			RenderingServer.canvas_item_set_parent(item, group)
			RenderingServer.canvas_item_set_draw_index(item, child_index)
			child_index += 1
			entry["item"] = item
			_actor_items[item] = entry
			if actor["effect"]["type"] in [802, 866, 887]:
				var additive := RenderingServer.canvas_item_create()
				RenderingServer.canvas_item_set_parent(additive, group)
				RenderingServer.canvas_item_set_draw_index(additive, child_index)
				child_index += 1
				entry["additive_item"] = additive
				_actor_items[additive] = entry
			_actor_commands.append(entry)
			continue
		if actor["shadow_material"] == null:
			var shadow_material := ShaderMaterial.new()
			shadow_material.shader = ACTOR_SHADOW_SHADER
			actor["shadow_material"] = shadow_material
		var shadow_item := _new_item(actor["shadow_material"], child_index, group)
		var item := _new_item(actor["material"], child_index + 1, group)
		child_index += 2
		entry["shadow_item"] = shadow_item
		entry["item"] = item
		_actor_items[shadow_item] = entry
		_actor_items[item] = entry
		if _loot_sparkles.material != null and is_instance_valid(actor["model"]) \
				and actor["model"].has_meta(&"loot_sparkle_mesh"):
			var sparkles := _new_item(_loot_sparkles.material, child_index, group)
			child_index += 1
			entry["loot_sparkle_item"] = sparkles
			_actor_items[sparkles] = entry
		_actor_commands.append(entry)


## order Vector3i (pass, cell, chain) packed into one comparable int64.
static func _pack_order(order: Vector3i) -> int:
	return (clampi(order.x, 0, 7) << 54) | (clampi(order.y, 0, 1 << 26) << 14) \
		| clampi(order.z + (1 << 13), 0, (1 << 14) - 1)


## The draw index just after the last static item this actor belongs behind.
## Static items occupy the top of each ACTOR_INDEX_STRIDE gap; the actor takes
## slots just below the first item whose max key exceeds its own. Only OBJECT
## items are searched -- the sentinel-filled ground/masked entries before
## pre_object_items would otherwise advance the cursor past object item 0 and
## draw the actor over statics it belongs behind.
func _actor_draw_index(key: int, pre_object_items: int) -> int:
	# Static chains precede dynamic phases at the same visited cell. The
	# actor's negative placement serial orders actors, not static membership.
	key |= (1 << 14) - 1
	var lo := pre_object_items
	var hi := _static_order_max.size()
	while lo < hi:
		var mid := (lo + hi) >> 1
		if _static_order_max[mid] <= key:
			lo = mid + 1
		else:
			hi = mid
	return (lo + 1) * ACTOR_INDEX_STRIDE - 3

## Object items start after the ground/masked items the last full rebuild
## created; that count is the actor draw-index base.
func pre_object_items_for_actors() -> int:
	return _pre_object_items


## An actor order change alone (walking) resubmits just the actor items --
## the cached static commands stay untouched.
func _refresh_actor_order(rect: Rect2) -> bool:
	if _actor_order_dirty:
		_rebuild_actor_order()
		_submit_actor_commands(_pre_object_items)
		_actor_order_dirty = false
	return _refresh_actor_commands(rect)


## Only live actor commands change on an idle camera. Cached static commands,
## atlases and materials stay intact while skeletal targets update on the GPU.
func _refresh_actor_commands(rect: Rect2) -> bool:
	var active := false
	var scale := Vector2(_target.size) / rect.size
	var sparkle_ms := Time.get_ticks_msec()
	for entry: Dictionary in _actor_commands:
		var actor: Dictionary = entry["actor"]
		var item: RID = entry["item"]
		if entry.get("kind", "") == "native_corpse_fx":
			# Frozen displayed generation projection PLUS that generation's
			# ordinary root pan. Unlike actor crops, do not cancel the pan.
			RenderingServer.canvas_item_set_transform(item, Transform2D.IDENTITY)
			var project := Callable(self, "_project_native_corpse_fx").bind(actor["to_port"])
			var result: Dictionary = actor["draw"].call(item, actor["effect"], project, entry["additive_item"]) \
				if entry.has("additive_item") else actor["draw"].call(item, actor["effect"], project)
			if result.get("ok") != true:
				native_corpse_fx_error = str(result.get("error", "native corpse painter did not accept its actual slot"))
			else:
				active = true
			continue
		var shadow_item: RID = entry["shadow_item"]
		# Actor crops/shadows are projected with the current camera, unlike
		# static commands. Cancel the cached canvas's pan for these siblings.
		var screen_transform := Transform2D(0.0, -_canvas.position)
		RenderingServer.canvas_item_set_transform(item, screen_transform)
		RenderingServer.canvas_item_set_transform(shadow_item, screen_transform)
		RenderingServer.canvas_item_clear(item)
		RenderingServer.canvas_item_clear(shadow_item)
		var sparkle_item: RID = entry.get("loot_sparkle_item", RID())
		if sparkle_item.is_valid():
			RenderingServer.canvas_item_clear(sparkle_item)
		var ring_item: RID = entry.get("ring_item", RID())
		if ring_item.is_valid():
			RenderingServer.canvas_item_clear(ring_item)
		if not is_instance_valid(actor["model"]) or not is_instance_valid(actor["capture"]):
			continue
		var model: Node3D = actor["model"]
		if not model.is_inside_tree() or not model.is_visible_in_tree() \
				or not actor["capture"].is_visible_in_tree():
			continue
		var model_id := model.get_instance_id()
		if enemy_rings.has(model_id) and (_ring_fill != null or _ring_border != null):
			if not ring_item.is_valid():
				ring_item = RenderingServer.canvas_item_create()
				# The ordinary LGP world binds both 80FF4B4 symbols with GL_NEAREST.
				RenderingServer.canvas_item_set_default_texture_filter(ring_item,
					RenderingServer.CANVAS_ITEM_TEXTURE_FILTER_NEAREST)
				RenderingServer.canvas_item_set_parent(ring_item, shadow_item)
				# 82E18D2 submits the symbols before 8161D48 (shadow) and the body.
				RenderingServer.canvas_item_set_draw_behind_parent(ring_item, true)
				entry["ring_item"] = ring_item
				_actor_items[ring_item] = entry
			_submit_enemy_ring(ring_item, model.global_position, enemy_rings[model_id], rect, scale)
			active = true
		if model.has_method("blob_shadow"):
			var shadow = model.blob_shadow()
			if is_instance_valid(shadow) and shadow.visible:
				if actor["shadow_texture"] != shadow.shadow_texture:
					actor["shadow_texture"] = shadow.shadow_texture
					actor["shadow_material"].set_shader_parameter(&"shadow_texture", shadow.shadow_texture)
				for draw in 5:
					if draw == 0 and not shadow.root_present:
						continue
					var points := PackedVector2Array()
					points.resize(4)
					for corner in 4:
						var x: float = -shadow.half_sizes[draw] if corner < 2 else shadow.half_sizes[draw]
						var y: float = -shadow.half_sizes[draw] if corner % 2 == 0 else shadow.half_sizes[draw]
						var position: Vector3 = shadow.world_origin + shadow.retail_to_port * (shadow.centers[draw] + Vector3(x, y, 0))
						points[corner] = (_camera.unproject_position(position) - rect.position) * scale
					var bounds := Rect2(points[0], Vector2.ZERO)
					for corner in range(1, 4):
						bounds = bounds.expand(points[corner])
					if not bounds.intersects(Rect2(Vector2.ZERO, Vector2(_target.size))):
						continue
					active = true
					RenderingServer.canvas_item_add_triangle_array(shadow_item, SHADOW_INDICES,
						points, PackedColorArray([Color.WHITE]),
						PackedVector2Array([Vector2(0, 1), Vector2(0, 0), Vector2(1, 1), Vector2(1, 0)]))
		var target_rect: Rect2i = actor["rect"]
		if target_rect.has_area():
			var screen_rect := Rect2((Vector2(target_rect.position) - rect.position) * scale,
				Vector2(target_rect.size) * scale)
			RenderingServer.canvas_item_add_texture_rect(item, screen_rect,
				actor["capture"].texture().get_rid())
			if sparkle_item.is_valid():
				RenderingServer.canvas_item_set_transform(sparkle_item, screen_transform)
				_loot_sparkles.submit(sparkle_item, _camera, rect, scale,
					model.get_meta(&"loot_sparkle_mesh"), model.get_meta(&"loot_sparkle_reference"), sparkle_ms)
				active = true
	return active


func _submit_enemy_ring(item: RID, ground: Vector3, ring: Dictionary, rect: Rect2, scale: Vector2) -> void:
	var radius: float = ring["radius"]
	var center := (_camera.unproject_position(ground) - rect.position) * scale
	var x := (_camera.unproject_position(ground + radius * _ring_basis.x) - rect.position) * scale - center
	var y := (_camera.unproject_position(ground - radius * _ring_basis.y) - rect.position) * scale - center
	if absf(x.cross(y)) <= 0.01: return
	var tint: Color = ring["tint"]
	var fraction: float = ring["fraction"]
	if _ring_fill != null and fraction > 0.0:
		_submit_ring_polygon(item, _ring_fill, tint, fraction, center, x, y)
	if _ring_border != null:
		_submit_ring_polygon(item, _ring_border, Color(1, 0, 0, tint.a), 1.0, center, x, y)


static func _submit_ring_polygon(item: RID, texture: Texture2D, tint: Color,
		fraction: float, center: Vector2, x: Vector2, y: Vector2) -> void:
	var uv: PackedVector2Array
	if fraction == 1.0:
		uv = PackedVector2Array([Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.DOWN])
	else:
		uv = PackedVector2Array([Vector2(0.5, 0.5), Vector2(0.5, 0.0)])
		var sweep := fraction * TAU
		for step in range(1, 8):
			var angle := step * PI / 4.0
			if angle >= sweep: break
			uv.append(_ring_edge_uv(angle))
		uv.append(_ring_edge_uv(sweep))
	var points := PackedVector2Array()
	points.resize(uv.size())
	for i in uv.size():
		points[i] = center + x * (2.0 * uv[i].x - 1.0) + y * (2.0 * uv[i].y - 1.0)
	RenderingServer.canvas_item_add_polygon(item, points, PackedColorArray([tint]), uv, texture.get_rid())


static func _ring_edge_uv(angle: float) -> Vector2:
	var direction := Vector2(sin(angle), -cos(angle))
	return Vector2(0.5, 0.5) + direction * (0.5 / maxf(absf(direction.x), absf(direction.y)))


## Geometry arrays and span ranges are immutable after set_objects; only raw
## admission mutates. Keep exact extrema on that span across pan/admission
## generations, not on a revision-specific sorted-order wrapper. Computing
## bounds retains the same per-quad yield/cancellation granularity as drawing.
func _index_object_span(g: Generation, span: Dictionary,
		indices: PackedInt32Array, vertices: PackedVector3Array) -> bool:
	if span.has("bounds_min"):
		return true
	var lo := vertices[indices[span["start"]]]
	var hi := lo
	for index in range(span["start"], span["end"], 6):
		if not await _budget(g):
			return false
		var first := indices[index]
		for corner in 4:
			var point := vertices[first + corner]
			lo = lo.min(point)
			hi = hi.max(point)
	# Store min/max directly: rebuilding max as AABB.position + size can round
	# inward. No partial cache escapes an interrupted/cancelled index operation.
	span["bounds_min"] = lo
	span["bounds_max"] = hi
	return true


## This is a conservative SCREEN envelope, never a camera frustum/near/far
## test: _project_quad intentionally projects geometry at any depth. Under
## the supported projection, each screen axis is monotone in one camera-local
## coordinate. Its two world-box support corners bound every span vertex,
## using the identical g.project multiply/add/divide arithmetic (no composed
## matrix, centre/half-extent approximation or fitted numerical padding).
## Strict separation retains touching/degenerate/uncertain envelopes; every
## surviving quad still goes through the unchanged exact 2D rejection.
func _object_span_visible(g: Generation, span: Dictionary) -> bool:
	if not g.object_bounds_supported:
		return true
	var lo: Vector3 = span["bounds_min"]
	var hi: Vector3 = span["bounds_max"]
	var b := g.inverse_camera.basis
	var xlo := Vector3(lo.x if b.x.x >= 0.0 else hi.x,
		lo.y if b.y.x >= 0.0 else hi.y, lo.z if b.z.x >= 0.0 else hi.z)
	var xhi := Vector3(hi.x if b.x.x >= 0.0 else lo.x,
		hi.y if b.y.x >= 0.0 else lo.y, hi.z if b.z.x >= 0.0 else lo.z)
	var ylo := Vector3(lo.x if b.x.y >= 0.0 else hi.x,
		lo.y if b.y.y >= 0.0 else hi.y, lo.z if b.z.y >= 0.0 else hi.z)
	var yhi := Vector3(hi.x if b.x.y >= 0.0 else lo.x,
		hi.y if b.y.y >= 0.0 else lo.y, hi.z if b.z.y >= 0.0 else lo.z)
	var pxlo := g.project(xlo)
	var pxhi := g.project(xhi)
	# Axis-aligned camera support corners coincide: reuse their projections.
	var pylo := pxlo.y
	var pyhi := pxhi.y
	if ylo != xlo:
		pylo = pxhi.y if ylo == xhi else g.project(ylo).y
	if yhi != xhi:
		pyhi = pxlo.y if yhi == xlo else g.project(yhi).y
	var a := Vector2(pxlo.x, pylo)
	var z := Vector2(pxhi.x, pyhi)
	if not a.is_finite() or not z.is_finite():
		return true
	return not (maxf(a.x, z.x) < -PAN_MARGIN \
		or minf(a.x, z.x) > float(g.size.x) + PAN_MARGIN \
		or maxf(a.y, z.y) < -PAN_MARGIN \
		or minf(a.y, z.y) > float(g.size.y) + PAN_MARGIN)


func _submit_shadow(g: Generation, shadow: Dictionary, order: int) -> void:
	if g.shadow_material == null:
		return
	var points := _project_quad(g, shadow["points"], 0)
	if points.is_empty():
		return
	# ponytail: current world is daylight. Native's solar clock changes shadow
	# transparency (environment +77188); there is no solar-clock input here yet.
	# Daylight's observed zero transparency means white diffuse, not a fitted alpha.
	RenderingServer.canvas_item_add_triangle_array(_command(g, g.shadow_material),
		SHADOW_INDICES, points, PackedColorArray([Color.WHITE]), shadow["uv"])
	g.order_max[g.items.size() - 1] = maxi(g.order_max[g.items.size() - 1], order)


func _project_quad(g: Generation, vertices: PackedVector3Array, first: int) -> PackedVector2Array:
	var points := PackedVector2Array()
	points.resize(4)
	for corner in 4:
		points[corner] = g.project(vertices[first + corner])
	var bounds := Rect2(points[0], Vector2.ZERO)
	for corner in range(1, 4):
		bounds = bounds.expand(points[corner])
	if not bounds.intersects(Rect2(Vector2.ZERO, Vector2(g.size)).grow(PAN_MARGIN)):
		return PackedVector2Array()
	return points


func _command(g: Generation, material: ShaderMaterial) -> RID:
	var material_rid := material.get_rid()
	if g.items.is_empty() or material_rid != g.last_material:
		# Static items occupy i * ACTOR_INDEX_STRIDE so actor items can slot
		# into the gaps without renumbering the statics.
		var item := RenderingServer.canvas_item_create()
		RenderingServer.canvas_item_set_parent(item, g.root)
		RenderingServer.canvas_item_set_draw_index(item, (g.items.size() + 1) * ACTOR_INDEX_STRIDE - 1)
		RenderingServer.canvas_item_set_material(item, material_rid)
		g.items.append(item)
		g.order_max.append(-1)
		g.last_material = material_rid
	return g.items[-1]


## Actor children stay in their static insertion subtree and are freed
## individually before its group RID.
func _new_item(material: ShaderMaterial, draw_index: int, parent: RID) -> RID:
	var item := RenderingServer.canvas_item_create()
	RenderingServer.canvas_item_set_parent(item, parent)
	RenderingServer.canvas_item_set_draw_index(item, draw_index)
	RenderingServer.canvas_item_set_material(item, material.get_rid())
	return item


func _intersects_view(box: AABB, planes: Array[Plane]) -> bool:
	var center := box.get_center()
	var half := box.size * 0.5
	for plane in planes:
		if plane.distance_to(center) > plane.normal.abs().dot(half):
			return false
	return true


## Terrain layers are packed into the vertex alpha (floor_canvas.gdshader).
const LAYER_STRIDE := 4096

func _submit_quad(g: Generation, data: SectorData, ref: int) -> void:
	var surface := ref & 1
	var first := (ref >> 1) * 4
	var arrays: Array = data.surfaces[surface]
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var layers: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
	var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var custom := PackedFloat32Array()
	var mask := -1
	if surface == 1:
		custom = arrays[Mesh.ARRAY_CUSTOM0]
		mask = int(custom[first * 4 + 2])
	var art := int(layers[first].x)
	if art < 0 or art >= LAYER_STRIDE or mask + 1 >= LAYER_STRIDE:
		push_error("FloorView: terrain layer %d/%d exceeds the packed vertex range" % [art, mask])
		return
	var packed := float(art * LAYER_STRIDE + mask + 1)
	if data.ground_material == null:
		data.ground_material = ShaderMaterial.new()
		data.ground_material.shader = CANVAS_SHADER
		data.ground_material.set_shader_parameter(&"tex", data.texture)
	if g.ground_material != data.ground_material:
		_flush_ground(g)
		g.ground_material = data.ground_material
	var offset := g.ground_points.size()
	for corner in 4:
		var vertex := first + corner
		g.ground_points.append(g.project(vertices[vertex]))
		var mask_uv := Vector2.ZERO
		if surface == 1:
			mask_uv = Vector2(custom[vertex * 4], custom[vertex * 4 + 1])
		g.ground_colors.append(Color(colors[vertex].r, mask_uv.x, mask_uv.y, packed))
		g.ground_uvs.append(uvs[vertex])
	for index: int in QUAD_INDICES:
		g.ground_indices.append(offset + index)


func _flush_ground(g: Generation) -> void:
	if g.ground_points.is_empty():
		return
	RenderingServer.canvas_item_add_triangle_array(_command(g, g.ground_material), g.ground_indices,
		g.ground_points, g.ground_colors, g.ground_uvs)
	g.ground_points = PackedVector2Array()
	g.ground_colors = PackedColorArray()
	g.ground_uvs = PackedVector2Array()
	g.ground_indices = PackedInt32Array()


func _free_commands() -> void:
	pick_revision += 1
	_cancel_build()
	for rid: RID in _actor_items:
		RenderingServer.free_rid(rid)
	for rid: RID in _actor_groups:
		RenderingServer.free_rid(rid)
	_actor_groups.clear()
	_actor_items.clear()
	_actor_commands.clear()
	_actor_order.clear()
	_actor_order_dirty = true
	_object_order = []
	_object_order_revision = -1
	_motion_anchor = Vector2(NAN, NAN)
	if _displayed != null:
		_retired.append(_displayed)
	_displayed = null
	_rendered = null
	_items = []
	_static_order_max = PackedInt64Array()
	_pre_object_items = -1
	# Explicit clear/tree exit has no future frame in which to finish releasing
	# raw RIDs. Streaming replacement/removal instead uses _retire_slice().
	for g in _retired:
		for item in g.items:
			RenderingServer.free_rid(item)
		RenderingServer.free_rid(g.root)
	_retired.clear()


func _release_output() -> void:
	if _target != null:
		_bind_actor_render_parents(RID())
	_free_commands()
	if is_instance_valid(_plane):
		_plane.free()
	_plane = null
	_quad = null
	_display_material = null
	_sky = Vector4.INF
	if is_instance_valid(_target):
		_target.free()
	_target = null
	_canvas = null


func _enter_tree() -> void:
	# Tree exit retains our child target. Its reactivation dirties sorting just
	# as creation does, so restore this dependency before the next actual draw.
	if _target != null:
		_bind_actor_render_parents(_target.get_viewport_rid())
	if not RenderingServer.frame_pre_draw.is_connected(sync):
		RenderingServer.frame_pre_draw.connect(sync)
	if not RenderingServer.frame_post_draw.is_connected(_on_frame_post_draw):
		RenderingServer.frame_post_draw.connect(_on_frame_post_draw)
	_last_slice_frame = -1
	_dirty = true


func _exit_tree() -> void:
	_bind_actor_render_parents(RID())
	if RenderingServer.frame_pre_draw.is_connected(sync):
		RenderingServer.frame_pre_draw.disconnect(sync)
	if RenderingServer.frame_post_draw.is_connected(_on_frame_post_draw):
		RenderingServer.frame_post_draw.disconnect(_on_frame_post_draw)
	# The child Nodes own their viewport/mesh RIDs and free those with the tree.
	# Raw canvas RIDs are ours. Free now, also making removal/re-entry safe.
	_free_commands()
	if is_instance_valid(_target):
		_target.render_target_update_mode = SubViewport.UPDATE_DISABLED
	if is_instance_valid(_plane):
		_plane.hide()
	_dirty = true
