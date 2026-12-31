class_name PuzzleConfig
extends Resource

## Custom resource for puzzle definitions.
## Enables hand-crafted puzzles and puzzle pack patterns.

@export var name: String = ""
@export var description: String = ""
@export var solution: Array[int] = []
@export var visible_mask: Array[bool] = []
@export var target_sum: int = 15
@export var difficulty: int = 1


## Validate that the resource has valid puzzle data.
func is_valid() -> bool:
	const PuzzleGen := preload("res://puzzle_generator.gd")
	if solution.size() != 9:
		return false
	if visible_mask.size() != 9:
		return false
	if target_sum < 3:
		return false
	# 0 means an empty cell and the input takes two digits, so a cell outside
	# 1-99 could never be entered and the puzzle could not be won.
	for value in solution:
		if value < 1 or value > 99:
			return false
	if not difficulty in PuzzleGen.Difficulty.values():
		return false

	# Validate magic square property
	var validation: Dictionary = PuzzleGen.validate_solution(solution, target_sum)
	return validation.valid


## Convert to dictionary format used by game.gd
func to_puzzle_dict() -> Dictionary:
	return {
		"solution": solution.duplicate(),
		"visible_mask": visible_mask.duplicate(),
		"target_sum": target_sum,
		"difficulty": difficulty,
	}


## Create a PuzzleConfig from a generator output dictionary.
static func from_dict(dict: Dictionary, puzzle_name: String = "") -> PuzzleConfig:
	var config := PuzzleConfig.new()
	config.name = puzzle_name
	var raw_solution: Variant = dict.get("solution", [])
	if raw_solution is Array:
		var parsed_solution: Array[int] = []
		var ok := true
		for value: Variant in raw_solution:
			if not _is_whole_number(value):
				ok = false
				break
			parsed_solution.append(int(value))
		if ok:
			config.solution = parsed_solution
	var raw_mask: Variant = dict.get("visible_mask", [])
	if raw_mask is Array:
		var parsed_mask: Array[bool] = []
		var ok := true
		for value: Variant in raw_mask:
			if not value is bool:
				ok = false
				break
			parsed_mask.append(value)
		if ok:
			config.visible_mask = parsed_mask
	if dict.has("target_sum"):
		var raw_target: Variant = dict["target_sum"]
		config.target_sum = int(raw_target) if _is_whole_number(raw_target) else 0
	if dict.has("difficulty"):
		var raw_difficulty: Variant = dict["difficulty"]
		config.difficulty = int(raw_difficulty) if _is_whole_number(raw_difficulty) else -1
	return config


static func _is_whole_number(value: Variant) -> bool:
	if value is int:
		return true
	if value is float:
		var f: float = value
		return is_finite(f) and f == floorf(f) and absf(f) <= 9007199254740992.0
	return false
