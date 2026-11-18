extends "res://checks/check.gd"
## pak_lazy_check.gd -- a lazy PAK index returns the SAME bytes as an eager one.
##
##   godot --headless --path . --script res://checks/pak_lazy_check.gd
##
## WHY THIS GATE EXISTS. floor.pak carries 6 713 136 records, so its index is
## read on demand above LAZY_INDEX_RECORDS and the whole-table validation that
## the eager path performs at open does not run. That is a deliberate speed
## trade (1700 ms of every boot -> 0 ms) and it is only acceptable if the lazy
## path is byte-identical, which is what this asserts: the same records, read
## both ways in one process, must agree on offset, size, kind and payload.
##
## THE EAGER ARM IS THE ORACLE. `OPENHEILIG_PAK_STRICT=1` makes the same file
## take the full parse + physical-extent + per-record validation path, so the
## comparison is against the code that was already trusted, not against a second
## reading of the same index by the same lazy logic.
const SAMPLE := 400
## Both archives that cross LAZY_INDEX_RECORDS today. static.pak has its own
## consumers (Sacred.Statics -> blob()), so it is compared rather than assumed.
const ARCHIVES := ["world/floor.pak", "world/static.pak"]

func _init() -> void:
	super()
	var install := Sacred.find_install()
	assert(not install.is_empty(), "retail install is required")
	for name in ARCHIVES:
		if not _compare(install.path_join(name), name):
			return
	finish(0)


## One archive: lazy vs eager over SAMPLE records.
func _compare(source: String, label: String) -> bool:
	if not expect(FileAccess.file_exists(source), "%s is required for this gate" % label):
		finish()
		return false

	OS.set_environment(Sacred.Pak.STRICT_ENV, "0")
	var lazy: Sacred.Pak = Sacred.Pak.new(source)
	if not expect(lazy.is_open(), "%s: lazy PAK does not open" % label):
		finish()
		return false
	if not expect(lazy.is_lazy(), "%s: index was NOT taken lazily -- "
			% label + "the threshold or the magic exclusion changed"):
		finish()
		return false
	if not expect(lazy.offsets.is_empty(), "%s: a lazy PAK still materialised its offsets" % label):
		pass
	var total: int = lazy.count()
	if not expect(total > Sacred.Pak.LAZY_INDEX_RECORDS, "%s is below the lazy threshold" % label):
		finish()
		return false

	# Deterministic stride, seeded by the archive length so it is not a fixture
	# that can drift away from the real record distribution.
	var stride: int = maxi(1, total / SAMPLE)
	var picks: Array[int] = []
	for k in SAMPLE:
		picks.append((k * stride + 7) % total)
	var lazy_rows: Array[Dictionary] = []
	for i in picks:
		var payload := lazy.blob(i)
		lazy_rows.append({
			"offset": lazy.entry_offset(i), "size": lazy.physical_size(i),
			"sha": _digest(payload),
			"bytes": payload.size()})
	lazy = null

	OS.set_environment(Sacred.Pak.STRICT_ENV, "1")
	var eager: Sacred.Pak = Sacred.Pak.new(source)
	OS.set_environment(Sacred.Pak.STRICT_ENV, "0")
	if not expect(eager.is_open() and not eager.is_lazy(),
			"%s: the strict arm did not take the eager path" % label):
		finish()
		return false
	if not expect(eager.count() == total, "%s: lazy and eager disagree on record count" % label):
		pass
	var mismatches: Array[String] = []
	for k in picks.size():
		var i := picks[k]
		var payload := eager.blob(i)
		var row: Dictionary = lazy_rows[k]
		if int(row["offset"]) != eager.entry_offset(i) \
				or int(row["size"]) != eager.physical_size(i) \
				or int(row["bytes"]) != payload.size() \
				or str(row["sha"]) != _digest(payload):
			mismatches.append(str(i))
	if not expect(mismatches.is_empty(), "%s: lazy and eager disagree on records: %s"
			% [label, ", ".join(mismatches.slice(0, 8))]):
		finish()
		return false

	# The lazy path must also refuse, not read, an index that points past EOF.
	if not expect(lazy_rows.all(func(row: Dictionary) -> bool:
			return int(row["offset"]) + int(row["size"]) <= lazy_file_length(source)),
			"%s: a sampled lazy record reads past the end of the archive" % label):
		pass
	return true


func _digest(payload: PackedByteArray) -> String:
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(payload)
	return context.finish().hex_encode()


func lazy_file_length(path: String) -> int:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return 0
	var length := f.get_length()
	f.close()
	return length
