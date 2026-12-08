extends RefCounted

const NativeProjection := preload("res://view/native_actor_shadow.gd")
const Additive := preload("res://shaders/native_corpse_add.gdshader")
const KEY := "script_cast_effect791"
const GLOW := "PARTICLE_GLOW03.TGA"
const RAYS := "FX_TWIRL_RAYS.TGA"
const SPARK := "PARTICLE_SPARK02.TGA"
const GROUND_COUNT := 150
const HELLGATE := "PARTICLE_MULTI03.TGA"
const MINE_RING := "FX_RINGXGLOW.TGA"
const MINE_BLOB := "PARTICLE_BLOB01.TGA"
const MINE_PORTAL := "PARTICLE_GLOW08.TGA"
const SMOKE := "PARTICLE_SMOKE03.TGA"
const GLOW01 := "PARTICLE_GLOW01.TGA"
const WHIRL03 := "FX_WHIRL03.TGA"
const WHIRL04 := "FX_WHIRL04.TGA"
## 0x084b5b04 texture table: the seven original MINIMAP fragments twice,
## with two repeats closing the sixteen slots its rand()%16 draw indexes.
const MINE_EXIT_TABLE := ["MINIMAP005005.TGA", "MINIMAP005026.TGA", "MINIMAP024018.TGA",
	"MINIMAP033009.TGA", "MINIMAP027022.TGA", "MINIMAP009015.TGA", "MINIMAP050070.TGA",
	"MINIMAP005005.TGA", "MINIMAP005026.TGA", "MINIMAP024018.TGA",
	"MINIMAP033009.TGA", "MINIMAP027022.TGA", "MINIMAP009015.TGA", "MINIMAP050070.TGA",
	"MINIMAP027022.TGA", "MINIMAP024018.TGA"]
const MINE_EXIT := "minenausgangsteleporter"
const EFFECT_TEXTURES := {853: [MINE_RING, MINE_BLOB], 1160: [MINE_PORTAL], 1180: [WHIRL03,
	WHIRL04, "MINIMAP005005.TGA", "MINIMAP005026.TGA", "MINIMAP024018.TGA", "MINIMAP033009.TGA",
	"MINIMAP027022.TGA", "MINIMAP009015.TGA", "MINIMAP050070.TGA"],
	1181: [SMOKE, GLOW01, MINE_PORTAL]}
## Barrier handles of the two later FX families: 0x084b7580 is the down gate
## (type 1181, not the 1161 hell gate) and 0x0848b426 the chapter-15 dust
## (type 918), whose handle suffix IS the source cloud id from level data.
const DOWN_GATE := "hellgate_down1"
const DUST_PREFIX := "chapter15_dust_"
## 0x0848b426: six clouds on a 285-unit circle; 0x0848b726 advances the phase
## a quarter turn per second and stops emission at 8 s (the done byte).
const DUST_ANGLES := [0.0, 4.0 * PI / 5.0, 8.0 * PI / 5.0, 2.0 * PI / 5.0, 6.0 * PI / 5.0, 0.0]
const DUST_CAPACITY := 170
const DUST_LIFE := 255.0 / 150.0
const DUST_TTL := 8.0
## 0x084b7a3c smoke column: interval 0.06 s, birth alpha 255 falling 65/s.
const GATE_SMOKE_STEP := 0.06
const GATE_SMOKE_LIFE := 255.0 / 65.0
const HELLGATE_CAPACITY := 886
const HELLGATE_COLORS := [
	[Color(255, 10, 10, 90) / 256.0, Color(100, 5, 5, 255) / 256.0,
		Color(200, 10, 10, 240) / 256.0, Color(50, 5, 5, 230) / 256.0, Color(0, 0, 0, 140) / 256.0],
	[Color(250, 209, 81, 0) / 256.0, Color(250, 209, 81, 255) / 256.0,
		Color(220, 180, 65, 240) / 256.0, Color(80, 45, 15, 140) / 256.0],
]
const HELLGATE_FADE_STEPS := [[80, 50, 50, 76], [20, 160, 76]]
const RELEASE_TEXTURES := ["ARROW2_GOLD.TGA", "FX_HELIX01.TGA"]
const QUAD := [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]
var _textures: Dictionary[String, ImageTexture] = {}
var _material := ShaderMaterial.new()
var _live: Dictionary[String, bool] = {}
var _next: Dictionary[String, bool] = {}
var _points := PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])
var _uv := PackedVector2Array([Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.DOWN])
var _indices := PackedInt32Array([0, 1, 2, 0, 2, 3])
var _tint := PackedColorArray([Color.WHITE])
var _spark_points := PackedVector2Array()
var _spark_uv := PackedVector2Array()
var _cast_colors := PackedColorArray()
var _spark_indices := PackedInt32Array()
var _release_mesh: Dictionary
var _release_points := PackedVector2Array()
var _ribbon_points := PackedVector2Array()
var _ribbon_uv := PackedVector2Array()
var _ribbon_indices := PackedInt32Array()
var _hell_points := PackedVector2Array()
var _hell_uv := PackedVector2Array()
var _hell_colors := PackedColorArray()
var _hell_indices := PackedInt32Array()
var _hell_additive := CanvasItemMaterial.new()
var _hell_alpha := CanvasItemMaterial.new()
var _puff_points := PackedVector2Array()
var _puff_colors := PackedColorArray()
var _puff_uv := PackedVector2Array()
var _puff_indices := PackedInt32Array()
var _canvas_materials_ready := false
var _mine_base := PackedVector2Array()
var _mine_uv_grid := PackedVector2Array()
var _mine_dx := PackedFloat32Array()
var _mine_dy := PackedFloat32Array()
var _mine_radius := PackedFloat32Array()
var _mine_intensity := PackedInt32Array()
var _mine_indices := PackedInt32Array()
var _mine_points := PackedVector2Array()
var _mine_colors := PackedColorArray()
var _whirl_uv := PackedVector2Array([Vector2(0, 1), Vector2(0, 0), Vector2(1, 1), Vector2(1, 0)])
var _whirl_triangles := PackedInt32Array([0, 1, 2, 2, 1, 3])


