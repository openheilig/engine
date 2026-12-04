extends Node
## Mounted, ephemeral positional one-shot owner for fountain, Meteor and gunfire FX. No save state,
## ambient RNG, settings writes, external sounds, or actor-reference substitution.
## Linux84E6A42 (00036:17433..17716), updater24415..24468, guard84E69CC.
## Loader follows Main._play_script_sound: Sacred.Pak.blob + WAV/Ogg buffers.
## Godot handles device mixing; source gain/position are transcribed, not its
## default attenuation curve. This does NOT claim OpenAL/Godot audible parity.
const Spatial := preload("res://world/native_sfx_position.gd")
const SOUND_IDS := [710, 711]
const METEOR_SOUND_IDS := [2024, 2025]
const HELLGATE_SOUND := 2123 # Linux Gold 84AABCA; Win228 slot 75 is empty in this archive.
const GUNFIRE_SOUND := 2127 # 00035.c:1775: weapon1856 only; record+188 stores 1084227584=5.0.
const SoundStream := preload("res://formats/sound_stream.gd")
var _pak: Sacred.Pak
var _preferences: Dictionary = {}
var _listener: Callable
var _emitter: Callable
var _streams: Dictionary = {}
var _active: Dictionary = {}
var _configured := false
var _fountain := true
var _time := 0.0
var _accumulator := 0.0
var _hellgate_reference := 0

## listener()->{ok:true,camera_raw:Vector2i,source_zoom:float,camera:Camera3D}
## must use Main's CURRENT source-camera center and zoom80DE4E2, not actor XY.
## emitter(reference)->{ok:true,present:bool,reference:int,raw_position:Vector2i}
## resolves the actual registered FX object; present:false is a REAL native
## sound-position-table miss, never inferred from an unloaded view/sector.
## Add this owner under Main BEFORE enabled preflight/play. source_time is Main's
## actual source clock (also on cold restore); configure/dispose never replay.
func configure(pak: Sacred.Pak, settings: SettingsCfg, listener: Callable,
		emitter: Callable, source_time: float = 0.0, fountain: bool = true) -> Dictionary:
	if settings == null or not settings.found or not listener.is_valid() or not emitter.is_valid() \
			or not is_finite(source_time) or source_time < 0.0:
		return _fail("native corpse sound requires actual loaded preferences/listener/FX registry/source clock")
	dispose()
	_pak = pak
	_preferences = settings.native_sfx_preferences()
	_listener = listener
	_emitter = emitter
	_time = source_time
	_fountain = fountain
	_configured = true
	return preflight()

func update_preferences(settings: SettingsCfg) -> Dictionary:
	var previous := _preferences
	_preferences = settings.native_sfx_preferences()
	if not _configured:
		return {"ok": true}
	var ready := preflight()
	if ready.has("error"):
		_preferences = previous
		return ready
	if not _preferences["enabled"]:
		for entry: Dictionary in _active.values():
			var player: AudioStreamPlayer3D = entry["player"]
			if is_instance_valid(player):
				player.volume_linear = 0.0
	_accumulator = 1.0
	return {"ok": true}

## Mount/decode BOTH possible slots BEFORE the FX constructor's two RNG draws.
## SOUND=0 precedes archive loading in native startup/84E69CC, so a disabled
## guard does not fabricate a stream start or require a fake missing archive.
func preflight(effect: Dictionary = {}) -> Dictionary:
	if not _configured: return _fail("native corpse audio is not configured")
	if not _preferences["enabled"]: return _disabled()
	if _preferences["quality"] not in [0, 1, 2]:
		return _fail("native SOUNDQUALITY outside0..2 leaves backend ownership unresolved")
	if not is_inside_tree(): return _fail("native corpse sound owner is not in the live scene tree")
	if _pak == null or not _pak.is_open(): return _fail("native corpse sound requires mounted sound.pak")
	var snapshot := _snapshot()
	if snapshot.has("error"): return snapshot
	if not effect.is_empty() and effect.get("type") != 908:
		if effect.get("type") == 1172:
			#The original consumes its random volume and calls playSFX
			#regardless of this slot; mounting2127 before admission is this
			#port's own transaction policy, not a native ordering.
			var gunfire := _load_stream(GUNFIRE_SOUND)
			if gunfire.has("error"): return gunfire
		return {"ok": true}
	for sound_id: int in SOUND_IDS:
		var loaded := _load_stream(sound_id)
		if loaded.has("error"): return loaded
	return {"ok": true}

