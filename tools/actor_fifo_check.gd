extends "res://checks/check.gd"
## Asset-free rendered regression for the real ModelCanvas/FloorView paths.
## Static FIFO cell placement and independent actor/capture retirement are checked.
const Floor := preload("res://view/floor_view.gd")
const Capture := preload("res://view/model_canvas.gd")
const Model := preload("res://view/model_view.gd")
class CountingModel extends "res://view/model_view.gd":
	var uploads := 0
	func upload_crop_palette() -> void:
		uploads += 1
		super.upload_crop_palette()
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
	floor_view.set_sector(0, _texture(Color.WHITE), _quad(64, Vector2.ZERO, -10), [], PackedInt32Array([0, 0, 0]), PackedInt32Array())
	var actor := CountingModel.new()
	root.add_child(actor)
	var mesh := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(64, 64)
	mesh.mesh = quad
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color.RED
	mesh.material_override = material
	actor.add_child(mesh)
	var capture := Capture.new()
	root.add_child(capture)
	capture.capture(actor)
	var phases: Array[Vector3i] = [Vector3i(3, -1, 0)]
	# Same-cell static must precede the actor, irrespective of chain index.
	floor_view.set_objects(0, _objects([Vector3i(3, 100, 5)], [Vector2.ZERO], 32))
	floor_view.set_actor(actor, capture, 100, 1, phases)
	await _frames()
	var image := root.get_texture().get_image()
	expect(image.get_pixel(64, 64).r > 0.8 and image.get_pixel(64, 64).b < 0.2,
		"same-cell static chain draws before dynamic actor")
	var original_items := _lifecycle_items(actor.get_instance_id())
	floor_view.set_actor(actor, capture, 100, 2, phases)
	await _frames()
	expect(not original_items.is_empty() and _lifecycle_items(actor.get_instance_id()) == original_items,
		"fractional placement with unchanged effective order keeps the published canvas items")
	var uploads := actor.uploads
	actor.position.x = 10000.0
	await _frames()
	expect(uploads > 0 and actor.uploads == uploads,
		"an offscreen crop performs no GPU palette upload")
	actor.position.x = 0.0
	await _frames()
	expect(actor.uploads > uploads, "a returning crop uploads its current palette before drawing")
	# One material spans cells before and after the actor. Earlier left blue
	# must be overdrawn by red; later right blue must still occlude red.
	floor_view.set_objects(0, _objects([Vector3i(3, 100, 0), Vector3i(3, 102, 0)], [Vector2(-16, 0), Vector2(16, 0)], 16))
	floor_view.set_actor(actor, capture, 101, 2, phases)
	await _frames()
	image = root.get_texture().get_image()
	expect(image.get_pixel(48, 64).r > 0.8 and image.get_pixel(48, 64).b < 0.2,
		"earlier same-material static cell does not occlude actor")
	expect(image.get_pixel(80, 64).b > 0.8 and image.get_pixel(80, 64).r < 0.2,
		"later same-material static cell still occludes actor")
	# A later actor move crosses the static boundary without static rebuild.
	floor_view.set_actor(actor, capture, 103, 3, phases)
	await _frames()
	image = root.get_texture().get_image()
	expect(image.get_pixel(80, 64).r > 0.8 and image.get_pixel(80, 64).b < 0.2,
		"actor-only order refresh crosses cached static cell boundary")
	# Matching zero-size support-grid aliases retain each occurrence. None
	# may advance across the later cell's distinct-material static item.
	floor_view.set_objects(0, _objects([Vector3i(3, 100, 0)], [Vector2(-16, 0)], 16))
	floor_view.set_objects(1, _objects([Vector3i(3, 101, 0)], [Vector2(16, 0)], 16))
	var aliases: Array[Vector3i] = [Vector3i(3, 0, 0), Vector3i(3, 1, 0), Vector3i(3, -1, 0)]
	floor_view.set_actor(actor, capture, 100, 4, aliases)
	await _frames()
	image = root.get_texture().get_image()
	expect(image.get_pixel(48, 64).r > 0.8 and image.get_pixel(48, 64).b < 0.2,
		"all same-cell actor aliases draw after their static chain")
	expect(image.get_pixel(80, 64).b > 0.8 and image.get_pixel(80, 64).r < 0.2,
		"three alias phases cannot escape across a later distinct-material static")
	floor_view.remove_actor(actor.get_instance_id())
	capture.free()
	await _raw_admission_frames()
	await _retired_actor_lifetime()
	await _late_capture_lifetime()
	finish()

