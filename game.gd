extends Control

const CellScene := preload("res://cell.tscn")
const PuzzleGen := preload("res://puzzle_generator.gd")
const PuzzleConfig := preload("res://resources/puzzle_config.gd")
const UndoHistory := preload("res://undo_history.gd")
## The largest seed, as text.
const MAX_SEED_TEXT := "9223372036854775807"

# Lazy-loaded themes (loaded on first access)
static var _default_theme: Theme
static var _high_contrast_theme: Theme

# StringName constants for translation keys (interned, faster lookup)
const TR_TITLE := &"TITLE"
const TR_SUBTITLE := &"SUBTITLE"
const TR_DIFFICULTY := &"DIFFICULTY"
const TR_SEED := &"SEED"
const TR_NEW_GAME := &"NEW_GAME"
const TR_EASY := &"EASY"
const TR_MEDIUM := &"MEDIUM"
const TR_HARD := &"HARD"
const TR_TARGET_SUM := &"TARGET_SUM"
const TR_STATUS_CORRECT := &"STATUS_CORRECT"
const TR_STATUS_WRONG := &"STATUS_WRONG"
const TR_STATUS_FILL := &"STATUS_FILL"
const TR_ROW := &"ROW"
const TR_COL := &"COL"
const TR_DIAG_MAIN := &"DIAG_MAIN"
const TR_DIAG_ANTI := &"DIAG_ANTI"
const TR_A11Y_DIFFICULTY := &"A11Y_DIFFICULTY"
const TR_A11Y_SEED := &"A11Y_SEED"
const TR_A11Y_NEW_GAME := &"A11Y_NEW_GAME"
const TR_A11Y_TARGET := &"A11Y_TARGET"
const TR_A11Y_STATUS := &"A11Y_STATUS"
const TR_A11Y_GRID := &"A11Y_GRID"
const TR_HINT := &"HINT"
const TR_HINT_USED := &"HINT_USED"
const TR_A11Y_HINT := &"A11Y_HINT"
const TR_STATS := &"STATS"
const TR_STATS_TITLE := &"STATS_TITLE"
const TR_STATS_ROW := &"STATS_ROW"
const TR_STATS_NO_BEST := &"STATS_NO_BEST"
const TR_STATS_TOTAL := &"STATS_TOTAL"
const TR_STATS_EMPTY := &"STATS_EMPTY"
const TR_STATS_HINT_RULE := &"STATS_HINT_RULE"
const TR_RESULT_NEW_BEST := &"RESULT_NEW_BEST"
const TR_RESULT_NEW_BEST_WAS := &"RESULT_NEW_BEST_WAS"
const TR_RESULT_TIME := &"RESULT_TIME"
const TR_RESULT_TIME_NO_BEST := &"RESULT_TIME_NO_BEST"
const TR_RESULT_HINTED := &"RESULT_HINTED"
const TR_RESULT_HINTED_BEST := &"RESULT_HINTED_BEST"
const TR_A11Y_STATS := &"A11Y_STATS"
const TR_A11Y_STATS_PANEL := &"A11Y_STATS_PANEL"
const TR_A11Y_RESULT := &"A11Y_RESULT"
const TR_UNDO := &"UNDO"
const TR_REDO := &"REDO"
const TR_A11Y_UNDO := &"A11Y_UNDO"
const TR_A11Y_REDO := &"A11Y_REDO"

## Difficulties in the order the stats view lists them, with their names.
const STATS_DIFFICULTIES: Array[int] = [
	PuzzleGen.Difficulty.EASY, PuzzleGen.Difficulty.MEDIUM, PuzzleGen.Difficulty.HARD
]
const STATS_NAMES: Array[StringName] = [TR_EASY, TR_MEDIUM, TR_HARD]

# Target sums the game picks from (multiples of 3, see PuzzleGenerator.is_valid_target)
const BASE_TARGETS: Array[int] = [15, 18, 21, 24, 27, 30]

