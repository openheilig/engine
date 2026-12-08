extends RefCounted
## Port preferences never write the owned retail configuration.
const PATH := "user://player-settings.cfg"
const SIZES := [Vector2i(1024, 768), Vector2i(1280, 720), Vector2i(1600, 900), Vector2i(1920, 1080)]
const GAME_SCALES := [1.0, 1.5, 2.0]
const SFX_BUS := "OpenHeilig effects"
const VOICE_BUS := "OpenHeilig speech"
const MUSIC_BUS := "OpenHeilig music"
const DEFAULTS := {"effects": 1.0, "voice": 1.0, "music": 1.0,
	"detail": 2, "quality": 2, "pickup": 0, "pickup_animation": true,
	"blood": true, "track_enemy": true, "antialiasing": false,
	"autosave": false, "autosave_interval": 180, "explore": true, "map_opacity": 1.0,
	"game_scale": 0, "taskbar_icons": true, "compact_hud": false, "menu_art": 1, "diagnostics": false}
const RETAIL := {"detail": "DETAILLEVEL", "quality": "SOUNDQUALITY",
	"pickup": "PICKUPAUTO", "pickup_animation": "PICKUPANIM", "blood": "VIOLENCE",
	"track_enemy": "AUTOTRACKENEMY", "antialiasing": "FSAA_FILTER",
	"autosave": "AUTOSAVE", "autosave_interval": "AUTOSAVEDELAY", "explore": "EXPLOREMAP",
	"taskbar_icons": "TASKBAR_ICONS"}
static var active: Dictionary = {}

static func defaults() -> Dictionary:
	return DEFAULTS.merged({"fullscreen": true, "size": Vector2i(1280, 720), "vsync": true, "muted": false, "volume": 1.0}, true)

static func current() -> Dictionary:
	var values := DEFAULTS.merged(active, true)
	var fullscreen := DisplayServer.window_get_mode() in [DisplayServer.WINDOW_MODE_FULLSCREEN, DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN]
	values.merge({"fullscreen": fullscreen,
		"size": active.get("size", DisplayServer.window_get_size()) if fullscreen else DisplayServer.window_get_size(),
		"vsync": DisplayServer.window_get_vsync_mode() != DisplayServer.VSYNC_DISABLED,
		"volume": AudioServer.get_bus_volume_linear(0), "muted": AudioServer.is_bus_mute(0)}, true)
	return values

static func read_saved() -> Dictionary:
	var config := ConfigFile.new()
	if config.load(PATH) != OK:
		return {}
	var values: Dictionary = {}
	for key: String in ["fullscreen", "vsync", "muted", "size", "volume"]:
		if not config.has_section_key("settings", key):
			return {}
	for key in ["fullscreen", "vsync", "muted"]:
		var value: Variant = config.get_value("settings", key)
		if not value is bool:
			return {}
		values[key] = value
	var size: Variant = config.get_value("settings", "size")
	var volume: Variant = config.get_value("settings", "volume")
	if not size is Vector2i or size.x < 640 or size.y < 480 or size.x > 16384 or size.y > 16384:
		return {}
	if not (volume is float or volume is int) or not is_finite(float(volume)) or volume < 0.0 or volume > 1.0:
		return {}
	values["size"] = size
	values["volume"] = float(volume)
	for key: String in DEFAULTS:
		if not config.has_section_key("settings", key):
			continue # Earlier port preferences contain only display/master-audio keys.
		var value: Variant = config.get_value("settings", key)
		if not valid_option(key, value):
			return {}
		values[key] = value
	return values

static func valid_option(key: String, value: Variant) -> bool:
	if DEFAULTS[key] is bool:
		return value is bool
	if DEFAULTS[key] is float:
		return (value is float or value is int) and is_finite(float(value)) and value >= 0.0 and value <= 1.0
	if not value is int:
		return false
	if key == "menu_art":
		return value in [0, 1]
	return value >= 30 and value <= 3600 if key == "autosave_interval" else value >= 0 and value <= 2

static func initialize(settings: SettingsCfg, argv := PackedStringArray()) -> void:
	active = current()
	# A fresh port profile starts fullscreen; saved windowed mode and launch overrides still win.
	active["fullscreen"] = true
	if settings.found and not settings.wants_sound(): active["muted"] = true
	for key: String in RETAIL:
		var value := settings.int_value(RETAIL[key], int(DEFAULTS[key]))
		var typed: Variant = value != 0 if DEFAULTS[key] is bool else value
		if valid_option(key, typed):
			active[key] = typed
	for key: String in {"effects": "SFXVOLUME", "voice": "VOICEVOLUME", "music": "MUSICVOLUME", "map_opacity": "MINIMAP_ALPHA"}:
		var source: String = {"effects": "SFXVOLUME", "voice": "VOICEVOLUME", "music": "MUSICVOLUME", "map_opacity": "MINIMAP_ALPHA"}[key]
		active[key] = clampf(settings.int_value(source, 128) / 128.0, 0.0, 1.0)
	active.merge(read_saved(), true)
	if "WINDOWED" in argv or "--windowed" in argv: active["fullscreen"] = false
	elif "FULLSCREEN" in argv or "--fullscreen" in argv: active["fullscreen"] = true
	if "--nosound" in argv: active["muted"] = true
	apply(active)

