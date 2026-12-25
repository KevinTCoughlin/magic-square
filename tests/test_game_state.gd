extends GutTest

## Unit tests for GameState persistence. Uses a scratch save file, never the real save.

const TEST_SAVE_PATH := "user://gut_test_game_state.json"

var _saved_path: String
var _saved_state: Array


func before_all() -> void:
	_saved_path = GameState.save_path
	_saved_state = [
		GameState.session.duplicate(true),
		GameState.stats.duplicate(true),
		GameState.settings.duplicate(true),
		GameState.has_active_session(),
	]
	GameState.save_path = TEST_SAVE_PATH


func after_all() -> void:
	_remove_test_files()
	GameState.save_path = _saved_path
	GameState.session = _saved_state[0]
	GameState.stats = _saved_state[1]
	GameState.settings = _saved_state[2]
	GameState._has_active_session = _saved_state[3]


func before_each() -> void:
	GameState.reset_all()


func _remove_test_files() -> void:
	for path: String in [TEST_SAVE_PATH, TEST_SAVE_PATH + ".tmp", TEST_SAVE_PATH + ".bak"]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)


func _load_from(text: String) -> void:
	var file := FileAccess.open(TEST_SAVE_PATH, FileAccess.WRITE)
	file.store_string(text)
	file.close()
	GameState.session = {"stale": true}
	GameState.stats = {}
	GameState.settings = {}
	GameState.load_state()


## Default stats with some fields replaced.
static func _stats(fields: Dictionary) -> Dictionary:
	var stats: Dictionary = GameState._default_stats()
	stats.merge(fields, true)
	return stats


func _assert_defaults() -> void:
	assert_eq(GameState.session, {}, "Session should be empty")
	assert_false(GameState.has_active_session())
	assert_eq(GameState.stats, _stats({}))
	assert_eq(GameState.settings, {"locale": "en", "high_contrast": false})


func test_partial_stats_merge_into_defaults() -> void:
	_load_from('{"version": 1, "stats": {"completed": 3}}')
	assert_eq(GameState.stats, _stats({"completed": 3}))
	GameState.record_attempt()
	GameState.record_completion(1, 12.5)
	assert_eq(GameState.stats.attempted, 1)
	assert_eq(GameState.stats.completed, 4)
	assert_eq(GameState.stats.best_times, {"1": 12.5})


func test_wrong_typed_stats_fields_fall_back() -> void:
	_load_from(
		(
			'{"version": 1, "stats": {"completed": "x", "attempted": 2,'
			+ ' "best_times": {"0": 9.5, "1": "fast", "2": -1}}}'
		)
	)
	assert_eq(GameState.stats, _stats({"attempted": 2, "best_times": {"0": 9.5}}))
	_load_from('{"version": 1, "stats": [1, 2]}')
	assert_eq(GameState.stats, _stats({}))


func test_fractional_total_counts_fall_back() -> void:
	_load_from('{"version": 1, "stats": {"completed": 2.5, "attempted": 3.75}}')
	assert_eq(GameState.stats.completed, 0, "fractional completed count should fall back to 0")
	assert_eq(GameState.stats.attempted, 0, "fractional attempted count should fall back to 0")


## 1e400 parses as infinity, which loaded as the 64-bit maximum: the next game
## made the count negative.
func test_counts_past_doubles_fall_back() -> void:
	_load_from(
		(
			'{"version": 1, "stats": {"completed": 1e400, "attempted": 9223372036854775807,'
			+ ' "best_times": {"1": 1e400, "2": 30}}}'
		)
	)
	assert_eq(GameState.stats, _stats({"best_times": {"2": 30.0}}))
	GameState.record_attempt()
	assert_eq(GameState.stats.attempted, 1)
	_load_from('{"version": 1, "stats": {"completed": 9007199254740992}}')
	assert_eq(GameState.stats.completed, 9007199254740992, "2^53 is the largest exact count")


func test_non_dict_settings_ignored() -> void:
	for raw: String in ["null", "[]", '"dark"', "3"]:
		_load_from('{"version": 1, "settings": %s}' % raw)
		assert_eq(GameState.settings, {"locale": "en", "high_contrast": false}, raw)