@onready var title_label: Label = $VBoxContainer/Title
@onready var subtitle_label: Label = $VBoxContainer/Subtitle
@onready
var grid_container: GridContainer = $VBoxContainer/CenterContainer/Panels/GamePanel/MarginContainer/VBoxContainer/GridContainer
@onready
var target_label: Label = $VBoxContainer/CenterContainer/Panels/GamePanel/MarginContainer/VBoxContainer/TargetLabel
@onready
var status_label: Label = $VBoxContainer/CenterContainer/Panels/GamePanel/MarginContainer/VBoxContainer/StatusLabel
@onready
var difficulty_label: Label = $VBoxContainer/CenterContainer/Panels/GamePanel/MarginContainer/VBoxContainer/HBoxContainer/DifficultyLabel
@onready
var difficulty_option: OptionButton = $VBoxContainer/CenterContainer/Panels/GamePanel/MarginContainer/VBoxContainer/HBoxContainer/DifficultyOption
@onready
var seed_label: Label = $VBoxContainer/CenterContainer/Panels/GamePanel/MarginContainer/VBoxContainer/HBoxContainer/SeedLabel
@onready
var seed_input: LineEdit = $VBoxContainer/CenterContainer/Panels/GamePanel/MarginContainer/VBoxContainer/HBoxContainer/SeedInput
@onready
var new_game_btn: Button = $VBoxContainer/CenterContainer/Panels/GamePanel/MarginContainer/VBoxContainer/HBoxContainer/NewGameBtn
@onready
var hint_btn: Button = $VBoxContainer/CenterContainer/Panels/GamePanel/MarginContainer/VBoxContainer/HBoxContainer/HintBtn
@onready
var sum_indicators: Control = $VBoxContainer/CenterContainer/Panels/GamePanel/MarginContainer/VBoxContainer/SumIndicators
@onready
var stats_btn: Button = $VBoxContainer/CenterContainer/Panels/GamePanel/MarginContainer/VBoxContainer/HBoxContainer/StatsBtn
@onready
var result_label: Label = $VBoxContainer/CenterContainer/Panels/GamePanel/MarginContainer/VBoxContainer/ResultLabel
@onready
var undo_btn: Button = $VBoxContainer/CenterContainer/Panels/GamePanel/MarginContainer/VBoxContainer/EditButtons/UndoBtn
@onready
var redo_btn: Button = $VBoxContainer/CenterContainer/Panels/GamePanel/MarginContainer/VBoxContainer/EditButtons/RedoBtn
@onready var stats_panel: Control = $VBoxContainer/CenterContainer/Panels/StatsPanel
@onready
var stats_title: Label = $VBoxContainer/CenterContainer/Panels/StatsPanel/MarginContainer/VBoxContainer/StatsTitle
@onready
var stats_rows: Control = $VBoxContainer/CenterContainer/Panels/StatsPanel/MarginContainer/VBoxContainer/StatsRows
@onready
var stats_total: Label = $VBoxContainer/CenterContainer/Panels/StatsPanel/MarginContainer/VBoxContainer/StatsTotal
@onready
var stats_note: Label = $VBoxContainer/CenterContainer/Panels/StatsPanel/MarginContainer/VBoxContainer/StatsNote

var generator: RefCounted
var current_puzzle: Dictionary = {}
var cells: Array[Node] = []
var current_seed: int = -1
var puzzle_start_time: float = 0.0
var puzzle_completed: bool = false
## Hints used on the current puzzle. A puzzle solved with hints sets no best time.
var hints_used: int = 0
## Undo and redo of cell edits on the current puzzle (not saved: a resumed
## puzzle starts with none).
var history := UndoHistory.new()
## Each cell's value as last seen, to record what an edit changed it from.
var _last_values: Array[int] = []
## True while undo or redo puts a value in a cell, so that is not recorded.
var _applying_history := false

# Sum indicator labels
var row_sums: Array[Label] = []
var col_sums: Array[Label] = []
var diag_sums: Array[Label] = []
# Stats view lines, one per difficulty (STATS_DIFFICULTIES order)
var stats_row_labels: Array[Label] = []


