extends "res://checks/check.gd"
## hand_mode_check.gd -- source-backed worn-hand resolution and atomic
## legacy-save preservation.
##
##   godot --headless --path . --script res://checks/hand_mode_check.gd
##
## THE CORRECTION THIS GATES. sub_81988EC casts BOTH +468/+472 slots to
## cWeapon3D; factory 816A194 builds cWeapon3D only for families 5/33
## (family13 is cShield3D and never survives the cast). The port's previous
## classifier treated any nonzero first hand that was not category13 as dual
## mode8, so a standard Vampiress (sword7906+shield7905) and the Underworld
## Dwarf arrival (pistol1856+shield3096) cached mode8 controls whose exact
## source derivation is the single mode1 / mode13. A legal legacy save must
## still load: its cached runtime/motion/profile/revision must match the exact
## legacy derivation of the same authoritative pair, and the corrected profile
## and mode are STAGED into the fragment before the commit boundary -- never a
## live mutation, never a schema change, life and movement untouched. Anything
## mutated (cache, control, slot, dangling action) is refused with the live
## candidate unchanged. An in-flight melee owns its committed control: its row
## RETAINS the legacy mode, and the corrected derivation refuses any NEW
## initiation, before the ambient draw. A qualified mode13 recipient stays a
## legitimate melee target.

const Weapons := preload("res://formats/weapons.gd")
const Pak := preload("res://formats/pak.gd")
const Talk := preload("res://world/talk_command.gd")
## True old schema17 Underworld Dwarf arrival (active40, quiescent, movement
## durable). Read-only and optional: pass --legacy-dwarf-save=<path> for a
## private artifact elsewhere; the portable shapes below cover the same
## admission when it is absent.

func _fixture_path() -> String:
	for arg in OS.get_cmdline_user_args() + OS.get_cmdline_args():
		if arg.begins_with("--legacy-dwarf-save="):
			return arg.trim_prefix("--legacy-dwarf-save=")
	return ""

func _init() -> void:
	super()
	var install := Sacred.find_install()
	assert(not install.is_empty(), "retail install is required")
	var manifest := preload("res://formats/mod_manifest.gd").new(install)
	if not expect(Sacred.Pak.configure_profile(manifest).is_empty(), manifest.error_text()):
		return
	_check_classifier(install)
	_check_fresh_vampire(install)
	_check_legacy_vampire(install)
	_check_live_vampire_cycle(install)
	_check_portable_dwarf_migration(install)
	_check_melee_unit(install)
	_check_dwarf_fixture(install)
	finish()


func _definitions(install: String) -> Array[PackedByteArray]:
	var pak := Pak.new(install.path_join("pak/items.pak"))
	var definitions: Array[PackedByteArray] = []
	for i in pak.count():
		definitions.append(pak.blob(i))
	Weapons.new(install.path_join("pak/weapon.pak")).apply_to(definitions)
	return definitions


## The mounted original census items, bound from their real descriptors.
func _check_classifier(install: String) -> void:
	var weapons := Weapons.new(install.path_join("pak/weapon.pak"))
	var talk := Talk.new(weapons)
	var definitions := _definitions(install)
	for type in [1729, 1200, 1856, 3096, 7906, 7905, 7908, 7903]:
		if not expect(talk.bind_definition(type, definitions[type]) == "",
				"census item %d binds its normalized definition" % type):
			return
	expect(weapons.mode(weapons.row_for_type(1729)) == 1
			and weapons.mode(weapons.row_for_type(1200)) == 0
			and weapons.mode(weapons.row_for_type(1856)) == 13
			and weapons.mode(weapons.row_for_type(3096)) == 0,
			"installed census descriptor modes moved")
	# 28946-28955: two surviving casts with BOTH raw columns 0 return mode0;
	# one zero column beside a nonzero one still forms dual mode8.
	expect(weapons.mode(weapons.row_for_type(7908)) == 0
			and weapons.mode(weapons.row_for_type(7903)) == 0,
			"mounted both-zero family5 census columns moved")
	expect(talk.equipped_mode(7908, 7908) == {"ok": true, "mode": 0}
			and talk.equipped_mode(7903, 7903) == {"ok": true, "mode": 0},
			"two zero-column casts return mode0, not a dual pose")
	expect(talk.equipped_mode(7908, 1729) == {"ok": true, "mode": 8},
			"one zero and one nonzero cast column still forms dual mode8")
	expect(talk.equipped_mode(7903, 0) == {"ok": true, "mode": 0},
			"a lone zero-column cast contributes no mode")
	expect(talk.equipped_mode(7906, 7905) == {"ok": true, "mode": 1},
			"standard Vampiress sword+shield resolves to the sword's single mode1")
	expect(talk.equipped_mode(1856, 3096) == {"ok": true, "mode": 13},
			"Underworld Dwarf pistol+shield resolves to the pistol's mode13")
	expect(talk.equipped_mode(1729, 1200) == {"ok": true, "mode": 1},
			"sword first, shield second is the single sword mode")
	expect(talk.equipped_mode(1200, 1729) == {"ok": true, "mode": 1},
			"shield first, sword second keeps the single sword mode")
	expect(talk.equipped_mode(1729, 1729) == {"ok": true, "mode": 8},
			"two surviving cWeapon3D casts still form dual mode8")
	expect(talk.equipped_mode(1200, 3096) == {"ok": true, "mode": 0}
			and talk.equipped_mode(3096, 1200) == {"ok": true, "mode": 0},
			"non-cast fields never leak a mode in either order")
	expect(talk.legacy_equipped_mode(7906, 7905) == 8
			and talk.legacy_equipped_mode(1856, 3096) == 8,
			"the pre-correction derivations are exactly what legacy saves carry")
	expect(talk.legacy_equipped_mode(1200, 1729) == 1
			and talk.legacy_equipped_mode(1729, 1729) == 8,
			"legacy derivation is unchanged where the correction does not apply")



