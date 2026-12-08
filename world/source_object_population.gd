extends RefCounted
## Query-specific source cObject population, independent of static presentation.
## A StartCode catalogue is NOT a population: Dialogue.bootstrap imports passive
## declarations and never executes OP8. Only record_birth() records a committed
## constructor/spatial insertion. Native refs must come from the session allocator.
##
## Proof: Linux811809A (00013:10672..10785), ENG5FF7C0 (00015:9619+),
## RUS5FFD10 (00015:8457+) scan spatial sector vectors, not world/static.pak.
## Door81C7BCE (00016:17509..17638), ENG4D4800/RUS4D4C10, scans the
## script29968 sector|FFFF0000 index, kind10, actual object+52 cTrigger,
## signed state>=0, flags&2000, state&1 clear, layer equality or0/1 equivalence.
## Linux82C2922 (00018:25761+) indexes only actual kind10 refs; OP8 does
## this at8283 only during startup. Static art is never inserted by this module.
##
## The ordinary boundary can certify NO869 without pretending all other objects
## have been implemented: census every static and every OP8 in StartCode and its
## OP22 procedure closure. Unexecuted declarations are an over-approximation for
## absence only, NEVER births. Native direct869 birth is art1044 (Linux00019:
## 18588..18625, ENG00010:8516); ordinary melee admits no combat-art producer.
## FX factories (Linux00020:18914,00035:5948) instantiate the requested type;
## corpse requests780/781/789/907/908 do not implicitly construct869.
## Native create's type remap815E344 (Linux00015:6281..6331) maps only
## 3999/5056..5064 to5140..5172; it cannot alias another declaration to869.
## Load-world/save imports, arbitrary OP8, combat arts and unadmitted native
## producers are outside this certificate and must pass admit_producer BEFORE
## mutation. The session persists this dictionary in native_world.context.

const SCHEMA := 1
const BOUNDARY := "ordinary-seraphim-quest9"
const CONTEXT_KEY := "corpse_object_population"
const ROWS_KEY := "corpse_objects"
const SOULCATCHER := 869
const CORPSE_FX := [780, 781, 789, 907, 908]
const BLOCKED_PRODUCERS := ["native_art1044", "world_save_import", "unadmitted_createobj8", "unadmitted_native_factory"]
const PLACED_CORPSE_FX := [780, 781, 907, 908]

## FULL cObject flags, not FXOwner's render-phase mask4|800000.
## Base815F812/815F8BE (Linux00015:7053-71) seeds20=2 and52=0;
## ENG4497F0 (00005:131-54), RUS449BA0 (00004:19619-42) agree.
## Kind12 ctor83736F8/ENG5A0A10/RUS5A0CA0 calls that base, then
## 8373D70/ENG5A0C50/RUS5A0EE0 sets10000000, with no4 for these types.
## Manager81129EA/ENG5FB530/RUS5FBA80 adds800 from normalized def+19 bit0
## (= Items.draw_flags bit01000000); accepted pop811577A/5FCCB0/5FD200
## clears2. Creature-only placement mutations do not apply to kind12.
## Particle constructors8430846/8430EF2/84323AC/84449DE clearDWORD124,
## so activation839A016's particle124&1200 never clears10000000 here.
static func corpse_fx_row(type: int, raw: Vector2i, layer: int, support: int,
		reference: int, sector_id: int, items: Sacred.Items,
		placement: Dictionary = {}) -> Dictionary:
	if items == null or type not in PLACED_CORPSE_FX \
			or not items.has_definition(type) or items.native_definition_kind(type) != 12:
		return {"error": "corpse FX factory requires actual admitted type780/781/907/908 kind12 definition"}
	var itembin := 0
	if type != 908 and layer != 0:
		#8113516/ENG5FBA40/RUS5FBF90 resolves layer support44 and
		#conditionally binds52 from the actual BASE container+39 cTrigger.
		#Support44 is NOT a trigger id; its numeric value cannot stand in.
		if support <= 0 or not placement.get("itembin52") is int \
				or int(placement["itembin52"]) < 0 or int(placement["itembin52"]) > 0xffffffff:
			return {"error": "nonzero-layer corpse FX requires actual support44 and observed base-container cTrigger52 binding"}
		itembin = int(placement["itembin52"])
	#Attached908 uses8116B46/ENG5FDE80/RUS5FE3D0: copy owner's position
	#and44 only. It does NOT copy52; the constructor's actual null remains.
	var row := {"type": type, "flags20": _corpse_fx_flags(type, items),
		"position": raw, "layer": layer, "source_reference": reference,
		"sector_id": sector_id, "itembin52": itembin, "door_registered": false,
		"definition_kind": 12, "support_ref": support}
	var reason := _validate_row(row)
	if reason.is_empty():
		reason = _validate_corpse_fx_row(row, items)
	return {"ok": true, "row": row} if reason.is_empty() else {"error": reason}