func sync(view: SectorView, rows: Array, barriers: Dictionary, models: Sacred.Models, pak: Sacred.Pak, height_at: Callable, to_port: Callable) -> String:
	if view == null or view.native_corpse_fx_target().has("error"): return ""
	_next.clear()
	if (not rows.is_empty() or not barriers.is_empty()) and _textures.is_empty():
		for name in [GLOW, RAYS, SPARK, HELLGATE]:
			var reference := Sacred.TextureFormat.find_model_texture(pak, name)
			var image := Sacred.decode_texture(pak, reference, false) if reference >= 0 else null
			if image == null:
				_textures.clear()
				return "Ritual effect requires the original texture " + name
			_textures[name] = ImageTexture.create_from_image(image)
		_material.shader = Additive
		_spark_points.resize(GROUND_COUNT * 4)
		_cast_colors.resize(GROUND_COUNT * 4)
		_spark_uv.resize(GROUND_COUNT * 4)
		_spark_indices.resize(GROUND_COUNT * 6)
		for i in GROUND_COUNT:
			for j in 4: _spark_uv[i * 4 + j] = _uv[j]
			for j in 6: _spark_indices[i * 6 + j] = i * 4 + _indices[j]
	var placements := barriers.keys() if not barriers.is_empty() else []
	var count := rows.size()
	for i in count + placements.size():
		var barrier := i >= count
		var handle: String = placements[i - count] if barrier else ""
		var row: Dictionary = barriers[handle] if barrier else rows[i]
		var raw: Vector2i = row["raw"]
		var height: float = height_at.call(raw, row["support"])
		if not is_finite(height): continue
		var point := NativeProjection.lattice_to_native(Vector2(raw))
		var key := "ritual:%d" % row["ref"]
		var release: bool = not barrier and row["selector"] == 3
		var effect_type: int
		var dust_id := 0
		if barrier:
			if handle == QuestCast.RITUAL_GATE or handle == QuestCast.VOLCANO_GATE:
				effect_type = 1161
			elif handle == QuestCast.FINGONIEL_GATE:
				effect_type = 1160
			elif handle == DOWN_GATE or handle == QuestCast.SECOND_DOWN_GATE:
				effect_type = 1181
			elif handle == MINE_EXIT:
				effect_type = 1180
			elif handle.begins_with(DUST_PREFIX) or QuestCast.second_dust_handle(handle):
				effect_type = 918
				dust_id = row.get("subtype", handle.substr(handle.rfind("_") + 1).to_int())
			else:
				effect_type = QuestCast.MINE_EFFECTS.get(handle, 854)
		else:
			effect_type = 856 if row["selector"] in [0, 3] else 791
		for name: String in EFFECT_TEXTURES.get(effect_type, []):
			if _textures.has(name): continue
			var entry := Sacred.TextureFormat.find_model_texture(pak, name)
			var image := Sacred.TextureFormat.decode_texture(pak, entry, false) if entry >= 0 else null
			if image == null: return "Native effect requires the original texture " + name
			_textures[name] = ImageTexture.create_from_image(image)
		if release and _release_mesh.is_empty():
			var problem := _mount_release(models, pak)
			if not problem.is_empty(): return problem
		var result := view.register_native_corpse_fx({"id": key, "type": effect_type, "raw_position": raw,
			"support_ref": row["support"], "layer": row["layer"], "phase_flags20": 0, "ref": row["ref"],
			"age": row["age"], "position": Vector3(point.x, point.y, height), "release": release,
			"subtype": dust_id if effect_type == 918 else row.get("subtype", 0),
			"rate": row.get("rate", 100), "rgb": row.get("rgb", 0xbbee00),
			"scale": row.get("scale", 1.0), "close_age": row.get("close_age", row["age"])}, draw, to_port)
		if result.has("error"): return str(result["error"])
		_next[key] = true
		if effect_type == 1161:
			var light_key := key + ":additive"
			result = view.register_native_corpse_fx({"id": light_key, "type": 1161, "raw_position": raw,
				"support_ref": row["support"], "layer": row["layer"], "phase_flags20": 0, "ref": row["ref"],
				"age": row["age"], "position": Vector3(point.x, point.y, height), "lane": 1}, draw, to_port)
			if result.has("error"): return str(result["error"])
			_next[light_key] = true
		if effect_type == 1181 or effect_type == 1180:
			var glow_key := key + ":additive"
			result = view.register_native_corpse_fx({"id": glow_key, "type": effect_type, "raw_position": raw,
				"support_ref": row["support"], "layer": row["layer"], "phase_flags20": 0, "ref": row["ref"],
				"age": row["age"], "position": Vector3(point.x, point.y, height), "lane": 1,
				"scale": row.get("scale", 1.0)}, draw, to_port)
			if result.has("error"): return str(result["error"])
			_next[glow_key] = true
		if release:
			var mesh_key := key + ":arrow"
			result = view.register_native_corpse_fx({"id": mesh_key, "type": 856, "raw_position": raw,
				"support_ref": 0, "layer": 0, "phase_flags20": 0, "ref": row["ref"], "age": row["age"],
				"position": Vector3(point.x, point.y, height), "arrow": true}, draw, to_port)
			if result.has("error"): return str(result["error"])
			_next[mesh_key] = true
	for key in _live:
		if not _next.has(key): view.remove_native_corpse_fx(key)
	var previous := _live
	_live = _next
	_next = previous
	return ""


func _mount_release(models: Sacred.Models, pak: Sacred.Pak) -> String:
	var mesh := models.mesh_arrays(models.index_of("arrow2.grn")) if models != null else {}
	if mesh.is_empty() or mesh["uvs"].is_empty(): return "Ritual release requires the original textured Arrow2 mesh"
	for name: String in RELEASE_TEXTURES:
		var ref := Sacred.TextureFormat.find_model_texture(pak, name)
		var image := Sacred.decode_texture(pak, ref, false) if ref >= 0 else null
		if image == null: return "Ritual release requires the original texture " + name
		_textures[name] = ImageTexture.create_from_image(image)
	_release_mesh = mesh
	_release_points.resize(mesh["positions"].size())
	_ribbon_points.resize(200)
	for lane in 2:
		for pair in 50:
			var t := float(pair) / 49.0
			_ribbon_uv.append(Vector2(0.0, t))
			_ribbon_uv.append(Vector2(1.0, t))
			if pair == 49: continue
			var i := lane * 100 + 2 * pair
			for j: int in [i, i + 1, i + 2, i + 2, i + 1, i + 3]: _ribbon_indices.append(j)
	return ""


