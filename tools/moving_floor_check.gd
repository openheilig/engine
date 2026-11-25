extends SceneTree
## Asset-free real FloorView/ModelCanvas pan regression, not native parity.
## Actor order, static FIFO and a visible HUD continue throughout each pan.
const Floor := preload("res://view/floor_view.gd")
const Capture := preload("res://view/model_canvas.gd")
const Model := preload("res://view/model_view.gd")
const Observe := preload("res://tools/render_target_integrity.gd")
const PAN_FRAMES := 1280
const STATIC_CELLS := 8192
const PAN_STEP := 6
var failures := 0
var floor_view: Node3D
var camera: Camera3D
var actor: Node3D
var capture: Node3D
var phases: Array[Vector3i] = [Vector3i(3, -1, 0)]
var publications := 0
var moving_settled := 0
var last_display_id := 0
var last_build_id := 0
var cancelled := 0
var prefetched_ready := 0
var uncovered_frames := 0
var peak_retired := 0
var peak_owned_generations := 0
var peak_owned_items := 0
var uncovered_run := 0
var longest_uncovered_run := 0
var unwitnessed_run := 0
var longest_unwitnessed_run := 0

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	root.size = Vector2i(128, 128)
	camera = Camera3D.new()
	root.add_child(camera)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 128.0
	camera.position.z = 100.0
	camera.far = 200.0
	camera.current = true
	floor_view = Floor.new()
	root.add_child(floor_view)
	floor_view.configure(camera, null)
	floor_view.set_sector(0, _texture(Color.WHITE), _quad(Vector2(-2048, -128), Vector2(2048, 128), -10), [], PackedInt32Array([0, 0, 0]), PackedInt32Array())
	floor_view.set_objects(0, _objects())
	actor = Model.new()
	root.add_child(actor)
	var mesh := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(32, 32)
	mesh.mesh = quad
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color.RED
	mesh.material_override = material
	actor.add_child(mesh)
	capture = Capture.new()
	root.add_child(capture)
	capture.capture(actor)
	floor_view.set_actor(actor, capture, 100, 1, phases)
	var hud := CanvasLayer.new()
	root.add_child(hud)
	var indicator := ColorRect.new()
	indicator.color = Color.GREEN
	indicator.position = Vector2(4, 4)
	indicator.size = Vector2(8, 8)
	hud.add_child(indicator)
	if not await _settle():
		quit(1)
		return
	last_display_id = floor_view._displayed.get_instance_id()
	# Negative control: coverage edge is exclusive. Readiness must refuse
	# before the next sync, even though the old complete root still exists.
	camera.position.x = Floor.PAN_MARGIN
	_expect(not floor_view.is_settled(), "out-of-coverage presented root fails closed")
	camera.position.x = 0
	await process_frame
	await RenderingServer.frame_post_draw
	await _invalidations()
	await _drain()
	await _streaming_handoff()
	await _drain()
	for frame in PAN_FRAMES:
		# Six screen pixels per frame stresses the observed coverage handoff,
		# not a native speed estimate. Reverse inside the same bounded extent.
		var progress := ((frame + 1) * PAN_STEP) % PAN_FRAMES
		camera.position.x = float(progress if progress < PAN_FRAMES / 2 else PAN_FRAMES - progress)
		actor.position.x = camera.position.x
		floor_view.set_actor(actor, capture, 100 + frame % 3, frame + 2, phases)
		await process_frame
		await RenderingServer.frame_post_draw
		peak_retired = maxi(peak_retired, floor_view._retired.size())
		var owned_generations: int = floor_view._retired.size() \
			+ int(floor_view._displayed != null) + int(floor_view._build != null)
		peak_owned_generations = maxi(peak_owned_generations, owned_generations)
		var owned_items: int = floor_view._actor_items.size() + floor_view._actor_groups.size()
		if floor_view._displayed != null:
			owned_items += floor_view._displayed.items.size()
		if floor_view._build != null:
			owned_items += floor_view._build.items.size()
		for retired: RefCounted in floor_view._retired:
			owned_items += retired.items.size()
		peak_owned_items = maxi(peak_owned_items, owned_items)
		var build_id: int = floor_view._build.get_instance_id() if floor_view._build != null else 0
		var display_id: int = floor_view._displayed.get_instance_id() if floor_view._displayed != null else 0
		if last_build_id != 0 and build_id != last_build_id and display_id != last_build_id:
			cancelled += 1
		if display_id != 0 and display_id != last_display_id:
			publications += 1
			_expect(floor_view._build == null, "publication is complete, never partial")
		var displayed = floor_view._displayed
		var covered: bool = displayed != null and floor_view._can_reuse(displayed,
			camera.get_camera_transform(), camera.get_camera_projection(),
			root.get_visible_rect(), root.get_viewport_rid(), camera.unproject_position(Vector3.ZERO))
		if not covered:
			uncovered_frames += 1
			uncovered_run += 1
			longest_uncovered_run = maxi(longest_uncovered_run, uncovered_run)
		else:
			uncovered_run = 0
		var settled: bool = floor_view.is_settled()
		if not settled:
			unwitnessed_run += 1
			longest_unwitnessed_run = maxi(longest_unwitnessed_run, unwitnessed_run)
			if unwitnessed_run == 1:
				var anchor := camera.unproject_position(Vector3.ZERO)
				print("MOVING_HANDOFF frame=", frame, " camera_x=", camera.position.x,
					" covered=", covered, " displayed_pan=",
					anchor - displayed.anchor if displayed != null else Vector2(INF, INF),
					" build_pan=", anchor - floor_view._build.anchor if floor_view._build != null else Vector2(INF, INF),
					" build_items=", floor_view._build.items.size() if floor_view._build != null else 0,
					" retired_items=", floor_view._retired[0].items.size() if not floor_view._retired.is_empty() else 0,
					" presented=", floor_view._rendered == displayed)
		else:
			unwitnessed_run = 0
		if floor_view._build != null and covered and floor_view.is_settled():
			prefetched_ready += 1
		if frame == 0:
			_expect(floor_view._build != null or display_id != last_display_id,
				"camera motion initiates replacement before visible coverage expires")
			_expect(floor_view.is_settled(),
				"complete presented current data stays ready during hidden same-data work")
		if floor_view.is_settled():
			moving_settled += 1
			if frame % 64 == 0:
				var image := root.get_texture().get_image()
				_expect(image.get_pixel(64, 64).r > 0.8, "moving actor remains visible")
				_expect(image.get_pixel(8, 8).g > 0.8, "HUD remains visible while moving")
				_expect(image.get_pixel(120, 120).r > 0.8 and image.get_pixel(120, 120).g > 0.8, "full current-viewport floor remains visible")
		if frame % 64 == 0:
			print("MOVING_FLOOR frame=", frame, " camera_x=", camera.position.x,
				" settled=", floor_view.is_settled(), " build=", build_id,
				" items=", floor_view._build.items.size() if floor_view._build != null else 0,
				" displayed=", display_id, " publications=", publications,
				" cancelled=", cancelled, " retired=", floor_view._retired.size())
		last_build_id = build_id
		last_display_id = display_id
	_expect(moving_settled == PAN_FRAMES, "every moving current viewport has a presented readiness witness")
	_expect(prefetched_ready > 0, "same-data hidden prefetch coexists with strict presented readiness")
	_expect(uncovered_frames == 0, "continuing motion never exhausts complete visible coverage")
	_expect(peak_retired <= 1, "continued and reversed pans retain at most one retired generation")
	_expect(peak_owned_generations <= 2, "construction uses backpressure before accumulating snapshot roots")
	# One ground item, at most one item per static cell, shadow/body and one
	# actor group per generation; at most two generations may own them.
	_expect(peak_owned_items <= 2 * (STATIC_CELLS + 4),
		"continued and reversed pans keep RID debt within two complete fixture generations")
	# Stopping is diagnostic only: it cannot satisfy the motion publication
	# assertion above. It separates throughput/cancellation from stuck work.
	await _settle()
	print("moving_floor_regression failures=", failures, " publications=", publications,
		" moving_settled=", moving_settled, " cancelled=", cancelled)
	print("MOVING_RETENTION peak_retired=", peak_retired, " peak_generations=", peak_owned_generations,
		" peak_items=", peak_owned_items)
	print("MOVING_COVERAGE uncovered_frames=", uncovered_frames,
		" longest_uncovered_run=", longest_uncovered_run,
		" longest_unwitnessed_run=", longest_unwitnessed_run)
	quit(1 if failures else 0)

