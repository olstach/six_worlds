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
const StatusMeasure = preload("res://tools/status_measure.gd")
const BASELINE_PATH: String = "res://tools/fixtures/perk_baseline.json"
const CHANGES_PATH: String = "res://tools/fixtures/perk_changes_p1.json"

const EXPECTED_CHECKS: int = 3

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

	_check_perk_container()
	_check_no_typed_perks()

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


## A test perk, registered for the checks only.
const PROBE_PERK: String = "probe_container_perk"
const PROBE_DEF: Dictionary = {
	"name": "Probe Container", "skill": "swords", "required_level": 1,
	"requires_perks": [], "description": "A test perk.", "flavor": "", "is_mantra": false,
	"effects": [{"op": "modify", "value": "attribute.finesse", "mode": "fortify", "amount": 2}],
	"while_active": [{"op": "modify", "value": "stat.dodge", "mode": "fortify", "amount": 5,
		"if": ["wielding_sword"]}],
	"triggers": [{"on": "hit", "limit": {"per": "combat", "count": 1},
		"effects": [{"op": "status", "action": "apply", "status": "Slowed", "duration": 2,
			"to": "source"}]}],
	"flags": ["see_through_smoke"]}


func _unit(team: int, at: Vector2i, perks: Array, sword: bool) -> CombatUnit:
	var sheet: Dictionary = CharacterSystem.create_blank_character()
	sheet["name"] = "Probe %d" % team
	sheet["perks"] = perks
	sheet["skills"]["swords"] = 1
	if sword:
		ItemSystem._set_equipped_item(sheet, "weapon_main", "iron_sword")
	CharacterSystem.update_derived_stats(sheet)
	var unit := CombatUnit.new()
	add_child(unit)
	unit.init_from_character(sheet, team)
	StatusMeasure._place(unit, grid, at)
	CombatManager.prepare_unit_for_combat(unit)
	return unit


## A perk is an effect container (P1 Task 2): its `effects` sum into the sheet,
## its fight side is the `perk:<id>` status, for a party unit and an enemy alike.
func _check_perk_container() -> void:
	PerkSystem._skill_perks[PROBE_PERK] = PROBE_DEF.duplicate(true)
	var held: Dictionary = SpellMeasure._hold_still(0)
	var status_id: String = "perk:" + PROBE_PERK
	var plain_fin: int = int(CharacterSystem.create_blank_character()["attributes"]["finesse"])
	for team in [CombatManager.Team.PLAYER, CombatManager.Team.ENEMY]:
		var who: String = "party" if team == CombatManager.Team.PLAYER else "enemy"
		var with_sword: CombatUnit = _unit(team, Vector2i(5, 5), [PROBE_PERK], true)
		var bare: CombatUnit = _unit(team, Vector2i(5, 8), [PROBE_PERK], false)
		var other: int = CombatManager.Team.ENEMY if team == CombatManager.Team.PLAYER else CombatManager.Team.PLAYER
		var foe: CombatUnit = _unit(other, Vector2i(6, 5), [], false)
		var fin: int = int(CharacterSystem.sheet_sum(with_sword.character_data, "attribute").get("finesse", 0))
		if fin != 2:
			_fail("%s: the perk's +2 Finesse is not in the sheet sum (got %d)" % [who, fin])
		if not with_sword.has_status(status_id):
			_fail("%s: no %s status after prepare_unit_for_combat" % [who, status_id])
		var dodge_gap: float = with_sword.get_dodge() - bare.get_dodge()
		var plain_sword: CombatUnit = _unit(team, Vector2i(5, 11), [], true)
		var plain_bare: CombatUnit = _unit(team, Vector2i(8, 11), [], false)
		var base_gap: float = plain_sword.get_dodge() - plain_bare.get_dodge()
		if absf((dodge_gap - base_gap) - 5.0) > 0.01:
			_fail("%s: the +5 dodge only with a sword: sword-vs-bare gap %s, without the perk %s"
				% [who, dodge_gap, base_gap])
		if not StatusRules.has_flag(with_sword, "see_through_smoke"):
			_fail("%s: the perk's flag is not on the unit" % who)
		# The hit trigger, once a fight (its limit).
		with_sword.actions_remaining = 2
		CombatManager.attack_unit(with_sword, foe, true)
		if not foe.has_status("Slowed"):
			_fail("%s: the perk's hit trigger did not slow the foe" % who)
		CombatManager._remove_status_by_name(foe, "Slowed")
		CombatManager.prepare_unit_for_combat(with_sword)
		var entries: int = with_sword.status_effects.filter(
			func(e): return str(e.get("status", "")) == status_id).size()
		if entries != 1:
			_fail("%s: prepare run twice left %d %s entries" % [who, entries, status_id])
		with_sword.actions_remaining = 2
		CombatManager.attack_unit(with_sword, foe, true)
		if foe.has_status("Slowed"):
			_fail("%s: a second prepare reset the trigger's once-a-fight limit" % who)
		# Nothing takes it off.
		CombatManager._remove_selected_statuses(with_sword, {"tag": "magical"})
		CombatManager._cleanse_status_effects(with_sword, 99)
		if not with_sword.has_status(status_id):
			_fail("%s: a dispel or cleanse took %s" % [who, status_id])
		SpellMeasure._clear_field(grid)
	if int(CharacterSystem.create_blank_character()["attributes"]["finesse"]) != plain_fin:
		_fail("the blank sheet changed")
	SpellMeasure._let_go(held)
	PerkSystem._skill_perks.erase(PROBE_PERK)
	_done()


