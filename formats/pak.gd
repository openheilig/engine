extends RefCounted
## A .pak archive, read on demand. texture.pak is 820 MB -- nothing here ever
## slurps the whole file.

const Common := preload("res://formats/common.gd")

## Magic allowlist (TOOLCHAIN-AUDIT-2026-08-12): only these signatures are
## the generic {u32 count @4, 12-byte index @0x100} container. Files with
## other magics (tiles ISO, triggers TRG, tmp caches) must use their own
## readers; routing them here silently misreads the index.
const ALLOWED_MAGIC := {
	"SND": true, "TEX": true, "MDL": true, "MIX": true, "ITM": true,
	"OBJ": true, "CIF": true, "WPN": true, "MHP": true, "SPF": true,
}
var offsets := PackedInt64Array()
var sizes := PackedInt64Array()
## Physical extents, derived once from distinct active offsets (not index
## order). TEX and MDL kind64 sizes are metadata, not reliable disk lengths.
var _physical_sizes := PackedInt64Array()
var _magic := ""
## Lazy index. floor.pak carries 6 713 136 records: 80 MB of index and 135 MB of
## materialised arrays, and composing it measured 1700 ms of every boot (1070 ms
## of that per-record validation and physical-extent derivation). Above the
## threshold the index stays on disk and one record is read when it is asked for.
## Only archives whose magic is neither TEX nor MDL are eligible: those two read
## a metadata entry by PHYSICAL extent, which lazy mode does not derive.
## shortcut: a lazy record is checked against the file bounds and the index head,
## not against its neighbour's offset, so a corrupt declared size could point
## into the next entry where the eager path would have refused at boot. Set
## OPENHEILIG_PAK_STRICT=1 (or check __lazy below) to restore eager validation.
const LAZY_INDEX_RECORDS := 1000000
const STRICT_ENV := "OPENHEILIG_PAK_STRICT"
var _lazy := false
var _lazy_count := 0
var _index_end := 0
var _length := 0
var _base := 0
## Index record's first u32 (kind/flags). Added for models.pak, whose 4993
## entries split 1572/3421 between two structurally different payload
## kinds (64 mesh, 65 motion) sharing one index -- every other pak has one
## shape, so nothing before Sacred.Models needed this field kept.
var kinds := PackedInt32Array()
var _f: FileAccess
## The archive path as opened -- cache keys and diagnostics.
var path := ""
## Logical install path, retained for dependent archives that may fall through.
var requested_path := ""
## True when this archive was served from the mod overlay, not the install.
var from_mod := false

## One fully validated D1 profile, mounted before any archive opens.
## RefCounted avoids a preload cycle with ModManifest's PAK preflight.
static var _profile: RefCounted
const MAX_INDEX_BYTES := 128 * 1024 * 1024

static func configure_profile(profile: RefCounted) -> String:
	if profile == null or not profile.ok():
		return "cannot mount invalid data profile" if profile == null else profile.error_text()
	_profile = profile
	return ""

static func clear_profile() -> void:
	_profile = null

static func content_identity(install_path: String = "") -> Dictionary:
	if _profile == null or (install_path != "" and not _profile.matches_install(install_path)):
		return {}
	return _profile.identity()

## Also used by dedicated data/retail-bytecode readers, never ResourceLoader.
static func resolve(archive_path: String) -> String:
	return archive_path if _profile == null else _profile.resolve(archive_path)

## D1 preflight checks index bounds without allocating payloads. Dedicated
## ISO/TRG/WPN-parallel/PAX readers retain their own format contracts.
static func validate_archive(archive_path: String, extra_magic: String = "") -> String:
	var file := FileAccess.open(archive_path, FileAccess.READ)
	if file == null:
		return "cannot open archive: %s" % archive_path
	var problem := _validate_index(file, extra_magic, {})
	file.close()
	return "" if problem == "" else "%s: %s" % [archive_path, problem]

