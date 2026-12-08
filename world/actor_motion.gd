class_name ActorMotion
extends RefCounted
## Authored native locomotion and ordinary melee controls. Action latches consume
## control_window(), never the renderer's old-clock sample_* phase.
## EiMove, 8197C8A, 819AB54 and 82D81DE; corroborated in Gold.
const Common := preload("res://formats/common.gd")
const ArmalionModels := preload("res://formats/armalion_models.gd")
const FLOAT_FIELDS := ["game_speed", "multiplier", "elapsed", "active_time", "queued_time",
	"active_rate", "queued_rate", "blend_duration", "blend_left", "active_evaluated",
	"queued_evaluated", "sample_active_time", "sample_queued_time", "sample_weight",
	"active_start", "queued_start", "request_argument", "request_delay"]
const INTEGER_FIELDS := ["model_entry", "weapon_mode", "mode", "active", "queued",
	"generation", "sample_active", "sample_queued", "sample_generation",
	"active_repetitions", "queued_repetitions", "active_identity", "queued_identity",
	"control_serial", "request_motion", "request_repetitions", "request_identity",
	"native_death_type"]

var mode := 2
var active := 0
var queued := 0
var elapsed := 0.0
var active_time := 0.0
var queued_time := 0.0
var active_rate := 0.0
var queued_rate := 0.0
var blend_duration := 0.0
var blend_left := 0.0
var generation := 0
## Context advance evaluates OLD time and composes bones before later command
## mutations. Retain that exact control identity/phase separately from clocks.
var active_evaluated := 0.0
var queued_evaluated := 0.0
var sample_active := 0
var sample_queued := 0
var sample_active_time := 0.0
var sample_queued_time := 0.0
var sample_weight := 0.0
var sample_generation := 0
var error := ""
var model_entry := -1
var weapon_mode := 0
var game_speed := 0.0
var multiplier := 1.0
var active_repetitions := 0
var queued_repetitions := 0
var active_start := 0.0
var queued_start := 0.0
var active_identity := 0
var queued_identity := 0
var control_serial := 0
## Native +532 request is distinct from the already-created +577 blend control.
var request_motion := 0
var request_repetitions := 0
var request_argument := 0.0
var request_delay := 0.0
var request_identity := 0
## Nonzero only while primary9/secondary6 owns the actual body's control.
var native_death_type := 0
var _models: RefCounted
var _armalion_profile := false
var _armalion_september := false
var _armalion_slots := Vector3i.ZERO
var _clips: Dictionary[int, Dictionary] = {}
var _float32 := PackedFloat32Array([0.0])

func configure(models: RefCounted, body: int, hand_mode: int, preference: int,
		global_speed: float, actor_multiplier: float) -> String:
	# weapon_mode13 is Gold's pistol column (87938E0); 14 stays refused.
	if models == null or body < 0 or hand_mode < 0 or hand_mode > 13 \
			or preference not in [1, 2] or not is_finite(global_speed) or global_speed <= 0.0 \
			or not is_finite(actor_multiplier) or actor_multiplier <= 0.0:
		return "invalid native motion configuration"
	_models = models
	model_entry = body
	weapon_mode = hand_mode
	mode = preference
	game_speed = _f32(global_speed)
	multiplier = _f32(actor_multiplier)
	native_death_type = 0
	_armalion_profile = false
	_clips.clear()
	var idle := select(0)
	if idle == 0:
		return error
	_replace(idle, 1.0)
	_sample_initial()
	return error

## The first self-dialogue uses secondary7/5, which opens the UI without
## constructing a control. Only an untouched initial idle can be deferred.
## 81846D0 requests riding pose169 before trying the authored fallback166.
func enter_riding_pose() -> String:
	for pose: int in [169, 166]:
		if not _clip(pose).is_empty():
			_replace(pose, 1.0)
			_sample_initial()
			return ""
	return "rider has neither authored riding pose169 nor pose166"