func test_wrong_typed_settings_fall_back_per_field() -> void:
	_load_from('{"version": 1, "settings": {"locale": 5, "high_contrast": true}}')
	assert_eq(GameState.settings, {"locale": "en", "high_contrast": true})
	_load_from('{"version": 1, "settings": {"locale": "de", "high_contrast": "yes"}}')
	assert_eq(GameState.settings, {"locale": "de", "high_contrast": false})


func test_non_dict_root_uses_defaults() -> void:
	for text: String in ["[]", '"save"', "5", "null"]:
		_load_from(text)
		assert_push_warning("not an object")
		_assert_defaults()


func test_wrong_typed_version_uses_defaults() -> void:
	for version: String in ['"1"', "null", "[1]", "2"]:
		_load_from('{"version": %s, "stats": {"completed": 7}}' % version)
		assert_push_warning("version mismatch")
		_assert_defaults()


func test_non_dict_session_discarded() -> void:
	_load_from('{"version": 1, "session": [1, 2, 3]}')
	assert_eq(GameState.session, {})
	assert_false(GameState.has_active_session())


func test_save_is_atomic_and_round_trips() -> void:
	var puzzle := {"solution": [2, 7, 6, 9, 5, 1, 4, 3, 8], "target_sum": 15}
	var grid: Array[int] = [0, 7, 0, 9, 5, 1, 4, 3, 8]
	GameState.save_session(puzzle, grid, 9223372036854775807, 2, 42.5)
	# Saving twice exercises replacing an existing file.
	GameState.save_session(puzzle, grid, 9223372036854775807, 2, 43.5)
	assert_true(FileAccess.file_exists(TEST_SAVE_PATH))
	assert_false(FileAccess.file_exists(TEST_SAVE_PATH + ".tmp"), "Temp file should be renamed")

	GameState.session = {}
	GameState.load_state()
	assert_true(GameState.has_active_session())
	assert_eq(GameState.session.seed, "9223372036854775807", "Seed should be stored as a string")
	assert_eq(GameState.session.elapsed, 43.5)
	assert_eq(GameState.session.difficulty, 2.0)


func _read(path: String) -> String:
	return FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else ""


## A save the game cannot read (truncated, garbled, or from a newer version) is
## kept as save.json.bak before the next save replaces it, so progress in it
## is not lost.
func test_unreadable_save_is_kept_before_it_is_replaced() -> void:
	GameState.stats = {"completed": 41, "attempted": 50, "best_times": {"2": 12.5}}
	GameState.save_state()
	var good := _read(TEST_SAVE_PATH)
	var newer := good.replace('"version": 1', '"version": 2')
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261215
	var docs: PackedStringArray = [newer, "", "{", "[]", "null", good.left(good.length() / 2)]
	for i in 60:
		var at := rng.randi() % good.length()
		docs.append(good.left(at))
		docs.append(good.left(at) + char(rng.randi_range(32, 126)) + good.substr(at + 1))
	for doc in docs:
		var json := JSON.new()
		var readable: bool = (
			json.parse(doc) == OK
			and json.data is Dictionary
			and (json.data as Dictionary).get("version") == 1.0
		)
		_remove_test_files()
		var file := FileAccess.open(TEST_SAVE_PATH, FileAccess.WRITE)
		file.store_string(doc)
		file.close()
		GameState.load_state()
		# What a fresh boot does next: start a game and save over the file.
		GameState.record_attempt()
		if readable:
			continue
		assert_eq(GameState.stats.attempted, 1, "Unreadable save should load as defaults")
		assert_eq(
			_read(TEST_SAVE_PATH + ".bak"),
			doc,
			"Unreadable save should be kept: %s" % doc.c_escape()
		)


## On Windows the rename removes the old save before moving the new one in. A
## crash between the two leaves only save.json.tmp, which holds the whole save.
func test_save_left_only_in_temp_file_is_recovered() -> void:
	GameState.stats = {"completed": 9, "attempted": 10, "best_times": {}}
	GameState.save_state()
	DirAccess.rename_absolute(TEST_SAVE_PATH, TEST_SAVE_PATH + ".tmp")
	GameState.load_state()
	assert_eq(GameState.stats.completed, 9, "Stats should be read from the temp file")
	GameState.record_attempt()
	assert_true(FileAccess.file_exists(TEST_SAVE_PATH))
	assert_false(FileAccess.file_exists(TEST_SAVE_PATH + ".tmp"))
	assert_eq(GameState.stats.attempted, 11)
