extends GutTest

## Game scene tests: winnability, highlighting, timer, resume and navigation.
## Uses a scratch save file, never the real save.

const GameScene := preload("res://game.tscn")
const Game := preload("res://game.gd")
const PuzzleGen := preload("res://puzzle_generator.gd")
const CellScript := preload("res://cell.gd")

const TEST_SAVE_PATH := "user://gut_test_game.json"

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


func before_each() -> void:
	GameState.reset_all()


func _spawn() -> Node:
	var game: Node = GameScene.instantiate()
	add_child_autofree(game)
	return game


func _new_game(seed_value: int, difficulty_index: int) -> Node:
	var game := _spawn()
	game.difficulty_option.select(difficulty_index)
	game.seed_input.text = str(seed_value)
	game._start_new_game()
	return game


func _type(game: Node, index: int, text: String) -> void:
	var cell: Node = game.cells[index]
	cell.input.text = text
	cell._on_text_changed(text)


func _enter_solution(game: Node) -> void:
	var puzzle: Dictionary = game.current_puzzle
	for i in 9:
		if not puzzle.visible_mask[i]:
			_type(game, i, str(puzzle.solution[i]))


func _valid_session(extra: Dictionary = {}) -> Dictionary:
	var session := {
		"puzzle":
		{
			"solution": [2.0, 7.0, 6.0, 9.0, 5.0, 1.0, 4.0, 3.0, 8.0],
			"visible_mask": [false, true, true, true, false, true, true, true, true],
			"target_sum": 15.0,
			"difficulty": 0.0,
		},
		"grid": [2.0, 7.0, 6.0, 9.0, 0.0, 1.0, 4.0, 3.0, 8.0],
		"seed": "123",
		"difficulty": 0.0,
	}
	session.merge(extra, true)
	return session


func _set_session(session: Dictionary) -> void:
	GameState.session = session
	GameState._has_active_session = true


func test_seed_6_is_winnable() -> void:
	# Seed 6 used to pick target 12, whose square contains a 0 (the empty marker).
	for difficulty_index in 3:
		var game := _new_game(6, difficulty_index)
		var solution: Array = game.current_puzzle.solution
		assert_true(solution.min() >= 1, "No cell may be 0")
		_enter_solution(game)
		assert_true(
			game.puzzle_completed, "Seed 6 should be winnable (difficulty %d)" % difficulty_index
		)


func test_every_seeded_game_is_winnable() -> void:
	var stuck: Array = []
	for seed_value in 40:
		GameState.reset_all()
		var game := _new_game(seed_value, seed_value % 3)
		_enter_solution(game)
		if not game.puzzle_completed:
			stuck.append([seed_value, game.current_puzzle.target_sum])
		game.free()
	assert_eq(stuck, [], "Entering the solution should complete every puzzle")


func test_alternative_solution_highlighted_correct() -> void:
	var game := _spawn()
	# Only the center and one opposite pair are visible: several squares fit.
	var hidden: Array[int] = [1, 2, 3, 5, 6, 7]
	game.current_puzzle = PuzzleGen.new(0).generate_custom(15, hidden)
	game.puzzle_completed = false
	game._setup_grid()
	var solution: Array = game.current_puzzle.solution
	# Mirror the square across the main diagonal: same visible cells, different answer.
	var alt: Array[int] = []
	for i in 9:
		alt.append(solution[(i % 3) * 3 + i / 3])
	assert_ne(alt, solution, "Transpose should be a different square")
	for i in hidden:
		_type(game, i, str(alt[i]))
	assert_true(game.puzzle_completed, "An alternative magic square should be accepted")
	for i in hidden:
		var style: StyleBox = game.cells[i].get_theme_stylebox("panel")
		assert_eq(
			style, CellScript._get_correct_style(), "Cell %d should be highlighted correct" % i
		)


