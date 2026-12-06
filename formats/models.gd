extends RefCounted
## pak/models.pak -- Granny 1.x tagged-chunk container. R1.1: two payload
## kinds share one index (64 mesh, 3421 65 motion), each with its own root-tag
## offset and its own truth about whether the index's third field is a byte
## length. Measured directly against install/pak/models.pak, not read from
## Iris1 (GPL) or the statically-linked Granny runtime -- every offset and
## chunk size below is byte evidence recorded in
## the phase-03 research notes.
##
## This class emits (tag, offset, length) triples only -- no field
## interpretation. Mesh/skeleton decode is a later plan's job.

const Pak := preload("res://formats/pak.gd")

## High 16 bits of every documented tag; also the root chunk's own value.
const MAGIC := 0xCA5E0000
const TERMINATOR := 0xCA5EFFFF
const KIND_MESH := 64
const KIND_MOTION := 65
## kind==64 (mesh) ONLY. Do not generalise -- kind==65 (motion, R1.5) puts
## the root tag at MAGIC_OFF_MOTION instead, confirmed on the full corpus
## for kind==64 and a 25-entry sample for kind==65 (the phase-03 research notes
## "Magic offset is kind-dependent").
const MAGIC_OFF_MESH := 0x4EA
const MAGIC_OFF_MOTION := 0x140   ## not used this phase; recorded so R1.5 doesn't re-derive it.
const NAME_LEN := 64
## Fixed sizes (tag included) for the tags this phase can walk. The header
## chain only, for now -- Plan 01 Task 2 and Plan 02 extend this with the
## fixed 12-byte leaf families research documented.
##
## object and final are 20/36, NOT the 16/32 the phase-03 research notes prose states --
## corrected against a direct hex census of GLADIATOR.GRN (pak index 589):
## root@1258 (32) -> copyright@1290 (20) -> object@1310 (20, ends 1330,
## not 1326) -> final@1330 (36, ends 1366 where the first leaf tag
## 0xCA5E0200 begins). Sized 16/32 stopped `walk()` after 3 tags: it read
## the final tag's own offset (1326) as reserved/zero padding one field
## short of where 0xCA5E0101 actually starts.
const TAG_SIZES := {
	MAGIC: 32,          # 0xCA5E0000 root
	0xCA5E0102: 20,     # copyright
	0xCA5E0103: 20,     # object
	0xCA5E0101: 36,     # final
	# Fixed 12-byte leaf families (4-byte tag + 8-byte payload), confirmed
	# by hex walk (the phase-03 research notes "Chunk stream structure"): delta to the
	# next tag is exactly 12 for every one of these, no exceptions seen.
	0xCA5E0200: 12,
	0xCA5E1000: 12,
	0xCA5E1001: 12,
	0xCA5E1002: 12,
	0xCA5E1003: 12,
	0xCA5E0F00: 12,
	0xCA5E0F01: 12,
	0xCA5E0F02: 12,
	0xCA5E0F03: 12,
	0xCA5E0F04: 12,
	0xCA5E0F05: 12,
	0xCA5E0F06: 12,
}
## Hard cap on triples emitted per entry (all objects combined). Research
## counted 537 repetitions of the 0F01/0F02/0F06 family alone in
## GLADIATOR.GRN's single object; sized generously above that so a
## multi-object file has headroom without the cap ever being the reason
## a well-formed entry's walk is cut short.
const WALK_BUDGET := 4096
## Byte offset, from an object's 0xCA5E0000 root chunk start, of the H1
## candidate object-byte-length field. the phase-03 research notes's prose calls this
## field "+0x14"; a raw census (the 03-01 write-up, this task) found it one
## u32 word earlier, at +0x10 -- root_off + 0x14 reads 0 in every sample
## checked, while root_off + 0x10 exactly equals true_length(entry) -
## magic_offset(entry) for BAT.GRN, GLAD_SA5_SHOULDER.GRN and GLADIATOR.GRN.
const H1_LEN_OFF := 0x10

var _pak: Pak
## Index only the visited prefix of this archive; never cache caller-supplied misses.
var _name_cursor := 0
var _first_named: Dictionary[String, int] = {}
var _first_motion_named: Dictionary[String, int] = {}
var _native_motion_entries := PackedInt32Array()
var _native_motion_entries_ready := false
var _native_motion_ordinals: Dictionary[int, int] = {}
var _motion_parameters_ready := false
var _motion_parameter_offsets: Dictionary[int, int] = {}
var _motion_parameter_file: FileAccess
var native_motion_problem := ""
var _native_motion_metadata: Dictionary[int, Dictionary] = {}

var _mesh_root: int
var _mesh_section: int

## One reader per archive content, as Items.shared: every boot consumer used
## to open and re-index its own copy. Only the default mesh root is shared;
## memoised decodes hand each caller a copy, so consumers cannot see edits.
static var _shared: Dictionary = {}

static func shared(path: String) -> RefCounted:
	var key := "%s|%s" % [Pak.resolve(path), Pak.content_identity().get("sha256", "")]
	if not _shared.has(key):
		var pak := Pak.new(path)
		if not pak.is_open():
			return null
		_shared[key] = new(pak)
	return _shared[key]

func _init(pak: Pak, mesh_root: int = MAGIC_OFF_MESH) -> void:
	_pak = pak
	_mesh_root = mesh_root
	_mesh_section = mesh_root + SECTION_OFF_DELTA

func count() -> int:
	return _pak.count()

## Byte size of the backing pak, for callers that cache derived data and
## need to know the corpus changed underneath them (Sacred.Rigs).
func pak_size() -> int:
	return _pak.file_size()

## Bounds-checked read of the entry's stored kind (64 mesh, 65 motion).
## -1 for an out-of-range index.
func kind_of(entry: int) -> int:
	if entry < 0 or entry >= _pak.count():
		return -1
	return _pak.kinds[entry]

## MAGIC_OFF_MESH for kind==64, MAGIC_OFF_MOTION for kind==65, -1
## otherwise. Never a single unqualified constant -- see MAGIC_OFF_MESH.
func magic_offset(entry: int) -> int:
	var kind := kind_of(entry)
	if kind == KIND_MESH:
		return _mesh_root
	if kind == KIND_MOTION:
		return MAGIC_OFF_MOTION
	return -1

## Physical entry span from the archive's distinct offsets (or EOF).
## Kind-64 index field 3 is metadata, not stored byte length; the native
## corpus averages 1.95x the physical span. Archive-owned extents also
## handle reordered and aliased indexes without scanning per model.
## Returns 0 for an out-of-range or empty entry.
func true_length(entry: int) -> int:
	return _pak.physical_size(entry)

## First NAME_LEN bytes of the entry, truncated at the first NUL and
## decoded as ASCII. A byte at or above 0x80, or NAME_LEN bytes with no
## NUL, is returned as-is -- get_string_from_ascii() maps each byte to its
## own code point, it does not substitute U+FFFD, so no silent
## normalisation happens here.
func entry_name(entry: int) -> String:
	if entry < 0 or entry >= _pak.count():
		return ""
	var length := true_length(entry)
	if length <= 0:
		return ""
	var r := _pak.read_at(_pak.entry_offset(entry), mini(NAME_LEN, length))
	var nul := r.find(0)
	if nul == -1:
		return r.get_string_from_ascii()
	return r.slice(0, nul).get_string_from_ascii()

## Native cModelManager kind-64 header, not the GRN skeleton scale/shear.
## LGP 0x0810DBBC / Win 0x00411F50 transform model AND animation with
## diag(sx,-sy,sz). Runtime overrides are not represented by this disk reader.
## Invalid metadata is explicit; callers must not invent an identity scale.
func native_scale(entry: int) -> Vector3:
	if kind_of(entry) != KIND_MESH or true_length(entry) < 1148:
		return Vector3(NAN, NAN, NAN)
	var data := _pak.read_at(_pak.entry_offset(entry) + 1136, 12)
	if data.size() != 12:
		return Vector3(NAN, NAN, NAN)
	return Vector3(data.decode_float(0), data.decode_float(4), data.decode_float(8))

## Resolve an explicit native motion enum through the authored kind-64 header.
## LGP sub_810D0FC/sub_810D1F2 read +112 + 4*motion; the stored value is an
## ordinal in the kind-65 table, NOT an entry in the mixed pak index.
## Ordinal zero means absent. This reader resolves this Pak only; selecting
## an effective model/overlay and deriving the motion from actor state belong
## to the caller. Missing references never fall back to bone/name matching.
## Exact absent-slot proof for native equipment fallback. An unreadable model
## or unresolved nonzero reference is not an empty slot.
func native_motion_absent(model_entry: int, motion: int) -> bool:
	if motion < 0 or motion >= 256 or kind_of(model_entry) != KIND_MESH \
			or true_length(model_entry) < 1136:
		return false
	var data := _pak.read_at(_pak.entry_offset(model_entry) + 112 + motion * 4, 4)
	return data.size() == 4 and data.decode_u32(0) == 0

func native_motion_entry(model_entry: int, motion: int) -> int:
	if motion < 0 or motion >= 256 or kind_of(model_entry) != KIND_MESH \
			or true_length(model_entry) < 1136:
		return -1
	var data := _pak.read_at(_pak.entry_offset(model_entry) + 112 + motion * 4, 4)
	if data.size() != 4:
		return -1
	var reference := data.decode_u32(0)
	if reference == 0:
		return -1
	if not _native_motion_entries_ready:
		for entry in _pak.count():
			if _pak.kinds[entry] == KIND_MOTION:
				_native_motion_ordinals[entry] = _native_motion_entries.size()
				_native_motion_entries.append(entry)
		_native_motion_entries_ready = true
	if reference >= _native_motion_entries.size():
		return -1
	return _native_motion_entries[reference]

## December 41863C fields 2–4 are signed integers, not Gold parameters.
func armalion_travel_fields(model_entry: int, motion: int) -> Vector3i:
	var absent := Vector3i(-1, -1, -1)
	if _mesh_root != 1264: return absent
	var entry := native_motion_entry(model_entry, motion)
	if entry < 0 or true_length(entry) < 84: return absent
	var params := _pak.read_at(_pak.entry_offset(entry) + 72, 12)
	if params.size() != 12: return absent
	return Vector3i(params.decode_s32(0), params.decode_s32(4), params.decode_s32(8))


## September 415200/4152C0 read integer finish/contact times from MDL v3.
## The embedded Granny duration controls sampled pose, not the event countdown.
func armalion_attack_clock(model_entry: int, motion: int) -> Vector3i:
	const INVALID := Vector3i(-1, 0, 0)
	if _mesh_root != 1264: return INVALID
	var entry := native_motion_entry(model_entry, motion)
	if entry < 0 or true_length(entry) < 68: return INVALID
	var data := _pak.read_at(_pak.entry_offset(entry) + 48, 20)
	if data.size() != 20: return INVALID
	var duration := data.decode_s32(0)
	var contact := data.decode_s32(16)
	return Vector3i(entry, duration, contact) if duration > 0 and contact >= 0 and contact <= duration else INVALID


## Effective authored descriptor values after the native Motions.pak parameter
## overlay. Actor controls consume readable thresholds, never pose-derived hits.
func native_motion_metadata(model_entry: int, motion: int) -> Dictionary:
	var entry := native_motion_entry(model_entry, motion)
	if entry < 0:
		return {}
	if _native_motion_metadata.has(entry):
		return _native_motion_metadata[entry]
	if true_length(entry) < 168:
		return {}
	if not _motion_parameters_ready:
		_index_motion_parameters()
	if not native_motion_problem.is_empty():
		return {}
	var values: PackedByteArray
	var ordinal: int = _native_motion_ordinals[entry]
	if _motion_parameter_offsets.has(ordinal):
		_motion_parameter_file.seek(_motion_parameter_offsets[ordinal] + 64)
		values = _motion_parameter_file.get_buffer(40)
	else:
		values = _pak.read_at(_pak.entry_offset(entry) + 128, 40)
	if values.size() != 40:
		native_motion_problem = "native motion parameter fields are truncated"
		return {}
	var duration := clip_length(entry)
	if not is_finite(duration) or duration <= 0.0:
		return {}
	var result := {"entry": entry, "duration": duration,
		# 810EEF4 properties 0–3: left, right, front-left, front-right.
		"footfall_phases": Vector4(values.decode_float(0), values.decode_float(4),
			values.decode_float(8), values.decode_float(12)),
		"descriptor_rate": values.decode_float(28),
		"release_property": values.decode_float(32), # 81D3352 reads 810EEF4 property 8.
		"impact_first": values.decode_float(32), "impact_second": values.decode_float(36)}
	_native_motion_metadata[entry] = result
	return result

##8312C1C/810EEF4: skill1071 walks descriptor fields8+n until nonpositive.
## Each native descriptor is256 bytes; fields start at128. The parameter
## overlay replaces descriptor64..255, so the same fields start at overlay96.
func native_art_impacts(model_entry: int, motion: int) -> Array[float]:
	var metadata := native_motion_metadata(model_entry, motion)
	if metadata.is_empty(): return []
	if metadata.has("art_impacts"): return metadata["art_impacts"]
	var entry := int(metadata["entry"])
	var values: PackedByteArray
	var ordinal: int = _native_motion_ordinals[entry]
	if _motion_parameter_offsets.has(ordinal):
		_motion_parameter_file.seek(_motion_parameter_offsets[ordinal] + 96)
		values = _motion_parameter_file.get_buffer(96)
	elif true_length(entry) >= 256:
		values = _pak.read_at(_pak.entry_offset(entry) + 160, 96)
	if values.size() != 96: return []
	var markers: Array[float] = []
	for i in 24:
		var value := values.decode_float(i * 4)
		if not is_finite(value): return []
		if value <= 0:
			metadata["art_impacts"] = markers
			return markers
		markers.append(value)
	return [] # No terminating marker inside the owned descriptor.

## Source811084C: 256-byte MHP1 header, then u32 ordinal/u16 retained field
## and 192 parameter bytes replacing descriptor64..255. Last ordinal wins.
func _index_motion_parameters() -> void:
	_motion_parameters_ready = true
	var directory: String = _pak.requested_path.get_base_dir()
	var parameter_path: String = Pak.resolve(directory.path_join("motions.pak"))
	if not FileAccess.file_exists(parameter_path):
		return # Native missing optional parameter file leaves model descriptors.
	_motion_parameter_file = FileAccess.open(parameter_path, FileAccess.READ)
	if _motion_parameter_file == null:
		native_motion_problem = "native Motions.pak cannot be opened"
		return
	var header := _motion_parameter_file.get_buffer(256)
	if header.size() != 256 or header.slice(0, 3).get_string_from_ascii() != "MHP" or header[3] != 1:
		native_motion_problem = "native Motions.pak header/layout is unavailable"
		return
	var count := header.decode_u32(4)
	if count > (_motion_parameter_file.get_length() - 256) / 198:
		native_motion_problem = "native Motions.pak parameter records are truncated"
		return
	for _record in count:
		var ordinal := _motion_parameter_file.get_32()
		_motion_parameter_file.get_16()
		var offset := _motion_parameter_file.get_position()
		_motion_parameter_offsets[ordinal] = offset
		_motion_parameter_file.seek(offset + 192)


## The single exclusion predicate for the whole phase: false when this
## entry has no kind-scoped magic offset, is too short to reach it, or
## the u32 there is not MAGIC. INVALID_MODEL (index 0) and INVALID_MOTION
## (index 1572) are rejected by this same check, not by an index list or
## a size cutoff (the phase-03 research notes Pitfall 9 -- the exclusion set must fall
## out of the walker's own logic, never be hardcoded).
func magic_ok(entry: int) -> bool:
	var off := magic_offset(entry)
	if off == -1:
		return false
	var length := true_length(entry)
	if length < off + 4:
		return false
	var r := _pak.read_at(_pak.entry_offset(entry) + off, 4)
	if r.size() < 4:
		return false
	return r.decode_u32(0) == MAGIC

## Populated by the most recent walk() call: {h1_confirmed: bool,
## objects: int, h1_bytes: int, object_lengths: Array[int], consumed: int,
## stop_reason: String, stop_tag: int, stop_off: int}. object_lengths
## holds each object's own H1-declared byte length, in emission order --
## the per-model-varying declared fact grnwalk.gd folds into the triples
## md5 so entries with an identical tag-structure prefix still hash
## differently (the 03-01 write-up, Task 2, discrimination requirement).
## Single-threaded use only -- Models carries no concurrency contract, so
## do not call walk() for two entries concurrently and expect both
## results to be held at once.
var last_walk_meta: Dictionary = {}

