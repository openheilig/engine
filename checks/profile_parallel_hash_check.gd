extends "res://checks/check.gd"
## The profile hashes its small files on the WorkerThreadPool. Its digests must
## equal a serial SHA-256, its identity must be stable, and refusals must keep
## their serial text and sorted order no matter which worker finishes first.
const Profile := preload("res://formats/mod_manifest.gd")
const SAMPLES := ["bin/type_npc_seraphim/funkcode.bin", "scripts/us/global.res",
	"pak/weapon.pak", "pak/texture.tmp", "mp3/menu_addon.ogg"]

func _init() -> void:
	super()
	var install := Sacred.find_install()
	var profile := Profile.new(install)
	if not expect(profile.ok(), "real install profile composes: %s" % profile.error_text()):
		finish()
		return
	for logical: String in SAMPLES:
		var chain: Array = profile.provenance(logical)
		var bytes := FileAccess.get_file_as_bytes(install.path_join(logical))
		var context := HashingContext.new()
		context.start(HashingContext.HASH_SHA256)
		context.update(bytes)
		expect(chain.size() == 1 and chain[0]["size"] == bytes.size()
			and chain[0]["sha256"] == context.finish().hex_encode(),
			"parallel digest equals serial SHA-256: %s" % logical)
	expect(profile.identity()["sha256"] == Profile.new(install).identity()["sha256"],
		"two constructions give the same identity")

	# Every third file unreadable: one refusal each, sorted, serial wording.
	var root := ProjectSettings.globalize_path("user://_profile_parallel_%d" % Time.get_ticks_usec())
	DirAccess.make_dir_recursive_absolute(root.path_join("pak"))
	var expected := PackedStringArray()
	for i in 30:
		var path := root.path_join("pak/%02d.pak" % i)
		var f := FileAccess.open(path, FileAccess.WRITE)
		f.store_buffer(PackedByteArray([i, 1, 2, 3]))
		f.close()
		if i % 3 == 0:
			FileAccess.set_unix_permissions(path, 0)
			expected.append("cannot hash content: %s" % path)
	expect(FileAccess.open(root.path_join("pak/00.pak"), FileAccess.READ) == null,
		"fixture: mode 000 makes the file unreadable")
	var refused := Profile.new(root)
	expect(not refused.ok() and refused.error_text() == "\n".join(expected),
		"unreadable files refuse once each in sorted order: %s" % refused.error_text())
	for name in DirAccess.get_files_at(root.path_join("pak")):
		DirAccess.remove_absolute(root.path_join("pak").path_join(name))
	DirAccess.remove_absolute(root.path_join("pak"))
	DirAccess.remove_absolute(root)
	finish()
