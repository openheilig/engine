extends RefCounted
## Gold 81D257A -> 81D3352, ordinary local Dwarf ground arm only.
const FX := "pistol_gunfire"
const WEAPON := 1856
const EFFECT := 1172
const CUTOFF := 0.10000000149011612 # f32(0.1), strict greater-than retirement.
const RAND_UNIT := 1.0 / 2147483648.0

static func weapon(items: ItemInstances, actor_id: int) -> int:
	for item: ItemInstances.Instance in items.equipped_by(actor_id):
		if item.slot == 13 and item.definition_id == WEAPON:
			return item.source_ref
	return 0

static func eligible(actor: ActorState) -> bool:
	return actor.native_type == 8 and actor.native_reference >= 1 and actor.native_reference <= 16 \
		and actor.native_motion != null and actor.native_motion.weapon_mode == 13 \
		and actor.native_movement.positioned and (actor.native_flags & 0x2002) == 0 \
		and (int(actor.native_runtime["flags512"]) & 0x60001c) == 0 \
		and (int(actor.native_runtime["flags500"]) & 0x200000) == 0 \
		and (int(actor.native_runtime["flags695"]) & 4) == 0

static func begin(session, actor: ActorState, raw: Vector2i) -> Dictionary:
	if not session.game_active or not eligible(actor) or actor.native_movement.state252 == 10 \
			or int(actor.native_runtime["secondary"]) > 1 or not session.native_muzzle_anchor.is_valid():
		return {"ok": false, "error": "The Dwarf pistol needs an ordinary unlocked ground press and its live muzzle."}
	# shortcut: prove +260/+344 cannot resolve a source object using the allocator
	# watermark; admit lower X when the full native object-ref lookup is mounted.
	if raw.x < session.native_next_reference:
		return {"ok": false, "error": "This aim cannot prove the original null object-reference arm."}
	var ref := weapon(session.items, actor.id)
	if ref <= 0 or not session.native_items().has_definition(WEAPON) \
			or session.native_items().native_definition_kind(WEAPON) != 5 \
			or actor.native_motion.descriptor(241).is_empty() or actor.native_motion.descriptor(242).is_empty():
		return {"ok": false, "error": "The equipped native pistol or its mounted 241/242 controls are unavailable."}
	session.cancel_talk()
	session.cancel_attack(actor.id)
	session._stop_talk_movement()
	session._cancel_loot_approach()
	actor.native_movement.state252 = 8
	actor.native_runtime["stationary_attack"] = {"target": 0, "aim": raw, "held": true,
		"weapon_ref": ref, "control": 0, "scratch_ref": 0, "latched": false}
	return {"ok": true}

static func tick(session, actor: ActorState, command: Dictionary) -> void:
	var movement := actor.native_movement
	var motion := actor.native_motion
	var runtime := actor.native_runtime
	if not eligible(actor) or (command.control == 0 and (command.aim.x < session.native_next_reference \
			or weapon(session.items, actor.id) != command.weapon_ref)):
		session.cancel_attack(actor.id)
		return
	if command.control == 0:
		if movement.substate254 == 0:
			# Null 81C7FEE returns before drawing. Secondary still does not fire.
			movement.substate254 = 1
			return
		movement.state252 = 0
		movement.substate254 = 0
		runtime["secondary"] = 5
		runtime["state336"] = 5
		runtime["state338"] = 0
		var selected := 241
		if (int(runtime["flags512"]) & 0x40) != 0 and session.ambient.draw() * RAND_UNIT <= 0.2:
			# With two contiguous references, 1 + trunc(draw * RAND_UNIT) is 1.
			session.ambient.draw()
			selected = 242
		var blend := 0.25 if (int(runtime["flags512"]) & 0x8000) != 0 else 0.0
		command.control = motion.start_attack(selected, int(actor.native_profile["attack"]),
			0.8999999761581421, float(runtime["multiplier713"]), blend)
		if command.control == 0:
			session.error = motion.error
			session.cancel_attack(actor.id)
			return
		var delta := Vector2(command.aim - movement.world_position)
		if delta != Vector2.ZERO:
			actor.facing = delta.normalized()
		runtime["state338"] = 1
		_discharge(session, actor)
		# 23376..23386: reserve even if the null-recipient muzzle had no FX owner.
		command.scratch_ref = session._allocate_native_reference()
		return
	if not motion.owns_control(command.control):
		session.cancel_attack(actor.id)
		return
	if int(runtime["state338"]) == 2:
		# A held button with no live directed target does not continue this shot.
		runtime.erase("stationary_attack")
		runtime["secondary"] = 0
		runtime["state336"] = 0
		runtime["state338"] = 1
		motion._blend(motion.select(0), 0.15, 1.0, 10000)
		return
	if command.latched:
		runtime["state338"] = 2
	elif not motion.pending_control():
		var window := motion.control_window(true)
		var fraction := 1.0 - float(motion.descriptor(window.motion)["release_property"])
		if float(window.duration) > 0.0 and float(window.remaining) / float(window.duration) <= (fraction if fraction > 0.0 else 0.5):
			command.latched = true