## The menu picks the next game's difficulty. Changing it mid-puzzle used to
## save the puzzle, and record its best time, under the menu's difficulty.
func test_menu_difficulty_does_not_relabel_the_current_puzzle() -> void:
	var game := _new_game(11, 0)
	assert_eq(game.current_puzzle.difficulty, PuzzleGen.Difficulty.EASY)
	game.difficulty_option.select(2)
	var puzzle: Dictionary = game.current_puzzle
	var first_hidden: int = puzzle.visible_mask.find(false)
	_type(game, first_hidden, str(puzzle.solution[first_hidden]))
	assert_eq(int(GameState.session.difficulty), 0, "Session should keep the puzzle's difficulty")

	# Quit and relaunch: the Easy puzzle resumes as Easy.
	game._save_progress()
	game.free()
	GameState.session = {}
	GameState.load_state()
	game = _spawn()
	assert_eq(game.difficulty_option.get_selected_id(), 0)

	game.difficulty_option.select(2)
	_enter_solution(game)
	assert_true(game.puzzle_completed)
	assert_eq(GameState.stats.best_times.keys(), ["0"], "An Easy win is an Easy best time")


func test_session_saves_elapsed_time() -> void:
	var game := _new_game(7, 1)
	game.puzzle_start_time -= 50.0
	var puzzle: Dictionary = game.current_puzzle
	for i in 9:
		if not puzzle.visible_mask[i]:
			_type(game, i, "1")
			break
	assert_almost_eq(float(GameState.session.elapsed), 50.0, 1.0)


func test_timer_resumes_from_saved_elapsed() -> void:
	_set_session(_valid_session({"elapsed": 100.0}))
	var game := _spawn()
	var elapsed: float = Time.get_ticks_msec() / 1000.0 - game.puzzle_start_time
	assert_almost_eq(elapsed, 100.0, 1.0, "Clock should continue from the saved time")
	_type(game, 0, "2")
	_type(game, 4, "5")
	assert_true(game.puzzle_completed)
	assert_true(GameState.stats.best_times["0"] >= 100.0, "Best time should include saved time")


func test_valid_session_resumes() -> void:
	_set_session(_valid_session())
	var game := _spawn()
	assert_eq(game.current_seed, 123)
	assert_eq(game.seed_input.text, "123")
	assert_eq(game.cells[0].get_value(), 2, "Saved entry should be restored")
	assert_string_contains(game.cells[0].input.accessibility_name, tr(&"A11Y_CELL_VALUE") % 2)
	assert_eq(game.cells[4].get_value(), 0)
	assert_eq(game.difficulty_option.get_selected_id(), 0)


func test_malformed_sessions_are_discarded() -> void:
	var puzzle: Dictionary = _valid_session().puzzle
	var bad_puzzles: Array = [
		null,
		[],
		{},
		{"visible_mask": puzzle.visible_mask, "target_sum": 15},
		{"solution": puzzle.solution, "target_sum": 15},
		{"solution": [1, 2, 3], "visible_mask": puzzle.visible_mask, "target_sum": 15},
		{"solution": puzzle.solution, "visible_mask": [true], "target_sum": 15},
		{"solution": puzzle.solution, "visible_mask": puzzle.visible_mask},
		{"solution": puzzle.solution, "visible_mask": puzzle.visible_mask, "target_sum": "15"},
		{"solution": "123456789", "visible_mask": puzzle.visible_mask, "target_sum": 15},
		{
			"solution": [2, 7, 6, 9, 5, 1, 4, 3, "8"],
			"visible_mask": puzzle.visible_mask,
			"target_sum": 15
		},
		{
			"solution": puzzle.solution,
			"visible_mask": [1, 1, 1, 1, 0, 1, 1, 1, 1],
			"target_sum": 15
		},
		{
			"solution": [1, 6, 5, 8, 4, 0, 3, 2, 7],
			"visible_mask": puzzle.visible_mask,
			"target_sum": 12
		},
		{
			"solution": [2, 7, 6, 9, 5, 1, 4, 3, 9],
			"visible_mask": puzzle.visible_mask,
			"target_sum": 15
		},
		{"solution": puzzle.solution, "visible_mask": puzzle.visible_mask, "target_sum": 16},
	]
	for bad: Variant in bad_puzzles:
		GameState.reset_all()
		_set_session({"puzzle": bad, "grid": [1, 2, 3, 4, 5, 6, 7, 8, 9], "seed": 5})
		var game := _spawn()
		assert_push_warning("invalid")
		assert_eq(game.cells.size(), 9, "Game should boot for %s" % [bad])
		var fresh: Dictionary = game.current_puzzle
		var solution: Array[int] = fresh.solution
		assert_true(PuzzleGen.validate_solution(solution, fresh.target_sum).valid)
		assert_eq(GameState.session.puzzle, fresh, "Bad session should be replaced")
		game.free()


