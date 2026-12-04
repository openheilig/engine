extends "res://checks/check.gd"
const Population := preload("res://world/source_object_population.gd")
const FORBIDDEN := "static source record%d can produce869; an actual active object population is required"
const INVALID := "869 static producer census cannot admit record%d"

func _init() -> void:
	super()
	var path := "user://static-census-%d.pak" % OS.get_process_id()
	var n := 4100
	var bytes := PackedByteArray()
	var payload := 256 + n * 12
	bytes.resize(payload + n * 64 + 64)
	bytes[0] = 79; bytes[1] = 66; bytes[2] = 74
	bytes.encode_u32(4, n)
	for i in n:
		bytes.encode_u32(260 + 12*i, payload + 64*i)
		bytes.encode_u32(264 + 12*i, 64)
		bytes.encode_u32(payload + 64*i, i)
	expect(_scan(path, bytes) == "", "complete packed census including the partial last block")
	bytes.encode_u32(payload + 64*4096 + 4, 869)
	bytes.encode_u32(payload + 64*4097, 4)
	expect(_scan(path, bytes) == FORBIDDEN % 4096, "last forbidden type wins before next block's bad ID")
	bytes.encode_u32(payload + 64*4096 + 4, 0)
	expect(_scan(path, bytes) == INVALID % 4097, "first invalid ID in final partial block refuses")
	bytes.encode_u32(payload + 64*4097, 4097)
	# Reorder row 1 to the padded tail, then alias it to row 2 and shorten it.
	bytes.encode_u32(272, payload + 64*n)
	bytes.encode_u32(payload + 64*n, 1)
	expect(_scan(path, bytes) == "", "gapped/reordered layout follows the index, not physical order")
	bytes.encode_u32(272, payload + 128)
	expect(_scan(path, bytes) == INVALID % 1, "alias cannot borrow another record's self ID")
	bytes.encode_u32(272, payload + 64)
	bytes.encode_u32(276, 63)
	expect(_scan(path, bytes) == INVALID % 1, "short record is not padded from its neighbour")
	bytes.resize(payload + 64*n - 1)
	_write(path, bytes)
	expect(not Sacred.Pak.validate_archive(path).is_empty(), "strict validation rejects truncated last payload")
	_check_lazy_bounds(path)
	DirAccess.remove_absolute(path)
	finish()

func _write(path: String, bytes: PackedByteArray) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(bytes)
	f.close()

func _scan(path: String, bytes: PackedByteArray) -> String:
	_write(path, bytes)
	return Population._static_census(Sacred.Statics.new(Sacred.Pak.new(path)))

func _check_lazy_bounds(path: String) -> void:
	var count := Sacred.Pak.LAZY_INDEX_RECORDS + 1
	var start := 256 + count * 12
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_32(0x014a424f) # OBJ
	f.store_32(count)
	f.seek(256 + 12)
	for i in 2:
		f.store_32(134)
		f.store_32(start + i*64)
		f.store_32(64)
	f.seek(start)
	var pair := PackedByteArray()
	pair.resize(128)
	pair.encode_u32(0, 1)
	pair.encode_u32(64, 2)
	f.store_buffer(pair)
	f.close()
	var strict := OS.get_environment(Sacred.Pak.STRICT_ENV)
	OS.set_environment(Sacred.Pak.STRICT_ENV, "0")
	var pak := Sacred.Pak.new(path)
	OS.set_environment(Sacred.Pak.STRICT_ENV, strict)
	expect(pak.is_lazy() and pak.packed_records(1, 2, 64) == pair, "bounded lazy index yields both exact payloads")
	# Retained handle and original index are valid, but the file now ends early.
	f = FileAccess.open(path, FileAccess.READ_WRITE)
	f.resize(start + 127)
	f.close()
	expect(pak.packed_records(1, 2, 64).is_empty(), "bulk path cannot return a partial block after truncation")
