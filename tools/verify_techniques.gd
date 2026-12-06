extends Node
## Perk normalization P2's checks: the techniques
## (docs/superpowers/plans/2026-12-06-perk-normalization-p2.md).
##
## The technique baseline: every active perk used once by
## tools/technique_measure.gd, written before P2 moved `combat_data` into
## `technique`, compared ever after (as changed by
## tools/fixtures/technique_changes_p2.json).
##
##   godot --headless --path . tools/verify_techniques.tscn -- --write-baseline

const TechniqueMeasure = preload("res://tools/technique_measure.gd")
const BASELINE_PATH: String = "res://tools/fixtures/technique_baseline.json"
const CHANGES_PATH: String = "res://tools/fixtures/technique_changes_p2.json"

const EXPECTED_CHECKS: int = 1

var failures: int = 0
var checks_run: int = 0
var grid: CombatGrid


func _ready() -> void:
	grid = CombatGrid.new()
	add_child(grid)
	CombatManager.combat_grid = grid
	if "--write-baseline" in OS.get_cmdline_user_args():
		var entries: Dictionary = {}
		for id in TechniqueMeasure.technique_ids():
			entries[id] = TechniqueMeasure.measure(self, grid, id)
			await get_tree().process_frame
		var f := FileAccess.open(BASELINE_PATH, FileAccess.WRITE)
		f.store_string(JSON.stringify({"entries": entries}, "\t", true) + "\n")
		f.close()
		print("  wrote %s (%d techniques)" % [BASELINE_PATH, entries.size()])
		get_tree().quit(0)
		return

	await _check_techniques_match_baseline()

	if checks_run != EXPECTED_CHECKS:
		printerr("  FAIL: %d of %d checks completed — one aborted partway" % [checks_run, EXPECTED_CHECKS])
		failures += 1
	if failures > 0:
		printerr("VERIFY FAILED: %d problem(s)" % failures)
		get_tree().quit(1)
	else:
		print("VERIFY OK (%d checks)" % checks_run)
		get_tree().quit(0)


func _done() -> void:
	checks_run += 1


func _fail(message: String) -> void:
	printerr("  FAIL: ", message)
	failures += 1


func _changes() -> Dictionary:
	var out: Dictionary = {}
	if not FileAccess.file_exists(CHANGES_PATH):
		return out
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(CHANGES_PATH))
	for group in (parsed.get("groups", {}) if parsed is Dictionary else {}).values():
		for key in group.get("entries", {}):
			if not out.has(key):
				out[key] = {}
			out[key].merge(group["entries"][key], true)
	return out


func _check_techniques_match_baseline() -> void:
	var saved = JSON.parse_string(FileAccess.get_file_as_string(BASELINE_PATH))
	if typeof(saved) != TYPE_DICTIONARY:
		_fail("%s is missing; write it with -- --write-baseline" % BASELINE_PATH)
		_done()
		return
	var changes: Dictionary = _changes()
	var shown: int = 0
	var differing: int = 0
	var all_diffs: bool = "--all-diffs" in OS.get_cmdline_user_args()
	for id in TechniqueMeasure.technique_ids():
		var want: Dictionary = (saved.entries.get(id, {}) as Dictionary).duplicate(true)
		for path in changes.get(id, {}):
			if changes[id][path] == null:
				want.erase(path)
			else:
				want[path] = changes[id][path]
		var got: Dictionary = JSON.parse_string(JSON.stringify(TechniqueMeasure.measure(self, grid, id)))
		await get_tree().process_frame
		var keys: Dictionary = {}
		for k in want:
			keys[k] = true
		for k in got:
			keys[k] = true
		for k in keys:
			if str(want.get(k, "<none>")) != str(got.get(k, "<none>")):
				differing += 1
				if all_diffs or shown < 25:
					shown += 1
					_fail("%s: %s: wanted %s, got %s" % [id, k, want.get(k, "<none>"), got.get(k, "<none>")])
	if differing > shown:
		_fail("... and %d more technique differences (-- --all-diffs to see them)" % (differing - shown))
	_done()
