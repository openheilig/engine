class_name CorpseSourceMetadata
extends RefCounted
## Source-only operands for the admitted unmounted hero1/313/308 family.
## Linux1002 addresses refer to analysis/decomp/linux1002, not sacred_orig.
## No lifetime/RNG/control owner lives here; all are supplied by GameSession.
## These source bodies require the mounted rendered corpse consumer every tick.
const BODY_TYPES: Array[int] = [1, 313, 308]
const Settings := preload("res://formats/settings_cfg.gd")
const Population := preload("res://world/source_object_population.gd")
const EXEMPT_TYPES := [55, 53, 74, 52, 100, 88, 102, 101, 2, 1, 4, 3, 6, 5,
	103, 7, 63, 46, 126, 125, 706, 130, 700]
static var _texture_paks: Dictionary = {}
static var _blood_refs: Dictionary = {}

static func initial_runtime() -> Dictionary:
	# Linux81604AE 00015:7583 clears the entire DWORD176, not just lanes177/179.
	# Gold44A300 ENG00005:657 independently clears the same DWORD.
	# Linux816B34C 00015:12884 clears496..748, including WORD695 and593;
	# 12887 clears252..335, including DWORD288. Gold constructor (ENG00010:
	# 38237-38242) independently clears the same ranges (FC + final byte748).
	# 701/705/709 are separate explicit writes (Linux12864-12866; Gold38212-15).
	# 924 is constructed as an empty dependent vector (Linux12867-12869;
	# Gold38213/38216/38217). Runtime already owns owner_ref593/dialogue581.
	# These anchors are CONSTRUCTOR values, not proof of the loaded hero anchors.
	return {"flags176": 0, "flags695": 0, "field288": 0,
		"field92": 0, "action96": 0, "action104": 0.0, "action108": 0,
		"recovery701": 0, "recovery705": 0, "recovery709": 0}

static func offline_context() -> Dictionary:
	# Linux cUI_Character::executeAction(SINGLE_GO) explicitly clears hardcore
	# byte8906CDC (00039:864-870); offline startup repeats it (00040:2178-81).
	# Call ONLY on that admitted new-game route. Restores retain their own gate.
	return {"hero_recovery_blocked": false}

static func hero_runtime_fields(c7: PackedByteArray) -> Dictionary:
	# Reuse the already mounted hero C7 bytes, never reopen a guessed template.
	# Hero.O_NATIVE_CLASS=511: vf08 writes marker at263, two84-byte blocks,
	# 19x4 worn references, then the raw253-byte block496..748. Linux00016:
	# 755-777/799-806; independently GoldENG00010:52552-52567.
	if c7.size() < Sacred.Hero.O_CA_LIST or c7.decode_u32(16) != Sacred.Hero.OBJECT_MARKER \
			or c7.decode_u32(263) != Sacred.Hero.CREATURE_MARKER:
		return _error("corpse hero operands require the actual complete native C7 framing")
	var block: int = Sacred.Hero.O_NATIVE_CLASS
	var flags695 := int(c7.decode_u16(block + 695 - 496))
	# cObject3D vf08 starts at71. Source00015:11802-11816 serializes
	# 24+12+60+4 bytes before DWORD176, so its file offset is171.
	# Actual load sets bit4 unless flags20&0x800000 (11873-11881).
	var flags176 := int(c7.decode_u32(171))
	flags176 = flags176 & ~4 if (c7.decode_u32(34) & 0x800000) != 0 else flags176 | 4
	# After raw253 and173-byte blocks and DWORD1384 comes WORD1388 (941).
	var choice := int(c7.decode_u16(block + 253 + 173 + 4))
	if choice < 0 or choice > 5:
		return _error("loaded hero corpse constructor choice1388 is outside rand%6")
	# Combat vf08: 22-byte arts, 38-byte additional descriptors, then active
	# effect vector274. Source821F2F6 00017:7163-7187 serializes each native
	# 32-byte effect as28 bytes (four args are WORDs); id+28 is serialized+24.
	var cursor := Sacred.Hero.O_CA_LIST + int(c7.decode_u16(Sacred.Hero.O_CA)) * 22
	if cursor + 2 > c7.size():
		return _error("hero corpse C7 art vector exceeds its owned stream")
	var descriptors := int(c7.decode_u16(cursor))
	cursor += 2 + descriptors * 38
	if cursor + 2 > c7.size():
		return _error("hero corpse C7 additional descriptor vector exceeds its owned stream")
	var count := int(c7.decode_u16(cursor))
	cursor += 2
	if cursor + count * 28 + 4 > c7.size():
		return _error("hero corpse C7 active-effect vector exceeds its owned stream")
	var effects: Array[Dictionary] = []
	for index in count:
		var offset := cursor + index * 28
		effects.append({"field0": int(c7.decode_u32(offset)),
			"arg4": int(c7.decode_u32(offset + 4)),
			"arguments": PackedInt32Array([c7.decode_u16(offset + 8), c7.decode_u16(offset + 10),
				c7.decode_u16(offset + 12), c7.decode_u16(offset + 14)]),
			"value20": c7.decode_float(offset + 16), "value24": c7.decode_float(offset + 20),
			"id": int(c7.decode_u32(offset + 24))})
	cursor += count * 28
	# cCreature vf08 immediately follows combat serialization with DWORD count
	# and9-byte records924 (00016:777-781), not a fabricated empty ally list.
	var dependent_count := int(c7.decode_u32(cursor))
	cursor += 4
	if cursor + dependent_count * 9 > c7.size():
		return _error("hero corpse C7 dependent vector exceeds its owned stream")
	var dependents := PackedInt32Array()
	for index in dependent_count:
		dependents.append(c7.decode_u32(cursor + index * 9))
	return {"flags176": flags176, "flags177": (flags176 >> 8) & 0xff,
		"flags179": (flags176 >> 24) & 0xff, "flags695": flags695,
		"flags696": (flags695 >> 8) & 0xff, "field288": int(c7.decode_u32(267 + 288 - 252)),
		"dialogue581": int(c7.decode_s32(block + 581 - 496)),
		"owner_ref": int(c7.decode_s32(block + 593 - 496)),
		"constructor_choice1388": choice, "recovery_anchors_owned": true,
		"recovery701": int(c7.decode_s32(block + 701 - 496)),
		"recovery705": int(c7.decode_s32(block + 705 - 496)),
		"recovery709": int(c7[block + 709 - 496]),
		"penalty1006": int(c7.decode_u32(Sacred.Hero.O_GOLD)),
		"effects": effects, "relations924": dependents}

