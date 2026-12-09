extends Node
## Perk normalization's checks (docs/superpowers/plans/2026-12-01-perk-normalization-p1.md).
##
## The perk baseline: every perk measured by tools/perk_measure.gd (what owning
## it changes in a fixed set of probes), written once before P1 moved the
## hard-coded perk checks into data, compared ever after, as changed by
## tools/fixtures/perk_changes_p1.json and perk_changes_p3.json.
##
##   godot --headless --path . tools/verify_perks.tscn -- --write-baseline
##   godot --headless --path . tools/verify_perks.tscn -- --all-diffs
##   godot --headless --path . tools/verify_perks.tscn -- --write-p3-changes=<group> --ruling="<why>"
##     (P3: what the perks measure now that the baseline and every other
##     group do not say, written into perk_changes_p3.json as <group>)

const PerkMeasure = preload("res://tools/perk_measure.gd")
const SpellMeasure = preload("res://tools/spell_measure.gd")
const StatusMeasure = preload("res://tools/status_measure.gd")
const BASELINE_PATH: String = "res://tools/fixtures/perk_baseline.json"
## The expected differences from the baseline, in order: a later file wins on a
## path both name (P3 builds what P1 left as description).
const CHANGES_PATHS: Array[String] = ["res://tools/fixtures/perk_changes_p1.json",
	"res://tools/fixtures/perk_changes_p3.json"]
const P3_CHANGES_PATH: String = "res://tools/fixtures/perk_changes_p3.json"
const P3_TRIAGE_PATH: String = "res://tools/fixtures/p3_triage.json"
## What a perk holds when it works (anything else is description only).
const PERK_MECHANICS: Array[String] = ["effects", "while_active", "triggers", "flags",
	"aura", "unlocks", "technique", "status"]

const EXPECTED_CHECKS: int = 18

var failures: int = 0
var checks_run: int = 0
var grid: CombatGrid


func _ready() -> void:
	seed(20261201)
	grid = CombatGrid.new()
	add_child(grid)
	CombatManager.combat_grid = grid

	# Debugging one blow case: -- --blow-only=<perk> (prints the combat log).
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--blow-only="):
			var only: String = arg.trim_prefix("--blow-only=")
			CombatManager.combat_log.connect(func(m): print("   log: ", m))
			SpellMeasure._hold_still(0)
			grid.setup_from_map({"size": Vector2i(16, 16), "tiles": {}, "obstacles": [],
				"effects": [], "heights": []})
			for case in BLOW_CASES:
				if case[0] == only:
					for t in 6:
						print(case[0], " seed ", t, " with: ", _blow_run(case, true, 9000 + t))
			get_tree().quit(0)
			return

	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--spell-only="):
			var only_s: String = arg.trim_prefix("--spell-only=")
			CombatManager.combat_log.connect(func(m): print("   log: ", m))
			SpellMeasure._hold_still(0)
			for case in SPELL_CASES:
				if case[0] == only_s:
					print(case[0], " with: ", _spell_run(case, true, 7000))
					print(case[0], " without: ", _spell_run(case, false, 7000))
			get_tree().quit(0)
			return

	if "--write-baseline" in OS.get_cmdline_user_args():
		await _write_baseline()
		get_tree().quit(0)
		return

	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--write-p3-changes="):
			await _write_p3_changes(arg.trim_prefix("--write-p3-changes="))
			get_tree().quit(0)
			return

	# -- --measure=<perk>: print one perk's measurement three times (debugging
	# a measurement that differs between runs).
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--measure="):
			if "--after-checks" in OS.get_cmdline_user_args():
				_check_perk_container()
				_check_no_typed_perks()
				_check_stat_perks()
				_check_blow_perks()
				_check_spell_perks()
				_check_state_perks()
				_check_world_perks()
				_check_perk_triggers_do_not_loop()
				_check_review_fixes()
				_check_p3_accounted()
				_check_p3_weapons()
			for i in 3:
				var m: Dictionary = PerkMeasure.measure(self, grid, arg.trim_prefix("--measure="))
				var keys: Array = m.keys().filter(func(k): return str(k).begins_with("struck"))
				print("measure %d: " % i, keys.map(func(k): return "%s=%s" % [k, m[k]]))
				await get_tree().process_frame
			get_tree().quit(0)
			return

	# -- --p3-only: the P3 scenario checks alone (a quick loop while building).
	if "--p3-only" in OS.get_cmdline_user_args():
		_check_p3_accounted()
		_check_p3_weapons()
		_check_p3_schools()
		_check_p3_magic()
		_check_p3_social()
		_check_p3_world()
		_check_p3_cross()
		_check_p3_review()
		if checks_run != 8:
			_fail("%d of 8 P3 checks completed — one aborted partway" % checks_run)
		print("VERIFY %s (P3 checks only)" % ("OK" if failures == 0 else "FAILED"))
		get_tree().quit(0 if failures == 0 else 1)
		return

	_check_perk_container()
	_check_no_typed_perks()
	_check_stat_perks()
	_check_blow_perks()
	_check_spell_perks()
	_check_state_perks()
	_check_world_perks()
	_check_perk_triggers_do_not_loop()
	_check_review_fixes()
	_check_p3_accounted()
	_check_p3_weapons()
	_check_p3_schools()
	_check_p3_magic()
	_check_p3_social()
	_check_p3_world()
	_check_p3_cross()
	_check_p3_review()

	# Last, on purpose: it seeds the RNG before every measurement. On a fresh
	# grid, as the baseline and --write-p3-changes measure (the blow checks
	# reshape `grid`, and a ranged probe's hit depends on the field).
	_fresh_grid()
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


## A new, untouched battle grid for what follows (the measurements).
func _fresh_grid() -> void:
	if grid != null:
		grid.queue_free()
	grid = CombatGrid.new()
	add_child(grid)
	CombatManager.combat_grid = grid
	# And the round as a fresh run has it: a hold judged by the round
	# (round_at_most: Field Commander) must not see an earlier check's round.
	CombatManager.combat_round = 0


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


## P1 Task 4: the stat perks the baseline's probes could not reach, each in
## the scenario that wakes it: [perk, weapon, scenario flags, what is
## measured, the gap owning it makes]. The gaps were measured on the code
## before the move (-- --print-gaps prints them).
const STAT_CASES: Array = [
	["weapon_master", "iron_sword", ["sheet_damage"], "damage", 2.0],
	["open_the_gate", "iron_sword", ["moved"], "crit", 15.0],
	["summoners_bond", "iron_sword", ["summon_ally"], "dodge", 5.0],
	["no_one_left_behind", "iron_sword", ["sheet_armor", "hp_low"], "armor", 4.0],
	["no_one_left_behind", "iron_sword", ["sheet_armor", "hp_low", "leader_ally"], "armor", 0.0],
	["water_finds_the_gap", "wooden_spear", ["foe_moved"], "hit", 15.0],
	["water_finds_the_gap", "wooden_spear", ["foe_moved", "foe_armor", "sheet_damage"], "blow", 2.0],
	["offhand_jab", "iron_dagger", ["offhand_dagger"], "hit", 10.0],
	["offhand_jab", "iron_dagger", ["offhand_dagger"], "crit_rate", 12.0],
	["too_fast_to_count", "iron_dagger", [], "hit", 60.0],
	["crushing_depths", "iron_sword", ["foe_water_debuffs"], "hit", 15.0],
	["wall_of_points", "wooden_spear", ["defending"], "hit", -10.0],
	["clean_line", "hunting_bow", [], "crit_rate", 18.0],
	["backstab", "iron_dagger", ["stealth", "behind"], "crit_rate", 72.0],
	["backstab", "iron_dagger", ["stealth", "flank"], "crit_rate", 52.0],
	["anatomy_knowledge", "iron_sword", ["foe_biological"], "blow", 1.0],
	["hard_knuckles", "", ["foe_armor", "sheet_damage"], "blow", 4.0],
	["between_the_ribs", "iron_dagger", ["foe_armor", "sheet_damage"], "blow", 4.0],
	["one_breath_one_arrow", "hunting_bow", ["foe_armor", "sheet_damage"], "crit_blows", 6.0],
	["sudden_end", "iron_dagger", ["stealth", "sheet_damage"], "blow", 26.0],
	["close_and_personal", "iron_sword", ["sheet_damage"], "blow", 4.0],
	["cheap_shot", "iron_sword", [], "crit_rate", 29.0],
	["parry", "iron_sword", ["sheet_accuracy"], "armor", 6.0],
	["improved_parry", "iron_sword", ["sheet_accuracy"], "armor", 6.0],
	["iron_shirt_technique", "", [], "armor", 2.0],
	["disciplined_formation", "iron_sword", ["ally_adjacent", "sheet_armor"], "armor", 2.0],
	["grounded", "iron_sword", ["sheet_armor"], "armor", 3.0],
	["all_in", "iron_axe", ["hp_low", "sheet_damage"], "damage", 5.0],
	["commitment", "iron_axe", ["sheet_damage"], "damage", 4.0],
	["centered_stance", "iron_sword", [], "initiative", 2.0],
	["flowing_footwork", "iron_sword", [], "dodge", 10.0],
	["short_range_violence", "", [], "crit", 10.0],
	["steady_aim", "hunting_bow", [], "blow", 1.0],
	["skull_crack", "iron_mace", ["foe_stunned"], "blow", 2.0],
	["walking_meditation", "iron_sword", ["chanting"], "movement", 2.0],
	["heavy_armor_training", "iron_sword", ["chainmail"], "sheet_dodge", 3.0],
]


## One unit for a STAT_CASES scenario: `perks`, `weapon`, the flags that
## must be true before the fight's start (sheet numbers, gear).
func _case_unit(team: int, at: Vector2i, perks: Array, weapon: String, flags: Array) -> CombatUnit:
	var sheet: Dictionary = CharacterSystem.create_blank_character()
	sheet["name"] = "Case %d" % team
	sheet["perks"] = perks
	if weapon != "":
		ItemSystem._set_equipped_item(sheet, "weapon_main", weapon)
	if "offhand_dagger" in flags:
		ItemSystem._set_equipped_item(sheet, "weapon_off", "iron_dagger")
	if "chainmail" in flags:
		sheet["equipment"]["chest"] = "chainmail"
	CharacterSystem.update_derived_stats(sheet)
	if "sheet_damage" in flags:
		sheet["derived"]["damage"] = 20
	if "sheet_armor" in flags:
		sheet["derived"]["armor"] = 20
	if "sheet_accuracy" in flags:
		sheet["derived"]["accuracy"] = 30
	var unit := CombatUnit.new()
	add_child(unit)
	unit.init_from_character(sheet, team)
	StatusMeasure._place(unit, grid, at)
	unit.max_hp = 1000
	unit.current_hp = 1000
	CombatManager.prepare_unit_for_combat(unit)
	return unit


