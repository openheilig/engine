extends RefCounted
## THE NEW-GAME HERO, read from retail rather than invented.
##
## `templates/hero00.ptx` .. `hero07.ptx` are `.pax` hero saves in all but
## extension -- same `AMH\x1b` magic, same 16-slot section table -- and they
## hold the character each class starts with. Sacred.Pax already framed them;
## this class reads the `0xC7` character stream inside.
##
## WHY THIS MATTERS TO THE PORT: Encounter used to invent the hero's level,
## attack rating and defence rating because "nothing recovered says which
## attribute becomes which rating". The templates carry SKILL LEVELS, and skill
## level is what the recovered rating curve actually consumes
## (Combat.skill_rating), so the invented numbers can go.
##
## CHARACTERTYPE IS A ONE-BASED INDEX INTO global.res's class-name list.
## Type N is slot N-1, and every one of the eight is corroborated twice --
## once by the name, once by the character it describes:
##
##   type 1  Seraphim     Magic Lore + Weapon Lore, magic and melee balanced
##   type 2  Gladiator    STK 33, the highest, and REMAG exactly 0
##   type 3  Battle Mage  Magic Lore + Meditation, REMAG 30, the highest
##   type 4  Dark Elf     Weapon Lore + Concentration, REMAG 0
##   type 5  Wood Elf     the Agility SKILL, and GES 29, the highest
##   type 6  Vampiress    the Vampirism skill, which no other class has
##   type 8  Dwarf        Weapon Lore + Constitution, CHARISMA 8, the lowest
##   type 9  Daemon       STK 35 and REMAG 28, both near the top
##
## TYPE 7 IS ABSENT and that is not a gap: slot 6 repeats "Vampiress", so the
## name list has two entries for one class and no template claims the second.
##
## Every class starts at LEVEL 1 with 5000 gold and exactly TWO skills at
## level 1. Findings log row 955.

## `0xC7` character-stream offsets. Underworld build; see
## research/formats/pax-saves.md for the ones this class does not read.
const O_TYPE := 0x03DD          ## u32 CharacterType
const O_EXP := 0x03E1           ## u32 experience
const O_ATTR := 0x03E5          ## u16 x6 serialized combat block+16 (cached attributes)
const O_ATTR_ALLOC := 0x03F1    ## u8 x6 serialized combat block+28 (allocated points)
const O_SKILL_ID := 0x03F9      ## u8 x8
const O_SKILL_LEVEL := 0x0401   ## u8 x8
const O_ATTR_NOW := 0x041F      ## u16 x6 serialized combat block+74 (base attributes)
const O_GOLD := 0x041B          ## u32
const O_LEVEL := 0x042B         ## u16 combat block+86 (Linux00017:598)
const O_CA := 0x04CB            ## u16 combat-art count
const O_CA_LIST := 0x04CD       ## the records themselves, straight after it
## THE SAVED RECORD IS THE LIVE ONE. Each entry is the same 22-byte struct
## retail keeps in memory at the combat block's +250 (findings log row 1044),
## written out field for field -- so the template is not a compact description
## of a starting art, it is a snapshot of the art already installed.
const CA_STRIDE := 22
const CA_KIND := 0x00           ## u32: 1 = spell, 2 = combat art
const CA_ID := 0x04             ## u16
const CA_PERM := 0x06           ## u8, from runes
const CA_TEMP := 0x07           ## u8, from items
const CA_FLAGS := 0x08          ## u16, bit 0 = known
const CA_TOTAL := 0x0A          ## f32, regeneration seconds
const CA_MULT := 0x0E           ## f32, the per-art multiplier -- 1.0 in every template
const CA_REMAINING := 0x12      ## f32, 0.0 in every template: a new hero's arts are ready

