extends "res://checks/check.gd"
## pak_index_bulk_check.gd -- the bulk PAK index decode equals a scalar decode.
##
##   godot --headless --path . --script res://checks/pak_index_bulk_check.gd
##
## _validate_index decodes each 4096-record block with to_int32_array(); this
## rebuilds offsets/sizes/kinds with the original per-field decode_u32 loop for
## every eager archive in the install, and proves an offset past EOF still
## refuses with the same message.

const Common := preload("res://formats/common.gd")

func _init() -> void:
	super()
	var install := Sacred.find_install()
	assert(not install.is_empty(), "retail install is required")
	var paks := _find_paks(install)
	expect(not paks.is_empty(), "no .pak archives found in the install")
	var compared := 0
	for path in paks:
		if Sacred.Pak.validate_archive(path) != "":
			continue
		var pak: Sacred.Pak = Sacred.Pak.new(path)
		if not pak.is_open() or pak.is_lazy():
			continue
		compared += 1
		var ref := _scalar(path)
		expect(ref[0] == pak.offsets, "%s: offsets differ from scalar decode" % path)
		expect(ref[1] == pak.sizes, "%s: sizes differ from scalar decode" % path)
		expect(ref[2] == pak.kinds, "%s: kinds differ from scalar decode" % path)
	expect(compared > 0, "no eager archive was compared")
	_corrupt()
	finish(0)


func _find_paks(root: String) -> Array[String]:
	var out: Array[String] = []
	for f in DirAccess.get_files_at(root):
		if f.get_extension().to_lower() == "pak":
			out.append(root.path_join(f))
	for d in DirAccess.get_directories_at(root):
		out.append_array(_find_paks(root.path_join(d)))
	return out


## The pre-bulk reference: one decode_u32 per field.
func _scalar(path: String) -> Array:
	var f := FileAccess.open(path, FileAccess.READ)
	f.seek(4)
	var count := f.get_32()
	f.seek(Common.PAK_HDR)
	var index := f.get_buffer(count * Common.PAK_IDX)
	f.close()
	var offsets := PackedInt64Array()
	var sizes := PackedInt64Array()
	var kinds := PackedInt32Array()
	offsets.resize(count)
	sizes.resize(count)
	kinds.resize(count)
	for i in count:
		kinds[i] = index.decode_u32(i * Common.PAK_IDX)
		offsets[i] = index.decode_u32(i * Common.PAK_IDX + 4)
		sizes[i] = index.decode_u32(i * Common.PAK_IDX + 8)
	return [offsets, sizes, kinds]


func _corrupt() -> void:
	var path := "user://pak_index_bulk_corrupt.pak"
	var bytes := PackedByteArray()
	bytes.resize(Common.PAK_HDR + 2 * Common.PAK_IDX + 16)
	bytes.encode_u32(0, 0x00584554) # "TEX\0"
	bytes.encode_u32(4, 2)
	var end := Common.PAK_HDR + 2 * Common.PAK_IDX
	bytes.encode_u32(Common.PAK_HDR + 4, end)
	bytes.encode_u32(Common.PAK_HDR + 8, 16)
	bytes.encode_u32(Common.PAK_HDR + 12 + 4, 0xFFFFFFF0) # >= 2^31, past EOF
	bytes.encode_u32(Common.PAK_HDR + 12 + 8, 4)
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(bytes)
	f.close()
	var problem := Sacred.Pak.validate_archive(path)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	expect(problem.ends_with("PAK record 1 offset exceeds file bounds"),
			"corrupt index did not refuse as before: %s" % problem)
