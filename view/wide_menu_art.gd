extends Control
## Extends a centered retail menu without sampling its labels or models.

const Art := preload("res://shaders/wide_menu_art.gdshader")
const CANVAS := Vector2(1024, 768)
const EDGE := 32
const WING_WIDTH := CANVAS.y * (2.0 / 9.0)

var _selector: bool
var _panels: Array[ColorRect] = []
var _art := -1
var _room := 0.0
var _layers: Array[CanvasItem] = []
var _palettes: Dictionary = {}
var _pending: Dictionary[int, bool] = {}

func _init(selector: bool) -> void:
	_selector = selector
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	hide()
	for i in 2:
		var panel := ColorRect.new()
		panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		panel.position.x = -WING_WIDTH if i == 0 else CANVAS.x
		panel.size = Vector2(WING_WIDTH, CANVAS.y)
		add_child(panel)
		_panels.append(panel)

func set_art(profile: int, layers: Array[CanvasItem]) -> void:
	_art = profile
	_layers = layers
	_refresh()

func fit(reference_width: float) -> void:
	_room = (reference_width - CANVAS.x) * 0.5
	_refresh()

func _refresh() -> void:
	if _room <= 0.5 or _art < 0 or not is_inside_tree() or DisplayServer.get_name() == "headless":
		hide()
		return
	if _palettes.has(_art):
		var materials: Array = _palettes[_art]
		for i in 2:
			var material: ShaderMaterial = materials[i]
			material.set_shader_parameter(&"wider_than_art", _room > WING_WIDTH + 1.0)
			_panels[i].material = material
		show()
	else:
		hide()
		if not _pending.has(_art):
			_sample(_art)

func _sample(profile: int) -> void:
	_pending[profile] = true
	var atlas := SubViewport.new()
	atlas.size = Vector2i(2 * EDGE, int(CANVAS.y))
	atlas.gui_disable_input = true
	atlas.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(atlas)
	var black := ColorRect.new()
	black.color = Color.BLACK
	black.size = Vector2(atlas.size)
	atlas.add_child(black)
	for i in 2:
		var clip := Control.new()
		clip.position.x = i * EDGE
		clip.size = Vector2(EDGE, CANVAS.y)
		clip.clip_contents = true
		atlas.add_child(clip)
		var source := Node2D.new()
		source.position.x = 0.0 if i == 0 else EDGE - CANVAS.x
		clip.add_child(source)
		var bounds := Rect2(-source.position.x, 0, EDGE, CANVAS.y)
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
	for i in 2:
		var strip := frame.get_region(Rect2i(i * EDGE, 0, EDGE, int(CANVAS.y)))
		if i == 1:
			strip.flip_x()
		var material := ShaderMaterial.new()
		material.shader = Art
		material.set_shader_parameter(&"right", i == 1)
		material.set_shader_parameter(&"gold", profile == 1)
		material.set_shader_parameter(&"selector", _selector)
		material.set_shader_parameter(&"edge_art", ImageTexture.create_from_image(strip))
		if profile == 0 or _selector:
			var tones := strip.duplicate() as Image
			tones.resize(1, 24, Image.INTERPOLATE_LANCZOS)
			material.set_shader_parameter(&"edge_tones", ImageTexture.create_from_image(tones))
		materials.append(material)
	_palettes[profile] = materials
	if _art == profile:
		_refresh()