## A raw trigger change may gate one same-cell/material span without changing
## geometry. The first current draw must contain its complete admission.
func _raw_admission_frames() -> void:
	floor_view.clear()
	floor_view.set_sector(0, _texture(Color.WHITE), _quad(64, Vector2.ZERO, -10),
		[], PackedInt32Array([0, 0, 0]), PackedInt32Array())
	var source := _objects([Vector3i(3, 100, 1), Vector3i(3, 100, 2), Vector3i(3, 100, 3)],
		[Vector2(-16, 0), Vector2(16, 0), Vector2(0, 16)], 8)
	source["spans"][0]["trigger"] = 1
	source["spans"][1]["trigger"] = 2
	source["spans"][2]["trigger"] = -1
	var alias: Dictionary = source["spans"][0].duplicate()
	alias["order"] = Vector3i(3, 100, 4)
	alias["admitted"] = false
	source["spans"].append(alias)
	floor_view.set_objects(0, source)
	await _frames()
	var image := root.get_texture().get_image()
	expect(image.get_pixel(48, 64) == Color.BLUE and image.get_pixel(80, 64) == Color.BLUE,
		"independent same-material conditional spans start with real visible pixels")
	source["spans"][0]["admitted"] = false
	floor_view.invalidate_objects()
	await _next_raw_frame("single-span rejection")
	image = root.get_texture().get_image()
	expect(image.get_pixel(48, 64) == Color.WHITE and image.get_pixel(80, 64) == Color.BLUE,
		"raw rejection removes only its isolated same-cell/material span")
	alias["admitted"] = true
	source["spans"][1]["admitted"] = false
	floor_view.invalidate_objects()
	await _next_raw_frame("independent alias restoration")
	image = root.get_texture().get_image()
	expect(image.get_pixel(48, 64) == Color.BLUE and image.get_pixel(80, 64) == Color.WHITE,
		"initially hidden native alias restores independently of its same-material neighbor")
	expect(image.get_pixel(64, 48) == Color.BLUE,
		"unconditional same-material span survives raw rejection")
	alias["admitted"] = false
	floor_view.invalidate_objects()
	await _next_raw_frame("reverse alias rejection")
	expect(root.get_texture().get_image().get_pixel(48, 64) == Color.WHITE,
		"rejecting every alias removes their composed body pixels")


func _next_raw_frame(label: String) -> void:
	expect(not floor_view.is_settled(), label + " refuses the old presented admission")
	await process_frame
	await RenderingServer.frame_post_draw
	expect(floor_view.is_settled(), label + " is fully presented after the next actual draw")