## What owning `perk` changes in one STAT_CASES scenario.
func _case_gap(case: Array) -> float:
	var values: Array = []
	for owned in [true, false]:
		SpellMeasure._clear_field(grid)
		var flags: Array = case[2]
		var u: CombatUnit = _case_unit(CombatManager.Team.PLAYER, Vector2i(5, 5),
			[case[0]] if owned else [], case[1], flags)
		var foe: CombatUnit = _case_unit(CombatManager.Team.ENEMY, Vector2i(6, 5), [], "iron_sword", [])
		CombatManager.all_units = [u, foe]
		if "moved" in flags:
			u.moved_this_turn = true
		if "foe_moved" in flags:
			foe.moved_this_turn = true
		if "hp_low" in flags:
			u.current_hp = 200
		if "stealth" in flags:
			u.is_stealthed = true
		if "behind" in flags:
			foe.facing = foe.grid_position - u.grid_position
		if "flank" in flags:
			foe.facing = Vector2i(0, 1)
		if "chanting" in flags:
			u.active_mantras["probe"] = 0
		if "foe_armor" in flags:
			foe.character_data["derived"]["armor"] = 10
		if "foe_biological" in flags:
			foe.character_data["tags"] = ["biological"]
		if "foe_stunned" in flags:
			CombatManager._apply_status_effect(foe, "Stunned", 2, 0, u)
		if "foe_water_debuffs" in flags:
			CombatManager._apply_status_effect(foe, "Slowed", 2, 0, u)
			CombatManager._apply_status_effect(foe, "Rooted", 2, 0, u)
		if "summon_ally" in flags:
			var imp: CombatUnit = _case_unit(CombatManager.Team.PLAYER, Vector2i(2, 2), [], "", [])
			imp.character_data["tags"] = ["summoned"]
			CombatManager.all_units.append(imp)
		if "ally_adjacent" in flags:
			var buddy: CombatUnit = _case_unit(CombatManager.Team.PLAYER, Vector2i(5, 6), [], "", [])
			CombatManager.all_units.append(buddy)
		if "leader_ally" in flags:
			# Without the perk itself, a teammate's still covers it.
			var leader: CombatUnit = _case_unit(CombatManager.Team.PLAYER, Vector2i(2, 8),
				["no_one_left_behind"], "iron_sword", [])
			CombatManager.all_units.append(leader)
		var v: float = 0.0
		match case[3]:
			"damage": v = u.get_attack_damage()
			"armor": v = u.get_armor()
			"dodge": v = u.get_dodge()
			"movement": v = u.get_movement()
			"crit": v = u.get_crit_chance()
			"initiative": v = u.get_initiative()
			"crit_blows":
				# The damage of a blow that is sure to crit (One Breath's armour).
				ValuePaths.add_hold(u, "stat.crit_chance", "fortify", 1000.0, "probe:crit")
				seed(SEED_BLOW)
				v = float(CombatManager.calculate_physical_damage(u, foe, "slashing").get("damage", 0))
			"sheet_dodge": v = float(u.character_data["derived"].get("dodge", 0))
			"hit":
				if "defending" in flags:
					v = CombatManager.calculate_hit_chance(foe, u)
				else:
					foe.character_data["derived"]["dodge"] = 60   # off the 95 ceiling
					v = CombatManager.calculate_hit_chance(u, foe)
			"crit_rate":
				# Crits in 200 seeded blows: a crit bonus inside the blow's own
				# calculation never reaches the getter.
				seed(SEED_BLOW)
				for i in 200:
					if CombatManager.calculate_physical_damage(u, foe, "slashing").get("crit", false):
						v += 1.0
			"blow":
				seed(SEED_BLOW)
				v = float(CombatManager.calculate_physical_damage(u, foe, "slashing").get("damage", 0))
		values.append(v)
	SpellMeasure._clear_field(grid)
	CombatManager.all_units = []
	return values[0] - values[1]


const SEED_BLOW: int = 4242


## P1 Task 6: the spell perks, each in a real cast: [perk, spell, aimed at
## (foe / ally), flags, expectation] as BLOW_CASES. The caster knows the spell
## and every school it names, at 10.
## (Not here: No Warning, which reads a `damage` key a spell's per-target
## result never has, so its bonus is always 0 — listed for Olaf. Fear Is the
## Mindkiller cannot show on the old code: held dice make its 40% resist
## always hold. Nothing Burns Alone and Ashes Remember Heat are broken in the
## old code (the burn spreads to the caster's own side; the fire tile is a
## script error) and are checked as built.)
const SPELL_CASES: Array = [
	["touch_of_gloom", "gloom", "foe", [], {"more": {"foe_move_lost": 1, "foe_init_lost": 3}}],
	["measured_radiance", "smite", "foe", [], {"foe_has": ["Blinded"]}],
	["mental_aftershock", "magic_missile", "foe", [], {"more": {"foe_init_lost": 3}}],
	["creeping_cold", "ice_bolt", "foe", [], {"more": {"foe_move_lost": 1}}],
	["spell_like_a_knife", "firebolt", "foe", ["foe_low", "second_cast"], {"more": {"second_hurt": 1}}],
	["nothing_burns_alone", "firebolt", "foe", ["foe_low", "foe_burning", "second_foe"], {"other_has": ["Burning"]}],
	["tremor", "chasm", "foe", [], {"foe_has": ["Knocked_Down"]}],
	["ashes_remember_heat", "firebolt", "foe", ["foe_low", "foe_burning"], {"more": {"fire_tile": 1}}],
	["mystic_healer", "lesser_heal", "ally", ["ally_hurt"], {"ally_has": ["Strengthened", "Hastened", "Shielded", "Inspired"]}],
	["crystalline_edge", "stone_spike", "foe", ["foe_armor"], {"more": {"foe_armor_lost": 1}}],
	["weight_of_the_mountain", "stone_spike", "foe", [], {"more": {"foe_move_lost": 1}}],
	["tidal_surge", "ice_bolt", "foe", [], {"more": {"my_move": 1}}],
	["weakening_gaze", "slippery_slope", "foe", [], {"more": {"foe_turns": 1}}],
	["sudden_silence", "firebolt", "foe", ["foe_spellpower"], {"more": {"foe_sp_lost": 1}}],
	["snap_decision", "firebolt", "foe", [], {"more": {"foe_init_lost": 1}}],
	["no_follow_up_needed", "firebolt", "foe", ["foe_low"], {"more": {"mana_left": 1}}],
	["fear_is_the_mindkiller", "gloom", "foe", ["foe_two_black"], {"foe_has": ["Feared"]}],
	["clean_cast", "firebolt", "foe", [], {"more": {"mana_left": 1}}],
	["efficient_enchanting", "gloom", "foe", [], {"more": {"mana_left": 1}}],
	["healing_waters", "blessed_waters", "ally", ["ally_hurt"], {"more": {"ally_healed": 1}}],
	["lingering_warmth", "lesser_heal", "ally", ["ally_hurt"], {"ally_has": ["Regenerating"]}],
	["purifying_stream", "blessed_waters", "ally", ["ally_hurt", "ally_debuffs"], {"more": {"ally_cured": 1}}],
	["gentle_removal", "dispel", "ally", ["ally_hurt", "ally_debuffs"], {"more": {"ally_healed": 1}}],
	["elementalist", "firebolt", "foe", ["foe_weak_fire"], {"more": {"foe_hurt": 1}}],
	["lingering_touch", "bark_skin", "ally", [], {"more": {"ally_turns": 1}}],
]


func _spell_run(case: Array, owned: bool, try_seed: int) -> Dictionary:
	SpellMeasure._clear_field(grid)
	var flags: Array = case[3]
	var me: CombatUnit = _blow_unit(CombatManager.Team.PLAYER, Vector2i(5, 5), [case[0]] if owned else [], "", [])
	var foe: CombatUnit = _blow_unit(CombatManager.Team.ENEMY, Vector2i(7, 5), [], "iron_sword", [])
	var ally: CombatUnit = _blow_unit(CombatManager.Team.PLAYER, Vector2i(5, 7), [], "iron_sword", [])
	var other: CombatUnit = _blow_unit(CombatManager.Team.ENEMY, Vector2i(8, 5), [], "iron_sword", [])
	CombatManager.all_units = [me, foe, ally, other]
	var sid: String = case[1]
	var spell: Dictionary = CombatManager.get_spell(sid)
	var c: Dictionary = me.character_data
	for sc in spell.get("schools", []):
		var skill: String = {"fire": "fire_magic", "water": "water_magic", "air": "air_magic",
			"earth": "earth_magic", "space": "space_magic", "white": "white_magic",
			"black": "black_magic"}.get(str(sc).to_lower(), str(sc).to_lower())
		c["skills"][skill] = maxi(1, int(spell.get("level", 1)))
	for sk in PerkMeasure.skills_for(case[0]):
		c["skills"][sk] = maxi(int(c["skills"].get(sk, 0)), int(PerkMeasure.skills_for(case[0])[sk]))
	c["known_spells"] = [sid]
	CharacterSystem.update_derived_stats(c)
	me.max_mana = 200
	me.current_mana = 200
	if "foe_low" in flags:
		foe.current_hp = 1
	if "foe_burning" in flags:
		CombatManager._apply_status_effect(foe, "Burning", 3, 0, me)
	if "foe_armor" in flags:
		foe.character_data["derived"]["armor"] = 40
	if "foe_spellpower" in flags:
		foe.character_data["derived"]["spellpower"] = 40
	if "foe_two_black" in flags:
		CombatManager._apply_status_effect(foe, "Weakened", 3, 0, me)
		CombatManager._apply_status_effect(foe, "Slowed", 3, 0, me)
	if "foe_weak_fire" in flags:
		foe.character_data["derived"]["resistances"] = {"fire": -30}
		foe.resistances["fire"] = -30
	if "ally_hurt" in flags:
		ally.current_hp = 400
	if "ally_debuffs" in flags:
		CombatManager._apply_status_effect(ally, "Poisoned", 3, 0, foe)
		CombatManager._apply_status_effect(ally, "Slowed", 3, 0, foe)
	CombatManager.combat_round = 1 if "round_one" in flags else 3
	seed(try_seed)
	var foe_hp0: int = foe.current_hp
	var other_hp0: int = other.current_hp
	var ally_hp0: int = ally.current_hp
	var foe_move0: int = foe.get_movement()
	var foe_init0: int = foe.get_initiative()
	var foe_armor0: int = foe.get_armor()
	var foe_sp0: int = foe.get_spellpower()
	var my_move0: int = me.get_movement()
	var ally_debuffs0: int = ally.status_effects.filter(func(e): return CombatManager.get_status_definition(str(e.status)).get("polarity", "") == "negative").size()
	CombatManager.turn_order = [me, foe]
	CombatManager.current_unit_index = 0
	me.actions_remaining = 2
	var aim: Vector2i = foe.grid_position if case[2] == "foe" else ally.grid_position
	CombatManager.cast_spell(me, sid, aim)
	if foe.is_bleeding_out:
		CombatManager._kill_unit(foe)
	var second: int = 0
	if "second_cast" in flags:
		me.actions_remaining = 2
		var before: int = other.current_hp
		CombatManager.cast_spell(me, sid, other.grid_position)
		second = before - other.current_hp
	var turns := func(u: CombatUnit) -> int:
		var t: int = 0
		for e in u.status_effects:
			if not str(e.status).contains(":"):
				t += int(e.get("duration", 0))
		return t
	var fx = grid.get_terrain_effect(foe.grid_position) if grid.has_method("get_terrain_effect") else {}
	var out: Dictionary = {
		"foe_statuses": SpellMeasure.status_list(foe.status_effects).map(func(x): return str(x[0])),
		"ally_statuses": SpellMeasure.status_list(ally.status_effects).map(func(x): return str(x[0])),
		"other_statuses": SpellMeasure.status_list(other.status_effects).map(func(x): return str(x[0])),
		"foe_hurt": foe_hp0 - foe.current_hp, "other_hurt": other_hp0 - other.current_hp,
		"ally_healed": ally.current_hp - ally_hp0, "second_hurt": second,
		"foe_move_lost": foe_move0 - foe.get_movement(), "foe_init_lost": foe_init0 - foe.get_initiative(),
		"foe_armor_lost": foe_armor0 - foe.get_armor(), "foe_sp_lost": foe_sp0 - foe.get_spellpower(),
		"my_move": me.get_movement() - my_move0, "mana_left": me.current_mana,
		"foe_turns": turns.call(foe), "ally_turns": turns.call(ally),
		"ally_cured": ally_debuffs0 - ally.status_effects.filter(func(e): return CombatManager.get_status_definition(str(e.status)).get("polarity", "") == "negative").size(),
		"fire_tile": 1 if (fx is Dictionary and int(fx.get("effect", 0)) != 0) else 0,
	}
	SpellMeasure._clear_field(grid)
	CombatManager.all_units = []
	return out