static func _validate_index(file: FileAccess, extra_magic: String, parsed: Dictionary,
		base: int = 0, member_length: int = -1) -> String:
	var length := file.get_length() if member_length == -1 else member_length
	if base < 0 or length < Common.PAK_HDR or base > file.get_length() - length:
		return "PAK member exceeds backing file bounds or has a truncated header"
	file.seek(base)
	var magic := file.get_buffer(4).get_string_from_ascii().substr(0, 3)
	if not ALLOWED_MAGIC.has(magic) and (extra_magic == "" or magic != extra_magic):
		return "non-PAK magic %s -- use the dedicated reader" % magic
	var count := file.get_32()
	var index_bytes := count * Common.PAK_IDX
	if index_bytes > MAX_INDEX_BYTES or index_bytes > length - Common.PAK_HDR:
		return "PAK index exceeds file/resource bounds"
	file.seek(base + Common.PAK_HDR)
	var index_end := Common.PAK_HDR + index_bytes
	var offsets_out := PackedInt64Array()
	var sizes_out := PackedInt64Array()
	var kinds_out := PackedInt32Array()
	# Lazy: hand back the geometry and stop before materialising anything.
	if count > LAZY_INDEX_RECORDS and magic != "TEX" and magic != "MDL" \
			and OS.get_environment(STRICT_ENV) != "1":
		parsed["lazy"] = true
		parsed["count"] = count
		parsed["index_end"] = index_end
		parsed["magic"] = magic
		parsed["offsets"] = PackedInt64Array()
		parsed["sizes"] = PackedInt64Array()
		parsed["kinds"] = PackedInt32Array()
		parsed["physical"] = PackedInt64Array()
		return ""
	offsets_out.resize(count)
	sizes_out.resize(count)
	kinds_out.resize(count)
	# Only bounded index metadata is resident; payloads stay on demand.
	var remaining := count
	var ascending := true
	var previous_active := -1
	while remaining > 0:
		var entries := mini(remaining, 4096)
		var index := file.get_buffer(entries * Common.PAK_IDX)
		if index.size() != entries * Common.PAK_IDX:
			return "truncated PAK index"
		# One bulk decode per block; u32 fields come back signed, so mask.
		var ints := index.to_int32_array()
		var first := count - remaining
		for i in entries:
			var record := first + i
			var j := i * (Common.PAK_IDX / 4)
			var offset := ints[j + 1] & 0xFFFFFFFF
			var size := ints[j + 2] & 0xFFFFFFFF
			if offset > length:
				return "PAK record %d offset exceeds file bounds" % record
			if size > 0 and offset < index_end:
				return "PAK record %d overlaps header/index" % record
			if offset >= index_end:
				if offset < previous_active:
					ascending = false
				previous_active = offset
			offsets_out[record] = offset
			sizes_out[record] = size
			kinds_out[record] = ints[j]
		remaining -= entries
	# Magic is per-archive: compare strings once, not once per record.
	var is_tex := magic == "TEX"
	var is_mdl := magic == "MDL"
	var physical: PackedInt64Array
	var first_bad := 0
	if ascending and not is_tex and not is_mdl:
		# Fused reverse pass: extents plus the plain size bound. Only the lowest
		# failing record matters; the loop below re-derives its exact message.
		physical = PackedInt64Array()
		physical.resize(count)
		first_bad = count
		var next := length
		var previous := -1
		var span := 0
		for i in range(count - 1, -1, -1):
			var offset := offsets_out[i]
			if offset >= index_end:
				if offset != previous:
					span = next - offset
					next = offset
					previous = offset
				physical[i] = span
				if sizes_out[i] > span:
					first_bad = i
	else:
		physical = _physical_extents(offsets_out, index_end, length)
	for i in range(first_bad, count):
		var size := sizes_out[i]
		var extent := physical[i]
		var metadata_size := is_tex or (is_mdl and kinds_out[i] == 64)
		if not metadata_size and size > extent:
			return "PAK record %d declared bytes exceed physical entry bounds" % i
		if metadata_size and size > 0 and extent <= 0:
			return "PAK record %d has no physical payload" % i
		# TEX width/height/format at +32/+34/+36 must belong to this entry.
		if is_tex and size > 0 and extent < 37:
			return "TEX record %d has a truncated texture header" % i
	parsed["offsets"] = offsets_out
	parsed["sizes"] = sizes_out
	parsed["kinds"] = kinds_out
	parsed["physical"] = physical
	parsed["magic"] = magic
	return ""

