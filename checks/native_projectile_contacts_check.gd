extends "res://checks/check.gd"
## native_projectile_contacts_check -- one focused gate for the native
## mixed actor/object sector membership and order owner
## (world/native_projectile_contacts.gd), the prerequisite for replacing
## wood_elf_bow.flight's forbidden nearest-actor shortcut.
##
## Question: against the owned retail install's real native sector ids, real
## authored body/FX definitions and the real radius table, do the warm
## append/erase/move mutations, the two history-free ascending-ref rebuilds
## and the 8118420(..., a6=0) contact pick reproduce the source membership
## and ORDER semantics (append order, swap-with-last, same-sector double,
## strict raw-distance threshold, resident-gated kind12 birth, pushed/flag4/
## layer exclusions)?
##
## Command:
##   godot --headless --audio-driver Dummy --path . \
##     --script res://checks/native_projectile_contacts_check.gd \
##     -- --install=/path/to/owned/lgp-install
##
## Every assertion reads the SELECTED reference or the walked contact
## vector, never a source literal. The consumer-side creature/FX
## classification, hostility, alive and owner gates run in the caller on the
## one selected reference and are deliberately outside this gate.

const Contacts := preload("res://world/native_projectile_contacts.gd")

const HERO_BODY := 1        ## SERAPHIM.GRN, family 3 creature body definition
const HARDHIT_FX := 887     ## FX_HARDHIT_BOW, family 12 outer manager row
const ARROW := 3068         ## ARROW_LONG.GRN, family 27: manager row, never a member
const ATTACK := 3068        ## 8118420's a5 radius operand
## (173660,133613) -> cell (3235,2489) -> grid (50,38): a real authored
## sector with authored neighbours on both sides, mid-sector margins.
const BASE := Vector2i(173660, 133613)
## grid (51,38), reached through the same mounted world reader at runtime.
const NEIGHBOUR_CELL := Vector2i(3280, 2460)

var items: Sacred.Items
var world: Sacred.World
var owner: NativeProjectileContacts
var sector := 0
var neighbour := 0


func _init() -> void:
	super()
	var install := Sacred.find_install()
	items = Sacred.Items.new(Sacred.Pak.new(install.path_join("pak/items.pak")))
	world = Sacred.World.new(install.path_join("world"))
	owner = Contacts.new(world, items)
	expect(items.has_definition(HERO_BODY) and items.native_definition_kind(HERO_BODY) in [2, 3, 32],
		"the mounted hero body definition is an actual 81369A2 creature family")
	expect(items.native_definition_kind(HARDHIT_FX) == 12,
		"the mounted 887 definition is the actual 8138436 manager FX family")
	expect(items.shadow_radius_of(ATTACK) == 50.0,
		"the attack definition carries the source radius table value 50")
	var cell := Movement.native_cell(BASE)
	sector = world.native_id_at(cell.x / 64, cell.y / 64)
	var neighbour_cell := Movement.native_cell(Movement.cell_to_world(Vector2(NEIGHBOUR_CELL)))
	neighbour = world.native_id_at(neighbour_cell.x / 64, neighbour_cell.y / 64)
	expect(sector != 0 and neighbour != 0 and sector != neighbour,
		"the fixture resolves two distinct real native sector ids %d and %d" % [sector, neighbour])
	_membership_and_order()
	_boundary()
	_retire_and_moves()
	_pushed_and_filters()
	_cold_rebuild()
	_stream_in_renormalize()
	_off_world_and_bounds()
	finish()


