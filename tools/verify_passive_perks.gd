extends Node
## Headless verification for the passive perk effects engine.
##
## Run: godot --headless res://tools/verify_passive_perks.tscn
##
## Every check here grants a real perk to a real character and asserts a number
## moved. That is the whole point: the failure mode this engine exists to end is
## an effect that is stored, summed, and never read — which looks identical to a
## working effect from anywhere except the number on the other end.
##
## Exits non-zero if any assertion fails.

var failures: int = 0


func _ready() -> void:
	_check_unconditional_stat_bonus()
	_check_resistances()
	_check_heavy_armor_training()
	_check_armored_skin()
	_check_no_double_wiring()
	_check_effect_stats_are_derived()

	# Checks on a real field: conditions, the perks still wired by id, and
	# a probe perk where no shipped perk uses a condition yet.
	_setup_field()
	_check_conditional_bonus()
	_check_vocabulary_is_closed()
	_check_armour_conditions()
	_check_first_attack_conditions()
	_check_target_conditions()
	_check_terrain_condition()
	_check_conditional_crit_reaches_the_getter()
	_check_living_fortress()
	_check_shield_wall()
	_check_unbroken_stops_at_a_quarter()
	_check_stat_modifiers_tick_once()
	_check_rousing_display_sorts_round_one()
	_check_downed_and_actionless_units_tick()
	_check_avatar_of_the_wind_reaches_every_ally()
	_check_borrowed_opening_waits_for_the_attack()
	_check_a_held_focus_is_still_unarmed()
	_check_every_opening_wants_a_debuff()
	_teardown_field()

	if failures > 0:
		printerr("VERIFY FAILED: %d problem(s)" % failures)
		get_tree().quit(1)
	else:
		print("VERIFY OK")
		get_tree().quit(0)


func _fail(message: String) -> void:
	printerr("  FAIL: ", message)
	failures += 1


## A character with nothing on it but the baseline, so any change is the perk's.
func _blank() -> Dictionary:
	var character: Dictionary = CharacterSystem.create_blank_character()
	CharacterSystem.update_derived_stats(character)
	return character


func _grant(character: Dictionary, perk_id: String) -> void:
	PerkSystem.grant_perk(character, perk_id)
	CharacterSystem.update_derived_stats(character)


## calm_mind: "+15% to all mental saving throws".
func _check_unconditional_stat_bonus() -> void:
	var character := _blank()
	var before: float = character.derived.get("mental_resistance_pct", 0.0)
	_grant(character, "calm_mind")
	var after: float = character.derived.get("mental_resistance_pct", 0.0)
	if after - before != 15.0:
		_fail("calm_mind: mental_resistance_pct moved %.1f, expected 15" % (after - before))

	# And the stat has to reach the roll, not just the sheet.
	# This used to sample CombatManager._perform_save_roll(), which SaveSystem
	# replaced on 2026-09-12. The call then died with a SCRIPT ERROR that
	# aborted this function only — the verifier still printed VERIFY OK, so the
	# half of the check that mattered had not run for a month. SaveSystem
	# exposes the exact odds, so assert those instead of sampling.
	var unit := CombatUnit.new()
	unit.character_data = _blank()
	var plain: float = SaveSystem.success_chance(unit, "focus", 15)
	unit.character_data = character
	var boosted: float = SaveSystem.success_chance(unit, "focus", 15)
	unit.free()
	if boosted <= plain:
		_fail("calm_mind: Focus save odds %.2f with the perk, %.2f without — the bonus is "
			% [boosted, plain] + "not reaching the roll")


## aegis_of_tranquility and stone_body write into derived.resistances.
func _check_resistances() -> void:
	var character := _blank()
	_grant(character, "aegis_of_tranquility")
	var resists: Dictionary = character.derived.get("resistances", {})
	# The four elemental damage types: `water`, `air` and `earth` were damage
	# types once and are magic SCHOOLS now, their damage arriving as ice,
	# lightning or impact.
	for element in ["fire", "ice", "lightning", "space"]:
		if resists.get(element, 0) != 20:
			_fail("aegis_of_tranquility: %s resistance is %s, expected 20"
				% [element, resists.get(element, 0)])

	var other := _blank()
	_grant(other, "stone_body")
	var other_resists: Dictionary = other.derived.get("resistances", {})
	if other_resists.get("bleed", 0) != 25:
		_fail("stone_body: bleed resistance is %s, expected 25" % other_resists.get("bleed", 0))