func _ready() -> void:
	_apply_locale()
	_apply_theme()
	_setup_accessibility()
	_setup_difficulty_options()
	_setup_sum_indicators()
	_setup_stats_view()
	_setup_focus_neighbors()
	new_game_btn.pressed.connect(_on_new_game_pressed)
	hint_btn.pressed.connect(use_hint)
	stats_btn.toggled.connect(_on_stats_toggled)
	undo_btn.pressed.connect(undo)
	redo_btn.pressed.connect(redo)

	var resumed := false
	if GameState.has_active_session():
		resumed = _resume_session()
		if not resumed:
			push_warning("Saved session is invalid, starting a new game")
			GameState.clear_session()
	if not resumed:
		_start_new_game()


func _apply_locale() -> void:
	TranslationServer.set_locale(locale_or_default(GameState.get_setting("locale", "en")))


## A saved locale, or "en" if it is not a usable one: the engine logs an error
## for a locale that reads as empty (such as "" or "-3"). Unknown locales are
## kept (the engine falls back to en).
static func locale_or_default(raw: Variant) -> String:
	if raw is String:
		var locale: String = raw.strip_edges()
		if not TranslationServer.standardize_locale(locale).is_empty():
			return locale
	return "en"


func _apply_theme() -> void:
	var high_contrast: Variant = GameState.get_setting("high_contrast", false)
	if high_contrast is bool and high_contrast:
		theme = _get_high_contrast_theme()
	else:
		theme = _get_default_theme()


static func _get_default_theme() -> Theme:
	if not _default_theme:
		_default_theme = load("res://themes/default_theme.tres")
	return _default_theme


static func _get_high_contrast_theme() -> Theme:
	if not _high_contrast_theme:
		_high_contrast_theme = load("res://themes/high_contrast_theme.tres")
	return _high_contrast_theme


func set_high_contrast(enabled: bool) -> void:
	GameState.set_setting("high_contrast", enabled)
	_apply_theme()


func _setup_accessibility() -> void:
	title_label.text = tr(TR_TITLE)
	subtitle_label.text = tr(TR_SUBTITLE)
	difficulty_label.text = tr(TR_DIFFICULTY)
	seed_label.text = tr(TR_SEED)
	new_game_btn.text = tr(TR_NEW_GAME)
	# Godot 4.5+ screen reader support via AccessKit
	difficulty_option.set_accessibility_name(tr(TR_A11Y_DIFFICULTY))
	seed_input.set_accessibility_name(tr(TR_A11Y_SEED))
	new_game_btn.set_accessibility_name(tr(TR_A11Y_NEW_GAME))
	hint_btn.set_accessibility_name(tr(TR_A11Y_HINT))
	hint_btn.tooltip_text = tr(TR_A11Y_HINT)
	target_label.set_accessibility_name(tr(TR_A11Y_TARGET))
	status_label.set_accessibility_name(tr(TR_A11Y_STATUS))
	grid_container.set_accessibility_name(tr(TR_A11Y_GRID))
	stats_btn.set_accessibility_name(tr(TR_A11Y_STATS))
	stats_btn.tooltip_text = tr(TR_A11Y_STATS)
	stats_panel.set_accessibility_name(tr(TR_A11Y_STATS_PANEL))
	result_label.set_accessibility_name(tr(TR_A11Y_RESULT))
	undo_btn.text = tr(TR_UNDO)
	undo_btn.set_accessibility_name(tr(TR_A11Y_UNDO))
	undo_btn.tooltip_text = tr(TR_A11Y_UNDO)
	redo_btn.text = tr(TR_REDO)
	redo_btn.set_accessibility_name(tr(TR_A11Y_REDO))
	redo_btn.tooltip_text = tr(TR_A11Y_REDO)


func _setup_difficulty_options() -> void:
	difficulty_option.clear()
	difficulty_option.add_item(tr(TR_EASY), PuzzleGen.Difficulty.EASY)
	difficulty_option.add_item(tr(TR_MEDIUM), PuzzleGen.Difficulty.MEDIUM)
	difficulty_option.add_item(tr(TR_HARD), PuzzleGen.Difficulty.HARD)
	difficulty_option.select(1)  # Default to Medium


