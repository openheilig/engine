extends RefCounted
## LGP 847BDCA/847BA10/847BC12 fields 6720..6736.
## The caller owns the allocated reference and the authored world pose.
const TYPE := 866
const SOUND := 2082


static func initial() -> Dictionary:
	return {"phase": Vector3.ZERO, "rising": true}


static func advance(state: Dictionary, seconds: float) -> bool:
	var phase: Vector3 = state["phase"] # age, rotation, diffuse envelope
	var rising: bool = state["rising"]
	var envelope := float(phase.z) + seconds * (3.0 if rising else -0.75)
	var rotation := float(phase.y) + 2.0 * seconds
	state["phase"] = Vector3(float(phase.x) + seconds,
		rotation - 6.2831855 if rotation > 6.2831855 else rotation,
		clampf(envelope, 0.0, 1.0))
	if rising and envelope > 1.0:
		state["rising"] = false
	return rising or envelope >= 0.0


static func valid(state: Variant) -> bool:
	if not state is Dictionary or state.size() != 2 or not state.get("phase") is Vector3 \
			or not state.get("rising") is bool:
		return false
	var phase: Vector3 = state["phase"]
	return phase.is_finite() and phase.x >= 0.0 and phase.y >= 0.0 and phase.y <= 6.2831855 \
		and phase.z >= 0.0 and phase.z <= 1.0
