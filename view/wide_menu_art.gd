extends Control
## Extends a centered retail menu without sampling its labels or models:
## wings beside windows wider than 4:3, bands above and below narrower ones.

const Art := preload("res://shaders/wide_menu_art.gdshader")
const CANVAS := Vector2(1024, 768)
const EDGE := 32

var _selector: bool
# Left wing, right wing, top band, bottom band.
var _panels: Array[ColorRect] = []
var _art := -1
var _room := Vector2.ZERO
var _layers: Array[CanvasItem] = []
var _palettes: Dictionary = {}
var _pending: Dictionary[int, bool] = {}

func _init(selector: bool) -> void:
	_selector = selector
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	hide()
	for i in 4:
		var panel := ColorRect.new()
		panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(panel)
		_panels.append(panel)

func set_art(profile: int, layers: Array[CanvasItem]) -> void:
	_art = profile
	_layers = layers
	_refresh()

func fit(reference_size: Vector2) -> void:
	_room = (reference_size - CANVAS) * 0.5
	_refresh()

func _refresh() -> void:
	var wings := _room.x > 0.001
	var bands := _room.y > 0.001
	if not (wings or bands) or _art < 0 or not is_inside_tree() or DisplayServer.get_name() == "headless":
		hide()
		return
	if not _palettes.has(_art):
		hide()
		if not _pending.has(_art):
			_sample(_art)
		return
	var materials: Array = _palettes[_art]
	# Leave one viewport pixel of bleed at the outer edge for raster rounding.
	var bleed := 1.0 / get_global_transform_with_canvas().x.length()
	var wing := _room.x + bleed
	var band := _room.y + bleed
	for i in 4:
		var panel := _panels[i]
		var material: ShaderMaterial = materials[i]
		panel.material = material
		if i < 2:
			panel.visible = wings
			panel.position = Vector2(-wing if i == 0 else CANVAS.x, 0)
			panel.size = Vector2(wing, CANVAS.y)
			material.set_shader_parameter(&"wing_width", wing)
		else:
			panel.visible = bands
			panel.position = Vector2(0, -band if i == 2 else CANVAS.y)
			panel.size = Vector2(CANVAS.x, band)
			material.set_shader_parameter(&"band_height", band)
	show()

func _sample(profile: int) -> void:
	_pending[profile] = true
	# Canvas strips (source rect, atlas position): left and right columns,
	# then the top and bottom rows beside them.
	var strips: Array[Rect2i] = [Rect2i(0, 0, EDGE, int(CANVAS.y)),
		Rect2i(int(CANVAS.x) - EDGE, 0, EDGE, int(CANVAS.y)),
		Rect2i(0, 0, int(CANVAS.x), EDGE),
		Rect2i(0, int(CANVAS.y) - EDGE, int(CANVAS.x), EDGE)]
	var slots: Array[Vector2i] = [Vector2i(0, 0), Vector2i(EDGE, 0),
		Vector2i(2 * EDGE, 0), Vector2i(2 * EDGE, EDGE)]
	var atlas := SubViewport.new()
	atlas.size = Vector2i(2 * EDGE + int(CANVAS.x), int(CANVAS.y))
	atlas.gui_disable_input = true
	atlas.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(atlas)
	var black := ColorRect.new()
	black.color = Color.BLACK
	black.size = Vector2(atlas.size)
	atlas.add_child(black)
	for i in 4:
		var clip := Control.new()
		clip.position = Vector2(slots[i])
		clip.size = Vector2(strips[i].size)
		clip.clip_contents = true
		atlas.add_child(clip)
		var source := Node2D.new()
		source.position = -Vector2(strips[i].position)
		clip.add_child(source)
		var bounds := Rect2(strips[i])
		for layer in _layers:
			if layer is TextureRect and not layer.get_rect().intersects(bounds):
				continue
			source.add_child(layer.duplicate(0))
	# Boot can create the title from frame_post_draw itself. Queue the atlas
	# on the next frame before reading it, not in the frame that made the menu.
	await get_tree().process_frame
	atlas.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	var frame := atlas.get_texture().get_image()
	atlas.queue_free()
	_pending.erase(profile)
	if frame == null or frame.is_empty():
		return
	var materials: Array[ShaderMaterial] = []
	for i in 4:
		# Every strip starts at the canvas edge it continues.
		var strip := frame.get_region(Rect2i(slots[i], strips[i].size))
		if i == 1:
			strip.flip_x()
		elif i == 3:
			strip.flip_y()
		var material := ShaderMaterial.new()
		material.shader = Art
		material.set_shader_parameter(&"right", i == 1)
		material.set_shader_parameter(&"band", i >= 2)
		material.set_shader_parameter(&"bottom", i == 3)
		material.set_shader_parameter(&"gold", profile == 1)
		material.set_shader_parameter(&"selector", _selector)
		material.set_shader_parameter(&"edge_art", ImageTexture.create_from_image(strip))
		if i >= 2 or profile == 0 or _selector:
			var tones := strip.duplicate() as Image
			if i >= 2:
				tones.resize(32, 1, Image.INTERPOLATE_LANCZOS)
			else:
				tones.resize(1, 24, Image.INTERPOLATE_LANCZOS)
			material.set_shader_parameter(&"edge_tones", ImageTexture.create_from_image(tones))
		materials.append(material)
	_palettes[profile] = materials
	if _art == profile:
		_refresh()