func _setup_focus_neighbors() -> void:
	# Enable focus on all controls
	difficulty_option.focus_mode = Control.FOCUS_ALL
	seed_input.focus_mode = Control.FOCUS_ALL
	new_game_btn.focus_mode = Control.FOCUS_ALL
	hint_btn.focus_mode = Control.FOCUS_ALL
	stats_btn.focus_mode = Control.FOCUS_ALL

	# Set up horizontal focus flow: difficulty -> seed -> new game -> hint -> stats
	difficulty_option.focus_neighbor_right = seed_input.get_path()
	seed_input.focus_neighbor_left = difficulty_option.get_path()
	seed_input.focus_neighbor_right = new_game_btn.get_path()
	new_game_btn.focus_neighbor_left = seed_input.get_path()
	new_game_btn.focus_neighbor_right = hint_btn.get_path()
	hint_btn.focus_neighbor_left = new_game_btn.get_path()
	hint_btn.focus_neighbor_right = stats_btn.get_path()
	stats_btn.focus_neighbor_left = hint_btn.get_path()

	# Wrap around
	stats_btn.focus_neighbor_right = difficulty_option.get_path()
	difficulty_option.focus_neighbor_left = stats_btn.get_path()


func _setup_sum_indicators() -> void:
	# Create labels for row sums (right side)
	for i in 3:
		var lbl := Label.new()
		lbl.name = "Row%d" % i
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.custom_minimum_size = Vector2(40, 0)
		row_sums.append(lbl)
		sum_indicators.add_child(lbl)

	# Create labels for column sums (bottom)
	for i in 3:
		var lbl := Label.new()
		lbl.name = "Col%d" % i
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.custom_minimum_size = Vector2(80, 0)
		col_sums.append(lbl)
		sum_indicators.add_child(lbl)

	# Create labels for diagonal sums
	for i in 2:
		var lbl := Label.new()
		lbl.name = "Diag%d" % i
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.custom_minimum_size = Vector2(60, 0)
		diag_sums.append(lbl)
		sum_indicators.add_child(lbl)


func _setup_stats_view() -> void:
	stats_btn.text = tr(TR_STATS)
	stats_title.text = tr(TR_STATS_TITLE)
	stats_note.text = tr(TR_STATS_HINT_RULE)
	for name_key in STATS_NAMES:
		var lbl := Label.new()
		lbl.name = "%sRow" % String(name_key).capitalize()
		stats_row_labels.append(lbl)
		stats_rows.add_child(lbl)
	refresh_stats()


## Fill the stats view from GameState: per difficulty the best time, puzzles
## solved and how many of those used hints; then the total. With nothing solved
## yet it shows a single "no puzzles solved" line.
func refresh_stats() -> void:
	var total := int(GameState.stats.get("completed", 0))
	stats_rows.visible = total > 0
	for i in STATS_DIFFICULTIES.size():
		var difficulty := STATS_DIFFICULTIES[i]
		stats_row_labels[i].text = stats_row_text(
			tr(STATS_NAMES[i]),
			GameState.get_best_time(difficulty),
			GameState.get_completed_count(difficulty),
			GameState.get_hinted_count(difficulty)
		)
	stats_total.text = tr(TR_STATS_TOTAL) % total if total > 0 else tr(TR_STATS_EMPTY)


func _on_stats_toggled(shown: bool) -> void:
	if shown:
		refresh_stats()
	stats_panel.visible = shown


## Seconds as mm:ss, or h:mm:ss from an hour up, rounded down to whole seconds.
## Negative and not-a-number times show as 00:00.
static func format_time(seconds: float) -> String:
	if is_nan(seconds) or seconds <= 0.0:
		return "00:00"
	var total := int(minf(seconds, GameState.MAX_COUNT))
	var hours := total / 3600
	var minutes := total / 60 % 60
	var secs := total % 60
	if hours > 0:
		return "%d:%02d:%02d" % [hours, minutes, secs]
	return "%02d:%02d" % [minutes, secs]


