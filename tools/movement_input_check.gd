extends "res://checks/check.gd"
## Actual Drive/Input/Camera/Sim consumer; no retail image or actor-render fixture.
## Graphical renderer with --fixed-fps 60: Drive's frame clock and the actual
## simulation/camera delta must share the same timeline, not wall-clock GPU lag.
const App := preload("res://main.gd")

class MovementHost extends Node:
	var app: Node
	var direct_moved := false
	func _await_settled() -> bool:
		await RenderingServer.frame_post_draw
		return is_instance_valid(self)
	func _process(delta: float) -> void:
		var actor: ActorState = app._registry.get_actor(app._player_id)
		var before := actor.cell
		app._advance_sim(delta, app._focus_cell())
		if actor.heading != Vector2.ZERO and actor.cell != before:
			direct_moved = true
		app._cam.follow_world(actor.native_movement.world_position)
		app._cam.movement_active = actor.movement_phase in [1, 2]

func _init() -> void:
	super()
	allow_frames(30000)
	_exercise.call_deferred()

func _exercise() -> void:
	var install := Sacred.find_install()
	var world := Sacred.World.new(install.path_join("world"))
	var statics := Sacred.Statics.new(Sacred.Pak.new(install.path_join("world/static.pak")))
	var interior := Interior.new(world, statics, Interior.Triggers.new(install.path_join("world/triggers.pak")))
	var app := App.new()
	# The assembled fixture enters the playing state without the boot menu.
	app._ui_paused = false
	app._session = GameSession.new_game(install, Vector2(3236.5, 2511.5))
	app._registry = app._session.registry
	app._player_id = app._session.player_id
	app._sim = app._session.sim
	app._sim.interior = interior
	app._sim.walk = Walkable.new(world)
	app._sim.path_window = PathWindow.new(app._sim.walk)
	app._sim.focus_actor_id = app._player_id
	var actor: ActorState = app._registry.get_actor(app._player_id)
	interior.place_focus(actor.cell, 1, 1)
	actor.support_ref = interior.support_ref()
	actor.support_layer = interior.support_layer()
	var host := MovementHost.new()
	host.app = app
	root.add_child(host)
	app._cam = IsoCamera.new()
	host.add_child(app._cam)
	# A controlled source clock avoids calendar-dependent float32 press ages.
	app._cam.set_input_clock(17.0)
	app._cam.current = true
	app._cam.set_zoom_index(1)
	app._cam.look_at_cell(actor.cell)
	app._cam.move_click.connect(app._on_move_click)
	app._cam.move_steer.connect(app._on_move_steer)
	app._cam.steer_released.connect(app._on_steer_released)
	var initial := actor.cell
	var output := "--drive-out=" + ProjectSettings.globalize_path("user://movement-input-check")
	var result: Dictionary = await Drive.run(host,
		["--drive=0 click 640 400; 600 key iso_left 1", "--drive-clock=frames", output])
	expect(result["ok"], "ordinary short click timeline completes")
	expect(actor.cell == initial and not app._sim.path_window.has_goal(),
		"unprivileged blocked destination refuses motion rather than borrowing a world-query privilege")
	result = await Drive.run(host,
		["--drive=0 click 369 553; 600 key iso_left 1", "--drive-clock=frames", output])
	expect(result["ok"], "admitted ordinary short click timeline completes")
	expect(actor.cell != initial and app._sim.path_window.has_goal(),
		"short click release retains destination travel instead of cancelling")
	result = await Drive.run(host,
		["--drive=0 hold 640 400; 550 move 642 400; 750 release", "--drive-clock=frames", output])
	expect(result["ok"], "ordinary long hold timeline completes")
	expect(host.direct_moved, "held direct steering produces actual collision-swept movement")
	expect(not app._sim.path_window.has_goal() and actor.heading == Vector2.ZERO,
		"direct held movement release stops steering and cannot retain a distant path")
	var released := actor.cell
	result = await Drive.run(host,
		["--drive=250 key iso_left 1", "--drive-clock=frames", output])
	expect(result["ok"] and actor.cell == released,
		"released direct movement remains physically quiescent")
	host.remove_child(app._cam)
	app._cam.free()
	_check_held_producers()
	host.queue_free()
	app.free()
	finish()


