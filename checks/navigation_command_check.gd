extends "res://checks/check.gd"
## A real destination command must move through ticks, not a footprint shortcut.
const App := preload("res://main.gd")

func _init() -> void:
	super()
	var install := Sacred.find_install()
	var profile := preload("res://formats/mod_manifest.gd").new(install)
	if not expect(Sacred.Pak.configure_profile(profile) == "", profile.error_text()):
		finish()
		return
	var world := Sacred.World.new(install.path_join("world"))
	var statics := Sacred.Statics.new(Sacred.Pak.new(install.path_join("world/static.pak")))
	var interior := Interior.new(world, statics, Interior.Triggers.new(install.path_join("world/triggers.pak")))
	var app := App.new()
	app._world = world
	app._shadow_statics = statics
	var session := GameSession.new_game(install, Vector2(3236.5, 2511.5))
	app._session = session
	app._registry = session.registry
	app._sim = session.sim
	app._startup_ready = true
	app._ui_paused = false
	app._cam = IsoCamera.new()
	app._player_id = session.player_id
	var actor := app._registry.get_actor(app._player_id)
	var initial := actor.cell
	interior.place_focus(initial, 1, 1)
	actor.support_ref = interior.support_ref()
	actor.support_layer = interior.support_layer()
	app._sim.interior = interior
	app._sim.walk = Walkable.new(world)
	app._sim.path_window = PathWindow.new(app._sim.walk)
	app._sim.focus_actor_id = actor.id
	var goal := Vector2i(3238, 2520)
	app._on_move_click(goal)
	expect(actor.cell == initial, "ordinary distant door/stair destination cannot teleport before a simulation tick")
	var before := actor.cell
	app._sim.tick_once(app._registry, actor.cell)
	expect(actor.cell != before and actor.cell.distance_to(before) <= actor.native_movement.cell_budget(app._sim.last_elapsed) + Movement.WORLD_TO_CELL * 2.0,
		"first destination tick must move within the native elapsed budget plus integer coordinate quantization")
	app._cam.free()
	app.free()
	finish()
