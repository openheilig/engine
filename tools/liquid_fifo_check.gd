extends "res://checks/check.gd"
## Asset-free Forward+/Vulkan regression of the real liquid shader, FloorView
## and ModelCanvas consumer. This is compositor ordering, not native art parity.
const Floor := preload("res://view/floor_view.gd")
const Capture := preload("res://view/model_canvas.gd")
const Model := preload("res://view/model_view.gd")
const LiquidShader := preload("res://shaders/liquid.gdshader")
const Liquid := preload("res://view/liquid.gd")
const Preferences := preload("res://view/player_settings.gd")
var floor_view: Node3D
var camera: Camera3D

func _init() -> void:
	super()
	allow_frames(30000)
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
	await _set_sector(0, 0, Color.BLUE)
	await _set_sector(1, 1, Color.GREEN)
	# The early static pass0 still follows ALL water, not only later sprites.
	floor_view.set_objects(0, _object(Vector3i(0, 0, 0), Vector2(-24, 0), Color.YELLOW))
	floor_view.set_objects(1, _object(Vector3i(3, 2, 0), Vector2(24, 0), Color.BLUE))
	var actor := Model.new()
	root.add_child(actor)
	var mesh := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(16, 16)
	mesh.mesh = quad
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color.RED
	mesh.material_override = material
	actor.add_child(mesh)
	var capture := Capture.new()
	root.add_child(capture)
	capture.capture(actor)
	var phases: Array[Vector3i] = [Vector3i(0, -1, 0)]
	floor_view.set_actor(actor, capture, 1, 1, phases)
	await _frames()
	_check_scene(Color(0.25, 0.5625, 0.3125), "cross-sector additive reflection/water FIFO")
	for x: float in [20.0, -20.0, 270.0, 0.0]:
		camera.position.x = x
		await _frames()
		if x != 270.0:
			_check_scene(Color(0.25, 0.5625, 0.3125), "cached/rebuilt pan %s" % x)
	floor_view.remove_sector(1)
	await _frames()
	_check_scene(Color(0.375, 0.125, 0.625), "sector retirement retains first material")
	await _set_sector(1, 1, Color.GREEN)
	floor_view.set_objects(1, _object(Vector3i(3, 2, 0), Vector2(24, 0), Color.BLUE))
	await _frames()
	_check_scene(Color(0.25, 0.5625, 0.3125), "sector reload restores global water order")
	# The same floor commands sample the clock before, at and after a layer change.
	var animation := ShaderMaterial.new()
	animation.shader = LiquidShader
	animation.set_shader_parameter(&"frames", _textures([Color.BLUE, Color.CYAN]))
	animation.set_shader_parameter(&"frame_count", 2.0)
	var payload: Array[Dictionary] = [_liquid(animation, false, 0, 1.0)]
	floor_view.set_sector(0, _textures([Color.WHITE]), _quad(512, Vector2.ZERO, -10), [],
		PackedInt32Array([0, 0, 0]), PackedInt32Array(), payload)
	floor_view.remove_sector(1)
	Liquid.set_frame_clock(1023)
	await _frames()
	expect(_near(_pixel(Vector3(0, 24, 0)), Color.BLUE),
		"water stays on the first image before the half-cycle")
	Liquid.set_frame_clock(1024)
	await _frames()
	expect(_near(_pixel(Vector3(0, 24, 0)), Color.CYAN),
		"water selects the second image at the half-cycle")
	var display := Preferences.current()
	display["detail"] = 0
	Preferences.apply(display)
	await _frames()
	expect(_near(_pixel(Vector3(0, 24, 0)), Color.BLUE), "detail 0 freezes water on layer 0")
	display["detail"] = 1
	Preferences.apply(display)
	await _frames()
	expect(_near(_pixel(Vector3(0, 24, 0)), Color.CYAN), "detail 1 animates the water surface")
	display["detail"] = 2
	Preferences.apply(display)
	Liquid.set_frame_clock(2048)
	await _frames()
	expect(_near(_pixel(Vector3(0, 24, 0)), Color.BLUE),
		"water wraps to the first image without rebuilding the floor")
	expect(_near(_pixel(Vector3.ZERO), Color.RED), "animated opaque water cannot overwrite early-pass actor")
	expect(_near(_pixel(Vector3(-24, 0, 0)), Color.YELLOW), "animated opaque water cannot overwrite early-pass deck/static")
	# 80E3EB2's exterior daylight branch uses white RGB; depth alpha still
	# belongs to the cell. An indoor profile must not take the white branch.
	var profile_owner := SectorView.new()
	var to_screen := func(point: Vector2i) -> Vector2: return Vector2(point)
	var daylight := {"flags16": 0, "interior40252": false, "transparency77188": 0}
	var themed := ShaderMaterial.new()
	themed.shader = LiquidShader
	themed.set_shader_parameter(&"frames", _textures([Color(0.8, 0.2, 0.0)]))
	var body := _liquid(themed, false, 0, 0.5)
	body["arrays"][Mesh.ARRAY_COLOR] = PackedColorArray([
		Color(0.5, 0.5, 0.5, 0.5), Color(0.5, 0.5, 0.5, 0.5),
		Color(0.5, 0.5, 0.5, 0.5), Color(0.5, 0.5, 0.5, 0.5)])
	var daylight_payload: Array[Dictionary] = [body]
	floor_view.set_sector(0, _textures([Color(1, 0.0, 0.0, 0.4)]),
		_quad(512, Vector2.ZERO, -10), [], PackedInt32Array([0, 0, 0]), PackedInt32Array(), daylight_payload)
	profile_owner.configure_native_corpse_environment(daylight, to_screen)
	await _frames()
	expect(_near(_pixel(Vector3(0, 24, 0)), Color(0.4, 0.1, 0.2)),
		"exterior daylight uses white water tint but still blends authored depth alpha")
	daylight["interior40252"] = true
	profile_owner.configure_native_corpse_environment(daylight, to_screen)
	await _frames()
	expect(_near(_pixel(Vector3(0, 24, 0)), Color(0.2, 0.05, 0.2)),
		"indoor water does not inherit the daylight-white override")
	await _set_sector(0, 0, Color.BLUE)
	daylight["transparency77188"] = 255
	profile_owner.configure_native_corpse_environment(daylight, to_screen)
	await _frames()
	_check_scene(Color(0.125, 0.125, 0.625), "full solar transparency removes only the reflection")
	daylight["transparency77188"] = 0
	profile_owner.configure_native_corpse_environment(daylight, to_screen)
	await _frames()
	_check_scene(Color(0.375, 0.125, 0.625), "solar intensity restores reflection without rebuilding")
	display["detail"] = 1
	Preferences.apply(display)
	await _frames()
	_check_scene(Color(0.125, 0.125, 0.625), "detail 1 suppresses the reflection with full sunlight")
	display["detail"] = 2
	Preferences.apply(display)
	await _frames()
	_check_scene(Color(0.375, 0.125, 0.625), "detail 2 restores the reflection")
	profile_owner.free()
	floor_view.remove_actor(actor.get_instance_id())
	capture.free()
	floor_view.free()
	finish()

