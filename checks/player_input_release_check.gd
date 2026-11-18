extends "res://checks/check.gd"
## Real source movement and Main's hardware reconciliation across a released gesture.
const Driver := preload("res://drive.gd")
var owner: Node

func _init() -> void:
	super()
	_exercise.call_deferred()

func _exercise() -> void:
	var install := Sacred.find_install()
	var profile := preload("res://formats/mod_manifest.gd").new(install)
	if not expect(Sacred.Pak.configure_profile(profile) == "", profile.error_text()):
		finish(1)
		return
	var session := GameSession.new_game(install, Vector2(3236.5, 2511.5))
	if not expect(session.error.is_empty(), session.error):
		finish(1)
		return
	var world := Sacred.World.new(install.path_join("world"))
	var statics := Sacred.Statics.new(Sacred.Pak.new(install.path_join("world/static.pak")))
	var interior := Interior.new(world, statics, Interior.Triggers.new(install.path_join("world/triggers.pak")))
	var walk := Walkable.new(world)
	walk.interior = interior
	session.sim.interior = interior
	session.sim.walk = walk
	session.sim.path_window = PathWindow.new(walk)
	session.sim.focus_actor_id = session.player_id
	var hero := session.registry.get_actor(session.player_id)
	interior.place_focus(hero.cell, hero.native_type, 1)
	hero.support_ref = interior.support_ref()
	hero.support_layer = interior.support_layer()
	owner = load("res://main.gd").new()
	owner._session = session
	owner._registry = session.registry
	owner._sim = session.sim
	owner._player_id = session.player_id
	owner._startup_ready = true
	owner._ui_paused = false
	owner._cam = IsoCamera.new()
	owner.add_child(owner._cam)
	Driver._mouse(Vector2(512, 512), MOUSE_BUTTON_LEFT, true, MOUSE_BUTTON_MASK_LEFT)
	Input.flush_buffered_events()
	session.steer_command(Vector2.DOWN, hero.cell + Vector2.DOWN)
	owner._release_restored_hardware()
	expect(hero.heading == Vector2.DOWN, "actual held hardware retains its live direct command")
	var origin := hero.native_movement.world_position
	for tick in 10:
		session.sim.tick_once(session.registry, hero.cell, 1.0 / 60.0)
	expect(hero.native_movement.world_position != origin and hero.direct_movement,
		"owned support permits actual direct movement before releasing")
	Driver._mouse(Vector2(512, 512), MOUSE_BUTTON_LEFT, false, 0)
	Input.flush_buffered_events()
	owner._on_steer_released()
	var released := hero.native_movement.world_position
	for tick in 3:
		owner._release_restored_hardware()
		session.sim.tick_once(session.registry, hero.cell, 1.0 / 60.0)
	expect(hero.native_movement.world_position == released and hero.movement_phase == 0,
		"released steering stays physically idle after winddown")
	owner._on_move_click(Vector2i(3238, 2516))
	for tick in 360:
		owner._release_restored_hardware()
		session.sim.tick_once(session.registry, hero.cell, 1.0 / 60.0)
	expect(Movement.native_cell(hero.native_movement.world_position) == Vector2i(3238, 2516),
		"a new short-click destination survives release reconciliation and physically arrives")
	expect(session.error.is_empty(), session.error)
	owner.free()
	finish()
