extends RefCounted
## One scene-reload request, consumed by Main; never stored in retail content.
static var pending: Dictionary = {}
const CLASSES := {
	"type_npc_seraphim": "Seraphim", "type_npc_gladiator": "Gladiator",
	"type_npc_elve": "Wood Elf", "type_npc_darkelve": "Dark Elf",
	"type_npc_magician": "Battle Mage", "type_npc_vampirelady": "Vampiress",
	"type_npc_zwerg": "Dwarf", "type_npc_daemonin": "Daemon"}
const MODELS := {
	"type_npc_daemonin": "DAEMONIA.GRN",
	"type_npc_darkelve": "DUNKELELVE.GRN",
	"type_npc_elve": "ELVE_SORCERESS.GRN",
	"type_npc_gladiator": "GLADIATOR.GRN",
	"type_npc_magician": "MAGICIAN.GRN",
	"type_npc_seraphim": "SERAPHIM.GRN",
	"type_npc_vampirelady": "VLADY_D.GRN",
	"type_npc_zwerg": "DWARF.GRN",
}
const DIFFICULTIES := ["Bronze", "Silver", "Gold", "Platinum", "Niobium"]

static func validate(selection: Dictionary, install: String) -> String:
	if selection.get("campaign") not in ["", "underworld"] or not CLASSES.has(selection.get("class")):
		return "Choose a valid campaign and hero."
	if not selection.get("difficulty") is int or selection["difficulty"] not in [0, 1]:
		return "New campaigns support Bronze or Silver; higher tiers require campaign completion."
	if not selection.get("hero_path", "") is String:
		return "The exported hero path is invalid."
	var path: String = selection.get("hero_path", "")
	if selection["campaign"] == "underworld" and path.is_empty():
		return "Underworld requires an exported hero of level 25 or higher."
	if not path.is_empty():
		var hero := Sacred.Hero.new(path)
		if not hero.found or hero.class_dir() != selection["class"]:
			return "The export is not a readable hero of the selected class."
		if selection["campaign"] == "underworld" and hero.level < 25:
			return "Underworld requires level 25; this hero is level %d." % hero.level
	var base := "bin/addon" if selection["campaign"] == "underworld" else "bin"
	var source := Sacred.Startcode.new(install.path_join(base).path_join(selection["class"]))
	if source.start_cell == Sacred.Startcode.NO_CELL:
		return "The selected campaign's start data is unavailable."
	return ""