## Heavy Armor Training: "Reduce movement and dodge penalties from heavy armor
## by 50%." Chainmail (heavy, Dodge -5) costs only -2 with the perk; a light
## piece's penalty (generated leather armour, Dodge -3) is untouched.
func _check_heavy_armor_training() -> void:
	var plain := _blank()
	var bare_dodge: int = int(plain.derived.get("dodge", 0))
	plain["equipment"]["chest"] = "chainmail"
	CharacterSystem.update_derived_stats(plain)
	var mail_cost: int = int(plain.derived.get("dodge", 0)) - bare_dodge
	if mail_cost >= 0:
		_fail("heavy_armor_training: chainmail costs no Dodge to begin with (%d)" % mail_cost)
	var trained := _blank()
	trained["equipment"]["chest"] = "chainmail"
	_grant(trained, "heavy_armor_training")
	var trained_cost: int = int(trained.derived.get("dodge", 0)) - bare_dodge
	if trained_cost != mail_cost - roundi(mail_cost * 0.5):
		_fail("heavy_armor_training: chainmail costs %d Dodge with the perk, %d without — expected half"
			% [trained_cost, mail_cost])
	# Light armour keeps its penalty.
	var leather: String = ItemSystem.generate_armor("armor", "common", "leather", "common")
	var light_plain := _blank()
	light_plain["equipment"]["chest"] = leather
	CharacterSystem.update_derived_stats(light_plain)
	var light_trained := _blank()
	light_trained["equipment"]["chest"] = leather
	_grant(light_trained, "heavy_armor_training")
	if light_plain.derived.get("dodge", 0) != light_trained.derived.get("dodge", 0):
		_fail("heavy_armor_training: changed a LIGHT armour's Dodge penalty")
	# The movement half (2026-12-10: heavy body armour costs 1 movement).
	# Chainmail's -1 halves to 0, rounded in the wearer's favour; a light
	# cuirass from the same base is not slowed at all.
	var bare_move: int = int(_blank().derived.get("movement", 0))
	var mail_move: int = int(plain.derived.get("movement", 0)) - bare_move
	if mail_move != -1:
		_fail("heavy_armor_training: chainmail costs %d movement, expected -1" % mail_move)
	var trained_move: int = int(trained.derived.get("movement", 0)) - bare_move
	if trained_move != 0:
		_fail("heavy_armor_training: chainmail costs %d movement with the perk, expected 0"
			% trained_move)
	if int(light_plain.derived.get("movement", 0)) != bare_move:
		_fail("heavy_armor_training: a LIGHT cuirass costs movement (%d)"
			% (int(light_plain.derived.get("movement", 0)) - bare_move))
	var iron: String = ItemSystem.generate_armor("armor", "common", "iron", "common")
	if int(ItemSystem.get_item(iron).get("stats", {}).get("movement", 0)) != -1:
		_fail("heavy_armor_training: a generated iron cuirass has no movement penalty (%s)"
			% str(ItemSystem.get_item(iron).get("stats", {})))


## Armored Skin: "When wearing heavy armor, gain +10% resistance to all
## elemental damage." Nothing out of armour or in light armour; +10 to fire,
## ice, lightning and space in any heavy piece.
func _check_armored_skin() -> void:
	var character := _blank()
	_grant(character, "armored_skin")
	if character.derived.get("resistances", {}).get("fire", 0) != 0:
		_fail("armored_skin: fire resistance without any armour on")
	character["equipment"]["chest"] = "leather_vest"
	CharacterSystem.update_derived_stats(character)
	if character.derived.get("resistances", {}).get("fire", 0) != 0:
		_fail("armored_skin: fire resistance in light armour")
	character["equipment"]["head"] = "iron_helmet"
	CharacterSystem.update_derived_stats(character)
	var resists: Dictionary = character.derived.get("resistances", {})
	for element in ["fire", "ice", "lightning", "space"]:
		if resists.get(element, 0) != 10:
			_fail("armored_skin: %s resistance in heavy armour is %s, expected 10"
				% [element, resists.get(element, 0)])


## patient_aim only pays out when the conditions hold: a fight hold with an
## `if`, never baked into the sheet.
func _check_conditional_bonus() -> void:
	var character := _blank()
	var plain_acc: int = int(character.derived.get("accuracy", 0))
	_grant(character, "patient_aim")
	if int(character.derived.get("accuracy", 0)) != plain_acc:
		_fail("patient_aim: a conditional bonus leaked into the sheet")
	var archer := _make_unit(Vector2i(1, 6), 0, ["patient_aim"])
	var plain := _make_unit(Vector2i(1, 7), 0)
	CombatManager.prepare_unit_for_combat(archer)
	# A sword in hand (the probe default), so wielding_ranged fails: no bonus.
	if archer.get_accuracy() != plain.get_accuracy():
		_fail("patient_aim: paid out with no ranged weapon equipped")


## Perks with data whose other, different branch has not moved yet (perk
## normalization P1): Centered Stance's mental resistance (Task 7's status
## immunity). Each task
## that moves the branch takes its perk off this list.
const STILL_MOVING: Array[String] = []
## Perk ids that are also other words in scripts (a propagation kind, an enemy
## role, a camp activity), not perk checks.
const SAME_WORD: Array[String] = ["cleave", "skirmisher", "forage"]


## The rule the whole engine rests on: a perk implemented by hand in scripts/
## must not also carry data that does something, or it resolves twice.
func _check_no_double_wiring() -> void:
	var blob := ""
	for path in _all_script_paths("res://scripts"):
		var f := FileAccess.open(path, FileAccess.READ)
		if f:
			blob += f.get_as_text()
			f.close()

	for perk_id in PerkSystem.get_all_perk_ids():
		if perk_id in STILL_MOVING or perk_id in SAME_WORD:
			continue
		var data: Dictionary = PerkSystem.get_perk_data(perk_id)
		var wired: bool = false
		# (An aura is its own thing: Avatar of the Storm's aura and its
		# hand-wired crit branch do different work.)
		for k in ["effects", "while_active", "triggers", "flags"]:
			if data.has(k) and not (data[k] is Array and data[k].is_empty()):
				wired = true
		if not wired:
			continue
		if blob.contains('"%s"' % perk_id):
			_fail(("%s carries effect data AND is referenced by id in "
				+ "scripts/ — it would fire twice") % perk_id)