static func mounted_settings(install: String) -> Dictionary:
	var path := Sacred.Pak.resolve(install.path_join("settings.cfg"))
	var settings := Settings.new(path)
	if not settings.found:
		return _error("native corpse requires the actual mounted settings.cfg: " + path)
	var detail := settings.native_corpse_detail()
	if detail.has("error"):
		return detail
	return {"blood_enabled": settings.native_blood_enabled(),
		"corpse_detail": int(detail["corpse_detail"])}

static func context(session: GameSession, actor: ActorState) -> Dictionary:
	if session == null or actor == null or session.registry == null:
		return _error("native corpse metadata requires the live session/actor registry")
	if session._native_items == null or session._native_creatures == null:
		return _error("native corpse metadata requires the mounted normalized Items/CIF readers")
	if actor.native_type not in BODY_TYPES or actor.native_motion == null:
		return _error("native corpse metadata is outside the mounted hero1/313/308 family")
	var runtime := actor.native_runtime
	for key: String in ["flags176", "flags500", "flags512", "flags695", "field288",
			"dialogue581", "owner_ref", "constructor_choice1388"]:
		if not runtime.get(key) is int:
			return _error("native corpse requires actual runtime field " + key)
	if not _number(runtime.get("multiplier713")) or float(runtime["multiplier713"]) <= 0.0:
		return _error("native corpse requires actual actor multiplier713")
	if not actor.native_profile.get("hp_max") is int:
		return _error("native corpse install1228 requires actual derived maximum HP at combat block936+292")
	if session.ambient == null or not session.ambient.has_method("draw"):
		return _error("native corpse requires the session's single ambient RNG/clock owner")
	var kind: int = session._native_items.native_definition_kind(actor.native_type)
	var blood_kind: int = session._native_items.native_blood_kind127(actor.native_type)
	if kind < 0 or blood_kind < 0:
		return _error("native corpse requires a complete normalized definition kind/blood byte127")
	var row: int = session._native_items.creature_row_of(actor.native_type)
	if row <= 0 or session._native_creatures.id_at_row(row) != actor.native_type:
		return _error("native corpse category8136E42 requires the actual normalized CIF row")
	# 8136E42 is CIF class+4==5, NOT definition kind==5. 8138528 exemption
	# is this class, blood byte127 in3/4, or the explicit type set (00014:9403-64).
	var category5: bool = session._native_creatures.class_of(actor.native_type) == 5
	var nearby := _nearby869(session, actor)
	if nearby.has("error"):
		return nearby
	var effect := _effect25(actor)
	if effect.has("error"):
		return effect
	var callback_present := false
	for callback: Dictionary in session.native_callbacks:
		if int(callback["actor_id"]) == actor.id and int(callback["source_ref"]) == actor.native_reference:
			callback_present = true
	var dialogue := _dialogue_present(session, actor)
	if dialogue.has("error"):
		return dialogue
	var out := {"source_id": actor.id, "source_reference": actor.native_reference,
		"source_body": actor.native_type, "source_model_entry": actor.native_motion.model_entry,
		"flags20": actor.native_flags, "flags176": int(runtime["flags176"]),
		"flags500": int(runtime["flags500"]), "flags512": int(runtime["flags512"]),
		"flags695": int(runtime["flags695"]), "field288": int(runtime["field288"]),
		"install1228": int(actor.native_profile["hp_max"]),
		"current_life": actor.hp,
		"relation581": int(runtime["dialogue581"]), "relation593": int(runtime["owner_ref"]),
		"body_effect1388": int(runtime["constructor_choice1388"]),
		"multiplier713": float(runtime["multiplier713"]), "motion": actor.native_motion,
		"draw": Callable(session.ambient, "draw"), "source_time": float(session.ambient.clock_ms) * 0.001,
		"hero_id": session.player_id, "corpse_detail": int(session.ambient.detail_level),
		"category5": category5, "nearby869": bool(nearby["nearby869"]),
		"callback_present": callback_present, "dialogue_present": bool(dialogue["present"]),
		"effect25": bool(effect["present"]), "definition_kind": kind, "blood_kind127": blood_kind,
		"generation_exempt": category5 or blood_kind in [3, 4] or actor.native_type in EXEMPT_TYPES}
	# The authoritative persisted clock is milliseconds; primary818AA4E stores
	# source seconds to f32+260 (00015:24147). Source83D0214 publishes seconds
	# as performancecounter/frequency (00024:4593-4606), not statistics duration.
	#819AE0E's slot1 is actor1228/combat936+292, the maximum HP computed
	#by81F4FFA and ActorStats. It is not another capacity field or live HP.
	if not category5 and (int(runtime["flags695"]) & 8) == 0:
		var source := session.native_source_context
		if not source.get("blood_enabled") is bool:
			return _error("native corpse requires mounted/restored VIOLENCE admission809CA66 blood_enabled")
		out["blood_enabled"] = bool(source["blood_enabled"])
		if out["blood_enabled"] and kind in [2, 3, 32] and blood_kind not in [3, 4]:
			var textures := blood_texture_references(session.install, blood_kind)
			if textures.has("error"):
				return textures
			out["blood_texture_refs"] = textures["references"]
	if actor.id == session.player_id:
		var recovery := _hero_recovery(session, actor, out)
		if recovery.has("error"):
			return recovery
		out.merge(recovery)
	return out

