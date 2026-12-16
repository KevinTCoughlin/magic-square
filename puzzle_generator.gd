class_name PuzzleGenerator
extends RefCounted

## Generates 3x3 magic square puzzles where all rows, columns, and diagonals sum to N.
## Uses configurable seeding for reproducible puzzles.

enum Difficulty { EASY, MEDIUM, HARD }

const DIFFICULTY_HIDDEN_COUNTS: Dictionary[Difficulty, Vector2i] = {
	Difficulty.EASY: Vector2i(2, 3),
	Difficulty.MEDIUM: Vector2i(4, 5),
	Difficulty.HARD: Vector2i(6, 7),
}

## Smallest target whose square has no cell below 1 (0 means "empty" in the grid).
const MIN_TARGET := 15
## Largest target whose square still fits the two-digit cell input (max value 99).
const MAX_TARGET := 285

## Retries before a Hard mask with several valid answers is accepted anyway.
const MAX_MASK_ATTEMPTS := 64

var rng: RandomNumberGenerator


func _init(seed_value: int = -1) -> void:
	rng = RandomNumberGenerator.new()
	if seed_value >= 0:
		rng.seed = seed_value
	else:
		rng.randomize()


## Generate a puzzle with target sum N and specified difficulty.
## target_sum must be a multiple of 3 between MIN_TARGET and MAX_TARGET: every
## 3x3 magic square has the center target_sum / 3, and outside that range a cell
## would be below 1 or above 99. Other targets push an error and fall back to the
## nearest valid one (see is_valid_target), so check the returned 'target_sum'.
## The visible cells always determine a single solution.
## Returns dictionary with 'solution', 'visible_mask', 'target_sum', 'difficulty'.
func generate(target_sum: int, difficulty: Difficulty) -> Dictionary:
	target_sum = _resolve_target(target_sum)
	var solution := _generate_magic_square(target_sum)
	var visible_mask := _generate_visibility_mask(difficulty)
	var attempts := 1
	while not has_unique_solution(visible_mask) and attempts < MAX_MASK_ATTEMPTS:
		visible_mask = _generate_visibility_mask(difficulty)
		attempts += 1

	return {
		"solution": solution,
		"visible_mask": visible_mask,
		"target_sum": target_sum,
		"difficulty": difficulty,
	}


## True if generate() can build a playable square for target_sum: a multiple of 3
## in [MIN_TARGET, MAX_TARGET], so every cell is a value the player can enter (1-99).
static func is_valid_target(target_sum: int) -> bool:
	return target_sum % 3 == 0 and target_sum >= MIN_TARGET and target_sum <= MAX_TARGET


## Return target_sum if valid, else push an error and return the nearest valid target.
func _resolve_target(target_sum: int) -> int:
	if is_valid_target(target_sum):
		return target_sum
	var fallback := clampi(roundi(target_sum / 3.0) * 3, MIN_TARGET, MAX_TARGET)
	push_error(
		(
			"PuzzleGenerator: target %d is not a multiple of 3 in [%d, %d], using %d"
			% [target_sum, MIN_TARGET, MAX_TARGET, fallback]
		)
	)
	return fallback


## True if the visible cells pin down exactly one magic square.
## Every 3x3 magic square with sum 3c is
##   c+a    c-a-b  c+b
##   c-a+b  c      c+a-b
##   c-b    c+a+b  c-a
## so the center is fixed and each other cell fixes one line in (a, b). Opposite
## cells (0/8, 1/7, 2/6, 3/5) give parallel lines, so the answer is unique exactly
## when the visible non-center cells come from at least two opposite pairs.
static func has_unique_solution(visible_mask: Array[bool]) -> bool:
	var pairs := {}
	for i in 9:
		if i != 4 and visible_mask[i]:
			pairs[mini(i, 8 - i)] = true
	return pairs.size() >= 2