func draw(item: RID, packet: Dictionary, project: Callable) -> Dictionary:
	RenderingServer.canvas_item_clear(item)
	RenderingServer.canvas_item_set_material(item, _material.get_rid())
	RenderingServer.canvas_item_set_default_texture_filter(item, RenderingServer.CANVAS_ITEM_TEXTURE_FILTER_LINEAR)
	var age: float = packet["age"]
	var center: Vector3 = packet["position"]
	if packet.get("arrow", false):
		RenderingServer.canvas_item_set_material(item, RID())
		var origin := center + Vector3(0, 0, 45.0 + sin(7.5 * age) * 10.0)
		var basis := Basis(Vector3.BACK, age * 2.0)
		var vertices: PackedVector3Array = _release_mesh["positions"]
		for i in vertices.size(): _release_points[i] = project.call(origin + basis * vertices[i])
		RenderingServer.canvas_item_add_triangle_array(item, _release_mesh["indices"], _release_points,
			PackedColorArray([Color.WHITE]), _release_mesh["uvs"], PackedInt32Array(), PackedFloat32Array(),
			_textures[RELEASE_TEXTURES[0]].get_rid())
		return {"ok": true}
	if packet.get("release", false):
		_release_ribbons(item, project, center, age, int(packet["ref"]))
		return {"ok": true}
	if packet["type"] == 918:
		_draw_dust(item, project, center, age, int(packet.get("subtype", 0)))
		return {"ok": true}
	if packet["type"] == 1181:
		_draw_down_gate(item, project, center, age, int(packet.get("lane", 0)),
			float(packet.get("scale", 1.0)), float(packet.get("close_age", age)), int(packet["ref"]))
		return {"ok": true}
	if packet["type"] == 1180:
		_draw_mine_exit(item, project, center, age, int(packet.get("lane", 0)), int(packet["ref"]))
		return {"ok": true}
	if packet["type"] == 856:
		_ground_sparks(item, project, center, age, int(packet["ref"]), int(packet.get("rgb", 0xbbee00)))
		return {"ok": true}
	if packet["type"] == 854:
		_quad(item, project, center, Vector3.RIGHT, Vector3.UP, 40.0, 0.0, Color(0x8080ffff), GLOW)
		_draw_barrier_sparks(item, project, center, age, int(packet["ref"]))
		return {"ok": true}
	if packet["type"] == 853:
		_quad(item, project, center + Vector3.BACK * 20.0, Vector3.RIGHT, Vector3.UP, 35.0, 0.0, Color.WHITE, MINE_RING)
		var billboard := NativeProjection.CAMERA.inverse()
		# shortcut: keep the original 12-point, radius-35 emitter ring; replace the sampled phase when retail particles are qualified.
		for i in 12:
			var angle := TAU * float(i) / 12.0
			var phase := fposmod(age + float(i) / 12.0, 1.0)
			var origin := center + Vector3(35.0 * sin(angle), 35.0 * cos(angle), 40.0 * phase)
			_quad(item, project, origin, billboard.x, billboard.y, 6.0, 0.0, Color(1,1,1,1.0-phase), MINE_BLOB)
		return {"ok": true}
	if packet["type"] == 1160:
		var billboard := NativeProjection.CAMERA.inverse()
		# shortcut: authored upward travel and original two textures; qualify the timed draw phases with a matched reference.
		for i in 15:
			var phase := fposmod(age + float(i) / 15.0, 1.0)
			var angle := age + float(i) * TAU / 15.0
			var origin := center + Vector3(18.0 * sin(angle), 18.0 * cos(angle), 300.0 * phase)
			_quad(item, project, origin, billboard.x, billboard.y, 14.0, angle, Color(1,1,1,sin(phase*PI)), GLOW if i % 2 == 0 else MINE_PORTAL)
		return {"ok": true}
	# 776CA0: ground-space rays, and the short camera-facing 21 glow.
	var subtype: int = packet.get("subtype", 0)
	if subtype == 21:
		_draw_cast_sparks(item, project, center, age, float(packet["rate"]) * 0.01, int(packet["ref"]))
	if subtype != 21 and age > 1.8 and age < 10.0:
		var progress := (age - 1.8) / 8.2
		var envelope := 1.0 - progress * progress
		_quad(item, project, center, Vector3.RIGHT, Vector3.UP, 80.0 * envelope, -1.7 * age, Color(0x804122ff), RAYS)
		_quad(item, project, center, Vector3.RIGHT, Vector3.UP, 70.0 * envelope, -1.3 * age, Color(0x804122ff), RAYS)
	elif subtype != 22 and age > 0.7 and age < 1.7:
		age = (age - 0.7) / (1.7 - 0.7)
		var billboard := NativeProjection.CAMERA.inverse()
		_quad(item, project, center, billboard.x, billboard.y, 15.0 * sin(age * PI), 0.0, Color(0x9090a0ff), GLOW)
	return {"ok": true}


