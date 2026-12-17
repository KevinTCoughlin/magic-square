extends Node

## Autoload singleton for game state persistence.
## Saves session, stats, and settings to user://save.json.

const SAVE_PATH := "user://save.json"
const SAVE_VERSION := 1
## The largest count a save holds exactly: JSON numbers are doubles. A larger
## one, such as 1e400 (infinity), would load as the 64-bit maximum and turn
## negative on the next game.
const MAX_COUNT := 9007199254740992

## Where state is saved. Tests point this at a scratch file.
var save_path: String = SAVE_PATH

signal state_loaded
signal state_saved

# Session state (current puzzle in progress)
# Note: Using untyped Dictionary for JSON compatibility
var session: Dictionary = {}

# Player statistics
var stats: Dictionary = _default_stats()

# User settings
var settings: Dictionary = _default_settings()

var _has_active_session: bool = false


func _ready() -> void:
	load_state()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		save_state()
		get_tree().quit()


## Stats: 'completed' and 'attempted' are totals. 'best_times' (seconds),
## 'completed_by_difficulty' and 'hinted_by_difficulty' are keyed by difficulty
## as a string. The per-difficulty counts are newer than the totals: older saves
## load without them, so their sum can be below 'completed'.
static func _default_stats() -> Dictionary:
	return {
		"completed": 0,
		"attempted": 0,
		"best_times": {},
		"completed_by_difficulty": {},
		"hinted_by_difficulty": {},
	}


static func _default_settings() -> Dictionary:
	return {"locale": "en", "high_contrast": false}


## Save current session (puzzle in progress).
## The seed is stored as a string: JSON numbers are doubles and lose precision above 2^53.
## 'hints' (hints used on this puzzle) is optional: saves from before hints lack it.
func save_session(
	puzzle: Dictionary,
	grid: Array[int],
	seed_value: int,
	difficulty: int,
	elapsed: float = 0.0,
	hints: int = 0
) -> void:
	session = {
		"puzzle": puzzle,
		"grid": grid,
		"seed": str(seed_value),
		"difficulty": difficulty,
		"elapsed": elapsed,
		"hints": hints,
	}
	_has_active_session = true
	save_state()


## Clear session (puzzle completed or abandoned)
func clear_session() -> void:
	session = {}
	_has_active_session = false
	save_state()


## Check if there's an active session to resume
func has_active_session() -> bool:
	return _has_active_session and not session.is_empty()


## Record a completed puzzle. A puzzle solved with hints counts as completed
## but sets no best time. Returns true if the time is a new best for the
## difficulty (the first unhinted solve of a difficulty is one).
## A time that is negative, infinite or not a number (never measured by the
## game's monotonic clock) also counts the solve but sets no best time.
func record_completion(difficulty: int, time_seconds: float, hints: int = 0) -> bool:
	stats.completed = _bump(stats.completed)

	var difficulty_key := str(difficulty)
	_count(stats.completed_by_difficulty, difficulty_key)
	if hints > 0:
		_count(stats.hinted_by_difficulty, difficulty_key)

	var best := get_best_time(difficulty)
	var measured := is_finite(time_seconds) and time_seconds >= 0.0
	var new_best := hints == 0 and measured and (best < 0.0 or time_seconds < best)
	if new_best:
		stats.best_times[difficulty_key] = time_seconds

	clear_session()
	return new_best


static func _count(counts: Dictionary, key: String) -> void:
	counts[key] = _bump(counts.get(key, 0))


## A count plus one, held at MAX_COUNT: a larger count would not load back
## (see _merge_stats), so a win at the cap would reset the count to 0.
static func _bump(count: Variant) -> int:
	return mini(int(count), MAX_COUNT - 1) + 1


## The best time in seconds for a difficulty, or -1.0 if it has none.
func get_best_time(difficulty: int) -> float:
	var best: Variant = stats.best_times.get(str(difficulty))
	return float(best) if best is float or best is int else -1.0


## Puzzles of a difficulty completed since per-difficulty counts were saved.
func get_completed_count(difficulty: int) -> int:
	return int(stats.completed_by_difficulty.get(str(difficulty), 0))


## Puzzles of a difficulty completed with hints (these set no best time).
func get_hinted_count(difficulty: int) -> int:
	return int(stats.hinted_by_difficulty.get(str(difficulty), 0))


## Record a puzzle attempt (started but not necessarily completed)
func record_attempt() -> void:
	stats.attempted = _bump(stats.attempted)
	save_state()


## Update a setting
func set_setting(key: String, value: Variant) -> void:
	settings[key] = value
	save_state()


## Get a setting with default fallback
func get_setting(key: String, default: Variant = null) -> Variant:
	return settings.get(key, default)