## Every magic square with sum target_sum whose cells are all 1-99 (values a
## player can enter) and that has each nonzero value of known (0 = unknown), in
## a fixed order. Uses the (a, b) form in has_unique_solution: the center is
## target_sum / 3, and a and b run over the values that keep the corners in range.
static func matching_squares(target_sum: int, known: Array[int]) -> Array[Array]:
	var squares: Array[Array] = []
	if target_sum % 3 != 0:
		return squares
	var c := target_sum / 3
	if known[4] != 0 and known[4] != c:
		return squares
	var reach := mini(c - 1, 99 - c)
	for a in range(-reach, reach + 1):
		# Cells 0 and 8 depend on a alone.
		if known[0] != 0 and known[0] != c + a or known[8] != 0 and known[8] != c - a:
			continue
		for b in range(-reach, reach + 1):
			var square: Array[int] = [
				c + a,
				c - a - b,
				c + b,
				c - a + b,
				c,
				c + a - b,
				c - b,
				c + a + b,
				c - a,
			]
			var fits := true
			for i in 9:
				if square[i] < 1 or square[i] > 99 or known[i] != 0 and known[i] != square[i]:
					fits = false
					break
			if fits:
				squares.append(square)
	return squares


## The next hint for a board: {"index": cell, "value": number}, or {} when the
## board is already solved. grid is the board (0 = empty), with the puzzle's
## visible cells holding their solution values as the game shows them.
## A hint never makes a winnable board unwinnable:
## - If the entries fit a square that keeps the visible cells, the hint fills the
##   first empty cell from one: the puzzle's own solution if it fits, else the
##   first such square (a puzzle may have several answers).
## - Otherwise some entry is wrong, and the hint corrects the first entry that
##   the square agreeing with the most entries disagrees with (the puzzle's own
##   solution on a tie), so repeated hints solve the board.
static func find_hint(puzzle: Dictionary, grid: Array[int]) -> Dictionary:
	# assign() also takes untyped arrays (a puzzle built by hand).
	var solution: Array[int] = []
	solution.assign(puzzle.solution)
	var visible_mask: Array[bool] = []
	visible_mask.assign(puzzle.visible_mask)
	var target_sum: int = puzzle.target_sum
	if not grid.has(0) and validate_solution(grid, target_sum).valid:
		return {}

	var givens: Array[int] = []
	var known: Array[int] = []
	for i in 9:
		givens.append(solution[i] if visible_mask[i] else 0)
		known.append(solution[i] if visible_mask[i] else grid[i])

	var answer: Array[int] = []
	if _agrees(solution, known):
		answer = solution
	else:
		var fitting := matching_squares(target_sum, known)
		if not fitting.is_empty():
			answer.assign(fitting[0])
	if not answer.is_empty():
		for i in 9:
			if not visible_mask[i] and grid[i] == 0:
				return {"index": i, "value": answer[i]}
		return {}

	# Some entry is wrong: aim for the square that keeps the most entries.
	answer = solution
	var best := _count_agreeing(solution, grid, visible_mask)
	for square: Array in matching_squares(target_sum, givens):
		var candidate: Array[int] = []
		candidate.assign(square)
		var agreeing := _count_agreeing(candidate, grid, visible_mask)
		if agreeing > best:
			answer = candidate
			best = agreeing
	for i in 9:
		if not visible_mask[i] and grid[i] != 0 and grid[i] != answer[i]:
			return {"index": i, "value": answer[i]}
	return {}


## True if square has every nonzero value of known.
static func _agrees(square: Array[int], known: Array[int]) -> bool:
	for i in 9:
		if known[i] != 0 and known[i] != square[i]:
			return false
	return true


## How many of the player's entries (nonzero hidden cells of grid) square has.
static func _count_agreeing(square: Array[int], grid: Array[int], visible_mask: Array[bool]) -> int:
	var count := 0
	for i in 9:
		if not visible_mask[i] and grid[i] != 0 and grid[i] == square[i]:
			count += 1
	return count


