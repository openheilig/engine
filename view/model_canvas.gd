extends Node3D
## One model subtree, one private depth/color target, one screen-space rectangle.
## Add beside the model, then capture(). Call sync() at frame_pre_draw, after
## skeleton_updated and BoneAttachment3D have finished, not from _process.
## The returned rectangle is in the source viewport's logical pixel coordinates;
## texture() is its premultiplied-alpha ViewportTexture, never a CPU image.
## Materials are deliberately unchanged: isolation does not override a material
## that explicitly disables depth testing/writes. Layer 20 is reserved for blobs.

const ActorBlobShadow := preload("res://view/actor_blob_shadow.gd")
const ModelColor := preload("res://view/native_model_color.gd")
const MobileModelColor := preload("res://view/native_model_color_mobile.gd")
const ENCODED_PARAMETER := &"native_encoded_target"
const SHADOW_LAYER := 1 << 19
const RASTER_MARGIN := 2.0
const CROP_QUANTUM := 8
const IDLE_SIZE := Vector2i(2, 2)


class PoseCache:
	extends RefCounted
	var skeleton: Skeleton3D
	var poses: Array[Transform3D] = []
	var revision := 0

	func _init(node: Skeleton3D) -> void:
		skeleton = node
		skeleton.skeleton_updated.connect(sample)
		skeleton.bone_list_changed.connect(bones_changed)
		sample()

	func bones_changed() -> void:
		revision += 1

	func sample() -> void:
		var count := skeleton.get_bone_count()
		if poses.size() != count:
			poses.resize(count)
		# Godot restores pre-modifier poses AFTER skeleton_updated. Keep exactly
		# the palette used for the skin, including RigPlacement's world offset.
		for bone in count:
			poses[bone] = skeleton.get_bone_global_pose(bone)

	func dispose() -> void:
		if is_instance_valid(skeleton):
			skeleton.skeleton_updated.disconnect(sample)
			skeleton.bone_list_changed.disconnect(bones_changed)


const SOURCE_SKIN_BOUNDS := &"source_skin_bounds"


## ModelView's surfaces share vertex and bind arrays. Retain only the bounds,
## not a second copy of the source arrays or a dependency on GPU readback.
class SkinBounds:
	extends RefCounted
	var rigid := AABB()
	var has_rigid := false
	var boxes: Array[AABB] = []
	var used := PackedByteArray()
	var sum_min := 1.0
	var sum_max := 1.0

	func _init(count: int) -> void:
		boxes.resize(count)
		used.resize(count)

	func include_surface(arrays: Array, slots: int, encode_weights: bool) -> bool:
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		if arrays[Mesh.ARRAY_BONES] == null or arrays[Mesh.ARRAY_WEIGHTS] == null:
			for vertex in vertices:
				if not vertex.is_finite():
					return false
				rigid = rigid.expand(vertex) if has_rigid else AABB(vertex, Vector3.ZERO)
				has_rigid = true
			return true
		var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
		if bones.size() != vertices.size() * slots or weights.size() != bones.size():
			return false
		var f32 := PackedFloat32Array([0.0])
		var index := 0
		for vertex in vertices:
			if not vertex.is_finite():
				return false
			var weight_sum := 0.0
			for slot in slots:
				var weight := weights[index]
				var bind := bones[index]
				index += 1
				if not is_finite(weight) or weight < 0.0:
					return false
				if weight == 0.0:
					continue
				if encode_weights:
					# RenderingServer 4.7 stores float32 weights as UNORM16.
					f32[0] = weight * 65535.0
					f32[0] = float(int(minf(f32[0], 65535.0))) / 65535.0
					weight = f32[0]
					if weight == 0.0:
						continue
				if bind < 0 or bind >= boxes.size():
					return false
				weight_sum += weight
				boxes[bind] = boxes[bind].expand(vertex) if used[bind] else AABB(vertex, Vector3.ZERO)
				used[bind] = 1
			sum_min = minf(sum_min, weight_sum)
			sum_max = maxf(sum_max, weight_sum)
		return true


static func seed_skin_bounds(mesh: ArrayMesh, arrays: Array, bind_count: int, slots: int) -> void:
	var bounds := SkinBounds.new(bind_count)
	if bounds.include_surface(arrays, slots, true):
		mesh.set_meta(SOURCE_SKIN_BOUNDS, bounds)
		mesh.changed.connect(mesh.remove_meta.bind(SOURCE_SKIN_BOUNDS), CONNECT_ONE_SHOT)


