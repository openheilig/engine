class_name Sim
extends RefCounted
## One elapsed update over the actor registry, with an explicit replay clock.
##
## main.gd's _advance_sim() is the ONLY Sim.advance call site outside
## godot-port/world/ -- a hard constraint, not a style preference: it is
## what makes "one tick loop" a greppable fact rather than a claim
## (`/usr/bin/grep -rn 'advance(' godot-port --include=*.gd | /usr/bin/grep
## -v '^godot-port/world/'` must find exactly one line).
##
## Nothing in this file references a node type, the scene tree or the
## camera: `focus` arrives as a plain Vector2 in cell space, so this class
## has no dependency on how, or whether, anything is drawn.

## Native requests 60Hz but translates by observed elapsed timer difference.
## tick_hz is only the nominal clock for explicitly clockless offline callers.
const TICK_HZ := 60
const TICK_DT := 1.0 / float(TICK_HZ)

## Three activity radii, all in cells, all with a real consumer (R10.2,
## R10.4). `R_SIM < R_RENDER < R_LOAD` is checked at runtime in `_init()`
## below -- `assert()` alone is not enough, because it is stripped out of
## release builds and this relation must hold in every build.
##
## ponytail: none of the three numbers is measured against retail -- they
## are chosen only to (a) satisfy the ordering relation and (b) sit outside
## the streamer's actual footprint, `IsoCamera.visible_cells(load_margin)`
## with `load_margin = 64.0` (main.gd) at the widest of `IsoCamera`'s three
## `ZOOM_SCALES` steps. `load_margin` is NOT changed here -- it is
## load-bearing for the image-cache sizing and for the
## `28672 quads, 63 textures` load-path invariant. The upgrade path for all
## three is a retail capture that measures Sacred's own real activity
## radius; until then these are placeholders with a checked shape, not
## recovered constants.
const R_SIM := 96.0      ## actors inside this TICK. Consumed by tick_once().
const R_RENDER := 128.0  ## actors inside this are eligible for a view node.
						  ## Reported now as a band count; view/actor_view.gd
						  ## (a later phase) is its second consumer.
const R_LOAD := 160.0    ## the documented outer bound: terrain inside this is
						  ## expected resident, so an actor inside R_SIM can
						  ## assume its ground already exists.

var tick: int = 0
var dropped: int = 0
## Per-instance tick rate, defaulting to TICK_HZ. main.gd's --tickhz=N
## overrides this via the constructor, already clamped to [1, 240] before it
## ever reaches the division in tick_dt() -- see main.gd's CLI parsing and
## threat T-01-02.
var tick_hz: int = TICK_HZ
## Recorder must persist the supplied elapsed interval, not infer it from tick.
var last_elapsed: float = 0.0
var capped_elapsed: float = 0.0

## Offline cCreature queue: 80B83CD services 83CF78C only after the
## float32 frame batch exceeds 100 ms; 816B34C registers a 50 ms period.
const RING_SERVICE_THRESHOLD := 0.10000000149011612
const RING_RECORD_PERIOD := 0.05

## Native 8246046/8246400 crosses class9/10 for any ordinary mover, and
## 81D83E8 keeps the target's layer as the endpoint while handing off melee
## only on equal support_ref+layer. These are the source-qualified owners of
## that single-threshold crossing through the bounded same-support route
## adapter: the follower 38/67 families and the Porto class8/76 and
## class14/669 hostiles, all ordinary non-ranged primary4 movers.
const PURSUIT_TRANSITION_TYPES := [38, 67, 76, 669]
var native_ring_dispatch_clock := 0.0
var native_ring_alt_pressed := false
var native_ring_alt_latched := false
var _ring_service_batch := 0.0


## Navmesh lookup for _step_actor's collision sweep. Unset (null) by
## default: main.gd's --actor-probe route never assigns one, so an actor
## there simply does not move, which is the "do not reinstate the old
## placeholder kinematics as a fallback" instruction -- not moving is not a
## fallback, it is what "no navmesh available" means.
var walk: Walkable = null

## Building swap derivation. Unset (null) by default: no derivation occurs and
## there is never a camera/caller-focus fallback. When assigned, tick_once()
## supplies only the focus actor's own cell.
var interior: Interior = null

