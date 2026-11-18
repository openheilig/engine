extends SceneTree
## Real GPU producer -> floor -> display regression. No retail/native parity.
## Churn fresh texture/material resources while panning, resizing, unloading and
## reentering; inspect complete RGBA frames, not a few white background pixels.
const Floor := preload("res://view/floor_view.gd")
const Capture := preload("res://view/model_canvas.gd")
const Model := preload("res://view/model_view.gd")
const Observe := preload("res://tools/render_target_integrity.gd")
const FRAMES := 240
var failures := 0
var owner: Node3D
var floor_view: Node3D
var camera: Camera3D
var actor: Node3D
var model_capture: Node3D
var mesh: MeshInstance3D
var material: StandardMaterial3D
var background := Color(0.15, 0.3, 0.55)
var inspected := 0
var resize_count := 0
var publications := 0
var last_generation := 0
var phases: Array[Vector3i] = [Vector3i(3, -1, 0)]

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("render_target_integrity_check requires Godot Forward+/Vulkan with a display")
		quit(1)
		return
	root.size = Vector2i(128, 128)
	camera = Camera3D.new()
	root.add_child(camera)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 128.0
	camera.position.z = 100.0
	camera.far = 200.0
	camera.current = true
	owner = Node3D.new()
	root.add_child(owner)
	floor_view = Floor.new()
	owner.add_child(floor_view)
	floor_view.configure(camera, null)
	_replace_sector(0)
	_spawn_actor(0)
	var hud := CanvasLayer.new()
	root.add_child(hud)
	var indicator := ColorRect.new()
	indicator.color = Color.GREEN
	indicator.position = Vector2(4, 4)
	indicator.size = Vector2(8, 8)
	hud.add_child(indicator)
	for frame in FRAMES:
		# Continuous motion remains enabled through every observation, including
		# the frames that carry source and target-allocation changes.
		camera.position.x = float(frame % 80 if frame % 160 < 80 else 80 - frame % 80)
		actor.position.x = camera.position.x
		if frame % 12 == 0:
			_replace_sector(frame / 12)
		if frame % 24 == 0:
			root.size = Vector2i(128 + (frame / 24 % 3) * 32, 128 + (frame / 24 % 3) * 16)
			resize_count += 1
		if frame > 0 and frame % 36 == 0:
			# Free both old capture and model; new targets/textures can reuse the
			# same renderer allocation pools as retained/retiring floor commands.
			floor_view.remove_actor(actor.get_instance_id())
			model_capture.free()
			_spawn_actor(frame)
			actor.position.x = camera.position.x
		if frame > 0 and frame % 64 == 0:
			root.remove_child(owner)
			root.add_child(owner)
		var quad: QuadMesh = mesh.mesh
		quad.size = Vector2(12 + frame % 3 * 8, 18 + frame % 4 * 6)
		material.albedo_texture = _actor_texture(frame)
		floor_view.set_actor(actor, model_capture, 100 + frame % 3, frame + 1, phases)
		await process_frame
		await RenderingServer.frame_post_draw
		var snapshot := Observe.capture(floor_view)
		var consumer: Image = snapshot["consumer_image"]
		_expect(consumer.get_pixel(8, 8).g > 0.95 and consumer.get_pixel(8, 8).r < 0.05,
			"HUD sentinel survives frame %d" % frame)
		_expect(floor_view._retired.size() <= 1 and floor_view._retired.size()
			+ int(floor_view._displayed != null) + int(floor_view._build != null) <= 2,
			"bounded generation ownership at frame %d" % frame)
		if floor_view._displayed != null:
			var generation: int = floor_view._displayed.get_instance_id()
			if generation != last_generation:
				publications += 1
				last_generation = generation
		# A source change can be honestly unready during sliced construction.
		# It cannot qualify a corrupt frame merely by having published RIDs.
		if snapshot["settled"]:
			_inspect(snapshot, frame)
	_expect(inspected >= FRAMES * 3 / 4, "moving changed-source frames present complete observable images")
	_expect(publications >= 10 and resize_count == 10, "stream/resize paths actually publish")
	floor_view.remove_actor(actor.get_instance_id())
	model_capture.free()
	floor_view.remove_sector(0)
	for frame in 4:
		await process_frame
		await RenderingServer.frame_post_draw
	_expect(floor_view._target == null and floor_view._displayed == null,
		"last unload releases the real compositor output")
	_replace_sector(40)
	_spawn_actor(40)
	actor.position.x = camera.position.x
	floor_view.set_actor(actor, model_capture, 100, FRAMES + 1, phases)
	for frame in 4:
		await process_frame
		await RenderingServer.frame_post_draw
	_expect(floor_view.is_settled(), "fresh output after full unload has a post-draw witness")
	if floor_view.is_settled():
		_inspect(Observe.capture(floor_view), FRAMES)
	print("render_target_integrity failures=", failures, " inspected=", inspected,
		" publications=", publications, " resizes=", resize_count)
	quit(1 if failures else 0)