static func _corpse_fx_flags(type: int, items: Sacred.Items) -> int:
	return 0x10000000 | (0x800 if (items.draw_flags(type) & 0x01000000) != 0 else 0)

static func _validate_corpse_fx_row(row: Dictionary, items: Sacred.Items = null) -> String:
	if row["type"] not in PLACED_CORPSE_FX or not row.get("definition_kind") is int \
			or row["definition_kind"] != 12 or not row.get("support_ref") is int \
			or row["support_ref"] < 0 or row["support_ref"] > 0xffffffff \
			or row["door_registered"] or row["flags20"] not in [0x10000000, 0x10000800]:
		return "corpse FX row lost source kind12/full flags/support identity"
	if row["type"] == 908:
		if row["itembin52"] != 0:
			return "attached908 copies support44, not constructor-null cTrigger52"
	elif row["layer"] == 0:
		if row["support_ref"] != 0 or row["itembin52"] != 0:
			return "ground corpse FX differs from source cleared support44/constructor-null52"
	elif row["support_ref"] == 0:
		return "nonzero-layer corpse FX lost actual support44 placement"
	if items != null and (items.native_definition_kind(row["type"]) != 12 \
			or row["flags20"] != _corpse_fx_flags(row["type"], items)):
		return "corpse FX full object flags differ from actual mounted definition factory operands"
	return ""

## Call once for a NEW ordinary session, before requests/retirement. Not on
## restore: restore retains the saved proof and actual lifetime ledger.
## `start`, `vm`, `table`, `funkcode` are the existing authoritative readers.
## The producer gate remains explicit; this does not execute startup OP8.
static func certify_ordinary(start: RefCounted, vm: RefCounted, table: RefCounted,
		funkcode: PackedByteArray, statics: Sacred.Statics, items: Sacred.Items,
		context: Dictionary, pre_decoded: Array = [],
		pre_decoded_code: PackedByteArray = PackedByteArray()) -> Dictionary:
	if start == null or vm == null or table == null or statics == null or items == null \
			or not bool(start.get("framed_complete")):
		return {"error": "869 absence requires completely framed selected bootstrap, procedure table, mounted statics and definitions"}
	if context.has(CONTEXT_KEY) or context.has(ROWS_KEY):
		return {"error": "object producer boundary is already owned; restore or update the existing lifetime ledger"}
	if items.native_definition_kind(SOULCATCHER) != 12:
		return {"error": "mounted type869 differs from source FX_SOULCATCHER kind12"}
	var source_code: PackedByteArray = start.get("code")
	# Reuse bootstrap's decode only when it is byte-for-byte the same StartCode;
	# any difference falls back to a fresh decode (fail-closed). The shared array
	# is read-only here -- _census_records never mutates it.
	var records: Array = []
	if not pre_decoded.is_empty() and pre_decoded_code == source_code:
		records = pre_decoded
	else:
		records = vm.decode(source_code, 0, source_code.size())
	if records.is_empty():
		return {"error": "869 absence requires complete bootstrap argument decoding"}
	var census := {"object_declarations": 0, "door_declarations": 0, "scopes": {}, "door_offsets": []}
	var reason := _census_records(records, vm, table, funkcode, items, census, {}, "startcode")
	if not reason.is_empty():
		return {"error": reason}
	reason = _static_census(statics)
	if not reason.is_empty():
		return {"error": reason}
	var scopes: Array = census["scopes"].keys()
	scopes.sort()
	var proof := {"schema": SCHEMA, "boundary": BOUNDARY,
		"bootstrap_sha256": _sha256(source_code), "funkcode_sha256": _sha256(funkcode),
		"static_records": statics.count() - 1, "static869_declarations": 0,
		"object_declarations": census["object_declarations"], "bootstrap869_declarations": 0,
		"procedure_scopes": scopes, "door_declarations": census["door_declarations"],
		"door_offsets": census["door_offsets"], "blocked_producers": BLOCKED_PRODUCERS.duplicate(),
		"door_population_complete": false, "door_execution_outcomes": [],
		"execution_serial": 0, "executions": [],
		"refused_producer": ""}
	context[CONTEXT_KEY] = proof
	# Deliberately DO NOT set corpse_objects=[]: this certifies only type869,
	# not a complete empty world and not the absence of actual door objects.
	return {"ok": true, "population": proof}