func defer_initial_idle() -> bool:
	if control_serial != 1 or elapsed != 0.0 or active_identity != 1 or pending_control():
		return false
	active = 0
	active_rate = 0.0
	active_repetitions = 0
	active_identity = 0
	control_serial = 0
	generation = 0
	_sample_initial()
	return true

func _clip(motion: int) -> Dictionary:
	if _armalion_profile:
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
	if not _clips.has(motion):
		_clips[motion] = _models.native_motion_metadata(model_entry, motion)
	return _clips[motion]

func select(row: int) -> int:
	if row < 0 or row > 2 or _models == null:
		error = "unsupported native locomotion row"
		return 0
	# Gold 87938E0 column13: idle235/walk237/run238; no authored fallback rows.
	if weapon_mode == 13:
		var slot: int = [235, 237, 238][row]
		if not _clip(slot).is_empty():
			return slot
		error = "mode13 has no authored pistol locomotion reference"
		return 0
	var desired: int = [1, 27, 40][row] + weapon_mode
	if not _clip(desired).is_empty():
		return desired
	if row == 1 or row == 2:
		var first := 27 if row == 1 else 40
		var second := 40 if row == 1 else 27
		for base in [first, second]:
			for offset in 3:
				if not _clip(base + offset).is_empty():
					mode = 1 if base == 27 else 2
					return base + offset
	for fallback in [2, 1]:
		if not _clip(fallback).is_empty():
			return fallback
	# Native slot zero leaves the current pose installed. Some owned fauna
	# have a real walk control but no authored idle (e.g. SNAKE_01).
	if row == 0 and has_authored_empty_idle():
		return 0
	error = "mounted model has no playable native locomotion reference"
	return 0

func has_authored_empty_idle() -> bool:
	return weapon_mode == 0 and _models is Sacred.Models \
		and _models.native_motion_absent(model_entry, 1) and _models.native_motion_absent(model_entry, 2) \
		and not _clip(27).is_empty()

## Source 8197C8A row4 for unmounted actors with an authored melee descriptor.
## draw returns the parent's ambient integer in [0, RAND_MAX]; it is not a
## libc-sequence qualification. No draw occurs for a nonhero base attack.
func select_attack(creature_type: int, flags20: int, flags500: int, flags512: int,
		draw: Callable, retain_missing: bool = false) -> int:
	if native_death_type != 0:
		return 0
	if _models == null or creature_type <= 0:
		error = "ordinary melee requires a mounted creature definition"
		return 0
	if (flags20 & 2) != 0:
		error = "mounted attack selection is outside ordinary melee"
		return 0
	# Mode13 is the pistol hand, never ordinary melee: refuse before the
	# fallback ladder or any ambient draw.
	if weapon_mode == 13:
		error = "mode13 has no ordinary melee attack selection"
		return 0
	var hand := 0 if (flags20 & 0x2000) != 0 else weapon_mode
	var motion := 79 + 5 * hand
	if (flags500 & 0x200000) != 0:
		motion = 179
	elif (flags512 & 0x40) != 0:
		var count := 0
		for offset in 5:
			if _clip(motion + offset).is_empty():
				break
			count += 1
		if count > 1:
			if not draw.is_valid():
				error = "native attack variation requires the ambient draw owner"
				return 0
			var choice: Variant = draw.call()
			if not choice is int or choice < 0 or choice > 2147483647:
				error = "native attack variation draw is outside RAND_MAX"
				return 0
			if float(choice) * _f32(4.6566129e-10) <= 0.2:
				var variation: Variant = draw.call()
				if not variation is int or variation < 0 or variation > 2147483647:
					error = "native attack variant draw is outside RAND_MAX"
					return 0
				motion += int(float(variation) * float(count - 1) * _f32(4.6566129e-10) + 1.0)
	if _clip(motion).is_empty() and not (retain_missing and can_retain_attack_control(motion)):
		error = "selected native attack reference is unavailable"
		return 0
	return motion

func can_retain_attack_control(motion: int) -> bool:
	return _models != null and native_death_type == 0 and active_identity > 0 \
		and active != 0 and motion == 79 + 5 * weapon_mode \
		and _models.native_motion_absent(model_entry, motion)