## (tag, offset, length) triples across every top-level object in the
## entry, entry-relative offsets, advancing strictly by each tag's
## declared size from TAG_SIZES -- never by scanning for the next
## tag-shaped byte pattern. Empty for an entry that fails magic_ok().
##
## Within one object, the inner walk stops on the terminator, on a tag
## absent from TAG_SIZES (recorded in last_walk_meta as
## stop_reason=unknown-tag with stop_tag/stop_off), on a read that would
## pass the buffer end, or on WALK_BUDGET.
##
## H1 (stated before measuring, plan 03-01 Task 2): the u32 at +0x14
## inside an object's 0xCA5E0000 root chunk is that object's byte length,
## measured from the root chunk's own start.
## [Corrected during Task 2 execution] the phase-03 research notes's "+0x14" is one u32
## word off: a raw census of the root chunk's own bytes (see the 03-01 write-up)
## found the size-like field at root_off + 0x10, not root_off + 0x14 (which
## reads 0 in every sample). Confirmed against three independent entries by
## checking true_length(entry) - magic_offset(entry): BAT.GRN 35220, GLAD_SA5_
## SHOULDER.GRN 38188, GLADIATOR.GRN 185584 -- each an exact match to the u32
## at root_off + 0x10 and nowhere else in the root chunk. The code below uses
## the measured offset (+0x10); the doc comment keeps "+0x14" in its own name
## only because that is what H1's hypothesis statement (and the plan text) call
## it -- the constant itself is not re-literal'd, see H1_LEN_OFF below.
## On a clean terminator this
## is tested by jumping root_off + h1_len and checking whether MAGIC
## lands there (another object follows, so the walk continues into it)
## or the jump lands exactly on true_length(entry) (this was the last
## object, and the whole entry is now accounted for). Either outcome
## keeps last_walk_meta.h1_confirmed true; any other outcome -- the
## predicted position is neither the next object's root nor the entry's
## end -- refutes H1 for this entry and stops rather than guessing a
## replacement length.
func walk(entry: int) -> Array[Dictionary]:
	var triples: Array[Dictionary] = []
	var object_lengths: Array[int] = []
	last_walk_meta = {
		"h1_confirmed": false, "objects": 0, "h1_bytes": 0,
		"object_lengths": object_lengths, "consumed": 0,
		"stop_reason": "", "stop_tag": 0, "stop_off": 0,
	}
	if not magic_ok(entry):
		return triples
	var length := true_length(entry)
	var buf := _pak.read_at(_pak.entry_offset(entry), length)
	var pos := magic_offset(entry)
	last_walk_meta["consumed"] = pos
	var objects := 0
	var h1_total := 0
	var confirmed := true
	while pos + 4 <= buf.size() and buf.decode_u32(pos) == MAGIC:
		var root_off := pos
		var h1_len := 0
		if root_off + H1_LEN_OFF + 4 <= buf.size():
			h1_len = buf.decode_u32(root_off + H1_LEN_OFF)
		var terminated := false
		while pos + 4 <= buf.size():
			if triples.size() >= WALK_BUDGET:
				last_walk_meta["stop_reason"] = "budget"
				confirmed = false
				break
			var tag := buf.decode_u32(pos)
			if tag == TERMINATOR:
				terminated = true
				break
			if not TAG_SIZES.has(tag):
				last_walk_meta["stop_reason"] = "unknown-tag"
				last_walk_meta["stop_tag"] = tag
				last_walk_meta["stop_off"] = pos
				confirmed = false
				push_error("Models: entry %d unknown tag 0x%08x at offset %d" % [entry, tag, pos])
				break
			var size: int = TAG_SIZES[tag]
			if pos + size > buf.size():
				last_walk_meta["stop_reason"] = "truncated"
				confirmed = false
				break
			triples.append({"tag": tag, "off": pos, "len": size})
			pos += size
		if not terminated:
			last_walk_meta["consumed"] = pos
			break
		objects += 1
		h1_total += h1_len
		object_lengths.append(h1_len)
		var predicted := root_off + h1_len
		if predicted == length:
			last_walk_meta["consumed"] = predicted
			last_walk_meta["stop_reason"] = "end-of-entry"
			break
		if predicted + 4 <= buf.size() and buf.decode_u32(predicted) == MAGIC:
			pos = predicted
			last_walk_meta["consumed"] = predicted
			continue
		confirmed = false
		last_walk_meta["stop_reason"] = "h1-mismatch"
		last_walk_meta["stop_off"] = predicted
		last_walk_meta["consumed"] = pos  # last verified position; the failed guess is not counted as consumed
		break
	last_walk_meta["h1_confirmed"] = confirmed and objects > 0
	last_walk_meta["objects"] = objects
	last_walk_meta["h1_bytes"] = h1_total
	return triples

# ---------------------------------------------------------------------
# Geometry decode (Plan 05).
#
# CORRECTION to every earlier document that calls the post-terminator
# region "the untagged bulk region": it is not untagged. It opens with a
# flat node directory, and every node carries a 0xCA5E____ tag -- the same
# tag space the chunk stream uses. Nothing below scans for a byte pattern;
# geometry is found by tag through that directory.
#
#   SECTION_OFF_MESH + 0                    u32 numNodes
#   SECTION_OFF_MESH + DIR_OFF + j*12       {u32 tag, u32 rel, u32 children}
#   a node's payload starts at SECTION_OFF_MESH + rel
#
# SECTION_OFF_MESH was solved against the oracle
# (analysis/tools/granny_oracle -> granny2 2.7.0.30, which reports each GR2
# mesh's first vertex), not guessed. For GLADIATOR.GRN the oracle's three
# first-vertex float triples -- (0.913,-0.150,68.470), (-0.916,2.864,69.745)
# and (-4.380,-0.136,38.286) -- each occur exactly ONCE in the entry's
# 186842 bytes, at 22066, 99622 and 124734. The three MeshVertices nodes
# declare rel 20432, 97988 and 123100. The differences are 1634, 1634 and
# 1634: one base, three independent confirmations, on a test that could
# have disagreed three ways and did not.
#
# Two index spaces, one Godot index space. A MeshTriangles record is 24
# bytes of six int32 {a,b,c, na,nb,nc}: three POSITION indices then three
# NORMAL indices. Godot's add_surface_from_arrays takes a single index
# space, so mesh_arrays() de-interleaves -- each distinct (position,normal)
# pair becomes one Godot vertex. Face counts are not stored in the node;
# they are derived from the gap to the next node with a strictly larger
# rel, and that derivation is what the oracle check below validates.
## Byte offset of the flat directory from its section start (the u32 node count).
const DIR_OFF := 16
const NODE_STRIDE := 12
## Ceiling on the declared node count, applied before the count is used to
## size anything -- the same posture Mixed.sprite() takes with its declared
## tile count. GLADIATOR.GRN, the largest entry sampled, declares 1271.
const MAX_NODES := 1 << 20
const TAG_MESH := 0xCA5E0601
const TAG_MESH_VERTICES := 0xCA5E0801
const TAG_MESH_NORMALS := 0xCA5E0802
const TAG_MESH_TRIANGLES := 0xCA5E0901
## MeshField holds one vertex-attribute channel: a u32 component count
## (measured = 3 for every field in GLADIATOR.GRN) then that many float32
## per entry. Texture coordinates are the first two components.
const TAG_MESH_FIELD := 0xCA5E0803
## Root of the RenderPass tree, which is where the per-CORNER UV indices
## live. They are NOT in the face record: that carries position and normal
## indices only, which is why a UV split cannot be derived from faces alone.
const TAG_FORM_MESH := 0xCA5E0C03
const TAG_MODEL_SECTION := 0xCA5E0E01
## 3x float32 per position and per normal; 6x int32 per face.
const VEC3_STRIDE := 12
const TRI_STRIDE := 24
## Bytes per MeshField entry (3x float32) and per RenderPass face-UV record
## ({int32 faceIndex, int32 uvA, int32 uvB, int32 uvC}). Each MeshField also
## carries a 4-byte component-count header ahead of its entries.
const UV_FIELD_STRIDE := 12
const UV_FIELD_HEADER := 4
const UV_RECORD_STRIDE := 16
## Granny-stored axes to Godot's. Columns are the images of the stored basis
## vectors: x -> +X, y -> -Z, z -> +Y. Determinant +1, so no mirroring.
## See coordinate_basis() for how this was derived from per-mesh bounding
## boxes rather than picked to make the render look upright.
const GRN_TO_GODOT := Basis(Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0))

## Set by the most recent coordinate_basis() call: true when the basis has
## been established with confidence, NOT when it was found as literal bytes.
##
## The original meaning was the literal one -- "nine consecutive orthonormal
## float32 were found in the file" -- and it was always false, because an
## exhaustive scan of the header and node directory returns zero hits: this
## format does not store its basis. Plan 06 replaced the scan with a basis
## DERIVED from measured per-mesh bounding boxes and corroborated against two
## independent oracles to four decimals (findings row 495), and redefined
## `located` accordingly. Consumers printing `basis=located` are asserting
## "derived and corroborated", not "read from the file".
##
## Single-threaded use only, exactly like last_walk_meta.
var last_basis_located := false

## First entry whose name matches, comparing case-insensitively and adding
## the .GRN suffix when the caller omitted it; -1 when nothing matches.
## This is the ONLY way a caller-supplied model name is resolved: the string
## is compared against the pak's own 64-byte name fields and never joined
## into a path or handed to FileAccess, so an operator-supplied name cannot
## reach the filesystem.
func index_of(name: String) -> int:
	return _find_named(name, false)

func _find_named(name: String, motion_only: bool) -> int:
	var want := name.strip_edges().to_upper()
	if want == "":
		return -1
	if not want.ends_with(".GRN"):
		want += ".GRN"
	var lookup := _first_motion_named if motion_only else _first_named
	if lookup.has(want):
		return lookup[want]
	var end := _pak.count()
	while _name_cursor < end:
		var i := _name_cursor
		_name_cursor += 1
		var key := entry_name(i).to_upper()
		if key.is_empty():
			continue
		if not _first_named.has(key):
			_first_named[key] = i
		var motion := kind_of(i) == KIND_MOTION
		if motion and not _first_motion_named.has(key):
			_first_motion_named[key] = i
		if key == want and (not motion_only or motion):
			return i
	return -1

## Flat node directory of one entry, or [] when the declared count or the
## implied directory extent does not fit the entry's real bytes. Every node
## must carry a 0xCA5E____ tag; one that does not means this is not a
## directory and the whole read is abandoned rather than partially trusted.
func _directory(buf: PackedByteArray) -> Array[Dictionary]:
	return _directory_sec(buf, _mesh_section)

## Payload byte length of node j: the gap to the next node with a strictly
## larger rel, or to the end of the section for the last one. Nodes that
## share a rel (a Mesh and its first child both point at the same bytes)
## are skipped rather than yielding a zero-length span.
func _span(dir: Array[Dictionary], j: int, buf_size: int) -> int:
	return _span_sec(dir, j, buf_size, _mesh_section)

## DIRECT children of node j -- one level only. _child_with_tag() searches
## the whole subtree, which is right for finding a uniquely-tagged array but
## wrong for walking ModelSection > Model > RenderPassSection > RenderPass,
## where the same tag recurs at several depths. "children" is the count of
## ALL descendants, so a direct child is reached by skipping the previous
## child's entire subtree.
func _direct_children(dir: Array[Dictionary], j: int) -> Array[int]:
	var out: Array[int] = []
	var last: int = mini(j + 1 + int(dir[j]["children"]), dir.size())
	var k := j + 1
	while k < last:
		out.append(k)
		k += 1 + int(dir[k]["children"])
	return out

## First child of node j (exclusive of j itself, within its declared
## children run) carrying `tag`, or -1.
func _child_with_tag(dir: Array[Dictionary], j: int, tag: int) -> int:
	var last: int = mini(j + 1 + int(dir[j]["children"]), dir.size())
	for k in range(j + 1, last):
		if dir[k]["tag"] == tag:
			return k
	return -1

## Typed arrays for every Mesh in the entry, concatenated into one surface:
##   positions PackedVector3Array, normals PackedVector3Array,
##   uvs PackedVector2Array, indices PackedInt32Array,
##   vertex_count, triangle_count, index_max, meshes,
##   source_positions, source_normals  (the two GRN index spaces' sizes)
## Empty Dictionary plus push_error on any malformed input.
##
## Every declared count is re-validated against the entry's real remaining
## bytes before it sizes an array or indexes into the buffer, and every
## triangle index is checked against the array it indexes before use --
## an index at or above its array's count aborts the whole decode instead
## of being clamped, because a clamped index renders a quietly wrong mesh
## and this phase exists to be able to see wrongness.
##
## ~~uvs is currently always empty: the per-vertex texture coordinates have
## not been located in the file yet.~~ STALE -- it predates the RenderPass
## work below. UVs are real: one per vertex on every creature mesh sampled
## (GLADIATOR 1195/1195, WOLF 571/571, BEAR 573/573, WALDELFE_DARK 1656/1656,
## NOBLE_FEM 1449/1449, SOLDIER 1656/1656). `uv_complete` still suppresses the
## array all-or-nothing when a corner goes unclaimed, because a partly
## resolved UV array textures as a smear that still looks like geometry.
##
## texture_names() reads WHICH images the file names, material_groups() reads
## which draw batch wants each of them, and
## Sacred.TextureFormat.find_model_texture() resolves a name to a texture.pak
## id. ModelView builds one surface per group. See checks/skin_check.gd.
## Per-mesh UV entry byte offsets, from every MeshField in the mesh subtree
## concatenated in directory order. A mesh may carry more than one field
## (GLADIATOR mesh 0 carries two, 2322 + 896 entries), and the RenderPass
## indices address that concatenation, so they are NOT read independently.
func _uv_field_offsets(buf: PackedByteArray, dir: Array[Dictionary], j: int) -> Array[int]:
	var out: Array[int] = []
	var last: int = mini(j + 1 + int(dir[j]["children"]), dir.size())
	for k in range(j + 1, last):
		if dir[k]["tag"] != TAG_MESH_FIELD:
			continue
		var off := _mesh_section + int(dir[k]["rel"])
		var n := (_span(dir, k, buf.size()) - UV_FIELD_HEADER) / UV_FIELD_STRIDE
		if n <= 0 or off + UV_FIELD_HEADER + n * UV_FIELD_STRIDE > buf.size():
			continue
		for i in n:
			out.append(off + UV_FIELD_HEADER + i * UV_FIELD_STRIDE)
	return out

## face_uv[mesh][face] = PackedInt32Array([uvA, uvB, uvC]), or an empty array
## for a face no RenderPass claimed. Walks
## ModelSection > Model > RenderPassSection > RenderPass, whose leaf child
## holds {int32 count} then count x {int32 faceIndex, int32 uvA/B/C}.
##
## A RenderPass names a FormMesh SLOT, not a mesh: its first int32 indexes
## the FormMesh list, whose own first int32 is a 1-based mesh ordinal. The
## two are joined through that map rather than assumed equal, because for
## GLADIATOR they are not -- the map is [2, 0, 1].
func _face_uv_indices(buf: PackedByteArray, dir: Array[Dictionary], face_counts: Array[int]) -> Array:
	var face_uv := []
	for n in face_counts:
		var per_mesh := []
		per_mesh.resize(n)
		face_uv.append(per_mesh)
	var form_map: Array[int] = []
	for j in dir.size():
		if dir[j]["tag"] != TAG_FORM_MESH:
			continue
		var o := _mesh_section + int(dir[j]["rel"])
		form_map.append(-1 if o + 4 > buf.size() else buf.decode_s32(o) - 1)
	for j in dir.size():
		if dir[j]["tag"] != TAG_MODEL_SECTION:
			continue
		for model in _direct_children(dir, j):
			for pass_sec in _direct_children(dir, model):
				for rp in _direct_children(dir, pass_sec):
					var ro := _mesh_section + int(dir[rp]["rel"])
					if ro + 4 > buf.size():
						continue
					var slot := buf.decode_s32(ro)
					if slot < 0 or slot >= form_map.size():
						continue
					var mi := form_map[slot]
					if mi < 0 or mi >= face_counts.size():
						continue
					for leaf in _direct_children(dir, rp):
						if int(dir[leaf]["children"]) > 0:
							continue
						var off := _mesh_section + int(dir[leaf]["rel"])
						if off + 4 > buf.size():
							continue
						var count := buf.decode_s32(off)
						# A block claiming more faces than the mesh has is not
						# a face-UV block; skipping beats trusting it.
						if count <= 0 or count > face_counts[mi]:
							continue
						if off + 4 + count * UV_RECORD_STRIDE > buf.size():
							continue
						for i in count:
							var r := off + 4 + i * UV_RECORD_STRIDE
							var fi := buf.decode_s32(r)
							if fi < 0 or fi >= face_counts[mi]:
								continue
							face_uv[mi][fi] = PackedInt32Array([
								buf.decode_s32(r + 4), buf.decode_s32(r + 8), buf.decode_s32(r + 12)])
	return face_uv

## Decoded per-entry tables are pure reads of the immutable archive. Every
## rig of the same model (ten rabbits in one sector) used to re-decode them;
## the memo keeps one decode and hands each caller its own copy.
var _memo: Dictionary[String, Dictionary] = {}

func _cached(kind: String, entry: int, decode: Callable) -> Variant:
	var table: Dictionary = _memo.get(kind, {})
	if not table.has(entry):
		table[entry] = decode.call(entry)
		_memo[kind] = table
	var value: Variant = table[entry]
	return value.duplicate(true) if value is Array or value is Dictionary \
		else (value.duplicate() if typeof(value) >= TYPE_PACKED_BYTE_ARRAY else value)

func mesh_arrays(entry: int) -> Dictionary:
	return _cached("mesh_arrays", entry, _decode_mesh_arrays)

func material_names(entry: int) -> PackedStringArray:
	return _cached("material_names", entry, _decode_material_names)