func _check_scene(water: Color, label: String) -> void:
	expect(_near(_pixel(Vector3(0, 24, 0)), water), label + " blends all reflections BEFORE all water in encoded color")
	expect(_near(_pixel(Vector3(-24, 0, 0)), Color.YELLOW), label + " retains early-pass static over water")
	expect(_near(_pixel(Vector3.ZERO), Color.RED), label + " retains early-pass real model over water")

func _pixel(point: Vector3) -> Color:
	var pixel := Vector2i(camera.unproject_position(point))
	return root.get_texture().get_image().get_pixelv(pixel)

func _near(actual: Color, expected: Color) -> bool:
	return absf(actual.r - expected.r) < 0.04 and absf(actual.g - expected.g) < 0.04 and absf(actual.b - expected.b) < 0.04

func _frames() -> void:
	var deadline := Time.get_ticks_msec() + 10000
	while Time.get_ticks_msec() < deadline:
		await process_frame
		await RenderingServer.frame_post_draw
		if floor_view.is_settled():
			await process_frame
			await RenderingServer.frame_post_draw
			return
	expect(false, "liquid compositor publishes a complete generation before timeout")

func _set_sector(key: int, cell_x: int, color: Color) -> void:
	var fixture := Liquid.new(null)
	var authored := ShaderMaterial.new()
	authored.shader = LiquidShader
	authored.set_shader_parameter(&"frames", _textures([Color(1, 0, 0, 0.25)]))
	authored.set_shader_parameter(&"frame_count", 1.0)
	fixture._cache[0] = authored
	var reflected := await fixture.material_for(0, Callable(), true)
	var water := ShaderMaterial.new()
	water.shader = LiquidShader
	water.set_shader_parameter(&"frames", _textures([color]))
	water.set_shader_parameter(&"frame_count", 1.0)
	var payload: Array[Dictionary] = [_liquid(reflected, true, cell_x, 0.5), _liquid(water, false, cell_x, 0.5)]
	# Terrain textures carry A,R,G,B; liquid arrays use ordinary RGBA.
	floor_view.set_sector(key, _textures([Color(1, 0.25, 0.25, 0.25)]), _quad(512, Vector2.ZERO, -10), [],
		PackedInt32Array([cell_x, 0, 0]), PackedInt32Array(), payload)

