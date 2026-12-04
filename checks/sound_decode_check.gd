extends "res://checks/check.gd"
const SoundStream := preload("res://formats/sound_stream.gd")
class Host extends "res://main.gd":
	func _ready() -> void:
		set_process(false)

func _init() -> void:
	super()
	allow_frames(10000)
	_exercise.call_deferred()

func _exercise() -> void:
	# WAVE IMA stores a four-byte header for each channel, then four bytes of
	# low-nibble-first codes for the left channel and four for the right.
	var stereo := PackedByteArray([82,73,70,70,56,0,0,0,87,65,86,69,
		102,109,116,32,20,0,0,0,17,0,2,0,64,31,0,0,0,0,0,0,16,0,4,0,2,0,9,0,
		100,97,116,97,16,0,0,0,232,3,0,0,24,252,0,0,17,0,0,0,153,0,0,0])
	var decoded := SoundStream.decode_wave(stereo)
	if expect(decoded.has("stream"), "valid stereo IMA decodes instead of refusing"):
		var wave: AudioStreamWAV = decoded["stream"]
		var pcm := wave.data
		var samples := PackedInt32Array()
		for at in range(0, pcm.size(), 2):
			samples.append(pcm.decode_s16(at))
		expect(wave.stereo and wave.mix_rate == 8000 and samples == PackedInt32Array([
			1000,-1000,1001,-1001,1002,-1002,1002,-1002,1002,-1002,
			1002,-1002,1002,-1002,1002,-1002,1002,-1002]),
			"stereo headers and code lanes produce interleaved samples")
	expect(SoundStream.decode_wave(stereo.slice(0, -1)).has("error"), "cross-slot data chunk refuses")
	var host := Host.new()
	host._install_ref = Sacred.find_install()
	var reader: Script = load("res://formats/sound_profiles.gd") if ResourceLoader.exists("res://formats/sound_profiles.gd") else null
	if expect(reader != null, "owned SPF profile selection is available"):
		var profiles: RefCounted = reader.new(host._install_ref)
		expect(profiles.profile_name(102) == "footsteps_hero_male" \
			and profiles.sound_ids(102, 1) == PackedInt32Array([1020,1021,1022,1020,1021,1022,1020,1021]),
			"footstep grass keeps the original eight variant weights")
		expect(profiles.profile_name(500) == "sword" \
			and profiles.sound_ids(500, 5) == PackedInt32Array([650,651,652,653,654,655,656,657]),
			"sword swing slot resolves to the eight owned sound IDs")
		expect(profiles.sound_ids(500, 3) == PackedInt32Array([0,0,0,0,0,0,0,0]) \
			and profiles.sound_ids(8192, 0).is_empty() and profiles.sound_ids(500, 8).is_empty(),
			"silence in a populated row is distinct from an invalid selection")
		var items := Sacred.Items.new(Sacred.Pak.new(host._install_ref.path_join("pak/items.pak")))
		expect(items.sound_profile(1724) == 500 and items.sound_profile(1727) == 503,
			"mounted sword and dagger definitions resolve different authored contact profiles")
	host._retail_settings = Sacred.SettingsCfg.load_startup("", host._install_ref)
	preload("res://view/player_settings.gd").initialize(host._retail_settings, PackedStringArray(["WINDOWED"]))
	root.add_child(host)
	var error := host._play_script_sound("ANIMAL_BAT01")
	expect(error.is_empty() and is_instance_valid(host._script_speech)
		and host._script_speech.playing and host._script_speech.stream.get_length() > 0.0,
		"the mounted IMA script sound reaches the audio player: " + error)
	host._startup_ready = true
	host._retail_settings.values["SOUND"] = "1"
	for is_open: bool in [true, false]:
		host._on_inventory_open_changed(is_open)
		var id := 7111 if is_open else 7112
		var expected: AudioStreamWAV = SoundStream.decode_wave(host._script_sound_pak.blob(id))["stream"]
		var cues := host.get_children().filter(func(node: Node) -> bool:
			return (node is AudioStreamPlayer and node != host._script_speech
				and node.bus == "OpenHeilig effects" and node.stream is AudioStreamWAV
				and node.stream.data == expected.data and is_equal_approx(node.volume_linear, 0.5)))
		expect(cues.size() == 1, "inventory open/close plays its own owned cue %d exactly once" % id)
	var count := host.get_child_count()
	host._retail_settings.values["SOUND"] = "0"
	host._on_inventory_open_changed(true)
	expect(host.get_child_count() == count, "muted inventory creates no sound player")
	var swing: Callable = Callable(host, "_on_hero_weapon_swing")
	if expect(swing.is_valid(), "owned sword impact has a presentation consumer"):
		host._retail_settings.values["SOUND"] = "1"
		host._cam = IsoCamera.new()
		host.add_child(host._cam)
		host._cam.make_current()
		var raw: Vector2i = host._native_corpse_listener()["camera_raw"] + Vector2i(50, 30)
		var first := host.get_child_count()
		swing.call(1, raw)
		var variants := []
		for id in range(650, 658):
			var variant: AudioStreamWAV = SoundStream.decode_wave(host._script_sound_pak.blob(id))["stream"]
			variants.append(variant.data)
		var cue := host.get_child(-1)
		expect(host.get_child_count() == first + 1 and cue is AudioStreamPlayer3D \
			and cue.bus == "OpenHeilig effects" and cue.stream.data in variants,
			"ordinary sword swing plays a real owned profile variant on the effects bus")
		host._retail_settings.values["SOUND"] = "0"
		swing.call(1, raw)
		expect(host.get_child_count() == first + 1, "muted swing starts no new player")
		host._retail_settings.values["SOUND"] = "1"
		for spec: Vector2i in [Vector2i(0, 503), Vector2i(3, 509), Vector2i(4, 505),
				Vector2i(6, 504), Vector2i(8, 500), Vector2i(10, 506)]:
			var previous := host.get_child_count()
			var owned := []
			for id in host._sound_profiles.sound_ids(spec.y, 5):
				if id == 0: continue
				var wave: AudioStreamWAV = SoundStream.decode_wave(host._script_sound_pak.blob(id))["stream"]
				owned.append(wave.data)
			swing.call(spec.x, raw)
			var sample := host.get_child(-1) as AudioStreamPlayer3D
			expect(host.get_child_count() == previous + 1 and sample != null and sample.stream.data in owned,
				"weapon mode %d plays an owned profile %d swing" % [spec.x, spec.y])
		var prior := host.get_child_count()
		host._play_positional_profile(103, 5, raw)
		var stone := []
		for id in host._sound_profiles.sound_ids(103, 5):
			if id != 0:
				stone.append(SoundStream.decode_wave(host._script_sound_pak.blob(id))["stream"].data)
		var step := host.get_child(-1)
		expect(host.get_child_count() == prior + 1 and step is AudioStreamPlayer3D
			and step.stream.data in stone, "female stone footsteps play owned positional WAV variants")
		for cue_spec: Array in [[500, 1, 0.5], [500, 2, 0.5],
				[105, 1, 0.4], [105, 2, 0.4], [105, 5, 0.4]]:
			var previous := host.get_child_count()
			host._play_positional_profile(cue_spec[0], cue_spec[1], raw, cue_spec[2])
			var contact := host.get_child(-1)
			var contact_variants := []
			for id in host._sound_profiles.sound_ids(cue_spec[0], cue_spec[1]):
				contact_variants.append(SoundStream.decode_wave(host._script_sound_pak.blob(id))["stream"].data)
			expect(host.get_child_count() == previous + 1 and contact is AudioStreamPlayer3D
				and contact.stream.data in contact_variants,
				"profile %d slot %d plays its own positional WAV variants" % [cue_spec[0], cue_spec[1]])
		for body: Vector2i in [Vector2i(267, 2065), Vector2i(313, 2023), Vector2i(512, 2014)]:
			var previous := host.get_child_count()
			host._on_creature_voice(body.x, 1, raw)
			var bark := host.get_child(-1)
			var owned := []
			for id in host._sound_profiles.sound_ids(body.y, 1):
				owned.append(SoundStream.decode_wave(host._script_sound_pak.blob(id))["stream"].data)
			expect(host.get_child_count() == previous + 1 and bark is AudioStreamPlayer3D and bark.stream.data in owned,
				"creature %d uses its own positional attack voice" % body.x)
		var before_voice := host.get_child_count()
		expect(host._play_script_sound("BOSSSERAMAGE").is_empty(), "the authored mage line decodes")
		expect(host.get_child_count() == before_voice + 1 and host._script_speech.playing
			and host._script_speech.bus == "OpenHeilig speech",
			"the scripted mage line plays on the speech bus")
	for node: Node in host.get_children():
		if node is AudioStreamPlayer or node is AudioStreamPlayer3D:
			node.stop()
	host.queue_free()
	await process_frame
	finish()
