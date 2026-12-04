extends RefCounted
## Gold sub_84B1E12 (00035.c:1661-1717) draws the type1172 FX_GUNFIRE muzzle
## flash: 24 interleaved verts / 8 triangles in ONE additive ONE/ONE canvas
## item, authored UVs and per-vertex colors -- warm 255,176,159 sheets plus the
## outer 160,160,160 sheets whose authored alpha0 the ONE/ONE path ignores.
## Orientation is the shortest arc (0,1,0)->unit(event direction), identity for
## a degenerate axis (zero or antiparallel direction, source behaviour), the
## translate is the event world position, and the scale is the weapon word's
## (1856:0.7, 1855:2.0, 1857:1.4, else 1.0). The window is the source's hard
## 0.1 s age cutoff with no fade, and mounting consumes no RNG.
## Presentation prerequisite only: the real muzzle producer owns the packet,
## the clock and the light/audio the source also emits; this view owns neither.
const ADD_SHADER := preload("res://shaders/native_corpse_add.gdshader")

## sub_84B1DE6: fadd/fst age, then fcomp DWORD ds:0x8709C1C -- the packed f32
## 0.1 (0x3DCCCCCD), strict >. A stored f32(0.1) age is still inside the
## window; the first f32 above it retires. No alpha/tint/scale change before.
const AGE_CUTOFF := 0.100000001490116119384765625
const TEXTURES: Array[String] = ["particle_gunfire01.tga", "particle_gunfire02.tga",
	"particle_gunfire03.tga", "particle_gunfire04.tga"]
## sub_84B2066 00035.c:1740-1749 scale/sample by the weapon word at event+0x38.
const WEAPON_SCALE := {1856: 0.7, 1855: 2.0, 1857: 1.4}

## Vertex record {u,v | r,g,b,a | x,y,z}; one glDrawArrays(GL_TRIANGLES,0,24)
## over consecutive triples = 8 triangles. Warm 0xFF9FB0FF, outer 0x00A0A0A0.
var UVS := PackedVector2Array([Vector2(0, 1), Vector2(0, 0), Vector2(1, 1),
	Vector2(0, 0), Vector2(1, 1), Vector2(1, 0), Vector2(0, 1), Vector2(0, 0),
	Vector2(1, 1), Vector2(0, 0), Vector2(1, 1), Vector2(1, 0), Vector2(0, 1),
	Vector2(0, 0), Vector2(1, 1), Vector2(0, 0), Vector2(1, 1), Vector2(1, 0),
	Vector2(0, 1), Vector2(0, 0), Vector2(1, 1), Vector2(0, 0), Vector2(1, 1),
	Vector2(1, 0)])
var COLORS := PackedColorArray([
	Color(1.0, 176.0 / 255.0, 159.0 / 255.0, 1.0),
	Color(1.0, 176.0 / 255.0, 159.0 / 255.0, 1.0),
	Color(1.0, 176.0 / 255.0, 159.0 / 255.0, 1.0),
	Color(1.0, 176.0 / 255.0, 159.0 / 255.0, 1.0),
	Color(1.0, 176.0 / 255.0, 159.0 / 255.0, 1.0),
	Color(1.0, 176.0 / 255.0, 159.0 / 255.0, 1.0),
	Color(1.0, 176.0 / 255.0, 159.0 / 255.0, 1.0),
	Color(1.0, 176.0 / 255.0, 159.0 / 255.0, 1.0),
	Color(1.0, 176.0 / 255.0, 159.0 / 255.0, 1.0),
	Color(1.0, 176.0 / 255.0, 159.0 / 255.0, 1.0),
	Color(1.0, 176.0 / 255.0, 159.0 / 255.0, 1.0),
	Color(1.0, 176.0 / 255.0, 159.0 / 255.0, 1.0),
	Color(160.0 / 255.0, 160.0 / 255.0, 160.0 / 255.0, 0.0),
	Color(160.0 / 255.0, 160.0 / 255.0, 160.0 / 255.0, 0.0),
	Color(160.0 / 255.0, 160.0 / 255.0, 160.0 / 255.0, 0.0),
	Color(160.0 / 255.0, 160.0 / 255.0, 160.0 / 255.0, 0.0),
	Color(160.0 / 255.0, 160.0 / 255.0, 160.0 / 255.0, 0.0),
	Color(160.0 / 255.0, 160.0 / 255.0, 160.0 / 255.0, 0.0),
	Color(160.0 / 255.0, 160.0 / 255.0, 160.0 / 255.0, 0.0),
	Color(160.0 / 255.0, 160.0 / 255.0, 160.0 / 255.0, 0.0),
	Color(160.0 / 255.0, 160.0 / 255.0, 160.0 / 255.0, 0.0),
	Color(160.0 / 255.0, 160.0 / 255.0, 160.0 / 255.0, 0.0),
	Color(160.0 / 255.0, 160.0 / 255.0, 160.0 / 255.0, 0.0),
	Color(160.0 / 255.0, 160.0 / 255.0, 160.0 / 255.0, 0.0)])
