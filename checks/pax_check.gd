extends "res://checks/check.gd"
## pax_check.gd -- Sacred.Pax framing AND Sacred.Hero, the new-game character.
##
##   godot --headless --path . --script res://checks/pax_check.gd
##
## THIS GATE USED TO BE PERMANENTLY RED. It demanded $SACRED_CHARS, a
## third-party eight-hero corpus that is not part of the retail install, so it
## failed on every machine that did not happen to have one. The install ships
## its own subjects and always did: `templates/hero00.ptx` .. `hero07.ptx` are
## `.pax` files in all but extension. Retail does not even parse them -- it
## copies the chosen one 512 bytes at a time into `Save/HeroNN.pax`
## (`cUI_Character::executeAction`, the fread/fwrite loop at 0x853FA45) -- so a
## template IS a savegame and reading it with Sacred.Pax is the correct thing,
## not a convenient one.
##
## $SACRED_CHARS is still honoured when set, as an EXTRA corpus.
##
## WHAT IT PINS. Every section must inflate to exactly its declared size
## (Sacred.Pax push_error()s otherwise), and the eight characters must be the
## eight retail classes -- distinct CharacterTypes, all level 1, all with the
## same purse, each with exactly two skills.
const EXPECT := 8
const START_LEVEL := 1
const START_GOLD := 5000
const START_SKILLS := 2
## CharacterType is a ONE-BASED index into the class-name list, and this table
## is the binary's own (`GetTypeName`, sub_815B3A2, over the 5624x68 record
## table at 0x8735AC0). It agrees entry-for-entry with global.res slot N-1,
## which is a second and independent route to the same map.
##
## 7 IS ABSENT ON PURPOSE. The table's entry 7 is `TYPE_NPC_VAMPN_DO_NOT_USE`
## and sub_8265BF6 opens with `if (charType == 7) charType = 6;`, so no
## template can carry it.
const TYPE_TREE := {
	1: "type_npc_seraphim", 2: "type_npc_gladiator", 3: "type_npc_magician",
	4: "type_npc_darkelve", 5: "type_npc_elve", 6: "type_npc_vampirelady",
	8: "type_npc_zwerg", 9: "type_npc_daemonin",
}
## Skill ids from research/formats/generated/skill-families.tsv.
const SK_WEAPON_LORE := 2
const SK_AGILITY := 8
const SK_VAMPIRISM := 20