func descriptor(motion: int) -> Dictionary:
	return _clip(motion) if motion != 0 else {}


## Secondary death entry promotes the old blend BEFORE testing its whitelist.
## No body-name/weapon-row inference: these are native descriptor availability.
func prepare_native_death(creature_type: int) -> String:
	if _models == null or creature_type not in [1, 313, 308]:
		return "native corpse control is outside unmounted hero1/313/308"
	settle_blend()
	native_death_type = creature_type
	return ""

static func is_native_death_motion(motion: int) -> bool:
	return motion in [168, 173, 174, 228, 229, 230, 231, 232, 233]

## 82D7FA2 -> 8160D14: immediate, repetition1, argument1 *713 *GameSpeed.
## sample_* deliberately remains the pose composed before this command.
func install_native_death_control(motion: int, actor_multiplier: float) -> int:
	if native_death_type == 0 or not is_native_death_motion(motion) \
			or not is_finite(actor_multiplier) or actor_multiplier <= 0.0:
		error = "invalid immediate native death control operands"
		return 0
	settle_blend()
	if _clip(motion).is_empty() and motion in [174, 228, 229, 230, 231, 232, 233]:
		motion = 173
	if _clip(motion).is_empty():
		error = "native death descriptor173 is unavailable for the mounted body"
		return 0
	multiplier = _f32(actor_multiplier)
	_replace(motion, 1.0, 1)
	return active_identity

## Finished bit20/0x02000000 is owned by CorpseAction. Source strictly tests
## end<now, shifts both parameters by +0.005 and evaluates context delta0.
func finish_native_death_control(identity: int) -> bool:
	if native_death_type == 0 or active_identity != identity:
		return false
	if active_repetitions >= 1.200000047683716:
		return true
	var window := control_window(true)
	if float(window["end"]) >= elapsed:
		return false
	var span := float(window["end"]) - active_start
	active_start = elapsed - span + 0.005
	# Granny parameter1 setter adjusts parameter0, rather than storing a second
	# deadline: 8059FE0 writes new_end - current_end + current_start.
	var rebased_start := active_start
	var rebased_end := float(control_window(true)["end"])
	active_start = (elapsed + 0.005) - rebased_end + rebased_start
	active_time = (elapsed - active_start) * active_rate
	advance(0.0)
	return true

## Only the source hero recovery branch releases primary9/secondary6.
## It does not queue idle while HP is zero or manufacture a reset animation.
func release_native_death_control() -> void:
	native_death_type = 0
## TALK secondary7 installs a control, rather than selecting a rendered pose.
## LGP 82EF858 substate0 uses 177 or the body's ordinary idle descriptor.
func enter_native_talk(creature_type: int, actor_multiplier: float) -> String:
	if _models == null or native_death_type != 0 or not is_finite(actor_multiplier) \
			or actor_multiplier <= 0.0:
		return "native TALK requires a live actor control and valid multiplier"
	var motion := 177 if not _clip(177).is_empty() else select(0)
	if motion == 0:
		return error
	if motion != 177 or creature_type not in [315, 689, 690]:
		multiplier = _f32(actor_multiplier)
		clear_request()
		_blend(motion, 0.25, 1.0)
	return ""



## Native secondary0 (816300C/8197C8A) after actual recovery releases death.
## Commands retain the pose composed before this transition; no second advance.
func enter_native_idle() -> String:
	if native_death_type != 0:
		return "native idle requires the source recovery's released death owner"
	var idle := select(0)
	if idle == 0:
		return error
	if active != idle and queued != idle and request_motion != idle:
		var window := control_window(true)
		if active_repetitions == 1 and float(window["end"]) - elapsed < 0.1500000059604645:
			# vf48's FLT_MAX is capped to10000 by8160D14, not infinite.
			_replace(idle, 1.0, 10000)
		else:
			_blend(idle, 0.15000001, 1.0, 10000)
	return error


func _new_identity() -> int:
	control_serial += 1
	return control_serial

