class_name Walkable
extends RefCounted
## Support-aware cell admission from the actor's authored grid or base terrain.
## Native actor admission: LGP0x08230C90, ENG0x004EBCA0, RUS0x004EC0B0.
## The world-query companion is NOT the ordinary actor's collision gate.
## Observed route hero/novice have movement flags0 and no active effects.
## Unmodeled class2 privileges fail closed; recovered script coordinate patches
## consume live raw state. High9/10 selects liquid art, not a movement veto.

## Sectors searched behind (and including) the queried cell's own sector, in
## both x and y -- the search block is (SEARCH_BACK+1) x (SEARCH_BACK+1)
## sectors, walked in ASCENDING sector-key order (gy*100+gx). Region records
## are anchored inside their own owning sector (sacred.gd Regions._init's
## `Rect2i(lo, ...).has_point(cell)` check) but their grid can extend past
## that sector's edge -- sector 64,39 alone carries four co-located 50x55
## grids (sacred.gd:389), the largest measured extent. SEARCH_BACK=1 gives a
## 128x128-cell search span, comfortably past that measured max with room to
## grow before this bound needs revisiting -- validated at cache time by
## _validate_span() below rather than assumed.
const SEARCH_BACK := 1

## Out-of-range / uncovered-cell return value, the house accessor rule
## ("out of range returns the empty value, never an error"). Numerically
## equal to Sacred.Regions.EMPTY (== 0); spelled as a local constant rather
## than that qualified name so this file's allowlist stays exactly the
## three open classes when grepped for "Regions.(FLOOR|DOOR|STEP)" versus
## "Regions.(WALL|EMPTY)" treated as open -- an allowlist that also had to
## spell the blocked names for plumbing reasons would be harder to audit at
## a glance for exactly this file's one job.
const _UNCOVERED := 0

var _world: Sacred.World
var _region_cache: Dictionary = {}   ## sector key (gy*100+gx) -> Sacred.Regions or null (a cached miss)
## sector key -> PackedByteArray of the sector's 64x64 WldxEntry +0x1f HIGH
## nibbles, the animated-liquid material selector (row 669).
var _liquid_cache: Dictionary = {}
## sector key -> PackedByteArray of the sector's 64x64 WldxEntry +0x1f LOW
## nibbles, the admission class the Gold predicate consumes (W1).
var _class_cache: Dictionary = {}
## sector key -> PackedByteArray of the sector's 64x64 WldxEntry +0x1e bytes,
## the cell-by-cell flag byte (world-sectors.md). Bit 3 (0x08) is an admission
## blocker in the Gold predicate; bit 2 (0x04) marks the save-driven override
## cells that P1's save schema will key.
var _door_cache: Dictionary = {}
## Bound by Sim for the actor being queried; never copied from the focus to NPCs.
var interior: Interior = null
var support_ref: int = 0
var support_layer: int = 0

func _init(world: Sacred.World) -> void:
	_world = world


## The class of one WORLD cell -- not region-local -- as Sacred.Regions'
## symbolic enum, never the raw byte (only the low nibble is decoded;
## sacred.gd:431-438). Out of range, or covered by no region at all, returns
## Sacred.Regions.EMPTY, matching the house accessor rule (out-of-range
## returns the empty value, never an error).
##
## When more than one region covers a cell -- the storey case, the
## co-located 0xd_/0xe_ grids sector 64,39 shows -- the first match in
## ascending sector-key order, then Regions.list order, wins.
##
## ponytail: the 0xd_/0xe_ family split (storey or inside/outside, per
## sacred.gd:388-390) is undecoded, so this file cannot yet tell two stacked
## storeys apart -- it takes whichever region query order finds first. The
## upgrade path is decoding that family split; the four co-located grids in
## sector 64,39 are the sample to decode it from.
func class_at(cx: int, cy: int) -> int:
	var sx := int(floor(float(cx) / float(Sacred.SECT)))
	var sy := int(floor(float(cy) / float(Sacred.SECT)))
	for dy in range(-SEARCH_BACK, 1):
		var gy := sy + dy
		if gy < 0:
			continue
		for dx in range(-SEARCH_BACK, 1):
			var gx := sx + dx
			if gx < 0:
				continue
			var regions := _regions_for(gx, gy)
			if regions == null:
				continue
			for r: Dictionary in regions.list:
				var anchor: Vector2i = r["cell"]
				var size: Vector2i = r["size"]
				var lx := cx - anchor.x
				var ly := cy - anchor.y
				if lx >= 0 and ly >= 0 and lx < size.x and ly < size.y:
					return Sacred.Regions.cell_class(r, lx, ly)
	return _UNCOVERED


