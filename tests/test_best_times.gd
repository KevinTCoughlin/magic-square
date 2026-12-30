extends GutTest

## Best times and the stats view: time formatting, the win line ("New best!"),
## per-difficulty counts, the empty state, hinted solves (which set no best
## time) and loading saves from before per-difficulty counts.
## Uses a scratch save file, never the real save.

const GameScene := preload("res://game.tscn")
const Game := preload("res://game.gd")

const TEST_SAVE_PATH := "user://gut_test_best_times.json"
const EASY := 0
const MEDIUM := 1
const HARD := 2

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


func _load_from(text: String) -> void:
	var file := FileAccess.open(TEST_SAVE_PATH, FileAccess.WRITE)
	file.store_string(text)
	file.close()
	GameState.load_state()


func _spawn() -> Node:
	var game: Node = GameScene.instantiate()
	add_child_autofree(game)
	return game


func _new_game(seed_value: int, difficulty: int) -> Node:
	var game := _spawn()
	game.difficulty_option.select(difficulty)
	game.seed_input.text = str(seed_value)
	game._start_new_game()
	return game


## Solve the current puzzle as if it took the given number of seconds.
func _solve_in(game: Node, seconds: float) -> void:
	game.puzzle_start_time = Time.get_ticks_msec() / 1000.0 - seconds
	var puzzle: Dictionary = game.current_puzzle
	for i in 9:
		if not puzzle.visible_mask[i]:
			var cell: Node = game.cells[i]
			cell.input.text = str(puzzle.solution[i])
			cell._on_text_changed(cell.input.text)


# --- Formatting ---


func test_format_time_mm_ss() -> void:
	var cases := {
		0.0: "00:00",
		0.99: "00:00",
		5.9: "00:05",
		59.999: "00:59",
		60.0: "01:00",
		65.4: "01:05",
		599.0: "09:59",
		3599.99: "59:59",
	}
	for seconds: float in cases:
		assert_eq(Game.format_time(seconds), cases[seconds], "%s s" % seconds)


func test_format_time_hours() -> void:
	var cases := {
		3600.0: "1:00:00",
		3725.0: "1:02:05",
		36000.0: "10:00:00",
		359999.0: "99:59:59",
		360000.0: "100:00:00",
	}
	for seconds: float in cases:
		assert_eq(Game.format_time(seconds), cases[seconds], "%s s" % seconds)


func test_format_time_odd_values() -> void:
	assert_eq(Game.format_time(-5.0), "00:00", "negative")
	assert_eq(Game.format_time(NAN), "00:00", "not a number")
	# Past a save's exact range the time is capped, not wrapped negative.
	for huge: float in [INF, 1e300, float(GameState.MAX_COUNT) * 4.0]:
		var text := Game.format_time(huge)
		assert_false(text.begins_with("-"), "%s formats as %s" % [huge, text])
		assert_eq(text, Game.format_time(float(GameState.MAX_COUNT)), "%s is capped" % huge)


# --- Recording ---


func test_no_stats_state() -> void:
	for difficulty in [EASY, MEDIUM, HARD]:
		assert_eq(GameState.get_best_time(difficulty), -1.0, "no best time yet")
		assert_eq(GameState.get_completed_count(difficulty), 0)
		assert_eq(GameState.get_hinted_count(difficulty), 0)


func test_new_best_detection() -> void:
	assert_true(GameState.record_completion(MEDIUM, 90.0), "the first solve is a best")
	assert_false(GameState.record_completion(MEDIUM, 120.0), "slower is not")
	assert_false(GameState.record_completion(MEDIUM, 90.0), "a tie is not")
	assert_true(GameState.record_completion(MEDIUM, 45.5), "faster is")
	assert_eq(GameState.get_best_time(MEDIUM), 45.5)
	assert_true(GameState.record_completion(HARD, 300.0), "each difficulty has its own best")
	assert_eq(GameState.get_best_time(MEDIUM), 45.5, "other difficulties keep theirs")
	assert_eq(GameState.get_completed_count(MEDIUM), 4)
	assert_eq(GameState.get_completed_count(HARD), 1)
	assert_eq(GameState.get_completed_count(EASY), 0)
	assert_eq(GameState.stats.completed, 5)


