class_name ActorStats
extends RefCounted
## Derived actor statistics transcribed from retail, one formula at a time,
## each landing only with a live witness. NOTHING mutates here: pure
## functions over the block fields retail reads, named by OFFSET until the
## attribute-order join lands (the creature initializer's two attribute
## orders differ — naming them now would encode a guess).
##
## Sources (research/engine/combat-formulas.md, findings 1286-1290):
##   max_hp  LGP sub_81F4FFA (called from CalcResults 0x820E04C), base
##           arithmetic corroborated in ENG 0x5658F0 / RUS 0x565BA0, and
##           reached live: the new-game Seraphim (22,22,22,22,1) -> 119.
##   ambient_profile uses the recovered ordinary class-6 creator/level
##           binding: raw eight skill slots, live attribute growth and the
##           source HP_s/w curve followed by owned ProzHP difficulty factor.

## HP power constant from 0x81F4FFA (and identical in ENG/RUS).
const HP_EXP_STEP := 0.0039963233
const HP_RATIO := 0.3225806451612903   ## 10/31 as a double
const TRIPLED_BOSS_LIFE_TYPES := [53, 137, 701]


## Max HP from the combat block's base pair (b74/b80), the live pair
## (a16/a22), and the level. Inputs are BLOCK OFFSETS, not named
## attributes. Returns -1 for a degenerate base (retail's own x87 would
## divide by zero; the port refuses rather than inventing a stat).
static func max_hp(b0: int, b1: int, live0: int, live1: int, level: int) -> int:
	var base := b1 + b0 * (level - 1) / 10 + b1 * (level - 1) / 10 + b0
	if base <= 0:
		return -1
	var span := 60 - b0 - b1
	if span < 0:
		span = 0
	var exponent := float(span) * HP_EXP_STEP + 1.5
	# Retail computes ((a0+a1)/base) * base^exponent in x87 and truncates
	# once, at the final int store — one truncation, here.
	var value := (float(live0 + live1) / float(base)) * pow(float(base), exponent) * HP_RATIO
	return int(value)

## Ordinary equipment-empty ambient life; flags and innate modifiers are separate.
## LGP 81F4118/81F4FFA and ENG/RUS 5658F0/565BA0 are not rabbit-only.
static func ambient_profile(creatures: RefCounted, type: int, level: int,
		balance: RefCounted, difficulty: int, pre_skill_life: bool = false) -> Dictionary:
	if level < 0 or level > 65535 or creatures == null or not creatures.has(type) \
			or creatures.class_of(type) <= 0:
		return {"error": "ambient life requires a defined source creature class"}
	var base: PackedInt32Array = creatures.base_all(type)
	var slots: PackedInt32Array = creatures.source_skill_slots(type)
	if base.size() != 6 or slots.size() != 8:
		return {"error": "ambient HP skill/base branch is unavailable"}
	var live := PackedInt32Array()
	for attribute: int in base:
		var growth := _signed16(attribute * (level - 1))
		live.append((attribute + growth / 10) & 0xffff)
	var enabled := 0 if level <= 2 else (1 if level <= 6 else (2 if level <= 20 else (3 if level <= 35 else 8)))
	var skills: Array[Dictionary] = []
	for slot in 8:
		if slots[slot] != 0:
			skills.append({"id": int(slots[slot]), "level": (level / 3) & 0xff if slot < enabled else 0})
	var maximum := max_hp(base[0], base[3], live[0], live[3], level)
	if maximum <= 0:
		return {"error": "ambient source base maximum life is degenerate"}
	if not pre_skill_life:
		var life_slot := slots.find(10)
		if life_slot >= 0 and life_slot < enabled:
			maximum = _life_with_skill(maximum, (level / 3) & 0xff, balance)
			if maximum < 0:
				return {"error": "ambient life requires owned skill10 HP triplet"}
	var points: Array[Vector2] = []
	for i in 5:
		var threshold: float = balance.f32(740 + i * 8, NAN)
		var weight: float = balance.f32(744 + i * 8, NAN)
		if not is_finite(threshold) or not is_finite(weight):
			return {"error": "ambient life requires owned HP_s/w balance curve"}
		points.append(Vector2(threshold, weight))
	for i in 4:
		if points[i + 1].x == points[i].x:
			return {"error": "ambient source HP curve has a zero interval"}
	var interval := 3
	for i in 3:
		if float(level) >= points[i].x and float(level) <= points[i + 1].x:
			interval = i
			break
	var span := points[interval + 1].x - points[interval].x
	var proz: float = balance.f32(1836 + (difficulty - 1 if difficulty in [1, 2, 3, 4] else 5) * 4, NAN)
	if span == 0.0 or not is_finite(proz):
		return {"error": "ambient life balance interpolation is undefined"}
	# Native deliberately does not subtract the interval's starting threshold.
	var curve := _float32(float(level) * ((points[interval + 1].y - points[interval].y) / span) + points[interval].y)
	maximum = int(float(maximum) * _float32(curve * proz))
	if maximum <= 0:
		return {"error": "ambient source maximum life is not positive"}
	return {"hp_max": maximum, "attributes": live, "skills": skills}


## Ordinary unmounted actors' signed16 percentage fields. These are not
## attack/defence ratings or cells per second. Class-4 HorseData is separate.
## LGP CalcResults +60/+62/+64; item slots +58/+74/+106, ENG/RUS agree.
static func apply_instance_percentages(percentages: Vector3i,
		attributes: PackedInt32Array, actor_type: int, block: PackedByteArray) -> Dictionary:
	if block.size() != 130 or attributes.size() != 6:
		return {"error": "percentage calculation requires a complete native item block and six attributes"}
	var out := percentages
	var armour_changes: Array[int] = []
	for slot in 8:
		var eligibility := block.decode_u16(58 + slot * 2)
		if not _instance_bonus_admitted(eligibility, actor_type):
			continue
		var descriptor := block.decode_u32(74 + slot * 4)
		var id := descriptor & 0xffff
		var selector := (descriptor >> 16) & 0xff
		var amount := float(block.decode_s16(106 + slot * 2))
		# Native selectors use STK, GES, RES, REPHY, REMAG, CHARISMA.
		if selector >= 1 and selector <= 6:
			var attribute_index: int = [0, 2, 1, 3, 4, 5][selector - 1]
			amount *= float(attributes[attribute_index]) * 0.009999999776482582
		amount = _float32(amount)
		match id:
			811:
				out.x = _signed16(int(float(out.x) + amount))
			812:
				out.z = _signed16(int(float(out.z) + amount))
			610, 849:
				armour_changes.append(_signed16(int(amount)))
	return {"percentages": out, "armour_changes": armour_changes}


