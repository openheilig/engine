extends VBoxContainer
## Presentation only. The Android plugin owns the transfer and installer state.

var _bridge: Object
var _toggles: Dictionary[String, CheckButton] = {}
var _buttons: Dictionary[String, Button] = {}
var _status := Label.new()
var _offer := Label.new()
var _progress := ProgressBar.new()
var _last := ""


func _init(bridge: Object) -> void:
	_bridge = bridge
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 10)
	for choice: Array in [["enabled", "Enable app updates"], ["automaticChecks", "Check automatically"],
			["notifications", "Update notifications"]]:
		var key: String = choice[0]
		var toggle := CheckButton.new()
		toggle.text = choice[1]
		toggle.custom_minimum_size.y = 48
		toggle.toggled.connect(func(on: bool) -> void: _bridge.call("setPreference", "updates." + key, on))
		_toggles[key] = toggle
		add_child(toggle)
	for label in [_status, _offer]:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		add_child(label)
	_status.accessibility_live = AccessibilityServer.LIVE_POLITE
	add_child(_progress)
	for action: Array in [["check", "Check for updates"], ["download", "Download"], ["later", "Later"],
			["install", "Install"], ["cancel", "Cancel"], ["openInstallSettings", "Allow app installs"],
			["openNotificationSettings", "Android notification settings"]]:
		var button := Button.new()
		button.text = action[1]
		button.custom_minimum_size.y = 48
		button.pressed.connect(func() -> void: _bridge.call(action[0]))
		_buttons[action[0]] = button
		add_child(button)
	visibility_changed.connect(_visibility_changed)
	var timer := Timer.new()
	timer.wait_time = 0.25
	timer.timeout.connect(_refresh)
	add_child(timer)
	visibility_changed.connect(func() -> void:
		if is_visible_in_tree() and timer.is_inside_tree(): timer.start()
		else: timer.stop())
	timer.ready.connect(func() -> void:
		if is_visible_in_tree(): timer.start())
	_refresh()


func _visibility_changed() -> void:
	if is_visible_in_tree():
		_refresh()


func _refresh() -> void:
	var raw: String = _bridge.call("snapshot")
	if raw == _last:
		return
	_last = raw
	var state: Variant = JSON.parse_string(raw)
	var data: Dictionary = state if state is Dictionary else {}
	var enabled := bool(data.get("enabled", false))
	var phase := str(data.get("phase", "error"))
	for key: String in _toggles:
		_toggles[key].set_pressed_no_signal(bool(data.get(key, false)))
		_toggles[key].disabled = key != "enabled" and not enabled
	_status.text = str(data.get("message", "App update status is unavailable."))
	var size := int(data.get("sizeBytes", 0))
	_offer.visible = enabled and phase in ["available", "downloading", "ready"]
	_offer.text = "%s · %s\n%s" % [str(data.get("versionName", "")), String.humanize_size(size), str(data.get("notes", ""))]
	_progress.visible = enabled and phase == "downloading"
	_progress.max_value = maxi(1, size)
	_progress.value = int(data.get("downloadedBytes", 0))
	_buttons["check"].disabled = not enabled or phase in ["checking", "downloading", "installing"]
	_buttons["download"].visible = enabled and phase == "available"
	_buttons["later"].visible = _buttons["download"].visible
	_buttons["install"].visible = enabled and phase == "ready"
	_buttons["cancel"].visible = enabled and phase in ["checking", "downloading", "ready"]
	_buttons["openInstallSettings"].disabled = not enabled
	_buttons["openNotificationSettings"].disabled = not enabled
