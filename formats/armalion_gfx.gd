extends RefCounted
## GFX5 GraphiMix rows carry transparent skips and literal little-endian RGB565.

const HEADER_BYTES := 26
const MAX_PIXELS := 16 * 1024 * 1024


static func decode(record: PackedByteArray, canvas: bool = false) -> Dictionary:
	var end := record.size()
	if end < HEADER_BYTES or record[9] != 0 \
			or record.slice(0, 9).get_string_from_ascii() != "GraphiMix" \
			or record.decode_u32(10) != end - 18:
		return {}
	var size := Vector2i(record.decode_u16(18), record.decode_u16(20))
	if size.x == 0 or size.y == 0 or size.x * size.y > MAX_PIXELS:
		return {}
	var rgba := PackedByteArray()
	rgba.resize(size.x * size.y * 4)
	var at := HEADER_BYTES
	for y in size.y:
		if end - at < 2: return {}
		var stop := at + 2 + record.decode_u16(at)
		at += 2
		if stop > end: return {}
		var x := 0
		while at < stop:
			var token := int(record[at])
			at += 1
			var count := token & 127
			if count > size.x - x: return {}
			if (token & 128) != 0:
				if count * 2 > stop - at: return {}
				var dest := (y * size.x + x) * 4
				for i in count:
					var rgb := record.decode_u16(at)
					var r := rgb >> 11
					var g := (rgb >> 5) & 63
					var b := rgb & 31
					var color := ((b << 3 | b >> 2) << 16) | ((g << 2 | g >> 4) << 8) | (r << 3 | r >> 2)
					rgba.encode_u32(dest, (color << 8) | 255 if canvas else color | 0xff000000)
					at += 2
					dest += 4
			x += count
		if x != size.x: return {}
	if at != end: return {}
	return {"anchor": Vector2i(record.decode_s16(22), record.decode_s16(24)),
		"image": Image.create_from_data(size.x, size.y, false, Image.FORMAT_RGBA8, rgba)}
