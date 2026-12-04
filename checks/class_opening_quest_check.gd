extends "res://checks/check.gd"

func _init() -> void:
	super()
	var install := Sacred.find_install()
	var profile := preload("res://formats/mod_manifest.gd").new(install)
	if expect(Sacred.Pak.configure_profile(profile).is_empty(),profile.error_text()):
		_check(install,"type_npc_vampirelady")
		_check(install,"type_npc_daemonin")
	finish()

func _check(install: String, kind: String) -> void:
	var dir := install.path_join("bin").path_join(kind)
	var start := Sacred.Startcode.new(dir)
	var template := ""
	for name: String in DirAccess.get_files_at(install.path_join("templates")):
		if name.ends_with(".ptx") and Sacred.Hero.new(install.path_join("templates").path_join(name)).class_dir() == kind:
			template = name
			break
	if not expect(not template.is_empty(),"installed hero template: "+kind): return
	var s := GameSession.new_game(install,Vector2(start.start_cell)+Vector2(0.5,0.5),"",template)
	if not expect(s.error.is_empty(),s.error): return
	var cast := s.quest_log
	cast.bind_runtime(s)
	cast.quest_origin = start.start_cell
	var dlg := preload("res://world/dialogue.gd").new(dir,cast,Sacred.Resources.new(install.path_join("scripts/us/global.res")))
	s._source_bootstrap = start
	s.dialogue_runtime = dlg
	var bind: String = preload("res://checks/native_item_fixture.gd").bind(s)
	if not expect(bind.is_empty() and dlg.bootstrap(start),bind+dlg.last_error): return
	s.native_source_context.merge(s._source_item_adapter.source_context(),true)
	var daemon := kind == "type_npc_daemonin"
	var corrupt_offset := 1702680+23 if daemon else 1701954+17
	var original: int = dlg.code.decode_s32(corrupt_offset)
	dlg.code.encode_s32(corrupt_offset,999999)
	var before := s.snapshot()
	var refused: bool = not dlg.start_quest(1)
	dlg.code.encode_s32(corrupt_offset,original)
	if not expect(refused and s.snapshot() == before,"bad last barrier cannot partially start " + kind): return
	if not expect(dlg.start_quest(1),kind+" original Quest 1: "+dlg.last_error): return
	if not expect(s.materialize_source_actors(9).is_empty(),s.error): return
	var store := s.sim.interior.triggers
	var y := 1727 if daemon else 2485
	var first := 344 if daemon else 3495
	var count := 17 if daemon else 4
	var label := "dem_tut_blocker" if daemon else "nogo01"
	var rows: Dictionary = s.native_source_context.get("script_ritual_barriers",{})
	if not expect(rows.size() == count,"actual barrier roster for "+kind): return
	for x in range(first,first+count):
		var id := store.script_trigger_at(Vector2i(x,y),0 if daemon else 1)
		expect(id == store.script_trigger_names().get(label,-2) and (store.state(id) & 1) == 0,
			"Quest 1 keeps the original blocking floor associations")
	var speaker := QuestCast.ANDUCAR if daemon else "res:17433"
	var talker: ActorState = s.registry.get_actor(int(cast.entry(speaker).get("actor_id",0)))
	if not expect(s._native_alive(talker),kind+" authored opening speaker is live"): return
	if not expect(not s.is_hostile(talker.id) and (int(talker.native_runtime["flags695"]) & 8) != 0,
			kind+" speaker is approachable, not an attack target"): return
	var raw_saved := JSON.parse_string(JSON.stringify(s.snapshot())) as Dictionary
	var err := s.restore(raw_saved)
	if not expect(err.is_empty() and s.quest_log.is_running(1),kind+" cold opening restore: "+err): return
	if not expect(not s.is_hostile(talker.id),"cold restore preserves the speaker's non-hostile disposition"): return
	if not daemon:
		_check_vampiress_stair(s,start,talker.id)
	if daemon:
		dlg = s.dialogue_runtime
		var chest := s.daemon_opening_chest()
		if not expect(chest.get("reference",0) > 16 and chest.get("cell") == Vector2i(348,1719) \
				and store.script_trigger_at(Vector2i(348,1719),0) == store.script_trigger_names().get("chest_demon3") \
				and chest.get("trigger") == "chest_demon4","live chest binds trigger4, not the trigger3 patch"): return
		if not expect(s.open_container(chest).is_empty() and (int(s.quest_log.named_variable("01").get("value",0)) & 1) == 1 \
				and s.opened_containers.has("chest_demon4"),"source chest grants loot and sets its authored bit once"): return
		var opened_chest_save: Dictionary = JSON.parse_string(JSON.stringify(s.snapshot()))
		if not expect(s.restore(opened_chest_save).is_empty() and s.daemon_opening_chest() == chest \
				and s.opened_containers.has("chest_demon4"),"opened Daemon chest survives JSON restore"): return
		dlg = s.dialogue_runtime
		var hero := s.registry.get_actor(s.player_id)
		var opened: Dictionary = dlg.open_definition("Pre_Tutorial",hero.id)
		if not expect(opened.ok and opened.choices[1].procedure == "btn_Deamonstart","live alternate Daemon button"): return
		var attempted: Dictionary = dlg.choose(1,opened.revision)
		if not expect(attempted.ok,"original alternate Daemon opening controls: "+attempted.error): return
		expect(s._talk == null or not s._talk.pending(),"listener-less NPCDialogue must not open a synthetic conversation")
		expect(s.quest_log.source_commands.any(func(task: Dictionary) -> bool:
			return task == {"handle":speaker,"kind":2,"target":"HERO"}),"alternate opening waits on the actual hero")
		_check_anducar_scene(s,talker.id,true)
		var legacy_world: Dictionary = ActorState.decode_source_data(raw_saved["native_world"])
		legacy_world["context"].erase("corpse_environment")
		raw_saved["native_world"] = var_to_bytes(legacy_world).hex_encode()
		raw_saved["day_seconds"] = 30361.25
		if not expect(s.restore(raw_saved).is_empty(),"restore the legacy, unopened exterior chest branch"): return
		var calendar: Dictionary = s.native_source_context.get("corpse_environment",{})
		if not expect(calendar.get("hour32") == 8 and calendar.get("minute34") == 26 and calendar.get("second36") == 1 \
				and is_equal_approx(Sacred.Common.float64_value(calendar.get("fraction40")),0.25),
				"an older opening save keeps its time of day when the native timer owner is mounted"): return
		_check_anducar_scene(s,talker.id,false)
	print("CLASS_QUEST_OPENING ",kind," barriers=",count)

