class_name CorpseAction
extends RefCounted
## Data-only primary9/secondary6 for the admitted unmounted hero1/313/308.
## Linux1002 818AA4E/818B37A and finished-control updater, independently Gold.
## Call AFTER the actor's one motion.advance; apply returned operations before
## alive-only action dispatch. Returned identities retire presence, never ledgers.
## request owns primary timestamp/secondary entry; callback/reward consumption
## stays with the caller's once-only native-death ledger, not animation finish.
const Common := preload("res://formats/common.gd")
const FINISHED := 0x02000000
const INT_FIELDS := ["source_id", "source_reference", "source_body", "source_model_entry",
	"generation", "primary", "primary_substate", "secondary", "secondary_substate",
	"selected_motion", "control_identity", "selection_draws", "entry_draw"]
const BOOL_FIELDS := ["requested", "selection_done", "finished_latch", "post_effects",
	"spatial_retired", "removed", "recovery_emitted"]
var source_id := 0
var source_reference := 0
var source_body := 0
var source_model_entry := 0
var generation := 0
var primary := 0
var primary_substate := 0
var secondary := 0
var secondary_substate := 0
var selected_motion := 0
var control_identity := 0
var selection_draws := 0
var entry_draw := -1
var requested := false
var selection_done := false
var finished_latch := false
var post_effects := false
var spatial_retired := false
var removed := false
var recovery_emitted := false
var death_time := 0.0
var _float32 := PackedFloat32Array([0.0])

## Context integers are raw source fields, not port visibility flags:
## flags20/176/500/512/695, install1228, relation581/593, body_effect1388.
## category5 is CIF class+4==5; generation_exempt is 8138528 (CIF class5,
## row byte127 in3/4, or its explicit type set; hero1 is explicitly exempt).
## callback_present and dialogue_present are LIVE registry queries, including
## after OnDeath; never cache the callback's pre-invocation existence.
## source_time is the authoritative source clock, corpse_detail byte8906DA0;
## nearby869 is the actual primary-entry neighborhood query (backdates +260).
## Hero-only recovery inputs are required only after its reached deadline/gate.
func validate_context(context: Dictionary) -> String:
	for key in ["source_id", "source_reference", "source_body", "source_model_entry",
			"flags20", "flags176", "flags500", "flags512", "flags695", "install1228",
			"relation581", "relation593", "hero_id", "corpse_detail", "body_effect1388", "field288"]:
		if not _integer(context.get(key)):
			return "native corpse requires integer context %s" % key
	for key in ["category5", "nearby869", "callback_present", "dialogue_present",
			"generation_exempt", "effect25"]:
		if not context.get(key) is bool:
			return "native corpse requires boolean context %s" % key
	if context["source_id"] <= 0 or context["source_reference"] <= 0 \
			or context["source_body"] not in [1, 313, 308]:
		return "native corpse is outside admitted hero1/313/308 identities"
	if (int(context["flags20"]) & 2) != 0:
		return "linked/mounted death is outside the unmounted ordinary corpse family"
	if (int(context["flags695"]) & 8) != 0 and context["relation593"] >= 1 \
			and context["relation593"] <= 16:
		return "linked companion recovery is outside the ordinary unmounted corpse family"
	if not _number(context.get("source_time")) or not _number(context.get("multiplier713")) \
			or float(context["multiplier713"]) <= 0.0:
		return "native corpse requires source clock and actor multiplier713"
	if not context.get("motion") is ActorMotion:
		return "native corpse requires the actual actor motion owner"
	var motion: ActorMotion = context["motion"]
	if motion.model_entry != context["source_model_entry"] or not motion.error.is_empty():
		return "native corpse model/control differs from the mounted actor"
	if not context.get("draw") is Callable or not context["draw"].is_valid():
		return "native corpse requires the caller's single ambient RNG owner"
	if context["source_body"] == 1 and not context["generation_exempt"]:
		return "hero1 must preserve its native corpse-generation exemption"
	return ""