## Per-tick output hook, invoked at the very end of tick_once(), after the
## actor loop, as `call(tick, dropped, astar_event)`. `astar_event` is the
## Dictionary path_window.track() returned this tick ({} on a tick where the
## window neither recentred nor recomputed a path). OUTPUT-ONLY by contract
## (T-04-08): it must never mutate reg, any ActorState, or this Sim -- doing
## so would make the tick no longer a pure function of its inputs, and the
## whole point of Phase 4 is that two runs driven by the same recorded input
## produce the same state. Invalid (Callable()) by default, so tick_once()
## costs nothing extra when unset.
var output_hook: Callable = Callable()
## The authoritative owner may suppress detached source-cache bodies while
## leaving unrelated actor/death simulation unchanged. Runtime-only binding.
var actor_admission: Callable = Callable()
## Runtime command seams. The session remains the sole action owner; none of
## these bindings or returned descriptors is serialized in Sim.
var primary_actor_tick: Callable = Callable()
var hero_footfalls: Callable = Callable()
var destination_command: Callable = Callable()
var destination_result: Callable = Callable()
var actor_committed: Callable = Callable()
var restrict_focus_support: Callable
## Native retry consumes the caller's one ambient sequence, never a local RNG.
var pursuit_draw: Callable = Callable()
var pursuit_admission: Callable = Callable()
var pursuit_door_query: Callable = Callable()
var counter_rate: float = 60.0

## Replay and elapsed live updates derive focus from the actor's own position,
## not a caller camera snapshot or streaming lifetime.
var focus_actor_id: int = ActorRegistry.INVALID_ID


## Optional sliding AStarGrid2D window for the focus actor (world/path_window.gd).
## Unset (null) by default -- main.gd's --actor-probe route never assigns
## one, matching `walk`'s own "no navmesh available" posture: an unset
## path_window means no path-following happens, not a fallback.
var path_window: PathWindow = null

## Single-shot goal request: consumed (and reset to INVALID_ID/NO_GOAL) on
## the very next tick_once() call after being set, mirroring how `nudge`/
## `skip` mutate state immediately before one specific tick's tick_once()
## call in Replay.replay(). Only ever applies to the actor named by
## focus_actor_id -- "one request, one goal, one path", no queue.
var pending_goal_actor_id: int = ActorRegistry.INVALID_ID
var pending_goal: Vector2i = PathWindow.NO_GOAL
# The raw point belongs to the pending goal until it becomes the active path.
var point_destination_raw := PathWindow.NO_GOAL

## Tick this request is FOR. -1 (the default) keeps the original "consumed on
## the very next tick_once()" contract, which is what Replay.replay() relies on
## -- it drives exactly one tick per call, so "next tick" and "tick N" are the
## same thing there. A caller that cannot know which tick will run next sets
## this instead, and the request then fires on the tick that carries this
## number and no other.
var pending_goal_tick: int = -1

## Single-shot window-origin offset, consumed the same way as the goal
## fields above. Zero in normal operation; Task 3's origin perturbation is
## the only writer, and it always sources the offset from the composition
## root (main.gd), never from anything inside world/.
var pending_origin_offset: Vector2i = Vector2i.ZERO

## Index into path_window.current_path() the focus actor is currently
## walking toward. Skip the from-cell on multi-cell replans; a one-cell path
## still needs travel to its own center.
var _path_step: int = 1


func _init(hz: int = TICK_HZ) -> void:
	tick_hz = clampi(hz, 1, 240)
	if not (R_SIM < R_RENDER and R_RENDER < R_LOAD):
		push_error("Sim: radius ordering violated -- R_SIM=%.1f R_RENDER=%.1f R_LOAD=%.1f, expected R_SIM < R_RENDER < R_LOAD" % [R_SIM, R_RENDER, R_LOAD])


## Public: the instance's actual per-tick delta, honoring any --tickhz=
## override in effect. Callers that need advance() to consume an exact tick
## count -- main.gd's --actor-probe route is the one that matters today --
## must feed this in, not the class constant TICK_DT, which stays sized for
## the DEFAULT tick rate only.
func tick_dt() -> float:
	return 1.0 / float(tick_hz)


## One caller update is one native elapsed update. There is no fixed-rate
## accumulator drain, catch-up burst, or dropped-displacement fallback.
var last_registry: ActorRegistry


func advance(delta: float, reg: ActorRegistry, focus: Vector2) -> int:
	if not is_finite(delta) or delta <= 0.0:
		return 0
	tick_once(reg, focus, delta)
	return 1