func _check_held_producers() -> void:
	var camera := IsoCamera.new()
	root.add_child(camera)
	camera.set_process(false)
	camera.set_zoom_index(1)
	camera.follow_world(Vector2i(173688, 134781))
	expect(camera.viewport_to_cell(Vector2(318, 312)) == Vector2i(3232, 2511),
		"followed ground input uses the native inverse and truncates before cell conversion")
	var goals: Array[Vector2i] = []
	var headings: Array[Vector2] = []
	camera.move_click.connect(func(cell: Vector2i, _raw: Vector2i) -> void: goals.append(cell))
	camera.move_steer.connect(func(heading: Vector2) -> void: headings.append(heading))
	camera.set_input_clock(20.0)
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.position = Vector2(640, 400)
	press.pressed = true
	Input.parse_input_event(press)
	Input.flush_buffered_events()
	var pressed := Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
	expect(pressed and goals.size() == 1 and headings.is_empty(),
		"ordinary press on the ground submits a point")
	camera._process(0.6)
	expect(headings.is_empty(),
		"an aged press alone does not produce a periodic command for an idle actor")
	var motion := InputEventMouseMotion.new()
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	motion.position = Vector2(628, 410)
	motion.relative = motion.position - press.position
	Input.parse_input_event(motion)
	Input.flush_buffered_events()
	expect(goals.size() == 1 and headings.size() == 1,
		"aged mouse motion submits direct mode at the input event, not a point")
	var released := press.duplicate() as InputEventMouseButton
	released.pressed = false
	Input.parse_input_event(released)
	Input.flush_buffered_events()
	goals.clear()
	headings.clear()
	# Keep the press stamp in the future after rounding while the poll matures.
	camera.set_input_clock(1000000033.0)
	camera._process(0.12)
	camera.movement_active = true
	Input.parse_input_event(press.duplicate())
	Input.flush_buffered_events()
	for i in 3:
		camera._process(0.101)
	expect(goals.size() == 1 and headings.is_empty(), "moving poll waits for its independent window")
	camera._process(0.101)
	var clock := camera.input_clock_snapshot()
	expect(goals.size() == 1 and headings.size() == 1 and clock["clock"] < clock["press_clock"],
		"a moving poll submits direct mode even when the float32 press stamp is in the future")
	camera.movement_active = false
	camera._process(0.12)
	expect(goals.size() == 1 and headings.size() == 1,
		"losing movement while held does not generate a point or a direct refresh")
	Input.parse_input_event(released.duplicate())
	Input.flush_buffered_events()
	goals.clear()
	camera.set_input_clock(20.0)
	Input.parse_input_event(press.duplicate())
	Input.flush_buffered_events()
	camera.world_input_blocked = func() -> bool: return true
	camera._process(0.6)
	camera.world_input_blocked = Callable()
	Input.parse_input_event(released.duplicate())
	Input.flush_buffered_events()
	expect(goals.size() == 1, "elapsed time behind a modal counts toward the held-button release")
	goals.clear()
	headings.clear()
	camera._clock_injected = false
	var scene_stamp := [40.0]
	camera.frame_input_clock = func() -> float: return scene_stamp[0]
	Input.parse_input_event(press.duplicate())
	Input.flush_buffered_events()
	var accepted_press := camera.input_clock_snapshot()
	scene_stamp[0] = 40.25
	var latest := released.duplicate() as InputEventMouseButton
	latest.position = Vector2(318, 312)
	Input.parse_input_event(latest)
	Input.flush_buffered_events()
	expect(accepted_press["press_clock"] == 40.0 and goals.size() == 2 and headings.is_empty(),
		"press and release classify against the same sampled scene clock")
	var release_cell := Movement.native_cell(Movement.cell_to_world(camera._viewport_cell_position(latest.position)))
	expect(goals.size() == 2 and goals[0] != release_cell and goals[1] == release_cell,
		"point reissue uses the release coordinates when no separate mouse move was delivered")
	camera.queue_free()
