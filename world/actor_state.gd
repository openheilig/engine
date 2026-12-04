class_name ActorState
extends RefCounted
## Mutable per-actor simulation state -- one instance per living actor, owned
## exclusively by ActorRegistry.
##
## RefCounted, not Node: an actor's state must survive the sector node that
## happens to cover its cell being queue_free'd and rebuilt by the streamer
## (main.gd's _add_sector / _process) when the player backtracks. Parenting
## an actor to a sector node would make the actor's lifetime a function of
## sector lifetime -- the coupling world/actor_registry.gd's header exists
## to name and avoid.
##
## Not Resource either: nothing here is authored in the Inspector or saved
## as a .tres, and every field mutates on the sim tick -- Resource's
## serialization machinery has no role. Follows the house RefCounted data
## class pattern in godot-port/sacred.gd (Pak, Tiles, World, ...).

const FLAG_ALIVE := 1 << 0

var id: int = 0            ## assigned by ActorRegistry.spawn(); read-only by convention
var record_id: int = 0     ## reference into the record store (plan 02) -- never a copy of its fields
## Retail creature identity and actor flags are distinct from the port record
## handle and FLAG_ALIVE. Movement/appearance resolve their mounted definitions.
var native_type: int = 0
var native_flags: int = 0
## Creation-origin identity is not the registry allocator. The data-only runtime
## record holds constructor inputs and once-only source transitions.
var native_reference: int = 0
var native_runtime: Dictionary = {}
var native_profile: Dictionary = {}
var native_profile_revision: int = -1
var native_profile_level: int = -1
var native_target_id: int = 0
var native_ring_time := 0.0  ## actor+524, transient ground-symbol timer
var native_ring_last_dispatch := -1.0  ## unregistered until first admitted Sim tick
var native_melee: MeleeAction = MeleeAction.new()
var native_pursuit: NativePursuit = NativePursuit.new()
var native_corpse: CorpseAction = CorpseAction.new()
var native_death_consumed: bool = false
var native_reward_consumed: bool = false
var native_generation_consumed: bool = false
var cell: Vector2 = Vector2.ZERO   ## cell-space projection of accepted native integer position
## Native actor+36 support-chain ordinal and unowned actor+44 static relation.
## Neither is a physical height or another actor's dynamic inventory owner.
var support_layer: int = 0
var support_ref: int = 0
var heading: Vector2 = Vector2.ZERO   ## local command direction, never displacement
var native_movement: Movement = Movement.new()
var native_motion: ActorMotion = null
## Pointer steering uses native direct execution; scripted Goto uses an
## ordinary retained endpoint with different start/continuation blending.
var local_command_direct: bool = true
## Native command lifecycle; release winds down for one following sim step.
var movement_phase: int = 0   ## 0 idle, 1 start, 2 continuation, 3 stop
var direct_movement: bool = false
## Which way the body is TURNED, as opposed to which way it was told to go.
##
## Independent of `heading`: Movement retains the native previous direction
## and source turning accumulator, and publishes accepted body facing here.
## Destination commands do not overwrite the direct heading. Stops retain
## facing; renderers must never derive it from an absent command or view node.
##
## SEEDED TOWARDS THE VIEWER (PI/4 = cell (1,1)) rather than at zero, because an
## actor who has not moved yet still has to face somewhere, and zero previously
## meant "do not turn the rig at all" -- which left it in its MODEL REST
## orientation, side-on for the Seraphim, for the whole first stretch of every
## new game. Measured against retail's Seraphim campaign start (analysis/tools/
## drive/menu.sh route `new`, t=34000): retail draws her frontal, mirror-symmetry
## axis at the mask centre, IoU 0.668 -- against 0.376 with the axis 69% across
## for the port's rest pose.
##
## PI/4 IS DERIVED, NOT CHOSEN, and is the same angle view/player_view.gd pins as
## PlayerView.TOWARDS_VIEWER (spelled as the literal here because world/ may not
## name a view type -- parity/verify.gd enforces that): the isometric projection
## is px=(x-y)*HW, which forces x=y for a screen-vertical facing, and
## py=-(x+y)*HH against sector_view's mz=(-p.y/HH), which forces x+y>0 for the
## near side. (1,1) is the unique solution.
##
## ponytail: one class, one capture. This is the retail-facing default for a
## standing start; it is not evidence about other classes, respawns or interiors,
## and the moment the actor moves the sim overwrites it.
var facing: Vector2 = Vector2.from_angle(PI / 4.0)
var hp: int = 0
var hp_max: int = 0
var flags: int = 0
var ticks_simulated: int = 0