func _active_rate(value: float) -> void:
	active_rate = value
	active_start = elapsed - active_time / value

func control_window(continuation: bool = false) -> Dictionary:
	if active == 0 or active_rate <= 0.0:
		return {"motion": 0, "identity": active_identity, "duration": 0.0,
			"remaining": 0.0, "start": active_start, "end": elapsed, "repetitions": 0}
	var end := active_start + float(active_repetitions) * float(_clip(active)["duration"]) / active_rate
	var duration := (end - active_start) / float(active_repetitions)
	var remaining := 0.0
	if elapsed <= end and active_repetitions >= 1:
		remaining = end - elapsed if active_repetitions == 1 else \
			(float(int((elapsed - active_start) / duration)) + 1.0) * duration + active_start - elapsed
	elif not continuation:
		duration = 0.0
	return {"motion": active, "identity": active_identity, "duration": duration,
		"remaining": remaining, "start": active_start, "end": end,
		"repetitions": active_repetitions}

## 8195B34 secondary 101 replaces the queued idle request with a one-shot reach.
func blend_pickup(percentage: int) -> void:
	clear_request()
	var argument := _f32(float(percentage) * 0.009999999776482582 * multiplier * 1.8)
	var delay := _f32(minf(0.25 / (argument * multiplier), 0.2))
	_blend(172, 0.25, argument, 1, delay)
	_sample_initial()

func pending_control() -> bool:
	return queued != 0 or request_motion != 0

func owns_control(identity: int) -> bool:
	return identity > 0 and identity in [active_identity, queued_identity, request_identity]

func start_attack(motion: int, percentage: int, speed528: float,
		actor_multiplier: float, nominal: float = 0.25) -> int:
	if native_death_type != 0:
		return 0
	if not _attack_arguments(motion, percentage, speed528, actor_multiplier):
		return 0
	multiplier = _f32(actor_multiplier)
	clear_request()
	_blend(motion, nominal, _f32(float(percentage) * 0.009999999776482582 * speed528), 1)
	return queued_identity if queued != 0 else active_identity

func queue_attack(motion: int, percentage: int, speed528: float,
		actor_multiplier: float, repetitions: int = 10000) -> int:
	if native_death_type != 0:
		return 0
	if not _attack_arguments(motion, percentage, speed528, actor_multiplier) or repetitions < 1:
		return 0
	multiplier = _f32(actor_multiplier)
	request_motion = motion
	request_repetitions = repetitions
	request_argument = _f32(float(percentage) * 0.009999999776482582 * speed528)
	request_delay = _f32(0.20000000298023224 / \
		(float(percentage) * 0.009999999776482582 * multiplier))
	request_identity = _new_identity()
	return request_identity

func _attack_arguments(motion: int, percentage: int, speed528: float,
		actor_multiplier: float) -> bool:
	if _clip(motion).is_empty() or percentage <= 0 or not is_finite(speed528) \
			or speed528 <= 0.0 or not is_finite(actor_multiplier) or actor_multiplier <= 0.0:
		error = "invalid native attack control operands"
		return false
	return true

func clear_request() -> void:
	request_motion = 0
	request_repetitions = 0
	request_argument = 0.0
	request_delay = 0.0
	request_identity = 0

func settle_blend() -> void:
	_promote()
	clear_request()

## Invoke AFTER all action/locomotion mutations, once per actor update.
## 82E queued-request consumer waits for the remaining cycle, not a cooldown.
func consume_request(delta: float) -> void:
	if native_death_type != 0:
		clear_request()
		return
	if request_motion == 0:
		return
	var window := control_window(true)
	var duration := float(window["duration"])
	var remaining := float(window["remaining"])
	if active_repetitions <= 1:
		remaining = float(window["end"]) - elapsed
	else:
		duration = _f32(duration)
		var index := int((1.0 / duration) * (elapsed - active_start))
		var cycle_start := float(index) * duration + active_start
		remaining = _f32(cycle_start + duration - elapsed)
		if index > 0 and delta >= elapsed - cycle_start:
			remaining = 0.0
	if remaining > request_delay:
		return
	var motion := request_motion
	var repetitions := request_repetitions
	var identity := request_identity
	var argument := request_argument
	var delay := request_delay
	clear_request()
	_blend(motion, 0.0, argument, repetitions, delay, identity, false)