func _check_anducar_scene(s: GameSession, speaker_id: int, chest_was_opened: bool) -> void:
	var dlg = s.dialogue_runtime
	var origin := s.registry.get_actor(s.player_id).native_movement.world_position
	var opened: Dictionary = dlg.open(QuestCast.ANDUCAR)
	if not expect(opened.ok and opened.choices.size() == 1 and opened.choices[0].procedure == "HQANIM_01",opened.error): return
	var accepted: Dictionary = dlg.choose(0,opened.revision)
	if not expect(accepted.ok,"ordinary Anducar choice begins the authored effect and timer: "+accepted.error): return
	var anducar := s.registry.get_actor(speaker_id)
	expect(154 in [anducar.native_motion.active,anducar.native_motion.queued],"Anducar plays his installed motion154")
	var effects: Array = s.native_source_context.get("script_cast_effect791",[])
	if not expect(effects.size() == 1 and effects[0]["rgb"] == 0xff5500 and effects[0]["raw"] == origin,
			"the original orange effect is emitted at the actual hero, not at a fixed stair"): return
	var timers: Array = s.native_source_context.get("script_timers",[])
	if not expect(timers.size() == 1 and timers[0]["delay"] == 1 and timers[0]["procedure"] == "HQANIM_02",
			"the installed Anducar choice registers one calendar minute"): return
	var saved: Dictionary = JSON.parse_string(JSON.stringify(s.snapshot()))
	var reason := s.restore(saved)
	if not expect(reason.is_empty(),"Anducar's scene restores before its original callback: "+reason): return
	var hero := s.registry.get_actor(s.player_id)
	s._run_due_script_timers(int(timers[0]["start"]))
	if not expect(hero.native_movement.world_position == origin,"the timer cannot move the hero in its starting minute"): return
	s._run_due_script_timers(int(timers[0]["start"])+1)
	var mirror: Dictionary = s.quest_log.entry("res:Daemonin01")
	if not expect(s.error.is_empty() and hero.native_movement.world_position == Movement.cell_center(Vector2i(3556,2480))
			and mirror.get("actor_id",0) > 0 and not s.native_source_context.has("script_timers"),
			"the due timer moves the actual hero, spawns the installed mirror speaker and is consumed: %s (%s)" % [s.error,s.quest_log.fill_error]): return
	var inner := s.daemon_opening_chest(QuestCast.DAEMON_INNER_CHEST)
	if chest_was_opened:
		expect(inner.is_empty(),"the already opened source chest suppresses the fallback chest")
	else:
		expect(inner.get("cell") == Vector2i(3544,2472) and inner.get("reference",0) > 16,
			"without opening the first chest, the timer creates the source-bound second chest")
		expect(s.open_container(inner).is_empty() and s.opened_containers.has(QuestCast.DAEMON_INNER_CHEST),
			"the fallback chest runs the same exact authored loot callback")
	var landing: Dictionary = JSON.parse_string(JSON.stringify(s.snapshot()))
	var reload := s.restore(landing)
	if not expect(reload.is_empty(),"the actual mirror type survives JSON restore: "+reload): return
	var body := s.registry.get_actor(int(mirror["actor_id"]))
	if not expect(body.native_type == 707 and body.native_runtime["class"] == 0 and not s.is_hostile(body.id),
			"the installed mirror is a neutral type707, not a reskinned hero or enemy"): return
	opened = s.dialogue_runtime.open("res:Daemonin01")
	if not expect(opened.ok and opened.choices.size() == 1 and opened.choices[0].procedure == "trigger02",opened.error): return
	accepted = s.dialogue_runtime.choose(0,opened.revision)
	if not expect(accepted.ok,"the actual mirror hands off to Quest 2: "+accepted.error): return
	expect(s.quest_log.is_done(1) and s.quest_log.is_running(2) and s.quest_log.entry("res:Daemonin01")["deleted"],
		"the mirror closes Quest 1 without repeating its birth or dialogue")
	_check_romata(s,true)