## Every perk is a valid effect container (EffectVocab.validate_perk): what
## its data names, the engine can deliver.
func _check_effect_stats_are_derived() -> void:
	var wired := 0
	for perk_id in PerkSystem.get_all_perk_ids():
		var data: Dictionary = PerkSystem.get_perk_data(perk_id)
		for err in EffectVocab.validate_perk(data, perk_id):
			_fail(err)
		for k in ["effects", "while_active", "triggers", "flags", "aura"]:
			if data.has(k):
				wired += 1
				break
	print("Perks carrying effect data: %d" % wired)


func _all_script_paths(dir_path: String) -> Array[String]:
	var out: Array[String] = []
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return out
	dir.list_dir_begin()
	var name := dir.get_next()
	while name != "":
		var full := dir_path + "/" + name
		if dir.current_is_dir():
			out.append_array(_all_script_paths(full))
		elif name.ends_with(".gd"):
			out.append(full)
		name = dir.get_next()
	dir.list_dir_end()
	return out


# ── The 2026-10-15 conditions and triggers ──────────────────────────────────

var grid: CombatGrid
var _probe_ids: Array[String] = []
var _units: Array[CombatUnit] = []


## A real, empty field and nobody on it. Conditions like from_behind and
## on_terrain_* ask the grid, and the triggers walk CombatManager.all_units.
func _setup_field() -> void:
	grid = CombatGrid.new()
	add_child(grid)
	grid.setup_from_map({"size": Vector2i(12, 12), "tiles": {}, "obstacles": [],
		"effects": [], "heights": []})
	CombatManager.combat_grid = grid


func _teardown_field() -> void:
	for unit in _units:
		CombatManager.all_units.erase(unit)
		unit.queue_free()
	_units.clear()
	for perk_id in _probe_ids:
		PerkSystem._skill_perks.erase(perk_id)
	CombatManager.combat_grid = null
	CombatManager.turn_order.clear()


## Register a perk that exists only for this run, carrying `fields`
## (effects, while_active, triggers ...).
func _probe_perk(perk_id: String, fields: Dictionary) -> String:
	var def: Dictionary = {"name": perk_id}
	def.merge(fields)
	PerkSystem._skill_perks[perk_id] = def
	_probe_ids.append(perk_id)
	return perk_id


func _make_unit(at: Vector2i, team: int, perk_ids: Array = []) -> CombatUnit:
	var unit := CombatUnit.new()
	unit.unit_name = "Probe%d_%d" % [team, _units.size()]
	unit.team = team
	unit.character_data = CharacterSystem.create_blank_character()
	for perk_id in perk_ids:
		unit.character_data["perks"].append({"id": perk_id})
	CharacterSystem.update_derived_stats(unit.character_data)
	# A melee weapon by default; individual checks swap it out.
	unit.character_data["equipped_weapon"] = {"type": "sword", "name": "Probe sword"}
	add_child(unit)
	unit.max_hp = 1000
	unit.current_hp = 1000
	unit.grid_position = at
	unit.stat_modifiers = []
	grid.unit_positions[at] = unit
	CombatManager.all_units.append(unit)
	_units.append(unit)
	return unit


## Sum of timed modifiers on `stat` — the trigger payload "buff" lands here.
func _mod(unit: CombatUnit, stat: String) -> int:
	return unit._get_stat_modifier_bonus(stat)


## Every listed condition must have a case in _perk_condition_met. Read from source, because a missing case only
## shows up as a push_error at the moment a perk asks — which is exactly the
## silent kind of failure this engine exists to prevent.
func _check_vocabulary_is_closed() -> void:
	var unit_src := FileAccess.get_file_as_string("res://scripts/combat/combat_unit.gd")
	var start := unit_src.find("func _perk_condition_met(")
	var stop := unit_src.find("\nfunc ", start + 1)
	var body := unit_src.substr(start, stop - start)
	for condition in CombatStats.PERK_CONDITIONS:
		if not body.contains('"%s"' % condition):
			_fail("condition '%s' is in CombatStats.PERK_CONDITIONS but " % condition
				+ "_perk_condition_met has no case for it")

	if not CombatStats.is_perk_condition("on_terrain_forest"):
		_fail("on_terrain_forest is not accepted as a condition")
	if CombatStats.is_perk_condition("on_terrain_forrest"):
		_fail("on_terrain_forrest (no such ground) was accepted as a condition")