static func _static_census(statics: Sacred.Statics) -> String:
	var count := statics.count()
	if count <= 1:
		return "869 absence requires the complete nonempty static source table"
	for first in range(1, count, 4096):
		var n := mini(4096, count - first)
		var block := statics.packed_records(first, n)
		# Bulk path: a complete block decodes to int32 words in one native
		# call; each 64-byte record is 16 words, self ID at word 0 and item
		# type at word 1. Signed and unsigned readings agree on both
		# comparisons for every reachable value. Anything short, empty or
		# partial falls through to the per-record path below, unchanged.
		if block.size() == n * 64:
			var words := block.to_int32_array()
			for j in n:
				var word_at := j * 16
				var index := first + j
				if words[word_at] != index:
					return "869 static producer census cannot admit record%d" % index
				if words[word_at + 1] == SOULCATCHER:
					return "static source record%d can produce869; an actual active object population is required" % index
			continue
		for j in n:
			var index := first + j
			var bytes := block
			var at := j * 64
			if block.is_empty():
				bytes = statics.blob(index)
				at = 0
			if bytes.size() < at + 64 or bytes.decode_u32(at) != index:
				return "869 static producer census cannot admit record%d" % index
			if bytes.decode_u32(at + 4) == SOULCATCHER:
				return "static source record%d can produce869; an actual active object population is required" % index
	return ""

static func _census_records(records: Array, vm: RefCounted, table: RefCounted,
		code: PackedByteArray, items: Sacred.Items, census: Dictionary,
		checking: Dictionary, scope: String) -> String:
	for record: Dictionary in records:
		var op := int(record["op"])
		var args: Array = record["args"]
		if op in [1, 8]:
			var type := -1
			for arg: Array in args:
				if int(arg[0]) == 2:
					type = int(arg[1])
					break
			if type <= 0 or not items.has_definition(type):
				return "869 producer census requires a fixed mounted constructor type at%s:%d" % [scope, record["offset"]]
			if type == SOULCATCHER:
				return "source constructor%s:%d can produce869; absence is not admissible" % [scope, record["offset"]]
			if op == 1:
				if items.native_definition_kind(type) not in [2, 3, 32]:
					return "bootstrap CreateNPC%s:%d does not resolve to a native creature" % [scope, record["offset"]]
				continue
			census["object_declarations"] += 1
			if items.native_definition_kind(type) == 10:
				census["door_declarations"] += 1
				census["door_offsets"].append({"scope": scope, "offset": int(record["offset"])})
		elif op == 22:
			if args.size() != 1 or int(args[0][0]) != 1 or not args[0][1] is String:
				return "869 producer census refuses unresolved bootstrap Call22"
			var name := str(args[0][1]).to_lower()
			if census["scopes"].has(name):
				continue
			if checking.has(name):
				return "869 producer census refuses recursive bootstrap scope%s" % name
			var procedure: Dictionary = table.procedure(name)
			if procedure.is_empty():
				return "869 producer census cannot read bootstrap scope%s" % name
			var called: Array = vm.decode(code, int(procedure["offset"]), int(procedure["length"]))
			if called.is_empty() and int(procedure["length"]) != 0:
				return "869 producer census cannot decode bootstrap scope%s" % name
			checking[name] = true
			var reason := _census_records(called, vm, table, code, items, census, checking, name)
			checking.erase(name)
			if not reason.is_empty():
				return reason
			census["scopes"][name] = true
	return ""