## The rider retains a transform but has no independent cell-head insertion.
func is_attached_rider() -> bool:
	return (int(native_runtime.get("flags512", 0)) & 4) != 0


## Sector this actor's cell currently falls in. Computed on demand, NEVER
## stored: a stored sector field would make the sector an owner again, which
## is exactly what ActorRegistry exists to prevent.
func sector_key() -> int:
	return int(cell.y) / Sacred.SECT * 100 + int(cell.x) / Sacred.SECT


## One tab-separated line for the --actor-probe dump (and any future
## save/replay tooling). Both cell components are formatted "%.6f" so the
## line is byte-stable across runs. Terminated with a trailing tab so every
## field boundary -- including the last -- is a tab, matching the registry's
## own dump() lines.
func dump_line() -> String:
	return "actor\t%d\trec=%d\tcell=%.6f,%.6f\thp=%d\thpmax=%d\tsect=%d\tticks=%d\tnative_type=%d\tnative_flags=%d\theading=%s\tphase=%d\tdirect=%s\tlocal_direct=%s\tmovement=%s\tmotion=%s\tsource=%s\t" % [
		id, record_id, cell.x, cell.y, hp, hp_max, sector_key(), ticks_simulated,
		native_type, native_flags, JSON.stringify([heading.x, heading.y], "", true, true),
		movement_phase, direct_movement, local_command_direct,
		JSON.stringify(native_movement.snapshot(), "", true, true),
		JSON.stringify(native_motion.snapshot() if native_motion != null else null, "", true, true),
		JSON.stringify(native_snapshot(), "", true, true)]

func native_snapshot() -> Dictionary:
	return {"reference": native_reference, "runtime": var_to_bytes(native_runtime).hex_encode(),
		"profile": var_to_bytes(native_profile).hex_encode(), "profile_revision": native_profile_revision,
		"profile_level": native_profile_level, "target_id": native_target_id,
		"melee": native_melee.snapshot(), "death_consumed": native_death_consumed,
		"reward_consumed": native_reward_consumed, "generation_consumed": native_generation_consumed,
		"pursuit": native_pursuit.snapshot(), "corpse": native_corpse.snapshot()}

const MAX_SOURCE_BYTES := 8 * 1024 * 1024
const WORLD_SIZE_ERROR := "Native world exceeds the 8 MiB save limit."

static func decode_source_data(encoded: Variant) -> Variant:
	if not encoded is String or encoded.length() % 2 != 0 or encoded.length() > 2 * MAX_SOURCE_BYTES:
		return null
	var bytes: PackedByteArray = encoded.hex_decode()
	if bytes.hex_encode() != encoded: return null
	var value: Variant = bytes_to_var(bytes)
	if not _source_data_only(value): return null
	return value

static func _source_data_only(value: Variant, depth: int = 0) -> bool:
	if depth > 64: return false
	if value is Object or value is Callable or value is Signal: return false
	if value is Dictionary:
		for key: Variant in value:
			if not _source_data_only(key, depth + 1) or not _source_data_only(value[key], depth + 1): return false
	elif value is Array:
		for member: Variant in value:
			if not _source_data_only(member, depth + 1): return false
	return true