## Save all state to disk.
## Writes a temp file and renames it over the save, so a crash mid-write
## cannot leave a truncated save behind.
func save_state() -> void:
	var data := {
		"version": SAVE_VERSION,
		"session": session,
		"stats": stats,
		"settings": settings,
	}

	var tmp_path := save_path + ".tmp"
	var file := FileAccess.open(tmp_path, FileAccess.WRITE)
	if not file:
		push_warning("GameState: Failed to save state to %s" % tmp_path)
		return
	# Full precision: by default floats keep 14 digits, so a best time could
	# read differently after a relaunch (59.99999999999999 s as 01:00).
	var written := file.store_string(JSON.stringify(data, "\t", true, true))
	file.close()
	if not written:
		push_warning("GameState: Failed to write %s" % tmp_path)
		DirAccess.remove_absolute(tmp_path)
		return
	var err := DirAccess.rename_absolute(tmp_path, save_path)
	if err != OK:
		push_warning("GameState: Failed to replace %s (%s)" % [save_path, error_string(err)])
		DirAccess.remove_absolute(tmp_path)
		return
	state_saved.emit()


## Load state from disk, replacing the in-memory state.
## A missing or unreadable save gives the defaults; malformed fields fall back
## to their defaults one by one.
func load_state() -> void:
	session = {}
	stats = _default_stats()
	settings = _default_settings()
	_has_active_session = false

	# On Windows, replacing the save removes it before moving the temp file in,
	# so a crash between the two leaves the whole save in the temp file.
	var path := save_path
	if not FileAccess.file_exists(path):
		path = save_path + ".tmp"
		if not FileAccess.file_exists(path):
			state_loaded.emit()
			return

	var file := FileAccess.open(path, FileAccess.READ)
	if not file:
		push_warning("GameState: Failed to open save file")
		state_loaded.emit()
		return

	var content := file.get_as_text()
	file.close()

	var json := JSON.new()
	var error := json.parse(content)
	var data: Dictionary = json.data if error == OK and json.data is Dictionary else {}
	var version: Variant = data.get("version", 0)
	var readable := false
	if error != OK:
		push_warning("GameState: Failed to parse save file: %s" % json.get_error_message())
	elif not json.data is Dictionary:
		push_warning("GameState: Save file root is not an object, resetting")
	elif not (version is int or version is float) or version != SAVE_VERSION:
		push_warning("GameState: Save file version mismatch, resetting")
	else:
		readable = true
	if not readable:
		_keep_unreadable(path)
		state_loaded.emit()
		return

	var raw_session: Variant = data.get("session", {})
	session = raw_session if raw_session is Dictionary else {}
	stats = _merge_stats(data.get("stats"))
	settings = _merge_settings(data.get("settings"))
	_has_active_session = not session.is_empty()

	state_loaded.emit()


## Move a save that could not be read to save.json.bak, so the next save does
## not destroy the progress in it (a newer version's save, or a damaged one).
func _keep_unreadable(path: String) -> void:
	var backup := save_path + ".bak"
	var err := DirAccess.rename_absolute(path, backup)
	if err != OK:
		push_warning("GameState: Failed to keep %s as %s (%s)" % [path, backup, error_string(err)])
	else:
		push_warning("GameState: Kept the unreadable save as %s" % backup)


## Defaults overlaid with the well-typed fields of a loaded stats value.
static func _merge_stats(raw: Variant) -> Dictionary:
	var merged := _default_stats()
	if not raw is Dictionary:
		return merged
	var loaded: Dictionary = raw
	for key: String in ["completed", "attempted"]:
		var count: Variant = loaded.get(key)
		if (count is int or count is float) and count >= 0 and count <= MAX_COUNT:
			merged[key] = int(count)
	var raw_times: Variant = loaded.get("best_times")
	if raw_times is Dictionary:
		var times: Dictionary = raw_times
		for key: Variant in times:
			var time: Variant = times[key]
			if (
				key is String
				and (time is int or time is float)
				and time >= 0
				and is_finite(float(time))
			):
				merged.best_times[key] = float(time)
	for field: String in ["completed_by_difficulty", "hinted_by_difficulty"]:
		var raw_counts: Variant = loaded.get(field)
		if raw_counts is Dictionary:
			var counts: Dictionary = raw_counts
			var kept: Dictionary = merged[field]
			for key: Variant in counts:
				if key is String and _is_count(counts[key]):
					kept[key] = int(counts[key])
	return merged


## A whole number a save can hold exactly, from 0 to MAX_COUNT.
static func _is_count(value: Variant) -> bool:
	if value is int:
		return value >= 0 and value <= MAX_COUNT
	if value is float:
		var f: float = value
		return f >= 0.0 and f <= MAX_COUNT and f == floorf(f)
	return false


## Defaults overlaid with a loaded settings value. Known keys keep their type;
## unknown keys are kept as-is.
static func _merge_settings(raw: Variant) -> Dictionary:
	var merged := _default_settings()
	if not raw is Dictionary:
		return merged
	var loaded: Dictionary = raw
	for key: Variant in loaded:
		var value: Variant = loaded[key]
		if not merged.has(key) or typeof(value) == typeof(merged[key]):
			merged[key] = value
	return merged


## Reset all state (for debugging/testing)
func reset_all() -> void:
	session = {}
	stats = _default_stats()
	settings = _default_settings()
	_has_active_session = false
	save_state()
