extends "res://checks/check.gd"
## Native arithmetic/command behavior; authored support/admission has separate checks.

class GridAdmission extends Walkable:
	var blocked: Array[Vector2i] = []
	func _init() -> void:
		super(null)
	func is_open(cx: int, cy: int) -> bool:
		return not blocked.has(Vector2i(cx, cy))

func _init() -> void:
	super()
	var walk := GridAdmission.new()
	var slow := _actor()
	var fast := _actor()
	expect(slow.native_movement.configure(64, 128, 100, 1.0, 1.0, 1).is_empty(), "known walk mode configures")
	expect(fast.native_movement.configure(64, 128, 100, 1.0, 1.0, 2).is_empty(), "known run mode configures")
	_step(slow, walk, 0.25, Vector2(10, 0))
	_step(fast, walk, 0.25, Vector2(10, 0))
	expect(fast.cell.x > slow.cell.x, "creature rate mode must change displacement independently of command mode")
	var invalid := _actor()
	expect(not invalid.native_movement.configure(0, 128, 100, 1.0, 1.0, 1).is_empty(), "unknown selected creature rate fails closed")
	_step(invalid, walk, 0.25, Vector2(10, 0))
	expect(invalid.cell == Vector2.ZERO, "unknown rate cannot synthesize a fallback speed")
	var whole := _actor()
	var parts := _actor()
	_step(whole, walk, 0.25, Vector2(10, 0))
	for _part in 4:
		_step(parts, walk, 0.0625, Vector2(10, 0))
	expect(whole.cell == parts.cell, "exact binary elapsed partitions preserve native straight displacement")
	var fractional := _actor()
	_step(fractional, walk, 1.0 / 128.0, Vector2(10, 0))
	expect(fractional.cell == Vector2.ZERO, "sub-world-unit elapsed budget cannot move early")
	_step(fractional, walk, 1.0 / 128.0, Vector2(10, 0))
	expect(fractional.cell.x > 0.0, "Q16 fraction must survive until a whole native world unit is earned")
	var negative := _actor()
	var positive := _actor()
	for _part in 8:
		_step(negative, walk, 0.0625, Vector2(-10, -5))
		_step(positive, walk, 0.0625, Vector2(10, 5))
	expect(negative.cell == -positive.cell, "signed Q10 division/remainders must preserve negative travel symmetry")
	var endpoint := _actor()
	var target := Movement.world_to_cell(Vector2i(3, 0))
	_step(endpoint, walk, 0.25, target)
	var arrival := endpoint.cell
	_step(endpoint, walk, 0.25, target)
	expect(arrival == Movement.world_to_cell(Movement.cell_to_world(target)) and endpoint.cell == arrival, "destination consumes its final native endpoint without overshoot or repeated travel")
	walk.blocked = [Vector2i(1, 1)]
	var corner := Vector2(0.99, 0.99)
	expect(Movement.sweep(corner, Vector2(0.03, 0.03), walk) == corner, "whole candidate corner refusal must not slide an individually open axis")
	walk.blocked.clear()
	_check_release(walk)
	_check_catchup(walk)
	_check_local_admission(walk)
	_check_departed_cell_avoidance(walk)
	_check_cached_rate(walk)
	_check_ring_clock(walk)
	finish()


func _check_ring_clock(walk: GridAdmission) -> void:
	var registry := ActorRegistry.new()
	var id := registry.spawn(1, Vector2.ZERO, 1, 1)
	var actor := registry.get_actor(id)
	var sim := Sim.new()
	sim.walk = walk
	actor.native_ring_time = 1.0
	sim.native_ring_alt_pressed = true
	# The exact original float32 threshold is not itself a service opportunity.
	sim.tick_once(registry, Vector2.ZERO, 0.10000000149011612)
	expect(actor.native_ring_time == 1.0, "render ticks do not debit a ring at the 100 ms service boundary")
	expect(not sim.native_ring_alt_latched, "Alt is not published before the retail service pass")
	var newcomer := registry.get_actor(registry.spawn(1, Vector2.ZERO, 1, 1))
	newcomer.native_ring_time = 1.0
	sim.tick_once(registry, Vector2.ZERO, 0.02499999850988388)
	expect(actor.native_ring_time == 0.875, "first due service debits the entire elapsed interval")
	expect(newcomer.native_ring_time == 1.0, "a just-registered creature is not due at the shared service pass")
	expect(sim.native_ring_alt_latched, "the service pass publishes Alt")
	sim.native_ring_alt_pressed = false
	sim.tick_once(registry, Vector2.ZERO, 0.0625)
	expect(actor.native_ring_time == 0.875, "a render between service opportunities leaves the fade still")
	expect(sim.native_ring_alt_latched, "Alt release between service passes does not prematurely clear the latch")
	sim.tick_once(registry, Vector2.ZERO, 0.0625)
	expect(actor.native_ring_time == 0.75, "service resets the batch, not a periodic catch-up counter")
	expect(is_equal_approx(newcomer.native_ring_time, 0.85), "the newcomer spends elapsed time since its own registration")
	expect(not sim.native_ring_alt_latched, "the next service pass publishes Alt release")
	sim.actor_admission = func(_id: int) -> bool: return false
	sim.tick_once(registry, Vector2.ZERO, 0.125)
	expect(actor.native_ring_time == 0.75, "a refused record does not consume timer or update its timestamp")
	sim.actor_admission = Callable()
	sim.tick_once(registry, Vector2.ZERO, 0.125)
	expect(actor.native_ring_time == 0.5, "the next admitted update spends elapsed time since the last dispatch")
	for _step_index in 2:
		sim.tick_once(registry, Vector2.ZERO, 0.25)
	expect(actor.native_ring_time == 0.0, "ring expiration clamps to zero")
	actor.native_ring_time = 1.0
	sim.tick_once(registry, Vector2.ZERO, 1.0)
	expect(actor.native_ring_time == 0.699999988079071,
		"a long actor update spends only retail's capped float32 0.3 seconds")