## The allowlist itself, over a class rather than a cell -- exposed
## separately so a caller can test a class it already has without a second
## lookup. Written as four separate returns, one open class per line, so
## the allowlist is exactly as wide as it looks on a `grep -c` audit of this
## file -- one collapsed boolean expression would hide behind a single
## matched line.
static func class_is_open(cls: int) -> bool:
	if cls == Sacred.Regions.FLOOR:
		return true
	if cls == Sacred.Regions.DOOR:
		return true
	if cls == Sacred.Regions.OPEN:
		return true
	return cls == Sacred.Regions.STEP


## The actual support record decides admission, including raw class0. First
## region coverage formerly blocked outdoor exit cells3226,2520/2521 because
## the chapel rectangle also covers them with zero-filled child records.
func is_open(cx: int, cy: int) -> bool:
	return is_open_at_support(cx, cy, support_ref, support_layer)

## Steering/other actor queries supply their own identity without replacing
## the bound focus context used by PathWindow and ordinary destination checks.
func is_open_at_support(cx: int, cy: int, actual_support: int, layer: int) -> bool:
	if interior == null:
		return _terrain_open(cx, cy)
	var data := interior.navigation_cell(Vector2i(cx, cy), actual_support, layer)
	if data.size() != Sacred.CELL:
		return false
	# Script patches override the admission predicate, not the authored class.
	# LGP 08230C90 resolves cTrigger.state&1 after ordinary terrain admission.
	var trigger := interior.triggers.script_trigger_at(Vector2i(cx, cy), layer) if interior.triggers != null else -1
	if trigger >= 0:
		return (interior.state(trigger) & 1) != 0
	var cls := data[31] & 15
	return cls != 1 and cls != 2 and (data[30] & 8) == 0


func _regions_for(gx: int, gy: int) -> Sacred.Regions:
	var key := gy * 100 + gx
	if _region_cache.has(key):
		return _region_cache[key]
	var regions: Sacred.Regions = null
	if _world != null and _world.has_sector(gx, gy):
		var stream := _world.sector(gx, gy)
		if not stream.is_empty():
			var r := Sacred.Regions.new(stream, gx, gy)
			_validate_span(r, gx, gy)
			regions = r
	_region_cache[key] = regions   ## cache the miss too -- an absent sector is not re-inflated on every query
	return regions


## Same unprivileged actor gate when no Interior reader is bound. Coordinate
## overrides and native flag/effect-based class2 privileges are not synthesized
## from object flags, actor type or a generic world-query companion.
func _terrain_open(cx: int, cy: int) -> bool:
	if _world == null:
		return false
	var sx := int(floor(float(cx) / float(Sacred.SECT)))
	var sy := int(floor(float(cy) / float(Sacred.SECT)))
	if sx < 0 or sy < 0 or sx >= 100 or sy >= 100:
		return false
	var lx := cx - sx * Sacred.SECT
	var ly := cy - sy * Sacred.SECT
	if lx < 0 or ly < 0 or lx >= Sacred.SECT or ly >= Sacred.SECT:
		return false
	var classes := _class_nibbles_for(sx, sy)
	if classes.is_empty():
		return false
	var flags := _door_bytes_for(sx, sy)
	if flags.is_empty():
		return false
	var i := ly * Sacred.SECT + lx
	var c: int = classes[i]
	return c != 1 and c != 2 and (flags[i] & 0x08) == 0