## Warm birth, family gate, arrow non-membership, resident-gated 887 birth,
## append order beating distance, preferred occurrence, same-sector double.
func _membership_and_order() -> void:
	var reach := BASE + Vector2i(1000, 0)
	expect(_birth(11, HERO_BODY, 0, BASE + Vector2i(40, 37), sector, true)["appended"],
		"an eligible creature body born through 8115618 enters its sector vector")
	expect(_birth(22, HERO_BODY, 0, BASE + Vector2i(40, 27), sector, true)["appended"],
		"the second eligible creature enters behind the first")
	expect(not _birth(33, ARROW, 0, BASE + Vector2i(40, 20), sector, true).get("appended", true),
		"family27 arrow rows are manager refs but never bucket members")
	var result := owner.range_contacts(BASE, 0, reach, ATTACK, 0)
	expect(result["start_lane"] == sector and result["end_lane"] == sector,
		"both query points resolve to the real native sector id lane")
	expect(result["contacts"] == PackedInt32Array([11, 22, 11, 22]) and result["reference"] == 11,
		"append order selects the earlier member over the nearer one and the same sector is walked twice")
	result = owner.range_contacts(BASE, 0, reach, ATTACK, 22)
	expect(result["pick"] == 1 and result["reference"] == 22,
		"the preferred occurrence is the first copy in walk order, else index 0")
	# The 887 outer row born FIRST into a resident lane shadows a nearer creature.
	var lane_start := Movement.cell_to_world(Vector2(NEIGHBOUR_CELL))
	var lane_end := lane_start + Vector2i(1000, 0)
	expect(_birth(5, HARDHIT_FX, 0x10000000, lane_start + Vector2i(40, 30), neighbour, true)["appended"],
		"an 887 outer row born through 8115618 enters while its lane is resident")
	expect(_birth(55, HERO_BODY, 0, lane_start + Vector2i(40, 10), neighbour, true)["appended"],
		"a nearer creature enters the same lane behind the 887 row")
	var refused := _birth(44, HARDHIT_FX, 0x10000000, lane_start + Vector2i(60, 20), neighbour, false)
	expect(refused.get("appended", true) == false and refused.get("reason") == "fx lane not resident",
		"a kind12 row placed into a non-resident lane is in world and in no bucket")
	result = owner.range_contacts(lane_start, 0, lane_end, ATTACK, 0)
	expect(result["start_lane"] == neighbour and result["contacts"] == PackedInt32Array([5, 55, 5, 55])
		and result["reference"] == 5,
		"the earlier 887 outer row is selected although the creature is nearer")
	expect(owner.append(11, sector).get("reason") == "duplicate",
		"a repeated append is refused by 8117788's dedupe, not appended twice")
	result = owner.range_contacts(BASE, 0, reach, ATTACK, 0)
	expect(result["contacts"] == PackedInt32Array([11, 22, 11, 22]),
		"the refused duplicate left the sector vector unchanged")
	expect(owner.register(900001, 999999, 0, BASE, 0).has("error"),
		"a ref table row without a mounted definition is refused")


## The strict raw-unit threshold, the zero-length segment fallthrough, and
## all three 80D62A2 branches, as one concise numeric set.
func _boundary() -> void:
	expect(owner.unregister(11).has("ok") and owner.unregister(22).has("ok"),
		"destroy retires the two order-phase rows before the boundary phase")
	var reach := BASE + Vector2i(1000, 0)
	expect(_birth(61, HERO_BODY, 0, BASE + Vector2i(200, 99), sector, true)["appended"]
		and _birth(62, HERO_BODY, 0, BASE + Vector2i(200, 100), sector, true)["appended"]
		and _birth(63, HERO_BODY, 0, BASE + Vector2i(200, 0), sector, true)["appended"]
		and _birth(64, HERO_BODY, 0, BASE + Vector2i(-80, 0), sector, true)["appended"]
		and _birth(65, HERO_BODY, 0, BASE + Vector2i(1080, 0), sector, true)["appended"]
		and _birth(66, HERO_BODY, 0, BASE + Vector2i(0, 99), sector, true)["appended"]
		and _birth(67, HERO_BODY, 0, BASE + Vector2i(0, 100), sector, true)["appended"],
		"the boundary rows are all born inside the same real sector")
	var sum := items.shadow_radius_of(ATTACK) + items.shadow_radius_of(HERO_BODY)
	expect(sum == 100.0, "the mounted radius sum for this pair is the expected 100 raw units")
	var result := owner.range_contacts(BASE, 0, reach, ATTACK, 0)
	# 62 and 67 sit exactly ON the radius sum; 8118420's comparison is strict.
	expect(result["contacts"] == PackedInt32Array([61, 63, 64, 65, 66, 61, 63, 64, 65, 66]),
		"distance equal to the radius sum is excluded, one raw unit inside is admitted")
	result = owner.range_contacts(BASE, 0, BASE, ATTACK, 0)
	expect(result["contacts"] == PackedInt32Array([64, 66, 64, 66]),
		"a zero-length segment measures against the single point with the same strict bound")
	for reference in [61, 62, 63, 64, 65, 66, 67]:
		expect(owner.unregister(reference).has("ok"), "boundary row %d retires" % reference)


