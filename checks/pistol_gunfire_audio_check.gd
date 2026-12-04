extends "res://checks/check.gd"
## Focused positional one-shot consumer gate for the Dwarf pistol1856 gunfire
## sample2127: 00035.c:1766..1775 draws texture/volume RNG then calls84E6A42
## (2127, a4=0, rand volume, a6=.5, a7=1, owner, a9=5.0). Fresh play uses
## spatial a3=1 (00036.c:17587/17531) and stores5.0 at record+188; only the
## periodic updater (00036.c:24415..24468) re-reads owner+scale. Spatial lanes
## are 00036.c:1416..1647 (84C93D6/84C96FE). The local candidate registry
## stands in for the actual gunfire emitter join with main.gd's FX row contract.

const NativeCorpseAudio := preload("res://view/native_corpse_audio.gd")
const Spatial := preload("res://world/native_sfx_position.gd")


func _init() -> void:
	super()
	_run.call_deferred()


func _run() -> void:
	var install := Sacred.find_install()
	if not expect(not install.is_empty(), "the owned Gold source must be mounted"):
		finish(); return
	var pak := Sacred.Pak.new(install.path_join("pak/sound.pak"))
	if not expect(pak.is_open() and pak.count() > 2127 and int(pak.kinds[2127]) == 0x20,
			"mounted sound slot2127 is the known ordinary WAV sample"):
		finish(); return
	_quality1_shot(install, pak)
	_quality2_shot(install, pak)
	_disabled_guard(install, pak)
	print("Gold gunfire1856: sample2127 fresh scale1 lanes, >f32(.05) scale5 refresh,",
		" owner registry re-read, quality2 range control and refusal guards verified")
	finish()