## WldxEntry +0x1f LOW nibble (the admission class) for every cell of one
## sector, row-major, or empty if the sector is absent. Same caching posture
## as the other planes; separate cache because the high nibble (liquid) and
## this low nibble are read by different consumers.
func _class_nibbles_for(gx: int, gy: int) -> PackedByteArray:
	var key := gy * 100 + gx
	if _class_cache.has(key):
		return _class_cache[key]
	var out := PackedByteArray()
	if _world != null and _world.has_sector(gx, gy):
		var stream := _world.sector(gx, gy)
		if not stream.is_empty():
			var n := Sacred.SECT * Sacred.SECT
			out.resize(n)
			for i in n:
				out[i] = stream[32 + i * Sacred.CELL + 0x1f] & 0x0F
	_class_cache[key] = out
	return out


## Renderer material query only: +0x1f high nibble9/10 selects animated liquid.
## Native ordinary actor admission uses the independently authored LOW class
## and flag8. A bridge deck can retain liquid art while its class0 permits travel.
func is_liquid(cx: int, cy: int) -> bool:
	if _world == null:
		return false
	var sx := int(floor(float(cx) / float(Sacred.SECT)))
	var sy := int(floor(float(cy) / float(Sacred.SECT)))
	if sx < 0 or sy < 0 or sx >= 100 or sy >= 100:
		return false
	var nibbles := _liquid_nibbles_for(sx, sy)
	if nibbles.is_empty():
		return false
	var lx := cx - sx * Sacred.SECT
	var ly := cy - sy * Sacred.SECT
	if lx < 0 or ly < 0 or lx >= Sacred.SECT or ly >= Sacred.SECT:
		return false
	var h := nibbles[ly * Sacred.SECT + lx]
	return h == 9 or h == 10


## WldxEntry +0x1f HIGH nibble for every cell of one sector, row-major, or an
## empty array if the sector is absent. Same shape and caching posture as
## _terrain_bytes_for below, including caching the miss.
func _liquid_nibbles_for(gx: int, gy: int) -> PackedByteArray:
	var key := gy * 100 + gx
	if _liquid_cache.has(key):
		return _liquid_cache[key]
	var out := PackedByteArray()
	if _world != null and _world.has_sector(gx, gy):
		var stream := _world.sector(gx, gy)
		if not stream.is_empty():
			var n := Sacred.SECT * Sacred.SECT
			out.resize(n)
			for i in n:
				out[i] = stream[32 + i * Sacred.CELL + 0x1f] >> 4
	_liquid_cache[key] = out
	return out


## WldxEntry +0x1e (the cell flag byte) for every cell of one sector, in
## row-major order, or empty if the sector is absent. Bit 3 (0x08) is an
## admission blocker in the Gold predicate; bit 2 (0x04) marks the
## save-driven override cells that P1's save schema will key.
func _door_bytes_for(gx: int, gy: int) -> PackedByteArray:
	var key := gy * 100 + gx
	if _door_cache.has(key):
		return _door_cache[key]
	var out := PackedByteArray()
	if _world != null and _world.has_sector(gx, gy):
		var stream := _world.sector(gx, gy)
		if not stream.is_empty():
			var n := Sacred.SECT * Sacred.SECT
			out.resize(n)
			for i in n:
				out[i] = stream[32 + i * Sacred.CELL + 0x1e]
	_door_cache[key] = out
	return out


## Runtime check, not assert() -- assert() is stripped from release builds
## and this relation must hold in every build, the same posture Sim._init
## takes for its radius ordering (sim.gd:69-70).
func _validate_span(r: Sacred.Regions, gx: int, gy: int) -> void:
	var span := (SEARCH_BACK + 1) * Sacred.SECT
	for reg: Dictionary in r.list:
		var size: Vector2i = reg["size"]
		if size.x > span or size.y > span:
			push_error("Walkable: region at sector %d,%d cell %s size %s exceeds the %dx%d search-block span -- SEARCH_BACK is too small" % [
				gx, gy, reg["cell"], size, span, span])


