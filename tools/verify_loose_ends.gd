extends Node
## Headless verification for the normalization loose ends (plan
## docs/superpowers/plans/2026-12-07-normalization-loose-ends.md).
##
## Run: godot --headless --path . tools/verify_loose_ends.tscn
## Write the before-snapshot (Task 1, once, on the old code):
##      godot --headless --path . tools/verify_loose_ends.tscn -- --write-baseline
##   (-- --write-camp-baseline: the camp activities alone, tools/fixtures/camp_baseline.json)
##
## Exits non-zero if any check fails.

const ItemMeasure = preload("res://tools/item_measure.gd")
const CampMeasure = preload("res://tools/camp_measure.gd")
const CAMP_BASELINE_PATH: String = "res://tools/fixtures/camp_baseline.json"
const LooseEndsMeasure = preload("res://tools/loose_ends_measure.gd")
const BASELINE_PATH: String = "res://tools/fixtures/loose_ends_baseline.json"
const EXPECTED_CHECKS: int = 7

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
	if "--write-reference-enemy" in OS.get_cmdline_user_args():
		# The status baseline's reference enemy, kept (StatusMeasure.ENEMY_FIXTURE).
		var ef := FileAccess.open(LooseEndsMeasure.StatusMeasure.ENEMY_FIXTURE, FileAccess.WRITE)
		ef.store_string(JSON.stringify(LooseEndsMeasure.StatusMeasure.capture_enemy(), "\t", true) + "\n")
		ef.close()
		print("  wrote %s" % LooseEndsMeasure.StatusMeasure.ENEMY_FIXTURE)
		get_tree().quit(0)
		return
	if "--write-camp-baseline" in OS.get_cmdline_user_args():
		# Task 6: what every camp activity did before it became data.
		var camp: Dictionary = CampMeasure.camp()
		var cf := FileAccess.open(CAMP_BASELINE_PATH, FileAccess.WRITE)
		cf.store_string(JSON.stringify({"activities": camp, "table": CampMeasure.table()}, "\t", true) + "\n")
		cf.close()
		print("  wrote %s (%d entries)" % [CAMP_BASELINE_PATH, camp.size()])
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
	_check_summons_follow_summoner()
	_check_summon_rewards()
	_check_item_specials()
	_check_camp_activities()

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


## Task 4: a summoner's `summons.` holds reach every summon it owns, live, and
## no one else's; a hold placed or released after the summon came works too.
func _check_summons_follow_summoner() -> void:
	var caster: CombatUnit = LooseEndsMeasure._caster(self, grid)
	var other: CombatUnit = LooseEndsMeasure._caster(self, grid)
	LooseEndsMeasure.StatusMeasure._place(other, grid, Vector2i(3, 3))
	var mine: CombatUnit = CombatManager._spawn_summoned_unit(caster, "Zombie", Vector2i(12, 10), 3, 40).get("unit")
	var theirs: CombatUnit = CombatManager._spawn_summoned_unit(other, "Zombie", Vector2i(4, 3), 3, 40).get("unit")
	if mine == null or theirs == null:
		_fail("the summons for the summoner check were not made")
		_done()
		return
	var mine_hp: int = mine.max_hp
	var theirs_hp: int = theirs.max_hp
	var own_hp: int = caster.max_hp
	var mine_str: int = CharacterSystem.get_effective_attribute(mine.character_data, "strength")
	ValuePaths.add_hold(caster, "summons.stat.max_hp", "fortify", 10.0, "loose_test")
	ValuePaths.add_hold(caster, "summons.attribute.strength", "fortify", 3.0, "loose_test")
	if mine.max_hp != mine_hp + 10:
		_fail("a summons.stat.max_hp +10 hold left my summon at %d HP (was %d)" % [mine.max_hp, mine_hp])
	if theirs.max_hp != theirs_hp:
		_fail("another summoner's summon moved to %d HP (was %d)" % [theirs.max_hp, theirs_hp])
	if caster.max_hp != own_hp:
		_fail("the summoner's own max HP moved (%d -> %d)" % [own_hp, caster.max_hp])
	if CharacterSystem.get_effective_attribute(mine.character_data, "strength") != mine_str + 3:
		_fail("a summons.attribute.strength +3 hold left my summon's Strength at %d (was %d)"
			% [CharacterSystem.get_effective_attribute(mine.character_data, "strength"), mine_str])
	var later: CombatUnit = CombatManager._spawn_summoned_unit(caster, "Zombie", Vector2i(13, 10), 3, 40).get("unit")
	if later != null and later.max_hp != mine_hp + 10:
		_fail("a summon made while the hold stands has %d HP, want %d" % [later.max_hp, mine_hp + 10])
	ValuePaths.release(caster, "loose_test")
	if mine.max_hp != mine_hp or CharacterSystem.get_effective_attribute(mine.character_data, "strength") != mine_str:
		_fail("releasing the summons. holds left my summon at %d HP, Strength %d" % [mine.max_hp,
			CharacterSystem.get_effective_attribute(mine.character_data, "strength")])
	var words: PackedStringArray = TooltipText.describe_effects([{"op": "modify",
		"value": "summons.stat.max_hp", "mode": "fortify", "amount": 10}])
	if words.is_empty() or words[0].find("your summons: +10 max HP") == -1:
		_fail("the tooltip says %s for summons.stat.max_hp +10" % str(words))
	for u in [mine, theirs, later, caster, other]:
		if u != null:
			LooseEndsMeasure._remove(u, grid)
	_done()