func test_bad_grid_and_elapsed_values_are_ignored() -> void:
	_set_session(
		_valid_session({"grid": ["2", null, 6, 9, 5, 1, 4, 3, 8], "elapsed": "soon", "seed": []})
	)
	var game := _spawn()
	assert_eq(game.cells[0].get_value(), 0, "Non-numeric entries should be skipped")
	assert_eq(game.current_seed, -1)
	var elapsed: float = Time.get_ticks_msec() / 1000.0 - game.puzzle_start_time
	assert_almost_eq(elapsed, 0.0, 1.0)


func test_parse_seed() -> void:
	assert_eq(Game.parse_seed("9223372036854775807"), 9223372036854775807)
	assert_eq(Game.parse_seed(9223372036854775807), 9223372036854775807)
	assert_eq(Game.parse_seed(9223372036854775296), 9223372036854775296)
	assert_eq(Game.parse_seed("42"), 42)
	assert_eq(Game.parse_seed(42.0), 42, "Older saves stored the seed as a number")
	assert_eq(Game.parse_seed(-1), -1)
	assert_eq(Game.parse_seed("-5"), -1)
	assert_eq(Game.parse_seed("abc"), -1)
	assert_eq(Game.parse_seed(null), -1)
	assert_eq(Game.parse_seed(1.5), -1)
	assert_eq(Game.parse_seed("+0042"), 42)


## Past 64 bits, int() clamps to another seed and logs an engine error.
func test_parse_seed_refuses_seeds_past_64_bits() -> void:
	assert_eq(Game.parse_seed("9223372036854775808"), -1)
	assert_eq(Game.parse_seed("99999999999999999999"), -1)
	assert_eq(Game.parse_seed("+09223372036854775807"), 9223372036854775807)
	assert_eq(Game.parse_seed(1e20), -1, "A saved 1e20 resumed as 9223372036854775807")
	assert_eq(Game.parse_seed(9223372036854775808.0), -1)


func test_large_seed_round_trips_through_save() -> void:
	for seed_value: int in [0, 2147483647, 9007199254740993, 9223372036854775807]:
		GameState.reset_all()
		var game := _new_game(seed_value, 1)
		var solution: Array = game.current_puzzle.solution.duplicate()
		var mask: Array = game.current_puzzle.visible_mask.duplicate()
		game.free()
		GameState.session = {}
		GameState.load_state()
		var resumed := _spawn()
		assert_eq(resumed.seed_input.text, str(seed_value))
		resumed._start_new_game()
		assert_eq(
			resumed.current_puzzle.solution, solution, "Seed %d should regenerate" % seed_value
		)
		assert_eq(resumed.current_puzzle.visible_mask, mask)
		resumed.free()


func test_wrong_typed_settings_do_not_break_boot() -> void:
	GameState.settings = {"locale": 5, "high_contrast": "yes"}
	var game := _spawn()
	assert_eq(game.cells.size(), 9)
	assert_eq(TranslationServer.get_locale().left(2), "en")
	GameState.settings = {"locale": "en", "high_contrast": false}


func test_find_navigation_target() -> void:
	var all: Array[bool] = []
	for i in 9:
		all.append(true)
	assert_eq(CellScript.find_navigation_target(2, 1, 0, all), -1, "Right must not wrap rows")
	assert_eq(CellScript.find_navigation_target(3, -1, 0, all), -1, "Left must not wrap rows")
	assert_eq(CellScript.find_navigation_target(4, 1, 0, all), 5)
	assert_eq(CellScript.find_navigation_target(1, 0, -1, all), -1)
	assert_eq(CellScript.find_navigation_target(7, 0, 1, all), -1)

	# Given cells (false) are skipped.
	var mask: Array[bool] = [true, false, true, false, false, false, true, false, false]
	assert_eq(CellScript.find_navigation_target(0, 1, 0, mask), 2, "Skip given cell 1")
	assert_eq(CellScript.find_navigation_target(0, 0, 1, mask), 6, "Skip given cell 3")
	assert_eq(CellScript.find_navigation_target(2, 0, 1, mask), -1, "No editable cell below")
	assert_eq(CellScript.find_navigation_target(6, 1, 0, mask), -1)