const SECTION := 0xC7
const ITEMS := 0xC8
const STATISTICS := 0xC4
const ATTRS := 6
## Full-save cCreature vf08: world-position prefix16, cObject55,
## cObject3D192, creature marker4, two84-byte blocks, then refs19x4.
## Linux00013:13591-13592;00016:755-765. Win22800010:52552-52567.
const O_WORN := 435
const WORN_SLOTS := 19
## cCreature vf08 writes its native class/flags block directly after worn refs.
## Personal flags+512 supplies the source stats-duration gate (bit0x8000).
const O_NATIVE_CLASS := O_WORN + WORN_SLOTS * 4
const OBJECT_MARKER := 0xFEEDF00D
const CREATURE_MARKER := 0xC0DEF00D
const ITEM_MARKER := 0xBAADC0DE
const WEAPON_MARKER := 0xBAADF00D
const NATIVE_PAYLOAD_SIZE := 130
const SKILLS := 8
## The six attributes, in `creature.pak`'s own order -- the same six columns
## retail's `creature.txt` writer prints for a monster, so hero and monster
## share one attribute vocabulary.
const ATTR_NAMES := ["STK", "RES", "GES", "REPHY", "REMAG", "CHARISMA"]

var found := false
var error: String = ""
var character_type := 0
var native_flags: int = 0
var native_class: int = 0
var source_flags: int = 0
var personal_flags: int = 0
var source_duration_ms: int = 0
var level := 0
var experience := 0
var gold := 0
var combat_arts := 0
var _attr := PackedInt32Array()
var _attr_now := PackedInt32Array()
var _attr_alloc := PackedInt32Array()
var _skill_id := PackedInt32Array()
var _skill_level := PackedInt32Array()
var _items: Array[Dictionary] = []
var _worn := PackedInt32Array()
var _ca := PackedByteArray()


## CharacterType (one-based, GetTypeName's table at 0x8735AC0; 7 is absent
## on purpose -- sub_8265BF6 remaps it to 6) -> the bin/<dir> class
## directory name. G1: --class= resolution and template matching.
const TYPE_DIR := {
	1: "type_npc_seraphim", 2: "type_npc_gladiator", 3: "type_npc_magician",
	4: "type_npc_darkelve", 5: "type_npc_elve", 6: "type_npc_vampirelady",
	8: "type_npc_zwerg", 9: "type_npc_daemonin",
}


## The class directory for this hero's CharacterType, or "" when the type
## has no port class (7) or the hero did not read.
func class_dir() -> String:
	if not found or character_type <= 0:
		return ""
	return TYPE_DIR.get(character_type, "")


func _init(path: String, definitions: RefCounted = null) -> void:
	var pax = Sacred.Pax.new(path)
	if not pax.is_open():
		_refuse("PAX hero file unavailable: %s" % path)
		return
	var c: PackedByteArray = pax.section(SECTION)
	if c.size() < O_CA + 2:
		_refuse("%s has no readable 0xC7 stream" % path)
		return
	character_type = c.decode_u32(O_TYPE)
	# Full cObject flags at prefix16 + offset18, separate from port flags.
	native_flags = c.decode_u32(34)
	native_class = c.decode_u32(O_NATIVE_CLASS)
	source_flags = c.decode_u32(O_NATIVE_CLASS + 4)
	personal_flags = c.decode_u32(O_NATIVE_CLASS + 16)
	var statistics: PackedByteArray = pax.section(STATISTICS)
	if statistics.size() != 64:
		_refuse("native hero lacks its complete C4 gated-duration record")
		return
	source_duration_ms = (statistics.decode_u32(8) * 1000) & 0xffffffff
	experience = c.decode_u32(O_EXP)
	gold = c.decode_u32(O_GOLD)
	level = c.decode_u16(O_LEVEL)
	combat_arts = c.decode_u16(O_CA)
	var end := O_CA_LIST + combat_arts * CA_STRIDE
	if end > c.size():
		_refuse("C7 combat-art vector exceeds character stream")
		return
	if combat_arts > 0 and end <= c.size():
		_ca = c.slice(O_CA_LIST, end)
	for i in ATTRS:
		_attr.append(c.decode_u16(O_ATTR + i * 2))
		_attr_now.append(c.decode_u16(O_ATTR_NOW + i * 2))
		_attr_alloc.append(c[O_ATTR_ALLOC + i])
	for i in SKILLS:
		_skill_id.append(c[O_SKILL_ID + i])
		_skill_level.append(c[O_SKILL_LEVEL + i])
	if definitions == null:
		var install := Sacred.find_install()
		if install.is_empty():
			_refuse("item definition table unavailable for native subclass framing")
			return
		definitions = Sacred.Items.new(Sacred.Pak.new(install.path_join("pak/items.pak")))
	if not _read_items(pax, definitions):
		return
	var joined := decode_worn_references(c, _items)
	if not str(joined["error"]).is_empty():
		_refuse(str(joined["error"]))
		return
	_worn = joined["references"]
	found = character_type > 0


