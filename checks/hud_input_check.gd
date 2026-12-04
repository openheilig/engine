extends "res://checks/check.gd"
## H help and TAB release must work even while a focused inventory owns the
## unhandled-key stage; the middle mouse button holds the overview map like
## TAB (80C76E8). Exercise real Input dispatch, not direct callbacks.
class Host extends "res://main.gd":
	func _ready() -> void: set_process(false)

func _init() -> void:
	super()
	allow_frames(30000)
	call_deferred("exercise")

func exercise() -> void:
	var install := Sacred.find_install()
	var pak := Sacred.Pak.new(install.path_join("pak/texture.pak"))
	var host := Host.new()
	root.add_child(host)
	host._startup_ready = true
	host._hud = Hud.new(pak)
	host.add_child(host._hud)
	host._hud.mount_text(install)
	host._inventory_panel = Sacred.InventoryPanel.new()
	host.add_child(host._inventory_panel)
	host._inventory_panel.configure(install,pak)
	host._inventory_panel.visible = true
	host._inventory_panel._backpack.grab_focus()
	host._area_map = preload("res://view/exploration_map.gd").new()
	host._area_map.visible = true
	host.add_child(host._area_map)
	# Content admission can hash a cold install before this input-only exercise.
	allow_frames(2000)
	await process_frame
	var h := InputEventKey.new()
	h.keycode = KEY_H
	h.pressed = true
	Input.parse_input_event(h)
	await process_frame
	expect(host._hud._help_screen.visible,"H opens original help while inventory consumes unhandled keys")
	h.pressed = false
	Input.parse_input_event(h)
	await process_frame
	h.pressed = true
	Input.parse_input_event(h)
	await process_frame
	expect(not host._hud._help_screen.visible,"second H closes help from the focused inventory")
	var tab := InputEventKey.new()
	tab.keycode = KEY_TAB
	tab.pressed = false
	Input.parse_input_event(tab)
	await process_frame
	expect(not host._area_map.visible,"TAB release hides overview even after a modal takes input")
	var middle := InputEventMouseButton.new()
	middle.button_index = MOUSE_BUTTON_MIDDLE
	middle.pressed = true
	Input.parse_input_event(middle)
	await process_frame
	expect(not host._area_map.visible,"middle press does not open the overview over the inventory")
	host._inventory_panel.visible = false
	host._ui_paused = false
	Input.parse_input_event(middle)
	await process_frame
	expect(host._area_map.visible,"middle press shows the overview while held")
	var tab_hold := InputEventKey.new()
	tab_hold.keycode = KEY_TAB
	tab_hold.pressed = true
	root.push_input(tab_hold)
	tab_hold.pressed = false
	root.push_input(tab_hold)
	expect(host._area_map.visible, "releasing TAB preserves the held middle-button overview")
	middle.pressed = false
	Input.parse_input_event(middle)
	await process_frame
	expect(not host._area_map.visible,"middle release hides the overview")
	host.queue_free()
	finish()