## wearing_heavy_armor, unarmored_or_light and the strict "unarmored", against
## real items in every armour slot — not just the chest. The old test read a
## `hands` slot that does not exist, so gauntlets never counted and trousers did.
func _check_armour_conditions() -> void:
	var unit := _make_unit(Vector2i(1, 1), 0)
	var equipment: Dictionary = unit.character_data["equipment"]
	# {slot: item} -> [wearing_heavy_armor, unarmored_or_light, strictly unarmored]
	var cases: Array = [
		[{"chest": "chainmail"}, [true, false, false]],     # Strength requirement: heavy
		[{"chest": "leather_vest"}, [false, true, false]],  # armour, but light
		[{"chest": "cloth_robe"}, [false, true, true]],     # clothing
		[{}, [false, true, true]],                          # nothing on at all
		# Clothing in the other slots is still unarmored.
		[{"chest": "cloth_robe", "legs": "leather_pants", "feet": "leather_boots",
			"hand_l": "leather_gloves"}, [false, true, true]],
		# Gauntlets are armour (heavy, they need Strength) — in either hand.
		[{"hand_l": "iron_gauntlets"}, [true, false, false]],
		[{"hand_r": "iron_gauntlets"}, [true, false, false]],
		# ...and so in a four-armed body's extra hands.
		[{"hand_l2": "iron_gauntlets"}, [true, false, false]],
		# A leather cap is light armour: fine for Flowing Footwork, not for
		# Diamond Body.
		[{"head": "leather_cap"}, [false, true, false]],
		[{"legs": "iron_greaves"}, [true, false, false]],
		# Heavy is ANY heavy piece, so "wearing heavy armour" is always the
		# opposite of "unarmored or light": a leather vest under an iron
		# helmet is heavy, not light.
		[{"chest": "leather_vest", "head": "iron_helmet"}, [true, false, false]],
	]
	var armour_slots: Array[String] = ["head", "chest", "legs", "feet", "hand_l", "hand_r",
		"hand_l2", "hand_r2"]
	for case in cases:
		for slot in armour_slots:
			equipment[slot] = ""
		var worn: Dictionary = case[0]
		for slot in worn:
			equipment[slot] = worn[slot]
		var want: Array = case[1]
		var got: Array = [
			unit._perk_condition_met("wearing_heavy_armor"),
			unit._perk_condition_met("unarmored_or_light"),
			CombatManager._unit_is_unarmored(unit),
		]
		if got != want:
			_fail("wearing %s: [heavy, unarmored_or_light, unarmored] = %s, expected %s"
				% [worn, got, want])
	for slot in armour_slots:
		equipment[slot] = ""

	# And the perks that read it. Flowing Footwork takes light armour, Diamond
	# Body does not; the movement getter is the consumer for the first.
	var footwork := _make_unit(Vector2i(1, 2), 0, ["flowing_footwork"])
	CombatManager.prepare_unit_for_combat(footwork)
	var bare_move: int = footwork.get_movement()
	footwork.character_data["equipment"]["chest"] = "leather_vest"
	if footwork.get_movement() != bare_move:
		_fail("Flowing Footwork's +1 Movement was lost to a leather vest (light armour)")
	footwork.character_data["equipment"]["hand_r"] = "iron_gauntlets"
	if footwork.get_movement() != bare_move - 1:
		_fail("Flowing Footwork's +1 Movement survived iron gauntlets (heavy armour)")


## first_attack_combat / first_attack_turn, counted by a real attack_unit().
func _check_first_attack_conditions() -> void:
	var attacker := _make_unit(Vector2i(3, 3), 0)
	var target := _make_unit(Vector2i(4, 3), 1)
	if not attacker._perk_condition_met("first_attack_combat") \
			or not attacker._perk_condition_met("first_attack_turn"):
		_fail("a unit that has not attacked does not count as on its first attack")

	CombatManager.turn_order = [attacker]
	CombatManager.current_unit_index = 0
	attacker.actions_remaining = 5
	var result: Dictionary = CombatManager.attack_unit(attacker, target)
	if not result.get("success", false):
		_fail("first_attack: the probe attack was refused (%s), nothing was counted"
			% result.get("reason", "?"))
		return
	if attacker._perk_condition_met("first_attack_combat"):
		_fail("first_attack_combat still true after an attack")
	if attacker._perk_condition_met("first_attack_turn"):
		_fail("first_attack_turn still true after an attack this turn")

	# A new turn resets the turn counter and not the combat one.
	CombatManager._process_turn_start_perks(attacker)
	if not attacker._perk_condition_met("first_attack_turn"):
		_fail("first_attack_turn did not reset at turn start")
	if attacker._perk_condition_met("first_attack_combat"):
		_fail("first_attack_combat reset at turn start — it should last the fight")


