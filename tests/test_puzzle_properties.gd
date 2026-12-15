extends GutTest

## Property tests for puzzle generation and validation, checked against
## brute-force oracles that do not share code with the generator:
## every generated puzzle is a valid square with one answer a player can enter,
## the validator accepts exactly the grids whose eight lines hit the target,
## and a PuzzleConfig that passes is_valid can be won.
## FUZZ_PUZZLES scales the number of cases (default 1), FUZZ_SEED the generator.

const PuzzleGen := preload("res://puzzle_generator.gd")
const PuzzleConfig := preload("res://resources/puzzle_config.gd")
const GameScene := preload("res://game.tscn")
const TEST_SAVE_PATH := "user://gut_test_puzzle_properties.json"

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


func _scale() -> int:
	return (
		maxi(1, int(OS.get_environment("FUZZ_PUZZLES")))
		if OS.has_environment("FUZZ_PUZZLES")
		else 1
	)


func _rng() -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(OS.get_environment("FUZZ_SEED")) if OS.has_environment("FUZZ_SEED") else 20261215
	return rng


## Line sums of a grid, computed from (row, col) coordinates.
func _line_sums(grid: Array[int]) -> Array[int]:
	var sums: Array[int] = []
	for line: Array in LINES:
		var sum := 0
		for cell: Vector2i in line:
			sum += grid[cell.x * 3 + cell.y]
		sums.append(sum)
	return sums


## Check validate_solution against the oracle for one grid. Returns true if it agrees.
func _agrees(grid: Array[int], target: int) -> bool:
	var sums := _line_sums(grid)
	var result: Dictionary = PuzzleGen.validate_solution(grid, target)
	var flags: Array = result.rows + result.cols + result.diagonals
	var all_ok := true
	for i in 8:
		if flags[i] != (sums[i] == target):
			return false
		all_ok = all_ok and sums[i] == target
	return result.valid == all_ok


## Every square a player could enter (cells 1..99) that matches the visible cells,
## found by trying all integer grids around the center; stops past 'limit'.
func _count_answers(puzzle: Dictionary, limit: int = 2) -> int:
	var solution: Array[int] = puzzle.solution
	var mask: Array[bool] = puzzle.visible_mask
	var target: int = puzzle.target_sum
	var count := 0
	# Cell 0 (a), cell 2 (b) and the center fix a square: the other six follow
	# from the lines. Enumerate cells 0 and 2 over every enterable value.
	for top_left in range(1, 100):
		if mask[0] and top_left != solution[0]:
			continue
		for top_right in range(1, 100):
			if mask[2] and top_right != solution[2]:
				continue
			var center := target / 3
			var grid: Array[int] = [top_left, 0, top_right, 0, center, 0, 0, 0, 0]
			grid[1] = target - top_left - top_right
			grid[8] = target - top_left - center
			grid[6] = target - top_right - center
			grid[7] = target - grid[6] - grid[8]
			grid[3] = target - top_left - grid[6]
			grid[5] = target - top_right - grid[8]
			var ok := true
			for i in 9:
				if grid[i] < 1 or grid[i] > 99 or (mask[i] and grid[i] != solution[i]):
					ok = false
					break
			if ok and _line_sums(grid).count(target) == 8:
				count += 1
				if count >= limit:
					return count
	return count


func test_validator_matches_oracle_exhaustively() -> void:
	# All 3^9 grids over {4, 5, 6}: the magic ones with sum 15 are the Lo Shu
	# family with |a|, |b| <= 1 that keeps every cell in range, five of them.
	var disagreements: Array = []
	var magic := 0
	var grid: Array[int] = []
	grid.resize(9)
	for code in 19683:
		var rest := code
		for i in 9:
			grid[i] = 4 + rest % 3
			rest /= 3
		if not _agrees(grid, 15):
			disagreements.append(grid.duplicate())
		if PuzzleGen.validate_solution(grid, 15).valid:
			magic += 1
	assert_eq(disagreements, [], "validate_solution should match the line-sum oracle")
	assert_eq(magic, 5, "Five magic squares use only 4, 5 and 6")