func _check_spell_perks() -> void:
	var held: Dictionary = SpellMeasure._hold_still(0)
	for case in SPELL_CASES:
		var ok: bool = false
		var last: Array = []
		for t in 30:
			var with: Dictionary = _spell_run(case, true, 7000 + t)
			var without: Dictionary = _spell_run(case, false, 7000 + t)
			last = [with, without]
			if _spell_case_holds(case[4], with, without):
				ok = true
				break
		if not ok:
			_fail("%s (%s): never did %s in 30 tries; last with %s / without %s"
				% [case[0], case[1], case[4], last[0], last[1]])
	SpellMeasure._let_go(held)
	_done()


func _spell_case_holds(want: Dictionary, with: Dictionary, without: Dictionary) -> bool:
	for key in ["foe_has", "ally_has", "other_has"]:
		if want.has(key):
			var side: String = key.replace("_has", "_statuses")
			var hit: bool = false
			for st in want[key]:
				if st in with[side] and not st in without[side]:
					hit = true
			if not hit:
				return false
	for m in want.get("more", {}):
		if float(with[m]) - float(without[m]) < float(want["more"][m]):
			return false
	return true


## P1 Task 7: the state perks no probe or verifier reached. Each names what
## owning it must cause; run with and without the perk.
func _check_state_perks() -> void:
	var held: Dictionary = SpellMeasure._hold_still(0)
	var P: int = CombatManager.Team.PLAYER
	var E: int = CombatManager.Team.ENEMY
	for owned in [true, false]:
		var tag: String = "with" if owned else "without"
		# Deep Freeze: a foe whose movement is 0 freezes at its turn start.
		SpellMeasure._clear_field(grid)
		var icer: CombatUnit = _blow_unit(P, Vector2i(2, 2), ["deep_freeze"] if owned else [], "", [])
		var stuck: CombatUnit = _blow_unit(E, Vector2i(9, 9), [], "iron_sword", [])
		CombatManager.all_units = [icer, stuck]
		CombatManager._seed_aura_statuses(stuck)
		ValuePaths.add_hold(stuck, "stat.movement", "set", 0.0, "probe:stuck")
		CombatManager.turn_order = [stuck, icer]
		CombatManager.current_unit_index = 0
		CombatManager._start_current_turn()
		if stuck.has_status("Frozen") != owned:
			_fail("Deep Freeze (%s): a foe at 0 movement frozen = %s" % [tag, stuck.has_status("Frozen")])
		# Blood in the Wind: a bleeding foe on the field, +1 movement.
		SpellMeasure._clear_field(grid)
		var hunter: CombatUnit = _blow_unit(P, Vector2i(2, 2), ["blood_in_the_wind"] if owned else [], "", [])
		var bleeder: CombatUnit = _blow_unit(E, Vector2i(9, 9), [], "iron_sword", [])
		CombatManager.all_units = [hunter, bleeder]
		var move0: int = hunter.get_movement()
		CombatManager._apply_status_effect(bleeder, "Bleeding", 3, 2, hunter)
		CombatManager.turn_order = [hunter, bleeder]
		CombatManager.current_unit_index = 0
		CombatManager._start_current_turn()
		if (hunter.get_movement() - move0 == 1) != owned:
			_fail("Blood in the Wind (%s): movement %+d with a foe bleeding" % [tag, hunter.get_movement() - move0])
		# Now You See Me: hiding sheds a debuff with a turn or less left.
		SpellMeasure._clear_field(grid)
		var sneak: CombatUnit = _blow_unit(P, Vector2i(2, 2), ["now_you_see_me"] if owned else [], "", [])
		CombatManager.all_units = [sneak]
		CombatManager._apply_status_effect(sneak, "Slowed", 1, 0, null)
		CombatManager._enter_stealth(sneak)
		if sneak.has_status("Slowed") == owned:
			_fail("Now You See Me (%s): a 1-turn Slowed survived hiding = %s" % [tag, sneak.has_status("Slowed")])
		# Blend In: invisibility running out leaves it hidden.
		SpellMeasure._clear_field(grid)
		var ghost: CombatUnit = _blow_unit(P, Vector2i(2, 2), ["blend_in"] if owned else [], "", [])
		CombatManager.all_units = [ghost]
		ghost.is_stealthed = true
		CombatManager._on_status_expired(ghost, "Invisible", CombatManager.get_status_definition("Invisible"))
		if ghost.is_stealthed != owned:
			_fail("Blend In (%s): still hidden after Invisible ran out = %s" % [tag, ghost.is_stealthed])
		# Tidal Patience: two turns standing still, more armour.
		SpellMeasure._clear_field(grid)
		var rock: CombatUnit = _blow_unit(P, Vector2i(2, 2), ["tidal_patience"] if owned else [], "iron_sword", ["sheet_armor"])
		CombatManager.all_units = [rock]
		var armor0: int = rock.get_armor()
		for t in 2:
			rock.moved_this_turn = false
			CombatManager.turn_order = [rock]
			CombatManager.current_unit_index = 0
			CombatManager._start_current_turn()
		if (rock.get_armor() - armor0 == 2) != owned:
			_fail("Tidal Patience (%s): armour %+d after two still turns (wanted +2: 5%% of 20, twice)"
				% [tag, rock.get_armor() - armor0])
		# Soft Step: hidden next to a foe, spotted less often over 40 tries.
		var spotted: int = 0
		for t in 40:
			SpellMeasure._clear_field(grid)
			var cat: CombatUnit = _blow_unit(P, Vector2i(5, 5), ["soft_step"] if owned else [], "", [])
			var watcher: CombatUnit = _blow_unit(E, Vector2i(7, 5), [], "iron_sword", [])
			CombatManager.all_units = [cat, watcher]
			cat.is_stealthed = true
			SpellMeasure._let_go(held)
			seed(5000 + t)
			if CombatManager._run_stealth_detection(cat):
				spotted += 1
			held = SpellMeasure._hold_still(0)
		if owned:
			_soft_spotted = spotted
		elif _soft_spotted >= spotted:
			_fail("Soft Step: spotted %d of 40 with it, %d without (wanted fewer with it)" % [_soft_spotted, spotted])
	# Observe Carefully lets its owner read a foe's resistances.
	var watcher_sheet: Dictionary = CharacterSystem.create_blank_character()
	watcher_sheet["perks"] = ["observe_carefully"]
	if not (CharacterSystem.has_unlock(watcher_sheet, "examine:resistances") \
			or "observe_carefully" in PerkSystem.get_owned_perk_ids(watcher_sheet)):
		_fail("Observe Carefully: its owner cannot read resistances")
	SpellMeasure._clear_field(grid)
	CombatManager.all_units = []
	SpellMeasure._let_go(held)
	_done()


var _soft_spotted: int = 0


## The final review's findings (P1): a free attack does not chain into another
## (Relentless, Cleave); the yes/no buffs refresh instead of stacking (Hit
## Back, Knife Ready); a sheet's own perk statuses are not shown as statuses,
## nor counted as "any status".
func _check_review_fixes() -> void:
	var held: Dictionary = SpellMeasure._hold_still(0)
	# Relentless, sure to crit: one free attack, not a chain of them.
	var case: Array = ["relentless", "", "crit", [], {}]
	var with: Dictionary = _blow_run(case, true, 9100)
	if int(with["my_attacks"]) != 2:
		_fail("Relentless with every blow a crit made %d attacks, wanted 2 (the blow and one free attack)"
			% int(with["my_attacks"]))
	# Hit Back and Knife Ready: twice on, still one.
	SpellMeasure._clear_field(grid)
	var u: CombatUnit = _blow_unit(CombatManager.Team.PLAYER, Vector2i(5, 5), [], "", [])
	for st in ["Hit_Back", "Knife_Ready"]:
		CombatManager._apply_status_effect(u, st, 1, 0, u)
		CombatManager._apply_status_effect(u, st, 1, 0, u)
		for e in u.status_effects:
			if str(e.get("status", "")) == st and int(e.get("stacks", 1)) != 1:
				_fail("%s stacked to %d; it is a yes/no buff" % [st, int(e["stacks"])])
	# Perk statuses are the sheet, not statuses: not listed, not counted.
	var vet: CombatUnit = _blow_unit(CombatManager.Team.ENEMY, Vector2i(7, 7), ["parry", "grounded"], "iron_sword", [])
	if TooltipText.turn_order_unit(vet).contains("perk:"):
		_fail("a unit's hover list shows its perk statuses")
	var ctx := EffectContext.new()
	ctx.caster = u
	if EffectResolver._condition_met({"target_status_count": {"at_least": 1}}, ctx, vet):
		_fail("a unit carrying only its perks counts as carrying a status")
	SpellMeasure._clear_field(grid)
	SpellMeasure._let_go(held)
	_done()


