extends RefCounted
## Reads bootstrap inputs from the owned September tree or December MODE1/2048 disc.
## Gold archives use their existing readers. Mounting here does not execute the ACS VM.

const ACS := preload("res://formats/armalion_acs.gd")
const Pak := preload("res://formats/pak.gd")
const Mixed := preload("res://formats/mixed.gd")
const Models := preload("res://formats/models.gd")
const Tiles := preload("res://formats/tiles.gd")
const SaveView := preload("res://formats/armalion_save_view.gd")
const Gfx := preload("res://formats/armalion_gfx.gd")
const Triggers := preload("res://formats/triggers.gd")

const SEP_EXECUTABLES := {
	"86c8fe6c266b9c3c4690ac84957d2593ffe1a9fe0459c7231b301c74b0b9c120": "",
	"c2444f4754e48561794bd69f5ba16014b9de9382e18ecfcaedc253e6b718d99a": "us",
	"1ac22178c306a21b39e577c7661e4f340ae6c192d18c2f9be51d5f4743d09095": "de",
}
const SEP_FILES := {
	"Scripts/SCRIPT.PAK": "3034b6de60a1c8b938971e4711cff62ced139ddd2bb91ea9cc528c8594a3df0b",
	"World/Sectors.key": "1bf2c30f6783b469ac7651b48420f275ae82ae40392e7fc7aee61c4dc0fa62e4",
	"World/Sectors.wld": "8b3cd218cf187b39b464d13170bfbb64cacddcb558f3bb365839b9b38cef91d2",
	"World/Static.PAK": "caf320b19f80a9bacbdca8a32e401326782fc4c6386927b312c07683d46cdd00",
	"World/Floor.PAK": "f46b62da204fae2498f5df2ee72d1f0629956b41830e05da3e2b869914ef59ac",
	"World/Triggers.PAK": "1ec30729fde7ab552f0c4c486e54bf5af4935eeefc18fc91438f47abe0ea21f5",
	"PAK/Items.pak": "ead803c70a5478e8e37509b2e04a22fe376dd24f8536f4029f2c008bbd159daa",
	"PAK/MIXED.PAK": "550729938b6d56194a535ae293e2728b90bffe21fa691641aa55672958ec07f5",
	"PAK/GFX.PAK": "912d74b62612c33c2d5f04789862ac1637cbd62d0c610272f1500d604b1ffa4c",
	"PAK/MODELS.PAK": "2a45e65757d3e7fadd4686c37d24f2f24aee506cb2a0955da6db94c48a584f84",
	"PAK/TEXTURE.PAK": "a96c815818dc1eb5f93049b878c9f5811d51a581371bad6fbf5f79149e8fa045",
	"PAK/Tiles.pak": "e8c1aa08067abca829e39379721f856d888e1534f0e8dad5e210807ea7732774",
}
const DEC_IMAGE := "3c7d56193fff72a110ee1da7d4740271186038e480b6392dab92cd7f63e107bb"
const DEC_SIZE := 1105264640
# shortcut: fixed extents of the hash-pinned disc; add an ISO reader for another image.
const DEC_MEMBERS := {
	"Scripts/SCRIPT.PAK": [396784, 25304], "World/Sectors.key": [436557, 640768],
	"World/Sectors.wld": [436870, 165652100], "World/Static.PAK": [517755, 30910976],
	"World/Floor.PAK": [398356, 78204928],
	"World/Triggers.PAK": [532849, 21596],
	"PAK/Items.pak": [140809, 8782080],
	"PAK/MIXED.PAK": [145098, 1760576],
	"PAK/GFX.PAK": [45258, 195686658],
	"PAK/MODELS.PAK": [145958, 53455420],
	"PAK/TEXTURE.PAK": [193036, 368395663],
	"PAK/Tiles.pak": [373650, 1055288],
	"save/GAME00.PAK": [539158, 627319],
}
const SCRIPT := "Scripts/SCRIPT.PAK"
const KEY := "World/Sectors.key"
const WORLD := "World/Sectors.wld"
const STATICS := "World/Static.PAK"
const FLOOR := "World/Floor.PAK"
const TRIGGERS := "World/Triggers.PAK"
const ITEMS := "PAK/Items.pak"
const SCENERY := "PAK/MIXED.PAK"
const SOFTWARE_SPRITES := "PAK/GFX.PAK"
const GFX_COUNT := 65536
const MODELS := "PAK/MODELS.PAK"
const TEXTURES := "PAK/TEXTURE.PAK"
const TILESET := "PAK/Tiles.pak"
const BUNDLED_SAVE := "save/GAME00.PAK"
const MESH_ROOT := 1264
const MAX_OVERLAYS := 10
const MISSING_SECTOR := Vector2i(-1, -1)

var build := ""
var _start_screen := Vector2i.ZERO
var variant := ""
var content_identity := ""
var error := ""
var sector_count := 0
var _members: Dictionary = {}
var _scripts := PackedByteArray()
var _names: Dictionary = {}
var _offsets := PackedInt32Array()
var _static_count := 0
var _sound_banks: Dictionary[String, FileAccess] = {}
var _sound_names: Dictionary[String, Dictionary] = {}
var _september_text: FileAccess
var _item_symbols: Dictionary = {}
var _item_count := 0
var _sectors: Dictionary[Vector2i, Vector2i] = {}
var _weather_offsets: Dictionary[Vector2i, int] = {}
var _dungeon_weather: Dictionary[Vector2i, bool] = {}
var _december_sector_coords: Array[Vector2i] = []
var _december_sector_neighbors: Array[PackedInt32Array] = []
var _world_offsets := PackedInt32Array()
var _raised_tables: Dictionary[int, Vector3i] = {}
var _mesh_packets: Dictionary[String, Dictionary] = {}
var models: Models
var textures: Pak
var _tiles: Tiles
var _floor: Pak
var _mixed: Mixed
var _hero_life: Dictionary[int, int] = {}
var _character_types := PackedInt32Array()
var _december_character_tables := PackedByteArray()
var _september_character_tables := PackedByteArray()
var _september_progression_tables := PackedByteArray()
var _september_weapons := PackedByteArray()
var _september_armor := PackedByteArray()
var _september_npc_parry: Dictionary[int, Vector2i] = {}
var _september_npc_power: Dictionary[int, Vector4i] = {}
var _september_weapon_random := PackedByteArray()
var _creature_life: Dictionary[int, Vector2i] = {}


