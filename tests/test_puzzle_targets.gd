extends GutTest

## PuzzleGenerator target validation and Hard-puzzle uniqueness.

const PuzzleGen := preload("res://puzzle_generator.gd")
const Game := preload("res://game.gd")


func test_is_valid_target() -> void:
	for t: int in [15, 18, 30, 285]:
		assert_true(PuzzleGen.is_valid_target(t), "%d should be valid" % t)
	for t: int in [-3, 0, 12, 14, 16, 20, 288]:
		assert_false(PuzzleGen.is_valid_target(t), "%d should be rejected" % t)


func test_generated_values_positive_for_every_game_target() -> void:
	var bad: Array = []
	for t: int in Game.BASE_TARGETS:
		assert_true(PuzzleGen.is_valid_target(t), "Game target %d should be valid" % t)
		for seed_value in 200:
			for difficulty: int in PuzzleGen.Difficulty.values():
				var puzzle: Dictionary = PuzzleGen.new(seed_value).generate(t, difficulty)
				var solution: Array[int] = puzzle.solution
				if puzzle.target_sum != t or not PuzzleGen.validate_solution(solution, t).valid:
					bad.append([t, seed_value, solution])
				for value in solution:
					if value < 1 or value > 99:
						bad.append([t, seed_value, solution])
						break
	assert_eq(bad, [], "Every generated square should be valid with values in 1..99")


func test_generate_rejects_target_below_minimum() -> void:
	var puzzle: Dictionary = PuzzleGen.new(6).generate(12, PuzzleGen.Difficulty.MEDIUM)
	assert_push_error("target 12")
	assert_eq(puzzle.target_sum, 15, "Should fall back to the smallest valid target")
	var solution: Array[int] = puzzle.solution
	assert_true(PuzzleGen.validate_solution(solution, 15).valid)
	assert_true(solution.min() >= 1, "No cell may be 0 (the empty marker)")


func test_generate_rejects_target_not_divisible_by_3() -> void:
	var puzzle: Dictionary = PuzzleGen.new(1).generate(20, PuzzleGen.Difficulty.EASY)
	assert_push_error("target 20")
	assert_eq(puzzle.target_sum, 21, "Should fall back to the nearest multiple of 3")
	var solution: Array[int] = puzzle.solution
	assert_true(PuzzleGen.validate_solution(solution, 21).valid)


func test_generate_custom_rejects_invalid_target() -> void:
	var hidden: Array[int] = [0]
	var puzzle: Dictionary = PuzzleGen.new(1).generate_custom(16, hidden)
	assert_push_error("target 16")
	assert_eq(puzzle.target_sum, 15)


func test_has_unique_solution() -> void:
	# Only the center and one opposite pair visible: a one-parameter family fits.
	var pair_only: Array[bool] = [true, false, false, false, true, false, false, false, true]
	assert_false(PuzzleGen.has_unique_solution(pair_only))
	# Two cells from different opposite pairs fix the square.
	var two_pairs: Array[bool] = [true, false, true, false, false, false, false, false, false]
	assert_true(PuzzleGen.has_unique_solution(two_pairs))


## Count the completions a player could enter (values 1..99) that match the visible cells.
func _count_completions(puzzle: Dictionary) -> int:
	var solution: Array[int] = puzzle.solution
	var mask: Array[bool] = puzzle.visible_mask
	var c: int = puzzle.target_sum / 3
	var count := 0
	# Cells c+a, c-a, c+b, c-b must all be >= 1, so |a| and |b| are below c.
	for a in range(1 - c, c):
		for b in range(1 - c, c):
			var grid: Array[int] = [
				c + a, c - a - b, c + b, c - a + b, c, c + a - b, c - b, c + a + b, c - a
			]
			var ok := true
			for i in 9:
				if (mask[i] and grid[i] != solution[i]) or grid[i] < 1 or grid[i] > 99:
					ok = false
					break
			if ok:
				count += 1
	return count


func test_hard_puzzles_have_exactly_one_answer() -> void:
	var ambiguous: Array = []
	for seed_value in 40:
		var gen := PuzzleGen.new(seed_value)
		var target: int = Game.BASE_TARGETS[seed_value % Game.BASE_TARGETS.size()]
		var puzzle: Dictionary = gen.generate(target, PuzzleGen.Difficulty.HARD)
		if _count_completions(puzzle) != 1:
			ambiguous.append(seed_value)
	assert_eq(ambiguous, [], "Hard puzzles should have a single valid answer")


func test_generate_hard_seeded_reproducibility() -> void:
	for seed_value in 50:
		var puzzle1: Dictionary = PuzzleGen.new(seed_value).generate(18, PuzzleGen.Difficulty.HARD)
		var puzzle2: Dictionary = PuzzleGen.new(seed_value).generate(18, PuzzleGen.Difficulty.HARD)
		assert_eq(puzzle1.solution, puzzle2.solution)
		assert_eq(puzzle1.visible_mask, puzzle2.visible_mask)