func _check_vampiress_stair(s: GameSession, start: Sacred.Startcode, speaker_id: int) -> void:
	var hero := s.registry.get_actor(s.player_id)
	var interior := s.sim.interior
	interior.place_focus(hero.cell,hero.native_type,start.start_layer)
	hero.support_ref = interior.support_ref()
	hero.support_layer = interior.support_layer()
	if not expect(hero.support_layer == 2 and interior.state(2104) == 4,"Vampiress starts on the actual upper support"): return
	s.move_command(Vector2i(3495,2473))
	for tick in 240:
		s.sim.tick_once(s.registry,hero.cell,1.0/60)
		if hero.support_layer != 2: break
	if not expect(hero.support_layer == 1 and hero.support_ref == 829420 \
			and hero.native_movement.world_position == Movement.cell_center(Vector2i(3497,2472)) \
			and interior.state(2104) == 2 and not s.sim.path_window.has_goal(),
			"class6 stairs land on floor1 at the signed offset and retire the upper-floor route: %s support=%d" % [hero.cell,hero.support_layer]): return
	var saved: Dictionary = JSON.parse_string(JSON.stringify(s.snapshot()))
	var error := s.restore(saved)
	if not expect(error.is_empty(),"stair landing restores without changing the support: "+error): return
	hero = s.registry.get_actor(s.player_id)
	s.sim.tick_once(s.registry,hero.cell,1.0/60)
	expect(hero.support_ref == 829420 and hero.support_layer == 1 and s.sim.interior.state(2104) == 2,
		"cold load retains the down-stair landing and does not replay the transition")
	# Leave the landing first, then take the lower floor's distinct +1 stair.
	s.move_command(Vector2i(3496,2471))
	for tick in 90:
		s.sim.tick_once(s.registry,hero.cell,1.0/60)
		if Movement.native_cell(hero.native_movement.world_position) == Vector2i(3496,2471): break
	s.move_command(Vector2i(3494,2471))
	for tick in 120:
		s.sim.tick_once(s.registry,hero.cell,1.0/60)
		if hero.support_layer == 2: break
	if not expect(hero.support_layer == 2 and hero.support_ref == 829421 \
			and hero.native_movement.world_position == Movement.cell_center(Vector2i(3493,2473)) \
			and s.sim.interior.state(2104) == 4,"class5 stairs restore the exact upper landing and cutaway"): return
	if not expect(s.restore(saved).is_empty(),"reload the lower-floor checkpoint for dialogue continuation"): return
	hero = s.registry.get_actor(s.player_id)
	var speaker := s.registry.get_actor(speaker_id)
	s.move_command(Vector2i(3500,2478))
	for tick in 180:
		s.sim.tick_once(s.registry,hero.cell,1.0/60)
		if Movement.native_cell(hero.native_movement.world_position) == Vector2i(3500,2478): break
	if not expect(speaker != null and speaker.support_ref == hero.support_ref \
			and Movement.native_cell(hero.native_movement.world_position) == Vector2i(3500,2478),
			"the lower floor route reaches the novice's support without a second stair fire"): return
	var dialog = s.dialogue_runtime
	var opening: Dictionary = dialog.open("res:17433")
	if not expect(opening.ok and opening.choices.size() == 1 and opening.choices[0].procedure == "exit01",opening.error): return
	var chosen: Dictionary = dialog.choose(0,opening.revision)
	if not expect(chosen.ok,"Vampiress accepts Quest 10 through her installed novice: "+chosen.error): return
	expect(speaker.native_runtime["owner_ref"] == hero.native_reference \
		and hero.native_runtime["relations924"].has(speaker.native_reference),
		"tag55 recruits the same novice into the player party")
	expect(s.quest_log.is_done(1) and s.quest_log.is_running(10) and s.quest_log.entry("res:17433").dialogue == 0,
		"Quest 1 ends and the novice hands off to Romata")
	expect(s.sim.walk.is_open_at_support(3495,2485,hero.support_ref,1) \
		and not s.native_source_context.has("script_ritual_barriers"),"the novice removes the actual dungeon gate")
	var handoff: Dictionary = JSON.parse_string(JSON.stringify(s.snapshot()))
	var reload := s.restore(handoff)
	if expect(reload.is_empty(),"Quest 10 and the same recruited novice survive restore: "+reload):
		expect(s.quest_log.is_done(1) and s.quest_log.is_running(10) and s.registry.get_actor(speaker_id).native_runtime["owner_ref"] == hero.native_reference,
			"the novice remains recruited without repeating the handoff")
		_check_romata(s,false)

