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
## Preserve the scoped sector policy; dialogue's main-quest grant does not
## qualify sector CreateObj placement. Opcode 115 is admitted ONLY through
## this sector boundary, as the MakeGroup name consumer: the cast stages the
## reached declarations in the current admission scratch and the VM applies
## each record as a no-op. The remaining MakeGroup branches (ECS pick,
## weapon pools) stay unimplemented, and every other caller still skips or
## refuses 115 through SKIP_OPS.
const SKIP_OPS: PackedInt32Array = [8, 115]
const NAME_ADMITTED: Dictionary = {ScriptVM.OP_MAKE_GROUP: "validate_make_group"}

static func _prepare_sector(vm: ScriptVM, records: Array, cast: QuestCast,
		resolve_call: Callable = Callable()) -> Dictionary:
	# Keep only sector CreateObj placements with an actual owner.
	for i in records.size():
		if records[i].get("region_phase", false):
			if records[i]["op"] == 115:
				vm.refused_op = 115
				return {"ok": false}
		elif records[i]["op"] == ScriptVM.OP_CREATE_OBJECT and not cast.owns_sector_object_record(records[i]["offset"]):
			records[i] = {"op": ScriptVM.OP_NOP, "args": []}
	return vm.prepare_records(records, cast, PackedInt32Array(), resolve_call, NAME_ADMITTED)


## Both authored vectors form one admission boundary, in native order.
static func transition_records(vec: Sacred.Vectoren, code: PackedByteArray, name: String,
		vm: ScriptVM) -> Dictionary:
	var spans := vec.transition_procedures(name)
	var selected: Array[Dictionary] = []
	for span: Dictionary in spans:
		var offset := int(span["offset"])
		var length := int(span["length"])
		if offset < 0 or length < 0 or offset + length > code.size(): return {"ok": false}
		var records := vm.decode(code, offset, length)
		if records.is_empty() and length != 0: return {"ok": false}
		selected.append_array(records)
	return {"ok": true, "records": selected, "spans": spans}


static func run_proc(vec: Sacred.Vectoren, code: PackedByteArray, name: String,
		cast: QuestCast, vm: ScriptVM) -> Dictionary:
	var selected := transition_records(vec, code, name, vm)
	if not selected["ok"]: return {"ok": false, "ran": false, "refused_op": -1}
	if selected["spans"].is_empty(): return {"ok": true, "ran": false}
	var proc: Dictionary = selected["spans"][0]
	var match_sector := RegEx.create_from_string("^Sector(\\d+)(Init|Enter|Exit)$").search(name)
	if match_sector != null and match_sector.get_string(1).length() >= 4:
		var digits := match_sector.get_string(1)
		cast.source_sector = Vector2i(int(digits.left(digits.length() - 3)), int(digits.right(3)))
	var prepared := vm.prepare_records(selected["records"], cast, SKIP_OPS)
	var ok: bool = prepared["ok"] and vm.run_prepared(prepared["records"], cast)
	return {"ok": ok, "ran": ok, "refused_op": vm.refused_op if not ok else -1,
		"offset": int(proc["offset"]), "length": int(proc["length"])}


## Sector entry, retail's two-phase shape (the log shows BOTH for one
## entry): initSector runs the Init procedure once per session's first
## entry, then enterSector runs Enter on every entry -- both feed the same
## cast. The caller owns which phases have already run.
static func enter_sector(vec: Sacred.Vectoren, code: PackedByteArray,
		gx: int, gy: int, first_time: bool, cast: QuestCast, vm: ScriptVM,
		before_enter: Callable = Callable(), region_hooks: Dictionary = {}) -> Dictionary:
	# One entry is one preflight boundary. Enter refusal cannot leave Init's
	# world declarations committed without a visited-sector identity.
	var bootstrap := cast.prince_guard_bootstrap(vm, Vector2i(gx, gy))
	if not bootstrap["ok"]:
		return {"ok": false, "ran": false, "refused_op": ScriptVM.OP_CREATE_TRIGGER}
	var selected: Array[Dictionary] = []
	selected.assign(region_hooks.get("Exit", []))
	selected.append_array(bootstrap["records"])
	var phases: Array[String] = ["Enter"]
	if first_time or region_hooks.has("Init"):
		phases.push_front("Init")
	var ran := region_hooks.has("Exit")
	for phase: String in phases:
		for record: Dictionary in region_hooks.get(phase, []):
			record["region_phase"] = true
			selected.append(record)
			ran = true
		if phase == "Init" and not first_time: continue
		var body := transition_records(vec, code, proc_name(gx, gy, phase), vm)
		if not body["ok"]: return {"ok": false, "ran": false, "refused_op": -1}
		selected.append_array(body["records"])
		ran = ran or not body["spans"].is_empty()
	var resolver := Callable(cast.dialogue, "_resolve_named_call") \
		if region_hooks.has("Init") or region_hooks.has("Enter") else Callable()
	var prepared := _prepare_sector(vm, selected, cast, resolver)
	if not prepared["ok"]:
		return {"ok": false, "ran": false, "refused_op": vm.refused_op}
	if before_enter.is_valid() and not bool(before_enter.call()):
		return {"ok": false, "ran": false, "refused_op": -1}
	var ok := vm.run_prepared(prepared["records"], cast)
	return {"ok": ok, "ran": ran and ok, "refused_op": vm.refused_op if not ok else -1}