static func _instance_bonus_admitted(eligibility: int, actor_type: int) -> bool:
	var owner_condition := eligibility & 0xff
	if owner_condition != 0 and owner_condition != 13:
		return false
	var class_mask := (eligibility >> 8) & 0xf
	if class_mask >= 1 and class_mask <= 5:
		return actor_type == class_mask
	if class_mask == 6:
		return actor_type == 6 or actor_type == 7
	return true


static func _signed16(value: int) -> int:
	return ((value + 32768) & 0xffff) - 32768


static func _float32(value: float) -> float:
	return PackedFloat32Array([value])[0]


## CreateNPC tag 0x90 supplies the selector byte; cCreature query13 maps zero to key 1.
static func authored_horse_movement(balance: RefCounted, tags: Array) -> Dictionary:
	var selector := 0
	for arg: Variant in tags:
		if not arg is Array or arg.is_empty() or not arg[0] is int:
			return {"error": "authored HorseData argument framing is malformed"}
		if arg[0] == 0x90:
			if arg.size() != 2 or not arg[1] is int or arg[1] < 0 or arg[1] > 255:
				return {"error": "authored HorseData selector is not an unsigned byte"}
			selector = int(arg[1])
	var profile := maxi(selector, 1)
	var row: Dictionary = balance.horse_profile(profile)
	if row.has("error"):
		return row
	return {"profile": profile, "movement": _signed16(row["values"][0])}


## Native movement attenuation uses an actual instance's requirement and
## the first matching wpmod fixed[6], not a definition-average item roll.
static func movement_attenuation(level: int, armour_skill: int,
		requirement: int, penalty: int) -> float:
	if requirement == 0 or level + armour_skill >= requirement \
			or penalty < 1 or penalty > 999:
		return 1.0
	var ratio := float(level + armour_skill + 9) / float(requirement + 9)
	return 1.0 - float(penalty) * (1.0 - ratio * ratio) * 0.01


## Equipment arrives in native worn-slot order. Each actual inline block
## precedes only its enabled socket blocks. Skill/effect absence is an input,
## never inferred from a missing item payload. No effects exist in this owner.
static func movement_percentages(actor_type: int, attributes: PackedInt32Array,
		skills: Array[Dictionary], level: int, equipped: Array[Dictionary],
		armour_curve: Vector3, actor_flags: int = 0,
		increased_limit: bool = false) -> Dictionary:
	if actor_type <= 0 or level < 0 or attributes.size() != 6 \
			or not armour_curve.is_finite() or armour_curve.y <= 0.0:
		return {"error": "invalid ordinary actor percentage inputs"}
	var permanent_armour := 0
	var has_armour := false
	for skill in skills:
		if int(skill.get("id", 0)) == 11:
			permanent_armour = int(skill.get("level", 0))
			has_armour = true
			break
	var temporary_armour := 0
	var percentages := Vector3i(100, 100, 120) if actor_type == 5 \
			else Vector3i(140, 120, 130)
	var attenuation := 1.0
	for item in equipped:
		var inline: Variant = item.get("native_inline")
		var modifiers: Variant = item.get("native_modifiers")
		if not inline is PackedByteArray or inline.size() != 130 \
				or not modifiers is Array:
			return {"error": "equipped instance has unknown or malformed native statistics"}
		var blocks: Array[PackedByteArray] = [inline]
		for socket in modifiers.size():
			if not modifiers[socket] is PackedByteArray or modifiers[socket].size() != 130:
				return {"error": "equipped socket has malformed native statistics"}
			if socket < 8 and inline[12 + socket] >= 1 and inline[12 + socket] <= 4:
				blocks.append(modifiers[socket])
		for block in blocks:
			var family := int(item.get("category", -1))
			if family in [6, 13, 17, 18, 19, 21, 22, 23, 24, 25]:
				if not item.get("movement_penalty") is int:
					return {"error": "equipped armour lacks its native movement penalty lookup"}
				attenuation = minf(attenuation, _float32(movement_attenuation(level,
					mini(255, permanent_armour + temporary_armour), int(block[25]),
					int(item["movement_penalty"]))))
			var applied := apply_instance_percentages(percentages, attributes, actor_type, block)
			if applied.has("error"):
				return applied
			percentages = applied["percentages"]
			if has_armour:
				for bonus: int in applied["armour_changes"]:
					temporary_armour = clampi(temporary_armour + bonus, 0, 255)
	var armour_skill := mini(255, permanent_armour + temporary_armour)
	if has_armour:
		percentages.z = _signed16(int(float(percentages.z) + Combat.skill_rating(
			armour_curve.x, float(armour_skill), armour_curve.y, armour_curve.z)))
	if attenuation < 1.0:
		percentages.z = _signed16(int(float(percentages.z) * attenuation))
	if (actor_flags & 0x2000) != 0:
		percentages -= Vector3i(15, 15, 15)
		percentages = Vector3i(_signed16(percentages.x), _signed16(percentages.y), _signed16(percentages.z))
	var upper := 260 if increased_limit else 220
	if percentages.z > 220:
		percentages.z = upper
	percentages.x = mini(percentages.x, upper)
	percentages.y = mini(percentages.y, upper)
	var lower := 80 if actor_type == 5 else 100
	percentages = Vector3i(maxi(percentages.x, lower), maxi(percentages.y, lower),
		maxi(percentages.z, lower))
	return {"attack": percentages.x, "defence": percentages.y,
		"movement": percentages.z, "armour_skill": armour_skill}


## Bounded ordinary CalcResults (LGP 820E04C), not the ambient admission.
## Runtime fields are native state, not permissions to skip a source branch:
## reference, class, flags (+20), flags500, flags696, block_flags (+322),
## allocated (six bytes), effects (ordered {id,arg4,value20}), combat_arts,
## linked_ref, multiplayer, weapon_mode (81988EC), ranged (819BA46),
## second_hand (+472), life_owner_matches (81F4FFA's +57 guard).
## Heroes additionally supply owned base_attributes and permanent skills.
## Equipment is in native worn order, inline before enabled sockets.
## Enabled sockets additionally carry parallel native_modifier_set_ids and
## native_modifier_categories: those are descriptor metadata, not payload35.
## Native reference is creation-origin identity, NEVER an engine allocator id.
## Profile endpoints are 81F36D2..81F38FA getters; native_fields retain raw
## +118/+134 endpoints and +150/+166 multipliers for event construction.
static func is_daemon_mirror(type: int, runtime: Dictionary) -> bool:
	return type == 707 and runtime.get("source_offset") == 1700842 \
		and runtime.get("handle") == "res:Daemonin01" and runtime.get("origin") == "authored" \
		and runtime.get("class") == 0 and int(runtime.get("reference",0)) > 16