class MeshBounds:
	extends RefCounted
	var node: MeshInstance3D
	var mesh: Mesh
	var skin: Skin
	var pose: PoseCache
	var revision := -1
	var dirty := true
	var valid := false
	var rigid := AABB()
	var has_rigid := false
	var geometry: SkinBounds
	var bind_bones := PackedInt32Array()
	var bind_poses: Array[Transform3D] = []
	var used_binds := PackedInt32Array()
	var current := AABB()
	var has_current := false

	func _init(instance: MeshInstance3D) -> void:
		node = instance

	func invalidate() -> void:
		dirty = true

	func dispose() -> void:
		if mesh != null:
			mesh.changed.disconnect(invalidate)
		if skin != null:
			skin.changed.disconnect(invalidate)
		mesh = null
		skin = null
		pose = null

	func refresh(palette: PoseCache) -> void:
		var reference := node.get_skin_reference()
		var next_skin: Skin = reference.get_skin() if reference != null else null
		if mesh != node.mesh or skin != next_skin or pose != palette:
			dispose()
			mesh = node.mesh
			skin = next_skin
			pose = palette
			if mesh != null:
				mesh.changed.connect(invalidate)
			if skin != null:
				skin.changed.connect(invalidate)
			dirty = true
		if pose != null and revision != pose.revision:
			dirty = true
		if dirty:
			_rebuild()

	func _rebuild() -> void:
		dirty = false
		valid = false
		has_rigid = false
		geometry = null
		bind_bones.clear()
		bind_poses.clear()
		used_binds.clear()
		if mesh == null:
			return
		if pose == null or skin == null or skin.get_bind_count() == 0:
			rigid = mesh.get_aabb()
			has_rigid = rigid.position.is_finite() and rigid.size.is_finite()
			valid = has_rigid
			return
		revision = pose.revision
		var count := skin.get_bind_count()
		var seeded: SkinBounds = mesh.get_meta(SOURCE_SKIN_BOUNDS) if mesh.has_meta(SOURCE_SKIN_BOUNDS) else null
		if seeded != null and seeded.boxes.size() == count:
			geometry = seeded
		else:
			geometry = SkinBounds.new(count)
			for surface in mesh.get_surface_count():
				var arrays := mesh.surface_get_arrays(surface)
				var slots := 8 if mesh.surface_get_format(surface) & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS else 4
				if arrays.size() != Mesh.ARRAY_MAX or not geometry.include_surface(arrays, slots, false):
					push_error("ModelCanvas: invalid surface data on %s" % node.name)
					return
		rigid = geometry.rigid
		has_rigid = geometry.has_rigid
		bind_bones.resize(count)
		bind_poses.resize(count)
		var bone_count := pose.skeleton.get_bone_count()
		for bind in count:
			var bone_name := skin.get_bind_name(bind)
			var bone := pose.skeleton.find_bone(bone_name) if not bone_name.is_empty() \
				else skin.get_bind_bone(bind)
			if bone < 0 or bone >= bone_count:
				push_error("ModelCanvas: invalid skin bind on %s" % node.name)
				return
			bind_bones[bind] = bone
			bind_poses[bind] = skin.get_bind_pose(bind)
		# Bind remaps belong to each live Skin (including worn items and shadow twins).
		for bind in count:
			if geometry.used[bind]:
				used_binds.append(bind)
		valid = true

	func update_bounds() -> bool:
		has_current = false
		if not valid:
			return false
		var transforms: Array[Transform3D] = []
		if pose != null:
			transforms = pose.poses
			if pose.skeleton.has_meta(&"affine_global_poses"):
				transforms = pose.skeleton.get_meta(&"affine_global_poses")
		for bind in used_binds:
			var bone := bind_bones[bind]
			if bone >= transforms.size():
				return false
			# This runtime uploads the complete global pose times the bind pose.
			var transform := transforms[bone] * bind_poses[bind]
			var box: AABB = transform * geometry.boxes[bind]
			if not box.position.is_finite() or not box.size.is_finite():
				return false
			current = current.merge(box) if has_current else box
			has_current = true
		if has_current:
			# Positive normalized weights are a convex combination of these boxes.
			# Also cover the actual weight sums after GPU-format quantization;
			# do not silently assume that four/eight stored weights sum to one.
			var low := Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * geometry.sum_min), Vector3.ZERO)
			var high := Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * geometry.sum_max), Vector3.ZERO)
			current = (low * current).merge(high * current)
		elif geometry != null and geometry.sum_min == 0.0:
			current = AABB(Vector3.ZERO, Vector3.ZERO)
			has_current = true
		if has_rigid:
			current = current.merge(rigid) if has_current else rigid
			has_current = true
		if node.custom_aabb != AABB():
			current = current.merge(node.custom_aabb) if has_current else node.custom_aabb
			has_current = true
		if has_current and node.extra_cull_margin > 0.0:
			current = current.grow(node.extra_cull_margin)
		return has_current and current.position.is_finite() and current.size.is_finite()