## from_behind, target_bleeding, target_debuffed — and false with no target.
func _check_target_conditions() -> void:
	var target := _make_unit(Vector2i(6, 6), 1)
	target.facing = Vector2i(1, 0)                  # looking east
	var behind := _make_unit(Vector2i(5, 6), 0)     # west of it: its back
	var in_front := _make_unit(Vector2i(7, 6), 0)

	for condition in ["from_behind", "target_bleeding", "target_debuffed"]:
		if behind._perk_condition_met(condition):
			_fail("%s was true with no target at all" % condition)

	if not behind._perk_condition_met("from_behind", target):
		_fail("from_behind: an attacker at the target's back is not behind it")
	if in_front._perk_condition_met("from_behind", target):
		_fail("from_behind: an attacker the target is facing counted as behind")

	if behind._perk_condition_met("target_bleeding", target):
		_fail("target_bleeding true on a target with no statuses")
	target.status_effects = [{"status": "Bleeding", "duration": 3}]
	if not behind._perk_condition_met("target_bleeding", target):
		_fail("target_bleeding false on a Bleeding target")

	target.status_effects = [{"status": "Blessed", "duration": 3}]
	if behind._perk_condition_met("target_debuffed", target):
		_fail("target_debuffed true on a target carrying only a buff")
	target.status_effects = [{"status": "Weakened", "duration": 3}]
	if not behind._perk_condition_met("target_debuffed", target):
		_fail("target_debuffed false on a Weakened target")

	# The getter route: no explicit target, perk_attack_target supplies it.
	behind.perk_attack_target = target
	if not behind._perk_condition_met("from_behind"):
		_fail("from_behind did not fall back to perk_attack_target")
	behind.perk_attack_target = null
	target.status_effects = []


## on_terrain_<ground>, read off the battle tile the unit stands on.
func _check_terrain_condition() -> void:
	var unit := _make_unit(Vector2i(9, 9), 0)
	var forest_id: int = int(Ground.by_key("forest").get("id", -1))
	grid.tiles[Vector2i(9, 9)].ground = forest_id
	if not unit._perk_condition_met("on_terrain_forest"):
		_fail("on_terrain_forest false while standing on forest ground")
	if unit._perk_condition_met("on_terrain_swamp"):
		_fail("on_terrain_swamp true while standing on forest ground")
	grid.tiles[Vector2i(9, 9)].ground = 0
	if unit._perk_condition_met("on_terrain_forest"):
		_fail("on_terrain_forest true on plains")


## A hold whose `if` asks about the TARGET (target_bleeding) reads the
## defender of the attack in progress; the attack calculation aims it and puts
## the aim back afterwards.
func _check_conditional_crit_reaches_the_getter() -> void:
	var perk := _probe_perk("__probe_vitals__", {"while_active": [
		{"op": "modify", "value": "stat.crit_chance", "mode": "fortify", "amount": 10,
		 "if": ["target_bleeding"]}]})
	var attacker := _make_unit(Vector2i(2, 8), 0, [perk])
	CombatManager.prepare_unit_for_combat(attacker)
	var victim := _make_unit(Vector2i(3, 8), 1)
	var base: float = attacker.get_crit_chance()
	victim.status_effects = [{"status": "Bleeding", "duration": 3}]
	attacker.perk_attack_target = victim
	var aimed: float = attacker.get_crit_chance()
	attacker.perk_attack_target = null
	if aimed - base != 10.0:
		_fail("conditional crit_chance: +%.1f against a bleeding target, expected +10"
			% (aimed - base))

	CombatManager.calculate_physical_damage(attacker, victim, "slashing")
	if attacker.perk_attack_target != null:
		_fail("calculate_physical_damage left perk_attack_target pointing at the defender")
	victim.status_effects = []


## Living Fortress: "While in heavy armor, immune to critical hits." Against
## an attacker who always crits, the defender in chainmail is never critted;
## the same defender out of armour is.
func _check_living_fortress() -> void:
	var attacker := _make_unit(Vector2i(8, 1), 0)
	ValuePaths.add_hold(attacker, "stat.crit_chance", "fortify", 500.0, "probe:sure_crit")
	var fortress := _make_unit(Vector2i(9, 1), 1, ["living_fortress"])
	CombatManager.prepare_unit_for_combat(fortress)
	var crits_in_mail := 0
	var crits_bare := 0
	fortress.character_data["equipment"]["chest"] = "chainmail"
	for i in range(8):
		if CombatManager.calculate_physical_damage(attacker, fortress, "slashing").get("crit", false):
			crits_in_mail += 1
	fortress.character_data["equipment"]["chest"] = ""
	for i in range(8):
		if CombatManager.calculate_physical_damage(attacker, fortress, "slashing").get("crit", false):
			crits_bare += 1
	if crits_in_mail > 0:
		_fail("living_fortress: critted %d of 8 times in heavy armour" % crits_in_mail)
	if crits_bare != 8:
		_fail("living_fortress: the probe attacker critted %d of 8 against bare skin — test is not testing"
			% crits_bare)