func test_arrow_keys_skip_given_cells() -> void:
	var game := _spawn()
	# Editable: 0, 2, 6. Given: everything else.
	var hidden: Array[int] = [0, 2, 6]
	game.current_puzzle = PuzzleGen.new(0).generate_custom(15, hidden)
	game._setup_grid()
	game.cells[0]._navigate(1, 0)
	assert_eq(get_viewport().gui_get_focus_owner(), game.cells[2].input, "Right skips given cell")
	game.cells[2]._navigate(1, 0)
	assert_eq(get_viewport().gui_get_focus_owner(), game.cells[2].input, "No wrap at row end")
	game.cells[0]._navigate(0, 1)
	assert_eq(get_viewport().gui_get_focus_owner(), game.cells[6].input, "Down skips given cell")


func test_arrow_key_events_keep_focus_on_target_cell() -> void:
	var game := _spawn()
	var hidden: Array[int] = [0, 1, 2, 3, 4, 5, 6, 7, 8]
	game.current_puzzle = PuzzleGen.new(0).generate_custom(15, hidden)
	game._setup_grid()

	game.cells[0].input.grab_focus()
	var down := InputEventKey.new()
	down.keycode = KEY_DOWN
	down.pressed = true
	get_viewport().push_input(down)
	assert_eq(
		get_viewport().gui_get_focus_owner(),
		game.cells[3].input,
		"KEY_DOWN moves focus to cell below without falling through to container"
	)

	var up := InputEventKey.new()
	up.keycode = KEY_UP
	up.pressed = true
	get_viewport().push_input(up)
	assert_eq(
		get_viewport().gui_get_focus_owner(),
		game.cells[0].input,
		"KEY_UP moves focus to cell above without falling through to container"
	)

	var right := InputEventKey.new()
	right.keycode = KEY_RIGHT
	right.pressed = true
	get_viewport().push_input(right)
	assert_eq(
		get_viewport().gui_get_focus_owner(),
		game.cells[1].input,
		"KEY_RIGHT at end of cell moves focus to cell on the right"
	)

	var left := InputEventKey.new()
	left.keycode = KEY_LEFT
	left.pressed = true
	get_viewport().push_input(left)
	assert_eq(
		get_viewport().gui_get_focus_owner(),
		game.cells[0].input,
		"KEY_LEFT at start of cell moves focus to cell on the left"
	)


func test_hint_fills_a_cell_and_counts() -> void:
	var game := _new_game(42, 1)
	var puzzle: Dictionary = game.current_puzzle
	assert_eq(game.hint_btn.text, tr(&"HINT"))
	assert_true(game.use_hint(), "a hint on a new puzzle")
	var filled := -1
	for i in 9:
		if not puzzle.visible_mask[i] and game.cells[i].get_value() != 0:
			filled = i
	assert_ne(filled, -1, "the hint filled a cell")
	assert_eq(game.cells[filled].get_value(), puzzle.solution[filled])
	assert_eq(game.cells[filled].input.text, str(puzzle.solution[filled]))
	assert_eq(game.hints_used, 1)
	assert_eq(game.hint_btn.text, tr(&"HINT_USED") % 1)
	assert_eq(GameState.session.hints, 1, "the hint count is saved")
	assert_eq(int(GameState.session.grid[filled]), puzzle.solution[filled], "the hint is saved")


func test_hint_corrects_a_wrong_entry() -> void:
	var game := _new_game(42, 2)
	var puzzle: Dictionary = game.current_puzzle
	var last := -1
	for i in 9:
		if not puzzle.visible_mask[i]:
			last = i
	_type(game, last, "99" if puzzle.solution[last] != 99 else "98")
	assert_true(game.use_hint())
	assert_eq(game.cells[last].get_value(), puzzle.solution[last], "the wrong entry is corrected")


