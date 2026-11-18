extends "res://checks/check.gd"
## Actual installed acknowledgement, Main pause owner and missed hardware release.
## Isolated composition-root consumer check, not ordinary boot/restart qualification.
const Dialogue := preload("res://world/dialogue.gd")
const View := preload("res://view/dialogue_view.gd")
const Elements := preload("res://formats/ui_elements.gd")
const Driver := preload("res://drive.gd")
var _main: Node
var _view: View
var _menu: PersistencePanel

func _init() -> void:
	super()
	allow_frames(60000)
	_exercise.call_deferred()

func _exercise() -> void:
	var install := Sacred.find_install()
	if not expect(not install.is_empty(), "requires owned retail install"):
		_complete(1)
		return
	# Source archives must have their real content identity before new_game.
	var profile := preload("res://formats/mod_manifest.gd").new(install)
	if not expect(Sacred.Pak.configure_profile(profile) == "", profile.error_text()):
		_complete(1)
		return
	var session := GameSession.new_game(install, Vector2(3236.5, 2511.5))
	if not expect(session.error.is_empty(), session.error):
		_complete(1)
		return
	session.quest_log.bind_runtime(session)
	var dir := install.path_join("bin/type_npc_seraphim")
	var runtime := Dialogue.new(dir, session.quest_log,
		Sacred.Resources.new(install.path_join("scripts/us/global.res")))
	session.dialogue_runtime = runtime
	if not expect(runtime.bootstrap(Sacred.Startcode.new(dir)) and runtime.start_quest(1),
			"installed Seraphim bootstrap/quest1: %s" % runtime.last_error):
		_complete(1)
		return
	var pak := Sacred.Pak.new(install.path_join("pak/texture.pak"))
	_view = View.new()
	root.add_child(_view)
	_view.bind_runtime(runtime)
	var configured: Dictionary = _view.configure_retail(install, pak, Elements.new(install, pak))
	if not expect(configured.get("ok", false), "installed view/font admission: %s" % configured.get("error", "")):
		_complete(1)
		return
	var opened: Dictionary = _view.show_definition("Hilfetext", session.player_id)
	if not expect(opened.get("ok", false) and opened.get("choices", []).size() == 2,
			"actual Help has its installed resume choice"):
		_complete(1)
		return
	if not expect(opened["choices"][1]["procedure"] == "TT_KEINEMEHR"
			and opened["owner_id"] == session.player_id and not session.game_active,
			"Help retains the active hero's installed resume callback and native pause"):
		_complete(1)
		return
	var pending := session.snapshot()
	if not expect(not pending.is_empty() and not pending["dialogue"]["source_state"].is_empty()
			and not pending["dialogue"]["presentation"].is_empty()
			and not pending["script_lifetime"]["requests"].is_empty(),
			"source snapshot and bootstrap FIFO are populated, not empty equality witnesses"):
		_complete(1)
		return
	await process_frame
	# Main remains off-tree: no _ready world renderer or ordinary boot is replaced.
	# Its actual pause/menu/input owners consume the real in-tree presentation.
	_main = load("res://main.gd").new()
	_main._session = session
	_main._registry = session.registry
	_main._player_id = session.player_id
	_main._dialogue_view = _view
	_main._startup_ready = true
	_menu = PersistencePanel.new()
	root.add_child(_menu)
	_menu.continue_requested.connect(_main._on_continue_requested)
	_main._persistence_panel = _menu
	_main._ui_paused = false
	_main._sync_ui_input_gate()
	var caption: Rect2 = _view.native_layout["choices"][1]["rect"]
	var point: Vector2 = _view.global_position + caption.get_center()
	_mouse(point, true)
	await process_frame
	if not expect(not _view.visible and session.game_active
			and runtime.revision == int(opened["revision"]) + 1,
			"mouse-down executes TT_KEINEMEHR once without waiting for release"):
		_complete(1)
		return
	_main._sync_ui_input_gate()
	expect(Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
		and _view.blocks_world_input() and _main._world_input_blocked(),
		"reconciliation must retain ownership while acknowledgement hardware is still held")
	var committed := session.snapshot()
	if not expect(not committed.is_empty(), "acknowledged source snapshot remains authoritative"):
		_complete(1)
		return
	expect(committed["script_lifetime"]["requests"] == pending["script_lifetime"]["requests"],
		"acknowledgement does not drain the unrelated bootstrap FIFO")
	_main._open_persistence("pause")
	expect(not _view.is_processing_input(), "Main suspends the actual dialogue input consumer")
	_mouse(point, false)
	await process_frame
	expect(not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and _view.blocks_world_input(),
		"release while suspended leaves transient ownership for Main to reconcile")
	await _continue()
	expect(not _menu.visible and not _main._ui_paused and _view.is_processing_input(),
		"keyboard activates the real Continue control and reenables dialogue input")
	expect(not _view.blocks_world_input() and not _main._world_input_blocked(),
		"released acknowledged dialogue cannot block world controls after Continue")
	_view._choose(1, int(opened["revision"]))
	expect(session.snapshot() == committed and runtime.revision == int(opened["revision"]) + 1,
		"pause/Continue and stale callback cannot mutate or replay native acknowledgement")
	await _restored_presentation(session, runtime, int(opened["revision"]))
	_complete()

