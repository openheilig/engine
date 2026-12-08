class_name GameLog
extends Logger
## One log file for desktop and Android: user://logs/openheilig.log.
##
## Engine and script errors (push_error, push_warning, script errors) reach it
## through OS.add_logger, so existing call sites need no change. Game messages
## go through info/warn/error. Every error line is flushed at once, so a crash
## right after it still leaves the line on disk. start() moves the previous
## session's file to openheilig.prev.log, which keeps the log to one session
## per file without any rotation or size logic.
##
## Plain print() output is not copied into the file: it already reaches stdout
## and, on Android, logcat. Copying it would loop back through this logger.
## Retail bytes, save contents and absolute install paths are never logged.

const DIR := "user://logs"
const PATH := DIR + "/openheilig.log"
const PREVIOUS := DIR + "/openheilig.prev.log"

static var _file: FileAccess
static var _lock := Mutex.new()
static var _sink: GameLog

## Opens the file for this session and registers the engine error hook.
## Idempotent. Call once, as early as possible in boot.
static func start(context: Dictionary = {}) -> void:
	if _sink != null:
		return
	DirAccess.make_dir_recursive_absolute(DIR)
	if FileAccess.file_exists(PREVIOUS):
		DirAccess.remove_absolute(PREVIOUS)
	if FileAccess.file_exists(PATH):
		DirAccess.rename_absolute(PATH, PREVIOUS)
	_file = FileAccess.open(PATH, FileAccess.WRITE)
	_sink = GameLog.new()
	OS.add_logger(_sink)
	info("boot", "log started")
	for key in context:
		info("context", "%s=%s" % [key, context[key]])


## The environment fields that matter for graphics and platform reports.
static func device_context() -> Dictionary:
	return {
		"version": ProjectSettings.get_setting("application/config/version", "dev"),
		"os": "%s %s" % [OS.get_name(), OS.get_version()],
		"model": OS.get_model_name(),
		"display_server": DisplayServer.get_name(),
		"rendering_method": RenderingServer.get_current_rendering_method(),
		"rendering_driver": RenderingServer.get_current_rendering_driver_name(),
		"adapter": "%s / %s" % [RenderingServer.get_video_adapter_vendor(), RenderingServer.get_video_adapter_name()],
		"adapter_api": RenderingServer.get_video_adapter_api_version(),
	}


## Every line is flushed: boot_bench and crashes kill the process without a clean
## close, and buffered lines are lost then. Lines are rare, so the flush is free.
static func info(category: String, message: String) -> void:
	_write("info", category, message)


static func warn(category: String, message: String) -> void:
	_write("warn", category, message)


static func error(category: String, message: String) -> void:
	_write("error", category, message)


static func _write(level: String, category: String, message: String) -> void:
	var line := "%s\t%s\t%s\t%s" % [Time.get_datetime_string_from_system(), level, category, message]
	_lock.lock()
	if _file != null:
		_file.store_line(line)
		_file.flush()
	_lock.unlock()
	print(line)


func _log_error(_function: String, file: String, line: int, code: String,
		rationale: String, _editor_notify: bool, error_type: int,
		_script_backtraces: Array[ScriptBacktrace]) -> void:
	var level := "warn" if error_type == ERROR_TYPE_WARNING else "error"
	var text := rationale if rationale != "" else code
	_write(level, "engine", "%s:%d %s" % [file.get_file(), line, text])


## Plain print() lines are not copied (see the class note). Only printerr()
## output is kept, since that is where engine failures without a Logger error
## hook end up.
func _log_message(message: String, is_error: bool) -> void:
	if is_error:
		_write("error", "stderr", message.strip_edges())
