extends RefCounted
## LGP source-predicate adapter. Only owned readers and explicitly bound live
## runtime inputs are used; this module owns no actor/item/persistence state.
## Bind runtime.hero_type Callable()->int (read live after restore), wpmod,
## bootstrap:Startcode, resources:Resources. Optional live overrides are
## item_positive_overrides, rare_translations, authored_drop_rows and
## authored_drop_result Callable(type,definition,chance)->Dictionary; the last
## must own source time()/srand()/rand() semantics, not a fabricated draw.
const Common := preload("res://formats/common.gd")
const Pak := preload("res://formats/pak.gd")
const CLASS_MASK := 0xC0003F
const CLASS_BITS := {1:1,2:2,3:4,4:8,5:16,6:32,7:32,8:0x400000,9:0x800000}
const ARMOUR_CATEGORIES := [6,17,18,19,21,22,23,24,25]
const ITEM_CATEGORIES := [5,6,7,8,9,13,15,16,17,18,19,20,21,22,23,24,25,26,28,29,30,31,33]
## 815E344: aliases change the type allocated by the item constructor.
const FACTORY_ALIASES := {3999: 5171, 5056: 5171, 5057: 5145, 5058: 5140, 5059: 5169,
	5060: 5143, 5061: 5138, 5062: 5172, 5063: 5146, 5064: 5141}

static func factory_type(definition_id: int) -> int:
	return FACTORY_ALIASES.get(definition_id, definition_id)

var _install: String
var _items: RefCounted
var _weapons: RefCounted
var _creatures: RefCounted
var _armour: RefCounted
var _balance: RefCounted
var _runtime: Dictionary
var _currency := PackedInt32Array()
var _rare: Dictionary = {}
var _problem: String = ""
var _context: Dictionary = {}

func _init(install: String, items: RefCounted, weapons: RefCounted,
		creatures: RefCounted, armour: RefCounted, balance: RefCounted,
		_funk: RefCounted, runtime: Dictionary) -> void:
	_install = install
	_items = items
	_weapons = weapons
	_creatures = creatures
	_armour = armour
	_balance = balance
	_runtime = runtime
	# Items performs streamed SHA8784... admission before any absolute table.
	var qualification: Dictionary = _items.native_source_name(1, install)
	if qualification.has("error"):
		_problem = str(qualification.error)
		return
	var path := install.path_join("sacred")
	var file := FileAccess.open(path, FileAccess.READ)
	var offset := Common.elf_vaddr_offset(path, 0x87930c8)
	if file == null or offset < 0 or offset + 16 > file.get_length():
		_problem = "8159936 qualified four-entry currency table is unavailable"
		return
	file.seek(offset)
	for index in 4:
		_currency.append(file.get_32())
	_context = _load_context()

func source_context() -> Dictionary:
	if not _problem.is_empty():
		return {"error": _problem}
	return _context

## Exact83708C6: all raw weapon rows in file order, stat id (not reverse-index
## keys), first matching wpmod record; duplicates remain in the vector.
func _load_context() -> Dictionary:
	var positives: Dictionary
	if _runtime.has("item_positive_overrides"):
		positives = _runtime.item_positive_overrides
	elif FileAccess.file_exists(Pak.resolve(_install.path_join("scripts/waffenmod.txt"))):
		return {"error": "815EC98 requires actual manager+0x5632ec Rare overrides from waffenmod.txt"}
	else:
		# 813D45A: text-only store at linux14:13526; binary fallback at
		# 13723-13759 loads wpmod fixed/modifier records, never this map.
		positives = {}
	if _runtime.has("rare_translations"):
		_rare = _runtime.rare_translations
	else:
		var wpmod: RefCounted = _runtime.get("wpmod")
		if wpmod == null or not bool(wpmod.get("found")) or not bool(_weapons.get("found")):
			return {"error": "83708C6 requires complete owned weapons/wpmod readers"}
		var row := 0
		while _weapons.type_at(row) >= 0:
			var definition: int = _weapons.type_at(row)
			var lookup := definition
			if (lookup >= 6501 and lookup <= 7998) or (lookup >= 2001 and lookup <= 2998):
				lookup = _weapons.parent_type(_items.weapon_row_of(lookup))
				if (lookup >= 6500 and lookup <= 7999) or (lookup >= 2000 and lookup <= 2999):
					row += 1
					continue
			var records: PackedInt32Array = wpmod.records_for_item(lookup)
			if not records.is_empty():
				var ewt: int = wpmod.field(records[0], 38)
				if not _rare.has(ewt):
					_rare[ewt] = []
				_rare[ewt].append(definition)
			row += 1
	return {"item_positive_overrides": positives, "rare_translations": _rare}

