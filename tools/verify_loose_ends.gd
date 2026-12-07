extends Node
## Headless verification for the normalization loose ends (plan
## docs/superpowers/plans/2026-12-07-normalization-loose-ends.md).
##
## Run: godot --headless --path . tools/verify_loose_ends.tscn
## Write the before-snapshot (Task 1, once, on the old code):
##      godot --headless --path . tools/verify_loose_ends.tscn -- --write-baseline
##
## Exits non-zero if any check fails.

const LooseEndsMeasure = preload("res://tools/loose_ends_measure.gd")
const BASELINE_PATH: String = "res://tools/fixtures/loose_ends_baseline.json"
const EXPECTED_CHECKS: int = 1

var failures: int = 0
var checks_run: int = 0
var grid: CombatGrid


func _ready() -> void:
	grid = CombatGrid.new()
	add_child(grid)
	CombatManager.combat_grid = grid
	if "--write-baseline" in OS.get_cmdline_user_args():
		var snapshot: Dictionary = {
			"summons": LooseEndsMeasure.summons(self, grid),
			"encounters": LooseEndsMeasure.encounters(),
			"fight_words": LooseEndsMeasure.fight_words(),
			"rolls": LooseEndsMeasure.rolls(),
			"save_shifts": LooseEndsMeasure.save_shifts(),
		}
		var f := FileAccess.open(BASELINE_PATH, FileAccess.WRITE)
		f.store_string(JSON.stringify(snapshot, "\t", true) + "\n")
		f.close()
		print("  wrote %s (%d summons, %d encounters)" % [BASELINE_PATH,
			snapshot.summons.size(), snapshot.encounters.size()])
		get_tree().quit(0)
		return

	_check_baseline_present()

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


## The fixture every later check compares against.
func _baseline() -> Dictionary:
	if not FileAccess.file_exists(BASELINE_PATH):
		return {}
	return JSON.parse_string(FileAccess.get_file_as_string(BASELINE_PATH))


## Task 1: the before-snapshot exists and has every part.
func _check_baseline_present() -> void:
	var b: Dictionary = _baseline()
	if b.is_empty():
		_fail("no baseline at %s — run with -- --write-baseline on the old code" % BASELINE_PATH)
	else:
		for part in ["summons", "encounters", "fight_words", "rolls", "save_shifts"]:
			if (b.get(part, {}) as Dictionary).is_empty():
				_fail("the baseline has no %s" % part)
	_done()