static func apply_retail(settings: SettingsCfg) -> void:
	for key: String in RETAIL:
		settings.values[RETAIL[key]] = str(int(active[key]))
	settings.values["SOUND"] = "0" if active["muted"] else "1"
	settings.values["SFXVOLUME"] = str(roundi(float(active["effects"]) * 128))
	settings.values["VOICEVOLUME"] = str(roundi(float(active["voice"]) * 128))
	settings.values["MUSICVOLUME"] = str(roundi(float(active["music"]) * 128))
	settings.values["MINIMAP_ALPHA"] = str(roundi(float(active["map_opacity"]) * 128))

static func _bus(bus_name: String, volume: float) -> void:
	var index := AudioServer.get_bus_index(bus_name)
	if index < 0:
		AudioServer.add_bus()
		index = AudioServer.bus_count - 1
		AudioServer.set_bus_name(index, bus_name)
		AudioServer.set_bus_send(index, "Master")
	AudioServer.set_bus_volume_linear(index, volume)

static func toggle_fullscreen() -> Error:
	var values := current()
	values["fullscreen"] = not values["fullscreen"]
	var saved := read_saved()
	if saved.is_empty(): saved = values
	saved["fullscreen"] = values["fullscreen"]
	saved["size"] = values["size"]
	var status := save(saved)
	if status == OK:
		active["fullscreen"] = values["fullscreen"]
		active["size"] = values["size"]
		_apply_window(active)
	return status

static func _apply_window(values: Dictionary) -> void:
	if OS.get_name() == "Android":
		return
	var window := (Engine.get_main_loop() as SceneTree).root
	window.mode = Window.MODE_EXCLUSIVE_FULLSCREEN if values["fullscreen"] else Window.MODE_WINDOWED
	if not values["fullscreen"]: window.size = values["size"]

static func apply(values: Dictionary) -> void:
	active = DEFAULTS.merged(values, true)
	RenderingServer.global_shader_parameter_set(&"native_liquid_detail", active["detail"])
	# Black, not the engine grey, so a sub-pixel edge at the screen border never shows a colour stripe.
	RenderingServer.set_default_clear_color(Color.BLACK)
	var window := (Engine.get_main_loop() as SceneTree).root
	var android := OS.get_name() == "Android"
	if not android:
		_apply_window(active)
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if values["vsync"] else DisplayServer.VSYNC_DISABLED)
	AudioServer.set_bus_volume_linear(0, values["volume"])
	AudioServer.set_bus_mute(0, values["muted"])
	_bus(SFX_BUS, active["effects"])
	_bus(VOICE_BUS, active["voice"])
	_bus(MUSIC_BUS, active["music"])
	if android:
		window.content_scale_factor = 1.0
		window.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
		window.content_scale_size = Vector2i(1024, 768)
		window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
		return
	window.content_scale_factor = GAME_SCALES[int(active["game_scale"])]
	window.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED if active["game_scale"] == 0 else Window.CONTENT_SCALE_MODE_VIEWPORT
	# Follow physical resizing; a fixed base would lock the internal resolution.
	window.content_scale_size = Vector2i.ZERO

static func save(values: Dictionary) -> Error:
	var dimensions: Variant = values.get("size")
	var volume: Variant = values.get("volume")
	if not dimensions is Vector2i or dimensions.x < 640 or dimensions.y < 480 \
			or dimensions.x > 16384 or dimensions.y > 16384:
		return ERR_INVALID_DATA
	if not (volume is float or volume is int) or not is_finite(float(volume)) or volume < 0.0 or volume > 1.0:
		return ERR_INVALID_DATA
	for key: String in ["fullscreen", "vsync", "muted"]:
		if not values.get(key) is bool:
			return ERR_INVALID_DATA
	for key: String in DEFAULTS:
		if values.has(key) and not valid_option(key, values[key]):
			return ERR_INVALID_DATA
	var config := ConfigFile.new()
	for key: String in values:
		config.set_value("settings", key, values[key])
	var error := config.save(PATH + ".tmp")
	if error != OK:
		return error
	return DirAccess.rename_absolute(PATH + ".tmp", PATH)