func _inspect(snapshot: Dictionary, frame: int) -> void:
	inspected += 1
	var consumer: Image = snapshot["consumer_image"]
	var composed: Image = snapshot["floor_image"]
	consumer.convert(Image.FORMAT_RGBA8)
	composed.convert(Image.FORMAT_RGBA8)
	_expect(consumer.get_size() == composed.get_size(), "current producer/display dimensions at frame %d" % frame)
	_expect(snapshot["display_texture_rid"] == snapshot["floor"]["texture_rid"],
		"display samples the current compositor at frame %d" % frame)
	var corner := composed.get_pixel(8, 8)
	_expect(absf(corner.r - background.r) < 0.02 and absf(corner.g - background.g) < 0.02
		and absf(corner.b - background.b) < 0.02 and corner.a > 0.99,
		"private floor excludes the consumer HUD at frame %d" % frame)
	var mismatch := Vector2i(-1, -1)
	if consumer.get_size() == composed.get_size():
		for y in composed.get_height():
			for x in composed.get_width():
				if x >= 4 and x < 12 and y >= 4 and y < 12:
					continue
				var a := consumer.get_pixel(x, y)
				var b := composed.get_pixel(x, y)
				if absf(a.r - b.r) > 3.0 / 255.0 or absf(a.g - b.g) > 3.0 / 255.0 \
						or absf(a.b - b.b) > 3.0 / 255.0 or absf(a.a - b.a) > 3.0 / 255.0:
					mismatch = Vector2i(x, y)
					break
			if mismatch.x >= 0:
				break
	_expect(mismatch.x < 0, "complete RGBA display matches its private floor outside HUD at frame %d (first mismatch %s)" % [frame, mismatch])
	_expect(snapshot["models"].size() == 1, "one visible current producer at frame %d" % frame)
	for entry: Dictionary in snapshot["models"]:
		var image: Image = entry["image"]
		var rect: Rect2i = entry["rect"]
		_expect(image.get_size() == rect.size and entry["material_texture_rid"] == entry["viewport"]["texture_rid"],
			"resized model crop is the composed texture at frame %d" % frame)
		var center := image.get_pixel(image.get_width() / 2, image.get_height() / 2)
		_expect(center.a > 0.5 and center.a < 0.8 and center.r > 0.4,
			"current textured model RGBA survives at frame %d; center=%s used_rect=%s crop=%s update_mode=%s" %
			[frame, center, image.get_used_rect(), rect, entry["viewport"]["update_mode"]])
		_expect(image.get_pixel(0, 0).a < 0.01,
			"private model crop contains transparent world, never consumer UI at frame %d" % frame)

func _replace_sector(step: int) -> void:
	background = Color(0.15 + float(step % 3) * 0.15, 0.3, 0.55)
	floor_view.set_sector(0, _texture(Color(1, background.r, background.g, background.b)),
		_quad(Vector2(-4096, -4096), Vector2(4096, 4096), -10), [],
		PackedInt32Array([0, 0, 0]), PackedInt32Array())
	var arrays := _quad(Vector2(camera.position.x + 24, -32), Vector2(camera.position.x + 40, -16), 0)
	floor_view.set_objects(0, {"shadows": [], "spans": [{"order": Vector3i(0, 100, 0),
		"admitted": true, "shadow": {}, "start": 0, "end": 6}],
		"idx": PackedInt32Array([0, 1, 2, 0, 2, 3]), "pos": arrays[Mesh.ARRAY_VERTEX],
		"uv": arrays[Mesh.ARRAY_TEX_UV], "uv2": arrays[Mesh.ARRAY_TEX_UV2],
		"animation": PackedColorArray([Color(0, 0, 0, 0), Color(0, 0, 0, 0), Color(0, 0, 0, 0), Color(0, 0, 0, 0)]),
		"materials": {}, "texture": _texture(Color(0.5, 0.85, 0.2, 0.1))})

func _spawn_actor(step: int) -> void:
	actor = Model.new()
	owner.add_child(actor)
	mesh = MeshInstance3D.new()
	var quad := QuadMesh.new()
	# Every capture, including the final reload, needs a real pixel interior.
	# A default 1x1 primitive is not the alpha/color consumer tested here.
	quad.size = Vector2(12, 18)
	mesh.mesh = quad
	material = StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_texture = _actor_texture(step)
	mesh.material_override = material
	actor.add_child(mesh)
	model_capture = Capture.new()
	owner.add_child(model_capture)
	model_capture.capture(actor)

func _actor_texture(step: int) -> ImageTexture:
	var image := Image.create(4, 4, false, Image.FORMAT_RGBA8)
	image.fill(Color(1, 0.2 if step % 2 else 0.0, 0.0, 0.65))
	return ImageTexture.create_from_image(image)

func _texture(color: Color) -> Texture2DArray:
	var image := Image.create(4, 4, false, Image.FORMAT_RGBA8)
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

func _expect(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)