func _mount(session: GameSession, install: String) -> void:
	var world := Sacred.World.new(install.path_join("world"))
	session.sim.interior = Interior.new(world,
		Sacred.Statics.new(Sacred.Pak.new(install.path_join("world/static.pak"))),
		Interior.Triggers.new(install.path_join("world/triggers.pak")))
	session.sim.walk = Walkable.new(world)
	session.sim.path_window = PathWindow.new(session.sim.walk)


func _vampire(install: String) -> GameSession:
	var session := GameSession.new_game(install, Vector2(3236.5, 2511.5), "", "hero07.ptx")
	if not expect(session.error.is_empty(), "Vampiress session mounts: %s" % session.error):
		return null
	_mount(session, install)
	return session


func _vampire_candidate(install: String) -> GameSession:
	var candidate := GameSession.restore_candidate(install, "hero07.ptx", "", 0)
	if not expect(candidate.error.is_empty(), "Vampiress candidate mounts: %s" % candidate.error):
		return null
	_mount(candidate, install)
	return candidate


func _hero_row(snap: Dictionary) -> Dictionary:
	for a: Dictionary in snap["actors"]:
		if int(a["id"]) == int(snap["player_id"]):
			return a
	return {}


## Newly correct fresh standard Vampiress: the live derivation and a JSON
## save/restore round trip both carry mode1, never the stale dual mode8.
func _check_fresh_vampire(install: String) -> void:
	var session := _vampire(install)
	if session == null: return
	var hero := session.registry.get_actor(session.player_id)
	if not expect(hero.native_motion.weapon_mode == 1
			and int(hero.native_runtime["weapon_mode"]) == 1
			and bool(hero.native_runtime["ranged"]),
			"fresh standard Vampiress derives single mode1 with its ranged flag"):
		return
	var snap := session.snapshot()
	if not expect(not snap.is_empty(), "fresh Vampiress snapshot: %s" % session.error):
		return
	var candidate := _vampire_candidate(install)
	if candidate == null: return
	var reason := candidate.restore(JSON.parse_string(JSON.stringify(snap)))
	if not expect(reason.is_empty(), "fresh Vampiress save restores: " + reason): return
	var loaded := candidate.registry.get_actor(candidate.player_id)
	expect(loaded.native_motion.weapon_mode == 1
			and int(loaded.native_runtime["weapon_mode"]) == 1
			and loaded.native_profile == hero.native_profile,
			"fresh Vampiress round trip preserves the corrected single-mode profile")
	# A CURRENT-mode row with malformed ranged/lifetime must still refuse:
	# the cached profile is the authority, not the saved mode alone.
	var malformed_ranged: Dictionary = JSON.parse_string(JSON.stringify(snap))
	var runtime: Dictionary = ActorState.decode_source_data(_hero_row(malformed_ranged)["native_source"]["runtime"])
	runtime["ranged"] = false
	_hero_row(malformed_ranged)["native_source"]["runtime"] = var_to_bytes(runtime).hex_encode()
	_expect_refusal(install, malformed_ranged, "current-mode malformed ranged flag")
	var malformed_life: Dictionary = JSON.parse_string(JSON.stringify(snap))
	_hero_row(malformed_life)["hp_max"] = 999
	_expect_refusal(install, malformed_life, "current-mode malformed lifetime")


