extends Node2D

const Common := preload("res://formats/common.gd")
const Pak := preload("res://formats/pak.gd")
const World := preload("res://formats/world.gd")
const SECTOR := Vector2i(50, 39)
const INSTALL_PATH := "ux0:data/openheilig_vita/retail"
const MAX_SECTOR_BYTES := 1024 * 1024
const RECEIPT := "user://probe-launch.txt"

var sector_texture: ImageTexture


func _ready() -> void:
	var install := INSTALL_PATH
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--install="):
			install = argument.trim_prefix("--install=")

	var message := _probe(install)
	print(message)
	var label := Label.new()
	label.position = Vector2(32, 24)
	label.size = Vector2(896, 130)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.text = message
	add_child(label)
	if DisplayServer.get_name() == "headless":
		get_tree().quit(0 if sector_texture != null else 1)


func _probe(install: String) -> String:
	var archive_start := Time.get_ticks_usec()
	var archive := Pak.new(install.path_join("pak/items.pak"))
	if not archive.is_open() or archive.count() <= 0 or archive.blob(0).is_empty():
		return "Cannot read the first record in pak/items.pak. Install data at %s." % install
	var archive_us := Time.get_ticks_usec() - archive_start

	var world_dir := install.path_join("world")
	var index := FileAccess.open(world_dir.path_join("sectors.keyx"), FileAccess.READ)
	if index == null or index.get_length() < Common.KEY_HDR:
		return "Cannot open the sector index."
	if index.get_buffer(3).get_string_from_ascii() != "WLK":
		return "Unrecognized sector index signature."
	index.seek(4)
	var count := index.get_32()
	if count <= 0 or count > 10000 or index.get_length() < Common.KEY_HDR + count * Common.KEY_REC:
		return "Sector index record count or size is invalid."
	var data := FileAccess.open(world_dir.path_join("sectors.wldx"), FileAccess.READ)
	if data == null:
		return "Cannot open world/sectors.wldx."
	var extent_error := _validate_sector_extent(index, count, data.get_length())
	if not extent_error.is_empty():
		return extent_error
	index.close()
	data.close()

	var world := World.new(world_dir)
	if not world.is_open():
		return "Cannot open world/sectors.wldx."
	var sector_start := Time.get_ticks_usec()
	var entries := world.entries(SECTOR.x, SECTOR.y)
	var sector_us := Time.get_ticks_usec() - sector_start
	if entries.size() != Common.SECT * Common.SECT * Common.CELL:
		return "Opening sector could not be decoded."

	var prior := 0
	if FileAccess.file_exists(RECEIPT):
		var saved := FileAccess.get_file_as_string(RECEIPT).strip_edges()
		if not saved.is_valid_int() or saved.to_int() < 1:
			return "Probe launch receipt could not be read."
		prior = saved.to_int()
	var file := FileAccess.open(RECEIPT + ".new", FileAccess.WRITE)
	if file == null:
		return "Cannot write to user://."
	file.store_string(str(prior + 1))
	var write_error := file.get_error()
	file.close()
	if write_error != OK or DirAccess.rename_absolute(RECEIPT + ".new", RECEIPT) != OK:
		return "Cannot commit the probe launch receipt."

	# A diagnostic texture shows decoded tile IDs with synthetic colors.
	var image := Image.create_empty(Common.SECT, Common.SECT, false, Image.FORMAT_RGBA8)
	for y in Common.SECT:
		for x in Common.SECT:
			var tile := entries.decode_u32((y * Common.SECT + x) * Common.CELL)
			image.set_pixel(x, y, Color.from_hsv(float(tile % 97) / 97.0, 0.45, 0.8))
	var texture_start := Time.get_ticks_usec()
	sector_texture = ImageTexture.create_from_image(image)
	var texture_us := Time.get_ticks_usec() - texture_start
	queue_redraw()
	return ("Sector %s decoded (%d cells)\nArchive open/read %d us | Sector read/decode %d us | Texture creation %d us\n"
		+ "Previous successful launch %d | Current successful launch %d") % [
		SECTOR, Common.SECT * Common.SECT, archive_us, sector_us, texture_us, prior, prior + 1]


func _validate_sector_extent(index: FileAccess, count: int, data_size: int) -> String:
	for row in range(count - 1, -1, -1):
		var base := Common.KEY_HDR + row * Common.KEY_REC
		index.seek(base + Common.KEY_COORD)
		if index.get_32() != SECTOR.y * 100 + SECTOR.x:
			continue
		index.seek(base + Common.KEY_OFF)
		var offset := index.get_32()
		var compressed := index.get_32()
		index.seek(base + Common.KEY_DSIZE)
		var decoded := index.get_32()
		if compressed <= 0 or compressed > MAX_SECTOR_BYTES or offset + compressed > data_size \
				or decoded < Common.NAME + Common.SECT * Common.SECT * Common.CELL \
				or decoded > MAX_SECTOR_BYTES:
			return "Opening sector extent is invalid or exceeds the probe budget."
		return ""
	return "Opening sector is missing from the index."


func _draw() -> void:
	if sector_texture != null:
		draw_texture_rect(sector_texture, Rect2(32, 152, 352, 352), false)
