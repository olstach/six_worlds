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
const EXPECTED_CHECKS: int = 3

var failures: int = 0
var checks_run: int = 0
var grid: CombatGrid


func _ready() -> void:
	grid = CombatGrid.new()
	add_child(grid)
	CombatManager.combat_grid = grid
	if "--summon-balance" in OS.get_cmdline_user_args():
		var was: Dictionary = _baseline().get("summons", {})
		var now: Dictionary = LooseEndsMeasure.summons(self, grid)
		for id in now:
			var w: Dictionary = was.get(id, {})
			print("BAL %s | L%d | HP %d -> %d | dmg %d -> %d" % [id, int(w.get("level", 0)),
				int(w.get("max_hp", 0)), int(now[id].get("max_hp", 0)), int(w.get("damage", 0)), int(now[id].get("damage", 0))])
		get_tree().quit(0)
		return
	if "--fit-summons" in OS.get_cmdline_user_args():
		LooseEndsMeasure.fit_level_base(self, grid, _baseline())
		get_tree().quit(0)
		return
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
	_check_summons_are_built()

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


## Task 3: a summon is built like an enemy — a sheet derived by
## update_derived_stats from a budget of level_base[level] x (1 + bonus/100)
## x budget_pct/100 x (1 + stat.summon_budget_pct/100); objects have no
## skills and do nothing on their turn; each level's summons come out near
## their old HP and damage on average.
func _check_summons_are_built() -> void:
	if not CombatManager.has_method("summon_budget") or not EnemySystem.has_method("build_summon"):
		_fail("there is no CombatManager.summon_budget or EnemySystem.build_summon")
		_done()
		return
	var caster: CombatUnit = LooseEndsMeasure._caster(self, grid)
	var bases: Array = EnemySystem.budgets.get("summons", {}).get("level_base", [])
	if bases.size() < 10:
		_fail("encounter_budgets.json summons.level_base has no levels 1-9: %s" % str(bases))
		_done()
		return
	# The summoner's own summon_budget_pct: its Summoning skill's row (no holds here).
	var sbp: float = float(caster.character_data.get("derived", {}).get("summon_budget_pct", 0.0))
	if CombatManager.summon_budget(caster, 9, 50) <= CombatManager.summon_budget(caster, 1, 50):
		_fail("a level-9 summon's budget is not above a level-1's")
	for b in [20, 40]:
		var want: int = int(round(float(bases[3]) * (1.0 + b / 100.0) * (1.0 + sbp / 100.0)))
		if CombatManager.summon_budget(caster, 3, b) != want:
			_fail("summon_budget(level 3, bonus %d) = %d, want %d" % [b, CombatManager.summon_budget(caster, 3, b), want])
	if CombatManager.summon_budget(caster, 3, 40, 50.0) != int(round(float(bases[3]) * 1.4 * 0.5 * (1.0 + sbp / 100.0))):
		_fail("budget_pct 50 does not halve the budget")
	# Every template spawns as a built sheet that belongs to its summoner.
	var templates: Dictionary = CombatManager._summon_templates
	for id in templates:
		if str(id).begins_with("_"):
			continue
		var made: Dictionary = CombatManager._spawn_summoned_unit(caster, str(id), Vector2i(12, 10), 3, 40)
		if not made.get("success", false):
			_fail("%s did not spawn: %s" % [id, made.get("reason", "?")])
			continue
		var u: CombatUnit = made["unit"]
		var data: Dictionary = u.character_data
		if not data.has("attributes") or not data.has("skills"):
			_fail("%s has no sheet (attributes, skills)" % id)
		elif u.summoner_id != caster.get_instance_id():
			_fail("%s does not name its summoner" % id)
		elif bool(templates[id].get("fixed_hp", 0)) == false \
				and int(data.get("derived", {}).get("max_hp", -1)) != u.max_hp:
			_fail("%s: derived max_hp %d is not the unit's %d" % [id, int(data.get("derived", {}).get("max_hp", -1)), u.max_hp])
		if str(templates[id].get("ai_template", "")) == "inert":
			var levels: int = 0
			for sk in data.get("skills", {}).values():
				levels += int(sk)
			if levels != 0 or str(data.get("ai", {}).get("template", "")) != "inert":
				_fail("object %s has %d skill levels / AI %s" % [id, levels, data.get("ai", {}).get("template", "")])
		LooseEndsMeasure._remove(u, grid)
	# A hold on a summon's attribute moves its derived stats, as anyone's.
	var zombie: Dictionary = CombatManager._spawn_summoned_unit(caster, "Zombie", Vector2i(12, 10), 3, 40)
	if zombie.get("success", false):
		var z: CombatUnit = zombie["unit"]
		var hp_before: int = z.max_hp
		ValuePaths.add_hold(z, "attribute.constitution", "fortify", 10.0, "test")
		ValuePaths.refresh_character(z)
		if z.max_hp <= hp_before:
			_fail("a Constitution hold on a summon left its max HP at %d" % z.max_hp)
		LooseEndsMeasure._remove(z, grid)
	# A summon outside a spell (a status trigger) at its own level 3: the
	# budget is level_base[3] x (1 + its owner's spellpower/100).
	var ctx := EffectContext.new()
	ctx.caster = caster
	ctx.container_kind = "status"
	ctx.target_pos = Vector2i(12, 10)
	var out: Array = EffectResolver.resolve([{"op": "summon", "as": "Zombie", "level": 3}], ctx)
	var spawned: Array = out[0].get("detail", {}).get("spawned", []) if not out.is_empty() else []
	if spawned.is_empty() or not spawned[0].get("success", false):
		_fail("a status's level-3 summon spawned nothing: %s" % str(out))
	else:
		var su: CombatUnit = spawned[0]["unit"]
		var want_b: int = CombatManager.summon_budget(caster, 3, CombatManager._calculate_spell_bonus(caster, {}))
		if int(su.get_meta("summon_budget", -1)) != want_b:
			_fail("a status's level-3 summon was built from %d, want %d" % [int(su.get_meta("summon_budget", -1)), want_b])
		LooseEndsMeasure._remove(su, grid)
	LooseEndsMeasure._remove(caster, grid)
	# Each level's summons, on average, near their old HP and damage.
	var was: Dictionary = _baseline().get("summons", {})
	var now: Dictionary = LooseEndsMeasure.summons(self, grid)
	var by_level: Dictionary = {}
	for id in was:
		var w: Dictionary = was[id]
		if int(w.get("level", 0)) <= 0 or not now.has(id) or now[id].has("failed") \
				or str(templates.get(id, {}).get("ai_template", "")) == "inert":
			continue
		var row: Array = by_level.get(int(w.level), [0.0, 0.0, 0.0, 0.0, 0])
		row[0] += float(w.max_hp); row[1] += float(w.damage)
		row[2] += float(now[id].max_hp); row[3] += float(now[id].damage); row[4] += 1
		by_level[int(w.level)] = row
	for lv in by_level:
		var r: Array = by_level[lv]
		for pair in [[0, 2, "max HP"], [1, 3, "damage"]]:
			var old_mean: float = r[pair[0]] / r[4]
			var new_mean: float = r[pair[1]] / r[4]
			if absf(new_mean - old_mean) > 0.25 * old_mean:
				_fail("level %d summons' mean %s %.0f, was %.0f (more than 25%% off)" % [lv, pair[2], new_mean, old_mean])
	_done()