static func _discharge(session, actor: ActorState) -> void:
	var items: Sacred.Items = session.native_items()
	if not items.has_definition(EFFECT) or items.native_definition_kind(EFFECT) != 12 \
			or (items.draw_flags(EFFECT) & 2) == 0:
		return
	# Sim already composed the old control sample; scheduling above didn't change it.
	var muzzle: Dictionary = session.native_muzzle_anchor.call(actor, WEAPON)
	if muzzle.has("error"):
		return
	var reference: int = session._allocate_native_reference()
	var texture: int = session.ambient.draw() % 4
	var volume := PackedFloat32Array([0.4000000059604645 + 0.20000000298023224 * session.ambient.draw() * RAND_UNIT])[0]
	var shot := {"id": "gunfire:%d" % reference, "type": EFFECT, "event": 175,
		"effect_reference": reference, "source_reference": actor.native_reference,
		"weapon": WEAPON, "raw_position": muzzle.raw_position, "position": muzzle.position,
		"direction": muzzle.direction, "support_ref": actor.support_ref, "layer": actor.support_layer,
		"texture_index": texture, "age": 0.0, "alive": true}
	if not session.native_source_context.has(FX):
		session.native_source_context[FX] = []
	session.native_source_context[FX].append(shot)
	session.pistol_gunfire_started.emit(shot, volume)

static func advance(context: Dictionary, delta: float) -> void:
	if not context.has(FX):
		return
	var shots: Array = context[FX]
	var age := PackedFloat32Array([delta])
	var interval := age[0]
	for i in range(shots.size() - 1, -1, -1):
		age[0] = float(shots[i].age) + interval
		if age[0] > CUTOFF:
			shots.remove_at(i)
		else:
			shots[i].age = age[0]
	if shots.is_empty():
		context.erase(FX)

static func validate_save(state: Dictionary, hero: Dictionary, runtime: Dictionary,
		refs: Dictionary, items: ItemInstances) -> String:
	var shots: Variant = state.context.get(FX, [])
	if not shots is Array:
		return "Saved pistol flash ownership is malformed."
	var command: Variant = runtime.get("stationary_attack", {})
	var hero_ref := int(hero.get("native_source", {}).get("reference", 0))
	var next := int(state.next_reference)
	if not shots.is_empty() or command is Dictionary and command.has("weapon_ref"):
		if hero.get("native_type") != 8 or hero_ref < 1 or hero_ref > 16:
			return "Saved pistol fire has the wrong source actor."
	if command is Dictionary and command.has("weapon_ref"):
		if int(hero.get("hp", 0)) <= 0 or bool(hero["native_source"].get("death_consumed", true)):
			return "Saved pistol command must belong to a living Dwarf."
		if not SaveState._keys(command, ["target", "aim", "held", "weapon_ref", "control", "scratch_ref", "latched"]) \
				or not command.target is int or command.target != 0 or not command.aim is Vector2i \
				or not command.held is bool or not command.latched is bool or not command.weapon_ref is int \
				or not command.control is int or command.control < 0 or not command.scratch_ref is int \
				or command.weapon_ref <= 0 or weapon(items, int(hero.id)) != command.weapon_ref:
			return "Saved pistol fire lost its equipped native item or command."
		var movement: Dictionary = hero.native_movement
		var motion: Dictionary = hero.get("native_motion", {})
		if not runtime.get("secondary") is int or not runtime.get("state336") is int \
				or runtime["secondary"] != runtime["state336"]:
			return "Saved pistol command secondary/state336 disagree."
		var secondary := int(runtime["state336"])
		var substate := int(runtime["state338"])
		if int(motion.get("weapon_mode", 0)) != 13:
			return "Saved pistol fire lost its mounted mode13 control."
		if command.control == 0:
			if int(movement.state252) != 8 or not int(movement.substate254) in [0, 1] \
					or secondary != 0 or command.scratch_ref != 0 or command.latched or command.aim.x < next:
				return "Saved pistol press has an invalid primary state."
		elif int(movement.state252) != 0 or int(movement.substate254) != 0 or secondary != 5 \
				or not substate in [1, 2] or substate == 2 and not command.latched \
				or not (int(motion.get("active_identity", 0)) == command.control and int(motion.active) in [241, 242] \
					or int(motion.get("queued_identity", 0)) == command.control and int(motion.queued) in [241, 242]) \
				or command.scratch_ref < 17 or command.scratch_ref >= next or refs.has(command.scratch_ref):
			return "Saved pistol fire has an invalid acquired control or reference."
		else:
			refs[command.scratch_ref] = true
	for shot: Variant in shots:
		if not shot is Dictionary or not SaveState._keys(shot, ["id", "type", "event", "effect_reference",
				"source_reference", "weapon", "raw_position", "position", "direction", "support_ref", "layer",
				"texture_index", "age", "alive"]) or not shot.effect_reference is int \
				or shot.effect_reference < 17 or shot.effect_reference >= next or refs.has(shot.effect_reference) \
				or shot.id != "gunfire:%d" % shot.effect_reference or shot.type != EFFECT or shot.event != 175 \
				or shot.source_reference != hero_ref or shot.weapon != WEAPON or not shot.raw_position is Vector2i \
				or not shot.position is Vector3 or not shot.position.is_finite() or not shot.direction is Vector3 \
				or not is_equal_approx(shot.direction.length_squared(), 1.0) or not shot.texture_index is int \
				or shot.texture_index < 0 or shot.texture_index > 3 or not shot.support_ref is int \
				or shot.support_ref < 0 or shot.support_ref > 0xffffffff or not shot.layer is int \
				or shot.layer < 0 or shot.layer > 15 or not shot.age is float or not is_finite(shot.age) \
				or shot.age < 0.0 or shot.age > CUTOFF or not shot.alive is bool or not shot.alive:
			return "Saved pistol flash has an invalid native reference or particle state."
		refs[shot.effect_reference] = true
	return ""