static func native_profile(creatures: RefCounted, type: int, level: int,
		balance: RefCounted, difficulty: int, equipped: Array[Dictionary],
		runtime: Dictionary, pre_special_boss_life: bool = false) -> Dictionary:
	var mirror := is_daemon_mirror(type,runtime)
	if creatures == null or balance == null or (not creatures.has(type) and not mirror) \
			or level < 1 or level > 65535 or difficulty < 0 or difficulty > 4:
		return {"error": "native profile requires owned source inputs and a valid level"}
	for key in ["reference", "class", "flags", "flags500", "flags696",
			"block_flags", "linked_ref", "weapon_mode"]:
		if not runtime.get(key) is int:
			return {"error": "native profile requires runtime %s" % key}
	for key in ["multiplayer", "ranged", "second_hand", "life_owner_matches"]:
		if not runtime.get(key) is bool:
			return {"error": "native profile requires runtime %s" % key}
	if int(runtime["flags"]) < 0 or int(runtime["flags"]) > 0xffffffff \
			or int(runtime["flags500"]) < 0 or int(runtime["flags500"]) > 0xffffffff \
			or int(runtime["flags696"]) < 0 or int(runtime["flags696"]) > 255 \
			or int(runtime["block_flags"]) < 0 or int(runtime["block_flags"]) > 65535:
		return {"error": "native runtime flag width is invalid"}
	if runtime["second_hand"] and not runtime.get("second_hand_subtype") is int:
		return {"error": "native secondary hand requires its realized subtype+5"}
	if not runtime.get("allocated") is PackedInt32Array \
			or runtime["allocated"].size() != 6 \
			or not runtime.get("effects") is Array \
			or not runtime.get("combat_arts") is Array:
		return {"error": "native profile requires allocated attributes and explicit effect/art lists"}
	for art: Variant in runtime["combat_arts"]:
		if not art is Dictionary or not art.get("id") is int:
			return {"error": "native combat-art identity metadata is malformed"}
	if runtime.has("selected_art"):
		if not runtime["selected_art"] is int:
			return {"error": "Selected art must be a learned integer identity."}
		var learned := false
		for art: Dictionary in runtime["combat_arts"]:
			learned = learned or int(art["id"]) == int(runtime["selected_art"])
		if not learned: return {"error": "Selected art is not learned by this hero."}
	var arts: Array = runtime["combat_arts"].duplicate(true)
	for art: Dictionary in arts:
		art["temp"] = 0
	var art_runtime := runtime.duplicate()
	art_runtime["combat_arts"] = arts
	var hero := int(runtime["reference"]) >= 1 and int(runtime["reference"]) <= 16
	var source_class: int = creatures.class_of(type)
	if (hero and source_class != 1) or int(runtime["reference"]) <= 0:
		return {"error": "native profile does not admit this source actor identity"}
	# provisional (parity-ledger): admit defined nonhero classes on the ordinary path.
	if not hero and source_class <= 0 and not mirror:
		return {"error": "native profile requires a defined source creature class"}
	if runtime["multiplayer"] or int(runtime["linked_ref"]) != 0 \
			or not runtime["life_owner_matches"]:
		return {"error": "native profile requires ordinary unlinked singleplayer life-owner branch"}
	# 822165A's null-CIF branch initializes these six attributes and no skills.
	var base: PackedInt32Array = PackedInt32Array([25,15,20,20,10,5]) if mirror else creatures.base_all(type)
	var ids: PackedInt32Array = PackedInt32Array([0,0,0,0,0,0,0,0]) if mirror else creatures.source_skill_slots(type)
	var permanent := PackedInt32Array()
	permanent.resize(8)
	if hero:
		if not runtime.get("base_attributes") is PackedInt32Array \
				or runtime["base_attributes"].size() != 6 or not runtime.get("skills") is Array:
			return {"error": "hero profile requires owned base attributes and permanent skills"}
		base = runtime["base_attributes"].duplicate()
		ids = PackedInt32Array()
		ids.resize(8)
		if runtime["skills"].size() > 8:
			return {"error": "hero has more than eight native skill slots"}
		for i in runtime["skills"].size():
			var skill: Variant = runtime["skills"][i]
			if not skill is Dictionary or not skill.get("id") is int \
					or not skill.get("level") is int \
					or int(skill["id"]) < 1 or int(skill["id"]) > 255 \
					or int(skill["level"]) < 0 or int(skill["level"]) > 255:
				return {"error": "hero permanent skill input is malformed"}
			ids[i] = skill["id"]
			permanent[i] = skill["level"]
	elif runtime.has("script_physical_regeneration"):
		var value: Variant = runtime["script_physical_regeneration"]
		if base.size() != 6 or not value is int or value < 0 or value > 100 \
				or runtime.get("origin") != "authored":
			return {"error": "native physical regeneration override lacks its authored base attribute"}
		base = base.duplicate()
		base[3] = value
	# 81F4118 enables zero nonhero permanent slots at levels1-2.
	# provisional (parity-ledger): use the recovered ordinary skill-slot law above level two.
	if not hero:
		var enabled := 0 if level <= 2 else (1 if level <= 6 else (2 if level <= 20 else (3 if level <= 35 else 8)))
		for slot in enabled:
			permanent[slot] = (level / 3) & 0xff
	if base.size() != 6 or ids.size() != 8:
		return {"error": "native profile lacks complete base/skill metadata"}
	var allocated: PackedInt32Array = runtime["allocated"]
	var live := PackedInt32Array()
	for i in 6:
		if base[i] < 0 or base[i] > 65535 or allocated[i] < 0 or allocated[i] > 255:
			return {"error": "native base/allocated attribute width is invalid"}
		live.append((base[i] + _signed16(base[i] * (level - 1)) / 10 + allocated[i]) & 0xffff)
	var difficulty_hostile := false
	if difficulty in [3, 4]:
		if not runtime.get("hostile_to_current_hero") is bool:
			return {"error": "native difficulty3/4 requires current-hero hostility"}
		difficulty_hostile = runtime["hostile_to_current_hero"]
		if difficulty_hostile:
			base[3] = base[3] * 2 if difficulty == 4 else int(float(base[3]) * 1.5)
			live[3] = (base[3] + _signed16(base[3] * (level - 1)) / 10) & 0xffff
	var initial_live := live.duplicate()
	var delta := PackedInt32Array([0, 0, 0, 0, 0, 0])
	var temporary := PackedInt32Array([0, 0, 0, 0, 0, 0, 0, 0])
	var f: Dictionary = {}
	for offset in range(102, 230, 4):
		f[offset] = 0.0
	f[90] = 0.0
	f[94] = 0.0
	for offset in [198, 202, 206, 210, 230, 234, 238, 242]:
		f[offset] = 1.0
	var percentages := Vector3i(140, 120, 130)
	if difficulty_hostile:
		percentages.x = 200 if difficulty == 4 else 170
		percentages.z = 190 if difficulty == 4 else 160
	var attenuation := 1.0
	var weapon_requirement := 0
	var other_requirement := 0
	var dominant := PackedInt32Array([0, 0, 0, 0])
	var blocks: Array[PackedByteArray] = []
	var subtypes: Array[int] = []
	var query_enabled := false
	var unarmed: bool = int(runtime["weapon_mode"]) == 0 and not runtime["second_hand"]
	for item in equipped:
		var inline: Variant = item.get("native_inline")
		var modifiers: Variant = item.get("native_modifiers")
		if not inline is PackedByteArray or inline.size() != 130 or not modifiers is Array \
				or not item.get("category") is int or not item.get("set_id") is int:
			return {"error": "equipped item requires category/set_id, realized130-byte inline and sockets"}
		var category := int(item["category"])
		if int(item["set_id"]) != 0:
			return {"error": "native set-item branch requires its owned set composition"}
		if category == 5:
			subtypes.append(int(inline[5]))
		var item_blocks: Array[PackedByteArray] = [inline]
		var item_categories: Array[int] = [category]
		for socket in modifiers.size():
			if not modifiers[socket] is PackedByteArray or modifiers[socket].size() != 130:
				return {"error": "equipped modifier is not a complete native block"}
			if socket >= 8:
				return {"error": "equipped modifier exceeds native socket framing"}
			if inline[12 + socket] >= 1 and inline[12 + socket] <= 4:
				var socket_sets: Variant = item.get("native_modifier_set_ids")
				if not socket_sets is PackedInt32Array or socket_sets.size() != modifiers.size():
					return {"error": "enabled socket requires normalized descriptor set_id metadata"}
				if socket_sets[socket] != 0:
					return {"error": "native socket set branch requires owned set composition"}
				var socket_categories: Variant = item.get("native_modifier_categories")
				if not socket_categories is PackedInt32Array or socket_categories.size() != modifiers.size():
					return {"error": "enabled socket requires source category metadata"}
				item_categories.append(socket_categories[socket])
				item_blocks.append(modifiers[socket])
		for block_index in item_blocks.size():
			var block := item_blocks[block_index]
			var block_category := item_categories[block_index]
			blocks.append(block)
			if block_category in [5, 27]:
				weapon_requirement = maxi(weapon_requirement, block[25])
			elif block_category in [6, 13, 17, 18, 19, 21, 22, 23, 24, 25]:
				if not item.get("movement_penalty") is int:
					return {"error": "equipped armour requires source wpmod movement penalty"}
				attenuation = minf(attenuation, _float32(movement_attenuation(level,
					_native_skill(ids, permanent, temporary, 11), block[25], item["movement_penalty"])))
			else:
				for slot in 4:
					if (block.decode_u16(58 + slot * 2) & 0x2000) != 0:
						other_requirement = maxi(other_requirement, block[25])
			if block_index == 0:
				for channel in 4:
					if not unarmed or category != 5:
						_native_add(f, 118 + channel * 4, block.decode_s16(36 + channel * 2))
						_native_add(f, 134 + channel * 4, block.decode_s16(28 + channel * 2))
					_native_add(f, 102 + channel * 4, block.decode_s16(50 + channel * 2))
				_native_add(f, 90, float(block.decode_s16(44)) * 100.0 * 0.0099999998)
				_native_add(f, 94, float(block.decode_s16(46)) * 100.0 * 0.0099999998)
				for start in [36, 50]:
					for channel in 4:
						var value := block.decode_s16(start + channel * 2)
						var largest := value != 0
						for other in 4:
							if other != channel and value <= block.decode_s16(start + other * 2):
								largest = false
						if largest:
							dominant[channel] = (dominant[channel] + 1) & 0xff
			for slot in 8:
				var eligibility := block.decode_u16(58 + slot * 2)
				if (eligibility & 0xff) not in [0, 13] \
						or not _instance_bonus_admitted(eligibility, type):
					continue
				var descriptor := block.decode_u32(74 + slot * 4)
				var id := descriptor & 0xffff
				var amount := _native_bonus_amount(block, slot, initial_live)
				if id >= 801 and id <= 804:
					if _signed16(eligibility) >= 0:
						_native_add(f, 118 + (id - 801) * 4, amount)
						_native_add(f, 134 + (id - 801) * 4, amount)
					else:
						_native_add(f, 102 + (id - 801) * 4, amount)
				elif id >= 805 and id <= 808:
					var offset := 214 + (id - 805) * 4
					if _signed16(eligibility) >= 0:
						offset = (166 if (eligibility & 0x4000) != 0 else (
							182 if (eligibility & 0x2000) != 0 else 150)) + (id - 805) * 4
					_native_add(f, offset, amount * 0.0099999998)
				elif id in [809, 810, 813, 814]:
					_native_add(f, {809: 230, 810: 234, 813: 238, 814: 242}[id], amount * 0.0099999998)
				elif id == 811:
					percentages.x = _signed16(int(float(percentages.x) + amount))
				elif id == 812:
					percentages.z = _signed16(int(float(percentages.z) + amount))
				elif id >= 815 and id <= 820:
					var index: int = [0, 2, 1, 3, 4, 5][id - 815]
					delta[index] = int(float(delta[index]) + amount)
				elif id == 847:
					for channel in 4:
						_native_add(f, 214 + channel * 4, amount * 0.0099999998)
				elif id == 848:
					_native_add(f, 230, amount * 0.0099999998)
					_native_add(f, 234, amount * 0.0099999998)
				elif id == 849:
					for skill_slot in 8:
						temporary[skill_slot] = clampi(temporary[skill_slot] + _signed16(int(amount)), 0, 255)
				elif id == 860:
					for channel in 4:
						_native_add(f, 150 + channel * 4, amount * 0.0099999998)
				elif id >= 600 and id <= 798:
					for skill_slot in 8:
						if ids[skill_slot] == id - 599:
							temporary[skill_slot] = clampi(temporary[skill_slot] + _signed16(int(amount)), 0, 255)
							break
				elif id in [844, 845] or (id != 0 and (id < 200 or id >= 1000)):
					var art_error := preload("res://world/art_profile.gd").bonus(arts, id, int(amount), type)
					if not art_error.is_empty():
						return {"error": art_error}
				elif id in [850, 851]:
					# Camera-only bonuses do not alter these combat fields.
					pass
				elif id in [840, 841, 842, 843, 846, 852, 853, 854, 855, 856,
						857, 858, 859, 861, 862, 863, 865, 866, 867, 869]:
					query_enabled = true
				elif id == 868:
					pass # Default CalcResults case; query gate is not set by this id.
				elif id != 0:
					return {"error": "native item bonus %d requires an admitted source branch" % id}
	for i in 6:
		delta[i] = maxi(delta[i], -live[i])
		live[i] = (live[i] + delta[i]) & 0xffff
	_native_add(f, 90, (float(live[0]) * 50.0 + float(live[2]) * 50.0) * 0.0099999998)
	_native_add(f, 94, (float(live[0]) * 20.0 + float(live[2]) * 80.0) * 0.0099999998)
	for offset in range(16, 68, 4):
		var owned: float = balance.f32(offset, NAN)
		if not is_finite(owned) or (offset != 32 and owned == 0.0):
			return {"error": "native profile lacks nondegenerate owned balance field %d" % offset}
	var mitigation_attributes := [live[1] + live[3], live[2], live[4], live[5] + live[1]]
	for channel in 4:
		_native_add(f, 102 + channel * 4, float(mitigation_attributes[channel]) / balance.f32(16 + channel * 4))
	var kernel: float = (156.0 - balance.f32(32)) * float(level) * 0.0064102565 + balance.f32(32) + 9.0
	var ranged: bool = runtime["ranged"]
	_native_add(f, 166, (float(allocated[2] if ranged else allocated[0])
		+ float(base[2] if ranged else base[0]) * kernel * 0.1) / balance.f32(36))
	_native_add(f, 170, (float(allocated[0] * 2 + allocated[2] * 2)
		+ float(base[0] + base[2]) * kernel * 0.1) / balance.f32(40))
	_native_add(f, 174, (float(allocated[4]) + float(base[4]) * kernel * 0.1) * _float32(1.0 / balance.f32(44)))
	_native_add(f, 178, (float(allocated[1] * 2 + allocated[5] * 2)
		+ float(base[1] + base[5]) * kernel * 0.1) * _float32(1.0 / balance.f32(48)))
	_native_add(f, 166, float(delta[2] if ranged else delta[0]) / balance.f32(36))
	_native_add(f, 170, float(delta[0] + delta[2]) / balance.f32(40))
	_native_add(f, 174, float(delta[4]) / balance.f32(44))
	_native_add(f, 178, float(delta[1] + delta[5]) / balance.f32(48))
	for channel in 4:
		_native_add(f, 182 + channel * 4, (float(allocated[4]) + float(base[4]) * kernel * 0.1) * _float32(1.0 / balance.f32(44)))
		_native_add(f, 214 + channel * 4, (float(allocated[1] + delta[1]) + float(base[1]) * kernel * 0.1) / balance.f32(52 + channel * 4))
	for offset in [150, 154, 158, 162, 214, 218, 222, 226]:
		_native_add(f, offset, 1.0)
	if not arts.is_empty() and runtime.has("art_definitions"):
		var art_error := preload("res://world/art_profile.gd").rebuild(arts, runtime["art_definitions"])
		if not art_error.is_empty():
			return {"error": art_error}
	for art: Dictionary in arts:
		if int(art.get("id", -1)) in [1098, 1099, 1100]:
			if not art.get("level") is int or not art.get("temp") is int:
				return {"error": "native combat art requires permanent/temporary rank metadata"}
			var owned: float = balance.f32(4896, NAN)
			if not is_finite(owned):
				return {"error": "native art damage branch lacks owned bonus scale"}
			_native_add(f, 174 if int(art["id"]) == 1100 else 178,
				float((int(art["level"]) + int(art["temp"])) & 0xffff) * owned * 0.0099999998)
	if (int(runtime["flags"]) & 0x200000) != 0:
		_native_add(f, 158, 0.5)
		for channel in 4:
			f[214 + channel * 4] = _float32(float(f[214 + channel * 4]) * (0.5 if channel == 2 else 2.0))
	for bonus: Dictionary in creatures.bonuses(type):
		if int(bonus["class"]) != 0:
			continue
		var kind := int(bonus["kind"])
		var target := int(bonus["target"])
		var value := float(bonus["value"])
		if kind < 0 or kind > 36 or (kind <= 22 and (target < 1 or target > 18)):
			return {"error": "native creature bonus needs an admitted source operation"}
		var amount := value * 0.0099999998
		if kind >= 1 and kind <= 7:
			amount *= float(level if kind == 7 else live[[0, 1, 3, 4, 2, 5][kind - 1]])
			if target <= 4 and unarmed:
				_native_add(f, 118 + (target - 1) * 4, amount)
				f[134 + (target - 1) * 4] = _float32(float(f[134 + (target - 1) * 4]) + amount * 0.5 + 1.0)
			elif target >= 5 and target <= 8:
				_native_add(f, 102 + (target - 5) * 4, amount)
		elif kind >= 8 and kind <= 14 and not ranged:
			amount *= float(level if kind == 14 else live[[0, 1, 3, 4, 2, 5][kind - 8]]) * 0.01
			if target <= 8:
				_native_add(f, (150 if target <= 4 else 214) + ((target - 1) % 4) * 4, amount)
		elif kind >= 16 and kind <= 22 and ranged:
			amount *= float(level if kind == 22 else live[[0, 1, 3, 4, 2, 5][kind - 16]]) * 0.01
			if target <= 4:
				_native_add(f, 150 + (target - 1) * 4, amount)
		elif kind == 15 and ranged:
			for channel in 4:
				_native_add(f, 150 + channel * 4, amount)
		elif kind == 0:
			if target <= 8:
				_native_add(f, (150 if target <= 4 else 214) + ((target - 1) % 4) * 4, amount)
			if target <= 4 and unarmed:
				_native_add(f, 118 + (target - 1) * 4, amount)
			elif target <= 8 and target >= 5:
				_native_add(f, 102 + (target - 5) * 4, amount)
			elif target >= 9 and target <= 16:
				_native_add(f, (150 if target <= 12 else 214) + ((target - 9) % 4) * 4, -amount)
			elif target in [17, 18]:
				var offset := 90 if target == 17 else 94
				f[offset] = _float32(float(f[offset]) - amount * float(f[offset]))
		elif kind >= 23 and kind <= 28:
			var index: int = [0, 1, 3, 4, 2, 5][kind - 23]
			var powered := pow(float(live[index]), value * 0.001 + 1.0)
			if not is_finite(powered):
				return {"error": "native creature attribute power is undefined"}
			live[index] = int(powered) & 0xffff
		elif kind >= 29 and kind <= 36:
			var offset := (118 if kind <= 32 else 102) + ((kind - 29) % 4) * 4
			var powered := pow(float(f[offset]), value * 0.001 + 1.0)
			if not is_finite(powered):
				return {"error": "native creature channel power is undefined"}
			f[offset] = _float32(powered)
	if unarmed and float(f[118]) == 0.0:
		_native_add(f, 134, float(live[0] + live[2]) * 0.175 + float(level) * 0.5)
		_native_add(f, 118, float(live[2] + 2 * live[0]) * 0.15000001 + float(level) * 0.5)
	if hero:
		for channel in 4:
			if dominant[channel] > (7 if channel == 0 else 5):
				_native_add(f, 214 + channel * 4, 0.15000001)
	var effect_result := _native_effects(f, percentages, runtime["effects"])
	if effect_result.has("error"):
		return effect_result
	percentages = effect_result["percentages"]
	var skill_result := _native_skills(f, percentages, ids, permanent, temporary,
		subtypes, art_runtime, balance)
	if skill_result.has("error"):
		return skill_result
	percentages = skill_result["percentages"]
	f[238] = _float32((float(live[4]) * 0.0099999998 + 1.0) * float(f[238]))
	f[242] = _float32((float(live[3]) * 0.0099999998 + 1.0) * float(f[242]))
	if level < weapon_requirement:
		var weapon_skill := _native_skill(ids, permanent, temporary,
			_native_weapon_skill(runtime["weapon_mode"], subtypes, ranged,
				runtime["second_hand"] and int(runtime["second_hand_subtype"]) == 10))
		if level + weapon_skill < weapon_requirement:
			var ratio := float(level + weapon_skill + 9) / float(weapon_requirement + 9)
			percentages.x = _signed16(int(float(percentages.x) * _float32(ratio * ratio)))
	if other_requirement > 0:
		var owned: float = balance.f32(2080, NAN)
		if not is_finite(owned):
			return {"error": "native percentage requires owned other-item requirement scale"}
		if float(level) < float(other_requirement) * owned:
			if not runtime.get("wpmod0_penalty") is int:
				return {"error": "native other-item defence attenuation requires source wpmod0 lookup"}
			var requirement := int(float(other_requirement) * owned)
			var factor := movement_attenuation(level,
				_native_skill(ids, permanent, temporary, 14), requirement, runtime["wpmod0_penalty"])
			percentages.y = _signed16(int(float(percentages.y) - _float32(factor)))
	if attenuation < 1.0:
		percentages.z = _signed16(int(float(percentages.z) * attenuation))
	if (int(runtime["flags"]) & 0x2000) != 0:
		percentages = Vector3i(_signed16(percentages.x - 15),
			_signed16(percentages.y - 15), _signed16(percentages.z - 15))
	var conversion := _native_conversion(f, runtime["effects"])
	if conversion.has("error"):
		return conversion
	var upper := 260 if (int(runtime["block_flags"]) & 1) != 0 else 220
	if percentages.z > 220:
		percentages.z = upper
	percentages.x = clampi(percentages.x, 100, upper)
	percentages.y = clampi(percentages.y, 100, upper)
	percentages.z = maxi(percentages.z, 100)
	for offset: int in f:
		f[offset] = maxf(0.0, float(f[offset]))
	var hp := _native_life(base, live, level, _native_skill(ids, permanent, temporary, 10),
		hero, runtime, balance, difficulty, 0 if pre_special_boss_life else type,
		0 if pre_special_boss_life else source_class)
	if hp.has("error"):
		return hp
	var proz := 1.0
	if not hero:
		proz = balance.f32(1812 + (difficulty - 1 if difficulty > 0 else 5) * 4, NAN)
		if not is_finite(proz):
			return {"error": "native rating requires owned ProzAW"}
	var lower := PackedFloat32Array()
	var higher := PackedFloat32Array()
	var armour := PackedFloat32Array()
	var resistance := PackedByteArray()
	var half: bool = int(runtime["weapon_mode"]) == 8 \
		or (int(runtime["weapon_mode"]) == 0 and runtime["second_hand"])
	for channel in 4:
		var multiplier := float(f[150 + channel * 4]) + float(f[166 + channel * 4])
		lower.append(_float32(_float32(float(f[134 + channel * 4]) * (0.5 if half else 1.0)) * multiplier))
		higher.append(_float32(_float32(float(f[118 + channel * 4]) * (0.5 if half else 1.0)) * multiplier))
		armour.append(_float32(float(f[102 + channel * 4]) * float(f[214 + channel * 4])))
		if mirror:
			resistance.append(0)
			continue
		var damping: PackedInt32Array = creatures.damping(type, channel)
		if damping.size() != 5 or damping[difficulty] < 0 or damping[difficulty] > 255:
			return {"error": "native recipient lacks its current difficulty resistance byte"}
		resistance.append(damping[difficulty])
	var skills: Array[Dictionary] = []
	for slot in 8:
		if ids[slot] != 0:
			skills.append({"id": ids[slot], "level": permanent[slot],
				"temp": temporary[slot], "total": mini(255, permanent[slot] + temporary[slot])})
	var queries := {840: 0.0, 843: 0.0, 868: 0.0}
	if query_enabled:
		for id: int in queries:
			for block in blocks:
				for slot in 8:
					if (block.decode_u32(74 + slot * 4) & 0xffff) == id:
						queries[id] = _float32(float(queries[id]) + _native_bonus_amount(block, slot, live))
	var difficulty_index := difficulty - 1 if difficulty > 0 else 5
	var proz_damage: float = balance.f32(1860 + difficulty_index * 4, NAN)
	var proz_resistance: float = balance.f32(1884 + difficulty_index * 4, NAN)
	if not is_finite(proz_damage) or not is_finite(proz_resistance):
		return {"error": "native recipient requires owned ProzDmg/ProzRes"}
	var composed_flags500 := int(runtime["flags500"]) & 0x7fffffff
	if (creatures.flags_of(type) & 0x40) != 0:
		composed_flags500 |= 0x08000000
	if hero:
		for channel in 4:
			if dominant[channel] > (7 if channel == 0 else 5):
				composed_flags500 |= 0x80000000
	return {"attributes": live, "skills": skills, "combat_arts": arts, "hp_max": hp["hp_max"],
		"attack_rating": Combat.rating(float(f[90]), float(f[230]), proz),
		"defence_rating": Combat.rating(float(f[94]), float(f[234]), proz),
		"attack_rating_unscaled": float(f[90]) * float(f[230]),
		"defence_rating_unscaled": float(f[94]) * float(f[234]),
		"proz_aw": proz, "proz_damage": proz_damage, "proz_resistance": proz_resistance,
		"damage_lower": lower, "damage_upper": higher, "armour": armour,
		"resistance": resistance, "attack": percentages.x, "defence": percentages.y,
		"movement": percentages.z, "queries": queries, "native_fields": f,
		"reference": runtime["reference"], "type": type, "class": runtime["class"],
		"flags": runtime["flags"], "flags500": composed_flags500,
		"flags696": runtime["flags696"], "block_flags": runtime["block_flags"],
		"query_enabled": query_enabled,
		"level": level, "ranged": ranged, "weapon_mode": runtime["weapon_mode"]}


