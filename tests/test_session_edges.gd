extends GutTest

## Edge cases from the hints (#9) and best times (#10) sweep: counts at the
## save's limit, times the clock could not have measured, the clock across
## focus loss and a killed process, a blank saved locale, and repeated presses.
## Uses a scratch save file, never the real save.

const GameScene := preload("res://game.tscn")
const Game := preload("res://game.gd")
const PuzzleConfig := preload("res://resources/puzzle_config.gd")
const TEST_SAVE_PATH := "user://gut_test_session_edges.json"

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
	TranslationServer.set_locale("en")


func before_each() -> void:
	GameState.reset_all()
	TranslationServer.set_locale("en")


func _new_game(seed_value: int, difficulty_index: int) -> Node:
	var game: Node = GameScene.instantiate()
	add_child_autofree(game)
	game.difficulty_option.select(difficulty_index)
	game.seed_input.text = str(seed_value)
	game._start_new_game()
	return game


func _hidden(game: Node) -> Array[int]:
	var hidden: Array[int] = []
	for i in 9:
		if not game.current_puzzle.visible_mask[i]:
			hidden.append(i)
	return hidden


func _type(game: Node, index: int, text: String) -> void:
	var cell: Node = game.cells[index]
	cell.input.text = text
	cell._on_text_changed(text)


# --- Counts at the limit ---


func test_counts_stay_at_the_limit_across_a_relaunch() -> void:
	# A count past MAX_COUNT does not load back, so three wins at the limit used
	# to reset every total to 0 on the next launch.
	var cap := GameState.MAX_COUNT
	GameState.stats.completed = cap - 1
	GameState.stats.attempted = cap - 1
	GameState.stats.completed_by_difficulty["1"] = cap - 1
	GameState.stats.hinted_by_difficulty["1"] = cap - 1
	for i in 3:
		GameState.record_attempt()
		GameState.record_completion(1, 5.0, 1)
	assert_eq(GameState.stats.completed, cap)
	assert_eq(GameState.stats.attempted, cap)
	GameState.load_state()
	assert_eq(GameState.stats.completed, cap, "completed survives a relaunch")
	assert_eq(GameState.stats.attempted, cap, "attempted survives a relaunch")
	assert_eq(GameState.get_completed_count(1), cap)
	assert_eq(GameState.get_hinted_count(1), cap)


# --- Times the clock could not have measured ---


func test_unmeasurable_times_count_but_set_no_best() -> void:
	for time: float in [-1.0, -INF, INF, NAN]:
		GameState.reset_all()
		assert_false(GameState.record_completion(1, time), "%s is no best" % time)
		assert_eq(GameState.stats.completed, 1, "%s still counts" % time)
		assert_eq(GameState.get_best_time(1), -1.0)
		# A real time afterwards is a new best.
		assert_true(GameState.record_completion(1, 30.0))


func test_clock_behind_the_start_sets_no_best() -> void:
	# If the clock ever reads earlier than the puzzle's start, the solve counts
	# with no best time instead of an unbeatable negative one.
	var game := _new_game(9, 0)
	game.puzzle_start_time = Time.get_ticks_msec() / 1000.0 + 500.0
	for i in _hidden(game):
		_type(game, i, str(game.current_puzzle.solution[i]))
	assert_true(game.puzzle_completed)
	assert_eq(GameState.stats.completed, 1)
	assert_eq(GameState.get_best_time(0), -1.0, "no negative best time")
	assert_false(game.result_label.text.contains("-"), "the win line shows no negative time")


# --- The clock across focus loss and a killed process ---


func test_focus_loss_saves_the_clock() -> void:
	for what: int in [
		Node.NOTIFICATION_APPLICATION_FOCUS_OUT, Node.NOTIFICATION_APPLICATION_PAUSED
	]:
		GameState.reset_all()
		var game := _new_game(7, 1)
		_type(game, _hidden(game)[0], "1")
		# Two minutes pass with no typing, then the game loses focus.
		game.puzzle_start_time -= 120.0
		game.notification(what)
		assert_almost_eq(float(GameState.session.elapsed), 120.0, 2.0, "saved on %d" % what)
		# The process is killed (no close request) and relaunched from the file.
		GameState.load_state()
		var resumed: Node = GameScene.instantiate()
		add_child_autofree(resumed)
		var elapsed: float = Time.get_ticks_msec() / 1000.0 - resumed.puzzle_start_time
		assert_almost_eq(elapsed, 120.0, 2.0, "the relaunched clock keeps the time")


func test_focus_loss_after_a_win_saves_nothing() -> void:
	var game := _new_game(9, 0)
	for i in _hidden(game):
		_type(game, i, str(game.current_puzzle.solution[i]))
	assert_true(game.puzzle_completed)
	game.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	assert_false(GameState.has_active_session(), "a solved puzzle is not resumed")


# --- Saved settings ---