func _draw_barrier_sparks(item: RID, project: Callable, center: Vector3, age: float, reference: int) -> void:
	# shortcut: high-detail slot interval and effect-local seed, until the shared presentation RNG is wired.
	var newest := floori(age * 20.0)
	var basis := NativeProjection.CAMERA.inverse()
	var p0: Vector2 = project.call(center)
	var ax: Vector2 = project.call(center + Vector3(1.0, 0.0, 0.0)) - p0
	var ay: Vector2 = project.call(center + Vector3(0.0, 1.0, 0.0)) - p0
	var az: Vector2 = project.call(center + Vector3(0.0, 0.0, 1.0)) - p0
	var bx := ax * basis.x.x + ay * basis.x.y + az * basis.x.z
	var by := ax * basis.y.x + ay * basis.y.y + az * basis.y.z
	var probe := center + basis.x * 10.0 + basis.y * 10.0
	var probe_p := p0 + ax * (probe.x - center.x) + ay * (probe.y - center.y) + az * (probe.z - center.z)
	var affine := probe_p.distance_squared_to(project.call(probe)) < 1.0
	var anchor: Vector2 = p0
	var used := 0
	for emission in range(maxi(0, newest - 25), newest + 1):
		var elapsed := age - float(emission) * 0.05
		var fade := maxf(0.0, 255.0 - 200.0 * elapsed) / 256.0
		if fade <= 0.0: continue
		var seed := (reference * 257 + emission) & 0xffffffff
		var offset := Vector3.ZERO
		for axis in 3:
			seed = (seed * 214013 + 2531011) & 0xffffffff
			offset[axis] = 2.0 * float((seed >> 16) & 32767) / 32767.0 - 1.0
		offset = offset * Vector3(2.0, 2.0, 50.0) + Vector3.BACK * 50.0
		seed = (seed * 214013 + 2531011) & 0xffffffff
		var size := 3.0 + 4.0 * float((seed >> 16) & 32767) / 32767.0 + 10.0 * elapsed
		var tint := Color(0.25, 0.25, 0.5) * fade
		var origin := center + offset
		if affine:
			var pp := p0 + ax * (origin.x - center.x) + ay * (origin.y - center.y) + az * (origin.z - center.z)
			for j in 4:
				var corner: Vector2 = QUAD[j] * size
				_spark_points[used * 4 + j] = pp + bx * corner.x + by * corner.y
				_cast_colors[used * 4 + j] = tint
		else:
			for j in 4:
				var corner: Vector2 = QUAD[j] * size
				_spark_points[used * 4 + j] = project.call(origin + basis.x * corner.x + basis.y * corner.y)
				_cast_colors[used * 4 + j] = tint
		used += 1
	if used == 0: return
	for j in range(used * 4, GROUND_COUNT * 4): _spark_points[j] = anchor
	RenderingServer.canvas_item_add_triangle_array(item, _spark_indices, _spark_points, _cast_colors,
		_spark_uv, PackedInt32Array(), PackedFloat32Array(), _textures[GLOW].get_rid())


func _draw_cast_sparks(item: RID, project: Callable, center: Vector3, age: float, rate: float, reference: int) -> void:
	if age < 0.7: return
	# shortcut: sample the original high-detail interval using an effect-local CRT seed,
	# until graphics quality and the shared presentation RNG are explicit owners.
	var count := 1 + floori((minf(age, 1.7) - 0.7) * 100.0)
	var seed := reference
	var basis := NativeProjection.CAMERA.inverse()
	var p0: Vector2 = project.call(center)
	var ax: Vector2 = project.call(center + Vector3(1.0, 0.0, 0.0)) - p0
	var ay: Vector2 = project.call(center + Vector3(0.0, 1.0, 0.0)) - p0
	var az: Vector2 = project.call(center + Vector3(0.0, 0.0, 1.0)) - p0
	var bx := ax * basis.x.x + ay * basis.x.y + az * basis.x.z
	var by := ax * basis.y.x + ay * basis.y.y + az * basis.y.z
	var probe := center + basis.x * 10.0 + basis.y * 10.0
	var probe_p := p0 + ax * (probe.x - center.x) + ay * (probe.y - center.y) + az * (probe.z - center.z)
	var affine := probe_p.distance_squared_to(project.call(probe)) < 1.0
	var anchor: Vector2 = p0
	var used := 0
	for i in count:
		seed = (seed * 214013 + 2531011) & 0xffffffff
		var size := 2.0 + 4.0 * float((seed >> 16) & 32767) / 32767.0
		seed = (seed * 214013 + 2531011) & 0xffffffff
		var turn := PI * (2.0 * float((seed >> 16) & 32767) / 32767.0 - 1.0)
		var elapsed := (age - (0.7 + float(i) * 0.01)) / rate
		var fade := floori(255.0 - elapsed * 200.0)
		size -= 1.5 * elapsed
		if fade <= 0 or size <= 0.0: continue
		var envelope := clampf(minf((255.0 - fade) / 10.0, (fade + 1.0) / 96.0), 0.0, 1.0)
		var tint := Color(0.546875, 0.546875, 0.625) * envelope
		for j in 4:
			var corner: Vector2 = QUAD[j].rotated(turn) * size
			if affine:
				_spark_points[used * 4 + j] = p0 + bx * corner.x + by * corner.y
			else:
				_spark_points[used * 4 + j] = project.call(center + basis.x * corner.x + basis.y * corner.y)
			_cast_colors[used * 4 + j] = tint
		used += 1
	if used == 0: return
	for j in range(used * 4, GROUND_COUNT * 4): _spark_points[j] = anchor
	RenderingServer.canvas_item_add_triangle_array(item, _spark_indices, _spark_points, _cast_colors,
		_spark_uv, PackedInt32Array(), PackedFloat32Array(), _textures[SPARK].get_rid())


func _release_ribbons(item: RID, project: Callable, center: Vector3, age: float, reference: int) -> void:
	var progress := fposmod(age * 0.3, 1.0)
	# shortcut: effect-local phase seed until the presentation CRT draw is wired.
	var seed := (reference + int(age * 0.3)) * 214013 + 2531011
	var phase := float((seed >> 16) & 32767) * (TAU / 32767.0)
	var p0: Vector2 = project.call(center)
	var ax: Vector2 = project.call(center + Vector3(1.0, 0.0, 0.0)) - p0
	var ay: Vector2 = project.call(center + Vector3(0.0, 1.0, 0.0)) - p0
	var az: Vector2 = project.call(center + Vector3(0.0, 0.0, 1.0)) - p0
	var probe := center + Vector3(30.0, 0.0, 50.0)
	var affine := (p0 + ax * (probe.x - center.x) + ay * (probe.y - center.y) + az * (probe.z - center.z)).distance_squared_to(project.call(probe)) < 1.0
	for i in 50:
		var offset := progress * 100.0 + float(i)
		var z := 50.0 + offset * 0.3
		var angle := phase + offset * 0.25
		var radial := Vector3(cos(angle), sin(angle), 0.0)
		var point := center + Vector3(0.0, 0.0, z)
		var p1 := point + radial * 16.0
		var p2 := point + radial * 20.0
		var p3 := point + radial * 18.0 + Vector3.BACK * 2.0
		var p4 := point + radial * 18.0 - Vector3.BACK * 2.0
		if affine:
			_ribbon_points[2 * i] = p0 + ax * (p1.x - center.x) + ay * (p1.y - center.y) + az * (p1.z - center.z)
			_ribbon_points[2 * i + 1] = p0 + ax * (p2.x - center.x) + ay * (p2.y - center.y) + az * (p2.z - center.z)
			_ribbon_points[100 + 2 * i] = p0 + ax * (p3.x - center.x) + ay * (p3.y - center.y) + az * (p3.z - center.z)
			_ribbon_points[101 + 2 * i] = p0 + ax * (p4.x - center.x) + ay * (p4.y - center.y) + az * (p4.z - center.z)
		else:
			_ribbon_points[2 * i] = project.call(p1)
			_ribbon_points[2 * i + 1] = project.call(p2)
			_ribbon_points[100 + 2 * i] = project.call(p3)
			_ribbon_points[101 + 2 * i] = project.call(p4)
	_tint[0] = Color(0xd0a527ff) * sin(progress * PI)
	RenderingServer.canvas_item_add_triangle_array(item, _ribbon_indices, _ribbon_points, _tint,
		_ribbon_uv, PackedInt32Array(), PackedFloat32Array(), _textures[RELEASE_TEXTURES[1]].get_rid())