func restore_native(state: Variant, retired: bool = false) -> String:
	if not state is Dictionary or state.size() != 12:
		return "saved actor lacks the source-reference/runtime/action contract"
	for field: String in ["reference", "target_id", "profile_revision", "profile_level"]:
		if not SaveState._integer(state.get(field), -1 if field in ["profile_revision", "profile_level"] else 0, 2147483647):
			return "saved native actor has invalid " + field
	var runtime: Variant = decode_source_data(state.get("runtime"))
	var profile: Variant = decode_source_data(state.get("profile"))
	if not runtime is Dictionary or not profile is Dictionary:
		return "saved native actor runtime/profile are not canonical data-only objects"
	if int(runtime.get("action96", 0)) in [4, 5] \
			and (not SaveState._number(runtime.get("action104")) \
				or float(runtime["action104"]) < 0.0 or not runtime.get("action108") is int):
		return "saved native recovery action lacks its actual event265 timer/operand"
	for field: String in ["death_consumed", "reward_consumed", "generation_consumed"]:
		if not state.get(field) is bool: return "saved native death stage is not boolean"
	if (state["reward_consumed"] or state["generation_consumed"]) and not state["death_consumed"]:
		return "saved native reward/generation precedes its lethal transition"
	if state["death_consumed"] and hp != 0:
		return "saved native lethal transition has positive HP"
	if int(state["reference"]) != 0 and (runtime.is_empty() or runtime.get("reference") != int(state["reference"])):
		return "saved native creation-origin reference disagrees with its runtime"
	var reason := native_melee.validate(state.get("melee"), native_motion)
	if reason == "": reason = native_pursuit.restore(state.get("pursuit"))
	if reason != "": return reason
	if int(state["melee"]["source_id"]) != 0 and state["melee"]["source_id"] != id:
		return "saved native action is owned by another actor"
	reason = native_melee.restore(state["melee"], native_motion)
	if reason != "": return reason
	reason = native_corpse.restore(state.get("corpse", {}))
	if reason != "": return reason
	var history: Variant = runtime.get("corpse_history", [])
	if not history is Array:
		return "saved corpse generation history is not an array"
	var expected_generation := 1
	for episode: Variant in history:
		if not episode is Dictionary or episode.size() != 2 \
				or not episode.get("flags176") is int or episode["flags176"] < 0 or episode["flags176"] > 0xffffffff \
				or native_corpse.validate_snapshot(episode.get("corpse")) != "":
			return "saved corpse generation history lacks its exact source packet/flags"
		var packet: Dictionary = episode["corpse"]
		if packet["source_id"] != id or packet["source_reference"] != state["reference"] \
				or packet["source_body"] != native_type or packet["generation"] != expected_generation \
				or native_motion == null or packet["source_model_entry"] != native_motion.model_entry \
				or packet["recovery_emitted"] or packet["primary"] != 9 \
				or packet["secondary"] != 6 or packet["secondary_substate"] != 2 \
				or packet["removed"] or packet["spatial_retired"]:
			return "saved corpse generation history lost its completed source owner"
		expected_generation += 1
	if native_corpse.requested and native_corpse.generation != expected_generation - (1 if native_corpse.recovery_emitted else 0):
		return "saved corpse generation skipped or duplicated its retained history"
	if native_corpse.requested:
		if native_corpse.source_id != id or native_corpse.source_reference != state["reference"] \
				or native_corpse.source_body != native_type or native_motion == null \
				or native_corpse.source_model_entry != native_motion.model_entry:
			return "saved native corpse lost its actor/reference/model owner"
		if native_corpse.removed != retired:
			return "removed native corpse must exist only in the retired identity ledger"
		if not native_corpse.recovery_emitted:
			if not state["death_consumed"] or hp != 0 or (flags & FLAG_ALIVE) != 0 \
					or native_movement.state252 != 9 or native_melee.active() \
					or native_pursuit.live_reference != 0:
				return "saved native corpse disagrees with its lethal/action owners"
			if runtime.get("secondary") != native_corpse.secondary \
					or runtime.get("state336") != native_corpse.secondary \
					or runtime.get("state338") != native_corpse.secondary_substate \
					or runtime.get("primary_substate") != native_corpse.primary_substate \
					or native_movement.substate254 != native_corpse.primary_substate \
					or runtime.get("death_time") != native_corpse.death_time \
					or runtime.get("field288") != (1 if native_corpse.post_effects else 0) \
					or native_corpse.spatial_retired == native_movement.positioned:
				return "saved native corpse runtime/timestamp/spatial joins differ"
			if native_motion.native_death_type != native_type \
					or native_corpse.control_identity != native_motion.active_identity \
					or native_corpse.selected_motion != native_motion.active \
					or native_corpse.finished_latch != ((native_flags & CorpseAction.FINISHED) != 0):
				return "saved native corpse lost its installed/finished death control"
		else:
			if history.is_empty() or native_motion.native_death_type != 0 \
					or state["reward_consumed"] or state["generation_consumed"]:
				return "saved recovered hero lacks its spent source history/released control"
			# A fresh lethal hit may precede primary dispatch of the next
			# generation. It does not overwrite the last completed episode.
			if state["death_consumed"]:
				if hp != 0 or (flags & FLAG_ALIVE) != 0 or native_movement.state252 != 9:
					return "saved repeated hero death disagrees with its new lethal owner"
			elif hp <= 0 or (flags & FLAG_ALIVE) == 0:
				return "saved recovered hero is not admitted to live dispatch"
	elif retired:
		return "retired identity has no source corpse lifecycle"
	elif state["death_consumed"] and int(state["reference"]) != 0:
		# A lethal hit may precede this body's next ordinary primary dispatch.
		if native_motion != null and native_motion.native_death_type != 0:
			return "unrequested corpse acquired a native death control"
	native_reference = int(state["reference"])
	native_target_id = int(state["target_id"])
	native_profile_revision = int(state["profile_revision"])
	native_profile_level = int(state["profile_level"])
	native_runtime = runtime
	native_profile = profile
	native_death_consumed = state["death_consumed"]
	native_reward_consumed = state["reward_consumed"]
	native_generation_consumed = state["generation_consumed"]
	return ""
