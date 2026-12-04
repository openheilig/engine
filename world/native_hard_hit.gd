extends RefCounted
## FX887 (Wood Elf hard hit) source body: the event104 endpoints, the
## first-update ring layout (847F500), and the 84272FE stepper/retirement.
## Address-keyed sources: packet producer 81D3352/81D6424 (type104, C=+0x20,
## D=+0x2C), event write 84BB58C (index0 = C+20D, index1 = C-20D, center
## 84BB4C2), reset 847FB24, update 847F500, stepper 84272FE.
## Native float32 stores are kept explicit; the retained short-rail fixtures
## agree with binary64 intermediates before those stores.
const RECORDS := 30
const RING_RADIUS := 3.0
const VELOCITY := 0.699999988079071            # 0x3F333333
const BEAM_HALF := 20.0
const ALPHA_RATE := -180.0
const SIZE_RATE := 0.5

var center := Vector3.ZERO                    # obj+8..16
var p0 := Vector3.ZERO                        # obj+0x38 = C+20D
var p1 := Vector3.ZERO                       # obj+0x44 = C-20D
var age := 0.0                               # obj+0x1A40
var alive := false                            # obj+0x1A44
var records: Array[Dictionary] = []           # 30 rows of pos/vel/size/alpha
var _ring := PackedFloat32Array()             # 83CD0D0 stored rows S[j][i]


func _init() -> void:
	_ring.resize(9)


static func f32(value: float) -> float:
	var exact := PackedFloat32Array([value])
	return exact[0]


## 847FB24 via 84BBAD4: age latch 0, alive 1, params row zeroed with
## [1]=-180 and [2]=+0.5. Called after every event104 packet.
## On reuse, the old particles still draw until the first positive update.
func reset() -> void:
	age = 0.0
	alive = true


## 84BB58C packet write: endpoints are C+20*D and C-20*D; D arrives already
## normalised with z forced to 0 (81D6448), never re-normalised here.
func apply_event104(c: Vector3, d: Vector3) -> void:
	center = c
	p0 = Vector3(f32(c.x + BEAM_HALF * d.x), f32(c.y + BEAM_HALF * d.y),
		f32(c.z + BEAM_HALF * d.z))
	p1 = Vector3(f32(c.x - BEAM_HALF * d.x), f32(c.y - BEAM_HALF * d.y),
		f32(c.z - BEAM_HALF * d.z))


## 847F960 / 842B7AC: carry only the fields used by this visual body.
## Fresh native prelayout slots are placeholders; a reused effect has real rows.
func snapshot() -> Dictionary:
	return {"age": age, "alive": alive, "center": center, "p0": p0, "p1": p1,
		"records": records.duplicate(true)}


func restore(state: Variant) -> String:
	if not state is Dictionary or state.size() != 6 or not state.get("alive") is bool \
			or not _is_f32(state.get("age")) or state["age"] < 0.0:
		return "invalid Hard Hit snapshot age/alive"
	for key: String in ["center", "p0", "p1"]:
		if not state.get(key) is Vector3 or not state[key].is_finite():
			return "invalid Hard Hit snapshot " + key
	var rows: Variant = state.get("records")
	if not rows is Array or (rows.size() != RECORDS and not (state["age"] == 0.0 and rows.is_empty())):
		return "invalid Hard Hit snapshot particle count"
	for row: Variant in rows:
		if not row is Dictionary or row.size() != 4 \
				or not row.get("pos") is Vector3 or not row["pos"].is_finite() \
				or not row.get("vel") is Vector3 or not row["vel"].is_finite() \
				or not _is_f32(row.get("size")) or row["size"] < 3.0 \
				or not _is_f32(row.get("alpha")) or row["alpha"] > 255.0:
			return "invalid Hard Hit snapshot particle"
		# The last step may leave a live effect with no drawable particles.
		if not state["alive"] and row["alpha"] > 0.0:
			return "retired Hard Hit snapshot has a live particle"
	var restored: Array[Dictionary] = []
	restored.resize(rows.size())
	for index in rows.size():
		restored[index] = rows[index].duplicate() # Each accepted field is a value.
	age = state["age"]
	alive = state["alive"]
	center = state["center"]
	p0 = state["p0"]
	p1 = state["p1"]
	records = restored
	return ""


static func _is_f32(value: Variant) -> bool:
	return value is float and is_finite(value) and f32(value) == value


## 847F500 at 0x847F7A9/0x847F7BE: age accumulates before the stepper; the
## stepper result 0 clears the alive byte. 21522 gates the call itself on a
## strictly positive clock delta, so a zero delta never consumes a step.
func update(dt: float) -> bool:
	if not alive or not is_finite(dt) or dt <= 0.0:
		return alive
	if age == 0.0:
		_layout()
	age = f32(age + dt)
	alive = _step(dt)
	return alive