## Iterates reg.in_radius(focus, R_SIM) -- ascending id order -- calling
## _step_actor on each. in_radius compares squared distance with `<=`
## (actor_registry.gd), so an actor at EXACTLY R_SIM cells from focus IS
## ticked -- a decision, not an accident; `<` is equally defensible and is
## recorded here so it is not silently inferred from the code later.
##
## When focus_actor_id is set, `focus` is ignored and this tick's focus is
## that actor's own cell instead -- read AFTER `tick` is incremented but
## BEFORE any actor steps, so every actor in this same tick (including the
## focus actor itself) is selected against its pre-step position, matching
## in_radius's existing precedent of reading position once per call rather
## than per actor visited.
## 81A08EA: exact loaded cell, actual support chain, ordinary
## 8230C90 admission, then source cell-center placement. No nearest floor.
## A rejected position returns false; native recovery still restores life.
func native_recovery_position(actor: ActorState, cell: Vector2i, layer: int) -> Dictionary:
	if walk == null or interior == null:
		return {"error": "hero recovery positioning requires actual mounted world/support admission"}
	if layer < 0 or layer >= 16 or actor.native_movement.is_horse \
			or actor.native_movement.linked_ref != 0 or (actor.native_flags & 2) != 0:
		return {"error": "hero recovery position is outside ordinary unlinked support family"}
	if cell == Vector2i(6300, 1425) and actor.native_reference <= 16:
		return {"error": "special final-win recovery position requires its source object/script consumer"}
	var support := 0
	if layer != 0:
		var parent := interior.parent_for_cell(cell)
		if not parent.is_empty():
			support = interior.substate(int(parent["id"]), layer)
		if support == 0:
			return {"accepted": false}
	walk.interior = interior
	if not walk.is_open_at_support(cell.x, cell.y, support, layer):
		return {"accepted": false}
	var parent_id := 0
	var cutaway := false
	if layer != 0:
		parent_id = int(interior.parent_for_cell(cell)["id"])
		var guard := _native_recovery_cutaway_guard(cell, layer)
		if guard.has("error"):
			return guard
		cutaway = bool(guard["allowed"])
	return {"accepted": true, "world_position": Movement.cell_center(cell),
		"support_ref": support, "support_layer": layer, "parent_id": parent_id,
		"select_cutaway": cutaway}
 
## 80F1B76, independently Gold63A160: inspect first-child cells in the
## 5x5 neighborhood; marked cells consult the association at the ORIGINAL
## position/layer. Absence is the actual native bypass, not a fake trigger.
func _native_recovery_cutaway_guard(cell: Vector2i, layer: int) -> Dictionary:
	if interior.triggers == null:
		return {"error": "native recovery cutaway requires the actual trigger association owner"}
	for y in range(-2, 3):
		for x in range(-2, 3):
			var neighbor := cell + Vector2i(x, y)
			var support := interior.support_ref_at(neighbor, 1)
			if support == 0:
				continue
			var data := interior.cell_data(neighbor, support)
			if data.is_empty() or (data[30] & 4) == 0:
				continue
			var trigger := interior.triggers.script_trigger_at(cell, layer)
			if trigger >= 0 and (interior.triggers.state(trigger) & 1) == 0:
				return {"allowed": false}
	return {"allowed": true}

## 8160B68 consumes the real event265 action clock. It is a visual action,
## not an alive/death flag, UI acknowledgement, invulnerability or user pause.
var _actor_f32 := PackedFloat32Array([0.0])

func _advance_native_visual_action(actor: ActorState, dt: float) -> void:
	var runtime := actor.native_runtime
	var action := int(runtime.get("action96", 0))
	if action == 11 and runtime.has("morph_state_offset"):
		_actor_f32[0] = dt
		var elapsed := float(_actor_f32[0])
		_actor_f32[0] = float(runtime["action104"]) + elapsed
		runtime["action104"] = float(_actor_f32[0])
		return
	if action not in [4, 5]:
		return
	_actor_f32[0] = dt
	var delta := float(_actor_f32[0]) # Native 8160B68's float argument.
	_actor_f32[0] = float(runtime["action104"]) - delta
	var remaining := float(_actor_f32[0])
	if remaining < 0.0:
		if action == 4 and remaining >= -2.0:
			action = 5
			remaining = 2.0
		else:
			action = 0
			remaining = 0.0
	runtime["action96"] = action
	runtime["action104"] = remaining

