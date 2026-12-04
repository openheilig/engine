extends "res://checks/check.gd"

const Strip := preload("res://view/android_action_strip.gd")
const ACTIONS := {"Pause": &"pause", "Map": &"map", "Inventory": &"inventory",
	"Collect": &"collect", "Heal": &"heal", "Cast art": &"art"}


class WorldInput extends Node:
	var presses := 0

	func _unhandled_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed:
			presses += 1


func _init() -> void:
	super()
	allow_frames(2000)
	_run.call_deferred()


func _run() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1600, 900)
	viewport.disable_3d = true
	root.add_child(viewport)
	var world := WorldInput.new()
	viewport.add_child(world)
	var strip := Strip.new()
	strip.configure(null)
	viewport.add_child(strip)
	var selected: Array[StringName] = []
	strip.action_requested.connect(func(action: StringName) -> void: selected.append(action))
	await process_frame

	# Exercise a nonzero screen origin, stretch, a left cutout, and bottom inset.
	var screen := Transform2D(Vector2(1.2, 0), Vector2(0, 1.25), Vector2(50, 20))
	var safe := Rect2i(146, 45, 1764, 1062)
	strip._layout(viewport.get_visible_rect(), safe, screen, 320, 1.0)
	var buttons := _check_bounds(strip, screen, safe, Rect2(200, 760, 1200, 140))
	for button: Button in buttons:
		var at := button.get_global_rect().get_center()
		var before := selected.size()
		_push_click(viewport, at, true)
		expect(selected.size() == before, "actions wait for release")
		_push_click(viewport, at, false)
		expect(selected.size() == before + 1 and selected.back() == ACTIONS.get(button.text),
			"tapping %s selects its action exactly once" % button.text)
	expect(world.presses == 0, "a Button press does not reach world input")
	if expect(buttons.size() == ACTIONS.size(), "all six actions have real Buttons"):
		expect(buttons.any(func(button: Button) -> bool: return button.get_global_rect().end.y > 800),
			"wide landscape keeps the lower side buttons in thumb reach")
		strip.hide()
		_tap(viewport, buttons[0].get_global_rect().get_center())
		expect(selected.size() == ACTIONS.size() and world.presses == 1,
			"a hidden action strip does not consume input or invoke actions")
		strip.show()
	_tap(viewport, Vector2(800, 400))
	expect(world.presses == 2, "the action strip leaves open ground tappable")

	viewport.size = Vector2i(1024, 768)
	await process_frame
	safe = Rect2i(98, 45, 1144, 920)
	strip._layout(viewport.get_visible_rect(), safe, screen, 320, 1.0)
	_check_bounds(strip, screen, safe, Rect2(0, 649, 1024, 119))
	var map := Rect2(840, 30, 120, 120)
	var bank := Rect2(50, 550, 920, 190)
	strip.set_compact_geometry(Rect2(60, 35, 120, 120), map, bank)
	strip.set_compact_status(false, 0, false)
	strip._layout(viewport.get_visible_rect(), safe, screen, 320, 1.0)
	expect(not strip.get_node("collect").visible, "no eligible loot leaves no Collect button")
	_tap(viewport, map.get_center())
	expect(selected.back() == &"map" and world.presses == 2, "round map opens without moving the hero")
	strip.set_compact_status(true, 2, true)
	strip._layout(viewport.get_visible_rect(), safe, screen, 320, 1.0)
	for name in ["inventory", "collect", "heal", "art"]:
		var button := strip.get_node(name) as Button
		expect(button.visible and not button.get_global_rect().intersects(bank),
			"%s clears the actual Compact bank on narrow layouts" % name)
	_tap(viewport, (strip.get_node("art") as Button).get_global_rect().get_center())
	expect(selected.back() == &"art" and world.presses == 2, "ready art fires without a world press")
	var columns: Array[Rect2] = [Rect2(55, 550, 32, 180), Rect2(939, 550, 32, 180)]
	strip.set_compact_geometry(Rect2(60, 35, 120, 120), map, Rect2(400, 640, 210, 96), columns)
	strip.set_compact_status(true, 2, true)
	strip._layout(viewport.get_visible_rect(), safe, screen, 320, 1.0)
	for name in ["inventory", "collect", "heal", "art"]:
		var button := strip.get_node(name) as Button
		var rect := button.get_global_rect()
		expect(button.visible and rect.position.x > columns[0].end.x and rect.end.x < columns[1].position.x
			and rect.end.y > columns[0].position.y, "%s stays next to, not on top of, the edge HUD" % name)
		expect((screen * rect).size.x >= 95.9 and (screen * rect).size.y >= 95.9,
			"%s keeps a 48dp touch target in Compact" % name)
	_tap(viewport, (strip.get_node("inventory") as Button).get_global_rect().get_center())
	expect(selected.back() == &"inventory" and world.presses == 2, "relocated button owns its touch input")
	viewport.free()
	print("android_action_strip_check\tOK")
	finish()


func _check_bounds(strip: Strip, screen: Transform2D, safe: Rect2i,
		taskbar: Rect2) -> Array[Button]:
	var buttons: Array[Button] = []
	var labels: Dictionary = {}
	for child: Node in strip.get_children():
		var button := child as Button
		if not expect(button != null and button.is_visible_in_tree(), "each action is a visible Button"):
			continue
		var rect := button.get_global_rect()
		var pixels := screen * rect
		expect(Rect2(safe).encloses(pixels), "%s stays inside the display safe area" % button.text)
		expect(pixels.size.x >= 95.9 and pixels.size.y >= 95.9,
			"%s is at least 48dp at 320dpi in both axes" % button.text)
		expect(not rect.grow(1.0).intersects(taskbar), "%s clears the retail taskbar" % button.text)
		for prior: Button in buttons:
			expect(not rect.grow(1.0).intersects(prior.get_global_rect()), "buttons have a positive gap")
		buttons.append(button)
		labels[button.text] = true
	expect(labels.size() == ACTIONS.size() and buttons.size() == ACTIONS.size(), "all action labels are distinct")
	return buttons


func _tap(viewport: Viewport, at: Vector2) -> void:
	_push_click(viewport, at, true)
	_push_click(viewport, at, false)


func _push_click(viewport: Viewport, at: Vector2, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.device = InputEvent.DEVICE_ID_EMULATION
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = at
	event.global_position = at
	event.pressed = pressed
	viewport.push_input(event, true)