static func blood_texture_references(install: String, blood_kind: int) -> Dictionary:
	# Linux8137468 00014:8732-8779; independently Gold4271E0
	# ENG00003:4023-4073 and RUS00003:3579-3629: six names by byte127.
	# 83C3106 (Linux00023:4258-4296) appends each pak's descriptor ordinals;
	# 83C284E:4110-4123 inserts those ordinals into the name hash backwards;
	# 83C3FDE->83CBE7C returns that ordinal, NOT the name-hash bucket.
	if blood_kind not in [0, 1, 2]:
		return _error("reached blood helper8137468 has no initialized six-reference family for byte127=%d" % blood_kind)
	var key := install + ":" + str(blood_kind)
	if _blood_refs.has(key):
		return {"references": _blood_refs[key]}
	if not _texture_paks.has(install):
		_texture_paks[install] = Sacred.Pak.new(install.path_join("pak/texture.pak"))
	var pak: Sacred.Pak = _texture_paks[install]
	var suffix := "" if blood_kind == 0 else "_G" if blood_kind == 1 else "_B"
	var references: Array[int] = []
	for index in range(1, 7):
		var name := "FX_BLOOD%02d%s.TGA" % [index, suffix]
		var reference: int = Sacred.TextureFormat.find_model_texture(pak, name)
		if reference < 0:
			return _error("native corpse texture8137468 is not mounted: " + name)
		references.append(reference)
	_blood_refs[key] = references
	return {"references": references}