func _quad(item: RID, project: Callable, center: Vector3, x: Vector3, y: Vector3,
		half_extent: float, angle: float, tint: Color, texture: String) -> void:
	for i in 4:
		var offset: Vector2 = QUAD[i].rotated(angle) * half_extent
		_points[i] = project.call(center + x * offset.x + y * offset.y)
	_tint[0] = tint
	RenderingServer.canvas_item_add_triangle_array(item, _indices, _points, _tint, _uv,
		PackedInt32Array(), PackedFloat32Array(), _textures[texture].get_rid())


func _ground_sparks(item: RID, project: Callable, center: Vector3, age: float, reference: int, rgb: int) -> void:
	var alpha := clampf(1.0 - age * 104.0 / 255.0, 0.0, 1.0)
	var size := maxf(0.0, 20.0 - age * 8.0)
	var basis := NativeProjection.CAMERA.inverse()
	var p0: Vector2 = project.call(center)
	var ax: Vector2 = project.call(center + Vector3(1.0, 0.0, 0.0)) - p0
	var ay: Vector2 = project.call(center + Vector3(0.0, 1.0, 0.0)) - p0
	var az: Vector2 = project.call(center + Vector3(0.0, 0.0, 1.0)) - p0
	var bx := ax * basis.x.x + ay * basis.x.y + az * basis.x.z
	var by := ax * basis.y.x + ay * basis.y.y + az * basis.y.z
	var probe := center + basis.x * 10.0 + basis.y * 10.0
	var probe_p := p0 + ax * (probe.x - center.x) + ay * (probe.y - center.y) + az * (probe.z - center.z)
	var affine := probe_p.distance_squared_to(project.call(probe)) < 1.0
	# shortcut: stable effect-local seed until the original CRT presentation draws can be joined.
	var seed := reference
	for i in GROUND_COUNT:
		seed = (seed * 214013 + 2531011) & 0xffffffff
		var around := float((seed >> 16) & 32767) / 32767.0 * TAU
		seed = (seed * 214013 + 2531011) & 0xffffffff
		var acceleration := 10.0 + float((seed >> 16) & 32767) / 32767.0 * 80.0
		seed = (seed * 214013 + 2531011) & 0xffffffff
		var angle := float((seed >> 16) & 32767) / 32767.0 * TAU + 3.0 * age
		var origin := center + Vector3(25.0 * cos(around), 25.0 * sin(around),
			2.0 * age + acceleration * 0.5 * age * maxf(0.0, age - 1.0 / 60.0))
		if affine:
			var pp := p0 + ax * (origin.x - center.x) + ay * (origin.y - center.y) + az * (origin.z - center.z)
			for j in 4:
				var corner: Vector2 = QUAD[j].rotated(angle) * size
				_spark_points[i * 4 + j] = pp + bx * corner.x + by * corner.y
		else:
			for j in 4:
				var corner: Vector2 = QUAD[j].rotated(angle) * size
				_spark_points[i * 4 + j] = project.call(origin + basis.x * corner.x + basis.y * corner.y)
	_tint[0] = Color(rgb | 0xff000000) * alpha
	RenderingServer.canvas_item_add_triangle_array(item, _spark_indices, _spark_points, _tint, _spark_uv,
		PackedInt32Array(), PackedFloat32Array(), _textures[SPARK].get_rid())


func _draw_hellgate(item: RID, project: Callable, center: Vector3, age: float, reference: int, lane: int) -> void:
	if _hell_indices.is_empty():
		_hell_points.resize(HELLGATE_CAPACITY * 4)
		_hell_colors.resize(HELLGATE_CAPACITY * 4)
		_hell_uv.resize(HELLGATE_CAPACITY * 4)
		_hell_indices.resize(HELLGATE_CAPACITY * 6)
		for i in HELLGATE_CAPACITY:
			for j in 6: _hell_indices[i * 6 + j] = i * 4 + _indices[j]
		_canvas_materials()
	RenderingServer.canvas_item_set_material(item, (_hell_alpha if lane == 0 else _hell_additive).get_rid())
	var newest := floori(age * 200.0)
	var used := 0
	var palette: Array = HELLGATE_COLORS[lane]
	var steps: Array = HELLGATE_FADE_STEPS[lane]
	var anchor: Vector2 = project.call(center)
	# shortcut: sample the high-detail interval and keep the two blends in
	# separate batches until the original interleaved slot order and shared RNG are bound.
	for emission in range(maxi(0, newest - HELLGATE_CAPACITY + 1), newest + 1):
		var elapsed := age - float(emission) * 0.005
		var seed := ((reference + emission * 65537) * 214013 + 2531011) & 0xffffffff
		if int(((seed >> 16) & 32767) >= 26214) != lane: continue
		seed = (seed * 214013 + 2531011) & 0xffffffff
		var size := 125.0 + 30.0 * float((seed >> 16) & 32767) / 32767.0 - 35.0 * elapsed
		if size <= 0.0: continue
		seed = (seed * 214013 + 2531011) & 0xffffffff
		var turn := TAU * float((seed >> 16) & 32767) / 32767.0
		seed = (seed * 214013 + 2531011) & 0xffffffff
		var spin := 0.35 + 0.3 * float((seed >> 16) & 32767) / 32767.0
		turn += (spin + 1.25 * elapsed) * elapsed
		var fade := ceili(50.0 * elapsed)
		var stop := 0
		while stop < steps.size() - 1 and fade >= steps[stop]:
			fade -= int(steps[stop])
			stop += 1
		var color: Color = palette[stop].lerp(palette[stop + 1], float(fade) / float(steps[stop]))
		var origin := center - Vector3.BACK * (2.0 * elapsed * elapsed)
		for j in 4:
			var corner: Vector2 = QUAD[j].rotated(turn) * size
			_hell_points[used * 4 + j] = project.call(origin + Vector3(corner.x, corner.y, 0.0))
			_hell_colors[used * 4 + j] = color
			_hell_uv[used * 4 + j] = (_uv[j] + Vector2(lane, 0.0)) * 0.5
		used += 1
	if used == 0: return
	for j in range(used * 4, HELLGATE_CAPACITY * 4): _hell_points[j] = anchor
	RenderingServer.canvas_item_add_triangle_array(item, _hell_indices, _hell_points, _hell_colors,
		_hell_uv, PackedInt32Array(), PackedFloat32Array(), _textures[HELLGATE].get_rid())