func test_hints_solve_but_set_no_best_time() -> void:
	var game := _new_game(7, 0)
	var hidden: int = game.current_puzzle.visible_mask.count(false)
	for i in hidden:
		assert_true(game.use_hint(), "hint %d" % (i + 1))
	assert_true(game.puzzle_completed, "hints solve the puzzle")
	assert_eq(game.hints_used, hidden)
	assert_eq(GameState.stats.completed, 1, "a hinted solve counts as completed")
	assert_eq(GameState.stats.best_times, {}, "a hinted solve sets no best time")
	assert_false(game.use_hint(), "no hint on a solved puzzle")
	assert_eq(game.hints_used, hidden, "no hint used on a solved puzzle")
	assert_true(game.hint_btn.disabled, "the hint button is off once solved")

	game._start_new_game()
	assert_eq(game.hints_used, 0, "a new game starts with no hints used")
	assert_false(game.hint_btn.disabled)
	assert_eq(game.hint_btn.text, tr(&"HINT"))
	_enter_solution(game)
	assert_true(GameState.stats.best_times.has("0"), "an unhinted solve sets a best time")


func test_hint_count_resumes() -> void:
	var game := _new_game(42, 1)
	game.use_hint()
	game.use_hint()
	var grid: Array[int] = []
	for cell: Node in game.cells:
		grid.append(cell.get_value())
	game._save_progress()
	game.free()
	GameState.session = {}
	GameState.load_state()
	var resumed := _spawn()
	assert_eq(resumed.hints_used, 2, "the hint count resumes")
	assert_eq(resumed.hint_btn.text, tr(&"HINT_USED") % 2)
	var resumed_grid: Array[int] = []
	for cell: Node in resumed.cells:
		resumed_grid.append(cell.get_value())
	assert_eq(resumed_grid, grid, "hinted cells resume")


func test_saves_from_before_hints_resume_with_none() -> void:
	# _valid_session has no "hints": the shape saves had before hints.
	_set_session(_valid_session())
	var game := _spawn()
	assert_eq(game.current_puzzle.solution, [2, 7, 6, 9, 5, 1, 4, 3, 8], "the old save resumes")
	assert_eq(game.hints_used, 0)
	assert_true(game.use_hint(), "hints work on an old save")
	assert_true(game.puzzle_completed, "the one hidden cell left is filled")
	assert_eq(game.cells[4].get_value(), 5)
	for bad: Variant in [-1.0, 2.5, "3", null, [], INF, 1e300]:
		_set_session(_valid_session({"hints": bad}))
		var bad_game := _spawn()
		assert_eq(bad_game.hints_used, 0, "hints %s resume as 0" % [bad])
		bad_game.free()


func test_leading_zero_cell_input_is_rejected() -> void:
	var game := _new_game(42, 1)
	var hidden: int = game.current_puzzle.visible_mask.find(false)
	var cell: Node = game.cells[hidden]

	_type(game, hidden, "0")
	assert_eq(cell.input.text, "", "typing 0 leaves the cell empty")
	assert_eq(cell.get_value(), 0)

	_type(game, hidden, "00")
	assert_eq(cell.input.text, "", "typing 00 leaves the cell empty")
	assert_eq(cell.get_value(), 0)

	_type(game, hidden, "05")
	assert_eq(cell.input.text, "5", "leading zero is stripped from 05")
	assert_eq(cell.get_value(), 5)

	_type(game, hidden, "10")
	assert_eq(cell.input.text, "10", "trailing zero in 10 is kept")
	assert_eq(cell.get_value(), 10)


func test_cell_filters_leading_zeros_before_limiting_digits() -> void:
	var game := _new_game(42, 1)
	var hidden: int = game.current_puzzle.visible_mask.find(false)
	var cell: Node = game.cells[hidden]

	cell.input.insert_text_at_caret("0123")
	cell.input.text_changed.emit(cell.input.text)
	assert_eq(cell.input.text, "12")
	assert_eq(cell.get_value(), 12)