## Interrupt only the requesting action's identity. Unrelated controls survive.
func interrupt_control(identity: int) -> void:
	if native_death_type != 0:
		return
	if request_identity == identity:
		clear_request()
	if queued_identity == identity:
		queued = 0
		queued_time = 0.0
		queued_start = 0.0
		queued_rate = 0.0
		queued_repetitions = 0
		queued_identity = 0
		queued_evaluated = 0.0
		blend_duration = 0.0
		blend_left = 0.0
	if active_identity == identity:
		var idle := select(0)
		if idle != 0:
			_replace(idle, 1.0)

func finish_attack(identity: int, percentage: int) -> void:
	if native_death_type != 0:
		return
	if owns_control(identity) and percentage > 0:
		var idle := select(0)
		if idle != 0:
			request_motion = idle
			request_repetitions = 10000
			request_argument = 1.0
			request_delay = _f32(0.20000000298023224 / \
				(float(percentage) * 0.009999999776482582 * multiplier))
			request_identity = _new_identity()

func resolve_mode(preference: int) -> int:
	mode = preference
	select(preference)
	return mode

func _f32(value: float) -> float:
	_float32[0] = value
	return _float32[0]

func _rate(motion: int, argument: float) -> float:
	var rate := _f32(argument)
	var descriptor := float(_clip(motion)["descriptor_rate"])
	if descriptor != 0.0 and descriptor != 1.0 and descriptor >= 0.800000011920929 and descriptor < 5.0:
		rate = _f32(rate * descriptor)
	# Native passes the product to a double-valued control parameter; the
	# descriptor multiplication, when present, first stores back to float32.
	return rate * game_speed

func _promote() -> void:
	if queued == 0:
		return
	active = queued
	active_time = queued_time
	active_rate = queued_rate
	active_evaluated = queued_evaluated
	active_repetitions = queued_repetitions
	active_start = queued_start
	active_identity = queued_identity
	queued = 0
	queued_time = 0.0
	queued_rate = 0.0
	queued_evaluated = 0.0
	queued_repetitions = 0
	queued_start = 0.0
	queued_identity = 0
	blend_duration = 0.0
	blend_left = 0.0
	generation += 1

func _replace(motion: int, argument: float, repetitions: int = 10000) -> void:
	_promote()
	active = motion
	active_time = 0.0
	active_evaluated = 0.0
	active_rate = _rate(motion, _f32(argument * multiplier))
	active_repetitions = repetitions
	active_start = elapsed
	active_identity = _new_identity()
	generation += 1

func start_script_animation(motion: int) -> bool:
	if _clip(motion).is_empty(): return false
	if active == 0:
		_replace(motion, 1.0, 1)
	else:
		_blend(motion, 0.25, 1.0, 1)
	return true


func script_animation_finished(motion: int) -> bool:
	if queued == motion: return false
	return active != motion or active_time >= float(_clip(motion)["duration"])


func _blend(motion: int, nominal: float, argument: float, repetitions: int = 10000,
		delay: float = -1.0, identity: int = 0, refresh_active: bool = true) -> void:
	# LGP 00018.c:32180-32183 stores the quotient/cap to float32,
	# then 32211 adds that stored value to the double native deadline.
	_promote()
	var factor := _f32(argument) * multiplier
	blend_duration = delay if delay >= 0.0 else _f32(minf(_f32(nominal) / factor, 0.2))
	blend_left = blend_duration
	queued = motion
	queued_time = 0.0
	queued_rate = _rate(motion, _f32(factor))
	queued_repetitions = repetitions
	queued_start = elapsed
	queued_identity = identity if identity > 0 else _new_identity()
	if active != 0 and refresh_active:
		_active_rate(_rate(active, _f32(factor)))
	generation += 1
	if active == 0 or blend_duration <= 0.0:
		_promote()

