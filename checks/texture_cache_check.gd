extends "res://checks/check.gd"
## Cache invalidation exercises real archive bytes, decoding, and disk cache
## reads. Same-path/same-size source replacement must change the visible
## pixels; a malformed cached tile must not replace a valid source tile.
## Runs for raw 32-bit (RGBA8 cache) and zlib ARGB4444 (RGBA4444 cache) tiles.
const TILE := 256
const MAGIC := 0x49545833
var _cache_dirs: Dictionary = {}

func _init() -> void:
	super()
	for kind in [6, 4]:
		_run(kind)
	print("texture_cache_check OK")
	finish(0)

func _run(kind: int) -> void:
	var path := "user://_texture_cache_test/texture.pak"
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	_write_texture(path, Color.RED, kind)
	var first := _load_tile(path)
	expect(first != null and first.get_pixel(100, 100).is_equal_approx(Color.RED),
		"kind %d: fresh archive must decode the red source tile" % kind)
	var warm := _load_tile(path)
	expect(warm != null and warm.get_pixel(100, 100).is_equal_approx(Color.RED),
		"kind %d: disk-cached tile must retain source pixels" % kind)

	_write_texture(path, Color.GREEN, kind)
	var replaced := _load_tile(path)
	expect(replaced != null and replaced.get_pixel(100, 100).is_equal_approx(Color.GREEN),
		"kind %d: replacing an archive at the same path must invalidate its old tile" % kind)

	# Cache files are derived and disposable. A valid-looking but wrong-size
	# tile must fall back to the source, not leak through the cache-hit path.
	for dir: String in _cache_dirs:
		var directory := DirAccess.open(dir)
		if directory == null:
			continue
		for file in directory.get_files():
			if not file.ends_with(".itx"):
				continue
			var f := FileAccess.open(dir.path_join(file), FileAccess.WRITE)
			f.store_32(MAGIC)
			f.store_32(32)
			f.store_32(32)
			f.store_32(Image.FORMAT_RGBA8)
			var pixels := PackedByteArray()
			pixels.resize(32 * 32 * 4)
			pixels.fill(255)
			f.store_buffer(pixels)
			f.close()
	var recovered := _load_tile(path)
	expect(recovered != null and recovered.get_width() == TILE
		and recovered.get_pixel(100, 100).is_equal_approx(Color.GREEN),
		"kind %d: wrong-sized disk cache must recover the green source tile" % kind)

	for dir: String in _cache_dirs:
		var directory := DirAccess.open(dir)
		if directory != null:
			for file in directory.get_files():
				DirAccess.remove_absolute(dir.path_join(file))
	DirAccess.remove_absolute(path)

func _load_tile(path: String) -> Image:
	var view = load("res://view/sector_view.gd").new()
	view._tex_pak = Sacred.Pak.new(path)
	view._tex_pak_path = path
	var image: Image = view._image(1)
	_cache_dirs[String(view._tex_cache_dir)] = true
	view.free()
	return image

func _write_texture(path: String, color: Color, kind: int) -> void:
	# Synthetic TEX archive: sentinel entry + one 256x256 tile, either raw BGRA
	# (type 6) or a zlib stream of RGBA4444 words (type 4).
	var payload := PackedByteArray()
	if kind == 6:
		payload.resize(TILE * TILE * 4)
		for offset in range(0, payload.size(), 4):
			payload[offset] = int(color.b * 255)
			payload[offset + 1] = int(color.g * 255)
			payload[offset + 2] = int(color.r * 255)
			payload[offset + 3] = 255
	else:
		var tile := Image.create_empty(TILE, TILE, false, Image.FORMAT_RGBA4444)
		tile.fill(color)
		payload = tile.get_data().compress(FileAccess.COMPRESSION_DEFLATE)
	var data := PackedByteArray()
	data.resize(280 + 80)
	data[0] = 84
	data[1] = 69
	data[2] = 88
	data[3] = 3
	data.encode_u32(4, 2)
	data.encode_u32(272, 280)
	data.encode_u32(276, payload.size())
	data.encode_u16(280 + 32, TILE)
	data.encode_u16(280 + 34, TILE)
	data[280 + 36] = kind
	data.append_array(payload)
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(data)
	f.close()