func _restored_presentation(session: GameSession, runtime: Dialogue, old_revision: int) -> void:
	var opened: Dictionary = _view.show_definition("Hilfetext", session.player_id)
	if not expect(opened.get("ok", false) and opened.get("choices", []).size() == 2
			and opened["choices"][1]["procedure"] == "TT_KEINEMEHR" and not session.game_active,
			"active source Help can be presented for load-like rebinding"):
		return
	await process_frame
	# A real panel-border press owns hardware but invokes no installed caption.
	var point: Vector2 = _view.global_position + Vector2(1, 1)
	var before_press := session.snapshot()
	if not expect(not before_press.is_empty(), "active Help snapshot is authoritative before hardware ownership"):
		return
	_mouse(point, true)
	await process_frame
	if not expect(Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
			and _view.visible and session.snapshot() == before_press,
			"non-caption panel press acquires hardware without acknowledging source dialogue"):
		return
	_main._open_persistence("pause")
	_mouse(point, false)
	await process_frame
	var saved := session.snapshot()
	if not expect(not saved.is_empty() and not saved["dialogue"]["presentation"].is_empty()
			and not saved["script_lifetime"]["requests"].is_empty(),
			"load guard retains active source presentation and a nonempty FIFO"):
		return
	var problem := session.restore(JSON.parse_string(JSON.stringify(saved)))
	if not expect(problem.is_empty(), "actual paused source restore: %s" % problem):
		return
	_main._registry = session.registry
	_main._player_id = session.player_id
	_view.bind_runtime(session.dialogue_runtime)
	var rebound: Dictionary = _view.restore_presentation()
	if not expect(rebound.get("ok", false) and rebound.get("definition") == "Hilfetext"
			and rebound.get("owner_id") == session.player_id and rebound.get("choices") == opened["choices"]
			and rebound.get("texts") == opened["texts"],
			"load-like rebinding retains installed owner, source text and callback identities"):
		return
	var retained := session.snapshot()
	if not expect(not retained.is_empty(), "restored source snapshot remains authoritative"):
		return
	var revision: int = runtime.revision
	expect(retained["dialogue"] == saved["dialogue"]
		and retained["script_lifetime"] == saved["script_lifetime"],
		"source restore/rebinding neither executes the opening nor drains the FIFO")
	await _continue()
	expect(not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and not _view._await_release,
		"Continue clears only released transient hardware ownership after rebinding")
	expect(_view.visible and _view.blocks_world_input() and _main._world_input_blocked()
		and not session.game_active,
		"active restored source dialogue still owns world input and native GameActive pause")
	_view._choose(1, old_revision)
	_view._choose(1, int(opened["revision"]))
	expect(runtime.revision == revision and session.snapshot() == retained,
		"Continue and both pre-restore callbacks cannot acknowledge restored source or consume FIFO")
	# Only the newly bound installed caption may acknowledge the restored source.
	var caption: Rect2 = _view.native_layout["choices"][1]["rect"]
	point = _view.global_position + caption.get_center()
	_mouse(point, true)
	await process_frame
	_mouse(point, false)
	await process_frame
	expect(session.game_active and not _view.visible and runtime.revision == revision + 1,
		"fresh actual caption executes the retained TT_KEINEMEHR callback exactly once")
	_main._sync_ui_input_gate()
	expect(not _main._world_input_blocked()
		and session.snapshot()["script_lifetime"]["requests"] == retained["script_lifetime"]["requests"],
		"restored acknowledgement releases world ownership without draining pending source requests")

func _mouse(point: Vector2, pressed: bool) -> void:
	Driver._mouse(point, MOUSE_BUTTON_LEFT, pressed, MOUSE_BUTTON_MASK_LEFT if pressed else 0)
	Input.flush_buffered_events()

func _continue() -> void:
	# Allow the menu's deferred default focus to settle before explicit selection.
	await process_frame
	_menu._continue_button.grab_focus()
	Driver._key("Enter", true)
	Input.flush_buffered_events()
	Driver._key("Enter", false)
	Input.flush_buffered_events()
	await process_frame

func _complete(exit_code: int = 0) -> void:
	# Deterministic cleanup on prerequisite failures as well as the normal path.
	Driver._mouse(Vector2.ZERO, MOUSE_BUTTON_LEFT, false, 0)
	Driver._key("Enter", false)
	Input.flush_buffered_events()
	if is_instance_valid(_main):
		_main.free()
	if is_instance_valid(_view):
		_view.free()
	if is_instance_valid(_menu):
		_menu.free()
	finish(exit_code)