## Main's FXView callback can be Callable(audio,"play"). Success is returned
## only after an actual player starts, or the documented native SOUND=0 guard.
func play(effect: Dictionary, request: Dictionary) -> Dictionary:
	if not _configured: return _fail("native corpse audio is not configured")
	var kind: int = effect.get("type", 0)
	if kind not in [823, 854, 908, 1161, 1172] or not effect.get("effect_reference") is int \
			or effect["effect_reference"] <= 0 or effect["effect_reference"] == effect.get("source_reference") \
			or not effect.get("raw_position") is Vector2i:
		return _fail("native FX sound requires a registered effect reference and raw position")
	if kind == 1172 and (not effect.get("weapon") is int or effect["weapon"] != 1856):
		#00035.c:1767..1788: the Dwarf pistol1856 shot selects2127; 1855/1857
		#select2126 and the native default branch also falls back to2127, but
		#this consumer qualifies only actual1856 packets.
		return _fail("native gunfire1172 admits only the mounted Dwarf pistol1856 packet")
	var sound_id: int = request.get("sound", 0)
	var allowed := METEOR_SOUND_IDS if kind == 823 else ([2029] if kind == 854 else SOUND_IDS)
	if kind == 1161: allowed = [HELLGATE_SOUND]
	if kind == 1172: allowed = [GUNFIRE_SOUND]
	if sound_id not in allowed or not _number(request.get("volume")) \
			or request["volume"] < 0.4 or request["volume"] > 0.61 or request.get("parameter") != 0.5 \
			or (kind == 1172 and request["volume"] > Spatial._f32(0.6)) \
			or (kind in [854, 1161] and request["volume"] != 0.5):
		return _fail("native FX sound %d constructor parameters differ" % sound_id)
	if not _preferences["enabled"]: return _disabled()
	var ready := preflight(effect)
	if ready.has("error"): return ready
	var loaded := _load_stream(sound_id)
	if loaded.has("error"): return loaded
	var reference: int = effect["effect_reference"]
	if _active.has(reference): return _fail("native FX one-shot reference is already playing")
	var position := _position(reference)
	if position.has("error"): return position
	if position["present"] and position["raw_position"] != effect["raw_position"]:
		return _fail("native sound emitter position differs from its actual registered FX object")
	var snapshot := _snapshot()
	if snapshot.has("error"): return snapshot
	var lanes := _lanes(reference, position, snapshot)
	if lanes.has("error"): return lanes
	var player := AudioStreamPlayer3D.new()
	player.name = "NativeFountainSfx_%d" % reference if kind == 908 else "NativeFxSfx_%d" % reference
	player.process_mode = Node.PROCESS_MODE_ALWAYS
	player.stream = _streams[sound_id]
	player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
	player.attenuation_filter_db = 0.0
	player.max_distance = 0.0
	player.max_db = 0.0
	player.panning_strength = 1.0
	player.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
	player.pitch_scale = 1.0 # Native call/store188 is1.0, not request.parameter=.5.
	player.area_mask = 0
	add_child(player)
	player.top_level = true
	_apply(player, lanes, snapshot["camera"])
	player.finished.connect(Callable(self, "_finished").bind(reference))
	var playhead := fposmod(float(effect.get("age", 0.0)), player.stream.get_length()) if kind == 1161 else 0.0
	player.play(playhead)
	if not player.playing:
		player.queue_free()
		return _fail("native FX sound %d did not start in the real Godot audio player" % sound_id)
	#84E6A42 plays the fresh channel through spatial a3=1 (17587/17531) but
	#stores the request scale at record+188 for the periodic updater; only
	#gunfire1172 passes5.0, every other admitted kind is1.0.
	_active[reference] = {"player": player, "lanes": lanes, "sound": sound_id,
		"scale": 5.0 if kind == 1172 else 1.0}
	return {"ok": true, "guard": "started", "sound": sound_id, "reference": reference,
		"codec": player.stream.get_class(), "duration": player.stream.get_length(),
		"playing": player.playing, "parameters": lanes}