static func _native_add(fields: Dictionary, offset: int, value: float) -> void:
	fields[offset] = _float32(float(fields[offset]) + value)


static func _native_bonus_amount(block: PackedByteArray, slot: int,
		attributes: PackedInt32Array) -> float:
	var selector := block[76 + slot * 4]
	var amount := float(block.decode_s16(106 + slot * 2))
	if selector >= 1 and selector <= 6:
		amount *= float(attributes[[0, 2, 1, 3, 4, 5][selector - 1]]) * 0.0099999998
	return _float32(amount)


static func _native_skill(ids: PackedInt32Array, permanent: PackedInt32Array,
		temporary: PackedInt32Array, id: int) -> int:
	for slot in 8:
		if ids[slot] == id:
			return mini(255, permanent[slot] + temporary[slot])
	return 0


static func _native_weapon_skill(mode: int, subtypes: Array[int], ranged: bool,
		secondary_blade: bool) -> int:
	if mode == 8:
		return 6
	if mode == 10 or secondary_blade:
		return 13
	if mode == 0:
		return 24
	for subtype in subtypes:
		if subtype <= 4:
			return 4
	for subtype in subtypes:
		if subtype in [5, 6, 22]:
			return 5
	for subtype in subtypes:
		if subtype in [21, 23, 24]:
			return 3
	return 7 if ranged else 0


