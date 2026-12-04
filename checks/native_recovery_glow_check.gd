extends "res://checks/check.gd"
## Authored GPU behavior: native ONE/ONE ignores texture alpha, mesh UVs repeat,
## depth testing survives the overlay, and removing it restores the base image.
const Glow := preload("res://shaders/native_recovery_glow.gdshader")
const Capture := preload("res://view/model_canvas.gd")
const NativeBody := preload("res://shaders/native_object.gdshader")
var capture: Node3D
var camera: Camera3D
var viewport: SubViewport
var mesh: MeshInstance3D
var glow: ShaderMaterial

func _init() -> void:
	super()
	allow_frames(30000)
	_run.call_deferred()

func _run() -> void:
	if not expect(RenderingServer.get_rendering_device() != null,
			"native recovery glow requires actual RenderingDevice/Vulkan pixels"):
		finish()
		return
	viewport = SubViewport.new()
	viewport.size = Vector2i(96, 96)
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	camera = Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 3.0
	camera.position = Vector3(0, 0, 5)
	viewport.add_child(camera)
	camera.make_current()
	mesh = MeshInstance3D.new()
	mesh.mesh = BoxMesh.new()
	var base := StandardMaterial3D.new()
	# Native model_to_port reflects handedness; the source-compatible shader
	# culls front faces in this converted space, unlike Godot's authored box.
	mesh.scale.x = -1.0
	base.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	base.albedo_color = Color(0, 0, 0.25, 1)
	mesh.material_override = base
	viewport.add_child(mesh)
	base.cull_mode = BaseMaterial3D.CULL_FRONT
	var model := Node3D.new()
	viewport.add_child(model)
	mesh.reparent(model, false)
	capture = Capture.new()
	viewport.add_child(capture)
	capture.capture(model)
	var baseline: Image = await _image()
	var blue := _center(baseline)
	var texture := Image.create(2, 2, false, Image.FORMAT_RGBA8)
	texture.fill(Color(128.0 / 255.0, 0, 0, 0))
	glow = ShaderMaterial.new()
	glow.shader = Glow
	glow.render_priority = 1
	glow.set_shader_parameter("glow_texture", ImageTexture.create_from_image(texture))
	glow.set_shader_parameter("uv_scroll", 0.0)
	mesh.material_overlay = glow
	var lit: Image = await _image()
	var added := _center(lit)
	expect(absf(added.r - 128.0 / 255.0) <= 3.0 / 255.0 and added.g <= 1.0 / 255.0
		and absf(added.b - blue.b) <= 3.0 / 255.0,
		"zero-alpha source RGB still adds once, preserving destination blue: %s -> %s" % [blue, added])
	texture.fill(Color(0, 0, 128.0 / 255.0, 0))
	glow.set_shader_parameter("glow_texture", ImageTexture.create_from_image(texture))
	var overlap := _center(await _image())
	expect(absf(overlap.b - (blue.b + 128.0 / 255.0)) <= 3.0 / 255.0,
		"native same-channel addition occurs in encoded framebuffer RGB: %s + 128/255 -> %s" % [blue, overlap])
	texture.fill(Color(0, 0, 1, 0))
	glow.set_shader_parameter("glow_texture", ImageTexture.create_from_image(texture))
	var saturated := _center(await _image())
	expect(saturated.b >= 254.0 / 255.0 and saturated.r <= 1.0 / 255.0 and saturated.g <= 1.0 / 255.0,
		"encoded ONE/ONE clamps each color channel at the framebuffer boundary: %s" % saturated)
	texture.fill(Color(128.0 / 255.0, 0, 0, 0))
	texture.set_pixel(1, 0, Color(0, 0.4, 0, 0))
	texture.set_pixel(0, 1, Color(0.3, 0, 0.2, 0))
	texture.set_pixel(1, 1, Color(0.1, 0.2, 0, 0))
	glow.set_shader_parameter("glow_texture", ImageTexture.create_from_image(texture))
	glow.set_shader_parameter("uv_scroll", 0.25)
	var patterned: Image = await _image()
	glow.set_shader_parameter("uv_scroll", 1.25)
	expect((await _image()).get_data() == patterned.get_data(),
		"whole-period nonuniform mesh UV translation repeats instead of clamping or using shader TIME")
	var blocker := MeshInstance3D.new()
	blocker.mesh = BoxMesh.new()
	blocker.position.z = 1.5
	blocker.scale = Vector3(0.5, 0.5, 0.1)
	var green := StandardMaterial3D.new()
	green.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	green.albedo_color = Color(0, 0.25, 0, 1)
	blocker.material_override = green
	model.add_child(blocker)
	var hidden: Image = await _image()
	var covered := _center(hidden)
	expect(covered.r <= 1.0 / 255.0 and covered.g > 0.2 and covered.b <= 1.0 / 255.0,
		"front geometry depth occludes the same-mesh recovery overlay: %s" % covered)
	blocker.free()
	mesh.material_overlay = null
	expect((await _image()).get_data() == baseline.get_data(),
		"effect retirement restores the exact unchanged base image")
	var skin := Image.create(2, 2, false, Image.FORMAT_RGBA8)
	skin.fill(Color(0, 0, 128.0 / 255.0, 128.0 / 255.0))
	var body := ShaderMaterial.new()
	body.shader = NativeBody
	body.set_shader_parameter("skin", ImageTexture.create_from_image(skin))
	body.set_shader_parameter("native_view_normal_from_world", Basis.IDENTITY)
	body.set_shader_parameter("light_direction", Vector3.ZERO)
	body.set_shader_parameter("half_vector", Vector3.ZERO)
	body.set_shader_parameter("ambient_value", 1.0)
	mesh.material_override = body
	var partial := _center(await _image())
	var coverage := 128.0 / 255.0
	expect(absf(partial.b - coverage * coverage) <= 3.0 / 255.0 \
		and absf(partial.a - coverage) <= 2.0 / 255.0,
		"partial body alpha blends encoded RGB without gamma/premultiplication drift: %s" % partial)
	texture.fill(Color(0, 0, 128.0 / 255.0, 0))
	glow.set_shader_parameter("glow_texture", ImageTexture.create_from_image(texture))
	mesh.material_overlay = glow
	var partial_glow := _center(await _image())
	expect(absf(partial_glow.b - (coverage * coverage + coverage)) <= 3.0 / 255.0 \
		and absf(partial_glow.a - partial.a) <= 1.0 / 255.0,
		"recovery adds full encoded RGB while retaining partial base coverage: %s" % partial_glow)
	skin.fill(Color(0, 0, 0.5, 64.0 / 255.0))
	body.set_shader_parameter("skin", ImageTexture.create_from_image(skin))
	var cutout := _center(await _image())
	expect(absf(cutout.b - coverage) <= 3.0 / 255.0 and cutout.a <= 1.0 / 255.0,
		"additive RGB survives alpha-zero cutout pixels without becoming opaque: %s" % cutout)
	mesh.material_overlay = null
	var retired := _center(await _image())
	expect(retired == Color(0, 0, 0, 0), "retirement clears alpha-zero glow RGB as well as coverage: %s" % retired)
	await _check_uploaded_skin_bounds()
	viewport.free()
	finish()