## For one sector: flood-fills 4-connected over the union of that sector's
## OWN region cells (never a neighbour sector's), restricted to the
## allowlist, and returns the largest connected component as
## {"seed": Vector2i, "count": int, "bbox": Rect2i}, or {} if the sector has
## no region data or no open cell at all.
##
## Deterministic: candidate cells are sorted (y then x) before flood-filling,
## so BFS always starts from the lowest unvisited cell in that order and a
## tie between two equal-size components is broken by whichever is found
## first in that same order -- never by Dictionary iteration order, which
## Godot does not guarantee stays insertion-order across engine versions.
func largest_component(gx: int, gy: int) -> Dictionary:
	var regions := _regions_for(gx, gy)
	if regions == null or regions.list.is_empty():
		return {}
	var open_set: Dictionary = {}   ## Vector2i -> true
	for r: Dictionary in regions.list:
		var anchor: Vector2i = r["cell"]
		var size: Vector2i = r["size"]
		for y in size.y:
			for x in size.x:
				var wc := anchor + Vector2i(x, y)
				if open_set.has(wc):
					continue   # first region in list order wins -- same storey precedence as class_at()
				if class_is_open(Sacred.Regions.cell_class(r, x, y)):
					open_set[wc] = true
	if open_set.is_empty():
		return {}
	var cells: Array = open_set.keys()
	cells.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		if a.y != b.y:
			return a.y < b.y
		return a.x < b.x)

	var visited: Dictionary = {}
	var best_seed := Vector2i.ZERO
	var best_count := 0
	var best_bbox := Rect2i()
	const NEIGHBOURS := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	for c: Vector2i in cells:
		if visited.has(c):
			continue
		var queue: Array[Vector2i] = [c]
		visited[c] = true
		var count := 0
		var minx := c.x
		var maxx := c.x
		var miny := c.y
		var maxy := c.y
		var qi := 0
		while qi < queue.size():
			var cur: Vector2i = queue[qi]
			qi += 1
			count += 1
			minx = mini(minx, cur.x)
			maxx = maxi(maxx, cur.x)
			miny = mini(miny, cur.y)
			maxy = maxi(maxy, cur.y)
			for d: Vector2i in NEIGHBOURS:
				var n := cur + d
				if open_set.has(n) and not visited.has(n):
					visited[n] = true
					queue.append(n)
		if count > best_count:
			best_count = count
			best_seed = c
			best_bbox = Rect2i(minx, miny, maxx - minx + 1, maxy - miny + 1)
	return {"seed": best_seed, "count": best_count, "bbox": best_bbox}


## Scans a bounded, deterministic (2*radius+1)^2 sector square centred on
## `centre`, in ascending sector-key order, and returns the largest
## walkable component found in any of them, tie-broken by the LOWER sector
## key (guaranteed by scanning in ascending order and only replacing the
## current best on a STRICTLY greater count). radius=5 -> an 11x11 square,
## ~120 stream inflations -- mirrors main.gd._first_real_record_id()
## (240-249), which scans for the first record that resolves to real art
## rather than picking blindly.
##
## push_error()s and returns {} if every scanned sector yields an empty
## component, rather than spawning somewhere arbitrary -- region grids cover
## only a small fraction of the world, so an empty result is a real
## possibility, not a bug, and must be reported rather than silently
## defaulted.
func derive_spawn(centre: Vector2i, radius: int = 5) -> Dictionary:
	var best: Dictionary = {}
	var scanned := 0
	for dy in range(-radius, radius + 1):
		var gy := centre.y + dy
		if gy < 0 or gy >= 100:
			continue
		for dx in range(-radius, radius + 1):
			var gx := centre.x + dx
			if gx < 0 or gx >= 100:
				continue
			scanned += 1
			var comp := largest_component(gx, gy)
			if comp.is_empty():
				continue
			if best.is_empty() or int(comp["count"]) > int(best["count"]):
				best = comp
				best["sector"] = Vector2i(gx, gy)
	if best.is_empty():
		push_error("Walkable.derive_spawn: every scanned sector (%d, radius %d around %d,%d) yielded an empty walkable component" % [
			scanned, radius, centre.x, centre.y])
		return {}
	best["sectors_scanned"] = scanned
	return best