## Shield Wall: "Until next turn, gain +25% Armor and adjacent allies gain
## +10% Armor." Percentages of each unit's own Armor (not the flat +25 it
## used to give), the cover reaches adjacent allies only, and it lasts one
## turn — gone when the user's next turn ticks its statuses.
func _check_shield_wall() -> void:
	var wall := _make_unit(Vector2i(10, 5), 0, ["shield_wall"])
	var ally := _make_unit(Vector2i(11, 5), 0)       # adjacent
	var far_ally := _make_unit(Vector2i(10, 8), 0)   # three tiles off
	var foe := _make_unit(Vector2i(9, 5), 1)         # adjacent, wrong side
	for u in [wall, ally, far_ally, foe]:
		u.character_data["derived"]["armor"] = 40
		u.status_effects = []
	var before: Array = [wall.get_armor(), ally.get_armor(), far_ally.get_armor(), foe.get_armor()]
	# Its technique (perks P2), cast as the arena casts it, minus the turn.
	var spell: Dictionary = CombatManager.technique_spell("shield_wall")
	if spell.is_empty():
		_fail("shield_wall: has no technique")
		return
	var aimed: Array[Node] = [wall]
	CombatManager._resolve_cast(wall, spell, aimed, wall.grid_position, 0, 0, false)
	var after: Array = [wall.get_armor(), ally.get_armor(), far_ally.get_armor(), foe.get_armor()]
	var gained: Array = []
	for i in range(4):
		gained.append(after[i] - before[i])
	if gained != [10, 4, 0, 0]:
		_fail("shield_wall: Armor gained [self, adjacent ally, far ally, adjacent foe] = %s, expected [10, 4, 0, 0] (25%% and 10%% of 40)"
			% [gained])
	# One turn: the user's next turn start ticks the status away.
	CombatManager._process_status_effects(wall)
	if wall.get_armor() != before[0] or ally.get_armor() != before[1]:
		_fail("shield_wall: still up after the user's next turn began (%d, %d)"
			% [wall.get_armor(), ally.get_armor()])


## Unbroken (Armor 10): the first time each combat the unit would drop below
## 25% HP it stops at 25%, and its Armor doubles until the turn ends. Once.
func _check_unbroken_stops_at_a_quarter() -> void:
	var holder := _make_unit(Vector2i(8, 1), 0, ["unbroken"])
	CombatManager.prepare_unit_for_combat(holder)
	var plain := _make_unit(Vector2i(8, 2), 0)
	# Some Armor to double. Timed modifiers are cleared after every hit,
	# because the probe perks of earlier checks (an ally_damaged armour buff)
	# are still on the field and would muddy the count.
	holder.character_data["derived"]["armor"] = 5
	var armour_before: int = holder.get_armor()

	# A hit that leaves it above 25% does not spend the perk.
	CombatManager.apply_damage(holder, 500, "true")
	holder.stat_modifiers = []
	if holder.current_hp != 500 or holder.unbroken_used:
		_fail("Unbroken fired on a hit that stayed above 25%% (HP %d)" % holder.current_hp)

	# The hit that would take it to 50 stops at 250, and Armor doubles.
	CombatManager.apply_damage(holder, 450, "true")
	holder.stat_modifiers = []
	if holder.current_hp != 250:
		_fail("Unbroken: HP after the crossing hit is %d, expected 250" % holder.current_hp)
	if holder.get_armor() != armour_before * 2:
		_fail("Unbroken: Armor is %d, expected double %d" % [holder.get_armor(), armour_before])

	# The turn ends: the doubled Armor goes.
	CombatManager.turn_ended.emit(holder)
	if holder.get_armor() != armour_before:
		_fail("Unbroken: Armor is %d after the turn ended, expected %d"
			% [holder.get_armor(), armour_before])

	# Once per combat: the next crossing hit goes through.
	CombatManager.apply_damage(holder, 200, "true")
	if holder.current_hp != 50:
		_fail("Unbroken fired twice in one combat (HP %d, expected 50)" % holder.current_hp)

	# Without the perk, nothing stops the fall.
	CombatManager.apply_damage(plain, 900, "true")
	if plain.current_hp != 100:
		_fail("a unit without Unbroken stopped at %d HP, expected 100" % plain.current_hp)


## A timed stat modifier loses ONE turn of duration per turn of its owner —
## with or without a status on the unit. It used to tick twice whenever the
## unit carried any status (once in _process_status_effects, once in
## _process_turn_start_perks), so every buff and debuff lasted half its
## stated duration — and only sometimes, which is worse.
func _check_stat_modifiers_tick_once() -> void:
	for with_status in [false, true]:
		var unit := _make_unit(Vector2i(9, 9), 0)
		if with_status:
			# Any long-lived status: it is what sent the old code down the
			# second tick.
			unit.status_effects = [{"status": "Blessed", "duration": 10}]
		CombatManager._apply_stat_modifier(unit, "accuracy", 7, 2)

		CombatManager.turn_order = [unit]
		CombatManager.current_unit_index = 0
		CombatManager._start_current_turn()
		if _mod(unit, "accuracy") != 7:
			_fail("a duration-2 modifier was gone after ONE turn start (with a status: %s)"
				% with_status)
		CombatManager.current_unit_index = 0
		CombatManager._start_current_turn()
		if _mod(unit, "accuracy") != 0:
			_fail("a duration-2 modifier outlived its second turn start (with a status: %s)"
				% with_status)
		if with_status and not unit.has_status("Blessed"):
			_fail("the probe status expired early — the tick check proved nothing")


