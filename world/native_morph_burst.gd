extends RefCounted
## LGP FX856/80 subtype0, source mesh stride from 842AE3C and integration
## from 8427804. The caller supplies the actual post-retype pose and RNG.
const TYPE := 856
const MAX_PARTICLES := 500
const SPARK_TEXTURE := "PARTICLE_SPARK06.TGA"
const BLOODLINES_TEXTURE := "FX_BLOODLINES.TGA"


static func from_surface(surface: PackedVector3Array, floor_z: float, draw: Callable) -> Dictionary:
	if surface.is_empty() or not is_finite(floor_z) or not draw.is_valid(): return {}
	for vertex: Vector3 in surface:
		if not vertex.is_finite(): return {}
	var count := mini(surface.size(), MAX_PARTICLES)
	var stride := surface.size() / count
	var points := PackedVector3Array()
	var velocity := PackedVector3Array()
	points.resize(count)
	velocity.resize(count)
	for index in count:
		points[index] = surface[index * stride]
		velocity[index] = Vector3(float(draw.call()) * 3.0 * 9.3132257e-10 - 3.0,
			float(draw.call()) * 3.0 * 9.3132257e-10 - 3.0, 0.0)
	return {"points": points, "velocity": velocity, "size": 5.0, "floor_z": floor_z}


static func advance(state: Dictionary, seconds: float) -> bool:
	if float(state["size"]) <= 0.0: return false
	var points: PackedVector3Array = state["points"]
	var velocity: PackedVector3Array = state["velocity"]
	var floor_z: float = state["floor_z"]
	var gravity := seconds * 150.0
	for index in points.size():
		var pos := points[index] + velocity[index] * seconds
		var next_v := velocity[index] - Vector3(0.0, 0.0, gravity)
		if pos.z <= floor_z: next_v.z = -next_v.z
		points[index] = pos
		velocity[index] = next_v
	state["points"] = points
	state["velocity"] = velocity
	state["size"] = PackedFloat32Array([float(state["size"]) - 2.0 * seconds])[0]
	return true # pre-update liveness (8427804), even on the last visible tick


static func valid(state: Variant) -> bool:
	if not state is Dictionary or state.size() != 4 or not state.get("points") is PackedVector3Array \
			or not state.get("velocity") is PackedVector3Array or state["points"].is_empty() \
			or state["points"].size() > MAX_PARTICLES or state["velocity"].size() != state["points"].size() \
			or not state.get("size") is float or not state.get("floor_z") is float \
			or not is_finite(state["size"]) or not is_finite(state["floor_z"]) \
			or state["size"] <= -0.61 or state["size"] > 5.0:
		return false
	for index in state["points"].size():
		if not state["points"][index].is_finite() or not state["velocity"][index].is_finite(): return false
	return true


static func bloodlines_rgb(elapsed: float) -> Vector3:
	# 81610EE action11 starts at elapsed zero. Preserve native packed RGB
	# even on the 256 crest, where OR'ing the bytes is not saturation.
	var value := int(sin(elapsed * 4.0) * 64.0 + 192.0)
	var packed := value | (value << 8) | (value << 16)
	return Vector3((packed >> 16) & 255, (packed >> 8) & 255, packed & 255) / 255.0
