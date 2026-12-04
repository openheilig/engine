extends RefCounted
## Staged ordinary lethal producer: LGP 816C244 -> 821369A / 81B0BC0.
## Neither this file nor KillReward admits a lethal transition or emits events.
## All draws use the caller's ONE continued ambient stream. An error is not
## committable; the caller must latch/admit once before consuming that stream.
const Reward := preload("res://world/kill_reward.gd")
const Realization := preload("res://world/item_realization.gd")
const Common := preload("res://formats/common.gd")
const ARM_CATEGORIES: Array[int] = [6,13,17,18,19,21,22,23,24,25,29]
const OTHER_CATEGORIES: Array[int] = [8,20,8]
const CLASS_MASK: int = 0xc0003f
const EPSILON: float = 0.00000011920928955078125
const PERCENT: float = 0.009999999776482582

## victim: ref,type,level,runtime_class,owner_ref,flags20,flags177,flags502,
## flags696,class5_state,is_hero,position(Vector3i),support_layer.
## beneficiary: CURRENT HERO ref,type,level,context_bytes and Reward inputs;
## query840,rune_skill_total,rune_inventory_count,admission_attributes
## [ST,WI,CH,GS],skill_ranks. These are actual runtime results, not defaults.
## context: killer (same runtime fields + effect42_contribution/query868),
## difficulty,game_minutes,hostile_to_hero,killer_in_hero_relations,
## last_rune_source_ref,last_accessory_source_ref,rune_clock_positive,
## rarity_thresholds; skill868_curve(Vector3: a2,a3,a5) only if query868>epsilon.
## readers: initialized items/weapons/wpmod/creatures/balance;
## definition_metadata(id)->Dictionary containing enabled,rune_descriptor,
## is_currency,is_potion,skip_realization,quality_exempt,creation_admitted,
## virtual_class_admitted,hero_translation,authored_drop_override,instance_flags.
## Optional item_realization_metadata(EWT,stat_type)->Dictionary selects live
## overrides; absent uses owned Balance tables. Pools are native ordered
## potion_pool[18],special_pool[123]; read_native_pools reads these locally.
## q1 requires sets:Array of ordered member-definition Arrays, worn_inline
## (actual worn payloads), and set_member_worn(definition,worn_inline)->bool.
## q0 requires rare_translations:Dictionary[EWT, ordered definition Array].
## 82D0146 uses the first libc rand() after srand(time(NULL)).
## Keep this draw separate from the port's existing continued loot stream.
static func authored_drop_percent(seed: int) -> int:
	seed &= 0xffffffff
	if seed == 0: seed = 1
	var state := PackedInt64Array()
	state.resize(31)
	state[0] = seed
	var word := seed if seed < 0x80000000 else seed - 0x100000000
	for i in range(1, 31):
		word = posmod(word * 16807, 2147483647)
		state[i] = word
	for i in 311:
		var front := (i + 3) % 31
		state[front] = (state[front] + state[i % 31]) & 0xffffffff
	return (state[313 % 31] >> 1) % 100 + 1


static func authored_drop_at(rows: Array, type: int, second: int) -> int:
	for row: Vector3i in rows:
		if row.x == type:
			return row.y if authored_drop_percent(second) <= row.z else 0
	return 0


static func process_death(victim: Dictionary, beneficiary: Dictionary,
		context: Dictionary, readers: Dictionary, random_draw: Callable) -> Dictionary:
	var producer := Producer.new()
	producer.victim = victim
	producer.hero = beneficiary
	producer.context = context
	producer.readers = readers
	producer.random_draw = random_draw
	producer.run()
	return producer.result()

## Opened container (script FillChest, op78 at 82B4B68). `container` uses the
## victim key set (type = the chest's item definition, level = hero level).
## Explicit tag-2 definitions emit exactly once each. Tag 134 (book stands)
## emits that many scrolls by FillChest's own law (4100..4302, a third
## 4613..4639, rare 5150..5160 game boxes). A tag-83 value budget
## (native: value + rand(value/10+1), else 800*level when nothing is named)
## runs ordinary drop rounds instead of FillChest's own category/gold table.
## ponytail: one 81B0BC0 outer round per started 1000 budget stands in for
## FillChest's 30352..30380 tables (unresolved fields); upgrade when transcribed.
static func fill_container(container: Dictionary, beneficiary: Dictionary,
		context: Dictionary, readers: Dictionary, random_draw: Callable,
		explicit: Array[int], value: int, scrolls: int = 0) -> Dictionary:
	var producer := Producer.new()
	producer.victim = container
	producer.hero = beneficiary
	producer.context = context
	producer.readers = readers
	producer.random_draw = random_draw
	producer.chest = true
	if producer.prepare():
		for definition in explicit:
			producer.create_output(definition, 16, true, int(beneficiary.ref))
		for index in scrolls:
			var scroll := producer.draw(203) + 4100
			if producer.draw(3) == 0:
				scroll = producer.draw(27) + 4613
			if producer.draw(91) == producer.draw(11):
				scroll = producer.draw(11) + 5150
			if readers.items.has_definition(scroll):
				# Scrolls carry no stat descriptor for 81B0BC0 realization.
				producer.create_output(scroll, 16, true, int(beneficiary.ref), false)
		if explicit.is_empty() and scrolls <= 0 and value <= 0:
			value = 800 * int(container.level)
		if value > 0:
			value += producer.inclusive(0, value / 10 + 1)
			for round in maxi(1, ceili(value / 1000.0)):
				if not producer.error.is_empty(): break
				producer.outer(0, 0, 0.0, int(beneficiary.ref))
			# FillChest pays its leftover budget in gold, so a valued chest is never empty.
			if producer.produced.is_empty() and producer.error.is_empty():
				producer.create_output(producer.gold_definition(), 16, true, int(beneficiary.ref))
		if producer.error.is_empty():
			for drop: Dictionary in producer.produced:
				drop["native_generated_placement"] = producer.chest_placement()
	return producer.result()

