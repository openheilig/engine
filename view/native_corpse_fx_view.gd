extends RefCounted
## Encoded canvas consumer, beside FloorView's existing actor/shadow packets.
## No world-space Sprite/Decal/particles scene or Godot physics fallback.
## LGP8425E48/84232E8 supplies ground XY vs passed-camera billboard matrices;
## 83B41F2 maps bit8 to sourceONE/SRC_ALPHA and bit16 to destONE/INV_ALPHA
## (00022:2120-2123,2305-2307,2395-2397). 780 flags19 => ONE/ONE;
## 908 flags76 and907(1,1,0) => SRC_ALPHA/ONE_MINUS_SRC_ALPHA.
const ADD_SHADER := preload("res://shaders/native_corpse_add.gdshader")
var QUAD := PackedInt32Array([0, 1, 2, 2, 1, 3])
var UV := PackedVector2Array([Vector2(0, 1), Vector2(0, 0), Vector2(1, 1), Vector2(1, 0)])
var GROUND_UV := PackedVector2Array([Vector2(1, 0), Vector2(1, 1), Vector2(0, 0), Vector2(0, 1)])
var _textures: Dictionary = {}
var _accepted: Dictionary = {}
var _submit: Callable
var _remove: Callable
var _to_port: Callable
var _project: Callable
var _sound: Callable
var _ready: Callable
var _billboard := Basis.IDENTITY
var _add: ShaderMaterial
var _blood_colors: Array[PackedColorArray] = []
var error := ""

## Mount every reachable texture BEFORE any source RNG draw. pak is the same
## mounted texture owner used by ModelView (no copied bundle or imported assets).
func configure(pak: Sacred.Pak, sound: Callable) -> Dictionary:
	if pak == null or not pak.is_open() or not sound.is_valid():
		return _fail("native corpse FX view requires mounted texture.pak and actual source sound delivery")
	var names: Array[String] = ["PARTICLE_SPARK06.TGA", "PARTICLE_SMOKE03.TGA", "particle_dots03.tga"]
	for index in range(1, 9): names.append("FX_BLOOD2_%d_R.TGA" % index)
	for name: String in names:
		var reference := Sacred.TextureFormat.find_model_texture(pak, name)
		if reference < 0: return _fail("native corpse FX texture is not mounted: " + name)
		var image := Sacred.decode_texture(pak, reference, true)
		if image == null: return _fail("native corpse FX texture is not decodable: " + name)
		_textures[name.to_upper()] = ImageTexture.create_from_image(image)
	_sound = sound
	_add = ShaderMaterial.new()
	_add.shader = ADD_SHADER
	for kind in 3: _blood_colors.append(_blood_palette(kind))
	return {"ok": true}

## SectorView is the real admission owner; FloorView allocates one item per
## native support-grid occurrence in its shared actor/object insertion subtree.
## No effect RID is reparented into a standalone overlay. to_port(nativeXYZ)
## supplies Main's actual native render-space conversion, not guessed geometry.
func bind(submit: Callable, remove: Callable, to_port: Callable, billboard: Basis,
		ready: Callable = Callable()) -> Dictionary:
	if not submit.is_valid() or not remove.is_valid() or not to_port.is_valid() or not billboard.is_finite():
		return _fail("native corpse FX compositor lacks actual admission/removal/projection/camera owners")
	_submit = submit
	_remove = remove
	_to_port = to_port
	_billboard = billboard
	_ready = ready
	return {"ok": true}


## Called BEFORE the actual source factory and any subtype constructor/init RNG.
func preflight(effect: Dictionary) -> Dictionary:
	if not _ready.is_valid() or not _submit.is_valid() or not _remove.is_valid() \
			or not _to_port.is_valid() or _add == null:
		return _fail("native corpse factory lacks real mounted/compositor resource preflight")
	var ready: Dictionary = _ready.call()
	if ready.get("ok") != true: return _fail(str(ready.get("error", "native floor target is not ready")))
	var names: Array[String] = []
	match int(effect["type"]):
		780: names.append("PARTICLE_SPARK06.TGA")
		781: names.append("PARTICLE_SMOKE03.TGA")
		908: names.append("PARTICLE_DOTS03.TGA")
		907:
			if effect["blood_kind"] not in [0, 1, 2]: return _fail("native907 texture family differs")
			var suffix: String = ["R", "G", "B"][effect["blood_kind"]]
			for index in range(1, 9): names.append("FX_BLOOD2_%d_%s.TGA" % [index, suffix])
		_: return _fail("native corpse factory preflight type differs")
	for name: String in names:
		if not _textures.has(name): return _fail("native FX texture is not mounted before construction: " + name)
	return {"ok": true}