func tick_once(reg: ActorRegistry, focus: Vector2, elapsed_time: float = -1.0) -> void:
	var dt := tick_dt() if elapsed_time == -1.0 else elapsed_time
	if not is_finite(dt) or dt <= 0.0:
		return
	last_elapsed = dt
	capped_elapsed += maxf(0.0, dt - Movement.MAX_ELAPSED)
	last_registry = reg
	#83D0214 retains float32 .75*old + .25*observed update frequency.
	counter_rate = maxf(1.0, float(PackedFloat32Array([0.75 * counter_rate + 0.25 / dt])[0]))
	tick += 1
	var effective_focus := focus
	var tracked: ActorState = null
	if focus_actor_id != ActorRegistry.INVALID_ID:
		tracked = reg.get_actor(focus_actor_id)
		if tracked != null:
			effective_focus = tracked.cell
	if interior != null and tracked != null:
		if not interior.bind_focus_support(tracked.support_ref, tracked.support_layer):
			push_error("Sim: invalid authored focus support")
			return
	if tracked != null:
		_bind_walk(tracked)
	var previous_dispatch_clock := native_ring_dispatch_clock
	native_ring_dispatch_clock += dt
	_actor_f32[0] = dt
	# 80B83D9 stores float32, but 80B83DF compares the unspilled sum.
	var batch := _ring_service_batch + float(_actor_f32[0])
	var service_rings := batch > RING_SERVICE_THRESHOLD
	_actor_f32[0] = 0.0 if service_rings else batch
	_ring_service_batch = _actor_f32[0]
	if service_rings:
		native_ring_alt_latched = native_ring_alt_pressed

	var astar_event: Dictionary = {}
	for id: int in reg.ids():
		if actor_admission.is_valid() and not bool(actor_admission.call(id)):
			continue
		var actor := reg.get_actor(id)
		_bind_walk(actor)
		if actor.native_ring_last_dispatch < 0.0:
			actor.native_ring_last_dispatch = previous_dispatch_clock
		if service_rings and native_ring_dispatch_clock >= actor.native_ring_last_dispatch + RING_RECORD_PERIOD:
			var elapsed := native_ring_dispatch_clock - actor.native_ring_last_dispatch
			actor.native_ring_last_dispatch = native_ring_dispatch_clock
			if actor.native_ring_time > 0.0 and (actor.native_flags & 0x10) == 0:
				# 81816CE caps the float32 elapsed input before 8181846.
				_actor_f32[0] = minf(elapsed, Movement.MAX_ELAPSED)
				_actor_f32[0] = maxf(0.0, actor.native_ring_time - float(_actor_f32[0]))
				actor.native_ring_time = _actor_f32[0]
		_advance_native_visual_action(actor, dt)
		if actor.native_motion != null:
			if id == focus_actor_id and actor.hp > 0 and hero_footfalls.is_valid():
				var contacts := actor.native_motion.footfalls(dt)
				if contacts > 0:
					hero_footfalls.call(actor, contacts)
			actor.native_motion.advance(dt)
		# Native actor dispatch: this actor's primary KiTalk precedes its
		# secondary EiMove. Do not sweep all primaries ahead of other actors.
		if primary_actor_tick.is_valid():
			primary_actor_tick.call(id)
		# A primary corpse may unregister/remove this identity. Dead secondary6
		# belongs to CorpseAction, never the alive locomotion/idle dispatcher.
		if reg.get_actor(id) == null:
			continue
		if actor.native_death_consumed:
			actor.ticks_simulated += 1
			if actor.native_motion != null:
				actor.native_motion.consume_request(dt)
			if actor_committed.is_valid():
				actor_committed.call(id)
			continue
		if actor.native_corpse.recovery_emitted and actor.native_motion != null \
				and int(actor.native_runtime["secondary"]) == 0 \
				and int(actor.native_runtime["state338"]) == 0:
			var idle_reason := actor.native_motion.enter_native_idle()
			if not idle_reason.is_empty():
				push_error(idle_reason)
				continue
			actor.native_runtime["state338"] = 1
		if path_window != null and actor == tracked and not actor.native_pursuit.moving():
			astar_event = _track_destination(tracked)
		_step_actor(actor, dt)
		if actor.native_motion != null:
			actor.native_motion.consume_request(dt)
		if actor_committed.is_valid():
			actor_committed.call(id)
	# Derive after movement so this tick's dump observes the cell the actor
	# actually reached. The source is still the focus actor itself -- never
	# effective_focus's caller value, camera state, or streaming state.
	if interior != null and tracked != null:
		# Primary source positioning can replace support after the initial
		# binding. Actor state is authoritative at this boundary too.
		if not interior.bind_focus_support(tracked.support_ref, tracked.support_layer):
			push_error("Sim: invalid committed focus support")
			return
		interior.derive(tracked.cell)
		tracked.support_ref = interior.support_ref()
		tracked.support_layer = interior.support_layer()
		if actor_committed.is_valid():
			actor_committed.call(tracked.id)
	if tracked != null:
		_bind_walk(tracked)
	if output_hook.is_valid():
		output_hook.call(tick, dropped, astar_event)

func _track_destination(tracked: ActorState) -> Dictionary:
	var goal_this_tick := PathWindow.NO_GOAL
	var due := pending_goal_tick < 0 or pending_goal_tick == tick
	if due and pending_goal_actor_id == tracked.id and pending_goal != PathWindow.NO_GOAL:
		goal_this_tick = pending_goal
	var offset := pending_origin_offset
	if due:
		pending_goal_actor_id = ActorRegistry.INVALID_ID
		pending_goal = PathWindow.NO_GOAL
		pending_goal_tick = -1
	pending_origin_offset = Vector2i.ZERO
	var from_cell := Vector2i(floori(tracked.cell.x), floori(tracked.cell.y))
	var t0 := Time.get_ticks_usec()
	var event := path_window.track(from_cell, goal_this_tick, offset)
	if not event.is_empty():
		_path_step = 0 if path_window.current_path().size() == 1 else 1
		if bool(event.get("filled", false)):
			print("path_window\tfill_us=%d\ttick=%d" % [Time.get_ticks_usec() - t0, tick])
	return event