static func _native_curve(balance: RefCounted, offset: int, rank: int) -> float:
	if rank == 0:
		return 0.0
	var off: float = balance.f32(offset, NAN)
	var scale: float = balance.f32(offset + 4, NAN)
	var weight: float = balance.f32(offset + 8, NAN)
	if not is_finite(off) or not is_finite(scale) or not is_finite(weight) or scale == 0.0:
		return NAN
	return Combat.skill_rating(off, float(rank), scale, weight)


static func _native_skills(f: Dictionary, percentages: Vector3i, ids: PackedInt32Array,
		permanent: PackedInt32Array, temporary: PackedInt32Array, subtypes: Array[int],
		runtime: Dictionary, balance: RefCounted) -> Dictionary:
	for slot in 8:
		var rank := permanent[slot] + temporary[slot]
		var id := ids[slot]
		if rank == 0 or id == 0:
			continue
		var offsets: Array[int] = []
		match id:
			2: offsets = [68]
			3: offsets = [188, 200]
			4: offsets = [116, 128]
			5: offsets = [140, 152]
			6: offsets = [212, 224]
			7: offsets = [236, 248]
			8: offsets = [380, 392]
			9:
				if not runtime.get("shield") is bool:
					return {"error": "native skill9 requires source shield predicate"}
				offsets = [440 if runtime["shield"] else 428]
			10: offsets = [404]
			11: offsets = [452, 464, 476, 488, 500]
			12: offsets = [368]
			13: offsets = [164, 176]
			14: offsets = [80]
			21, 22, 23, 30, 33: continue # Source cases only format tooltips in this stat owner.
			24: offsets = [92, 104]
			15, 16, 17, 18, 19, 20, 25, 26, 27, 28, 29, 31, 32:
				if runtime["combat_arts"].is_empty():
					continue
				var selection: Dictionary = _art_skill_selection(id, runtime)
				if selection.has("error"):
					return selection
				var reduction := _native_curve(balance, selection["offset"], rank)
				if not is_finite(reduction):
					return {"error": "Art recovery curve is unavailable."}
				var art_error := preload("res://world/art_profile.gd").reduce_recovery(runtime["combat_arts"], selection["targets"], reduction)
				if not art_error.is_empty():
					return {"error": art_error}
				continue
			_: return {"error": "native skill%d requires its owned combat-art branch" % id}
		var values: Array[float] = []
		for offset in offsets:
			var value := _native_curve(balance, offset, rank)
			if not is_finite(value):
				return {"error": "native skill curve lacks owned balance triplet %d" % offset}
			values.append(_float32(value)) # 81F596E's float local; life keeps x87 result.
		if id in [2, 14]:
			for channel in 4:
				_native_add(f, (166 if id == 2 else 182) + channel * 4, values[0] * 0.0099999998)
		elif id == 8:
			_native_add(f, 230, values[0] * 0.0099999998)
			_native_add(f, 234, values[1] * 0.0099999998)
		elif id == 9:
			_native_add(f, 234, values[0] * 0.0099999998)
		elif id == 11:
			for channel in 4:
				_native_add(f, 214 + channel * 4, values[channel] * 0.0099999998)
			percentages.z = _signed16(int(float(percentages.z) + values[4]))
		elif id == 12:
			_native_add(f, 238, values[0] * 0.0099999998)
		elif id != 10:
			var mode := int(runtime["weapon_mode"])
			var dual := mode == 8
			var admitted := false
			match id:
				3:
					for subtype in subtypes:
						admitted = admitted or subtype in [21, 23, 24]
					admitted = admitted and not dual
				4:
					for subtype in subtypes:
						admitted = admitted or subtype <= 4 or subtype == 10
					admitted = admitted and not dual
				5:
					for subtype in subtypes:
						admitted = admitted or subtype in [5, 6, 22]
					admitted = admitted and not dual
				6: admitted = dual or (mode == 0 and runtime["second_hand"])
				7: admitted = runtime["ranged"]
				13: admitted = mode == 10 or (runtime["second_hand"] and int(runtime["second_hand_subtype"]) == 10)
				24: admitted = mode == 0
			if admitted:
				_native_add(f, 230, values[0] * 0.0099999998)
				percentages.x = _signed16(int(float(percentages.x) + values[1]))
	return {"percentages": percentages}