## Rousing Display's round-1 Initiative must be there when round 1 is sorted.
## It was applied after the turn order was built, changed nothing, and had
## ticked away by round 2.
func _check_rousing_display_sorts_round_one() -> void:
	var leader := _make_unit(Vector2i(1, 8), 0, ["rousing_display"])
	var ally := _make_unit(Vector2i(2, 8), 0)
	var enemy := _make_unit(Vector2i(9, 8), 1)
	# Blank characters tie on Initiative. Put the enemy 1 ahead of the ally,
	# so only the +2 arriving before the sort lets the ally go first; and
	# the leader well behind, so the first turn (which ticks) is not theirs.
	CombatManager._apply_stat_modifier(enemy, "initiative", 1, 9)
	CombatManager._apply_stat_modifier(leader, "initiative", -20, 9)

	var saved: Array[Node] = CombatManager.all_units.duplicate()
	CombatManager.all_units.assign([leader, ally, enemy])
	CombatManager._finalize_combat_start()
	var order: Array = CombatManager.turn_order.duplicate()
	CombatManager.all_units.assign(saved)

	if order.find(ally) < 0 or order.find(enemy) < 0:
		_fail("Rousing Display probe: the turn order is missing a unit (%s)" % [order])
	elif order.find(ally) > order.find(enemy):
		_fail("Rousing Display: the inspired ally still acts after an enemy at +1 — "
			+ "the buff arrived after round 1 was sorted")
	# Used, then gone: the ally's own first turn start has ticked it away, so
	# it cannot carry into round 2's sort.
	if _mod(ally, "initiative") != 0:
		_fail("Rousing Display's buff survived the ally's first turn (%d left)"
			% _mod(ally, "initiative"))
	CombatManager.turn_order.clear()


## A unit skipped for actions — bleeding out, or a decoy with none — still has
## its statuses and modifiers count down at the point its turn would come. It
## used to skip straight past, and a bleeding-out unit fell out of the next
## round's order altogether, so a buff on a downed ally rode on for ever (and
## its bleed-out never counted down).
func _check_downed_and_actionless_units_tick() -> void:
	for kind in ["bleeding", "decoy"]:
		var skipped := _make_unit(Vector2i(10, 1), 0)
		var next := _make_unit(Vector2i(10, 3), 0)
		if kind == "bleeding":
			skipped.is_bleeding_out = true
			skipped.bleed_out_turns = 3
		else:
			skipped.max_actions = 0
		skipped.status_effects = [{"status": "Blessed", "duration": 1}]
		CombatManager._apply_stat_modifier(skipped, "accuracy", 7, 1)

		# `next` stands behind it so the skip has somewhere to advance to.
		CombatManager.turn_order.assign([skipped, next])
		CombatManager.current_unit_index = 0
		CombatManager._start_current_turn()
		if _mod(skipped, "accuracy") != 0:
			_fail("a %s unit's stat modifier did not tick when its turn was skipped" % kind)
		if skipped.has_status("Blessed"):
			_fail("a %s unit's status did not tick when its turn was skipped" % kind)
		if kind == "bleeding" and (skipped.bleed_out_turns != 2 or skipped.is_dead):
			_fail("bleed-out did not count down once (%d left, dead=%s)"
				% [skipped.bleed_out_turns, skipped.is_dead])

		# And it keeps its place in the next round's order.
		var saved: Array[Node] = CombatManager.all_units.duplicate()
		CombatManager.all_units.assign([skipped, next])
		CombatManager._calculate_turn_order()
		CombatManager.all_units.assign(saved)
		if not skipped in CombatManager.turn_order:
			_fail("a %s unit fell out of the next round's turn order" % kind)
		CombatManager.turn_order.clear()
		skipped.is_bleeding_out = false


## Avatar of the Wind's buffs, cast at the holder's turn start, must reach
## every ally for one turn of that ally's own — the ones acting after the
## holder this round and the ones acting before it next round — and refresh
## rather than stack.
func _check_avatar_of_the_wind_reaches_every_ally() -> void:
	var before := _make_unit(Vector2i(1, 11), 0)
	var after := _make_unit(Vector2i(3, 11), 0)
	var base: Array = [before.get_dodge(), before.get_movement(), after.get_dodge(), after.get_movement()]
	var holder := _make_unit(Vector2i(2, 11), 0, ["avatar_of_the_wind"])
	var holder_base: Array = [holder.get_dodge(), holder.get_movement()]
	CombatManager.prepare_unit_for_combat(holder)
	CombatManager.turn_order.assign([before, holder, after])
	# An aura over every ally, read where the numbers are read: on in every
	# round, through every turn start, never on the holder itself.
	for round_no in [1, 2]:
		for i in range(3):
			CombatManager.current_unit_index = i
			CombatManager._start_current_turn()
			for pair in [[before, 0], [after, 2]]:
				var u: CombatUnit = pair[0]
				var dd: int = u.get_dodge() - int(base[pair[1]])
				var dm: int = u.get_movement() - int(base[pair[1] + 1])
				if dd != 5 or dm != 1:
					_fail("Avatar of the Wind: %s in round %d has dodge %+d, move %+d (expected +5, +1)"
						% [u.unit_name, round_no, dd, dm])
	if holder.get_dodge() != int(holder_base[0]) or holder.get_movement() != int(holder_base[1]):
		_fail("Avatar of the Wind reached its own holder")
	# The wind goes with the holder's perk status.
	CombatManager._remove_status_by_name(holder, "perk:avatar_of_the_wind")
	if before.get_dodge() != int(base[0]):
		_fail("Avatar of the Wind outlived its holder's status (%+d)" % (before.get_dodge() - int(base[0])))
	CombatManager.turn_order.clear()


