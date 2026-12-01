extends Node
## Perk normalization's checks (docs/superpowers/plans/2026-12-01-perk-normalization-p1.md).
##
## The perk baseline: every perk measured by tools/perk_measure.gd (what owning
## it changes in a fixed set of probes), written once before P1 moved the
## hard-coded perk checks into data, compared ever after, as changed by
## tools/fixtures/perk_changes_p1.json.
##
##   godot --headless --path . tools/verify_perks.tscn -- --write-baseline
##   godot --headless --path . tools/verify_perks.tscn -- --all-diffs

const PerkMeasure = preload("res://tools/perk_measure.gd")
const SpellMeasure = preload("res://tools/spell_measure.gd")
const BASELINE_PATH: String = "res://tools/fixtures/perk_baseline.json"
const CHANGES_PATH: String = "res://tools/fixtures/perk_changes_p1.json"

const EXPECTED_CHECKS: int = 1

var failures: int = 0
var checks_run: int = 0
var grid: CombatGrid


func _ready() -> void:
	seed(20261201)
	grid = CombatGrid.new()
	add_child(grid)
	CombatManager.combat_grid = grid

	if "--write-baseline" in OS.get_cmdline_user_args():
		await _write_baseline()
		get_tree().quit(0)
		return

	# Last, on purpose: it seeds the RNG before every measurement.
	await _check_perks_match_baseline()

	if checks_run != EXPECTED_CHECKS:
		printerr("  FAIL: %d of %d checks completed — one aborted partway, "
			% [checks_run, EXPECTED_CHECKS] + "so its assertions never ran")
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


func _write_baseline() -> void:
	var entries: Dictionary = {}
	var empty: Array[String] = []
	for id in PerkMeasure.perk_ids():
		var trace: Dictionary = PerkMeasure.measure(self, grid, id)
		# A frame for the freed units of this perk's fields to go.
		await get_tree().process_frame
		if trace.is_empty():
			empty.append(id)
		else:
			entries[id] = trace
	var f := FileAccess.open(BASELINE_PATH, FileAccess.WRITE)
	f.store_string(JSON.stringify({"entries": entries, "empty": empty}, "\t", true) + "\n")
	f.close()
	print("  wrote %s (%d perks with a trace, %d with none)" % [BASELINE_PATH, entries.size(), empty.size()])


## Every {path: value} change of perk_changes_p1.json, by perk.
func _changes() -> Dictionary:
	var out: Dictionary = {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CHANGES_PATH)) \
		if FileAccess.file_exists(CHANGES_PATH) else {}
	for group in (parsed.get("groups", {}) if parsed is Dictionary else {}).values():
		for key in group.get("entries", {}):
			if not out.has(key):
				out[key] = {}
			out[key].merge(group["entries"][key], true)
	return out


func _check_perks_match_baseline() -> void:
	var saved = JSON.parse_string(FileAccess.get_file_as_string(BASELINE_PATH))
	if typeof(saved) != TYPE_DICTIONARY:
		_fail("%s is missing; write it with -- --write-baseline" % BASELINE_PATH)
		_done()
		return
	var changes: Dictionary = _changes()
	var all_diffs: bool = "--all-diffs" in OS.get_cmdline_user_args()
	var shown: int = 0
	var differing: int = 0
	# The perks the baseline traced, and any a change names: a perk with no
	# trace has nothing here to compare (its checks are hand-written ones),
	# and measuring all 605 would take minutes.
	var ids: Array = (saved.entries as Dictionary).keys()
	for id in changes:
		if not id in ids:
			ids.append(id)
	ids.sort()
	for id in ids:
		var want: Dictionary = (saved.entries.get(id, {}) as Dictionary).duplicate(true)
		for path in changes.get(id, {}):
			if changes[id][path] == null:
				want.erase(path)
			else:
				want[path] = changes[id][path]
		# Through JSON, as the baseline went: its numbers are all floats.
		var got: Dictionary = JSON.parse_string(JSON.stringify(PerkMeasure.measure(self, grid, id)))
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
		_fail("... and %d more perk differences (pass -- --all-diffs to see them)" % (differing - shown))
	_done()
