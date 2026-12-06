extends RefCounted
## Terrain texture decode: the 18-diamond atlas geometry and ARGB4444.

const Pak := preload("res://formats/pak.gd")

const Common := preload("res://formats/common.gd")

## Terrain textures are not one tile each -- every 256x256 image is an ATLAS of
## 18 iso diamonds, and `tiles.pak +0x24` (0..17) selects which one. Measured
## 2026-08-07 by connected-component labelling of the alpha channel: exactly 18
## components, each exactly 2500 px with a 100x49 bounding box, and the mask is
## byte-identical across every terrain texture sampled. Layout is 9 rows of 2,
## odd rows staggered by half a cell:
##     slot n -> row = n / 2, col = n % 2
##     x0 = col * 104 + (row % 2) * 52,   y0 = row * 25
## Slot 17 ends at (255, 248), so all 18 fit with no wrap.
const SLOT_COUNT := 18
const SLOT_DX := 104
const SLOT_DY := 25
const SLOT_STAGGER := 52
const ATLAS := 256.0


## Retail's four UVs in mesh order N, E, S, W, not a bounding rectangle.
## LGP 1.0.02 and Win 2.28 ENG initialize the table at cWorld +2096
## with asymmetric tips and a selective 0.002 bias; live floor draws agree.
static func slot_uv(n: int) -> PackedVector2Array:
	var row := n / 2
	var x := float((n % 2) * SLOT_DX + (row % 2) * SLOT_STAGGER)
	var y := float(row * SLOT_DY)
	return PackedVector2Array([
		Vector2((x + 50.0) / ATLAS + 0.002, (y + 0.5) / ATLAS + 0.002),
		Vector2((x + 97.5) / ATLAS + 0.002, (y + 23.5) / ATLAS),
		Vector2((x + 50.0) / ATLAS, (y + 48.0) / ATLAS + 0.002),
		Vector2((x + 2.0) / ATLAS + 0.002, (y + 23.5) / ATLAS + 0.002)])



## Prototype TEX2/TEX3 uses raw ARGB4444 or packet RLE; Gold TEX3 uses zlib or BGRA.
const TYPE_OLD_RAW4444 := 0
const TYPE_OLD_RLE4444 := 3
const TYPE_ARGB4444 := 4     ## zlib, inflates to w*h*2
const TYPE_RAW32 := 6        ## uncompressed, w*h*4, BGRA byte order
const DisplayCache := preload("res://formats/display_texture_cache.gd")
const MAX_DECODED_BYTES := 64 * 1024 * 1024
static var _display_cache := DisplayCache.new()


## One raw 32-bit texture. Separate from decode_texture's body because it shares
## none of it: no inflate, no channel expansion, and the size check is against
## the ENTRY rather than an inflated length.
static func _raw32(buf: PackedByteArray, id: int, w: int, h: int) -> Image:
	var want := w * h * 4
	if buf.size() < 80 + want:
		push_error("Sacred.decode_texture: id %d holds %d bytes, expected %d" % [
			id, buf.size() - 80, want])
		return null
	# Godot has no BGRA8 format, so the swap is done here rather than by asking
	# it for one. In place, on the slice, so this is one pass and no second copy.
	var px := buf.slice(80, 80 + want)
	var i := 0
	while i < want:
		var b := px[i]
		px[i] = px[i + 2]
		px[i + 2] = b
		i += 4
	return Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, px)


static func decode_texture(pak: Pak, id: int, render: bool = false,
		source: PackedByteArray = PackedByteArray()) -> Image:
	var buf := source if not source.is_empty() else pak.blob(id, 80)
	if buf.size() < 37:
		push_error("Sacred.decode_texture: truncated texture header for id %d" % id)
		return null
	var w := buf.decode_u16(32)
	var h := buf.decode_u16(34)
	var kind := buf.decode_u8(36)
	var length := w * h * 4
	if length == 0 or length > MAX_DECODED_BYTES:
		push_error("Sacred.decode_texture: invalid or oversized dimensions %dx%d for id %d" % [w, h, id])
		return null
	if render or length > DisplayCache.MAX_BYTES or kind not in [TYPE_RAW32, TYPE_ARGB4444]:
		return _decode(buf, id, w, h, kind, render)
	var key := DisplayCache.digest(buf)
	var pixels := _display_cache.read_pixels(key, length)
	if not pixels.is_empty():
		return Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, pixels)
	var image := _decode(buf, id, w, h, kind, false)
	if image != null:
		_display_cache.write_pixels(key, image.get_data())
	return image

