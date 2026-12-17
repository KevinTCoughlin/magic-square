extends GutTest

## Property test for loading a save. Each case writes a random save document,
## with numbers past what a JSON double or a 64-bit int holds, wrong types and
## missing fields, loads it, and checks what the game does with it next:
## counts never go negative or stop growing, best times stay finite, a seed is
## resumed only as the number saved, a hint count only as the number saved or
## 0, a resumed puzzle is a magic square, and what is saved next loads back
## unchanged. Some cases also boot the game on the save.
## FUZZ_SAVES sets the number of cases (default 300), FUZZ_SEED the generator.

const Game := preload("res://game.gd")
const GameScene := preload("res://game.tscn")
const PuzzleGen := preload("res://puzzle_generator.gd")
const TEST_SAVE_PATH := "user://gut_test_save_fuzz.json"
const VALUES: Array[String] = [
	"0",
	"1",
	"-1",
	"2.5",
	"1e300",
	"1e400",
	"-1e400",
	"9007199254740993",
	"9223372036854775807",
	"9223372036854775808",
	"99999999999999999999",
	'"42"',
	'"9223372036854775807"',
	'"9223372036854775808"',
	'"99999999999999999999"',
	'"-3"',
	'""',
	'"en"',
	"true",
	"null",
	"[]",
	"{}",
]
const PUZZLE_KEYS: Array[String] = ["solution", "visible_mask", "target_sum", "difficulty"]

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
	for path: String in [TEST_SAVE_PATH, TEST_SAVE_PATH + ".tmp", TEST_SAVE_PATH + ".bak"]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
	GameState.save_path = _saved_path
	GameState.session = _saved_state[0]
	GameState.stats = _saved_state[1]
	GameState.settings = _saved_state[2]
	GameState._has_active_session = _saved_state[3]


func _pick(rng: RandomNumberGenerator) -> String:
	return VALUES[rng.randi() % VALUES.size()]


## A JSON object of the given fields. Each is left out one time in five.
func _object(rng: RandomNumberGenerator, fields: Dictionary) -> String:
	var parts: PackedStringArray = []
	for key: String in fields:
		if rng.randi() % 5 != 0:
			parts.append('"%s": %s' % [key, fields[key]])
	return "{%s}" % ", ".join(parts)


## The Lo Shu square, with one field sometimes replaced.
func _puzzle(rng: RandomNumberGenerator) -> String:
	var fields := {
		"solution": "[2, 7, 6, 9, 5, 1, 4, 3, 8]",
		"visible_mask": "[true, false, true, false, true, false, true, false, true]",
		"target_sum": "15",
		"difficulty": "1",
	}
	if rng.randi() % 2 == 0:
		fields[PUZZLE_KEYS[rng.randi() % PUZZLE_KEYS.size()]] = _pick(rng)
	return _object(rng, fields)


func _document(rng: RandomNumberGenerator) -> String:
	var times := _object(rng, {"1": _pick(rng), "2": _pick(rng)})
	var stats_fields := {"completed": _pick(rng), "attempted": _pick(rng), "best_times": times}
	# Saves from before per-difficulty counts lack them.
	if rng.randi() % 2 == 0:
		stats_fields["completed_by_difficulty"] = _object(rng, {"0": _pick(rng), "1": _pick(rng)})
		stats_fields["hinted_by_difficulty"] = _object(rng, {"1": _pick(rng), "2": _pick(rng)})
	var stats := _object(rng, stats_fields)
	var settings := _object(rng, {"locale": _pick(rng), "high_contrast": _pick(rng)})
	var session := _object(
		rng,
		{
			"puzzle": _puzzle(rng),
			"seed": _pick(rng),
			"difficulty": _pick(rng),
			"elapsed": _pick(rng),
			"hints": _pick(rng),
		}
	)
	return '{"version": 1, "session": %s, "stats": %s, "settings": %s}' % [session, stats, settings]


func _load(text: String) -> void:
	var file := FileAccess.open(TEST_SAVE_PATH, FileAccess.WRITE)
	file.store_string(text)
	file.close()
	GameState.load_state()