## The line under the status once a puzzle is solved. previous_best is the
## difficulty's best time before this solve, or -1.0 if it had none. A solve
## with hints sets no best time, and the line says so.
static func result_text(elapsed: float, previous_best: float, new_best: bool, hints: int) -> String:
	var time := format_time(elapsed)
	var best := format_time(previous_best)
	if hints > 0:
		if previous_best < 0.0:
			return _t(TR_RESULT_HINTED) % time
		return _t(TR_RESULT_HINTED_BEST) % [time, best]
	if new_best:
		# The old best is left out when there was none or it reads the same.
		if previous_best < 0.0 or best == time:
			return _t(TR_RESULT_NEW_BEST) % time
		return _t(TR_RESULT_NEW_BEST_WAS) % [time, best]
	if previous_best < 0.0:
		return _t(TR_RESULT_TIME_NO_BEST) % time
	return _t(TR_RESULT_TIME) % [time, best]


## One stats line: a difficulty's name, best time (or none), solves and hinted solves.
static func stats_row_text(
	difficulty_name: String, best: float, solved: int, hinted: int
) -> String:
	var best_text := format_time(best) if best >= 0.0 else _t(TR_STATS_NO_BEST)
	return _t(TR_STATS_ROW) % [difficulty_name, best_text, solved, hinted]


## tr() for static functions.
static func _t(key: StringName) -> String:
	return String(TranslationServer.translate(key))


func _start_new_game() -> void:
	puzzle_completed = false
	hints_used = 0
	puzzle_start_time = Time.get_ticks_msec() / 1000.0

	var seed_val := parse_seed(seed_input.text)

	current_seed = seed_val
	generator = PuzzleGen.new(seed_val)

	# Generate target sum (multiple of 3, between 15 and 30 for reasonable numbers)
	var target_sum: int = BASE_TARGETS[generator.rng.randi() % BASE_TARGETS.size()]

	var difficulty: int = difficulty_option.get_selected_id()
	current_puzzle = generator.generate(target_sum, difficulty)

	GameState.record_attempt()
	_setup_grid()
	_update_display()
	_save_current_session()


## Resume the saved session. Returns false (and changes nothing) if it is malformed.
func _resume_session() -> bool:
	var session: Dictionary = GameState.session
	var puzzle := sanitize_puzzle(session.get("puzzle"))
	if puzzle.is_empty():
		return false

	puzzle_completed = false
	current_puzzle = puzzle
	current_seed = parse_seed(session.get("seed", -1))
	var raw_grid: Variant = session.get("grid", [])
	var saved_grid: Array = raw_grid if raw_grid is Array else []
	# The puzzle's own difficulty: the session's copy came from the menu, which
	# the player may have changed without starting a new game.
	var difficulty: int = puzzle.difficulty

	# Continue the clock from the time already spent on this puzzle
	var elapsed := 0.0
	var raw_elapsed: Variant = session.get("elapsed", 0.0)
	if raw_elapsed is float or raw_elapsed is int:
		elapsed = float(raw_elapsed)
		if not is_finite(elapsed) or elapsed < 0.0:
			elapsed = 0.0
	puzzle_start_time = Time.get_ticks_msec() / 1000.0 - elapsed

	# Hints used so far; saves from before hints have none.
	hints_used = parse_hint_count(session.get("hints", 0))

	# Restore difficulty selection
	for i in difficulty_option.item_count:
		if difficulty_option.get_item_id(i) == difficulty:
			difficulty_option.select(i)
			break

	# Restore seed input
	if current_seed >= 0:
		seed_input.text = str(current_seed)

	_setup_grid()

	# Restore saved values to editable cells
	if saved_grid.size() == 9:
		for i in 9:
			if not _is_whole_number(saved_grid[i]):
				continue
			var value := int(saved_grid[i])
			if cells[i].is_editable and value > 0 and value <= 99:
				cells[i].restore_value(value)
	_snapshot_values()

	_update_display()
	return true