## The portable pre-correction old shape: same authoritative pair, cached
## runtime/motion mode8 and the exact legacy-input profile a pre-correction
## session would have saved.
func _legacy_vampire_profile(session: GameSession, hero: ActorState,
		runtime: Dictionary) -> Dictionary:
	var equipment := session._native_equipment(hero)
	var inputs: Dictionary = runtime.duplicate(true)
	if session._art_data != null and session._art_data.found:
		inputs["art_definitions"] = session._art_data.profile_definitions()
		inputs["art_skill_targets"] = session._art_data.skill_art_targets()
	return ActorStats.native_profile(session._native_creatures, hero.native_type,
		session.hero_level, session._native_balance, session.ambient.difficulty,
		equipment["equipped"], inputs)


func _legacy_hand_shape(session: GameSession, hero: ActorState) -> Dictionary:
	var old: Dictionary = JSON.parse_string(JSON.stringify(session.snapshot()))
	var row := _hero_row(old)
	var src: Dictionary = row["native_source"]
	var runtime: Dictionary = ActorState.decode_source_data(src["runtime"])
	runtime["weapon_mode"] = 8
	runtime["ranged"] = false
	src["runtime"] = var_to_bytes(runtime).hex_encode()
	src["profile"] = var_to_bytes(_legacy_vampire_profile(session, hero, runtime)).hex_encode()
	# The staged packet belongs to its immutable action: an old save's event
	# carries the legacy mode, so its payload drains under the legacy rules.
	var staged: Variant = bytes_to_var(String(src["melee"]["pending_events"]).hex_decode())
	if staged is Array:
		for event: Dictionary in staged:
			event["weapon_mode"] = 8
		src["melee"]["pending_events"] = var_to_bytes(staged).hex_encode()
	row["native_motion"]["weapon_mode"] = 8
	return old


func _expect_refusal(install: String, snap: Dictionary, note: String) -> void:
	var candidate := _vampire_candidate(install)
	if candidate == null: return
	var before := candidate.snapshot()
	var reason: String = candidate.restore(snap.duplicate(true))
	if expect(not reason.is_empty(), note + " must be refused"):
		print("refused\t", note, "\t", reason)
	expect(candidate.snapshot() == before,
			note + " refusal must leave the live candidate untouched")


func _check_legacy_vampire(install: String) -> void:
	var session := _vampire(install)
	if session == null: return
	var hero := session.registry.get_actor(session.player_id)
	var old := _legacy_hand_shape(session, hero)
	var candidate := _vampire_candidate(install)
	if candidate == null: return
	var reason := candidate.restore(old.duplicate(true))
	if not expect(reason.is_empty(), "the legal Vampiress old shape must load, not be rejected by the new classifier: " + reason):
		return
	var loaded := candidate.registry.get_actor(candidate.player_id)
	if not expect(loaded.native_motion.weapon_mode == 1
			and int(loaded.native_runtime["weapon_mode"]) == 1
			and bool(loaded.native_runtime["ranged"])
			and loaded.native_profile == hero.native_profile
			and loaded.hp == hero.hp and loaded.hp_max == hero.hp_max,
			"the legacy Vampiress row is staged to the corrected mode1/profile with life untouched"):
		return
	# The corrected state re-saves coherently: a second generation loads clean.
	var migrated: Dictionary = JSON.parse_string(JSON.stringify(candidate.snapshot()))
	var second := _vampire_candidate(install)
	if second == null: return
	var again := second.restore(migrated)
	var hero2 := second.registry.get_actor(second.player_id)
	expect(again.is_empty() and hero2.native_motion.weapon_mode == 1,
			"the migrated Vampiress save is stable across a second load: " + again)
	# Strict mutated rejections: every legacy signal must agree exactly.
	var control := old.duplicate(true)
	_hero_row(control)["native_motion"]["weapon_mode"] = 7
	_expect_refusal(install, control, "mutated saved control mode")
	var cache := old.duplicate(true)
	_hero_row(cache)["native_source"]["profile"] = var_to_bytes(hero.native_profile.duplicate(true)).hex_encode()
	_expect_refusal(install, cache, "mutated cached profile")
	var mode := old.duplicate(true)
	var runtime: Dictionary = ActorState.decode_source_data(_hero_row(mode)["native_source"]["runtime"])
	runtime["weapon_mode"] = 9
	_hero_row(mode)["native_source"]["runtime"] = var_to_bytes(runtime).hex_encode()
	_expect_refusal(install, mode, "runtime mode matching no derivation")
	var ranged := old.duplicate(true)
	var runtime2: Dictionary = ActorState.decode_source_data(_hero_row(ranged)["native_source"]["runtime"])
	runtime2["ranged"] = true
	_hero_row(ranged)["native_source"]["runtime"] = var_to_bytes(runtime2).hex_encode()
	_expect_refusal(install, ranged, "ranged flag disagreeing with the legacy mode")
	var slot := old.duplicate(true)
	for item: Dictionary in slot["items"]:
		if int(item.get("owner_id", -1)) == int(slot["player_id"]) and int(item.get("slot", -1)) == 13:
			item["slot"] = 5
			break
	_expect_refusal(install, slot, "hand slot moved out of the authoritative pair")
	var dangling := old.duplicate(true)
	var melee: Dictionary = _hero_row(dangling)["native_source"]["melee"]
	melee["phase"] = 3
	melee["substate"] = 1
	melee["source_id"] = int(dangling["player_id"])
	melee["target_id"] = int(dangling["player_id"])
	melee["control_identity"] = 999
	melee["motion_id"] = 84
	_expect_refusal(install, dangling, "dangling in-flight melee control")