func _init(path: String) -> void:
	var source := FileAccess.open(path, FileAccess.READ)
	if source == null:
		error = "Armalion executable or disc could not be opened"
		return
	var length := source.get_length()
	if length not in [3960896, 4051008, DEC_SIZE]:
		error = "not an owned Armalion executable or disc"
		return
	var digest := FileAccess.get_sha256(path)
	var mounted: Dictionary = {}
	var expected := 0
	var symbol_source := [source, 0, length]
	var symbol_offset := 0
	if SEP_EXECUTABLES.has(digest):
		expected = 1201
		symbol_offset = 2232216 if SEP_EXECUTABLES[digest] == "us" else 2150192
		var root := path.get_base_dir()
		for member: String in SEP_FILES:
			var member_path := root.path_join(member)
			var file := FileAccess.open(member_path, FileAccess.READ)
			if file == null or FileAccess.get_sha256(member_path) != SEP_FILES[member]:
				error = "September Armalion content does not match: " + member
				return
			mounted[member] = [file, 0, file.get_length()]
	elif length == DEC_SIZE and digest == DEC_IMAGE:
		expected = 1251
		symbol_source = [source, 532860 * 2048, 5226564]
		symbol_offset = 2734816
		for member: String in DEC_MEMBERS:
			var extent: Array = DEC_MEMBERS[member]
			mounted[member] = [source, extent[0] * 2048, extent[1]]
	else:
		error = "unrecognized Armalion media identity"
		return
	var key := _read(mounted[KEY], 0, 24)
	var world := _read(mounted[WORLD], 0, 8)
	var statics := _read(mounted[STATICS], 0, 8)
	var triggers := _read(mounted[TRIGGERS], 0, 8)
	if key.size() != 24 or not _header(key, "WLK", 4) or key.decode_u32(4) != expected \
			or mounted[KEY][2] != 256 + expected * 512 \
			or not _header(world, "WLD", 4) or world.decode_u32(4) != expected \
			or not _header(statics, "OBJ", 1) or 256 + statics.decode_u32(4) * 12 > int(mounted[STATICS][2]) \
			or not _header(triggers, "TRG", 1) or mounted[TRIGGERS][2] != 268 + 16 * triggers.decode_u32(4):
		error = "Armalion world tables do not match the mounted sectors or record sizes"
		return
	var types := _read(mounted[ITEMS], 0, 8)
	var symbols := _read_item_symbols(symbol_source, symbol_offset, 260 if expected == 1201 else 401)
	if not _header(types, "ITM", 1 if expected == 1201 else 2) or symbols.is_empty() \
			or 256 + types.decode_u32(4) * 12 > int(mounted[ITEMS][2]):
		error = "Armalion item symbol and type archives do not match"
		return
	var sectors := _read_sectors(_read(mounted[KEY], 256, expected * 512), int(mounted[WORLD][2]), expected)
	if sectors.is_empty():
		error = "Armalion sector origins or patch extents do not match"
		return
	var model_pak := _open_indexed_member(mounted[MODELS], "MDL", 3, 850 if expected == 1201 else 633)
	var texture_pak := _open_indexed_member(mounted[TEXTURES], "TEX",
		2 if expected == 1201 else 3, 17146 if expected == 1201 else 17866)
	if model_pak == null or texture_pak == null:
		error = "Armalion model or texture archive does not match"
		return
	var floor_pak := _open_indexed_member(mounted[FLOOR], "OBJ", 1, 2591136 if expected == 1201 else 2793024)
	if floor_pak == null:
		error = "Armalion floor chain archive does not match"
		return
	var mixed_pak := _open_indexed_member(mounted[SCENERY], "MIX", 0, 8192)
	if mixed_pak == null:
		error = "Armalion scenery archive does not match"
		return
	var tile_member: Array = mounted[TILESET]
	var backing: FileAccess = tile_member[0]
	var tiles := Tiles.new(backing.get_path(), int(tile_member[1]), int(tile_member[2]))
	if tiles.count() != (13402 if expected == 1201 else 13882):
		error = "Armalion ISO tile archive does not match"
		return
	var owned_models := Models.new(model_pak, MESH_ROOT)
	var meshes := _read_mesh_index(owned_models)
	if meshes.is_empty():
		error = "Armalion model archive has no named Granny meshes"
		return
	var life_tables := Vector3i(0x2effd4, 0x2f0184, 0x2719d0) if expected == 1251 else (
		Vector3i(0x262480, 0x262738, 0x1fb5f8) if SEP_EXECUTABLES[digest] == "us"
		else Vector3i(0x24e338, 0x24e5f0, 0x1ecc08))
	if not _open_life_tables(symbol_source, life_tables, expected == 1251):
		error = "Armalion native starting life tables do not match"
		return
	if expected == 1201:
		var us: bool = SEP_EXECUTABLES[digest] == "us"
		var at := 0x23edf8 if us else 0x22ad40
		_september_progression_tables = _read(symbol_source, at, 0xe0)
		if _september_progression_tables.size() != 0xe0:
			error = "September experience and growth tables do not match"
			return
		_september_weapons = _read(symbol_source, 0x1fdad0 if us else 0x1edc70, 70 * 48)
		_september_armor = _read(symbol_source, 0x1fd1f8 if us else 0x1ed6c0, 27 * 20)
		_september_weapon_random = _read(symbol_source, 0x226a98 if us else 0x212a28, 256)
		if _september_weapons.size() != 70 * 48 or _september_armor.size() != 27 * 20 \
				or _september_weapon_random.size() != 256:
			error = "September weapon, armor or random-byte table does not match"
			return
	var scripts := _read(mounted[SCRIPT], 0, mounted[SCRIPT][2])
	if not _open_scripts(scripts, 59 if expected == 1201 else 18):
		error = "Armalion root script archive has invalid ACS v2 records"
		return
	_members = mounted
	_start_screen = Vector2i(key.decode_s32(16), key.decode_s32(20))
	_item_symbols = symbols
	_item_count = types.decode_u32(4)
	_sectors = sectors
	_mesh_packets = meshes
	models = owned_models
	textures = texture_pak
	_tiles = tiles
	_floor = floor_pak
	_mixed = Mixed.new(mixed_pak)
	sector_count = expected
	_static_count = statics.decode_u32(4)
	build = "2001-09-20" if expected == 1201 else "2001-12-11"
	variant = str(SEP_EXECUTABLES.get(digest, ""))
	content_identity = digest