func _hero_type() -> Dictionary:
	var reader: Variant = _runtime.get("hero_type")
	if not reader is Callable or not reader.is_valid():
		return {"error": "815AD18/819C4DA require the actual live hero-type binding"}
	var value: Variant = reader.call()
	if not value is int or value < 1 or value > 32351:
		return {"error": "815AD18 live hero-type binding returned no native definition"}
	return {"type": value}

func definition(definition_id: int) -> Dictionary:
	if not _problem.is_empty():
		return {"error": _problem}
	if not _items.has_definition(definition_id):
		return {"error": "source definition metadata requires a normalized native type: %d" % definition_id}
	var hero := _hero_type()
	if hero.has("error"):
		return hero
	var category: int = _items.category_of(definition_id)
	var flags: int = _items.draw_flags(definition_id)
	var rune: int = _items.native_rune_descriptor(definition_id)
	if rune < 0:
		return {"error": "81598C2 selected normalized definition lacks native rune field+106"}
	var payload: PackedByteArray = _weapons.native_payload(_items.weapon_row_of(definition_id))
	var currency := payload.size() == 130 and _currency.has(definition_id)
	var potion := category == 9
	var translation := class_translation(int(hero.type), definition_id)
	if translation.has("error"):
		return translation
	var admission := _virtual_admission(definition_id, category, payload, int(hero.type), int(translation.translation))
	if admission.has("error"):
		return admission
	var authored := _authored_override(definition_id)
	if authored.has("error"):
		return authored
	if definition_id in FACTORY_ALIASES:
		return {"error": "815E344 selected factory alias requires constructor definition cutover: %d" % definition_id}
	return {"enabled": (flags & 0x08000000) == 0,
		"rune_descriptor": rune != 0,
		"is_currency": currency, "is_potion": potion,
		"skip_realization": currency or potion or category in [28,26,30,31],
		"quality_exempt": currency or category in [8,20],
		# 8136218 admits normalized types, 816A194 allocates families1..34.
		"creation_admitted": category >= 1 and category <= 34,
		"virtual_class_admitted": bool(admission.admitted),
		"hero_translation": int(translation.translation),
		"authored_drop_override": int(authored.definition),
		"instance_flags": 2 | (0x800 if (flags & 0x01000000) != 0 else 0)}

## 815AD18: six descriptor-parent steps, then exact native wearer remap and
## raw definition+116 ordinal into Armour's single ordered rust.bin parse.
func class_translation(wearer: int, definition_id: int) -> Dictionary:
	var base: int = _items.base_definition_of(definition_id)
	if base < 1:
		return {"error": "815AD18 generated-parent descriptor is unavailable for %d" % definition_id}
	if _items.category_of(base) in [8,20]:
		return {"translation": 0}
	var group: int = _items.native_armour_group(base)
	if group == 0:
		return {"translation": 0}
	var remaps := {7:6,40:39,77:39,85:38,86:38,105:5,108:5,118:76,
		127:76,128:76,129:76,130:38,133:4,140:4,141:5,142:76,143:76,
		146:4,304:314,305:314,306:314,307:313,308:313,319:4,320:4,
		321:4,322:315,326:4,327:4,689:315,690:315,693:4,699:316}
	return _armour.native_group_translation(group, int(remaps.get(wearer, wearer)))

func _authored_override(type: int) -> Dictionary:
	var rows: Array
	if _runtime.has("authored_drop_rows"):
		rows = _runtime.authored_drop_rows
	else:
		var bootstrap: RefCounted = _runtime.get("bootstrap")
		if bootstrap == null or not bool(bootstrap.get("framed_complete")):
			return {"error": "82D0146 requires actual authored-drop vector or completely framed bootstrap"}
		var counts: Dictionary = bootstrap.get("opcode_counts")
		if int(counts.get(137, 0)) != 0:
			return {"error": "82D0146 bootstrap executes unsupported authored-drop137; bind the actual triple vector"}
		# Source constructor linux17:23867 starts30252 empty; opcode137 is
		# its sole script mutation handler (linux17:36321). Never SpawnReplace96.
		rows = []
	for row: Vector3i in rows:
		if row.x != type:
			continue
		var result: Variant = _runtime.get("authored_drop_result")
		if not result is Callable or not result.is_valid():
			return {"error": "82D0146 selected authored triple requires source time/srand/rand result binding"}
		var selected: Variant = result.call(row.x, row.y, row.z)
		if not selected is Dictionary or not selected.has("definition"):
			return {"error": "82D0146 authored result binding returned no source definition"}
		var selected_id: int = int(selected.definition)
		if selected_id != 0 and selected_id != row.y:
			return {"error": "82D0146 authored result is not the first matching source triple"}
		if selected_id != 0:
			var category: int = _items.category_of(selected_id)
			var eligible := category in [5,6,7,8,9,13,14,15,16,17,18,19,20,21,22,23,24,25,28,29,33]
			if not eligible or (_items.draw_flags(selected_id) & 0x400000) != 0:
				return {"definition": 0}
		return selected
	return {"definition": 0}

