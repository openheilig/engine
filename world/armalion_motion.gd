class_name ArmalionMotion
extends ActorMotion
## Armalion-dialect locomotion for the 2001 builds: posed-slot motion control.
## Split out of the shared ActorMotion base so the base carries no Armalion
## knowledge. The base keeps begin_armalion_pose/begin_armalion_combat_pose as
## no-op virtual seams; this subclass supplies the real behaviour, the
## from_armalion_character factory, and the _clip/action_name overrides that
## replace the old _armalion_profile branches.

const ArmalionModels := preload("res://formats/armalion_models.gd")

var _armalion_september := false
var _armalion_slots := Vector3i.ZERO


## September 43E1E0 uses 65/68; December 432C30 selects by equipped hand.
static func from_armalion_character(models: RefCounted, body: int, hand_group: int, september := false) -> ArmalionMotion:
	if models == null or body < 0 or hand_group < 0 or hand_group > 7: return null
	var control := ArmalionMotion.new()
	control._models = models
	control.model_entry = body
	control.weapon_mode = hand_group
	control.game_speed = 1.0
	control._armalion_september = september
	control._armalion_slots = Vector3i(1, 65, 68) if september else Vector3i(1, 72 + hand_group, 80 + hand_group)
	for slot: int in [control._armalion_slots.x, control._armalion_slots.y, control._armalion_slots.z]:
		var entry: int = models.native_motion_entry(body, slot)
		if entry < 0: return null
		var duration: float = models.clip_length(entry)
		if not is_finite(duration) or duration <= 0.0: return null
		control._clips[slot] = {"entry": entry, "duration": duration, "descriptor_rate": 1.0}
	control._replace(1, 1.0)
	control._sample_initial()
	return control if control.error.is_empty() else null


func _clip(motion: int) -> Dictionary:
	if _armalion_september and not _clips.has(motion) \
			and motion in [128, 129, 130, 131, 135, 136, 137, 138, 140, 141, 142, 193, 194, 195, 196, 198]:
		var clock: Vector3i = ArmalionModels.attack_clock(_models, model_entry, motion)
		var clip := {}
		if clock.x >= 0:
			var duration: float = _models.clip_length(clock.x)
			if is_finite(duration) and duration > 0.0:
				clip = {"entry": clock.x, "duration": duration, "descriptor_rate": 1.0,
					"duration_ms": clock.y, "contact_ms": clock.z}
		_clips[motion] = clip
	return _clips.get(motion, {})


func action_name() -> String:
	if sample_active == _armalion_slots.y: return "WALK"
	if sample_active == _armalion_slots.z: return "RUN"
	return "IDLE" if sample_active == _armalion_slots.x else ""


## 429490/44BEE0 begin the original quarter-second replacement envelope.
func begin_armalion_pose(row: int, rate: float) -> bool:
	if row < 0 or row > 2 or not is_finite(rate):
		return false
	var factor := _f32(rate)
	if factor <= 0.0 or not is_finite(factor): return false
	var slot := _armalion_slots[row]
	if queued == slot or (queued == 0 and active == slot): return true
	_blend(slot, 0.25, factor, 10000, 0.25, 0, false)
	_sample_initial()
	return true


func begin_armalion_combat_pose(motion: int, rate: float) -> bool:
	if not _armalion_september or not _clip(motion).has("contact_ms") \
			or not is_finite(rate) or rate <= 0.0:
		return false
	_replace(motion, rate, 1)
	_sample_initial()
	return true