## Validate a puzzle dictionary loaded from disk and return a clean, typed copy,
## or an empty dictionary if it is malformed (wrong shape, types, or not magic).
static func sanitize_puzzle(raw: Variant) -> Dictionary:
	if not raw is Dictionary:
		return {}
	var dict: Dictionary = raw
	var raw_solution: Variant = dict.get("solution")
	var raw_mask: Variant = dict.get("visible_mask")
	var raw_target: Variant = dict.get("target_sum")
	if not (raw_solution is Array and raw_mask is Array and _is_whole_number(raw_target)):
		return {}
	var solution_in: Array = raw_solution
	var mask_in: Array = raw_mask
	if solution_in.size() != 9 or mask_in.size() != 9:
		return {}

	var solution: Array[int] = []
	var visible_mask: Array[bool] = []
	for i in 9:
		var raw_value: Variant = solution_in[i]
		if not (
			_is_whole_number(raw_value)
			and raw_value >= 1
			and raw_value <= 99
			and mask_in[i] is bool
		):
			return {}
		solution.append(int(raw_value))
		visible_mask.append(mask_in[i])

	var target_sum := int(raw_target)
	if not PuzzleGen.validate_solution(solution, target_sum).valid:
		return {}

	var difficulty := PuzzleGen.Difficulty.MEDIUM as int
	var raw_difficulty: Variant = dict.get("difficulty")
	if _is_whole_number(raw_difficulty) and int(raw_difficulty) in PuzzleGen.Difficulty.values():
		difficulty = int(raw_difficulty)

	return {
		"solution": solution,
		"visible_mask": visible_mask,
		"target_sum": target_sum,
		"difficulty": difficulty,
	}


## Read a seed: a decimal string (typed, or in current saves) or a number
## (older saves). Returns -1 (random) for anything else, including a seed past
## 64 bits: int() would clamp it to another seed and log an engine error.
static func parse_seed(raw: Variant) -> int:
	if raw is String:
		var text: String = raw
		if not text.is_valid_int() or text.begins_with("-"):
			return -1
		var digits := text.lstrip("+0")
		if (
			digits.length() > MAX_SEED_TEXT.length()
			or digits.length() == MAX_SEED_TEXT.length() and digits > MAX_SEED_TEXT
		):
			return -1
		return int(text)
	if raw is int:
		return raw if raw >= 0 else -1
	if _is_whole_number(raw) and raw >= 0 and raw < 9223372036854775808.0:
		return int(raw)
	return -1


## Read a saved hint count: a whole number from 0 to GameState.MAX_COUNT.
## Anything else, including a missing count (saves from before hints), is 0.
static func parse_hint_count(raw: Variant) -> int:
	if _is_whole_number(raw) and raw >= 0 and raw <= GameState.MAX_COUNT:
		return int(raw)
	return 0


static func _is_whole_number(value: Variant) -> bool:
	if value is int:
		return true
	if value is float:
		var f: float = value
		return is_finite(f) and f == floorf(f)
	return false


func _setup_grid() -> void:
	# Pool cells: reuse existing, create only if needed
	var need_cells := 9 - cells.size()

	# Create missing cells (first run only)
	for i in need_cells:
		var cell := CellScene.instantiate()
		cell.value_changed.connect(_on_cell_value_changed)
		grid_container.add_child(cell)
		cell.input.focus_exited.connect(history.seal)
		cells.append(cell)

	# Reset all cells with new puzzle data
	for i in 9:
		var cell: Node = cells[i]
		cell.clear_highlight()
		cell.setup(i, current_puzzle.solution[i], not current_puzzle.visible_mask[i])
	history.clear()
	_snapshot_values()


func _snapshot_values() -> void:
	_last_values.clear()
	for cell in cells:
		_last_values.append(cell.get_value())


func _on_cell_value_changed(cell_index: int, new_value: int) -> void:
	if not _applying_history and cell_index < _last_values.size():
		history.record(cell_index, _last_values[cell_index], new_value)
	if cell_index < _last_values.size():
		_last_values[cell_index] = new_value
	_update_display()
	if not puzzle_completed:
		_save_current_session()


