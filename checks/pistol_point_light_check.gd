extends "res://checks/check.gd"
## Vulkan framebuffer gate against the owned Gold mount; no simulation or save.
const NativeProjection := preload("res://view/native_actor_shadow.gd")
const CELL := Vector2(2330.486083984375, 1245.4898681640625)
const FACING := Vector2(-0.9033134579658508, 0.42898112535476685)
const DWARF := 8
const PISTOL := 1856
const ASTRALA_SHIELD := 4087


func _init() -> void:
	super()
	allow_frames(45000)
	_run.call_deferred()


func _run() -> void:
	if not expect(RenderingServer.get_rendering_device() != null, "requires actual Vulkan framebuffer pixels"):
		finish(); return
	var install := Sacred.find_install()
	var manifest := preload("res://formats/mod_manifest.gd").new(install)
	if not expect(not install.is_empty() and Sacred.Pak.configure_profile(manifest).is_empty(),
			"mount the owned Gold source: " + manifest.error_text()):
		finish(); return
	var models := Sacred.Models.new(Sacred.Pak.new(install.path_join("pak/models.pak")))
	var items := Sacred.Items.new(Sacred.Pak.new(install.path_join("pak/items.pak")))
	var creatures := Sacred.Creatures.new(install.path_join("pak"))
	var tex := Sacred.Pak.new(install.path_join("pak/texture.pak"))
	var world := Sacred.World.new(install.path_join("world"))
	var statics := Sacred.Statics.new(Sacred.Pak.new(install.path_join("world/static.pak")))
	var interior := Interior.new(world, statics, Interior.Triggers.new(install.path_join("world/triggers.pak")))
	var camera := IsoCamera.new()
	var sector := SectorView.new()
	sector.setup(camera, tex, Sacred.Tiles.new(install.path_join("pak/tiles.pak")), world, statics, null,
		items, {"objects": false, "interior": interior})
	sector.set_settle_mode(true)
	sector.sector_built.connect(func(_key: int, _node: Node3D) -> void:
		camera.set_zoom_index(0)
		camera.look_at_cell(CELL), CONNECT_ONE_SHOT)
	root.add_child(camera)
	root.add_child(sector)
	await sector.load_region(int(CELL.x) / Sacred.SECT, int(CELL.y) / Sacred.SECT, 0)
	print("pistol point: mounted terrain at %d ms" % Time.get_ticks_msec())
	interior.place_focus(CELL, DWARF, 1)
	RenderingServer.global_shader_parameter_set(&"native_gear_tick", 650)

	var body := PlayerView.new(models, items.name_of(DWARF), tex)
	if not expect(body.node != null and body.model_index == 722, "mounted Dwarf body 722"):
		finish(); return
	root.add_child(body.node)
	body.configure_actor(DWARF, items, creatures)
	body.update_native_actor(CELL, FACING, 0.0, interior.support_ref(), false, 2, false, false)
	sector.place_actor(body.node, DWARF, CELL, interior.support_ref(), interior.support_layer())
	var actor: Dictionary = sector._scene_actors[body.node.get_instance_id()]
	var capture: Node3D = actor["capture"]
	var ground := NativeProjection.lattice_to_native(Vector2(Vector2i(CELL * NativeProjection.CELL_UNITS)))
	var center := Vector3(ground.x, ground.y, 36.0)
	# The port crop's visible side uses the reflected native depth axis.
	var eye := NativeProjection.CAMERA.transposed() * Vector3.FORWARD
	var near := center + eye * 90.0

	print("pistol point: mounted pose at %d ms" % Time.get_ticks_msec())
	while not sector.is_settled():
		await RenderingServer.frame_post_draw
	var baseline := await _frame(capture)
	var floor_before := root.get_texture().get_image()
	var bounds: Rect2i = sector._floor_view._actors[body.node.get_instance_id()]["rect"]
	if not expect(baseline.get_used_rect().has_area() and bounds.has_area(),
			"the real mounted Dwarf appears in the admitted private model target"):
		finish(); return
	var bind := body.update_native_pistol_light
	bind.call(near)
	var lit := await _frame(capture)
	var floor_after := root.get_texture().get_image()
	var origin := camera.position
	camera.position.x += camera.size * 16.0 / root.get_visible_rect().size.y
	bind.call(near)
	var recropped := await _frame(capture)
	camera.position = origin
	expect(lit.get_data() == recropped.get_data(),
		"rebinding the same point during a pixel-aligned pan preserves the model capture")
	bind.call(center + eye * 280.0)
	var far := await _frame(capture)
	bind.call(center - eye * 90.0)
	var back := await _frame(capture)
	bind.call()
	var retired := await _frame(capture)
	bind.call(near)
	await _frame(capture)
	bind.call(Vector3(NAN, 0.0, 0.0))
	var disabled := await _frame(capture)
	var near_delta := _brightening(baseline, lit)
	var far_delta := _brightening(baseline, far)
	var back_delta := _brightening(baseline, back)
	expect(near_delta > far_delta and far_delta > 0.0 and near_delta > back_delta,
		"the close point on the visible side is stronger, and the 280-unit control remains visible: %s" %
		[Vector3(near_delta, far_delta, back_delta)])
	expect(baseline.get_data() == retired.get_data() and baseline.get_data() == disabled.get_data(),
		"retirement and invalidated light both restore the exact disabled capture")
	_check_floor(floor_before, floor_after, bounds)

	# The socket enters the tree after capture AND after the point is set.
	bind.call(near)
	if not expect(body.equip_item(models, items, PISTOL, 1)
			and body.equip_item(models, items, ASTRALA_SHIELD, 2), "late mounted pistol and mode-one shield dock"):
		finish(); return
	body._mesh.hide()
	var model := body.node as ModelView
	var pistol := model.attached_piece(ModelView.SOCKET_MAIN)
	var shield := model.attached_piece(ModelView.SOCKET_OFF)
	if not expect(pistol != null and shield != null, "live socket meshes are present"):
		finish(); return
	shield.hide()
	var pistol_lit := await _frame(capture)
	bind.call()
	var pistol_base := await _frame(capture)
	var pistol_delta := _brightening(pistol_base, pistol_lit)
	expect(pistol_delta > 0.0, "the already-active light reaches a late-mounted pistol")
	pistol.hide()
	shield.show()
	var shield_base := await _frame(capture)
	bind.call(near)
	var shield_lit := await _frame(capture)
	var shield_delta := _brightening(shield_base, shield_lit)
	expect(shield_delta > 0.0, "the real mode-one shield base changes with the light")

	# Zero just the lit skin RGB on the mounted material; preserve real unlit scroll and glow.
	var mesh := shield.find_child("Mesh", true, false) as MeshInstance3D
	var black := Image.create_empty(1, 1, false, Image.FORMAT_RGBA8)
	black.fill(Color.BLACK)
	var black_skin := ImageTexture.create_from_image(black)
	for surface in mesh.get_surface_override_material_count():
		var material := mesh.get_surface_override_material(surface) as ShaderMaterial
		if not expect(material != null and material.get_shader_parameter(&"gear_mode") == 1,
				"the fixture draws Gold's actual lit base with unlit mode-one underlay and glow"):
			finish(); return
		material.set_shader_parameter(&"skin", black_skin)
	var underlay_lit := await _frame(capture)
	bind.call()
	var underlay := await _frame(capture)
	expect(underlay.get_used_rect().has_area() and _brightening(underlay, shield_base) > 0.0
		and underlay.get_data() == underlay_lit.get_data(),
		"isolated native underlay/glow draws but its pixels are byte-identical with and without the point")

	for pair in [["body-off", baseline], ["body-near", lit], ["body-far", far], ["body-back", back],
		["pistol-off", pistol_base], ["pistol-on", pistol_lit],
		["shield-off", shield_base], ["shield-on", shield_lit], ["shield-underlay", underlay],
		["scene-off", floor_before], ["scene-on", floor_after]]:
		expect((pair[1] as Image).save_png("user://pistol-point-%s.png" % pair[0]) == OK, "save private framebuffer evidence")
	print("pistol point: renderer=%s near=%.3f far=%.3f back=%.3f pistol=%.3f shield=%.3f" %
		[RenderingServer.get_current_rendering_method(), near_delta, far_delta, back_delta, pistol_delta, shield_delta])
	finish()


