extends GutTest

## Property test for playing the game. Each step does something a player can
## do (type or paste into a cell, press keys, pick a difficulty, start a game
## with any seed text, take a hint, solve the puzzle, quit and relaunch) and then checks the
## game's invariants: cells hold what they show, given cells never change, the
## puzzle stays a magic square, the status line matches the grid, each solved
## puzzle counts once under its own difficulty (with a best time only if no
## hint was used, and counted as hinted otherwise), the win line shows only
## once solved, a hint never leaves a winnable board unwinnable, and a
## relaunch resumes the puzzle, entries and hint count saved. FUZZ_STEPS sets the number of steps (default 600),
## FUZZ_SEED the generator. Uses a scratch save file, never the real save.

const GameScene := preload("res://game.tscn")
const PuzzleGen := preload("res://puzzle_generator.gd")
const Game := preload("res://game.gd")
const TEST_SAVE_PATH := "user://gut_test_play_fuzz.json"
const TEXTS: Array[String] = [
	"",
	"0",
	"00",
	"05",
	"7",
	"42",
	"99",
	"100",
	"-5",
	"+3",
	"1e2",
	" 4",
	"x",
	"٣",
	"１２",
	"9\n",
	"12345678901234567890",
]
const SEEDS: Array[String] = [
	"", "0", "7", "42", "-3", "+8", "abc", " 5", "9223372036854775807", "99999999999999999999"
]
const KEYS: Array[int] = [
	KEY_0,
	KEY_1,
	KEY_5,
	KEY_9,
	KEY_A,
	KEY_MINUS,
	KEY_BACKSPACE,
	KEY_DELETE,
	KEY_LEFT,
	KEY_RIGHT,
	KEY_UP,
	KEY_DOWN,
	KEY_HOME,
	KEY_END,
]

var _saved_path: String
var _saved_state: Array
var _game: Node
var _completed := 0
var _attempted := 0
var _best_keys := {}
var _completed_by := {}
var _hinted_by := {}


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


func _launch() -> void:
	var resuming := GameState.has_active_session()
	_game = GameScene.instantiate()
	add_child(_game)
	if not resuming:
		_attempted += 1


func _quit() -> void:
	_game._save_progress()
	remove_child(_game)
	_game.free()
	GameState.session = {}
	GameState.load_state()


func _editable(rng: RandomNumberGenerator) -> Node:
	var editable: Array[Node] = []
	for cell: Node in _game.cells:
		if cell.is_editable:
			editable.append(cell)
	return editable[rng.randi() % editable.size()] if not editable.is_empty() else null


func _type(cell: Node, text: String) -> void:
	cell.input.text = text
	cell._on_text_changed(cell.input.text)


func _press(keycode: Key, unicode: int) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventKey.new()
		event.keycode = keycode
		event.unicode = unicode if pressed else 0
		event.pressed = pressed
		get_viewport().push_input(event)


func _grid() -> Array[int]:
	var grid: Array[int] = []
	for cell: Node in _game.cells:
		grid.append(cell.get_value())
	return grid


func _step(rng: RandomNumberGenerator) -> String:
	var action := rng.randi() % 11
	var cell := _editable(rng)
	var what := "nothing"
	match action:
		0, 1:
			if cell:
				var text: String = TEXTS[rng.randi() % TEXTS.size()]
				_type(cell, text)
				what = "type %s into %d" % [text.c_escape(), cell.cell_index]
		2, 3:
			if cell:
				cell.input.grab_focus()
			for i in rng.randi_range(1, 4):
				var key: Key = KEYS[rng.randi() % KEYS.size()]
				var unicode := 0
				if key >= KEY_0 and key <= KEY_9 or key == KEY_A or key == KEY_MINUS:
					unicode = key if key != KEY_A else "a".unicode_at(0)
				_press(key, unicode)
			# LineEdit reports typed text at the end of the frame.
			await get_tree().process_frame
			await get_tree().process_frame
			what = "keys"
		4:
			_game.difficulty_option.select(rng.randi() % 3)
			what = "pick difficulty %d" % _game.difficulty_option.get_selected_id()
		5:
			_game.seed_input.text = SEEDS[rng.randi() % SEEDS.size()]
			_game._on_new_game_pressed()
			_attempted += 1
			what = "new game, seed %s" % _game.seed_input.text
		6, 7:
			var puzzle: Dictionary = _game.current_puzzle
			for i in 9:
				if not puzzle.visible_mask[i]:
					_type(_game.cells[i], str(puzzle.solution[i]))
			what = "solve"
		8:
			var completed: bool = _game.puzzle_completed
			var puzzle: Dictionary = _game.current_puzzle
			var grid := _grid()
			var hints: int = _game.hints_used
			_quit()
			_launch()
			if not completed:
				assert_eq(_game.current_puzzle, puzzle, "relaunch resumes the puzzle")
				assert_eq(_grid(), grid, "relaunch resumes the entries")
				assert_eq(_game.difficulty_option.get_selected_id(), puzzle.difficulty)
				assert_eq(_game.hints_used, hints, "relaunch resumes the hint count")
			what = "relaunch (completed %s)" % completed
		10:
			var puzzle: Dictionary = _game.current_puzzle
			var winnable := _winnable(puzzle, _grid())
			var hints: int = _game.hints_used
			var completed: bool = _game.puzzle_completed
			var used: bool = _game.use_hint()
			assert_eq(used, not completed, "a hint is given until the puzzle is solved")
			if used:
				assert_eq(_game.hints_used, hints + 1, "a hint counts once")
				if winnable:
					assert_true(_winnable(puzzle, _grid()), "a hint kept the board winnable")
			what = "hint (%s)" % used
	return what


