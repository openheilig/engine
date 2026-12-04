extends "res://checks/check.gd"
const Format := preload("res://formats/texture.gd")
const Cache := preload("res://formats/display_texture_cache.gd")

func _init() -> void:
	super()
	var root := "user://test-display-%d" % Time.get_ticks_usec()
	var saved := Format._display_cache
	Format._display_cache = Cache.new(root)
	var source := PackedByteArray()
	source.resize(84)
	source.encode_u16(32, 1)
	source.encode_u16(34, 1)
	source[36] = 6
	source[82] = 255
	source[83] = 255
	var red := Format.decode_texture(null, 1, false, source)
	var key := Cache.digest(source)
	var cache := Cache.new(root)
	var hit := cache.read_pixels(key, 4)
	expect(hit == PackedByteArray([255,0,0,255]) and red.get_data() == hit, "new cache owner reopens correct decoded RGBA bytes")
	var path := root.path_join(cache.slot(key, 4))
	var file := FileAccess.open(path, FileAccess.READ_WRITE)
	if expect(file != null, "persisted display artifact exists"):
		file.seek_end(-1)
		file.store_8(0)
		file.close()
		expect(cache.read_pixels(key, 4).is_empty(), "same-length pixel corruption is a miss")
		var recovered := Format.decode_texture(null, 1, false, source)
		expect(recovered.get_data() == hit and cache.read_pixels(key, 4) == hit, "source pixels repair corrupt artifact")
	# A direct-mapped collision evicts, but must never resolve the old source.
	var other := key.duplicate()
	other[31] ^= 1
	cache.write_pixels(other, PackedByteArray([0,0,255,255]))
	expect(cache.read_pixels(key, 4).is_empty(), "colliding slot refuses mismatched full digest")
	source[82] = 0; source[81] = 255
	var green := Format.decode_texture(null, 1, false, source)
	expect(green.get_data() == PackedByteArray([0,255,0,255]), "same id and same source length cannot alias replaced content")
	# Terrain samples packed A/R/G/B; warming the HUD cache must not change that path.
	var argb := PackedByteArray([0x23, 0xf1]).compress(FileAccess.COMPRESSION_DEFLATE)
	source.resize(80); source[36] = 4; source.append_array(argb)
	var display := Format.decode_texture(null, 1, false, source)
	var terrain := Format.decode_texture(null, 1, true, source)
	expect(display.get_data() == PackedByteArray([17,34,51,255]) and terrain.get_data() != display.get_data(), "display and terrain channel orders remain distinct")
	expect(cache.slot(key, 4*1024*1024+4).is_empty(), "oversized images cannot consume a disk slot")
	_check_remount(root.path_join("overlay"))
	Format._display_cache = saved
	var dir := DirAccess.open(root)
	if dir != null:
		for name in dir.get_files(): dir.remove(name)
	DirAccess.remove_absolute(root)
	finish()

## A same-sized replacement moves the named skin to a different archive ID.
## The loaded profile, name lookup and decoded pixels must all follow the winner.
func _check_remount(mod_root: String) -> void:
	var install := Sacred.find_install()
	var directory := ProjectSettings.globalize_path(mod_root.path_join("pak"))
	DirAccess.make_dir_recursive_absolute(directory)
	var path := directory.path_join("texture.pak")
	for version in 2:
		var bytes := PackedByteArray()
		bytes.resize(280 + 2 * 84)
		bytes.encode_u32(0, 0x03584554) # TEX
		bytes.encode_u32(4, 2)
		for i in 2:
			var offset := 280 + i * 84
			bytes.encode_u32(260 + i * 12, offset)
			bytes.encode_u32(264 + i * 12, 4)
			var name := "SKIN.TGA" if i == version else "OTHER.TGA"
			for j in name.length(): bytes[offset + j] = name.unicode_at(j)
			bytes.encode_u16(offset + 32, 1)
			bytes.encode_u16(offset + 34, 1)
			bytes[offset + 36] = 6
			bytes[offset + 82 - version] = 255
			bytes[offset + 83] = 255
		var f := FileAccess.open(path, FileAccess.WRITE)
		f.store_buffer(bytes)
		f.close()
		var profile := preload("res://formats/mod_manifest.gd").new(install, [directory.get_base_dir()])
		if not expect(Sacred.Pak.configure_profile(profile).is_empty(), profile.error_text()): break
		var mounted := Sacred.Pak.new(install.path_join("pak/texture.pak"))
		var id := Format.find_model_texture(mounted, "skin.bmp")
		if expect(mounted.is_mod() and id == version, "remount resolves reordered same-size texture archive"):
			var image := Format.decode_texture(mounted, id)
			expect(image != null and image.get_pixel(0, 0) == (Color.RED if version == 0 else Color.GREEN),
				"remounted same-length replacement has current display pixels")
	Sacred.Pak.clear_profile()
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(directory)
	DirAccess.remove_absolute(directory.get_base_dir())
