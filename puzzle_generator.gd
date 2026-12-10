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