## P1 Task 5's loop check (the successor of the old _resolving_perk_trigger
## guard): two units each owning a perk whose `damaged` trigger deals damage
## back to whoever hurt it. A status trigger's damage names no dealer, so the
## answer to an answer has nobody to answer: the exchange ends, the first hit
## plus one echo.
func _check_perk_triggers_do_not_loop() -> void:
	PerkSystem._skill_perks["probe_thorns"] = {"name": "Probe Thorns", "skill": "might",
		"required_level": 1, "requires_perks": [], "description": "", "flavor": "", "is_mantra": false,
		"triggers": [{"on": "damaged", "effects": [{"op": "damage", "amount": 5, "type": "physical",
			"to": "source"}]}]}
	var held: Dictionary = SpellMeasure._hold_still(0)
	SpellMeasure._clear_field(grid)
	var a: CombatUnit = _blow_unit(CombatManager.Team.PLAYER, Vector2i(5, 5), ["probe_thorns"], "", [])
	var b: CombatUnit = _blow_unit(CombatManager.Team.ENEMY, Vector2i(6, 5), ["probe_thorns"], "", [])
	CombatManager.all_units = [a, b]
	var a0: int = a.current_hp
	var b0: int = b.current_hp
	CombatManager.apply_damage(b, 10, "physical", a)
	var a_lost: int = a0 - a.current_hp
	var b_lost: int = b0 - b.current_hp
	if b_lost > 15 or a_lost > 10:
		_fail("thorns answered thorns: the first hit cost %d, the echo %d (wanted the hit plus one echo)"
			% [b_lost, a_lost])
	if a_lost <= 0:
		_fail("the thorns perk did not answer at all, so the check proves nothing")
	SpellMeasure._clear_field(grid)
	CombatManager.all_units = []
	SpellMeasure._let_go(held)
	PerkSystem._skill_perks.erase("probe_thorns")
	_done()


## P1 Task 8: the camp, rest and shop perks are unlocks and world values.
func _check_world_perks() -> void:
	var with_perk := func(id: String) -> Dictionary:
		var c: Dictionary = CharacterSystem.create_blank_character()
		c["perks"] = [id]
		c["skills"]["logistics"] = 5
		c["skills"]["learning"] = 5
		c["skills"]["smithing"] = 5
		c["skills"]["alchemy"] = 5
		CharacterSystem.update_derived_stats(c)
		return c
	var plain: Dictionary = CharacterSystem.create_blank_character()
	for pair in [["scout_ahead", "scout_ahead"], ["guided_practice", "guided_practice"],
			["reinforce", "reinforce"], ["inspiring_sermon", "inspiring_sermon"],
			["applied_toxicology", "brew_coatings"]]:
		var activity: Dictionary = {}
		for a in CampSystem.all_activities():
			if str(a.get("id", "")) == pair[1]:
				activity = a
		if activity.has("perk_req"):
			_fail("camp activity %s still names a perk (perk_req)" % pair[1])
		if not CampSystem._party_meets_req([with_perk.call(pair[0])], activity):
			_fail("%s does not open %s" % [pair[0], pair[1]])
		if CampSystem._party_meets_req([plain], activity) and activity.has("unlock_req"):
			_fail("%s is open without %s" % [pair[1], pair[0]])
	for pair in [["investment", "shop:investment"], ["safe_campsite", "camp:safe_campsite"],
			["well_rested", "rest:well_rested"], ["wound_specialist", "camp:surgery_all"],
			["observe_carefully", "examine:resistances"]]:
		if not CharacterSystem.has_unlock(with_perk.call(pair[0]), pair[1]):
			_fail("%s does not unlock %s" % [pair[0], pair[1]])
	if CharacterSystem.world_value(with_perk.call("forage"), "forage_yield", 1.0) != 1.5:
		_fail("Forage does not make foraging yield half again")
	if CharacterSystem.world_value(with_perk.call("lucid_rest"), "rest_mantra_pct", 0.0) != 50.0:
		_fail("Lucid Rest does not accrue half its Yoga as mantra on a rest")
	_done()


func _dbg_ctx(me: Node, foe: Node) -> EffectContext:
	var c := EffectContext.new()
	c.caster = me
	c.source = foe
	return c


## P1 Task 5: the blow perks, each in a real exchange: [perk, weapon,
## scenario, flags, what owning it must cause]. A chance perk is tried with up
## to 30 seeds and must cause it at least once (the old code rolled raw randf,
## which the measure cannot hold). Scenarios: hit, crit, kill (the blow
## kills), missed (the foe's melee blow misses the unit), approach (the foe
## steps into reach), leave (an adjacent foe steps away), hurt_then_hit.
## (Not here, as they do nothing in the code they replace: Sudden End's
## stealth bleed (melee breaks stealth first), Ambush Predator (re-enters a
## stealth it never left), First to Strike and Sentinel (their reaction attack
## is out of reach: a spear's range is 1, a leaver already gone), Skirmisher
## (guards against those). Listed for Olaf; P3 builds them.)
## Expectations: foe_has / me_has / ally_has a status (any of a list),
## more: {measure: at least this much more than without the perk}.
const BLOW_CASES: Array = [
	["flame_fist", "", "crit", [], {"foe_has": ["Burning"]}],
	["relentless", "", "crit", [], {"more": {"my_attacks": 1}}],
	["thunder_breaker", "iron_mace", "hit", ["foe_stunned"], {"foe_has": ["Silenced"]}],
	["curseblade", "iron_dagger", "crit", [], {"foe_has": ["Weakened", "Blinded", "Slowed"]}],
	["rattle_the_cage", "", "crit", [], {"foe_has": ["Stunned"]}],
	["see_stars", "", "hit", ["foe_stunned"], {"foe_has": ["Knocked_Down", "Blinded"]}],
	["no_time_to_breathe", "", "hit", [], {"more": {"foe_dodge_lost": 5, "foe_init_lost": 2}}],
	["heavy_swing", "iron_axe", "hit", ["foe_armor"], {"more": {"foe_armor_lost": 1}}],
	["wide_arc", "iron_axe", "hit", ["second_foe"], {"more": {"other_hurt": 1}}],
	["concussive_force", "iron_mace", "hit", [], {"foe_has": ["Dazed"]}],
	["shieldbreaker", "iron_mace", "hit", ["foe_armor"], {"more": {"foe_armor_lost": 1}}],
	["thunderous_impact", "iron_mace", "crit", [], {"foe_has": ["Knocked_Down"]}],
	["relentless_advance", "iron_mace", "hit", [], {"more": {"my_move": 1}}],
	["exposed_target", "hunting_bow", "crit", ["foe_dodge"], {"more": {"foe_dodge_lost": 1}}],
	["knife_storm", "iron_dagger", "hit", [], {"more": {"foe_hurt": 1}}],
	["flowing_tide", "wooden_spear", "kill", [], {"more": {"my_move": 2}}],
	["put_your_weight_into_it", "iron_sword", "hit", [], {"foe_has": ["Knocked_Down", "Stunned"]}],
	["play_dirty", "iron_sword", "hit", [], {"foe_has": ["Weakened", "Slowed", "Blinded", "Dodge_Debuff", "Damage_Debuff"]}],
	["nothing_wasted", "iron_sword", "kill", ["second_foe"], {"more": {"other_hurt": 1}}],
	["press_the_advantage", "iron_sword", "kill", ["ally"], {"more": {"ally_init": 3}}],
	["avatar_of_the_storm", "iron_sword", "hit", [], {"more": {"foe_hurt": 1}}],
	["static_edge", "iron_sword", "hit", [], {"more": {"foe_hurt": 1}}],
	["one_mind_one_fist", "", "hit", ["chanting"], {"more": {"chant": 1}}],
	["pressure_points", "iron_sword", "hit", ["foe_biological"], {"foe_has": ["Damage_Debuff", "Dodge_Debuff", "Slowed"]}],
	["blood_pact", "iron_sword", "hit", ["lifesteal"], {"more": {"my_healed": 1}}],
	["momentum", "iron_axe", "hit_twice", ["sheet_damage"], {"more": {"foe_hurt": 1}}],
	["keep_hitting", "", "hit_twice", ["sheet_damage"], {"more": {"foe_hurt": 1}}],
	["riposte", "iron_sword", "missed", [], {"me_has": ["Riposte_Ready"]}],
	["borrowed_force", "iron_sword", "missed", [], {"more": {"my_damage": 1}}],
	["opportunist", "iron_dagger", "missed", [], {"more": {"foe_hurt": 1}}],
	["frost_warden", "wooden_spear", "approach", [], {"foe_has": ["Slowed"]}],
	["shadow_strike", "iron_dagger", "kill", [], {"more": {"stealth": 1}}],
	["gone_before_the_body_falls", "iron_dagger", "kill", [], {"more": {"my_actions": 1}}],
	["dharma_warrior", "iron_sword", "kill", ["chanting"], {"more": {"chant": 1}}],
	["necromancer", "iron_sword", "kill", ["mana"], {"more": {"risen": 1}}],
	["hit_back_harder", "iron_sword", "hurt_then_hit", ["sheet_damage"], {"more": {"foe_hurt": 1}}],
	["cleave", "iron_axe", "kill", ["second_foe"], {"more": {"other_hurt": 1}}],
	["every_opening_is_an_invitation", "iron_sword", "crit_rate", ["foe_stunned"], {"more": {"crits": 1}}],
	["shady_dealings", "hunting_bow", "hit", ["stealth"], {"more": {"stealth": 1}}],
]


func _blow_unit(team: int, at: Vector2i, perks: Array, weapon: String, flags: Array) -> CombatUnit:
	var u: CombatUnit = _case_unit(team, at, perks, weapon, flags)
	u.max_hp = 1000
	u.current_hp = 1000
	return u


