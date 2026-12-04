extends RefCounted
## SPF payload selected by 0813655C: 184-byte row, 8 slots of 8 little-endian IDs.
const Pak := preload("res://formats/pak.gd")
const ROW_BYTES := 184
const VARIANTS := 8
var _pak: Pak

func _init(install: String) -> void:
	_pak = Pak.new(install.path_join("pak/sndprofiles.pak"))
	if _pak._magic != "SPF":
		_pak = null

func profile_name(profile: int) -> String:
	var row := _row(profile)
	return "" if row.is_empty() else row.slice(0, 32).get_string_from_ascii()

func sound_ids(profile: int, slot: int) -> PackedInt32Array:
	var ids := PackedInt32Array()
	if slot < 0 or slot >= 8:
		return ids
	var row := _row(profile)
	if row.is_empty():
		return ids
	ids.resize(VARIANTS)
	for variant in VARIANTS:
		ids[variant] = row.decode_u16(56 + 2 * (slot * VARIANTS + variant))
	return ids

func _row(profile: int) -> PackedByteArray:
	if _pak == null or profile < 0 or profile >= _pak.count() or _pak.sizes[profile] != ROW_BYTES:
		return PackedByteArray()
	var row := _pak.blob(profile)
	return row if row.size() == ROW_BYTES and row.decode_u32(32) == 1 else PackedByteArray()
