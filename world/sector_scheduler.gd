class_name SectorScheduler
extends RefCounted
## S1: resolves the named Sector/Region procedures retail's interpreter runs
## as the player's view moves (script-bytecode.md: cInterpretSQW::initSector
## -> WorkFunktion "Sector50039Init"; 11,414 Sector* + 128 Region* symbols
## in the Seraphim's vectoren.bin). The procedures are ordinary FunkCode,
## run through the same ScriptVM/QuestCast the quest hooks use.
##
## Naming, transcribed from retail's own log: sector procedures are
## `Sector<x><y><Phase>` with the sector cell /64 printed %02d%03d -- the
## start cell 3236,2511 is sector 50,39, hence "Sector50039Init". Region
## procedures are `Region<n><Phase>`.

## The procedure name for a sector or region phase. For regions pass
## region_id and is_region=true (the sector x/y are ignored).
static func proc_name(a: int, b: int, phase: String, is_region: bool = false) -> String:
	if is_region:
		return "Region%d%s" % [a, phase]
	return "Sector%02d%03d%s" % [a, b, phase]


## Resolve and run one procedure into cast. Missing procedures are successful
## no-work entries; unsupported execution is an explicit failure, never absence.
## refused_op retains the VM's refusal evidence.
## Retail's dispatcher skips these decoded, side-effect-free-at-VM-level
## opcodes (E2 gates); sector procedures lean on them.
const SKIP_OPS: PackedInt32Array = [8, 115]


static func run_proc(vec: Sacred.Vectoren, code: PackedByteArray, name: String,
		cast: QuestCast, vm: ScriptVM) -> Dictionary:
	var proc: Dictionary = vec.procedure(name)
	if proc.is_empty():
		return {"ok": true, "ran": false}
	var match_sector := RegEx.create_from_string("^Sector(\\d+)(Init|Enter|Exit)$").search(name)
	if match_sector != null and match_sector.get_string(1).length() >= 4:
		var digits := match_sector.get_string(1)
		cast.source_sector = Vector2i(int(digits.left(digits.length() - 3)), int(digits.right(3)))
	var ok: bool = vm.run(code, int(proc["offset"]), int(proc["length"]), cast, SKIP_OPS)
	return {"ok": ok, "ran": ok, "refused_op": vm.refused_op if not ok else -1,
		"offset": int(proc["offset"]), "length": int(proc["length"])}


## Sector entry, retail's two-phase shape (the log shows BOTH for one
## entry): initSector runs the Init procedure once per session's first
## entry, then enterSector runs Enter on every entry -- both feed the same
## cast. The caller owns which phases have already run.
static func enter_sector(vec: Sacred.Vectoren, code: PackedByteArray,
		gx: int, gy: int, first_time: bool, cast: QuestCast, vm: ScriptVM,
		before_enter: Callable = Callable()) -> Dictionary:
	# One entry is one preflight boundary. Enter refusal cannot leave Init's
	# world declarations committed without a visited-sector identity.
	var selected: Array[Dictionary] = []
	var phases: Array[String] = ["Enter"]
	if first_time:
		phases.push_front("Init")
	var ran := false
	for phase: String in phases:
		var proc: Dictionary = vec.procedure(proc_name(gx, gy, phase))
		if proc.is_empty():
			continue
		var offset := int(proc["offset"])
		var length := int(proc["length"])
		if offset < 0 or length < 0 or offset + length > code.size():
			return {"ok": false, "ran": false, "refused_op": -1}
		var records := vm.decode(code, offset, length)
		if records.is_empty() and length != 0:
			return {"ok": false, "ran": false, "refused_op": -1}
		selected.append_array(records)
		ran = true
	var prepared := vm.prepare_records(selected, cast, SKIP_OPS)
	if not prepared["ok"]:
		return {"ok": false, "ran": false, "refused_op": vm.refused_op}
	if before_enter.is_valid() and not bool(before_enter.call()):
		return {"ok": false, "ran": false, "refused_op": -1}
	var ok := vm.run_prepared(prepared["records"], cast)
	return {"ok": ok, "ran": ran and ok, "refused_op": vm.refused_op if not ok else -1}