func _canvas_materials() -> void:
	if _canvas_materials_ready: return
	_canvas_materials_ready = true
	_hell_alpha.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	_hell_additive.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	_hell_additive.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD


func _init_puff_arrays() -> void:
	if not _puff_indices.is_empty(): return
	_puff_points.resize(DUST_CAPACITY * 4)
	_puff_colors.resize(DUST_CAPACITY * 4)
	_puff_uv.resize(DUST_CAPACITY * 4)
	_puff_indices.resize(DUST_CAPACITY * 6)
	for i in DUST_CAPACITY:
		for j in 4: _puff_uv[i * 4 + j] = _uv[j]
		for j in 6: _puff_indices[i * 6 + j] = i * 4 + _indices[j]


## 0x0848b426/0x0848b726: cloud 10 (and 0) orbits the ring, 11..15 ping-pong
## between their two waypoints; the authored waypoints are (285·sin, 285·cos).
func _dust_cloud(subtype: int, phase: float) -> Vector2:
	var cycle := fposmod(phase, 1.0)
	if subtype == 0 or subtype == 10:
		return Vector2(285.0 * cos(TAU * cycle), 285.0 * sin(TAU * cycle))
	var segment := clampi(subtype - 11 if subtype > 9 else subtype - 1, 0, 4)
	var factor := 2.0 * cycle if cycle < 0.5 else 2.0 * (1.0 - cycle)
	var start := Vector2(285.0 * sin(DUST_ANGLES[segment]), 285.0 * cos(DUST_ANGLES[segment]))
	var finish := Vector2(285.0 * sin(DUST_ANGLES[segment + 1]), 285.0 * cos(DUST_ANGLES[segment + 1]))
	return start.lerp(finish, clampf(factor, 0.0, 1.0))


## 0x0842718c color ramp for one puff, indexed by its 0..255 life alpha. The
## authored ramp starts at a zero base, so a fresh puff fades in and a dying
## one fades out; under the sourceONE additive draw the ramp IS the fade,
## because vertex alpha never reaches the framebuffer.
func _dust_color(subtype: int, index: int) -> Color:
	var warm := Vector3(0.5859375, 0.390625, 0.390625) if subtype > 9 \
		else Vector3(0.5859375, 0.5859375, 0.765625)
	var hot := Vector3(0.765625, 0.1484375, 0.1171875) if subtype > 9 \
		else Vector3(0.765625, 0.41015625, 0.1171875)
	var from := Vector3.ZERO
	var to := warm
	var top := 254
	var span := 5.0
	if index < 250:
		from = warm
		to = hot
		top = 249
		span = 50.0
		if index < 200:
			from = hot
			to = Vector3.ZERO
			top = 199
			span = 201.0
	var shade := from.lerp(to, clampf(float(top - index) / span, 0.0, 1.0))
	return Color(shade.x, shade.y, shade.z, 1.0)


## 0x0848b726/0x0848bda8: the cloud id rides the barrier handle and the puff
## emitter is authored without any randomization, so the whole family is a
## pure function of age. shortcut: the graphics-quality 1.0 emission interval.
func _draw_dust(item: RID, project: Callable, center: Vector3, age: float, subtype: int) -> void:
	_init_puff_arrays()
	var step := 0.01 if subtype == 0 or subtype == 10 else 0.02
	var emit_end := minf(age, DUST_TTL)
	var basis := NativeProjection.CAMERA.inverse()
	var anchor: Vector2 = project.call(center)
	var used := 0
	var first := maxi(0, floori((age - DUST_LIFE) / step) + 1)
	var last := mini(floori(emit_end / step), first + DUST_CAPACITY - 1)
	for emission in range(first, last + 1):
		var born := float(emission) * step
		var alpha := 255.0 - 150.0 * (age - born)
		var size := 10.0 - 2.0 * (age - born)
		if alpha <= 0.0 or size <= 0.0: continue
		var cloud := _dust_cloud(subtype, born * 0.25)
		var origin := center + Vector3(cloud.x, cloud.y, 0.0)
		var tint := _dust_color(subtype, int(alpha))
		for j in 4:
			var corner: Vector2 = QUAD[j] * size
			_puff_points[used * 4 + j] = project.call(origin + basis.x * corner.x + basis.y * corner.y)
			_puff_colors[used * 4 + j] = tint
		used += 1
	if used == 0: return
	for j in range(used * 4, DUST_CAPACITY * 4): _puff_points[j] = anchor
	RenderingServer.canvas_item_add_triangle_array(item, _puff_indices, _puff_points, _puff_colors,
		_puff_uv, PackedInt32Array(), PackedFloat32Array(), _textures[GLOW].get_rid())


## 0x0842b594 per-channel pulse: up over the first 0.3 of the cycle, back down
## over the remaining 0.7.
func _channel_wobble(time: float) -> float:
	var cycle := fposmod(time, 1.0)
	return cycle / 0.3 if cycle < 0.3 else (1.0 - cycle) / 0.7