## Vanilla indexes are ascending: derive spans in one reverse pass. Reordered
## indexes sort once and binary-search the next DISTINCT offset; aliases get
## the same extent. Zero/header sentinel offsets never delimit real payloads.
static func _physical_extents(index_offsets: PackedInt64Array, index_end: int,
		length: int) -> PackedInt64Array:
	var result := PackedInt64Array()
	result.resize(index_offsets.size())
	var ascending := true
	var previous := -1
	for offset in index_offsets:
		if offset < index_end:
			continue
		if offset < previous:
			ascending = false
			break
		previous = offset
	if ascending:
		var next := length
		previous = -1
		var span := 0
		for i in range(index_offsets.size() - 1, -1, -1):
			var offset := index_offsets[i]
			if offset < index_end:
				continue
			if offset != previous:
				span = next - offset
				next = offset
				previous = offset
			result[i] = span
	else:
		var ordered := index_offsets.duplicate()
		ordered.sort()
		for i in index_offsets.size():
			var offset := index_offsets[i]
			if offset < index_end:
				continue
			var successor := ordered.bsearch(offset, false)
			var next: int = ordered[successor] if successor < ordered.size() else length
			result[i] = next - offset
	return result

## Did the overlay serve this archive?
func is_mod() -> bool:
	return from_mod


## Explicit members are already resolved and must not use the Gold mod overlay.
func _init(archive_path: String, member_offset: int = 0, member_length: int = -1) -> void:
	requested_path = archive_path
	var bounded := member_length != -1 or member_offset != 0
	path = archive_path if bounded else resolve(archive_path)
	from_mod = not bounded and _profile != null and _profile.is_mod_archive(archive_path)
	opens += 1
	_f = FileAccess.open(path, FileAccess.READ)
	if _f == null:
		push_error("Pak: cannot open %s (%s)" % [path, error_string(FileAccess.get_open_error())])
		return
	var parsed: Dictionary = {}
	var problem := _validate_index(_f, "", parsed, member_offset, member_length)
	if problem != "":
		push_error("Pak: %s: %s" % [path, problem])
		_f = null
		return
	offsets = parsed["offsets"]
	sizes = parsed["sizes"]
	kinds = parsed["kinds"]
	_physical_sizes = parsed["physical"]
	_magic = parsed["magic"]
	_lazy = bool(parsed.get("lazy", false))
	_lazy_count = int(parsed.get("count", 0))
	_index_end = int(parsed.get("index_end", 0))
	_base = member_offset
	_length = _f.get_length() if member_length == -1 else member_length

func is_open() -> bool:
	return _f != null

func source_path() -> String:
	return _f.get_path() if _f != null else ""

func count() -> int:
	return _lazy_count if _lazy else offsets.size()


## True when this archive reads its index on demand; the arrays above stay empty.
func is_lazy() -> bool:
	return _lazy


## One record. Lazy mode reads 12 bytes and bounds-checks THAT record; the eager
## path has already validated the whole table at open.
func _entry(i: int) -> Dictionary:
	if i < 0 or i >= count():
		return {}
	if not _lazy:
		return {"kind": kinds[i], "offset": offsets[i], "size": sizes[i]}
	_f.seek(_base + Common.PAK_HDR + i * Common.PAK_IDX)
	read_calls += 1
	var raw := _f.get_buffer(Common.PAK_IDX)
	if raw.size() != Common.PAK_IDX:
		push_error("Pak: truncated lazy record %d in %s" % [i, path])
		return {}
	var entry := {"kind": raw.decode_u32(0), "offset": raw.decode_u32(4),
		"size": raw.decode_u32(8)}
	var offset := int(entry["offset"])
	var size := int(entry["size"])
	if offset > _length or offset + size > _length or (size > 0 and offset < _index_end):
		push_error("Pak: lazy record %d out of bounds in %s" % [i, path])
		return {}
	return entry

## Ordinary archives read declared bytes plus `extra`, strictly inside their
## physical entry. TEX (and MDL mesh metadata) reads the complete physical
## extent instead: TEX index sizes can be compressed OR inflated extents.
## This includes the texture header, never bytes borrowed from another entry.
## E2 baseline: archive read accounting. Bytes and microseconds spent inside
## FileAccess, so the difference against a phase total is decode plus logic.
static var read_bytes := 0
static var read_usec := 0
## Deterministic boot counters (--boot-phases): wall clock varies about +-1 s
## run to run, these do not, so duplicate readers show up as exact numbers.
static var read_calls := 0
static var opens := 0


static func reset_read_accounting() -> void:
	read_bytes = 0
	read_usec = 0