func test_saved_locale_or_default() -> void:
	assert_eq(Game.locale_or_default("de"), "de")
	assert_eq(Game.locale_or_default(" de "), "de", "surrounding whitespace is stripped")
	assert_eq(Game.locale_or_default("de\n"), "de")
	assert_eq(Game.locale_or_default("zz"), "zz", "unknown locales fall back in the engine")
	for bad: Variant in ["", "   ", "-3", "_", null, 42, true, [], {}]:
		assert_eq(Game.locale_or_default(bad), "en", "%s gives en" % [bad])


func test_padded_saved_locale_loads_german_translations() -> void:
	GameState.settings.locale = " de "
	var game := _new_game(5, 1)
	assert_eq(TranslationServer.get_locale(), "de")
	assert_eq(game.hint_btn.text, "Tipp")


func test_german_locale_translates_static_ui_labels() -> void:
	GameState.settings.locale = "de"
	var game := _new_game(5, 1)
	var controls_path := (
		"VBoxContainer/CenterContainer/Panels/GamePanel/MarginContainer/VBoxContainer/HBoxContainer"
	)
	assert_eq(game.get_node("VBoxContainer/Title").text, "Magisches Quadrat")
	assert_eq(
		game.get_node("VBoxContainer/Subtitle").text,
		"Alle Zeilen, Spalten und Diagonalen sollen die Zielsumme ergeben"
	)
	assert_eq(game.get_node("%s/DifficultyLabel" % controls_path).text, "Schwierigkeit:")
	assert_eq(game.get_node("%s/SeedLabel" % controls_path).text, "Seed:")
	assert_eq(game.new_game_btn.text, "Neues Spiel")


func test_blank_saved_locale_boots_in_english() -> void:
	TranslationServer.set_locale("de")
	GameState.settings.locale = ""
	var game := _new_game(5, 1)
	assert_eq(TranslationServer.get_locale(), "en")
	assert_eq(game.hint_btn.text, "Hint")


# --- Repeated presses ---


func test_double_hint_on_the_last_cell_counts_once() -> void:
	var game := _new_game(9, 0)
	var hidden := _hidden(game)
	for i in hidden.slice(0, hidden.size() - 1):
		_type(game, i, str(game.current_puzzle.solution[i]))
	game.hint_btn.pressed.emit()
	game.hint_btn.pressed.emit()
	assert_true(game.puzzle_completed)
	assert_eq(game.hints_used, 1, "the second press uses no hint")
	assert_eq(GameState.stats.completed, 1, "one solve")
	assert_eq(GameState.get_hinted_count(0), 1)
	assert_true(game.hint_btn.disabled)


func test_typing_after_a_win_counts_once() -> void:
	var game := _new_game(9, 0)
	var hidden := _hidden(game)
	for i in hidden:
		_type(game, i, str(game.current_puzzle.solution[i]))
	# Break the square and solve it again.
	_type(game, hidden[0], "")
	_type(game, hidden[0], str(game.current_puzzle.solution[hidden[0]]))
	assert_eq(GameState.stats.completed, 1, "a solved puzzle counts once")
	assert_false(GameState.has_active_session())


func test_double_new_game_counts_two_starts() -> void:
	var game := _new_game(5, 1)
	var attempted: int = GameState.stats.attempted
	game.new_game_btn.pressed.emit()
	game.new_game_btn.pressed.emit()
	assert_eq(GameState.stats.attempted, attempted + 2)
	assert_eq(GameState.stats.completed, 0)
	assert_false(game.puzzle_completed)
	assert_eq(game.hints_used, 0)
	assert_true(game.undo_btn.disabled)


func test_best_time_reloads_exactly() -> void:
	var best := 59.99999999999999
	GameState.record_completion(1, best)
	assert_eq(Game.format_time(GameState.get_best_time(1)), "00:59")
	GameState.load_state()
	assert_eq(GameState.get_best_time(1), best, "the save keeps every digit")
	assert_eq(Game.format_time(GameState.get_best_time(1)), "00:59", "and reads the same")


func test_already_solved_resource_puzzle_is_not_saved_as_active_session() -> void:
	var config := PuzzleConfig.new()
	config.solution = [2, 7, 6, 9, 5, 1, 4, 3, 8]
	config.visible_mask = [true, true, true, true, true, true, true, true, true]
	config.target_sum = 15
	config.difficulty = 0
	assert_true(config.is_valid())

	var game := _new_game(5, 1)
	GameState.reset_all()
	game.load_puzzle_from_resource(config)
	assert_true(game.puzzle_completed, "a fully revealed resource puzzle completes immediately")
	assert_false(GameState.has_active_session(), "completed resource puzzle must not stay active")
	assert_eq(GameState.stats.completed, 1)

	# Relaunching must not resume the completed puzzle and count a second win.
	GameState.load_state()
	assert_false(GameState.has_active_session(), "completed resource puzzle must not survive reload")
	var relaunched: Node = GameScene.instantiate()
	add_child_autofree(relaunched)
	assert_eq(GameState.stats.completed, 1, "relaunch must not double-count completion")
