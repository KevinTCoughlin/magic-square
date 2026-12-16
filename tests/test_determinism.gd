extends GutTest

## Seeds are shared and saved, so the puzzle a seed gives must never change.
## The fingerprint and the puzzles below were recorded before hints were
## added; a change to the generator, or to how the game draws a target from a
## seed, fails here.

const PuzzleGen := preload("res://puzzle_generator.gd")
const Game := preload("res://game.gd")
const GameScene := preload("res://game.tscn")
const TEST_SAVE_PATH := "user://gut_test_determinism.json"

## Seeds 0-299 at each difficulty, as "seed|target|solution|mask" lines.
const SEED_COUNT := 300
const FINGERPRINT := "e09cfb8c487f544fb5a62c151905a24086014a5543519f7a6fa2b24b5de30753"

## [seed, difficulty, target, solution, visible mask]
const GOLDEN: Array[Array] = [
	[0, 0, 30, [11, 12, 7, 6, 10, 14, 13, 8, 9], [1, 1, 1, 1, 0, 1, 1, 1, 0]],
	[0, 2, 30, [11, 12, 7, 6, 10, 14, 13, 8, 9], [1, 1, 0, 0, 0, 0, 1, 0, 0]],
	[6, 1, 27, [8, 13, 6, 7, 9, 11, 12, 5, 10], [1, 0, 1, 1, 1, 1, 0, 0, 0]],
	[42, 1, 30, [11, 6, 13, 12, 10, 8, 7, 14, 9], [1, 0, 0, 1, 1, 0, 1, 1, 0]],
	[12345, 0, 21, [8, 9, 4, 3, 7, 11, 10, 5, 6], [1, 0, 1, 1, 0, 1, 1, 1, 0]],
	[12345, 2, 21, [8, 9, 4, 3, 7, 11, 10, 5, 6], [0, 0, 0, 0, 0, 0, 1, 1, 0]],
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


## The puzzle the game starts for seed_value at difficulty, drawn the way
## _start_new_game draws it.
static func _game_puzzle(seed_value: int, difficulty: int) -> Dictionary:
	var gen := PuzzleGen.new(seed_value)
	var target: int = Game.BASE_TARGETS[gen.rng.randi() % Game.BASE_TARGETS.size()]
	return gen.generate(target, difficulty)


func test_seeded_puzzles_are_unchanged() -> void:
	var lines: PackedStringArray = []
	for difficulty: int in PuzzleGen.Difficulty.values():
		for seed_value in SEED_COUNT:
			var puzzle := _game_puzzle(seed_value, difficulty)
			lines.append(
				(
					"%d|%d|%s|%s"
					% [seed_value, puzzle.target_sum, puzzle.solution, puzzle.visible_mask]
				)
			)
	assert_eq("\n".join(lines).sha256_text(), FINGERPRINT, "Seeded puzzles changed")


func test_game_starts_the_recorded_puzzles() -> void:
	for golden: Array in GOLDEN:
		GameState.reset_all()
		var game: Node = GameScene.instantiate()
		add_child_autofree(game)
		game.difficulty_option.select(golden[1])
		game.seed_input.text = str(golden[0])
		game._start_new_game()
		var mask: Array[bool] = []
		for visible: int in golden[4]:
			mask.append(visible == 1)
		var puzzle: Dictionary = game.current_puzzle
		var label := "seed %d difficulty %d" % [golden[0], golden[1]]
		assert_eq(puzzle.target_sum, golden[2], label)
		assert_eq(puzzle.solution, golden[3], label)
		assert_eq(puzzle.visible_mask, mask, label)
		game.free()
