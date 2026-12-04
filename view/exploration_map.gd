extends Control
## cUI_OverviewMap 8575A10: 700x525 at (162,120), centred on the hero,
## projected map scale1/12. The held map uses the shared retail frame art.
## Sector images are MINIMAP%03d%03d.TGA (80D6D3A), each256x256 page.
## Discovery is the original32x32-bit mask per sector, updated by82E171E's
## original day/night/interior brushes and persisted with the session.
const RECT := Rect2i(162, 120, 700, 525)
const SECTORS := [
	Vector2i(-3,0),Vector2i(-2,1),Vector2i(-1,2),Vector2i(0,3),
	Vector2i(-2,0),Vector2i(-1,1),Vector2i(0,2),
	Vector2i(-2,-1),Vector2i(-1,0),Vector2i(0,1),Vector2i(1,2),
	Vector2i(-1,-1),Vector2i(0,0),Vector2i(1,1),
	Vector2i(-1,-2),Vector2i(0,-1),Vector2i(1,0),Vector2i(2,1),
	Vector2i(0,-2),Vector2i(1,-1),Vector2i(2,0),
	Vector2i(0,-3),Vector2i(1,-2),Vector2i(2,-1),Vector2i(3,0)]
var _world: Sacred.World
var _session: GameSession
var _explore := true
var _sector := Vector2i(-1,-1)
var _here := Vector2(INF,INF)
var _pak: Sacred.Pak
var _textures: Dictionary[Vector2i, Texture2D] = {}
var _opacity := 1.0
##857D496 draws terrain pages256x256, then a separate512x256 diamond
## carrying each sector's fog. Stretching the page to the fog's width repeats
## and overlaps the terrain; these are deliberately different geometries.
const FOG_POINTS := [Vector2(0,128),Vector2(256,0),Vector2(512,128),Vector2(256,256)]
const FOG_UV := [Vector2(0,32),Vector2(0,0),Vector2(32,0),Vector2(32,32)]
const PAGE_OFFSET := Vector2(-256,0.5)
const COMPACT_RIM := Rect2i(83,169,63,63) # UI_ACTION_BRIGHT in GUI_MAIN_01.
const COMPACT_CLIP := """
shader_type canvas_item;
uniform vec2 center;
uniform float radius_squared;
varying vec2 from_center;
void vertex() {
	from_center = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy - center;
}
void fragment() {
	if (dot(from_center, from_center) > radius_squared) {
		discard;
	}
}
"""
var _fog: Dictionary[Vector2i, Polygon2D] = {}
var _tiles: Dictionary[Vector2i, TextureRect] = {}
var _fog_revision := -1
var _pin: Texture2D
var _art_ready := false
var _compact := false
var _pages_dirty := true
var _waypoint := Vector2i.ZERO
var _clip_material: ShaderMaterial
var _rim: Sprite2D
var _rim_ready := false
var _pages := Control.new()
var _overview_frame: Control

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pages.mouse_filter = MOUSE_FILTER_IGNORE
	_pages.clip_contents = true
	_pages.use_parent_material = true
	_pages.z_index = -1
	add_child(_pages)
	# Keep terrain, fog and markers above the enclosing HUD.
	z_index = 2
	size = Vector2(RECT.size)
	_pages.size = size
	custom_minimum_size = Vector2(RECT.size)
	position = Vector2(RECT.position)

func set_compact_mode(enabled: bool, bounds: Rect2) -> void:
	assert(not enabled or (bounds.size.x > 0.0 and is_equal_approx(bounds.size.x, bounds.size.y)))
	var target := bounds if enabled else Rect2(RECT)
	var size_changed := size != target.size or _compact != enabled
	if not size_changed and position == target.position: return
	if _compact != enabled:
		_compact = enabled
		if enabled and _clip_material == null:
			var shader := Shader.new()
			shader.code = COMPACT_CLIP
			_clip_material = ShaderMaterial.new()
			_clip_material.shader = shader
		material = _clip_material if enabled else null
		set_notify_transform(enabled)
		if _rim != null: _rim.visible = enabled
		if _overview_frame != null: _overview_frame.visible = not enabled
	position = target.position
	if size_changed:
		custom_minimum_size = target.size
		size = target.size
		_pages.size = size
		_pages_dirty = true
		if _rim != null:
			_rim.position = size * 0.5
			_rim.scale = size / Vector2(COMPACT_RIM.size)
		queue_redraw()
	_update_clip()
	if size_changed: update_hero()

func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSFORM_CHANGED:
		_update_clip()