## Borrowed Opening: a melee blow misses you, bare-handed, and your next blow
## that lands gets +20% CRIT (Seized_Opening, duration 1 attack) — still there
## on your own turn, and spent by that blow.
func _check_borrowed_opening_waits_for_the_attack() -> void:
	var monk := _make_unit(Vector2i(6, 11), 0, ["borrowed_opening"])
	var foe := _make_unit(Vector2i(7, 11), 1)
	monk.character_data["equipped_weapon"] = {}   # unarmed
	CombatManager.prepare_unit_for_combat(monk)
	var crit: float = monk.get_crit_chance()
	# A missed arrow is not a missed melee attack: nothing fires.
	CombatManager._fire_dodge_success(monk, foe, true)
	if monk.has_status("Seized_Opening"):
		_fail("Borrowed Opening fired on a ranged miss")
	CombatManager._fire_dodge_success(monk, foe, false)
	if monk.get_crit_chance() - crit != 20.0:
		_fail("Borrowed Opening gave crit %+.0f after a melee miss (expected +20)"
			% (monk.get_crit_chance() - crit))
	CombatManager.turn_order.assign([monk])
	CombatManager.current_unit_index = 0
	CombatManager._start_current_turn()
	if not monk.has_status("Seized_Opening"):
		_fail("Borrowed Opening's crit was gone by the monk's own turn")
	CombatManager._process_status_weapon_enchants(monk, foe, {"damage": 1})
	if monk.has_status("Seized_Opening"):
		_fail("Borrowed Opening's crit was not spent by the blow that landed")
	# Armed, it does not fire.
	var swordsman := _make_unit(Vector2i(6, 12), 0, ["borrowed_opening"])
	CombatManager.prepare_unit_for_combat(swordsman)
	CombatManager._fire_dodge_success(swordsman, foe, false)
	if swordsman.has_status("Seized_Opening"):
		_fail("Borrowed Opening fired for an armed monk")
	CombatManager.turn_order.clear()


## A dorje, mala or tool in the hand is not a weapon: the holder fights with
## fists and counts as unarmed for every unarmed perk (Olaf, 2026-10-16).
func _check_a_held_focus_is_still_unarmed() -> void:
	var monk := _make_unit(Vector2i(6, 13), 0)
	monk.character_data.erase("equipped_weapon")   # read equipment, like a party member
	monk.character_data["equipment"] = {"weapon_set_1": {"main": "plain_copper_dorje"}}
	monk.character_data["active_weapon_set"] = 1
	if not monk._perk_condition_met("unarmed"):
		_fail("holding a dorje stopped the monk counting as unarmed")
	if str(monk.get_equipped_weapon().get("name", "")) == "":
		_fail("holding a dorje left the monk with no natural weapon to hit with")
	monk.character_data["equipment"] = {"weapon_set_1": {"main": "iron_sword"}}
	if monk._perk_condition_met("unarmed"):
		_fail("a monk holding an iron sword counts as unarmed")


## Every Opening Is an Invitation: "+15% Attack and +10% crit against enemies
## SUFFERING from any status effect" — a Blessed enemy is not suffering.
func _check_every_opening_wants_a_debuff() -> void:
	var plain := _make_unit(Vector2i(3, 10), 0)
	var opener := _make_unit(Vector2i(3, 11), 0, ["every_opening_is_an_invitation"])
	CombatManager.prepare_unit_for_combat(opener)
	var defender := _make_unit(Vector2i(4, 10), 1)
	# Keep the hit chance well inside its 10..95 clamp so +15 shows.
	CombatManager._apply_stat_modifier(defender, "dodge", 40, 9)

	# [status on the defender, accuracy and crit the perk should add] — both
	# halves are holds with the one condition, target_debuffed.
	for case in [["Blessed", 0.0, 0.0], ["Bleeding", 15.0, 10.0], ["", 0.0, 0.0]]:
		defender.status_effects = []
		if case[0] != "":
			defender.status_effects = [{"status": case[0], "duration": 5}]
		# Same square relative to the defender, so only the perk differs.
		var without: float = CombatManager.calculate_hit_chance(plain, defender)
		var with_perk: float = CombatManager.calculate_hit_chance(opener, defender)
		if not is_equal_approx(with_perk - without, case[1]):
			_fail("Every Opening vs %s: +%.1f accuracy, expected +%.1f"
				% [case[0] if case[0] != "" else "no status", with_perk - without, case[1]])
		var prev_p: Node = CombatManager._aim_perks_at(plain, defender)
		var prev_o: Node = CombatManager._aim_perks_at(opener, defender)
		var crit_gap: float = opener.get_crit_chance() - plain.get_crit_chance()
		CombatManager._aim_perks_at(plain, prev_p)
		CombatManager._aim_perks_at(opener, prev_o)
		if not is_equal_approx(crit_gap, case[2]):
			_fail("Every Opening's crit vs %s: +%.1f, expected +%.1f" % [case[0], crit_gap, case[2]])
	defender.status_effects = []