func _open_life_tables(member: Array, offsets: Vector3i, december: bool) -> bool:
	var ids := _read(member, offsets.x, 12 * 4)
	var hero_values := _read(member, offsets.y, 12 * 6)
	var count := 51 if december else 18
	var stride := 40 if december else 36
	var creatures := _read(member, offsets.z, count * stride)
	if ids.size() != 48 or hero_values.size() != 72 or creatures.size() != count * stride:
		return false
	if december:
		_december_character_tables = _read(member, 0x2f0004, 0x2c8)
		if _december_character_tables.size() != 0x2c8: return false
	else:
		_september_character_tables = _read(member, offsets.x, 0x3a0)
		if _september_character_tables.size() != 0x3a0: return false
	for i in 12:
		var type := ids.decode_u32(i * 4)
		if type == 0 or _hero_life.has(type):
			return false
		_hero_life[type] = hero_values.decode_u16(i * 6)
		_character_types.append(type)
	for i in count:
		var at := i * stride
		var type := creatures.decode_u32(at)
		if type == 0 or _creature_life.has(type):
			return false
		_creature_life[type] = Vector2i(creatures.decode_u16(at + 4), creatures.decode_u16(at + 6))
		if not december:
			_september_npc_parry[type] = Vector2i(creatures.decode_u16(at + 24), creatures.decode_u16(at + 26))
			_september_npc_power[type] = Vector4i(creatures.decode_u16(at + 12), creatures.decode_u16(at + 14),
				creatures.decode_u16(at + 16), creatures.decode_u16(at + 18))
	return true


## 501862 chooses the type; 43A760/43C110 compose its level-four start packet.
func december_character_settings(type: int) -> PackedByteArray:
	var row := _character_types.find(type)
	var bytes := PackedByteArray()
	if row < 0 or build != "2001-12-11": return bytes
	bytes.resize(128)
	bytes.encode_u32(0, type)
	bytes.encode_u32(4, _december_character_tables.decode_u32(0x2c4))
	const RESOURCE_OFFSETS := [8, 16, 12]
	for i in 3:
		var at: int = RESOURCE_OFFSETS[i]
		var value := _december_character_tables.decode_u16(0x180 + row * 6 + i * 2)
		bytes.encode_u16(at, value)
		bytes.encode_u16(at + 2, value)
	for i in 12:
		bytes[0x1c + i] = _december_character_tables[row * 8 + i]
		bytes[0x64 + i] = _december_character_tables[0x60 + row * 12 + i]
		bytes[0x70 + i] = _december_character_tables[0xf0 + row * 12 + i]
	bytes[0x7e] = 4
	return bytes


## US 42FE00/430700 and base/DE 42D410/42DC40 construct 76 bytes at level four.
func september_character_settings(type: int) -> PackedByteArray:
	var row := _character_types.find(type)
	var bytes := PackedByteArray()
	if row < 0 or build != "2001-09-20": return bytes
	bytes.resize(76)
	bytes.encode_u32(0, type)
	bytes.encode_u32(4, _september_character_tables.decode_u32(0x39c))
	const RESOURCE_OFFSETS := [8, 24, 16]
	for i in 3:
		var at: int = RESOURCE_OFFSETS[i]
		var value := _september_character_tables.decode_u16(0x2b8 + row * 6 + i * 2) * 100
		bytes.encode_u32(at, value)
		bytes.encode_u32(at + 4, value)
	bytes[0x28] = 4
	for i in 7:
		bytes[0x29 + i] = _september_character_tables[0xf0 + row * 14 + i * 2]
	for i in 12:
		bytes[0x30 + i] = _september_character_tables[0x198 + row * 12 + i]
		bytes[0x3c + i] = _september_character_tables[0x228 + row * 12 + i]
	return bytes


## 430780/430870 update the selected 76-byte block and refill only on promotion.
func september_add_experience(settings: PackedByteArray, amount: int) -> PackedByteArray:
	if build != "2001-09-20" or settings.size() != 76 or amount < -2147483648 or amount > 2147483647:
		return PackedByteArray()
	var class_row := _character_types.find(settings.decode_u32(0))
	var current_level := int(settings[0x28])
	if class_row < 0 or current_level < 1 or current_level > 20:
		return PackedByteArray()
	var updated := settings.duplicate()
	var experience := (updated.decode_u32(4) + amount) & 0xffffffff
	var thresholds := 0x90
	if amount <= 0:
		experience = maxi(experience, _september_progression_tables.decode_u32(thresholds + (current_level - 1) * 4))
	updated.encode_u32(4, experience)
	if amount <= 0: return updated
	var new_level := current_level
	for level in range(20, current_level, -1):
		if experience >= _september_progression_tables.decode_u32(thresholds + (level - 1) * 4):
			new_level = level
			break
	if new_level == current_level: return updated
	var gained := new_level - current_level
	updated[0x28] = new_level
	for i in 3:
		var at: int = [8, 24, 16][i]
		var full := settings.decode_u32(at + 4) + gained * _september_progression_tables.decode_u16(i * 24 + class_row * 2)
		updated.encode_u32(at, full)
		updated.encode_u32(at + 4, full)
	updated[0x48] = (int(settings[0x48]) + gained) & 0xff
	updated[0x49] = (int(settings[0x49]) + gained) & 0xff
	return updated


func initial_actor_life(type: int, requested_level: Variant = null) -> Dictionary:
	if type <= 0 or type >= _item_count:
		return {}
	var hero := _hero_life.has(type)
	var level := (4 if hero else 1) if requested_level == null else clampi(int(requested_level) & 0xffff, 1, 20)
	# September stores hundredths; December stores the unscaled u16 result.
	var curve: Vector2i = _creature_life.get(type, Vector2i(10, 0))
	var hp: int = _hero_life[type] if hero else curve.x + curve.y * level
	if build == "2001-09-20":
		hp *= 100
	return {"level": level, "hp": hp, "hp_max": hp}


func actor_facing_rule(type: int, definition: PackedByteArray) -> Dictionary:
	var december := build == "2001-12-11"
	if definition.size() != (256 if december else 384):
		return {}
	# 44C5A0 / 460FA0 choose the random draw before any authored facing override.
	if type in ([524, 544, 516, 560, 52, 55] if december else [44, 54, 46, 47]):
		return {"random_max_degrees": 360.0}
	var angle := 45.0 if type == (641 if december else 61) else definition.decode_float(220 if december else 333)
	return {"degrees": angle} if is_finite(angle) else {}


static func _open_indexed_member(member: Array, magic: String, version: int, count: int) -> Pak:
	var header := _read(member, 0, 8)
	if not _header(header, magic, version) or header.decode_u32(4) != count:
		return null
	var file: FileAccess = member[0]
	var pak := Pak.new(file.get_path(), int(member[1]), int(member[2]))
	return pak if pak.is_open() else null


static func _read(member: Array, offset: int, size: int) -> PackedByteArray:
	if offset < 0 or size <= 0 or offset > int(member[2]) - size:
		return PackedByteArray()
	var file: FileAccess = member[0]
	file.seek(int(member[1]) + offset)
	return file.get_buffer(size)


static func _header(bytes: PackedByteArray, magic: String, version: int) -> bool:
	return bytes.size() >= 8 and bytes[3] == version and bytes.slice(0, 3).get_string_from_ascii() == magic