func bones(entry: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	out.assign(_cached("bones", entry, _decode_bones))
	return out

func bind_poses(entry: int) -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	out.assign(_cached("bind_poses", entry, _decode_bind_poses))
	return out

func has_mesh_weights(entry: int) -> bool:
	return _cached("has_mesh_weights", entry, _decode_has_mesh_weights)

func mesh_weights(entry: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	out.assign(_cached("mesh_weights", entry, _decode_mesh_weights))
	return out

func texture_names(entry: int) -> PackedStringArray:
	return _cached("texture_names", entry, _decode_texture_names)

func material_textures(entry: int) -> PackedInt32Array:
	return _cached("material_textures", entry, _decode_material_textures)

func group_submesh(entry: int) -> PackedInt32Array:
	return _cached("group_submesh", entry, _decode_group_submesh)

func material_groups(entry: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	out.assign(_cached("material_groups", entry, _decode_material_groups))
	return out

func _decode_mesh_arrays(entry: int) -> Dictionary:
	var length := true_length(entry)
	if length <= 0:
		push_error("Models.mesh_arrays: entry %d has no derivable length" % entry)
		return {}
	if not magic_ok(entry):
		push_error("Models.mesh_arrays: entry %d is not a walkable mesh entry" % entry)
		return {}
	var buf := _pak.read_at(_pak.entry_offset(entry), length)
	if buf.size() < length:
		push_error("Models.mesh_arrays: entry %d short read (%d of %d)" % [entry, buf.size(), length])
		return {}
	var dir := _directory(buf)
	if dir.is_empty():
		push_error("Models.mesh_arrays: entry %d has no readable node directory" % entry)
		return {}

	var positions := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	# Per Godot vertex, which source position it came from and which Mesh
	# node produced it. mesh_weights() keys its per-vertex weight records on
	# the SOURCE position index, and each Mesh node has its own mesh-local
	# bone index space, so a skinned build needs both to route a weight to a
	# Godot vertex. They are emitted here, in the de-interleave loop that
	# already knows the answer, rather than reconstructed by a second walk
	# that could disagree with this one.
	var vertex_source := PackedInt32Array()
	var vertex_mesh := PackedInt32Array()
	var meshes := 0
	var src_pos := 0
	var src_nrm := 0
	var index_max := -1
	var uv_complete := true

	# Two passes. The RenderPass tree addresses meshes by ordinal, so the
	# ordinals have to exist before any UV can be resolved -- which means
	# the mesh list is settled first, using exactly the same accept/reject
	# test the de-interleave below uses, so the two orderings cannot drift.
	var mesh_nodes: Array[int] = []
	var face_counts: Array[int] = []
	for j in dir.size():
		if dir[j]["tag"] != TAG_MESH:
			continue
		var tj0 := _child_with_tag(dir, j, TAG_MESH_TRIANGLES)
		if _child_with_tag(dir, j, TAG_MESH_VERTICES) == -1 \
				or _child_with_tag(dir, j, TAG_MESH_NORMALS) == -1 or tj0 == -1:
			continue
		mesh_nodes.append(j)
		face_counts.append(maxi(0, _span(dir, tj0, buf.size()) / TRI_STRIDE))
	var face_uv := _face_uv_indices(buf, dir, face_counts)

	for mo in mesh_nodes.size():
		var j := mesh_nodes[mo]
		var uv_offsets := _uv_field_offsets(buf, dir, j)
		var vj := _child_with_tag(dir, j, TAG_MESH_VERTICES)
		var nj := _child_with_tag(dir, j, TAG_MESH_NORMALS)
		var tj := _child_with_tag(dir, j, TAG_MESH_TRIANGLES)
		if vj == -1 or nj == -1 or tj == -1:
			continue

		var v_off := _mesh_section + int(dir[vj]["rel"])
		var n_off := _mesh_section + int(dir[nj]["rel"])
		var t_off := _mesh_section + int(dir[tj]["rel"])
		var v_len := _span(dir, vj, buf.size())
		var n_len := _span(dir, nj, buf.size())
		var t_len := _span(dir, tj, buf.size())
		if v_len <= 0 or n_len <= 0 or t_len <= 0:
			push_error("Models.mesh_arrays: entry %d mesh at node %d has a non-positive span" % [entry, j])
			return {}
		# A span that is not a whole number of records means the stride is
		# wrong or the span was mis-derived. Integer division would drop the
		# remainder and hand back a truncated-but-plausible mesh -- exactly the
		# quietly-wrong result this decoder refuses everywhere else.
		# mesh_weights() already demands zero slack for the structurally
		# identical case; demand it here too.
		if v_len % VEC3_STRIDE != 0 or n_len % VEC3_STRIDE != 0 \
				or t_len % TRI_STRIDE != 0:
			push_error("Models.mesh_arrays: entry %d mesh at node %d has a misaligned span (v=%d n=%d t=%d against strides %d/%d/%d)" % [
				entry, j, v_len, n_len, t_len, VEC3_STRIDE, VEC3_STRIDE, TRI_STRIDE])
			return {}
		var n_pos := v_len / VEC3_STRIDE
		var n_nrm := n_len / VEC3_STRIDE
		var n_face := t_len / TRI_STRIDE
		if n_pos <= 0 or n_nrm <= 0 or n_face <= 0:
			push_error("Models.mesh_arrays: entry %d mesh at node %d resolves to zero geometry" % [entry, j])
			return {}
		# Declared extents re-checked against the buffer that actually exists.
		if v_off < 0 or v_off + n_pos * VEC3_STRIDE > buf.size() \
				or n_off < 0 or n_off + n_nrm * VEC3_STRIDE > buf.size() \
				or t_off < 0 or t_off + n_face * TRI_STRIDE > buf.size():
			push_error("Models.mesh_arrays: entry %d mesh at node %d runs past the entry" % [entry, j])
			return {}

		# De-interleave the three GRN index spaces into Godot's one.
		#
		# The key is the position INDEX plus the normal and UV BIT PATTERNS.
		# Index-space keying was measured and is wrong: it splits far too
		# much (3755 vertices against granny's 1196) because the normal and
		# UV arrays store the same value at many indices. Welding those two
		# by value reproduces granny per mesh (609 and 307 exactly, 279
		# against 280 on the head). Position stays keyed by INDEX, not by
		# value, so that two vertices that merely sit at the same point are
		# never merged -- their bone weights are keyed on the position index
		# and need not agree. Measured to cost nothing here: both keys give
		# 609/279/307.
		var pos_src := buf.slice(v_off, v_off + n_pos * VEC3_STRIDE).to_vector3_array()
		var nrm_src := buf.slice(n_off, n_off + n_nrm * VEC3_STRIDE).to_vector3_array()
		var tris := buf.slice(t_off, t_off + n_face * TRI_STRIDE).to_int32_array()
		# Weld ids stand in for bit patterns in the key: every normal (and,
		# lazily, every UV entry) maps to the first index carrying its exact
		# bits, so two ids are equal exactly when the bit patterns are.
		var nrm_bits := buf.slice(n_off, n_off + n_nrm * VEC3_STRIDE).to_int32_array()
		var nrm_id := PackedInt32Array()
		nrm_id.resize(n_nrm)
		var nrm_seen := {}
		for q in n_nrm:
			var bits := Vector3i(nrm_bits[q * 3], nrm_bits[q * 3 + 1], nrm_bits[q * 3 + 2])
			var id: int = nrm_seen.get(bits, q)
			if id == q:
				nrm_seen[bits] = q
			nrm_id[q] = id
		var uv_id := PackedInt32Array()
		uv_id.resize(uv_offsets.size())
		uv_id.fill(-1)
		var uv_seen := {}
		var tuple_to_vertex := {}
		for fi in n_face:
			var ro := fi * 6
			var fuv: PackedInt32Array = face_uv[mo][fi] if face_uv[mo][fi] != null else PackedInt32Array()
			for corner in 3:
				var p := tris[ro + corner]
				var q := tris[ro + 3 + corner]
				if p < 0 or p >= n_pos or q < 0 or q >= n_nrm:
					push_error("Models.mesh_arrays: entry %d face %d references position %d of %d / normal %d of %d" % [entry, fi, p, n_pos, q, n_nrm])
					return {}
				# -1 marks "this corner has no UV". It is a distinct key
				# value, so an unclaimed corner never silently welds onto a
				# textured one; it also trips uv_complete, which suppresses
				# the whole UV array rather than shipping a zero-filled one.
				var uo := -1
				var uid := -1
				if fuv.size() == 3 and fuv[corner] >= 0 and fuv[corner] < uv_offsets.size():
					var u := fuv[corner]
					uo = uv_offsets[u]
					uid = uv_id[u]
					if uid < 0:
						var ubits := Vector2i(buf.decode_s32(uo), buf.decode_s32(uo + 4))
						uid = uv_seen.get(ubits, u)
						if uid == u:
							uv_seen[ubits] = u
						uv_id[u] = uid
				else:
					uv_complete = false
				var key := Vector3i(p, nrm_id[q], uid)
				var vi: int = tuple_to_vertex.get(key, -1)
				if vi == -1:
					vi = positions.size()
					tuple_to_vertex[key] = vi
					positions.append(pos_src[p])
					normals.append(nrm_src[q])
					uvs.append(Vector2(0.0, 0.0) if uo < 0 else Vector2(buf.decode_float(uo), buf.decode_float(uo + 4)))
					vertex_source.append(p)
					vertex_mesh.append(meshes)
				indices.append(vi)
				index_max = maxi(index_max, vi)
		meshes += 1
		src_pos += n_pos
		src_nrm += n_nrm

	if meshes == 0 or positions.is_empty() or indices.is_empty():
		push_error("Models.mesh_arrays: entry %d contains no decodable mesh" % entry)
		return {}
	# All-or-nothing: a partly-resolved UV array is worse than none, because
	# the zero-filled corners would texture as a smear that still looks like
	# geometry. Callers test uvs.is_empty().
	if not uv_complete:
		uvs = PackedVector2Array()
	return {
		"positions": positions, "normals": normals, "uvs": uvs, "indices": indices,
		"vertex_count": positions.size(), "triangle_count": indices.size() / 3,
		"index_max": index_max, "meshes": meshes,
		"source_positions": src_pos, "source_normals": src_nrm,
		"vertex_source": vertex_source, "vertex_mesh": vertex_mesh,
	}

## The one matrix converting Granny's stored coordinate system to Godot's.
##
## DERIVED FROM MEASUREMENT, not chosen because the render improved. An
## earlier revision scanned the header and node directory for nine
## consecutive orthonormal float32 and found ZERO hits, so the file does not
## carry the matrix as data and it has to be established from the geometry.
##
## Derivation. An external render of GLADIATOR.GRN reports per-mesh bounding
## boxes that climb foot-to-crown along ITS up axis: legs [-4.0335, 44.1928],
## body [32.3761, 71.5712], head [61.9141, 77.8393], feet at ~0. Computing
## the same three boxes from OUR decode reproduces those intervals on our
## STORED COMPONENT 2 (legs [-4.03, 44.20], body [32.38, 71.58], head
## [61.91, 77.84]) and on neither other component. So stored component 2 is
## up, and the mapping is (X, Y, Z) = (x, z, y).
##
## That mapping alone is a reflection (determinant -1), which would silently
## mirror the model. The determinant +1 member of the pair is the -90 degree
## rotation about X, (x, y, z) -> (x, z, -y), and it is the one used, because
## a retail asset is not stored mirrored. Handedness is NOT claimed as
## verified: the shoulder-pad oracle that was meant to settle it is its own
## Y-mirror and therefore cannot fail, so it settles nothing. What remains
## unfixed by the bbox evidence is one rotation about the up axis -- the
## facing direction. That is a separate question from handedness.
func coordinate_basis(_entry: int) -> Basis:
	last_basis_located = true
	return GRN_TO_GODOT

# ---------------------------------------------------------------------
# Skeleton decode (Plan 06).
#
# Found through the SAME flat node directory the geometry uses -- nothing
# below scans for a byte pattern:
#
#   0xCA5E0507 SkeletonSection   numTotalChildren = bones + 2
#   0xCA5E0508 BoneSection       numTotalChildren = bone count, EXACTLY
#   0xCA5E0506 Bone              one node per bone, 68 bytes, rel step 68
#
# The BoneSection and its first Bone share a rel, so the bone block starts
# at the BoneSection's own rel and runs bone_count * BONE_STRIDE bytes.
# Measured on BAT.GRN (38 bones), GLAD_SA5_SHOULDER.GRN (75) and
# GLADIATOR.GRN (68): in all three the Bone node count equals the
# BoneSection's declared numTotalChildren and every consecutive rel delta is
# exactly 68, with no exceptions.
#
# A Bone record is 68 bytes:
#   +0  int32   parent index
#   +4  3x f32  local translation
#   +16 4x f32  local rotation quaternion, stored x,y,z,w
#   +32 9x f32  local scale-shear 3x3
#
# That layout is not asserted from plausibility, it is the phase where the
# quaternion test passes and the only such phase. Across all 181 bones of
# the three sampled entries, the quaternion is unit length to within 1e-3 at
# offset +16 and at NO other phase tried: shifting the record base by -8,
# -4, +4 or +8 bytes fails 33-38 of 38, 68-75 of 75 and 68 of 68
# respectively. The test can fail, and it does, everywhere except here.
#
# ROOT CONVENTION, measured and not assumed: the root bone's parent field
# holds its OWN index (0), not -1. Exactly one such bone exists per entry
# and it is always index 0, and no bone anywhere in the corpus has a parent
# index greater than its own -- so the file order is already topological.
# The caller still sorts rather than trusting that, because "already sorted"
# is a property of three sampled entries, not a guarantee of the format.
#
# NOT STORED: an inverse-world (bind) matrix. The bone block ends exactly
# where the next directory node begins in all three entries (gap 0), and
# nothing of size bone_count * 64 exists nearby. bind_poses() therefore
# COMPOSES the world bind transform from the stored local chain. See its
# doc comment for what that costs the rest-equals-bind assertion.
const TAG_SKELETON_SECTION := 0xCA5E0507
const TAG_BONE_SECTION := 0xCA5E0508
const TAG_BONE := 0xCA5E0506
const TAG_MESH_WEIGHTS := 0xCA5E0702
const TAG_FORM_MESH_BONE_SECTION := 0xCA5E0C09
const TAG_FORM_MESH_BONE := 0xCA5E0C0A
const BONE_STRIDE := 68
## Unit-length tolerance for the stored rotation quaternion. Deliberately
## loose: it is a layout discriminator, not a precision claim, and the
## control above shows a wrong phase misses it by far more than this.
const BONE_QUAT_EPS := 0.001
## Ceiling applied to the declared bone count BEFORE it sizes anything, the
## same posture MAX_NODES takes. The largest entry sampled declares 75.
const MAX_BONES := 1 << 16
## Keep ordinary streams compact; wider owned streams use Godot's eight-slot flag.
const WEIGHT_SLOTS := 4
const MAX_WEIGHT_SLOTS := 8

# ---------------------------------------------------------------------
# Bone-name chain (05-10, R1.4/R1.5, discharging 05-04's halt). 05-09
# independently reconfirmed this two-hop chain CONFIRMED on the mesh
# entry (the 05-09 write-up, findings row 603): FormBoneChannels[bone_i] -
# 1 selects a TransformChannel node; that node's FIRST direct child, if
# a DataExtensionReference, carries a 1-based DataExtensionIndex; that
# DataExtension's __ObjectName property resolves through the string
# table. BOTH -1s are load-bearing -- dropping either one is the exact
# bug that once resolved bone 0 to a light object (findings row 582).
# Reimplemented here in GDScript house style from this project's own
# analysis/tools/formats/grn_bonenames.py (not from any outside reader; D-21/D-23
# reserve that treatment for Iris1/AoM only).
## StringTable (0xCA5E0200) inside the SECTION_OFF_MESH node directory --
## a different node than the identically-tagged 12-byte fixed leaf
## walk() sees in the top-level header chain (TAG_SIZES); this constant
## scopes the name resolved below to that chain, not the header one.
const TAG_STRING_TABLE := 0xCA5E0200
## DataExtension family. TAG_DATA_EXTENSION (0xCA5E0F00, the extension
## node itself) is already declared below for is_animation()'s
## object-count heuristic -- reused here, not redeclared. 0xCA5E0F01 a
## property leaf whose OWN rel is a key textid; 0xCA5E0F05 the
## PropertySection container; 0xCA5E0F06 a ValueSection that shares its
## wrapping property's declared rel (the same zero-length-nested-leaf
## convention _span() already documents for BoneSection/Bone) and
## carries the value textid at its OWN rel + 4, not at the property's
## rel; 0xCA5E0F04 a DataExtensionReference whose payload is a 1-based
## DataExtensionIndex. Measured against real bytes (grn_bonenames.py
## data_extensions()): rel 16700 (F06) + 4 = 16704 resolves to string
## index 5, 'Omni03'.
const TAG_DATA_EXTENSION_PROPERTY := 0xCA5E0F01
const TAG_DATA_EXTENSION_PROPERTY_SECTION := 0xCA5E0F05
const TAG_DATA_EXTENSION_VALUE_SECTION := 0xCA5E0F06
const TAG_DATA_EXTENSION_REFERENCE := 0xCA5E0F04
## TransformChannel (0xCA5E0B00), hop 2's anchor, and FormBoneChannels
## (0xCA5E0C02), hop 1: a flat u32 array with NO header word (unlike
## StringTable/DataExtension, this node's whole payload IS the array),
## one 1-based TransformChannel index per bone.
const TAG_TRANSFORM_CHANNEL := 0xCA5E0B00
const TAG_FORM_BONE_CHANNELS := 0xCA5E0C02
## StringTable property key naming the resolved bone/object name.
const OBJECT_NAME_KEY := "__ObjectName"
## The DataExtension key a Texture node carries: the original authoring path
## of its image, e.g. "D:\\New_Sacred\\Gladiator\\...\\Gladiator_body.tga".
const FILE_NAME_KEY := "__FileName"
## Texture, and the TextureSection that holds them. A TextureSection's
## children come in fours -- an 0xCA5E0301 wrapper, an 0xCA5E0305, the
## Texture itself, then a DataExtensionReference at rel + 12 whose ref_raw
## indexes the extension list exactly as a bone's does. Measured on
## GLADIATOR.GRN: 24 children for 6 textures, stride 16 bytes.
const TAG_TEXTURE := 0xCA5E0303
const TAG_TEXTURE_SECTION := 0xCA5E0304

# REST_BIND_ULPS, REST_BIND_EPS, last_bind_maxmag / _ulp / _depth and
# f32_ulp() stood here. All were machinery for sizing the rest-equals-bind
# tolerance, and all went when that assertion was removed for being
# circular. The epsilon was honestly derived; the comparison it sized was
# vacuous, which makes the whole apparatus dead weight rather than a
# safeguard worth keeping for a future caller.

## Directory index of the BoneSection node, or -1. Requires the
## SkeletonSection to be present and the BoneSection to fall inside its
## declared children run, so a stray tag elsewhere in the file cannot be
## mistaken for the skeleton.
func _bone_section(dir: Array[Dictionary]) -> int:
	for j in dir.size():
		if dir[j]["tag"] != TAG_SKELETON_SECTION:
			continue
		var last: int = mini(j + 1 + int(dir[j]["children"]), dir.size())
		for k in range(j + 1, last):
			if dir[k]["tag"] == TAG_BONE_SECTION:
				return k
	return -1

## Contiguous raw bone bytes exactly as stored: parent indices, translations,
## rotations and scale-shears in file order, bone_count * BONE_STRIDE of
## them. Empty on any malformed input.
##
## This is what the `bones` parity fact line hashes. It is a byte-range read
## on both sides of the harness, so the Python side needs no second matrix
## decoder to agree with the Godot one (plan 03-04, Pitfall 8).
func bone_bytes(entry: int) -> PackedByteArray:
	var empty := PackedByteArray()
	var length := true_length(entry)
	if length <= 0 or not magic_ok(entry):
		return empty
	var buf := _pak.read_at(_pak.entry_offset(entry), length)
	if buf.size() < length:
		return empty
	var dir := _directory(buf)
	if dir.is_empty():
		return empty
	var bs := _bone_section(dir)
	if bs == -1:
		return empty
	var n := int(dir[bs]["children"])
	if n <= 0 or n > MAX_BONES:
		push_error("Models.bone_bytes: entry %d declares %d bones" % [entry, n])
		return empty
	var off := _mesh_section + int(dir[bs]["rel"])
	# The declared count is re-validated against the bytes that actually
	# remain before it sizes anything -- an over-large count returns empty
	# rather than allocating for it (threat T-03-14).
	if off < 0 or off + n * BONE_STRIDE > buf.size():
		push_error("Models.bone_bytes: entry %d bone block (%d bones at %d) runs past the entry (%d bytes)" % [
			entry, n, off, buf.size()])
		return empty
	return buf.slice(off, off + n * BONE_STRIDE)

## Single u32 payload word at node j's own rel, or -1 when the read would
## run past the entry. -1 is an unambiguous sentinel: decode_u32 never
## returns a negative value, so it cannot collide with a real payload.
func _node_u32(buf: PackedByteArray, dir: Array[Dictionary], j: int) -> int:
	var off := _mesh_section + int(dir[j]["rel"])
	if off < 0 or off + 4 > buf.size():
		return -1
	return buf.decode_u32(off)

## `strs[textid]`, or "" when textid is -1 (the _node_u32 sentinel) or out
## of range. "" also happens to be the genuine value of string index 0
## (StringTable's own empty-string entry), so this cannot distinguish
## "resolved to the empty string" from "did not resolve" -- callers below
## only ever compare the result against a specific key name or fold it
## into a name field where both cases already mean the honest-empty
## contract, so the ambiguity is harmless here.
func _resolve_textid(strs: PackedStringArray, textid: int) -> String:
	if textid < 0 or textid >= strs.size():
		return ""
	return strs[textid]

## StringTable (0xCA5E0200) decode: dword numEntries, dword unknown, then
## numEntries NUL-terminated strings. Index 0 (the empty string) is a
## valid, decodable result, not a sentinel for "missing". The declared
## count is re-validated against the node's derived span -- each string
## needs at least 1 byte (its own NUL) -- before it sizes anything, and
## a truncated string (no NUL before the span ends) refuses the whole
## table rather than returning a partial one. Empty plus push_error on
## any malformed input, the same posture bone_bytes() takes.
func strings(entry: int) -> PackedStringArray:
	var empty := PackedStringArray()
	var length := true_length(entry)
	if length <= 0 or not magic_ok(entry):
		return empty
	var buf := _pak.read_at(_pak.entry_offset(entry), length)
	if buf.size() < length:
		return empty
	var dir := _directory(buf)
	if dir.is_empty():
		return empty
	for j in dir.size():
		if dir[j]["tag"] != TAG_STRING_TABLE:
			continue
		var off := _mesh_section + int(dir[j]["rel"])
		if off < 0 or off + 8 > buf.size():
			push_error("Models.strings: entry %d string table header runs past the entry" % entry)
			return empty
		var n := buf.decode_u32(off)
		var span_bytes := _span(dir, j, buf.size())
		if n < 0 or 8 + n > span_bytes:
			push_error("Models.strings: entry %d string table declares %d entries against a %d-byte span" % [
				entry, n, span_bytes])
			return empty
		var out := PackedStringArray()
		var pos := off + 8
		var end := off + span_bytes
		for i in n:
			var e := pos
			while e < end and buf[e] != 0:
				e += 1
			if e >= end:
				push_error("Models.strings: entry %d string %d runs past the table's span" % [entry, i])
				return empty
			out.append(buf.slice(pos, e).get_string_from_ascii())
			pos = e + 1
		return out
	return empty

## One entry per 0xCA5E0F00 DataExtension node, in directory order --
## __ObjectName's resolved string when the extension carries that
## property, "" when it does not (an object without the key yields an
## empty string in place, the array is never shortened). Nesting is
## three levels deep, not a sibling triple (see TAG_DATA_EXTENSION_*
## constants' doc comment): DataExtension -> PropertySection (direct
## child) -> Property (direct child of the section) -> ValueSection
## (somewhere in the property's own descendant span) -> the value
## textid at the ValueSection's rel + 4.
func object_names(entry: int) -> PackedStringArray:
	return _extension_values(entry, OBJECT_NAME_KEY)


## The same DataExtension walk object_names() does, for an arbitrary property
## key. Split out unchanged so texture_names() can ask for __FileName without
## a second copy of the three-level nesting; object_names() is now a one-line
## call and its behaviour is identical.
func _extension_values(entry: int, want_key: String) -> PackedStringArray:
	var empty := PackedStringArray()
	var length := true_length(entry)
	if length <= 0 or not magic_ok(entry):
		return empty
	var buf := _pak.read_at(_pak.entry_offset(entry), length)
	if buf.size() < length:
		return empty
	var dir := _directory(buf)
	if dir.is_empty():
		return empty
	var strs := strings(entry)
	var out := PackedStringArray()
	for j in dir.size():
		if dir[j]["tag"] != TAG_DATA_EXTENSION:
			continue
		var name := ""
		for sk in _direct_children(dir, j):
			if dir[sk]["tag"] != TAG_DATA_EXTENSION_PROPERTY_SECTION:
				continue
			for kn in _direct_children(dir, sk):
				if dir[kn]["tag"] != TAG_DATA_EXTENSION_PROPERTY:
					continue
				var key := _resolve_textid(strs, _node_u32(buf, dir, kn))
				if key != want_key:
					continue
				var value_section := -1
				var last: int = mini(kn + 1 + int(dir[kn]["children"]), dir.size())
				for vk in range(kn + 1, last):
					if dir[vk]["tag"] == TAG_DATA_EXTENSION_VALUE_SECTION:
						value_section = vk
						break
				if value_section == -1:
					continue
				var voff := _mesh_section + int(dir[value_section]["rel"]) + 4
				if voff + 4 > buf.size():
					continue
				name = _resolve_textid(strs, buf.decode_u32(voff))
		out.append(name)
	return out

## Per MATERIAL index (material_textures() order), the material's own name,
## through the same DataExtension __ObjectName chain bone_names() uses: a
## 0xCA5E0D00 material node's direct DataExtensionReference child carries
## ref_raw; ref_raw - 1 indexes object_names(). "" wherever the chain does
## not resolve -- never a substitute (D-19). MEASURED on SERAPHIM.GRN: the
## six materials name themselves Angel_body / legs / Angel_Hair /
## Angel_head / shoes / Angel_arms -- the base-body vocabulary retail's
## garment-hiding rule matches against (row 1125; the outside sweep read
## the same table). Garment files name THEIR materials independently
## ("Material #450", "Blessed_armor", ...), so matching is always
## base-material-name against a slot table, never name equality.
func _decode_material_names(entry: int) -> PackedStringArray:
	var empty := PackedStringArray()
	var length := true_length(entry)
	if length <= 0 or not magic_ok(entry):
		return empty
	var buf := _pak.read_at(_pak.entry_offset(entry), length)
	if buf.size() < length:
		return empty
	var dir := _directory(buf)
	if dir.is_empty():
		return empty
	var names := object_names(entry)
	var out := PackedStringArray()
	for j in dir.size():
		if dir[j]["tag"] != TAG_MATERIAL:
			continue
		var nm := ""
		for k in _direct_children(dir, j):
			if dir[k]["tag"] != TAG_DATA_EXTENSION_REFERENCE:
				continue
			var ext: int = _node_u32(buf, dir, k) - 1
			if ext >= 0 and ext < names.size():
				nm = names[ext]
			break
		out.append(nm)
	return out


## Resolved bone name per bone in bones() order, through the two-hop
## chain documented on the tag constants above: FormBoneChannels[bone_i]
## - 1 selects a TransformChannel; its first direct child, if a
## DataExtensionReference, carries ref_raw; ref_raw - 1 indexes
## object_names(). An unresolvable bone (out-of-range hop, a
## TransformChannel whose first child is not a DataExtensionReference,
## or an object with no __ObjectName) yields "" -- nothing is
## substituted for it (D-19).
func bone_names(entry: int) -> PackedStringArray:
	var empty := PackedStringArray()
	var length := true_length(entry)
	if length <= 0 or not magic_ok(entry):
		return empty
	var buf := _pak.read_at(_pak.entry_offset(entry), length)
	if buf.size() < length:
		return empty
	var dir := _directory(buf)
	if dir.is_empty():
		return empty
	var bone_count := bone_bytes(entry).size() / BONE_STRIDE
	if bone_count <= 0:
		return empty
	var names := object_names(entry)

	# Hop 2's raw ingredient: one entry per TransformChannel node, in
	# directory order, its first direct child's DataExtensionReference
	# payload dword, or -1 when the first child is not that tag.
	var tc_refs := PackedInt32Array()
	for j in dir.size():
		if dir[j]["tag"] != TAG_TRANSFORM_CHANNEL:
			continue
		var kids := _direct_children(dir, j)
		if not kids.is_empty() and dir[kids[0]]["tag"] == TAG_DATA_EXTENSION_REFERENCE:
			tc_refs.append(_node_u32(buf, dir, kids[0]))
		else:
			tc_refs.append(-1)

	# Hop 1's raw ingredient: FormBoneChannels' payload, a flat u32 array
	# with no header word, one 1-based TransformChannel index per bone.
	var fbc := PackedInt32Array()
	for j in dir.size():
		if dir[j]["tag"] != TAG_FORM_BONE_CHANNELS:
			continue
		var off := _mesh_section + int(dir[j]["rel"])
		var span_bytes := _span(dir, j, buf.size())
		var count := span_bytes / 4
		if off < 0 or count < 0 or off + count * 4 > buf.size():
			push_error("Models.bone_names: entry %d FormBoneChannels runs past the entry" % entry)
			return empty
		for i in count:
			fbc.append(buf.decode_u32(off + i * 4))
		break

	var out := PackedStringArray()
	out.resize(bone_count)
	for i in bone_count:
		out[i] = ""
		if i >= fbc.size():
			continue
		var channel := fbc[i] - 1
		if channel < 0 or channel >= tc_refs.size():
			continue
		var ref_raw := tc_refs[channel]
		if ref_raw < 0:
			continue
		var ext := ref_raw - 1
		if ext < 0 or ext >= names.size():
			continue
		out[i] = names[ext]
	return out

## One Dictionary per bone in Granny's own file order:
##   name        PackedByteArray -- the resolved bone name's UTF-8 bytes,
##               via bone_names() (the two-hop DataExtension chain 05-09
##               reconfirmed CONFIRMED), when the chain resolves this
##               bone; PackedByteArray() (honestly empty), unconditionally,
##               when it does not. The 68-byte bone record itself has no
##               name field -- this is resolved through a separate chain,
##               not read from the record. No heuristic fallback is ever
##               substituted for an unresolved bone (D-19): a name here is
##               either the chain's own answer or nothing.
##   parent      the parent index EXACTLY AS STORED, self-referential for
##               the root (measured: root's parent field is its own index,
##               not -1)
##   parent_effective  -1 for the root, the stored value otherwise -- the
##               normalised form a topological sort wants, derived here once
##               so no caller re-derives it differently
##   position    Vector3, rotation Quaternion, scale_shear PackedFloat32Array
##   rest        Transform3D, the local rest transform T * R * SS
##
## Empty Array plus push_error on any malformed input: a declared count that
## does not fit, a parent index outside the bone range, or a rotation that is
## not a unit quaternion. A bad parent is REJECTED, never clamped -- a
## clamped parent silently reparents a limb and still renders.
##
## SCALE-SHEAR CONVENTION, recorded as unfalsifiable on this corpus: the
## nine floats are read as a row-major 3x3, and every block observed so far
## is DIAGONAL, so row-major and column-major produce the same matrix here
## and this corpus cannot distinguish them. Stated rather than hidden.
##
## NOT IDENTITY, though -- an earlier version of this block claimed "every
## scale-shear in all 181 sampled bones is the identity to within 1e-6". That
## sample contained no weapon props and the claim is false on the full corpus.
## Measured over models.pak: 105 of the 206 weapon-socket grip bones carry a
## NON-IDENTITY uniform diagonal (0.0591, 0.0799, 0.0964, 0.1497, 0.2297,
## 2.1800 and friends, clustered per export batch), 101 are unit, 9 are
## negative (-1.0000, one at -1.2806), and SK_HAMMER.GRN bone 1 "SK_Hammer_01"
## carries a genuinely NON-UNIFORM one, (-0.035898, -0.058334, -0.047436).
## bones() reports all of that faithfully; whether a consumer should APPLY it
## is the consumer's decision -- view/model_view.gd's attach_socket documents
## why the weapon dock is the one place that must not.
func _decode_bones(entry: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var raw := bone_bytes(entry)
	if raw.is_empty():
		return out
	var n := raw.size() / BONE_STRIDE
	var names := bone_names(entry)
	for i in n:
		var o := i * BONE_STRIDE
		var parent := raw.decode_s32(o)
		if parent < 0 or parent >= n:
			push_error("Models.bones: entry %d bone %d has out-of-range parent %d (of %d)" % [
				entry, i, parent, n])
			return []
		var pos := Vector3(raw.decode_float(o + 4), raw.decode_float(o + 8), raw.decode_float(o + 12))
		var q := Quaternion(raw.decode_float(o + 16), raw.decode_float(o + 20),
			raw.decode_float(o + 24), raw.decode_float(o + 28))
		var qlen := sqrt(q.x * q.x + q.y * q.y + q.z * q.z + q.w * q.w)
		if is_nan(qlen) or absf(qlen - 1.0) > BONE_QUAT_EPS:
			push_error("Models.bones: entry %d bone %d rotation is not a unit quaternion (|q|=%f)" % [
				entry, i, qlen])
			return []
		var ss := PackedFloat32Array()
		ss.resize(9)
		for k in 9:
			ss[k] = raw.decode_float(o + 32 + k * 4)
		# Row-major storage into Godot's column-taking Basis constructor.
		var b := Basis(Vector3(ss[0], ss[3], ss[6]), Vector3(ss[1], ss[4], ss[7]), Vector3(ss[2], ss[5], ss[8]))
		out.append({
			"name": names[i].to_utf8_buffer() if i < names.size() else PackedByteArray(),
			"parent": parent,
			"parent_effective": -1 if parent == i else parent,
			"position": pos,
			"rotation": q,
			"scale_shear": ss,
			"rest": Transform3D(Basis(q) * b, pos),
		})
	return out

## World-space bind transform per bone, in the same file order bones()
## returns, composed parent-first from the stored local chain. Empty plus
## push_error on a cycle or a bad parent.
##
## WHY THIS IS COMPOSED AND NOT READ: the format stores no inverse-world
## matrix (see the section comment above -- the bone block ends flush
## against the next directory node in every sampled entry, and no
## bone_count * 64 region exists). So no pair of independently stored
## quantities exists in this file to check the composition against.
##
## This function once also derived a REST_BIND_EPS tolerance, for an
## assertion comparing its output against Skeleton3D's own global rest. That
## assertion has been removed: both sides composed the SAME stored local
## rests and the Skin bind was defined as the inverse of one of them, so it
## was true by construction and could not fail. The tolerance went with it,
## because a carefully derived epsilon for a vacuous comparison is still a
## vacuous comparison.
func _decode_bind_poses(entry: int) -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	var bl := bones(entry)
	if bl.is_empty():
		return out
	var n := bl.size()
	var world: Array[Transform3D] = []
	var done := PackedByteArray()
	world.resize(n)
	done.resize(n)
	for i in n:
		if done[i] != 0:
			continue
		# Iterative parent walk with a step budget of n: a chain longer than
		# the bone count can only mean a cycle, so the traversal cannot loop
		# forever on a hostile file (threat T-03-15).
		var chain: Array[int] = []
		var c := i
		var steps := 0
		while done[c] == 0:
			if steps > n:
				push_error("Models.bind_poses: entry %d bone %d sits on a parent cycle" % [entry, i])
				return []
			chain.append(c)
			var p: int = bl[c]["parent_effective"]
			if p == -1:
				break
			if chain.has(p):
				push_error("Models.bind_poses: entry %d bone %d sits on a parent cycle" % [entry, i])
				return []
			c = p
			steps += 1
		chain.reverse()
		for b in chain:
			var p2: int = bl[b]["parent_effective"]
			if p2 == -1:
				world[b] = bl[b]["rest"]
			else:
				world[b] = world[p2] * bl[b]["rest"]
			done[b] = 1
	for i in n:
		out.append(world[i])
	return out

## One Dictionary per Mesh node, in the SAME order mesh_arrays() walks them:
##   count      per-vertex weight records; zero preserves an explicitly empty
##              orphan mesh block without inventing influences
##   highest    the block's own declared highest mesh-local bone index
##   slots      4 normally, 8 when this mesh contains wider influences
##   bones      PackedInt32Array, slots per source vertex, MESH-LOCAL
##              bone indices, zero-padded
##   weights    PackedFloat32Array, slots per source vertex, stored verbatim
##   bone_map   PackedInt32Array, mesh-local bone index -> Granny file bone
##              index
##
## Layout, measured: a MeshWeights payload is {int32 count, int32
## highestBoneIndex, int32 unknown} then, per vertex, {int32 influences,
## influences * (int32 mesh-local bone, float32 weight)}. The confirmation is
## that the bytes consumed equal the node's derived span EXACTLY -- zero
## slack on all five blocks across the three sampled entries -- and that
## every vertex's weights sum to 1.0 within 1e-4. A wrong stride leaves
## slack or overruns.
##
## bone_map comes from the FormMeshBone (0xCA5E0C0A) children of a
## FormMeshBoneSection (0xCA5E0C09), each an int32 Granny bone index. Which
## section belongs to which mesh is NOT positional: it is the section whose
## child count equals highestBoneIndex + 1. On the sample that pairing is
## unique in every entry (GLADIATOR's three meshes declare highest 44/3/9
## against sections of 45/4/10) and it is checked for uniqueness at run time
## -- an ambiguous pairing returns empty rather than picking one.
## True when the geometry contains a nonempty weight block; an empty orphan
## block must not turn a mixed body into a rigid prop. Missing weight nodes
## still refuse classification. Entries with only empty headers remain props.
##
## Exists so a caller can tell "this model has no weights" from "this model's
## weights did not decode". mesh_weights() answers [] to both and push_errors on
## the second, and treating them alike either turns every prop into a decode
## failure or silences a real one.
func _decode_has_mesh_weights(entry: int) -> bool:
	var length := true_length(entry)
	if length <= 0 or not magic_ok(entry):
		return false
	var buf := _pak.read_at(_pak.entry_offset(entry), length)
	if buf.size() < length:
		return false
	var dir := _directory(buf)
	if dir.is_empty():
		return false
	var weighted_meshes := 0
	for j in dir.size():
		if dir[j]["tag"] != TAG_MESH:
			continue
		# The same three-child drawability test mesh_weights() uses, so the two
		# agree on WHICH nodes have to carry weights.
		if _child_with_tag(dir, j, TAG_MESH_VERTICES) == -1 \
				or _child_with_tag(dir, j, TAG_MESH_NORMALS) == -1 \
				or _child_with_tag(dir, j, TAG_MESH_TRIANGLES) == -1:
			continue
		var wj := _child_with_tag(dir, j, TAG_MESH_WEIGHTS)
		if wj == -1:
			return false
		# SWORD.GRN has only an empty header; a mixed body may still deform.
		if _span(dir, wj, buf.size()) > 12:
			weighted_meshes += 1
	return weighted_meshes > 0


func _decode_mesh_weights(entry: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var length := true_length(entry)
	if length <= 0 or not magic_ok(entry):
		return out
	var buf := _pak.read_at(_pak.entry_offset(entry), length)
	if buf.size() < length:
		return out
	var dir := _directory(buf)
	if dir.is_empty():
		return out
	var inputs := _pair_inputs(entry, buf, dir)
	if inputs.is_empty():
		return []
	var needs: PackedInt32Array = inputs["needs"]
	var lists: Array[PackedInt32Array] = inputs["lists"]
	# The FILE states the pairing (row 1009): each FormMesh's payload int names
	# its mesh. Read that first; the matching below survives as a fallback for
	# a file whose reference is malformed -- which no retail entry is.
	var assign := _pair_by_reference(buf, dir, needs, lists)
	if assign.is_empty():
		assign = _pair_bone_lists(needs, lists)
	if assign.is_empty():
		# The size constraint ties on left/right symmetric pieces -- two boots,
		# two same-size lists holding one leg each -- so geometry breaks it.
		assign = _pair_by_geometry(entry, needs, lists)
	if assign.is_empty():
		# The sizes ALONE do not say whether this was "no matching exists" or
		# "more than one distinct matching", and those want opposite fixes, so
		# the message carries the numbers that decide it: what each mesh needs
		# and what each list offers.
		var have := PackedInt32Array()
		for l in lists:
			have.append(l.size())
		push_error("Models.mesh_weights: entry %d has %d meshes and %d FormMeshBone lists that admit no unambiguous pairing (needs=%s, list sizes=%s)" % [
			entry, needs.size(), lists.size(), str(needs), str(have)])
		return []

	var mesh_i := -1
	var has_weights := false
	for j in dir.size():
		if dir[j]["tag"] != TAG_MESH:
			continue
		# Skipped for exactly the reason mesh_arrays() skips it, so the two
		# lists stay index-for-index parallel. mesh_arrays()' vertex_mesh
		# field indexes INTO this array, so a Mesh node counted by one and
		# not the other would silently attach every vertex of every later
		# mesh to the wrong bone list.
		if _child_with_tag(dir, j, TAG_MESH_VERTICES) == -1 \
				or _child_with_tag(dir, j, TAG_MESH_NORMALS) == -1 \
				or _child_with_tag(dir, j, TAG_MESH_TRIANGLES) == -1:
			continue
		var wj := _child_with_tag(dir, j, TAG_MESH_WEIGHTS)
		if wj == -1:
			push_error("Models.mesh_weights: entry %d mesh at node %d has no MeshWeights child" % [entry, j])
			return []
		var off := _mesh_section + int(dir[wj]["rel"])
		var span := _span(dir, wj, buf.size())
		if off < 0 or span < 12 or off + span > buf.size():
			push_error("Models.mesh_weights: entry %d MeshWeights at node %d has an unusable span %d" % [
				entry, wj, span])
			return []
		var count := buf.decode_s32(off)
		var highest := buf.decode_s32(off + 4)
		mesh_i += 1
		if span == 12 and count == 0 and highest == 0 and buf.decode_s32(off + 8) == 0:
			out.append({"count": 0, "highest": 0, "slots": WEIGHT_SLOTS,
				"bones": PackedInt32Array(), "weights": PackedFloat32Array(),
				"bone_map": lists[assign[mesh_i]]})
			continue
		if count <= 0 or highest < 0 or count * 8 > span:
			push_error("Models.mesh_weights: entry %d MeshWeights at node %d declares count=%d highest=%d against span %d" % [
				entry, wj, count, highest, span])
			return []
		has_weights = true
		var bones_out := PackedInt32Array()
		var weights_out := PackedFloat32Array()
		var slots := WEIGHT_SLOTS
		bones_out.resize(count * WEIGHT_SLOTS)
		weights_out.resize(count * WEIGHT_SLOTS)
		var p := off + 12
		var end := off + span
		for v in count:
			if p + 4 > end:
				push_error("Models.mesh_weights: entry %d MeshWeights at node %d truncated at vertex %d" % [entry, wj, v])
				return []
			var infl := buf.decode_s32(p)
			p += 4
			if infl <= 0 or infl > MAX_WEIGHT_SLOTS or p + infl * 8 > end:
				push_error("Models.mesh_weights: entry %d vertex %d declares %d influences (max %d)" % [
					entry, v, infl, MAX_WEIGHT_SLOTS])
				return []
			if infl > slots:
				bones_out.resize(count * MAX_WEIGHT_SLOTS)
				weights_out.resize(count * MAX_WEIGHT_SLOTS)
				# Expand backwards once so already-decoded vertices retain their lanes.
				for previous in range(v - 1, -1, -1):
					for slot in range(MAX_WEIGHT_SLOTS - 1, -1, -1):
						var destination := previous * MAX_WEIGHT_SLOTS + slot
						bones_out[destination] = bones_out[previous * slots + slot] if slot < slots else 0
						weights_out[destination] = weights_out[previous * slots + slot] if slot < slots else 0.0
				slots = MAX_WEIGHT_SLOTS
			for s in infl:
				var lb := buf.decode_s32(p)
				var w := buf.decode_float(p + 4)
				p += 8
				if lb < 0 or lb > highest:
					push_error("Models.mesh_weights: entry %d vertex %d references local bone %d, above the declared highest %d" % [
						entry, v, lb, highest])
					return []
				bones_out[v * slots + s] = lb
				weights_out[v * slots + s] = w
		if p != end:
			push_error("Models.mesh_weights: entry %d MeshWeights at node %d consumed %d of %d bytes" % [
				entry, wj, p - off, span])
			return []
		# The pairing was solved above, over the whole entry at once.
		out.append({
			"count": count, "highest": highest, "slots": slots,
			"bones": bones_out, "weights": weights_out,
			"bone_map": lists[assign[mesh_i]],
		})
	# Authored activation props can bind rigid pieces without deforming weights.
	if has_weights or (native_motion_entry(entry, 170) >= 0 and out.all(
			func(block: Dictionary) -> bool: return block["bone_map"].size() == 1)):
		return out
	return []


## What the pairing is solved FROM: `needs[i]`, the count of bones mesh i's
## weight stream indexes into, and `lists`, every FormMeshBone list in the entry
## by its own length. Returns {} on a malformed entry, having said why.
##
## WHICH LIST BELONGS TO WHICH MESH. The sections are not children of the Mesh
## nodes -- they sit together at the end of the directory -- and their order is
## NOT mesh order: DWARF_BLACK_BODY's three meshes need 27, 3 and 12 bones while
## its sections run 12, 27, 3. So neither containment nor position answers this,
## and the pairing has to be solved.
##
## The constraint is `len(list) >= highest + 1`: a mesh's local bone indices must
## fit inside its list. NOT equality -- a mesh may use a PREFIX of its list,
## which is what SERABOOTS01 does (two meshes needing 4, two lists of 5) and what
## made the previous equality rule refuse it.
##
## Solved as a perfect matching, accepted only when every valid matching hands
## each mesh the SAME list; the left/right ties that survives that are broken by
## _pair_by_geometry. Measured against the equality rule it replaces, over all
## 971 weight-declaring entries: the old rule decoded 736, this decodes 807, both
## succeed on 736 and they AGREE on all 736 with zero disagreements. A strict
## generalisation, not a different answer.
func _pair_inputs(entry: int, buf: PackedByteArray, dir: Array) -> Dictionary:
	var bl_count := bone_bytes(entry).size() / BONE_STRIDE
	if bl_count <= 0:
		return {}

	var lists: Array[PackedInt32Array] = []
	for j in dir.size():
		if dir[j]["tag"] != TAG_FORM_MESH_BONE_SECTION:
			continue
		var lst := PackedInt32Array()
		var last: int = mini(j + 1 + int(dir[j]["children"]), dir.size())
		for k in range(j + 1, last):
			if dir[k]["tag"] != TAG_FORM_MESH_BONE:
				continue
			var o := _mesh_section + int(dir[k]["rel"])
			if o < 0 or o + 4 > buf.size():
				push_error("Models.mesh_weights: entry %d FormMeshBone at %d runs past the entry" % [entry, o])
				return {}
			var g := buf.decode_s32(o)
			if g < 0 or g >= bl_count:
				push_error("Models.mesh_weights: entry %d FormMeshBone references bone %d of %d" % [
					entry, g, bl_count])
				return {}
			lst.append(g)
		lists.append(lst)

	var needs := PackedInt32Array()
	for j in dir.size():
		if dir[j]["tag"] != TAG_MESH:
			continue
		if _child_with_tag(dir, j, TAG_MESH_VERTICES) == -1 \
				or _child_with_tag(dir, j, TAG_MESH_NORMALS) == -1 \
				or _child_with_tag(dir, j, TAG_MESH_TRIANGLES) == -1:
			continue
		var wj0 := _child_with_tag(dir, j, TAG_MESH_WEIGHTS)
		if wj0 == -1:
			push_error("Models.mesh_weights: entry %d mesh at node %d has no MeshWeights child" % [entry, j])
			return {}
		var o0 := _mesh_section + int(dir[wj0]["rel"])
		if o0 < 0 or o0 + 8 > buf.size():
			push_error("Models.mesh_weights: entry %d MeshWeights at node %d is out of range" % [entry, wj0])
			return {}
		var empty := _span(dir, wj0, buf.size()) == 12 and buf.decode_s32(o0) == 0
		needs.append(0 if empty else buf.decode_s32(o0 + 4) + 1)
	return {"needs": needs, "lists": lists}


## The pairing as the FILE states it (row 1009). Each FormMesh node
## (0xCA5E0C03) -- the parent its FormMeshBoneSection actually hangs under --
## carries one payload int32: the 1-BASED index of the Mesh node its bone list
## belongs to, counted over ALL Mesh nodes in directory order, drawable or not.
##
## Found on DUNKELELVE.GRN (entry 402), the one body whose tie neither counting
## nor geometry could break: its two size-10 lists compete for the meshes
## needing 9 and 10, spatially inseparable (score ratio 1.026 against the 1.15
## margin), and the payloads [7 3 4 6 2 5 1] answer it outright. Validated over
## the corpus before being trusted: on ALL 971 skinned entries the payloads are
## unique, in range, and hand every drawable mesh a list satisfying
## `size >= highest+1`; on ALL 807 entries the matching below decides on its
## own, the two agree by content. Zero disagreements is what promotes this from
## a reading of one entry to the rule.
##
## Returns list indices per mesh (same shape as _pair_bone_lists), or empty when
## the reference is missing or malformed -- then the matching takes over.
func _pair_by_reference(buf: PackedByteArray, dir: Array, needs: PackedInt32Array,
		lists: Array[PackedInt32Array]) -> PackedInt32Array:
	var empty := PackedInt32Array()
	# Payload per FormMesh, in directory order -- the same order _pair_inputs
	# collects the sections in, which is what lets the two arrays line up.
	var pay := PackedInt32Array()
	for j in dir.size():
		if dir[j]["tag"] == TAG_FORM_MESH:
			pay.append(buf.decode_s32(_mesh_section + int(dir[j]["rel"])))
	if pay.size() != lists.size():
		return empty
	# 0-based all-mesh index of each drawable mesh, in the drawable order that
	# `needs` uses. The payload's index space is ALL Mesh nodes: six retail
	# entries carry non-drawable meshes and their sections reference those too.
	var drawable_all := PackedInt32Array()
	var all_i := -1
	for j in dir.size():
		if dir[j]["tag"] != TAG_MESH:
			continue
		all_i += 1
		if _child_with_tag(dir, j, TAG_MESH_VERTICES) == -1 \
				or _child_with_tag(dir, j, TAG_MESH_NORMALS) == -1 \
				or _child_with_tag(dir, j, TAG_MESH_TRIANGLES) == -1:
			continue
		drawable_all.append(all_i)
	var total := all_i + 1
	var seen := {}
	var assign := PackedInt32Array()
	assign.resize(needs.size())
	assign.fill(-1)
	for k in pay.size():
		# Unique and in range, or the whole reference is distrusted -- a file
		# with one bad payload should not have its other six believed.
		if pay[k] < 1 or pay[k] > total or seen.has(pay[k]):
			return empty
		seen[pay[k]] = true
		var i := drawable_all.find(pay[k] - 1)
		if i >= 0:
			assign[i] = k
	for i in needs.size():
		# Every drawable mesh must be named, and handed a list its local
		# indices fit inside -- the same constraint the matching enforces.
		if assign[i] < 0 or lists[assign[i]].size() < needs[i]:
			return empty
	return assign


## Assigns one FormMeshBone list to each mesh: a perfect matching under
## `list.size() >= needs[i]`, accepted only when every valid matching gives
## each mesh the same list. Returns list indices per mesh, or an empty array
## when there is no matching or more than one distinct answer.
##
## Enumerative because the numbers are tiny -- at most 8 meshes in the corpus,
## and the one entry above that is refused by MAX_MESH_PAIR rather than
## searched. The solution cap is a runaway guard, not a tuning knob: an entry
## that produces more than MAX_PAIR_SOLUTIONS distinct matchings is refused as
## ambiguous, which is the same answer it would get after enumerating them all.
const MAX_MESH_PAIR := 8
const MAX_PAIR_SOLUTIONS := 64

func _pair_bone_lists(needs: PackedInt32Array, lists: Array[PackedInt32Array]) -> PackedInt32Array:
	var empty := PackedInt32Array()
	var sols := _pair_solutions(needs, lists)
	if sols.is_empty():
		return empty
	# Different matchings are fine as long as they are the same ANSWER: two
	# interchangeable lists with identical contents (SERABOOTS01's pair of
	# five-bone lists) leave the decode unchanged, and refusing those would
	# throw away entries nothing is actually ambiguous about.
	for i in needs.size():
		for s in sols:
			if lists[s[i]] != lists[sols[0][i]]:
				return empty
	return sols[0]


## Every perfect matching under `list.size() >= needs[i]`, or an empty array
## when there is none or more than MAX_PAIR_SOLUTIONS of them. Split out of
## _pair_bone_lists so the geometric tiebreaker enumerates the same candidates
## the strict rule does, rather than a second opinion about what a candidate is.
func _pair_solutions(needs: PackedInt32Array, lists: Array[PackedInt32Array]) -> Array[PackedInt32Array]:
	var none: Array[PackedInt32Array] = []
	if needs.is_empty() or needs.size() > MAX_MESH_PAIR or lists.is_empty():
		return none
	var used: Array[bool] = []
	used.resize(lists.size())
	used.fill(false)
	var sols: Array[PackedInt32Array] = []
	_pair_search(needs, lists, used, PackedInt32Array(), sols)
	if sols.is_empty() or sols.size() > MAX_PAIR_SOLUTIONS:
		return none
	return sols


## Breaks a tie the size constraint cannot: scores each candidate matching by
## how far a mesh's vertices sit from the rest positions of the bones it would
## be bound to, and takes the cheapest.
##
## WHY THIS IS NOT A COIN FLIP. The 169 entries the strict rule refuses are the
## left/right symmetric pieces -- SERABOOTS01's two sections are [6,7,8,5,12]
## and [10,11,12,9,8], one leg each, and both fit both meshes -- so no counting
## rule can separate them and the file states the answer only through where the
## geometry is. A boot bound to the opposite leg is not a near miss, it is the
## model turned inside out, so the wrong answer here is loud rather than subtle.
##
## THE CONTROL IS WHAT MAKES IT EVIDENCE: checks/bonepair_check.gd runs this
## against every entry the strict rule already decides and requires the two to
## agree everywhere. A geometric rule that reproduces hundreds of independently
## derived answers is measured; one validated only on the entries nothing else
## can check would be a guess with a distance in it.
##
## MARGIN, not just a minimum: when the best and second-best scores are within
## PAIR_GEOM_MARGIN of each other the geometry is not actually saying anything,
## and the entry is refused exactly as before. Vertices are subsampled because
## the answer is a gross spatial question -- which leg is this boot near -- and
## a mesh has thousands of vertices that all say the same thing.
const PAIR_GEOM_SAMPLES := 64
const PAIR_GEOM_MARGIN := 1.15

func _pair_by_geometry(entry: int, needs: PackedInt32Array,
		lists: Array[PackedInt32Array]) -> PackedInt32Array:
	var empty := PackedInt32Array()
	var sols := _pair_solutions(needs, lists)
	if sols.size() < 2:
		return empty          # no tie to break, or nothing to choose from
	var world := bind_poses(entry)
	if world.is_empty():
		return empty
	var ma := mesh_arrays(entry)
	if ma.is_empty():
		return empty
	# mesh_arrays walks Mesh nodes under the same skip rules mesh_weights does,
	# so the two are index-parallel -- but that is a contract, and a contract
	# worth checking before it is used to bind bones to the wrong half of a body.
	if int(ma["meshes"]) != needs.size():
		push_error("Models._pair_by_geometry: entry %d has %d meshes by weights and %d by arrays" % [
			entry, needs.size(), int(ma["meshes"])])
		return empty
	var pos: PackedVector3Array = ma["positions"]
	var vmesh: PackedInt32Array = ma["vertex_mesh"]
	var samples: Array[PackedVector3Array] = []
	for i in needs.size():
		samples.append(PackedVector3Array())
	var step := maxi(1, pos.size() / (PAIR_GEOM_SAMPLES * needs.size()))
	for v in range(0, pos.size(), step):
		var mi := vmesh[v]
		if mi >= 0 and mi < samples.size():
			samples[mi].append(pos[v])
	for s in samples:
		if s.is_empty():
			return empty

	var best := INF
	var second := INF
	var best_i := -1
	for si in sols.size():
		var score := 0.0
		for mi in needs.size():
			var bl := lists[sols[si][mi]]
			var acc := 0.0
			for v in samples[mi]:
				var near := INF
				for b in bl:
					if b < 0 or b >= world.size():
						continue
					near = minf(near, v.distance_squared_to(world[b].origin))
				if near == INF:
					return empty
				acc += sqrt(near)
			score += acc / float(samples[mi].size())
		if score < best:
			second = best
			best = score
			best_i = si
		elif score < second:
			second = score
	if best_i == -1 or best <= 0.0 or second < best * PAIR_GEOM_MARGIN:
		return empty
	return sols[best_i]


## The strict and geometric answers side by side, for checks/bonepair_check.gd
## to run the control with. Not used by mesh_weights, which already holds the
## buffer and directory this has to re-read -- the duplication is one read on a
## path nothing renders through, and the alternative was a check that re-derives
## `needs` and `lists` itself and so tests its own copy of the walk.
func pairing_verdicts(entry: int) -> Dictionary:
	var length := true_length(entry)
	if length <= 0 or not magic_ok(entry):
		return {}
	var buf := _pak.read_at(_pak.entry_offset(entry), length)
	if buf.size() < length:
		return {}
	var dir := _directory(buf)
	if dir.is_empty():
		return {}
	var inputs := _pair_inputs(entry, buf, dir)
	if inputs.is_empty():
		return {}
	var needs: PackedInt32Array = inputs["needs"]
	var lists: Array[PackedInt32Array] = inputs["lists"]
	return {
		"needs": needs,
		"lists": lists,
		"reference": _pair_by_reference(buf, dir, needs, lists),
		"strict": _pair_bone_lists(needs, lists),
		"geometric": _pair_by_geometry(entry, needs, lists),
	}


func _pair_search(needs: PackedInt32Array, lists: Array[PackedInt32Array],
		used: Array[bool], cur: PackedInt32Array, sols: Array[PackedInt32Array]) -> void:
	if sols.size() > MAX_PAIR_SOLUTIONS:
		return
	var i := cur.size()
	if i == needs.size():
		sols.append(cur.duplicate())
		return
	for s in lists.size():
		if used[s] or lists[s].size() < needs[i]:
			continue
		used[s] = true
		cur.append(s)
		_pair_search(needs, lists, used, cur, sols)
		cur.resize(cur.size() - 1)
		used[s] = false

# ---------------------------------------------------------------------
# Animation clip decode (Plan 05-05, R1.5). kind=65 entries.
#
# CORRECTION: the phase-05 research notes records 0xCA5E1204 (AnimationTransformTrackKeys)
# as "genuinely absent" from Sacred's motion bytes. That was measured against
# entry 2845, GLADIATOR.GRN's kind=65 counterpart -- which is a MODEL (five
# Mesh nodes, no per-bone animation records), not a clip. A clip such as
# entry 2847 (GLAD_ATTACK_1H_A.GRN) carries exactly one 0xCA5E1204 record per
# bone. the 05-02 write-up corrected this in the findings log (row 589); this
# section must not re-inherit the "absent" claim.
#
# The animation node tree, reached through _directory()/_direct_children()
# exactly as geometry and bones already are -- no byte-pattern scan:
#
#   AnimationSection (0xCA5E1205)
#     -> Animation (0xCA5E1200), a direct child
#        -> AnimationTransformTrackSection (0xCA5E1203), a direct child
#           -> AnimationTransformTrackKeys (0xCA5E1204), one direct child per bone
#
# Per-bone record layout (zero-slack reconciled by 05-02 against Sacred's own
# bytes on three sampled clips -- 2847/2899/2903, all three 100% unit-quaternion
# at the degeneracy floor ANIM_QUAT_MIN below):
#
#   +0   u32     id                (carried through as data, never an index --
#                                    05-02's --idjoin REFUTED it as a cross-file
#                                    join key, BAT.GRN control arm included)
#   +4   5x u32   unknown
#   +24  u32     numTranslates (nt)
#   +28  u32     numQuaternions (nq)
#   +32  u32     numUnknowns (nu)
#   +36  4x u32   unknown
#   +52  nt x f32  translate-track times
#        nq x f32  rotation-track times
#        nu x f32  "other"-track times
#        nt x 3 f32  translations
#        nq x 4 f32  rotations, stored x,y,z,w -- same order bones() uses
#        nu x 3 f32  "other" payload, uninterpreted
#   + ANIM_RECORD_TRAILER (48) undocumented, measured, count-independent
#     fixed bytes -- part of the size a record must reconcile to exactly,
#     never itself decoded. An earlier search attempt folded these bytes
#     into the header instead (widening the header bound to reach them
#     directly); that produced 8 zero-slack survivors that ALL failed the
#     unit-quaternion check, which is how 05-02 confirmed this is a
#     trailing block and not part of the header/field region.
#
# LICENCE BOUNDARY (D-21, D-23): this layout is attributed to 05-02's
# zero-slack reconciliation against Sacred's own bytes, not lifted from
# either github.com/SiENcE/Iris1 (GPL v2) or the AoM Model Plugin (no
# licence file, so used on the same all-rights-reserved terms as Iris1).
# Both were consulted during planning only as documentation of node-type
# NAMES, which are facts about the format -- no code, comment or structure
# from either is reproduced here; the decode below is this codebase's own.
const TAG_ANIMATION_SECTION := 0xCA5E1205            # AnimationSection
const TAG_ANIMATION := 0xCA5E1200                    # Animation
const TAG_ANIM_VECTOR_TRACK_SECTION := 0xCA5E1201    # AnimationVectorTrackSection
const TAG_ANIM_VECTOR_TRACK_KEYS := 0xCA5E1202       # AnimationVectorTrackKeys
const TAG_ANIM_TRANSFORM_TRACK_SECTION := 0xCA5E1203 # AnimationTransformTrackSection
const TAG_ANIM_TRANSFORM_TRACK_KEYS := 0xCA5E1204    # AnimationTransformTrackKeys
## DataExtension directory node. Same numeric tag TAG_SIZES already uses for
## the unrelated 12-byte chunk-stream leaf family walk() reads -- a distinct
## context (flat node directory vs. header chain), so this is a second,
## non-conflicting named use of the same real on-disk tag value, not a
## redefinition.
const TAG_DATA_EXTENSION := 0xCA5E0F00

## The node section starts 376 bytes after the root: Gold meshes at 1634,
## Armalion meshes at 1640, and motion at 696 in all three archives.
const SECTION_OFF_DELTA := 376

func section_offset(entry: int) -> int:
	var off := magic_offset(entry)
	if off == -1:
		return -1
	return off + SECTION_OFF_DELTA

## Ceiling on any of a clip record's declared counts (numTranslates/
## numQuaternions/numUnknowns), applied BEFORE a count sizes anything -- the
## same posture MAX_NODES and MAX_BONES already take. The largest sampled
## clip (2847) declares 920 quaternion keys; this leaves generous headroom.
const MAX_KEYFRAMES := 1 << 20

const ANIM_RECORD_HEADER := 52
const ANIM_OFF_NUM_TRANSLATES := 24
const ANIM_OFF_NUM_QUATERNIONS := 28
const ANIM_OFF_NUM_UNKNOWNS := 32
## Interpolation modes (+0x0C/+0x10/+0x14) and knot-time selectors
## (+0x24/+0x28/+0x2C) of the 52-byte header. Corpus census 2026-09-01
## (row 1219): position and quaternion modes are 2 (quadratic corner-cutting
## B-spline) on ALL 255,461 ordinary tracks; scale-shear splits 1:171,384 /
## 2:82,815 / 0:1,262; mode 3 never occurs. Selectors distinguish the three
## knot-time vectors; the times are stored per channel either way, so a
## consumer reads the arrays and does not need to chase the selector.
const ANIM_OFF_POS_MODE := 12
const ANIM_OFF_QUAT_MODE := 16
const ANIM_OFF_SCALE_MODE := 20
const ANIM_OFF_POS_TSEL := 36
const ANIM_OFF_QUAT_TSEL := 40
const ANIM_OFF_SCALE_TSEL := 44

## THERE IS NO TRAILER. This constant and its bimodal 48/72 successor were
## both wrong, and row 767 says why: the residual they were absorbing is
## 24 * numUnknowns, so it is not a fixed block at all. See
## ANIM_UNKNOWN_STRIDE.
##
## The arithmetic hid it twice. 05-02 sampled three clips whose records all
## carried nu=2, and 24*2 = 48, which reads exactly like a constant trailer.
## Row 764 then found entries with nu=3 (24*3 = 72) and concluded the value
## was bimodal -- still a constant, just two of them. Only a clip whose nu
## VARIES between records could expose it, and the WOLF family is precisely
## that: 46 records spanning 17 apparent widths, which row 764 refused as
## "internally inconsistent" when they were the one shape telling the truth.
## The lesson is in the sampling, not the algebra: every entry that agreed
## was an entry with a constant nu.
const ANIM_RECORD_TRAILER := 0
## Bytes per "unknown" track element: 4 of time plus 36 of payload. 36 bytes
## is a 3x3 matrix, which is what Granny's transform triple carries beside a
## translation and a rotation -- scale-shear. Reconciles zero-slack on every
## record of every clip that decodes, including all 46 records of
## WOLF_ATTACK_BH_A where a constant-trailer model cannot.
const ANIM_UNKNOWN_STRIDE := 40

## Track-quaternion DEGENERACY floor, and deliberately not a tolerance.
##
## WHAT THIS USED TO BE (ANIM_QUAT_EPS = 0.07). A unit-length tolerance doing
## two jobs at once: validating the record LAYOUT, and gating each entry. It
## was good at the first -- 05-02 ranked every rival (header, field-offset)
## candidate by the epsilon it would need and found the documented layout
## isolated at 0.0611 with a 7x gap to the next at 0.4142. It was bad at the
## second, and that cost 643 clips: per-entry worst-case drift is HEAVY
## TAILED. Measured across every refused entry, the deviation decays smoothly
## from 0.06 to 0.66 with NO gap anywhere -- one population of quantization
## drift, not two separable groups. There is therefore no threshold to pick,
## and picking one anyway is how 0.07 (set from a three-clip sample whose
## worst was 0.0611) came to refuse 491 entries sitting just above it.
##
## WHY THE LAYOUT JOB IS NO LONGER NEEDED HERE. Row 767 established that a
## record reconciles EXACTLY: 52 + 16nt + 20nq + 40nu == span, zero slack, on
## every record of every entry. A wrong header or field offset leaves slack,
## so size reconciliation is a strictly stronger layout discriminator than the
## quaternion norm ever was, and it runs first. This constant is relieved of
## that duty.
##
## WHAT REMAINS. A quaternion is unusable only when it cannot be normalized --
## NaN, or a length so near zero that the direction is noise. That is a real
## refusal and stays. Quadratic control points retain their magnitudes:
## normalize the evaluated pose, not the controls (native finding 1251).
const ANIM_QUAT_MIN := 0.5

## Shared flat directory for the archive's mesh section and individual clips.
func _directory_sec(buf: PackedByteArray, sec: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if sec < 0 or buf.size() < sec + DIR_OFF + NODE_STRIDE:
		return out
	var n := buf.decode_u32(sec)
	if n <= 0 or n > MAX_NODES:
		return out
	var dir_off := sec + DIR_OFF
	if dir_off + n * NODE_STRIDE > buf.size():
		return out
	for j in n:
		var o := dir_off + j * NODE_STRIDE
		var tag := buf.decode_u32(o)
		if (tag & 0xFFFF0000) != MAGIC:
			return []
		out.append({"tag": tag, "rel": buf.decode_u32(o + 4), "children": buf.decode_u32(o + 8)})
	return out

## Length of a node's data, deduplicating nodes that alias a payload offset.
func _span_sec(dir: Array[Dictionary], j: int, buf_size: int, sec: int) -> int:
	var r: int = dir[j]["rel"]
	for k in range(j + 1, dir.size()):
		var nr: int = dir[k]["rel"]
		if nr > r:
			return nr - r
	return buf_size - sec - r

## The structural model/clip discriminator 05-02 measured (grn_motion.py
## --census, 0 disagreements across all 4991 walkable entries, both kinds):
## an entry is a clip when it has no Mesh nodes at all AND its
## DataExtension count equals its Bone count; when those two independent
## predicates disagree, the entry is neither classified and this returns
## false rather than guessing. Computed purely from the entry's own
## directory structure -- no reference to entry_name(), per D-03, so a
## second character needs only data, never a new branch here. False for an
## out-of-range or non-walkable entry.
func is_animation(entry: int) -> bool:
	var length := true_length(entry)
	if length <= 0 or not magic_ok(entry):
		return false
	var buf := _pak.read_at(_pak.entry_offset(entry), length)
	if buf.size() < length:
		return false
	var dir := _directory_sec(buf, section_offset(entry))
	if dir.is_empty():
		return false
	var meshes := 0
	var bone_n := 0
	var objects := 0
	for node in dir:
		match int(node["tag"]):
			TAG_MESH:
				meshes += 1
			TAG_BONE:
				bone_n += 1
			TAG_DATA_EXTENSION:
				objects += 1
	var clip_by_meshes := meshes == 0
	var clip_by_objeqbones := objects == bone_n
	return clip_by_meshes == clip_by_objeqbones and clip_by_meshes

## Kind-scoped twin of index_of(): the first entry whose name matches AND
## whose kind is KIND_MOTION. This exists because models.pak carries
## GLADIATOR.GRN TWICE -- entry 589 (kind=64 mesh) and entry 2845 (kind=65,
## itself a MODEL per is_animation() above, not a clip) -- so
## index_of("GLADIATOR.GRN") returns 589 and any animation lookup built on
## it would silently resolve to the wrong entry. Carries index_of()'s
## security constraint verbatim: the string is compared against the pak's
## own 64-byte name fields and never joined into a path or handed to
## FileAccess.
func clip_index_of(name: String) -> int:
	return _find_named(name, true)

## The decode. Reaches TAG_ANIMATION_SECTION through the entry's own
## directory, then its direct child TAG_ANIMATION, then that node's direct
## child TAG_ANIM_TRANSFORM_TRACK_SECTION, then that section's direct
## TAG_ANIM_TRANSFORM_TRACK_KEYS children -- one per bone. Every hop is
## _direct_children()/_child_with_tag() over the decoded directory, exactly
## as bones()/mesh_arrays() already reach their nodes; never a byte-pattern
## scan.
##
## For each record: derive its span with _span_sec(), read the three count
## fields, and require the implied byte size (header + tracks + payload +
## ANIM_RECORD_TRAILER) to equal that span EXACTLY. One byte of slack
## refuses the WHOLE entry with push_error() naming the record index, span
## and implied size -- never a partial decode. Every declared count is
## bounded by MAX_KEYFRAMES and re-checked against the span before it sizes
## anything.
##
## Returns {bones: int, records: Array[Dictionary], length: float,
## source: String} where each record is {id: int, times_pos:
## PackedFloat32Array, times_rot: PackedFloat32Array, times_other:
## PackedFloat32Array, positions: PackedVector3Array,
## rotations: Array[Quaternion], others: PackedVector3Array}. Empty
## Dictionary plus push_error() on any malformed input, including a
## KIND_MOTION entry that is a model rather than a clip (no per-bone
## records) -- decoding a non-clip is a caller error, not a partial
## success. ANIM_QUAT_MIN rejects degenerate quaternion inputs. Ordinary
## mode-2 rotations retain stored control magnitudes; sampled poses and
## other ordinary rotation modes return normalized quaternions.
##
## `desync` displaces each record's computed base offset by that many
## bytes before its count fields are read -- the Godot-side twin of
## analysis/tools/formats/grn_tagwalk.py's clip_decode(desync=) (Plan 05-05 Task
## 2's --clip-falsify=N counterfactual). 0 (the default) is every
## existing caller's behaviour, unchanged.
func clip(entry: int, desync: int = 0) -> Dictionary:
	var length := true_length(entry)
	if length <= 0 or not magic_ok(entry):
		push_error("Models.clip: entry %d is not a walkable motion entry" % entry)
		return {}
	var buf := _pak.read_at(_pak.entry_offset(entry), length)
	if buf.size() < length:
		push_error("Models.clip: entry %d short read (%d of %d)" % [entry, buf.size(), length])
		return {}
	var sec := section_offset(entry)
	var dir := _directory_sec(buf, sec)
	if dir.is_empty():
		push_error("Models.clip: entry %d has no readable node directory" % entry)
		return {}

	var bone_count := 0
	for node in dir:
		if int(node["tag"]) == TAG_BONE:
			bone_count += 1

	var sec_j := -1
	for j in dir.size():
		if int(dir[j]["tag"]) == TAG_ANIMATION_SECTION:
			sec_j = j
			break
	if sec_j == -1:
		push_error("Models.clip: entry %d has no AnimationSection node" % entry)
		return {}
	var anim_j := _child_with_tag(dir, sec_j, TAG_ANIMATION)
	if anim_j == -1:
		push_error("Models.clip: entry %d AnimationSection has no Animation child" % entry)
		return {}
	var tts_j := _child_with_tag(dir, anim_j, TAG_ANIM_TRANSFORM_TRACK_SECTION)
	if tts_j == -1:
		push_error("Models.clip: entry %d Animation has no AnimationTransformTrackSection child" % entry)
		return {}
	var key_nodes: Array[int] = []
	for k in _direct_children(dir, tts_j):
		if int(dir[k]["tag"]) == TAG_ANIM_TRANSFORM_TRACK_KEYS:
			key_nodes.append(k)
	if key_nodes.is_empty():
		push_error("Models.clip: entry %d carries no per-bone AnimationTransformTrackKeys records" % entry)
		return {}

	# PER-RECORD DISPATCH. Header +8 declares interleaved (0) or split (1).
	# In interleaved records +24/+28/+32 are pose data, NOT count fields.
	# The selected decoder validates its own complete record size.
	# A hybrid entry (FX_E_IDLE_BH.GRN, FX_G_IDLE_BH.GRN, ...) carries BOTH
	# ordinary and sampled records for the same bone ids, and this loop handles
	# each on its own merits -- one of them failing no longer refuses the other.
	#
	# MERGE. Walk records in file order; for the same bone id, prefer sampled
	# where present. Concretely: the first time a given id is seen, the record
	# is kept; if a later record carries the SAME id and is sampled where the
	# existing one is ordinary, the existing record is replaced. Both shapes
	# stay in `records` keyed by bone id, so the result array length equals the
	# number of distinct bone ids in the entry -- and for hybrid entries that is
	# exactly the bone count, so clip_track_bone()'s positional bind now
	# succeeds on them where the pre-wire decoder refused by count mismatch.
	var records: Array[Dictionary] = []
	var max_length := 0.0
	var id_to_idx: Dictionary = {}
	var id_is_sampled: Dictionary = {}
	for ridx in key_nodes.size():
		var j: int = key_nodes[ridx]
		var off := sec + int(dir[j]["rel"])
		var span := _span_sec(dir, j, buf.size(), sec)
		var is_sampled := _is_sampled_record(buf, off, span)
		var rec: Dictionary
		if is_sampled:
			rec = _clip_sampled_record(entry, buf, dir, sec, j, ridx)
		else:
			rec = _clip_ordinary_record(entry, buf, dir, sec, j, ridx, desync)
		if rec.is_empty():
			return {}
		var rid: int = rec["id"]
		if id_to_idx.has(rid):
			var existing_idx: int = id_to_idx[rid]
			if is_sampled and not bool(id_is_sampled[rid]):
				records[existing_idx] = rec
				id_is_sampled[rid] = true
			# else: keep the existing record (first-wins for ordinary; sampled
			# already in place is not replaced by a later ordinary copy).
		else:
			id_to_idx[rid] = records.size()
			id_is_sampled[rid] = is_sampled
			records.append(rec)
		var st: PackedFloat32Array = rec["times_pos"]
		if st.size() > 0 and st[st.size() - 1] > max_length:
			max_length = st[st.size() - 1]

	return {
		"bones": bone_count, "records": records, "length": max_length,
		"source": "h=%d,nt=%d,nq=%d,nu=%d,ustride=%d,notrailer,per-record" % [
			ANIM_RECORD_HEADER, ANIM_OFF_NUM_TRANSLATES, ANIM_OFF_NUM_QUATERNIONS,
			ANIM_OFF_NUM_UNKNOWNS, ANIM_UNKNOWN_STRIDE],
	}


## Bytes of fixed header on a SAMPLED record, and the size of one sampled
## key: 17 f32 = time(1), translation(3), rotation quaternion(4, x,y,z,w),
## scale-shear 3x3(9). Granny's transform triple, one sample per frame.
## Measured on HORS_DYING_A (row 776): times run 0, 1/30, 2/30, ... and the
## model reconciles (span - 12) % 68 == 0 on all 2989 records of all 26
## entries that carry this variant, with every time track ascending from 0.
const ANIM_SAMPLED_HEADER := 12
const ANIM_SAMPLED_KEY := 68

## Header +8 is the storage-format flag: 0 interleaved, 1 split.
## The old count-zero heuristic rejected 2885 of 3013 interleaved records:
## it read translation/quaternion components as ordinary-track counts.
func _is_sampled_record(buf: PackedByteArray, off: int, span: int) -> bool:
	if off < 0 or span < ANIM_SAMPLED_HEADER or off + ANIM_SAMPLED_HEADER > buf.size():
		return false
	return buf.decode_u32(off + 8) == 0

## One ordinary (variable-length) record, in the same shape _clip_sampled_record()
## returns so callers do not branch on which variant they got. Split out from the
## clip() body for the Wire B refactor (row 1168) so the per-record loop stays
## readable; the body is identical to the pre-Wire-B inline decode, character
## for character.
func _clip_ordinary_record(entry: int, buf: PackedByteArray, dir: Array[Dictionary],
		sec: int, j: int, ridx: int, desync: int) -> Dictionary:
	var off := sec + int(dir[j]["rel"]) + desync
	var span := _span_sec(dir, j, buf.size(), sec)
	if off < 0 or span <= ANIM_RECORD_HEADER or off + span > buf.size():
		push_error("Models.clip: entry %d record %d has an unusable span %d" % [entry, ridx, span])
		return {}
	if off + ANIM_OFF_NUM_UNKNOWNS + 4 > buf.size():
		push_error("Models.clip: entry %d record %d too short to read its count fields" % [entry, ridx])
	var rid := buf.decode_u32(off)
	var pos_mode := buf.decode_u32(off + ANIM_OFF_POS_MODE)
	var quat_mode := buf.decode_u32(off + ANIM_OFF_QUAT_MODE)
	var scale_mode := buf.decode_u32(off + ANIM_OFF_SCALE_MODE)
	var nt := buf.decode_u32(off + ANIM_OFF_NUM_TRANSLATES)
	var nq := buf.decode_u32(off + ANIM_OFF_NUM_QUATERNIONS)
	var nu := buf.decode_u32(off + ANIM_OFF_NUM_UNKNOWNS)
	var pos_tsel := buf.decode_u32(off + ANIM_OFF_POS_TSEL)
	var quat_tsel := buf.decode_u32(off + ANIM_OFF_QUAT_TSEL)
	var scale_tsel := buf.decode_u32(off + ANIM_OFF_SCALE_TSEL)
	if nt > MAX_KEYFRAMES or nq > MAX_KEYFRAMES or nu > MAX_KEYFRAMES:
		push_error("Models.clip: entry %d record %d declares a count above MAX_KEYFRAMES (nt=%d nq=%d nu=%d)" % [
			entry, ridx, nt, nq, nu])
		return {}
	var implied := ANIM_RECORD_HEADER + 16 * nt + 20 * nq + ANIM_UNKNOWN_STRIDE * nu
	if implied != span:
		push_error("Models.clip: entry %d record %d implied size %d does not equal its span %d exactly (nt=%d nq=%d nu=%d)" % [
			entry, ridx, implied, span, nt, nq, nu])
		return {}

	var p := off + ANIM_RECORD_HEADER
	var times_pos := buf.slice(p, p + nt * 4).to_float32_array()
	p += nt * 4
	var times_rot := buf.slice(p, p + nq * 4).to_float32_array()
	p += nq * 4
	var times_other := buf.slice(p, p + nu * 4).to_float32_array()
	p += nu * 4

	var positions := buf.slice(p, p + nt * 12).to_vector3_array()
	p += nt * 12

	var rf := buf.slice(p, p + nq * 16).to_float32_array()
	var rotations: Array[Quaternion] = []
	rotations.resize(nq)
	for i in nq:
		var q := Quaternion(rf[i * 4], rf[i * 4 + 1], rf[i * 4 + 2], rf[i * 4 + 3])
		var qlen := sqrt(q.x * q.x + q.y * q.y + q.z * q.z + q.w * q.w)
		if is_nan(qlen) or qlen < ANIM_QUAT_MIN:
			push_error("Models.clip: entry %d record %d rotation %d cannot be normalized (|q|=%f)" % [
				entry, ridx, i, qlen])
			return {}
		# Mode-2 values are control points: their magnitudes affect the blend.
		# ModelView normalizes the evaluated result before giving it to Godot.
		rotations[i] = q if quat_mode == 2 else q / qlen
	p += nq * 16

	# Full row-major scale/shear matrices. Small and negative determinants are
	# valid (authored scale/reflection), not evidence of a misaligned payload.
	# ModelView preserves all nine elements when composing its affine palette.
	var of := buf.slice(p, p + nu * 36).to_float32_array()
	var others: Array[PackedFloat32Array] = []
	others.resize(nu)
	for i in nu:
		others[i] = of.slice(i * 9, i * 9 + 9)
	return {
		"id": rid, "times_pos": times_pos, "times_rot": times_rot,
		"times_other": times_other, "positions": positions,
		"rotations": rotations, "others": others,
		"pos_mode": pos_mode, "quat_mode": quat_mode,
		"scale_mode": scale_mode,
		"pos_tsel": pos_tsel, "quat_tsel": quat_tsel,
		"scale_tsel": scale_tsel,
	}

## One sampled record, in the SAME shape the variable-length path returns so
## no caller needs to know which variant it came from. Every channel shares
## one time array here, because every channel is sampled on the same frames.
func _clip_sampled_record(entry: int, buf: PackedByteArray, dir: Array[Dictionary],
		sec: int, j: int, ridx: int) -> Dictionary:
	var off := sec + int(dir[j]["rel"])
	var span := _span_sec(dir, j, buf.size(), sec)
	if off < 0 or span < ANIM_SAMPLED_HEADER or off + span > buf.size() \
			or (span - ANIM_SAMPLED_HEADER) % ANIM_SAMPLED_KEY != 0:
		push_error("Models.clip: entry %d sampled record %d has invalid span %d" % [entry, ridx, span])
		return {}
	var n := (span - ANIM_SAMPLED_HEADER) / ANIM_SAMPLED_KEY
	if n <= 0 or n > MAX_KEYFRAMES:
		push_error("Models.clip: entry %d sampled record %d implies %d keys" % [entry, ridx, n])
		return {}
	var times := PackedFloat32Array()
	var positions := PackedVector3Array()
	var rotations: Array[Quaternion] = []
	var others: Array[PackedFloat32Array] = []
	times.resize(n)
	positions.resize(n)
	rotations.resize(n)
	others.resize(n)
	var kf := buf.slice(off + ANIM_SAMPLED_HEADER, off + ANIM_SAMPLED_HEADER + n * ANIM_SAMPLED_KEY).to_float32_array()
	const KF := ANIM_SAMPLED_KEY / 4
	var prev := -INF
	for i in n:
		var b := i * KF
		var t := kf[b]
		if is_nan(t) or t < prev:
			push_error("Models.clip: entry %d sampled record %d time %d is %f, not ascending" % [
				entry, ridx, i, t])
			return {}
		prev = t
		times[i] = t
		positions[i] = Vector3(kf[b + 1], kf[b + 2], kf[b + 3])
		var q := Quaternion(kf[b + 4], kf[b + 5], kf[b + 6], kf[b + 7])
		var ql := sqrt(q.x * q.x + q.y * q.y + q.z * q.z + q.w * q.w)
		if is_nan(ql) or ql < ANIM_QUAT_MIN:
			push_error("Models.clip: entry %d sampled record %d rotation %d cannot be normalized (|q|=%f)" % [
				entry, ridx, i, ql])
			return {}
		rotations[i] = q / ql
		others[i] = kf.slice(b + 8, b + KF)
	return {"id": buf.decode_u32(off), "times_pos": times, "times_rot": times,
		"times_other": times, "positions": positions, "rotations": rotations,
		"others": others,
		# A sampled record declares no modes and no selectors: its keys are
		# dense whole-pose frames, and linear between adjacent frames is the
		# only reading. The fields exist so both record shapes carry the same
		# keys and a consumer never has to probe.
		"pos_mode": 1, "quat_mode": 1, "scale_mode": 1,
		"pos_tsel": -1, "quat_tsel": -1, "scale_tsel": -1}

## The rule 05-02 measured: the maximum, across all records, of that
## record's last translate-track time. 0.0 for a non-clip or any malformed
## entry -- clip() already refuses those, so this just forwards its
## "length" field or the safe default.
func clip_length(entry: int) -> float:
	var c := clip(entry)
	if c.is_empty():
		return 0.0
	return float(c["length"])

## Raw stored bytes for entry's per-bone AnimationTransformTrackKeys
## records, concatenated in directory order -- the RAW STORED bytes
## exactly as they sit in the file, not the decoded floats clip() returns.
## The `motion` fact line (verify.gd/verify_ref.py, Plan 05-05 Task 2)
## hashes these bytes for the same reason bones()'s `bones` line hashes
## bone_bytes(): both harness sides then compute the hash from offsets,
## and neither needs the other's float decoder to agree for it to mean
## anything. Redoes clip()'s own directory walk rather than returning
## bytes from clip() itself -- the same relationship bone_bytes() already
## has to bones().
func clip_bytes(entry: int) -> PackedByteArray:
	var empty := PackedByteArray()
	var length := true_length(entry)
	if length <= 0 or not magic_ok(entry):
		return empty
	var buf := _pak.read_at(_pak.entry_offset(entry), length)
	if buf.size() < length:
		return empty
	var sec := section_offset(entry)
	var dir := _directory_sec(buf, sec)
	if dir.is_empty():
		return empty
	var sec_j := -1
	for j in dir.size():
		if int(dir[j]["tag"]) == TAG_ANIMATION_SECTION:
			sec_j = j
			break
	if sec_j == -1:
		return empty
	var anim_j := _child_with_tag(dir, sec_j, TAG_ANIMATION)
	if anim_j == -1:
		return empty
	var tts_j := _child_with_tag(dir, anim_j, TAG_ANIM_TRANSFORM_TRACK_SECTION)
	if tts_j == -1:
		return empty
	var out := PackedByteArray()
	for k in _direct_children(dir, tts_j):
		if int(dir[k]["tag"]) != TAG_ANIM_TRANSFORM_TRACK_KEYS:
			continue
		var off := sec + int(dir[k]["rel"])
		var span := _span_sec(dir, k, buf.size(), sec)
		if off < 0 or span <= 0 or off + span > buf.size():
			return empty
		out.append_array(buf.slice(off, off + span))
	return out

# ---------------------------------------------------------------------
# Clip-side bone chain (05-12 Task 1). Section-aware TWINS of
# _node_u32()/strings()/object_names()/bone_names() above. These use the
# archive's mesh section; clips use section_offset(entry) instead.
# The two-hop DataExtension chain itself
# (FormBoneChannels[bone_i]-1 -> TransformChannel -> first child
# DataExtensionReference -> DataExtensionIndex-1 -> DataExtension.
# __ObjectName) is UNCHANGED -- only the section anchor differs.
#
# clip_bones()'s bone block is NOT the contiguous BONE_STRIDE-stride run
# bone_bytes() reads: measured, each TAG_BONE is its own directory node
# with its own rel (unlike kind=64's BoneSection+contiguous-Bone-block).
# So clip_bones() collects each TAG_BONE node's rel individually, the
# same directory-order scan clip()'s own bone_count already uses, rather
# than reading one bone_count*BONE_STRIDE slice.

## Section-aware twin of _node_u32(): single u32 payload word at node j's
## own rel, offset from sec instead of SECTION_OFF_MESH.
func _node_u32_sec(buf: PackedByteArray, dir: Array[Dictionary], j: int, sec: int) -> int:
	var off := sec + int(dir[j]["rel"])
	if off < 0 or off + 4 > buf.size():
		return -1
	return buf.decode_u32(off)

## Section-aware twin of strings(): identical StringTable decode, offset
## from sec instead of SECTION_OFF_MESH.
func _strings_sec(buf: PackedByteArray, dir: Array[Dictionary], sec: int) -> PackedStringArray:
	var empty := PackedStringArray()
	for j in dir.size():
		if dir[j]["tag"] != TAG_STRING_TABLE:
			continue
		var off := sec + int(dir[j]["rel"])
		if off < 0 or off + 8 > buf.size():
			return empty
		var n := buf.decode_u32(off)
		var span_bytes := _span_sec(dir, j, buf.size(), sec)
		if n < 0 or 8 + n > span_bytes:
			return empty
		var out := PackedStringArray()
		var pos := off + 8
		var end := off + span_bytes
		for i in n:
			var e := pos
			while e < end and buf[e] != 0:
				e += 1
			if e >= end:
				return empty
			out.append(buf.slice(pos, e).get_string_from_ascii())
			pos = e + 1
		return out
	return empty

## Section-aware twin of object_names(): identical DataExtension ->
## PropertySection -> Property -> ValueSection walk, offset from sec.
func _object_names_sec(buf: PackedByteArray, dir: Array[Dictionary], sec: int) -> PackedStringArray:
	var strs := _strings_sec(buf, dir, sec)
	var out := PackedStringArray()
	for j in dir.size():
		if dir[j]["tag"] != TAG_DATA_EXTENSION:
			continue
		var name := ""
		for sk in _direct_children(dir, j):
			if dir[sk]["tag"] != TAG_DATA_EXTENSION_PROPERTY_SECTION:
				continue
			for kn in _direct_children(dir, sk):
				if dir[kn]["tag"] != TAG_DATA_EXTENSION_PROPERTY:
					continue
				var key := _resolve_textid(strs, _node_u32_sec(buf, dir, kn, sec))
				if key != OBJECT_NAME_KEY:
					continue
				var value_section := -1
				var last: int = mini(kn + 1 + int(dir[kn]["children"]), dir.size())
				for vk in range(kn + 1, last):
					if dir[vk]["tag"] == TAG_DATA_EXTENSION_VALUE_SECTION:
						value_section = vk
						break
				if value_section == -1:
					continue
				var voff := sec + int(dir[value_section]["rel"]) + 4
				if voff + 4 > buf.size():
					continue
				name = _resolve_textid(strs, buf.decode_u32(voff))
		out.append(name)
	return out

## Per-bone rest transform for a kind=65 clip entry's OWN bone list --
## NOT the model's. Same 68-byte Bone record layout bones() decodes
## (TAG_BONE is shared, 0xCA5E0506, same fields at the same offsets),
## same rejection posture (out-of-range parent, non-unit quaternion both
## refuse the whole entry), but each TAG_BONE node is read at its OWN
## rel rather than a contiguous bone_count*BONE_STRIDE block -- see the
## section header comment above for why. Field shape mirrors bones()'s
## dict minus "name" (clip_bone_names() carries that, kept separate the
## same way bones()/bone_names() are two calls rather than one).
func clip_bones(entry: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var length := true_length(entry)
	if length <= 0 or not magic_ok(entry):
		return out
	var buf := _pak.read_at(_pak.entry_offset(entry), length)
	if buf.size() < length:
		return out
	var sec := section_offset(entry)
	var dir := _directory_sec(buf, sec)
	if dir.is_empty():
		return out
	var bone_nodes: Array[int] = []
	for j in dir.size():
		if int(dir[j]["tag"]) == TAG_BONE:
			bone_nodes.append(j)
	var n := bone_nodes.size()
	if n <= 0 or n > MAX_BONES:
		return out
	for i in n:
		var j: int = bone_nodes[i]
		var off := sec + int(dir[j]["rel"])
		if off < 0 or off + BONE_STRIDE > buf.size():
			push_error("Models.clip_bones: entry %d bone node %d runs past the entry" % [entry, j])
			return []
		var parent := buf.decode_s32(off)
		if parent < 0 or parent >= n:
			push_error("Models.clip_bones: entry %d bone %d has out-of-range parent %d (of %d)" % [entry, i, parent, n])
			return []
		var pos := Vector3(buf.decode_float(off + 4), buf.decode_float(off + 8), buf.decode_float(off + 12))
		var q := Quaternion(buf.decode_float(off + 16), buf.decode_float(off + 20), buf.decode_float(off + 24), buf.decode_float(off + 28))
		var qlen := sqrt(q.x * q.x + q.y * q.y + q.z * q.z + q.w * q.w)
		if is_nan(qlen) or absf(qlen - 1.0) > BONE_QUAT_EPS:
			push_error("Models.clip_bones: entry %d bone %d rotation is not a unit quaternion (|q|=%f)" % [entry, i, qlen])
			return []
		var ss := PackedFloat32Array()
		ss.resize(9)
		for k in 9:
			ss[k] = buf.decode_float(off + 32 + k * 4)
		var b := Basis(Vector3(ss[0], ss[3], ss[6]), Vector3(ss[1], ss[4], ss[7]), Vector3(ss[2], ss[5], ss[8]))
		out.append({
			"parent": parent,
			"parent_effective": -1 if parent == i else parent,
			"position": pos,
			"rotation": q,
			"scale_shear": ss,
			"rest": Transform3D(Basis(q) * b, pos),
		})
	return out

## Resolved bone name per bone in clip_bones() order -- the section-aware
## twin of bone_names(), same two-hop chain, same honest-empty-on-
## unresolved posture (D-19: nothing is substituted for a bone the chain
## does not resolve). bone_count here is clip_bones()'s own TAG_BONE
## node count, not a bone_bytes()-style contiguous-block division -- see
## the section header comment above.
func clip_bone_names(entry: int) -> PackedStringArray:
	var empty := PackedStringArray()
	var length := true_length(entry)
	if length <= 0 or not magic_ok(entry):
		return empty
	var buf := _pak.read_at(_pak.entry_offset(entry), length)
	if buf.size() < length:
		return empty
	var sec := section_offset(entry)
	var dir := _directory_sec(buf, sec)
	if dir.is_empty():
		return empty
	var bone_count := 0
	for node in dir:
		if int(node["tag"]) == TAG_BONE:
			bone_count += 1
	if bone_count <= 0:
		return empty
	var names := _object_names_sec(buf, dir, sec)

	var tc_refs := PackedInt32Array()
	for j in dir.size():
		if dir[j]["tag"] != TAG_TRANSFORM_CHANNEL:
			continue
		var kids := _direct_children(dir, j)
		if not kids.is_empty() and dir[kids[0]]["tag"] == TAG_DATA_EXTENSION_REFERENCE:
			tc_refs.append(_node_u32_sec(buf, dir, kids[0], sec))
		else:
			tc_refs.append(-1)

	var fbc := PackedInt32Array()
	for j in dir.size():
		if dir[j]["tag"] != TAG_FORM_BONE_CHANNELS:
			continue
		var off := sec + int(dir[j]["rel"])
		var span_bytes := _span_sec(dir, j, buf.size(), sec)
		var count := span_bytes / 4
		if off < 0 or count < 0 or off + count * 4 > buf.size():
			push_error("Models.clip_bone_names: entry %d FormBoneChannels runs past the entry" % entry)
			return empty
		for i in count:
			fbc.append(buf.decode_u32(off + i * 4))
		break

	var out := PackedStringArray()
	out.resize(bone_count)
	for i in bone_count:
		out[i] = ""
		if i >= fbc.size():
			continue
		var channel := fbc[i] - 1
		if channel < 0 or channel >= tc_refs.size():
			continue
		var ref_raw := tc_refs[channel]
		if ref_raw < 0:
			continue
		var ext := ref_raw - 1
		if ext < 0 or ext >= names.size():
			continue
		out[i] = names[ext]
	return out

## Binds clip()'s records[] to clip_bones() by DIRECTORY POSITION,
## WITHIN THIS SINGLE FILE ONLY -- record i (the i-th
## AnimationTransformTrackKeys child of AnimationTransformTrackSection,
## the same order clip()'s own `records` array is built in) is bone i
## (the i-th TAG_BONE node, the same order clip_bones() is built in).
## This is NEVER a cross-file join -- clip_track_bone() never touches a
## model entry, and binding a clip track to a MODEL bone happens only in
## ModelView.build_animation(), by NAME, never by this index. Refuses
## (empty array, push_error naming both counts) when record count does
## not equal bone count -- measured exception: FX_E_IDLE_BH.GRN (2583)
## and FX_G_IDLE_BH.GRN (2585) each declare 12 bones but 24 records
## (duplicated ids), so a positional bind there would be a guess, not a
## resolution, and is refused rather than truncated or paired arbitrarily.
func clip_track_bone(entry: int) -> PackedInt32Array:
	var c := clip(entry)
	var bl := clip_bones(entry)
	if c.is_empty() or bl.is_empty():
		return PackedInt32Array()
	var records: Array = c["records"]
	if records.size() != bl.size():
		push_error("Models.clip_track_bone: entry %d has %d records but %d bones -- refusing to bind by directory position (count mismatch)" % [entry, records.size(), bl.size()])
		return PackedInt32Array()
	var out := PackedInt32Array()
	out.resize(records.size())
	for i in records.size():
		out[i] = i
	return out

## The 13 German weapon-category tokens ATTACK_* clip names carry,
## longest-token-first (2H_AXT before 2H, KLINGENWAFFEN before nothing
## shorter overlaps it) so a compound token is never shadowed by a
## shorter one nested inside it. D-07: attack animation names encode a
## weapon category (ATTACK_1H_A, ATTACK_2H_A, ATTACK_2H_AXT_A/B,
## ATTACK_2WAFFEN_A/B, ATTACK_ARMBRUST_A, ATTACK_BH_A, ...). Decode and
## record the category here; nothing in this file or godot-port/view/
## selects an animation from gear a character is carrying -- no
## equipment or weapon system exists yet, and a selection rule built
## without one would be untestable invention. That wiring is the
## combat phase's job.
const CLIP_CATEGORIES := [
	"KLINGENWAFFEN", "ARMBRUST", "PEITSCHE", "2WAFFEN", "2H_AXT",
	"BOGEN", "DOLCH", "STAB", "WURF", "AXT", "BH", "1H", "2H",
]

## First CLIP_CATEGORIES token found as an underscore-delimited word in
## name (case-sensitive -- the pak's own names are already upper-case),
## checked longest-first so "2H_AXT" wins over the "2H" nested inside
## it. Empty string if none match (e.g. GLAD_PICKUP.GRN). ponytail:
## this is a substring match over an artist naming convention, not a
## shipped binding table (D-02) -- motions.pak was opened and refuted
## as that table (see the grn-clip-categories findings row); ceiling is
## "wrong category if a future name introduces a token this list
## doesn't cover".
func clip_category(name: String) -> String:
	var wrapped := "_" + name.trim_suffix(".GRN") + "_"
	for token in CLIP_CATEGORIES:
		if wrapped.find("_" + token + "_") != -1:
			return token
	return ""

## Every KIND_MOTION entry whose name begins with prefix, as
## {entry: int, name: String, action: String, category: String}.
## `action` is the portion of the name between prefix and the matched
## category token (e.g. "ATTACK" for "GLAD_ATTACK_2H_AXT_A.GRN" with
## prefix "GLAD"); category is clip_category(name), empty string if no
## token matched. prefix is a parameter, never a literal character name
## compared in a conditional here (D-03).
func clip_catalogue(prefix: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for entry in _pak.count():
		if kind_of(entry) != KIND_MOTION:
			continue
		var name := entry_name(entry)
		if not name.begins_with(prefix):
			continue
		var category := clip_category(name)
		var body := name.trim_suffix(".GRN").substr(prefix.length()).trim_prefix("_")
		var action := body
		var token_at := body.find(category) if category != "" else -1
		if token_at != -1:
			action = body.substr(0, token_at).trim_suffix("_")
		out.append({"entry": entry, "name": name, "action": action, "category": category})
	return out


## The image each Texture node names, in the file's own texture order.
##
## The chain is the one bone_names() already walks, one hop shorter: a
## TextureSection's children run in fours -- wrapper, 0xCA5E0305, Texture,
## then a DataExtensionReference -- and that reference's ref_raw, minus one,
## indexes the DataExtension list. Where a bone asks that extension for
## __ObjectName, a texture asks for __FileName and gets the authoring path.
##
## Returned VERBATIM, backslashes and drive letters included. Resolving one to
## an installed image is the caller's job and is not a filename match: the
## authoring names say `.bmp` where texture.pak says `.tga`, so the join is on
## the STEM. See Sacred.Textures.find_model_texture().
##
## An entry with no TextureSection yields an empty array; a texture whose
## reference does not resolve yields "" in place, so the array's length always
## equals the file's texture count and indices stay meaningful.
func _decode_texture_names(entry: int) -> PackedStringArray:
	var empty := PackedStringArray()
	var length := true_length(entry)
	if length <= 0 or not magic_ok(entry):
		return empty
	var buf := _pak.read_at(_pak.entry_offset(entry), length)
	if buf.size() < length:
		return empty
	var dir := _directory(buf)
	if dir.is_empty():
		return empty
	var files := _extension_values(entry, FILE_NAME_KEY)
	var out := PackedStringArray()
	for j in dir.size():
		if dir[j]["tag"] != TAG_TEXTURE:
			continue
		# the reference is the Texture's next sibling in directory order
		var name := ""
		if j + 1 < dir.size() and dir[j + 1]["tag"] == TAG_DATA_EXTENSION_REFERENCE:
			var ref := _node_u32(buf, dir, j + 1)
			if ref > 0 and ref - 1 < files.size():
				name = files[ref - 1]
		out.append(name)
	return out


## Material binding, and the reason a multi-material model can be split.
##
## The ModelSection's children run in fives -- 0xCA5E0E02, 0E03, 0E05, 0E04,
## 0E06 -- one group per DRAW BATCH, and 0E02's payload is
## `{u32 mesh_index, u32 material_index, f32, f32}` with the material index
## ONE-BASED into texture_names(). The triangle count is the second u32 of
## 0E04.
##
## Measured on GLADIATOR.GRN: six groups over three meshes and six materials,
## with 212 + 230 + 260 + 258 + 350 + 385 = 1695 triangles -- exactly the
## entry's own triangle total. That equality is the check, and it is not one
## a wrong field can pass by luck.
##
## -> [{mesh:int, material:int (0-based, -1 if unset), triangles:int}] in the
## file's own group order. Empty when the entry has no ModelSection.
const TAG_MODEL_GROUP := 0xCA5E0E02
const TAG_MODEL_GROUP_COUNT := 0xCA5E0E04
## The group's OWN triangle list: u32 count, then 16 bytes per triangle whose
## first u32 is that triangle's index INTO ITS SUBMESH's triangle array.
##
## This is what removes the last assumption from the material chain. The port
## used to slice the submesh's triangles in group order and hope the groups were
## laid out contiguously; they are not. GLADIATOR's leg submesh has 442
## triangles split 212 skin / 230 boot, and the boot's indices run 28..441
## INTERLEAVED with the skin's -- so a contiguous slice put half a boot on a
## thigh and sampled the empty grey background of the wrong image.
##
## The check is exact rather than statistical: across the groups of each submesh
## the indices cover 0..n-1 EXACTLY ONCE. Measured on GLADIATOR's three
## submeshes -- 442, 868 and 385 triangles, 442/868/385 distinct indices, no
## gaps and no repeats.
const TAG_MODEL_GROUP_TRIS := 0xCA5E0E06
const GROUP_TRI_STRIDE := 16

## MaterialSection (0xCA5E0D01) -> Material (0xCA5E0D00) -> texture reference.
##
## THE LINK A DRAW BATCH ACTUALLY USES, and it is NOT index equality. A group's
## material number indexes the MATERIAL list; the material then names a TEXTURE.
## Reading the material number as a texture number instead was wrong in a way
## that renders: GLADIATOR's head batch landed on the body image, an arm batch
## on the boots image, and a leg on the head image, while every batch still had
## SOME plausible leather on it.
##
## Layout, fixed by exact arithmetic rather than by shape. GLADIATOR carries one
## MaterialSection with 18 children, six Materials, and six Texture nodes, and
## the material records are a uniform 16 bytes starting where the last Texture
## record ends:
##
##   +0   u32  0
##   +4   u32  texture reference, ONE-BASED     <- the link
##   +8   u32  1
##   +12  u32  a name/extension reference
##
## The six references read 2, 6, 1, 3, 4, 5 -- a PERMUTATION of 1..6, which is
## exactly why index equality looked right on a corpus census and produced a
## scrambled character on screen. A permutation is also the check: an entry
## whose materials do not reference distinct textures in range is rejected here
## rather than half-applied.
const TAG_MATERIAL_SECTION := 0xCA5E0D01
const TAG_MATERIAL := 0xCA5E0D00
const MATERIAL_TEXTURE_OFF := 4


## Per MATERIAL index (0-based, file order), the 0-based TEXTURE index it names,
## or -1 where the reference is out of range. Empty when the entry declares no
## materials, which is not an error -- a single-texture model needs no table.
func _decode_material_textures(entry: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	var length := true_length(entry)
	if length <= 0 or not magic_ok(entry):
		return out
	var buf := _pak.read_at(_pak.entry_offset(entry), length)
	if buf.size() < length:
		return out
	var dir := _directory(buf)
	if dir.is_empty():
		return out
	var textures := 0
	for j in dir.size():
		if dir[j]["tag"] == TAG_TEXTURE:
			textures += 1
	for j in dir.size():
		if dir[j]["tag"] != TAG_MATERIAL:
			continue
		var o := _mesh_section + int(dir[j]["rel"]) + MATERIAL_TEXTURE_OFF
		if o + 4 > buf.size():
			out.append(-1)
			continue
		var ref := int(buf.decode_u32(o))
		# ONE-BASED, and out of range means "not a texture reference", not
		# "clamp it to something" -- a wrong slot is a confidently wrong skin.
		out.append(ref - 1 if ref >= 1 and ref <= textures else -1)
	return out

## Per GROUP (material_groups() order), the DRAWABLE submesh it belongs to --
## the same index space mesh_arrays()'s `vertex_mesh` uses. -1 where the group
## names no drawable mesh. Empty when the entry states no pairing.
##
## WHY THIS EXISTS. A group's own `mesh` field is NOT this reader's submesh
## number, and the two orders differ per file with no single rule: GLADIATOR
## and DWARF are a 3-cycle, WALDELFE_DARK a transposition, SERAPHIM the
## identity. view/model_view.gd used to reconcile them by TRIANGLE COUNT and
## refuse the split whenever two submeshes had the same face count -- which
## collapsed 143 of 1567 entries onto a single surface, and rendered the twelve
## that name more than one texture (THIEF2_FEM, ELVE_SORCESS ...) as flat
## untextured clay, because a merged surface has no one material to carry.
##
## THE FILE STATES THE MAPPING. `group.mesh` is a 0-based index into the
## FormMesh list, and each FormMesh node's int32 payload is the 1-BASED index
## of its Mesh node counted over ALL Mesh nodes in directory order -- the very
## same reference _pair_by_reference() already trusts for bone lists, read here
## for a second purpose rather than re-derived.
##
## MEASURED, over every entry carrying groups: on 1563 of 1565 the submesh this
## resolves to has EXACTLY the triangle total its groups declare. The two that
## disagree -- SERABFG.GRN and EDLST_RUND_GESCHL_KLEIN.GRN -- resolve to the
## same submesh the count rule picked and disagree only on the count itself,
## each declaring a single triangle against a 114- and an 80-triangle mesh. So
## the join is unanimous and the residue is those two files' own group data.
func _decode_group_submesh(entry: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	var length := true_length(entry)
	if length <= 0 or not magic_ok(entry):
		return out
	var buf := _pak.read_at(_pak.entry_offset(entry), length)
	if buf.size() < length:
		return out
	var dir := _directory(buf)
	if dir.is_empty():
		return out

	# FormMesh payloads, in directory order -- the index space `group.mesh` uses.
	var pay := PackedInt32Array()
	for j in dir.size():
		if dir[j]["tag"] == TAG_FORM_MESH:
			var o := _mesh_section + int(dir[j]["rel"])
			if o + 4 > buf.size():
				return out
			pay.append(buf.decode_s32(o))
	if pay.is_empty():
		return out

	# all-Mesh-node index -> drawable submesh index. A Mesh node missing any of
	# the three geometry children is skipped by mesh_arrays() too, so both sides
	# count the same meshes and skip the same ones.
	var all2port := {}
	var all_i := -1
	var port_i := 0
	for j in dir.size():
		if dir[j]["tag"] != TAG_MESH:
			continue
		all_i += 1
		if _child_with_tag(dir, j, TAG_MESH_VERTICES) == -1 \
				or _child_with_tag(dir, j, TAG_MESH_NORMALS) == -1 \
				or _child_with_tag(dir, j, TAG_MESH_TRIANGLES) == -1:
			continue
		all2port[all_i] = port_i
		port_i += 1

	for g in material_groups(entry):
		var gm: int = g["mesh"]
		if gm < 0 or gm >= pay.size():
			out.append(-1)
			continue
		out.append(int(all2port.get(pay[gm] - 1, -1)))
	return out


func _decode_material_groups(entry: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var length := true_length(entry)
	if length <= 0 or not magic_ok(entry):
		return out
	var buf := _pak.read_at(_pak.entry_offset(entry), length)
	if buf.size() < length:
		return out
	var dir := _directory(buf)
	if dir.is_empty():
		return out
	for j in dir.size():
		if dir[j]["tag"] != TAG_MODEL_GROUP:
			continue
		var base := _mesh_section + int(dir[j]["rel"])
		if base + 8 > buf.size():
			continue
		var mesh := buf.decode_u32(base)
		var mat := buf.decode_u32(base + 4)
		# the triangle count is in the group's own 0xCA5E0E04 child
		var tris := -1
		var last: int = mini(j + 1 + int(dir[j]["children"]), dir.size())
		for k in range(j + 1, last):
			if dir[k]["tag"] != TAG_MODEL_GROUP_COUNT:
				continue
			var o := _mesh_section + int(dir[k]["rel"]) + 4
			if o + 4 <= buf.size():
				tris = buf.decode_u32(o)
			break
		if tris < 0:
			continue
		# The group's own triangle indices, so nothing downstream has to guess
		# how the submesh's triangles are shared out.
		var picks := PackedInt32Array()
		for k2 in range(j + 1, last):
			if dir[k2]["tag"] != TAG_MODEL_GROUP_TRIS:
				continue
			var q := _mesh_section + int(dir[k2]["rel"])
			if q + 4 > buf.size():
				break
			var cnt := buf.decode_u32(q)
			if cnt != tris or q + 4 + cnt * GROUP_TRI_STRIDE > buf.size():
				break
			for t in cnt:
				picks.append(buf.decode_u32(q + 4 + t * GROUP_TRI_STRIDE))
			break
		out.append({"mesh": mesh, "material": mat - 1, "triangles": tris,
			"tri_index": picks})
	return out