func test_hinted_solves_set_no_best() -> void:
	assert_false(GameState.record_completion(EASY, 10.0, 1), "a hinted first solve")
	assert_eq(GameState.get_best_time(EASY), -1.0, "sets no best time")
	assert_true(GameState.record_completion(EASY, 60.0), "the first unhinted solve does")
	assert_false(GameState.record_completion(EASY, 5.0, 3), "a faster hinted solve")
	assert_eq(GameState.get_best_time(EASY), 60.0, "keeps the unhinted best")
	assert_eq(GameState.get_completed_count(EASY), 3, "hinted solves count as solved")
	assert_eq(GameState.get_hinted_count(EASY), 2)


func test_counts_survive_a_relaunch() -> void:
	GameState.record_completion(EASY, 30.0)
	GameState.record_completion(EASY, 20.0, 2)
	GameState.record_completion(HARD, 200.0)
	GameState.stats = {}
	GameState.load_state()
	assert_eq(GameState.get_best_time(EASY), 30.0)
	assert_eq(GameState.get_best_time(HARD), 200.0)
	assert_eq(GameState.get_completed_count(EASY), 2)
	assert_eq(GameState.get_hinted_count(EASY), 1)
	assert_eq(GameState.get_completed_count(HARD), 1)


# --- Old and damaged saves ---


func test_saves_from_before_per_difficulty_counts_load() -> void:
	# The stats shape before this change: totals and best times only.
	_load_from(
		(
			'{"version": 1, "session": {}, "settings": {"locale": "en", "high_contrast": false},'
			+ ' "stats": {"completed": 12.0, "attempted": 15.0, "best_times": {"1": 42.25}}}'
		)
	)
	assert_eq(GameState.stats.completed, 12)
	assert_eq(GameState.stats.attempted, 15)
	assert_eq(GameState.get_best_time(MEDIUM), 42.25, "the old best time is kept")
	assert_eq(GameState.get_completed_count(MEDIUM), 0, "no per-difficulty count yet")
	assert_eq(GameState.get_hinted_count(MEDIUM), 0)
	assert_false(GameState.record_completion(MEDIUM, 50.0), "the old best still counts")
	assert_true(GameState.record_completion(MEDIUM, 40.0))
	assert_eq(GameState.get_completed_count(MEDIUM), 2)
	assert_eq(GameState.stats.completed, 14)


func test_malformed_counts_fall_back_per_entry() -> void:
	_load_from(
		(
			'{"version": 1, "stats": {"completed": 4,'
			+ ' "completed_by_difficulty": {"0": 3, "1": -1, "2": 2.5, "3": "7", "4": 1e400},'
			+ ' "hinted_by_difficulty": [1, 2]}}'
		)
	)
	assert_eq(GameState.stats.completed_by_difficulty, {"0": 3})
	assert_eq(GameState.stats.hinted_by_difficulty, {})
	assert_eq(GameState.get_completed_count(EASY), 3)
	assert_eq(GameState.get_completed_count(MEDIUM), 0)
	_load_from('{"version": 1, "stats": {"completed_by_difficulty": {"2": 9007199254740992}}}')
	assert_eq(GameState.get_completed_count(HARD), 9007199254740992, "2^53 is kept")
	_load_from('{"version": 1, "stats": {"completed_by_difficulty": {"2": 9007199254740994}}}')
	assert_eq(GameState.get_completed_count(HARD), 0, "past 2^53 falls back")


# --- Win line ---