func _open_scripts(bytes: PackedByteArray, count: int) -> bool:
	if not _header(bytes, "ACS", 2) or bytes.decode_u32(4) != count or bytes.size() < 256 + count * 12:
		return false
	var offsets := PackedInt32Array()
	offsets.resize(count)
	var names := {}
	for i in count:
		var index := 256 + i * 12
		var at := bytes.decode_u32(index + 4)
		var size := bytes.decode_u32(index + 8)
		if bytes.decode_u32(index) != 67 or at < 256 + count * 12 or size < 36 or at > bytes.size() - size \
				or size != 36 + bytes.decode_u32(at + 32) * 4:
			return false
		var name := bytes.slice(at, at + 32).get_string_from_ascii().to_lower()
		if name.is_empty() or (i == 0 and name != "invalid_function"): return false
		offsets[i] = at
		# Native findScriptFunction returns the first case-insensitive match.
		if not names.has(name): names[name] = i
	_scripts = bytes
	_offsets = offsets
	_names = names
	return true


func script_instructions(id: int) -> Dictionary:
	if id < 0 or id >= _offsets.size():
		return {"ok": false, "error": "script id is outside the mounted archive"}
	var at := _offsets[id]
	return ACS.decode(_scripts, at + 36, _scripts.decode_u32(at + 32), build == "2001-12-11")


func script_id(name: String) -> int:
	# Native missing-name lookup returns the archive's real entry 0.
	return int(_names.get(name.to_lower(), 0))


func script_words(id: int) -> PackedInt32Array:
	var words := PackedInt32Array()
	if id < 0 or id >= _offsets.size(): return words
	var at := _offsets[id]
	words.resize(_scripts.decode_u32(at + 32))
	for i in words.size(): words[i] = _scripts.decode_s32(at + 36 + i * 4)
	return words


func bundled_view() -> Dictionary:
	if not _members.has(BUNDLED_SAVE): return {}
	var member: Array = _members[BUNDLED_SAVE]
	return SaveView.selected(_read(member, 0, member[2]))


## 4B153A restores the authored WLK screen centre; 48F510 inverts it before
## the selected player constructor truncates each stored float to world XY.
func start_geometry() -> Dictionary:
	var raw := Vector2(_start_screen)
	var basis := Vector2(48.0 / Movement.CELL_TO_WORLD, 24.0 / Movement.CELL_TO_WORLD)
	var product := raw * Vector2(basis.y, basis.x)
	var inv := Vector2(1.0 / (2.0 * basis.x * basis.y), 0).x
	var position := Vector2i(Vector2((product.x + raw.y * basis.x) * inv,
		(product.y - raw.x * basis.y) * inv))
	var patch := world_patch(Movement.native_cell(position))
	return {} if patch.is_empty() else {"screen_center": _start_screen, "position": position, "patch": patch}


func _static_record(id: int) -> PackedByteArray:
	if id <= 0 or id >= _static_count: return PackedByteArray()
	var member: Array = _members[STATICS]
	var index := _read(member, 256 + id * 12, 12)
	if index.size() != 12 or index.decode_u32(8) != 64: return PackedByteArray()
	var offset := index.decode_u32(4)
	if offset < 256 + _static_count * 12: return PackedByteArray()
	var record := _read(member, offset, 64)
	return record if record.size() == 64 and record.decode_u32(0) == id else PackedByteArray()


## One WLD v4 base chain. Placement is stored in original screen coordinates.
func static_chain(head: int) -> Array[Dictionary]:
	var chain: Array[Dictionary] = []
	var seen: Dictionary[int, bool] = {}
	var id := head
	while id != 0:
		if seen.has(id): return []
		var row := _static_record(id)
		if row.is_empty(): return []
		seen[id] = true
		var flags := row.decode_u32(8)
		var placed := {"id": id, "type": row.decode_u32(4), "flags": flags,
			"mask": row.decode_u16(43), "position": Vector2i(row.decode_s32(14), row.decode_s32(18))}
		if (flags & 0x20) != 0:
			placed["projection"] = Vector3i(row[46], row[47], row[48])
			if (flags & 0x40) != 0:
				placed["projection_clock"] = Vector2i(row[49], row[50])
		chain.append(placed)
		id = row.decode_u32(31)
	return chain


## Software-only IDs live beyond the 8192-entry MIX table; don't remap them.
func software_sprite(id: int, canvas: bool = false) -> Dictionary:
	if id <= 0 or id >= GFX_COUNT or not _members.has(SOFTWARE_SPRITES):
		return {}
	var member: Array = _members[SOFTWARE_SPRITES]
	var header := _read(member, 0, 12)
	if header.size() != 12 or not _header(header, "GFX", 5) or header.decode_u32(8) != GFX_COUNT:
		return {}
	var row := _read(member, 256 + id * 12, 12)
	if row.size() != 12 or row.decode_u32(0) != 1: return {}
	var offset := row.decode_u32(4)
	var length := row.decode_u32(8)
	if offset < 256 + GFX_COUNT * 12 or length < Gfx.HEADER_BYTES or length > 2 * 1024 * 1024:
		return {}
	return Gfx.decode(_read(member, offset, length), canvas)


## Native 41A610 / 41E640 binds GFX pointers from base + ordinal.
## Every populated GFX/MIX pair agrees on the authored width/height/anchor.
func static_sequence(type: int) -> Dictionary:
	if _mixed == null: return {}
	var row := _item_record(type)
	if row.is_empty(): return {}
	var december := build == "2001-12-11"
	var count := maxi(1, row.decode_u16(176 if december else 69))
	var ticks := int(row[180 if december else 71]) if count > 1 else 0
	var base := row.decode_u32(44 if december else 72)
	var software := base >= _mixed.count()
	var limit := GFX_COUNT if software else _mixed.count()
	if base == 0 or count > limit - base or count > 255 or (count > 1 and ticks == 0):
		return {}
	var frames: Array[Dictionary] = []
	for id in range(base, base + count):
		var frame := software_sprite(id, true) if software else _mixed.sprite(id)
		if frame.is_empty(): return {}
		if software:
			var image: Image = frame["image"]
			frame["size"] = image.get_size()
			frame["tiles"] = [{"tex": textures.count() + id,
				"dst": Rect2i(Vector2i.ZERO, image.get_size()), "src": Rect2(0, 0, 1, 1)}]
		frame["id"] = id
		frames.append(frame)
	var item_flags := row.decode_u32(0 if december else 1)
	var shadow_tile := int(row[182 if december else 358]) if (item_flags & 0x10000) != 0 else -1
	return {"frames": frames, "ticks": ticks, "item_flags": item_flags, "shadow_tile": shadow_tile}


