class_name SacredSoundNames
extends RefCounted
## Read the static {int32 id; char name[64]} table from the owned executable.
## Linux Gold 1.0.02 uses an ELF virtual address; English and Russian Gold
## 2.28 use different PE file offsets. IDs, not row indices, select sounds.
##
## cMSS::playMusic (sub_84E78C0) builds the audio path as: strip the
## "SOUND_FX_" prefix, append ".ogg"; the pack-aware fopen wrapper
## (sub_85FE454) lowercases the whole path -- so id N plays
## mp3/<stem-lowercase>.ogg under the install root.

const PREFIX := "SOUND_FX_"
const TABLE_VADDR := 0x879AC80
const RECORD := 68
const COUNT := 6869
const PE_TABLE_OFFSETS := [0x564870, 0x563878]
const Common := preload("res://formats/common.gd")
const Pak := preload("res://formats/pak.gd")

## Fallback subset (sector-music ids) transcribed from the same table;
## used only when the runtime parse fails (e.g. a non-1.0.02 binary whose
## table address differs -- the X1/X2 compat pass owns that).
const FALLBACK := {
	6500: "ATMO_DESERT", 6501: "ATMO_ICE", 6502: "ATMO_VULCANO",
	6503: "ATMO_WOOD", 6504: "ATMOSPOT_CEMETERY", 6505: "MUSIC_DEATH",
	6506: "MUSIC_MENU", 6507: "ATMO_VILLAGE_SIEGE_MILITARY_SUMMER",
	6508: "ATMOSPOT_ARENA_INDOOR", 6509: "ATMOSPOT_ARENA_OUTDOOR",
	6510: "MUSIC_DESERT01", 6511: "ATMO_DUNGEON",
	6512: "ATMO_DESERT_NIGHT", 6513: "ATMO_ICE_NIGHT",
	6514: "ATMO_VULCANO_NIGHT", 6515: "ATMO_WOOD_NIGHT",
	6516: "ATMO_DUNGEON_NIGHT",
	6517: "ATMO_VILLAGE_SIEGE_MILITARY_WINTER", 6518: "MUSIC_PUB",
	6520: "MUSIC_DUNGEON01", 6521: "MUSIC_DUNGEON02",
	6522: "MUSIC_DUNGEON03", 6523: "MUSIC_DUNGEON04",
	6524: "JINGLE_AIR", 6525: "JINGLE_EARTH", 6526: "JINGLE_SPACE",
	6527: "JINGLE_FIRE", 6528: "JINGLE_WATER",
	6530: "MUSIC_FIGHT01", 6531: "MUSIC_FIGHT02", 6532: "MUSIC_FIGHT03",
	6533: "MUSIC_FIGHT04", 6534: "MUSIC_FIGHT05", 6535: "MUSIC_FIGHT06",
	6536: "MUSIC_FIGHT07", 6538: "MUSIC_ARENA01", 6540: "MUSIC_LAVA01",
	6541: "JINGLE_FANFARE01", 6542: "JINGLE_FANFARE02",
	6543: "JINGLE_FANFARE03", 6544: "MUSIC_MASCARELL",
	6545: "MUSIC_BEFORE_ENDFIGHT", 6546: "MUSIC_KING_IS_DEAD",
	6547: "MUSIC_KILLING_DEMORDEY", 6548: "MUSIC_ENTER_KHORADNUR",
	6549: "MUSIC_FIGHT_GIANTSPIDER", 6550: "MUSIC_VILLAGE01",
	6551: "MUSIC_VILLAGE_SIEGE_MILITARY",
	6552: "MUSIC_VILLAGE_SIEGE_UNDEAD",
	6553: "MEETDEMORDREY", 6554: "MEETSHADDAR", 6555: "MEETSHAREEFA",
	6556: "MEETVALOR", 6557: "MEETVILYA",
	6558: "MUSIC_DEMON_ENDFIGHT",
	6560: "MUSIC_WOOD01", 6561: "MUSIC_WOOD02", 6562: "MUSIC_WOOD03",
	6563: "MUSIC_ICE01", 6564: "MUSIC_FIGHT09", 6565: "MUSIC_FIGHT10",
	6569: "MUSIC_WRONGLEVEL",
	6570: "JINGLE_FIGHT_OVER01", 6571: "JINGLE_FIGHT_OVER02",
	6572: "JINGLE_FIGHT_OVER03", 6573: "JINGLE_FIGHT_OVER04",
	6574: "JINGLE_FIGHT_OVER05",
	6700: "MENU_ADDON", 6701: "MUSIC_PILZWALD", 6702: "MUSIC_HAUPTSTADT",
	6703: "MUSIC_NUKNUK", 6704: "MUSIC_KARIBIK", 6705: "MUSIC_DRYADEN",
	6706: "MUSIC_WAYTOHELL", 6707: "MUSIC_HELL",
	6708: "MUSIC_FIGHT_KARIBIK", 6709: "MUSIC_FIGHT_NUKNUK",
	6710: "MUSIC_DUNGEON_PIRATEN", 6711: "ATMO_KARIBIK",
	6712: "ATMO_PILZWALD", 6713: "ATMO_HELL",
	6714: "MUSIC_DUNGEON_NUKNUK", 6715: "MUSIC_PIRATENPUB",
	6716: "MUSIC_DUNGEON_KARIBIK", 6717: "MUSIC_KARIBIK_NETT",
}