## Swap-with-last on destroy and on a sector move, unchanged order on a
## same-sector move, and the refused-operation contracts.
func _retire_and_moves() -> void:
	var reach := BASE + Vector2i(1000, 0)
	expect(_birth(70, HERO_BODY, 0, BASE + Vector2i(30, 10), sector, true)["appended"]
		and _birth(71, HERO_BODY, 0, BASE + Vector2i(30, 30), sector, true)["appended"]
		and _birth(72, HERO_BODY, 0, BASE + Vector2i(30, 50), sector, true)["appended"],
		"three warm rows enter in append order [70,71,72]")
	expect(owner.unregister(70).has("ok"), "destroy erases the head row first")
	expect(owner.range_contacts(BASE, 0, reach, ATTACK, 0)["reference"] == 72,
		"811788C's swap-with-last puts the former tail in the destroyed head's slot")
	expect(_birth(73, HERO_BODY, 0, BASE + Vector2i(30, 70), sector, true)["appended"],
		"a fourth row enters behind the survivors")
	var placed := owner.set_point(72, Movement.cell_to_world(Vector2(NEIGHBOUR_CELL.x + 5, NEIGHBOUR_CELL.y + 1)), 0)
	expect(placed.get("sector") == neighbour, "set_point relocates the stored lane with the point")
	var moved := owner.move(72, sector, neighbour, true)
	expect(moved.get("appended") == true, "the sector move re-enters the row in the new lane")
	expect(owner.range_contacts(BASE, 0, reach, ATTACK, 0)["reference"] == 73,
		"a third party's sector move swaps the former tail into its slot before the middle row")
	expect(owner.move(73, sector, sector, true).get("same_sector") == true,
		"a same-lane move returns before touching the vectors")
	expect(owner.range_contacts(BASE, 0, reach, ATTACK, 0)["reference"] == 73,
		"a same-lane move left the order untouched")
	for reference in [999, 70]:
		expect(owner.move(reference, sector, neighbour, true).has("error"),
			"move refuses reference %d without a live ref table row" % reference)
	expect(owner.append(999, sector).has("error") and owner.erase(sector, 999).has("error"),
		"append and erase refuse unknown reference rows")


## Warm push stays query-eligible, flag bit4 excludes, and the layer filter
## reads the START point's layer only.
func _pushed_and_filters() -> void:
	var reach := BASE + Vector2i(1000, 0)
	expect(owner.set_flags20(73, 0x2).has("ok"), "811543A's push writes flags without erasing")
	expect(owner.range_contacts(BASE, 0, reach, ATTACK, 0)["reference"] == 73,
		"a pushed member is still a query candidate and can shadow the hit")
	expect(owner.set_flags20(73, 0x6).has("ok"), "the flags write keeps the push bit and adds bit4")
	var result := owner.range_contacts(BASE, 0, reach, ATTACK, 0)
	expect(result["reference"] == 71 and not result["contacts"].has(73),
		"flags20 bit4 excludes a member from 8118420's only flags filter")
	expect(owner.set_flags20(73, 0).has("ok"), "the pop tail restores the in-world row")
	result = owner.range_contacts(BASE, 1, reach, ATTACK, 0)
	expect(result["contacts"].size() == 0 and result["reference"] == 0,
		"the layer filter compares against the start point's layer only and empties the walk")
	expect(owner.unregister(71).has("ok") and owner.unregister(73).has("ok"),
		"the filter phase rows retire before the rebuild phase")


