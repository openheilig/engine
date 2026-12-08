class_name SettingsCfg
extends RefCounted
## U1: the retail per-user settings file (~/.lgp/sacred/settings.cfg --
## LF, "KEY : VALUE" lines; the template in the install is CRLF and the
## game copies it on first run). The port honours the user's retail
## preferences at launch instead of ignoring them: SOUND, FULLSCREEN and
## the keys with known semantics (55+ named in
## research/formats/generated/settings-cfg-keys.tsv).

var values: Dictionary[String, String] = {}
## Every value of a repeated key in file order: retail's settings are a
## multimap, and GFXSTARTUP/GFXLOADING pick one entry of the list (83B27DE).
var lists: Dictionary[String, PackedStringArray] = {}
var found := false
## Where the values came from: "user", "install-template" or "absent".
## A first-run profile has no user file; retail starts from the install
## template, so the reader reports that origin instead of inventing `found`.
var provenance := "absent"


## Startup preferences for a profile that may not have a user file yet:
## the user's own config wins; otherwise the install template supplies the
## same keys retail copies on first run. Never reports a template as user.
static func load_startup(user_path: String, install_root: String) -> RefCounted:
	var user: RefCounted = new(user_path)
	if user.found:
		user.provenance = "user"
		return user
	var template: RefCounted = new(InstallProfile.settings_path(install_root))
	if template.found:
		template.provenance = "install-template"
		return template
	var absent: RefCounted = new("")
	absent.provenance = "absent"
	return absent


func resource_path(install_root: String) -> String:
	var path := _language_resource(install_root, values.get("LANGUAGE", ""))
	if path.is_empty() and provenance != "install-template":
		var template := new(InstallProfile.settings_path(install_root))
		path = _language_resource(install_root, template.values.get("LANGUAGE", ""))
	return InstallProfile.resolve_case(install_root, "scripts/us/global.res") if path.is_empty() else path


static func _language_resource(install_root: String, language: String) -> String:
	var code := language.to_lower()
	if code.length() != 2 or not code.is_valid_identifier() or code[0] == "_" or code[1] == "_" or code[1].is_valid_int():
		return ""
	return InstallProfile.resolve_case(install_root, "scripts/%s/global.res" % code)


func _init(path: String) -> void:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return
	while not f.eof_reached():
		var line := f.get_line()
		var sep := line.find(":")
		if sep <= 0:
			continue
		var key := line.substr(0, sep).strip_edges()
		var value := line.substr(sep + 1).strip_edges()
		values[key] = value
		var list: PackedStringArray = lists.get(key, PackedStringArray())
		list.append(value)
		lists[key] = list
	found = values.size() > 0


func int_value(key: String, fallback: int) -> int:
	if not values.has(key):
		return fallback
	return int(values[key])


## FULLSCREEN: 1 -> start in fullscreen (the retail config beats the
## command line in retail; here the flag wins if given, else this applies).
func wants_fullscreen() -> bool:
	return int_value("FULLSCREEN", 0) == 1


## 809C010: absent/empty defaults on; otherwise a nonzero integer enables SOUND.
func wants_sound() -> bool:
	var text: String = values.get("SOUND", "")
	return text.is_empty() or int(text) != 0


## Linux809CA66 (00010:3754-3822) reads VIOLENCE, not DETAILLEVEL.
## Its string constructor's omitted argument is proven by exact disassembly
## 809CA82 -> literal86D4C4D "VIOLENCE"; nonempty atoi==1 admits blood.
## An absent/empty entry is explicitly inserted as0 and returnsfalse.
func native_blood_enabled() -> bool:
	return int_value("VIOLENCE", 0) == 1


## Linux00010:1736-1745 stores atoi(DETAILLEVEL) into an unsigned byte,
## accepts0..2, otherwise stores2. A missing entry leaves the owned global
## unchanged, so this reader cannot invent its initial value.
func native_corpse_detail() -> Dictionary:
	if not values.has("DETAILLEVEL") or values["DETAILLEVEL"].is_empty():
		return {"error": "native corpse detail requires owned DETAILLEVEL/global8906DA0"}
	var byte_value := int(values["DETAILLEVEL"]) & 0xff
	return {"corpse_detail": byte_value if byte_value <= 2 else 2}


## Linux809C010/809C5EC/809F00A (00010), applied by startup2648..2658:
## SOUND is atoi!=0, missing/empty =>1; quality missing/empty =>2;
## SFXVOLUME missing/empty =>64, otherwise atoi/128 (NOT /127 or /100).
## This reads preferences without inserting defaults into the user's file.
func native_sfx_preferences() -> Dictionary:
	var quality_text: String = values.get("SOUNDQUALITY", "")
	var volume_text: String = values.get("SFXVOLUME", "")
	return {"enabled": wants_sound(),
		"quality": 2 if quality_text.is_empty() else (int(quality_text) & 0xffff),
		"sfx_volume": 0.5 if volume_text.is_empty() else float(int(volume_text)) / 128.0}