## User-local, bounded EXACT-LGP tables; never a guaranteed first/type drop.
static func read_native_pools(install: String, items: RefCounted) -> Dictionary:
	if items == null or not items.has_method("native_source_name"):
		return {"error": "81B0BC0 static pools require the owned exact-build qualifier"}
	var qualification: Dictionary = items.native_source_name(1,install)
	if qualification.has("error"):
		return qualification
	var binary: String = install.path_join("sacred")
	var file := FileAccess.open(binary, FileAccess.READ)
	if file == null:
		return {"error": "81B0BC0 native static pools require the user's executable"}
	var result: Dictionary = {}
	for entry: Array in [["potion_pool",0x8793180,18],["special_pool",0x8793500,123]]:
		var offset: int = Common.elf_vaddr_offset(binary, int(entry[1]))
		if offset < 0 or offset + int(entry[2]) * 4 > file.get_length():
			return {"error": "81B0BC0 native pool is unavailable: %s" % entry[0]}
		file.seek(offset)
		var pool := PackedInt32Array()
		for index in int(entry[2]):
			pool.append(file.get_32())
		result[entry[0]] = pool
	return result

class Producer:
	extends RefCounted
	var victim: Dictionary
	var hero: Dictionary
	var context: Dictionary
	var killer: Dictionary
	var readers: Dictionary
	var random_draw: Callable
	var balance: RefCounted
	var factory_type: Callable
	var chest := false
	var draw_count: int = 0
	var error: String = ""
	var events: Array[Dictionary] = []
	var produced: Array[Dictionary] = []
	var temporary_instances: Array[int] = []
	var construction_requests: Array[Dictionary] = []
	var allocation_events: Array[Dictionary] = []
	var last_rune: int
	var last_accessory: int
	var last_equipment_index: int = -1
	var thresholds: Array
	var quality_weights: Array
	var metadata: Dictionary = {}
	var descriptor_cache: Dictionary = {}
	var candidate_cache: Dictionary = {}
	var difficulty: int
	var creature_class: int

	func fail(message: String) -> void:
		if error.is_empty():
			error = message

	func raw_draw() -> int:
		if not error.is_empty():
			return 0
		var value: Variant = random_draw.call()
		draw_count += 1
		if not value is int or int(value) < 0:
			fail("Native rand supplier must return a nonnegative raw integer")
			return 0
		return int(value)

	func draw(modulus: int) -> int:
		return raw_draw() % modulus

	func inclusive(lo: int, hi: int) -> int:
		if hi < lo:
			var swap: int = lo
			lo = hi
			hi = swap
		return lo if lo == hi else lo + draw(hi - lo + 1)

	func result() -> Dictionary:
		var output: Dictionary = {"events269": events, "produced": produced,
			"last_rune_source_ref": last_rune, "last_accessory_source_ref": last_accessory,
			"rarity_thresholds": thresholds, "draw_count": draw_count,
			"temporary_instances": temporary_instances, "construction_requests": construction_requests,
			"allocation_events": allocation_events,
			"last_equipment_index": last_equipment_index}
		if not error.is_empty():
			output["error"] = error
		return output

	func require_keys(value: Dictionary, keys: Array, label: String) -> bool:
		for key: String in keys:
			if not value.has(key):
				fail("%s missing actual source field %s" % [label, key])
				return false
		return true

	func meta(definition: int) -> Dictionary:
		if metadata.has(definition):
			return metadata[definition]
		var value: Variant = readers.definition_metadata.call(definition)
		if not value is Dictionary:
			fail("Definition metadata must return a Dictionary for %d" % definition)
			return {}
		var data: Dictionary = value
		if data.has("error"):
			fail(str(data.error))
			return {}
		if not require_keys(data, ["enabled","rune_descriptor","is_currency","is_potion",
			"skip_realization","quality_exempt","creation_admitted","virtual_class_admitted",
			"hero_translation","authored_drop_override","instance_flags"], "definition %d" % definition):
			return {}
		metadata[definition] = data
		return data

	func payload(definition: int) -> PackedByteArray:
		if not descriptor_cache.has(definition):
			var row: int = readers.items.weapon_row_of(definition)
			descriptor_cache[definition] = readers.weapons.native_payload(row)
		return descriptor_cache[definition]

	func wp_record(definition: int) -> int:
		# 813D30A peels ONE parent only, unlike set-member normalization.
		var lookup: int = definition
		if (lookup >= 6501 and lookup <= 7998) or (lookup >= 2001 and lookup <= 2998):
			var row: int = readers.items.weapon_row_of(lookup)
			if row < 0: return -1
			lookup = readers.weapons.parent_type(row)
			if (lookup >= 6500 and lookup <= 7999) or (lookup >= 2000 and lookup <= 2999):
				return -1
		var records: PackedInt32Array = readers.wpmod.records_for_item(lookup)
		return records[0] if not records.is_empty() else -1

	func field(record: int, index: int) -> int:
		return readers.wpmod.field(record, index)

	func bf(offset: int) -> float:
		var value: float = balance.f32(offset, NAN)
		if not is_finite(value):
			fail("81B0BC0 missing Balance float %d" % offset)
		return value

	func bi(offset: int) -> int:
		var sentinel: int = -2147483648
		var value: int = balance.i32(offset, sentinel)
		if value == sentinel:
			fail("81B0BC0 missing Balance integer %d" % offset)
		return value

	func factor() -> float:
		return Reward.relative_factor(int(victim.level), int(hero.level), difficulty, balance)

	func interpolate(lo: float, x: float, scale: float, hi: float) -> float:
		return 0.0 if x < 1.0 else lo + 2.0 * (1.0 - 1.0 / (1.0 + (x - 1.0) / scale)) * (hi - lo)

	func run() -> void:
		if not prepare():
			return
		killer = context.killer
		if not killer.is_empty():
			if not require_keys(killer,["ref","type","runtime_class","flags502","owner_ref","level"],"killer"):
				return
			if (int(killer.type) == 71 and int(killer.runtime_class) == 7 and int(killer.ref) != int(victim.ref)) or (int(killer.flags502) & 4) != 0:
				killer = hero
		run_lethal()

	func prepare() -> bool:
		if not random_draw.is_valid():
			fail("Lethal producer requires supplied shared rand stream")
			return false
		if not require_keys(victim,["ref","type","level","runtime_class","owner_ref","flags20",
			"flags177","flags502","flags696","class5_state","is_hero","position","support_layer"],"victim"):
			return false
		if not require_keys(hero,["ref","type","level","context_bytes"],"current hero"):
			return false
		if not require_keys(context,["killer","difficulty","game_minutes","hostile_to_hero",
			"killer_in_hero_relations","last_rune_source_ref","last_accessory_source_ref",
			"rune_clock_positive","rarity_thresholds"],"death context"):
			return false
		for key in ["items","weapons","wpmod","creatures","balance"]:
			if not readers.get(key) is RefCounted:
				fail("Lethal producer requires initialized %s reader" % key)
				return false
		for key in ["items", "creatures"]:
			if not readers[key].has_method("count") or readers[key].count() <= 0:
				fail("Lethal producer requires initialized %s reader" % key)
				return false
		for key in ["weapons", "wpmod", "balance"]:
			if not readers[key].found:
				fail("Lethal producer requires initialized %s reader" % key)
				return false
		if not readers.get("definition_metadata") is Callable or not readers.definition_metadata.is_valid():
			fail("Lethal producer requires normalized runtime definition_metadata callable")
			return false
		balance = readers.balance
		difficulty = int(context.difficulty)
		var creature_row: int = readers.items.creature_row_of(int(victim.type))
		creature_class = readers.creatures.class_of(readers.creatures.id_at_row(creature_row)) if creature_row >= 0 else 0
		last_rune = int(context.last_rune_source_ref)
		last_accessory = int(context.last_accessory_source_ref)
		thresholds = context.rarity_thresholds.duplicate()
		var weights: Dictionary = balance.item_quality_weights()
		if weights.has("error"):
			fail(str(weights.error))
			return false
		quality_weights = weights.entries
		return true

	func run_lethal() -> void:
		var loot_eligible: bool = not (int(victim.owner_ref) >= 1 and int(victim.owner_ref) <= 16)
		loot_eligible = loot_eligible and bool(context.hostile_to_hero) and int(victim.runtime_class) != 7 and int(victim.type) not in [71,75]
		loot_eligible = loot_eligible and not (creature_class == 5 and int(victim.class5_state) != 0)
		if loot_eligible:
			# DropAll precedes killer resolution/relation admission and is a real draw.
			if draw(1001) < bi(1964):
				fail("Selected DropAll requires the separate native worn-item release producer")
				return
			if not killer.is_empty() and (int(killer.ref) <= 16 or bool(context.killer_in_hero_relations)):
				generate_death_items()
		if not error.is_empty() or killer.is_empty() or (creature_class == 5 and int(victim.class5_state) != 0):
			return
		if bool(victim.is_hero):
			fail("Ordinary lethal producer does not admit PvP reward paths")
			return
		var reward_actor: Dictionary = killer.duplicate()
		if int(killer.ref) > 16 and bool(context.killer_in_hero_relations):
			reward_actor["level"] = int(hero.level)
		var reward: Dictionary = Reward.calculate(victim, reward_actor, context, readers)
		if reward.has("error"):
			fail(str(reward.error))
			return
		var amount: int = int(reward.amount)
		if int(killer.ref) > 16 and bool(context.killer_in_hero_relations):
			if not hero.has("query843"):
				fail("Related-killer XP requires actual hero query843")
				return
			amount = int(amount + float(hero.query843) * amount * PERCENT)
		if (int(victim.flags502) & 0x10) != 0:
			amount = 0
		if int(killer.owner_ref) >= 1 and int(killer.owner_ref) <= 16:
			if not require_keys(context,["owner_relation_resolved","owner_relation_active"],"linked reward"):
				return
			if bool(context.owner_relation_resolved) and bool(context.owner_relation_active):
				event269(int(killer.ref), amount >> 1)
				event269(int(killer.owner_ref), amount >> 1)
		else:
			event269(int(killer.ref) if int(killer.ref) <= 16 else int(hero.ref), amount)

	func event269(credited_ref: int, amount: int) -> void:
		events.append({"action":269,"source_ref":int(victim.ref),"receiver_ref":credited_ref,
			"word2":int(victim.ref),"word3":int(hero.ref),"word5":credited_ref,
			"word6":int(victim.ref),"word7":1,"word8":amount,"amount":amount})

	func generate_death_items() -> void:
		if not require_keys(killer,["effect42_contribution","query868"],"item killer"):
			return
		var count: int = bi(4588)
		var boost: int = 0
		var relative: bool = float(Reward.inverse_level(int(victim.level),difficulty,balance) + 9) / (int(hero.level) + 9) >= bf(2480) or factor() >= 0.04000011920928955
		if (int(victim.flags177) & 4) != 0:
			if relative:
				var maximum: int = bi(4692)
				count += inclusive(1,1 if maximum < 0 else maximum)
			boost = bi(4704)
		if (int(victim.flags502) & 8) != 0:
			if relative:
				var maximum: int = bi(4696)
				count += inclusive(1,1 if maximum < 0 else maximum)
			boost += bi(4700)
		if int(killer.ref) <= 16:
			if not hero.has("query840"):
				fail("Death quality boost requires actual hero query840")
				return
			var longevity: int = int(interpolate(0.0,float(context.game_minutes),120.0,50.0) * bf(4640) + Reward.f32(boost))
			var magic_find: int = int(float(hero.query840) + 100.0)
			if int(hero.ref) <= 15:
				var bytes: PackedByteArray = hero.context_bytes
				for gate: Vector2i in [Vector2i(3,7),Vector2i(9,6),Vector2i(21,5),Vector2i(53,6)]:
					if bytes.size() > gate.x and bytes[gate.x] > gate.y:
						magic_find = int((magic_find & 0xffff) * (Reward.difficulty_factor(difficulty) * 0.2 + 1.0) + 0.5)
			magic_find &= 0xffff
			if magic_find < 100:
				fail("81F3D94 below100 gives nonfinite native death quality boost")
				return
			boost = int(sqrt((magic_find - 100) * 100.0) + longevity)
		for index in maxi(0,count):
			outer(0, boost, float(killer.effect42_contribution), int(killer.ref))
			if not error.is_empty():
				return
		var query: float = killer.query868
		var probability: float = 0.0
		if query > EPSILON:
			if not context.get("skill868_curve") is Vector3:
				fail("Positive query868 requires actual8230916 skill868_curve Vector3")
				return
			var curve: Vector3 = context.skill868_curve
			if query + curve.y == 0.0:
				fail("8230916 zero skill868 divisor")
				return
			probability = maxf(0.0,minf(curve.z,(1.0 - curve.x / (query + curve.y)) * 100.0 + 0.5))
		# Native always consumes this draw, even when actual query868 is zero.
		if draw(100) < probability:
			outer(potion(5),0,0.0,0)

	func potion(limit: int = -1, minimum: int = 0) -> int:
		if not readers.has("potion_pool") or readers.potion_pool.size() != 18:
			fail("8159AFE requires native ordered 6x3 potion pool")
			return 0
		var index: int = 5
		if draw(1000) > 600:
			index = inclusive(minimum,4)
		if limit >= 0 and limit <= 5:
			index = limit
		var column: int = 2
		match difficulty:
			0: column = 0
			1: column = draw(2)
			2: column = 1 + draw(2)
		return int(readers.potion_pool[index * 3 + column])

	func rune_threshold(boss: bool) -> float:
		if not bool(context.rune_clock_positive):
			return 0.0
		if not require_keys(hero,["rune_skill_total","rune_inventory_count"],"81B0752 hero"):
			return NAN
		var inventory_factor: float = bf(4520)
		if inventory_factor == 0.0:
			fail("81B0752 zero RuneInventoryFactor")
			return NAN
		var denominator: float = Reward.f32(float(hero.rune_skill_total) + float(hero.rune_inventory_count) / inventory_factor)
		var coefficient_offsets: Dictionary = {1:2072,2:2068,3:2084,4:2080,5:2076,6:2088,7:2088,8:2096,9:2092}
		var numerator: float = maxi(1,int(hero.level))
		if coefficient_offsets.has(int(hero.type)):
			numerator = Reward.f32(numerator * bf(coefficient_offsets[int(hero.type)]))
		# Native positive/zero denominator produces +inf then clamps to the
		# owned maximum. It is NOT a fabricated zero-probability rune lane.
		var ratio: float
		if denominator == 0.0:
			ratio = INF if numerator > 0.0 else (-INF if numerator < 0.0 else NAN)
		else:
			ratio = numerator / denominator
		var fifth_power: bool = ratio > 1.0 or boss
		var chance: float = Reward.f32(pow(ratio,5.0 if fifth_power else 4.0))
		if not fifth_power:
			chance = Reward.f32(factor() * chance)
		# 866501A uses >=, selecting its SECOND operand on unordered NaN.
		var minimum: float = Reward.f32(0.01)
		if minimum >= chance: chance = minimum
		var maximum: float = bf(4528)
		if chance >= maximum: chance = maximum
		if boss:
			chance = Reward.f32(bf(4524) * chance)
		return 30.0 * bf(1788) * chance

	func quality(boost: int, chest_spawn := false) -> int:
		var probability: float = 1.0
		if not chest_spawn and float(Reward.inverse_level(int(victim.level),difficulty,balance) + 9) / (int(hero.level) + 9) < bf(2480):
			probability = Reward.f32(factor())
		# 81B13C0..13D4 keeps scale in x87; only probability is spilled to f32.
		var scale: float = ((1.0 - bf(4636)) * probability + bf(4636)) * 10.0
		var chosen: int = draw(10000) + 1
		var total: int = 0
		var adjusted: int = (boost & 0xffffffff) if chest_spawn else mini(boost & 0xffff, 700)
		for entry: Vector2i in quality_weights:
			total += int(entry.y * scale * (1.0 if entry.x == 16 else adjusted * PERCENT + 1.0) + 0.5)
			if chosen < total:
				return entry.x
		return 17

	func outer(explicit_definition: int, boost: int, effect: float, killer_ref: int) -> void:
		var source_meta: Dictionary = meta(int(victim.type))
		if not error.is_empty():
			return
		if explicit_definition == 0:
			explicit_definition = int(source_meta.authored_drop_override)
			if explicit_definition == 0:
				explicit_definition = int(context.get("source_drop_definition", 0))
		if (int(victim.flags20) & 0x10) != 0:
			return
		var hero_bytes: PackedByteArray = hero.context_bytes
		if explicit_definition == 0 and hero_bytes.size() > 22 and hero_bytes[22] > 4 and draw(10) == 9:
			var selected: int = draw(10) + 1
			explicit_definition = {1:5137,2:5138,3:5144,4:5146}.get(selected,5140)
		if bool(victim.is_hero) and explicit_definition == 0:
			return
		var boss: bool = (int(victim.flags502) & 8) != 0 or (int(victim.flags696) & 0x40) != 0
		var budget: int = int(bf(1796))
		if boss:
			budget = int(budget * bf(1804))
		budget = int((interpolate(10.0,effect,100.0,100.0) + 100.0) * Reward.f32(budget) * PERCENT)
		var descriptor_rejections: int = 0
		while budget > 0 and error.is_empty():
			var attempts: int = 0
			var retry: bool = true
			while retry and attempts <= 5 and error.is_empty():
				attempts += 1
				retry = false
				var definition: int = 1712
				var category: int = 0
				var q: int = 16
				if explicit_definition == 0 and draw(1000) >= budget:
					break
				var drop_quality: float = bf(4892)
				if int(victim.ref) > 16 and drop_quality > EPSILON:
					var row: int = readers.items.creature_row_of(int(victim.type))
					if row > 0:
						var pair: Vector2i = readers.creatures.exp_pair(readers.creatures.id_at_row(row))
						if pair.y != 0:
							boost = int((boost & 0xffffffff) * sqrt(pair.y * drop_quality) / drop_quality)
				if explicit_definition == 0:
					var default_meta: Dictionary = meta(1712)
					if not bool(default_meta.get("quality_exempt",true)):
						q = quality(boost)
				var rare_limit: int = 16 - q if q >= 2 and q <= 15 else 0
				if explicit_definition != 0:
					definition = explicit_definition
					category = readers.items.category_of(definition)
					var fixed_payload: PackedByteArray = payload(definition)
					var row: int = readers.items.weapon_row_of(definition)
					if fixed_payload.size() == 130:
						if readers.weapons.source_set(row) != 0:
							q = 1
						elif (fixed_payload.decode_u32(4) & 0xf0000) == 0xf0000:
							q = 0
				elif draw(1000) < bi(2232):
					definition = potion()
					category = 9
					if q <= 15: q = 16
				else:
					var rune: bool = false
					if creature_class != 6 and int(victim.ref) != last_rune:
						var rune_draw: float = draw(1000) * 30.0
						rune = not (rune_draw >= rune_threshold(boss))
					if rune:
						last_rune = int(victim.ref)
						if not readers.has("special_pool") or readers.special_pool.size() != 123:
							fail("81B0BC0 requires native123-entry special pool")
							return
						definition = int(readers.special_pool[draw(123)])
						category = readers.items.category_of(definition)
						var special_meta: Dictionary = meta(definition)
						if int(victim.type) in [592,516,593] or not bool(special_meta.get("rune_descriptor",false)):
							definition = potion()
							category = 9
						if q <= 15: q = 16
					else:
						var gold: bool = draw(1000) < bi(2216)
						if not gold:
							gold = creature_class == 6
							if not gold:
								var class_draw: int = draw(1000)
								gold = class_draw <= 599 and creature_class == 11
						if gold:
							definition = gold_definition()
							category = readers.items.category_of(definition)
							if q <= 15: q = 16
						else:
							var weapon_draw: int = draw(1000)
							if weapon_draw < bi(2208) and creature_class != 11:
								var flag: int = 2 if draw(3) != 0 else 0
								category = 5
								var preference: int = int(hero.type) if draw(2) == 0 else 0
								definition = picker(category,preference,flag,rare_limit,int(victim.level))
							else:
								var armour_draw: int = draw(1000)
								if armour_draw < bi(2212) and creature_class != 11:
									var flag: int = 2 if draw(3) != 0 else 0
									category = ARM_CATEGORIES[draw(11)]
									if category == 29:
										category = ARM_CATEGORIES[draw(11)]
									var preference: int = int(hero.type) if draw(2) == 0 else 0
									definition = picker(category,preference,flag,rare_limit,int(victim.level))
								elif int(victim.ref) != last_accessory:
									last_accessory = int(victim.ref)
									category = OTHER_CATEGORIES[draw(3)]
									var preference: int = int(hero.type) if draw(2) == 0 else 0
									definition = picker(category,preference,0,rare_limit,int(victim.level))
				# Fallback is ONLY this established outer candidate-validation arm.
				if category == 0 or definition == 0 or definition > 8191:
					category = 5
					definition = 1712
				else:
					var record: int = wp_record(definition)
					if record >= 0 and field(record,38) == -1:
						retry = true
						continue
					var descriptor: PackedByteArray = payload(definition)
					if descriptor.size() != 130 or (descriptor.decode_u32(4) & 0x40) != 0:
						var previous: int = descriptor_rejections
						descriptor_rejections += 1
						if previous <= 4:
							retry = true
							continue
				if not error.is_empty():
					return
				if q == 1 and explicit_definition == 0:
					var set_definition: int = select_set()
					if set_definition != 0:
						definition = set_definition
					else:
						q = 2
				create_output(definition,q,explicit_definition != 0,killer_ref)
			budget = int(budget - 1000)

	func gold_definition() -> int:
		if draw(13) != 0 or int(victim.level) <= 4:
			return 5132
		if draw(7) != 0 or int(victim.level) <= 9:
			return 5133
		if draw(4) != 0 or int(victim.level) <= 19:
			return 5134
		return 5135

	func class_bit(type: int) -> int:
		return {1:1,2:2,3:4,4:8,5:16,6:32,7:32,8:0x400000,9:0x800000}.get(type,0)

	func candidates(category: int) -> Array[int]:
		if candidate_cache.has(category):
			return candidate_cache[category]
		var pool: Array[int] = []
		for definition in mini(8191,readers.items.record_count()):
			if not readers.items.has_definition(definition) or readers.items.category_of(definition) != category:
				continue
			if (int(readers.items.draw_flags(definition)) & 0x02000000) != 0 or (definition >= 5120 and definition <= 5131) or definition in [5632,5633]:
				continue
			var flags: int = readers.items.draw_flags(definition)
			if (flags & 0x08000000) != 0 or (category == 28 and readers.items.native_rune_descriptor(definition) == 0):
				continue
			var record: int = wp_record(definition)
			if record >= 0 and field(record,38) == -1:
				continue
			var descriptor: PackedByteArray = payload(definition)
			if descriptor.size() == 130 and (descriptor.decode_u32(4) & 0x40) == 0:
				pool.append(definition)
		candidate_cache[category] = pool
		return pool

	func picker(category: int, preference: int, flags: int, rare_limit: int, selected_level: int) -> int:
		var level: int = mini(28,selected_level & 0xffff)
		var pool: Array[int] = []
		for definition: int in candidates(category):
			var spread: int = 1
			if level > 5:
				var maximum: int = int(level / 3) if level <= 8 else 3
				spread = inclusive(1,maximum) * inclusive(1,maximum)
			var descriptor: PackedByteArray = payload(definition)
			var row: int = readers.items.weapon_row_of(definition)
			var record: int = wp_record(definition)
			if record < 0 or field(record,39) > level + spread:
				continue
			if (flags & 2) == 0 and category not in [30,31]:
				var item_level: int = readers.weapons.item_level(row)
				if item_level >= level + spread or readers.weapons.req_level(row) >= level + spread or item_level < maxi(0,int(level * 0.5 - 15.0)):
					continue
			var mask: int = descriptor.decode_u32(4) & CLASS_MASK
			if preference != 0 and mask != 0 and (mask & class_bit(preference)) == 0:
				continue
			if (descriptor.decode_u32(4) & 0x100000) != 0:
				continue
			if (flags & 1) != 0:
				var bonus: bool = false
				for slot in 8:
					bonus = bonus or descriptor.decode_u16(106 + slot * 2) != 0
				if bonus: continue
			if field(record,38) == -1 or field(record,39) > selected_level or field(record,40) > rare_limit or readers.weapons.source_set(row) != 0:
				continue
			if (descriptor.decode_u32(4) & 0xf0000) == 0xf0000 and field(record,38) == 29:
				continue
			pool.append(definition)
		if pool.is_empty() or not error.is_empty():
			return 0
		if pool.size() > 1:
			raw_draw() # Native discarded rand BEFORE either preference draw.
		if draw(2) != 0 and preference != 0:
			var preferred: Array[int] = []
			for definition: int in pool:
				var descriptor: PackedByteArray = payload(definition)
				if (descriptor.decode_u32(4) & 0x7f) == 0 or (descriptor.decode_u32(4) & class_bit(preference)) != 0:
					preferred.append(definition)
			return choose(preferred if not preferred.is_empty() else pool)
		if draw(2) != 0:
			var selected: int = 0
			for attempt in 3:
				selected = choose(pool)
				temporary_instances.append(selected)
				allocation_events.append({"kind":"temporary","definition":selected})
				var created: int = factory_type.call(selected) if factory_type.is_valid() else selected
				var data: Dictionary = meta(created)
				if bool(data.get("creation_admitted",false)) and admitted(created):
					break
			return selected
		return choose(pool)

	func choose(pool: Array[int]) -> int:
		return pool[inclusive(0,pool.size() - 1)]

	func admitted(definition: int) -> bool:
		if not require_keys(hero,["admission_attributes","skill_ranks"],"819C4DA hero"):
			return false
		var data: Dictionary = meta(definition)
		if not bool(data.get("virtual_class_admitted",false)):
			return false
		var descriptor: PackedByteArray = payload(definition)
		if descriptor.size() != 130:
			return true # Native cItemBase virtual may expose no requirement payload.
		if descriptor[20] > int(hero.level):
			return false
		if hero.admission_attributes.size() != 4:
			fail("819C4DA requires four actual hero attributes [ST,WI,CH,GS]")
			return false
		for attribute in 4:
			if descriptor[21 + attribute] > int(hero.admission_attributes[attribute]):
				return false
		return descriptor[26] == 0 or descriptor[27] == 0 or int(hero.skill_ranks.get(int(descriptor[26]),0)) >= descriptor[27]

	func select_set() -> int:
		if not readers.has("sets") or not readers.has("worn_inline") or not readers.get("set_member_worn") is Callable:
			fail("q1 requires ordered source sets and actual worn-item membership predicate")
			return 0
		var all_classes: bool = draw(100) > 59
		var eligible: Array[int] = []
		for index in range(1,readers.sets.size()):
			var members: Array = readers.sets[index]
			if members.is_empty(): continue
			if all_classes:
				for definition: int in members:
					var record: int = wp_record(readers.items.base_definition_of(payload(definition).decode_u32(0))) if payload(definition).size() == 130 else -1
					if record >= 0 and field(record,38) != -1:
						eligible.append(index)
						break
			else:
				var first: int = members[0]
				var descriptor: PackedByteArray = payload(first)
				var record: int = wp_record(readers.items.base_definition_of(descriptor.decode_u32(0))) if descriptor.size() == 130 else -1
				if descriptor.size() == 130 and (descriptor.decode_u32(4) & class_bit(int(hero.type))) != 0 and first not in [5101,5102,5103,5104,5105,5106] and record >= 0 and field(record,38) != -1 and descriptor[20] <= int(hero.level):
					eligible.append(index)
		if eligible.is_empty(): return 0
		var selected: Array = readers.sets[choose(eligible)]
		var members: Array[int] = []
		for definition: int in selected:
			var record: int = wp_record(readers.items.base_definition_of(definition))
			if record < 0 or field(record,38) == -1: continue
			var worn: Variant = readers.set_member_worn.call(definition,readers.worn_inline)
			if not worn is bool:
				fail("q1 actual set-member comparison returned no admission result")
				return 0
			if not bool(worn) or draw(100) <= 49:
				members.append(definition)
		if members.is_empty(): return 0
		var definition: int = choose(members)
		var descriptor: PackedByteArray = payload(definition)
		return definition if descriptor.size() == 130 and descriptor[25] * bf(4384) < int(hero.level) else 0

	func realization_readers(descriptor: PackedByteArray) -> Dictionary:
		var record: int = wp_record(descriptor.decode_u32(0))
		if record < 0:
			fail("Selected descriptor has no first-matching native wpmod record")
			return {}
		var selected: Dictionary
		if readers.get("item_realization_metadata") is Callable:
			var value: Variant = readers.item_realization_metadata.call(field(record,38),descriptor.decode_u32(0))
			if not value is Dictionary:
				fail("Selected EWT metadata callable returned no tables")
				return {}
			selected = value
		else:
			selected = balance.item_realization_tables(field(record,38))
		if selected.has("error"):
			fail(str(selected.error))
			return {}
		var joined: Dictionary = readers.duplicate()
		joined.merge(selected,true)
		joined["difficulty"] = difficulty
		joined["rarity_thresholds"] = thresholds
		if not selected.has("source_name"):
			joined["source_name"] = readers.items.name_of(readers.items.base_definition_of(descriptor.decode_u32(0)))
		return joined

	func variant_draw() -> int:
		if draw(4) != 0: return 0
		if draw(4) != 0: return 1
		return 2 if draw(4) == 0 else 3

	func create_output(definition: int, q: int, explicit: bool, killer_ref: int, realize: bool = true) -> void:
		var data: Dictionary = meta(definition)
		if not error.is_empty(): return
		construction_requests.append({"definition":definition,"retained":bool(data.creation_admitted)})
		allocation_events.append({"kind":"construction","index":construction_requests.size() - 1})
		if not bool(data.creation_admitted): return
		if bool(data.is_currency):
			var curve: int = int((int(victim.level) - 1) * (bi(2228) - bi(2224)) / 100) + bi(2224)
			var high: int = int(curve / 3)
			if high < 0: high = 1
			var jitter: int = inclusive(0,high) if high != 0 else 0
			var quantity: int = maxi(1,jitter + curve - int(curve / 6))
			# Currency emits at the source position before the flying object.
			produced.append({"kind":"currency","definition":definition,"quantity":quantity,
				"position":victim.position,"support_layer":victim.support_layer,"source_ref":victim.ref})
			var flying: Dictionary = placement()
			produced[-1]["native_generated_placement"] = flying
			return # Native return0 can coexist with this currency ledger.
		var descriptor: PackedByteArray = payload(definition).duplicate()
		if descriptor.size() != 130:
			fail("Created item %d lacks exact130-byte native inline payload" % definition)
			return
		var realization: Dictionary = {"native_inline":descriptor,"native_modifiers":[],
			"instance_flags":int(data.instance_flags),
			"stat_type":descriptor.decode_u32(0),"category":readers.items.category_of(definition),
			"set_id":readers.weapons.source_set(readers.items.weapon_row_of(definition))}
		if realize and not bool(data.skip_realization) and int(realization.category) not in [28,26,30,31]:
			# 835DCC0 preserves the copied payload while switching native type/mask.
			var translation: int = int(data.hero_translation)
			var chest_spawn := chest and explicit
			if not chest_spawn and ((descriptor.decode_u32(4) & 0x30000000) != 0 or int(realization.set_id) == 0):
				if translation != 0 and translation != definition and translation != 32352:
					definition = translation
					descriptor.encode_u32(0,translation)
					var mask: int = descriptor.decode_u32(4) & CLASS_MASK
					var bit: int = class_bit(int(hero.type))
					if mask != 0 and mask != CLASS_MASK and (mask & bit) == 0:
						descriptor.encode_u32(4,(descriptor.decode_u32(4) & ~CLASS_MASK) | bit)
			var index: int = Reward.difficulty_index(difficulty)
			var divisor: float = bi(4540 + index * 4) * PERCENT + 1.0
			if divisor == 0.0:
				fail("81B0BC0 zero death-realization inverse divisor")
				return
			var effective: int = int(float(int(victim.level) - bi(4564 + index * 4)) / divisor)
			var upper: int = int(effective * 1.05 + 0.5)
			# 83711A6 returns without changing the descriptor when the row lookup misses.
			var intact_source_drop: bool = q == 16 and explicit and definition == int(context.get("source_drop_definition", 0)) \
				and wp_record(descriptor.decode_u32(0)) < 0
			var joined: Dictionary = {} if intact_source_drop else realization_readers(descriptor)
			joined["instance_flags"] = int(data.instance_flags)
			if not error.is_empty(): return
			if chest_spawn:
				# FillChest's event3/subtype4 constructs through 8371BB8(...,-1),
				# even when the authored *world* definition is a rare variant.
				var level := int(hero.level)
				var selected := inclusive(level, maxi(1, int(level * 1.05)))
				var magic := maxf(0.0, float(hero["query840"]))
				var boost := int(sqrt(magic * 100.0) + interpolate(0.0,float(context.game_minutes),120.0,50.0) * bf(4640))
				q = mini(16, quality(boost, true))
				var rarity := mini(11, 16 - q) if q >= 2 else 0
				realization = Realization.realize(selected & 0xffff, rarity, descriptor.decode_u32(0),
					draw(3) + 1, descriptor, false, int(joined.instance_flags), false, 0,
					joined, Callable(self,"raw_draw"))
			elif q == 0 and not explicit:
				var candidates: Array[int] = rare_candidates(descriptor)
				if not error.is_empty(): return
				if not candidates.is_empty() and draw(100) <= 29:
					# Native destroys first object before constructing translated one.
					construction_requests[-1]["retained"] = false
					var translated: int = choose(candidates)
					var replacement: PackedByteArray = payload(translated)
					if replacement.size() != 130:
						fail("q0 translated definition lacks source descriptor")
						return
					definition = replacement.decode_u32(0)
					data = meta(definition)
					construction_requests.append({"definition":definition,"retained":bool(data.get("creation_admitted",false))})
					allocation_events.append({"kind":"construction","index":construction_requests.size() - 1})
					if not bool(data.get("creation_admitted",false)): return
					descriptor = payload(definition).duplicate()
					joined = realization_readers(descriptor)
					joined["instance_flags"] = int(data.instance_flags)
					if not error.is_empty(): return
					realization = rescale_special(descriptor,effective,joined)
				else:
					realization = generic_realize(descriptor,effective,upper,14,joined)
			elif q == 1 or (q == 0 and explicit):
				realization = rescale_special(descriptor,effective,joined)
			elif q == 16:
				var variant: int = variant_draw()
				if not intact_source_drop:
					realization = Realization.realize(effective & 0xffff,0,descriptor.decode_u32(0),variant,descriptor,false,int(joined.instance_flags),false,0,joined,Callable(self,"raw_draw"))
			elif q == 17:
				var variant: int = variant_draw()
				var selected: int = maxi(1,inclusive(maxi(0,int(effective / 2)),effective if effective >= 0 else 1))
				realization = Realization.realize(selected & 0xffff,0,descriptor.decode_u32(0),variant,descriptor,false,int(joined.instance_flags),false,0,joined,Callable(self,"raw_draw"))
			else:
				realization = generic_realize(descriptor,effective,upper,16 - q if q >= 2 and q <= 15 else 0,joined)
			if realization.has("error"):
				fail(str(realization.error))
				return
			if realization.has("rarity_thresholds"):
				thresholds = realization.rarity_thresholds
		if not error.is_empty(): return
		var item: Dictionary = {"kind":"potion" if bool(data.is_potion) else ("rune" if int(realization.category) == 28 else "item"),
			"definition":definition,"quality":q,"quantity":1,"source_ref":victim.ref,
			"beneficiary_ref":killer_ref,"owner_ref":0,"position":victim.position,
			"support_layer":victim.support_layer,"realization":realization,
			"native_generated_placement":placement()}
		produced.append(item)
		last_equipment_index = produced.size() - 1

	func generic_realize(descriptor: PackedByteArray, effective: int, upper: int, rarity: int, joined: Dictionary) -> Dictionary:
		var variant: int = variant_draw()
		var level: int = maxi(1,inclusive(maxi(0,effective),upper if upper >= 0 else 1))
		return Realization.realize(level & 0xffff,rarity,descriptor.decode_u32(0),variant,descriptor,false,int(joined.instance_flags),false,0,joined,Callable(self,"raw_draw"))

	func rare_candidates(descriptor: PackedByteArray) -> Array[int]:
		var candidates: Array[int] = []
		if not readers.has("rare_translations"):
			fail("q0 requires actual ordered RareTranslation definition map")
			return candidates
		var record: int = wp_record(descriptor.decode_u32(0))
		if record < 0: return candidates
		for definition: int in readers.rare_translations.get(field(record,38),[]):
			var data: PackedByteArray = payload(definition)
			var row: int = readers.items.weapon_row_of(definition)
			if definition > 7910 and definition <= 7930: continue
			if data.size() == 130 and (data.decode_u32(4) & 0xf0000) == 0xf0000 and readers.weapons.source_set(row) == 0 and data[20] <= int(hero.level):
				candidates.append(definition)
		return candidates

	func rescale_special(descriptor: PackedByteArray, effective: int, joined: Dictionary) -> Dictionary:
		# 8356736 -> 8355F6A, not a fresh random realization of a set/unique.
		var roll := Realization.NativeRoll.new()
		roll.readers = joined
		roll.random_draw = Callable(self,"raw_draw")
		var problem: String = roll.prepare(descriptor.decode_u32(0),descriptor,true)
		if not problem.is_empty(): return {"error":problem}
		roll.inline_data = descriptor.duplicate()
		var original_level: int = descriptor[25]
		var step: float = maxf(15.0,original_level * 0.5)
		var target_level: int = int(original_level + int(float(maxi(original_level,effective) - original_level) / step + 0.5) * step) & 0xffff
		var total: float = 0.0
		for channel in 4:
			total += (descriptor.decode_s16(28 + channel * 2) + descriptor.decode_s16(36 + channel * 2)) * 0.5
			total += descriptor.decode_s16(50 + channel * 2)
		var scale: float = (bf(516) - bf(512)) * target_level * PERCENT + bf(512)
		var multiplier: float = Reward.f32(PERCENT * field(roll.record,6) * scale / total) if total > EPSILON else 1.0
		roll.flags(roll.inline_data.decode_u32(4) | 0x20000000)
		for offset in [36,38,40,42,28,30,32,34,50,52,54,56,44,46]:
			roll.word(offset,int(descriptor.decode_s16(offset) * multiplier + 0.5))
		var damage: float = 0.0
		var resistance: float = 0.0
		for channel in 4:
			damage += (roll.inline_data.decode_s16(28 + channel * 2) + roll.inline_data.decode_s16(36 + channel * 2)) * 0.5
			resistance += roll.inline_data.decode_s16(50 + channel * 2)
		var wanted: float = scale * field(roll.record,6) * PERCENT
		if damage + resistance + 0.5 < wanted:
			var correction: int = int(wanted - damage - resistance + 0.5)
			for offset in ([50,52,54,56] if damage == 0.0 else [36,38,40,42]):
				if roll.inline_data.decode_s16(offset) != 0:
					roll.word(offset,roll.inline_data.decode_s16(offset) + correction)
					break
		roll.flags(roll.inline_data.decode_u32(4) & ~0x80000000)
		# 813C496 recomposes requirements from the scaled native inline payload.
		roll.recalculate_value()
		var bonus_factor: float = [1.0,1.33,1.66,2.0,2.3299999237060547][difficulty] if difficulty >= 0 and difficulty <= 4 else 1.0
		if difficulty >= 0 and difficulty <= 4:
			roll.flags(roll.inline_data.decode_u32(4) | ((difficulty + 1) << 24))
		for slot in 8:
			var raw_id: int = roll.inline_data.decode_u32(74 + slot * 4)
			var bonus: int = roll.inline_data.decode_s16(106 + slot * 2)
			var curve: PackedFloat32Array = roll.curve(raw_id)
			if (raw_id & 0xffff) == 0 or (raw_id & 0xff0000) != 0 or curve[2] < 0.000009999999747378752:
				roll.word(106 + slot * 2,int(bonus * bonus_factor + 0.5))
			else:
				if curve[4] == 0.0: return {"error":"8355F6A zero selected bonus curve divisor"}
				var rank: int = int(float(bonus) / ((original_level + 9) * curve[4]) + 0.5) & 0xffffffff
				var cap: int = int((roll.inline_data[25] + 9) * curve[2] * bonus_factor) & 0xffffffff
				var scaled: int = int(bonus_factor * ((rank * (roll.inline_data[25] + 9)) & 0xffffffff) * curve[4]) & 0xffffffff
				var minimum: int = maxi(1,mini(scaled,cap))
				if bonus < minimum: roll.word(106 + slot * 2,minimum)
		roll.recalculate_value()
		if not roll.error.is_empty(): return {"error":roll.error}
		return {"native_inline":roll.inline_data,"native_modifiers":[],"stat_type":roll.base_type,
			"instance_flags":int(joined.instance_flags),
			"category":roll.category,"set_id":roll.source_set,"wpmod_record":roll.record,
			"movement_penalty":roll.fixed[6],"rarity_thresholds":thresholds,
			"source_arguments":{"rescale_level":target_level,"producer_quality":0}}

	func placement() -> Dictionary:
		if chest: return {}
		var x: float = draw(151) - 75
		var y: float = draw(151) - 75
		var spin_x: float = draw(13) - 6
		var spin_y: float = draw(13) - 6
		var spin_z: float = draw(13) - 6
		return {"origin":victim.position,"support_layer":victim.support_layer,
			"linear_impulse":Vector3(x * 10.0,y * 10.0,190.0),"launch_height":60.0,
			"angular_impulse":Vector3(spin_x,spin_y,spin_z),"lifetime":60.0}

	## 836137A draws its ordinary throw first, then replaces it with the
	## opener-relative destination in the event34 player-open branch.
	func chest_placement() -> Dictionary:
		for i in 2:
			draw(31)
			draw(2)
		for i in 3: draw(13)
		var point: Vector3i = hero.position
		var x := 20 + draw(31)
		if draw(2) != 0: x = -x
		var y := 20 + draw(31)
		if draw(2) != 0: y = -y
		return {"origin": victim.position, "chest_target": Vector2i(point.x + x, point.y + y)}