## Generate a valid 3x3 magic square with the given target sum.
## Magic constant for 3x3 using numbers 1-9 is 15.
## We scale/shift to achieve different target sums.
func _generate_magic_square(target_sum: int) -> Array[int]:
	# Base magic squares stored as PackedInt32Array (contiguous memory)
	var base_squares: Array[PackedInt32Array] = [
		PackedInt32Array([2, 7, 6, 9, 5, 1, 4, 3, 8]),
		PackedInt32Array([2, 9, 4, 7, 5, 3, 6, 1, 8]),
		PackedInt32Array([4, 9, 2, 3, 5, 7, 8, 1, 6]),
		PackedInt32Array([6, 7, 2, 1, 5, 9, 8, 3, 4]),
		PackedInt32Array([6, 1, 8, 7, 5, 3, 2, 9, 4]),
		PackedInt32Array([8, 1, 6, 3, 5, 7, 4, 9, 2]),
		PackedInt32Array([8, 3, 4, 1, 5, 9, 6, 7, 2]),
		PackedInt32Array([4, 3, 8, 9, 5, 1, 2, 7, 6]),
	]

	# Pick a random base square
	var base: PackedInt32Array = base_squares[rng.randi() % base_squares.size()]

	# Base magic constant is 15. Scale to target.
	# target_sum = 15 + offset * 3, so offset = (target_sum - 15) / 3
	var offset := (target_sum - 15) / 3

	var result: Array[int] = []
	result.resize(9)
	for i in 9:
		result[i] = base[i] + offset

	return result


## Generate visibility mask based on difficulty.
## true = visible (given), false = hidden (player must fill).
func _generate_visibility_mask(difficulty: Difficulty) -> Array[bool]:
	var hidden_range: Vector2i = DIFFICULTY_HIDDEN_COUNTS[difficulty]
	var hidden_count := rng.randi_range(hidden_range.x, hidden_range.y)

	# Start with all visible
	var mask: Array[bool] = []
	for i in 9:
		mask.append(true)

	# Randomly hide cells
	var indices: Array[int] = [0, 1, 2, 3, 4, 5, 6, 7, 8]
	_shuffle_array(indices)

	for i in hidden_count:
		mask[indices[i]] = false

	return mask


## Generate with custom visibility (for advanced configuration).
## hidden_indices: array of cell indices (0-8) to hide.
## target_sum follows the same rules as generate(). The mask is used as given,
## so it may admit more than one solution.
func generate_custom(target_sum: int, hidden_indices: Array[int]) -> Dictionary:
	target_sum = _resolve_target(target_sum)
	var solution := _generate_magic_square(target_sum)

	var visible_mask: Array[bool] = []
	for i in 9:
		visible_mask.append(not (i in hidden_indices))

	return {
		"solution": solution,
		"visible_mask": visible_mask,
		"target_sum": target_sum,
		"difficulty": Difficulty.MEDIUM,
	}


func _shuffle_array(arr: Array) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j := rng.randi() % (i + 1)
		var temp = arr[i]
		arr[i] = arr[j]
		arr[j] = temp


## Validate that a grid satisfies magic square property.
## Returns untyped Dictionary for property access compatibility (.valid, .rows, etc.)
static func validate_solution(grid: Array[int], target_sum: int) -> Dictionary:
	var results := {
		"valid": true,
		"rows": [true, true, true],
		"cols": [true, true, true],
		"diagonals": [true, true],
	}

	# Check rows
	for row in 3:
		var sum := grid[row * 3] + grid[row * 3 + 1] + grid[row * 3 + 2]
		results.rows[row] = (sum == target_sum)
		if sum != target_sum:
			results.valid = false

	# Check columns
	for col in 3:
		var sum := grid[col] + grid[col + 3] + grid[col + 6]
		results.cols[col] = (sum == target_sum)
		if sum != target_sum:
			results.valid = false

	# Check diagonals
	var diag1 := grid[0] + grid[4] + grid[8]
	var diag2 := grid[2] + grid[4] + grid[6]
	results.diagonals[0] = (diag1 == target_sum)
	results.diagonals[1] = (diag2 == target_sum)
	if diag1 != target_sum or diag2 != target_sum:
		results.valid = false

	return results