## Freed Dictionary values must retire through the real compositor, including
## when only one side of capture ownership was destroyed before the next sync.
func _retired_actor_lifetime() -> void:
	floor_view.clear()
	floor_view.set_sector(0, _texture(Color.WHITE), _quad(64, Vector2.ZERO, -10),
		[], PackedInt32Array([0, 0, 0]), PackedInt32Array())
	floor_view.set_objects(0, _objects([Vector3i(3, 100, 0)], [Vector2.ZERO], 8))
	var survivor := _lifecycle_actor(Vector2(32, -32), Color.GREEN, 1)
	await _frames()
	var static_root: RID = floor_view._displayed.root
	var static_items: Array[RID] = floor_view._displayed.items.duplicate()
	var survivor_items: int = floor_view._actor_items.size()
	var survivor_groups: int = floor_view._actor_groups.size()
	for mode in ["capture-only", "model-only", "both"]:
		var retired := _lifecycle_actor(Vector2(-32, 0), Color.RED, 2)
		await _frames()
		expect(root.get_texture().get_image().get_pixel(32, 64) == Color.RED,
			mode + " starts with visible real model pixels")
		var owned := _lifecycle_items(retired["id"])
		var surviving_rids := _lifecycle_items(survivor["id"])
		expect(not owned.is_empty(), mode + " starts with owned actor RIDs")
		_free_lifecycle_actor(retired, mode)
		# Explicit unregistration exercises immediate RID retirement before
		# automatic pre-draw sync has any opportunity to rebuild actor order.
		floor_view.remove_actor(retired["id"])
		_expect_retired_actor(retired["id"], owned, mode)
		for rid: RID in surviving_rids:
			expect(floor_view._actor_items.has(rid),
				mode + " immediate retirement leaves survivor RIDs untouched")
		await _frames()
		var image := root.get_texture().get_image()
		expect(image.get_pixel(32, 64) == Color.WHITE,
			mode + " removes the old composed sprite")
		_expect_lifecycle_survivor(image, survivor, static_root, static_items, mode)
		expect(floor_view._actor_items.size() == survivor_items
			and floor_view._actor_groups.size() == survivor_groups,
			mode + " returns to survivor-only RID ownership")
		expect(not is_instance_valid(retired["capture"])
			or not retired["capture"]._requested_render_parent.is_valid(),
			mode + " releases its producer dependency")
		if is_instance_valid(retired["capture"]):
			retired["capture"].free()
		if is_instance_valid(retired["model"]):
			retired["model"].free()

	# One pre-draw sync must retire every invalid actor without interrupting
	# the valid actor, including a capture-only deletion with a surviving model.
	var positions: Array[Vector2] = [Vector2(-32, 32), Vector2(32, 32), Vector2(-32, -32)]
	var modes := ["capture-only", "model-only", "both"]
	var retired_actors: Array[Dictionary] = []
	var retired_items: Array[Array] = []
	for index in positions.size():
		retired_actors.append(_lifecycle_actor(positions[index], Color.RED, index + 2))
	await _frames()
	var before := root.get_texture().get_image()
	for index in positions.size():
		var pixel := Vector2i(64 + positions[index].x, 64 - positions[index].y)
		expect(before.get_pixelv(pixel) == Color.RED, modes[index] + " mixed actor starts visible")
		retired_items.append(_lifecycle_items(retired_actors[index]["id"]))
		expect(not retired_items[index].is_empty(), modes[index] + " mixed actor owns real RIDs")
	for index in positions.size():
		_free_lifecycle_actor(retired_actors[index], modes[index])
	await _frames()
	var after := root.get_texture().get_image()
	for index in positions.size():
		var retired := retired_actors[index]
		var pixel := Vector2i(64 + positions[index].x, 64 - positions[index].y)
		expect(after.get_pixelv(pixel) == Color.WHITE, modes[index] + " mixed sprite disappears")
		_expect_retired_actor(retired["id"], retired_items[index], modes[index] + " mixed")
		expect(not is_instance_valid(retired["capture"]),
			modes[index] + " mixed invalid capture ownership drains")
		if is_instance_valid(retired["model"]):
			retired["model"].free()
	_expect_lifecycle_survivor(after, survivor, static_root, static_items, "mixed retirement")
	expect(floor_view._actors.size() == 1 and floor_view._actor_items.size() == survivor_items
		and floor_view._actor_groups.size() == survivor_groups,
		"mixed retirement keeps exactly the survivor's registration and RIDs")

	# Exit before sync sees the invalid capture: binding teardown must guard
	# the freed Dictionary value, then release all raw commands exactly once.
	var exiting := _lifecycle_actor(Vector2(-32, 0), Color.RED, 2)
	await _frames()
	_free_lifecycle_actor(exiting, "both")
	root.remove_child(floor_view)
	expect(floor_view._actor_items.is_empty() and floor_view._actor_groups.is_empty()
		and floor_view._actor_commands.is_empty() and floor_view._actor_order.is_empty()
		and floor_view._displayed == null and floor_view._build == null
		and floor_view._retired.is_empty() and floor_view._items.is_empty(),
		"tree exit with already-freed actors releases all raw RID ownership")
	expect(not survivor["capture"]._requested_render_parent.is_valid(),
		"tree exit restores the surviving producer's natural viewport parent")
	await _independent_capture(survivor["capture"], Color.GREEN, "freed-actor consumer exit")
	root.add_child(floor_view)
	await _frames()
	expect(not floor_view._actors.has(exiting["id"]),
		"reentry retires the invalid registration left at tree exit")
	_expect_lifecycle_survivor(root.get_texture().get_image(), survivor,
		floor_view._displayed.root, floor_view._displayed.items.duplicate(), "freed-actor reentry")
	floor_view.remove_actor(exiting["id"])
	floor_view.remove_actor(survivor["id"])
	survivor["capture"].free()