func request(context: Dictionary) -> Dictionary:
	var reason := validate_context(context)
	if not reason.is_empty():
		return _error(reason)
	# A completed hero may request its next genuinely lethal episode. Caller
	# admits that edge through native_death_consumed, never an idle invocation.
	if requested:
		if not _same_actor(context):
			return _error("corpse identity changed")
		if not recovery_emitted:
			return _operations("retained")
		if context.get("current_life") != 0:
			return _operations("inactive")
	source_id = int(context["source_id"])
	source_reference = int(context["source_reference"])
	source_body = int(context["source_body"])
	source_model_entry = int(context["source_model_entry"])
	generation += 1
	requested = true
	selection_done = false
	selection_draws = 0
	entry_draw = -1
	primary = 9
	primary_substate = 1
	secondary = 6
	secondary_substate = 1
	post_effects = false # Primary818AA4E clears DWORD288 on every new death.
	spatial_retired = false
	removed = false
	recovery_emitted = false
	death_time = _f32(float(context["source_time"]))
	if context["nearby869"]:
		var backdate := 18.0 if context["corpse_detail"] == 2 else \
			3.0 if context["corpse_detail"] == 1 else 1.0
		death_time = _f32(float(context["source_time"]) - backdate)
	var motion: ActorMotion = context["motion"]
	reason = motion.prepare_native_death(source_body)
	if not reason.is_empty():
		return _error(reason)
	var result := _operations("entered")
	result["zero_resource2"] = true
	result["clear_primary_target256"] = false # Primary already9 retains its lethal source.
	result["flags176_set"] = 2
	result["death_time"] = death_time
	result["primary_enter"] = true
	result["post_animation288"] = 0
	if (int(context["flags500"]) & 0x200000) != 0:
		result["flags500_clear"] = 0x200000
		result["cancel_transformation"] = true
		result["source_reset_event"] = 282
	selected_motion = motion.active
	control_identity = motion.active_identity
	finished_latch = (int(context["flags20"]) & FINISHED) != 0
	if ActorMotion.is_native_death_motion(motion.active):
		selection_done = true
		return result
	var selected := _select(context, motion)
	if selected == 0:
		return _error("native corpse ambient draw is outside RAND_MAX")
	selected_motion = selected
	selection_done = true
	control_identity = 0
	finished_latch = false
	if context["install1228"] != 0 or not context["category5"]:
		control_identity = motion.install_native_death_control(selected_motion, float(context["multiplier713"]))
		if control_identity == 0:
			return _error(motion.error)
		selected_motion = motion.active
		finished_latch = true
		result["flags20_set"] = FINISHED
		result["stop_movement"] = true
	# The selector's enclosing branch also owns a conditional body-effect draw.
	# Return its actual source request for the caller's effect/generation ledger;
	# do not confuse this with lethal callback, rewards or item loot generation.
	if not context["generation_exempt"]:
		entry_draw = _draw(context)
		if entry_draw < 0:
			return _error("native corpse body-effect draw is outside RAND_MAX")
		entry_draw %= 101
		var threshold := 29 if (int(context["flags695"]) & 0x100) != 0 else 9
		if entry_draw <= threshold and (int(context["flags695"]) & 8) == 0 \
				and context["relation581"] <= 0 and context["relation593"] != context["hero_id"]:
			result["body_effect_request"] = int(context["body_effect1388"])
			result["body_effect_dead_argument"] = 1
	if (int(context["flags176"]) & 0x400) != 0:
		result["death_effect789"] = 0
	elif (int(context["flags500"]) & 0x80000) != 0:
		result["death_effect789"] = 1
	return result

func _draw(context: Dictionary) -> int:
	var value: Variant = context["draw"].call()
	selection_draws += 1
	return int(value) if value is int and value >= 0 and value <= 2147483647 else -1