func _init() -> void:
	super()
	_check_structural_item_payloads()
	var install := Sacred.find_install()
	var res := Sacred.Resources.new(install.path_join("scripts/us/global.res"))
	var definitions := Sacred.Items.new(Sacred.Pak.new(install.path_join("pak/items.pak")))
	_check_attribute_stream(definitions)
	var seen_type := {}
	var rows := PackedStringArray()
	var heroes := {}
	for i in EXPECT:
		var path := install.path_join("templates/hero%02d.ptx" % i)
		var pax = Sacred.Pax.new(path)
		assert(pax.is_open(), "templates/hero%02d.ptx did not open" % i)
		var total := 0
		for t in pax.types:
			var b: PackedByteArray = pax.section(t)
			# A section that fails to inflate comes back empty; a real one never
			# is. This is the framing assertion the old gate made by printing.
			assert(b.size() > 0, "hero%02d section 0x%X decoded to nothing" % [i, t])
			total += b.size()

		var h = Sacred.Hero.new(path, definitions)
		assert(h.found, "hero%02d.ptx has no readable character stream" % i)
		assert(not seen_type.has(h.character_type),
			"CharacterType %d appears twice -- the templates are not one per class" % h.character_type)
		seen_type[h.character_type] = i
		heroes[h.character_type] = h
		assert(TYPE_TREE.has(h.character_type),
			"CharacterType %d is not one of the eight retail classes" % h.character_type)
		# The one-based slot must name the class. This ties the PAX field to
		# global.res without either being assumed.
		var cname := res.slot(h.class_slot())
		assert(cname != "", "CharacterType %d names no class" % h.character_type)

		assert(h.level == START_LEVEL, "%s starts at level %d" % [cname, h.level])
		assert(h.gold == START_GOLD, "%s starts with %d gold" % [cname, h.gold])
		assert(h.experience == 0, "%s starts with experience" % cname)
		assert(h.skills().size() == START_SKILLS,
			"%s starts with %d skills, expected %d" % [cname, h.skills().size(), START_SKILLS])
		for s in h.skills():
			assert(int(s["level"]) == 1, "%s starts a skill above level 1" % cname)
		assert(h.attributes().size() == Sacred.Hero.ATTRS, "%s has no attributes" % cname)
		assert(h.items().size() > 0, "%s starts with no items" % cname)
		rows.append("hero%02d\ttype=%d\t%s\tlvl=%d\tgold=%d\tattrs=%s\tskills=%s\titems=%d\tbytes=%d" % [
			i, h.character_type, cname, h.level, h.gold, h.attributes(),
			h.skills(), h.items().size(), total])

	assert(seen_type.size() == EXPECT,
		"%d distinct CharacterTypes, expected %d" % [seen_type.size(), EXPECT])

	# THE CORROBORATION, and it is what makes the class table a reading rather
	# than an ordering that happens to fit. Each of these is a fact about the
	# CHARACTER that must agree with the NAME the slot gives it, and they were
	# established before the binary's own table was read.
	var vamp = heroes[6]
	assert(vamp.skill_level(SK_VAMPIRISM) == 1,
		"the Vampiress does not have the Vampirism skill -- the class map is wrong")
	for t in TYPE_TREE:
		if t != 6:
			assert(heroes[t].skill_level(SK_VAMPIRISM) == 0,
				"class %d also has Vampirism, so it does not identify the Vampiress" % t)
	# The Gladiator is the strongest and has no magic at all.
	var glad = heroes[2]
	assert(glad.attribute("REMAG") == 0, "the Gladiator has magic regeneration")
	for t in TYPE_TREE:
		assert(heroes[t].attribute("STK") <= glad.attribute("STK") or t == 9,
			"class %d is stronger than the Gladiator" % t)
	# The Wood Elf is the most agile, and carries the Agility skill.
	var elve = heroes[5]
	assert(elve.skill_level(SK_AGILITY) == 1, "the Wood Elf lacks the Agility skill")
	for t in TYPE_TREE:
		assert(heroes[t].attribute("GES") <= elve.attribute("GES"),
			"class %d is more agile than the Wood Elf" % t)
	# The Battle Mage has the most magic regeneration.
	var mage = heroes[3]
	for t in TYPE_TREE:
		assert(heroes[t].attribute("REMAG") <= mage.attribute("REMAG"),
			"class %d out-regenerates the Battle Mage" % t)
	# Weapon Lore is the near-universal starting skill; only the Battle Mage
	# lacks it. A control on the skill reader: if every class scored the same
	# this would prove nothing.
	var with_wl := 0
	for t in TYPE_TREE:
		if heroes[t].skill_level(SK_WEAPON_LORE) == 1:
			with_wl += 1
	assert(with_wl == EXPECT - 1,
		"%d of %d classes start with Weapon Lore, expected all but the Battle Mage" % [
			with_wl, EXPECT])

	for r in rows:
		print(r)

	# The optional extra corpus, if the caller has one. Never a failure.
	var extra := 0
	var dir := OS.get_environment("SACRED_CHARS")
	if dir != "":
		for i in EXPECT:
			var p := "%s/Hero%02d.pax" % [dir, i]
			if not FileAccess.file_exists(p):
				continue
			var px = Sacred.Pax.new(p)
			if px.is_open():
				for t in px.types:
					assert(px.section(t).size() > 0,
						"$SACRED_CHARS Hero%02d section 0x%X decoded to nothing" % [i, t])
				extra += 1

	print("pax_check\tOK\ttemplates=%d\ttypes=%s\tseraphim=type1\textra_corpus=%d" % [
		EXPECT, seen_type.keys(), extra])
	finish(1 if _failures > 0 else 0)