func test_result_text() -> void:
	assert_eq(Game.result_text(83.0, -1.0, true, 0), "New best! 01:23", "first best")
	assert_eq(Game.result_text(83.0, 100.0, true, 0), "New best! 01:23, was 01:40")
	assert_eq(
		Game.result_text(83.2, 83.9, true, 0), "New best! 01:23", "an old best that reads the same"
	)
	assert_eq(Game.result_text(100.0, 83.0, false, 0), "Time 01:40, best 01:23")
	assert_eq(
		Game.result_text(30.0, -1.0, false, 2), "Time 00:30 - solved with hints, so no best time"
	)
	assert_eq(
		Game.result_text(30.0, 83.0, false, 1),
		"Time 00:30 - solved with hints, so no best time (best 01:23)"
	)
	assert_eq(Game.result_text(3725.0, 4000.0, true, 0), "New best! 1:02:05, was 1:06:40")


func test_result_text_omits_missing_best_when_unmeasured() -> void:
	# When the first unhinted solve of a difficulty has an unmeasurable time
	# (negative, INF, or NAN), no best time is recorded (previous_best < 0.0).
	assert_eq(Game.result_text(-5.0, -1.0, false, 0), "Time 00:00")
	assert_eq(Game.result_text(INF, -1.0, false, 0), "Time %s" % Game.format_time(INF))
	assert_eq(Game.result_text(NAN, -1.0, false, 0), "Time 00:00")
	TranslationServer.set_locale("de")
	assert_eq(Game.result_text(-5.0, -1.0, false, 0), "Zeit 00:00")


func test_result_text_german() -> void:
	TranslationServer.set_locale("de")
	assert_eq(Game.result_text(83.0, 100.0, true, 0), "Neue Bestzeit! 01:23, vorher 01:40")
	assert_eq(
		Game.result_text(30.0, -1.0, false, 1),
		"Zeit 00:30 - mit Tipps geloest, daher keine Bestzeit"
	)
	assert_eq(
		Game.stats_row_text("Leicht", -1.0, 0, 0),
		"Leicht: Bestzeit noch keine, 0 geloest, 0 mit Tipps"
	)


# --- UI ---


func test_win_line_shows_new_best_then_time() -> void:
	var game := _new_game(42, MEDIUM)
	assert_false(game.result_label.visible, "no win line before a solve")
	_solve_in(game, 95.0)
	assert_true(game.puzzle_completed)
	assert_true(game.result_label.visible, "the win line shows once solved")
	assert_eq(game.result_label.text, "New best! 01:35")

	game._start_new_game()
	assert_false(game.result_label.visible, "a new game hides the win line")
	_solve_in(game, 130.0)
	assert_eq(game.result_label.text, "Time 02:10, best 01:35")

	game._start_new_game()
	_solve_in(game, 61.0)
	assert_eq(game.result_label.text, "New best! 01:01, was 01:35")
	# The clock can run a few milliseconds past the time asked for.
	assert_eq(floorf(GameState.get_best_time(MEDIUM)), 61.0, "the best time is saved")


func test_win_line_after_hints_says_no_best() -> void:
	var game := _new_game(7, EASY)
	assert_true(game.use_hint())
	_solve_in(game, 12.0)
	assert_true(game.puzzle_completed)
	assert_eq(game.result_label.text, "Time 00:12 - solved with hints, so no best time")
	assert_eq(GameState.get_best_time(EASY), -1.0)

	game._start_new_game()
	_solve_in(game, 40.0)
	assert_eq(game.result_label.text, "New best! 00:40")
	game._start_new_game()
	assert_true(game.use_hint())
	_solve_in(game, 20.0)
	assert_eq(
		game.result_label.text, "Time 00:20 - solved with hints, so no best time (best 00:40)"
	)