## Unit-level native melee: an active shield-mode source may strike a
## qualified mode13 recipient; control identity and committed events survive
## a save/restore round trip mid-swing and after impact; a mode13 source and
## a retained legacy control never initiate NEW melee, before the draw.
func _check_melee_unit(install: String) -> void:
	var session := GameSession.new_game(install, Vector2(3236.5, 2511.5), "", "hero03.ptx")
	if not expect(session.error.is_empty(), "Dwarf session mounts: %s" % session.error):
		return
	var models := session.native_models()
	var body := models.index_of(session.native_items().name_of(8))
	var draws := {"count": 0}
	var draw := func() -> int:
		draws["count"] = int(draws["count"]) + 1
		return 0
	var motion := ActorMotion.new()
	if not expect(motion.configure(models, body, 1, 2, session._native_balance.f32(1792), 1.0).is_empty(),
			"Dwarf mode1 motion configures"): return
	var melee := MeleeAction.new()
	var request := melee.request(_melee_context(motion, 1, 13, draw))
	if not expect(request.get("outcome") == "started", "shield-mode melee request against a mode13 recipient: %s" % str(request.get("error", request))):
		return
	var control := int(request["control_identity"])
	var committed := 0
	for i in 400:
		motion.advance(0.05)
		var step := melee.step(_melee_context(motion, 1, 13, draw))
		if step.get("events", []).size() > 0:
			committed = step["events"].size()
			break
		if step["outcome"] in ["error", "cancelled", "finished"]:
			expect(false, "shield-mode melee drive stopped early: " + str(step))
			return
	expect(committed == 1 and melee.pending_events.size() == 1,
			"the ordinary attacker strikes its mode13 recipient and commits the event")
	var restored := _round_trip_melee(models, body, session, motion, melee)
	expect(restored != null and restored.phase == 3 and restored.control_identity == control
			and restored.motion_id == melee.motion_id
			and restored.pending_events.size() == 1
			and int(restored.pending_events[0]["serial"]) == 1,
			"impact-state melee round trip preserves control identity and committed event")
	# Mid-swing pending round trip: control live, no event yet.
	var motion2 := ActorMotion.new()
	motion2.configure(models, body, 1, 2, session._native_balance.f32(1792), 1.0)
	var swing := MeleeAction.new()
	var started := swing.request(_melee_context(motion2, 1, 13, draw))
	if not expect(started.get("outcome") == "started", "second swing starts"): return
	for i in 4:
		motion2.advance(0.05)
		swing.step(_melee_context(motion2, 1, 13, draw))
	expect(swing.active() and swing.pending_events.is_empty(), "mid-swing control is live without a committed event")
	var pending := _round_trip_melee(models, body, session, motion2, swing)
	expect(pending != null and pending.active() and pending.control_identity == int(started["control_identity"])
			and pending.pending_events.is_empty(),
			"moving/pending input round trip preserves the source control identity")
	# No NEW mode13 melee source: refused before any ambient draw.
	draws["count"] = 0
	var pistol := ActorMotion.new()
	expect(pistol.configure(models, body, 13, 2, session._native_balance.f32(1792), 1.0).is_empty(),
			"Dwarf mode13 pistol locomotion configures")
	var refused := MeleeAction.new().request(_melee_context(pistol, 13, 1, draw))
	expect(refused.get("outcome") == "error"
			and str(refused.get("error", "")).contains("admitted equipment modes")
			and int(draws["count"]) == 0,
			"a mode13 source is refused as a new melee initiation before the draw")
	expect(pistol.select_attack(8, 0, 0, 0, draw) == 0
			and int(draws["count"]) == 0,
			"mode13 attack selection is refused before any variation draw")
	# A retained legacy control steps its in-flight action but never admits
	# new melee for the corrected derivation.
	var retained := ActorMotion.new()
	expect(retained.configure(models, body, 8, 2, session._native_balance.f32(1792), 1.0).is_empty(),
			"the retained Dwarf legacy mode8 control configures")
	draws["count"] = 0
	var stale := MeleeAction.new().request(_melee_context(retained, 8, 13, draw, 13))
	expect(stale.get("outcome") == "refused"
			and int(draws["count"]) == 0,
			"a retained legacy control may not initiate new melee once the corrected derivation disagrees")