## Source815EC98 manager precedence and selected8357534 resource lookup.
func realization_metadata(ewt: int, stat_type: int) -> Dictionary:
	var context := source_context()
	if context.has("error"):
		return context
	var tables: Dictionary = _balance.item_realization_tables(ewt)
	if tables.has("error"):
		return tables
	var overrides: Dictionary = context.item_positive_overrides
	if overrides.has(ewt):
		var rows: Array = overrides[ewt]
		var ranges: Array[Vector2i] = []
		for row: Vector3i in rows:
			ranges.append(Vector2i(row.x, row.y))
		tables["positive_ranges"] = ranges
		tables["socket_limit"] = rows[0].z if not rows.is_empty() else 0
	var base: int = _items.base_definition_of(stat_type)
	if base < 1:
		return {"error": "835711C requires the selected generated-parent descriptor"}
	var name: Dictionary = _items.native_source_name(base, _install)
	if name.has("error"):
		return name
	tables["source_name"] = str(name.name)
	if ewt == 24 or (ewt == 27 and _items.category_of(stat_type) == 5):
		var reference: int = _items.base_name_reference(base)
		tables["base_name_reference"] = reference
		var payload: PackedByteArray = _weapons.native_payload(_items.weapon_row_of(base))
		if payload.size() != 130:
			return {"error": "835711C selected base definition lacks130-byte descriptor"}
		if reference != 0 and _weapons.source_set(_items.weapon_row_of(base)) == 0 and (payload.decode_u32(4) & 0xf0000) <= 0x30000:
			var resources: RefCounted = _runtime.get("resources")
			if resources == null:
				return {"error": "8357534 selected nonzero base-name reference requires actual Resources reader"}
			var signed_ref := reference if reference < 0x80000000 else reference - 0x100000000
			tables["base_name_resolves"] = not resources.by_id(signed_ref).is_empty()
	return tables

func _virtual_admission(type: int, category: int, payload: PackedByteArray, hero: int, translation: int) -> Dictionary:
	# 819C4DA first dynamic-casts to cItemBase before dispatching vtable+60.
	if category not in ITEM_CATEGORIES:
		return {"admitted": false}
	if payload.size() != 130:
		return {"error": "819C4DA selected item lacks its native130-byte constructor descriptor: %d" % type}
	if not CLASS_BITS.has(hero):
		return {"error": "819C4DA selected nonplayable hero virtual branch requires native runtime context"}
	var flags := payload.decode_u32(4)
	var bit: int = CLASS_BITS[hero]
	if (flags & 0x40) != 0:
		var creature_id: int = _creatures.id_at_row(_items.creature_row_of(hero))
		if creature_id < 1:
			return {"error": "81369D0 selected restriction requires the hero's actual normalized creature descriptor"}
		if _creatures.class_of(creature_id) == 1:
			return {"admitted": false}
	if category in ARMOUR_CATEGORIES:
		if hero == 3 and category == 21:
			return {"admitted": false}
		var mask := flags & CLASS_MASK
		if _bit_count(mask) != 1:
			var normalized := _normalize_class(type, flags)
			if normalized.has("error"):
				return normalized
			if not bool(normalized.admitted):
				return {"admitted": false}
			flags = int(normalized.flags)
		if translation == 32352:
			# cArmor3D compares actual selfHero type against descriptor class.
			return {"admitted": hero == _descriptor_class(flags)}
		if translation != 0:
			return {"admitted": true}
		mask = flags & CLASS_MASK
		if mask != 0:
			return {"admitted": (mask & bit) != 0}
		var base: int = _items.base_definition_of(type)
		var base_payload: PackedByteArray = _weapons.native_payload(_items.weapon_row_of(base))
		if base_payload.size() != 130:
			return {"admitted": true} # Native null descriptor branch36363.
		mask = base_payload.decode_u32(4) & CLASS_MASK
		if mask == CLASS_MASK:
			var normalized := _normalize_class(base, base_payload.decode_u32(4))
			if normalized.has("error"):
				return normalized
			if not bool(normalized.admitted):
				return {"admitted": false}
			mask = int(normalized.flags) & CLASS_MASK
		return {"admitted": mask == 0 or (mask & bit) != 0}
	# Qualified vtables: weapon/shield/ring/potion/misc use8352090;
	# rune83659DC restricts named combat arts before delegating there.
	if category == 28:
		var restricted := {5569:1,5570:1,5571:1,5553:2,5554:2,5555:2,
			5561:5,5562:5,5563:5,5565:4,5566:4,5567:4,5557:6,5558:6,5559:6}
		if restricted.has(type) and int(restricted[type]) != (6 if hero == 7 else hero):
			return {"admitted": false}
	if category == 5:
		var mode: int = _weapons.mode(_items.weapon_row_of(type))
		if (hero == 8 and mode in [12,7,4]) or (hero == 9 and mode == 7) or (mode == 3 and hero not in [2,8]):
			return {"admitted": false}
	if category == 29 and hero == 8:
		return {"admitted": false}
	if type >= 1800 and type <= 1804:
		flags = (flags & ~0xC0007F) | 0x40
	if (flags & 0x40) != 0:
		return {"admitted": false}
	var mask := flags & CLASS_MASK
	if mask == 0 or mask == CLASS_MASK:
		return {"admitted": true}
	if translation != 0:
		return {"admitted": translation != 32352}
	return {"admitted": (mask & bit) != 0}