## P1 Task 3: no perk keeps the old typed format ({type: ...} effects) or the
## odd keys; Sure Step's ground and the camp perks are `unlocks`.
func _check_no_typed_perks() -> void:
	for db in [PerkSystem._skill_perks, PerkSystem._cross_perks]:
		for id in db:
			var perk: Dictionary = db[id]
			for e in perk.get("effects", []):
				if e is Dictionary and e.has("type"):
					_fail("%s keeps a typed effect %s" % [id, e])
			for k in ["non_combat", "grants_movement_ability"]:
				if perk.has(k):
					_fail("%s keeps '%s'" % [id, k])
	var walker: Dictionary = CharacterSystem.create_blank_character()
	walker["perks"] = ["sure_step"]
	for what in ["movement:surefoot_forest", "movement:surefoot_hills", "movement:surefoot_ruins"]:
		if not what in CharacterSystem.unlocks_of(walker):
			_fail("Sure Step does not unlock %s" % what)
	MapManager.refresh_movement_abilities([walker], CombatManager.get_all_status_definitions())
	if not MapManager.movement_abilities.has("surefoot_forest"):
		_fail("Sure Step's owner does not open forest ground")
	MapManager.clear_movement_abilities()
	var preacher: Dictionary = CharacterSystem.create_blank_character()
	preacher["perks"] = ["scout_ahead"]
	if not CharacterSystem.has_unlock(preacher, "camp:scout_ahead"):
		_fail("Scout Ahead does not unlock camp:scout_ahead")
	# The typed perks, as data: Calm Mind on the sheet, Armored Skin only in
	# heavy armour, Borrowed Opening's crit after a melee miss.
	var calm: Dictionary = CharacterSystem.create_blank_character()
	CharacterSystem.update_derived_stats(calm)
	var plain_mr: float = float(calm["derived"].get("mental_resistance_pct", 0))
	calm["perks"] = ["calm_mind"]
	CharacterSystem.update_derived_stats(calm)
	if float(calm["derived"].get("mental_resistance_pct", 0)) - plain_mr != 15.0:
		_fail("Calm Mind's +15 mental resistance is not on the sheet")
	var skin: Dictionary = CharacterSystem.create_blank_character()
	skin["perks"] = ["armored_skin"]
	CharacterSystem.update_derived_stats(skin)
	if int(skin["derived"].get("resistances", {}).get("fire", 0)) != 0:
		_fail("Armored Skin resists fire out of armour")
	skin["equipment"]["chest"] = "chainmail"
	CharacterSystem.update_derived_stats(skin)
	if int(skin["derived"].get("resistances", {}).get("fire", 0)) != 10:
		_fail("Armored Skin gives %s fire resistance in chainmail, wanted 10"
			% skin["derived"].get("resistances", {}).get("fire", 0))
	var held: Dictionary = SpellMeasure._hold_still(0)
	var monk: CombatUnit = _unit(CombatManager.Team.PLAYER, Vector2i(5, 5), ["borrowed_opening"], false)
	var foe: CombatUnit = _unit(CombatManager.Team.ENEMY, Vector2i(6, 5), [], false)
	var crit: float = monk.get_crit_chance()
	CombatManager._fire_dodge_success(monk, foe, true)
	if monk.get_crit_chance() != crit:
		_fail("Borrowed Opening answered a ranged miss")
	CombatManager._fire_dodge_success(monk, foe, false)
	if monk.get_crit_chance() - crit != 20.0:
		_fail("Borrowed Opening gave %+.0f crit after a melee miss, wanted +20" % (monk.get_crit_chance() - crit))
	SpellMeasure._clear_field(grid)
	SpellMeasure._let_go(held)
	_done()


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