var _model: Node3D
var _viewport: SubViewport
var _stage: Node3D
var _camera: Camera3D
var _active := true
var _color_encode: CompositorEffect
var _color_decode: CompositorEffect
var _requested_render_parent := RID()
var _watched: Dictionary[int, Node] = {}
var _poses: Dictionary[int, PoseCache] = {}
var _meshes: Dictionary[int, MeshBounds] = {}
## Published projection bounds for input; never the alpha crop/raster margin.
var _pick_bounds := Rect2i()


func capture(model: Node3D) -> void:
	if _model == model:
		return
	assert(_model == null, "ModelCanvas owns exactly one model")
	assert(is_inside_tree() and model.is_inside_tree(), "Add wrapper and model before capture")
	assert(get_parent() == model.get_parent(), "ModelCanvas must be added beside its model")
	if _model != null or not is_inside_tree() or not model.is_inside_tree() \
			or get_parent() != model.get_parent():
		return
	# The viewport breaks Node3D transform inheritance. Recreate the old parent
	# coordinate system INSIDE it rather than baking placement into the rig.
	transform = Transform3D.IDENTITY
	_viewport = SubViewport.new()
	_viewport.name = "ModelTarget"
	_viewport.size = IDLE_SIZE
	_viewport.own_world_3d = true
	_viewport.transparent_bg = true
	_viewport.gui_disable_input = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_viewport.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	_viewport.tree_entered.connect(_restore_render_parent)
	add_child(_viewport)
	_stage = Node3D.new()
	_stage.name = "ModelSpace"
	_viewport.add_child(_stage)
	_stage.transform = global_transform
	_camera = Camera3D.new()
	_camera.name = "CropCamera"
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	if RenderingServer.get_rendering_device() != null:
		if RenderingServer.get_current_rendering_method() == "mobile":
			# Force full alpha and a linear presentation transfer for this private
			# target only. The raster passes produce the native encoded values.
			_viewport.use_hdr_2d = true
			_color_encode = MobileModelColor.new()
			_color_decode = MobileModelColor.new(true)
		else:
			_color_encode = ModelColor.new()
			_color_decode = ModelColor.new(true)
		var compositor := Compositor.new()
		compositor.compositor_effects = [_color_encode, _color_decode]
		_camera.compositor = compositor
	_viewport.add_child(_camera)
	_model = model
	model.reparent(_stage, false)
	_watch_subtree(model)
	_camera.make_current()