func _select(context: Dictionary, motion: ActorMotion) -> int:
	var value := _draw(context)
	if value < 0:
		return 0
	var has228 := not motion.descriptor(228).is_empty()
	var selected := 173 if value % 100 + 1 <= (19 if has228 else 49) else 174
	if selected == 174 and motion.descriptor(174).is_empty():
		return 173 # This downgrade deliberately skips ALL variation draws.
	if has228:
		value = _draw(context)
		if value < 0:
			return 0
		if value % 6 != 0:
			selected = 228
			value = _draw(context)
			if value < 0:
				return 0
			if value % 2 != 0:
				value = _draw(context)
				if value < 0:
					return 0
				var variation := 229 + value % 5
				if not motion.descriptor(variation).is_empty():
					selected = variation
	return 173 if motion.descriptor(selected).is_empty() else selected

func step(context: Dictionary) -> Dictionary:
	if not requested or recovery_emitted:
		return _operations("inactive")
	if removed:
		return _operations("removed")
	var reason := validate_context(context)
	if not reason.is_empty():
		return _error(reason)
	if not _same_actor(context):
		return _error("native corpse source identity/model changed")
	var motion: ActorMotion = context["motion"]
	if motion.native_death_type != source_body or control_identity != 0 \
			and (motion.active_identity != control_identity or motion.active != selected_motion):
		return _error("native corpse lost its actual selected control")
	var cleared := false
	if finished_latch and motion.finish_native_death_control(control_identity):
		finished_latch = false
		cleared = true
	var result := _operations("waiting")
	if cleared:
		result["flags20_clear"] = FINISHED
	if secondary_substate == 1:
		secondary_substate = 2
		result["secondary_substate"] = 2
		return result
	if secondary_substate == 2:
		result["flags176_set"] = 2
		if context["field288"] != 0:
			post_effects = true
		if not post_effects and not finished_latch and not motion.pending_control():
			var effects := _post_animation(context)
			if effects.has("error"):
				return effects
			result.merge(effects)
			post_effects = true
			result["post_animation288"] = 1
		# Source stores both current time and the secondary2 subtraction to f32.
		var elapsed := _f32(_f32(float(context["source_time"])) - death_time)
		var detail := 1 if (int(context["flags512"]) & 0x40) != 0 else int(context["corpse_detail"])
		var deadline := 20.0 if detail == 2 else 5.0 if detail == 1 else 2.0
		var immediate_effect: bool = context["effect25"] and source_id != context["hero_id"]
		if not immediate_effect and elapsed <= deadline and elapsed >= -1.0:
			return result
		if source_id == context["hero_id"]:
			return _recover_hero(context, result)
		if (int(context["flags512"]) & 0x40) != 0:
			return result
		if not immediate_effect and ((int(context["flags695"]) & 8) != 0 \
				or context["relation581"] > 0 and context["dialogue_present"]):
			return result
		if _protected(context):
			return result
		var needs_retirement_effect := primary_substate == 1
		spatial_retired = true
		primary_substate = 2
		secondary_substate = 3
		result["outcome"] = "spatial_retirement"
		result["unregister_spatial"] = true
		result["flags20_set"] = 0x10000000
		result["flags512_set"] = 0x40000000
		result["primary_substate"] = 2
		result["secondary_substate"] = 3
		if needs_retirement_effect:
			result["retirement_effect"] = 781 if immediate_effect else 780
		return result
	if secondary_substate == 3:
		# Secondary3 stores current time to f32, but retains the subtraction.
		var elapsed := _f32(float(context["source_time"])) - death_time
		var detail := int(context["corpse_detail"])
		var deadline := 25.0 if detail == 2 else 10.0 if detail == 1 else 7.0
		if elapsed <= deadline and elapsed >= -1.0 or _protected(context):
			return result
		removed = true
		result["outcome"] = "object_retirement"
		result["unregister_spatial"] = true
		result["remove_identity"] = source_id
		result["remove_source_reference"] = source_reference
	return result

