extends GutTest

## Undo and redo in the game: buttons, keyboard shortcuts, saving, hints,
## solved puzzles, new games and resumed sessions, plus seeded random play
## checked against a model of the board. Uses a scratch save file.
## FUZZ_STEPS scales the random play (default 600), FUZZ_SEED the generator.

const GameScene := preload("res://game.tscn")
const TEST_SAVE_PATH := "user://gut_test_undo.json"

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


## Type text into a cell the way the LineEdit reports it, one character at a time.
func _type(game: Node, index: int, text: String) -> void:
	var cell: Node = game.cells[index]
	cell.input.grab_focus()
	cell.input.text = ""
	for c in text:
		cell.input.text += c
		cell._on_text_changed(cell.input.text)


func _grid(game: Node) -> Array[int]:
	var grid: Array[int] = []
	for cell: Node in game.cells:
		grid.append(cell.get_value())
	return grid


func _key(keycode: Key, ctrl: bool, shift: bool = false) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventKey.new()
		event.keycode = keycode
		event.ctrl_pressed = ctrl
		event.command_or_control_autoremap = ctrl
		event.shift_pressed = shift
		event.pressed = pressed
		get_viewport().push_input(event)


func test_buttons_start_disabled_and_named() -> void:
	var game := _new_game(5, 1)
	assert_true(game.undo_btn.disabled, "nothing to undo on a new puzzle")
	assert_true(game.redo_btn.disabled)
	assert_eq(game.undo_btn.text, "Undo")
	assert_eq(game.redo_btn.text, "Redo")
	assert_ne(game.undo_btn.get_accessibility_name(), "")
	assert_ne(game.redo_btn.get_accessibility_name(), "")
	assert_ne(game.undo_btn.tooltip_text, "")


func test_undo_and_redo_one_entry() -> void:
	var game := _new_game(5, 1)
	var cell := _hidden(game)[0]
	var empty_name: String = game.cells[cell].input.accessibility_name
	_type(game, cell, "42")
	assert_false(game.undo_btn.disabled)
	game.undo_btn.pressed.emit()
	assert_eq(game.cells[cell].get_value(), 0, "'42' is undone in one step")
	assert_eq(game.cells[cell].input.text, "")
	assert_eq(game.cells[cell].input.accessibility_name, empty_name)
	assert_eq(int(GameState.session.grid[cell]), 0, "the undo is saved")
	assert_true(game.undo_btn.disabled)
	assert_false(game.redo_btn.disabled)
	game.redo_btn.pressed.emit()
	assert_eq(game.cells[cell].get_value(), 42)
	assert_eq(int(GameState.session.grid[cell]), 42, "the redo is saved")
	assert_true(game.redo_btn.disabled)
	assert_eq(get_viewport().gui_get_focus_owner(), game.cells[cell].input, "focus follows")


func test_edits_in_two_cells_undo_in_order() -> void:
	var game := _new_game(5, 2)
	var hidden := _hidden(game)
	_type(game, hidden[0], "3")
	_type(game, hidden[1], "4")
	_type(game, hidden[0], "9")
	assert_true(game.undo())
	assert_eq(game.cells[hidden[0]].get_value(), 3)
	assert_true(game.undo())
	assert_eq(game.cells[hidden[1]].get_value(), 0)
	assert_true(game.undo())
	assert_eq(game.cells[hidden[0]].get_value(), 0)
	assert_false(game.undo(), "nothing left")


func test_keyboard_shortcuts() -> void:
	var game := _new_game(5, 1)
	var cell := _hidden(game)[0]
	_type(game, cell, "7")
	_key(KEY_Z, true)
	assert_eq(game.cells[cell].get_value(), 0, "Ctrl+Z undoes the cell edit")
	_key(KEY_Y, true)
	assert_eq(game.cells[cell].get_value(), 7, "Ctrl+Y redoes it")
	_key(KEY_Z, true)
	_key(KEY_Z, true, true)
	assert_eq(game.cells[cell].get_value(), 7, "Ctrl+Shift+Z redoes too")


func test_seed_field_keeps_its_own_undo() -> void:
	var game := _new_game(5, 1)
	var cell := _hidden(game)[0]
	_type(game, cell, "7")
	game.seed_input.grab_focus()
	_key(KEY_Z, true)
	assert_eq(game.cells[cell].get_value(), 7, "Ctrl+Z in the seed field leaves the board alone")


func test_undo_a_hint_keeps_it_counted() -> void:
	var game := _new_game(42, 1)
	assert_true(game.use_hint())
	var before := _grid(game)
	assert_true(game.undo(), "the hint can be undone")
	assert_eq(game.hints_used, 1, "an undone hint still counts")
	assert_eq(int(GameState.session.hints), 1)
	assert_ne(_grid(game), before)
	assert_true(game.redo())
	assert_eq(_grid(game), before)


func test_typing_after_a_hint_is_its_own_entry() -> void:
	var game := _new_game(42, 1)
	assert_true(game.use_hint())
	var index: int = -1
	for i in _hidden(game):
		if game.cells[i].get_value() != 0:
			index = i
	var hinted: int = game.cells[index].get_value()
	# Typing in the hinted cell (focus is still there) must not merge with the hint.
	var cell: Node = game.cells[index]
	cell.input.text = str(hinted) + "1" if hinted < 10 else "1"
	cell._on_text_changed(cell.input.text)
	assert_true(game.undo())
	assert_eq(game.cells[index].get_value(), hinted, "undo goes back to the hinted value")


