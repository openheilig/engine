extends RefCounted
## LGP 844BCFC/844CD3C/844D444. The state lives with the named script object,
## not the renderer: streamed-out frames must not restart its ramp or crossfade.

const KEY := "region20_stargate"
const CREATE_OFFSET := 488596
const DELETE_OFFSET := 30286
const HANDLE := "res:17286"
const TYPE := 802
const CELL := Vector2i(3984, 1811)
const ANGLE := 0.7853981852531433
const TEXTURES := ["MINIMAP058028.TGA", "MINIMAP063031.TGA", "MINIMAP049032.TGA", "MINIMAP034035.TGA",
	"MINIMAP061032.TGA", "MINIMAP044044.TGA", "MINIMAP044043.TGA", "MINIMAP044042.TGA", "MINIMAP044041.TGA",
	"MINIMAP045044.TGA", "MINIMAP050036.TGA", "MINIMAP050035.TGA", "MINIMAP050037.TGA", "MINIMAP051034.TGA",
	"MINIMAP051035.TGA", "MINIMAP051036.TGA", "FX_WHIRL01.TGA", "FX_WHIRL02.TGA"]


static func mount(pak: Sacred.Pak) -> Array[Image]:
	var images: Array[Image] = []
	for name: String in TEXTURES:
		var entry := Sacred.TextureFormat.find_model_texture(pak, name)
		var image := Sacred.TextureFormat.decode_texture(pak, entry, false) if entry >= 0 else null
		if image == null: return []
		images.append(image)
	return images


static func create_record(record: Dictionary) -> bool:
	return record.get("offset") == CREATE_OFFSET and record.get("op") == ScriptVM.OP_CREATE_OBJECT \
		and record.get("length") == 33 and record.get("args") == [[1, HANDLE], [2, TYPE], [4, Vector3i(CELL.x, CELL.y, 0)]]


static func create(reference: int, rng: RandomNumberGenerator) -> Dictionary:
	# shortcut: the original uses process rand(); keep a separate saved visual stream
	# until an owned retail RNG trace can supply the same texture selection sequence.
	return {"reference": reference, "motion": Vector4(0, 0, ANGLE, ANGLE), "cycle": 0, "ramp": 0.0,
		"frames": Vector4i(rng.randi_range(0, 15), rng.randi_range(0, 15), 15, 0), "rng": rng.state}


static func advance(row: Dictionary, seconds: float, rng: RandomNumberGenerator) -> void:
	if seconds <= 0.0 or seconds > 1.0: return
	# x = fade cycle seconds, y = ripple radians, zw = whirl radians.
	var motion: Vector4 = row["motion"]
	motion.x += seconds
	motion.y += seconds * 5.0
	if motion.y > 6.2831855: motion.y -= 6.2831855
	var scale_progress := minf(1.0, float(row["ramp"]) + seconds * 0.5)
	var angular_step := seconds * (0.1 if scale_progress <= 0.1 else 1.0 / scale_progress)
	motion.z += angular_step * 0.30000001
	motion.w += angular_step * 0.40000001
	var frames: Vector4i = row["frames"]
	var cycle: int = row["cycle"]
	match cycle:
		0:
			if motion.x > 3.0: cycle = 1
		1:
			frames.w = mini(15, int((motion.x - 3.0) * 15.9))
			if motion.x > 4.0: cycle = 2
		2:
			frames.z = maxi(0, int((5.0 - motion.x) * 15.9))
			if motion.x > 5.0:
				rng.state = row["rng"]
				frames = Vector4i(frames.y, rng.randi_range(0, 15), 15, 0)
				row["rng"] = rng.state
				motion.x = 0.0
				cycle = 0
	row["motion"] = motion
	row["cycle"] = cycle
	row["frames"] = frames
	row["ramp"] = scale_progress


static func valid(row: Variant, next_reference: int) -> bool:
	if not row is Dictionary or row.size() != 6 or not row.get("reference") is int \
			or row["reference"] < 17 or row["reference"] >= next_reference or not row.get("rng") is int \
			or not row.get("cycle") is int or row["cycle"] < 0 or row["cycle"] > 2 \
			or not row.get("motion") is Vector4 or not row["motion"].is_finite() \
			or not row.get("ramp") is float or not is_finite(row["ramp"]) or row["ramp"] < 0.0 or row["ramp"] > 1.0 \
			or not row.get("frames") is Vector4i:
		return false
	var motion: Vector4 = row["motion"]
	var frames: Vector4i = row["frames"]
	return motion.x >= 0.0 and motion.x <= 5.0 and motion.y >= 0.0 and motion.y <= 6.2831855 \
		and frames[frames.min_axis_index()] >= 0 and frames[frames.max_axis_index()] <= 15
