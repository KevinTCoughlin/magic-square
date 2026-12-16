extends GutTest

## Property tests for hints, checked against a brute-force oracle that does not
## share code with the solver: it tries every center and top corners from 1 to
## 99, fills in the rest from the line sums, and keeps the grids whose eight
## lines (by row and column) all hit the target.
## - matching_squares finds exactly the oracle's squares.
## - From an empty board, every puzzle the game can generate (each game target,
##   base square and mask of 2-7 hidden cells) is solved by hints, each one
##   filling an empty cell with its solution value.
## - On seeded games with random boards (empty, right, wrong or another valid
##   square's entries), a hint never leaves a winnable board unwinnable, only
##   corrects an entry no answer has, and repeated hints solve the board.
## FUZZ_PUZZLES scales the number of cases (default 1), FUZZ_SEED the generator.

const PuzzleGen := preload("res://puzzle_generator.gd")
const Game := preload("res://game.gd")

## The eight lines of a 3x3 grid, as (row, col) cell lists.
const LINES: Array[Array] = [
	[Vector2i(0, 0), Vector2i(0, 1), Vector2i(0, 2)],
	[Vector2i(1, 0), Vector2i(1, 1), Vector2i(1, 2)],
	[Vector2i(2, 0), Vector2i(2, 1), Vector2i(2, 2)],
	[Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 0)],
	[Vector2i(0, 1), Vector2i(1, 1), Vector2i(2, 1)],
	[Vector2i(0, 2), Vector2i(1, 2), Vector2i(2, 2)],
	[Vector2i(0, 0), Vector2i(1, 1), Vector2i(2, 2)],
	[Vector2i(0, 2), Vector2i(1, 1), Vector2i(2, 0)],
]

## Oracle squares by target.
var _oracle_cache := {}


func _scale() -> int:
	return (
		maxi(1, int(OS.get_environment("FUZZ_PUZZLES")))
		if OS.has_environment("FUZZ_PUZZLES")
		else 1
	)


func _rng() -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(OS.get_environment("FUZZ_SEED")) if OS.has_environment("FUZZ_SEED") else 20261216
	return rng


## Every grid of values 1-99 whose eight lines sum to target, by brute force.
func _oracle(target: int) -> Array[Array]:
	if _oracle_cache.has(target):
		return _oracle_cache[target]
	var squares: Array[Array] = []
	var top := mini(99, target - 2)
	for center in range(1, top + 1):
		for corner in range(1, top + 1):
			for other_corner in range(1, top + 1):
				# (0,0), (0,2) and (1,1) fix the rest through the line sums.
				var top_mid := target - corner - other_corner
				var bottom_right := target - corner - center
				var bottom_left := target - other_corner - center
				var g: Array[int] = [
					corner,
					top_mid,
					other_corner,
					target - corner - bottom_left,
					center,
					target - other_corner - bottom_right,
					bottom_left,
					target - bottom_left - bottom_right,
					bottom_right,
				]
				if g.min() >= 1 and g.max() <= 99 and _all_lines_hit(g, target):
					squares.append(g)
	_oracle_cache[target] = squares
	return squares


func _all_lines_hit(grid: Array[int], target: int) -> bool:
	for line: Array in LINES:
		var sum := 0
		for cell: Vector2i in line:
			sum += grid[cell.x * 3 + cell.y]
		if sum != target:
			return false
	return true


## Oracle squares that have every nonzero value of known.
func _fitting(target: int, known: Array[int]) -> Array[Array]:
	return _filter(_oracle(target), known)


## The squares of a list that have every nonzero value of known.
static func _filter(squares: Array[Array], known: Array[int]) -> Array[Array]:
	var fitting: Array[Array] = []
	for square: Array in squares:
		var fits := true
		for i in 9:
			if known[i] != 0 and known[i] != square[i]:
				fits = false
				break
		if fits:
			fitting.append(square)
	return fitting


## The board's known cells: givens from the puzzle, entries from the grid.
static func _known(puzzle: Dictionary, grid: Array[int]) -> Array[int]:
	var known: Array[int] = []
	for i in 9:
		known.append(puzzle.solution[i] if puzzle.visible_mask[i] else grid[i])
	return known


static func _givens(puzzle: Dictionary) -> Array[int]:
	var givens: Array[int] = []
	for i in 9:
		givens.append(puzzle.solution[i] if puzzle.visible_mask[i] else 0)
	return givens


func _solved(puzzle: Dictionary, grid: Array[int]) -> bool:
	return not grid.has(0) and _all_lines_hit(grid, puzzle.target_sum)