func blob(i: int, extra: int = 0) -> PackedByteArray:
	if _f == null or i < 0 or i >= count() or extra < 0:
		push_error("Pak: invalid record/range in %s: %d + %d" % [path, i, extra])
		return PackedByteArray()
	if _lazy:
		var lazy := _entry(i)
		if lazy.is_empty():
			return PackedByteArray()
		var lazy_length := int(lazy["size"]) + extra
		if int(lazy["offset"]) + lazy_length > _length:
			push_error("Pak: lazy read exceeds the archive in %s: %d + %d"
				% [path, i, extra])
			return PackedByteArray()
		_f.seek(_base + int(lazy["offset"]))
		var _lt := Time.get_ticks_usec()
		var _lout := _f.get_buffer(lazy_length)
		read_usec += Time.get_ticks_usec() - _lt
		read_bytes += _lout.size()
		read_calls += 1
		return _lout
	var metadata_size := _magic == "TEX" or (_magic == "MDL" and kinds[i] == 64)
	var length := _physical_sizes[i] if metadata_size else sizes[i] + extra
	if length > _physical_sizes[i]:
		push_error("Pak: record read exceeds physical entry in %s: %d + %d" % [path, i, extra])
		return PackedByteArray()
	_f.seek(_base + offsets[i])
	var _t := Time.get_ticks_usec()
	var _out := _f.get_buffer(length)
	read_usec += Time.get_ticks_usec() - _t
	read_bytes += _out.size()
	read_calls += 1
	return _out

## Optional bounded fast path for adjacent ordinary records. Empty means
## use blob() in index order, preserving scalar validation and refusal order.
func packed_records(first: int, n: int, stride: int) -> PackedByteArray:
	if _f == null or first < 0 or n <= 0 or n > 4096 or n > count() - first \
			or stride <= 0 or stride > 262144 / n or _magic in ["TEX", "MDL"]:
		return PackedByteArray()
	var index := PackedByteArray()
	var start: int
	if _lazy:
		var at := Common.PAK_HDR + first * Common.PAK_IDX
		var length := n * Common.PAK_IDX
		if at + length > file_size():
			return PackedByteArray()
		index = read_at(at, length)
		if index.size() != length:
			return PackedByteArray()
		start = index.decode_u32(4)
	else:
		start = offsets[first]
	var bytes := n * stride
	if start < Common.PAK_HDR + count() * Common.PAK_IDX or start + bytes > file_size() \
			or (_lazy and start + bytes > _length):
		return PackedByteArray()
	for j in n:
		var offset := index.decode_u32(j * Common.PAK_IDX + 4) if _lazy else offsets[first + j]
		var size := index.decode_u32(j * Common.PAK_IDX + 8) if _lazy else sizes[first + j]
		if size != stride or offset != start + j * stride:
			return PackedByteArray()
	var payload := read_at(start, bytes)
	return payload if payload.size() == bytes else PackedByteArray()

func read_at(off: int, n: int) -> PackedByteArray:
	if _f == null or off < 0 or n < 0 or off > _length or n > _length - off:
		push_error("Pak: invalid byte range in %s: %d + %d" % [path, off, n])
		return PackedByteArray()
	_f.seek(_base + off)
	var _t := Time.get_ticks_usec()
	var _out := _f.get_buffer(n)
	read_usec += Time.get_ticks_usec() - _t
	read_bytes += _out.size()
	read_calls += 1
	return _out

func entry_offset(i: int) -> int:
	if _lazy:
		var entry := _entry(i)
		return int(entry["offset"]) if not entry.is_empty() else -1
	return offsets[i] if i >= 0 and i < offsets.size() else -1

## Lazy archives do not derive physical extents; they report the declared size,
## which equals the physical extent for a fully packed archive (measured for
## floor.pak: 6 713 136 of 6 713 136 records). blob() does not rely on this.
func physical_size(i: int) -> int:
	if _lazy:
		var entry := _entry(i)
		return int(entry["size"]) if not entry.is_empty() else 0
	return _physical_sizes[i] if i >= 0 and i < _physical_sizes.size() else 0

## Byte length of the opened archive, or 0 if no file is open. Needed by
## Sacred.Models.true_length() for the last entry, which has no successor
## offset to subtract against.
func file_size() -> int:
	return _length if _f != null else 0