## This preflight is mandatory before a later producer runs. Refusal poisons the
## certificate: a caller cannot ignore the error and then ask for certified absence.
static func admit_producer(context: Dictionary, producer: String, type: int,
		items: Sacred.Items) -> Dictionary:
	var reason := validate_boundary(context)
	if not reason.is_empty():
		return {"error": reason}
	var proof: Dictionary = context[CONTEXT_KEY]
	var allowed := false
	match producer:
		"ordinary_creature":
			allowed = items.has_definition(type) and items.native_definition_kind(type) in [2, 3, 32]
		"ordinary_item":
			allowed = items.has_definition(type) and items.native_definition_kind(type) not in [2, 3, 12, 32]
		"corpse_fx":
			allowed = type in CORPSE_FX
		"audited_bootstrap8":
			# record_birth additionally checks the executed record/provenance.
			allowed = type != SOULCATCHER and items.has_definition(type)
		_: allowed = false
	if not allowed:
		proof["refused_producer"] = "%s type%d" % [producer, type]
		return {"error": "ordinary object boundary refuses%s; full native producer population is required" % proof["refused_producer"]}
	return {"ok": true}

static func validate_boundary(context: Dictionary) -> String:
	if not context.get(CONTEXT_KEY) is Dictionary:
		return "811809A requires actual spatial object roster or certified ordinary type869 producer boundary"
	var proof: Dictionary = context[CONTEXT_KEY]
	if proof.get("schema") != SCHEMA or proof.get("boundary") != BOUNDARY \
			or proof.get("static869_declarations", -1) != 0 \
			or proof.get("bootstrap869_declarations", -1) != 0 \
			or int(proof.get("static_records", 0)) <= 0 \
			or proof.get("blocked_producers") != BLOCKED_PRODUCERS \
			or not proof.get("bootstrap_sha256") is String or str(proof["bootstrap_sha256"]).length() != 64 \
			or not proof.get("funkcode_sha256") is String or str(proof["funkcode_sha256"]).length() != 64:
		return "811809A ordinary producer proof is incomplete or differs from its source boundary"
	if not str(proof.get("refused_producer", "")).is_empty():
		return "811809A cannot use absence after unadmitted producer%s" % proof["refused_producer"]
	return ""