func _round_trip_melee(models: Sacred.Models, body: int, session: GameSession,
		motion: ActorMotion, melee: MeleeAction) -> MeleeAction:
	var motion_state: Dictionary = JSON.parse_string(JSON.stringify(motion.snapshot()))
	var state: Dictionary = JSON.parse_string(JSON.stringify(melee.snapshot()))
	var clone := ActorMotion.new()
	if not expect(clone.configure(models, body, motion.weapon_mode, 2,
			session._native_balance.f32(1792), 1.0).is_empty(), "clone motion configures"):
		return null
	if not expect(clone.restore(motion_state).is_empty(), "clone motion restores"):
		return null
	var restored := MeleeAction.new()
	if not expect(restored.restore(state, clone).is_empty(), "melee JSON round trip restores"):
		return null
	return restored


func _melee_context(motion: ActorMotion, mode: int, target_mode: int,
		draw: Callable, derived: int = -1) -> Dictionary:
	return {"source_id": 1, "target_id": 2, "source_reference": 1, "source_body": 8, "target_body": 8,
		"source_model_entry": motion.model_entry, "source_flags": 0, "target_flags": 0,
		"flags500": 0, "flags512": 0, "weapon_mode": mode, "target_weapon_mode": target_mode,
		"derived_weapon_mode": derived if derived >= 0 else mode,
		"source_layer": 0, "target_layer": 0, "source_support": 0, "target_support": 0,
		"action_gate607": 0, "global_flags": 0, "target_mode504": 0, "target_mode672": 0,
		"source_alive": true, "target_alive": true, "target_creature": true, "hostile": true,
		"los": true, "continuation": true, "source_controllable": true, "reduced_reach": false,
		"target_untargetable": false, "source_xy": Vector2i.ZERO, "target_xy": Vector2i(10, 0),
		"motion": motion, "profile": {"attack": 100, "native_fields": {}},
		"speed528": 1.0, "multiplier713": 1.0,
		"event_operands": {"held": {"definition": 1729, "reference": 1}, "second_hand": 1200},
		"draw": draw}