func accept(effect: Dictionary) -> Dictionary:
	if not _submit.is_valid() or not _to_port.is_valid() \
			or not _textures.has(str(effect.get("texture", "")).to_upper()):
		return _fail("native corpse effect lacks mounted texture and encoded compositor admission")
	var id: String = effect["id"]
	if _accepted.has(id): return {"ok": true}
	var accepted: Dictionary = _submit.call(effect, Callable(self, "draw"), _to_port)
	if accepted.get("ok") != true: return _fail(str(accepted.get("error", "actual native FX stream did not admit its effect")))
	for request: Dictionary in effect["audio"]:
		var result: Dictionary = _sound.call(effect, request)
		if result.get("ok") != true: return _fail(str(result.get("error", "native fountain sound710/711 was not delivered")))
	_accepted[id] = true
	return {"ok": true}

## Call after source updates and body placement, before FloorView.sync().
## Restore re-admits saved geometry WITHOUT source audio or RNG replay.
func sync(effects: Array[Dictionary]) -> Dictionary:
	if not _submit.is_valid() or not _remove.is_valid():
		return _fail("native corpse FX admission owners are no longer bound")
	var live := {}
	for effect: Dictionary in effects:
		var id: String = effect["id"]
		live[id] = true
		if not _textures.has(str(effect["texture"]).to_upper()):
			return _fail("saved native corpse FX texture is not mounted")
		var result: Dictionary = _submit.call(effect, Callable(self, "draw"), _to_port)
		if result.get("ok") != true: return _fail(str(result.get("error", "native FX stream did not accept restored/live geometry")))
		_accepted[id] = true
	for id: String in _accepted.keys():
		if not live.has(id):
			_remove.call(id)
			_accepted.erase(id)
	return {"ok": true}


## FloorView calls this for EACH actual phase alias with the DISPLAYED
## generation's project() callback. FloorView owns item, parent and draw index.
func draw(item: RID, effect: Dictionary, project: Callable) -> Dictionary:
	if not item.is_valid() or not project.is_valid() or not _textures.has(str(effect["texture"]).to_upper()):
		return _fail("native corpse draw has no actual slot/projection/mounted texture")
	_project = project
	error = ""
	RenderingServer.canvas_item_clear(item)
	RenderingServer.canvas_item_set_default_texture_filter(item, RenderingServer.CANVAS_ITEM_TEXTURE_FILTER_LINEAR)
	RenderingServer.canvas_item_set_default_texture_repeat(item, RenderingServer.CANVAS_ITEM_TEXTURE_REPEAT_DISABLED)
	RenderingServer.canvas_item_set_material(item, _add.get_rid() if effect["type"] == 780 else RID())
	var texture: Texture2D = _textures[str(effect["texture"]).to_upper()]
	if effect["type"] == 907:
		var half_size := sqrt(float(effect["growth"])) * 32.0
		var alpha := float(int(float(effect["alpha"]) * 255.0)) / 255.0
		var diffuse: int = effect["diffuse"]
		_quad(item, texture, effect["position"], Basis.IDENTITY, half_size, 0.0,
			Color(float((diffuse >> 16) & 255) / 255.0, float((diffuse >> 8) & 255) / 255.0,
				float(diffuse & 255) / 255.0, alpha), 0, 1, true)
	else:
		for particle: Dictionary in effect["particles"]:
			if particle["alpha"] <= 0.0 or particle["size"] <= 0.0: continue
			var color := Color(160.0 / 255.0, 1.0, 176.0 / 255.0, float(int(particle["alpha"])) / 255.0)
			if effect["type"] == 908:
				color = _blood_colors[int(effect["blood_kind"])][clampi(int(particle["alpha"]), 0, 255)]
				var diffuse: int = effect["diffuse"]
				if diffuse != 0xffffff:
					#84232E8 source integerRGB*paletteRGB >>8, not float
					#modulation. Round only to recover the stored source byte.
					color.r = float((((diffuse >> 16) & 255) * roundi(color.r * 255.0)) >> 8) / 255.0
					color.g = float((((diffuse >> 8) & 255) * roundi(color.g * 255.0)) >> 8) / 255.0
					color.b = float(((diffuse & 255) * roundi(color.b * 255.0)) >> 8) / 255.0
			elif effect["type"] == 781:
				var alpha := float(clampi(int(particle["alpha"]), 0, 255))
				color = Color(159.0 / 255.0, 174.0 / 255.0, 159.0 / 255.0,
					float(int((0.5 - (255.0 - alpha) * 0.5 / 256.0) * 255.0)) / 255.0)
			_quad(item, texture, particle["position"], _billboard,
				float(particle["size"]), float(particle["angle"]), color,
				int(particle["atlas"]), 2 if effect["type"] == 781 else 1)
	if not error.is_empty(): return {"error": error}
	return {"ok": true}

