extends Node
## Mounted, ephemeral positional one-shots for corpse fountains and Meteor drops. No save state,
## ambient RNG, settings writes, external sounds, or actor-reference substitution.
## Linux84E6A42 (00036:17433..17716), updater24415..24468, guard84E69CC.
## Loader follows Main._play_script_sound: Sacred.Pak.blob + WAV/Ogg buffers.
## Godot handles device mixing; source gain/position are transcribed, not its
## default attenuation curve. This does NOT claim OpenAL/Godot audible parity.
const Spatial := preload("res://world/native_sfx_position.gd")
const SOUND_IDS := [710, 711]
const METEOR_SOUND_IDS := [2024, 2025]
const IMA_INDEX := [-1, -1, -1, -1, 2, 4, 6, 8, -1, -1, -1, -1, 2, 4, 6, 8]
const IMA_STEP := [7, 8, 9, 10, 11, 12, 13, 14, 16, 17, 19, 21, 23, 25, 28, 31,
	34, 37, 41, 45, 50, 55, 60, 66, 73, 80, 88, 97, 107, 118, 130, 143, 157, 173,
	190, 209, 230, 253, 279, 307, 337, 371, 408, 449, 494, 544, 598, 658, 724, 796,
	876, 963, 1060, 1166, 1282, 1411, 1552, 1707, 1878, 2066, 2272, 2499, 2749,
	3024, 3327, 3660, 4026, 4428, 4871, 5358, 5894, 6484, 7132, 7845, 8630, 9493,
	10442, 11487, 12635, 13899, 15289, 16818, 18500, 20350, 22385, 24623, 27086,
	29794, 32767]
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
	if not _fountain or (not effect.is_empty() and effect.get("type") != 908):
		return {"ok": true}
	for sound_id: int in SOUND_IDS:
		var loaded := _load_stream(sound_id)
		if loaded.has("error"): return loaded
	return {"ok": true}

## Main's FXView callback can be Callable(audio,"play"). Success is returned
## only after an actual player starts, or the documented native SOUND=0 guard.
func play(effect: Dictionary, request: Dictionary) -> Dictionary:
	if not _configured: return _fail("native corpse audio is not configured")
	var kind: Variant = effect.get("type")
	if kind not in [823, 908] or not effect.get("effect_reference") is int \
			or effect["effect_reference"] <= 0 or effect["effect_reference"] == effect.get("source_reference") \
			or not effect.get("raw_position") is Vector2i:
		return _fail("native FX sound requires a registered effect reference and raw position")
	var allowed := METEOR_SOUND_IDS if kind == 823 else SOUND_IDS
	if not request.get("sound") is int or request["sound"] not in allowed \
			or not _number(request.get("volume")) or request["volume"] < 0.4 \
			or request["volume"] > 0.61 or request.get("parameter") != 0.5:
		return _fail("native FX sound constructor parameters differ")
	if not _preferences["enabled"]: return _disabled()
	var ready := preflight(effect)
	if ready.has("error"): return ready
	var sound_id: int = request["sound"]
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
	player.name = ("NativeMeteorSfx_" if kind == 823 else "NativeFountainSfx_") + str(reference)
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
	player.play()
	if not player.playing:
		player.queue_free()
		return _fail("native sound %d did not start in the real Godot audio player" % sound_id)
	_active[reference] = {"player": player, "lanes": lanes, "sound": sound_id}
	return {"ok": true, "guard": "started", "sound": sound_id, "reference": reference,
		"codec": player.stream.get_class(), "duration": player.stream.get_length(),
		"playing": player.playing, "parameters": lanes}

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
				var lanes := _lanes(reference, position, snapshot)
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
			if bytes.size() < 12 or bytes.slice(0, 4).get_string_from_ascii() != "RIFF" \
					or bytes.slice(8, 12).get_string_from_ascii() != "WAVE":
				return _fail("native sound%d has no declared RIFF/WAVE payload" % sound_id)
			var decoded := _decode_wave(bytes)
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
	_streams[sound_id] = stream
	return {"ok": true}