## 0x084b7580/0x084b771a down gate (Quest 22's portal, not the 1161 hell
## gate). Lane 0 is the alpha-blended smoke column, lane 1 the two additive
## glow clusters; the session's scale is the authoritative close fade, and
## the smoke column froze at the reported close age exactly like state 1
## skips both the emitter and the pool.
func _draw_down_gate(item: RID, project: Callable, center: Vector3, age: float,
		lane: int, fade: float, close_age: float, reference: int) -> void:
	if fade <= 0.0: return
	if lane == 0:
		_canvas_materials()
		RenderingServer.canvas_item_set_material(item, _hell_alpha.get_rid())
		_gate_smoke(item, project, center, close_age, reference)
		return
	var basis := NativeProjection.CAMERA.inverse()
	var pulse := 1.0 + 0.2 * sin(age * 0.94499999)
	var wobble := _channel_wobble(age * 0.94499999)
	var hot := (48.0 + 16.0 * wobble) / 255.0
	var lit := (112.0 + 16.0 * wobble) / 255.0
	for site: Vector3 in [Vector3(-36.0, -257.0, 60.0), Vector3(57.0, -207.0, 60.0)]:
		var origin := center + site
		_quad(item, project, origin, basis.x, basis.y, pulse * fade * 80.0, 0.0,
			Color(1.0, hot, hot, 1.0), GLOW01)
		_quad(item, project, origin, basis.x, basis.y, fade * 17.0, 0.0,
			Color(1.0, lit, lit, 1.0), MINE_PORTAL)


## 0x084b7a3c/0x084b771a: smoke puffs rise from the authored spawn box at
## 0.06 s intervals, one of four PARTICLE_SMOKE03 atlas cells each.
## shortcut: graphics-quality interval and an effect-local CRT seed for the
## spawn-box/size/heading/spin/frame rolls the retail rand() supplies.
func _gate_smoke(item: RID, project: Callable, center: Vector3, close_age: float, reference: int) -> void:
	_init_puff_arrays()
	var basis := NativeProjection.CAMERA.inverse()
	var anchor: Vector2 = project.call(center)
	var used := 0
	var first := maxi(0, floori((close_age - GATE_SMOKE_LIFE) / GATE_SMOKE_STEP) + 1)
	var last := mini(floori(close_age / GATE_SMOKE_STEP), first + DUST_CAPACITY - 1)
	for emission in range(first, last + 1):
		var born := float(emission) * GATE_SMOKE_STEP
		var alpha := 255.0 - 65.0 * (close_age - born)
		if alpha <= 0.0: continue
		var seed := (reference * 257 + emission * 65537) & 0xffffffff
		var offset := Vector3(-22.0, -113.0, 30.0)
		var velocity := Vector3(-30.0, 60.0, 0.0)
		for axis in 3:
			seed = (seed * 214013 + 2531011) & 0xffffffff
			offset[axis] += 5.0 * (float((seed >> 16) & 32767) / 32767.0 - 1.0)
		for axis in 3:
			seed = (seed * 214013 + 2531011) & 0xffffffff
			velocity[axis] += 6.0 * (float((seed >> 16) & 32767) / 32767.0 - 1.0)
		seed = (seed * 214013 + 2531011) & 0xffffffff
		var size := 25.0 + 6.0 * (float((seed >> 16) & 32767) / 32767.0 - 1.0)
		seed = (seed * 214013 + 2531011) & 0xffffffff
		var turn := PI * float((seed >> 16) & 32767) / 32767.0
		seed = (seed * 214013 + 2531011) & 0xffffffff
		var spin := float((seed >> 16) & 32767) / 32767.0 - 1.0
		seed = (seed * 214013 + 2531011) & 0xffffffff
		var frame := int((seed >> 16) & 32767) % 4
		var elapsed := close_age - born
		size += 12.0 * elapsed
		turn += spin * elapsed
		# 0x0842718c: the smoke ramp fades in from its zero base, holds warm,
		# then its authored alpha runs out below index 204.
		var index := int(alpha)
		var tint := Color(0.9, 0.7, 0.7, (50.0 / 256.0) * float(index + 2) / 206.0)
		if index > 234:
			tint = Color(0.99609375, 0.390625, 0.390625, 0.0).lerp(
				Color(0.9, 0.7, 0.7, 50.0 / 256.0), clampf(float(254 - index) / 20.0, 0.0, 1.0))
		elif index >= 205:
			tint = Color(0.9, 0.7, 0.7, 50.0 / 256.0)
		var origin := center + offset + velocity * elapsed
		for j in 4:
			var corner: Vector2 = QUAD[j].rotated(turn) * size
			_puff_points[used * 4 + j] = project.call(origin + basis.x * corner.x + basis.y * corner.y)
			_puff_colors[used * 4 + j] = tint
			_puff_uv[used * 4 + j] = (_uv[j] + Vector2(frame % 2, frame / 2)) * 0.5
		used += 1
	if used == 0: return
	for j in range(used * 4, DUST_CAPACITY * 4): _puff_points[j] = anchor
	RenderingServer.canvas_item_add_triangle_array(item, _puff_indices, _puff_points, _puff_colors,
		_puff_uv, PackedInt32Array(), PackedFloat32Array(), _textures[SMOKE].get_rid())


## 0x084b5b04 mine-exit teleporter (type 1180, Valor's exit record 66664): a
## stadium-shaped 20x34-cell pad animating the seven original MINIMAP
## fragments as a 5 s cross-fade slideshow, every cell shaded by a vortex
## field riding the 5 rad/s swirl and lifted by its radial ripple, over two
## FX_WHIRL ellipses at the anchor. Lane 0 is the alpha-blended pad and
## WHIRL03; lane 1 the additive WHIRL04.
func _draw_mine_exit(item: RID, project: Callable, center: Vector3, age: float,
		lane: int, reference: int) -> void:
	_init_mine_grid()
	_canvas_materials()
	# 0x084b6736 fade-in ramp; 0x084b6f9c scales the whole draw by sin(pi/2).
	var fade := minf(0.5 * age, 1.0)
	if fade <= 0.0: return
	var scale := sin(PI / 2.0 * fade)
	if scale <= 0.0: return
	var swirl := fposmod(5.0 * age, TAU)
	if lane == 1:
		RenderingServer.canvas_item_set_material(item, _hell_additive.get_rid())
		_mine_whirl(item, project, center, _mine_ring(age, 0.4), scale, WHIRL04, 175)
		return
	RenderingServer.canvas_item_set_material(item, _hell_alpha.get_rid())
	# 0x084b6b44: 3 s hold, 1 s cross-in, 1 s cross-out on the 5 s cycle.
	var phase := fposmod(age, 5.0)
	var blend_a := 15
	var blend_b := 0
	if phase > 4.0:
		blend_a = int((5.0 - phase) * 15.9)
		blend_b = 15
	elif phase > 3.0:
		blend_b = int((phase - 3.0) * 15.9)
	var cycle := int(age / 5.0)
	if blend_a > 0:
		_mine_grid_layer(item, project, center, blend_a,
			_mine_texture(reference, cycle), swirl, scale)
	if blend_b > 0:
		_mine_grid_layer(item, project, center, blend_b,
			_mine_texture(reference, cycle + 1), swirl, scale)
	_mine_whirl(item, project, center, _mine_ring(age, 0.3), scale, WHIRL03, 143)


