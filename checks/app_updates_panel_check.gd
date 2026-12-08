extends SceneTree

const UpdatesPanel := preload("res://view/app_updates_panel.gd")

class Bridge extends RefCounted:
	var state := {"enabled": true, "automaticChecks": false, "notifications": false, "phase": "idle"}
	var actions: Array[String] = []
	func snapshot() -> String: return JSON.stringify(state)
	func check() -> void: actions.append("check")
	func download() -> void: actions.append("download")
	func install() -> void: actions.append("install")
	func setPreference(key: String, enabled: bool) -> void:
		state[key.trim_prefix("updates.")] = enabled


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var bridge := Bridge.new()
	var panel := UpdatesPanel.new(bridge)
	root.add_child(panel)
	assert(panel._buttons["check"].is_visible_in_tree())
	assert(not panel._buttons["download"].is_visible_in_tree())
	panel._buttons["check"].pressed.emit()
	bridge.state.merge({"phase": "available", "versionName": "0.2", "notes": "Fixes", "sizeBytes": 4000}, true)
	panel._refresh()
	assert(panel._buttons["download"].is_visible_in_tree() and panel._offer.text.contains("Fixes"))
	assert(bridge.actions == ["check"], "showing an offer cannot start a download")
	panel._buttons["download"].pressed.emit()
	bridge.state.merge({"phase": "downloading", "downloadedBytes": 1000}, true)
	panel._refresh()
	assert(panel._progress.is_visible_in_tree() and panel._progress.value == 1000)
	assert(not panel._buttons["install"].is_visible_in_tree())
	bridge.state["phase"] = "ready"
	panel._refresh()
	assert(panel._buttons["install"].is_visible_in_tree() and bridge.actions == ["check", "download"])
	panel._toggles["enabled"].button_pressed = false
	panel._refresh()
	assert(not panel._buttons["install"].is_visible_in_tree() and panel._buttons["check"].disabled)
	print("APKUpdate UI: offer, transfer progress, explicit consent and disable passed")
	quit()