## Record only AFTER the real constructor, native reference assignment and
## sector insertion succeeded. `source` is an executed VM record or FX operation,
## not an arbitrary declaration offset. No allocator or renderer lives here.
static func record_birth(context: Dictionary, row: Dictionary, producer: String,
		source: Dictionary, items: Sacred.Items) -> Dictionary:
	var admitted := admit_producer(context, producer, int(row.get("type", 0)), items)
	if admitted.has("error"):
		return admitted
	var reason := _validate_row(row)
	if not reason.is_empty():
		return {"error": reason}
	if producer == "corpse_fx":
		reason = _validate_corpse_fx_row(row, items)
		if not reason.is_empty():
			return {"error": reason}
	if row["door_registered"] and (producer != "audited_bootstrap8" or items.native_definition_kind(row["type"]) != 10):
		return {"error": "cObject door index registration requires actual startup kind10 source birth"}
	if not source.get("scope") is String or str(source["scope"]).is_empty() \
			or not source.get("offset") is int or int(source["offset"]) < 0 \
			or not source.get("executed") is bool or not source["executed"]:
		return {"error": "cObject birth requires committed executed source provenance, not a passive declaration"}
	if producer == "audited_bootstrap8":
		var boundary: Dictionary = context[CONTEXT_KEY]
		if int(source.get("opcode", -1)) != 8 or source["scope"] != "startcode" \
				and not boundary["procedure_scopes"].has(source["scope"]):
			return {"error": "bootstrap cObject birth requires executed opcode8 inside its censused source closure"}
		if row["door_registered"]:
			var admitted_origin := false
			for origin: Dictionary in boundary["door_offsets"]:
				if origin["scope"] == source["scope"] and origin["offset"] == source["offset"]:
					admitted_origin = true
					break
			if not admitted_origin:
				return {"error": "startup door registration has no original censused OP8 producer"}
	if context.has(ROWS_KEY) and not context[ROWS_KEY] is Array:
		return {"error": "owned cObject spatial roster is malformed"}
	var rows: Array = context.get(ROWS_KEY, [])
	for existing: Dictionary in rows:
		if existing.get("source_reference") == row["source_reference"]:
			return {"error": "cObject birth duplicates a live source reference"}
	var proof: Dictionary = context[CONTEXT_KEY]
	proof["execution_serial"] += 1
	var owned := row.duplicate(true)
	owned["producer"] = producer
	owned["source_scope"] = source["scope"]
	owned["source_offset"] = source["offset"]
	owned["birth_serial"] = proof["execution_serial"]
	rows.append(owned)
	context[ROWS_KEY] = rows
	proof["executions"].append({"serial": proof["execution_serial"], "source_reference": row["source_reference"],
		"scope": source["scope"], "offset": source["offset"], "type": row["type"]})
	return {"ok": true}

static func retire(context: Dictionary, reference: int) -> Dictionary:
	if not context.get(ROWS_KEY) is Array:
		return {"error": "cObject retirement requires the owned actual spatial roster"}
	var rows: Array = context[ROWS_KEY]
	for index: int in rows.size():
		if int(rows[index].get("source_reference", 0)) == reference:
			rows.remove_at(index)
			return {"ok": true}
	return {"error": "cObject retirement source reference%d is not active" % reference}

static func _validate_row(row: Dictionary) -> String:
	for field: String in ["type", "flags20", "layer", "source_reference", "sector_id", "itembin52"]:
		if not row.get(field) is int:
			return "cObject row requires actual integer%s" % field
	if row["type"] <= 0 or row["type"] > Sacred.Items.NATIVE_TYPE_MAX \
			or row["source_reference"] <= 0 or row["source_reference"] > 0xffffffff \
			or row["layer"] < 0 or row["layer"] > 15 \
			or row["flags20"] < 0 or row["flags20"] > 0xffffffff \
			or row["sector_id"] <= 0 or row["sector_id"] > 0xffff \
			or row["itembin52"] < 0 or row["itembin52"] > 0xffffffff \
			or not row.get("position") is Vector2i or not row.get("door_registered") is bool:
		return "cObject row lost native identity/spatial/cItemBin registration operands"
	return ""

## Exact query-specific result; the certificate is never a general empty roster.
static func nearby869(actor: ActorState, registry: ActorRegistry,
		context: Dictionary, items: Sacred.Items) -> Dictionary:
	var reason := validate_boundary(context)
	if not reason.is_empty():
		return {"error": reason}
	if actor == null or registry == null or items == null or not actor.native_movement.positioned:
		return {"error": "811809A requires the actual positioned victim, registry and mounted radius definitions"}
	if items.native_definition_kind(SOULCATCHER) != 12:
		return {"error": "811809A type869 definition no longer matches certified FX producer"}
	# Registered bodies cannot hide a native FX producer behind creature state.
	for id: int in registry.ids():
		var candidate := registry.get_actor(id)
		if candidate.native_type == SOULCATCHER:
			return {"error": "type869 is an FX cObject, not an admitted ordinary ActorState creature"}
	if context.has(ROWS_KEY):
		if not context[ROWS_KEY] is Array:
			return {"error": "811809A actual cObject roster is malformed"}
		for row: Variant in context[ROWS_KEY]:
			if not row is Dictionary:
				return {"error": "811809A cObject row is not a dictionary"}
			reason = _validate_row(row)
			if not reason.is_empty():
				return {"error": reason}
			if int(row["type"]) == SOULCATCHER:
				# The bounded certificate disallows every869 producer. Do not
				# silently accept externally injected rows as admitted lifetimes.
				return {"error": "actual869 exists outside the ordinary producer boundary; complete native spatial sector query required"}
	return {"ok": true, "nearby": false}