func sync(camera: Camera3D) -> Rect2i:
	if not _active or not is_inside_tree() or not is_instance_valid(_model) \
			or not _model.is_inside_tree() or not is_visible_in_tree() \
			or not _model.is_visible_in_tree() or not is_instance_valid(camera) \
			or not camera.is_inside_tree() or camera.projection != Camera3D.PROJECTION_ORTHOGONAL:
		return _disable()
	if not color_ready():
		return _disable()
	_stage.transform = global_transform
	var viewport_size := Vector2i(camera.get_viewport().get_visible_rect().size)
	if viewport_size.x < 2 or viewport_size.y < 2:
		return _disable()
	var camera_transform := camera.get_camera_transform()
	if not camera_transform.is_finite() or is_zero_approx(camera_transform.basis.determinant()):
		return _disable()
	var world_to_camera := camera_transform.affine_inverse()
	var view_bounds := AABB()
	var has_bounds := false
	var effect_bounds := AABB()
	var has_effect := false
	var mask := camera.cull_mask & ~SHADOW_LAYER
	for id in _meshes:
		var bounds := _meshes[id]
		var mesh := bounds.node
		if not mesh.is_visible_in_tree() or mesh.mesh == null or not (mesh.layers & mask):
			continue
		var skeleton := mesh.get_node_or_null(mesh.skeleton) as Skeleton3D \
			if not mesh.skeleton.is_empty() else null
		var palette: PoseCache = _poses.get(skeleton.get_instance_id()) if skeleton != null else null
		bounds.refresh(palette)
		if not bounds.update_bounds() or not mesh.global_transform.is_finite():
			return _disable()
		var shadow: Variant = mesh.get_meta(&"projected_shadow_xform") \
			if mesh.has_meta(&"projected_shadow_xform") else null
		var box: AABB = (world_to_camera * mesh.global_transform) * bounds.current
		if shadow is Transform3D:
			box = (world_to_camera * (shadow as Transform3D) * mesh.global_transform) * bounds.current
		if not box.position.is_finite() or not box.size.is_finite():
			return _disable()
		if shadow is Transform3D or mesh.has_meta(&"wing_glint"):
			# Shadows and billboards widen the crop, never the pick rectangle.
			effect_bounds = effect_bounds.merge(box) if has_effect else box
			has_effect = true
			continue
		view_bounds = view_bounds.merge(box) if has_bounds else box
		has_bounds = true
	if not has_bounds or view_bounds.position.z > -camera.near or view_bounds.end.z < -camera.far:
		return _disable()
	var projection := camera.get_camera_projection()
	if not is_finite(projection.x.x) or not is_finite(projection.y.y) \
			or projection.x.x <= 0.0 or projection.y.y <= 0.0:
		return _disable()
	var size_px := Vector2(viewport_size)
	var lo := Vector2((view_bounds.position.x * projection.x.x + projection.w.x + 1.0) * 0.5 * size_px.x,
		(1.0 - view_bounds.end.y * projection.y.y - projection.w.y) * 0.5 * size_px.y)
	var hi := Vector2((view_bounds.end.x * projection.x.x + projection.w.x + 1.0) * 0.5 * size_px.x,
		(1.0 - view_bounds.position.y * projection.y.y - projection.w.y) * 0.5 * size_px.y)
	if not lo.is_finite() or not hi.is_finite():
		return _disable()
	var pick_lo := Vector2i(int(lo.x), int(lo.y))
	var pick_size := Vector2i(int(hi.x) - pick_lo.x, int(hi.y) - pick_lo.y)
	for axis in 2:
		if pick_size[axis] <= 34:
			pick_lo[axis] += pick_size[axis] / 2 - 17
			pick_size[axis] = 35
	_pick_bounds = Rect2i(pick_lo, pick_size)
	if has_effect:
		var crop := view_bounds.merge(effect_bounds)
		lo = Vector2((crop.position.x * projection.x.x + projection.w.x + 1.0) * 0.5 * size_px.x,
			(1.0 - crop.end.y * projection.y.y - projection.w.y) * 0.5 * size_px.y)
		hi = Vector2((crop.end.x * projection.x.x + projection.w.x + 1.0) * 0.5 * size_px.x,
			(1.0 - crop.position.y * projection.y.y - projection.w.y) * 0.5 * size_px.y)
		if not lo.is_finite() or not hi.is_finite():
			return _disable()
	# Clamp before converting to integers: a finite but distant actor must not
	# overflow an integer or cause a full-screen allocation while offscreen.
	var start := Vector2i(floori(clampf(lo.x - RASTER_MARGIN, 0.0, size_px.x)),
		floori(clampf(lo.y - RASTER_MARGIN, 0.0, size_px.y)))
	var end := Vector2i(ceili(clampf(hi.x + RASTER_MARGIN, 0.0, size_px.x)),
		ceili(clampf(hi.y + RASTER_MARGIN, 0.0, size_px.y)))
	if end.x <= start.x or end.y <= start.y:
		return _disable()
	# SubViewport cannot render a one-pixel dimension. Expand inwards at an
	# edge, keeping the crop clipped and one texel equal to one source pixel.
	start.x = mini(start.x, viewport_size.x - 2)
	start.y = mini(start.y, viewport_size.y - 2)
	end.x = maxi(end.x, start.x + 2)
	end.y = maxi(end.y, start.y + 2)
	# Keep one texel per source pixel while avoiding reallocations for single-pixel pose changes.
	var extent := end - start
	end = (start + ((extent + Vector2i.ONE * (CROP_QUANTUM - 1)) / CROP_QUANTUM) * CROP_QUANTUM).min(viewport_size)
	var rect := Rect2i(start, end - start)
	var center := Vector2(start) + Vector2(rect.size) * 0.5
	var offset := Vector3(((center.x / size_px.x) * 2.0 - 1.0 - projection.w.x) / projection.x.x,
		(1.0 - (center.y / size_px.y) * 2.0 - projection.w.y) / projection.y.y, 0.0)
	_camera.global_transform = camera_transform * Transform3D(Basis.IDENTITY, offset)
	_camera.keep_aspect = camera.keep_aspect
	var crop_size := camera.size * float(rect.size.y) / size_px.y
	if camera.keep_aspect == Camera3D.KEEP_WIDTH:
		crop_size = camera.size * float(rect.size.x) / size_px.x
	_camera.set_orthogonal(crop_size, camera.near, camera.far)
	_camera.cull_mask = mask
	_camera.environment = camera.environment
	_camera.attributes = camera.attributes
	var source_world := camera.get_world_3d()
	var target_world := _viewport.find_world_3d()
	target_world.environment = source_world.environment
	target_world.fallback_environment = source_world.fallback_environment
	target_world.camera_attributes = source_world.camera_attributes
	# The encoder needs a single-sample target; world MSAA still applies to
	# the main view. Copying it here hid every model when Antialiasing was on.
	_viewport.msaa_3d = Viewport.MSAA_DISABLED
	if _viewport.size != rect.size:
		_viewport.size = rect.size
	_camera.make_current()
	# sync runs after the scene-tree transform flush. Submit this crop camera
	# now: projection/current-camera setters do not deliver its queued
	# transform notification, and a newly created target otherwise draws its
	# first UPDATE_ONCE from the initial camera transform.
	_camera.force_update_transform()
	# Only an explicit sync schedules a draw. A skipped sync cannot leave an
	# expensive target rendering forever (or reintroduce a culled model).
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	return rect