func sync_hellgate(gate: Dictionary) -> Dictionary:
	var reference: int = gate.get("ref", 0)
	if _hellgate_reference != reference:
		var prior: Dictionary = _active.get(_hellgate_reference, {})
		if not prior.is_empty():
			prior["player"].stop()
			_finished(_hellgate_reference)
		_hellgate_reference = reference
	if reference == 0 or _active.has(reference): return {"ok": true}
	return play({"type": 1161, "effect_reference": reference, "raw_position": gate["raw"], "age": gate["age"]},
		{"sound": HELLGATE_SOUND, "volume": 0.5, "parameter": 0.5})


## The native updater refreshes spatial lanes only when accumulated dt>.05.
## Follow camera transform every call so AL_SOURCE_RELATIVE directions stay
## relative to the CURRENT camera even between native gain/pan updates.
func update(source_time: float) -> Dictionary:
	if not _configured or not is_finite(source_time) or source_time < _time:
		return _fail("native corpse audio update lacks monotonic actual source time")
	_accumulator = Spatial._f32(_accumulator + source_time - _time)
	_time = source_time
	if not _preferences["enabled"]: return _disabled()
	var refresh := _accumulator > 0.05000000074505806
	if refresh: _accumulator = 0.0
	if _active.is_empty(): return {"ok": true}
	var snapshot := _snapshot()
	if snapshot.has("error"): return snapshot
	for reference: int in _active.keys():
		var entry: Dictionary = _active[reference]
		var player: AudioStreamPlayer3D = entry["player"]
		if not is_instance_valid(player):
			return _fail("native corpse one-shot player lost lifetime ownership")
		if refresh:
			var position := _position(reference)
			if position.has("error"): return position
			#24457..24465: a lookup miss leaves the playing channel's LAST
			#gain/pan untouched. FX retirement does not stop/restart one-shots.
			if position["present"]:
				#24445/24457 re-read the record's stored scale (188): gunfire1172
				#refreshes at5.0 while its fresh-play lanes stayed scale1.
				var lanes := _lanes(reference, position, snapshot, float(entry.get("scale", 1.0)))
				if lanes.has("error"): return lanes
				entry["lanes"] = lanes
		_apply(player, entry["lanes"], snapshot["camera"])
	return {"ok": true, "active": _active.size()}

## Call on session teardown/cold restore BEFORE re-admitting saved FX geometry.
func dispose() -> void:
	for entry: Dictionary in _active.values():
		var player: AudioStreamPlayer3D = entry["player"]
		if is_instance_valid(player):
			player.stop()
			player.queue_free()
	_active.clear()
	_hellgate_reference = 0
	_streams.clear()
	_preferences.clear()
	_pak = null
	_listener = Callable()
	_emitter = Callable()
	_configured = false
	_accumulator = 0.0

func _load_stream(sound_id: int) -> Dictionary:
	if _streams.has(sound_id): return {"ok": true}
	if sound_id >= _pak.count(): return _fail("native sound slot%d is outside mounted sound.pak" % sound_id)
	if _pak.sizes[sound_id] <= 0:
		return _fail("native playSFX soundchunk%d has no payload (native rejects invalid chunk, not success)" % sound_id)
	var bytes := _pak.blob(sound_id)
	var stream: AudioStream
	match int(_pak.kinds[sound_id]):
		0x20:
			var decoded := SoundStream.decode_wave(bytes)
			if decoded.has("error"): return _fail("native sound%d: %s" % [sound_id, decoded["error"]])
			stream = decoded["stream"]
		0x21:
			if bytes.size() < 4 or bytes.slice(0, 4).get_string_from_ascii() != "OggS":
				return _fail("native sound%d has no declared Ogg payload" % sound_id)
			var ogg := AudioStreamOggVorbis.load_from_buffer(bytes)
			if ogg != null: ogg.loop = false
			stream = ogg
		_:
			return _fail("native sound%d has unsupported source codec flag" % sound_id)
	if stream == null or stream.get_length() <= 0.0:
		return _fail("native sound%d cannot decode from mounted archive slot" % sound_id)
	if sound_id == HELLGATE_SOUND:
		if stream is AudioStreamWAV:
			stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
			stream.loop_begin = 0
			stream.loop_end = roundi(stream.get_length() * stream.mix_rate)
		elif stream is AudioStreamOggVorbis:
			stream.loop = true
	_streams[sound_id] = stream
	return {"ok": true}