func static_script(id: int) -> Dictionary:
	var record := _static_record(id)
	if record.is_empty() or (record.decode_u32(8) & 0x100) == 0: return {}
	var name := "spTrigger%d" % record.decode_u16(53)
	return {"name": name, "sector": record.decode_u16(12), "id": script_id(name)}


## September 48D3D0 chooses the first script static on the entered surface-65 row.
func september_step_script(patch: Dictionary) -> int:
	if build != "2001-09-20" or patch.get("surface") != 65: return 0
	var record := _first_flagged_static(patch["static"], 0x100)
	return 0 if record.is_empty() else record.decode_u32(0)


func open_trigger_state() -> RefCounted:
	if not _members.has(TRIGGERS): return null
	var member: Array = _members[TRIGGERS]
	var file: FileAccess = member[0]
	return Triggers.new(file.get_path_absolute(), member[1], member[2])


func _september_sound_bank(locale: String) -> FileAccess:
	if build != "2001-09-20" or locale not in ["us", "de"]: return null
	const BANKS := {
		"us": ["SOUND_US.PAK", "58ce6c4bd78825ba7532301607e3270233b9cbb16f0ec08a387140e6d9cbe924"],
		"de": ["sound_de.pak", "f6bee8b1c02ebfa5e8772c436f4ceac9ce5117ac0da13fc489bf2f909cc3d480"],
	}
	var file: FileAccess = _sound_banks.get(locale)
	if file == null:
		var script: FileAccess = _members[SCRIPT][0]
		var path := script.get_path_absolute().get_base_dir().get_base_dir().path_join("PAK").path_join(BANKS[locale][0])
		file = FileAccess.open(path, FileAccess.READ)
		if file == null or FileAccess.get_sha256(path) != BANKS[locale][1]: return null
		var header := _read([file, 0, file.get_length()], 0, 8)
		if not _header(header, "SFX", 1) or header.decode_u32(4) != 4096: return null
		_sound_banks[locale] = file
	return file


## 4D9490 compares the whole original key, case-insensitively, in slot order.
## Zero is a valid miss; -1 means the original bank was not available.
func september_sound_id(locale: String, name: String) -> int:
	if not _sound_names.has(locale):
		var file := _september_sound_bank(locale)
		if file == null: return -1
		var member := [file, 0, file.get_length()]
		var table := _read(member, 256, 4096 * 12)
		if table.size() != 4096 * 12: return -1
		var names: Dictionary[String, int] = {}
		for index in range(1, 4096):
			var row := index * 12
			if table.decode_u32(row) != 32: continue
			var at := table.decode_u32(row + 4)
			if at < 256 + table.size() or table.decode_u32(row + 8) <= 128: continue
			var key := _read(member, at, 36).get_string_from_ascii().to_lower()
			if not key.is_empty() and not names.has(key): names[key] = index
		_sound_names[locale] = names
	return _sound_names[locale].get(name.to_lower(), 0)


func sound_stream(locale: String, id: int) -> AudioStreamMP3:
	var file := _september_sound_bank(locale)
	if file == null or id <= 0 or id >= 4096: return null
	var member := [file, 0, file.get_length()]
	var index := _read(member, 256 + id * 12, 12)
	if index.size() != 12 or index.decode_u32(0) != 32: return null
	var offset := index.decode_u32(4)
	var size := index.decode_u32(8)
	if offset < 256 + 12 * 4096 or size <= 128: return null
	var metadata := _read(member, offset, 128)
	if metadata.size() != 128: return null
	var name := metadata.slice(0, 36).get_string_from_ascii()
	if not name.ends_with(".MP3"): return null
	var audio := _read(member, offset + 128, size - 128)
	if audio.size() != size - 128 or audio.size() < 4 or audio[0] != 0xff or (audio[1] & 0xe0) != 0xe0: return null
	var result := AudioStreamMP3.new()
	result.data = audio
	if result.get_length() <= 0.0: return null
	result.resource_name = name
	return result


## 4CE980 reads the original type-0x45 records: text length then optional voice name length.
func september_text_resource(id: int) -> String:
	const TABLE_END := 256 + 8192 * 12
	if build != "2001-09-20" or id <= 0 or id >= 8192: return ""
	if _september_text == null:
		var script: FileAccess = _members[SCRIPT][0]
		var path := script.get_path_absolute().get_base_dir().path_join("RESOURCE.PAK")
		var file := FileAccess.open(path, FileAccess.READ)
		if file == null or FileAccess.get_sha256(path) != "fbbd2cc0fbdca5bed2533b47a0f03d070db417a3de580cea699030df49917558":
			return ""
		var header := _read([file, 0, file.get_length()], 0, 8)
		if not _header(header, "RES", 1) or header.decode_u32(4) != 8192: return ""
		_september_text = file
	var member := [_september_text, 0, _september_text.get_length()]
	var index := _read(member, 256 + id * 12, 12)
	if index.size() != 12 or index.decode_u32(0) != 0x45: return ""
	var offset := index.decode_u32(4)
	var size := index.decode_u32(8)
	if offset < TABLE_END or size <= 12: return ""
	var record := _read(member, offset, size)
	if record.size() != size or record.decode_u32(0) != 1: return ""
	var length := record.decode_u32(4)
	if length < 2 or 12 + length + record.decode_u32(8) != size or record[11 + length] != 0:
		return ""
	return record.slice(12, 11 + length).get_string_from_ascii()


static func _read_item_symbols(member: Array, offset: int, count: int) -> Dictionary:
	var bytes := _read(member, offset, count * 68)
	if bytes.size() != count * 68 or bytes.decode_u32(0) != 0 \
			or bytes.slice(4, 17).get_string_from_ascii() != "TYPE_INVALID":
		return {}
	var symbols := {}
	for row in count:
		var at := row * 68
		# TypeManager's unsigned ID precedes the fixed-size case-insensitive label.
		var name := bytes.slice(at + 4, at + 68).get_string_from_ascii().to_lower()
		if name.is_empty(): return {}
		if not symbols.has(name): symbols[name] = bytes.decode_u32(at)
	return symbols


func _item_record(id: int) -> PackedByteArray:
	if id <= 0 or id >= _item_count: return PackedByteArray()
	var member: Array = _members[ITEMS]
	var index := _read(member, 256 + id * 12, 12)
	if index.size() != 12: return PackedByteArray()
	var december := build == "2001-12-11"
	var size := 256 if december else 384
	var offset := index.decode_u32(4)
	if index.decode_u32(8) != size or offset < 256 + _item_count * 12: return PackedByteArray()
	var bytes := _read(member, offset, size)
	return bytes if bytes.size() == size else PackedByteArray()


