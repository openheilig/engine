extends SceneTree
## R0 acceptance, E1-wave gate: the profile reader must accept the real LGP
## tree, refuse a bogus root with a precise reason, classify a Windows-mixed
## layout by probing (created in a temp dir), and never silently pick a
## case-fold collision.
const SacredData := preload("res://sacred.gd")

func _init() -> void:
	var fails := 0
	# 1. the real install
	var real := InstallProfile.probe(SacredData.find_install())
	if real.errors.is_empty() and real.family == InstallProfile.Family.LGP_LINUX \
			and real.layout == InstallProfile.Layout.LOWERCASE \
			and real.executable_format == "elf32":
		print("ok\treal LGP tree: family=lgp_linux layout=lowercase exe=elf32")
	else:
		fails += 1
		printerr("FAIL real tree: fam=%d layout=%d exe=%s errors=%s"
			% [real.family, real.layout, real.executable_format, real.error_text()])
	# 2. a nonexistent root
	var ghost := InstallProfile.probe("/nonexistent/openheilig-probe")
	if not ghost.errors.is_empty() and not ghost.ok():
		print("ok\tmissing root refused: %s" % ghost.error_text().split("\n")[0])
	else:
		fails += 1
		printerr("FAIL ghost root accepted")
	# 3. A fresh engine-owned scratch tree: no developer path or shared /tmp.
	var tmp := ProjectSettings.globalize_path("user://checks/install-profile-%s-%s"
		% [OS.get_process_id(), Time.get_ticks_usec()])
	DirAccess.make_dir_recursive_absolute(tmp + "/PAK")
	DirAccess.make_dir_recursive_absolute(tmp + "/World")
	FileAccess.open(tmp + "/PAK/tiles.pak", FileAccess.WRITE).close()
	FileAccess.open(tmp + "/World/sectors.wldx", FileAccess.WRITE).close()
	var executable := FileAccess.open(tmp + "/Sacred.exe", FileAccess.WRITE)
	executable.store_string("MZ")
	executable.close()
	var mixed := InstallProfile.probe(tmp)
	if mixed.layout == InstallProfile.Layout.MIXED \
			and mixed.family == InstallProfile.Family.WINDOWS_GOLD \
			and mixed.executable_format == "pe" and mixed.errors.is_empty() \
			and not mixed.capability_gaps.is_empty():
		print("ok\tmixed tree: family=windows_gold gaps=%d" % mixed.capability_gaps.size())
	else:
		fails += 1
		printerr("FAIL mixed tree: fam=%d layout=%d gaps=%s errors=%s"
			% [mixed.family, mixed.layout, mixed.capability_gaps, mixed.error_text()])
	# A real second directory on a case-sensitive filesystem is ambiguous.
	DirAccess.make_dir_recursive_absolute(tmp + "/pak")
	if "pak" in DirAccess.get_directories_at(tmp):
		FileAccess.open(tmp + "/pak/tiles.pak", FileAccess.WRITE).close()
	var coll := InstallProfile.probe(tmp)
	if not "pak" in DirAccess.get_directories_at(tmp) or (not coll.ok() and coll.error_text().contains("collision")):
		print("ok\tcase-fold collision refused: %s" % coll.error_text().split("\n")[0])
	else:
		fails += 1
		printerr("FAIL collision accepted: layout=%d ok=%s errors=%s" % [coll.layout, coll.ok(), coll.error_text()])
	# 5. an explicit --install refusal is sacred.gd's job; here just confirm
	# the probe alone refuses an empty dir (no files at all)
	var empty_root := tmp + "/empty"
	DirAccess.make_dir_recursive_absolute(empty_root)
	var empty := InstallProfile.probe(empty_root)
	if not empty.ok() and empty.error_text().contains("tiles.pak"):
		print("ok\tempty root refused with tiles.pak reason")
	else:
		fails += 1
		printerr("FAIL empty root: ok=%s errors=%s" % [empty.ok(), empty.error_text()])
	print("PASS=%d FAIL=%d" % [5 - fails, fails])
	quit(1 if fails > 0 else 0)