func _snapshot() -> Dictionary:
	var value: Variant = _listener.call()
	if not value is Dictionary or value.get("ok") != true or not value.get("camera_raw") is Vector2i \
			or not _number(value.get("source_zoom")) or value["source_zoom"] <= 0.0 \
			or not value.get("camera") is Camera3D:
		return _fail("native SFX listener requires actual current source camera raw center/zoom and Camera3D")
	var camera: Camera3D = value["camera"]
	if not is_instance_valid(camera) or not camera.is_inside_tree() or not camera.is_current() \
			or camera.get_viewport() != get_viewport():
		return _fail("native SFX listener camera is not the current audio owner's viewport camera")
	return value

func _position(reference: int) -> Dictionary:
	var value: Variant = _emitter.call(reference)
	if not value is Dictionary or value.get("ok") != true or not value.get("present") is bool \
			or value.get("reference") != reference or (value["present"] and not value.get("raw_position") is Vector2i):
		return _fail("native SFX position query lacks actual FX reference/table-presence/raw-coordinate ownership")
	return value

func _lanes(reference: int, position: Dictionary, snapshot: Dictionary, scale: float = 1.0) -> Dictionary:
	if not position["present"]:
		if _preferences["quality"] == 2:
			return _fail("native3D fountain source-table miss lacks initial AL channel defaults")
		#17597..17600 starts the REAL stream at gain0/pan.5 on native table miss.
		return {"ok": true, "gain": 0.0, "source_gain": 0.0, "pan": 0.5,
			"al_position": Vector3(0.0, 0.0, -1.0), "guard": "native_sound_position_table_miss"}
	if reference == _hellgate_reference and int(_preferences["quality"]) <= 1:
		var relative := Spatial.relative_volume(float(snapshot["source_zoom"]))
		var listener := Spatial.listener_position(snapshot["camera_raw"], relative, int(_preferences["quality"]))
		if Spatial.approximate_distance(position["raw_position"] - listener) == 0:
			# Keep the loop's clock, but do not feed native's undefined pan to Godot.
			return {"ok": true, "gain": 0.0, "al_position": Vector3(0.0, 0.0, -1.0)}
	return Spatial.evaluate(position["raw_position"], snapshot["camera_raw"],
		float(snapshot["source_zoom"]), int(_preferences["quality"]), float(_preferences["sfx_volume"]),
		reference, scale)

func _apply(player: AudioStreamPlayer3D, lanes: Dictionary, camera: Camera3D) -> void:
	player.volume_linear = float(lanes["gain"])
	var listener_transform := camera.get_camera_transform()
	player.global_transform = Transform3D(listener_transform.basis,
		listener_transform * (lanes["al_position"] as Vector3))

func _finished(reference: int) -> void:
	if not _active.has(reference): return
	var player: AudioStreamPlayer3D = _active[reference]["player"]
	_active.erase(reference)
	if is_instance_valid(player): player.queue_free()

func _disabled() -> Dictionary:
	#Startup809B046 reads SOUND via809C010 into8731CF8; SOUND=0 sets
	#9500E60, constructor skips audio init,84E69CC makes playSFX return-1.
	return {"ok": true, "guard": "native_SOUND_disabled", "playing": false,
		"source": "809C010->8731CF8/9500E60->84E69CC->84E6A42"}

func _fail(message: String) -> Dictionary:
	return {"error": message}

static func _number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value))