## Direct command refresh and destination traversal share native Q16/Q10
## arithmetic, but only held/local travel uses the near-target admission scan.
func _step_actor(a: ActorState, dt: float) -> void:
	a.ticks_simulated += 1
	if a.native_runtime.has("ritual_carrier"): return
	if a.is_attached_rider() or int(a.native_runtime.get("secondary", 0)) == 7:
		a.movement_phase = 0
		return
	if a.native_pursuit.moving():
		_step_pursuit(a, dt)
		return
	var command: Dictionary = destination_command.call(a.id) if destination_command.is_valid() else {}
	var terminal := str(command.get("terminal_pending", ""))
	if terminal in ["move_completed", "move_failed"]:
		# EiMove substate2 retires state336 only on this next secondary
		# invocation, after this update's primary has observed state1.
		_destination_finished(a, "completed" if terminal == "move_completed" else "failed")
		command = {}
	if walk == null:
		var was_active := a.movement_phase == 1 or a.movement_phase == 2
		a.movement_phase = 3 if was_active else 0
		_step_motion(a, dt)
		return
	_bind_walk(a)
	var movement := a.native_movement
	# Native8197C8A can change actor504 for an available clip after rate885
	# has been prepared. It does not grant another rate calculation here.
	if a.native_motion != null and movement.configured:
		movement.mode = a.native_motion.resolve_mode(movement.mode)
	movement.focus_actor = a.id == focus_actor_id
	var destination := path_window != null and a.id == focus_actor_id and path_window.has_goal()
	var local_command := not destination and a.heading != Vector2.ZERO
	var direct := local_command and a.local_command_direct
	var active := movement.ready() and (destination or local_command)
	var was_active := a.movement_phase == 1 or a.movement_phase == 2
	var same_command := a.direct_movement == direct
	# Adapter canonicalization is not physical travel. Support/contact consumers
	# receive only the integer displacement actually accepted by Movement.
	var before_world := movement.world_position if movement.positioned else Movement.cell_to_world(a.cell)
	if destination and active:
		movement.direct_active = false
		movement.begin_step(a, dt, tick)
		_follow_path(a, command)
	elif local_command and active:
		var target := movement.local_target
		if not target.is_finite():
			# Script headings supply intent, not a pointer-distance speed.
			target = a.cell + a.heading.normalized() * float(movement.rate) * Movement.WORLD_TO_CELL
		movement.step(a, target, direct, dt, walk, tick)
		_reached_focus_stair(a, before_world)
		if (direct and not movement.command_accepted) or (not direct and movement.world_position == Movement.cell_to_world(target)):
			a.heading = Vector2.ZERO
			movement.local_target = Vector2(INF, INF)
	else:
		movement.stop()
		movement.last_update = tick
	active = active and movement.command_accepted
	a.movement_phase = (2 if was_active and same_command else 1) if active else (3 if was_active else 0)
	if active:
		a.direct_movement = direct
	var changed_storey := a.id == focus_actor_id and walk.support_layer != a.support_layer
	_step_motion(a, dt)
	var resolved := Vector2(movement.world_position - before_world) * Movement.WORLD_TO_CELL if movement.positioned else Vector2.ZERO
	if resolved.length_squared() > 0.0 and interior != null and a.id != focus_actor_id:
		interior.refresh_actor_support(a)
		_bind_walk(a)
	if not changed_storey:
		_push_displaced(a, resolved)