## Task 4: an enemy's summon pays half its XP, no gold (end of fight or a
## kill's on_kill gold), and drops nothing.
func _check_summon_rewards() -> void:
	var boss: CombatUnit = LooseEndsMeasure._caster(self, grid)
	boss.team = CombatManager.Team.ENEMY
	boss.character_data["xp_earned"] = 400
	var pet: CombatUnit = CombatManager._spawn_summoned_unit(boss, "Zombie", Vector2i(12, 10), 3, 40).get("unit")
	if pet == null:
		_fail("the enemy summon for the reward check was not made")
		_done()
		return
	pet.character_data["xp_earned"] = 300
	pet.combat_inventory = [{"item_id": "iron_sword", "quantity": 1}]
	boss.combat_inventory = []
	var saved_units: Array = CombatManager.all_units.duplicate()
	CombatManager.all_units = [boss, pet]
	var r: Dictionary = CombatManager._calculate_combat_rewards()
	if int(r.get("enemy_party_xp", -1)) != 400 + 150:
		_fail("an enemy party of 400 XP and a 300-XP summon counted %d XP, want 550" % int(r.get("enemy_party_xp", -1)))
	if int(r.get("gold_worth_xp", -1)) != 400:
		_fail("the gold was worked from %d XP, want 400 (no summon)" % int(r.get("gold_worth_xp", -1)))
	if "iron_sword" in r.get("items", []):
		_fail("the summon's carried sword dropped as loot")
	# Review fix: one summoner's summons together pay at most what it is
	# worth (a spawner calling imps every other turn is not an XP well).
	var more: Array = []
	for i in 2:
		var extra: CombatUnit = CombatManager._spawn_summoned_unit(boss, "Zombie", Vector2i(12, 11 + i), 3, 40).get("unit")
		if extra != null:
			extra.character_data["xp_earned"] = 300
			more.append(extra)
	CombatManager.all_units = [boss, pet]
	CombatManager.all_units.append_array(more)
	r = CombatManager._calculate_combat_rewards()
	if more.size() != 2 or int(r.get("enemy_party_xp", -1)) != 400 + 400:
		_fail("three 300-XP summons of a 400-XP summoner counted %d XP, want 800 (capped)" % int(r.get("enemy_party_xp", -1)))
	# Review fix: a summon feels pressure with its own side. The enemy's
	# summon witnesses its summoner, never the player's summon.
	var ally: CombatUnit = LooseEndsMeasure._caster(self, grid)
	LooseEndsMeasure.StatusMeasure._place(ally, grid, Vector2i(2, 2))
	var ally_pet: CombatUnit = CombatManager._spawn_summoned_unit(ally, "Zombie", Vector2i(2, 3), 3, 40).get("unit")
	CombatManager.all_units = [boss, pet, ally, ally_pet]
	var was_active: bool = CombatManager.combat_active
	CombatManager.combat_active = true
	var seen: Array = PsychologySystem._witnesses_of(pet.character_data)
	if not seen.any(func(c): return is_same(c, boss.character_data)):
		_fail("an enemy summon does not witness its own summoner")
	if ally_pet != null and seen.any(func(c): return is_same(c, ally_pet.character_data)):
		_fail("an enemy summon witnesses the player's summon")
	if ally_pet != null:
		var mine_seen: Array = PsychologySystem._witnesses_of(ally_pet.character_data)
		if seen.is_empty() or mine_seen.any(func(c): return is_same(c, pet.character_data) or is_same(c, boss.character_data)):
			_fail("the player's summon witnesses the enemy side")
	CombatManager.combat_active = was_active
	CombatManager.all_units = saved_units
	for u in more + [ally_pet, ally]:
		if u != null:
			LooseEndsMeasure._remove(u, grid)
	var killer: CombatUnit = LooseEndsMeasure._caster(self, grid)
	var gold_before: int = GameState.gold
	CombatManager._grant_kill_reward(killer, pet, {"gold": {"flat": 10, "pct_of_xp_worth": 50}},
		{"effects_applied": []})
	if GameState.gold != gold_before:
		_fail("killing a summon paid %d gold" % (GameState.gold - gold_before))
	for u in [pet, boss, killer]:
		LooseEndsMeasure._remove(u, grid)
	_done()