static var _cache: Dictionary = {}
static var _cached_install := ""


## The full id -> stem table (without SOUND_FX_), cached for the active install.
static func table(install: String) -> Dictionary:
	if install == _cached_install and not _cache.is_empty():
		return _cache
	_cached_install = install
	var elf := install.path_join("sacred")
	var parsed := _read_table(elf, Common.elf_vaddr_offset(elf, TABLE_VADDR))
	if parsed.is_empty():
		var pe := InstallProfile.resolve_case(install, "sacred.exe")
		if not pe.is_empty():
			for offset: int in PE_TABLE_OFFSETS:
				parsed = _read_table(pe, offset)
				if not parsed.is_empty():
					break
	_cache = parsed if not parsed.is_empty() else FALLBACK.duplicate()
	return _cache


static func _read_table(path: String, offset: int) -> Dictionary:
	if offset < 0:
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null or offset > f.get_length() - COUNT * RECORD:
		return {}
	f.seek(offset)
	var rows := f.get_buffer(COUNT * RECORD)
	if rows.size() != COUNT * RECORD or rows.slice(4, 20).get_string_from_ascii() != "SOUND_FX_INVALID" or rows[20] != 0:
		return {}
	var out: Dictionary = {}
	for at in range(0, rows.size(), RECORD):
		var id := rows.decode_u32(at)
		var raw := rows.slice(at + 4, at + RECORD)
		var end := raw.find(0)
		var name := raw.slice(0, end if end >= 0 else raw.size()).get_string_from_ascii()
		if id > 0 and name.begins_with(PREFIX):
			out[id] = name.trim_prefix(PREFIX)
	return out if out.size() >= COUNT - 16 else {}


## Retail's path for id: mp3/<stem lowercase>.ogg, or "" for an unknown id
## (getSndName returns 0; playMusic then plays nothing rather than failing).
static func ogg_relpath(id: int, install: String) -> String:
	var stem: String = table(install).get(id, "")
	if stem.is_empty():
		return ""
	return "mp3/%s.ogg" % stem.to_lower()


## Linux Gold ships Vorbis; Windows Gold ships MP3 under the same names.
static func music_stream(id: int, install: String, loop: bool) -> AudioStream:
	var rel := ogg_relpath(id, install)
	if rel.is_empty():
		return null
	var path := Pak.resolve(install.path_join(rel))
	if FileAccess.file_exists(path):
		var ogg := AudioStreamOggVorbis.load_from_file(path)
		if ogg != null:
			ogg.loop = loop
		return ogg
	path = Pak.resolve(install.path_join(rel.get_basename() + ".mp3"))
	if not FileAccess.file_exists(path):
		return null
	var mp3 := AudioStreamMP3.new()
	mp3.data = FileAccess.get_file_as_bytes(path)
	mp3.loop = loop
	return mp3 if mp3.get_length() > 0.0 else null


## True for the ambience families; retail branches on memcmp(name+9,"ATMO",4)
## (index 9 skips the SOUND_FX_ prefix), which matches both ATMO_* and
## ATMOSPOT_* -- to pick the ambience volume instead of the music volume.
static func is_atmo(id: int, install: String) -> bool:
	var stem: String = table(install).get(id, "")
	return stem.begins_with("ATMO")
