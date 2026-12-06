extends RefCounted
## Counters one worker writes and the main thread polls once per frame.
## Retail import phases are "scanning", "copying" and "verifying"; profile
## hashing leaves the phase empty and grows its totals per batch.

var _lock := Mutex.new()
var _phase := ""
var _files_done := 0
var _files_total := 0
var _bytes_done := 0
var _bytes_total := 0
var _path := ""


## Starts a phase; its done counters restart at zero.
func begin(phase: String, files_total := 0, bytes_total := 0) -> void:
	_lock.lock()
	_phase = phase
	_files_done = 0
	_files_total = files_total
	_bytes_done = 0
	_bytes_total = bytes_total
	_path = ""
	_lock.unlock()


func grow(files: int, bytes: int) -> void:
	_lock.lock()
	_files_total += files
	_bytes_total += bytes
	_lock.unlock()


## path, when given, names the file now being worked on.
func advance(files: int, bytes: int, path := "") -> void:
	_lock.lock()
	_files_done += files
	_bytes_done += bytes
	if not path.is_empty():
		_path = path
	_lock.unlock()


func snapshot() -> Dictionary:
	_lock.lock()
	var state := {"phase": _phase, "files_done": _files_done, "files_total": _files_total,
		"bytes_done": _bytes_done, "bytes_total": _bytes_total, "path": _path}
	_lock.unlock()
	return state