## What one BLOW_CASES exchange did, as numbers and status lists.
func _blow_run(case: Array, owned: bool, try_seed: int) -> Dictionary:
	SpellMeasure._clear_field(grid)
	var flags: Array = case[3]
	var me_perks: Array = [case[0]] if owned else []
	var me: CombatUnit = _blow_unit(CombatManager.Team.PLAYER, Vector2i(5, 5), me_perks, case[1], flags)
	var foe: CombatUnit = _blow_unit(CombatManager.Team.ENEMY, Vector2i(6, 5), ["sentinel"] if "foe_sentinel" in flags else [],
		"iron_sword", flags.filter(func(f): return f == "foe_armor"))
	CombatManager.all_units = [me, foe]
	var other: CombatUnit = null
	var ally: CombatUnit = null
	if "second_foe" in flags:
		other = _blow_unit(CombatManager.Team.ENEMY, Vector2i(6, 6), [], "iron_sword", [])
		CombatManager.all_units.append(other)
	if "ally" in flags:
		ally = _blow_unit(CombatManager.Team.PLAYER, Vector2i(4, 5), [], "iron_sword", [])
		CombatManager.all_units.append(ally)
	if "foe_armor" in flags:
		foe.character_data["derived"]["armor"] = 40
	if "foe_dodge" in flags:
		foe.character_data["derived"]["dodge"] = 40
	if "foe_biological" in flags:
		foe.character_data["tags"] = ["biological"]
	if "stealth" in flags:
		me.is_stealthed = true
	if "chanting" in flags:
		me.active_mantras["diamond_nail_mantra"] = 0
	if "mana" in flags:
		me.max_mana = 50
		me.current_mana = 50
	if "lifesteal" in flags:
		ValuePaths.add_hold(me, "stat.lifesteal_pct", "fortify", 20.0, "probe:steal")
	if "foe_stunned" in flags:
		CombatManager._apply_status_effect(foe, "Stunned", 3, 0, me)
	me.current_hp = 500
	seed(try_seed)
	var foe_hp0: int = foe.current_hp
	var other_hp0: int = other.current_hp if other else 0
	var foe_armor0: int = foe.get_armor()
	var foe_dodge0: int = foe.get_dodge()
	var foe_init0: int = foe.get_initiative()
	var my_move0: int = me.get_movement()
	var my_damage0: int = me.get_attack_damage()
	var ally_init0: int = ally.get_initiative() if ally else 0
	var units0: int = CombatManager.all_units.size()
	var attacks: Array = [0]
	var counter := func(attacker, _d, _r): if attacker == me: attacks[0] += 1
	CombatManager.unit_attacked.connect(counter)
	CombatManager.turn_order = [me, foe]
	CombatManager.current_unit_index = 0
	me.actions_remaining = 2
	var crits: int = 0
	match case[2]:
		"hit", "kill", "crit", "hit_twice":
			if case[2] == "crit":
				ValuePaths.add_hold(me, "stat.crit_chance", "fortify", 1000.0, "probe:crit")
			if case[2] == "kill":
				foe.current_hp = 1
				foe_hp0 = 1
			CombatManager.attack_unit(me, foe, true)
			# A unit at 0 HP bleeds out first; the kill (and its perks) comes
			# when it dies.
			if case[2] == "kill" and foe.is_bleeding_out:
				me.actions_remaining = 1   # room for an action given back
				CombatManager._kill_unit(foe)
				if Array(OS.get_cmdline_user_args()).any(func(a): return a.begins_with("--blow-only")):
					print("   dbg: foe dead=", foe.is_dead, " last_attacker=", foe.get("last_attacker"), " other=", other,
						" picked=", EffectResolver.recipients("enemy_beside_source", _dbg_ctx(me, foe)))
			if case[2] == "hit_twice":
				me.actions_remaining = 2
				CombatManager.attack_unit(me, foe, true)
		"hurt_then_hit":
			CombatManager.apply_damage(me, 10, "slashing", foe)
			CombatManager.attack_unit(me, foe, true)
		"missed":
			CombatManager._apply_status_effect(foe, "Force_Miss", 2)
			foe.actions_remaining = 2
			CombatManager.turn_order = [foe, me]
			CombatManager.attack_unit(foe, me, true)
			CombatManager.turn_order = [me, foe]
		# A step, straight to the reactions it sets off (move_unit's own
		# path and zone-of-control rules are not what is measured).
		"approach":
			StatusMeasure._place(foe, grid, Vector2i(7, 5))
			CombatManager._check_zoc_reactions(foe, Vector2i(9, 5), Vector2i(7, 5))
		"leave":
			StatusMeasure._place(foe, grid, Vector2i(8, 5))
			CombatManager._check_zoc_reactions(foe, Vector2i(6, 5), Vector2i(8, 5))
		"leave_me":
			StatusMeasure._place(me, grid, Vector2i(3, 5))
			CombatManager._check_zoc_reactions(me, Vector2i(5, 5), Vector2i(3, 5))
		"crit_rate":
			for i in 100:
				if CombatManager.calculate_physical_damage(me, foe, "slashing").get("crit", false):
					crits += 1
	CombatManager.unit_attacked.disconnect(counter)
	var out: Dictionary = {
		"foe_statuses": SpellMeasure.status_list(foe.status_effects).map(func(x): return str(x[0])),
		"me_statuses": SpellMeasure.status_list(me.status_effects).map(func(x): return str(x[0])),
		"ally_statuses": SpellMeasure.status_list(ally.status_effects).map(func(x): return str(x[0])) if ally else [],
		"foe_hurt": foe_hp0 - foe.current_hp, "other_hurt": (other_hp0 - other.current_hp) if other else 0,
		"me_hurt": 500 - me.current_hp, "my_healed": me.current_hp - 500,
		"foe_armor_lost": foe_armor0 - foe.get_armor(), "foe_dodge_lost": foe_dodge0 - foe.get_dodge(),
		"foe_init_lost": foe_init0 - foe.get_initiative(), "my_move": me.get_movement() - my_move0,
		"my_damage": me.get_attack_damage() - my_damage0, "my_actions": me.actions_remaining,
		"ally_init": (ally.get_initiative() - ally_init0) if ally else 0,
		"stealth": 1 if me.is_stealthed else 0, "my_attacks": attacks[0],
		"chant": int(me.active_mantras.get("diamond_nail_mantra", 0)),
		"risen": CombatManager.all_units.size() - units0, "crits": crits,
	}
	SpellMeasure._clear_field(grid)
	CombatManager.all_units = []
	return out


func _blow_case_holds(case: Array, with: Dictionary, without: Dictionary) -> bool:
	var want: Dictionary = case[4]
	for key in ["foe_has", "me_has", "ally_has"]:
		if want.has(key):
			var side: String = {"foe_has": "foe_statuses", "me_has": "me_statuses", "ally_has": "ally_statuses"}[key]
			var hit: bool = false
			for st in want[key]:
				if st in with[side] and not st in without[side]:
					hit = true
			if not hit:
				return false
	for m in want.get("more", {}):
		if float(with[m]) - float(without[m]) < float(want["more"][m]):
			return false
	for m in want.get("less", {}):
		if float(without[m]) - float(with[m]) < float(want["less"][m]):
			return false
	return true


func _check_blow_perks() -> void:
	var held: Dictionary = SpellMeasure._hold_still(0)
	# A field with ground to walk on (the movement scenarios).
	grid.setup_from_map({"size": Vector2i(16, 16), "tiles": {}, "obstacles": [],
		"effects": [], "heights": []})
	for case in BLOW_CASES:
		var ok: bool = false
		var last: Array = []
		for t in 30:
			var with: Dictionary = _blow_run(case, true, 9000 + t)
			var without: Dictionary = _blow_run(case, false, 9000 + t)
			last = [with, without]
			if _blow_case_holds(case, with, without):
				ok = true
				break
		if not ok:
			_fail("%s (%s, %s): never did %s in 30 tries; last with %s / without %s"
				% [case[0], case[2], case[3], case[4], last[0], last[1]])
	SpellMeasure._let_go(held)
	_done()


func _check_stat_perks() -> void:
	var held: Dictionary = SpellMeasure._hold_still(0)
	var printing: bool = "--print-gaps" in OS.get_cmdline_user_args()
	for case in STAT_CASES:
		var gap: float = _case_gap(case)
		if printing:
			print("  gap %s %s %s: %s" % [case[0], case[2], case[3], gap])
		elif absf(gap - float(case[4])) > 0.01:
			_fail("%s (%s, %s): owning it changes %s by %s, wanted %s"
				% [case[0], case[1], case[2], case[3], gap, case[4]])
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
## Every expected change, by perk: {id: {path: value|null}}. `skip_group`:
## a P3 group left out (the one --write-p3-changes is about to rewrite).
func _changes(skip_group: String = "") -> Dictionary:
	var out: Dictionary = {}
	for path in CHANGES_PATHS:
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path)) \
			if FileAccess.file_exists(path) else {}
		var groups: Dictionary = parsed.get("groups", {}) if parsed is Dictionary else {}
		for name in groups:
			if path == P3_CHANGES_PATH and name == skip_group:
				continue
			for key in groups[name].get("entries", {}):
				if not out.has(key):
					out[key] = {}
				out[key].merge(groups[name]["entries"][key], true)
	return out


func _read_json(path: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path)) \
		if FileAccess.file_exists(path) else {}
	return parsed if parsed is Dictionary else {}


## P3: every perk works or waits on a named system. A perk with no mechanics
## is in p3_triage.json, as `build` while its task is open or as `system` with
## a line in TODO §14; a perk that works is never listed as waiting.
func _check_p3_accounted() -> void:
	var triage: Dictionary = _read_json(P3_TRIAGE_PATH)
	var open_tasks: Array = triage.get("open_tasks", []).map(func(t): return int(t))
	var listed: Dictionary = triage.get("perks", {})
	var todo: String = FileAccess.get_file_as_string("res://TODO.md")
	var at: int = todo.find("\n## 14.")
	var todo14: String = todo.substr(at, todo.find("\n## ", at + 5) - at) if at >= 0 else ""
	var unaccounted: int = 0
	for id in PerkSystem.get_all_perk_ids():
		var perk: Dictionary = PerkSystem.get_perk_data(str(id))
		var built: bool = PERK_MECHANICS.any(func(k): return perk.has(k))
		var t: Dictionary = listed.get(str(id), {})
		if built:
			if str(t.get("class", "")) == "system":
				_fail("perk %s works but p3_triage lists it as waiting on %s" % [id, t.get("system")])
			continue
		if t.is_empty():
			unaccounted += 1
			if unaccounted <= 5:
				_fail("perk %s has no mechanics and is not in p3_triage.json" % id)
		elif str(t.get("class")) == "build" and not int(t.get("task", 0)) in open_tasks:
			_fail("perk %s was to be built in P3 task %s, which is closed" % [id, t.get("task")])
		elif str(t.get("class")) == "system" and todo14.find("`%s`" % t.get("system")) == -1:
			_fail("perk %s waits on system %s, which TODO §14 does not list" % [id, t.get("system")])
	if unaccounted > 5:
		_fail("... and %d more perks with no mechanics and no triage entry" % (unaccounted - 5))
	_done()