func _check_uploaded_skin_bounds() -> void:
	var models := Sacred.Models.new(Sacred.Pak.new(Sacred.find_install().path_join("pak/models.pak")))
	var view := ModelView.new()
	viewport.add_child(view)
	if not expect(view.setup(models, models.index_of("WOLF.GRN"), false), "authored weighted model mounts"):
		return
	view.scale = Vector3.ONE * 0.02
	var skeleton := view.get_node("Skeleton") as Skeleton3D
	var body := skeleton.get_node("Mesh") as MeshInstance3D
	var skin_capture := Capture.new()
	viewport.add_child(skin_capture)
	skin_capture.capture(view)
	if not expect(body.mesh.has_meta(&"source_skin_bounds"), "uploaded skin carries CPU bounds; first capture needs no GPU readback"):
		return
	await process_frame
	while not skin_capture.color_ready():
		await process_frame
	view.prepare_render()
	var fast: Rect2i = skin_capture.sync(camera)
	var fast_pick: Rect2i = skin_capture.pick_bounds()
	# Clear the seed and invalidate to acquire the renderer's independently decoded weights.
	body.mesh.emit_changed()
	expect(not body.mesh.has_meta(&"source_skin_bounds"), "mesh edits invalidate the source bounds")
	expect(fast.has_area() and skin_capture.sync(camera) == fast and skin_capture.pick_bounds() == fast_pick,
		"CPU bounds and GPU-readback bounds agree at the crop and picking boundary")

func _image() -> Image:
	await process_frame
	while not capture.color_ready():
		await process_frame
	capture.sync(camera)
	await RenderingServer.frame_post_draw
	await process_frame
	capture.sync(camera)
	await RenderingServer.frame_post_draw
	return capture.texture().get_image()

func _center(image: Image) -> Color:
	return image.get_pixel(image.get_width() / 2, image.get_height() / 2)
