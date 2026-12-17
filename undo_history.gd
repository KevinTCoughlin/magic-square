extends RefCounted

## Undo and redo for cell edits. Each entry is one cell's change from a value
## to another (0 is empty). Typing into the same cell (such as "1" then "12")
## makes one entry until seal() is called, which the game does when focus
## leaves the cell and around a hint. Undo and redo seal it too, even with
## nothing to undo or redo. Recording a new change drops the redo entries.
## Holds at most MAX_ENTRIES (the oldest go first).

const MAX_ENTRIES := 500

var _undo: Array[Dictionary] = []
var _redo: Array[Dictionary] = []
var _sealed := true


## Record that cell 'index' changed from 'before' to 'after'.
func record(index: int, before: int, after: int) -> void:
	if before == after:
		return
	_redo.clear()
	if not _sealed and not _undo.is_empty() and _undo.back().index == index:
		var top: Dictionary = _undo.back()
		top.after = after
		# Typing back to where the cell started undoes nothing: drop it.
		if top.before == top.after:
			_undo.pop_back()
			_sealed = true
		return
	_undo.append({"index": index, "before": before, "after": after})
	if _undo.size() > MAX_ENTRIES:
		_undo.pop_front()
	_sealed = false


## End the current entry: the next change starts a new one, even in the same cell.
func seal() -> void:
	_sealed = true


## The change to apply to undo the last entry, as {"index", "value"}, or {}.
func undo() -> Dictionary:
	_sealed = true
	if _undo.is_empty():
		return {}
	var entry: Dictionary = _undo.pop_back()
	_redo.append(entry)
	return {"index": entry.index, "value": entry.before}


## The change to apply to redo the last undone entry, as {"index", "value"}, or {}.
func redo() -> Dictionary:
	_sealed = true
	if _redo.is_empty():
		return {}
	var entry: Dictionary = _redo.pop_back()
	_undo.append(entry)
	return {"index": entry.index, "value": entry.after}


func can_undo() -> bool:
	return not _undo.is_empty()


func can_redo() -> bool:
	return not _redo.is_empty()


func clear() -> void:
	_undo.clear()
	_redo.clear()
	_sealed = true
