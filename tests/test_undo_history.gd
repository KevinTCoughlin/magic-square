extends GutTest

## UndoHistory on its own: merging typing in one cell, sealing, redo dropped by
## a new change, the size cap, and a seeded property test against a model that
## keeps every board state. FUZZ_STEPS scales the steps (default 600),
## FUZZ_SEED the generator.

const UndoHistory := preload("res://undo_history.gd")


func test_empty_history() -> void:
	var history := UndoHistory.new()
	assert_false(history.can_undo())
	assert_false(history.can_redo())
	assert_eq(history.undo(), {})
	assert_eq(history.redo(), {})


func test_undo_then_redo_one_change() -> void:
	var history := UndoHistory.new()
	history.record(4, 0, 5)
	assert_true(history.can_undo())
	assert_eq(history.undo(), {"index": 4, "value": 0})
	assert_false(history.can_undo())
	assert_true(history.can_redo())
	assert_eq(history.redo(), {"index": 4, "value": 5})
	assert_false(history.can_redo())


func test_typing_in_one_cell_is_one_entry() -> void:
	var history := UndoHistory.new()
	history.record(2, 0, 1)
	history.record(2, 1, 12)
	assert_eq(history.undo(), {"index": 2, "value": 0}, "'1' then '12' undoes to empty")
	assert_false(history.can_undo())


func test_seal_splits_entries_in_one_cell() -> void:
	var history := UndoHistory.new()
	history.record(2, 0, 7)
	history.seal()
	history.record(2, 7, 9)
	assert_eq(history.undo(), {"index": 2, "value": 7})
	assert_eq(history.undo(), {"index": 2, "value": 0})


func test_typing_back_to_the_start_leaves_nothing() -> void:
	var history := UndoHistory.new()
	history.record(1, 0, 3)
	history.seal()
	history.record(2, 4, 5)
	history.record(2, 5, 4)
	assert_eq(history.undo(), {"index": 1, "value": 0}, "the no-op entry is dropped")


func test_no_change_is_not_recorded() -> void:
	var history := UndoHistory.new()
	history.record(0, 6, 6)
	assert_false(history.can_undo())


func test_new_change_drops_redo() -> void:
	var history := UndoHistory.new()
	history.record(0, 0, 1)
	history.seal()
	history.record(1, 0, 2)
	history.undo()
	assert_true(history.can_redo())
	history.record(3, 0, 4)
	assert_false(history.can_redo())


func test_typing_after_undo_starts_a_new_entry() -> void:
	var history := UndoHistory.new()
	history.record(0, 0, 1)
	history.seal()
	history.record(0, 1, 2)
	history.undo()
	# The cell holds 1 again; typing 3 must not merge into the entry for 0 -> 1.
	history.record(0, 1, 3)
	assert_eq(history.undo(), {"index": 0, "value": 1})
	assert_eq(history.undo(), {"index": 0, "value": 0})


func test_size_cap_drops_the_oldest() -> void:
	var history := UndoHistory.new()
	for i in UndoHistory.MAX_ENTRIES + 10:
		history.record(i % 9, 0, i % 99 + 1)
		history.seal()
	var undone := 0
	while history.can_undo():
		history.undo()
		undone += 1
	assert_eq(undone, UndoHistory.MAX_ENTRIES)


func test_clear() -> void:
	var history := UndoHistory.new()
	history.record(0, 0, 1)
	history.undo()
	history.clear()
	assert_false(history.can_undo())
	assert_false(history.can_redo())


## Property: random typing, sealing, undo and redo on a 9-cell board, checked
## against a model that keeps the board after every entry. Undo and redo walk
## that list of boards; a new change after an undo cuts it.
func test_random_edits_match_a_model() -> void:
	var steps := int(OS.get_environment("FUZZ_STEPS")) if OS.has_environment("FUZZ_STEPS") else 600
	var rng := RandomNumberGenerator.new()
	rng.seed = int(OS.get_environment("FUZZ_SEED")) if OS.has_environment("FUZZ_SEED") else 20261217
	for run in 20:
		var history := UndoHistory.new()
		var board: Array[int] = []
		board.resize(9)
		board.fill(0)
		var boards: Array = [board.duplicate()]
		var at := 0
		var open_cell := -1
		var trail: PackedStringArray = []
		for _step in steps / 20:
			var action := rng.randi() % 10
			if action < 6:
				var index := (
					open_cell if open_cell >= 0 and rng.randi() % 2 == 0 else rng.randi() % 9
				)
				var value := rng.randi_range(0, 99) if rng.randi() % 4 != 0 else board[index]
				trail.append("type %d=%d" % [index, value])
				history.record(index, board[index], value)
				if value == board[index]:
					continue
				board[index] = value
				boards.resize(at + 1)
				if open_cell == index and at > 0:
					boards[at] = board.duplicate()
				else:
					boards.append(board.duplicate())
					at += 1
				open_cell = index
				# Typing back to the entry's start drops the entry.
				if at > 0 and boards[at] == boards[at - 1]:
					boards.pop_back()
					at -= 1
					open_cell = -1
			elif action < 7:
				trail.append("seal")
				history.seal()
				open_cell = -1
			elif action < 9:
				trail.append("undo")
				var change := history.undo()
				assert_eq(change.is_empty(), at == 0, "undo available: %s" % [trail])
				if not change.is_empty():
					board[change.index] = change.value
					at -= 1
				open_cell = -1
			else:
				trail.append("redo")
				var change := history.redo()
				assert_eq(
					change.is_empty(), at == boards.size() - 1, "redo available: %s" % [trail]
				)
				if not change.is_empty():
					board[change.index] = change.value
					at += 1
				open_cell = -1
			assert_eq(board, boards[at], "board after %s" % [trail])
			assert_eq(history.can_undo(), at > 0, "can_undo after %s" % [trail])
			assert_eq(history.can_redo(), at < boards.size() - 1, "can_redo after %s" % [trail])
			if is_failing():
				return
		# Undoing everything goes back to the empty board.
		while history.can_undo():
			var change := history.undo()
			board[change.index] = change.value
		assert_eq(board, boards[0], "undo all returns to the start, run %d" % run)