## Reached body FX are data requests, not fabricated geometry or mocked bones.
## Parent resolves the returned native bone selector against the ACTUAL terminal
## composed model and admits its position through the ACTUAL world floor query
## before spawning effect907/event119. Texture RNG occurs BEFORE either guard.
func _post_animation(context: Dictionary) -> Dictionary:
	if context["category5"] or (int(context["flags695"]) & 8) != 0:
		return {}
	if not context.get("blood_enabled") is bool:
		return _error("post-animation body effect requires source blood admission809CA66")
	if not context["blood_enabled"]:
		return {}
	if not _integer(context.get("definition_kind")) or not _integer(context.get("blood_kind127")):
		return _error("post-animation body effect requires actual definition kind/CIF byte127")
	if context["definition_kind"] not in [2, 3, 32] or context["blood_kind127"] in [3, 4]:
		return {}
	if not context.get("blood_texture_refs") is Array or context["blood_texture_refs"].size() != 6:
		return _error("post-animation body effect requires six mounted source texture references")
	for texture: Variant in context["blood_texture_refs"]:
		if not _integer(texture) or texture < 0:
			return _error("post-animation blood texture reference differs")
	var value := _draw(context)
	if value < 0:
		return _error("native post-animation texture draw is outside RAND_MAX")
	var texture := int(context["blood_texture_refs"][value % 6])
	if texture == 0:
		return {}
	var flags := int(context["flags176"])
	var selector := 20 if (flags & 0x20) != 0 else 43 if (flags & 0x40) != 0 else \
		44 if (flags & 0x80) != 0 else 6 if (flags & 0x100) != 0 else \
		7 if (flags & 0x200) != 0 else 24
	return {"post_animation_effect907": {"event_kind": 119, "texture_reference": texture,
		"bone_selector": selector, "source_id": source_id, "source_body": source_body}}

func _recover_hero(context: Dictionary, result: Dictionary) -> Dictionary:
	if not context.get("hero_recovery_blocked") is bool:
		return _error("reached hero recovery requires native global gate8906CDC")
	if context["hero_recovery_blocked"]:
		return result
	for key in ["recovery701", "recovery705", "recovery709", "capacity1", "penalty1006", "difficulty"]:
		if not _integer(context.get(key)):
			return _error("reached hero recovery requires actual source field %s" % key)
	if context["capacity1"] <= 0 or context["penalty1006"] < 0 \
			or context["difficulty"] < 0 or context["difficulty"] > 4 \
			or context["recovery709"] < 0 or context["recovery709"] > 255 \
			or not context.get("recovery_dependents") is Array:
		return _error("invalid native hero recovery inputs")
	# Nonempty source dependent lists enter the separate linked recovery family,
	# including death/revive event delivery; do not silently delete living allies.
	if not context["recovery_dependents"].is_empty():
		return _error("linked hero dependent recovery is outside the ordinary unmounted body family")
	var penalty := int(context["penalty1006"])
	match int(context["difficulty"]):
		0: penalty = penalty / 20
		1: penalty = penalty / 10
		2: penalty = penalty / 7
		3: penalty = penalty / 5
		4: penalty = penalty >> 1
	# This packet is a request, not a committed recovery. The actual session
	# consumers must finish before the durable recovery_emitted latch changes.
	result.merge({"outcome": "hero_recovery", "primary": 0, "primary_substate": 0,
		"secondary": 0, "secondary_substate": 0, "restore_resource2": int(context["capacity1"]),
		"restore_resource0": int(context["capacity1"]), "penalty_delta": -penalty,
		"reset_recovery_attributes": true, "clear_field92": true,
		"flags512_clear": 0x8000, "flags512_set": 0x100000,
		"recovery_xy": Vector2i(int(float(context["recovery701"]) * Movement.WORLD_TO_CELL),
			int(float(context["recovery705"]) * Movement.WORLD_TO_CELL)),
		"recovery_layer": int(context["recovery709"]), "recovery_position_argument": 0,
		"stop_movement": true,
		"hero_event265": {"argument1": 4, "argument2": 5},
		"hero_owner_event1": true, "source_reset_event": 361}, true)
	return result