func test_no_undo_once_solved() -> void:
	var game := _new_game(9, 0)
	var hidden := _hidden(game)
	for i in hidden:
		_type(game, i, str(game.current_puzzle.solution[i]))
	assert_true(game.puzzle_completed)
	assert_true(game.undo_btn.disabled)
	assert_true(game.redo_btn.disabled)
	assert_false(game.undo(), "a solved puzzle stays solved")
	for i in hidden:
		assert_false(game.cells[i].input.editable, "completed entries are read-only")
		game.cells[i].set_value(0)
		assert_eq(game.cells[i].get_value(), game.current_puzzle.solution[i])
	assert_eq(GameState.stats.completed, 1)


func test_new_game_and_resume_start_with_no_history() -> void:
	var game := _new_game(5, 1)
	_type(game, _hidden(game)[0], "7")
	game._start_new_game()
	assert_true(game.undo_btn.disabled, "a new game has no history")
	assert_false(game.undo())
	_type(game, _hidden(game)[0], "8")
	game._save_progress()
	GameState.load_state()
	var resumed: Node = GameScene.instantiate()
	add_child_autofree(resumed)
	assert_eq(resumed.cells[_hidden(resumed)[0]].get_value(), 8)
	assert_false(resumed.undo(), "a resumed puzzle has no history")
	# The first edit after resuming records what the cell held.
	_type(resumed, _hidden(resumed)[0], "9")
	assert_true(resumed.undo())
	assert_eq(resumed.cells[_hidden(resumed)[0]].get_value(), 8)


func test_german_labels() -> void:
	GameState.settings.locale = "de"
	var game := _new_game(5, 1)
	assert_eq(game.undo_btn.text, "Rueckgaengig")
	assert_eq(game.redo_btn.text, "Wiederholen")


## Property: random typing, focus changes, hints, undo and redo on seeded
## puzzles. A model keeps the list of boards; undo and redo must walk it, the
## save must match the board, givens never change, and hints only add.
func test_random_play_matches_a_model() -> void:
	var steps := int(OS.get_environment("FUZZ_STEPS")) if OS.has_environment("FUZZ_STEPS") else 600
	var rng := RandomNumberGenerator.new()
	rng.seed = int(OS.get_environment("FUZZ_SEED")) if OS.has_environment("FUZZ_SEED") else 20261217
	var game := _new_game(rng.randi() % 1000, rng.randi() % 3)
	var boards: Array = [_grid(game)]
	var at := 0
	var open_cell := -1
	var trail: PackedStringArray = []
	for _step in steps:
		if game.puzzle_completed or rng.randi() % 60 == 0:
			game.seed_input.text = str(rng.randi() % 1000)
			game.difficulty_option.select(rng.randi() % 3)
			game._start_new_game()
			boards = [_grid(game)]
			at = 0
			open_cell = -1
			trail.clear()
			continue
		var hidden := _hidden(game)
		var action := rng.randi() % 10
		if action < 5:
			var index := (
				open_cell
				if open_cell >= 0 and rng.randi() % 2 == 0
				else hidden[rng.randi() % hidden.size()]
			)
			var text := str(rng.randi_range(1, 99)) if rng.randi() % 5 != 0 else ""
			trail.append("type %d '%s'" % [index, text])
			var cell: Node = game.cells[index]
			if open_cell != index:
				# Focus leaving the open cell ends its entry, even with no change.
				cell.input.grab_focus()
				open_cell = -1
			var before := _grid(game)
			cell.input.text = text
			cell._on_text_changed(text)
			var after := _grid(game)
			if after != before:
				boards.resize(at + 1)
				if open_cell == index and at > 0:
					boards[at] = after
				else:
					boards.append(after)
					at += 1
				open_cell = index
				if boards[at] == boards[at - 1]:
					boards.pop_back()
					at -= 1
					open_cell = -1
		elif action < 6:
			trail.append("hint")
			var before := _grid(game)
			var used: int = game.hints_used
			if game.use_hint():
				assert_eq(game.hints_used, used + 1, "hint counted: %s" % [trail])
				boards.resize(at + 1)
				boards.append(_grid(game))
				at += 1
				assert_ne(_grid(game), before, "a hint changes a cell")
			open_cell = -1
		elif action < 8:
			trail.append("undo")
			assert_eq(game.undo(), at > 0, "undo available: %s" % [trail])
			if at > 0:
				at -= 1
			open_cell = -1
		else:
			trail.append("redo")
			assert_eq(game.redo(), at < boards.size() - 1, "redo available: %s" % [trail])
			if at < boards.size() - 1:
				at += 1
			open_cell = -1
		if game.puzzle_completed:
			continue
		assert_eq(_grid(game), boards[at], "board after %s" % [trail])
		var saved: Array[int] = []
		for value: Variant in GameState.session.get("grid", []):
			saved.append(int(value))
		assert_eq(saved, _grid(game), "save matches the board after %s" % [trail])
		for i in 9:
			if game.current_puzzle.visible_mask[i]:
				assert_eq(
					game.cells[i].get_value(), game.current_puzzle.solution[i], "given %d" % i
				)
		assert_eq(game.undo_btn.disabled, at == 0, "undo button after %s" % [trail])
		assert_eq(game.redo_btn.disabled, at == boards.size() - 1, "redo button after %s" % [trail])
		if is_failing():
			return


func test_hint_count_at_cap() -> void:
	var game := _new_game(42, 1)
	game.hints_used = GameState.MAX_COUNT
	assert_true(game.use_hint())
	assert_eq(game.hints_used, GameState.MAX_COUNT)
	assert_eq(game.parse_hint_count(GameState.session.hints), GameState.MAX_COUNT)
