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

const EXPECTED_CHECKS: int = 2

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

	_check_technique_cast()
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


const SpellMeasure = preload("res://tools/spell_measure.gd")
const StatusMeasure = preload("res://tools/status_measure.gd")

const PROBE: String = "probe_technique"
const PROBE_DEF: Dictionary = {"name": "Probe Technique", "skill": "swords", "required_level": 1,
	"requires_perks": [], "description": "A test technique.", "flavor": "", "is_mantra": false,
	"technique": {"cost": {"stamina": 3}, "target": {"type": "single", "eligible": "enemy", "range": 1},
		"effects": [{"op": "damage", "amount": 7, "type": "true"}], "uses": {"cooldown": 2}}}


func _probe_unit(team: int, at: Vector2i, spellpower: int) -> CombatUnit:
	var sheet: Dictionary = CharacterSystem.create_blank_character()
	sheet["perks"] = [PROBE]
	sheet["skills"]["swords"] = 1
	ItemSystem._set_equipped_item(sheet, "weapon_main", "iron_sword")
	CharacterSystem.update_derived_stats(sheet)
	sheet["derived"]["spellpower"] = spellpower
	var u := CombatUnit.new()
	add_child(u)
	u.init_from_character(sheet, team)
	StatusMeasure._place(u, grid, at)
	u.max_hp = 1000
	u.current_hp = 1000
	u.current_stamina = 20
	CombatManager.prepare_unit_for_combat(u)
	return u


## A technique is a spell-shaped container (P2 Task 2): a party unit and an
## enemy use it alike — they pay, hit, cool down; a second use and an unpaid
## use are refused and spend nothing; spellpower does not scale it; a
## diagonal neighbour is within a reach of 1.
func _check_technique_cast() -> void:
	PerkSystem._skill_perks[PROBE] = PROBE_DEF.duplicate(true)
	var held: Dictionary = SpellMeasure._hold_still(0)
	var losses: Array = []
	for pair in [[CombatManager.Team.PLAYER, 0], [CombatManager.Team.ENEMY, 0], [CombatManager.Team.PLAYER, 80]]:
		SpellMeasure._clear_field(grid)
		var user: CombatUnit = _probe_unit(pair[0], Vector2i(5, 5), pair[1])
		var other: int = CombatManager.Team.ENEMY if pair[0] == CombatManager.Team.PLAYER else CombatManager.Team.PLAYER
		var foe: CombatUnit = _probe_unit(other, Vector2i(6, 6), 0)
		CombatManager.all_units = [user, foe]
		CombatManager.turn_order = [user, foe]
		CombatManager.current_unit_index = 0
		user.actions_remaining = 2
		if not foe.grid_position in CombatManager.technique_targets(user, PROBE):
			_fail("a diagonal neighbour is not within a technique's reach of 1")
		var r: Dictionary = CombatManager.use_technique(user, PROBE, foe.grid_position)
		if not r.get("success", false):
			_fail("team %d: the technique failed: %s" % [pair[0], r.get("reason", "")])
		losses.append(1000 - foe.current_hp)
		if user.current_stamina != 17:
			_fail("team %d: stamina %d after a 3-stamina technique (wanted 17)" % [pair[0], user.current_stamina])
		if user.actions_remaining != 1:
			_fail("team %d: %d actions left after a standard technique" % [pair[0], user.actions_remaining])
		var again: Dictionary = CombatManager.use_technique(user, PROBE, foe.grid_position)
		if again.get("success", false) or user.current_stamina != 17:
			_fail("team %d: a technique on cooldown was used again (or spent stamina)" % pair[0])
		user.skill_cooldowns.clear()
		user.current_stamina = 2
		var poor: Dictionary = CombatManager.use_technique(user, PROBE, foe.grid_position)
		if poor.get("success", false) or user.current_stamina != 2 or user.is_skill_on_cooldown(PROBE):
			_fail("team %d: an unpaid technique went off or spent something" % pair[0])
	if losses.size() == 3 and (losses[0] <= 0 or losses[0] != losses[1] or losses[0] != losses[2]):
		_fail("the technique's damage differs: party %s, enemy %s, with spellpower %s (wanted equal, above 0)"
			% losses)
	SpellMeasure._clear_field(grid)
	CombatManager.all_units = []
	SpellMeasure._let_go(held)
	PerkSystem._skill_perks.erase(PROBE)
	_done()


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