static func _native_effects(f: Dictionary, percentages: Vector3i,
		effects: Array) -> Dictionary:
	for raw: Variant in effects:
		if not raw is Dictionary or not raw.get("id") is int \
				or not raw.get("arg4") is int or not (raw.get("value20") is float or raw.get("value20") is int) \
				or not is_finite(float(raw["value20"])):
			return {"error": "native effect requires source id/arg4/value20"}
		if raw.has("hud_potion"):
			var duration: Variant = raw.get("remaining")
			if not raw["hud_potion"] is bool or not raw["hud_potion"] \
					or not (duration is float or duration is int) or not is_finite(float(duration)) \
					or float(duration) <= 0.0 or int(raw["id"]) != 33 or int(raw["arg4"]) not in [4, 5]:
				return {"error": "Timed potion effect has invalid identity or duration."}
		var id := int(raw["id"])
		var arg := int(raw["arg4"])
		var value := _float32(float(raw["value20"]))
		if id in [1, 2]:
			_native_add(f, 230 if id == 1 else 234, value)
			if id == 2:
				f[234] = maxf(float(f[234]), _float32(0.0099999998))
		elif id >= 3 and id <= 6:
			_native_add(f, 150 + (id - 3) * 4, value)
		elif id >= 7 and id <= 10:
			_native_add(f, 102 + (id - 7) * 4, value)
		elif id == 11:
			_native_add(f, 238, value)
			_native_add(f, 242, value)
		elif id == 12:
			pass # +304 regeneration pool, not maximum life or damage.
		elif id in [28, 52]:
			if id == 28:
				percentages.y = _signed16(int(float(percentages.y) * value))
			percentages.x = _signed16(int(float(percentages.x) * value))
			percentages.z = _signed16(int(float(percentages.z) * value))
		elif id == 30:
			percentages = Vector3i(_signed16(percentages.x - (arg & 0xffff)),
				_signed16(percentages.y - (arg & 0xffff)), _signed16(percentages.z - (arg & 0xffff)))
		elif id == 33:
			if arg >= 0 and arg <= 3:
				_native_add(f, 150 + arg * 4, value)
		elif id == 42:
			if value > 0.00000011920929:
				f[234] = _float32(100.0 / value * float(f[234]))
		elif id == 53:
			pass # Ordered channel transfer follows skills/attenuation, not this pass.
		elif id == 59:
			_native_add(f, 122, float(arg))
			_native_add(f, 138, float(arg))
		else:
			return {"error": "native effect%d requires its admitted source composition/query branch" % id}
	return {"percentages": percentages}


