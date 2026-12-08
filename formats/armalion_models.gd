## Armalion-dialect model field readers, separated from the general Models
## reader (formats/models.gd) so the shared format layer carries no knowledge
## of the 2001 build's motion fields. Every caller is Armalion code; the
## mesh_root gate is a defensive no-op for any non-Armalion archive.
## `models` is intentionally untyped (duck-typed) so any Models-shaped reader
## works; locals carry explicit types because the calls return Variant.
const MESH_ROOT := 1264


## December 41863C fields 2-4 are signed integers, not Gold parameters.
static func travel_fields(models, model_entry: int, motion: int) -> Vector3i:
	var absent := Vector3i(-1, -1, -1)
	if models.mesh_root() != MESH_ROOT: return absent
	var entry: int = models.native_motion_entry(model_entry, motion)
	if entry < 0 or models.true_length(entry) < 84: return absent
	var pak = models.pak()
	var params: PackedByteArray = pak.read_at(pak.entry_offset(entry) + 72, 12)
	if params.size() != 12: return absent
	return Vector3i(params.decode_s32(0), params.decode_s32(4), params.decode_s32(8))


## September 415200/4152C0 read integer finish/contact times from MDL v3.
## The embedded Granny duration controls sampled pose, not the event countdown.
static func attack_clock(models, model_entry: int, motion: int) -> Vector3i:
	const INVALID := Vector3i(-1, 0, 0)
	if models.mesh_root() != MESH_ROOT: return INVALID
	var entry: int = models.native_motion_entry(model_entry, motion)
	if entry < 0 or models.true_length(entry) < 68: return INVALID
	var pak = models.pak()
	var data: PackedByteArray = pak.read_at(pak.entry_offset(entry) + 48, 20)
	if data.size() != 20: return INVALID
	var duration: int = data.decode_s32(0)
	var contact: int = data.decode_s32(16)
	return Vector3i(entry, duration, contact) if duration > 0 and contact >= 0 and contact <= duration else INVALID