## The source selector is usable with a complete ACTUAL door-index population.
## Missing bootstrap execution never becomes a no-door transition. Rows retain
## native sector_id, registration order, source ref and object+52; trigger state
## is read LIVE from the existing authoritative Triggers reader.
static func nearest_door(actor: ActorState, context: Dictionary,
		items: Sacred.Items, triggers: RefCounted, sector: int) -> Dictionary:
	var reason := validate_boundary(context)
	if not reason.is_empty():
		return {"error": reason}
	if actor == null or not actor.native_runtime.get("class") is int \
			or not actor.native_runtime.get("action_gate607") is int:
		return {"error": "81C7BCE requires actual creature class and control word607"}
	var creature_class := int(actor.native_runtime["class"])
	if creature_class in [2, 6] or creature_class == 5 and int(actor.native_runtime["action_gate607"]) == 0:
		return {"ok": true, "reference": 0}
	var proof: Dictionary = context[CONTEXT_KEY]
	if not proof.get("door_population_complete", false) or not context.get(ROWS_KEY) is Array:
		return {"error": "81C7BCE requires executed startup OP8 kind10 registrations and actual cItemBin+52 bindings; declarations/static art cannot prove no doors"}
	if actor == null or not actor.native_movement.positioned or items == null or triggers == null or sector <= 0:
		return {"error": "81C7BCE requires positioned creature, actual admitted sector id and live items/trigger owners"}
	var rows: Array[Dictionary] = []
	for row: Dictionary in context[ROWS_KEY]:
		reason = _validate_row(row)
		if not reason.is_empty():
			return {"error": reason}
		if row["door_registered"] and row["sector_id"] == sector:
			rows.append(row)
	if rows.size() > 1000:
		return {"error": "81C7BCE sector index exceeds1000; native index-clear mutation must be owned before querying"}
	return select_door_rows(actor, rows, items, triggers)


## The caller owns completeness of this one admitted sector index.
static func select_door_rows(actor: ActorState, rows: Array[Dictionary],
		items: Sacred.Items, triggers: RefCounted) -> Dictionary:
	var selected: Dictionary = {}
	var closest := 10000
	for row: Dictionary in rows:
		if items.native_definition_kind(row["type"]) != 10 or row["itembin52"] == 0:
			continue
		if not triggers.has_trigger(row["itembin52"]):
			return {"error": "81C7BCE object%d has unavailable cItemBin+52 trigger%d" % [row["source_reference"], row["itembin52"]]}
		var trigger: Dictionary = triggers.record(row["itembin52"])
		var state := int(trigger["state"])
		if state >= 0x8000 or (int(trigger["flags"]) & 0x2000) == 0 or (state & 1) != 0:
			continue
		var layer := int(row["layer"])
		if layer != actor.support_layer and not (layer in [0, 1] and actor.support_layer in [0, 1]):
			continue
		var delta: Vector2i = actor.native_movement.world_position - row["position"]
		var squared := (delta.x * delta.x + delta.y * delta.y) & 0xffffffff
		if squared >= 0x80000000:
			continue
		# Here native arithmetic wraps signed32 BEFORE square root; do not
		# substitute the bounded-distance helper's pre-square delta clamp.
		var remainder := squared
		var root := 0
		var bit := 0x10000000
		while bit != 0:
			var trial := root + bit
			root >>= 1
			if trial <= remainder:
				remainder -= trial
				root += bit
			bit >>= 2
		var distance := root + (1 if root < remainder else 0)
		if distance < closest:
			closest = distance
			selected = row
	if selected.is_empty():
		return {"ok": true, "reference": 0}
	return {"ok": true, "reference": selected["source_reference"], "event": 7,
		"position": selected["position"], "distance": closest}