var LOCAL := PackedVector3Array([
	Vector3(-5, -12.5, 0), Vector3(-5, 12.5, 0), Vector3(5, -2.5, 0),
	Vector3(-5, 12.5, 0), Vector3(5, -2.5, 0), Vector3(5, 12.5, 0),
	Vector3(0, -2.5, -10), Vector3(0, 12.5, -10), Vector3(0, -2.5, 10),
	Vector3(0, 12.5, -10), Vector3(0, -2.5, 10), Vector3(0, 12.5, 10),
	Vector3(-10, -5, 0), Vector3(-10, 25, 0), Vector3(10, -5, 0),
	Vector3(-10, 25, 0), Vector3(10, -5, 0), Vector3(10, 25, 0),
	Vector3(0, -5, -10), Vector3(0, 25, -10), Vector3(0, -5, 10),
	Vector3(0, 25, -10), Vector3(0, -5, 10), Vector3(0, 25, 10)])
var INDICES := PackedInt32Array([0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11,
	12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23])

var _textures: Array[Texture2D] = []
var _material: ShaderMaterial
var _live: Dictionary[String, bool] = {}
var _points := PackedVector2Array()


## Mount the four authored textures once, before any producer RNG draw.
func _mount(pak: Sacred.Pak) -> String:
	if pak == null or not pak.is_open():
		return "gunfire FX requires its mounted texture.pak owner"
	var mounted: Array[Texture2D] = []
	for name: String in TEXTURES:
		var entry := Sacred.TextureFormat.find_model_texture(pak, name)
		var image := Sacred.TextureFormat.decode_texture(pak, entry) if entry >= 0 else null
		if image == null:
			return "gunfire FX cannot decode " + name
		mounted.append(ImageTexture.create_from_image(image))
	_textures = mounted
	_material = ShaderMaterial.new()
	_material.shader = ADD_SHADER
	return ""


static func _validate(flash: Dictionary) -> String:
	if not flash.get("id") is String or flash["id"].is_empty():
		return "gunfire packet id differs"
	if not flash.get("raw_position") is Vector2i:
		return "gunfire packet lacks the native world position"
	if not flash.get("position") is Vector3 or not (flash["position"] as Vector3).is_finite():
		return "gunfire packet world position differs"
	if not flash.get("direction") is Vector3 or not (flash["direction"] as Vector3).is_finite():
		return "gunfire packet direction differs"
	if not flash.get("weapon") is int:
		return "gunfire packet weapon word differs"
	if not flash.get("texture_index") is int or flash["texture_index"] < 0 or flash["texture_index"] > 3:
		return "gunfire packet texture index differs"
	if not (flash.get("age") is float or flash.get("age") is int) \
			or not is_finite(float(flash["age"])) or float(flash["age"]) < 0.0:
		# NaN compares false everywhere and +inf would read as retirement;
		# a non-finite producer age is a broken packet, not a tick.
		return "gunfire packet age differs"
	if not flash.get("alive") is bool:
		return "gunfire packet alive flag differs"
	return ""