func _frame(capture: Node3D) -> Image:
	await process_frame
	await RenderingServer.frame_post_draw
	return capture.texture().get_image()


func _brightening(before: Image, after: Image) -> float:
	if not expect(before.get_size() == after.get_size(), "changing only the light never changes the crop bounds"):
		return 0.0
	var amount := 0.0
	for y in before.get_height():
		for x in before.get_width():
			var a := before.get_pixel(x, y)
			var b := after.get_pixel(x, y)
			amount += maxf(0.0, b.r + b.g + b.b - a.r - a.g - a.b)
	return amount


func _check_floor(before: Image, after: Image, bounds: Rect2i) -> void:
	var size := before.get_size()
	var crop := bounds.grow(2).intersection(Rect2i(Vector2i.ZERO, size))
	var outside := [Rect2i(0, 0, size.x, crop.position.y), Rect2i(0, crop.end.y, size.x, size.y - crop.end.y),
		Rect2i(0, crop.position.y, crop.position.x, crop.size.y),
		Rect2i(crop.end.x, crop.position.y, size.x - crop.end.x, crop.size.y)]
	expect(before.get_size() == after.get_size() and _brightening(before.get_region(crop), after.get_region(crop)) > 0.0,
		"the point also reaches the composed frame inside the actor crop")
	for strip: Rect2i in outside:
		if strip.has_area():
			expect(before.get_region(strip).get_data() == after.get_region(strip).get_data(),
				"visible floor pixels outside the actor crop are untouched")