func _settle() -> bool:
	var deadline := Time.get_ticks_msec() + 10000
	while Time.get_ticks_msec() < deadline:
		await process_frame
		await RenderingServer.frame_post_draw
		if floor_view.is_settled():
			return true
	_expect(false, "stationary control completes within graphical regression bound")
	return false

func _drain() -> void:
	var deadline := Time.get_ticks_msec() + 10000
	while Time.get_ticks_msec() < deadline:
		await process_frame
		await RenderingServer.frame_post_draw
		if floor_view._build == null and floor_view._retired.is_empty() and floor_view.is_settled():
			last_display_id = floor_view._displayed.get_instance_id()
			return
	_expect(false, "stationary preparation drains hidden work before controlled motion")

func _invalidations() -> void:
	# A pending same-data replacement cannot excuse unseen authored data.
	camera.position.x = 1
	actor.position.x = 1
	await process_frame
	await RenderingServer.frame_post_draw
	_expect(floor_view._build != null or floor_view._displayed.camera_transform.origin.x == 1,
		"hidden prefetch starts on first pan, not at coverage exhaustion")
	camera.position.x = 2
	_expect(not floor_view.is_settled(), "one-pixel camera change during prefetch requires a new presentation")
	camera.position.x = 1
	var projection_size := camera.size
	camera.size = projection_size * 2
	_expect(not floor_view.is_settled(), "wrong projection remains fail-closed")
	camera.size = projection_size
	camera.position.x = floor_view._displayed.camera_transform.origin.x + Floor.PAN_MARGIN
	_expect(not floor_view.is_settled(), "prefetch cannot excuse out-of-coverage displayed data")
	camera.position.x = 1
	floor_view.set_actor(actor, capture, 101, 2, phases)
	_expect(not floor_view.is_settled(), "unsubmitted actor order remains fail-closed")
	await process_frame
	await RenderingServer.frame_post_draw
	var presented: RefCounted = floor_view._displayed
	if floor_view._build == null:
		# Start a real camera-only prefetch, paused before its first command.
		floor_view._deadline = Time.get_ticks_usec()
		floor_view._start_build(root.get_visible_rect(), camera.get_camera_transform(),
			camera.get_camera_projection(), root.get_viewport_rid(), camera.unproject_position(Vector3.ZERO))
	floor_view.set_sector(1, _texture(Color.WHITE),
		_quad(Vector2(-2048, -128), Vector2(2048, 128), -11), [],
		PackedInt32Array([1, 0, 0]), PackedInt32Array())
	_expect(not floor_view.is_settled(), "new sector data cannot reuse stale complete pixels")
	var next_revision: int = floor_view._revision
	var deadline := Time.get_ticks_msec() + 10000
	while Time.get_ticks_msec() < deadline:
		await process_frame
		await RenderingServer.frame_post_draw
		var visible: RefCounted = floor_view._displayed
		if visible != presented:
			_expect(visible != null and visible.revision == next_revision,
				"current pixels are replaced only by a generation containing the new data")
			break
	await _settle()
	floor_view.invalidate_objects()
	_expect(not floor_view.is_settled(), "admission epoch invalidation remains fail-closed")
	await _settle()
	camera.position.x = 2
	await process_frame
	await RenderingServer.frame_post_draw
	floor_view.remove_sector(1)
	_expect(not floor_view.is_settled(), "removal during prefetch cannot accept stale displayed data")
	await _settle()
	camera.position.x = 0
	await _settle()
	last_display_id = floor_view._displayed.get_instance_id()