func _quad(item: RID, texture: Texture2D, center: Vector3, axes: Basis,
		half_size: float, angle: float, color: Color, atlas: int = 0, grid: int = 1, ground: bool = false) -> void:
	var points := PackedVector2Array()
	var rotation := Basis(Vector3.BACK, angle)
	for corner in 4:
		var x := -half_size if corner < 2 else half_size
		var y := -half_size if corner % 2 == 0 else half_size
		var point: Variant = _project.call(center + axes * rotation * Vector3(x, y, 0))
		if not point is Vector2 or not point.is_finite():
			error = "native corpse quad did not receive actual finite displayed-generation projection"
			return
		points.append(point)
	var uvs := GROUND_UV if ground else UV
	if grid > 1:
		uvs = PackedVector2Array()
		var offset := Vector2(float(atlas % grid), float(atlas / grid))
		for uv: Vector2 in UV: uvs.append((uv + offset) / float(grid))
	RenderingServer.canvas_item_add_triangle_array(item, QUAD, points,
		PackedColorArray([color]), uvs, PackedInt32Array(), PackedFloat32Array(), texture.get_rid())

## Exact8444DC8/842718C256-entry integer interpolation: reverse alpha indexing,
## three spans124/61/71. Component writes TRUNCATE before packing ARGB.
static func _blood_palette(kind: int) -> PackedColorArray:
	var start := Color(0.99609375, 0.046875, 0, 1)
	var first := Color(0.64453125, 0.01171875, 0, 0.64453125)
	var second := Color(0.5390625, 0, 0, 0.546875)
	if kind == 1:
		start = Color(0.046875, 0.99609375, 0, 1)
		first = Color(0.01171875, 0.64453125, 0, 0.64453125)
		second = Color(0, 0.5390625, 0, 0.546875)
	elif kind == 2:
		start = Color(0.046875, 0.046875, 0, 1)
		first = Color(0.01171875, 0.01171875, 0, 0.64453125)
		second = Color(0, 0, 0, 0.546875)
	var palette := PackedColorArray()
	palette.resize(256)
	var cursor := 255
	var previous := start
	var targets: Array[Color] = [first, second, Color(0, 0, 0, 0)]
	var spans := [124, 61, 71]
	for span in 3:
		for offset in spans[span]:
			var value := previous.lerp(targets[span], float(offset) / float(spans[span]))
			palette[cursor] = Color(float(int(value.r * 255.0)) / 255.0,
				float(int(value.g * 255.0)) / 255.0, float(int(value.b * 255.0)) / 255.0,
				float(int(value.a * 255.0)) / 255.0)
			cursor -= 1
		previous = targets[span]
	return palette

func dispose() -> void:
	for id: String in _accepted.keys():
		if _remove.is_valid(): _remove.call(id)
	_accepted.clear()

func _fail(reason: String) -> Dictionary:
	error = reason
	return {"error": reason}