func test_stats_view_empty_state() -> void:
	var game := _spawn()
	assert_false(game.stats_panel.visible, "the stats view starts hidden")
	game.stats_btn.button_pressed = true
	assert_true(game.stats_panel.visible, "the Stats button shows it")
	assert_eq(game.stats_total.text, "No puzzles solved yet")
	assert_false(game.stats_rows.visible, "no rows with nothing solved")
	assert_eq(game.stats_note.text, tr(&"STATS_HINT_RULE"), "the hint rule is shown")
	game.stats_btn.button_pressed = false
	assert_false(game.stats_panel.visible, "and hides it again")


func test_stats_view_rows() -> void:
	var game := _new_game(42, EASY)
	_solve_in(game, 75.0)
	game._start_new_game()
	game.use_hint()
	_solve_in(game, 10.0)
	game.difficulty_option.select(HARD)
	game._start_new_game()
	_solve_in(game, 3700.0)
	game.stats_btn.button_pressed = true
	assert_true(game.stats_rows.visible)
	var rows: Array[String] = []
	for lbl: Label in game.stats_row_labels:
		rows.append(lbl.text)
	assert_eq(
		rows,
		[
			"Easy: best 01:15, 2 solved, 1 with hints",
			"Medium: best none yet, 0 solved, 0 with hints",
			"Hard: best 1:01:40, 1 solved, 0 with hints",
		]
	)
	assert_eq(game.stats_total.text, "Total solved: 3")
	assert_eq(
		game.stats_note.text, "Puzzles solved with hints count as solved, but set no best time."
	)


func test_stats_view_updates_while_open() -> void:
	var game := _new_game(42, MEDIUM)
	game.stats_btn.button_pressed = true
	_solve_in(game, 30.0)
	assert_eq(game.stats_row_labels[MEDIUM].text, "Medium: best 00:30, 1 solved, 0 with hints")
	assert_eq(game.stats_total.text, "Total solved: 1")


func test_stats_view_reads_an_old_save() -> void:
	_load_from(
		'{"version": 1, "stats": {"completed": 6, "attempted": 9, "best_times": {"2": 250.5}}}'
	)
	var game := _spawn()
	game.stats_btn.button_pressed = true
	assert_true(game.stats_rows.visible)
	assert_eq(game.stats_row_labels[HARD].text, "Hard: best 04:10, 0 solved, 0 with hints")
	assert_eq(game.stats_total.text, "Total solved: 6", "the total includes older solves")


func test_stats_accessibility() -> void:
	var game := _spawn()
	assert_eq(game.stats_btn.accessibility_name, tr(&"A11Y_STATS"))
	assert_eq(game.stats_btn.tooltip_text, tr(&"A11Y_STATS"))
	assert_eq(game.stats_panel.accessibility_name, tr(&"A11Y_STATS_PANEL"))
	assert_eq(game.result_label.accessibility_name, tr(&"A11Y_RESULT"))
	assert_eq(
		game.result_label.accessibility_live,
		DisplayServer.LIVE_POLITE,
		"the win line is announced when it appears"
	)
	assert_true(game.stats_btn.toggle_mode, "the button reports shown or hidden")
	assert_eq(game.stats_btn.focus_mode, Control.FOCUS_ALL)
	assert_eq(game.hint_btn.focus_neighbor_right, game.stats_btn.get_path())
	assert_eq(game.stats_btn.focus_neighbor_right, game.difficulty_option.get_path())
	assert_eq(game.difficulty_option.focus_neighbor_left, game.stats_btn.get_path())


func test_stats_view_in_german() -> void:
	GameState.set_setting("locale", "de")
	GameState.record_completion(MEDIUM, 42.0, 1)
	var game := _spawn()
	game.stats_btn.button_pressed = true
	assert_eq(game.stats_btn.text, "Statistik")
	assert_eq(game.stats_title.text, "Bestzeiten")
	assert_eq(
		game.stats_row_labels[MEDIUM].text, "Mittel: Bestzeit noch keine, 1 geloest, 1 mit Tipps"
	)
	assert_eq(game.stats_total.text, "Insgesamt geloest: 1")
