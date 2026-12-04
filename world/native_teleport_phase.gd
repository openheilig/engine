extends RefCounted
## LGP 843719E initializes both 774/775; 84366F0 advances one stage per tick.
const ANGLE_LIMIT := 6.2831854820251465
const HOLD := 0.30000001192092896
const SPARK := "PARTICLE_SPARK02.TGA"
const PARTICLES := 500
const RETIRED := 6


static func start() -> PackedFloat32Array:
	# stage, angular extent, vertical extent, remaining hold.
	return PackedFloat32Array([0.0, 0.0, 0.0, HOLD])


## Stage 2 → 3 is the single source event8 transport point. The destination
## effect uses the same visual timeline but does not own a caster to move.
static func advance(state: PackedFloat32Array, elapsed: float, rate: float) -> bool:
	if state.size() != 4 or not is_finite(elapsed) or elapsed < 0.0 \
			or elapsed > 1.0 or not is_finite(rate) or rate <= 0.0:
		return false
	var step := Vector2(elapsed * rate, 0).x
	match int(state[0]):
		0:
			if state[1] >= ANGLE_LIMIT: state[0] = 1.0
			else: state[1] += step * 6.0
		1:
			if state[2] >= 50.0: state[0] = 2.0
			else: state[2] += step * 25.0
		2, 3:
			state[3] -= step
			if state[3] <= 0.0:
				var transfer := state[0] == 2.0
				state[0] += 1.0
				state[3] = HOLD if transfer else 1.5
				return transfer
		4:
			if state[2] <= 0.0: state[0] = 5.0
			else: state[2] -= step * 25.0
		5:
			if state[1] <= 0.0: state[0] = RETIRED
			else: state[1] -= step * 6.0
	return false