static func _nearby869(session: GameSession, actor: ActorState) -> Dictionary:
	if actor.native_corpse.requested:
		if not actor.native_runtime.get("corpse_nearby869") is bool:
			return _error("retained corpse lacks its sampled primary-entry nearby869 result")
		return {"nearby869": actor.native_runtime["corpse_nearby869"]}
	if not actor.native_movement.positioned:
		return _error("primary death nearby869 requires the actual registered source position")
	# 811809A 00013:10726-10732 queries the full object-manager population,
	# not only actors. The population owner supplies either actual spatial rows
	# or a query-specific complete source census; there is no fake empty roster.
	var result: Dictionary = Population.nearby869(actor, session.registry,
		session.native_source_context, session._native_items)
	if result.has("error"):
		return result
	if result.get("ok") != true or not result.get("nearby") is bool:
		return _error("primary death811809A population lacks its qualified nearby869 result")
	return {"nearby869": result["nearby"]}

static func _effect25(actor: ActorState) -> Dictionary:
	# 821AE4E (Linux00017:5444-5454) searches the owned active-effect vector
	# for id25; reuse the session's native effect records, never infer from HP.
	if not actor.native_runtime.get("effects") is Array:
		return _error("corpse effect25 requires the actual native active-effect vector")
	for raw: Variant in actor.native_runtime["effects"]:
		if not raw is Dictionary or not raw.get("id") is int:
			return _error("corpse effect25 active-effect record lacks its actual id")
		if int(raw["id"]) == 25:
			return {"present": true}
	return {"present": false}

static func _dialogue_present(session: GameSession, actor: ActorState) -> Dictionary:
	if int(actor.native_runtime["dialogue581"]) <= 0:
		return {"present": false} # Source00015:26358 only queries positive581.
	if session.quest_log == null or session.dialogue_runtime == null:
		return _error("positive corpse dialogue581 requires the live dialogue registry82A8D7C")
	var entry: Dictionary = session.quest_log.entry(session.quest_log.handle_for_actor(actor.id))
	return {"present": not entry.is_empty() and int(entry["dialogue"]) == int(actor.native_runtime["dialogue581"])}

static func _hero_recovery(session: GameSession, actor: ActorState, current: Dictionary) -> Dictionary:
	var out := {"capacity1": int(actor.native_profile["hp_max"]), "difficulty": int(session.ambient.difficulty)}
	var source := session.native_source_context
	if source.get("hero_recovery_blocked") is bool:
		out["hero_recovery_blocked"] = source["hero_recovery_blocked"]
	if actor.native_runtime.get("recovery_anchors_owned") == true:
		for key: String in ["recovery701", "recovery705", "recovery709"]:
			if actor.native_runtime.get(key) is int:
				out[key] = actor.native_runtime[key]
	# Constructor-zero recovery fields are not loaded hero anchors. An explicit
	# authoritative source record may supply those fields and penalty1006.
	var recovery: Variant = source.get("hero_recovery")
	if recovery is Dictionary:
		for key: String in ["recovery701", "recovery705", "recovery709", "penalty1006"]:
			if recovery.get(key) is int:
				out[key] = recovery[key]
	# Actor1006 is combat block936+70: Hero.O_GOLD, NOT experience+12.
	# Source818A60C applies its deduction through gold updater82165EC.
	#818A60C ->821AE84 removes effects23/30/31, then820E04C recomputes
	#slot1 before writing slots2/0. This capacity is only the source request;
	#GameSession owns that recomputation and the once-only recovery commit.
	# The session's live currency owner supersedes the initial template value.
	out["penalty1006"] = session.hero_gold
	var dependents: Variant = actor.native_runtime.get("relations924")
	if dependents is Array or dependents is PackedInt32Array or dependents is PackedInt64Array:
		out["recovery_dependents"] = Array(dependents)
	if actor.native_corpse.requested and actor.native_corpse.secondary_substate == 2:
		var now := PackedFloat32Array([float(current["source_time"])])[0]
		var elapsed := PackedFloat32Array([now - actor.native_corpse.death_time])[0]
		var detail: int = 1 if (int(current["flags512"]) & 0x40) != 0 else int(current["corpse_detail"])
		var deadline := 20.0 if detail == 2 else 5.0 if detail == 1 else 2.0
		if elapsed > deadline or elapsed < -1.0:
			if not out.has("hero_recovery_blocked"):
				return _error("reached hero recovery requires actual global8906CDC; no default recovery gate")
			if not out["hero_recovery_blocked"]:
				for key: String in ["recovery701", "recovery705", "recovery709", "penalty1006", "recovery_dependents"]:
					if not out.has(key):
						return _error("reached hero recovery requires loaded source " + key + "; constructor/currentposition fallback is forbidden")
	return out

static func _number(value: Variant) -> bool:
	return value is int or value is float and is_finite(value)

static func _error(reason: String) -> Dictionary:
	return {"error": reason}