func _step_pursuit(a: ActorState, dt: float) -> void:
	var pursuit := a.native_pursuit
	var movement := a.native_movement
	var was_active := a.movement_phase in [1, 2]
	var before := movement.world_position
	# Movement._commit publishes the reached-cell support inside the travel
	# step; sample the pre-step identity so the post-cross reset below fires on
	# the authoritative arrival frame, not one primary dispatch later.
	var prior_support := a.support_ref
	var prior_layer := a.support_layer
	_bind_walk(a)
	if pursuit.substate == 2:
		# Primary ran first and could replace terminal movement with attack.
		a.native_runtime["secondary"] = 2
		a.native_runtime["state336"] = 2
		pursuit.secondary = 2
		pursuit.inverted = false
		a.native_runtime["flags512"] = int(a.native_runtime.get("flags512", 0)) & ~0x800
		movement.stop()
		a.movement_phase = 3 if was_active else 0
		_step_motion(a, dt)
		return
	if walk == null or not movement.ready() or pursuit.support != a.support_ref or pursuit.layer != a.support_layer:
		if destination_result.is_valid():
			destination_result.call(a.id, "ordinary pursuit needs its admitted same-support unmounted actor: id=%d type=%d actor=%d/%d route=%d/%d movement_ready=%s walk_bound=%s" % [
				a.id, a.native_type, a.support_ref, a.support_layer, pursuit.support, pursuit.layer, movement.ready(), walk != null])
		movement.stop()
		return
	if a.native_motion != null:
		if int(a.native_runtime.get("class", 0)) == 1:
			# The composition root's real Shift request owns this preference;
			# primary NPC mode draws must not overwrite controllable hardware.
			movement.mode = a.native_motion.mode
		movement.mode = a.native_motion.resolve_mode(movement.mode)
	movement.focus_actor = a.id == focus_actor_id
	if movement.world_position == pursuit.endpoint or pursuit.substate == 1 and pursuit.stop_mode == 1 \
			and pursuit.radius > 0 and a.support_layer == pursuit.layer \
			and _raw_distance(movement.world_position,pursuit.endpoint) < pursuit.radius:
		pursuit.terminal()
		a.native_runtime["state338"] = 2
		movement.stop()
		return
	var fresh := pursuit.substate == 0
	if pursuit.needs_refresh(tick, counter_rate, a.native_reference, int(a.native_runtime.get("owner_ref", 0))):
		var result := NativeRoute.request(a, pursuit.endpoint, walk, pursuit.force == 123, pursuit_admission)
		if result.has("error"):
			if destination_result.is_valid(): destination_result.call(a.id, str(result["error"]))
			movement.stop()
			return
		if int(result["result"]) == 0 and fresh and pursuit.retry == 0:
			if not pursuit_draw.is_valid():
				if destination_result.is_valid(): destination_result.call(a.id, "native refused pursuit requires caller ambient retry292 draws")
				movement.stop()
				return
			pursuit.retry = 1
			pursuit.endpoint += Vector2i(int(pursuit_draw.call()) % 101 - 50, int(pursuit_draw.call()) % 101 - 50)
			result = NativeRoute.request(a, pursuit.endpoint, walk, false, pursuit_admission)
			if result.has("error"):
				if destination_result.is_valid(): destination_result.call(a.id, str(result["error"]))
				movement.stop()
				return
		pursuit.install(result, tick)
		var rate_reason := movement.configure(movement.walk_speed, movement.run_speed, movement.percentage,
			movement.actor_multiplier, movement.game_speed, movement.mode)
		if rate_reason != "":
			if destination_result.is_valid(): destination_result.call(a.id, rate_reason)
			return
		if int(result["result"]) == 0:
			if fresh and int(a.native_runtime.get("class", 0)) == 14:
				var door: Dictionary = pursuit_door_query.call(a) if pursuit_door_query.is_valid() else {
					"error": "81C7BCE initial hostile pursuit requires the native door query owner"}
				if door.has("error"):
					if destination_result.is_valid(): destination_result.call(a.id, str(door["error"]))
					movement.stop()
					return
				if door["reference"] != 0:
					# A delivered event7 owns the next primary dispatch.
					movement.stop()
					return
				# 824BDxx: zero enters the fresh-secondary reset, not the primary reset.
			if not fresh and int(a.native_runtime.get("class", 0)) == 1 and a.heading != Vector2.ZERO and a.local_command_direct:
				# Only the source controllable continuation refusal enters the
				# existing local helper. Ordinary admission is never bypassed.
				movement.step(a, Movement.world_to_cell(pursuit.endpoint), true, dt, walk, tick)
				a.movement_phase = 2 if was_active else 1
				a.direct_movement = true
				_step_motion(a, dt)
				return
			if fresh:
				pursuit.secondary = 0
				pursuit.substate = 0
				pursuit.retry = 0
				a.native_runtime["secondary"] = 0
				a.native_runtime["state336"] = 0
			else: pursuit.terminal()
			movement.stop()
			a.movement_phase = 3 if was_active else 0
			_step_motion(a, dt)
			return
	var phase := 1 if fresh else 2
	# Move-start clip admission precedes generic displacement, not just a
	# movement_phase assertion. One native control owner, no second advance.
	if a.native_motion != null:
		a.native_motion.apply_locomotion(phase, false, movement.percentage, movement.actor_multiplier, movement.mode)
		var selected := a.native_motion.select(movement.mode)
		if selected == 0 or selected not in [a.native_motion.active, a.native_motion.queued]:
			if destination_result.is_valid(): destination_result.call(a.id, "native move-start control admission refused")
			pursuit.clear()
			a.native_movement.state252 = 0
			a.native_movement.substate254 = 0
			a.native_runtime["secondary"] = 0
			movement.stop()
			return
	pursuit.substate = 1
	a.native_runtime["state338"] = 1
	movement.direct_active = false
	movement.begin_step(a, dt, tick)
	while pursuit.cursor + 1 < pursuit.points.size():
		var reached := movement.travel_segment(a, pursuit.points[pursuit.cursor + 1], walk)
		if not reached: pursuit.points[pursuit.cursor] = movement.world_position
		#382 is a source reference, not the actor allocator or transient601.
		var live: ActorState = null
		for id: int in last_registry.ids():
			var candidate := last_registry.get_actor(id)
			if candidate.native_reference == pursuit.live_reference:
				live = candidate
				break
		if movement.state252 in [1,4,10,12] and movement.world_position != before \
				and live != null and pursuit.live_stop(movement.world_position, live.native_movement.world_position):
			pursuit.terminal()
			break
		if not movement.command_accepted and movement.remaining_units == 0 and not reached:
			# Generic updater placement refusal clears route; primary sees
			# the stopped secondary on the following actor invocation.
			pursuit.points.clear()
			pursuit.cursor = 0
			if a.native_motion != null:
				var idle := a.native_motion.select(0)
				if idle != 0: a.native_motion._blend(idle, 0.2, 1.0)
			break
		if not reached: break
		pursuit.cursor += 1
		if movement.world_position == pursuit.endpoint:
			pursuit.terminal()
			break
		# A grid-adjusted or capped route is not terminal success. Its last
		# source cursor survives so EiMove's near-end refresh can re-admit.
		if pursuit.cursor + 1 >= pursuit.points.size(): break
	a.native_runtime["state338"] = pursuit.substate
	a.movement_phase = phase if movement.command_accepted else (3 if was_active else 0)
	a.direct_movement = false
	var resolved := Vector2(movement.world_position - before) * Movement.WORLD_TO_CELL
	if resolved.length_squared() > 0.0 and interior != null and a.id != focus_actor_id:
		interior.refresh_actor_support(a)
		if (a.native_type in PURSUIT_TRANSITION_TYPES \
				or NativePursuit.is_porto_market_support(a.native_type, prior_support) \
				or NativePursuit.is_porto_market_support(a.native_type, a.support_ref)) \
				and pursuit.stop_mode == 0 and pursuit.radius == 0 and not pursuit.inverted \
				and (a.support_ref != prior_support or a.support_layer != prior_layer):
			pursuit.clear()
			movement.substate254 = 1
			a.native_runtime["secondary"] = 0
			a.native_runtime["state336"] = 0
			a.native_runtime["state338"] = 0
		_bind_walk(a)
	_push_displaced(a, resolved)