## C8 is a count followed by outer type + full vf08 records; zero types are
## empty entries. Never use compact packet framing or search payload markers.
func _read_items(pax, definitions: RefCounted) -> bool:
	var parsed := decode_item_stream(pax.section(ITEMS), definitions.category_of)
	if not str(parsed["error"]).is_empty():
		_refuse(str(parsed["error"]))
		return false
	_items.assign(parsed["records"])
	return true


func _refuse(reason: String) -> void:
	error = reason
	found = false
	_items.clear()
	_worn.clear()
	push_warning("Hero: %s" % reason)


## Native full serializers: Linux00015:7258-7327,11775-11834;
##00020:8459-8536. Family comes from the existing definition reader, not
## the object's serialized state byte. Factory dispatch:00015:12371-12478.
static func decode_item_stream(b: PackedByteArray, family_of: Callable) -> Dictionary:
	var records: Array[Dictionary] = []
	if b.size() < 4 or not family_of.is_valid():
		return {"error": "C8 item stream or definition table unavailable", "records": []}
	var count := b.decode_u32(0)
	if count > (b.size() - 4) / 4:
		return {"error": "C8 entry count exceeds stream", "records": []}
	var refs := {}
	var o := 4
	for entry in count:
		if o + 4 > b.size():
			return {"error": "C8 entry %d lacks an outer definition" % entry, "records": []}
		var definition := b.decode_u32(o)
		if definition == 0:
			o += 4
			continue
		var family: int = family_of.call(definition)
		# Plain subclasses delegate vf08 without adding bytes. Chest and weapon
		# have separate tails below. Other families are not item-base saves.
		if family not in [4, 5, 6, 7, 8, 9, 13, 15, 16, 17, 18, 19,
				20, 21, 22, 23, 24, 25, 26, 28, 29, 30, 31, 33]:
			return {"error": "C8 unsupported definition %d family %d" % [definition, family],
				"records": []}
		if o + 256 > b.size() or b.decode_u32(o + 4) != OBJECT_MARKER \
				or b.decode_u32(o + 251) != ITEM_MARKER:
			return {"error": "C8 entry %d malformed full item framing" % entry, "records": []}
		var n := int(b[o + 255])
		var inline_offset := o + 256 + n * NATIVE_PAYLOAD_SIZE
		var next := inline_offset + NATIVE_PAYLOAD_SIZE + 12
		if next > b.size() or b.decode_u32(next - 4) != ITEM_MARKER:
			return {"error": "C8 entry %d truncated payload or closing marker" % entry,
				"records": []}
		var ref := b.decode_u32(o + 14)
		var own_type := b.decode_u32(o + 18)
		if ref <= 0 or ref > 0x7FFFFFFF or refs.has(ref) or own_type != definition:
			return {"error": "C8 entry %d invalid/duplicate reference or type" % entry,
				"records": []}
		var modifiers: Array[PackedByteArray] = []
		for j in n:
			var start := o + 256 + j * NATIVE_PAYLOAD_SIZE
			modifiers.append(b.slice(start, start + NATIVE_PAYLOAD_SIZE))
		# cChest3D vf08 appends u16 count + count*u32 (00020:10026-10067).
		if family == 4:
			if next + 2 > b.size():
				return {"error": "C8 truncated chest tail", "records": []}
			var tail_end := next + 2 + b.decode_u16(next) * 4
			if tail_end > b.size():
				return {"error": "C8 truncated chest references", "records": []}
			next = tail_end
		# cWeapon3D vf08 accepts older records without this tail, rewinding
		# on a nonmatching marker (00020:12929-12966); when present it is20.
		elif family in [5, 33] and next + 4 <= b.size() \
				and b.decode_u32(next) == WEAPON_MARKER:
			if next + 20 > b.size():
				return {"error": "C8 truncated weapon tail", "records": []}
			next += 20
		refs[ref] = true
		records.append({"definition_id": definition, "source_ref": ref,
			"source_type": own_type, "source_flags": b.decode_u32(o + 22),
			"source_relation": b.decode_u32(o + 41),
			"native_inline": b.slice(inline_offset, inline_offset + NATIVE_PAYLOAD_SIZE),
			"native_modifiers": modifiers})
		o = next
	if o != b.size():
		return {"error": "C8 trailing bytes after declared entries", "records": []}
	return {"error": "", "records": records}