## 811A9AE: the whole array clears and every in-world row re-appends by
## ascending ref, pushed rows excluded, kind12 admitted without a gate.
func _cold_rebuild() -> void:
	var reach := BASE + Vector2i(1000, 0)
	expect(_birth(104, HERO_BODY, 0, BASE + Vector2i(50, 10), sector, true)["appended"]
		and _birth(102, HERO_BODY, 0, BASE + Vector2i(50, 30), sector, true)["appended"]
		and _birth(103, HARDHIT_FX, 0x10000000, BASE + Vector2i(50, 50), sector, true)["appended"]
		and _birth(101, HERO_BODY, 0, BASE + Vector2i(50, 70), sector, true)["appended"],
		"warm order enters scrambled as [104,102,103,101]")
	expect(owner.set_flags20(104, 0x2).has("ok"), "a warm member is pushed without erasing")
	expect(owner.range_contacts(BASE, 0, reach, ATTACK, 0)["reference"] == 104,
		"the pushed head still shadows before the cold rebuild")
	expect(owner.rebuild().has("ok"), "the cold world-load rebuild runs over the ref table")
	var result := owner.range_contacts(BASE, 0, reach, ATTACK, 0)
	expect(result["contacts"] == PackedInt32Array([101, 102, 103, 101, 102, 103])
		and result["reference"] == 101 and not result["contacts"].has(104),
		"the cold rebuild discards warm order for ascending ref and excludes the pushed row")
	expect(result["contacts"].has(103),
		"811A9AE admits the kind12 row through 8117788 without 8115618's resident gate")


## 80EEDA8: one sector renormalizes to ascending ref while other sectors
## keep their order; the resident gate drops kind12 rows at the actual
## pre-activation stream-in condition; stale pushed entries survive in place.
func _stream_in_renormalize() -> void:
	var reach := BASE + Vector2i(1000, 0)
	var lane_start := Movement.cell_to_world(Vector2(NEIGHBOUR_CELL))
	var lane_end := lane_start + Vector2i(1000, 0)
	expect(owner.erase(sector, 102).has("ok") and owner.append(102, sector)["appended"],
		"warm churn breaks ascending order in one sector only")
	expect(owner.renormalize_sector(sector, {sector: true}).has("ok"),
		"the sector re-place runs with its lane resident")
	var result := owner.range_contacts(BASE, 0, reach, ATTACK, 0)
	expect(result["contacts"] == PackedInt32Array([101, 102, 103, 101, 102, 103]),
		"the data-load re-place renormalizes this sector back to ascending ref")
	result = owner.range_contacts(lane_start, 0, lane_end, ATTACK, 0)
	expect(result["start_lane"] == neighbour and result["reference"] == 5,
		"the untouched neighbour sector keeps its own rebuilt order and head")
	expect(owner.erase(sector, 102).has("ok") and owner.append(102, sector)["appended"],
		"the stream-in phase churns the sector again")
	expect(owner.renormalize_sector(sector, {}).has("ok"),
		"the re-place runs at the actual stream-in condition, before activation sets the resident bit")
	result = owner.range_contacts(BASE, 0, reach, ATTACK, 0)
	expect(result["contacts"] == PackedInt32Array([101, 102, 101, 102]) and not result["contacts"].has(103),
		"8115618 drops the kind12 row when its lane is not resident, exactly at stream-in")
	expect(owner.renormalize_sector(sector, {sector: false}).has("ok"),
		"a resident map entry carrying false is honoured as not resident")
	result = owner.range_contacts(BASE, 0, reach, ATTACK, 0)
	expect(result["contacts"] == PackedInt32Array([101, 102, 101, 102]) and not result["contacts"].has(103),
		"the explicit false resident state still drops the kind12 row at re-place")
	# Stale pushed entries are skipped by the pass and survive the swaps.
	expect(_birth(203, HERO_BODY, 0, BASE + Vector2i(60, 50), sector, true)["appended"]
		and _birth(201, HERO_BODY, 0, BASE + Vector2i(60, 10), sector, true)["appended"]
		and _birth(202, HERO_BODY, 0, BASE + Vector2i(60, 30), sector, true)["appended"],
		"warm order enters as [101,102,203,201,202] after the churn")
	expect(owner.set_flags20(201, 0x2).has("ok"), "the middle row is pushed in place")
	expect(owner.renormalize_sector(sector, {sector: true}).has("ok"), "the pass skips the pushed row")
	result = owner.range_contacts(BASE, 0, reach, ATTACK, 0)
	expect(result["contacts"] == PackedInt32Array([103, 101, 202, 201, 102, 203, 103, 101, 202, 201, 102, 203]),
		"the stale pushed entry survives the re-place while the resident gate re-admits the dropped kind12 row")