static func _decode(buf: PackedByteArray, id: int, w: int, h: int, kind: int, render: bool) -> Image:
	# TYPE 6 IS RAW 32-BIT, and it is not compressed at all. 233 of texture.pak's
	# entries carry it, and they are exactly the ones a HUD needs: every
	# GUI_CHAR_*, GUI_HERO_* and GUI_UW_* portrait is type 6, so a decoder that
	# knows only type 4 can draw the whole world and none of the interface.
	#
	# The payload is exactly `w*h*4` bytes from +80 -- GUI_CHAR_01 is 256x256
	# with a 262144-byte payload, FX_HORIZON 1024x128 with 524288 -- where type
	# 4's is a zlib stream inflating to `w*h*2`.
	if kind == TYPE_RAW32:
		return _raw32(buf, id, w, h)
	if kind == TYPE_OLD_RAW4444 or kind == TYPE_OLD_RLE4444:
		var pixels := _prototype_pixels(buf, w * h, kind == TYPE_OLD_RLE4444, render)
		if pixels.is_empty():
			push_error("Sacred.decode_texture: invalid prototype payload for id %d" % id)
			return null
		return Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, pixels)
	if kind != TYPE_ARGB4444:
		push_error("Sacred.decode_texture: id %d has unsupported type %d" % [id, kind])
		return null
	# The zlib stream does not sit at one fixed offset: model textures carry a
	# 64-byte name (stream at +80) while the small interface entries carry a
	# 32-byte name (stream at +52 -- GUI_MOVE_ATTACKE measured). Scan the
	# header window for the stream and take the first candidate that inflates
	# to the exact size.
	var want := w * h * 2
	# The +80 read stays FIRST: a header-window scan can hit a false 78 9c
	# pair inside a big stream's own bytes and decode garbage over the whole
	# world (measured: the sector terrain vanished). The scan only runs when
	# +80 fails -- exactly the small-interface-entry case, whose stream sits
	# at +52 (32-byte name; GUI_MOVE_ATTACKE measured).
	var px := Common.inflate(buf.slice(80), want)
	if px.size() != want:
		# Manual byte scan: PackedByteArray.find() on a packed-array needle
		# raises at runtime on this Godot build, which took the whole world
		# down with it.
		var head := buf.slice(32, 80)
		var z := -1
		for i in range(head.size() - 1):
			if head[i] == 0x78 and head[i + 1] == 0x9c:
				z = 32 + i
				break
		if z >= 0:
			px = Common.inflate(buf.slice(z), want)
	if px.size() != want:
		push_error("Sacred.decode_texture: id %d inflated to %d, expected %d" % [id, px.size(), w * h * 2])
		return null
	if render:
		# Stays RGBA4444 on the GPU: RGBA8 conversion only expands n -> n*17
		# per channel in the same order, so the sampled values are identical.
		# ponytail: NO mipmaps -- see terrain.gdshader. Atlas slots are only 4 px
		# apart, so mip level 2 already averages across into the next diamond.
		return Image.create_from_data(w, h, false, Image.FORMAT_RGBA4444, px)
	return Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, _argb4444_to_rgba8(px, w * h))


## A Texture2DArray needs one format for every layer. Render decodes are
## RGBA4444 for type 4 and RGBA8 for the others, so a mixed set is widened
## to RGBA8 copies (same sampled values); the cached source images stay put.
static func uniform_layers(images: Array[Image]) -> Array[Image]:
	var format := images[0].get_format() if not images.is_empty() else Image.FORMAT_RGBA8
	if images.all(func(image: Image) -> bool: return image.get_format() == format):
		return images
	var out: Array[Image] = []
	for image in images:
		var copy := image.duplicate() as Image
		copy.convert(Image.FORMAT_RGBA8)
		out.append(copy)
	return out


static func _prototype_pixels(buf: PackedByteArray, count: int, rle: bool, canvas: bool) -> PackedByteArray:
	var at := 80
	var end := buf.size()
	if end <= at or buf.decode_u32(37) != end - at:
		return PackedByteArray()
	if not rle and end - at != count * 2:
		return PackedByteArray()
	if not rle and not canvas:
		return _argb4444_to_rgba8(buf, count, at)
	var out := PackedByteArray()
	out.resize(count * 4)
	if not rle:
		for i in count:
			out.encode_u32(i * 4, _rgba4444_word(buf.decode_u16(at + i * 2), true))
		return out
	var written := 0
	while at < end:
		var command := buf[at]
		at += 1
		var length := command & 127
		if length == 127:
			if end - at < 2: return PackedByteArray()
			length = buf.decode_u16(at)
			at += 2
		var repeat_pixel := (command & 128) != 0
		var bytes := 2 if repeat_pixel else length * 2
		if length == 0 or length > count - written or bytes > end - at:
			return PackedByteArray()
		if repeat_pixel:
			var rgba := _rgba4444_word(buf.decode_u16(at), canvas)
			for i in length:
				out.encode_u32((written + i) * 4, rgba)
		else:
			for i in length:
				out.encode_u32((written + i) * 4, _rgba4444_word(buf.decode_u16(at + i * 2), canvas))
		at += bytes
		written += length
	return out if written == count else PackedByteArray()


static func _rgba4444_word(argb: int, canvas: bool) -> int:
	var rgba := ((argb >> 8) & 15) | (((argb >> 4) & 15) << 8) \
		| ((argb & 15) << 16) | ((argb >> 12) << 24)
	# FloorCanvas takes coverage from R and encoded color from GBA, like Gold.
	if canvas:
		rgba = ((rgba & 0xffffff) << 8) | (rgba >> 24)
	return rgba * 17