## Restore preflight: absence of an unopened boundary is permitted, but a
## partial/malformed proof or actual roster cannot be silently downgraded.
static func validate_context(context: Dictionary) -> String:
	if not context.has(CONTEXT_KEY):
		return "cObject roster has no producer boundary" if context.has(ROWS_KEY) else ""
	var reason := validate_boundary(context)
	if not reason.is_empty():
		return reason
	var proof: Dictionary = context[CONTEXT_KEY]
	if proof.size() != 17:
		return "cObject producer proof schema has missing or unexpected fields"
	for field: String in ["schema", "static_records", "static869_declarations",
			"bootstrap869_declarations", "object_declarations", "door_declarations", "execution_serial"]:
		if not proof.get(field) is int or int(proof[field]) < 0:
			return "cObject proof has invalid integer%s" % field
	if not proof.get("door_population_complete") is bool or not proof.get("refused_producer") is String:
		return "cObject proof has invalid population lifecycle fields"
	for field: String in ["procedure_scopes", "door_offsets", "door_execution_outcomes", "executions"]:
		if not proof.get(field) is Array:
			return "cObject proof lacks array%s" % field
	var scopes := {}
	for name: Variant in proof["procedure_scopes"]:
		if not name is String or name.is_empty() or name != name.to_lower() or scopes.has(name):
			return "cObject proof has invalid or repeated procedure provenance"
		scopes[name] = true
	var doors := {}
	for origin: Variant in proof["door_offsets"]:
		if not origin is Dictionary or origin.size() != 2 or not origin.get("scope") is String \
				or not origin.get("offset") is int or int(origin["offset"]) < 0:
			return "cObject proof has invalid door source provenance"
		if origin["scope"] != "startcode" and not scopes.has(origin["scope"]):
			return "cObject door declaration lost its admitted procedure scope"
		var key := "%s:%d" % [origin["scope"], origin["offset"]]
		if doors.has(key):
			return "cObject door source provenance is repeated"
		doors[key] = true
	if doors.size() != proof["door_declarations"] or proof["door_declarations"] > proof["object_declarations"]:
		return "cObject door declaration census differs from source provenance"
	var references := {}
	var serial := 0
	for execution: Variant in proof["executions"]:
		if not execution is Dictionary or execution.size() != 5 or not execution.get("scope") is String \
				or execution["scope"].is_empty():
			return "cObject execution ledger has invalid provenance"
		for field: String in ["serial", "source_reference", "offset", "type"]:
			if not execution.get(field) is int:
				return "cObject execution ledger lacks integer%s" % field
		serial += 1
		if execution["serial"] != serial or execution["source_reference"] <= 0 \
				or execution["offset"] < 0 or execution["type"] <= 0 or execution["type"] == SOULCATCHER \
				or references.has(execution["source_reference"]):
			return "cObject execution ledger has invalid or reused native lifetime"
		references[execution["source_reference"]] = execution
	if proof["execution_serial"] != serial:
		return "cObject execution cursor differs from committed births"
	var live := {}
	if context.has(ROWS_KEY):
		if not context[ROWS_KEY] is Array:
			return "actual cObject spatial roster is not an array"
		for row: Variant in context[ROWS_KEY]:
			if not row is Dictionary:
				return "actual cObject spatial row is not a dictionary"
			reason = _validate_row(row)
			if not reason.is_empty():
				return reason
			var reference := int(row["source_reference"])
			if live.has(reference) or not references.has(reference):
				return "actual cObject spatial row has no unique committed birth"
			var birth: Dictionary = references[reference]
			if row.get("birth_serial") != birth["serial"] or row.get("source_scope") != birth["scope"] \
					or row.get("source_offset") != birth["offset"] or row["type"] != birth["type"] \
					or not row.get("producer") is String or row["producer"] not in \
					["ordinary_creature", "ordinary_item", "corpse_fx", "audited_bootstrap8"]:
				return "actual cObject spatial row lost creation origin"
			if row["producer"] == "corpse_fx":
				reason = _validate_corpse_fx_row(row)
				if not reason.is_empty():
					return reason
			if row["door_registered"] and row["producer"] != "audited_bootstrap8":
				return "actual door index reference has no startup constructor registration"
			live[reference] = row
	var covered := {}
	for outcome: Variant in proof["door_execution_outcomes"]:
		if not outcome is Dictionary or outcome.size() != 4 or not outcome.get("scope") is String \
				or not outcome.get("offset") is int or not outcome.get("reference") is int \
				or outcome.get("status") not in ["created", "not_reached", "native_no_birth"]:
			return "cObject door execution outcome is invalid"
		var key := "%s:%d" % [outcome["scope"], outcome["offset"]]
		if not doors.has(key) or covered.has(key):
			return "cObject door execution outcome differs from admitted declaration"
		if outcome["status"] == "created":
			var reference := int(outcome["reference"])
			if not references.has(reference):
				return "cObject door execution outcome has no actual birth"
			var birth: Dictionary = references[reference]
			if birth["scope"] != outcome["scope"] or birth["offset"] != outcome["offset"]:
				return "cObject door execution outcome refers to another source birth"
			if live.has(reference) and not live[reference]["door_registered"]:
				return "active startup door birth lost its sector index registration"
		elif outcome["reference"] != 0:
			return "nonbirth door outcome carries a fabricated native reference"
		covered[key] = true
	if proof["door_population_complete"] and (covered.size() != doors.size() or not context.has(ROWS_KEY)):
		return "complete door population lacks full executed/control-flow producer outcomes"
	return ""