## True if some square of values 1-99 keeps the givens and the entries.
static func _winnable(puzzle: Dictionary, grid: Array[int]) -> bool:
	var known: Array[int] = []
	for i in 9:
		known.append(puzzle.solution[i] if puzzle.visible_mask[i] else grid[i])
	return not PuzzleGen.matching_squares(puzzle.target_sum, known).is_empty()


func _check(trail: String) -> void:
	var puzzle: Dictionary = _game.current_puzzle
	var solution: Array[int] = puzzle.solution
	var target: int = puzzle.target_sum
	assert_true(PuzzleGen.validate_solution(solution, target).valid, "magic, %s" % trail)
	assert_true(solution.min() >= 1 and solution.max() <= 99, "range, %s" % trail)
	for i in 9:
		var cell: Node = _game.cells[i]
		var value: int = cell.get_value()
		if puzzle.visible_mask[i]:
			assert_false(cell.is_editable, "given cell %d editable, %s" % [i, trail])
			assert_eq(value, solution[i], "given cell %d changed, %s" % [i, trail])
		else:
			var text: String = cell.input.text
			var shown := int(text) if text != "" else 0
			assert_true(text.length() <= 2 and (text == "" or text.is_valid_int()), trail)
			assert_false(text.begins_with("-") or text.begins_with("+"), trail)
			assert_eq(value, shown, "cell %d shows %s, %s" % [i, text, trail])

	var grid := _grid()
	var solved: bool = not grid.has(0) and PuzzleGen.validate_solution(grid, target).valid
	var status: String = _game.status_label.text
	if grid.has(0):
		assert_eq(status, tr(&"STATUS_FILL"), trail)
	else:
		assert_eq(status, tr(&"STATUS_CORRECT" if solved else &"STATUS_WRONG"), trail)
	if solved:
		assert_true(_game.puzzle_completed, "solved but not completed, %s" % trail)

	var stats: Dictionary = GameState.stats
	assert_eq(stats.completed, _completed, "completed count, %s" % trail)
	assert_eq(stats.attempted, _attempted, "attempted count, %s" % trail)
	assert_eq(stats.best_times.keys().size(), _best_keys.size(), "best time keys, %s" % trail)
	for key: String in _best_keys:
		assert_true(stats.best_times.has(key), "best time %s, %s" % [key, trail])
	assert_eq(stats.completed_by_difficulty, _completed_by, "solves by difficulty, %s" % trail)
	assert_eq(stats.hinted_by_difficulty, _hinted_by, "hinted solves by difficulty, %s" % trail)
	assert_eq(_game.result_label.visible, _game.puzzle_completed, "win line, %s" % trail)

	if not _game.puzzle_completed:
		# A relaunch reads numbers back from JSON as floats; compare values.
		var session: Dictionary = GameState.session
		var saved_grid: Array[int] = []
		for value: Variant in session.get("grid", []):
			saved_grid.append(int(value))
		var saved_puzzle := Game.sanitize_puzzle(session.get("puzzle"))
		assert_eq(saved_puzzle, puzzle, "saved puzzle, %s" % trail)
		assert_eq(saved_grid, grid, "saved grid, %s" % trail)
		assert_eq(int(session.get("difficulty")), puzzle.difficulty, "saved difficulty, %s" % trail)
		assert_eq(int(session.get("hints")), _game.hints_used, "saved hint count, %s" % trail)


func test_random_play() -> void:
	var steps := int(OS.get_environment("FUZZ_STEPS")) if OS.has_environment("FUZZ_STEPS") else 600
	var rng := RandomNumberGenerator.new()
	rng.seed = int(OS.get_environment("FUZZ_SEED")) if OS.has_environment("FUZZ_SEED") else 20261215
	GameState.reset_all()
	_launch()
	var trail: PackedStringArray = []
	for i in steps:
		var was_completed: bool = _game.puzzle_completed
		var puzzle: Dictionary = _game.current_puzzle
		var action: String = await _step(rng)
		trail.append(action)
		if trail.size() > 8:
			trail.remove_at(0)
		# A puzzle counts once, when it turns solved, under its own difficulty.
		if _game.puzzle_completed and (not was_completed or _game.current_puzzle != puzzle):
			_completed += 1
			var key := str(_game.current_puzzle.difficulty)
			_completed_by[key] = int(_completed_by.get(key, 0)) + 1
			if _game.hints_used == 0:
				_best_keys[key] = true
			else:
				_hinted_by[key] = int(_hinted_by.get(key, 0)) + 1
		_check("step %d after %s" % [i, " / ".join(trail)])
		if is_failing():
			break
	remove_child(_game)
	_game.free()
