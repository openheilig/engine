extends SceneTree
## Asset-free full-per-quad versus broadphase compositor control, not native parity.
## Shadows, partial/touching geometry and depth semantics must keep exact pixels.
const Candidate := preload("res://view/floor_view.gd")
var output_root := "user://object-culling-check"
var failures := 0
var host: Node
var pairs: Array[Dictionary] = []
var rows: Array[Dictionary] = []

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	DirAccess.make_dir_recursive_absolute(output_root)
	if DisplayServer.get_name() == "headless":
		printerr("object span pixel control requires a real rendering backend")
		quit(1)
		return
	var full_script = _counter(Candidate, true)
	if full_script == null:
		printerr("full per-quad control could not compile")
		quit(1)
		return
	var counted_candidate := _counter(Candidate)
	if counted_candidate == null:
		quit(1)
		return
	var fixture := _fixture()
	var original_camera := Camera3D.new()
	root.add_child(original_camera)
	original_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	original_camera.size = 128.0
	original_camera.near = 1.0
	original_camera.far = 200.0
	original_camera.position.z = 100.0
	pairs = [_pair(full_script, original_camera, Vector2i(128, 128)), _pair(counted_candidate, original_camera, Vector2i(128, 128))]
	original_camera.free()
	for pair: Dictionary in pairs:
		pair["floor"].set_sector(0, _texture(Color.WHITE), _ground(), [], PackedInt32Array([0, 0, 0]), PackedInt32Array())
		pair["floor"].set_objects(0, fixture)
	if not await _settle():
		quit(1)
		return
	await _compare("edge-shadow-depth-alias")
	var candidate = pairs[1]["floor"]
	var gen = candidate._displayed
	var spans: Array = fixture["spans"]
	# Consumer boundary: this specific outside body must save exactly one
	# per-quad projection without saving its inside shadow. Fails before.
	_expect(pairs[0]["floor"].object_projects - candidate.object_projects == 1,
		"known outside body avoids exactly one projection; visible shadow still projects")
	var reference_image: Image = pairs[0]["floor"]._target.get_texture().get_image()
	_expect(reference_image.get_pixel(96, 64).r < 0.1, "negative control has a visibly black shadow from an offscreen body")
	_expect(reference_image.get_pixel(30, 64).r > 0.8 and reference_image.get_pixel(30, 64).g < 0.1, "beyond-far screen-only body really draws")
	_expect(reference_image.get_pixel(64, 28).r > 0.8 and reference_image.get_pixel(64, 28).g < 0.1, "behind-camera screen-only body really draws")
	_expect(not candidate._project_quad(gen, fixture["pos"], fixture["idx"][spans[2]["start"]]).is_empty(),
		"retained-border quad has real partially admitted exact 2D geometry")
	_audit(candidate)
	# Continue within retained coverage, reverse, then force a new projection.
	for offset in [Vector2(127.75, 0), Vector2(-127.75, 40.25), Vector2(300, -40.25), Vector2.ZERO]:
		for pair: Dictionary in pairs:
			pair["camera"].position = Vector3(offset.x, offset.y, 100)
		if not await _settle():
			quit(1)
			return
		await _compare("pan-" + str(offset))
	# Rejected raw admission must not leak the body or its attached shadow.
	fixture["spans"][1]["admitted"] = false
	for pair: Dictionary in pairs:
		pair["floor"].invalidate_objects()
	if not await _settle():
		quit(1)
		return
	await _compare("raw-admission-rejected")
	var rejected_image: Image = pairs[1]["floor"]._target.get_texture().get_image()
	_expect(rejected_image.get_pixel(96, 64).r > 0.8, "raw rejected admission removes the attached visible shadow")
	# Perspective is explicitly a full per-quad fallback, not near/far culling.
	for pair: Dictionary in pairs:
		pair["camera"].projection = Camera3D.PROJECTION_PERSPECTIVE
	if not await _settle():
		quit(1)
		return
	await _compare("perspective-bypass")
	_destroy_pairs()
	FileAccess.open(output_root.path_join("summary.json"), FileAccess.WRITE).store_string(JSON.stringify({"failures": failures, "controls": rows, "native_parity": false}, "\t"))
	print("OBJECT_SPAN_CONTROL failures=", failures, " out=", output_root)
	quit(1 if failures else 0)

func _pair(script: Script, template: Camera3D, size: Vector2i) -> Dictionary:
	var viewport := SubViewport.new()
	viewport.size = size
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var camera := Camera3D.new()
	camera.projection = template.projection
	camera.size = template.size
	camera.fov = template.fov
	camera.keep_aspect = template.keep_aspect
	camera.near = template.near
	camera.far = template.far
	camera.frustum_offset = template.frustum_offset
	camera.h_offset = template.h_offset
	camera.v_offset = template.v_offset
	viewport.add_child(camera)
	camera.global_transform = template.global_transform
	camera.current = true
	camera.environment = template.environment
	var floor_view = script.new()
	viewport.add_child(floor_view)
	floor_view.configure(camera, _texture_image(Color.BLACK))
	return {"viewport": viewport, "camera": camera, "floor": floor_view}