## The real startup executor supplies one observed outcome for every censused
## door declaration (including genuinely skipped branches). It must already
## have called record_birth for every created identity. This is not a declaration
## importer: no refs, rows, trigger state or births are synthesized here.
static func commit_door_index(context: Dictionary, outcomes: Array) -> Dictionary:
	var reason := validate_context(context)
	if not reason.is_empty() or not context.has(CONTEXT_KEY):
		return {"error": reason if not reason.is_empty() else "door population requires its source producer boundary"}
	var proof: Dictionary = context[CONTEXT_KEY]
	var previous: Array = proof["door_execution_outcomes"]
	proof["door_execution_outcomes"] = outcomes.duplicate(true)
	proof["door_population_complete"] = true
	reason = validate_context(context)
	if not reason.is_empty():
		proof["door_execution_outcomes"] = previous
		proof["door_population_complete"] = false
		return {"error": reason}
	return {"ok": true}

## Compare restored census identity to the SAME mounted readers used at birth.
## ContentProfile separately owns full static.pak identity; the count is not
## presented as a substitute for that mount's byte fingerprint.
static func validate_bindings(context: Dictionary, start: RefCounted,
		funkcode: PackedByteArray, statics: Sacred.Statics, items: Sacred.Items) -> String:
	var reason := validate_context(context)
	if not reason.is_empty() or not context.has(CONTEXT_KEY):
		return reason
	if start == null or statics == null or not bool(start.get("framed_complete")):
		return "restored cObject census requires its actual selected bootstrap/static mount"
	var proof: Dictionary = context[CONTEXT_KEY]
	var source_code: PackedByteArray = start.get("code")
	if proof["bootstrap_sha256"] != _sha256(source_code) \
			or proof["funkcode_sha256"] != _sha256(funkcode) \
			or proof["static_records"] != statics.count() - 1:
		return "restored cObject census differs from mounted selected-class source"
	for row: Dictionary in context.get(ROWS_KEY, []):
		if row["producer"] == "corpse_fx":
			if items == null:
				return "restored corpse FX requires actual mounted kind/definition flags owner"
			reason = _validate_corpse_fx_row(row, items)
			if not reason.is_empty():
				return reason
	return ""


static func _sha256(bytes: PackedByteArray) -> String:
	var hash := HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	hash.update(bytes)
	return hash.finish().hex_encode()