## P3 Task 2: weapons, armour and the body — what the probes cannot reach.
func _check_p3_weapons() -> void:
	var held: Dictionary = SpellMeasure._hold_still(0)
	var P: int = CombatManager.Team.PLAYER
	var E: int = CombatManager.Team.ENEMY
	# Still Standing: a killing blow leaves 1 HP once a fight, not twice; the
	# next fight has it again.
	for fight in 2:
		SpellMeasure._clear_field(grid)
		var me: CombatUnit = _blow_unit(P, Vector2i(5, 5), ["still_standing"], "iron_sword", [])
		CombatManager.all_units = [me]
		me.current_hp = 10
		CombatManager.apply_damage(me, 50, "physical", null)
		if me.current_hp != 1:
			_fail("Still Standing (fight %d): a killing blow left %d HP, wanted 1" % [fight + 1, me.current_hp])
		CombatManager.apply_damage(me, 50, "physical", null)
		if me.current_hp > 0:
			_fail("Still Standing (fight %d) saved its owner twice" % (fight + 1))
	# Water over Stone: three foes adjacent, +10 dodge (5 per foe beyond the first).
	var dodges: Array[int] = []
	for perks in [[], ["water_over_stone"]]:
		SpellMeasure._clear_field(grid)
		var me: CombatUnit = _blow_unit(P, Vector2i(5, 5), perks, "iron_sword", [])
		var everyone: Array[Node] = [me]
		for at in [Vector2i(4, 5), Vector2i(6, 5), Vector2i(5, 4)]:
			everyone.append(_blow_unit(E, at, [], "iron_sword", []))
		CombatManager.all_units = everyone
		dodges.append(me.get_dodge())
	if dodges[1] - dodges[0] != 10:
		_fail("Water over Stone with 3 foes adjacent gave %+d dodge, wanted +10" % (dodges[1] - dodges[0]))
	# Unmovable Object: a push moves it nowhere.
	SpellMeasure._clear_field(grid)
	var rock: CombatUnit = _blow_unit(P, Vector2i(5, 5), ["unmovable_object"], "iron_sword", [])
	var shover: CombatUnit = _blow_unit(E, Vector2i(6, 5), [], "iron_sword", [])
	CombatManager.all_units = [rock, shover]
	CombatManager.reposition(rock, {"mode": "push", "tiles": 1}, shover)
	if rock.grid_position != Vector2i(5, 5):
		_fail("Unmovable Object was pushed to %s" % rock.grid_position)
	# Intimidating Force on an ENEMY (Review Focus 1): the party member beside
	# it loses 3 initiative, the enemy's own ally beside it loses nothing.
	var inits: Array[int] = []
	for perks in [[], ["intimidating_force"]]:
		SpellMeasure._clear_field(grid)
		var brute: CombatUnit = _blow_unit(E, Vector2i(5, 5), perks, "iron_sword", [])
		var hero: CombatUnit = _blow_unit(P, Vector2i(4, 5), [], "iron_sword", [])
		var friend: CombatUnit = _blow_unit(E, Vector2i(6, 5), [], "iron_sword", [])
		CombatManager.all_units = [brute, hero, friend]
		inits.append(hero.get_initiative())
		inits.append(friend.get_initiative())
	if inits[2] - inits[0] != -3 or inits[3] != inits[1]:
		_fail("Intimidating Force on an enemy: hero %+d, its own ally %+d initiative; wanted -3 and 0"
			% [inits[2] - inits[0], inits[3] - inits[1]])
	# Welltempered: a 2-turn stun lasts 1; Damage Control soaks 10% of max HP a hit.
	SpellMeasure._clear_field(grid)
	var calm: CombatUnit = _blow_unit(P, Vector2i(5, 5), ["welltempered", "damage_control"], "iron_sword", [])
	CombatManager.all_units = [calm]
	CombatManager._apply_status_effect(calm, "Stunned", 2, 0, null)
	for e in calm.status_effects:
		if str(e.get("status", "")) == "Stunned" and int(e.get("duration", 0)) != 1:
			_fail("Welltempered: a 2-turn stun lasts %d turns, wanted 1" % int(e["duration"]))
	CombatManager.apply_damage(calm, 150, "physical", null)
	if calm.current_hp != 950:
		_fail("Damage Control (max HP 1000) took a 150 hit down to %d HP, wanted 950" % calm.current_hp)
	SpellMeasure._clear_field(grid)
	SpellMeasure._let_go(held)
	_done()


## P3 Task 3: the elemental schools — what the probes cannot reach.
func _check_p3_schools() -> void:
	var held: Dictionary = SpellMeasure._hold_still(0)
	var P: int = CombatManager.Team.PLAYER
	var E: int = CombatManager.Team.ENEMY
	SpellMeasure._clear_field(grid)
	# The Sky Leans In: +1 range and +1 area on an Air spell, nothing on a Fire one.
	var mage: CombatUnit = _blow_unit(P, Vector2i(5, 5), ["the_sky_leans_in", "feed_the_fire"], "", [])
	var burning: CombatUnit = _blow_unit(E, Vector2i(7, 5), [], "", [])
	var cold: CombatUnit = _blow_unit(E, Vector2i(9, 5), [], "", [])
	CombatManager.all_units = [mage, burning, cold]
	for id in ["air_bomb", "fireball"]:
		var base: Dictionary = CombatManager.get_spell(id)
		var grown: Dictionary = CombatManager.spell_as_cast_by(mage, base)
		var d_range: int = int(grown.get("range", 0)) - int(base.get("range", 0))
		var d_area: int = int(grown.get("area", {}).get("size", 0)) - int(base.get("area", {}).get("size", 0))
		var want: int = 1 if id == "air_bomb" else 0
		if d_range != want or d_area != want:
			_fail("The Sky Leans In on %s: range %+d, area %+d; wanted %+d each" % [id, d_range, d_area, want])
	# Feed the Fire: x1.2 Fire spell damage against a Burning foe only.
	CombatManager._apply_status_effect(burning, "Burning", 3, 0, null)
	var fire: Dictionary = CombatManager.get_spell("fireball")
	var mults: Array[float] = []
	for foe in [burning, cold]:
		mage.perk_attack_target = foe
		mults.append(ValuePaths.apply_to(mage, "stat.spell_damage", 1.0, fire))
	mage.perk_attack_target = null
	if not is_equal_approx(mults[0], 1.2) or not is_equal_approx(mults[1], 1.0):
		_fail("Feed the Fire: x%s against a burning foe, x%s against a cold one; wanted x1.2 and x1"
			% [mults[0], mults[1]])
	# Spring of Life: the first ally to fall rises; the second stays down.
	SpellMeasure._clear_field(grid)
	var healer: CombatUnit = _blow_unit(P, Vector2i(5, 5), ["spring_of_life"], "", [])
	var first: CombatUnit = _blow_unit(P, Vector2i(6, 5), [], "", [])
	var second: CombatUnit = _blow_unit(P, Vector2i(4, 5), [], "", [])
	CombatManager.all_units = [healer, first, second]
	if "--debug-p3" in OS.get_cmdline_user_args():
		CombatManager.combat_log.connect(func(m): print("   log: ", m))
		print("   healer statuses: ", healer.status_effects.map(func(e): return e.get("status")))
	CombatManager._start_bleed_out(first)
	CombatManager._start_bleed_out(second)
	if first.is_bleeding_out or first.current_hp <= 0:
		_fail("Spring of Life: the first ally to fall did not rise")
	if not second.is_bleeding_out:
		_fail("Spring of Life raised a second ally in one fight")
	SpellMeasure._clear_field(grid)
	SpellMeasure._let_go(held)
	_done()


## P3 Task 4: summons, spreading spells and refunds — what the probes cannot reach.
func _check_p3_magic() -> void:
	var held: Dictionary = SpellMeasure._hold_still(0)
	var P: int = CombatManager.Team.PLAYER
	var E: int = CombatManager.Team.ENEMY
	# Two summoning perks on one owner add, each narrowed by the summon's school:
	# Empowered Creatures (+15 accuracy, all) and Legion Tactics (+10, Black).
	SpellMeasure._clear_field(grid)
	var owner: CombatUnit = _blow_unit(P, Vector2i(5, 5), ["empowered_creatures", "legion_tactics"], "", [])
	var dark: CombatUnit = _blow_unit(P, Vector2i(6, 5), [], "", [])
	var bright: CombatUnit = _blow_unit(P, Vector2i(4, 5), [], "", [])
	dark.summoner_id = owner.get_instance_id()
	bright.summoner_id = owner.get_instance_id()
	dark.set_meta("summon_schools", ["black", "summoning"])
	bright.set_meta("summon_schools", ["fire", "summoning"])
	CombatManager.all_units = [owner, dark, bright]
	var plus_dark: int = int(ValuePaths.apply_to(dark, "stat.accuracy", 0.0, {}))
	var plus_bright: int = int(ValuePaths.apply_to(bright, "stat.accuracy", 0.0, {}))
	if plus_dark != 25 or plus_bright != 15:
		_fail("summoning perks: a Black summon +%d accuracy, a Fire one +%d; wanted +25 and +15"
			% [plus_dark, plus_bright])
	# Residual Power: a cast gives back 5-10% of the mana it cost.
	var ritualist: CombatUnit = _blow_unit(P, Vector2i(5, 5), ["residual_power"], "", [])
	CombatManager.all_units = [ritualist]
	ritualist.max_mana = 500
	var seen: Dictionary = {}
	CombatManager.measure_mode = false  # pick_one takes the first in measure mode
	for i in 30:
		ritualist.current_mana = 0
		CombatManager._announce_cast(ritualist, {"success": true, "spell": {"schools": []},
			"mana_cost": 100})
		seen[ritualist.current_mana] = true
	CombatManager.measure_mode = true
	for got in seen:
		if int(got) < 5 or int(got) > 10:
			_fail("Residual Power gave back %d of 100 mana; wanted 5-10" % int(got))
	if seen.size() < 2:
		_fail("Residual Power gave back the same %s every time; wanted a range" % str(seen.keys()))
	# Widened Grace: a single-target heal also heals the ally beside the one
	# aimed at, at half; an enemy beside it is not healed.
	SpellMeasure._clear_field(grid)
	var healer: CombatUnit = _blow_unit(P, Vector2i(5, 5), ["widened_grace"], "", [])
	var aimed: CombatUnit = _blow_unit(P, Vector2i(5, 7), [], "", [])
	var beside: CombatUnit = _blow_unit(P, Vector2i(6, 7), [], "", [])
	var foe: CombatUnit = _blow_unit(E, Vector2i(4, 7), [], "", [])
	CombatManager.all_units = [healer, aimed, beside, foe]
	var c: Dictionary = healer.character_data
	c["skills"]["earth_magic"] = 1
	c["skills"]["white_magic"] = 1
	c["known_spells"] = ["herbal_remedy"]
	CharacterSystem.update_derived_stats(c)
	healer.max_mana = 200
	healer.current_mana = 200
	for u in [aimed, beside, foe]:
		u.current_hp = 400
	CombatManager.turn_order = [healer, foe]
	CombatManager.current_unit_index = 0
	healer.actions_remaining = 2
	CombatManager.cast_spell(healer, "herbal_remedy", aimed.grid_position)
	var healed_aimed: int = aimed.current_hp - 400
	var healed_beside: int = beside.current_hp - 400
	if healed_aimed <= 0 or healed_beside <= 0 or absi(healed_beside * 2 - healed_aimed) > 2 \
			or foe.current_hp != 400:
		_fail("Widened Grace: healed the aimed ally %d, the one beside %d, the enemy beside %d; wanted half beside, none to the enemy"
			% [healed_aimed, healed_beside, foe.current_hp - 400])
	SpellMeasure._clear_field(grid)
	SpellMeasure._let_go(held)
	_done()