func item_definition(name: String) -> Dictionary:
	return item_definition_by_id(_item_symbols.get(name.to_lower(), 0))


func item_definition_by_id(id: int) -> Dictionary:
	var bytes := _item_record(id)
	if bytes.is_empty(): return {}
	var december := build == "2001-12-11"
	var category := bytes[178 if december else 0]
	if category == 0: return {}
	var name_offset := 188 if december else 37
	var end := bytes.find(0, name_offset)
	var model_name := bytes.slice(name_offset, end).get_string_from_ascii() if end > name_offset else ""
	return {"type": id, "category": category, "flags": bytes.decode_u32(0 if december else 1),
		"raw": bytes, "model": _mesh_packets.get(model_name.to_lower(), {})}


## Original view1 projects a 256px texture atlas, not a MIX/GFX sprite sequence.
func projected_scenery_material(type: int) -> Vector2i:
	var row := _item_record(type)
	if row.is_empty(): return Vector2i(-1, 0)
	var december := build == "2001-12-11"
	var texture := row.decode_u32(4 if december else 329)
	return Vector2i(texture if texture > 0 and texture < textures.count() else -1,
		row.decode_u32(0 if december else 1))


## 428170 -> 44B340 joins the worn ITM ID to the original weapon family.
## Returns (family, random scale, random range factor, fixed damage factor).
func september_weapon_parameters(type: int) -> Vector4i:
	const INVALID := Vector4i(-1, 0, 0, 0)
	var at := _september_weapon_row(type)
	if at < 0: return INVALID
	return Vector4i(_september_weapons.decode_u32(at), _september_weapons.decode_u16(at + 4),
		_september_weapons.decode_u16(at + 6), _september_weapons.decode_u16(at + 8))


func _september_weapon_row(type: int) -> int:
	if build != "2001-09-20": return -1
	if type == 0: return 0 # 428170 uses row zero when no qualifying weapon is worn.
	var row := _item_record(type)
	if row.is_empty() or row[0] != 5: return -1
	var family := row.decode_u32(354)
	return family * 48 if family < 70 else -1


## 44AFC0 consumes a CRT draw only for the unshielded one-handed group.
## Zero means that a draw is needed; -1 refuses non-melee equipment.
func september_melee_motion(type: int, shield: bool, draw: int) -> int:
	if type in [146, 147, 148, 149, 194, 195, 196]: return -1
	var at := _september_weapon_row(type)
	if at < 0: return -1
	match _september_weapons.decode_u32(at):
		1: return 137
		3: return 138
		4, 5, 6, 7, 8:
			if (_september_weapons.decode_u32(at + 40) & 1) != 0: return 136 if shield else 135
			if shield: return 131
			if draw < 0: return 0
			return 131 if draw <= 30 else 130
		9: return -1 # projectile action uses 140/141, not contact damage
		_: return 129 if shield else 128


## 44AFC0 selects a crossbow clip from the weapon row, not the wear slot.
func september_ranged_motion(type: int) -> int:
	var at := _september_weapon_row(type)
	if at < 0 or type == 556 or _september_weapons.decode_u32(at) != 9: return -1
	return 141 if (_september_weapons.decode_u32(at + 40) & 16) != 0 else 140


## 44B110's normal defensive branch selects a pose without an attack roll.
func september_defense_motion(type: int, shield: bool) -> int:
	var at := _september_weapon_row(type)
	if at < 0: return -1
	var family := _september_weapons.decode_u32(at)
	if family == 1: return 196
	if family != 4 and family != 8: return 193
	if (_september_weapons.decode_u32(at + 40) & 1) != 0: return 195
	return 198 if shield else 194


## 422DD0 reads the original NPC row; 422D70 reads the live hero packet.
func september_parry(type: int, level: int, settings: PackedByteArray) -> int:
	if build != "2001-09-20": return -1
	var row: Vector2i = _september_npc_parry.get(type, Vector2i.ZERO)
	@warning_ignore("integer_division")
	if row.x > 0: return row.y + level / row.x
	@warning_ignore("integer_division")
	return (int(settings[43]) + int(settings[46]) + int(settings[47])) / 5 if settings.size() == 76 else -1


## 42FD40: NPCs add their original innate power to the worn weapon roll.
func september_innate_power(type: int, level: int) -> int:
	var row: Vector4i = _september_npc_power.get(type, Vector4i.ZERO)
	if row.w == 0: return -1
	@warning_ignore("integer_division")
	return 100 * (level / row.w + row.z + row.x * row.y)


## 448720 sums the two original physical armor point fields.
func september_armor_points(type: int) -> int:
	if build != "2001-09-20": return -1
	var row := _item_record(type)
	if row.is_empty() or row[0] not in [6, 13]: return -1
	var id := row.decode_u32(354)
	return 100 * (_september_armor.decode_u16(id * 20 + 4) + _september_armor.decode_u16(id * 20 + 6)) if id < 27 else -1


## 41A020 uses this byte ring for weapon power, not the CRT hit roll in 41D0E0.
func september_weapon_random_byte(index: int) -> int:
	if index < 0 or index >= _september_weapon_random.size(): return -1
	return _september_weapon_random[index]


## 427CB0 / 42E4A0 bind a category-5 weapon to the selected hand.
func weapon_attachment(item: Dictionary, slot: int) -> Dictionary:
	if (build != "2001-09-20" and build != "2001-12-11") or item.get("category") != 5 \
			or item["model"].is_empty() or slot not in [9, 10]:
		return {}
	return {"type": item["type"], "model": item["model"],
		"socket": "Bip01 R Hand" if slot == 10 else "Bip01 L Hand", "grip": "Bone_weapon_01"}



## 4329A0 examines the native class record's stance flags. These are the
## three right-hand starter weapon rows qualified by 4792E9/4802C0.
func december_starter_hand_group(item: Dictionary) -> int:
	if build != "2001-12-11" or item.get("category") != 5: return -1
	var raw: PackedByteArray = item["raw"]
	match raw.decode_u32(28):
		4, 18: return 1
		13: return 2
	return -1


func starter_armor(item: Dictionary, wearer: int, slot: int) -> Dictionary:
	if build.is_empty() or wearer != 1 or slot != 1 \
			or item.get("type") != (262 if build == "2001-09-20" else 3082) \
			or item.get("category") != 6 or item["model"].is_empty():
		return {}
	return {"type": item["type"], "model": item["model"]}

