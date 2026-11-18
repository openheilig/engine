extends RefCounted
## 82E171E ->80F0674 ->80D6AE8: native reveal brushes from the owned LGP
## executable. Each sector owns128 bytes (32x32 bits, each bit2x2 cells).
## Day:29x29 brush at86F19C0; night/interior: the two15x15 brushes at86F1700.
const Common := preload("res://formats/common.gd")
var error := ""
var _brushes: Array[PackedVector2Array] = []
var _sectors: Dictionary[Vector2i, PackedByteArray] = {}
var _last_cell := Vector2i(-1,-1)
var revision := 0

## Saved masks restore without the executable; brushes load on first reveal.
func has_brushes() -> bool:
	return not _brushes.is_empty()

func load_brushes(install: String, items: Sacred.Items) -> void:
	var qualified := items.native_source_name(1,install)
	if qualified.has("error"):
		error = str(qualified["error"])
		return
	var path := install.path_join("sacred")
	var file := FileAccess.open(path,FileAccess.READ)
	for spec: Array in [[0x86F19C0,29],[0x86F1700,15],[0x86F17E1,15]]:
		var side := int(spec[1])
		var offset := Common.elf_vaddr_offset(path,int(spec[0]))
		if file == null or offset < 0 or offset+side*side > file.get_length():
			error = "Owned map discovery brush unavailable"
			return
		file.seek(offset)
		var bytes := file.get_buffer(side*side)
		var brush := PackedVector2Array()
		for y in side:
			for x in side:
				if bytes[y*side+x] != 0: brush.append(Vector2(x-side/2,y-side/2))
		_brushes.append(brush)

func reveal(cell: Vector2i, mode: int) -> void:
	# Original82E171E caches the cell, not the day/interior mode.
	if not error.is_empty() or _brushes.is_empty() or cell == _last_cell: return
	_last_cell = cell
	for point: Vector2 in _brushes[clampi(mode,0,2)]:
		var p := cell+Vector2i(point)
		if p.x < 0 or p.y < 0 or p.x > 8191 or p.y > 8191: continue
		var sector := Vector2i(p.x>>6,p.y>>6)
		var bits: PackedByteArray = _sectors.get(sector,PackedByteArray())
		if bits.is_empty(): bits.resize(128)
		var local := p-sector*64
		var index := (local.x>>1)+(local.y>>1)*32
		var byte := index>>3
		var mask := 1<<(index&7)
		if (bits[byte]&mask) == 0:
			bits[byte] |= mask
			_sectors[sector] = bits
			revision += 1

func bits_for(sector: Vector2i) -> PackedByteArray:
	return _sectors.get(sector,PackedByteArray())

func snapshot() -> Dictionary:
	var out := {}
	for sector: Vector2i in _sectors:
		out["%d,%d" % [sector.x,sector.y]] = _sectors[sector].hex_encode()
	return out

func restore(state: Dictionary) -> String:
	var incoming: Dictionary[Vector2i,PackedByteArray] = {}
	for key: Variant in state:
		var pair := str(key).split(",")
		if pair.size() != 2 or not pair[0].is_valid_int() or not pair[1].is_valid_int(): return "invalid map discovery sector"
		var sector := Vector2i(int(pair[0]),int(pair[1]))
		if sector.x < 0 or sector.y < 0 or sector.x > 127 or sector.y > 127 or not state[key] is String:
			return "invalid map discovery record"
		var hex: String = state[key]
		if hex.length() != 256 or not hex.is_valid_hex_number(): return "invalid map discovery mask"
		incoming[sector] = hex.hex_decode()
	_sectors = incoming
	_last_cell = Vector2i(-1,-1)
	revision += 1
	return ""