func _update_clip() -> void:
	if not _compact or not is_inside_tree(): return
	var transform := get_global_transform()
	# Taskbar scales uniformly; 27 atlas pixels reaches under the opaque rim.
	var radius := transform.x.length() * size.x * 27.0 / 63.0
	_clip_material.set_shader_parameter("center", transform * (size * 0.5))
	_clip_material.set_shader_parameter("radius_squared", radius * radius)

func configure(world: Sacred.World, session: GameSession, pak: Sacred.Pak = null) -> void:
	if _world != world:
		_world = world
		_pak = pak
		_pin = null
		_art_ready = false
		_rim_ready = false
		if _rim != null: _rim.texture = null
		if _overview_frame != null:
			_overview_frame.queue_free()
			_overview_frame = null
		_textures.clear()
		_sector = Vector2i(-1,-1)
		_pages_dirty = true
		for tile: TextureRect in _tiles.values(): tile.queue_free()
		_tiles.clear()
		for fog: Polygon2D in _fog.values(): fog.queue_free()
		_fog.clear()
	if _session != session:
		_session = session
		_fog_revision = -1
		queue_redraw()
	if visible: update_hero()

func preferences(explore: bool, opacity: float) -> void:
	if _explore != explore:
		_explore = explore
		_fog_revision = -1
	_opacity = maxf(96.0 / 255.0, clampf(opacity, 0.0, 1.0))
	queue_redraw()
	for tile: TextureRect in _tiles.values():
		tile.modulate.a = _opacity
	update_hero()

static func project(cell: Vector2) -> Vector2:
	return Vector2((cell.x-cell.y)*4.0, (cell.x+cell.y)*2.0)

func _load_compact_rim() -> void:
	_rim_ready = true
	var id := Sacred.TextureFormat.find_model_texture(_pak, "GUI_MAIN_01")
	if id < 0: return
	var image := Sacred.decode_texture(_pak, id)
	if image == null or not Rect2i(Vector2i.ZERO, image.get_size()).encloses(COMPACT_RIM): return
	if _rim == null:
		_rim = Sprite2D.new()
		_rim.z_index = 1
		add_child(_rim)
	_rim.texture = ImageTexture.create_from_image(image.get_region(COMPACT_RIM))
	_rim.position = size * 0.5
	_rim.scale = size / Vector2(COMPACT_RIM.size)

func _build_overview_frame() -> void:
	# 85FB9D6: two mirrored horizontal and vertical edges, four mirrored corners.
	var chrome := RetailChrome.new(_session.install, _pak)
	if not chrome.ok: return
	var w := float(RECT.size.x)
	var h := float(RECT.size.y)
	for bit: Array in [[22, Vector2(4, -4), Vector2(w - 4, 0), false, false],
			[22, Vector2(4, h - 3), Vector2(w - 4, 0), false, true],
			[35, Vector2(-4, 0), Vector2(0, h), false, false],
			[35, Vector2(w, 0), Vector2(0, h), false, false],
			[56, Vector2(w - 24, -11), Vector2.ZERO, false, false],
			[56, Vector2(-13, -11), Vector2.ZERO, true, false],
			[56, Vector2(w - 24, h - 8), Vector2.ZERO, false, true],
			[56, Vector2(-13, h - 8), Vector2.ZERO, true, true]]:
		var art := chrome.piece(bit[0], bit[1], _overview_frame)
		if art == null: continue
		var span: Vector2 = bit[2]
		art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		art.size = Vector2(span.x if span.x > 0 else art.size.x, span.y if span.y > 0 else art.size.y)
		art.flip_h = bit[3]
		art.flip_v = bit[4]


func _page_near(offset: Vector2i, reach: Rect2) -> bool:
	return reach.intersects(Rect2(project(Vector2(offset*64)) + PAGE_OFFSET, Vector2(512,256)))