## The mounted resolver alias control: gx == size.x flattens to gy*100+gx and
## aliases row gy+1's x=0 sector in the raw World reader, so the owner must
## bound lanes by the mounted world size and resolve the off-world point to
## lane 0. The signed reference bound must refuse a truncating ref atomically
## while the highest reachable ref keeps its true value through membership.
func _off_world_and_bounds() -> void:
	var row := -1
	for y in 99:
		if world.has_sector(0, y) and world.has_sector(0, y + 1):
			row = y
			break
	expect(row >= 0, "the mounted world has an occupied x=0 row pair for the alias control")
	if row < 0:
		return
	var aliased := world.native_id_at(0, row + 1)
	expect(aliased != 0 and world.native_id_at(world.size.x, row) == aliased,
		"the raw resolver really aliases gx==size.x into the next row's x=0 sector %d" % aliased)
	var off_world := Movement.cell_to_world(Vector2(world.size.x * 64 + 32, row * 64 + 32))
	expect(owner.register(301, HERO_BODY, 0, off_world, 0).has("ok"),
		"the off-world row registers in the ref table")
	var placed := owner.set_point(301, off_world, 0)
	expect(not placed.has("error") and placed.get("sector") == 0,
		"placement of the off-world point resolves lane 0, not the aliased sector")
	var result := owner.range_contacts(off_world, 0, off_world + Vector2i(100, 0), ATTACK, 0)
	expect(result["start_lane"] == 0 and result["end_lane"] == 0 and result["contacts"].size() == 0,
		"an off-world contact resolves both lanes to 0 and walks nothing")
	expect(owner.register(0x80000000, HERO_BODY, 0, BASE + Vector2i(20, 20), 0).has("error"),
		"a ref beyond the signed packed-array bound is refused at registration")
	expect(owner.set_point(0x80000000, BASE, 0).has("error"),
		"the refused ref stored nothing: no live row exists for it")
	var high := 0x7ffffffe
	expect(_birth(high, HERO_BODY, 0, BASE + Vector2i(10, 10), sector, true)["appended"],
		"the highest reachable signed ref becomes a member")
	result = owner.range_contacts(BASE, 0, BASE + Vector2i(1000, 0), ATTACK, high)
	expect(result["pick"] == 6 and result["reference"] == high,
		"the true untruncated high reference is selected from its bucket position")


func _birth(reference: int, definition: int, flags20: int, position: Vector2i,
		lane: int, resident: bool) -> Dictionary:
	var born := owner.register(reference, definition, flags20, position, 0)
	if born.has("error"):
		return born
	return owner.move(reference, 0, lane, resident)