## Count authored contacts crossed by the active control, not the queued blend.
func footfalls(delta: float) -> int:
	# Mode13 walk237/run238 count through the same authored contacts; the
	# Dwarf's real slots author none.
	if (active < 27 or active > 52) and not (weapon_mode == 13 and active in [237, 238]) \
			or delta <= 0.0 or active_rate <= 0.0:
		return 0
	var clip := _clip(active)
	if clip.is_empty():
		return 0
	var duration := float(clip["duration"])
	var start := active_time / duration
	var end := minf((active_time + delta * active_rate) / duration, float(active_repetitions))
	if end <= start:
		return 0
	var phases: Vector4 = clip["footfall_phases"]
	var count := 0
	for i in 4:
		var phase := phases[i]
		if phase > 0.0 and phase < 1.0:
			count += ceili(end - phase) - ceili(start - phase)
	return count


func advance(delta: float) -> void:
	if not is_finite(delta) or delta < 0.0:
		error = "native motion elapsed time is invalid"
		return
	# 805DE20 stores NEW clock, then 805A0DC evaluates phase at OLD clock;
	# envelope weights use NEW clock. Composition precedes command changes.
	if active != 0 and active_rate > 0.0001:
		active_evaluated = active_local()
	if queued != 0 and queued_rate > 0.0001:
		queued_evaluated = queued_local()
	sample_active = active
	sample_queued = queued
	sample_active_time = active_evaluated
	sample_queued_time = queued_evaluated if queued != 0 else 0.0
	sample_generation = generation
	elapsed += delta
	active_time += delta * active_rate
	if queued != 0:
		queued_time += delta * queued_rate
		blend_left = maxf(0.0, blend_left - delta)
	sample_weight = queued_weight()
	if queued != 0 and blend_left <= 0.0:
		_promote()

func _sample_initial() -> void:
	active_evaluated = active_local()
	queued_evaluated = queued_local()
	sample_active = active
	sample_queued = queued
	sample_active_time = active_evaluated
	sample_queued_time = queued_evaluated
	sample_weight = queued_weight()
	sample_generation = generation

func sample_active_entry() -> int:
	return int(_clip(sample_active).get("entry", -1)) if sample_active != 0 else -1

func sample_queued_entry() -> int:
	return int(_clip(sample_queued).get("entry", -1)) if sample_queued != 0 else -1

## phase0 idle,1 accepted start,2 accepted continuation,3 wind-down. Release
## dispatch is an input-owner decision; this does not invent a final goal.
func step(phase: int, direct: bool, delta: float, percentage: int,
		actor_multiplier: float, preference: int) -> void:
	advance(delta)
	apply_locomotion(phase, direct, percentage, actor_multiplier, preference)

## Shared-owner entry: caller has ALREADY advanced the control once.
func apply_locomotion(phase: int, direct: bool, percentage: int,
		actor_multiplier: float, preference: int) -> void:
	if native_death_type != 0:
		return
	if not error.is_empty() or _models == null:
		return
	if phase == 0:
		return # IDLE advances even without configured translation metadata.
	if phase not in [1, 2, 3] or preference not in [1, 2] \
			or not is_finite(actor_multiplier) or actor_multiplier <= 0.0:
		error = "invalid native locomotion step"
		return
	multiplier = _f32(actor_multiplier)
	mode = preference
	var stat_factor := _f32(float(percentage) * 0.009999999776482582 * multiplier)
	if (phase != 3 and (not direct or phase == 2)) \
			and (stat_factor <= 0.0 or not is_finite(stat_factor)):
		error = "native locomotion has an invalid effective rate"
		return
	match phase:
		1:
			var motion := select(mode)
			if motion != 0:
				_blend(motion, 0.125, 1.0 if direct else stat_factor)
		2:
			# LGP 00017.c:19608-19631 refreshes only the active control.
			# Parameter2 preserves earned local phase (00009.c:3378-3402);
			# this is a rate change, never a reset or an epoch rescale.
			if active != 0 and direct:
				_active_rate(_rate(active, stat_factor))
			var motion := select(mode)
			if motion != 0 and motion != active and motion != queued:
				if direct:
					_replace(motion, 1.0)
				else:
					_blend(motion, 0.2, stat_factor)
		3:
			var idle := select(0)
			if idle != 0 and idle != queued:
				_blend(idle, 0.15, 1.0)