func test_validator_matches_oracle_on_random_grids() -> void:
	var rng := _rng()
	var disagreements: Array = []
	for i in 3000 * _scale():
		var grid: Array[int] = []
		var target: int
		if rng.randi() % 2 == 0:
			# Near a magic square: the general form, maybe with one cell nudged.
			var c := rng.randi_range(-200, 200)
			var a := rng.randi_range(-50, 50)
			var b := rng.randi_range(-50, 50)
			grid = [c + a, c - a - b, c + b, c - a + b, c, c + a - b, c - b, c + a + b, c - a]
			if rng.randi() % 3 == 0:
				grid[rng.randi() % 9] += rng.randi_range(-3, 3)
			target = 3 * c if rng.randi() % 4 != 0 else rng.randi_range(-600, 600)
		else:
			for j in 9:
				grid.append(rng.randi_range(-20, 20))
			target = rng.randi_range(-60, 60)
		if not _agrees(grid, target):
			disagreements.append([grid, target])
	assert_eq(disagreements, [], "validate_solution should match the line-sum oracle")


func test_every_target_and_difficulty_gives_one_enterable_answer() -> void:
	var bad: Array = []
	var seeds := _scale()
	for target in range(PuzzleGen.MIN_TARGET, PuzzleGen.MAX_TARGET + 1, 3):
		for difficulty: int in PuzzleGen.Difficulty.values():
			for s in seeds:
				var seed_value := target * 7 + difficulty * 1000 + s * 100003
				var puzzle: Dictionary = PuzzleGen.new(seed_value).generate(target, difficulty)
				var solution: Array[int] = puzzle.solution
				var mask: Array[bool] = puzzle.visible_mask
				var range_hidden: Vector2i = PuzzleGen.DIFFICULTY_HIDDEN_COUNTS[difficulty]
				var hidden := mask.count(false)
				var problem := ""
				if puzzle.target_sum != target:
					problem = "target changed"
				elif _line_sums(solution).count(target) != 8:
					problem = "not magic"
				elif solution.min() < 1 or solution.max() > 99:
					problem = "cell out of 1..99"
				elif hidden < range_hidden.x or hidden > range_hidden.y:
					problem = "hidden count %d" % hidden
				elif _count_answers(puzzle) != 1:
					problem = "answers != 1"
				if problem != "":
					bad.append([target, difficulty, seed_value, problem])
	assert_eq(bad, [], "Every puzzle should be magic, in range, and have one answer")


func test_any_target_falls_back_to_a_playable_square() -> void:
	var rng := _rng()
	var targets: Array[int] = [
		-9223372036854775807 - 1, 9223372036854775807, -1, 0, 1, 13, 14, 286, 287, 288, 100000
	]
	for i in 40 * _scale():
		targets.append(rng.randi_range(-1000, 1000))
		targets.append((rng.randi() << 32) | rng.randi())
	var bad: Array = []
	for target in targets:
		var puzzle: Dictionary = PuzzleGen.new(target & 0xFFFF).generate(
			target, PuzzleGen.Difficulty.HARD
		)
		if not PuzzleGen.is_valid_target(target):
			assert_push_error("PuzzleGenerator")
		var resolved: int = puzzle.target_sum
		var solution: Array[int] = puzzle.solution
		if (
			not PuzzleGen.is_valid_target(resolved)
			or _line_sums(solution).count(resolved) != 8
			or solution.min() < 1
			or solution.max() > 99
			or (PuzzleGen.is_valid_target(target) and resolved != target)
		):
			bad.append([target, resolved, solution])
	assert_eq(bad, [], "Any target should give a playable square")


## A PuzzleConfig that passes is_valid must load into the game and be winnable
## by typing its solution, and record its time under a real difficulty.
func test_valid_puzzle_configs_are_winnable() -> void:
	var rng := _rng()
	var game: Node = GameScene.instantiate()
	add_child_autofree(game)
	var stuck: Array = []
	for i in 300 * _scale():
		var c := rng.randi_range(-2, 102)
		var a := rng.randi_range(-4, 4)
		var b := rng.randi_range(-4, 4)
		var config := PuzzleConfig.new()
		config.solution = [
			c + a, c - a - b, c + b, c - a + b, c, c + a - b, c - b, c + a + b, c - a
		]
		var mask: Array[bool] = []
		for j in 9:
			mask.append(rng.randi() % 2 == 0)
		mask[rng.randi() % 9] = false
		config.visible_mask = mask
		config.target_sum = 3 * c
		config.difficulty = rng.randi_range(-1, 3)
		if not config.is_valid():
			continue
		GameState.reset_all()
		game.load_puzzle_from_resource(config)
		for j in 9:
			if not mask[j]:
				var cell: Node = game.cells[j]
				cell.input.text = str(config.solution[j])
				cell._on_text_changed(cell.input.text)
		var keys: Array = GameState.stats.best_times.keys()
		if not game.puzzle_completed or keys.size() != 1 or not keys[0] in ["0", "1", "2"]:
			stuck.append([config.solution, mask, config.difficulty, keys])
	assert_eq(stuck, [], "Every valid PuzzleConfig should be winnable")