## The genuine old schema17 Underworld Dwarf arrival, read-only and optional.
func _check_dwarf_fixture(install: String) -> void:
	var fixture := _fixture_path()
	if fixture.is_empty():
		return # Portable mounted Dwarf and Vampire checks still run.
	if not expect(FileAccess.file_exists(fixture), "the requested legacy Dwarf save is unavailable"):
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(fixture))
	if not expect(parsed is Dictionary, "the requested legacy Dwarf save is not a JSON object"):
		return
	var snap: Dictionary = parsed
	var candidate := GameSession.restore_candidate(install, "hero03.ptx", "underworld", 0)
	if not expect(candidate.error.is_empty(), "Underworld Dwarf candidate mounts: %s" % candidate.error):
		return
	_mount(candidate, install)
	var dir := install.path_join("bin/addon").path_join("type_npc_zwerg")
	candidate.quest_log.bind_runtime(candidate)
	var runtime := preload("res://world/dialogue.gd").new(dir, candidate.quest_log,
		Sacred.Resources.new(install.path_join("scripts/us/global.res")))
	if not expect(runtime.bootstrap(Sacred.Startcode.new(dir)),
			"addon Dwarf startcode bootstrap: %s" % runtime.last_error):
		return
	candidate.dialogue_runtime = runtime
	var reason := candidate.restore(snap.duplicate(true))
	if not expect(reason.is_empty(), "the true old Dwarf arrival save must load: " + reason):
		return
	var hero := candidate.registry.get_actor(candidate.player_id)
	if not expect(hero.native_motion.weapon_mode == 13
			and int(hero.native_runtime["weapon_mode"]) == 13
			and int(hero.native_profile.get("weapon_mode")) == 13,
			"the legacy Dwarf control is staged to the corrected pistol mode13"):
		return
	expect(hero.hp == 1711 and hero.hp_max == 1711,
			"the Dwarf hand-mode correction preserves life")
	expect(hero.native_movement.percentage == 141 and hero.native_motion.active == 40,
			"the Dwarf's durable movement and saved control survive without restart")
	var before := candidate.snapshot()
	if not expect(not before.is_empty(), "migrated Dwarf re-snapshots: %s" % candidate.error):
		return
	var migrated: Dictionary = JSON.parse_string(JSON.stringify(before))
	var second := GameSession.restore_candidate(install, "hero03.ptx", "underworld", 0)
	if not expect(second.error.is_empty(), "second Dwarf candidate mounts"): return
	_mount(second, install)
	second.quest_log.bind_runtime(second)
	var runtime2 := preload("res://world/dialogue.gd").new(dir, second.quest_log,
		Sacred.Resources.new(install.path_join("scripts/us/global.res")))
	if not expect(runtime2.bootstrap(Sacred.Startcode.new(dir)), "second addon bootstrap"): return
	second.dialogue_runtime = runtime2
	var again := second.restore(migrated)
	var hero2 := second.registry.get_actor(second.player_id)
	expect(again.is_empty() and hero2.native_motion.weapon_mode == 13,
			"the migrated Dwarf save is stable across a second load: " + again)
	# Strict mutated rejection against the genuine old row.
	var mutated := snap.duplicate(true)
	var row := _hero_row(mutated)
	var runtime3: Dictionary = ActorState.decode_source_data(row["native_source"]["runtime"])
	runtime3["weapon_mode"] = 12
	row["native_source"]["runtime"] = var_to_bytes(runtime3).hex_encode()
	var refused: String = candidate.restore(mutated)
	expect(not refused.is_empty() and candidate.snapshot() == before,
			"a mutated genuine old row must refuse without mutating the live session")
	if not refused.is_empty():
		print("refused\tgenuine mutated Dwarf runtime\t", refused)
	# An in-flight melee owns its committed control: the row RETAINS mode8.
	var in_flight := snap.duplicate(true)
	var melee: Dictionary = _hero_row(in_flight)["native_source"]["melee"]
	melee["phase"] = 3
	melee["substate"] = 1
	melee["source_id"] = 1
	melee["target_id"] = 3
	melee["control_identity"] = 4
	melee["motion_id"] = 119
	melee["byte396"] = 1
	melee["cycle"] = 1
	var third := GameSession.restore_candidate(install, "hero03.ptx", "underworld", 0)
	if not expect(third.error.is_empty(), "in-flight Dwarf candidate mounts"): return
	_mount(third, install)
	third.quest_log.bind_runtime(third)
	var runtime4 := preload("res://world/dialogue.gd").new(dir, third.quest_log,
		Sacred.Resources.new(install.path_join("scripts/us/global.res")))
	if not expect(runtime4.bootstrap(Sacred.Startcode.new(dir)), "in-flight addon bootstrap"): return
	third.dialogue_runtime = runtime4
	var kept := third.restore(in_flight)
	if not expect(kept.is_empty(), "an old in-flight melee save loads by owning its legacy control: " + kept):
		return
	var fighter := third.registry.get_actor(third.player_id)
	expect(fighter.native_motion.weapon_mode == 8
			and int(fighter.native_runtime["weapon_mode"]) == 8
			and fighter.native_melee.active()
			and fighter.native_melee.control_identity == 4
			and fighter.native_melee.target_id == 3,
			"the in-flight Dwarf melee keeps its retained mode8 control instead of a fresh-only cutover")