## The saved refs, not the post-load auto-equipped kit. Native loadHero
## translates these old references through C8 (00013:14335-14346).
static func decode_worn_references(c: PackedByteArray, records: Array) -> Dictionary:
	if c.size() < O_WORN + WORN_SLOTS * 4 \
			or c.decode_u32(16) != OBJECT_MARKER or c.decode_u32(263) != CREATURE_MARKER:
		return {"error": "C7 full creature worn-reference framing unavailable", "references": []}
	var refs := {}
	for record: Dictionary in records:
		refs[int(record["source_ref"])] = true
	var worn := PackedInt32Array()
	var seen := {}
	for slot in WORN_SLOTS:
		var ref := c.decode_u32(O_WORN + slot * 4)
		if ref != 0 and (not refs.has(ref) or seen.has(ref)):
			return {"error": "C7 worn slot %d has unresolved/duplicate ref %d" % [slot, ref],
				"references": []}
		if ref != 0:
			seen[ref] = true
		worn.append(ref)
	return {"error": "", "references": worn}


## The class name's slot in global.res. CharacterType is one-based; see the
## class doc for the eight-way corroboration.
func class_slot() -> int:
	return character_type - 1


## The six serialized combat block+16 attributes, in ATTR_NAMES order.
## Native CalcResults derives this cache from block+74 base attributes,
## level and block+28 allocated points (Linux00017:598-604). Templates being
## level1 does not make these two fields interchangeable.
func attributes() -> PackedInt32Array:
	return _attr


func attributes_second() -> PackedInt32Array:
	return _attr_now

func attribute_allocations() -> PackedInt32Array:
	return _attr_alloc.duplicate()



func attribute(name: String) -> int:
	var i := ATTR_NAMES.find(name)
	return _attr[i] if i >= 0 and i < _attr.size() else 0


## The skills the character knows, as {id, level}. Only the filled slots: a
## zero id is an empty slot, not a skill with id 0.
func skills() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for i in SKILLS:
		if _skill_id[i] != 0:
			out.append({"id": _skill_id[i], "level": _skill_level[i]})
	return out


## The combat arts the character starts with, as records in retail's own
## layout. Eight templates carry 19 between them: every class gets two, except
## the two that get three and four.
##
## THE TOTAL IS THE ONE RETAIL SAVED, not one recomputed here. The bounded
## eight-template source join accounts for all nineteen float32 totals:
## fourteen are unreduced; five combat-art rows reflect starting skills20/25.
## This is not live clock or whole-profile qualification. Keep the serialized
## value here; see docs/w1-starting-art-skills-source.md.
func combat_arts_list() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if _ca.is_empty():
		return out
	for i in combat_arts:
		var o := i * CA_STRIDE
		if o + CA_STRIDE > _ca.size():
			break
		out.append({
			"kind": _ca.decode_u32(o + CA_KIND),
			"id": _ca.decode_u16(o + CA_ID),
			"level": _ca[o + CA_PERM],
			"temp": _ca[o + CA_TEMP],
			"flags": _ca.decode_u16(o + CA_FLAGS),
			"total": _ca.decode_float(o + CA_TOTAL),
			"mult": _ca.decode_float(o + CA_MULT),
			"remaining": _ca.decode_float(o + CA_REMAINING),
		})
	return out


## The level a named skill is known at, or 0 when the character lacks it.
func skill_level(skill_id: int) -> int:
	for i in SKILLS:
		if _skill_id[i] == skill_id:
			return _skill_level[i]
	return 0


func items() -> Array[Dictionary]:
	return _items.duplicate(true)


func worn_references() -> PackedInt32Array:
	return _worn.duplicate()
