extends RefCounted
## December AMS2 stores cWorldView descriptors (including cObject refs), not
## a direct table of playable characters. Declared sizes are runtime sizes.
const DIRECTORY_END := 256 + 256 * 12
const VIEW_CHUNK := 0x80
const VIEW_TABLE_BYTES := 6 + 16 * 12
const VIEW_PACKET_BYTES := 52


static func selected(bytes: PackedByteArray) -> Dictionary:
	if bytes.size() <= DIRECTORY_END or bytes.decode_u32(0) != 0x02534d41 or bytes.decode_u32(4) != 256:
		return {}
	var start := 0
	for i in 256:
		var entry := 256 + 12 * i
		if bytes.decode_u32(entry) != VIEW_CHUNK: continue
		if start != 0: return {}
		start = bytes.decode_u32(entry + 4)
		if start < DIRECTORY_END or start > bytes.size() - VIEW_TABLE_BYTES: return {}
	if start == 0 or bytes.decode_u32(start) != 0x768: return {}
	var end := bytes.size()
	for i in 256:
		var entry := 256 + 12 * i
		if bytes.decode_u32(entry) == 0: continue
		var offset := bytes.decode_u32(entry + 4)
		if offset < DIRECTORY_END or offset >= bytes.size(): return {}
		if offset > start: end = mini(end, offset)
	var slot := bytes.decode_u16(start + 4)
	var next := start + VIEW_TABLE_BYTES
	if slot >= 16 or next > end: return {}
	var view := {}
	for i in 16:
		var entry := start + 6 + i * 12
		var kind := bytes.decode_u32(entry)
		var offset := bytes.decode_u32(entry + 4)
		var size := bytes.decode_u32(entry + 8)
		if kind == 0:
			if offset != 0 or size != 0: return {}
			continue
		if kind < 0x82 or kind > 0x84 or size != 0x794 or offset != next or offset > end - VIEW_PACKET_BYTES:
			return {}
		if bytes.decode_u32(offset) != 0x7d8 or bytes.decode_u32(offset + 48) != 0xdeadc0de:
			return {}
		if i == slot:
			# 494BD0 resolves the first two words through the object table and
			# restores +0x14/+0x18, used by 499295 as the screen centre.
			view = {"slot": slot, "kind": kind,
				"object_refs": Vector2i(bytes.decode_u32(offset + 4), bytes.decode_u32(offset + 8)),
				"screen_center": Vector2i(bytes.decode_s32(offset + 16), bytes.decode_s32(offset + 20))}
		next += VIEW_PACKET_BYTES
	if next > end - 4 or bytes.decode_u32(next) != 0xfeedf00d: return {}
	return view