## Task 5: the item special cases are vocabulary. A Damaru's rhythm (three
## spells, then the next costs 40% less and spends it; a failed cast adds
## nothing), an Urumi's sweep (a cleave), a Chakram's pass-through (a
## pierce), obsidian's wear (its material) and a gilding (a tooltip line).
const OLD_ITEM_KEYS: Array[String] = ["special_mechanic", "special_attack", "pass_through",
	"retrievable", "charge_max", "charge_discount", "fragile", "sweep_accuracy_penalty"]

func _check_item_specials() -> void:
	for id in ItemSystem._item_database:
		var item: Dictionary = ItemSystem._item_database[id]
		for key in OLD_ITEM_KEYS:
			if item.has(key):
				_fail("item %s still carries %s" % [id, key])
	# The Damaru.
	var caster: CombatUnit = LooseEndsMeasure._caster(self, grid)
	var foe: CombatUnit = LooseEndsMeasure._caster(self, grid)
	foe.team = CombatManager.Team.ENEMY
	LooseEndsMeasure.StatusMeasure._place(foe, grid, Vector2i(13, 10))
	foe.max_hp = 100000
	foe.current_hp = 100000
	caster.character_data["skills"] = {"fire_magic": 5}
	ItemSystem._set_equipped_item(caster.character_data, "weapon_off", "plain_copper_damaru")
	CombatManager.prepare_unit_for_combat(caster)
	var costs: Array[int] = []
	for i in 5:
		caster.max_mana = 5000
		caster.current_mana = 5000
		caster.actions_remaining = 2
		CombatManager.turn_order = [caster]
		CombatManager.current_unit_index = 0
		var r: Dictionary = CombatManager.cast_spell(caster, "firebolt", foe.grid_position)
		if not r.get("success", false):
			_fail("the Damaru test's firebolt %d failed: %s" % [i + 1, r.get("reason", "")])
		costs.append(5000 - caster.current_mana)
	if costs.size() == 5:
		if costs[3] != int(costs[0] * 0.6) or costs[1] != costs[0] or costs[2] != costs[0] or costs[4] != costs[0]:
			_fail("a Damaru's five casts cost %s; want the fourth 40%% off and the rest full" % str(costs))
	# A cast that fails (no mana) beats no rhythm.
	CombatManager._remove_status_by_name(caster, "Damaru_Rhythm")
	caster.current_mana = 0
	caster.actions_remaining = 2
	CombatManager.turn_order = [caster]
	CombatManager.cast_spell(caster, "firebolt", foe.grid_position)
	if caster.has_status("Damaru_Rhythm"):
		_fail("a failed cast added a Damaru rhythm stack")
	CombatManager.turn_order = []
	ItemSystem._set_equipped_item(caster.character_data, "weapon_off", "")
	# The Urumi: a blow on one sweeps into its neighbour.
	ItemSystem._set_equipped_item(caster.character_data, "weapon_main", "steel_urumi")
	CombatManager.prepare_unit_for_combat(caster)
	ValuePaths.add_hold(caster, "stat.accuracy", "fortify", 500.0, "loose_test")
	LooseEndsMeasure.StatusMeasure._place(foe, grid, Vector2i(11, 10))
	var side: CombatUnit = LooseEndsMeasure._caster(self, grid)
	side.team = CombatManager.Team.ENEMY
	LooseEndsMeasure.StatusMeasure._place(side, grid, Vector2i(11, 11))
	side.max_hp = 100000
	side.current_hp = 100000
	ItemMeasure._strike(caster, foe)
	if side.current_hp >= 100000:
		_fail("an Urumi blow on one foe did not sweep into the foe beside it")
	# The Chakram: a throw passes through into the one behind.
	ItemSystem._set_equipped_item(caster.character_data, "weapon_main", "iron_chakram")
	CombatManager.prepare_unit_for_combat(caster)
	ValuePaths.add_hold(caster, "stat.accuracy", "fortify", 500.0, "loose_test")
	LooseEndsMeasure.StatusMeasure._place(foe, grid, Vector2i(12, 10))
	LooseEndsMeasure.StatusMeasure._place(side, grid, Vector2i(13, 10))
	side.current_hp = 100000
	ItemMeasure._strike(caster, foe)
	if side.current_hp >= 100000:
		_fail("a Chakram throw did not pass through into the foe behind")
	# Obsidian wears faster than steel by its material alone.
	if ItemSystem.get_item_fragility({"material": "obsidian"}) < 2.0 * ItemSystem.get_item_fragility({"material": "steel"}):
		_fail("obsidian does not wear at least twice as fast as steel")
	# A gilding is said.
	if ItemSystem.adornment_words(ItemSystem.get_item("earth_charm_unique")).find("gold") == -1:
		_fail("a gold-gilded charm's adornment is not named")
	for u in [caster, foe, side]:
		LooseEndsMeasure._remove(u, grid)
	_done()