## The board a player sees with no entries: givens shown, hidden cells empty.
static func _empty_board(puzzle: Dictionary) -> Array[int]:
	return _givens(puzzle)


## Check one hint on a board against the oracle's answers to the puzzle (the
## squares that keep its givens). Returns the board after the hint.
func _check_hint(
	puzzle: Dictionary, answers: Array[Array], grid: Array[int], label: String
) -> Array[int]:
	var hint := PuzzleGen.find_hint(puzzle, grid)
	if _solved(puzzle, grid):
		assert_eq(hint, {}, "no hint on a solved board, %s" % label)
		return grid
	if hint.is_empty():
		fail_test("no hint on an unsolved board, %s" % label)
		return grid
	var index: int = hint.index
	var value: int = hint.value
	if puzzle.visible_mask[index]:
		fail_test("hint on a given cell, %s" % label)
		return grid
	assert_between(value, 1, 99, "hint value enterable, %s" % label)

	var before := _filter(answers, _known(puzzle, grid))
	var after_grid: Array[int] = grid.duplicate()
	after_grid[index] = value
	var after := _filter(answers, _known(puzzle, after_grid))
	if not before.is_empty():
		# Winnable: the hint fills an empty cell and the board stays winnable.
		assert_eq(grid[index], 0, "hint overwrote a fitting entry, %s" % label)
		assert_false(after.is_empty(), "hint made the board unwinnable, %s" % label)
		if answers.size() == 1:
			assert_eq(value, puzzle.solution[index], "hint off the only answer, %s" % label)
	else:
		# Not winnable: the hint corrects an entry to some answer's value.
		assert_ne(grid[index], 0, "hint filled a cell next to a wrong entry, %s" % label)
		assert_ne(grid[index], value, "hint repeated an entry, %s" % label)
		var some_answer_has := false
		for square: Array in answers:
			some_answer_has = some_answer_has or square[index] == value
		assert_true(some_answer_has, "hint value in no answer, %s" % label)
	return after_grid


## Hint until solved, checking each one. Asserts it takes at most one hint per
## hidden cell and never changes a given.
func _hint_to_the_end(puzzle: Dictionary, grid: Array[int], label: String) -> void:
	var answers := _fitting(puzzle.target_sum, _givens(puzzle))
	var hidden: int = puzzle.visible_mask.count(false)
	for step in hidden:
		if _solved(puzzle, grid) or is_failing():
			break
		grid = _check_hint(puzzle, answers, grid, "%s, hint %d on %s" % [label, step + 1, grid])
	assert_true(_solved(puzzle, grid), "%d hints solve %s, %s" % [hidden, grid, label])
	assert_eq(PuzzleGen.find_hint(puzzle, grid), {}, "no hint once solved, %s" % label)
	for i in 9:
		if puzzle.visible_mask[i]:
			assert_eq(grid[i], puzzle.solution[i], "given %d changed, %s" % [i, label])


func test_matching_squares_matches_oracle() -> void:
	var rng := _rng()
	var targets: Array[int] = [3, 6, 9, 12, 99, 285]
	targets.append_array(Game.BASE_TARGETS)
	for target in targets:
		var oracle := _oracle(target)
		var none: Array[int] = [0, 0, 0, 0, 0, 0, 0, 0, 0]
		assert_eq(
			_sorted(PuzzleGen.matching_squares(target, none)), _sorted(oracle), "target %d" % target
		)
		for case in 40 * _scale():
			var known: Array[int] = []
			var square: Array = oracle[rng.randi() % oracle.size()]
			for i in 9:
				match rng.randi() % 4:
					0, 1:
						known.append(0)
					2:
						known.append(square[i])
					_:
						known.append(rng.randi_range(1, 99))
			assert_eq(
				_sorted(PuzzleGen.matching_squares(target, known)),
				_sorted(_fitting(target, known)),
				"target %d known %s" % [target, known]
			)
			if is_failing():
				return


func test_matching_squares_off_target_is_empty() -> void:
	var none: Array[int] = [0, 0, 0, 0, 0, 0, 0, 0, 0]
	for target: int in [-15, -3, 0, 1, 2, 14, 16, 300]:
		var expected: Array[Array] = []
		if target > 0 and target % 3 == 0:
			expected = _oracle(target)
		assert_eq(
			PuzzleGen.matching_squares(target, none).size(), expected.size(), "target %d" % target
		)


static func _sorted(squares: Array) -> Array:
	var copy := squares.duplicate()
	copy.sort()
	return copy