func _bit_count(value: int) -> int:
	var count := 0
	while value != 0:
		value &= value - 1
		count += 1
	return count

func _descriptor_class(flags: int) -> int:
	if (flags & CLASS_MASK) == CLASS_MASK:
		return 0
	var result := 0
	for type: int in [1,2,3,4,5,6,8,9]:
		if (flags & int(CLASS_BITS[type])) != 0:
			result = type
	return result

## 815EE24 exact case-sensitive source authoring-name tests. No model/class
## heuristic, and no grants on an unrecognized _ARMOR name.
func _normalize_class(type: int, flags: int) -> Dictionary:
	if (type >= 3149 and type <= 3159) or (type >= 3105 and type <= 3143) or (type >= 3165 and type <= 3188) or (type >= 3545 and type <= 3549) or (type >= 140 and type <= 146) or (type >= 1300 and type <= 1319):
		return {"admitted": true, "flags": flags}
	var base: int = _items.base_definition_of(type)
	if base >= 4067 and base <= 4072 and (flags & 0x40) == 0:
		return {"admitted": true, "flags": flags}
	if base < 1:
		return {"admitted": true, "flags": flags}
	var selected: Dictionary = _items.native_source_name(base, _install)
	if selected.has("error"):
		return selected
	var name: String = selected.name
	var entries: Array = []
	var armour_name := name.contains("_ARMOR")
	if armour_name:
		if name.contains("HORSE") or name.contains("_N0"):
			return {"admitted": true, "flags": flags}
		entries = [[8,["_DELF_","_delve_","_DELVE_","_DARKELVE_","_DARKELF_","_ELVE_MAGE_"]],
			[16,["_SORCESS_","_ELVE_","_elve_","_ELFE_","_WELF_"]],
			[4,["_MAGE_","_mage_","_MAGICIAN_"]],
			[32,["_VMPD_","_VLADY_","_VLady_","_vlad_","_VLADYD_"]],
			[1,["_SERA_","_Sera_","_AMAZONE_","_AMAZON_"]],
			[2,["_GLAD_","_Glad_","_WARRIOR_","_JASON_"]],
			[0x800000,["_DAEMONIA","_DAEM"]],[0x400000,["_DWARF"]]]
	elif name.contains("_OBJECT_AM") or name.contains("_OBJECT_BROSCHE"):
		entries = [[8,["_DARKELVE"]],[2,["_GLAD"]],[16,["_ELVE"]],[4,["_MAGI","_MaGI"]],
			[32,["_VLADY"]],[1,["_SERA"]],[0x800000,["_DAEMONIA","_DAEM"]],[0x400000,["_DWARF"]]]
	else:
		return {"admitted": true, "flags": flags}
	flags &= ~CLASS_MASK
	for entry: Array in entries:
		for token: String in entry[1]:
			if name.contains(token):
				return {"admitted": true, "flags": flags | int(entry[0])}
	return {"admitted": not armour_name, "flags": flags}

## q1 source81B2B67 builds the worn set vector from payload word0 only when
## its exact descriptor+35 source_set is nonzero. Source81B2D4C passes the
## ORIGINAL set member to866CA42/866CA68's integer find, not the peeled
## definition used by the preceding wpmod eligibility test.
func set_member_worn(definition_id: int, worn_inline: Array) -> Variant:
	if not _problem.is_empty():
		return {"error": _problem}
	for value: Variant in worn_inline:
		if not value is PackedByteArray or value.size() != 130:
			return {"error": "81B2B67 q1 requires actual130-byte worn-item payloads"}
		var payload: PackedByteArray = value
		var type := payload.decode_u32(0)
		var row: int = _items.weapon_row_of(type)
		var set_id: int = _weapons.source_set(row)
		if set_id > 0 and type == definition_id:
			return true
	return false