## P3 Task 5: leadership, medicine, learning — what the probes cannot reach.
func _check_p3_social() -> void:
	var held: Dictionary = SpellMeasure._hold_still(0)
	var P: int = CombatManager.Team.PLAYER
	var E: int = CombatManager.Team.ENEMY
	# The Company You Keep (Review Focus 1): +2 accuracy to the holder's side,
	# on the party and on an enemy leader's side alike, gone once it falls.
	for side in [P, E]:
		var other_side: int = E if side == P else P
		var accs: Array[int] = []
		for perks in [[], ["the_company_you_keep"]]:
			SpellMeasure._clear_field(grid)
			var leader: CombatUnit = _blow_unit(side, Vector2i(5, 5), perks, "iron_sword", [])
			var friend: CombatUnit = _blow_unit(side, Vector2i(6, 5), [], "iron_sword", [])
			var foe: CombatUnit = _blow_unit(other_side, Vector2i(4, 5), [], "iron_sword", [])
			CombatManager.all_units = [leader, friend, foe]
			accs.append(friend.get_accuracy())
			accs.append(foe.get_accuracy())
			if not perks.is_empty():
				CombatManager._start_bleed_out(leader)
				accs.append(friend.get_accuracy())
		if accs[2] - accs[0] != 2 or accs[3] != accs[1] or accs[4] != accs[0]:
			_fail("The Company You Keep (side %d): friend %+d, foe %+d, friend once it fell %+d; wanted +2, 0, 0"
				% [side, accs[2] - accs[0], accs[3] - accs[1], accs[4] - accs[0]])
	# Preventive Care: as the fight begins, every ally gets a shield of 10% max HP.
	SpellMeasure._clear_field(grid)
	var medic: CombatUnit = _blow_unit(P, Vector2i(5, 5), [], "", [])
	var patient: CombatUnit = _blow_unit(P, Vector2i(7, 5), [], "", [])
	CombatManager.all_units = [medic, patient]
	patient.temp_hp = 0
	medic.character_data["perks"] = ["preventive_care"]
	CombatManager.prepare_unit_for_combat(medic)
	var want: int = int(patient.character_data.get("derived", {}).get("max_hp", 0) * 0.1)
	if want <= 0 or patient.temp_hp != want:
		_fail("Preventive Care: the ally's shield is %d, wanted 10%% of max HP (%d)" % [patient.temp_hp, want])
	# Know the Pattern: +10 accuracy against a foe its side has examined only.
	SpellMeasure._clear_field(grid)
	var scholar: CombatUnit = _blow_unit(P, Vector2i(5, 5), ["know_the_pattern"], "iron_sword", [])
	var studied: CombatUnit = _blow_unit(E, Vector2i(6, 5), [], "iron_sword", [])
	var unknown: CombatUnit = _blow_unit(E, Vector2i(4, 5), [], "iron_sword", [])
	CombatManager.all_units = [scholar, studied, unknown]
	CombatManager.examine_unit(scholar, studied)
	var vs: Array[int] = []
	for foe in [studied, unknown]:
		scholar.perk_attack_target = foe
		vs.append(scholar.get_accuracy())
	scholar.perk_attack_target = null
	if vs[0] - vs[1] != 10:
		_fail("Know the Pattern: %+d accuracy against the examined foe over the other; wanted +10" % (vs[0] - vs[1]))
	SpellMeasure._clear_field(grid)
	SpellMeasure._let_go(held)
	_done()


## P3 Task 6: the world values — each hook once without the perk changes
## nothing (Review Focus 4), and once with it changes what the perk says.
## The party, gold and investments are this check's own and put back after.
func _check_p3_world() -> void:
	var saved_party: Array[Dictionary] = CharacterSystem.party.duplicate()
	var saved_gold: int = GameState.get_gold()
	var saved_investments: Dictionary = GameState.investments.duplicate(true)
	var member: Dictionary = CharacterSystem.create_blank_character()
	member["name"] = "Ledger"
	CharacterSystem.update_derived_stats(member)
	CharacterSystem.party.clear()
	CharacterSystem.party.append(member)
	var merc: String = str(CompanionSystem.get_all_definitions().keys()[0])
	var weapon: String = ItemSystem.generate_weapon("", "common", "", "", "animal")
	var reading := func() -> Dictionary:
		GameState.gold = 1000
		var a: int = GameState.get_gold()
		GameState.gold = 10000
		var b: int = ShopSystem.daily_gold()
		GameState.gold = 100
		var c: int = ShopSystem.daily_gold()
		GameState.gold = a
		return {"discount": ShopSystem._get_total_discount(), "restock": ShopSystem.restock_days(),
			"slots": ShopSystem.investment_slots(), "return": ShopSystem.investment_return(),
			"gold_rich": b, "gold_poor": c, "merc": CompanionSystem.get_recruit_cost(merc),
			"wear": _wear_of(member, weapon)}
	var plain: Dictionary = reading.call()
	# Without the perks every hook is the game's own number.
	var own: Dictionary = {"restock": ShopSystem.RESTOCK_DAYS,
		"slots": ShopSystem.INVESTMENT_MAX_OUTSTANDING, "return": ShopSystem.INVESTMENT_RETURN,
		"gold_rich": 0, "gold_poor": 0}
	for key in own:
		if not is_equal_approx(float(plain[key]), float(own[key])):
			_fail("world hook %s without the perk is %s, wanted the game's %s" % [key, plain[key], own[key]])
	member["perks"] = ["merchant_prince", "preferred_customer", "hired_help",
		"diversified_portfolio", "trade_empire", "quartermaster"]
	CharacterSystem.update_derived_stats(member)
	var held: Dictionary = reading.call()
	var want: Dictionary = {"discount": minf(plain.discount + 0.10, 0.50), "restock": 5, "slots": 3,
		"return": 2.0, "gold_rich": 300, "gold_poor": 50,
		"merc": maxi(10, int(plain.merc * 0.85)) if plain.merc > 10 else plain.merc,
		"wear": int(floor(ceil(_wear_fragility(weapon)) * 0.7))}
	for key in want:
		if absf(float(held[key]) - float(want[key])) > 1.0 + (0.0 if key != "merc" else float(plain.merc) * 0.01):
			_fail("world hook %s with the perk is %s, wanted %s (without: %s)"
				% [key, held[key], want[key], plain[key]])
	if int(held.wear) >= int(plain.wear):
		_fail("Quartermaster: a blow wore the weapon %d with the perk, %d without; wanted less"
			% [held.wear, plain.wear])
	if "--debug-p3" in OS.get_cmdline_user_args():
		print("   world plain ", plain, "\n   world held  ", held)
	CharacterSystem.party.clear()
	CharacterSystem.party.append_array(saved_party)
	GameState.gold = saved_gold
	GameState.investments = saved_investments
	_done()


## The durability `member` loses on one blow with `weapon` (a generated id),
## through CombatManager._deduct_weapon_durability.
func _wear_of(member: Dictionary, weapon: String) -> int:
	ItemSystem._set_equipped_item(member, "weapon_main", weapon)
	var unit := CombatUnit.new()
	add_child(unit)
	unit.init_from_character(member, CombatManager.Team.PLAYER)
	unit.character_data = member
	ItemSystem.update_item_durability(weapon, 1000)
	CombatManager._deduct_weapon_durability(unit)
	var lost: int = 1000 - int(ItemSystem.get_item(weapon).get("durability", 1000))
	unit.queue_free()
	return lost


func _wear_fragility(weapon: String) -> float:
	return ItemSystem.get_item_fragility(ItemSystem.get_item(weapon))