## cWorldView scans enabled weather records for kind4, the dungeon pass.
func dungeon_weather(coordinates: Vector2i) -> bool:
	if _dungeon_weather.has(coordinates): return _dungeon_weather[coordinates]
	var offset: int = _weather_offsets.get(coordinates, 0)
	if offset < 256: return false
	var row := _read(_members[WORLD], offset, 117)
	if row.size() != 117: return false
	_dungeon_weather[coordinates] = false
	for slot in 4:
		if (row[4] & (1 << slot)) != 0 and row.decode_u16(5 + slot * 28) == 4:
			_dungeon_weather[coordinates] = true
			return true
	return false


func _read_sectors(keys: PackedByteArray, world_size: int, count: int) -> Dictionary[Vector2i, Vector2i]:
	var result: Dictionary[Vector2i, Vector2i] = {}
	if keys.size() != count * 512: return result
	var ids := PackedByteArray()
	ids.resize(count + 1)
	if count == 1251:
		_december_sector_coords.resize(count + 1)
		_december_sector_neighbors.resize(count + 1)
		_december_sector_coords[0] = MISSING_SECTOR
	var offsets := PackedInt32Array()
	offsets.resize(count)
	var descriptor_stride := 36 if count == 1251 else 24
	for i in count:
		var at := i * 512
		var id := keys.decode_u32(at + 36)
		var x := int(float(keys.decode_s32(at + 60) + 25) / Movement.CELL_TO_WORLD)
		var y := int(float(keys.decode_s32(at + 64) + 25) / Movement.CELL_TO_WORLD)
		if id <= 0 or id > count or ids[id] != 0 or x % 64 != 0 or y % 64 != 0 \
				or not Rect2i(0, 0, 6400, 6400).has_point(Vector2i(x, y)):
			return {}
		var point := Vector2i(x >> 6, y >> 6)
		# loadSectors sets sector+108 directly to WLD + key+92.
		var offset := keys.decode_u32(at + 92)
		if result.has(point) or offset < 256 or offset > world_size - 4096 * 32:
			return {}
		ids[id] = 1
		offsets[i] = offset
		result[point] = Vector2i(id, offset)
		# Both loadSectors routines set sector+376 to WLD + key+140.
		_weather_offsets[point] = keys.decode_u32(at + 140)
		if count == 1251:
			# 4B15DC/4B1944 read WLK+44 as eight u16 sector IDs in native order.
			_december_sector_coords[id] = point
			var neighbors := PackedInt32Array()
			for direction in 8:
				var linked := keys.decode_u16(at + 44 + direction * 2)
				if linked > count: return {}
				neighbors.append(linked)
			_december_sector_neighbors[id] = neighbors
		# Both WLK variants reference overlays; September 4780CD uses 24-byte descriptors.
		var table := keys.decode_u32(at + 104)
		var size := keys.decode_u16(at + 108)
		if size != 0:
			if table < offset + 4096 * 32 or table > world_size - size * descriptor_stride: return {}
			_raised_tables[id] = Vector3i(offset, table, size)
	offsets.sort()
	for i in range(1, count):
		if offsets[i] - offsets[i - 1] < 4096 * 32: return {}
	if not _raised_tables.is_empty(): _world_offsets = offsets
	return result


func world_patch(cell: Vector2i, layer: int = 0) -> Dictionary:
	if not Rect2i(0, 0, 6400, 6400).has_point(cell): return {}
	var sector: Vector2i = _sectors.get(Vector2i(cell.x >> 6, cell.y >> 6), Vector2i.ZERO)
	if sector.x == 0: return {}
	# 004679A0: X is the low six bits, Y the following six.
	var offset := sector.y + ((cell.x & 63) + ((cell.y & 63) << 6)) * 32
	var patch := _decode_patch(_read(_members[WORLD], offset, 32), sector.x)
	if layer == 0: return patch
	if patch.is_empty() or layer < 1: return {}
	var support := support_binding(cell, patch, layer)
	return {} if support.is_empty() else _raised_patch(cell, support["ref"])


## 48C9B0 / 4ADF60 use the child static's sector and table slot.
func _raised_patch(cell: Vector2i, reference: int) -> Dictionary:
	var child := _static_record(reference)
	if child.is_empty(): return {}
	var sector := child.decode_u16(12)
	var slot := int(child[45])
	var table: Vector3i = _raised_tables.get(sector, Vector3i.ZERO)
	if slot >= table.z: return {}
	var member: Array = _members[WORLD]
	var next := _world_offsets.bsearch(table.x) + 1
	var limit: int = _world_offsets[next] if next < _world_offsets.size() else member[2]
	var stride := 36 if build == "2001-12-11" else 24
	var table_end := table.y + table.z * stride
	if table_end > limit: return {}
	var row := _read(member, table.y + slot * stride, stride)
	if row.size() != stride: return {}
	var rect := Rect2i(row.decode_s32(0), row.decode_s32(4), row.decode_s16(8), row.decode_s16(10))
	if rect.size.x <= 0 or rect.size.y <= 0 or not rect.has_point(cell): return {}
	var offset := row.decode_u32(16)
	var length := row.decode_u32(20)
	if offset < table_end or length != rect.size.x * rect.size.y * 32 or offset > limit - length:
		return {}
	var local := cell - rect.position
	var patch := _decode_patch(_read(member, offset + (local.y * rect.size.x + local.x) * 32, 32), sector)
	if not patch.is_empty():
		patch["support_ref"] = reference
		# September 41DA5F and December 422A83 add 28 per child storey unit.
		patch["support_height"] = 28 * int(child[0x33])
	return patch


func _decode_patch(row: PackedByteArray, sector: int) -> Dictionary:
	if row.size() != 32 or row.decode_u32(4) == 0xcdcdcdcd or row.decode_u32(8) >= _static_count:
		return {}
	# V4 stores heights at +28, not at Gold's +16; both corner fields are W,N,E,S.
	var patch := {"sector": sector, "flags": row.decode_u32(0), "tile": row.decode_u32(4),
		"static": row.decode_u32(8), "ambient": row.decode_u32(12), "floor": row.decode_u32(16),
		"heights": Vector4i(row.decode_s8(28), row.decode_s8(29), row.decode_s8(30), row.decode_s8(31)),
		"light": Vector4i(row[20], row[21], row[22], row[23]), "surface": row[26]}
	if (int(patch["flags"]) & 1) != 0:
		patch["parent_delta"] = Vector2i(row.decode_s8(24), row.decode_s8(27))
	elif int(row[26]) in [66, 67, 68, 69]:
		# 44E2xx / 462A65 use a signed landing offset, not a parent link.
		patch["stair_delta"] = Vector2i(row.decode_s8(24), row.decode_s8(27))
	return patch