## Full live cycle at GameSession level: a real Vampire melee saved in the
## pre-correction shape restores as a retained action, keeps its control
## through a routine refresh, resumes cold with its committed operands,
## closes automatically at the action boundary, and the next proper melee
## command is admitted with no manual equipment operation.
func _check_live_vampire_cycle(install: String) -> void:
	var session := GameSession.new_game(install, Vector2(3236.5, 2511.5), "", "hero07.ptx")
	if not expect(session.error.is_empty(), "live Vampiress session mounts: %s" % session.error):
		return
	if not expect(preload("res://checks/native_item_fixture.gd").bind(session).is_empty(),
			"real opening navigation/admission owners bind"):
		return
	var hero := session.registry.get_actor(session.player_id)
	var foe_id := session.registry.spawn(0, hero.cell, 1000, 1000)
	var foe := session.registry.get_actor(foe_id)
	foe.native_type = 271
	foe.flags = ActorState.FLAG_ALIVE
	if not expect(session.bind_native_actor(foe, 271).is_empty(),
			"the live foe body binds its native control"):
		return
	# A genuine native reference and runtime so the real admission/event
	# owners accept this body as an event endpoint.
	foe.native_reference = session._allocate_native_reference()
	foe.native_runtime = session._constructor_runtime(foe.native_reference, 271,
		int(session._native_creatures.class_of(271)), 0, 0, 0)
	var origin: Vector2i = hero.native_movement.world_position
	foe.support_ref = session.sim.interior.support_ref()
	foe.support_layer = session.sim.interior.support_layer()
	foe.native_movement.bind_native_position(origin + Vector2i(40, 0), Vector2i.LEFT)
	foe.cell = Movement.world_to_cell(foe.native_movement.world_position)
	session._stamp_native_cell(foe)
	if not expect(session._refresh_actor_profile(foe).is_empty(),
			"the live foe derives its native profile"):
		return
	var context := session._melee_context(hero, foe)
	if not expect(not context.has("error"),
			"live Vampire melee context: " + str(context.get("error", ""))):
		return
	var started := hero.native_melee.request(context)
	if not expect(started.get("outcome") == "started",
			"live Vampire melee starts: " + str(started.get("error", started))):
		return
	hero.native_target_id = foe_id
	var committed := false
	for i in 400:
		hero.native_motion.advance(0.05)
		var live := session._melee_context(hero, foe)
		if not expect(not live.has("error"), "live tick context: " + str(live.get("error", ""))):
			return
		var step := hero.native_melee.step(live)
		if step.get("events", []).size() > 0:
			# Commit, but keep the packet in the action FIFO: the snapshot must
			# carry the staged operands for the cold-resume restore below.
			committed = true
			break
		session._apply_melee_result(hero, step)
		hero.native_motion.consume_request(0.05)
		if step["outcome"] in ["error", "cancelled", "finished"]:
			expect(false, "live Vampire melee stopped early: " + str(step))
			return
	if not expect(committed, "the live Vampire melee commits its event"):
		return
	var old := _legacy_hand_shape(session, hero)
	var retained := _vampire_candidate(install)
	if retained == null: return
	var reason := retained.restore(old)
	if not expect(reason.is_empty(), "the in-flight Vampiress old shape loads: " + reason):
		return
	var fighter := retained.registry.get_actor(retained.player_id)
	if not expect(fighter.native_motion.weapon_mode == 8
			and int(fighter.native_runtime["weapon_mode"]) == 8
			and fighter.native_melee.active()
			and fighter.native_melee.pending_events.size() == 1,
			"the restored in-flight action owns its retained mode8 control and committed packet"):
		return
	# A routine hero refresh must not replace the retained live control.
	if not expect(retained.refresh_hero_movement().is_empty()
			and fighter.native_motion.weapon_mode == 8
			and fighter.native_melee.active(),
			"a routine hero refresh keeps the retained live control mid-action"):
		return
	# Cold resume with the pending committed operands.
	var cold: Dictionary = JSON.parse_string(JSON.stringify(retained.snapshot()))
	var resume := _vampire_candidate(install)
	if resume == null: return
	var cold_reason := resume.restore(cold)
	var resumed := resume.registry.get_actor(resume.player_id)
	expect(cold_reason.is_empty() and resumed.native_motion.weapon_mode == 8
			and resumed.native_melee.active()
			and resumed.native_melee.pending_events.size() == 1
			and int(resumed.native_melee.pending_events[0]["serial"]) == 1,
			"a cold resume keeps the retained action and its committed operands: " + cold_reason)
	# Live close through the ACTUAL Sim/GameSession dispatcher: the per-actor
	# tick drives the action, the fallen-target cancel and the automatic
	# conversion -- no synthetic step, no new strike, load or equip.
	_bind_event_owners(retained, install)
	retained.sim.focus_actor_id = retained.player_id
	retained._bind_sim_hooks()
	var live_foe := retained.registry.get_actor(foe_id)
	var drain := 0
	while drain < 120 and not fighter.native_melee.pending_events.is_empty():
		retained.sim.advance(retained.sim.tick_dt(), retained.registry, fighter.cell)
		retained.after_tick()
		drain += 1
	if not expect(fighter.native_melee.pending_events.is_empty(),
			"the real dispatcher drains the committed packet under the retained control"):
		return
	live_foe.hp = 0
	live_foe.flags &= ~ActorState.FLAG_ALIVE
	var cancelled := false
	var converted := false
	for i in 600:
		retained.sim.advance(retained.sim.tick_dt(), retained.registry, fighter.cell)
		retained.after_tick()
		if retained.error != "":
			expect(false, "the dispatcher errored: " + retained.error)
			return
		if fighter.native_target_id == 0 and not fighter.native_melee.active():
			cancelled = true
		if fighter.native_motion.weapon_mode == 1:
			converted = true
			break
	expect(cancelled, "the real dispatcher cancels the retained action on its fallen target")
	if not expect(converted and int(fighter.native_runtime["weapon_mode"]) == 1
			and bool(fighter.native_runtime["ranged"]),
			"the conversion is observable with no new strike, load or equip"):
		return
	# A fresh living recipient for the next command: admission only, the
	# native draw/RNG stays beyond this gate.
	live_foe.hp = 500
	live_foe.flags |= ActorState.FLAG_ALIVE
	var renewed: Dictionary = retained._melee_context(fighter, live_foe)
	expect(not renewed.has("error")
			and fighter.native_melee.request(renewed).get("outcome") == "started",
			"a new proper Vampire melee command is admitted after the automatic retirement")