## Exercise the captured boundary: new atlas/material epochs while an old
## complete world exists, followed by a camera observation beyond its border.
## A healthy private floor must never be presented on a shifted stale plane.
func _streaming_handoff() -> void:
	camera.position.x = 600.0
	for frame in 24:
		camera.position.x += 48.0 if frame < 12 else -48.0
		actor.position.x = camera.position.x
		if frame % 3 == 0:
			floor_view.set_sector(0, _texture(Color.WHITE),
				_quad(Vector2(-2048, -128), Vector2(2048, 128), -10), [],
				PackedInt32Array([0, 0, 0]), PackedInt32Array())
			floor_view.set_objects(0, _objects())
			_expect(not floor_view.is_settled(),
				"fresh streaming atlas cannot claim prior presented pixels")
		floor_view.set_actor(actor, capture, 100 + frame % 3, frame + 100, phases)
		await process_frame
		await RenderingServer.frame_post_draw
		var displayed = floor_view._displayed
		var covered: bool = displayed != null and floor_view._can_reuse(displayed,
			camera.get_camera_transform(), camera.get_camera_projection(),
			root.get_visible_rect(), root.get_viewport_rid(), camera.unproject_position(Vector3.ZERO))
		_expect(covered, "streaming epochs retain complete current camera coverage")
		var snapshot := Observe.capture(floor_view)
		var consumer: Image = snapshot["consumer_image"]
		var composed: Image = snapshot["floor_image"]
		var matching := consumer.get_size() == composed.get_size()
		if matching:
			for y in composed.get_height():
				for x in composed.get_width():
					if x >= 4 and x < 12 and y >= 4 and y < 12:
						continue
					var a := consumer.get_pixel(x, y)
					var b := composed.get_pixel(x, y)
					if absf(a.r - b.r) > 3.0 / 255.0 or absf(a.g - b.g) > 3.0 / 255.0 \
							or absf(a.b - b.b) > 3.0 / 255.0 or absf(a.a - b.a) > 3.0 / 255.0:
						matching = false
						break
				if not matching:
					break
		_expect(matching, "streaming full RGBA consumer matches private floor outside HUD")
		_expect(consumer.get_pixel(8, 8).g > 0.95,
			"streaming handoff preserves the independent HUD")
		_expect(floor_view._retired.size() <= 1 and floor_view._retired.size()
			+ int(floor_view._displayed != null) + int(floor_view._build != null) <= 2,
			"streaming handoff keeps two-generation ownership bound")
	camera.position.x = 0.0
	actor.position.x = 0.0