## Exactly one call per committed actor step, including stationary actors.
## Rendering consumes this state; it never supplies its own clock or phase.
func _step_motion(a: ActorState, dt: float) -> void:
	if a.native_motion == null:
		return
	var movement := a.native_movement
	if not a.native_melee.active() and int(a.native_runtime.get("defence_control", 0)) == 0 \
			and not a.native_death_consumed and not a.native_runtime.has("stationary_attack") \
			and not a.native_runtime.has("art_action"):
		a.native_motion.apply_locomotion(a.movement_phase, a.direct_movement,
			movement.percentage, movement.actor_multiplier, movement.mode)
	if not a.native_motion.error.is_empty():
		push_error("Sim: native actor motion: %s" % a.native_motion.error)


## Ordinary contact can displace an NPC, but must not move the controlled hero.
func _push_displaced(mover: ActorState, delta: Vector2) -> void:
	var reg := last_registry
	if reg == null or mover.id == focus_actor_id or delta.length_squared() == 0.0:
		return
	var next_cell := Vector2i(int(mover.cell.x), int(mover.cell.y))
	for aid in reg.ids():
		if aid == focus_actor_id: continue
		var other: ActorState = reg.get_actor(int(aid))
		if other == null or other.id == mover.id or other.is_attached_rider() or other.native_runtime.has("ritual_carrier"):
			continue
		if (other.flags & ActorState.FLAG_ALIVE) == 0:
			continue
		if other.support_layer != mover.support_layer or other.support_ref != mover.support_ref:
			continue
		if Vector2i(int(other.cell.x), int(other.cell.y)) != next_cell:
			continue
		var push := Vector2(signf(delta.x), signf(delta.y))
		if absf(delta.x) >= absf(delta.y):
			push.y = 0.0
		else:
			push.x = 0.0
		if push.length_squared() > 0.0:
			_bind_walk(other)
			var before := other.cell
			other.cell = Movement.sweep(before, push, walk)
			if other.cell != before:
				other.native_movement.rebind_position(other.cell)
				other.cell = Movement.world_to_cell(other.native_movement.world_position)
			if other.cell != before and interior != null:
				interior.refresh_actor_support(other)
			_bind_walk(mover)
		break