func _refresh_pages() -> void:
	# The projected range of hero positions inside this sector, plus the crop.
	# Test the larger fog footprint so neither fog nor terrain can pop in late.
	var reach := Rect2(-256,0,512,256).grow(size.x * 0.5) if _compact else Rect2()
	for key: Vector2i in _textures.keys():
		var offset := key-_sector
		if offset not in SECTORS:
			_textures.erase(key)
			if _tiles.has(key):
				_tiles[key].queue_free()
				_tiles.erase(key)
			if _fog.has(key):
				_fog[key].queue_free()
				_fog.erase(key)
	for offset: Vector2i in SECTORS:
		var key := _sector+offset
		var in_view := not _compact or _page_near(offset, reach)
		if _textures.has(key):
			_tiles[key].visible = in_view
			_fog[key].visible = in_view
			continue
		if not in_view or not _world.has_sector(key.x,key.y): continue
		var id := Sacred.TextureFormat.find_model_texture(_pak,"MINIMAP%03d%03d.TGA" % [key.x,key.y])
		if id < 0: continue # Native missing-image path: no substituted geography.
		var image := Sacred.decode_texture(_pak,id)
		if image == null: continue
		_textures[key] = ImageTexture.create_from_image(image)
		var tile := TextureRect.new()
		tile.texture = _textures[key]
		tile.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tile.size = Vector2(256,256)
		tile.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tile.z_index = -2
		tile.modulate.a = _opacity
		tile.use_parent_material = true
		_pages.add_child(tile)
		_tiles[key] = tile
		var fog := Polygon2D.new()
		fog.polygon = FOG_POINTS
		fog.uv = FOG_UV
		fog.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		fog.z_index = -1
		fog.use_parent_material = true
		_pages.add_child(fog)
		_fog[key] = fog
	_fog_revision = -1

func update_hero() -> void:
	if _session == null or _world == null or not is_visible_in_tree(): return
	var actor := _session.registry.get_actor(_session.player_id)
	if actor == null: return
	var here := actor.cell
	var current := Vector2i(floori(here.x/64.0),floori(here.y/64.0))
	if not _art_ready:
		if _pak == null: _pak = Sacred.Pak.new(_session.install.path_join("pak/texture.pak"))
		var pin_id := Sacred.TextureFormat.find_model_texture(_pak, "MOUSE_PUSHPIN.TGA")
		if pin_id >= 0:
			var pin := Sacred.decode_texture(_pak, pin_id)
			if pin != null: _pin = ImageTexture.create_from_image(pin)
		_art_ready = true
	if _compact and not _rim_ready:
		_load_compact_rim()
	if not _compact and _overview_frame == null:
		_overview_frame = Control.new()
		_overview_frame.mouse_filter = MOUSE_FILTER_IGNORE
		_overview_frame.z_index = 1
		add_child(_overview_frame)
		_build_overview_frame()
	var refresh_pages := current != _sector or _pages_dirty
	if refresh_pages:
		_sector = current
		_pages_dirty = false
		_refresh_pages()
	var moved := here != _here
	if moved or refresh_pages:
		_here = here
		for key: Vector2i in _tiles:
			_tiles[key].position = project(Vector2(key*64)-here)+size*0.5+PAGE_OFFSET
			_fog[key].position = _tiles[key].position
	if moved or (_compact and _session.map_waypoint_world != _waypoint):
		_waypoint = _session.map_waypoint_world
		queue_redraw()
	var map := _session.map_visibility()
	if map.revision != _fog_revision:
		# 80F07CC uses ARGB4444 0xF000 or 0x8000, not an unmasked map.
		var unrevealed_alpha := 255 if _explore else 136
		for key: Vector2i in _tiles:
			var bits := map.bits_for(key)
			var pixels := PackedByteArray()
			pixels.resize(1024*4)
			for bit in 1024:
				var revealed := not bits.is_empty() and (bits[bit>>3]&(1<<(bit&7))) != 0
				pixels[bit*4+3] = 0 if revealed else unrevealed_alpha
			var image := Image.create_from_data(32,32,false,Image.FORMAT_RGBA8,pixels)
			var texture := _fog[key].texture as ImageTexture
			if texture == null: _fog[key].texture = ImageTexture.create_from_image(image)
			else: texture.update(image)
		_fog_revision = map.revision

func _draw() -> void:
	if _session == null or not _here.is_finite(): return
	var center := size*0.5
	# Native map screen centre is512,383 (4596/12).
	center.y += 0.5
	#8575A10 draws the untextured white crosshair at501..523/379..389.
	var marker_scale := 0.5 if _compact else 1.0
	draw_line(center+Vector2(-11,-4)*marker_scale,center+Vector2(11,6)*marker_scale,Color.WHITE,1)
	draw_line(center+Vector2(-11,6)*marker_scale,center+Vector2(11,-4)*marker_scale,Color.WHITE,1)
	if _pin != null:
		if _session.map_waypoint_world != Vector2i.ZERO:
			var cell := Movement.world_to_cell(_session.map_waypoint_world)
			var at := project(cell-_here)+center
			var half_pin := Vector2(32,32) * marker_scale
			draw_texture_rect(_pin,Rect2(at-half_pin,half_pin*2.0),false)