func _expect(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ", label)
	if not ok:
		failures += 1

func _texture(color: Color) -> Texture2DArray:
	var image := Image.create(2, 2, false, Image.FORMAT_RGBA8)
	image.fill(color)
	var texture := Texture2DArray.new()
	texture.create_from_images([image])
	return texture

func _quad(lo: Vector2, hi: Vector2, z: float) -> Array:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(lo.x, hi.y, z), Vector3(hi.x, hi.y, z), Vector3(hi.x, lo.y, z), Vector3(lo.x, lo.y, z)])
	arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)])
	arrays[Mesh.ARRAY_TEX_UV2] = PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])
	arrays[Mesh.ARRAY_COLOR] = PackedColorArray([Color.WHITE, Color.WHITE, Color.WHITE, Color.WHITE])
	return arrays

func _objects() -> Dictionary:
	var vertices := PackedVector3Array()
	var uvs := PackedVector2Array()
	var layers := PackedVector2Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	var spans: Array = []
	for i in STATIC_CELLS:
		var center := Vector2(float(i % 256) * 8 - 1024, float(i / 256) * 4 + 24)
		var start := indices.size()
		# Four distinct tiles per ordered cell model a composite sprite without
		# increasing RID ownership or changing static/actor insertion semantics.
		for tile in 4:
			var offset := Vector2(float(tile % 2) - 0.5, float(tile / 2) - 0.5)
			var arrays := _quad(center + offset - Vector2.ONE * 0.5, center + offset + Vector2.ONE * 0.5, 0)
			var first := vertices.size()
			vertices.append_array(arrays[Mesh.ARRAY_VERTEX])
			uvs.append_array(arrays[Mesh.ARRAY_TEX_UV])
			layers.append_array(arrays[Mesh.ARRAY_TEX_UV2])
			colors.append_array(PackedColorArray([Color(0, 0, 0, 0), Color(0, 0, 0, 0), Color(0, 0, 0, 0), Color(0, 0, 0, 0)]))
			indices.append_array(PackedInt32Array([first, first + 1, first + 2, first, first + 2, first + 3]))
		spans.append({"order": Vector3i(3, i, 0), "admitted": true, "shadow": {}, "start": start, "end": indices.size()})
	return {"shadows": [], "spans": spans, "idx": indices, "pos": vertices,
		"uv": uvs, "uv2": layers, "animation": colors, "materials": {},
		"texture": _texture(Color(1, 0, 0, 1))}