func _quality1_shot(install: String, pak: Sacred.Pak) -> void:
	var audio := NativeCorpseAudio.new()
	var camera := Camera3D.new()
	root.add_child(audio)
	root.add_child(camera)
	camera.make_current()
	var cfg := Sacred.SettingsCfg.new(install.path_join("settings.cfg"))
	cfg.values["SOUND"] = "1"
	cfg.values["SOUNDQUALITY"] = "1"
	cfg.values["SFXVOLUME"] = "64"
	var candidates := {4711: Vector2i(400, 0)}
	var listener := func() -> Dictionary:
		return {"ok": true, "camera_raw": Vector2i(0, 0), "source_zoom": 1.0, "camera": camera}
	var emitter := func(reference: int) -> Dictionary:
		if candidates.has(reference):
			return {"ok": true, "present": true, "reference": reference, "raw_position": candidates[reference]}
		return {"ok": true, "present": false, "reference": reference}
	var mounted := audio.configure(pak, cfg, listener, emitter)
	if not expect(mounted.get("ok", false), "the gunfire owner binds to the mounted clock: " + str(mounted)):
		_teardown(audio, camera); return
	var ready := audio.preflight({"type": 1172})
	if not expect(not ready.has("error"),
			"preflight mounts slot2127 before the FX texture/volume RNG draws: " + str(ready)):
		_teardown(audio, camera); return
	var request := {"sound": 2127, "volume": 0.47, "parameter": 0.5}
	expect(audio.play(_packet(4712, Vector2i(400, 0), 1855), request).has("error"),
		"the pistol1855/2126 family is not admitted")
	expect(audio.play(_packet(4712, Vector2i(400, 0), null), request).has("error"),
		"a gunfire packet without its typed weapon field is refused")
	expect(audio.play(_packet(4712, Vector2i(400, 0), 1856.0), request).has("error"),
		"a float weapon value is not the typed packet field")
	expect(audio.play(_packet(4712, Vector2i(400, 0), 1856),
			{"sound": 2126, "volume": 0.47, "parameter": 0.5}).has("error"),
		"only sample2127 is the Dwarf pistol1856 shot")
	expect(audio.play(_packet(4712, Vector2i(400, 0), 1856),
			{"sound": 2127, "volume": 0.7, "parameter": 0.5}).has("error")
			and audio.play(_packet(4712, Vector2i(400, 0), 1856),
			{"sound": 2127, "volume": 0.47, "parameter": 0.7}).has("error"),
		"the random0.4..0.6 volume and0.5 parameter constructors are enforced")
	expect(audio.play(_packet(4712, Vector2i(400, 0), 1856),
			{"sound": 2127, "volume": 0.61, "parameter": 0.5}).has("error"),
		"the shot's own volume ceiling is f32(.6), not the shared0.61 tolerance")
	expect(audio.play(_packet(0, Vector2i(400, 0), 1856), request).has("error"),
		"an unregistered effect reference is refused")
	expect(audio.play(_packet(4711, Vector2i(399, 0), 1856), request).has("error"),
		"the registered FX row owns the raw position, not the packet's copy")
	var played := audio.play(_packet(4711, Vector2i(400, 0), 1856), request)
	if not expect(played.get("ok", false) and played.get("sound") == 2127 and played.get("reference") == 4711
			and played.get("codec") == "AudioStreamWAV" and played.get("duration", 0.0) > 3.0
			and played.get("playing", false),
			"the fresh1856 shot starts its mounted2127 WAV in the real Dummy player: " + str(played)):
		_teardown(audio, camera); return
	var player: AudioStreamPlayer3D = audio.get_child(0)
	var parameters: Dictionary = played["parameters"]
	# zoom1.0 -> relative0.75, quality<=1 listener (0,0-7); fresh spatial a3=1:
	# range (1.5-0.75)*1200=900, distance (441*7+1007*400+512)>>10=396,
	# near branch below knee450.
	var initial := Spatial._f32(0.5 * Spatial._f32(0.75 - (0.75 - 0.5) / 450.0 * 396.0))
	expect(parameters["distance"] == 396.0 and parameters["range"] == 900.0
			and parameters["listener_raw"] == Vector2i(0, -7)
			and is_equal_approx(float(parameters["pan"]), Spatial._f32(1.0 - 3.5 / 396.0)),
		"the initial spatial call uses scale1.0 at a nonzero source distance")
	expect(player.attenuation_model == AudioStreamPlayer3D.ATTENUATION_DISABLED
			and is_equal_approx(player.volume_linear, initial),
		"the native gain is the clamped master0.5*lane, never the random request volume0.47")
	expect(player.get_playback_position() < 0.05,
		"a fresh shot never seeks its packet age into the stream")
	expect(audio.update(0.03).get("ok", false) and is_equal_approx(player.volume_linear, initial),
		"a0.03s refresh is below the f32(.05) updater threshold and keeps the fresh lanes")
	# record+188 stores5.0: range (1.5-0.75)*1200*5=4500, knee gain0.5*5=2.5,
	# far gain0.1*5; the near-origin gain stays relative0.75.
	var refreshed := Spatial._f32(0.5 * Spatial._f32(0.75 - (0.75 - 2.5) / 2250.0 * 396.0))
	expect(audio.update(0.06).get("ok", false) and is_equal_approx(player.volume_linear, refreshed)
			and refreshed > initial,
		"the first >f32(.05) refresh widens the range to the stored scale5.0")
	candidates[4711] = Vector2i(1200, 0)
	expect(audio.update(0.12).get("ok", false) and is_equal_approx(player.volume_linear,
			Spatial._f32(0.5 * Spatial._f32(0.75 - (0.75 - 2.5) / 2250.0 * 1183.0))),
		"the periodic updater re-reads the registered owner position through the scale5 range")
	expect(audio.play(_packet(4711, Vector2i(1200, 0), 1856), request).has("error")
			and audio.get_child_count() == 1,
		"the active reference keeps exactly one channel")
	var missing := audio.play(_packet(4713, Vector2i(400, 0), 1856), request)
	if expect(missing.get("ok", false)
			and missing.get("parameters", {}).get("guard") == "native_sound_position_table_miss",
			"a table miss still starts the real stream at gain0/pan.5: " + str(missing)):
		var miss_player: AudioStreamPlayer3D = audio.get_child(1)
		expect(miss_player.volume_linear == 0.0, "the miss lane starts silent")
		expect(audio.update(0.18).get("ok", false) and miss_player.volume_linear == 0.0
				and miss_player.playing,
			"a still-missing owner leaves the playing channel's last lanes untouched")
	var ceiling := audio.play(_packet(4714, Vector2i(400, 0), 1856),
		{"sound": 2127, "volume": Spatial._f32(0.6), "parameter": 0.5})
	expect(ceiling.get("ok", false) and audio.get_child_count() == 3,
		"the exact packed f32(.6) maximum volume still starts the shot")
	audio.dispose()
	expect(audio.update(0.24).has("error"), "a disposed owner never auto-updates")
	var rebound := audio.configure(pak, cfg, listener, emitter)
	expect(rebound.get("ok", false) and audio.update(0.24).get("active", 0) == 0,
		"re-owning the clock restores no retired shot")
	_teardown(audio, camera)


