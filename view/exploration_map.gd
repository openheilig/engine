extends Control
## cUI_OverviewMap 8575A10: 700x525 at (162,120), centred on the hero,
## projected map scale1/12, no invented sector grid or frame.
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
var _fog: Dictionary[Vector2i, Polygon2D] = {}
var _tiles: Dictionary[Vector2i, TextureRect] = {}
var _fog_revision := -1
var _pin: Texture2D

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	# Terrain(-2), fog(-1), overlay(0) must remain above an enclosing map
	# panel's background, not fall behind the whole window.
	z_index = 2
	size = Vector2(RECT.size)
	custom_minimum_size = Vector2(RECT.size)

func configure(world: Sacred.World, session: GameSession) -> void:
	_world = world
	if _session != session:
		_session = session
		_pak = Sacred.Pak.new(session.install.path_join("pak/texture.pak"))
		var pin_id := Sacred.TextureFormat.find_model_texture(_pak,"MOUSE_PUSHPIN.TGA")
		if pin_id >= 0:
			var pin := Sacred.decode_texture(_pak,pin_id)
			if pin != null: _pin = ImageTexture.create_from_image(pin)
		_textures.clear()
		_sector = Vector2i(-1,-1)
		for tile: TextureRect in _tiles.values(): tile.queue_free()
		_tiles.clear()
		for fog: Polygon2D in _fog.values(): fog.queue_free()
		_fog.clear()
		_fog_revision = -1
	update_hero()

func preferences(explore: bool, opacity: float) -> void:
	_explore = explore
	_opacity = maxf(96.0 / 255.0, clampf(opacity, 0.0, 1.0))
	queue_redraw()
	for tile: TextureRect in _tiles.values():
		tile.modulate.a = _opacity
	for fog: Polygon2D in _fog.values(): fog.visible = _explore

static func project(cell: Vector2) -> Vector2:
	return Vector2((cell.x-cell.y)*4.0, (cell.x+cell.y)*2.0)

func update_hero() -> void:
	if _session == null: return
	var actor := _session.registry.get_actor(_session.player_id)
	if actor == null: return
	var here := actor.cell
	var current := Vector2i(floori(here.x/64.0),floori(here.y/64.0))
	if not _session.explored_map_cells.has(current):
		_session.explored_map_cells.append(current)
	if current != _sector:
		_sector = current
		# Keep only the current native25-sector stencil.
		for key: Vector2i in _textures.keys():
			if key-_sector not in SECTORS:
				_textures.erase(key)
				if _tiles.has(key):
					_tiles[key].queue_free()
					_tiles.erase(key)
				if _fog.has(key):
					_fog[key].queue_free()
					_fog.erase(key)
		for offset: Vector2i in SECTORS:
			var key := _sector+offset
			if _textures.has(key) or not _world.has_sector(key.x,key.y): continue
			var id := Sacred.TextureFormat.find_model_texture(_pak,"MINIMAP%03d%03d.TGA" % [key.x,key.y])
			if id < 0: continue # Native missing-image path: no substituted geography.
			var image := Sacred.decode_texture(_pak,id)
			if image != null:
				_textures[key] = ImageTexture.create_from_image(image)
				var tile := TextureRect.new()
				tile.texture = _textures[key]
				tile.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				tile.size = Vector2(256,256)
				tile.mouse_filter = Control.MOUSE_FILTER_IGNORE
				tile.z_index = -2
				tile.modulate.a = _opacity
				add_child(tile)
				_tiles[key] = tile
				var fog := Polygon2D.new()
				fog.polygon = FOG_POINTS
				fog.uv = FOG_UV
				fog.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
				fog.z_index = -1
				fog.visible = _explore
				add_child(fog)
				_fog[key] = fog
		_fog_revision = -1
	if here != _here:
		_here = here
		queue_redraw()
	if visible:
		var map := _session.map_visibility()
		for key: Vector2i in _tiles:
			_tiles[key].position = project(Vector2(key*64)-here)+size*0.5+Vector2(-256,0.5)
			_fog[key].position = _tiles[key].position
		if map.revision != _fog_revision:
			for key: Vector2i in _tiles:
				var bits := map.bits_for(key)
				var pixels := PackedByteArray()
				pixels.resize(1024*4)
				for bit in 1024:
					var revealed := not bits.is_empty() and (bits[bit>>3]&(1<<(bit&7))) != 0
					pixels[bit*4+3] = 0 if revealed else 136 #ARGB4444 0x8000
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
	draw_line(center+Vector2(-11,-4),center+Vector2(11,6),Color.WHITE,1)
	draw_line(center+Vector2(-11,6),center+Vector2(11,-4),Color.WHITE,1)
	if _pin != null:
		if _session.map_waypoint_world != Vector2i.ZERO:
			var cell := Movement.world_to_cell(_session.map_waypoint_world)
			var at := project(cell-_here)+center
			draw_texture_rect(_pin,Rect2(at-Vector2(32,32),Vector2(64,64)),false)