## Real LOS/admission owners for a restored candidate, bound the same way
## checks/native_item_fixture.gd binds a fresh session.
func _bind_event_owners(session: GameSession, install: String) -> void:
	var context := SourceEventMetadata.source_context({"balance": session._native_balance}, {})
	session.native_source_context.merge(context, true)
	session._source_event_adapter = SourceEventMetadata.new(session.registry, session.sim.interior,
		session.sim.walk, session._native_items, session._native_creatures, session._native_factions,
		Sacred.Statics.new(Sacred.Pak.new(install.path_join("world/static.pak"))),
		session.native_source_context)
	session.native_event_metadata = Callable(session._source_event_adapter, "event")


## True portable Dwarf migration from the mounted class: the census arrival
## pair pistol1856+shield3096 worn by a standard Dwarf, saved in the
## pre-correction shape and staged to the corrected mode13.
func _check_portable_dwarf_migration(install: String) -> void:
	var session := GameSession.new_game(install, Vector2(3470.5, 2779.5), "", "hero03.ptx")
	if not expect(session.error.is_empty(), "standard Dwarf session mounts: %s" % session.error):
		return
	_mount(session, install)
	var hero := session.registry.get_actor(session.player_id)
	var reference := hero.native_reference
	# Move the starter sword out of the first hand, then wear the census pair.
	for instance: ItemInstances.Instance in session.items.all_instances():
		if instance.owner_id == session.player_id and instance.location == ItemInstances.Location.EQUIPPED \
				and instance.slot in [12, 13]:
			var moved: String = session.items.transfer(instance.instance_id,
				ItemInstances.Location.INVENTORY, session.player_id, reference)
			if not expect(moved.is_empty(), "starter hand item %d unequips: %s" % [instance.definition_id, moved]):
				return
	for pair: Vector2i in [Vector2i(1856, 13), Vector2i(3096, 12)]:
		var payload: PackedByteArray = session._native_weapons.native_payload(
			session._native_items.weapon_row_of(pair.x))
		if not expect(payload.size() == ItemInstances.NATIVE_PAYLOAD_SIZE,
				"census item %d has its descriptor payload" % pair.x):
			return
		var id := session.items.spawn(pair.x, Vector2i.ZERO)
		var reason: String = session.items.set_native_statistics(id, payload, [])
		if reason.is_empty():
			reason = session.items.transfer(id, ItemInstances.Location.EQUIPPED,
				session.player_id, reference, pair.y)
		if not expect(reason.is_empty(), "census item %d wears in slot %d: %s" % [pair.x, pair.y, reason]):
			return
	if not expect(session.refresh_hero_movement().is_empty(), "Dwarf hero refresh: %s" % session.error):
		return
	if not expect(hero.native_motion.weapon_mode == 13
			and int(hero.native_runtime["weapon_mode"]) == 13,
			"the mounted Dwarf arrival pair derives the pistol mode13"):
		return
	expect(int(session._hand_mode.legacy_equipped_mode(1856, 3096)) == 8,
			"the pre-correction Dwarf derivation is the stale dual mode8")
	var old := _legacy_hand_shape(session, hero)
	var hp := hero.hp
	var candidate := GameSession.restore_candidate(install, "hero03.ptx", "", 0)
	if not expect(candidate.error.is_empty(), "Dwarf candidate mounts: %s" % candidate.error):
		return
	_mount(candidate, install)
	var reason := candidate.restore(old)
	if not expect(reason.is_empty(), "the portable Dwarf old shape loads: " + reason):
		return
	var loaded := candidate.registry.get_actor(candidate.player_id)
	expect(loaded.native_motion.weapon_mode == 13
			and int(loaded.native_runtime["weapon_mode"]) == 13
			and int(loaded.native_profile.get("weapon_mode")) == 13
			and loaded.hp == hp and loaded.hp_max == hero.hp_max,
			"the portable Dwarf row is staged to the corrected pistol mode13 with life untouched")
	var migrated: Dictionary = JSON.parse_string(JSON.stringify(candidate.snapshot()))
	var second := GameSession.restore_candidate(install, "hero03.ptx", "", 0)
	if not expect(second.error.is_empty(), "second Dwarf candidate mounts"): return
	_mount(second, install)
	var again := second.restore(migrated)
	var hero2 := second.registry.get_actor(second.player_id)
	expect(again.is_empty() and hero2.native_motion.weapon_mode == 13,
			"the migrated portable Dwarf save is stable across a second load: " + again)