func _settle() -> bool:
	var deadline := Time.get_ticks_msec() + 120000
	while true:
		await process_frame
		await RenderingServer.frame_post_draw
		var ready := true
		for pair: Dictionary in pairs:
			ready = ready and pair["floor"].is_settled() and pair["floor"]._build == null and pair["floor"]._retired.is_empty()
		if ready:
			return true
		if Time.get_ticks_msec() >= deadline:
			_expect(false, "both complete reference/candidate generations settle without partial publication")
			return false
	return false

func _compare(label: String) -> void:
	# Wait for the display targets as well as the complete canvas target.
	await process_frame
	await RenderingServer.frame_post_draw
	var full = pairs[0]["floor"]
	var candidate = pairs[1]["floor"]
	var expected: Image = full._target.get_texture().get_image()
	var actual: Image = candidate._target.get_texture().get_image()
	var same := expected.get_size() == actual.get_size() and expected.get_data() == actual.get_data()
	_expect(same, label + " exact complete compositor pixels")
	var full_frame: Image = pairs[0]["viewport"].get_texture().get_image()
	var candidate_frame: Image = pairs[1]["viewport"].get_texture().get_image()
	_expect(full_frame.get_size() == candidate_frame.get_size() and full_frame.get_data() == candidate_frame.get_data(),
		label + " exact complete display-plane frame")
	rows.append({"label": label, "pixels_equal": same, "full_items": full._displayed.items.size(), "candidate_items": candidate._displayed.items.size(), "revision": candidate._displayed.revision, "epoch": candidate._displayed.epoch})
	if label.begins_with("actual-"):
		_expect(candidate.object_projects < full.object_projects,
			label + " actual same-camera body projections strictly reduced")
	rows[-1]["full_object_projects"] = full.object_projects
	rows[-1]["candidate_object_projects"] = candidate.object_projects

func _audit(floor_view: Node3D) -> void:
	var g = floor_view._displayed
	var skipped := 0
	for data: Dictionary in floor_view._object_sectors.values():
		var indices: PackedInt32Array = data["idx"]
		var vertices: PackedVector3Array = data["pos"]
		for span: Dictionary in data["spans"]:
			if not span["admitted"] or floor_view.call("_object_span_visible", g, span):
				continue
			for index in range(span["start"], span["end"], 6):
				skipped += 1
				_expect(floor_view._project_quad(g, vertices, indices[index]).is_empty(), "prefilter never excludes an exact 2D-admitted quad")
	rows.append({"audit_skipped_quads": skipped, "timing_claim": false})

func _counter(script: Script, full_per_quad: bool = false) -> Script:
	if script == null:
		return null
	var counted := GDScript.new()
	counted.source_code = "extends \"%s\"\nvar object_projects := 0\nfunc _build_objects(g: Generation) -> bool:\n\tobject_projects = 0\n\treturn await super._build_objects(g)\nfunc _project_quad(g: Generation, vertices: PackedVector3Array, first: int) -> PackedVector2Array:\n\tobject_projects += 1\n\treturn super._project_quad(g, vertices, first)\n" % script.resource_path
	# Independent submission reference: each source tile gets its own triangle
	# command. It shares neither the new material-run batching nor broadphase.
	if full_per_quad:
		counted.source_code += """
func _build_object_span(g: Generation, entry: Dictionary) -> bool:
	var span: Dictionary = entry["span"]
	var order := _pack_order(entry["order"])
	if not span["shadow"].is_empty():
		_submit_shadow(g, span["shadow"], order)
	var data: Dictionary = entry["data"]
	var indices: PackedInt32Array = data["idx"]
	var vertices: PackedVector3Array = data["pos"]
	var layers: PackedVector2Array = data["uv2"]
	var colors: PackedColorArray = data["animation"]
	var uvs: PackedVector2Array = data["uv"]
	for index in range(span["start"], span["end"], 6):
		if not await _budget(g):
			return false
		var first := indices[index]
		var points := _project_quad(g, vertices, first)
		if points.is_empty():
			continue
		var layer := int(layers[first].x)
		var material: ShaderMaterial = data["materials"].get(layer)
		if material == null:
			material = ShaderMaterial.new()
			material.shader = OBJECT_SHADER
			material.set_shader_parameter(&"tex", data["texture"])
			material.set_shader_parameter(&"layer", layer)
			data["materials"][layer] = material
		g.animated = g.animated or colors[first].r > 0.0
		RenderingServer.canvas_item_add_triangle_array(_command(g, material),
			QUAD_INDICES, points, colors.slice(first, first + 4), uvs.slice(first, first + 4))
		g.order_max[g.items.size() - 1] = maxi(g.order_max[g.items.size() - 1], order)
	return true
"""
	if counted.reload() != OK:
		_expect(false, "real per-quad forwarding control compiles")
		return null
	return counted

func _destroy_pairs() -> void:
	for pair: Dictionary in pairs:
		pair["viewport"].free()
	pairs.clear()