func _quality2_shot(install: String, pak: Sacred.Pak) -> void:
	var audio := NativeCorpseAudio.new()
	var camera := Camera3D.new()
	root.add_child(audio)
	root.add_child(camera)
	camera.make_current()
	var cfg := Sacred.SettingsCfg.new(install.path_join("settings.cfg"))
	cfg.values["SOUND"] = "1"
	cfg.values["SOUNDQUALITY"] = "2"
	cfg.values["SFXVOLUME"] = "64"
	var candidates := {4721: Vector2i(400, 0)}
	var listener := func() -> Dictionary:
		# zoom1.5 -> percent150 -> relative0.625 (84C93D6:1462 zoom lane).
		return {"ok": true, "camera_raw": Vector2i(0, 0), "source_zoom": 1.5, "camera": camera}
	var emitter := func(reference: int) -> Dictionary:
		if candidates.has(reference):
			return {"ok": true, "present": true, "reference": reference, "raw_position": candidates[reference]}
		return {"ok": true, "present": false, "reference": reference}
	var mounted := audio.configure(pak, cfg, listener, emitter)
	if not expect(mounted.get("ok", false), "the quality2 gunfire owner binds: " + str(mounted)):
		_teardown(audio, camera); return
	var request := {"sound": 2127, "volume": 0.5, "parameter": 0.5}
	expect(audio.play(_packet(4723, Vector2i(400, 0), 1856), request).has("error"),
		"a quality2 table miss has no initial AL defaults and is refused, not guessed")
	var played := audio.play(_packet(4721, Vector2i(400, 0), 1856), request)
	if not expect(played.get("ok", false) and played.get("playing", false),
			"the quality2 fresh shot starts through the owner-relative lanes: " + str(played)):
		_teardown(audio, camera); return
	var player: AudioStreamPlayer3D = audio.get_child(0)
	var parameters: Dictionary = played["parameters"]
	# listener=(0,+50); delta(400,50); distance (441*50+1007*400-40*400+512)>>10=399;
	# 84C96FE range .75*1200-(0.625-0.75)*1200*1=1050, near knee525.
	var initial := Spatial._f32(0.5 * Spatial._f32(0.625 - (0.625 - 0.5) / 525.0 * 399.0))
	expect(parameters["distance"] == 399.0 and parameters["range"] == 1050.0
			and parameters["listener_raw"] == Vector2i(0, 50)
			and is_equal_approx(player.volume_linear, initial),
		"quality2 initial lanes keep the a3=1 range formula")
	# Scaled refresh: .75*1200-(0.625-0.75)*1200*5=1650, near knee825; the
	# unscaled 84C93D6 range would give5250/2625 and a different gain.
	var refreshed := Spatial._f32(0.5 * Spatial._f32(0.625 - (0.625 - 2.5) / 825.0 * 399.0))
	expect(audio.update(0.06).get("ok", false) and is_equal_approx(player.volume_linear, refreshed)
			and refreshed > initial and not is_equal_approx(refreshed,
			Spatial._f32(0.5 * Spatial._f32(0.625 - (0.625 - 2.5) / 2625.0 * 399.0))),
		"the scaled quality2 refresh uses .75*1200-(relative-.75)*1200*5, not the 84C93D6 range")
	_teardown(audio, camera)


func _disabled_guard(install: String, pak: Sacred.Pak) -> void:
	var audio := NativeCorpseAudio.new()
	root.add_child(audio)
	var cfg := Sacred.SettingsCfg.new(install.path_join("settings.cfg"))
	cfg.values["SOUND"] = "0"
	var listener := func() -> Dictionary:
		return {"error": "the disabled guard never queries a listener"}
	var emitter := func(reference: int) -> Dictionary:
		return {"error": "the disabled guard never queries the FX registry"}
	var mounted := audio.configure(pak, cfg, listener, emitter)
	expect(mounted.get("guard") == "native_SOUND_disabled",
		"SOUND=0 refuses native audio startup: " + str(mounted))
	var cue := audio.play(_packet(4731, Vector2i(400, 0), 1856),
		{"sound": 2127, "volume": 0.5, "parameter": 0.5})
	expect(cue.get("guard") == "native_SOUND_disabled" and audio.get_child_count() == 0,
		"a disabled guard fabricates no stream start")
	audio.dispose()
	audio.queue_free()


func _packet(reference: int, raw: Vector2i, weapon: Variant) -> Dictionary:
	return {"type": 1172, "weapon": weapon, "effect_reference": reference,
		"raw_position": raw, "age": 0.5}


func _teardown(audio: Node, camera: Node) -> void:
	audio.dispose()
	audio.queue_free()
	camera.queue_free()