func _check_romata(s: GameSession, daemon: bool) -> void:
	var dlg = s.dialogue_runtime
	var cast := s.quest_log
	var goal := "dlg_HQRomata03" if daemon else "auftrag30"
	var entry := cast.entry("res:17085")
	if not expect(entry.get("actor_id",0) == 0,"remote compass marker does not materialize Romata"): return
	var before := s.hero_gold
	var sector := s.enter_sector(Vector2i(52,39),dlg.table,dlg.code)
	if not expect(sector.ok,str(sector.get("error",""))): return
	var issue := s.materialize_source_actors(9)
	var id := int(entry.get("actor_id",0))
	var resume: Dictionary = JSON.parse_string(JSON.stringify(s.snapshot()))
	var error := s.restore(resume)
	if not expect(error.is_empty(),"Romata's authored binding survives restore: "+error): return
	entry = cast.entry("res:17085")
	if not expect(s.materialize_romata().is_empty() and entry.get("actor_id",0) == id,
			"reloading or reentering cannot create another Romata"): return
	if not expect(issue.is_empty() and id > 0 and not s.is_hostile(id),"local Romata must be alive and neutral: "+issue): return
	var opened: Dictionary = dlg.open(entry["handle"])
	if not expect(opened.ok and opened.definition == goal and opened.choices.size() == 1,"authored Romata offer: "+str(opened)): return
	var result: Dictionary = dlg.choose(0,opened.revision)
	if not expect(result.ok,"Romata's installed choice advances the branch: "+result.error): return
	expect(cast.is_running(3 if daemon else 30) and cast.is_done(2 if daemon else 10),
		"Romata starts the class-specific next quest and closes the previous one")
	expect(s.hero_gold == before+2300 and cast.quest_targets[3 if daemon else 30].cell == Vector2i(3217,2771),
		"both installed handoffs reward 2300 gold and mark the next destination")
	if not daemon:
		var hero := s.registry.get_actor(s.player_id)
		expect(hero.native_runtime.get("main_quest_items",{}).get(6100) == 17084 \
			and cast.entry("res:17433").dialogue == dlg.definition_index("ziel30"),
			"Quest 30 delivers the installed quest item and switches Itaria's dialogue")
	else:
		expect(cast.enter_runtime_base_trigger(Vector2i(3220,2770),0,s.player_id).is_empty() \
			and cast.quest_targets[3].cell == Vector2i(3217,2771),
			"approaching the Bellevue exit is not crossing its trigger")
		var departure := cast.enter_runtime_base_trigger(Vector2i(3221,2770),0,s.player_id)
		expect(departure.is_empty() and cast.active_main_quest == 3 \
			and cast.quest_targets[3].cell == Vector2i(2654,3051),
			"crossing the Bellevue exit advances the Daemon's compass to Treville: "+departure)