func _check_structural_item_payloads() -> void:
	# Authored serializer records, never copied retail fixture bytes.
	# A marker scan would split the first vector and corrupt the following item.
	var first := _authored_item(71, 41, 2)
	first.encode_u32(256 + 9, 0xFEEDF00D)
	first.encode_u32(256 + 130 + 17, 0xBAADC0DE)
	first.encode_u32(256 + 260 + 74, 812 | (5 << 16))
	first.encode_s16(256 + 260 + 106, -37)
	var second := _authored_item(72, 42, 0)
	second.encode_s16(256 + 106, 29)
	var stream := PackedByteArray()
	stream.resize(4)
	stream.encode_u32(0, 3)
	stream.append_array(first)
	stream.append_array(PackedByteArray([0, 0, 0, 0]))
	stream.append_array(second)
	var family_of := func(id: int) -> int: return 17 if id in [71, 72] else -1
	var parsed: Dictionary = Sacred.Hero.decode_item_stream(stream, family_of)
	expect(parsed["error"] == "", "authored full-save item stream must parse")
	if parsed["error"] != "":
		return
	var records: Array = parsed["records"]
	expect(records[0]["native_modifiers"][0].decode_u32(9) == 0xFEEDF00D
		and records[0]["native_modifiers"][1].decode_u32(17) == 0xBAADC0DE,
		"embedded markers must remain payload, not become another record")
	expect(records[0]["native_inline"].decode_s16(106) == -37
		and records[0]["native_inline"][76] == 5
		and records[1]["native_inline"].decode_s16(106) == 29,
		"vector framing must retain the correct inline slot for each item")
	var c := PackedByteArray()
	c.resize(511)
	c.encode_u32(16, 0xFEEDF00D)
	c.encode_u32(263, 0xC0DEF00D)
	c.encode_u32(435 + 13 * 4, 42)
	var joined: Dictionary = Sacred.Hero.decode_worn_references(c, records)
	expect(joined["error"] == "" and joined["references"][13] == 42
		and joined["references"][0] == 0,
		"worn slots must join by native ref, never definition or all C8 entries")
	c.encode_u32(435, 999)
	expect(Sacred.Hero.decode_worn_references(c, records)["error"] != "",
		"unresolved worn ref must be visible, not inferred from item family")
	var malformed := stream.duplicate()
	malformed[4 + 255] = 3
	expect(Sacred.Hero.decode_item_stream(malformed, family_of)["error"] != "",
		"a vector count consuming the next record must fail structurally")
	malformed = stream.duplicate()
	malformed.encode_u32(4 + first.size() + 4 + 14, 41)
	var refused: Dictionary = Sacred.Hero.decode_item_stream(malformed, family_of)
	expect(refused["error"] != "" and refused["records"].is_empty(),
		"duplicate refs must reject the whole stream without partial items")
	var unsupported := func(_id: int) -> int: return 12
	expect(Sacred.Hero.decode_item_stream(stream, unsupported)["error"] != "",
		"unsupported subclass framing must fail instead of assuming common stride")
	expect(Sacred.Hero.decode_item_stream(stream.slice(0, stream.size() - 1),
		family_of)["error"] != "", "truncated closing marker must fail visibly")
	var weapon := _authored_item(73, 43, 0)
	var tail := PackedByteArray()
	tail.resize(20)
	tail.encode_u32(0, 0xBAADF00D)
	weapon.append_array(tail)
	var weapon_stream := PackedByteArray([2, 0, 0, 0])
	weapon_stream.append_array(weapon)
	weapon_stream.append_array(second)
	var weapon_family := func(id: int) -> int: return 5 if id == 73 else 17
	var weapons: Dictionary = Sacred.Hero.decode_item_stream(weapon_stream, weapon_family)
	expect(weapons["error"] == "" and weapons["records"][1]["source_ref"] == 42,
		"weapon subclass tail must not shift the following record")
	var chest := _authored_item(74, 44, 0)
	var chest_tail := PackedByteArray([2, 0, 17, 0, 0, 0, 18, 0, 0, 0])
	chest.append_array(chest_tail)
	var chest_stream := PackedByteArray([2, 0, 0, 0])
	chest_stream.append_array(chest)
	chest_stream.append_array(second)
	var chest_family := func(id: int) -> int: return 4 if id == 74 else 17
	var chests: Dictionary = Sacred.Hero.decode_item_stream(chest_stream, chest_family)
	expect(chests["error"] == "" and chests["records"][1]["source_ref"] == 42,
		"chest reference-vector tail must not shift the following item")
	var broken_chest := chest_stream.duplicate()
	broken_chest[4 + 398] = 255
	expect(Sacred.Hero.decode_item_stream(broken_chest, chest_family)["error"] != "",
		"a chest reference count running past its section must be refused")