func _lifecycle_actor(position: Vector2, color: Color, sequence: int) -> Dictionary:
	var model := Model.new()
	root.add_child(model)
	model.position = Vector3(position.x, position.y, 0)
	var mesh := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(16, 16)
	mesh.mesh = quad
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = color
	mesh.material_override = material
	model.add_child(mesh)
	var target := Capture.new()
	root.add_child(target)
	target.capture(model)
	var phases: Array[Vector3i] = [Vector3i(3, -1, 0)]
	floor_view.set_actor(model, target, 100, sequence, phases)
	return {"id": model.get_instance_id(), "model": model, "capture": target}


func _free_lifecycle_actor(actor: Dictionary, mode: String) -> void:
	if mode == "capture-only":
		# Capture normally owns its model subtree. Detach it to exercise the
		# independent-lifetime case, not an accidental both-freed control.
		actor["model"].reparent(root, true)
		actor["model"].hide()
		actor["capture"].free()
	else:
		actor["model"].free()
		if mode == "both":
			actor["capture"].free()
	expect(is_instance_valid(actor["model"]) == (mode == "capture-only")
		and is_instance_valid(actor["capture"]) == (mode == "model-only"),
		mode + " has the intended independent lifetime")


func _lifecycle_items(id: int) -> Array[RID]:
	var items: Array[RID] = []
	for rid: RID in floor_view._actor_items:
		var entry: Dictionary = floor_view._actor_items[rid]
		if entry["actor"]["model"].get_instance_id() == id:
			items.append(rid)
	return items


func _expect_retired_actor(id: int, items: Array, label: String) -> void:
	expect(not floor_view._actors.has(id), label + " erases invalid registration")
	for rid: RID in items:
		expect(not floor_view._actor_items.has(rid), label + " releases each actor RID")
	for entry: Dictionary in floor_view._actor_commands:
		expect(is_instance_valid(entry["actor"]["model"])
			and entry["actor"]["model"].get_instance_id() != id,
			label + " leaves no stale submitted command")
	for entry: Dictionary in floor_view._actor_order:
		expect(is_instance_valid(entry["actor"]["model"])
			and entry["actor"]["model"].get_instance_id() != id,
			label + " leaves no stale actor order")


func _expect_lifecycle_survivor(image: Image, survivor: Dictionary, static_root: RID,
		static_items: Array[RID], label: String) -> void:
	expect(image.get_pixel(96, 96) == Color.GREEN, label + " preserves the survivor sprite")
	expect(image.get_pixel(64, 64) == Color.BLUE and image.get_pixel(8, 8) == Color.WHITE,
		label + " preserves authored static and floor pixels")
	expect(floor_view._displayed.root == static_root and floor_view._displayed.items == static_items,
		label + " does not rebuild or retire static commands")
	expect(survivor["capture"]._requested_render_parent == floor_view._target.get_viewport_rid(),
		label + " keeps the survivor's producer dependency")


## Late spawn and consumer teardown must use fresh model pixels, not a cached
## capture or a static sprite that happens to share the expected color.
func _late_capture_lifetime() -> void:
	floor_view.clear()
	var owner := Node3D.new()
	root.add_child(owner)
	floor_view.reparent(owner, false)
	floor_view.set_sector(0, _texture(Color.WHITE), _quad(64, Vector2.ZERO, -10),
		[], PackedInt32Array([0, 0, 0]), PackedInt32Array())
	floor_view.set_objects(0, _objects([Vector3i(3, 100, 5)], [Vector2.ZERO], 32))
	await _frames()
	var actor := Model.new()
	owner.add_child(actor)
	var mesh := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(32, 32)
	mesh.mesh = quad
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color.GREEN
	mesh.material_override = material
	actor.add_child(mesh)
	var capture := Capture.new()
	owner.add_child(capture)
	capture.capture(actor)
	var phases: Array[Vector3i] = [Vector3i(3, -1, 0)]
	floor_view.set_actor(actor, capture, 100, 1, phases)
	await _frames()
	expect(root.get_texture().get_image().get_pixel(64, 64) == Color.GREEN,
		"late-created real capture draws after the already-active compositor")
	root.remove_child(owner)
	root.add_child(owner)
	await _frames()
	await _fresh_composed_color(material, Color.RED, "common owner reentry")
	owner.remove_child(capture)
	owner.add_child(capture)
	await _frames()
	await _fresh_composed_color(material, Color.GREEN, "capture-only reentry")
	floor_view.clear()
	material.albedo_color = Color.RED
	await _independent_capture(capture, Color.RED, "consumer clear")
	floor_view.set_sector(0, _texture(Color.WHITE), _quad(64, Vector2.ZERO, -10),
		[], PackedInt32Array([0, 0, 0]), PackedInt32Array())
	floor_view.set_objects(0, _objects([Vector3i(3, 100, 5)], [Vector2.ZERO], 32))
	await _frames()
	expect(root.get_texture().get_image().get_pixel(64, 64) == Color.RED,
		"new compositor output draws retained capture without re-registration")
	owner.remove_child(floor_view)
	material.albedo_color = Color.GREEN
	await _independent_capture(capture, Color.GREEN, "consumer tree exit")
	owner.add_child(floor_view)
	await _frames()
	expect(root.get_texture().get_image().get_pixel(64, 64) == Color.GREEN,
		"compositor tree reentry draws retained capture and current phases")
	floor_view.remove_actor(actor.get_instance_id())
	await _frames()
	expect(root.get_texture().get_image().get_pixel(64, 64) == Color.BLUE,
		"actor unregistration removes its composed pixels")
	floor_view.free()
	material.albedo_color = Color.RED
	await _independent_capture(capture, Color.RED, "unregistration and consumer destruction")
	capture.free()
	owner.free()