func texture() -> Texture2D:
	return _viewport.get_texture() if is_instance_valid(_viewport) else null

func color_ready() -> bool:
	return _color_encode == null or (_color_encode.is_ready() and _color_decode.is_ready())

func pick_bounds() -> Rect2i:
	return _pick_bounds


## Explicit producer -> compositor viewport hierarchy controls GPU draw order.
## Bind at activation while the renderer's cached sort is invalidated. Retain
## the requested dependency across capture exit: SubViewport entry resets its
## actual parent, so tree_entered reapplies it after that reset, even on reentry.
## Restore the natural scene parent BEFORE a surviving consumer is released.
func bind_render_parent(parent: RID) -> void:
	_requested_render_parent = parent
	_restore_render_parent()


func _restore_render_parent() -> void:
	if not is_instance_valid(_viewport) or not _viewport.is_inside_tree():
		return
	var parent := _requested_render_parent
	if not parent.is_valid():
		parent = get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_parent_viewport(_viewport.get_viewport_rid(), parent)


func set_active(active: bool) -> void:
	_active = active
	if not active:
		_disable()


func _disable() -> Rect2i:
	_pick_bounds = Rect2i()
	if is_instance_valid(_viewport):
		_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
		# Release the formerly visible allocation; hidden actors keep only the
		# smallest valid target and still animate for admission on a later frame.
		if _viewport.size != IDLE_SIZE:
			_viewport.size = IDLE_SIZE
	return Rect2i()


func _watch_subtree(node: Node) -> void:
	var id := node.get_instance_id()
	if _watched.has(id):
		return
	_watched[id] = node
	node.child_entered_tree.connect(_watch_subtree)
	node.child_exiting_tree.connect(_unwatch_subtree)
	if node is Skeleton3D:
		_poses[id] = PoseCache.new(node)
	elif node is ActorBlobShadow:
		# refresh_pose changes visible; a separate layer keeps all its updates
		# and packet data alive without allowing this camera to draw it twice.
		node.layers = SHADOW_LAYER
	elif node is MeshInstance3D:
		_meshes[id] = MeshBounds.new(node)
		node.set_instance_shader_parameter(ENCODED_PARAMETER, _color_encode != null)
	for index in node.get_child_count():
		_watch_subtree(node.get_child(index))


func _unwatch_subtree(node: Node) -> void:
	var id := node.get_instance_id()
	if not _watched.has(id):
		return
	node.child_entered_tree.disconnect(_watch_subtree)
	node.child_exiting_tree.disconnect(_unwatch_subtree)
	for index in node.get_child_count():
		_unwatch_subtree(node.get_child(index))
	if _meshes.has(id):
		node.set_instance_shader_parameter(ENCODED_PARAMETER, false)
		_meshes[id].dispose()
		_meshes.erase(id)
	if _poses.has(id):
		_poses[id].dispose()
		_poses.erase(id)
	_watched.erase(id)


func _enter_tree() -> void:
	if is_instance_valid(_model):
		_watch_subtree(_model)


func _exit_tree() -> void:
	_disable()
	if is_instance_valid(_model):
		_unwatch_subtree(_model)