func _liquid(material: ShaderMaterial, reflection: bool, cell_x: int, alpha: float) -> Dictionary:
	var arrays := _quad(512, Vector2.ZERO, 0)
	arrays[Mesh.ARRAY_COLOR] = PackedColorArray([Color(1, 1, 1, alpha), Color(1, 1, 1, alpha), Color(1, 1, 1, alpha), Color(1, 1, 1, alpha)])
	return {"material": material, "arrays": arrays, "metadata": PackedInt32Array([cell_x, 0, 0]), "reflection": reflection}

func _object(order: Vector3i, center: Vector2, color: Color) -> Dictionary:
	var arrays := _quad(8, center, 0)
	return {"shadows": [], "spans": [{"order": order, "admitted": true, "shadow": {}, "start": 0, "end": 6}],
		"idx": arrays[Mesh.ARRAY_INDEX], "pos": arrays[Mesh.ARRAY_VERTEX], "uv": arrays[Mesh.ARRAY_TEX_UV],
		"uv2": arrays[Mesh.ARRAY_TEX_UV2], "animation": PackedColorArray([Color(0, 0, 0, 0), Color(0, 0, 0, 0), Color(0, 0, 0, 0), Color(0, 0, 0, 0)]),
		"materials": {}, "texture": _textures([Color(color.a, color.r, color.g, color.b)])}

func _quad(half: float, center: Vector2, z: float) -> Array:
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(center.x - half, center.y + half, z), Vector3(center.x + half, center.y + half, z), Vector3(center.x + half, center.y - half, z), Vector3(center.x - half, center.y - half, z)])
	arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.DOWN])
	arrays[Mesh.ARRAY_TEX_UV2] = PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])
	arrays[Mesh.ARRAY_COLOR] = PackedColorArray([Color.WHITE, Color.WHITE, Color.WHITE, Color.WHITE])
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 0, 2, 3])
	return arrays

func _textures(colors: Array[Color]) -> Texture2DArray:
	var images: Array[Image] = []
	for color: Color in colors:
		var image := Image.create(2, 2, false, Image.FORMAT_RGBA8)
		image.fill(color)
		images.append(image)
	var texture := Texture2DArray.new()
	texture.create_from_images(images)
	return texture
