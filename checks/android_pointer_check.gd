extends "res://checks/check.gd"
## Delivery, not a direct handler call: one emulated touch has one world owner.

var _clicks: Array[Vector2i] = []
var _selects := 0
var _ui_presses := 0
var _steers := 0

func _init() -> void:
	super()
	allow_frames(2500)
	_run.call_deferred()

func _run() -> void:
	root.size = Vector2i(1024, 768)
	var camera := IsoCamera.new()
	root.add_child(camera)
	camera.current = true
	camera.look_at_cell(Vector2(3000, 2500))
	camera.set_input_clock(1.0)
	camera.set("tap_only_emulated", true)
	camera.move_click.connect(func(_cell: Vector2i, raw: Vector2i) -> void: _clicks.append(raw))
	camera.move_steer.connect(func(_heading: Vector2) -> void: _steers += 1)
	camera.primary_interaction = func(pointer: Vector2) -> bool:
		if pointer.x < 500.0: return false
		_selects += 1
		return true
	var button := Button.new()
	button.text = "Pause"
	button.position = Vector2(24, 32)
	button.size = Vector2(120, 56)
	button.pressed.connect(func() -> void: _ui_presses += 1)
	root.add_child(button)
	await process_frame
	_pair(Vector2(64, 55), Vector2(64, 55))
	expect(_ui_presses == 1 and _clicks.is_empty(), "touching a real UI button never clicks the world")
	_pair(Vector2(560, 420), Vector2(560, 420))
	expect(_selects == 1 and _clicks.is_empty(), "touching an actor selects it once without dispatching ground movement")
	_pair(Vector2(420, 350), Vector2(470, 380))
	expect(_clicks.size() == 1 and _steers == 0, "one world touch dispatches one destination, not a second command at release or held steering")
	print("Android touch delivery: UI, object and ground paths exercised")
	finish()

func _pair(down: Vector2, up: Vector2) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.device = InputEvent.DEVICE_ID_EMULATION
		event.position = down if pressed else up
		event.global_position = event.position
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		root.push_input(event, true)
