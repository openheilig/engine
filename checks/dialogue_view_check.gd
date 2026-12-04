extends "res://checks/check.gd"
## Real installed callback through the same input injector as the graphical drive.
const Dialogue := preload("res://world/dialogue.gd")
const View := preload("res://view/dialogue_view.gd")
const Session := preload("res://world/game_session.gd")
const Start := preload("res://formats/startcode.gd")
const Resources := preload("res://formats/resources.gd")
const Elements := preload("res://formats/ui_elements.gd")
const Driver := preload("res://drive.gd")
var deliveries := 0
var closures := 0

func _init() -> void:
	super()
	allow_frames(20000)
	call_deferred("_exercise")

func _exercise() -> void:
	var install := Sacred.find_install()
	if not expect(not install.is_empty(), "requires owned retail install"):
		finish(1)
		return
	var dir := install.path_join("bin/type_npc_zwerg")
	var profile := preload("res://formats/mod_manifest.gd").new(install)
	if not expect(Sacred.Pak.configure_profile(profile) == "", profile.error_text()):
		finish(1)
		return
	var template := ""
	var templates := install.path_join("templates")
	for file: String in DirAccess.get_files_at(templates):
		if file.get_extension().to_lower() == "ptx":
			var hero := Sacred.Hero.new(templates.path_join(file))
			if hero.found and hero.class_dir() == "type_npc_zwerg":
				template = file
				break
	if not expect(not template.is_empty(), "owned Dwarf template resolves"):
		finish(1)
		return
	var session := Session.new_game(install, Vector2(3349.5, 2534.5), "", template)
	if not expect(session.error.is_empty(), "owned Dwarf session: %s" % session.error):
		finish(1)
		return
	session.quest_log.bind_runtime(session)
	var runtime := Dialogue.new(dir, session.quest_log,
		Resources.new(install.path_join("scripts/us/global.res")))
	if not expect(runtime.bootstrap(Start.new(dir)) and runtime.start_quest(1),
			"installed Dwarf setup refused: %s" % runtime.last_error):
		finish(1)
		return
	var romata := session.quest_log.entry("res:17085")
	var actor_id := session.registry.spawn(297, Vector2(romata["cell"]), 100, 100)
	if not expect(session.quest_log.bind_actor("res:17085", actor_id), "live Romata owner binding"):
		finish(1)
		return
	var pak := Sacred.Pak.new(install.path_join("pak/texture.pak"))
	var view := View.new()
	root.add_child(view)
	view.bind_runtime(runtime)
	view.result_ready.connect(func(_result: Dictionary) -> void: deliveries += 1)
	view.closed.connect(func() -> void: closures += 1)
	var configured: Dictionary = view.configure_retail(install, pak, Elements.new(install, pak))
	if not expect(configured.get("ok", false), "owned font/art admission: %s" % configured.get("error", "")):
		finish(1)
		return
	var opened := view.show_dialogue("res:17085")
	if not expect(opened.get("ok", false) and opened.get("choices", []).size() == 1,
			"installed ordinary conversation opens"):
		finish(1)
		return
	await process_frame
	expect(view.source_owner_id == actor_id and view.native_layout["owner_id"] == actor_id,
		"presentation retains the actual bound actor owner")
	var caption: Rect2 = view.native_layout["choices"][0]["rect"]
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		expect(_caption_has_color(view, caption, Color.GREEN),
			"opening dialogue away from the pointer paints the installed choice green")
		var point := view.global_position + caption.get_center()
		Driver._motion(point, point, 0)
		Input.flush_buffered_events()
		await RenderingServer.frame_post_draw
		expect(_caption_has_color(view, caption, Color.YELLOW),
			"moving the pointer onto an installed choice paints it yellow")
		var outside := view.global_position + caption.position - Vector2(20, 0)
		Driver._motion(outside, point, 0)
		Input.flush_buffered_events()
		Driver._key("Tab", true)
		Input.flush_buffered_events()
		Driver._key("Tab", false)
		Input.flush_buffered_events()
		await RenderingServer.frame_post_draw
		expect(_caption_has_color(view, caption, Color.YELLOW),
			"keyboard navigation still visibly highlights the focused installed choice")
	var origin: Vector2 = view.global_position
	var retained: Dictionary = session.snapshot()
	# A one-pixel miss cannot activate a larger generic Button/theme rectangle.
	await _click(origin + caption.position + Vector2(-1, caption.size.y / 2))
	expect(session.snapshot() == retained and deliveries == 1 and view.visible,
		"caption negative edge cannot invoke callback")
	Driver._key("Escape", true)
	Input.flush_buffered_events()
	Driver._key("Escape", false)
	Input.flush_buffered_events()
	await process_frame
	expect(view.visible and session.snapshot() == retained and closures == 0,
		"unproved Escape mapping cannot skip or cancel installed callback")
	# Native comparisons include the right and bottom edges (Rect2.has_point does not).
	Driver._mouse(origin + caption.end, MOUSE_BUTTON_LEFT, true, MOUSE_BUTTON_MASK_LEFT)
	Input.flush_buffered_events()
	await process_frame
	expect(session.quest_log.is_done(1) and session.quest_log.is_running(3)
		and not view.visible and deliveries == 2 and closures == 1,
		"inclusive caption corner executes the installed quest transition once")
	var committed := session.snapshot()
	Driver._mouse(origin + caption.end, MOUSE_BUTTON_LEFT, true, MOUSE_BUTTON_MASK_LEFT)
	Driver._mouse(origin + caption.end, MOUSE_BUTTON_LEFT, false, 0)
	Input.flush_buffered_events()
	await process_frame
	view._choose(0, int(opened["revision"]))
	expect(session.snapshot() == committed and deliveries == 2 and closures == 1,
		"held acknowledgement, release and stale activation cannot duplicate callback")
	var again := view.show_dialogue("res:17085")
	await process_frame
	var keyboard_revision := int(again["revision"])
	Driver._key("Enter", true)
	Input.flush_buffered_events()
	Driver._key("Enter", false)
	Input.flush_buffered_events()
	await process_frame
	expect(again.get("ok", false) and deliveries == 4 and closures == 2 and not view.visible,
		"semantic keyboard activation executes the next installed callback")
	expect(runtime.revision == keyboard_revision + 1 and session.hero_gold == committed["hero_gold"]
		and session.quest_log.is_done(1) and session.quest_log.is_running(3),
		"keyboard executes the installed acknowledgement without replaying the reward")
	var cancelled := view.show_dialogue("res:17085")
	view.close_dialogue() # explicit parent teardown, not an invented Escape binding
	var cancelled_state := session.snapshot()
	var cancelled_revision := runtime.revision
	view._choose(0, int(cancelled["revision"]))
	Driver._key("Enter", true)
	Input.flush_buffered_events()
	Driver._key("Enter", false)
	Input.flush_buffered_events()
	await process_frame
	expect(not view.visible and runtime.revision == cancelled_revision
		and session.snapshot() == cancelled_state and deliveries == 5 and closures == 3,
		"owner teardown invalidates both stale caption and keyboard activation")
	var refusal := view.show_definition("__absent_installed_definition__", 1)
	expect(not refusal.get("ok", false) and not view.visible and closures == 4,
		"refused opening reports error and returns presentation ownership")
	view.queue_free()
	await _queued_and_restored_presentations(install, pak)
	finish()