func _save_current_session() -> void:
	var current_grid: Array[int] = []
	for cell in cells:
		current_grid.append(cell.get_value())

	# The puzzle's difficulty, not the menu's: the menu picks the next game.
	var difficulty: int = current_puzzle.difficulty
	var elapsed := Time.get_ticks_msec() / 1000.0 - puzzle_start_time
	GameState.save_session(
		current_puzzle, current_grid, current_seed, difficulty, elapsed, hints_used
	)


func _update_display() -> void:
	var target: int = current_puzzle.target_sum
	target_label.text = tr(TR_TARGET_SUM) % target

	# Get current grid values
	var current_grid: Array[int] = []
	for cell in cells:
		current_grid.append(cell.get_value())

	# Calculate and display sums
	_update_sum_indicators(current_grid, target)

	# Validate and update status
	var all_filled := true
	for val in current_grid:
		if val == 0:
			all_filled = false
			break

	if all_filled:
		var validation: Dictionary = PuzzleGen.validate_solution(current_grid, target)
		if validation.valid:
			status_label.text = tr(TR_STATUS_CORRECT)
			status_label.add_theme_color_override(&"font_color", Color(0.2, 0.8, 0.3))
			if not puzzle_completed:
				puzzle_completed = true
				for cell in cells:
					cell.input.editable = false
				var elapsed := (Time.get_ticks_msec() / 1000.0) - puzzle_start_time
				var difficulty: int = current_puzzle.difficulty
				var previous_best := GameState.get_best_time(difficulty)
				var new_best := GameState.record_completion(difficulty, elapsed, hints_used)
				result_label.text = result_text(elapsed, previous_best, new_best, hints_used)
				refresh_stats()
		else:
			status_label.text = tr(TR_STATUS_WRONG)
			status_label.add_theme_color_override(&"font_color", Color(0.9, 0.4, 0.3))

		# Highlight cells based on validation
		_highlight_cells(validation)
	else:
		status_label.text = tr(TR_STATUS_FILL)
		status_label.remove_theme_color_override(&"font_color")
		for cell in cells:
			cell.clear_highlight()

	hint_btn.text = tr(TR_HINT_USED) % hints_used if hints_used > 0 else tr(TR_HINT)
	hint_btn.disabled = puzzle_completed
	undo_btn.disabled = puzzle_completed or not history.can_undo()
	redo_btn.disabled = puzzle_completed or not history.can_redo()
	result_label.visible = puzzle_completed


func _update_sum_indicators(grid: Array[int], target: int) -> void:
	# Row sums
	for row in 3:
		var sum := grid[row * 3] + grid[row * 3 + 1] + grid[row * 3 + 2]
		row_sums[row].text = "%s: %d" % [tr(TR_ROW) % (row + 1), sum]
		_color_sum_label(row_sums[row], sum, target)

	# Column sums
	for col in 3:
		var sum := grid[col] + grid[col + 3] + grid[col + 6]
		col_sums[col].text = "%s: %d" % [tr(TR_COL) % (col + 1), sum]
		_color_sum_label(col_sums[col], sum, target)

	# Diagonal sums
	var diag1 := grid[0] + grid[4] + grid[8]
	var diag2 := grid[2] + grid[4] + grid[6]
	diag_sums[0].text = "%s: %d" % [tr(TR_DIAG_MAIN), diag1]
	diag_sums[1].text = "%s: %d" % [tr(TR_DIAG_ANTI), diag2]
	_color_sum_label(diag_sums[0], diag1, target)
	_color_sum_label(diag_sums[1], diag2, target)


func _color_sum_label(lbl: Label, sum: int, target: int) -> void:
	if sum == target:
		lbl.add_theme_color_override("font_color", Color(0.2, 0.8, 0.3))
	elif sum > target:
		lbl.add_theme_color_override("font_color", Color(0.9, 0.4, 0.3))
	else:
		lbl.remove_theme_color_override("font_color")


