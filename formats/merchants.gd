extends RefCounted
## Linux1002 00017:32448–32474. The disk's first word is a runtime region
## cache, overwritten after loading. Return cell XY and service kind only.
static func decode(bytes: PackedByteArray) -> Array[Vector3i]:
	if bytes.size() % 16 != 0:
		return []
	var rows: Array[Vector3i] = []
	for offset in range(0, bytes.size(), 16):
		var cell_x := bytes.decode_u32(offset + 4)
		var cell_y := bytes.decode_u32(offset + 8)
		var kind := bytes.decode_u32(offset + 12)
		if cell_x >= 6400 or cell_y >= 6400 or kind > 3:
			return []
		rows.append(Vector3i(cell_x, cell_y, kind))
	return rows