func _caption_has_color(view: Control, local: Rect2, color: Color) -> bool:
	var rect := Rect2i(view.global_position + local.position, local.size)
	var pixels := root.get_texture().get_image()
	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			if pixels.get_pixel(x, y).is_equal_approx(color):
				return true
	return false

func _click(point: Vector2) -> void:
	Driver._mouse(point, MOUSE_BUTTON_LEFT, true, MOUSE_BUTTON_MASK_LEFT)
	Input.flush_buffered_events()
	Driver._mouse(point, MOUSE_BUTTON_LEFT, false, 0)
	Input.flush_buffered_events()
	await process_frame

func _queued_and_restored_presentations(install: String, pak: Sacred.Pak) -> void:
	var session := Session.new_game(install, Vector2(3236.5, 2511.5))
	var runtime := Dialogue.new(install.path_join("bin/type_npc_seraphim"), session.quest_log,
		Resources.new(install.path_join("scripts/us/global.res")))
	session.quest_log.bind_runtime(session)
	session.dialogue_runtime = runtime
	if not expect(runtime.bootstrap(Start.new(install.path_join("bin/type_npc_seraphim"))) \
			and runtime.start_quest(1), "queue regression initializes installed Seraphim requests"):
		return
	var novice := session.quest_log.entry("res:17095")
	var actor_id := session.registry.spawn(679, Movement.world_to_cell(novice["spawn_world"]), 20, 20)
	if not expect(session.bind_native_actor(session.registry.get_actor(actor_id), 679) == "" \
			and session.quest_log.bind_actor("res:17095", actor_id), "queue regression binds real novice"):
		return
	session.enqueue_dialogue("auftrag10", actor_id, "res:17095")
	var view := View.new()
	root.add_child(view)
	view.bind_runtime(runtime)
	if not expect(view.configure_retail(install, pak, Elements.new(install, pak))["ok"],
			"queue regression mounts owned presentation"):
		view.queue_free()
		return
	var main: Node = load("res://main.gd").new()
	main._session = session
	main._dialogue_view = view
	main._ui_paused = false
	main._drain_dialogue_requests()
	expect(view.visible and view.source_owner_id == session.player_id \
		and view._result["definition"] == "Pre_Tutorial",
		"first queued presentation cannot be overwritten by a different owner's request")
	view.close_dialogue()
	main._drain_dialogue_requests()
	expect(view.visible and view.source_owner_id == actor_id and view._result["definition"] == "auftrag10",
		"second queued owner remains available after first presentation retires")
	view.close_dialogue()
	var help := view.show_definition("Hilfetext", session.player_id)
	var paused := session.snapshot()
	view.close_dialogue()
	var why := session.restore(JSON.parse_string(JSON.stringify(paused)))
	var resumed := view.restore_presentation()
	expect(why == "" and resumed.get("ok", false) and view.visible and not session.game_active \
		and view.source_owner_id == session.player_id and resumed["choices"] == help["choices"],
		"actual restored paused tooltip exposes its existing resume choice without reopening code")
	if view.visible and resumed.get("choices", []).size() == 2:
		var caption: Rect2 = view.native_layout["choices"][1]["rect"]
		var point := view.global_position + caption.get_center()
		if OS.get_environment("C0_CHECK_HELP_HIT") == "1":
			point = Vector2(622, 487) # Delivered No more Tips click in the native route.
		await _click(point)
		expect(session.game_active and not view.visible, "restored caption resumes ordinary gameplay")
	main.free()
	view.queue_free()