func active_entry() -> int:
	return int(_clip(active).get("entry", -1)) if active != 0 else -1

func queued_entry() -> int:
	return int(_clip(queued).get("entry", -1)) if queued != 0 else -1

func active_local() -> float:
	return _local_time(active, active_time, active_repetitions) if active != 0 else 0.0

func queued_local() -> float:
	return _local_time(queued, queued_time, queued_repetitions) if queued != 0 else 0.0

func _local_time(motion: int, time: float, repetitions: int) -> float:
	# Native repeat=10000 is finite: 00004.c:4354-4369 wraps only
	# before exhaustion; evaluator 4262-4263 then clamps to clip duration.
	var duration := float(_clip(motion)["duration"])
	return fposmod(time, duration) if time / duration < float(repetitions) else duration

func queued_weight() -> float:
	# 00004.c:4387-4418 stores the envelope interpolation to float32.
	# 00007.c:2964-2970 copies weight1 active, then lerps secondary;
	# do not normalize these ordered source controls as a weighted sum.
	return _f32(clampf(1.0 - blend_left / blend_duration, 0.0, 1.0)) \
		if queued != 0 and blend_duration > 0.0 else 0.0

func action_name() -> String:
	if _armalion_profile:
		if sample_active == _armalion_slots.y: return "WALK"
		if sample_active == _armalion_slots.z: return "RUN"
		return "IDLE" if sample_active == _armalion_slots.x else ""
	if weapon_mode == 13:
		if sample_active == 237:
			return "WALK"
		if sample_active == 238:
			return "RUN"
	if sample_active >= 27 and sample_active <= 39:
		return "WALK"
	if sample_active >= 40 and sample_active <= 52:
		return "RUN"
	if sample_active >= 79 and sample_active <= 143 or sample_active == 179:
		return "ATTACK"
	if sample_active == 177:
		return "TALK"
	if is_native_death_motion(sample_active):
		return "DEATH"
	return "IDLE" if sample_active != 0 else ""

func snapshot() -> Dictionary:
	var state := {}
	for key: String in INTEGER_FIELDS:
		state[key] = get(key)
	for key: String in FLOAT_FIELDS:
		state[key] = Common.float64_hex(get(key))
	return state