func _independent_capture(capture: Node3D, expected: Color, label: String) -> void:
	await process_frame
	capture.set_active(true)
	var rect: Rect2i = capture.sync(camera)
	expect(rect.has_area(), label + " retains a current real capture")
	await RenderingServer.frame_post_draw
	var image: Image = capture.texture().get_image()
	expect(image.get_pixel(image.get_width() >> 1, image.get_height() >> 1) == expected,
		label + " permits surviving capture to render changed model pixels")


func _fresh_composed_color(material: StandardMaterial3D, expected: Color, label: String) -> void:
	material.albedo_color = expected
	await process_frame
	await RenderingServer.frame_post_draw
	expect(root.get_texture().get_image().get_pixel(64, 64) == expected,
		label + " presents the current color, not the previous capture frame")

func _frames() -> void:
	var deadline := Time.get_ticks_msec() + 10000
	while Time.get_ticks_msec() < deadline:
		await process_frame
		await RenderingServer.frame_post_draw
		if floor_view.is_settled():
			# One more complete frame samples the private target dependency too.
			await process_frame
			await RenderingServer.frame_post_draw
			return
	expect(false, "compositor settles before timeout")


func _texture(color: Color) -> Texture2DArray:
	var image := Image.create(2, 2, false, Image.FORMAT_RGBA8)
	image.fill(color)
	var texture := Texture2DArray.new()
	texture.create_from_images([image])
	return texture

func _quad(half: float, center: Vector2, z: float) -> Array:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(center.x-half, center.y+half, z), Vector3(center.x+half, center.y+half, z), Vector3(center.x+half, center.y-half, z), Vector3(center.x-half, center.y-half, z)])
	arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)])
	arrays[Mesh.ARRAY_TEX_UV2] = PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])
	arrays[Mesh.ARRAY_COLOR] = PackedColorArray([Color.WHITE, Color.WHITE, Color.WHITE, Color.WHITE])
	return arrays

func _objects(orders: Array[Vector3i], centers: Array[Vector2], half: float) -> Dictionary:
	var vertices := PackedVector3Array()
	var uvs := PackedVector2Array()
	var layers := PackedVector2Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	var spans: Array = []
	for i in orders.size():
		var arrays := _quad(half, centers[i], 0)
		var first := vertices.size()
		var start := indices.size()
		vertices.append_array(arrays[Mesh.ARRAY_VERTEX])
		uvs.append_array(arrays[Mesh.ARRAY_TEX_UV])
		layers.append_array(arrays[Mesh.ARRAY_TEX_UV2])
		colors.append_array(PackedColorArray([Color(0, 0, 0, 0), Color(0, 0, 0, 0), Color(0, 0, 0, 0), Color(0, 0, 0, 0)]))
		indices.append_array(PackedInt32Array([first, first+1, first+2, first, first+2, first+3]))
		spans.append({"order": orders[i], "admitted": true, "shadow": {}, "start": start, "end": indices.size()})
	return {"shadows": [], "spans": spans, "idx": indices, "pos": vertices, "uv": uvs,
		"uv2": layers, "animation": colors, "materials": {}, "texture": _texture(Color(1, 0, 0, 1))}