## P3 Task 7: the cross perks — what the probes cannot reach.
func _check_p3_cross() -> void:
	var held: Dictionary = SpellMeasure._hold_still(0)
	var P: int = CombatManager.Team.PLAYER
	var E: int = CombatManager.Team.ENEMY
	# Phalanx Fighter: +15% armour to an adjacent ally only with spear AND shield.
	var gains: Array[int] = []
	for kit in [["wooden_spear", false], ["wooden_spear", true], ["iron_sword", true]]:
		SpellMeasure._clear_field(grid)
		var hoplite: CombatUnit = _blow_unit(P, Vector2i(5, 5), ["phalanx_fighter"], str(kit[0]), [])
		if bool(kit[1]):
			ItemSystem._set_equipped_item(hoplite.character_data, "weapon_off", _a_shield())
		var mate: CombatUnit = _blow_unit(P, Vector2i(6, 5), [], "", ["sheet_armor"])
		var far: CombatUnit = _blow_unit(P, Vector2i(9, 5), [], "", ["sheet_armor"])
		CombatManager.all_units = [hoplite, mate, far]
		gains.append(mate.get_armor() - far.get_armor())
	var base_armor: int = _blow_unit(P, Vector2i(2, 2), [], "", ["sheet_armor"]).character_data["derived"]["armor"]
	var want: int = int(base_armor * 0.15)
	if gains[0] != 0 or gains[1] != want or gains[2] != 0 or want <= 0:
		_fail("Phalanx Fighter: adjacent ally +%d (spear only), +%d (spear and shield), +%d (sword and shield); wanted 0, %d, 0"
			% [gains[0], gains[1], gains[2], want])
	# Storm Summoner: a summon's aura hurts the enemy beside it, on the summon's
	# turn, for 10% of the OWNER's spellpower; the owner itself wears no aura.
	SpellMeasure._clear_field(grid)
	var owner: CombatUnit = _blow_unit(P, Vector2i(2, 5), ["storm_summoner"], "", [])
	owner.character_data["derived"]["spellpower"] = 80
	var imp: CombatUnit = _blow_unit(P, Vector2i(6, 5), [], "", [])
	imp.summoner_id = owner.get_instance_id()
	imp.set_meta("summon_schools", ["air", "summoning"])
	imp.character_data["derived"]["spellpower"] = 0
	var foe: CombatUnit = _blow_unit(E, Vector2i(7, 5), [], "", [])
	var by_owner: CombatUnit = _blow_unit(E, Vector2i(3, 5), [], "", [])
	CombatManager.all_units = [owner, imp, foe, by_owner]
	CombatManager._process_auras(owner)
	CombatManager._process_auras(imp)
	if foe.current_hp != 1000 - 8 or by_owner.current_hp != 1000:
		_fail("Storm Summoner: the enemy beside the summon lost %d, the one beside the owner %d; wanted 8 and 0"
			% [1000 - foe.current_hp, 1000 - by_owner.current_hp])
	SpellMeasure._clear_field(grid)
	SpellMeasure._let_go(held)
	_done()


## A shield's item id, whatever the data calls the first one.
func _a_shield() -> String:
	for id in ItemSystem.get_all_item_ids():
		if str(ItemSystem.get_item(id).get("type", "")) == "shield":
			return str(id)
	return ""


## P3 final review: each finding through the real path, not the hook alone.
func _check_p3_review() -> void:
	var held: Dictionary = SpellMeasure._hold_still(0)
	var P: int = CombatManager.Team.PLAYER
	var E: int = CombatManager.Team.ENEMY
	# 1. The Sky Leans In reaches farther in get_spell_targets (what the arena
	#    highlights and the AI aims with), not only in the cast.
	var reach: Array[int] = []
	for perks in [[], ["the_sky_leans_in"]]:
		SpellMeasure._clear_field(grid)
		var mage: CombatUnit = _blow_unit(P, Vector2i(10, 10), perks, "", [])
		CombatManager.all_units = [mage]
		reach.append(CombatManager.get_spell_targets(mage, "air_bomb").size())
	if reach[1] <= reach[0]:
		_fail("The Sky Leans In: get_spell_targets offers %d tiles with it, %d without; wanted more" % [reach[1], reach[0]])
	# 2. one_source: a first Phalanx holder without a spear does not use up the
	#    aura for a second holder who has spear and shield.
	SpellMeasure._clear_field(grid)
	var swordsman: CombatUnit = _blow_unit(P, Vector2i(5, 5), ["phalanx_fighter"], "iron_sword", [])
	ItemSystem._set_equipped_item(swordsman.character_data, "weapon_off", _a_shield())
	var hoplite: CombatUnit = _blow_unit(P, Vector2i(7, 5), ["phalanx_fighter"], "wooden_spear", [])
	ItemSystem._set_equipped_item(hoplite.character_data, "weapon_off", _a_shield())
	var mate: CombatUnit = _blow_unit(P, Vector2i(6, 5), [], "", ["sheet_armor"])
	var far: CombatUnit = _blow_unit(P, Vector2i(12, 5), [], "", ["sheet_armor"])
	CombatManager.all_units = [swordsman, hoplite, mate, far]
	if mate.get_armor() - far.get_armor() != 3:
		_fail("Phalanx Fighter with two holders (sword first, spear second): the shared ally gets +%d armour; wanted +3"
			% (mate.get_armor() - far.get_armor()))
	# 3. Spring of Life through a real fall: the risen ally is not then put
	#    bleeding out (no unit_bleeding_out for it after it rose).
	SpellMeasure._clear_field(grid)
	var healer: CombatUnit = _blow_unit(P, Vector2i(5, 5), ["spring_of_life"], "", [])
	var fallen: CombatUnit = _blow_unit(P, Vector2i(6, 5), [], "", [])
	CombatManager.all_units = [healer, fallen]
	var bled: Array = []
	var on_bleed := func(u, _t): bled.append(u)
	CombatManager.unit_bleeding_out.connect(on_bleed)
	CombatManager.apply_damage(fallen, 5000, "physical", null)
	CombatManager.unit_bleeding_out.disconnect(on_bleed)
	if fallen.is_bleeding_out or fallen.current_hp <= 0 or fallen in bled:
		_fail("Spring of Life on a real fall: bleeding out %s, HP %d, announced bleeding out %s; wanted risen and not announced"
			% [fallen.is_bleeding_out, fallen.current_hp, fallen in bled])
	# 4. Limits come back: once a fight returns in the next fight (a new unit
	#    from the same sheet, as every fight builds them); once a turn returns
	#    at the carrier's next turn.
	var sheet: Dictionary = healer.character_data
	var again: CombatUnit = CombatUnit.new()
	add_child(again)
	again.init_from_character(sheet, P)
	StatusMeasure._place(again, grid, Vector2i(5, 7))
	again.max_hp = 1000
	again.current_hp = 1000
	CombatManager.prepare_unit_for_combat(again)
	var next_fallen: CombatUnit = _blow_unit(P, Vector2i(6, 7), [], "", [])
	CombatManager.all_units = [again, next_fallen]
	CombatManager.apply_damage(next_fallen, 5000, "physical", null)
	if next_fallen.is_bleeding_out:
		_fail("Spring of Life did not come back in the next fight")
	SpellMeasure._clear_field(grid)
	var dread: CombatUnit = _blow_unit(P, Vector2i(5, 5), ["what_the_mind_clings_to"], "", [])
	var foes: Array[CombatUnit] = []
	for i in 3:
		foes.append(_blow_unit(E, Vector2i(7 + i, 5), [], "", []))
	CombatManager.all_units = [dread, foes[0], foes[1], foes[2]]
	var land := func(foe: CombatUnit) -> void:
		CombatManager._fire_status_event(dread, "spell_lands", {"source": foe, "schools": ["black"],
			"did": ["status"], "spell": {}})
	land.call(foes[0])
	land.call(foes[1])
	CombatManager.turn_order = [dread]
	CombatManager.current_unit_index = 0
	CombatManager._start_current_turn()
	land.call(foes[2])
	var feared: Array = foes.map(func(f): return f.has_status("Feared"))
	if feared != [true, false, true]:
		_fail("What the Mind Clings To (once a turn): Feared on %s; wanted [true, false, true]" % str(feared))
	# 5. A Black summon made by a real summoning spell has Tough Flesh's HP
	#    from the moment it appears.
	var hps: Array[int] = []
	var owner_hp: int = 0
	for perks in [[], ["tough_flesh"]]:
		SpellMeasure._clear_field(grid)
		var caller: CombatUnit = _blow_unit(P, Vector2i(5, 5), perks, "", [])
		var c: Dictionary = caller.character_data
		var spell: Dictionary = CombatManager.get_spell("skeleton")
		c["skills"]["black_magic"] = maxi(1, int(spell.get("level", 1)))
		c["skills"]["summoning"] = maxi(1, int(spell.get("level", 1)))
		c["known_spells"] = ["skeleton"]
		CharacterSystem.update_derived_stats(c)
		owner_hp = int(c["derived"].get("max_hp", 0))
		caller.max_mana = 999
		caller.current_mana = 999
		CombatManager.all_units = [caller]
		CombatManager.turn_order = [caller]
		CombatManager.current_unit_index = 0
		caller.actions_remaining = 2
		CombatManager.cast_spell(caller, "skeleton", Vector2i(7, 5))
		var made: Array = CombatManager.all_units.filter(func(u): return u != caller and "summoner_id" in u \
			and int(u.summoner_id) == caller.get_instance_id())
		hps.append(made[0].max_hp if not made.is_empty() else -1)
	if hps[0] < 0 or hps[1] - hps[0] != int(owner_hp * 0.15):
		_fail("Tough Flesh on a real Black summon: max HP %d with, %d without; wanted +%d at once"
			% [hps[1], hps[0], int(owner_hp * 0.15)])
	SpellMeasure._clear_field(grid)
	SpellMeasure._let_go(held)
	_done()


## --write-p3-changes=<group>: measure the traced perks, those the changes
## name and every perk the triage names, and write what differs from the
## baseline as changed by every other group into perk_changes_p3.json.
func _write_p3_changes(group: String) -> void:
	var ruling: String = ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--ruling="):
			ruling = arg.trim_prefix("--ruling=")
	var saved: Dictionary = _read_json(BASELINE_PATH)
	var changes: Dictionary = _changes(group)
	var ids: Array = (saved.get("entries", {}) as Dictionary).keys()
	for id in changes.keys() + (_read_json(P3_TRIAGE_PATH).get("perks", {}) as Dictionary).keys():
		if not id in ids:
			ids.append(id)
	ids.sort()
	var entries: Dictionary = {}
	for id in ids:
		var want: Dictionary = (saved.get("entries", {}).get(id, {}) as Dictionary).duplicate(true)
		for path in changes.get(id, {}):
			if changes[id][path] == null:
				want.erase(path)
			else:
				want[path] = changes[id][path]
		var got: Dictionary = JSON.parse_string(JSON.stringify(PerkMeasure.measure(self, grid, id)))
		await get_tree().process_frame
		for k in want.keys() + got.keys():
			if str(want.get(k, "<none>")) != str(got.get(k, "<none>")):
				if not entries.has(id):
					entries[id] = {}
				entries[id][k] = got.get(k, null)
	var out: Dictionary = _read_json(P3_CHANGES_PATH)
	if not out.has("groups"):
		out["groups"] = {}
	if entries.is_empty():
		out["groups"].erase(group)
	else:
		out["groups"][group] = {"ruling": ruling, "entries": entries}
	var f := FileAccess.open(P3_CHANGES_PATH, FileAccess.WRITE)
	f.store_string(JSON.stringify(out, "\t", true) + "\n")
	f.close()
	print("  wrote %s group %s (%d perks)" % [P3_CHANGES_PATH, group, entries.size()])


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