## One collision context per actor; restore focus at tick end for click queries.
func _bind_walk(a: ActorState) -> void:
	if walk == null:
		return
	walk.interior = interior
	walk.support_ref = a.support_ref
	walk.support_layer = a.support_layer
	walk.restrict_to_support = a.id == focus_actor_id and restrict_focus_support.is_valid() \
		and restrict_focus_support.call(a)


func _reached_focus_stair(actor: ActorState, before: Vector2i) -> bool:
	if interior == null or actor.id != focus_actor_id or not interior.advance_focus_stair(actor,before):
		return false
	actor.native_movement.stop()
	actor.heading = Vector2.ZERO
	actor.native_movement.local_target = Vector2(INF, INF)
	return true


## Consume every successive point with the same elapsed budget. The integer
## endpoint is final; no sub-tick fraction is discarded and no goal overshoots.
func _follow_path(a: ActorState, command: Dictionary = {}) -> void:
	var path := path_window.current_path()
	if path.is_empty():
		_destination_finished(a, "move_failed", command)
		return
	if not command.is_empty():
		if destination_result.is_valid():
			destination_result.call(a.id, "moving")
		# EiMove checks the retained endpoint AND retained support ordinal
		# before travel. This is not the generic updater's live-target test.
		if a.support_layer == int(command["layer"]) and int(command["radius"]) > 0 \
				and _raw_distance(a.native_movement.world_position, command["endpoint"]) < int(command["radius"]):
			_destination_finished(a, "move_completed", command)
			return
	while _path_step < path.size():
		var target := Movement.cell_center(path[_path_step])
		if not command.is_empty() and _path_step == path.size() - 1:
			target = command["endpoint"]
		elif _path_step == path.size() - 1 and point_destination_raw != PathWindow.NO_GOAL \
				and Movement.native_cell(point_destination_raw) == path_window.goal_cell():
			target = point_destination_raw
		var before := a.native_movement.world_position
		var reached := a.native_movement.travel_segment(a, target, walk)
		if _reached_focus_stair(a,before):
			_destination_finished(a,"move_completed",command)
			return
		# Ordinary non-inverted action10 updater stops at an accepted integer
		# position using LIVE target distance; unlike EiMove, no layer test.
		if not command.is_empty() and int(command["radius"]) > 0 \
				and _raw_distance(a.native_movement.world_position, command["live_endpoint"]) < int(command["radius"]):
			_destination_finished(a, "move_completed", command)
			return
		if not reached:
			return
		_path_step += 1
	_destination_finished(a, "move_completed", command)

func _destination_finished(a: ActorState, state: String, command: Dictionary = {}) -> void:
	if path_window != null:
		path_window.clear_goal()
	point_destination_raw = PathWindow.NO_GOAL
	if destination_result.is_valid() and (not command.is_empty() or state in ["completed", "failed"]):
		destination_result.call(a.id, state)

static func _raw_distance(first: Vector2i, second: Vector2i) -> int:
	return preload("res://world/talk_command.gd").raw_distance(first, second)


## Simulation order over the full registry, nearest-to-`centre` first (R10.3).
## `Array.sort_custom` is heapsort and explicitly UNSTABLE in Godot 4.7 --
## two elements that compare equal can come out in either relative order,
## and that order is not even guaranteed consistent between runs of the same
## process. The comparator below ends its key in the actor id: ids are
## unique (ActorRegistry's own guarantee -- monotonic, never reused), so no
## two elements can ever compare equal, and heapsort's instability becomes
## structurally UNREACHABLE rather than merely unlikely. Any future
## simulation sort added anywhere in godot-port/world/ must end its key in
## the actor id for the same reason -- this is the one place that reasoning
## is spelled out; every later sort just follows the shape.
##
## dist_sq is compared with exact float equality, not is_equal_approx: an
## approximate primary comparison would silently merge two genuinely
## different distances into a tie and hand the outcome to the id, which is
## a different ordering rule than the one specified here.
##
## Combat's Phase 8 target selection is this function's first real consumer
## -- written correctly now rather than retrofitted.
func order_by_distance(reg: ActorRegistry, centre: Vector2) -> PackedInt64Array:
	var pairs: Array[Array] = []
	for id: int in reg.ids():
		var a := reg.get_actor(id)
		pairs.append([centre.distance_squared_to(a.cell), id])
	pairs.sort_custom(func(x: Array, y: Array) -> bool:
		var dx: float = x[0]
		var dy: float = y[0]
		if dx != dy:
			return dx < dy
		return int(x[1]) < int(y[1]))
	var out := PackedInt64Array()
	out.resize(pairs.size())
	for i in pairs.size():
		out[i] = pairs[i][1]
	return out