func commit_hero_recovery() -> void:
	primary = 0
	primary_substate = 0
	secondary = 0
	secondary_substate = 0
	finished_latch = false
	recovery_emitted = true


static func _protected(context: Dictionary) -> bool:
	return (int(context["flags500"]) & 0x2000) != 0 or context["callback_present"] \
		or context["relation581"] >= 1 and context["relation581"] <= 59999

func _same_actor(context: Dictionary) -> bool:
	return context["source_id"] == source_id and context["source_reference"] == source_reference \
		and context["source_body"] == source_body and context["source_model_entry"] == source_model_entry

func _operations(outcome: String) -> Dictionary:
	return {"outcome": outcome, "source_id": source_id, "source_reference": source_reference,
		"generation": generation, "primary": primary, "primary_substate": primary_substate,
		"secondary": secondary, "secondary_substate": secondary_substate}

static func _error(reason: String) -> Dictionary:
	return {"outcome": "error", "error": reason}

func snapshot() -> Dictionary:
	var state := {}
	for key: String in INT_FIELDS:
		state[key] = get(key)
	for key: String in BOOL_FIELDS:
		state[key] = get(key)
	state["death_time"] = Common.float64_hex(death_time)
	return state

func validate_snapshot(state: Variant) -> String:
	if not state is Dictionary or state.size() != INT_FIELDS.size() + BOOL_FIELDS.size() + 1:
		return "saved native corpse fields differ"
	for key: String in INT_FIELDS:
		if not _integer(state.get(key)) or state[key] > 4294967295 \
				or state[key] < (-1 if key == "entry_draw" else 0):
			return "invalid saved native corpse %s" % key
	for key: String in BOOL_FIELDS:
		if not state.get(key) is bool:
			return "invalid saved native corpse latch %s" % key
	if not is_finite(Common.float64_value(state.get("death_time"))):
		return "invalid exact saved native corpse timestamp"
	if state["entry_draw"] > 100 or state["selection_draws"] > 6 \
			or int(state["primary"]) not in [0, 9] or int(state["primary_substate"]) not in [0, 1, 2] \
			or int(state["secondary"]) not in [0, 6] or int(state["secondary_substate"]) not in [0, 1, 2, 3]:
		return "saved native corpse state/conditional draws differ"
	if state["requested"]:
		if state["source_id"] <= 0 or state["source_reference"] <= 0 \
				or int(state["source_body"]) not in [1, 313, 308] or not state["selection_done"] \
				or not ActorMotion.is_native_death_motion(int(state["selected_motion"])):
			return "saved native corpse identity/selected motion differs"
		if state["recovery_emitted"]:
			if state["primary"] != 0 or state["secondary"] != 0 or state["spatial_retired"] or state["removed"]:
				return "saved hero recovery stage differs"
		elif state["primary"] != 9 or state["secondary"] != 6 or state["secondary_substate"] == 0:
			return "saved active native corpse stage differs"
		if state["spatial_retired"] != (state["secondary_substate"] == 3) \
				or state["spatial_retired"] and state["primary_substate"] != 2 \
				or state["removed"] and not state["spatial_retired"] \
				or state["finished_latch"] and state["control_identity"] <= 0:
			return "saved native corpse retirement/control latch differs"
	else:
		for key: String in INT_FIELDS:
			if state[key] != (-1 if key == "entry_draw" else 0):
				return "saved inactive corpse contains lifecycle state"
		for key: String in BOOL_FIELDS:
			if state[key]:
				return "saved inactive corpse contains a lifecycle latch"
	return ""

func restore(state: Dictionary) -> String:
	var reason := validate_snapshot(state)
	if not reason.is_empty():
		return reason
	for key: String in INT_FIELDS:
		set(key, int(state[key]))
	for key: String in BOOL_FIELDS:
		set(key, bool(state[key]))
	death_time = Common.float64_value(state["death_time"])
	return ""

static func _integer(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and float(value) == int(value)

static func _number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value))

func _f32(value: float) -> float:
	_float32[0] = value
	return _float32[0]