## The muzzle producer owns the clock and supplies each packet's active age;
## this view owns no second lifecycle. A flash leaving the list, or crossing
## the source's strict 0.1 s cutoff, retires without a fade frame.
func sync(view: SectorView, flashes: Array, pak: Sacred.Pak, to_port: Callable) -> String:
	if view == null or pak == null or not pak.is_open() or not to_port.is_valid():
		return "gunfire FX requires its mounted SectorView, texture.pak and projection owners"
	if _textures.is_empty():
		if flashes.is_empty():
			return ""
		var mount := _mount(pak)
		if not mount.is_empty():
			return mount
	# Validate the whole batch before admitting any of it: a refused packet
	# must not leave a partially mutated live set behind. Elements are read
	# as Variant so a non-Dictionary cannot bypass _validate through the
	# typed loop's runtime conversion, and one id means one live muzzle
	# event -- conflicting duplicates are refused, not silently overwritten.
	var seen: Dictionary = {}
	for element: Variant in flashes:
		if not element is Dictionary:
			return "gunfire packet is not the producer's source dictionary"
		var invalid := _validate(element)
		if not invalid.is_empty():
			return invalid
		var id: String = element["id"]
		if seen.has(id):
			return "gunfire batch carries two conflicting packets for " + id
		seen[id] = true
	var next: Dictionary[String, bool] = {}
	for flash: Dictionary in flashes:
		# No draw before start (alive) and none after age > 0.1: retirement,
		# not a dimmed final frame.
		if not bool(flash["alive"]) or float(flash["age"]) > AGE_CUTOFF:
			continue
		var id: String = flash["id"]
		var result: Dictionary = view.register_native_corpse_fx({
			"id": id, "type": 1172, "raw_position": flash["raw_position"],
			"support_ref": 0, "layer": 0, "phase_flags20": 0x10000000,
			"age": float(flash["age"]), "position": flash["position"], "state": flash},
			Callable(self, "draw"), to_port)
		if result.has("error"):
			return str(result["error"])
		next[id] = true
	for id: String in _live.keys():
		if not next.has(id):
			view.remove_native_corpse_fx(id)
	_live = next
	return ""


## sub_84B2066 00035.c:1770-1782: unit direction when |dir| >= 1e-7, else
## (0,0,0); axis = (0,1,0) x dir; a degenerate axis keeps the identity matrix
## verbatim (so a downward direction is NOT rotated), never a default axis.
static func orientation(direction: Vector3) -> Basis:
	var length := direction.length()
	if length < 1.0e-7:
		return Basis.IDENTITY
	var unit := direction / length
	var axis := Vector3(unit.z, 0.0, -unit.x)
	if axis.length_squared() <= 0.0:
		return Basis.IDENTITY
	return Basis(axis.normalized(), acos(clampf(unit.y, -1.0, 1.0)))


## FloorView calls this per admitted slot with the displayed generation's
## projection. ONE item, ONE triangle array, no tint/time term: the flash is
## constant for its whole 0.1 s window.
func draw(item: RID, packet: Dictionary, project: Callable) -> Dictionary:
	if not item.is_valid() or not project.is_valid() or _textures.is_empty():
		return {"error": "gunfire flash lacks its mounted art, native floor slot and projection"}
	RenderingServer.canvas_item_clear(item)
	var state: Dictionary = packet["state"]
	if not bool(state["alive"]) or float(state["age"]) > AGE_CUTOFF:
		return {"ok": true}
	var basis := orientation(state["direction"])
	var scale := float(WEAPON_SCALE.get(int(state["weapon"]), 1.0))
	var center: Vector3 = packet["position"]
	if _points.size() != LOCAL.size():
		_points.resize(LOCAL.size())
	for i in LOCAL.size():
		var point: Variant = project.call(center + basis * (LOCAL[i] * scale))
		if not point is Vector2 or not point.is_finite():
			return {"error": "gunfire flash did not receive finite displayed-generation projection"}
		_points[i] = point
	RenderingServer.canvas_item_set_material(item, _material.get_rid())
	RenderingServer.canvas_item_set_default_texture_filter(item, RenderingServer.CANVAS_ITEM_TEXTURE_FILTER_LINEAR)
	RenderingServer.canvas_item_add_triangle_array(item, INDICES, _points, COLORS, UVS,
		PackedInt32Array(), PackedFloat32Array(), _textures[int(state["texture_index"])].get_rid())
	return {"ok": true}