func _highlight_cells(validation: Dictionary) -> void:
	# A valid square is correct even if it differs from the generated solution
	# (custom or resource puzzles may admit several answers).
	var solved: bool = validation.valid
	for cell in cells:
		if not cell.is_editable:
			continue
		var is_correct: bool = solved or cell.get_value() == cell.correct_value
		cell.set_highlight(is_correct)


func _on_new_game_pressed() -> void:
	_start_new_game()


## Fill or correct one cell (see PuzzleGenerator.find_hint) and move focus to it.
## Returns false, using no hint, if the puzzle is already solved.
func use_hint() -> bool:
	if puzzle_completed or current_puzzle.is_empty() or cells.size() != 9:
		return false
	var grid: Array[int] = []
	for cell in cells:
		grid.append(cell.get_value())
	var hint := PuzzleGen.find_hint(current_puzzle, grid)
	if hint.is_empty():
		return false
	hints_used = mini(hints_used + 1, GameState.MAX_COUNT)
	var cell: Node = cells[hint.index]
	# A hint is its own undo entry; undoing it keeps the hint counted.
	history.seal()
	# Saves the session, or records the completion if this solves the puzzle.
	cell.set_value(hint.value)
	history.seal()
	cell.input.grab_focus()
	return true


## Undo the last cell edit (or hint; the hint stays counted) and move focus to
## that cell. Returns false if there is nothing to undo or the puzzle is solved.
func undo() -> bool:
	return _apply_history(history.undo() if _can_edit() else {})


## Redo the last undone edit and move focus to that cell. Returns false if there
## is nothing to redo or the puzzle is solved.
func redo() -> bool:
	return _apply_history(history.redo() if _can_edit() else {})


func _can_edit() -> bool:
	return not puzzle_completed and not current_puzzle.is_empty() and cells.size() == 9


func _apply_history(change: Dictionary) -> bool:
	if change.is_empty():
		return false
	var cell: Node = cells[change.index]
	_applying_history = true
	# Saves the session. Undo and redo only return to boards already seen, and
	# a solved board ends the puzzle, so they never solve it.
	cell.set_value(change.value)
	_applying_history = false
	cell.input.grab_focus()
	# grab_focus may seal through focus_exited; seal anyway so the next typing
	# in this cell is its own entry.
	history.seal()
	return true


## Load a puzzle from a PuzzleConfig resource file.
func load_puzzle_from_resource(config: Resource) -> void:
	if not config or not config.is_valid():
		push_warning("Invalid PuzzleConfig resource")
		return

	puzzle_completed = false
	hints_used = 0
	puzzle_start_time = Time.get_ticks_msec() / 1000.0
	current_seed = -1
	current_puzzle = config.to_puzzle_dict()

	# Update difficulty selection to match
	for i in difficulty_option.item_count:
		if difficulty_option.get_item_id(i) == current_puzzle.difficulty:
			difficulty_option.select(i)
			break

	seed_input.text = ""
	GameState.record_attempt()
	_setup_grid()
	_update_display()
	if not puzzle_completed:
		_save_current_session()


func _notification(what: int) -> void:
	# Save the clock when the game goes to the background or loses focus too,
	# so a process killed there (no close request) keeps the time spent.
	if (
		what
		in [
			NOTIFICATION_WM_CLOSE_REQUEST,
			NOTIFICATION_APPLICATION_PAUSED,
			NOTIFICATION_APPLICATION_FOCUS_OUT,
		]
	):
		_save_progress()


## Save the in-progress puzzle (with its elapsed time) before leaving the game.
func _save_progress() -> void:
	if not puzzle_completed and not current_puzzle.is_empty() and cells.size() == 9:
		_save_current_session()


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		_save_progress()
		get_tree().quit()
	elif event.is_action_pressed("ui_redo", true) and _owns_undo_keys():
		redo()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_undo", true) and _owns_undo_keys():
		undo()
		get_viewport().set_input_as_handled()


## Undo keys go to the board unless another text field (the seed) has focus,
## which keeps its own undo.
func _owns_undo_keys() -> bool:
	var focused := get_viewport().gui_get_focus_owner()
	if focused is LineEdit:
		for cell in cells:
			if cell.input == focused:
				return true
		return false
	return true