func _check(doc: String) -> void:
	_load(doc)
	var stats: Dictionary = GameState.stats
	for key: String in ["completed", "attempted"]:
		var count: Variant = stats[key]
		assert_true(count is int and count >= 0, "%s loads as %s from %s" % [key, count, doc])
	for key: Variant in stats.best_times:
		var time: Variant = stats.best_times[key]
		assert_true(
			key is String and time is float and is_finite(time) and time >= 0,
			"best time %s: %s from %s" % [key, time, doc]
		)
	for field: String in ["completed_by_difficulty", "hinted_by_difficulty"]:
		var counts: Dictionary = stats[field]
		for key: Variant in counts:
			var count: Variant = counts[key]
			assert_true(
				key is String and count is int and count >= 0 and count <= GameState.MAX_COUNT,
				"%s %s: %s from %s" % [field, key, count, doc]
			)
	assert_true(GameState.settings.locale is String, "locale from %s" % doc)
	assert_true(GameState.settings.high_contrast is bool, "high_contrast from %s" % doc)

	var raw_seed: Variant = GameState.session.get("seed")
	var seed_value := Game.parse_seed(raw_seed)
	if seed_value >= 0:
		var same: bool = (
			str(seed_value) == raw_seed if raw_seed is String else float(seed_value) == raw_seed
		)
		assert_true(same, "seed %s resumes as %d" % [raw_seed, seed_value])

	# A hint count resumes as the number saved, or 0 (also for saves without one).
	var raw_hints: Variant = GameState.session.get("hints")
	var hints := Game.parse_hint_count(raw_hints)
	assert_true(hints >= 0 and hints <= GameState.MAX_COUNT, "hints %d from %s" % [hints, doc])
	if hints > 0:
		assert_eq(float(hints), raw_hints, "hints %s resume as %d" % [raw_hints, hints])

	var puzzle := Game.sanitize_puzzle(GameState.session.get("puzzle"))
	if not puzzle.is_empty():
		assert_true(
			PuzzleGen.validate_solution(puzzle.solution, puzzle.target_sum).valid,
			"resumed puzzle %s from %s" % [puzzle, doc]
		)

	# Another game started and won: both counts grow.
	var completed: int = stats.completed
	var attempted: int = stats.attempted
	var completed_medium := GameState.get_completed_count(1)
	GameState.record_attempt()
	GameState.record_completion(1, 1.0)
	assert_true(
		(
			GameState.get_completed_count(1) > completed_medium
			or completed_medium == GameState.MAX_COUNT
		),
		"a win counts, from %s" % doc
	)
	# Counts grow, or stay at the limit a save can hold.
	assert_true(
		GameState.stats.completed > completed or completed == GameState.MAX_COUNT,
		"completed after a win, from %s" % doc
	)
	assert_true(
		GameState.stats.attempted > attempted or attempted == GameState.MAX_COUNT,
		"attempted after a game, from %s" % doc
	)

	# Relaunch: what was just saved loads back with nothing lost, even at the
	# limit (a count past MAX_COUNT would load as 0).
	var saved := GameState.stats.duplicate(true)
	GameState.load_state()
	for key: String in ["completed", "attempted"]:
		assert_eq(GameState.stats[key], saved[key], "%s after a relaunch, from %s" % [key, doc])
	assert_eq(GameState.stats.best_times, saved.best_times, "best times reload, from %s" % doc)
	for field: String in ["completed_by_difficulty", "hinted_by_difficulty"]:
		assert_eq(GameState.stats[field], saved[field], "%s reloads, from %s" % [field, doc])


## Boot the game on a loaded save: it starts or resumes a playable puzzle in
## any locale the save names, and logs no engine error (checked by GUT).
func _boot(doc: String) -> void:
	_load(doc)
	var game: Node = GameScene.instantiate()
	add_child(game)
	assert_eq(game.cells.size(), 9, "9 cells from %s" % doc)
	assert_true(
		(
			PuzzleGen
			. validate_solution(game.current_puzzle.solution, game.current_puzzle.target_sum)
			. valid
		),
		"a magic square from %s" % doc
	)
	assert_ne(TranslationServer.get_locale(), "", "a locale from %s" % doc)
	assert_true(game.undo_btn.disabled, "no undo history on boot, from %s" % doc)
	remove_child(game)
	game.free()
	TranslationServer.set_locale("en")


func test_random_saves() -> void:
	var cases := int(OS.get_environment("FUZZ_SAVES")) if OS.has_environment("FUZZ_SAVES") else 300
	var rng := RandomNumberGenerator.new()
	rng.seed = int(OS.get_environment("FUZZ_SEED")) if OS.has_environment("FUZZ_SEED") else 20261214
	for i in cases:
		_check(_document(rng))
		if is_failing():
			return


func test_random_saves_boot() -> void:
	var cases := int(OS.get_environment("FUZZ_SAVES")) if OS.has_environment("FUZZ_SAVES") else 300
	var rng := RandomNumberGenerator.new()
	rng.seed = int(OS.get_environment("FUZZ_SEED")) if OS.has_environment("FUZZ_SEED") else 20261217
	for i in maxi(1, cases / 5):
		_boot(_document(rng))
		if is_failing():
			return
