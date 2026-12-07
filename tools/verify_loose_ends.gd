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
const EXPECTED_CHECKS: int = 2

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
	_check_difficulty_ladder()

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


## Task 2: one ladder of six words for fights, event rolls and saves.
## Every fight in the data names a ladder word, the one the migration chose
## (tools/fixtures/difficulty_migration.json: the nearest to the fight's old
## tier x difficulty, ties harder); a fight's budget is realm base x band x
## that word; fixed and grouped encounters share their budget as their tier
## ranks did; roll and save numbers are the old ones under the new names.
const WORDS: Array[String] = ["trivial", "easy", "medium", "hard", "very_hard", "impossible"]
const MIGRATION_PATH: String = "res://tools/fixtures/difficulty_migration.json"

func _check_difficulty_ladder() -> void:
	var b: Dictionary = _baseline()
	if not ClassDB.class_exists("Difficulty") and not _script_class_exists("Difficulty"):
		_fail("there is no Difficulty class")
		_done()
		return
	var ladder = load("res://scripts/combat/difficulty.gd")
	if ladder.WORDS != WORDS:
		_fail("Difficulty.WORDS is %s, not %s" % [str(ladder.WORDS), str(WORDS)])
	# Fight words in data, and the migration's choice for each.
	var report: Dictionary = {}
	if FileAccess.file_exists(MIGRATION_PATH):
		report = JSON.parse_string(FileAccess.get_file_as_string(MIGRATION_PATH))
	if report.get("fights", []).is_empty():
		_fail("no migration report at %s" % MIGRATION_PATH)
	var mults: Dictionary = {}
	for w in WORDS:
		mults[w] = float(EnemySystem.budgets.get("difficulty", {}).get(w, {}).get("xp_multiplier", -1.0))
	if mults.values().has(-1.0):
		_fail("encounter_budgets.json difficulty does not name all six words: %s" % str(mults))
	for row in report.get("fights", []):
		var old: float = float(row.get("old_mult", 0.0))
		# The nearest word; on a tie the harder (WORDS ascends).
		var best: String = ""
		for w in WORDS:
			if best == "" or absf(mults[w] - old) <= absf(mults[best] - old) + 0.0001:
				best = w
		if str(row.get("new", "")) != best:
			_fail("%s: migrated to %s, nearest to %.2f is %s" % [row.get("where", "?"), row.get("new", "?"), old, best])
	for where in _fight_words_in_data():
		if not str(_fight_words_in_data()[where]) in WORDS:
			_fail("%s: fight difficulty '%s' is not a ladder word" % [where, _fight_words_in_data()[where]])
	# Budget: realm base x band x word, no tier.
	if EnemySystem.budgets.has("tier_multipliers") or EnemySystem.budgets.has("difficulty_aliases"):
		_fail("encounter_budgets.json still has tier_multipliers or difficulty_aliases")
	for eid in ["demon_patrol"]:
		var r: Dictionary = EnemySystem.resolve_party_budget(eid, "hell", "hard")
		var want: int = int(round(200.0 * float(mults["hard"]) * EnemySystem._band_multiplier(str(r.get("band", "common")))))
		if int(r.get("xp", -1)) != want:
			_fail("%s hard in hell: budget %d, want %d (realm x band x word)" % [eid, int(r.get("xp", -1)), want])
	# Shares: fixed and grouped encounters keep the old shares.
	for eid in b.get("encounters", {}):
		var was: Array = b.encounters[eid].get("shares", [])
		if was.is_empty():
			continue
		var t: Dictionary = EnemySystem.encounters.get(eid, {})
		var now: Array = []
		for entry in t.get("enemies", []) if t.get("fixed", false) else t.get("groups", []):
			now.append(int(entry.get("share", 1)))
		var old_shares: Array = was.map(func(x): return int(x.share))
		if now != old_shares:
			_fail("%s: shares %s, were %s" % [eid, str(now), str(old_shares)])
		if t.has("tier"):
			_fail("%s still names a tier" % eid)
	# Rolls and saves: the old numbers under the new words.
	var rolls_was: Dictionary = b.get("rolls", {})
	for old in rolls_was:
		var w: String = ladder.from_old(str(old))
		if EventManager._resolve_roll_dc(w, 10) != int(rolls_was[old]):
			_fail("roll %s -> %s: DC %d, was %d" % [old, w, EventManager._resolve_roll_dc(w, 10), int(rolls_was[old])])
	var saves_was: Dictionary = b.get("save_shifts", {})
	for old in saves_was:
		var w2: String = ladder.from_old(str(old))
		if int(ladder.SAVE_SHIFT.get(w2, -99)) != int(saves_was[old]):
			_fail("save %s -> %s: shift %d, was %d" % [old, w2, int(ladder.SAVE_SHIFT.get(w2, -99)), int(saves_was[old])])
	if ladder.from_old("difficult") != "hard" or ladder.from_old("brutal") != "very_hard" \
			or ladder.from_old("boss") != "impossible" or ladder.from_old("medium") != "medium":
		_fail("Difficulty.from_old maps the old words wrongly")
	# An old save's mob with an old word still starts its fight.
	if EnemySystem.generate_encounter("demon_patrol", "", "hell", ladder.from_old("normal")).is_empty():
		_fail("an old save's 'normal' fight builds no enemies")
	_done()


func _script_class_exists(name: String) -> bool:
	for c in ProjectSettings.get_global_class_list():
		if str(c.get("class", "")) == name:
			return true
	return false


## Every fight difficulty word in the data: event outcomes and map mob
## templates that name an `enemy_group`.
func _fight_words_in_data() -> Dictionary:
	var out: Dictionary = {}
	var files: Array[String] = []
	for dir in ["res://resources/data/events", "res://resources/data/map_configs"]:
		for f in DirAccess.get_files_at(dir):
			if f.ends_with(".json"):
				files.append(dir + "/" + f)
	for path in files:
		_walk_fights(JSON.parse_string(FileAccess.get_file_as_string(path)), path, out)
	return out


func _walk_fights(x, where: String, out: Dictionary) -> void:
	if x is Dictionary:
		if x.has("enemy_group") and x.has("difficulty"):
			out["%s:%s" % [where, str(x.enemy_group)] + ":" + str(out.size())] = x.difficulty
		for k in x:
			_walk_fights(x[k], where, out)
	elif x is Array:
		for v in x:
			_walk_fights(v, where, out)