func validate_snapshot(state: Variant) -> String:
	if not state is Dictionary or state.get("model_entry") != model_entry \
			or state.get("weapon_mode") != weapon_mode:
		return "saved native motion metadata differs from the mounted actor"
	var values := {}
	for key: String in FLOAT_FIELDS:
		var value := Common.float64_value(state.get(key))
		if not is_finite(value) or value < 0.0 and key not in ["active_start", "queued_start"]:
			return "invalid exact saved native control %s" % key
		values[key] = value
	if values["game_speed"] != game_speed:
		return "saved native motion GameSpeed differs from mounted metadata"
	for key: String in INTEGER_FIELDS:
		var value: Variant = state.get(key)
		if not (value is int or value is float) or not is_finite(float(value)) \
				or value < 0 or value > 2147483647 or value != int(value):
			return "invalid saved native motion %s" % key
	if state.size() != INTEGER_FIELDS.size() + FLOAT_FIELDS.size() \
			or int(state["mode"]) not in [1, 2] or state["sample_generation"] > state["generation"]:
		return "saved native motion fields/generation differ"
	if int(state["native_death_type"]) not in [0, 1, 313, 308] \
			or state["native_death_type"] != 0 and (state["queued"] != 0 \
				or state["request_motion"] != 0):
		return "saved native corpse control ownership differs"
	var absent: bool = state["active"] == 0
	if absent and (state["active_identity"] != 0 or state["active_repetitions"] != 0 \
			or state["control_serial"] != 0 or state["generation"] != 0 \
			or state["queued"] != 0 or state["request_motion"] != 0 or state["native_death_type"] != 0 \
			or state["sample_active"] != 0 or values["active_rate"] != 0.0 \
			or values["active_start"] != 0.0 or values["active_time"] != 0.0 or values["active_evaluated"] != 0.0):
		return "unconstructed native control contains a live animation"
	if (not absent and (state["active_repetitions"] < 1 or state["active_identity"] < 1)) \
			or int(state["active_identity"]) > int(state["control_serial"]) \
			or int(state["queued_identity"]) > int(state["control_serial"]) \
			or int(state["request_identity"]) > int(state["control_serial"]):
		return "saved native control repetition/identity differs"
	if state["queued"] == 0 and (state["queued_repetitions"] != 0 or state["queued_identity"] != 0) \
			or state["queued"] != 0 and (state["queued_repetitions"] < 1 or state["queued_identity"] < 1):
		return "saved queued native repetition/identity differs"
	if state["request_motion"] == 0 and (state["request_repetitions"] != 0 \
			or state["request_identity"] != 0 or values["request_argument"] != 0.0 \
			or values["request_delay"] != 0.0) \
			or state["request_motion"] != 0 and (state["request_repetitions"] < 1 \
				or state["request_identity"] < 1 or values["request_argument"] <= 0.0 \
				or _clip(int(state["request_motion"])).is_empty()):
		return "saved native queued request differs"
	for key: String in ["active", "queued", "sample_active", "sample_queued"]:
		var motion := int(state[key])
		if motion != 0 and _clip(motion).is_empty():
			return "saved native motion has an unavailable authored reference"
	if values["sample_weight"] > 1.0 or state["sample_queued"] == 0 \
			and (values["sample_weight"] != 0.0 or values["sample_queued_time"] != 0.0):
		return "saved sampled control lifecycle differs"
	if (state["sample_active"] == 0 and (values["sample_active_time"] != 0.0 or state["sample_queued"] != 0)) \
			or (state["sample_active"] != 0 and values["sample_active_time"] > float(_clip(int(state["sample_active"]))["duration"])) \
			or state["sample_queued"] != 0 and values["sample_queued_time"] > float(_clip(int(state["sample_queued"]))["duration"]):
		return "saved sampled phase exceeds its authored duration"
	if values["multiplier"] <= 0.0 or (not absent and values["active_rate"] <= 0.0) \
			or values["blend_left"] > values["blend_duration"]:
		return "invalid saved native control rate or blend"
	if state["queued"] == 0 and (values["blend_duration"] != 0.0 or values["blend_left"] != 0.0 \
			or values["queued_time"] != 0.0 or values["queued_rate"] != 0.0) \
			or state["queued"] != 0 and (values["queued_rate"] <= 0.0 \
				or values["blend_duration"] <= 0.0 or values["blend_left"] <= 0.0):
		return "saved native blend lifecycle is inconsistent"
	return ""

func restore(state: Dictionary) -> String:
	var reason := validate_snapshot(state)
	if not reason.is_empty():
		return reason
	for key: String in INTEGER_FIELDS:
		set(key, int(state[key]))
	for key: String in FLOAT_FIELDS:
		set(key, Common.float64_value(state[key]))
	return ""


## September 43E1E0 uses 65/68; December 432C30 selects by equipped hand.
static func from_armalion_character(models: RefCounted, body: int, hand_group: int, september := false) -> ActorMotion:
	if models == null or body < 0 or hand_group < 0 or hand_group > 7: return null
	var control := ActorMotion.new()
	control._models = models
	control.model_entry = body
	control.weapon_mode = hand_group
	control.game_speed = 1.0
	control._armalion_profile = true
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


## 429490/44BEE0 begin the original quarter-second replacement envelope.
func begin_armalion_pose(row: int, rate: float) -> bool:
	if not _armalion_profile or row < 0 or row > 2 or not is_finite(rate):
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