func _expect(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL ", label)

func _fixture() -> Dictionary:
	var data := {"shadows": [], "spans": [], "idx": PackedInt32Array(), "pos": PackedVector3Array(), "uv": PackedVector2Array(), "uv2": PackedVector2Array(), "animation": PackedColorArray(), "materials": {}, "texture": _texture(Color(1, 1, 0, 0))}
	_add_span(data, Rect2(-12, -12, 24, 24), 0, Vector3i(3, 100, 0))
	# Native alias and same material at the next cell; distant body, central
	# visible shadow. A body-level whole-entry skip is an observable pixel bug.
	_add_span(data, Rect2(800, -12, 32, 24), 0, Vector3i(3, 101, 0))
	data["spans"][1]["shadow"] = {"order": Vector3i(3, 101, 0), "points": PackedVector3Array([Vector3(20, 20, 0), Vector3(44, 20, 0), Vector3(20, -4, 0), Vector3(44, -4, 0)]), "uv": PackedVector2Array([Vector2.ZERO, Vector2(1, 0), Vector2(0, 1), Vector2.ONE])}
	_add_span(data, Rect2(319.75, -12, 8, 24), 0, Vector3i(3, 102, 0))
	_add_span(data, Rect2(-44, -12, 20, 24), -1000, Vector3i(3, 103, 0))
	_add_span(data, Rect2(-12, 28, 24, 20), 1000, Vector3i(3, 104, 0))
	_add_span(data, Rect2(-12, -12, 24, 24), 0, Vector3i(3, 105, 0))
	# Same underlying quad through a second native alias: do not deduplicate.
	data["spans"].append(data["spans"][0].duplicate())
	data["spans"][-1]["order"] = Vector3i(3, 106, 0)
	# Uncertain touching/zero-width envelope must go through exact rejection,
	# not a broadphase strict-edge shortcut.
	_add_span(data, Rect2(320, -12, 0, 24), 0, Vector3i(3, 107, 0))
	# Overlapping opaque/alpha/opaque tiles in one span exercise A/B/A material
	# order and nonzero batch index offsets against independent per-tile draws.
	var alpha := Image.create(1, 1, false, Image.FORMAT_RGBA8)
	alpha.fill(Color(0.5, 0, 1, 0))
	var opaque := Image.create(1, 1, false, Image.FORMAT_RGBA8)
	opaque.fill(Color(1, 1, 0, 0))
	var layered := Texture2DArray.new()
	layered.create_from_images([opaque, alpha])
	data["texture"] = layered
	var first_span: int = data["spans"].size()
	var first_vertex: int = data["pos"].size()
	_add_span(data, Rect2(-50, -42, 32, 16), 0, Vector3i(3, 108, 0))
	_add_span(data, Rect2(-42, -38, 24, 16), 0, Vector3i(3, 108, 0))
	_add_span(data, Rect2(-34, -34, 8, 8), 0, Vector3i(3, 108, 0))
	for vertex in range(first_vertex + 4, first_vertex + 8):
		data["uv2"][vertex] = Vector2(1, 0)
	data["spans"][first_span]["end"] = data["idx"].size()
	data["spans"].resize(first_span + 1)
	return data

func _add_span(data: Dictionary, rect: Rect2, z: float, order: Vector3i) -> void:
	var first: int = data["pos"].size()
	var start: int = data["idx"].size()
	data["pos"].append_array(PackedVector3Array([Vector3(rect.position.x, rect.position.y, z), Vector3(rect.end.x, rect.position.y, z), Vector3(rect.end.x, rect.end.y, z), Vector3(rect.position.x, rect.end.y, z)]))
	data["idx"].append_array(PackedInt32Array([first, first + 1, first + 2, first, first + 2, first + 3]))
	data["uv"].append_array(PackedVector2Array([Vector2.ZERO, Vector2(1, 0), Vector2.ONE, Vector2(0, 1)]))
	data["uv2"].append_array(PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO]))
	data["animation"].append_array(PackedColorArray([Color(0, 0, 0, 0), Color(0, 0, 0, 0), Color(0, 0, 0, 0), Color(0, 0, 0, 0)]))
	data["spans"].append({"start": start, "end": data["idx"].size(), "order": order, "admitted": true, "shadow": {}})

func _ground() -> Array:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(-2048, -2048, -10), Vector3(2048, -2048, -10), Vector3(2048, 2048, -10), Vector3(-2048, 2048, -10)])
	arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2.ZERO, Vector2(1, 0), Vector2.ONE, Vector2(0, 1)])
	arrays[Mesh.ARRAY_TEX_UV2] = PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])
	arrays[Mesh.ARRAY_COLOR] = PackedColorArray([Color(1, 0, 0, 1), Color(1, 0, 0, 1), Color(1, 0, 0, 1), Color(1, 0, 0, 1)])
	return arrays

func _texture(color: Color) -> Texture2DArray:
	var image := Image.create(1, 1, false, Image.FORMAT_RGBA8)
	image.fill(color)
	var texture := Texture2DArray.new()
	texture.create_from_images([image])
	return texture

func _texture_image(color: Color) -> ImageTexture:
	var image := Image.create(1, 1, false, Image.FORMAT_RGBA8)
	image.fill(color)
	return ImageTexture.create_from_image(image)