## Task 6: camp activities are data. The JSON keeps the old table's 27
## activities with the same requirements and costs; each one, run on the
## fixed party with the fixed seed, changes what it changed before
## (tools/fixtures/camp_baseline.json); one with nothing to work on refuses
## and spends nothing; camp_system.gd has no `_exec_` bodies left.
const CAMP_DATA_PATH: String = "res://resources/data/camp_activities.json"

func _check_camp_activities() -> void:
	var baseline: Variant = JSON.parse_string(FileAccess.get_file_as_string(CAMP_BASELINE_PATH))
	if not baseline is Dictionary:
		_fail("no camp baseline (%s)" % CAMP_BASELINE_PATH)
		_done()
		return
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(CAMP_DATA_PATH))
	if not data is Dictionary:
		_fail("%s is missing" % CAMP_DATA_PATH)
	else:
		var by_id: Dictionary = {}
		for a in data.get("activities", []):
			by_id[str(a.get("id", ""))] = a
		for id in baseline["table"]:
			if not by_id.has(id):
				_fail("camp activity %s is not in %s" % [id, CAMP_DATA_PATH])
				continue
			for key in baseline["table"][id]:
				if JSON.stringify(by_id[id].get(key)) != JSON.stringify(baseline["table"][id][key]):
					_fail("camp activity %s: %s is %s, was %s" % [id, key,
						JSON.stringify(by_id[id].get(key)), JSON.stringify(baseline["table"][id][key])])
			if not by_id[id].has("effects"):
				_fail("camp activity %s has no effects" % id)
	if FileAccess.get_file_as_string("res://scripts/autoload/camp_system.gd").find("func _exec_") != -1:
		_fail("camp_system.gd still has _exec_ bodies")
	# Every outcome as before.
	var i: int = 0
	for activity in CampSystem.all_activities():
		var id: String = str(activity.get("id", ""))
		i += 1
		var runs: Array = [[id, false]]
		if id in CampMeasure.ENHANCED:
			runs.append([id + "|enhanced", true])
		for run in runs:
			var want: Dictionary = baseline["activities"].get(run[0], {})
			var got: Dictionary = CampMeasure.run(id, run[1], 4242 + i)
			# A stub is refused and touches nothing (Craft Item: its items do
			# not exist; the old code spent scrap for nothing).
			if bool(CampSystem.get_activity(id).get("stub", false)):
				if bool(got.ok) or not (got.changes as Dictionary).is_empty():
					_fail("camp %s is a stub but ran (%s, %s)" % [run[0], got.ok, got.changes])
				continue
			if bool(got.ok) != bool(want.get("ok", false)):
				_fail("camp %s: ok %s, was %s (%s)" % [run[0], got.ok, want.get("ok"), got.message])
			# Through JSON as the baseline went (whole numbers come back floats).
			var a: String = JSON.stringify(JSON.parse_string(JSON.stringify(got.changes)), "", true)
			var b: String = JSON.stringify(want.get("changes", {}), "", true)
			if a != b:
				_fail("camp %s changed %s\n      was %s" % [run[0], a.left(600), b.left(600)])
			if bool(got.event) != bool(want.get("event", false)):
				_fail("camp %s: a camp event %s, was %s" % [run[0], got.event, want.get("event")])
	# Nothing to work on: refuses, spends nothing.
	var party: Array = CampMeasure.make_party()
	for c in party:
		c["known_spells"] = []
		for slot in ["weapon_main", "chest"]:
			ItemSystem._set_equipped_item(c, slot, "")
	CharacterSystem.party.clear()
	for c in party:
		CharacterSystem.party.append(c)
	GameState.scrap = 10
	for id in ["guided_practice", "reinforce"]:
		var r: Dictionary = CampSystem.execute_activity(id, party[0], party)
		if bool(r.get("ok", true)):
			_fail("camp %s with nothing to work on did not refuse" % id)
	if GameState.scrap != 10:
		_fail("a refused reinforce spent %d scrap" % (10 - GameState.scrap))
	_done()