## Each lookup contributes two expanded channels to one little-endian RGBA word.
static var _hi := PackedInt32Array()   ## (a<<4)|r -> R and A
static var _lo := PackedInt32Array()   ## (g<<4)|b -> G and B


static func _argb4444_to_rgba8(px: PackedByteArray, n: int, start: int = 0) -> PackedByteArray:
	if _hi.is_empty():
		_hi.resize(256)
		_lo.resize(256)
		for b in 256:
			_hi[b] = ((b & 15) | ((b >> 4) << 24)) * 17
			_lo[b] = (((b >> 4) << 8) | ((b & 15) << 16)) * 17
	var out := PackedByteArray()
	out.resize(n * 4)
	for i in n:
		var at := start + i * 2
		out.encode_u32(i * 4, _lo[px[at]] | _hi[px[at + 1]])
	return out


## --- Model textures -------------------------------------------------------
##
## A creature's skin is NOT an atlas tile: `slot_uv()` and the 18-diamond
## geometry above are terrain-only and answer a different question. A model
## texture is one whole image, named by the .GRN's own Texture nodes
## (Models.texture_names()), and it is stored in texture.pak in exactly the
## same container decode_texture() already reads -- u16 w, u16 h, kind 4,
## zlib payload from +80, RGBA4444. Nothing new is decoded here; what is new
## is FINDING the entry.
##
## THE JOIN IS ON THE STEM, NOT THE FILENAME. The names in a .GRN are the
## artist's authoring paths and their extension does not survive the build:
## `...\animals\wolf\maps\wolf.bmp` is `WOLF.TGA` in the pak, and
## `SORCERESS_BODY.BMP` is `SORCERESS_BODY.TGA`. Matching on the full
## filename silently loses every .bmp.

## Keep name resolution on the opened archive, not its length: two overlay
## archives can have identical sizes but different IDs for the same stem.
static func _stems(pak: Pak) -> Dictionary:
	if pak.has_meta(&"texture_stems"):
		return pak.get_meta(&"texture_stems")
	var out: Dictionary = {}
	# Exact-name index from the same pass: full NUL-terminated name -> lowest
	# entry index. The descending pass overwrites unconditionally, so the last
	# write for a duplicated name is the lowest index -- cursor.gd's ascending
	# byte-scan semantics, byte-exact and case-sensitive (unlike the stems).
	var exact: Dictionary = {}
	for i in range(pak.count() - 1, -1, -1):
		# Read the name from the entry's own bytes, NOT through blob(i, 0). The
		# index's `size` is the ZLIB PAYLOAD length and the 32-byte name sits
		# before it, so gating on that size drops every small entry:
		# ELVE_SORCERESS_HANDS.TGA declares 15 and is a real 16x16 texture that
		# retail draws on the wood elf's hands. 28 entries are that small, 8 of
		# them referenced 13 times from models.pak.
		var b := pak.read_at(pak.entry_offset(i), 32)
		if b.size() < 32:
			continue
		var nul := b.find(0)
		if nul <= 0:
			continue
		var raw_name := b.slice(0, nul).get_string_from_ascii()
		exact[raw_name] = i
		var nm := raw_name.to_upper()
		var dot := nm.rfind(".")
		if dot > 0:
			nm = nm.substr(0, dot)
		# Native inserts headers backwards into a first-match hash: last wins.
		if nm != "" and not out.has(nm):
			out[nm] = i
	pak.set_meta(&"texture_stems", out)
	pak.set_meta(&"texture_exact_names", exact)
	return out

## Lowest entry index whose NUL-terminated name equals `name` byte-for-byte
## (case-sensitive, full name with extension) -- the cursor lookup. Reads the
## index the _stems pass caches in the pak meta; a cold pak pays the same
## ascending scan as before instead of a full index build.
static func find_exact(pak: Pak, name: String) -> int:
	if pak.has_meta(&"texture_exact_names"):
		return pak.get_meta(&"texture_exact_names").get(name, -1)
	var want := name.to_ascii_buffer()
	var n := want.size()
	if n <= 0 or n >= 32:
		return -1
	for i in pak.count():
		var raw := pak.read_at(pak.entry_offset(i), 32)
		if raw.size() < n + 1 or raw[n] != 0:
			continue
		if raw.slice(0, n) == want:
			return i
	return -1

## texture.pak id for a .GRN texture name, or -1. `name` is taken verbatim
## from Models.texture_names(), backslashes and drive letter included.
static func find_model_texture(pak: Pak, name: String) -> int:
	if name == "":
		return -1
	var s := name.replace("\\", "/")
	var slash := s.rfind("/")
	if slash >= 0:
		s = s.substr(slash + 1)
	var dot := s.rfind(".")
	if dot > 0:
		s = s.substr(0, dot)
	return _stems(pak).get(s.to_upper(), -1)
