extends "res://checks/check.gd"
## Terrain tiles decode from real archive bytes on every load (no disk
## cache). Same-path/same-size source replacement must change the pixels.
const TILE := 256

func _init() -> void:
	super()
	var path := "user://_texture_cache_test/texture.pak"
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	_write_texture(path, Color.RED)
	var first := _load_tile(path)
	expect(first != null and first.get_pixel(100, 100).is_equal_approx(Color.RED),
		"fresh archive must decode the red source tile")
	_write_texture(path, Color.GREEN)
	var replaced := _load_tile(path)
	expect(replaced != null and replaced.get_pixel(100, 100).is_equal_approx(Color.GREEN),
		"replacing an archive at the same path must decode the new tile")

	DirAccess.remove_absolute(path)
	print("texture_cache_check OK")
	finish(0)

func _load_tile(path: String) -> Image:
	var view = load("res://view/sector_view.gd").new()
	view._tex_pak = Sacred.Pak.new(path)
	view._tex_pak_path = path
	var image: Image = view._image(1)
	view.free()
	return image

func _write_texture(path: String, color: Color) -> void:
	# Synthetic TEX archive: sentinel entry + a 256x256 raw BGRA tile.
	var payload := TILE * TILE * 4
	var data := PackedByteArray()
	data.resize(280 + 80 + payload)
	data[0] = 84
	data[1] = 69
	data[2] = 88
	data[3] = 3
	data.encode_u32(4, 2)
	data.encode_u32(272, 280)
	data.encode_u32(276, payload)
	data.encode_u16(280 + 32, TILE)
	data.encode_u16(280 + 34, TILE)
	data[280 + 36] = 6
	for offset in range(360, data.size(), 4):
		data[offset] = int(color.b * 255)
		data[offset + 1] = int(color.g * 255)
		data[offset + 2] = int(color.r * 255)
		data[offset + 3] = 255
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(data)
	f.close()