func _authored_item(definition: int, ref: int, vector_count: int) -> PackedByteArray:
	var bytes := PackedByteArray()
	bytes.resize(398 + 130 * vector_count)
	bytes.encode_u32(0, definition)
	bytes.encode_u32(4, 0xFEEDF00D)
	bytes.encode_u32(14, ref)
	bytes.encode_u32(18, definition)
	bytes.encode_u32(251, 0xBAADC0DE)
	bytes[255] = vector_count
	bytes.encode_u32(394 + 130 * vector_count, 0xBAADC0DE)
	return bytes

func _check_attribute_stream(definitions: RefCounted) -> void:
	# Authored C7 deliberately separates cache, base and allocated points.
	var c := PackedByteArray()
	c.resize(1229)
	c.encode_u32(16, 0xFEEDF00D)
	c.encode_u32(263, 0xC0DEF00D)
	c.encode_u32(0x3DD, 1)
	for j in 6:
		c.encode_u16(0x3E5 + 2 * j, 20 + j)
		c.encode_u16(0x41F + 2 * j, 40 + j)
		c[0x3F1 + j] = 3 + j
	var bytes := PackedByteArray()
	bytes.resize(292)
	bytes.encode_u32(0, 0x1B484D41)
	bytes.encode_u32(4, 3)
	bytes.encode_u32(256, 0xC7)
	bytes.encode_u32(260, 292)
	bytes.encode_u32(264, c.size())
	bytes.encode_u32(268, 0xC8)
	bytes.encode_u32(272, 292 + c.size())
	bytes.encode_u32(276, 4)
	bytes.encode_u32(280, 0xC4)
	bytes.encode_u32(284, 296 + c.size())
	bytes.encode_u32(288, 64)
	bytes.append_array(c)
	bytes.append_array(PackedByteArray([0, 0, 0, 0]))
	var statistics := PackedByteArray()
	statistics.resize(64)
	statistics.encode_u32(8, 17)
	bytes.append_array(statistics)
	var path := "user://authored-hero-attribute-stream.pax"
	var file := FileAccess.open(path, FileAccess.WRITE)
	if not expect(file != null, "authored PAX fixture must open"):
		return
	file.store_buffer(bytes)
	file.close()
	var hero := Sacred.Hero.new(path, definitions)
	expect(hero.found, "authored full-save hero must load through existing Pax.section")
	if hero.found:
		expect(hero.source_duration_ms == 17000,
			"native C4 duration seconds initialize the millisecond survival counter")
		expect(hero.attributes()[0] == 20 and hero.attributes_second()[0] == 40,
			"serialized cache and base fields must not be conflated")
		expect(hero.attribute_allocations()[0] == 3 and hero.attribute_allocations()[5] == 8,
			"native allocated points must read combat block+28..33, not skill bytes")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