## Godot load_from_buffer accepts WAV format1/3 ONLY, not blocked format17.
## Native80582C2 calls SDL_LoadWAV_RW. SDL1.2 IMA_ADPCM_decode emits complete
## blocks, ignoring the fact sample count; preserve that native duration.
## Source: libsdl-org/SDL-1.2/src/audio/SDL_wave.c (IMA_ADPCM_nibble/decode).
## No re-encoding, normalization, trim, resampling or copied archive/payload.
func _decode_wave(bytes: PackedByteArray) -> Dictionary:
	var format_at := -1
	var format_size := 0
	var data_at := -1
	var data_size := 0
	var cursor := 12
	while cursor + 8 <= bytes.size():
		var length := bytes.decode_u32(cursor + 4)
		var start := cursor + 8
		if length > bytes.size() - start: return _fail("WAV chunk exceeds its owned sound payload")
		var tag := bytes.decode_u32(cursor)
		if tag == 0x20746d66 and format_at < 0: #fmt
			format_at = start
			format_size = length
		elif tag == 0x61746164 and data_at < 0: #data
			data_at = start
			data_size = length
		cursor = start + length + (length & 1)
	if format_at < 0 or format_size < 16 or data_at < 0 or data_size <= 0:
		return _fail("WAV lacks complete fmt/data chunks")
	var codec := bytes.decode_u16(format_at)
	if codec in [1, 3]:
		var wave := AudioStreamWAV.load_from_buffer(bytes)
		if wave == null: return _fail("Godot cannot decode declared PCM/IEEE WAV")
		wave.loop_mode = AudioStreamWAV.LOOP_DISABLED
		return {"ok": true, "stream": wave}
	if codec != 17: return _fail("native fountain WAV codec%d is not the mounted PCM/IMA format" % codec)
	if format_size < 20 or bytes.decode_u16(format_at + 2) != 1 \
			or bytes.decode_u16(format_at + 14) != 4:
		return _fail("native fountain IMA WAV requires actual mono4bit extended fmt")
	var rate := bytes.decode_u32(format_at + 4)
	var block_size := bytes.decode_u16(format_at + 12)
	var samples_per_block := bytes.decode_u16(format_at + 18)
	if rate <= 0 or block_size <= 4 or samples_per_block != 1 + 2 * (block_size - 4) \
			or data_size % block_size != 0:
		return _fail("native fountain IMA WAV block/sample geometry differs")
	var blocks: int = data_size / block_size
	var pcm := PackedByteArray()
	pcm.resize(blocks * samples_per_block * 2)
	var output := 0
	for block in blocks:
		var start := data_at + block * block_size
		var predictor := bytes.decode_s16(start)
		var index := int(bytes[start + 2])
		#SDL state.index is Sint8; initial out-of-range state clamps BEFORE
		#each nibble. The reserved byte does not change decoded samples.
		if index >= 128: index -= 256
		pcm.encode_s16(output, predictor)
		output += 2
		for offset in range(start + 4, start + block_size):
			var packed := int(bytes[offset])
			for half in 2:
				var nibble := (packed >> (half * 4)) & 15
				index = clampi(index, 0, 88)
				var step: int = IMA_STEP[index]
				var difference := step >> 3
				if nibble & 4: difference += step
				if nibble & 2: difference += step >> 1
				if nibble & 1: difference += step >> 2
				if nibble & 8: difference = -difference
				predictor = clampi(predictor + difference, -32768, 32767)
				index += int(IMA_INDEX[nibble])
				pcm.encode_s16(output, predictor)
				output += 2
	var decoded_wave := AudioStreamWAV.new()
	decoded_wave.format = AudioStreamWAV.FORMAT_16_BITS
	decoded_wave.mix_rate = rate
	decoded_wave.stereo = false
	decoded_wave.loop_mode = AudioStreamWAV.LOOP_DISABLED
	decoded_wave.data = pcm
	return {"ok": true, "stream": decoded_wave}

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

func _lanes(reference: int, position: Dictionary, snapshot: Dictionary) -> Dictionary:
	if not position["present"]:
		if _preferences["quality"] == 2:
			return _fail("native3D fountain source-table miss lacks initial AL channel defaults")
		#17597..17600 starts the REAL stream at gain0/pan.5 on native table miss.
		return {"ok": true, "gain": 0.0, "source_gain": 0.0, "pan": 0.5,
			"al_position": Vector3(0.0, 0.0, -1.0), "guard": "native_sound_position_table_miss"}
	return Spatial.evaluate(position["raw_position"], snapshot["camera_raw"],
		float(snapshot["source_zoom"]), int(_preferences["quality"]), float(_preferences["sfx_volume"]), reference)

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