## 4AE810 walks the surface-64 static chain to the first flag-0x80 link.
func december_portal_link(patch: Dictionary, triggers: Triggers) -> Vector3i:
	const NONE := Vector3i(-1, -1, -1)
	if build != "2001-12-11" or patch.get("surface", 0) != 64: return NONE
	var record := _first_flagged_static(patch["static"], 0x80)
	if record.is_empty(): return NONE
	var gate := record.decode_u32(39)
	# Native exit dispatch admits zero or the original trigger's bit zero.
	if gate != 0 and (not triggers.has_trigger(gate) or (triggers.state(gate) & 1) == 0):
		return NONE
	return Vector3i(record.decode_s16(35), record.decode_s16(37), record[45])


func _first_flagged_static(reference: int, mask: int) -> PackedByteArray:
	var seen: Dictionary[int, bool] = {}
	while reference != 0 and not seen.has(reference):
		seen[reference] = true
		var record := _static_record(reference)
		if record.is_empty(): break
		if (record.decode_u32(8) & mask) != 0: return record
		reference = record.decode_u32(31)
	return PackedByteArray()


## September 411370 and December 4B0220 use the same exterior base predicate.
func armalion_base_floor_open(patch: Dictionary, triggers: Triggers = null) -> bool:
	if build.is_empty() or patch.is_empty() or (int(patch["flags"]) & 1) != 0:
		return false
	return _armalion_floor_passes(patch, triggers)


func _armalion_floor_passes(patch: Dictionary, triggers: Triggers) -> bool:
	var flags: int = patch["flags"]
	if (flags & 4) == 0:
		return (flags & 0x80000000) == 0 and int(patch["surface"]) not in [1, 4]
	if triggers == null: return false
	for placed: Dictionary in static_chain(patch["static"]):
		if (int(placed["flags"]) & 0x200) == 0: continue
		var trigger := _static_record(placed["id"]).decode_u32(39)
		var mask: int = placed["mask"] if placed["mask"] != 0 else 1
		return trigger < triggers.count() and (triggers.state(trigger) & mask) != 0
	return false


## Both native floor predicates read surface and flag4 on the doorway/apron.
func armalion_door_floor_open(patch: Dictionary, triggers: Triggers) -> bool:
	if build.is_empty() or patch.is_empty() or int(patch["surface"]) not in [28, 29]:
		return false
	return _armalion_floor_passes(patch, triggers)


## Signed parent offsets: September 40B510 and December 4AE0E0.
## Both select the flag-0x10 parent, then follow child +0x17 and next +0x1f.
func support_binding(cell: Vector2i, patch: Dictionary, layer: int) -> Dictionary:
	if layer == 0:
		return {"ref": 0, "layer": 0}
	if build.is_empty() or layer < 0 or layer > 15 or not patch.has("parent_delta"):
		return {}
	var parent_cell := cell + (patch["parent_delta"] as Vector2i)
	var parent_patch := world_patch(parent_cell)
	if not parent_patch.has("parent_delta"): return {}
	var id: int = parent_patch["static"]
	var seen: Dictionary[int, bool] = {}
	while id != 0 and not seen.has(id):
		seen[id] = true
		var record := _static_record(id)
		if record.is_empty(): return {}
		if (record.decode_u32(8) & 0x10) != 0:
			var child := record.decode_u32(23)
			for _ordinal in range(1, layer):
				var link := _static_record(child)
				if link.is_empty(): return {}
				child = link.decode_u32(31)
			if _static_record(child).is_empty(): return {}
			return {"ref": child, "layer": layer, "parent": id, "parent_cell": parent_cell}
		id = record.decode_u32(31)
	return {}


## 47F188 / 499214 read the parent static's original storey selector.
func building_visibility(cell: Vector2i) -> Vector2i:
	var support := support_binding(cell, world_patch(cell), 1)
	if support.is_empty(): return Vector2i(-1, 0)
	var parent := _static_record(support["parent"])
	return Vector2i(parent.decode_u32(39), parent.decode_u32(8)) if not parent.is_empty() else Vector2i(-1, 0)


func terrain_tile(cell: Vector2i) -> Dictionary:
	var patch := world_patch(cell)
	if patch.is_empty(): return {}
	var tile: int = patch["tile"]
	var material := terrain_material(tile)
	if material.x < 0: return {}
	var overlays := PackedInt32Array()
	var link: int = patch["floor"]
	while link != 0:
		if link >= _floor.count() or overlays.size() == MAX_OVERLAYS * 2:
			return {}
		var record := _floor.blob(link)
		if record.size() != 16 or record.decode_u32(0) != link:
			return {}
		var low := record.decode_u16(4)
		var high := record.decode_u16(6)
		var next := record.decode_u32(12)
		if low >= _tiles.count() or high >= _tiles.count() or (next != 0 and next != link + 1):
			return {}
		# Two-stage v4 draws take color from the high tile, coverage from low.
		overlays.append(low if high == 0 else high)
		overlays.append(0 if high == 0 else low)
		link = next
	# 47E6F2 / 4989C5: flag 2 leaves the base draw vertices flat and white.
	var flat := (int(patch["flags"]) & 2) != 0
	return {"tile": tile, "texture": material.x, "slot": material.y, "name": _tiles.source_name(tile),
		"heights": Vector4i.ZERO if flat else patch["heights"],
		"light": Vector4i(255, 255, 255, 255) if flat else patch["light"], "overlays": overlays,
		"static": patch["static"], "flags": patch["flags"]}


func terrain_material(tile: int) -> Vector2i:
	if _tiles == null or tile < 0 or tile >= _tiles.count(): return Vector2i(-1, -1)
	var texture := _tiles.texture_id(tile)
	var slot := _tiles.orientation(tile)
	if texture < 0 or texture >= textures.count() or slot < 0 or slot >= 18:
		return Vector2i(-1, -1)
	return Vector2i(texture, slot)


func has_sector(coordinates: Vector2i) -> bool:
	return _sectors.has(coordinates)


## 493000/493360 drives the center after its eight authored WLK neighbors.
func december_sector_neighborhood(center: Vector2i) -> Array[Vector2i]:
	if build != "2001-12-11" or not _sectors.has(center): return []
	var neighbors := _december_sector_neighbors[_sectors[center].x]
	var result: Array[Vector2i] = []
	for id: int in neighbors:
		result.append(_december_sector_coords[id])
	result.append(center)
	return result


static func _read_mesh_index(owned: Models) -> Dictionary[String, Dictionary]:
	var result: Dictionary[String, Dictionary] = {}
	for i in owned.count():
		if owned.kind_of(i) != Models.KIND_MESH: continue
		var name := owned.entry_name(i)
		var key := name.to_lower()
		if not name.ends_with(".GRN") or result.has(key) or not owned.magic_ok(i): continue
		result[key] = {"name": name, "entry": i, "length": owned.true_length(i),
			"grn_root": owned.magic_offset(i)}
	return result