func _actor() -> ActorState:
	var actor := ActorState.new()
	actor.facing = Vector2.ZERO
	actor.native_movement.configure(64, 128, 100, 1.0, 1.0, 1)
	actor.native_movement.configure_steering(0, false, 0)
	return actor

func _step(actor: ActorState, walk: Walkable, elapsed: float, target: Vector2) -> void:
	actor.native_movement.step(actor, target, false, elapsed, walk)

func _check_release(walk: Walkable) -> void:
	var reg := ActorRegistry.new()
	var id := reg.spawn(1, Vector2.ZERO, 1, 1)
	var actor := reg.get_actor(id)
	actor.facing = Vector2.ZERO
	actor.native_movement.configure(64, 128, 100, 1.0, 1.0, 1)
	actor.native_movement.configure_steering(0, false, 0)
	var sim := Sim.new()
	sim.walk = walk
	actor.heading = Vector2.RIGHT
	sim.tick_once(reg, actor.cell, 0.0625)
	expect(actor.movement_phase == 1 and actor.direct_movement, "held command begins a distinct direct movement phase")
	sim.tick_once(reg, actor.cell, 0.0625)
	expect(actor.movement_phase == 2, "held refresh continues rather than restarting")
	actor.heading = Vector2.ZERO
	var released := actor.cell
	sim.tick_once(reg, actor.cell, 0.0625)
	expect(actor.cell == released and actor.movement_phase == 3, "release stops displacement with one winddown step")
	sim.tick_once(reg, actor.cell, 0.0625)
	expect(actor.cell == released and actor.movement_phase == 0, "released movement stays idle after winddown")

func _check_catchup(walk: Walkable) -> void:
	var actor := _actor()
	actor.native_movement.last_update = 1
	actor.native_movement.step(actor, Vector2(10, 0), false, 0.0625, walk, 4)
	var expected := _actor()
	_step(expected, walk, 0.1875, Vector2(10, 0))
	expect(actor.cell == expected.cell, "actor skipped-update counter multiplies elapsed before source cap")
	var cap := _actor()
	var capped := _actor()
	_step(cap, walk, 1.0, Vector2(10, 0))
	_step(capped, walk, Movement.MAX_ELAPSED, Vector2(10, 0))
	expect(cap.cell == capped.cell, "elapsed budget observes the native 0.30000001 cap")

func _check_local_admission(walk: GridAdmission) -> void:
	var actor := _actor()
	actor.cell = Vector2(0.95, 0.5)
	actor.native_movement.bind_position(actor.cell)
	walk.blocked = [Vector2i(1, 0)]
	var before := actor.cell
	var target := Vector2(4.0, 0.5)
	var endpoint := actor.native_movement.local_endpoint(Movement.cell_to_world(target), walk)
	expect(Movement.native_cell(endpoint) != Vector2i(1, 0), "near-target scan cannot select its refused crossed cell")
	actor.native_movement.step(actor, target, true, 0.25, walk)
	expect(actor.cell != before and walk.is_open(int(actor.cell.x), int(actor.cell.y)), "source local side admission must permit actual admitted steering without broadening the wall gate")
	walk.blocked.clear()

func _check_departed_cell_avoidance(walk: GridAdmission) -> void:
	var actor := _actor()
	actor.cell = Vector2(0.5, 0.5)
	actor.native_movement.bind_position(actor.cell)
	for target: Vector2 in [Vector2(0.5, 1.5), Vector2(1.5, 1.5)]:
		for _tick in 3:
			_step(actor, walk, 0.3, target)
	walk.blocked = [Vector2i(1, -1)]
	var endpoint := actor.native_movement.local_endpoint(Vector2i(60, -80), walk)
	expect(endpoint == Vector2i(134, 26),
		"local obstacle choice cannot return to the second departed cell after two crossings")
	walk.blocked.clear()

func _check_cached_rate(walk: Walkable) -> void:
	var actor := _actor()
	actor.native_movement.configure(60, 170, 130, 1.0, 1.25, 2)
	# Native motion availability changes actor504 after rate885 was prepared.
	# A saved cache must not be regenerated from the later physical selector.
	actor.native_movement.mode = 1
	var saved: Dictionary = JSON.parse_string(JSON.stringify(actor.native_movement.snapshot()))
	var resumed := _actor()
	var reason := resumed.native_movement.restore(saved)
	expect(reason == "", "valid cached run rate with physical WALK must restore: %s" % reason)
	_step(resumed, walk, 0.25, Vector2(10, 0))
	expect(resumed.native_movement.world_position == Vector2i(69, 0),
		"restored native rate cache grants69 world units, not a recomputed walk budget")