## 847F528-847F78E: runs only while the age latch is still zero, so the real
## packet endpoints are used, and a re-run after a zero-length frame is the
## same idempotent layout.
func _layout() -> void:
	var delta := Vector3(f32(p1.x - p0.x), f32(p1.y - p0.y), f32(p1.z - p0.z))
	_build_rotation(delta)
	records.resize(RECORDS)
	var rad := Vector3(0.0, 0.0, RING_RADIUS)  # 0x847F5D6 immediate 3.0f
	var inv_records := f32(1.0 / RECORDS)      # ds:0x8706190 divisor 30
	for j in RECORDS:
		var rec := {"pos": Vector3.ZERO, "vel": Vector3.ZERO, "size": 3.0, "alpha": 255.0}
		var pos := Vector3.ZERO
		var vel := Vector3.ZERO
		for i in 3:
			# 86A3A5A call A: f32(f32(j*delta) * f32(1/30))
			var along := f32(f32(float(j) * delta[i]) * inv_records)
			# 0x847F632-0x847F6E3: f32(f32(rad+P0) + along)
			pos[i] = f32(f32(rad[i] + p0[i]) + along)
			# 86A3A5A call B: f32(0.7 * rad)
			vel[i] = f32(VELOCITY * rad[i])
		rec["pos"] = pos
		rec["vel"] = vel
		rad = _rotate(rad)                       # 86923B0 + 8692380 (no offset)
		records[j] = rec


## 83CD0D0 stores the transposed Rodrigues rows S (row-major) that 86923B0
## then consumes as out_i = x*S[0][i] + y*S[1][i] + z*S[2][i], i.e. the active
## rotation R = S^T about the normalised delta axis. 86A3A5A normalises with a
## stored f32(1/len) reciprocal, and 0x8706194 holds float32 2*pi.
func _build_rotation(delta: Vector3) -> void:
	var length := f32(sqrt(delta.x * delta.x + delta.y * delta.y + delta.z * delta.z))
	if length == 0.0: # 83CD0D0 gives collapsed endpoints the identity basis.
		_ring.fill(0.0)
		_ring[0] = 1.0
		_ring[4] = 1.0
		_ring[8] = 1.0
		return
	var inverse := f32(1.0 / length)
	var axis := Vector3(f32(inverse * delta.x), f32(inverse * delta.y), f32(inverse * delta.z))
	var theta := f32(f32(TAU) / RECORDS)
	var c := f32(cos(theta))
	var s := f32(sin(theta))
	var t := 1.0 - c
	_ring[0] = f32(t * axis.x * axis.x + c)
	_ring[1] = f32(t * axis.x * axis.y + s * axis.z)
	_ring[2] = f32(t * axis.x * axis.z - s * axis.y)
	_ring[3] = f32(t * axis.y * axis.x - s * axis.z)
	_ring[4] = f32(t * axis.y * axis.y + c)
	_ring[5] = f32(t * axis.y * axis.z + s * axis.x)
	_ring[6] = f32(t * axis.z * axis.x + s * axis.y)
	_ring[7] = f32(t * axis.z * axis.y - s * axis.x)
	_ring[8] = f32(t * axis.z * axis.z + c)


## 86923B0: affine transform without translation, one f32 store per component.
func _rotate(v: Vector3) -> Vector3:
	return Vector3(f32(v.x * _ring[0] + v.y * _ring[3] + v.z * _ring[6]),
		f32(v.x * _ring[1] + v.y * _ring[4] + v.z * _ring[7]),
		f32(v.x * _ring[2] + v.y * _ring[5] + v.z * _ring[8]))


## 84272FE with params row 0 = {0, -180, +0.5, 0...}: position first, then
## size and alpha; no wrap (the caller passes a4=0 at 0x847F7C8). A record is
## stepped only when its pre-step alpha and size are both positive, and the
## effect retires exactly when no record passes that test anymore.
func _step(dt: float) -> bool:
	var stepped := false
	for rec: Dictionary in records:
		var alpha: float = rec["alpha"]
		var size: float = rec["size"]
		if alpha <= 0.0 or size <= 0.0:
			continue
		stepped = true
		var vel: Vector3 = rec["vel"]
		var pos: Vector3 = rec["pos"]
		rec["pos"] = Vector3(f32(pos.x + dt * vel.x), f32(pos.y + dt * vel.y),
			f32(pos.z + dt * vel.z))
		rec["size"] = f32(size + dt * SIZE_RATE)
		rec["alpha"] = f32(alpha + dt * ALPHA_RATE)
	return stepped


## The colour ramp at obj+0x1A48 (847FB24, constants 1/256, 32, 64 at
## 0x8706234/38/3C): R=B=trunc(i/256*32), G=trunc(i/256*64), packed with the
## alpha byte zero because the ONE/ONE batch never reads it.
static func ramp_color(index: int) -> Color:
	index = clampi(index, 0, 255)
	return Color(float((index * 32) >> 8) / 255.0, float((index * 64) >> 8) / 255.0,
		float((index * 32) >> 8) / 255.0)