static func _native_conversion(f: Dictionary, effects: Array) -> Dictionary:
	for effect: Dictionary in effects:
		if int(effect["id"]) != 53:
			continue
		if not effect.get("data8") is PackedInt32Array or effect["data8"].is_empty():
			return {"error": "effect53 requires native first data8 channel selectors"}
		var selector := int(effect["data8"][0])
		var source := selector & 0xf
		var target := (selector >> 8) & 0xf
		if source > 3 or target > 3:
			return {"error": "effect53 channel selectors are outside the ordinary four-channel lane"}
		var factor := _float32(pow(float(effect["value20"]), int(effect["arg4"])))
		if not is_finite(factor):
			return {"error": "effect53 conversion power is undefined"}
		for start in [118, 134]:
			var removed := int((1.0 - factor) * float(f[start + source * 4]) + 0.5)
			f[start + source * 4] = _float32(float(f[start + source * 4]) - float(removed))
			_native_add(f, start + target * 4, float(removed))
		break # Native first effect53 only.
	return {}


static func _life_with_skill(maximum: int, rank: int, balance: RefCounted) -> int:
	if rank == 0:
		return maximum
	var curve := _native_curve(balance, 416, rank)
	return int(float(maximum) + curve * float(maximum) * 0.0099999998) if is_finite(curve) else -1


