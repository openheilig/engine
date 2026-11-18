extends RefCounted
## The portrait mini control calls81EB176: a BONUS summary, not a second
## character-window button and not a potion countdown. Decode the same worn
## inline/socket bonus slots as ActorStats, aggregate identical descriptors,
## and use the original formatter's resource captions. No GRN/type labels.
const CAPTIONS := {811:1100,812:1098,813:1148,814:1149,
	815:1090,816:1092,817:1091,818:1093,819:1094,820:1095,
	840:1124,841:1125,842:1127,843:1128,844:1138,845:1137,
	846:1238,847:1139,848:1140,849:1136,850:1141,851:1142,
	853:1130,855:1150,856:1143,857:1151,859:1132,
	864:1144,865:1133,866:1134,867:1135}

static func collect(equipped: Array, actor: ActorState, resources: Sacred.Resources,
		arts: CombatArts) -> String:
	var entries := {}
	for item: Dictionary in equipped:
		var inline: PackedByteArray = item["native_inline"]
		var blocks: Array[PackedByteArray] = [inline]
		for socket in mini(8,item["native_modifiers"].size()):
			if inline[12+socket] >= 1 and inline[12+socket] <= 4:
				blocks.append(item["native_modifiers"][socket])
		for block: PackedByteArray in blocks:
			for slot in 8:
				var eligibility := block.decode_u16(58+slot*2)
				if not ActorStats._instance_bonus_admitted(eligibility,actor.native_type): continue
				var descriptor := block.decode_u32(74+slot*4)
				var id := descriptor&0xffff
				if id == 0: continue
				var value := ActorStats._native_bonus_amount(block,slot,actor.native_profile["attributes"])
				var key := "%d:%d" % [eligibility,descriptor]
				if not entries.has(key): entries[key] = {"id":id,"eligibility":eligibility,"value":0.0}
				entries[key]["value"] = PackedFloat32Array([float(entries[key]["value"])+value])[0]
	var rows: Array = entries.values()
	#81EB176 places ordinary bonuses, skills, then combat arts in this order.
	rows.sort_custom(func(a: Dictionary,b: Dictionary) -> bool:
		return order(int(a["id"])) < order(int(b["id"])))
	var lines := PackedStringArray()
	for row: Dictionary in rows:
		var line := describe(int(row["id"]),int(row["eligibility"]),int(row["value"]),resources,arts)
		if not line.is_empty(): lines.append(line)
	return "\n".join(lines)

static func order(id: int) -> int:
	if id <= 599: id += 1800
	if id <= 799: id += 800
	return id

static func describe(id: int, eligibility: int, amount: int,
		resources: Sacred.Resources, arts: CombatArts) -> String:
	var label := ""
	var percent := false
	if id >= 801 and id <= 804:
		label = resources.by_id(1078+id-801)+" "+resources.by_id(1076) \
			if (eligibility&0x8000) == 0 else resources.by_name(["INVENTAR_RES_PHYSICAL","INVENTAR_RES_FIRE","INVENTAR_RES_MAGIC","INVENTAR_RES_POISON"][id-801])
	elif id >= 805 and id <= 808:
		label = resources.by_id(1078+id-805)+" "+resources.by_id(1076)
		percent = true
	elif id == 809 or id == 810:
		label = resources.by_id(1110)+" "+resources.by_id(1074 if id == 809 else 1075)
	elif CAPTIONS.has(id):
		label = resources.by_id(int(CAPTIONS[id]))
		percent = id in [811,812,813,814,840,841,842,843,847,855,856,857,859,866,867]
	elif id >= 200 and id <= 599:
		label = resources.by_id(id+8800)
	elif arts != null and arts.has(id):
		label = resources.by_id(int(arts.presentation(id).get("name_key",id)))
	if label.is_empty(): return ""
	if id == 864: return label
	return "%s %+d%s" % [label,amount,"%" if percent else ""]