## Exhaustive over what the game generates: any seed gives a game target, one
## of the eight base squares shifted to it, and a mask of 2-7 hidden cells.
func test_hints_solve_every_generatable_puzzle_from_empty() -> void:
	var base_squares: Array[Array] = []
	for square: Array in _oracle(15):
		var sorted := square.duplicate()
		sorted.sort()
		if sorted == [1, 2, 3, 4, 5, 6, 7, 8, 9]:
			base_squares.append(square)
	assert_eq(base_squares.size(), 8, "eight 1-9 magic squares")

	var puzzles := 0
	for target: int in Game.BASE_TARGETS:
		var offset := (target - 15) / 3
		for base: Array in base_squares:
			var solution: Array[int] = []
			for value: int in base:
				solution.append(value + offset)
			for bits in 512:
				var mask: Array[bool] = []
				for i in 9:
					mask.append(bits & (1 << i) == 0)
				var hidden := mask.count(false)
				if hidden < 2 or hidden > 7:
					continue
				var puzzle := {
					"solution": solution,
					"visible_mask": mask,
					"target_sum": target,
					"difficulty": PuzzleGen.Difficulty.MEDIUM,
				}
				var grid := _empty_board(puzzle)
				for step in hidden:
					var hint := PuzzleGen.find_hint(puzzle, grid)
					if (
						hint.is_empty()
						or mask[hint.index]
						or grid[hint.index] != 0
						or hint.value != solution[hint.index]
					):
						fail_test("hint %s on %s, puzzle %s" % [hint, grid, puzzle])
						return
					grid[hint.index] = hint.value
				if grid != solution or not PuzzleGen.find_hint(puzzle, grid).is_empty():
					fail_test("hints left %s, puzzle %s" % [grid, puzzle])
					return
				puzzles += 1
	assert_eq(puzzles, 6 * 8 * 492, "every generatable puzzle checked")


## Seeded games as the game starts them, with boards a player could reach.
func test_hints_never_point_to_a_wrong_move() -> void:
	var rng := _rng()
	for seed_value in 200 * _scale():
		for difficulty: int in PuzzleGen.Difficulty.values():
			var gen := PuzzleGen.new(seed_value)
			var target: int = Game.BASE_TARGETS[gen.rng.randi() % Game.BASE_TARGETS.size()]
			var puzzle := gen.generate(target, difficulty)
			var answers := _fitting(target, _givens(puzzle))
			var label := "seed %d difficulty %d" % [seed_value, difficulty]
			_hint_to_the_end(puzzle, _empty_board(puzzle), label)
			for board in 3:
				var other: Array = answers[rng.randi() % answers.size()]
				var grid := _empty_board(puzzle)
				for i in 9:
					if puzzle.visible_mask[i]:
						continue
					match rng.randi() % 5:
						1:
							grid[i] = puzzle.solution[i]
						2:
							grid[i] = other[i]
						3:
							grid[i] = rng.randi_range(1, 99)
				_hint_to_the_end(puzzle, grid, "%s board %s" % [label, grid])
			if is_failing():
				return


## A puzzle with several answers: hints follow the one the entries are on.
func test_hints_follow_an_alternative_answer() -> void:
	var hidden: Array[int] = [1, 2, 3, 5, 6, 7]
	var puzzle := PuzzleGen.new(0).generate_custom(15, hidden)
	var solution: Array[int] = puzzle.solution
	var alt: Array[int] = []
	for i in 9:
		alt.append(solution[(i % 3) * 3 + i / 3])
	assert_ne(alt, solution, "transpose is another answer")
	var grid := _empty_board(puzzle)
	grid[1] = alt[1]
	for step in hidden.size() - 1:
		var hint := PuzzleGen.find_hint(puzzle, grid)
		assert_eq(hint.value, alt[hint.index], "hint follows the entries' answer")
		grid[hint.index] = hint.value
	assert_eq(grid, alt, "hints finish the alternative answer")


func test_hint_corrects_a_wrong_entry_first() -> void:
	var top_row: Array[int] = [0, 1, 2]
	var puzzle := PuzzleGen.new(0).generate_custom(15, top_row)
	var solution: Array[int] = puzzle.solution
	var grid := _empty_board(puzzle)
	grid[2] = 99
	assert_eq(PuzzleGen.find_hint(puzzle, grid), {"index": 2, "value": solution[2]})
	grid[2] = solution[2]
	grid[1] = solution[1]
	assert_eq(PuzzleGen.find_hint(puzzle, grid), {"index": 0, "value": solution[0]})
