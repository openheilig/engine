extends RefCounted
## Disposable RGBA8 output only. Collisions replace a slot; a full source hash
## and a pixel checksum distinguish a hit from a different or damaged entry.
const ROOT := "user://display-rgba-v1"
const SMALL := 256 * 1024
const MAX_BYTES := 4 * 1024 * 1024
const HEADER := 64 # SHA-256 of source entry, SHA-256 of decoded pixels
var _root: String
var _dir: DirAccess

func _init(root: String = ROOT) -> void:
	_root = root

static func digest(data: PackedByteArray) -> PackedByteArray:
	var hash := HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	hash.update(data)
	return hash.finish()

## 1024 small slots + 16 large slots bound published pixels to 320 MiB.
static func slot(key: PackedByteArray, length: int) -> String:
	if key.size() != 32 or length <= 0 or length > MAX_BYTES:
		return ""
	return "s%d.rgba" % (key.decode_u16(0) % 1024) if length <= SMALL else "l%d.rgba" % (key[0] % 16)

func _open() -> bool:
	if _dir != null:
		return true
	var parent := DirAccess.open(_root.get_base_dir())
	if parent == null or parent.is_link(_root.get_file()) or DirAccess.make_dir_recursive_absolute(_root) != OK:
		return false
	_dir = DirAccess.open(_root)
	if _dir == null:
		return false
	# A crash before rename can leave one temporary per writer. Never remove
	# a live writer's file, or files outside this version's private namespace.
	for name in _dir.get_files():
		var parts := name.split(".")
		if parts.size() == 3 and parts[0] == "pending" and parts[1].is_valid_int() and parts[2].is_valid_int():
			var pid := parts[1].to_int()
			if pid > 0 and not OS.is_process_running(pid):
				_dir.remove(name)
	return true

func read_pixels(key: PackedByteArray, length: int) -> PackedByteArray:
	var name := slot(key, length)
	if name.is_empty() or not _open() or _dir.is_link(name):
		return PackedByteArray()
	var file := FileAccess.open(_root.path_join(name), FileAccess.READ)
	if file == null or file.get_length() != HEADER + length or file.get_buffer(32) != key:
		return PackedByteArray()
	var expected := file.get_buffer(32)
	var pixels := file.get_buffer(length)
	return pixels if pixels.size() == length and digest(pixels) == expected else PackedByteArray()

func write_pixels(key: PackedByteArray, pixels: PackedByteArray) -> void:
	var name := slot(key, pixels.size())
	if name.is_empty() or not _open():
		return
	var tmp := "pending.%d.%d" % [OS.get_process_id(), OS.get_thread_caller_id()]
	if _dir.is_link(tmp) or _dir.is_link(name):
		return
	var file := FileAccess.open(_root.path_join(tmp), FileAccess.WRITE)
	if file == null:
		return
	var ok := file.store_buffer(key) and file.store_buffer(digest(pixels)) and file.store_buffer(pixels)
	file.flush()
	ok = ok and file.get_error() == OK
	file.close()
	if not ok or _dir.rename(tmp, name) != OK:
		_dir.remove(tmp)