static func _native_life(base: PackedInt32Array, live: PackedInt32Array, level: int,
		hp_skill: int, hero: bool, runtime: Dictionary, balance: RefCounted,
		difficulty: int, type: int, source_class: int) -> Dictionary:
	var maximum := max_hp(base[0], base[3], live[0], live[3], level)
	if maximum < 0:
		return {"error": "native base life is degenerate"}
	maximum = _life_with_skill(maximum, hp_skill, balance)
	if maximum < 0:
		return {"error": "native full life requires owned skill10 HP triplet"}
	if (int(runtime["flags500"]) & 0x80000) != 0 or (int(runtime["flags696"]) & 0x40) != 0:
		var factor: float = balance.f32(2244 if (int(runtime["flags500"]) & 0x80000) != 0 else 2248, NAN)
		if not is_finite(factor):
			return {"error": "native full life lacks owned boss/champion factor"}
		# 81F4FFA checks 137/701 before the dragon class, and 53 after it.
		# The composed special factor spills to float32 before multiplying HP.
		if source_class == 10 and type != 137 and type != 701:
			factor = _float32(factor * (1.8 if difficulty == 0 else (2.8 if difficulty == 1 else 4.0)))
		elif type in TRIPLED_BOSS_LIFE_TYPES:
			factor = _float32(factor * 3.0)
		maximum = int(float(maximum) * factor)
	if (int(runtime["block_flags"]) & 8) != 0:
		maximum = 104 * maximum / 100
	if maximum == 0:
		maximum = 100 # Source 81F4FFA's explicit zero-maximum branch.
	if not hero:
		var points: Array[Vector2] = []
		for i in 5:
			var threshold: float = balance.f32(740 + i * 8, NAN)
			var weight: float = balance.f32(744 + i * 8, NAN)
			if not is_finite(threshold) or not is_finite(weight):
				return {"error": "native full life requires owned HP_s/w curve"}
			points.append(Vector2(threshold, weight))
		var interval := 3
		for i in 3:
			if float(level) >= points[i].x and float(level) <= points[i + 1].x:
				interval = i
				break
		var span := points[interval + 1].x - points[interval].x
		var proz: float = balance.f32(1836 + (difficulty - 1 if difficulty > 0 else 5) * 4, NAN)
		if span == 0.0 or not is_finite(proz):
			return {"error": "native full life interpolation is undefined"}
		var curve := _float32(float(level) * ((points[interval + 1].y - points[interval].y) / span) + points[interval].y)
		maximum = int(float(maximum) * _float32(curve * proz))
	if maximum <= 0:
		return {"error": "native composed maximum life is not positive"}
	return {"hp_max": maximum}

static func _art_skill_selection(id: int, runtime: Dictionary) -> Dictionary:
	var targets := {
		15: [5,11,23,24], 16: [27,4,34,35], 17: [2,16,25,26],
		18: [1,28,29,33], 19: [3,7,36,37,38,39,40,41,42],
		26: [1047,1048,1049,1050,1051,1052,1053],
		27: [1047,1048,1049,1050,1051,1052,1053],
		29: [1087,1086,1085,55,56,57,58,59],
		31: [1087,1086,1085,55,56,57,58,59], 32: [60,61,62,63,64,65,66,67]}
	var offsets := {15:272,16:296,17:284,18:308,19:320,20:356,
		25:356,26:332,27:356,28:344,29:4748,31:356,32:4736}
	if id in [20,25,28]:
		if not runtime.get("art_skill_targets") is Dictionary or not runtime["art_skill_targets"].has(id):
			return {"error": "Owned concentration art-id list is unavailable."}
		targets[id] = runtime["art_skill_targets"][id]
	return {"targets": targets[id], "offset": offsets[id]}
