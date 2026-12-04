extends RefCounted
## 82FB128 emits kind823 at an independently scattered point; 845804E and
## 84576D0 own its delayed fall and one transition into impact.
const INITIAL_OFFSET := Vector2(-100, 500)
const VELOCITY := Vector2(160, -800)
const ROCK := "gibs01.grn"
const TEXTURES := ["PARTICLE_SMOKE04.TGA", "C_LAVA00.TGA", "FX_KRATER01.TGA", "FX_KRATER02.TGA"]

var point: Vector2i
var delay: float
var age := 0.0
var offset := INITIAL_OFFSET
var phase := 0


static func start(center: Vector2i, rolls: Vector3i) -> RefCounted:
	if mini(rolls.x, mini(rolls.y, rolls.z)) < 0: return null
	var drop := new()
	drop.point = center + Vector2i(120 - rolls.x % 241, 120 - rolls.y % 241)
	drop.delay = Vector2((rolls.z % 801) * 0.001, 0).x
	return drop


## The tick that starts the fall does not also advance its offset.
func advance(elapsed: float) -> bool:
	if not is_finite(elapsed) or elapsed <= 0.0 or phase >= 2: return false
	age = Vector2(age + elapsed, 0).x
	if phase == 0:
		if age >= delay: phase = 1
		return false
	offset += VELOCITY * elapsed
	if offset.y > 0.0: return false
	phase = 2
	return true