## 0x084b5b04: the 20x34 vertex grid with its authored UV window, cell-space
## radius, and stadium intensity (two radius-10 caps at cols 10 and 24 plus
## the band between them, level = int((10 - reach) * 3.2) clamped to 15).
func _init_mine_grid() -> void:
	if not _mine_indices.is_empty(): return
	_mine_base.resize(680)
	_mine_uv_grid.resize(680)
	_mine_dx.resize(680)
	_mine_dy.resize(680)
	_mine_radius.resize(680)
	_mine_intensity.resize(680)
	_mine_points.resize(680)
	_mine_colors.resize(680)
	for col in 34:
		for row in 20:
			var cell := row + 20 * col
			_mine_base[cell] = Vector2((row - 10) * 6.0, (col - 17) * 6.0)
			_mine_uv_grid[cell] = Vector2(row * 0.030303031, 1.0 - col * 0.030303031)
			_mine_dx[cell] = col - 17.0
			_mine_dy[cell] = row - 9.5
			_mine_radius[cell] = sqrt((col - 17.0) ** 2 + (row - 9.5) ** 2)
			if col > 23:
				_mine_intensity[cell] = _mine_reach_level(
					sqrt((col - 24.0) ** 2 + (row - 9.5) ** 2))
			elif col > 9:
				_mine_intensity[cell] = _mine_reach_level(absf(row - 9.5))
			else:
				_mine_intensity[cell] = _mine_reach_level(
					sqrt((row - 9.5) ** 2 + (10.0 - col) ** 2))
	for col in 33:
		for row in 19:
			var corner := row + 20 * col
			for index in [corner, corner + 20, corner + 1, corner + 1, corner + 20, corner + 21]:
				_mine_indices.append(index)


func _mine_reach_level(reach: float) -> int:
	if reach > 10.0: return 0
	return mini(int((10.0 - reach) * 3.2), 15)


## 0x084b681a: the vortex tangent (-dy.sin(r - swirl), -1, -dx.sin(r - swirl))
## normalized and lit by (2/3, -2/3, 1/3) gives the animated per-cell gray;
## the alpha is the authored intensity x blend LUT int(i * n * 17/15) and the
## ripple lifts each cell by 5.cos(2r - swirl).
func _mine_grid_layer(item: RID, project: Callable, center: Vector3, blend: int,
		texture: int, swirl: float, scale: float) -> void:
	for cell in 680:
		var radius := _mine_radius[cell]
		var sine := sin(radius - swirl)
		var vx := -_mine_dy[cell] * sine / radius
		var vz := -_mine_dx[cell] * sine / radius
		var inv := 1.0 / sqrt(vx * vx + 1.0 + vz * vz)
		var gray := clampi(int((inv * (0.66666669 * vx + 0.66666669
			+ 0.33333334 * vz) + 1.0) * 127.9), 0, 255)
		_mine_colors[cell] = Color8(gray, gray, gray, int(_mine_intensity[cell] * blend * 1.1333333))
		var base := _mine_base[cell]
		_mine_points[cell] = project.call(Vector3(center.x + base.x * scale,
			center.y + base.y * scale,
			center.z + 95.0 + scale * 5.0 * cos(2.0 * radius - swirl)))
	RenderingServer.canvas_item_add_triangle_array(item, _mine_indices, _mine_points,
		_mine_colors, _mine_uv_grid, PackedInt32Array(), PackedFloat32Array(),
		_textures[MINE_EXIT_TABLE[texture]].get_rid())


## 0x084b6b44: the whirl rings spin at 0.3/0.4 rad/s but divide by the
## fade-in ramp 6744 (floored at 0.1), so they wind up fast and settle.
func _mine_ring(age: float, rate: float) -> float:
	return 0.8 + rate * (0.1 * minf(age, 0.2)
		+ 2.0 * log(clampf(age, 0.2, 2.0) / 0.2) + maxf(0.0, age - 2.0))


## 0x084b5b04 draws two rand()%16 slots at birth and swaps one in per 5 s
## cycle. shortcut: the retail rand() sequence is an effect-local CRT seed
## until the presentation RNG is an explicit owner.
func _mine_texture(reference: int, slot: int) -> int:
	var seed := (reference * 40503 + 1) & 0xffffffff
	for i in slot + 1:
		seed = (seed * 214013 + 2531011) & 0xffffffff
	return int((seed >> 16) & 32767) % 16


## 0x084b6f9c: both WHIRL quads ride the same 125x220 ellipse at the anchor,
## their four corners at the authored phase offsets 0, pi/2, 3pi/2, pi.
func _mine_whirl(item: RID, project: Callable, center: Vector3, angle: float,
		scale: float, texture: String, alpha: int) -> void:
	var offsets := [0.0, PI / 2.0, 3.0 * PI / 2.0, PI]
	for k in 4:
		var turn: float = angle + offsets[k]
		_points[k] = project.call(Vector3(center.x + scale * 125.0 * sin(turn),
			center.y + scale * 220.0 * cos(turn), center.z + 95.0))
	_tint[0] = Color(1.0, 1.0, 1.0, alpha / 255.0)
	RenderingServer.canvas_item_add_triangle_array(item, _whirl_triangles, _points,
		_tint, _whirl_uv, PackedInt32Array(), PackedFloat32Array(), _textures[texture].get_rid())
