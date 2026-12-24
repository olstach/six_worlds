extends Node
## Headless verification for spell resolution.
##
## Run: godot --headless res://tools/verify_spells.tscn
##
## Every check drives `_apply_spell_effects` or `cast_spell` — the functions the
## game calls — and asserts on the target's HP afterwards. Asking a helper what
## it thinks would test scaffolding: the seven spells that once dealt nothing
## had a perfectly good number written in their data and a type guard upstream
## that threw it away, and only the real path can see that. Since stage 3a
## Task 4 a spell is a list of effects, resolved by EffectResolver.
##
## Exits non-zero if any assertion fails.

var failures: int = 0
var grid: CombatGrid

var checks_run: int = 0
const EXPECTED_CHECKS: int = 82


func _ready() -> void:
	# Spell damage carries ±15% variance. Unseeded, a comparison between two
	# casts is part signal and part coin flip — which is how three deliberate
	# breakages slipped past the first version of this file. Seeded, the same
	# rolls come up every run, and the margins below are what carry the result.
	seed(20260913)

	grid = CombatGrid.new()
	add_child(grid)
	CombatManager.combat_grid = grid

	_check_plain_numeric_damage_still_works()
	_check_spellpower_formula()
	_check_spellpower_formula_rewards_the_caster()
	_check_target_max_hp_formula()
	_check_status_stacks_formula()
	_check_status_stacks_consumes_the_status()
	_check_requires_status_blocks_the_spell()
	_check_unknown_formula_deals_nothing()
	_check_no_spell_deals_nothing_by_accident()
	_check_save_type_is_case_insensitive()

	_check_push_moves_the_target()
	_check_blocked_push_deals_its_damage()
	_check_push_scales_with_spellpower()
	_check_scatter_relocates_the_target()

	_check_push_still_works_through_reposition()
	_check_self_teleport_moves_the_caster()
	_check_teleport_respects_its_range()
	_check_swap_exchanges_two_units()
	_check_anchored_blocks_placement_but_not_a_shove()

	_check_cleanse_removes_everything_not_one_thing()
	_check_named_removal_takes_the_named_status()
	_check_count_caps_a_removal()
	_check_dispel_takes_buffs_too()
	_check_steal_moves_a_buff_to_the_thief()
	_check_transfer_loses_nothing()
	_check_convert_scales_with_what_it_spends()

	_check_raise_dead_returns_a_dead_unit()
	_check_resurrect_returns_more_than_raise_dead()
	_check_destroyed_corpse_refuses_resurrection()
	_check_resurrection_refuses_the_living()
	_check_breath_of_heaven_reaches_the_whole_party()
	_check_a_dead_ally_can_be_targeted()
	_check_the_fallen_are_recorded_and_can_be_raised()
	_check_raise_dead_cast_end_to_end()

	_check_failed_save_kills_and_passed_save_does_not()
	_check_a_kill_can_pay_gold()
	_check_gold_scales_with_what_was_killed()
	_check_save_gate_statuses_still_apply()
	_check_damage_lands_regardless_of_the_save()
	_check_mana_transfer_moves_what_was_there()
	_check_a_transfer_cannot_create_what_is_not_there()

	_check_inner_flame_grants_resistance()
	_check_inner_flame_burns_whoever_strikes_it()
	_check_retaliation_respects_its_range()
	_check_mirage_confusion_can_be_resisted()
	_check_mirage_wears_out_against_whoever_resists_it()
	_check_fight_start_seeds_an_aura_once()

	_check_time_stops_for_everyone_but_the_caster()
	_check_time_stopped_cannot_be_cleansed()
	_check_battlefield_targeting_resolves()
	_check_a_spell_can_treat_the_two_sides_differently()
	_check_a_status_can_hatch_a_creature_on_expiry()

	_check_an_area_spell_falls_on_the_side_it_names()
	_check_venom_is_drawn_out_of_an_ally_and_into_an_enemy()
	_check_a_cloud_leaves_a_cloud()
	_check_casting_a_zone_spell_puts_it_on_the_ground()
	_check_a_zone_spell_still_resolves_its_own_effects()
	_check_a_zone_covers_the_ground_its_shape_names()
	_check_while_inside_fires_each_round()
	_check_on_enter_fires_once_per_crossing()
	_check_a_zone_spares_whoever_it_lands_on()
	_check_a_payload_can_pick_its_own_side()
	_check_a_zone_can_shift_a_stat()
	_check_grave_soil_raises_what_dies_on_it()
	_check_a_tornado_will_not_stay_put()
	_check_a_zone_expires()
	_check_zones_reuse_the_aura_payloads()

	_check_no_legacy_spell_fields()
	_check_battlefield_area_is_full_width()
	_check_gust_of_wind_chips_obstacles()
	_check_scroll_casts_fire_casts()
	_check_a_failed_scroll_cast_keeps_the_scroll()
	_check_targeting_built_in_3b()
	_check_special_keys_built_in_3b()
	_check_unbuilt_notes_built_in_3b()
	_check_summons_that_act_built_in_3b()
	_check_propagation_built_in_3b()
	_check_cures_and_damaged_triggers_built_in_3b()
	_check_status_words_built_in_3b()
	_check_delivery_and_propagation_3c()
	_check_a_min_max_magnitude_is_measured()
	_check_duplicate_verdicts_2026_12_13()

	# Last, on purpose: it seeds the RNG before every cast, which would change
	# the rolls every check after it sees.
	await _check_spell_numbers_match_baseline()
	_check_saved_spells_only_lose_statuses_on_a_pass()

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


## How many baseline differences to print: 25, or all of them with
## `-- --all-diffs` on the command line.
func _diff_cap() -> int:
	return 1000000 if "--all-diffs" in OS.get_cmdline_user_args() else 25


func _fail(message: String) -> void:
	printerr("  FAIL: ", message)
	failures += 1


# ── Fixtures ─────────────────────────────────────────────────────────────────

func _make_unit(at: Vector2i, team: int = 0, spellpower: int = 0) -> CombatUnit:
	var unit := CombatUnit.new()
	unit.unit_name = "Probe%d" % team
	unit.team = team
	unit.character_data = CharacterSystem.create_blank_character()
	if spellpower > 0:
		unit.character_data["attributes"]["focus"] = spellpower
	CharacterSystem.update_derived_stats(unit.character_data)
	add_child(unit)
	unit.max_hp = 200
	unit.current_hp = 200
	unit.grid_position = at
	grid.unit_positions[at] = unit
	CombatManager.all_units.append(unit)
	return unit


## Cast `spell_id` the real way (CombatManager.cast_spell) with `caster` as the
## unit whose turn it is, every school it needs at 9 and mana to spare. Leaves
## the turn order empty again. Returns cast_spell's answer.
func _cast_as(caster: CombatUnit, spell_id: String, at: Vector2i) -> Dictionary:
	var skills: Dictionary = {}
	for school in CombatManager.get_spell(spell_id).get("schools", []):
		var name: String = str(school).to_lower()
		skills[str(CharacterSystem.SCHOOL_SKILLS.get(name, name))] = 9
	caster.character_data["skills"] = skills
	caster.max_mana = 5000
	caster.current_mana = 5000
	caster.actions_remaining = 2
	CombatManager.turn_order = [caster]
	CombatManager.current_unit_index = 0
	var result: Dictionary = CombatManager.cast_spell(caster, spell_id, at)
	if not result.get("success", false):
		_fail("casting %s failed: %s" % [spell_id, str(result.get("reason", "?"))])
	CombatManager.turn_order = []
	CombatManager.current_unit_index = 0
	return result


## How many Burning entries `unit` carries, the way the old SpellDamage.
## stacks_of counted them (one per entry), for the transfer check.
func _burning_entries(unit: Node, status: String) -> int:
	var n: int = 0
	for entry in unit.status_effects:
		if str(entry.get("status", "")).to_lower() == status.to_lower():
			n += 1
	return n


func _cleanup(units: Array) -> void:
	for u in units:
		grid.remove_unit(u)
		CombatManager.all_units.erase(u)
		u.queue_free()


## Cast `spell_id` from caster at target through the real resolver, and report
## how much HP came off. `bonus` is the spellpower bonus the caller would pass.
func _damage_dealt(spell_id: String, caster: CombatUnit, target: CombatUnit,
		bonus: int = 0) -> int:
	var spell: Dictionary = CombatManager.get_spell(spell_id)
	if spell.is_empty():
		_fail("spell '%s' is not in the database" % spell_id)
		return 0
	var before: int = target.current_hp
	CombatManager._apply_spell_effects(caster, target, spell, bonus)
	return before - target.current_hp


# ── Formulas ─────────────────────────────────────────────────────────────────

## Regression guard. 350-odd spells carry a plain number and must keep working
## while the formula path exists alongside them.
func _check_plain_numeric_damage_still_works() -> void:
	var caster := _make_unit(Vector2i(5, 5), 0)
	var target := _make_unit(Vector2i(6, 5), 1)
	var dealt: int = _damage_dealt("firebolt", caster, target)
	if dealt <= 0:
		_fail("firebolt (a plain 15-damage spell) dealt %d" % dealt)
	_cleanup([caster, target])
	_done()


## Implosion is a 225-mana level 9 capstone that dealt nothing at all, because
## its damage read "spellpower_scaling" and the guard upstream wanted a number.
func _check_spellpower_formula() -> void:
	var caster := _make_unit(Vector2i(5, 5), 0, 25)
	var target := _make_unit(Vector2i(6, 5), 1)
	var dealt: int = _damage_dealt("implosion", caster, target)
	if dealt <= 0:
		_fail("implosion dealt %d — the spellpower formula resolved to nothing" % dealt)
	_cleanup([caster, target])
	_done()


## And it must actually scale, or the formula is decoration.
func _check_spellpower_formula_rewards_the_caster() -> void:
	var weak := _make_unit(Vector2i(5, 5), 0, 8)
	var strong := _make_unit(Vector2i(5, 7), 0, 30)
	var t1 := _make_unit(Vector2i(6, 5), 1)
	var t2 := _make_unit(Vector2i(6, 7), 1)

	# Variance is ±15%, so compare totals over several casts rather than one.
	var weak_total := 0
	var strong_total := 0
	for _i in 8:
		t1.current_hp = t1.max_hp
		t2.current_hp = t2.max_hp
		weak_total += _damage_dealt("implosion", weak, t1)
		strong_total += _damage_dealt("implosion", strong, t2)
	# Focus 30 against focus 8 is nearly four times the spellpower, so anything
	# short of double is the formula not reading the caster at all.
	if strong_total < weak_total * 2:
		_fail("implosion: focus 30 dealt %d over 8 casts, focus 8 dealt %d — "
			% [strong_total, weak_total] + "spellpower is barely scaling the damage")
	_cleanup([weak, strong, t1, t2])
	_done()


## Liberate is an execute: its damage is measured against the victim, not the
## caster, so a bigger target takes a bigger hit from the same cast.
func _check_target_max_hp_formula() -> void:
	var caster := _make_unit(Vector2i(5, 5), 0, 20)
	var small := _make_unit(Vector2i(6, 5), 1)
	small.max_hp = 100
	small.current_hp = 100
	var big := _make_unit(Vector2i(7, 5), 1)
	big.max_hp = 400
	big.current_hp = 400
	# Liberate is an execute: it kills outright on a FAILED save, and a corpse
	# tells us nothing about the damage formula — both targets simply lose
	# every point they had. Let them pass the save so only the base damage
	# lands. (This check silently stopped testing the formula the moment the
	# instant-kill gate was wired, and the mutation sweep is what caught it.)
	small.character_data["attributes"]["focus"] = 99
	big.character_data["attributes"]["focus"] = 99

	var on_small: int = _damage_dealt("liberate", caster, small)
	var on_big: int = _damage_dealt("liberate", caster, big)
	if on_small <= 0:
		_fail("liberate dealt %d to a 100 hp target" % on_small)
	if on_big <= on_small:
		_fail("liberate dealt %d to a 400 hp target and %d to a 100 hp one — "
			% [on_big, on_small] + "it is not scaling off the target's health")
	_cleanup([caster, small, big])
	_done()


func _check_status_stacks_formula() -> void:
	var caster := _make_unit(Vector2i(5, 5), 0, 15)
	var one := _make_unit(Vector2i(6, 5), 1)
	var three := _make_unit(Vector2i(7, 5), 1)
	# The status is consumed by the cast, so re-apply between samples — by
	# clearing and applying a fixed count, never by asking stacks_of() how many
	# are there. Using the function under test to set up its own test made a
	# broken stacks_of() spin forever here instead of failing.
	var one_total := 0
	var three_total := 0
	for _i in 6:
		one.current_hp = one.max_hp
		three.current_hp = three.max_hp
		one.status_effects.clear()
		three.status_effects.clear()
		CombatManager._apply_status_effect(one, "Burning", 3)
		for _s in 3:
			CombatManager._apply_status_effect(three, "Burning", 3)
		one_total += _damage_dealt("spontaneous_combustion", caster, one)
		three_total += _damage_dealt("spontaneous_combustion", caster, three)

	if one_total <= 0:
		_fail("spontaneous_combustion dealt %d to a burning target" % one_total)
	# Three stacks against one is triple the fuel; under double means the count
	# is not reaching the formula.
	if three_total < one_total * 2:
		_fail("spontaneous_combustion dealt %d at 3 stacks and %d at 1 over 6 "
			% [three_total, one_total] + "casts each — it is not counting stacks")
	_cleanup([caster, one, three])
	_done()


## The detonation is paid for with the fire it counted.
func _check_status_stacks_consumes_the_status() -> void:
	var caster := _make_unit(Vector2i(5, 5), 0, 15)
	var target := _make_unit(Vector2i(6, 5), 1)
	CombatManager._apply_status_effect(target, "Burning", 3)
	_damage_dealt("spontaneous_combustion", caster, target)
	if target.has_status("Burning"):
		_fail("spontaneous_combustion left the target still Burning — the stacks "
			+ "it spent were not removed")
	_cleanup([caster, target])
	_done()


## And with no fire to spend, there is no explosion.
## And with no fire to spend, there is no explosion.
##
## Asserted on the REPORTED OUTCOME rather than the damage. With no Burning to
## count, the formula yields zero either way, so the damage number cannot tell
## "the spell was blocked" apart from "the spell resolved to nothing" — and the
## arena needs that difference to tell the player why nothing happened.
func _check_requires_status_blocks_the_spell() -> void:
	var caster := _make_unit(Vector2i(5, 5), 0, 15)
	var target := _make_unit(Vector2i(6, 5), 1)
	var spell: Dictionary = CombatManager.get_spell("spontaneous_combustion")
	var before: int = target.current_hp
	var result: Dictionary = CombatManager._apply_spell_effects(caster, target, spell, 0)

	if target.current_hp != before:
		_fail("spontaneous_combustion dealt %d to a target that was not Burning"
			% (before - target.current_hp))

	var reported := false
	for effect in result.get("effects_applied", []):
		if effect.get("type", "") == "no_effect":
			reported = true
	if not reported:
		_fail("spontaneous_combustion on a target with no Burning reported %s — "
			% str(result.get("effects_applied", []))
			+ "nothing says the requirement was unmet")
	_cleanup([caster, target])
	_done()


## An unknown formula must resolve to nothing and complain, not fall back to a
## number that looks like it worked. (Stage 3a Task 4: the formula is written
## in a damage effect's amount now; the resolver refuses the effect.)
func _check_unknown_formula_deals_nothing() -> void:
	var caster := _make_unit(Vector2i(5, 5), 0, 20)
	var target := _make_unit(Vector2i(6, 5), 1)
	var fake := {"id": "verify_fake", "effects": [{"op": "damage",
		"amount": {"formula": "no_such_formula"}, "type": "fire"}]}
	var before: int = target.current_hp
	CombatManager._apply_spell_effects(caster, target, fake, 0)
	if target.current_hp != before:
		_fail("an unknown damage formula dealt %d" % (before - target.current_hp))
	_cleanup([caster, target])
	_done()


## The sweep that found the original seven: no spell may carry a `damage` value
## the resolver cannot read. Asserted here as well as in validate_data.py
## because this one runs against the parsed database the game actually uses.
## (Stage 3a Task 4: every damage effect's amount must be a magnitude the
## resolver can read, asked of EffectVocab with the spell's own save context.)
func _check_no_spell_deals_nothing_by_accident() -> void:
	var bad: Array[String] = []
	for spell_id in CombatManager.get_all_spell_ids():
		var spell: Dictionary = CombatManager.get_spell(spell_id)
		var ctx: int = EffectVocab.SPELL_SAVE if spell.has("save") else EffectVocab.SPELL_NO_SAVE
		for effect in spell.get("effects", []):
			if str(effect.get("op", "")) != "damage":
				continue
			if not EffectVocab.validate(effect, spell_id, false, ctx).is_empty():
				bad.append(spell_id)
	if not bad.is_empty():
		_fail("%d spell(s) have an unreadable damage effect: %s"
			% [bad.size(), ", ".join(bad)])
	_done()


# ── Saves ────────────────────────────────────────────────────────────────────

## spells.json writes "Focus"; perk data and this file's defaults write "focus".
## SaveSystem normalises at its boundary so neither caller has to remember.
func _check_save_type_is_case_insensitive() -> void:
	if not SaveSystem.is_valid_save_type("Focus"):
		_fail("SaveSystem rejects 'Focus', the spelling every spell in the "
			+ "database uses")
	if not SaveSystem.is_valid_save_type("focus"):
		_fail("SaveSystem rejects 'focus', the spelling perk data uses")

	var defender := _make_unit(Vector2i(5, 5), 0, 20)
	defender.character_data["attributes"]["focus"] = 18
	var upper: float = SaveSystem.success_chance(defender, "Focus", 20)
	var lower: float = SaveSystem.success_chance(defender, "focus", 20)
	if not is_equal_approx(upper, lower):
		_fail("the same save reads %.2f as 'Focus' and %.2f as 'focus' — the "
			% [upper, lower] + "capitalised spelling is losing the attribute")
	_cleanup([defender])
	_done()


# ── Forced movement ──────────────────────────────────────────────────────────

## Surge is a level 1 Water spell dealing 5 damage whose actual point — shove
## the target a tile — sat in an unread `special` key.
func _check_push_moves_the_target() -> void:
	var caster := _make_unit(Vector2i(5, 5), 0, 12)
	var target := _make_unit(Vector2i(6, 5), 1)
	_damage_dealt("surge", caster, target)
	if target.grid_position == Vector2i(6, 5):
		_fail("surge left the target standing on %s — the push never happened"
			% str(target.grid_position))
	_cleanup([caster, target])
	_done()


## And when there is nowhere to go, the wall is the weapon. 5 damage becomes 15.
func _check_blocked_push_deals_its_damage() -> void:
	var caster := _make_unit(Vector2i(5, 5), 0, 12)
	var target := _make_unit(Vector2i(6, 5), 1)
	var wall := _make_unit(Vector2i(7, 5), 1)   # a body blocks a push as surely as stone

	var open_caster := _make_unit(Vector2i(5, 12), 0, 12)
	var open_target := _make_unit(Vector2i(6, 12), 1)

	var blocked: int = _damage_dealt("surge", caster, target)
	var unblocked: int = _damage_dealt("surge", open_caster, open_target)

	if target.grid_position != Vector2i(6, 5):
		_fail("the blocked target moved to %s" % str(target.grid_position))
	# Surge deals 5 and slams for 10, so a working slam is three times the open
	# figure. Plain ">" let a broken slam pass on ±15% variance alone.
	if blocked < unblocked * 2:
		_fail("surge dealt %d into an obstacle and %d into open ground — "
			% [blocked, unblocked] + "the slam damage is not being applied")
	_cleanup([caster, target, wall, open_caster, open_target])
	_done()


## Wave and Tsunami push further for a stronger caster; Surge never does.
func _check_push_scales_with_spellpower() -> void:
	var weak := _make_unit(Vector2i(2, 2), 0, 5)
	var strong := _make_unit(Vector2i(2, 8), 0, 40)
	var t1 := _make_unit(Vector2i(3, 2), 1)
	var t2 := _make_unit(Vector2i(3, 8), 1)

	_damage_dealt("tsunami", weak, t1)
	_damage_dealt("tsunami", strong, t2)
	var weak_dist: int = absi(t1.grid_position.x - 3)
	var strong_dist: int = absi(t2.grid_position.x - 3)
	if strong_dist <= weak_dist:
		_fail("tsunami pushed %d tiles at focus 40 and %d at focus 5 — "
			% [strong_dist, weak_dist] + "per_spellpower is not being read")
	_cleanup([weak, strong, t1, t2])
	_done()


## A scatter has no direction: it puts the target down somewhere else entirely.
func _check_scatter_relocates_the_target() -> void:
	var caster := _make_unit(Vector2i(5, 5), 0, 12)
	var target := _make_unit(Vector2i(8, 5), 1)
	_damage_dealt("air_bomb", caster, target)
	if target.grid_position == Vector2i(8, 5):
		_fail("air_bomb left the target on %s — the scatter never happened"
			% str(target.grid_position))
	_cleanup([caster, target])
	_done()


# ── Repositioning ────────────────────────────────────────────────────────────

## A push is one mode among several now. The refactor must not have cost the
## thing it generalised — perks and the water ladder both still go through here.
func _check_push_still_works_through_reposition() -> void:
	var caster := _make_unit(Vector2i(5, 5), 0, 12)
	var target := _make_unit(Vector2i(6, 5), 1)
	var result: Dictionary = CombatManager.reposition(
		target, {"mode": "push", "tiles": 2}, caster, target.grid_position)
	if target.grid_position != Vector2i(8, 5):
		_fail("a 2-tile push put the target on %s, expected (8, 5)"
			% str(target.grid_position))
	if result.get("moved", 0) != 2:
		_fail("push reported moving %d tiles, expected 2" % result.get("moved", 0))
	_cleanup([caster, target])
	_done()


## Blink, Jump, Get Out and Teleport are one mechanic at four ranges. Each spent
## four months as an unread `special` key.
func _check_self_teleport_moves_the_caster() -> void:
	var caster := _make_unit(Vector2i(5, 5), 0, 12)
	caster.current_mana = 500
	# cast_spell runs the whole turn economy, so the probe has to be the unit
	# whose turn it is and has to have an action to spend.
	caster.actions_remaining = 2
	# Blink is a level 3 Space/Sorcery spell, and cast_spell checks that the
	# caster can actually cast it. Set on this probe alone, so the damage
	# checks above keep their numbers.
	caster.character_data["skills"] = {"space_magic": 9, "sorcery": 9}
	CombatManager.turn_order = [caster]
	CombatManager.current_unit_index = 0
	var dest := Vector2i(9, 5)
	var result: Dictionary = CombatManager.cast_spell(caster, "blink", dest)
	if not result.get("success", false):
		_fail("blink failed: %s" % str(result.get("reason", "?")))
	elif caster.grid_position != dest:
		_fail("blink left the caster on %s, expected %s"
			% [str(caster.grid_position), str(dest)])
	CombatManager.turn_order = []
	CombatManager.current_unit_index = 0
	_cleanup([caster])
	_done()


## Range is what separates them, so it has to bite.
func _check_teleport_respects_its_range() -> void:
	var caster := _make_unit(Vector2i(5, 5), 0, 12)
	caster.current_mana = 500
	var far := Vector2i(5 + 20, 5)
	var result: Dictionary = CombatManager.reposition(
		caster, {"mode": "teleport", "self": true, "range": 3}, caster, far)
	if result.get("ok", false):
		_fail("a range 3 teleport reached %s, 20 tiles away" % str(far))
	if caster.grid_position != Vector2i(5, 5):
		_fail("the caster moved to %s despite the refusal" % str(caster.grid_position))
	_cleanup([caster])
	_done()


## Both units move at once, or the first would be blocked by the second.
func _check_swap_exchanges_two_units() -> void:
	var caster := _make_unit(Vector2i(5, 5), 0, 12)
	var other := _make_unit(Vector2i(9, 9), 1)
	CombatManager.reposition(caster, {"mode": "swap"}, caster, Vector2i(9, 9))
	if caster.grid_position != Vector2i(9, 9):
		_fail("after a swap the caster is on %s, expected (9, 9)"
			% str(caster.grid_position))
	if other.grid_position != Vector2i(5, 5):
		_fail("after a swap the other unit is on %s, expected (5, 5)"
			% str(other.grid_position))
	_cleanup([caster, other])
	_done()


## Dimensional Anchor pins someone to the plane. That stops a teleport and not a
## shove — being nailed to the world does not make you heavy.
func _check_anchored_blocks_placement_but_not_a_shove() -> void:
	var caster := _make_unit(Vector2i(5, 5), 0, 12)
	var victim := _make_unit(Vector2i(6, 5), 1)
	CombatManager._apply_status_effect(victim, "Anchored", 5)

	var teleported: Dictionary = CombatManager.reposition(
		victim, {"mode": "teleport", "range": 5}, caster, Vector2i(6, 9))
	if teleported.get("ok", false):
		_fail("an Anchored unit teleported to %s" % str(victim.grid_position))

	var shoved: Dictionary = CombatManager.reposition(
		victim, {"mode": "push", "tiles": 1}, caster, victim.grid_position)
	if shoved.get("moved", 0) != 1:
		_fail("an Anchored unit resisted a shove (moved %d) — anchoring should "
			% shoved.get("moved", 0) + "stop displacement, not force")
	_cleanup([caster, victim])
	_done()


# ── Status operations ────────────────────────────────────────────────────────

## The bug that shipped: `statuses_removed` says WHICH statuses to remove, and
## the combat reader used its LENGTH as a count. `cleanse: ["all_negative"]` is
## a one-element list, so the spell that promises to remove everything removed
## exactly one thing.
func _check_cleanse_removes_everything_not_one_thing() -> void:
	var caster := _make_unit(Vector2i(5, 5), 0, 15)
	var target := _make_unit(Vector2i(6, 5), 0)
	for status in ["Poisoned", "Bleeding", "Slowed", "Burning"]:
		CombatManager._apply_status_effect(target, status, 3)
	var before: int = target.status_effects.size()

	var spell: Dictionary = CombatManager.get_spell("cleanse")
	CombatManager._apply_spell_effects(caster, target, spell, 0)

	if target.status_effects.size() >= before:
		_fail("cleanse removed nothing from %d debuffs" % before)
	elif target.status_effects.size() > 0:
		_fail("cleanse left %d of %d debuffs — it is still removing a count "
			% [target.status_effects.size(), before]
			+ "rather than everything the tag names")
	_cleanup([caster, target])
	_done()


## And a named list must take the ones it names, not whatever is nearest.
func _check_named_removal_takes_the_named_status() -> void:
	var caster := _make_unit(Vector2i(5, 5), 0, 15)
	var target := _make_unit(Vector2i(6, 5), 0)
	# Poisoned first, so a reader that takes "the first dispellable debuff"
	# takes the wrong one.
	CombatManager._apply_status_effect(target, "Poisoned", 3)
	CombatManager._apply_status_effect(target, "Burning", 3)

	var spell: Dictionary = CombatManager.get_spell("cooling_mist")
	CombatManager._apply_spell_effects(caster, target, spell, 0)

	if target.has_status("Burning"):
		_fail("cooling_mist left the Burning it names")
	if not target.has_status("Poisoned"):
		_fail("cooling_mist removed the Poison it does not name")
	_cleanup([caster, target])
	_done()


func _check_count_caps_a_removal() -> void:
	var caster := _make_unit(Vector2i(5, 5), 0, 15)
	var target := _make_unit(Vector2i(6, 5), 0)
	for status in ["Poisoned", "Bleeding", "Slowed"]:
		CombatManager._apply_status_effect(target, status, 3)

	# Cure removes exactly one — "reliably", which is its whole level 1 identity.
	var spell: Dictionary = CombatManager.get_spell("cure")
	CombatManager._apply_spell_effects(caster, target, spell, 0)
	if target.status_effects.size() != 2:
		_fail("cure left %d of 3 debuffs, expected 2" % target.status_effects.size())
	_cleanup([caster, target])
	_done()


## A dispel does not care whose side an effect is on — that is what separates
## it from a cleanse.
func _check_dispel_takes_buffs_too() -> void:
	var caster := _make_unit(Vector2i(5, 5), 0, 15)
	var target := _make_unit(Vector2i(6, 5), 1)
	CombatManager._apply_status_effect(target, "Blessed", 3)
	CombatManager._apply_status_effect(target, "Poisoned", 3)

	var spell: Dictionary = CombatManager.get_spell("dispel")
	CombatManager._apply_spell_effects(caster, target, spell, 0)
	if target.has_status("Blessed"):
		_fail("dispel left a buff in place — it is only cleansing debuffs")
	if target.has_status("Poisoned"):
		_fail("dispel left a debuff in place")
	_cleanup([caster, target])
	_done()


## Stealing is not deleting: the buff has to arrive on the thief.
func _check_steal_moves_a_buff_to_the_thief() -> void:
	var caster := _make_unit(Vector2i(5, 5), 0, 15)
	var victim := _make_unit(Vector2i(6, 5), 1)
	CombatManager._apply_status_effect(victim, "Blessed", 4)
	CombatManager._apply_status_effect(victim, "Poisoned", 4)

	var spell: Dictionary = CombatManager.get_spell("steal_blessings")
	CombatManager._apply_spell_effects(caster, victim, spell, 0)

	if victim.has_status("Blessed"):
		_fail("steal_blessings left the blessing on its victim")
	if not caster.has_status("Blessed"):
		_fail("steal_blessings removed the blessing but the caster did not gain it")
	if not victim.has_status("Poisoned"):
		_fail("steal_blessings took a debuff as well — it selects buffs only")
	_cleanup([caster, victim])
	_done()


## Heat Transfer's own data says no stacks are lost. Every stack lifted off an
## ally has to land on an enemy.
func _check_transfer_loses_nothing() -> void:
	var caster := _make_unit(Vector2i(5, 5), 0, 15)
	var ally := _make_unit(Vector2i(6, 5), 0)
	var foe_a := _make_unit(Vector2i(9, 5), 1)
	var foe_b := _make_unit(Vector2i(9, 7), 1)

	for _i in 3:
		CombatManager._apply_status_effect(ally, "Burning", 3)
	CombatManager._apply_status_effect(caster, "Burning", 3)
	var lifted: int = _burning_entries(ally, "Burning") \
		+ _burning_entries(caster, "Burning")

	var spell: Dictionary = CombatManager.get_spell("heat_transfer")
	CombatManager._apply_spell_effects(caster, foe_a, spell, 0)

	var on_allies: int = _burning_entries(ally, "Burning") \
		+ _burning_entries(caster, "Burning")
	var on_foes: int = _burning_entries(foe_a, "Burning") \
		+ _burning_entries(foe_b, "Burning")
	if on_allies != 0:
		_fail("heat_transfer left %d burning stack(s) on the party" % on_allies)
	if on_foes != lifted:
		_fail("heat_transfer lifted %d stack(s) and delivered %d — stacks were lost"
			% [lifted, on_foes])
	_cleanup([caster, ally, foe_a, foe_b])
	_done()


## Each debuff shed becomes a bolt, so a heavily afflicted caster detonates
## harder. If the burst is flat, the spell has no reason to exist.
func _check_convert_scales_with_what_it_spends() -> void:
	var light := _make_unit(Vector2i(2, 2), 0, 15)
	var foe_light := _make_unit(Vector2i(3, 2), 1)
	CombatManager._apply_status_effect(light, "Poisoned", 3)

	var heavy := _make_unit(Vector2i(2, 8), 0, 15)
	var foe_heavy := _make_unit(Vector2i(3, 8), 1)
	for status in ["Poisoned", "Bleeding", "Slowed", "Burning"]:
		CombatManager._apply_status_effect(heavy, status, 3)

	# Cast for real (stage 3a Task 4 setup change): the spell is self-aimed,
	# and its convert spends the caster's own debuffs, which only a real cast
	# makes its recipient. It used to be applied to the foe directly, through
	# the old `status_ops` block that named the caster itself.
	var hp_light: int = foe_light.current_hp
	var hp_heavy: int = foe_heavy.current_hp
	_cast_as(light, "flash_of_radiance", light.grid_position)
	_cast_as(heavy, "flash_of_radiance", heavy.grid_position)

	var dealt_light: int = hp_light - foe_light.current_hp
	var dealt_heavy: int = hp_heavy - foe_heavy.current_hp
	if dealt_light <= 0:
		_fail("flash_of_radiance with one debuff dealt %d" % dealt_light)
	if dealt_heavy <= dealt_light:
		_fail("flash_of_radiance dealt %d with four debuffs and %d with one — "
			% [dealt_heavy, dealt_light] + "the burst does not scale with what it spends")
	if light.has_status("Poisoned") or heavy.has_status("Burning"):
		_fail("flash_of_radiance did not shed the debuffs it spent")
	_cleanup([light, foe_light, heavy, foe_heavy])
	_done()


# ── Resurrection ─────────────────────────────────────────────────────────────

func _down(unit: CombatUnit) -> void:
	unit.is_dead = true
	unit.is_bleeding_out = false
	unit.current_hp = 0


## raise_dead is 135 mana and did nothing at all — the game had no working
## resurrection at any tier.
func _check_raise_dead_returns_a_dead_unit() -> void:
	var caster := _make_unit(Vector2i(5, 5), 0, 15)
	var corpse := _make_unit(Vector2i(6, 5), 0)
	_down(corpse)

	var spell: Dictionary = CombatManager.get_spell("raise_dead")
	CombatManager._apply_spell_effects(caster, corpse, spell, 0)
	if corpse.is_dead:
		_fail("raise_dead left the target dead")
	elif corpse.current_hp < 1:
		_fail("raise_dead returned the target at %d hp — a resurrection that "
			% corpse.current_hp + "returns someone at zero kills them again")
	_cleanup([caster, corpse])
	_done()


## The 225-mana version returns you whole; the 135-mana one returns you standing.
## If they are the same, the tier does not exist.
func _check_resurrect_returns_more_than_raise_dead() -> void:
	var caster := _make_unit(Vector2i(5, 5), 0, 15)
	var a := _make_unit(Vector2i(6, 5), 0)
	var b := _make_unit(Vector2i(7, 5), 0)
	_down(a)
	_down(b)

	CombatManager._apply_spell_effects(caster, a, CombatManager.get_spell("raise_dead"), 0)
	CombatManager._apply_spell_effects(caster, b, CombatManager.get_spell("resurrect"), 0)
	if b.current_hp <= a.current_hp:
		_fail("resurrect returned %d hp and raise_dead %d — the 225-mana spell "
			% [b.current_hp, a.current_hp] + "is no better than the 135-mana one")
	if b.current_hp != b.max_hp:
		_fail("resurrect returned %d of %d hp" % [b.current_hp, b.max_hp])
	_cleanup([caster, a, b])
	_done()


## Balefire and the funeral pyre leave nothing to raise. This is the only hard
## refusal in the system and what makes those spells worth casting.
func _check_destroyed_corpse_refuses_resurrection() -> void:
	var caster := _make_unit(Vector2i(5, 5), 0, 15)
	var corpse := _make_unit(Vector2i(6, 5), 0)
	_down(corpse)
	corpse.corpse_destroyed = true

	CombatManager._apply_spell_effects(caster, corpse, CombatManager.get_spell("resurrect"), 0)
	if not corpse.is_dead:
		_fail("resurrect raised someone whose body was destroyed")
	_cleanup([caster, corpse])
	_done()


func _check_resurrection_refuses_the_living() -> void:
	var caster := _make_unit(Vector2i(5, 5), 0, 15)
	var alive := _make_unit(Vector2i(6, 5), 0)
	alive.current_hp = 40

	CombatManager._apply_spell_effects(caster, alive, CombatManager.get_spell("resurrect"), 0)
	if alive.current_hp != 40:
		_fail("resurrect healed a living target to %d — it should refuse them"
			% alive.current_hp)
	_cleanup([caster, alive])
	_done()


## Breath of Heaven raises everyone on the caster's side, which is the whole
## point of a 225-mana spell with that name.
func _check_breath_of_heaven_reaches_the_whole_party() -> void:
	var caster := _make_unit(Vector2i(5, 5), 0, 15)
	var a := _make_unit(Vector2i(6, 5), 0)
	var b := _make_unit(Vector2i(7, 5), 0)
	var foe := _make_unit(Vector2i(8, 5), 1)
	_down(a)
	_down(b)
	_down(foe)

	CombatManager._apply_spell_effects(caster, a, CombatManager.get_spell("breath_of_heaven"), 0)
	if a.is_dead or b.is_dead:
		_fail("breath_of_heaven raised %s — it should reach every fallen ally"
			% ("neither" if a.is_dead and b.is_dead else "only one"))
	if not foe.is_dead:
		_fail("breath_of_heaven raised an enemy")
	_cleanup([caster, a, b, foe])
	_done()


## The targeting filtered on is_bleeding_out alone, so the only people a
## resurrection could reach were the ones not yet dead.
func _check_a_dead_ally_can_be_targeted() -> void:
	var caster := _make_unit(Vector2i(5, 5), 0, 15)
	caster.character_data["skills"] = {"white_magic": 9, "sorcery": 9}
	var corpse := _make_unit(Vector2i(6, 5), 0)
	_down(corpse)

	var tiles: Array[Vector2i] = CombatManager.get_spell_targets(caster, "raise_dead")
	if not corpse.grid_position in tiles:
		_fail("a dead ally's tile is not offered as a target for raise_dead — "
			+ "the spell cannot be aimed at the person it exists for")
	_cleanup([caster, corpse])
	_done()


## Out of combat, resurrection reaches the record of the dead rather than a unit
## on a grid. That record is what lets an event offer it at all.
func _check_the_fallen_are_recorded_and_can_be_raised() -> void:
	var saved_party: Array = CharacterSystem.party.duplicate()
	var saved_fallen: Array = CharacterSystem.fallen.duplicate()
	CharacterSystem.party.clear()
	CharacterSystem.fallen.clear()

	for who in ["Leader", "Doomed"]:
		var c: Dictionary = CharacterSystem.create_blank_character()
		c["name"] = who
		CharacterSystem.party.append(c)

	if not CharacterSystem.record_fallen(1, "killed in battle"):
		_fail("record_fallen refused a valid companion")
	if CharacterSystem.party.size() != 1:
		_fail("the fallen companion is still in the party")
	if CharacterSystem.get_fallen().size() != 1:
		_fail("the fallen companion was not recorded — an event has nobody to raise")

	var raised: Dictionary = CharacterSystem.restore_fallen(0, 50)
	if raised.is_empty():
		_fail("restore_fallen returned nobody")
	elif CharacterSystem.party.size() != 2:
		_fail("the raised companion did not rejoin the party")
	elif raised.get("derived", {}).get("current_hp", 0) <= 0:
		_fail("the raised companion came back at %d hp"
			% raised.get("derived", {}).get("current_hp", 0))
	if not CharacterSystem.get_fallen().is_empty():
		_fail("the raised companion is still listed among the dead")

	CharacterSystem.party.assign(saved_party)
	CharacterSystem.fallen.assign(saved_fallen)
	_done()


## The checks above call _apply_spell_effects directly, which skips target
## resolution entirely — so reverting `single_corpse` to bleeding-out-only left
## every one of them green while the spell became uncastable at a corpse. This
## one goes through cast_spell, the way the game does.
func _check_raise_dead_cast_end_to_end() -> void:
	var caster := _make_unit(Vector2i(5, 5), 0, 15)
	caster.character_data["skills"] = {"white_magic": 9, "sorcery": 9}
	caster.current_mana = 500
	caster.actions_remaining = 2
	CombatManager.turn_order = [caster]
	CombatManager.current_unit_index = 0

	var corpse := _make_unit(Vector2i(6, 5), 0)
	_down(corpse)

	var result: Dictionary = CombatManager.cast_spell(caster, "raise_dead", corpse.grid_position)
	if not result.get("success", false):
		_fail("casting raise_dead at a dead ally failed: %s"
			% str(result.get("reason", "?")))
	elif corpse.is_dead:
		_fail("raise_dead reported success and the ally is still dead — the "
			+ "cast found no targets")

	CombatManager.turn_order = []
	CombatManager.current_unit_index = 0
	_cleanup([caster, corpse])
	_done()


# ── Save gates, kill rewards, resource operations ────────────────────────────

## Midas Touch is 300 mana — the most expensive spell in the game — and did
## nothing. A hard save resists it entirely; failing it is death.
func _check_failed_save_kills_and_passed_save_does_not() -> void:
	var caster := _make_unit(Vector2i(5, 5), 0, 40)
	# A feeble victim fails; a formidable one passes. The save is the spell.
	var feeble := _make_unit(Vector2i(6, 5), 1)
	feeble.character_data["attributes"]["constitution"] = 1
	var stout := _make_unit(Vector2i(7, 5), 1)
	stout.character_data["attributes"]["constitution"] = 80

	var spell: Dictionary = CombatManager.get_spell("midas_touch")
	var feeble_deaths := 0
	var stout_deaths := 0
	for _i in 12:
		feeble.is_dead = false
		feeble.current_hp = feeble.max_hp
		stout.is_dead = false
		stout.current_hp = stout.max_hp
		CombatManager._apply_spell_effects(caster, feeble, spell, 0)
		CombatManager._apply_spell_effects(caster, stout, spell, 0)
		if feeble.current_hp <= 0:
			feeble_deaths += 1
		if stout.current_hp <= 0:
			stout_deaths += 1

	if feeble_deaths == 0:
		_fail("midas_touch killed nobody across 12 casts at a constitution-1 target")
	if stout_deaths >= feeble_deaths:
		_fail("midas_touch killed a constitution-80 target %d times and a "
			% stout_deaths + "constitution-1 target %d — the save is not gating it"
			% feeble_deaths)
	_cleanup([caster, feeble, stout])
	_done()


## And what is left is worth taking.
func _check_a_kill_can_pay_gold() -> void:
	var caster := _make_unit(Vector2i(5, 5), 0, 40)
	caster.team = 0
	var victim := _make_unit(Vector2i(6, 5), 1)
	victim.character_data["attributes"]["constitution"] = 1
	victim.character_data["xp_earned"] = 2000

	var before: int = GameState.gold
	# Through a real cast path (a scroll): since stage 3a the cast pays a
	# spell's on_kill for each target it brought down, not the effect code.
	for _i in 12:
		victim.is_dead = false
		victim.is_bleeding_out = false
		victim.current_hp = victim.max_hp
		CombatManager._use_scroll(caster, {"spell_id": "midas_touch"}, victim.grid_position)
	if GameState.gold <= before:
		_fail("midas_touch killed its target repeatedly and paid no gold")
	GameState.gold = before
	_cleanup([caster, victim])
	_done()


## A pauper is not worth as much as a champion.
func _check_gold_scales_with_what_was_killed() -> void:
	var caster := _make_unit(Vector2i(5, 5), 0, 40)
	var spell: Dictionary = CombatManager.get_spell("midas_touch")

	var earned := []
	for worth in [100, 5000]:
		var victim := _make_unit(Vector2i(6, 5), 1)
		victim.character_data["attributes"]["constitution"] = 1
		victim.character_data["xp_earned"] = worth
		var before: int = GameState.gold
		for _i in 12:
			victim.is_dead = false
			victim.is_bleeding_out = false
			victim.current_hp = victim.max_hp
			CombatManager._use_scroll(caster, {"spell_id": spell.id}, victim.grid_position)
		earned.append(GameState.gold - before)
		GameState.gold = before
		_cleanup([victim])

	# Fifty times the worth should pay far more than fifty times nothing. A
	# plain ">" is not enough: a nat 20 always saves, so the two runs kill
	# slightly different numbers of times and a flat, unscaled reward can come
	# out ahead on kill count alone.
	if earned[0] <= 0:
		_fail("midas_touch paid nothing for 12 casts at a 100-xp target, so "
			+ "the scaling comparison below would prove nothing")
	if earned[1] < earned[0] * 10:
		_fail("killing a 5000-xp enemy paid %d and a 100-xp one paid %d — the "
			% [earned[1], earned[0]] + "reward is not scaling with what died")
	_cleanup([caster])
	_done()


## The gate carries statuses too — this is what metal_to_mud used to do through
## its own separate field, and it must survive the consolidation.
func _check_save_gate_statuses_still_apply() -> void:
	var caster := _make_unit(Vector2i(5, 5), 0, 40)
	var victim := _make_unit(Vector2i(6, 5), 1)
	victim.character_data["attributes"]["constitution"] = 1

	var spell: Dictionary = CombatManager.get_spell("metal_to_mud")
	var landed := false
	for _i in 12:
		victim.status_effects.clear()
		CombatManager._apply_spell_effects(caster, victim, spell, 0)
		if victim.has_status("Armor_Reduced") or victim.has_status("Damage_Debuff"):
			landed = true
			break
	if not landed:
		_fail("metal_to_mud never applied its statuses across 12 casts at a "
			+ "constitution-1 target")
	_cleanup([caster, victim])
	_done()


## Bitter Word's author note was the specification: the damage always applies
## and the save is only against the silence. So a target who passes every save
## must still be taking damage.
func _check_damage_lands_regardless_of_the_save() -> void:
	var caster := _make_unit(Vector2i(5, 5), 0, 10)
	var stout := _make_unit(Vector2i(6, 5), 1)
	stout.character_data["attributes"]["focus"] = 80

	var spell: Dictionary = CombatManager.get_spell("bitter_word")
	var before: int = stout.current_hp
	for _i in 6:
		CombatManager._apply_spell_effects(caster, stout, spell, 0)
	if stout.current_hp >= before:
		_fail("bitter_word dealt nothing to a target who resisted the silence — "
			+ "the damage is being gated on the save it should not be")
	_cleanup([caster, stout])
	_done()


## Mana Drain takes what a caster is holding and keeps it.
func _check_mana_transfer_moves_what_was_there() -> void:
	var caster := _make_unit(Vector2i(5, 5), 0, 20)
	var victim := _make_unit(Vector2i(6, 5), 1)
	caster.max_mana = 300
	caster.current_mana = 50
	victim.max_mana = 200
	victim.current_mana = 200

	var spell: Dictionary = CombatManager.get_spell("mana_drain")
	CombatManager._apply_spell_effects(caster, victim, spell, 0)

	if victim.current_mana >= 200:
		_fail("mana_drain left the victim with %d of 200 mana" % victim.current_mana)
	if caster.current_mana <= 50:
		_fail("mana_drain took the victim's mana and gave the caster none "
			+ "(still %d)" % caster.current_mana)
	_cleanup([caster, victim])
	_done()


## Draining an empty pool must not conjure the resource. A transfer hands on
## only what was actually there.
func _check_a_transfer_cannot_create_what_is_not_there() -> void:
	var caster := _make_unit(Vector2i(5, 5), 0, 20)
	var victim := _make_unit(Vector2i(6, 5), 1)
	caster.max_mana = 300
	caster.current_mana = 10
	victim.max_mana = 200
	victim.current_mana = 0

	var spell: Dictionary = CombatManager.get_spell("mana_drain")
	CombatManager._apply_spell_effects(caster, victim, spell, 0)
	if caster.current_mana != 10:
		_fail("draining an empty caster gave the thief %d mana, up from 10"
			% caster.current_mana)
	if victim.current_mana < 0:
		_fail("the victim's mana went negative: %d" % victim.current_mana)
	_cleanup([caster, victim])
	_done()


# ── Retaliation and granted resistance ───────────────────────────────────────

## `grants_resistance` was missing until Inner Flame needed it: a status could
## make you WEAKER to an element in data, and could only make you stronger
## through a hand-written effect string.
func _check_inner_flame_grants_resistance() -> void:
	var caster := _make_unit(Vector2i(5, 5), 0, 12)
	var before_fire: float = caster.get_resistance("fire")
	var before_ice: float = caster.get_resistance("ice")

	CombatManager._apply_spell_effects(caster, caster,
		CombatManager.get_spell("inner_flame"), 0)

	if caster.get_resistance("fire") <= before_fire:
		_fail("inner_flame left fire resistance at %.0f" % caster.get_resistance("fire"))
	if caster.get_resistance("ice") <= before_ice:
		_fail("inner_flame left ice resistance at %.0f" % caster.get_resistance("ice"))
	_cleanup([caster])
	_done()


## "The body radiates heat" — anyone who closes to melee catches light.
func _check_inner_flame_burns_whoever_strikes_it() -> void:
	var caster := _make_unit(Vector2i(5, 5), 0, 12)
	var attacker := _make_unit(Vector2i(6, 5), 1)
	CombatManager._apply_status_effect(caster, "Inner_Flame", 5)

	CombatManager._process_reactive_statuses(attacker, caster, {"damage": 10})
	if not attacker.has_status("Burning"):
		_fail("striking a unit with Inner Flame in melee did not set the "
			+ "attacker alight")
	_cleanup([caster, attacker])
	_done()


## Melee retaliation answers a blade and not a spell from across the room.
## Pain Mirror, which declares `range: any`, answers both.
func _check_retaliation_respects_its_range() -> void:
	var defender := _make_unit(Vector2i(5, 5), 0, 12)
	var far := _make_unit(Vector2i(20, 20), 1)
	CombatManager._apply_status_effect(defender, "Inner_Flame", 5)

	CombatManager._process_reactive_statuses(far, defender, {"damage": 10})
	if far.has_status("Burning"):
		_fail("a melee retaliation reached an attacker 15 tiles away")

	var mirrored := _make_unit(Vector2i(21, 21), 1)
	var reflector := _make_unit(Vector2i(6, 6), 0)
	CombatManager._apply_status_effect(reflector, "Pain_Mirror", 5)
	var before: int = mirrored.current_hp
	CombatManager._process_reactive_statuses(mirrored, reflector, {"damage": 40})
	if mirrored.current_hp >= before:
		_fail("Pain Mirror declares `range: any` and reflected nothing at a "
			+ "distant attacker")
	_cleanup([defender, far, mirrored, reflector])
	_done()


# ── A resistible aura ────────────────────────────────────────────────────────

## The mirage confuses, but it is something you could see through rather than
## something you dodge — so it is a save, not a flat chance.
func _check_mirage_confusion_can_be_resisted() -> void:
	var caster := _make_unit(Vector2i(5, 5), 0, 30)
	var weak := _make_unit(Vector2i(6, 5), 1)
	weak.character_data["attributes"]["focus"] = 1
	var sharp := _make_unit(Vector2i(7, 5), 1)
	sharp.character_data["attributes"]["focus"] = 60
	CombatManager._apply_status_effect(caster, "Shining_Mirage", 9)

	var weak_hits := 0
	var sharp_hits := 0
	for _i in 20:
		weak.status_effects.clear()
		sharp.status_effects.clear()
		weak.aura_save_passes.clear()
		sharp.aura_save_passes.clear()
		CombatManager._process_auras(caster)
		if weak.has_status("Confused"):
			weak_hits += 1
		if sharp.has_status("Confused"):
			sharp_hits += 1

	if weak_hits == 0:
		_fail("the mirage confused a focus-1 enemy 0 times in 20")
	if sharp_hits >= weak_hits:
		_fail("the mirage confused a focus-60 enemy %d times and a focus-1 one "
			% sharp_hits + "%d — the save is not gating it" % weak_hits)
	_cleanup([caster, weak, sharp])
	_done()


## A fight's start puts an aura's status on once, so a unit that resists it
## makes one save, not two (prepare_unit_for_combat used to seed the auras and
## the start seeded them again: a second roll, and a second pass counted).
func _check_fight_start_seeds_an_aura_once() -> void:
	var caster := _make_unit(Vector2i(5, 5), 0, 30)
	var enemy := _make_unit(Vector2i(6, 5), 1)
	enemy.character_data["attributes"]["focus"] = 200
	CombatManager._apply_status_effect(caster, "Shining_Mirage", 9)
	var most := 0
	for _i in 10:
		enemy.status_effects.clear()
		enemy.aura_save_passes.clear()
		CombatManager.prepare_everyone_for_combat()
		most = maxi(most, int(enemy.aura_save_passes.get("shining_mirage", 0)))
	if most > 1:
		_fail("the fight's start rolled the mirage's save %d times for one enemy" % most)
	if most == 0:
		_fail("a focus-200 enemy never passed the mirage's save at the fight's start")
	_cleanup([caster, enemy])
	_done()


## And it wears out against anyone who keeps their head: each save they make
## drops the DC they personally face.
func _check_mirage_wears_out_against_whoever_resists_it() -> void:
	var caster := _make_unit(Vector2i(5, 5), 0, 30)
	var enemy := _make_unit(Vector2i(6, 5), 1)
	enemy.character_data["attributes"]["focus"] = 40
	CombatManager._apply_status_effect(caster, "Shining_Mirage", 9)

	for _i in 12:
		enemy.status_effects.clear()
		CombatManager._process_auras(caster)
	var passes: int = int(enemy.aura_save_passes.get("shining_mirage", 0))
	if passes <= 0:
		_fail("a focus-40 enemy recorded no successful saves in 12 turns, so "
			+ "the DC can never decay")
	_cleanup([caster, enemy])
	_done()


# ── Turn order and battlefield-wide effects ──────────────────────────────────

## Nail the Sun: every other combatant loses their next turn, so the caster
## acts again before anyone moves. The "extra turn" its old key described is
## the CONSEQUENCE of that, not a second effect — granting both would pay the
## caster twice.
func _check_time_stops_for_everyone_but_the_caster() -> void:
	var caster := _make_unit(Vector2i(5, 5), 0, 30)
	var ally := _make_unit(Vector2i(6, 5), 0)
	var foe := _make_unit(Vector2i(7, 5), 1)

	var spell: Dictionary = CombatManager.get_spell("nail_the_sun")
	for target in CombatManager._get_spell_targets(caster, spell, caster.grid_position):
		CombatManager._apply_spell_effects(caster, target, spell, 0)

	if not ally.has_status("Time_Stopped"):
		_fail("nail_the_sun left an ally still moving — time stops for the field")
	if not foe.has_status("Time_Stopped"):
		_fail("nail_the_sun left an enemy still moving")
	if caster.has_status("Time_Stopped"):
		_fail("nail_the_sun froze the caster, who is the one holding the nail")
	_cleanup([caster, ally, foe])
	_done()


## There is no time in which to shake it off.
func _check_time_stopped_cannot_be_cleansed() -> void:
	var caster := _make_unit(Vector2i(5, 5), 0, 30)
	var victim := _make_unit(Vector2i(6, 5), 1)
	CombatManager._apply_status_effect(victim, "Time_Stopped", 1)

	CombatManager._remove_selected_statuses(victim, {"tag": "all_negative"})
	if not victim.has_status("Time_Stopped"):
		_fail("a cleanse removed Time_Stopped, which is declared undispellable")
	_cleanup([caster, victim])
	_done()


## Three spells said `target: battlefield` and nothing resolved the word, so
## they had no targets at all.
func _check_battlefield_targeting_resolves() -> void:
	var caster := _make_unit(Vector2i(5, 5), 0, 30)
	var ally := _make_unit(Vector2i(6, 5), 0)
	var foe := _make_unit(Vector2i(7, 5), 1)

	# up_to_eleven says `target: battlefield` in its data, which is the word its
	# author used and which nothing resolved. The normaliser's job is to turn it
	# into the one _get_spell_targets knows.
	var spell: Dictionary = CombatManager.get_spell("up_to_eleven")
	if spell.get("targeting", "") != "global":
		_fail("`target: battlefield` normalised to targeting '%s', expected "
			% str(spell.get("targeting", "")) + "'global'")
	var targets: Array = CombatManager._get_spell_targets(caster, spell, caster.grid_position)
	if targets.size() != 2:
		_fail("a battlefield spell found %d targets among caster + 2 others, "
			% targets.size() + "expected 2")
	if caster in targets:
		_fail("`eligible: others` included the caster")
	_cleanup([caster, ally, foe])
	_done()


## Up to Eleven stuns the enemy and merely rattles your own people. One spell,
## two payloads.
func _check_a_spell_can_treat_the_two_sides_differently() -> void:
	var caster := _make_unit(Vector2i(5, 5), 0, 30)
	var ally := _make_unit(Vector2i(6, 5), 0)
	var foe := _make_unit(Vector2i(7, 5), 1)
	foe.character_data["attributes"]["constitution"] = 1

	var spell: Dictionary = CombatManager.get_spell("up_to_eleven")
	for target in CombatManager._get_spell_targets(caster, spell, caster.grid_position):
		CombatManager._apply_spell_effects(caster, target, spell, 0)

	if not ally.has_status("Disoriented"):
		_fail("up_to_eleven left the caster's own side untouched")
	if ally.has_status("Stunned"):
		_fail("up_to_eleven stunned an ally — the enemy branch reached the "
			+ "wrong side")
	if not foe.has_status("Stunned"):
		_fail("up_to_eleven did not stun a constitution-1 enemy")
	_cleanup([caster, ally, foe])
	_done()


## The scheduler the game already had and did not finish: three `*_on_expire`
## effects worked and the fourth carried a TODO and a hardcoded creature name.
## All four are one `expire` trigger on Infected and Doomed now.
func _check_a_status_can_hatch_a_creature_on_expiry() -> void:
	var victim := _make_unit(Vector2i(5, 5), 1)
	var before: int = CombatManager.all_units.size()

	# The hatching is the status's `expire` trigger now (stage 2b Task 6).
	var def: Dictionary = CombatManager.get_status_definition("Infected")
	var hatches: String = ""
	for t in def.get("triggers", []):
		if str(t.get("on", "")) == "expire":
			for e in t.get("effects", []):
				if str(e.get("op", "")) == "summon":
					hatches = str(e.get("as", ""))
	if hatches != "Fungal_Spawn":
		_fail("Infected's expire trigger summons '%s'" % hatches)
	# Infected only ever comes from a spell, so it has a caster, and the
	# spawn fights for that caster (owner ruling 2026-11-27).
	var infector := _make_unit(Vector2i(1, 1), 0)
	CombatManager._apply_status_effect(victim, "Infected", 3, 0, infector)
	for entry in victim.status_effects.duplicate():
		if str(entry.get("status", "")) == "Infected":
			CombatManager._end_status(victim, entry, "expired")

	if CombatManager.all_units.size() <= before:
		_fail("Infected expired and nothing crawled out — the expiry summon "
			+ "never fired")
	else:
		# Clean up whatever hatched.
		for unit in CombatManager.all_units.duplicate():
			if unit != victim and unit != infector and is_instance_valid(unit):
				_cleanup([unit])
	_cleanup([victim, infector])
	_done()


# ── Zones ────────────────────────────────────────────────────────────────────

func _clear_zones() -> void:
	CombatManager.active_zones.clear()


## Who an area spell catches is the spell's own `target.eligible`. This came
## from _spell_is_offensive() instead, which looked for a `spell.effects`
## array — a key no spell in the database has — so it said "not offensive" for
## all 57 area spells and every one of them selected the caster's own team.
## Meteor Shower fell on your party and left the enemy in it untouched.
func _check_an_area_spell_falls_on_the_side_it_names() -> void:
	var caster := _make_unit(Vector2i(4, 4), 0, 12)
	var ally := _make_unit(Vector2i(20, 15), 0)
	var foe := _make_unit(Vector2i(21, 15), 1)

	var hostile: Dictionary = CombatManager.get_spell("meteor_shower")
	var caught: Array = CombatManager._get_spell_targets(caster, hostile, Vector2i(21, 15))
	if not foe in caught:
		_fail("meteor_shower fell on the enemy's tile and did not catch the enemy")
	if ally in caught:
		_fail("meteor_shower caught the caster's own ally — an `eligible: enemy` "
			+ "area spell is selecting the caster's team")

	# And the other way, so the fix is not "everything hits enemies now".
	var kindly: Dictionary = CombatManager.get_spell("blessed_waters")
	var blessed: Array = CombatManager._get_spell_targets(caster, kindly, Vector2i(20, 15))
	if not ally in blessed:
		_fail("blessed_waters did not reach the ally it was centred on")
	if foe in blessed:
		_fail("blessed_waters blessed an enemy — `eligible: ally` is not filtering")

	# `eligible: all` means everyone standing in it, both sides.
	var even: Dictionary = CombatManager.get_spell("rain")
	var wet: Array = CombatManager._get_spell_targets(caster, even, Vector2i(20, 15))
	if not (ally in wet and foe in wet):
		_fail("rain fell on %d of the two units standing in it — `eligible: all` "
			% int((1 if ally in wet else 0) + (1 if foe in wet else 0))
			+ "is being read as one side")
	_cleanup([caster, ally, foe])
	_done()


## Draw Out the Venom moves every affliction off an ally and onto the nearest
## enemy — a cure that costs somebody else. It is the first spell to use the
## `nearest_enemy` role, which is the half most likely to silently resolve to
## the target and cure nobody.
func _check_venom_is_drawn_out_of_an_ally_and_into_an_enemy() -> void:
	var caster := _make_unit(Vector2i(5, 5), 0, 12)
	var patient := _make_unit(Vector2i(6, 5), 0)
	var near_foe := _make_unit(Vector2i(7, 5), 1)
	var far_foe := _make_unit(Vector2i(30, 20), 1)
	caster.current_mana = 300
	caster.actions_remaining = 2
	caster.character_data["skills"] = {"water_magic": 9, "white_magic": 9}
	CombatManager.turn_order = [caster]
	CombatManager.current_unit_index = 0

	CombatManager._apply_status_effect(patient, "Poisoned", 5)
	CombatManager._apply_status_effect(patient, "Bleeding", 5)
	var result: Dictionary = CombatManager.cast_spell(
		caster, "draw_out_the_venom", patient.grid_position)
	if not result.get("success", false):
		_fail("draw_out_the_venom failed: %s" % str(result.get("reason", "?")))
	elif patient.has_status("Poisoned") or patient.has_status("Bleeding"):
		_fail("the ally kept their afflictions")
	elif not near_foe.has_status("Poisoned"):
		_fail("the venom went nowhere — the nearest enemy is not poisoned")
	elif far_foe.has_status("Poisoned"):
		_fail("the venom reached an enemy twenty-five tiles away, so `nearest` "
			+ "is not being resolved")

	CombatManager.turn_order = []
	CombatManager.current_unit_index = 0
	_cleanup([caster, patient, near_foe, far_foe])
	_done()


## Poisonous Cloud and Miasma both carried `cloud_effect: true`, which nothing
## reads, and dispersed the moment they landed. A cloud that does not linger is
## a burst with a misleading name.
func _check_a_cloud_leaves_a_cloud() -> void:
	_clear_zones()
	var caster := _make_unit(Vector2i(19, 15), 0, 12)
	caster.current_mana = 500
	caster.actions_remaining = 2
	caster.character_data["skills"] = {"air_magic": 9, "black_magic": 9, "water_magic": 9}
	CombatManager.turn_order = [caster]
	CombatManager.current_unit_index = 0

	var at := Vector2i(20, 15)
	var result: Dictionary = CombatManager.cast_spell(caster, "poisonous_cloud", at)
	if not result.get("success", false):
		_fail("poisonous_cloud failed: %s" % str(result.get("reason", "?")))
	elif CombatManager.zones_at(at).is_empty():
		_fail("poisonous_cloud left no cloud on the ground it was cast at")
	elif str(CombatManager.zones_at(at)[0].id) != "poison_cloud":
		_fail("poisonous_cloud left a '%s'" % str(CombatManager.zones_at(at)[0].id))

	# And it poisons whoever stands in it, both sides, because a cloud does not
	# know whose side you are on.
	var ally := _make_unit(at, 0)
	var hurt := false
	var poisoned := false
	for _round in 12:
		ally.current_hp = ally.max_hp
		ally.status_effects.clear()
		CombatManager._tick_zones()
		if ally.current_hp < ally.max_hp:
			hurt = true
		if ally.has_status("Poisoned"):
			poisoned = true
		if hurt and poisoned:
			break
	if not hurt:
		_fail("twelve rounds in the cloud did not scratch the ally standing in it")
	if not poisoned:
		_fail("twelve rounds in the cloud never poisoned anyone — a poison "
			+ "cloud that only bruises is a burst with a misleading name")

	CombatManager.turn_order = []
	CombatManager.current_unit_index = 0
	_clear_zones()
	_cleanup([caster, ally])
	_done()


## The wiring nothing else asks about: every zone check below drives
## `place_zone` directly, so the path from a spell's `zone` key to the ground
## could have been cut entirely and every one of them would still pass. This is
## the check that casts one.
func _check_casting_a_zone_spell_puts_it_on_the_ground() -> void:
	_clear_zones()
	var caster := _make_unit(Vector2i(19, 15), 0, 12)
	caster.current_mana = 500
	caster.actions_remaining = 2
	caster.character_data["skills"] = {"earth_magic": 9, "black_magic": 9}
	CombatManager.turn_order = [caster]
	CombatManager.current_unit_index = 0

	var at := Vector2i(20, 15)
	var result: Dictionary = CombatManager.cast_spell(caster, "grave_soil", at)
	if not result.get("success", false):
		_fail("grave_soil failed to cast: %s" % str(result.get("reason", "?")))
	elif CombatManager.zones_at(at).is_empty():
		_fail("grave_soil reported success but left no zone on the ground it "
			+ "was cast at")
	elif str(CombatManager.zones_at(at)[0].id) != "grave_soil":
		_fail("grave_soil left a '%s' on the ground"
			% str(CombatManager.zones_at(at)[0].id))

	CombatManager.turn_order = []
	CombatManager.current_unit_index = 0
	_clear_zones()
	_cleanup([caster])
	_done()


## A spell may both hit and leave something behind. Rain of Mud's torrent
## blinds or slows whoever fails a Finesse save and THEN the ground stays mud,
## so placing the zone must not end the cast — it did, and the save gate of
## every such spell was dead.
func _check_a_zone_spell_still_resolves_its_own_effects() -> void:
	_clear_zones()
	var caster := _make_unit(Vector2i(18, 15), 0, 12)
	caster.current_mana = 900
	caster.character_data["skills"] = {"earth_magic": 9, "water_magic": 9, "sorcery": 9}
	var at := Vector2i(20, 15)
	var foe := _make_unit(at, 1)
	# A save the probe cannot make, so the gate's outcome is not a coin flip.
	foe.character_data["attributes"]["finesse"] = 1
	CharacterSystem.update_derived_stats(foe.character_data)

	var debuffed := false
	for _attempt in 8:
		foe.status_effects.clear()
		caster.actions_remaining = 2
		caster.current_mana = 900
		CombatManager.turn_order = [caster]
		CombatManager.current_unit_index = 0
		_clear_zones()
		var result: Dictionary = CombatManager.cast_spell(caster, "rain_of_mud", at)
		if not result.get("success", false):
			_fail("rain_of_mud failed to cast: %s" % str(result.get("reason", "?")))
			break
		if CombatManager.zones_at(at).is_empty():
			_fail("rain_of_mud left no mud on the ground")
			break
		if not foe.status_effects.is_empty():
			debuffed = true
			break
	if not debuffed:
		_fail("rain_of_mud left mud but never landed its save gate on an enemy "
			+ "standing in the torrent — placing the zone ended the cast")

	CombatManager.turn_order = []
	CombatManager.current_unit_index = 0
	_clear_zones()
	_cleanup([caster, foe])
	_done()


## The footprint comes from the casting spell's own `aoe` block, so a zone
## inherits every shape AoEResolver knows without naming any of them.
func _check_a_zone_covers_the_ground_its_shape_names() -> void:
	_clear_zones()
	var caster := _make_unit(Vector2i(5, 5), 0, 20)
	var centre := Vector2i(12, 8)
	var tiles: Array = AoEResolver.get_tiles(
		{"type": "circle", "size": 2, "origin": "target"},
		caster.grid_position, centre, grid.grid_size)

	if not CombatManager.place_zone("mud", tiles, caster, 5):
		_fail("place_zone refused a valid footprint")
	elif CombatManager.zones_at(centre).is_empty():
		_fail("no zone covers the tile it was centred on")
	elif not CombatManager.zones_at(Vector2i(40, 25)).is_empty():
		_fail("the zone covers ground far outside its shape")
	_clear_zones()
	_cleanup([caster])
	_done()


## `while_inside` is the aura case: it fires every round on whoever is standing
## there, and stops when they leave.
func _check_while_inside_fires_each_round() -> void:
	_clear_zones()
	var caster := _make_unit(Vector2i(2, 2), 0, 20)
	var victim := _make_unit(Vector2i(12, 8), 1)
	CombatManager.place_zone("mud", [Vector2i(12, 8)], caster, 9)

	CombatManager._tick_zones()
	if not victim.has_status("Slowed"):
		_fail("a round in the mud did not slow the unit standing in it")

	# Step out, let the status run down, and it must not come back.
	victim.status_effects.clear()
	victim.grid_position = Vector2i(30, 20)
	CombatManager._tick_zones()
	if victim.has_status("Slowed"):
		_fail("the mud reached a unit standing 20 tiles away from it")
	_clear_zones()
	_cleanup([caster, victim])
	_done()


## `on_enter` is what an aura cannot do: fire on the step in, once, and again
## only if the unit leaves and comes back.
func _check_on_enter_fires_once_per_crossing() -> void:
	_clear_zones()
	var caster := _make_unit(Vector2i(2, 2), 0, 20)
	var foe := _make_unit(Vector2i(30, 20), 1)
	var ring: Array = [Vector2i(12, 8), Vector2i(13, 8)]
	CombatManager.place_zone("vajra_mandala", ring, caster, 9)

	# Walk in.
	var before: int = foe.current_hp
	foe.grid_position = Vector2i(12, 8)
	CombatManager._zones_check_entry(foe)
	var first: int = before - foe.current_hp
	if first <= 0:
		_fail("crossing into the mandala cost nothing")

	# Move WITHIN the zone: no second charge for a line already crossed.
	var mid: int = foe.current_hp
	foe.grid_position = Vector2i(13, 8)
	CombatManager._zones_check_entry(foe)
	if foe.current_hp < mid:
		_fail("moving inside the mandala charged again for a line already crossed")

	# Out and back in: charged again.
	foe.grid_position = Vector2i(30, 20)
	CombatManager._zones_check_entry(foe)
	var out: int = foe.current_hp
	foe.grid_position = Vector2i(12, 8)
	CombatManager._zones_check_entry(foe)
	if foe.current_hp >= out:
		_fail("leaving and re-entering the mandala cost nothing the second time")
	_clear_zones()
	_cleanup([caster, foe])
	_done()


## A zone cast ON somebody must not charge them for entering it. They crossed
## no line — the ground moved, they did not. `place_zone` marks everyone
## already inside as having entered, and this is the only thing that reads it.
func _check_a_zone_spares_whoever_it_lands_on() -> void:
	_clear_zones()
	var caster := _make_unit(Vector2i(2, 2), 0, 20)
	var foe := _make_unit(Vector2i(12, 8), 1)
	var ring: Array = [Vector2i(12, 8), Vector2i(13, 8)]
	CombatManager.place_zone("vajra_mandala", ring, caster, 9)

	var before: int = foe.current_hp
	CombatManager._zones_check_entry(foe)
	if foe.current_hp < before:
		_fail("the mandala charged a unit it was cast on top of for entering")

	# Stepping within it is still not a crossing.
	foe.grid_position = Vector2i(13, 8)
	CombatManager._zones_check_entry(foe)
	if foe.current_hp < before:
		_fail("a unit the mandala landed on was charged for its first step inside")

	# But walking out and back in is.
	foe.grid_position = Vector2i(30, 20)
	CombatManager._zones_check_entry(foe)
	foe.grid_position = Vector2i(12, 8)
	CombatManager._zones_check_entry(foe)
	if foe.current_hp >= before:
		_fail("a unit the mandala landed on was never charged, even after "
			+ "leaving and walking back in")
	_clear_zones()
	_cleanup([caster, foe])
	_done()


## One zone, two audiences. The mandala shelters allies standing in it and
## hurts enemies that step in — which is why a payload's own `affects` has to
## override the zone's.
func _check_a_payload_can_pick_its_own_side() -> void:
	_clear_zones()
	var caster := _make_unit(Vector2i(2, 2), 0, 20)
	var ally := _make_unit(Vector2i(12, 8), 0)
	var foe := _make_unit(Vector2i(13, 8), 1)
	CombatManager.place_zone("vajra_mandala",
		[Vector2i(12, 8), Vector2i(13, 8)], caster, 9)

	# Both are already standing inside, so on_enter has been waived for both.
	var ally_before: int = ally.current_hp
	CombatManager._tick_zones()
	if ally.current_hp < ally_before:
		_fail("the mandala hurt an ally standing in it")

	# The shelter is a damage multiplier, so it has to show up in real damage.
	var bare := _make_unit(Vector2i(40, 20), 0)
	ally.current_hp = 200
	bare.current_hp = 200
	CombatManager.apply_damage(ally, 100, "fire")
	CombatManager.apply_damage(bare, 100, "fire")
	if (200 - ally.current_hp) >= (200 - bare.current_hp):
		_fail("an ally inside the mandala took %d and one outside took %d — the "
			% [200 - ally.current_hp, 200 - bare.current_hp]
			+ "shelter is not reaching apply_damage")

	# And the enemy standing on the same ground is not sheltered, which is the
	# half a zone-wide `affects` would get wrong.
	foe.current_hp = 200
	bare.current_hp = 200
	CombatManager.apply_damage(foe, 100, "fire")
	CombatManager.apply_damage(bare, 100, "fire")
	if (200 - foe.current_hp) < (200 - bare.current_hp):
		_fail("an enemy inside the mandala took %d where one outside took %d — "
			% [200 - foe.current_hp, 200 - bare.current_hp]
			+ "the payload's `affects: allies` is being ignored and the zone's "
			+ "own `all` used instead")

	# The shelter names magic. A spear is not turned by a circle of vajras.
	ally.current_hp = 200
	bare.current_hp = 200
	CombatManager.apply_damage(ally, 100, "physical")
	CombatManager.apply_damage(bare, 100, "physical")
	if (200 - ally.current_hp) != (200 - bare.current_hp):
		_fail("an ally inside the mandala took %d physical damage where one "
			% (200 - ally.current_hp)
			+ "outside took %d — the shelter's `only: magic` is not filtering"
			% (200 - bare.current_hp))
	_clear_zones()
	_cleanup([caster, ally, foe, bare])
	_done()


## `stat` is the other continuous payload, and the same trap: it is READ by the
## stat getters rather than pushed on a tick, so a zone can declare one and
## nothing will notice. The mandala's consecrated circle is one.
func _check_a_zone_can_shift_a_stat() -> void:
	_clear_zones()
	var caster := _make_unit(Vector2i(2, 2), 0, 20)
	var ally := _make_unit(Vector2i(12, 8), 0, 10)
	var foe := _make_unit(Vector2i(13, 8), 1, 10)
	var outside := _make_unit(Vector2i(40, 20), 0, 10)
	var ally_bare: int = ally.get_spellpower()
	CombatManager.place_zone("vajra_mandala",
		[Vector2i(12, 8), Vector2i(13, 8)], caster, 9)

	if ally.get_spellpower() <= ally_bare:
		_fail("standing in the mandala did not raise spellpower (%d before, %d "
			% [ally_bare, ally.get_spellpower()]
			+ "inside) — the stat payload is not being read")
	if foe.get_spellpower() != outside.get_spellpower():
		_fail("the mandala raised an enemy's spellpower too (%d inside, %d "
			% [foe.get_spellpower(), outside.get_spellpower()]
			+ "outside) — the payload's `affects: allies` is not being honoured")

	# And it goes away by itself when the ground does, with nothing to reset.
	_clear_zones()
	if ally.get_spellpower() != ally_bare:
		_fail("spellpower stayed at %d after the mandala dispersed, from %d "
			% [ally.get_spellpower(), ally_bare] + "before it was placed")
	_cleanup([caster, ally, foe, outside])
	_done()


## Grave Soil does nothing while you stand on it. That is the point: it is a
## trap, and its value is deciding where the fighting goes.
func _check_grave_soil_raises_what_dies_on_it() -> void:
	_clear_zones()
	var caster := _make_unit(Vector2i(2, 2), 0, 20)
	var foe := _make_unit(Vector2i(12, 8), 1)
	CombatManager.place_zone("grave_soil", [Vector2i(12, 8)], caster, 9)

	var before_units: int = CombatManager.all_units.size()
	var hp_before: int = foe.current_hp
	CombatManager._tick_zones()
	if foe.current_hp < hp_before:
		_fail("grave soil hurt someone merely standing on it")

	# _zones_on_death runs after apply_damage has marked the unit dead; the
	# raise (`summon from: corpse`) needs a corpse.
	foe.is_dead = true
	CombatManager._zones_on_death(foe)
	if CombatManager.all_units.size() <= before_units:
		_fail("an enemy died on grave soil and nothing rose")
	else:
		var risen: Node = CombatManager.all_units[CombatManager.all_units.size() - 1]
		if risen.team != caster.team:
			_fail("what rose from the grave soil fights for the wrong side")
		_cleanup([risen])
	_clear_zones()
	_cleanup([caster, foe])
	_done()


## A tornado is a zone that will not stay where you put it — which is the whole
## character of the spell and the reason its `special` keys sat unread.
func _check_a_tornado_will_not_stay_put() -> void:
	_clear_zones()
	var caster := _make_unit(Vector2i(2, 2), 0, 20)
	var start: Array = [Vector2i(20, 15), Vector2i(21, 15)]
	CombatManager.place_zone("tornado", start, caster, 9)

	var moved := false
	for _i in 4:
		CombatManager._tick_zones()
		if CombatManager.zones_at(Vector2i(20, 15)).is_empty():
			moved = true
			break
	if not moved:
		_fail("the tornado sat on the same ground for four rounds")

	# And the mud must NOT wander, or drift is being applied to everything.
	_clear_zones()
	CombatManager.place_zone("mud", [Vector2i(20, 15)], caster, 9)
	for _i in 4:
		CombatManager._tick_zones()
	if CombatManager.zones_at(Vector2i(20, 15)).is_empty():
		_fail("the mud wandered off; only a tornado drifts")
	_clear_zones()
	_cleanup([caster])
	_done()


## A zone has a duration of its own, ticking whether or not anyone is in it.
func _check_a_zone_expires() -> void:
	_clear_zones()
	var caster := _make_unit(Vector2i(2, 2), 0, 20)
	CombatManager.place_zone("mud", [Vector2i(12, 8)], caster, 3)
	for _i in 3:
		CombatManager._tick_zones()
	if not CombatManager.active_zones.is_empty():
		_fail("a 3-round zone was still standing after 3 rounds")
	_clear_zones()
	_cleanup([caster])
	_done()


## The claim the design rests on: zones and auras share one vocabulary. Both
## are the shared effect language now (stage 2b Task 8), so every zone and
## every aura must pass its validator, EffectVocab.validate_zone /
## validate_aura — a kind that works in an aura works in a zone because both
## go through EffectResolver.
func _check_zones_reuse_the_aura_payloads() -> void:
	for zone_id in Zone.definitions():
		for msg in EffectVocab.validate_zone(Zone.get_definition(zone_id), "zone %s" % zone_id):
			_fail(msg)
	for aura_id in AuraSystem.definitions():
		for msg in EffectVocab.validate_aura(AuraSystem.get_definition(aura_id), "aura %s" % aura_id):
			_fail(msg)
	_done()


# ── Stage 3a, Task 1: the spell baseline ─────────────────────────────────────

# ── The migrated shape (stage 3a Task 4) ─────────────────────────────────────

## Every spell is in the migrated shape: no old block (EffectVocab.
## LEGACY_SPELL_FIELDS) is left, since nothing reads them any more, and
## EffectVocab.validate_spell passes on every one of them, as written in
## spells.json (the raw database, before get_spell adds anything).
func _check_no_legacy_spell_fields() -> void:
	var leftover: Array[String] = []
	var invalid: Array[String] = []
	for spell_id in CombatManager.get_all_spell_ids():
		var raw: Dictionary = CombatManager._spell_database[spell_id]
		for key in raw:
			if key in EffectVocab.LEGACY_SPELL_FIELDS:
				leftover.append("%s.%s" % [spell_id, key])
		for err in EffectVocab.validate_spell(raw, spell_id):
			invalid.append(err)
	if not leftover.is_empty():
		_fail("%d old spell block(s) left: %s" % [leftover.size(),
			", ".join(leftover.slice(0, 12))])
	if not invalid.is_empty():
		_fail("%d spell validation error(s), first: %s" % [invalid.size(),
			" | ".join(invalid.slice(0, 5))])
	_done()


## `area.size: "battlefield"` is the whole width of the field, as the old
## engine word battlefield_width was (get_spell turned it into the -1
## sentinel; AoEResolver gives any other word size 2). Asked directly, and
## of Tsunami, the spell that has it.
func _check_battlefield_area_is_full_width() -> void:
	var field := Vector2i(16, 10)
	var area := {"shape": "circle", "size": "battlefield", "origin": "target"}
	var width: int = AoEResolver._resolve_size(area, field)
	if width != field.x:
		_fail("a battlefield-sized area resolved to size %d, wanted the field's width %d"
			% [width, field.x])
	# A circle that wide, from the middle, reaches every tile of the field.
	var whole: Array = AoEResolver.get_tiles(area, Vector2i(0, 5), Vector2i(8, 5), field)
	if whole.size() != field.x * field.y:
		_fail("a battlefield-sized circle covers %d tiles, wanted all %d"
			% [whole.size(), field.x * field.y])
	var tsunami: Dictionary = CombatManager.get_spell("tsunami")
	var t_area: Dictionary = tsunami.get("area", {})
	if str(t_area.get("size", "")) != "battlefield":
		_fail("tsunami's area is %s, wanted size \"battlefield\"" % [t_area])
	elif AoEResolver._resolve_size(t_area, field) != field.x:
		_fail("tsunami's area resolves to size %d, wanted %d"
			% [AoEResolver._resolve_size(t_area, field), field.x])
	_done()


## Gust of Wind deals no damage of its own, only a shove into a wall, and its
## blast has always chipped every obstacle within 4 tiles of where it was
## aimed for 10 (CombatManager._create_ground_effects_from_damage, physical).
## The old `damage_type: physical` said so; SpellInfo.ground_damage_type
## reads the push's slam now.
func _check_gust_of_wind_chips_obstacles() -> void:
	var caster := _make_unit(Vector2i(5, 5), 0, 12)
	var aim := Vector2i(7, 5)
	var rock := Vector2i(7, 8)          # 3 tiles from the aim point
	var tile = grid.tiles[rock]
	var was: Array = [tile.obstacle, tile.obstacle_hp]
	tile.obstacle = CombatGrid.ObstacleType.ROCK
	tile.obstacle_hp = 50
	_cast_as(caster, "gust_of_wind", aim)
	if tile.obstacle_hp != 40:
		_fail("gust_of_wind left an obstacle 3 tiles from its aim at %d HP, wanted 40 (chipped for 10)"
			% tile.obstacle_hp)
	tile.obstacle = was[0]
	tile.obstacle_hp = was[1]
	_cleanup([caster])
	_done()


const SpellMeasure = preload("res://tools/spell_measure.gd")
const StatusMeasure = preload("res://tools/status_measure.gd")
const SPELL_BASELINE_PATH: String = "res://tools/fixtures/spell_baseline.json"

## Deliberate changes to the baseline, by entry key ("<spell>@<branch>|<caster>"
## as in the fixture), as {trace path: new value}; the path is dotted the way
## SpellMeasure.compare reports a difference ("units.enemy.hp_delta"). The
## fixture itself is never recaptured: what a stage meant to change is
## written here, next to why, as stage 2b's STATUS_CHANGED_NUMBERS does.
##
## Stage 3a Task 3 (split truncation, spec §4.2): EMPTY on purpose. The
## largest-remainder split changes only a damage `type` written as a split
## ({"fire": 0.5, "black": 0.5}), and no spell has one yet: the six compound
## spells (shrapnel_blast, meteor_shower, cursed_flame, balefire, hellfire,
## funeral_pyre) name a compound type ("fire_black"), which arrives as the
## component the target resists least (Resistance.concrete_type) and is never
## split. The kill-on-bosses rule changes nothing either: no probe is a boss.
##
## Stage 3a Task 4 (spells are effects; see the Task 4 report, "Changed
## numbers", and docs/plans/SPELL_MIGRATION_2026-11.md):
##   rejuvenate       its `heal: "full"` was a string the old reader skipped, so
##                    it healed nobody in a fight; the heal effect heals in full
##   mudling          its `summon_count: 3` was read by nothing, so one Mudling
##                    came; the summon effect's `count` calls three
##   mana_drain       one old transfer is two absorb effects (60 percent of the
##                    target's mana, and half the caster's spellpower), so the
##                    report lists two transfers; the mana moved is the same
##   spontaneous_combustion  spending the Burning it counted is its own
##                    `status remove` effect now, so the report lists the cleanse
##   up_to_eleven     its enemies' save is the spell's own now, and every spell
##                    reports the save it rolled before what rides on it
##
## What up_to_eleven reports now, each enemy's save before its Stunned.
const UTL_FAIL: Array = [
	"enemy:save",
	"enemy:status",
	"enemy_2:save",
	"enemy_2:status",
	"enemy_3:save",
	"enemy_3:status",
	"enemy_4:save",
	"enemy_4:status",
	"enemy_5:save",
	"enemy_5:status",
	"ally:status",
	"corpse:status"
]
const UTL_PASS: Array = [
	"enemy:save",
	"enemy_2:save",
	"enemy_3:save",
	"enemy_4:save",
	"enemy_5:save",
	"ally:status",
	"corpse:status"
]

const SPELL_CHANGED_NUMBERS: Dictionary = {
	"rejuvenate|normal": {"log": ["ally:heal", "ally:cleanse"], "units.ally.hp_delta": 500000},
	"rejuvenate|strong": {"log": ["ally:heal", "ally:cleanse"], "units.ally.hp_delta": 500000},
	"mudling|normal": {"mana_spent": 10.0, "units.caster.mana_delta": -10.0, "log": ["caster:summon", "caster:summon", "caster:summon"],
		"spawned": [["Mudling", 0, 3, 299, [[20, 14], [19, 13], [19, 14]]]]},  # 299: loose ends Task 3 (built summons)
	"mudling|strong": {"mana_spent": 4.0, "units.caster.mana_delta": -4.0, "log": ["caster:summon", "caster:summon", "caster:summon"],
		"spawned": [["Mudling", 0, 3, 945, [[20, 14], [19, 13], [19, 14]]]]},  # 945: loose ends Task 3
	"mana_drain|normal": {"log": ["enemy:transfer", "enemy:transfer"]},
	"mana_drain|strong": {"log": ["enemy:transfer", "enemy:transfer"]},
	"spontaneous_combustion|normal": {"log": ["enemy:damage", "enemy:cleanse", "enemy_2:no_effect"]},
	"spontaneous_combustion|strong": {"log": ["enemy:damage", "enemy:cleanse", "enemy_2:no_effect"]},
	"up_to_eleven@fail|normal": {"log": UTL_FAIL},
	"up_to_eleven@fail|strong": {"log": UTL_FAIL},
	"up_to_eleven@pass|normal": {"log": UTL_PASS},
	"up_to_eleven@pass|strong": {"log": UTL_PASS},
	# 3b: Implosion's old data said "spellpower x 6"; the pipeline adds the
	# spellpower bonus on top, so 600% made it 7x. 500% + the bonus is 6x.
	"implosion|normal": {"units.enemy.hp_delta": -804},
	"implosion|strong": {"units.enemy.hp_delta": -8830},
	# 3b: Diseased drains 2 Constitution and 2 Strength. An attribute hold
	# re-derives the unit from its sheet (ValuePaths.refresh_character), so the
	# probe enemies' made-up 1,000,000 HP / 50,000 mana fall to what their
	# sheet gives: the hp and mana deltas are that, not the plague's damage.
	"plague_waters|normal": {
		"units.enemy.flags.effect_holds": [["stat.initiative", "fortify", 5.0], ["stat.movement", "fortify", 2.0], ["attribute.constitution", "drain", 2.0], ["attribute.strength", "drain", 2.0]],
		"units.enemy.hp_delta": -899920, "units.enemy.mana_delta": -49950,
		"units.enemy_2.flags.effect_holds": [["attribute.constitution", "drain", 2.0], ["attribute.strength", "drain", 2.0]],
		"units.enemy_2.hp_delta": -899920, "units.enemy_2.mana_delta": -49950,
		"units.enemy_3.flags.effect_holds": [["attribute.constitution", "drain", 2.0], ["attribute.strength", "drain", 2.0]],
		"units.enemy_3.hp_delta": -899920, "units.enemy_3.mana_delta": -49950,
		"units.enemy_4.flags.effect_holds": [["attribute.constitution", "drain", 2.0], ["attribute.strength", "drain", 2.0]],
		"units.enemy_4.hp_delta": -899920, "units.enemy_4.mana_delta": -49950,
		"units.enemy_5.flags.effect_holds": [["attribute.constitution", "drain", 2.0], ["attribute.strength", "drain", 2.0]],
		"units.enemy_5.hp_delta": -899920, "units.enemy_5.mana_delta": -49950},
	"plague_waters|strong": {
		"units.enemy.flags.effect_holds": [["stat.initiative", "fortify", 5.0], ["stat.movement", "fortify", 2.0], ["attribute.constitution", "drain", 2.0], ["attribute.strength", "drain", 2.0]],
		"units.enemy.hp_delta": -899920, "units.enemy.mana_delta": -49950,
		"units.enemy_2.flags.effect_holds": [["attribute.constitution", "drain", 2.0], ["attribute.strength", "drain", 2.0]],
		"units.enemy_2.hp_delta": -899920, "units.enemy_2.mana_delta": -49950,
		"units.enemy_3.flags.effect_holds": [["attribute.constitution", "drain", 2.0], ["attribute.strength", "drain", 2.0]],
		"units.enemy_3.hp_delta": -899920, "units.enemy_3.mana_delta": -49950,
		"units.enemy_4.flags.effect_holds": [["attribute.constitution", "drain", 2.0], ["attribute.strength", "drain", 2.0]],
		"units.enemy_4.hp_delta": -899920, "units.enemy_4.mana_delta": -49950,
		"units.enemy_5.flags.effect_holds": [["attribute.constitution", "drain", 2.0], ["attribute.strength", "drain", 2.0]],
		"units.enemy_5.hp_delta": -899920, "units.enemy_5.mana_delta": -49950},
	# 3b: Precision gives +2 ranged weapon range, Rain -2 (stat.range).
	"precision|normal": {
		"units.ally.flags.effect_holds": [["stat.movement", "multiply", 0.5], ["stat.accuracy", "fortify", 10.0], ["stat.crit_chance", "fortify", 8.0], ["stat.range", "fortify", 2.0]]},
	"precision|strong": {
		"units.ally.flags.effect_holds": [["stat.movement", "multiply", 0.5], ["stat.accuracy", "fortify", 10.0], ["stat.crit_chance", "fortify", 8.0], ["stat.range", "fortify", 2.0]]},
	"rain|normal": {
		# Loose ends: the ally's two slows are one Slowed of 2 stacks (x0.25, as before).
		"units.ally.flags.effect_holds": [["stat.movement", "multiply", 0.25], ["stat.range", "drain", 2.0]],
		"units.caster.flags.effect_holds": [["stat.movement", "multiply", 0.5], ["stat.range", "drain", 2.0]],
		# Loose ends: the slow is Slowed now, which cancels the enemy's Haste.
		"units.enemy.flags.effect_holds": [["stat.movement", "multiply", 0.5], ["stat.range", "drain", 2.0]],
		"units.enemy_2.flags.effect_holds": [["stat.movement", "multiply", 0.5], ["stat.range", "drain", 2.0]],
		"units.enemy_3.flags.effect_holds": [["stat.movement", "multiply", 0.5], ["stat.range", "drain", 2.0]],
		"units.enemy_4.flags.effect_holds": [["stat.movement", "multiply", 0.5], ["stat.range", "drain", 2.0]],
		"units.enemy_5.flags.effect_holds": [["stat.movement", "multiply", 0.5], ["stat.range", "drain", 2.0]]},
	"rain|strong": {
		# Loose ends: the ally's two slows are one Slowed of 2 stacks (x0.25, as before).
		"units.ally.flags.effect_holds": [["stat.movement", "multiply", 0.25], ["stat.range", "drain", 2.0]],
		"units.caster.flags.effect_holds": [["stat.movement", "multiply", 0.5], ["stat.range", "drain", 2.0]],
		"units.enemy.flags.effect_holds": [["stat.movement", "multiply", 0.5], ["stat.range", "drain", 2.0]],
		"units.enemy_2.flags.effect_holds": [["stat.movement", "multiply", 0.5], ["stat.range", "drain", 2.0]],
		"units.enemy_3.flags.effect_holds": [["stat.movement", "multiply", 0.5], ["stat.range", "drain", 2.0]],
		"units.enemy_4.flags.effect_holds": [["stat.movement", "multiply", 0.5], ["stat.range", "drain", 2.0]],
		"units.enemy_5.flags.effect_holds": [["stat.movement", "multiply", 0.5], ["stat.range", "drain", 2.0]]},
	# 2026-12-10: a status op's `permanent` / `until_save` / `until_destroyed`
	# lasts until its own rule ends it (999), not 3 turns; Air_Shield's 25% is
	# a resist.ranged hold, no longer a flag.
	"air_shield|normal": {"units.ally.flags.effect_holds": [["stat.movement","multiply",0.5],["resist.ranged","fortify",25.0]]},
	"air_shield|strong": {"units.ally.flags.effect_holds": [["stat.movement","multiply",0.5],["resist.ranged","fortify",25.0]]},
	"dominate@fail|normal": {"units.enemy.statuses": [["Burning",5.0,0.0,1.0],["Hasted",5.0,0.0,1.0],["Dominated",999.0,0.0,1.0]]},
	"dominate@fail|strong": {"units.enemy.statuses": [["Burning",5.0,0.0,1.0],["Hasted",5.0,0.0,1.0],["Dominated",999.0,0.0,1.0]]},
	"hands_of_the_drowned@fail|normal": {"units.enemy.statuses": [["Burning",5.0,0.0,1.0],["Hasted",5.0,0.0,1.0],["Held",999.0,0.0,1.0],["Drowning",3.0,0.0,1.0]], "units.enemy_2.statuses": [["Held",999.0,0.0,1.0],["Drowning",3.0,0.0,1.0]], "units.enemy_3.statuses": [["Held",999.0,0.0,1.0],["Drowning",3.0,0.0,1.0]], "units.enemy_4.statuses": [["Held",999.0,0.0,1.0],["Drowning",3.0,0.0,1.0]], "units.enemy_5.statuses": [["Held",999.0,0.0,1.0],["Drowning",3.0,0.0,1.0]]},
	"hands_of_the_drowned@fail|strong": {"units.enemy.statuses": [["Burning",5.0,0.0,1.0],["Hasted",5.0,0.0,1.0],["Held",999.0,0.0,1.0],["Drowning",3.0,0.0,1.0]], "units.enemy_2.statuses": [["Held",999.0,0.0,1.0],["Drowning",3.0,0.0,1.0]], "units.enemy_3.statuses": [["Held",999.0,0.0,1.0],["Drowning",3.0,0.0,1.0]], "units.enemy_4.statuses": [["Held",999.0,0.0,1.0],["Drowning",3.0,0.0,1.0]], "units.enemy_5.statuses": [["Held",999.0,0.0,1.0],["Drowning",3.0,0.0,1.0]]},
	"mantric_armor|normal": {"units.caster.statuses": [["Poisoned", 5.0, 0.0, 1.0], ["Mantric_Armor", 999.0, 415.0, 1.0]]},
	"mantric_armor|strong": {"units.caster.statuses": [["Poisoned", 5.0, 0.0, 1.0], ["Mantric_Armor", 999.0, 3862.0, 1.0]]},
	# Olaf's spell review, 2026-12-11 (TODO 16): numbers and rules changed on purpose
	"black_lightning|normal": {"log": ["enemy:damage", "enemy:status", "enemy_2:damage", "enemy_2:status", "enemy_4:damage", "enemy_4:status"], "rolls": [["variance", 0.15], ["variance", 0.15], ["variance", 0.15]], "units.enemy_2.flags.effect_holds": [["stat.accuracy", "drain", 40.0]], "units.enemy_2.hp_delta": -149.0, "units.enemy_2.statuses": [["Blinded", 10.0, 0.0, 1.0]], "units.enemy_4.flags.effect_holds": [["stat.accuracy", "drain", 40.0]], "units.enemy_4.hp_delta": -127.0, "units.enemy_4.statuses": [["Blinded", 10.0, 0.0, 1.0]]},
	"black_lightning|strong": {"log": ["enemy:damage", "enemy:status", "enemy_2:damage", "enemy_2:status", "enemy_4:damage", "enemy_4:status"], "rolls": [["variance", 0.15], ["variance", 0.15], ["variance", 0.15]], "units.enemy_2.flags.effect_holds": [["stat.accuracy", "drain", 40.0]], "units.enemy_2.hp_delta": -1321.0, "units.enemy_2.statuses": [["Blinded", 107.0, 0.0, 1.0]], "units.enemy_4.flags.effect_holds": [["stat.accuracy", "drain", 40.0]], "units.enemy_4.hp_delta": -1123.0, "units.enemy_4.statuses": [["Blinded", 107.0, 0.0, 1.0]]},
	"cauterize|normal": {"log": ["ally:damage", "ally:cleanse", "ally:cleanse"]},
	"cauterize|strong": {"log": ["ally:damage", "ally:cleanse", "ally:cleanse"]},
	"cloudform|normal": {"units.ally.statuses": [["Poisoned", 5.0, 0.0, 1.0], ["Burning", 5.0, 0.0, 1.0], ["Slowed", 5.0, 0.0, 1.0], ["Confused", 5.0, 0.0, 1.0], ["Physical_Immune", 2.0, 0.0, 1.0], ["Water_Immune", 2.0, 0.0, 1.0], ["Fire_Vulnerable", 2.0, 0.0, 1.0]]},
	"cloudform|strong": {"units.ally.statuses": [["Poisoned", 5.0, 0.0, 1.0], ["Burning", 5.0, 0.0, 1.0], ["Slowed", 5.0, 0.0, 1.0], ["Confused", 5.0, 0.0, 1.0], ["Physical_Immune", 2.0, 0.0, 1.0], ["Water_Immune", 2.0, 0.0, 1.0], ["Fire_Vulnerable", 2.0, 0.0, 1.0]]},
	"death_bolt|normal": {"log": ["enemy:damage", "enemy:effect"]},
	"death_bolt|strong": {"log": ["enemy:damage", "enemy:effect"]},
	"divine_eye|normal": {"mana_spent": 40.0, "units.caster.mana_delta": -40.0},
	"divine_eye|strong": {"mana_spent": 4.0, "units.caster.mana_delta": -4.0},
	"eerie_dirge|normal": {"mana_spent": 10.0, "units.caster.mana_delta": -10.0},
	"eerie_dirge|strong": {"mana_spent": 4.0, "units.caster.mana_delta": -4.0},
	"ember|normal": {"log": ["enemy:damage", "enemy:status"], "rolls": [["variance", 0.15]], "units.enemy.hp_delta": -37.0},
	"ember|strong": {"log": ["enemy:damage", "enemy:status"], "rolls": [["variance", 0.15]], "units.enemy.hp_delta": -1821.0},
	"firestorm|normal": {"units.enemy.hp_delta": -278.0, "units.enemy_2.hp_delta": -278.0, "units.enemy_3.hp_delta": -278.0, "units.enemy_4.hp_delta": -278.0, "units.enemy_5.hp_delta": -278.0},
	"firestorm|strong": {"units.enemy.hp_delta": -1906.0, "units.enemy_2.hp_delta": -1906.0, "units.enemy_3.hp_delta": -1906.0, "units.enemy_4.hp_delta": -1906.0, "units.enemy_5.hp_delta": -1906.0},
	"flash_of_radiance@fail|normal": {"mana_spent": 40.0, "units.caster.mana_delta": -40.0},
	"flash_of_radiance@fail|strong": {"mana_spent": 4.0, "units.caster.mana_delta": -4.0},
	"flash_of_radiance@pass|normal": {"mana_spent": 40.0, "units.caster.mana_delta": -40.0},
	"flash_of_radiance@pass|strong": {"mana_spent": 4.0, "units.caster.mana_delta": -4.0},
	"fragrant_sauna|normal": {"mana_spent": 10.0, "units.caster.mana_delta": -10.0},
	"fragrant_sauna|strong": {"mana_spent": 4.0, "units.caster.mana_delta": -4.0},
	"geyser|normal": {"moved": [["enemy", [9.0, 15.0], [13.0, 15.0]]], "rolls": [["variance", 0.15], ["pick", 3.0, 0.0], ["pick", 8.0, 0.0]], "terrain": [[7.0, 15.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [8.0, 14.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [8.0, 15.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [8.0, 16.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [9.0, 13.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [9.0, 14.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [9.0, 15.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [9.0, 16.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [9.0, 17.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [10.0, 14.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [10.0, 15.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [10.0, 16.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [11.0, 15.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0]], "units.enemy.hp_delta": -197.0},
	"geyser|strong": {"rolls": [["variance", 0.15], ["pick", 3.0, 0.0], ["pick", 8.0, 0.0]], "terrain": [[7.0, 15.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [8.0, 14.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [8.0, 15.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [8.0, 16.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [9.0, 13.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [9.0, 14.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [9.0, 15.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [9.0, 16.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [9.0, 17.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [10.0, 14.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [10.0, 16.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [11.0, 15.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0]], "units.enemy.hp_delta": -1980.0},
	"ghost_shoal|normal": {"mana_spent": 73.0, "units.caster.mana_delta": -73.0},
	"ghost_shoal|strong": {"mana_spent": 16.0, "units.caster.mana_delta": -16.0},
	"globe_of_glass|normal": {"mana_spent": 10.0, "units.caster.mana_delta": -10.0},
	"globe_of_glass|strong": {"mana_spent": 4.0, "units.caster.mana_delta": -4.0},
	"golden_blade|normal": {"mana_spent": 63.0, "units.caster.mana_delta": -63.0, "units.enemy.hp_delta": -203.0},
	"golden_blade|strong": {"mana_spent": 15.0, "units.caster.mana_delta": -15.0, "units.enemy.hp_delta": -1585.0},
	"heat_transfer|normal": {"mana_spent": 40.0, "units.caster.mana_delta": -40.0},
	"heat_transfer|strong": {"mana_spent": 4.0, "units.caster.mana_delta": -4.0},
	"lightning|normal": {"units.enemy.hp_delta": -167.0},
	"lightning|strong": {"units.enemy.hp_delta": -1575.0},
	"metal_to_mud@fail|normal": {"mana_spent": 10.0, "units.caster.mana_delta": -10.0},
	"metal_to_mud@fail|strong": {"mana_spent": 4.0, "units.caster.mana_delta": -4.0},
	"metal_to_mud@pass|normal": {"mana_spent": 10.0, "units.caster.mana_delta": -10.0},
	"metal_to_mud@pass|strong": {"mana_spent": 4.0, "units.caster.mana_delta": -4.0},
	"mindmuck|normal": {"mana_spent": 8.0, "units.caster.mana_delta": -8.0},
	"mindmuck|strong": {"mana_spent": 8.0, "units.caster.mana_delta": -8.0},
	"mudra_of_touching_the_earth|normal": {"mana_spent": 150.0, "units.ally.hp_delta": 204.0, "units.caster.hp_delta": 204.0, "units.caster.mana_delta": -150.0, "units.corpse.hp_delta": 204.0, "units.enemy.hp_delta": -279.0, "units.enemy_2.hp_delta": -279.0, "units.enemy_3.hp_delta": -279.0, "units.enemy_4.hp_delta": -279.0, "units.enemy_5.hp_delta": -279.0},
	"mudra_of_touching_the_earth|strong": {"mana_spent": 25.0, "units.ally.hp_delta": 882.0, "units.caster.hp_delta": 1058.0, "units.caster.mana_delta": -25.0, "units.corpse.hp_delta": 882.0, "units.enemy.hp_delta": -1635.0, "units.enemy_2.hp_delta": -1635.0, "units.enemy_3.hp_delta": -1635.0, "units.enemy_4.hp_delta": -1635.0, "units.enemy_5.hp_delta": -1635.0},
	"overworld:fragrant_sauna|normal": {"mana_spent": 40.0, "units.caster.mana_delta": -40.0},
	"overworld:fragrant_sauna|strong": {"mana_spent": 40.0, "units.caster.mana_delta": -40.0},
	"overworld:rain_of_revival|normal": {"units.ally.hp_delta": 0.0, "units.caster.hp_delta": 0.0},
	"overworld:rain_of_revival|strong": {"units.ally.hp_delta": 0.0, "units.caster.hp_delta": 0.0},
	"rain_of_mud@fail|normal": {"mana_spent": 8.0, "units.caster.mana_delta": -8.0},
	"rain_of_mud@fail|strong": {"mana_spent": 8.0, "units.caster.mana_delta": -8.0},
	"rain_of_mud@pass|normal": {"mana_spent": 8.0, "units.caster.mana_delta": -8.0},
	"rain_of_mud@pass|strong": {"mana_spent": 8.0, "units.caster.mana_delta": -8.0},
	"rain_of_revival|normal": {"log": ["caster:status", "caster:status", "ally:status", "ally:status"], "units.ally.hp_delta": 0.0, "units.caster.hp_delta": 0.0},
	"rain_of_revival|strong": {"log": ["caster:status", "caster:status", "ally:status", "ally:status"], "units.ally.hp_delta": 0.0, "units.caster.hp_delta": 0.0},
	"second_wind|normal": {"mana_spent": 63.0, "units.caster.mana_delta": -63.0},
	"second_wind|strong": {"mana_spent": 15.0, "units.caster.mana_delta": -15.0},
	"sonic_boom@fail|normal": {"mana_spent": 10.0, "units.caster.mana_delta": -10.0},
	"sonic_boom@fail|strong": {"mana_spent": 4.0, "units.caster.mana_delta": -4.0},
	"sonic_boom@pass|normal": {"mana_spent": 10.0, "units.caster.mana_delta": -10.0},
	"sonic_boom@pass|strong": {"mana_spent": 4.0, "units.caster.mana_delta": -4.0},
	"soothing_presence|normal": {"log": ["caster:status"], "units.caster.hp_delta": 0.0, "units.caster.statuses": [["Poisoned", 5.0, 0.0, 1.0], ["Soothing_Presence", 5.0, 15.0, 1.0]]},
	"soothing_presence|strong": {"log": ["caster:status"], "units.caster.hp_delta": 0.0, "units.caster.statuses": [["Poisoned", 5.0, 0.0, 1.0], ["Soothing_Presence", 107.0, 15.0, 1.0]]},
	"steam_jet|normal": {"log": ["enemy:damage", "enemy_2:damage", "enemy_3:damage"], "rolls": [["variance", 0.15], ["variance", 0.15], ["variance", 0.15]], "terrain": [[16.0, 15.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [17.0, 14.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [17.0, 15.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [17.0, 16.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [18.0, 13.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [18.0, 14.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [18.0, 15.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [18.0, 16.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [18.0, 17.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [19.0, 12.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [19.0, 13.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [19.0, 14.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [19.0, 15.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [19.0, 16.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [19.0, 17.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [19.0, 18.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [20.0, 11.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [20.0, 12.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [20.0, 13.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [20.0, 14.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [20.0, 15.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [20.0, 16.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [20.0, 17.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [20.0, 18.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [20.0, 19.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [21.0, 10.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [21.0, 11.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [21.0, 12.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [21.0, 13.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [21.0, 14.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [21.0, 15.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [21.0, 16.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [21.0, 17.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [21.0, 18.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [21.0, 19.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [21.0, 20.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [22.0, 11.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [22.0, 12.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [22.0, 13.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [22.0, 14.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [22.0, 15.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [22.0, 16.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [22.0, 17.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [22.0, 18.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [22.0, 19.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [23.0, 12.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [23.0, 13.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [23.0, 14.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [23.0, 15.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [23.0, 16.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [23.0, 17.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [23.0, 18.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [24.0, 13.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [24.0, 14.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [24.0, 15.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [24.0, 16.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [24.0, 17.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [25.0, 14.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [25.0, 15.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [25.0, 16.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [26.0, 15.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0]], "units.enemy.hp_delta": -87.0, "units.enemy_2.hp_delta": -87.0, "units.enemy_3.hp_delta": -87.0},
	"steam_jet|strong": {"log": ["enemy:damage", "enemy_2:damage", "enemy_3:damage"], "rolls": [["variance", 0.15], ["variance", 0.15], ["variance", 0.15]], "terrain": [[16.0, 15.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [17.0, 14.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [17.0, 15.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [17.0, 16.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [18.0, 13.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [18.0, 14.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [18.0, 15.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [18.0, 16.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [18.0, 17.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [19.0, 12.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [19.0, 13.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [19.0, 14.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [19.0, 15.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [19.0, 16.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [19.0, 17.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [19.0, 18.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [20.0, 11.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [20.0, 12.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [20.0, 13.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [20.0, 14.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [20.0, 15.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [20.0, 16.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [20.0, 17.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [20.0, 18.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [20.0, 19.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [21.0, 10.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [21.0, 11.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [21.0, 12.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [21.0, 13.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [21.0, 14.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [21.0, 15.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [21.0, 16.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [21.0, 17.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [21.0, 18.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [21.0, 19.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [21.0, 20.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [22.0, 11.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [22.0, 12.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [22.0, 13.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [22.0, 14.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [22.0, 15.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [22.0, 16.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [22.0, 17.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [22.0, 18.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [22.0, 19.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [23.0, 12.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [23.0, 13.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [23.0, 14.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [23.0, 15.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [23.0, 16.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [23.0, 17.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [23.0, 18.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [24.0, 13.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [24.0, 14.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [24.0, 15.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [24.0, 16.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [24.0, 17.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [25.0, 14.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [25.0, 15.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [25.0, 16.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0], [26.0, 15.0, 0.0, true, 1.0, 2.0, 5.0, 0.0, 0.0]], "units.enemy.hp_delta": -1860.0, "units.enemy_2.hp_delta": -1860.0, "units.enemy_3.hp_delta": -1860.0},
	"stinking_cloud|normal": {"log": ["enemy:save", "enemy:status", "enemy_2:save", "enemy_2:status", "enemy_5:save", "enemy_5:status", "caster:zone"], "rolls": [["dc", "focus", "medium", 0.0, 22.0], ["save", "constitution", 22.0], ["dc", "focus", "medium", 0.0, 22.0], ["save", "constitution", 22.0], ["dc", "focus", "medium", 0.0, 22.0], ["save", "constitution", 22.0]], "units.enemy.statuses": [["Burning", 5.0, 0.0, 1.0], ["Hasted", 5.0, 0.0, 1.0], ["Stunned", 1.0, 0.0, 1.0]], "units.enemy_2.statuses": [["Stunned", 1.0, 0.0, 1.0]], "units.enemy_5.statuses": [["Stunned", 1.0, 0.0, 1.0]], "zones": [["stinking_cloud", 13.0, 12.0]], "zone_turns.0": 2.0, "zone_turns.10": 10.0, "zone_turns.20": 12.0, "zone_turns.5": 5.0},
	"stinking_cloud|strong": {"log": ["enemy:save", "enemy:status", "enemy_2:save", "enemy_2:status", "enemy_5:save", "enemy_5:status", "caster:zone"], "rolls": [["dc", "focus", "medium", 6.0, 36.0], ["save", "constitution", 36.0], ["dc", "focus", "medium", 6.0, 36.0], ["save", "constitution", 36.0], ["dc", "focus", "medium", 6.0, 36.0], ["save", "constitution", 36.0]], "units.enemy.statuses": [["Burning", 5.0, 0.0, 1.0], ["Hasted", 5.0, 0.0, 1.0], ["Stunned", 1.0, 0.0, 1.0]], "units.enemy_2.statuses": [["Stunned", 1.0, 0.0, 1.0]], "units.enemy_5.statuses": [["Stunned", 1.0, 0.0, 1.0]], "zones": [["stinking_cloud", 13.0, 12.0]], "zone_turns.0": 2.0, "zone_turns.10": 10.0, "zone_turns.20": 12.0, "zone_turns.5": 5.0},
	"sunrise|normal": {"log": ["caster:heal", "enemy:damage", "enemy:save", "enemy:status", "enemy_2:damage", "enemy_2:save", "enemy_2:status", "enemy_3:damage", "enemy_3:save", "enemy_3:status", "enemy_4:damage", "enemy_4:save", "enemy_4:status", "enemy_5:damage", "enemy_5:save", "enemy_5:status", "ally:heal", "corpse:heal"], "rolls": [["variance", 0.15], ["dc", "focus", "medium", 0.0, 22.0], ["save", "constitution", 22.0], ["variance", 0.15], ["dc", "focus", "medium", 0.0, 22.0], ["save", "constitution", 22.0], ["variance", 0.15], ["dc", "focus", "medium", 0.0, 22.0], ["save", "constitution", 22.0], ["variance", 0.15], ["dc", "focus", "medium", 0.0, 22.0], ["save", "constitution", 22.0], ["variance", 0.15], ["dc", "focus", "medium", 0.0, 22.0], ["save", "constitution", 22.0]], "units.enemy.flags.effect_holds": [["stat.initiative", "fortify", 5.0], ["stat.movement", "fortify", 2.0], ["stat.accuracy", "drain", 40.0]], "units.enemy.hp_delta": -258.0, "units.enemy.statuses": [["Burning", 5.0, 0.0, 1.0], ["Hasted", 5.0, 0.0, 1.0], ["Blinded", 2.0, 0.0, 1.0]], "units.enemy_2.flags.effect_holds": [["stat.accuracy", "drain", 40.0]], "units.enemy_2.hp_delta": -258.0, "units.enemy_2.statuses": [["Blinded", 2.0, 0.0, 1.0]], "units.enemy_3.flags.effect_holds": [["stat.accuracy", "drain", 40.0]], "units.enemy_3.hp_delta": -258.0, "units.enemy_3.statuses": [["Blinded", 2.0, 0.0, 1.0]], "units.enemy_4.flags.effect_holds": [["stat.accuracy", "drain", 40.0]], "units.enemy_4.hp_delta": -258.0, "units.enemy_4.statuses": [["Blinded", 2.0, 0.0, 1.0]], "units.enemy_5.flags.effect_holds": [["stat.accuracy", "drain", 40.0]], "units.enemy_5.hp_delta": -258.0, "units.enemy_5.statuses": [["Blinded", 2.0, 0.0, 1.0]]},
	"sunrise|strong": {"log": ["caster:heal", "enemy:damage", "enemy:save", "enemy:status", "enemy_2:damage", "enemy_2:save", "enemy_2:status", "enemy_3:damage", "enemy_3:save", "enemy_3:status", "enemy_4:damage", "enemy_4:save", "enemy_4:status", "enemy_5:damage", "enemy_5:save", "enemy_5:status", "ally:heal", "corpse:heal"], "rolls": [["variance", 0.15], ["dc", "focus", "medium", 6.0, 36.0], ["save", "constitution", 36.0], ["variance", 0.15], ["dc", "focus", "medium", 6.0, 36.0], ["save", "constitution", 36.0], ["variance", 0.15], ["dc", "focus", "medium", 6.0, 36.0], ["save", "constitution", 36.0], ["variance", 0.15], ["dc", "focus", "medium", 6.0, 36.0], ["save", "constitution", 36.0], ["variance", 0.15], ["dc", "focus", "medium", 6.0, 36.0], ["save", "constitution", 36.0]], "units.enemy.flags.effect_holds": [["stat.initiative", "fortify", 5.0], ["stat.movement", "fortify", 2.0], ["stat.accuracy", "drain", 40.0]], "units.enemy.hp_delta": -1886.0, "units.enemy.statuses": [["Burning", 5.0, 0.0, 1.0], ["Hasted", 5.0, 0.0, 1.0], ["Blinded", 2.0, 0.0, 1.0]], "units.enemy_2.flags.effect_holds": [["stat.accuracy", "drain", 40.0]], "units.enemy_2.hp_delta": -1886.0, "units.enemy_2.statuses": [["Blinded", 2.0, 0.0, 1.0]], "units.enemy_3.flags.effect_holds": [["stat.accuracy", "drain", 40.0]], "units.enemy_3.hp_delta": -1886.0, "units.enemy_3.statuses": [["Blinded", 2.0, 0.0, 1.0]], "units.enemy_4.flags.effect_holds": [["stat.accuracy", "drain", 40.0]], "units.enemy_4.hp_delta": -1886.0, "units.enemy_4.statuses": [["Blinded", 2.0, 0.0, 1.0]], "units.enemy_5.flags.effect_holds": [["stat.accuracy", "drain", 40.0]], "units.enemy_5.hp_delta": -1886.0, "units.enemy_5.statuses": [["Blinded", 2.0, 0.0, 1.0]]},
	"surge|normal": {"moved": [["enemy", [9.0, 15.0], [12.0, 15.0]]]},
	"surge|strong": {"units.enemy.hp_delta": -1535.0},
	"tsunami|normal": {"mana_spent": 100.0, "units.caster.mana_delta": -100.0},
	"tsunami|strong": {"mana_spent": 20.0, "units.caster.mana_delta": -20.0},
	"vaporize|normal": {"mana_spent": 250.0, "units.caster.mana_delta": -250.0, "units.enemy.hp_delta": -378.0},
	"vaporize|strong": {"mana_spent": 25.0, "units.caster.mana_delta": -25.0, "units.enemy.hp_delta": -2006.0},
	"vision_of_reality|normal": {"mana_spent": 25.0, "rolls": [["chance", 30.0], ["variance", 0.15], ["pick", 4.0, 0.0], ["chance", 25.0], ["chance", 25.0], ["chance", 25.0], ["chance", 30.0], ["variance", 0.15], ["pick", 4.0, 0.0], ["chance", 25.0], ["chance", 25.0], ["chance", 25.0], ["chance", 30.0], ["variance", 0.15], ["pick", 4.0, 0.0], ["chance", 25.0], ["chance", 25.0], ["chance", 25.0], ["chance", 30.0], ["variance", 0.15], ["pick", 4.0, 0.0], ["chance", 25.0], ["chance", 25.0], ["chance", 25.0], ["chance", 30.0], ["variance", 0.15], ["pick", 4.0, 0.0], ["chance", 25.0], ["chance", 25.0], ["chance", 25.0]], "units.ally.hp_delta": 89.0, "units.caster.hp_delta": 89.0, "units.caster.mana_delta": -25.0, "units.corpse.hp_delta": 89.0, "units.enemy.hp_delta": -129.0, "units.enemy_2.hp_delta": -129.0, "units.enemy_3.hp_delta": -129.0, "units.enemy_4.hp_delta": -129.0, "units.enemy_5.hp_delta": -129.0},
	"vision_of_reality|strong": {"mana_spent": 10.0, "rolls": [["chance", 39.0], ["variance", 0.15], ["pick", 4.0, 0.0], ["chance", 32.5], ["chance", 32.5], ["chance", 32.5], ["chance", 39.0], ["variance", 0.15], ["pick", 4.0, 0.0], ["chance", 32.5], ["chance", 32.5], ["chance", 32.5], ["chance", 39.0], ["variance", 0.15], ["pick", 4.0, 0.0], ["chance", 32.5], ["chance", 32.5], ["chance", 32.5], ["chance", 39.0], ["variance", 0.15], ["pick", 4.0, 0.0], ["chance", 32.5], ["chance", 32.5], ["chance", 32.5], ["chance", 39.0], ["variance", 0.15], ["pick", 4.0, 0.0], ["chance", 32.5], ["chance", 32.5], ["chance", 32.5]], "units.ally.hp_delta": 792.0, "units.caster.hp_delta": 950.0, "units.caster.mana_delta": -10.0, "units.corpse.hp_delta": 792.0, "units.enemy.hp_delta": -1535.0, "units.enemy_2.hp_delta": -1535.0, "units.enemy_3.hp_delta": -1535.0, "units.enemy_4.hp_delta": -1535.0, "units.enemy_5.hp_delta": -1535.0},
	"wilting_curse@fail|normal": {"log": ["enemy:save", "enemy:damage", "enemy_2:save", "enemy_2:damage", "enemy_5:save", "enemy_5:damage"], "mana_spent": 150.0, "rolls": [["dc", "focus", "medium", 0.0, 22.0], ["save", "constitution", 22.0], ["variance", 0.15], ["dc", "focus", "medium", 0.0, 22.0], ["save", "constitution", 22.0], ["variance", 0.15], ["dc", "focus", "medium", 0.0, 22.0], ["save", "constitution", 22.0], ["variance", 0.15]], "terrain": [[19.0, 15.0, 0.0, true, 6.0, 2.0, 2.0, 0.0, 0.0], [20.0, 14.0, 0.0, true, 6.0, 2.0, 2.0, 0.0, 0.0], [20.0, 15.0, 0.0, true, 6.0, 2.0, 2.0, 0.0, 0.0], [20.0, 16.0, 0.0, true, 6.0, 2.0, 2.0, 0.0, 0.0], [21.0, 13.0, 0.0, true, 6.0, 2.0, 2.0, 0.0, 0.0], [21.0, 14.0, 0.0, true, 6.0, 2.0, 2.0, 0.0, 0.0], [21.0, 15.0, 0.0, true, 6.0, 2.0, 2.0, 0.0, 0.0], [21.0, 16.0, 0.0, true, 6.0, 2.0, 2.0, 0.0, 0.0], [21.0, 17.0, 0.0, true, 6.0, 2.0, 2.0, 0.0, 0.0], [22.0, 14.0, 0.0, true, 6.0, 2.0, 2.0, 0.0, 0.0], [22.0, 15.0, 0.0, true, 6.0, 2.0, 2.0, 0.0, 0.0], [22.0, 16.0, 0.0, true, 6.0, 2.0, 2.0, 0.0, 0.0], [23.0, 15.0, 0.0, true, 6.0, 2.0, 2.0, 0.0, 0.0]], "units.caster.mana_delta": -150.0, "units.enemy.hp_delta": -349.0, "units.enemy_2.hp_delta": -349.0, "units.enemy_3.hp_delta": 0.0, "units.enemy_4.hp_delta": 0.0, "units.enemy_5.hp_delta": -349.0},
	"wilting_curse@fail|strong": {"log": ["enemy:save", "enemy:damage", "enemy_2:save", "enemy_2:damage", "enemy_5:save", "enemy_5:damage"], "mana_spent": 25.0, "rolls": [["dc", "focus", "medium", 0.0, 30.0], ["save", "constitution", 30.0], ["variance", 0.15], ["dc", "focus", "medium", 0.0, 30.0], ["save", "constitution", 30.0], ["variance", 0.15], ["dc", "focus", "medium", 0.0, 30.0], ["save", "constitution", 30.0], ["variance", 0.15]], "terrain": [[19.0, 15.0, 0.0, true, 6.0, 2.0, 2.0, 0.0, 0.0], [20.0, 14.0, 0.0, true, 6.0, 2.0, 2.0, 0.0, 0.0], [20.0, 15.0, 0.0, true, 6.0, 2.0, 2.0, 0.0, 0.0], [20.0, 16.0, 0.0, true, 6.0, 2.0, 2.0, 0.0, 0.0], [21.0, 13.0, 0.0, true, 6.0, 2.0, 2.0, 0.0, 0.0], [21.0, 14.0, 0.0, true, 6.0, 2.0, 2.0, 0.0, 0.0], [21.0, 15.0, 0.0, true, 6.0, 2.0, 2.0, 0.0, 0.0], [21.0, 16.0, 0.0, true, 6.0, 2.0, 2.0, 0.0, 0.0], [21.0, 17.0, 0.0, true, 6.0, 2.0, 2.0, 0.0, 0.0], [22.0, 14.0, 0.0, true, 6.0, 2.0, 2.0, 0.0, 0.0], [22.0, 15.0, 0.0, true, 6.0, 2.0, 2.0, 0.0, 0.0], [22.0, 16.0, 0.0, true, 6.0, 2.0, 2.0, 0.0, 0.0], [23.0, 15.0, 0.0, true, 6.0, 2.0, 2.0, 0.0, 0.0]], "units.caster.mana_delta": -25.0, "units.enemy.hp_delta": -1705.0, "units.enemy_2.hp_delta": -1705.0, "units.enemy_3.hp_delta": 0.0, "units.enemy_4.hp_delta": 0.0, "units.enemy_5.hp_delta": -1705.0},
	"wilting_curse@pass|normal": {"log": ["enemy:save", "enemy_2:save", "enemy_5:save"], "mana_spent": 150.0, "rolls": [["dc", "focus", "medium", 0.0, 22.0], ["save", "constitution", 22.0], ["dc", "focus", "medium", 0.0, 22.0], ["save", "constitution", 22.0], ["dc", "focus", "medium", 0.0, 22.0], ["save", "constitution", 22.0]], "terrain": [[19.0, 15.0, 0.0, true, 6.0, 2.0, 2.0, 0.0, 0.0], [20.0, 14.0, 0.0, true, 6.0, 2.0, 2.0, 0.0, 0.0], [20.0, 15.0, 0.0, true, 6.0, 2.0, 2.0, 0.0, 0.0], [20.0, 16.0, 0.0, true, 6.0, 2.0, 2.0, 0.0, 0.0], [21.0, 13.0, 0.0, true, 6.0, 2.0, 2.0, 0.0, 0.0], [21.0, 14.0, 0.0, true, 6.0, 2.0, 2.0, 0.0, 0.0], [21.0, 15.0, 0.0, true, 6.0, 2.0, 2.0, 0.0, 0.0], [21.0, 16.0, 0.0, true, 6.0, 2.0, 2.0, 0.0, 0.0], [21.0, 17.0, 0.0, true, 6.0, 2.0, 2.0, 0.0, 0.0], [22.0, 14.0, 0.0, true, 6.0, 2.0, 2.0, 0.0, 0.0], [22.0, 15.0, 0.0, true, 6.0, 2.0, 2.0, 0.0, 0.0], [22.0, 16.0, 0.0, true, 6.0, 2.0, 2.0, 0.0, 0.0], [23.0, 15.0, 0.0, true, 6.0, 2.0, 2.0, 0.0, 0.0]], "units.caster.mana_delta": -150.0},
	"wilting_curse@pass|strong": {"log": ["enemy:save", "enemy_2:save", "enemy_5:save"], "mana_spent": 25.0, "rolls": [["dc", "focus", "medium", 0.0, 30.0], ["save", "constitution", 30.0], ["dc", "focus", "medium", 0.0, 30.0], ["save", "constitution", 30.0], ["dc", "focus", "medium", 0.0, 30.0], ["save", "constitution", 30.0]], "terrain": [[19.0, 15.0, 0.0, true, 6.0, 2.0, 2.0, 0.0, 0.0], [20.0, 14.0, 0.0, true, 6.0, 2.0, 2.0, 0.0, 0.0], [20.0, 15.0, 0.0, true, 6.0, 2.0, 2.0, 0.0, 0.0], [20.0, 16.0, 0.0, true, 6.0, 2.0, 2.0, 0.0, 0.0], [21.0, 13.0, 0.0, true, 6.0, 2.0, 2.0, 0.0, 0.0], [21.0, 14.0, 0.0, true, 6.0, 2.0, 2.0, 0.0, 0.0], [21.0, 15.0, 0.0, true, 6.0, 2.0, 2.0, 0.0, 0.0], [21.0, 16.0, 0.0, true, 6.0, 2.0, 2.0, 0.0, 0.0], [21.0, 17.0, 0.0, true, 6.0, 2.0, 2.0, 0.0, 0.0], [22.0, 14.0, 0.0, true, 6.0, 2.0, 2.0, 0.0, 0.0], [22.0, 15.0, 0.0, true, 6.0, 2.0, 2.0, 0.0, 0.0], [22.0, 16.0, 0.0, true, 6.0, 2.0, 2.0, 0.0, 0.0], [23.0, 15.0, 0.0, true, 6.0, 2.0, 2.0, 0.0, 0.0]], "units.caster.mana_delta": -25.0}
}


## Stage 3b's changes, too many to list here: {key: {path: value}} per group
## (tools/fixtures/spell_changes_3b.json says why each group changed).
const SPELL_CHANGES_3B_PATH: String = "res://tools/fixtures/spell_changes_3b.json"
var _changes_3b: Dictionary = {}

## Every {path: value} change of the 3b fixture, by baseline key.
func _changes_3b_entries() -> Dictionary:
	if _changes_3b.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(SPELL_CHANGES_3B_PATH))
		var groups: Dictionary = parsed.get("groups", {}) if parsed is Dictionary else {}
		for group in groups.values():
			for key in group.get("entries", {}):
				# A key two groups touch takes both groups' paths.
				if not _changes_3b.has(key):
					_changes_3b[key] = {}
				_changes_3b[key].merge(group["entries"][key], true)
	return _changes_3b


## Olaf's duplicate-spell verdicts (2026-12-13): Golden Armor pays the party
## gold for what its resistance stops, Oiled catches fire beside a burning
## unit, Armor_Melted halves armor, Blink needs sight of its tile.
func _check_duplicate_verdicts_2026_12_13() -> void:
	var ally := _make_unit(Vector2i(2, 8), 0)
	var foe := _make_unit(Vector2i(6, 8), 1)
	# Golden Defense: 25% physical resistance, value 100 = all of it in gold.
	CombatManager._apply_status_effect(ally, "Golden_Defense", 3, 100, ally)
	CombatManager._apply_status_effect(foe, "Golden_Defense", 3, 100, foe)
	var gold_before: int = GameState.gold
	CombatManager.apply_damage(ally, 40, "slashing")
	var earned: int = GameState.gold - gold_before
	if earned != 10:
		_fail("Golden Defense paid %d gold for a 40 slashing hit, wanted 10 (25%% stopped)" % earned)
	gold_before = GameState.gold
	CombatManager.apply_damage(foe, 40, "slashing")
	if GameState.gold != gold_before:
		_fail("an enemy's Golden Defense paid the party %d gold" % (GameState.gold - gold_before))
	GameState.gold = gold_before - earned
	# Oiled: at the start of its turn, beside a burning unit, it catches fire.
	var oiled := _make_unit(Vector2i(5, 8), 1)
	CombatManager._apply_status_effect(oiled, "Oiled", 3, 0, ally)
	CombatManager._apply_status_effect(foe, "Burning", 3, 0, ally)
	CombatManager._process_status_effects(oiled)
	if not oiled.has_status("Burning"):
		_fail("an Oiled unit beside a burning one did not catch fire")
	# Armor_Melted halves armor.
	var target := _make_unit(Vector2i(9, 8), 1)
	target.character_data["derived"]["armor"] = 20
	var armor_before: int = target.get_armor()
	CombatManager._apply_status_effect(target, "Armor_Melted", 3, 0, ally)
	if armor_before <= 0 or target.get_armor() != armor_before / 2:
		_fail("Armor_Melted took armor %d to %d, wanted half" % [armor_before, target.get_armor()])
	# Blink: a tile out of sight is not offered (Cloudstep's still is).
	var blink: Dictionary = CombatManager.get_spell("blink")
	if not bool(blink.get("target", {}).get("requires_los", false)):
		_fail("Blink should need line of sight")
	if bool(CombatManager.get_spell("cloudstep").get("target", {}).get("requires_los", true)):
		_fail("Cloudstep should not need line of sight")
	_cleanup([ally, foe, oiled, target])
	_done()


## Stage 3b's targeting, cast the real way: Get Out blinks to a tile, a lone
## enemy takes every tongue of Tongues of Fire, and a Karmic Bond links only
## the pair it was cast on.
func _check_targeting_built_in_3b() -> void:
	var caster := _make_unit(Vector2i(3, 3), 0, 12)
	# Get Out (Olaf, 2026-12-13) is cast only with a foe beside the caster,
	# and lands two tiles beyond any foe's reach (3 from the nearest).
	var close_foe := _make_unit(Vector2i(4, 3), 1)
	_cast_as(caster, "get_out", caster.grid_position)
	var nearest: int = 99
	for u in CombatManager.all_units:
		if u.team != caster.team:
			nearest = mini(nearest, CombatManager.spell_distance(caster.grid_position, u.grid_position))
	if nearest != 3:
		_fail("Get Out left the caster %d from the nearest foe, wanted 3" % nearest)
	_cleanup([close_foe])
	var refused: Dictionary = CombatManager._can_cast_spell(caster, CombatManager.get_spell("get_out"),
		caster.character_data.get("skills", {}))
	if bool(refused.get("success", true)):
		_fail("Get Out could be cast with no foe beside the caster")
	# Back to where the rest of this check expects the caster.
	CombatManager.reposition(caster, {"mode": "teleport", "self": true}, caster, Vector2i(6, 3))
	var foe := _make_unit(Vector2i(8, 3), 1)
	foe.max_hp = 100000
	foe.current_hp = 100000
	var strikes: Array[Node] = CombatManager._multi_target_strikes(caster,
		CombatManager.get_spell("tongues_of_fire"), foe.grid_position)
	if strikes.size() < 2 or strikes.any(func(u): return u != foe):
		_fail("a lone enemy should take every tongue, got %d strikes on %s"
			% [strikes.size(), strikes.map(func(u): return u.unit_name)])
	# Two bonds: healing one bonded ally reaches its own partner only.
	var a := _make_unit(Vector2i(3, 6), 0)
	var b := _make_unit(Vector2i(4, 6), 0)
	var c := _make_unit(Vector2i(5, 6), 0)
	var other_caster := _make_unit(Vector2i(6, 6), 0)
	CombatManager._apply_status_effect(a, "Karmic_Bond", 3, 0, caster)
	CombatManager._apply_status_effect(b, "Karmic_Bond", 3, 0, caster)
	CombatManager._apply_status_effect(c, "Karmic_Bond", 3, 0, other_caster)
	for u in [a, b, c]:
		u.current_hp = 50
	var ctx := EffectContext.for_spell(caster, a, "verify_spell", {"schools": ["White"]}, [], 0)
	SpellPipeline.heal(ctx, a, 40.0)
	if b.current_hp <= 50:
		_fail("Karmic Bond did not carry healing to its partner")
	if c.current_hp != 50:
		_fail("Karmic Bond carried healing to someone in another bond (%d HP)" % c.current_hp)
	# Chasm strikes the enemies round the aimed tile and pushes them a tile.
	var near := _make_unit(Vector2i(10, 5), 1)
	var before: Vector2i = near.grid_position
	_cast_as(caster, "chasm", Vector2i(10, 4))
	if near.current_hp >= 200:
		_fail("Chasm did not hurt an enemy next to where it was aimed")
	if near.grid_position == before:
		_fail("Chasm did not push the enemy next to where it was aimed")
	_cleanup([caster, foe, a, b, c, other_caster, near])
	_done()


## Stage 3b's `special` keys that no baseline trace shows, cast the real way:
## Banishing Stake unmakes a summon (and spares a creature that was not
## summoned), Shadow Cloak hides its target, Crystal Light pulls everyone out
## of stealth, Divine Eye's True_Sight lets a caster pick a hidden enemy, and
## Smoke Cloud lays smoke that Clear Air lifts.
func _check_special_keys_built_in_3b() -> void:
	var caster := _make_unit(Vector2i(3, 3), 0, 12)
	var summoned := _make_unit(Vector2i(5, 3), 1)
	summoned.max_hp = 100000
	summoned.current_hp = 100000
	summoned.summoner_id = 12345
	var born := _make_unit(Vector2i(5, 5), 1)
	born.max_hp = 100000
	born.current_hp = 100000
	_cast_as(caster, "banishing_stake", summoned.grid_position)
	if summoned.is_alive():
		_fail("Banishing Stake did not unmake a summoned creature")
	_cast_as(caster, "banishing_stake", born.grid_position)
	if not born.is_alive():
		_fail("Banishing Stake killed a creature nobody summoned")
	# Shadow Cloak hides; Crystal Light reveals.
	var ally := _make_unit(Vector2i(3, 5), 0)
	_cast_as(caster, "shadow_cloak", ally.grid_position)
	if not ally.is_stealthed:
		_fail("Shadow Cloak did not put its target into stealth")
	_cast_as(caster, "crystal_light", caster.grid_position)
	if ally.is_stealthed:
		_fail("Crystal Light did not pull a cloaked ally out of stealth")
	# True sight: a stealthed enemy is a valid target only with True_Sight.
	born.is_stealthed = true
	var seen_before: bool = born.grid_position in CombatManager.get_spell_targets(caster, "magic_missile")
	CombatManager._apply_status_effect(caster, "True_Sight", 3, 0, caster)
	var seen_after: bool = born.grid_position in CombatManager.get_spell_targets(caster, "magic_missile")
	if seen_before or not seen_after:
		_fail("True_Sight: a stealthed enemy targetable before %s, after %s (wanted no, yes)"
			% [seen_before, seen_after])
	born.is_stealthed = false
	# Smoke Cloud lays smoke on its area; Clear Air lifts it.
	var at := Vector2i(6, 3)
	_cast_as(caster, "smoke_cloud", at)
	if int(CombatManager.combat_grid.get_terrain_effect(at).get("effect", 0)) != CombatGrid.TerrainEffect.SMOKE:
		_fail("Smoke Cloud laid no smoke on the tile it was aimed at")
	_cast_as(caster, "clear_air", at)
	if int(CombatManager.combat_grid.get_terrain_effect(at).get("effect", 0)) == CombatGrid.TerrainEffect.SMOKE:
		_fail("Clear Air left the smoke where it was")
	_cleanup([caster, summoned, born, ally])
	_done()


## The spells' "Unbuilt" notes that no baseline trace shows, built in 3b:
## Liberate kills below its HP line, Turn Undead destroys a weak undead, Ember
## needs a fire that was there, Choking Smoke is worse in smoke, Death Bolt
## raises what it kills, and Shimmer dazzles whoever swings at its carrier.
func _check_unbuilt_notes_built_in_3b() -> void:
	var caster := _make_unit(Vector2i(3, 3), 0, 12)
	# Liberate: a failed save on a target under the line kills it.
	var weak := _make_unit(Vector2i(5, 3), 1)
	weak.max_hp = 50
	weak.current_hp = 50
	var lib_ctx := EffectContext.for_spell(caster, weak, "liberate",
		CombatManager.get_spell("liberate"), [], 12)
	lib_ctx.save_result[weak.get_instance_id()] = {"success": false}
	EffectResolver.resolve(CombatManager.get_spell("liberate").effects, lib_ctx)
	if weak.is_alive():
		_fail("Liberate did not kill a 50 HP target that failed its save")
	# Turn Undead destroys an undead under its line outright.
	var bones := _make_unit(Vector2i(4, 4), 1)
	bones.character_data["tags"] = ["undead"]
	bones.max_hp = 20
	bones.current_hp = 20
	var tu_ctx := EffectContext.for_spell(caster, bones, "turn_undead",
		CombatManager.get_spell("turn_undead"), [], 12)
	EffectResolver.resolve([CombatManager.get_spell("turn_undead").effects[0]], tu_ctx)
	if bones.is_alive():
		_fail("Turn Undead did not destroy a 20 HP undead")
	# Ember: nothing on a target that never burned; a fire just out rekindles.
	var cold := _make_unit(Vector2i(5, 4), 1)
	_cast_as(caster, "ember", cold.grid_position)
	if cold.has_status("Burning"):
		_fail("Ember lit a target that was never burning")
	CombatManager._apply_status_effect(cold, "Burning", 1, 0, caster)
	for fx in cold.status_effects.duplicate():
		if fx.get("status", "") == "Burning":
			CombatManager._end_status(cold, fx, "expired")
	_cast_as(caster, "ember", cold.grid_position)
	if not cold.has_status("Burning"):
		_fail("Ember did not rekindle a fire that just went out")
	# Choking Smoke: more damage on a target in smoke.
	var a := _make_unit(Vector2i(8, 2), 1)
	var b := _make_unit(Vector2i(8, 7), 1)
	for u in [a, b]:
		u.max_hp = 100000
		u.current_hp = 100000
	CombatManager.combat_grid.add_terrain_effect(b.grid_position, CombatGrid.TerrainEffect.SMOKE, 3)
	var spell: Dictionary = CombatManager.get_spell("choking_smoke")
	for u in [a, b]:
		var ctx := EffectContext.for_spell(caster, u, "choking_smoke", spell, [], 0)
		EffectResolver.resolve(spell.effects.filter(func(e): return e.op == "damage"), ctx)
	if 100000 - b.current_hp <= 100000 - a.current_hp:
		_fail("Choking Smoke hurt a target in smoke no more than one outside it (%d vs %d)"
			% [100000 - b.current_hp, 100000 - a.current_hp])
	# Death Bolt raises its kill on the caster's side.
	var doomed := _make_unit(Vector2i(4, 6), 1)
	doomed.max_hp = 1
	doomed.current_hp = 1
	var before: int = CombatManager.all_units.size()
	_cast_as(caster, "death_bolt", doomed.grid_position)
	var risen: Array = CombatManager.all_units.slice(before).filter(
		func(u): return u.is_alive() and u.team == caster.team)
	if doomed.is_alive() or risen.is_empty():
		_fail("Death Bolt killed nothing or raised nothing (alive %s, risen %d)"
			% [doomed.is_alive(), risen.size()])
	# Shimmer: whoever swings at the carrier is dazzled.
	var shim := _make_unit(Vector2i(10, 4), 0)
	var foe := _make_unit(Vector2i(11, 4), 1)
	CombatManager._apply_status_effect(shim, "Shimmering", 3, 0, caster)
	CombatManager._intercept(shim, foe, "incoming_attack", false, [])
	if not foe.has_status("Dazzled"):
		_fail("Shimmer did not dazzle an attacker")
	_cleanup([caster, weak, bones, cold, a, b, doomed, shim, foe] + risen)
	_done()


## Olaf's rulings, built (3b): an Enthralled enemy fights for the caster and
## goes home when it ends; a Dominated one that lives joins the party; a
## Mirror Image is Ghostly and lures; Fool's Gold draws enemies; a Ball
## Lightning rolls, strikes what it passes and bursts when blocked.
func _check_summons_that_act_built_in_3b() -> void:
	var caster := _make_unit(Vector2i(3, 3), 0, 12)
	# Enthralled: to the caster's side and back.
	var thrall := _make_unit(Vector2i(5, 3), 1)
	CombatManager._apply_status_effect(thrall, "Enthralled", 3, 0, caster)
	if thrall.team != caster.team:
		_fail("Enthralled did not bring its victim to the caster's side")
	for fx in thrall.status_effects.duplicate():
		if fx.get("status", "") == "Enthralled":
			CombatManager._end_status(thrall, fx, "expired")
	if thrall.team == caster.team:
		_fail("an Enthralled victim stayed on the caster's side after it ended")
	# Dominated: a survivor joins the party.
	var slave := _make_unit(Vector2i(5, 5), 1)
	CombatManager._apply_status_effect(slave, "Dominated", 999, 0, caster)
	var party_before: int = CharacterSystem.party.size()
	CombatManager._recruit_dominated(slave)
	if CharacterSystem.party.size() != party_before + 1 \
			and CharacterSystem.party.size() < CharacterSystem.get_max_party_size():
		_fail("a Dominated survivor did not join the party")
	if CharacterSystem.party.size() > party_before:
		CharacterSystem.party.erase(slave.character_data)
	# Mirror Image: Ghostly negates about half of what is aimed at it.
	var image := _make_unit(Vector2i(8, 3), 0)
	CombatManager._apply_status_effect(image, "Ghostly", 999, 0, image)
	var foe := _make_unit(Vector2i(9, 3), 1)
	var negated: int = 0
	for i in 200:
		if CombatManager._intercept(image, foe, "incoming_attack", false, []).negate:
			negated += 1
	if negated < 60 or negated > 140:
		_fail("Ghostly negated %d of 200 blows, wanted about 100" % negated)
	# The lure: an image's aura taunts the enemies near it.
	image.intrinsic_auras.append("mirror_lure")
	CombatManager._process_auras(image)
	var taunted := false
	for fx in foe.status_effects:
		if fx.get("status", "") == "Taunt" and fx.get("source", null) == image:
			taunted = true
	if not taunted:
		_fail("a Mirror Image did not lure the enemy next to it")
	# Fool's Gold: enemies near it are Lured toward it.
	var gold := _make_unit(Vector2i(12, 6), 0)
	gold.intrinsic_auras.append("gold_lure")
	var greedy := _make_unit(Vector2i(14, 6), 1)
	CombatManager._process_auras(gold)
	if not greedy.has_status("Lured"):
		_fail("Fool's Gold did not lure an enemy 2 tiles away")
	# Ball Lightning: summoned, it rolls toward the enemy and strikes it. The
	# others leave first, or it rolls at whichever enemy is nearest.
	_cleanup([thrall, slave, image, foe, gold, greedy])
	var target := _make_unit(Vector2i(3, 9), 1)
	target.max_hp = 100000
	target.current_hp = 100000
	var before: int = CombatManager.all_units.size()
	_cast_as(caster, "ball_lightning", Vector2i(3, 5))
	var balls: Array = CombatManager.all_units.slice(before).filter(
		func(u): return u.has_meta("mover"))
	if balls.is_empty():
		_fail("Ball Lightning summoned no ball")
	else:
		var ball: Node = balls[0]
		CombatManager._mover_turn(ball)
		if target.current_hp >= 100000:
			_fail("the Ball Lightning rolled at %s and did not strike the enemy at (3, 9)"
				% [ball.grid_position])
		if not ball.has_meta("spent"):
			CombatManager._mover_turn(ball)
		if not ball.has_meta("spent"):
			_fail("the Ball Lightning did not burst when it ran into the enemy")
	_cleanup([caster, target] + balls)
	_done()


## Chain and spread (3b, ahead of 3c): Death Shock strikes on when it kills;
## Plague spreads to its carrier's side only; Witchfire only to the afflicted.
func _check_propagation_built_in_3b() -> void:
	var caster := _make_unit(Vector2i(3, 3), 0, 12)
	var weak := _make_unit(Vector2i(5, 3), 1)
	weak.max_hp = 1
	weak.current_hp = 1
	var next := _make_unit(Vector2i(6, 4), 1)
	next.max_hp = 100000
	next.current_hp = 100000
	_cast_as(caster, "death_shock", weak.grid_position)
	if weak.is_alive() or next.current_hp >= 100000:
		_fail("Death Shock killed %s and struck on %s, wanted both"
			% [not weak.is_alive(), next.current_hp < 100000])
	_cleanup([weak, next])
	# Plague: an ally of the carrier catches it, an enemy of the carrier never.
	var sick := _make_unit(Vector2i(10, 5), 1)
	var friend := _make_unit(Vector2i(10, 6), 1)
	var stranger := _make_unit(Vector2i(11, 5), 0)
	CombatManager._apply_status_effect(sick, "Plague", 9, 0, caster)
	for i in 40:
		CombatManager._process_status_spread(sick)
	if not friend.has_status("Plague"):
		_fail("Plague never spread to its carrier's ally in 40 turns")
	if stranger.has_status("Plague"):
		_fail("Plague spread to someone of the other side")
	_cleanup([sick, friend, stranger])
	# Witchfire: an ally with nothing on it is safe; an afflicted one catches it.
	var torch := _make_unit(Vector2i(10, 9), 1)
	var clean := _make_unit(Vector2i(10, 10), 1)
	CombatManager._apply_status_effect(torch, "Witchfire", 9, 0, caster)
	for i in 40:
		CombatManager._process_status_spread(torch)
	if clean.has_status("Witchfire"):
		_fail("Witchfire spread to an ally with no affliction")
	CombatManager._apply_status_effect(clean, "Slowed", 9, 0, caster)
	for i in 40:
		CombatManager._process_status_spread(torch)
	if not clean.has_status("Witchfire"):
		_fail("Witchfire never spread to an afflicted ally in 40 turns")
	_cleanup([caster, torch, clean])
	_done()


## Cures and `damaged` triggers (3b): fire damage thaws Frozen, a Glass Globe
## shatters on its bearer's enemies and is gone, a Crystal Diadem breaks about
## half the time.
func _check_cures_and_damaged_triggers_built_in_3b() -> void:
	var a := _make_unit(Vector2i(3, 3), 0)
	a.max_hp = 100000
	a.current_hp = 100000
	CombatManager._apply_status_effect(a, "Frozen", 3, 0, null)
	CombatManager.apply_damage(a, 5, "fire")
	if a.has_status("Frozen"):
		_fail("fire damage did not thaw Frozen")
	var foe := _make_unit(Vector2i(4, 3), 1)
	foe.max_hp = 1000
	foe.current_hp = 1000
	CombatManager._apply_status_effect(a, "Glass_Globe", 3, 0, a)
	CombatManager.apply_damage(a, 5, "crushing")
	if a.has_status("Glass_Globe") or foe.current_hp >= 1000 or not foe.has_status("Bleeding"):
		_fail("Glass Globe: still on %s, shards hit %s, bleeding %s"
			% [a.has_status("Glass_Globe"), foe.current_hp < 1000, foe.has_status("Bleeding")])
	var broke: int = 0
	for i in 100:
		CombatManager._apply_status_effect(a, "Crystal_Diadem", 3, 0, a)
		CombatManager.apply_damage(a, 1, "crushing")
		if not a.has_status("Crystal_Diadem"):
			broke += 1
		else:
			CombatManager._remove_status_by_name(a, "Crystal_Diadem")
	if broke < 25 or broke > 75:
		_fail("Crystal Diadem broke %d times in 100 hits, wanted about 50" % broke)
	_cleanup([a, foe])
	_done()


## The last unbuilt status words (3b): Pushed knocks its carrier a tile back,
## Chaotic turns are "chaotic", and Water Walking makes water cost 1.
func _check_status_words_built_in_3b() -> void:
	var pusher := _make_unit(Vector2i(3, 3), 0)
	var pushed := _make_unit(Vector2i(4, 3), 1)
	CombatManager._apply_status_effect(pushed, "Pushed", 1, 0, pusher)
	if pushed.grid_position != Vector2i(5, 3):
		_fail("Pushed left its carrier at %s, wanted (5, 3)" % [pushed.grid_position])
	CombatManager._apply_status_effect(pushed, "Chaotic", 3, 0, pusher)
	if CombatManager.get_cc_behavior(pushed) != "chaotic":
		_fail("a Chaotic unit's turn is '%s', wanted 'chaotic'" % CombatManager.get_cc_behavior(pushed))
	var grid: CombatGrid = CombatManager.combat_grid
	var from := Vector2i(8, 8)
	grid.add_water(from + Vector2i(1, 0))
	grid.add_water(from + Vector2i(2, 0))
	var dry: Array[Vector2i] = grid.get_reachable_tiles(from, 2)
	var wet: Array[Vector2i] = grid.get_reachable_tiles(from, 2, CombatGrid.MovementMode.NORMAL, false, true)
	if from + Vector2i(2, 0) in dry or not from + Vector2i(2, 0) in wet:
		_fail("Water Walking: two water tiles reachable on 2 movement without it %s, with it %s (wanted no, yes)"
			% [from + Vector2i(2, 0) in dry, from + Vector2i(2, 0) in wet])
	for pos in [from + Vector2i(1, 0), from + Vector2i(2, 0)]:
		grid.tiles[pos] = CombatGrid.GridTile.new(CombatGrid.TileType.FLOOR)
	_cleanup([pusher, pushed])
	_done()


## Stage 3c: a bolt hits the first unit in its way and a wall stops it; a
## beam stops at a wall; a touch reaches 1; a hold with `applies_to` grants a
## chain to bolts and not to beams; bounce, split, return and linger each do
## what they say (on copies of Ice Bolt, as no spell carries them yet).
func _check_delivery_and_propagation_3c() -> void:
	var grid: CombatGrid = CombatManager.combat_grid
	var caster := _make_unit(Vector2i(3, 3), 0, 12)
	var friend := _make_unit(Vector2i(5, 3), 0)
	var foe := _make_unit(Vector2i(7, 3), 1)
	for u in [friend, foe]:
		u.max_hp = 100000
		u.current_hp = 100000
	_cast_as(caster, "ice_bolt", foe.grid_position)
	if friend.current_hp >= 100000 or foe.current_hp < 100000:
		_fail("a bolt at an enemy behind a friend: friend hurt %s, enemy hurt %s (wanted yes, no)"
			% [friend.current_hp < 100000, foe.current_hp < 100000])
	_cleanup([friend])
	grid.tiles[Vector2i(5, 3)] = CombatGrid.GridTile.new(CombatGrid.TileType.WALL)
	foe.current_hp = 100000
	_cast_as(caster, "ice_bolt", foe.grid_position)
	if foe.current_hp < 100000:
		_fail("a bolt went through a wall")
	if CombatManager.beam_reaches(caster.grid_position, foe.grid_position):
		_fail("a beam reaches through a wall")
	grid.tiles[Vector2i(5, 3)] = CombatGrid.GridTile.new(CombatGrid.TileType.FLOOR)
	if int(CombatManager.get_spell("shocking_grasp").get("range", 0)) != 1:
		_fail("a touch spell reaches %s, wanted 1" % CombatManager.get_spell("shocking_grasp").get("range", 0))
	# A hold: +1 chain to bolts.
	ValuePaths.add_hold(caster, "propagation.chain.count", "fortify", 1.0, "verify:arcing", {"delivery": "bolt"})
	var on_bolt: Dictionary = CombatManager.propagation_of(caster, CombatManager.get_spell("ice_bolt"))
	var on_beam: Dictionary = CombatManager.propagation_of(caster, CombatManager.get_spell("sunbeam"))
	if int(on_bolt.get("chain", {}).get("count", 0)) != 1 or on_beam.has("chain"):
		_fail("a +1 chain hold for bolts gave a bolt %s and a beam %s" % [on_bolt, on_beam])
	ValuePaths.release(caster, "verify:arcing")
	# Bounce, split, return and linger on copies of Ice Bolt.
	var a := _make_unit(Vector2i(9, 3), 1)
	var b := _make_unit(Vector2i(9, 5), 1)
	var c := _make_unit(Vector2i(4, 6), 1)
	for u in [foe, a, b, c]:
		u.max_hp = 100000
		u.current_hp = 100000
	var base: Dictionary = CombatManager.get_spell("ice_bolt")
	for kind in ["bounce", "split", "return", "linger"]:
		var spell: Dictionary = base.duplicate(true)
		var prop: Dictionary = {"bounce": {"count": 1, "range": 3}, "split": {"count": 2, "spread": 2, "power": 0.5},
			"return": true, "linger": {"zone": "poison_cloud", "turns": 3}}
		spell["delivery"] = {"kind": "bolt", "propagation": {kind: prop[kind]}}
		var zones_before: int = CombatManager.active_zones.size()
		var hp_before: Array = [a.current_hp, b.current_hp]
		var targets: Array[Node] = [foe]
		var aim: Vector2i = foe.grid_position
		if kind == "return":
			# Instant, aimed at a at (9, 3): on its way back to the caster at
			# (3, 3) it passes the foe at (7, 3).
			spell["delivery"]["kind"] = "instant"
			aim = a.grid_position
			targets = [a]
			foe.current_hp = 100000
		CombatManager._resolve_cast(caster, spell, targets, aim, 12, 0, false)
		match kind:
			"bounce", "split":
				if a.current_hp >= hp_before[0] and b.current_hp >= hp_before[1]:
					_fail("%s from the foe at (7, 3) reached neither unit near it" % kind)
			"return":
				if foe.current_hp >= 100000:
					_fail("a returning bolt did not strike the unit between its impact and the caster")
			"linger":
				if CombatManager.active_zones.size() <= zones_before:
					_fail("a lingering bolt left no zone where it landed")
	_cleanup([caster, foe, a, b, c])
	_done()


## The baseline trace of `key`, with its SPELL_CHANGED_NUMBERS and the 3b
## fixture's changes applied.
func _expected_trace(key: String, trace: Dictionary) -> Dictionary:
	var changes: Dictionary = SPELL_CHANGED_NUMBERS.get(key, {}).duplicate()
	changes.merge(_changes_3b_entries().get(key, {}))
	if changes.is_empty():
		return trace
	var want: Dictionary = trace.duplicate(true)
	for path in changes:
		if str(path).begins_with("zone_turns."):
			continue   # beside the trace, not in it: _expected_zone_turns
		var parts: PackedStringArray = str(path).split(".")
		var node: Dictionary = want
		for i in parts.size() - 1:
			node = node[parts[i]]
		if changes[path] == null:
			node.erase(parts[parts.size() - 1])   # gone from the trace now
		else:
			node[parts[parts.size() - 1]] = changes[path]
	return want


## The entry's `zone_turns`, with any "zone_turns.<bonus>" change applied (a
## spell that places a zone only since 3b, Scalding Fog, has none recorded).
func _expected_zone_turns(key: String, zone_turns: Dictionary) -> Dictionary:
	var want: Dictionary = zone_turns.duplicate()
	var changes: Dictionary = _changes_3b_entries().get(key, {}).duplicate()
	changes.merge(SPELL_CHANGED_NUMBERS.get(key, {}), true)
	for path in changes:
		if str(path).begins_with("zone_turns."):
			want[str(path).trim_prefix("zone_turns.")] = changes[path]
	return want


## The 3b save-gated changes say what they claim: on a failed save every
## status still lands (the trace only gains the save roll), and on a passed
## save a target only loses statuses, never gains or changes one.
func _check_saved_spells_only_lose_statuses_on_a_pass() -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(SPELL_CHANGES_3B_PATH))
	var group: Dictionary = parsed.get("groups", {}).get("saves_now_rolled", {})
	var base: Dictionary = StatusMeasure.rename_deep(JSON.parse_string(
		FileAccess.get_file_as_string(SPELL_BASELINE_PATH))).get("entries", {})
	var entries: Dictionary = group.get("entries", {})
	if entries.size() < 40:
		_fail("spell_changes_3b.json lists only %d save-gated entries" % entries.size())
	for key in entries:
		# Hands of the Drowned swapped a status between the branches on
		# purpose (held on a fail, slowed on a pass), so it is exempt.
		if str(key).begins_with("hands_of_the_drowned@"):
			continue
		var was: Dictionary = base.get(key, {}).get("trace", {})
		for path in entries[key]:
			var got: Variant = entries[key][path]
			if got == null:
				if "@fail" in key:
					_fail("%s: a failed save lost %s" % [key, path])
			elif str(path).ends_with(".statuses"):
				if "@fail" in key:
					_fail("%s: a failed save changed %s" % [key, path])
				var unit: String = str(path).get_slice(".", 1)
				var before: Array = was.get("units", {}).get(unit, {}).get("statuses", [])
				for st in got:
					if not st in before:
						_fail("%s: a passed save added or changed %s on %s" % [key, st, unit])
			elif str(path) == "rolls":
				var saw_save: bool = false
				for r in got:
					saw_save = saw_save or str(r[0]) == "save"
				if not saw_save:
					_fail("%s: the change has no save roll" % key)
	_done()


## A {min, max} magnitude rolls through CombatManager.roll_range, so measure
## mode holds it at `min` and records the request.
func _check_a_min_max_magnitude_is_measured() -> void:
	var ctx := EffectContext.new()
	CombatManager.measure_mode = true
	CombatManager.measure_rolls = []
	var got: float = EffectResolver.magnitude({"min": 3, "max": 9}, ctx, null)
	var noted: Array = CombatManager.measure_rolls.duplicate()
	CombatManager.measure_mode = false
	CombatManager.measure_rolls = []
	if got != 3.0:
		_fail("a {min, max} magnitude in measure mode gave %s, wanted its min 3" % got)
	if noted != [["range", 3, 9]]:
		_fail("a {min, max} magnitude did not record its request: %s" % [noted])


## A scroll whose cast fails after the item is used (a Blink aimed at an
## occupied tile) must give the scroll back, and spend no action.
func _check_a_failed_scroll_cast_keeps_the_scroll() -> void:
	var caster := _make_unit(Vector2i(3, 3), 0, 10)
	var blocker := _make_unit(Vector2i(5, 3), 1)
	caster.actions_remaining = 2
	CombatManager.turn_order = [caster]
	CombatManager.current_unit_index = 0
	ItemSystem.add_to_inventory("scroll_blink", 1)
	var before: int = ItemSystem.get_inventory_count("scroll_blink")
	var result: Dictionary = CombatManager.use_combat_item(caster, "scroll_blink", blocker.grid_position)
	if bool(result.get("success", false)):
		_fail("a Blink scroll aimed at an occupied tile worked")
	if ItemSystem.get_inventory_count("scroll_blink") != before:
		_fail("a failed Blink scroll cast used the scroll up (%d -> %d)"
			% [before, ItemSystem.get_inventory_count("scroll_blink")])
	if caster.actions_remaining != 2:
		_fail("a failed scroll cast spent an action")
	while ItemSystem.get_inventory_count("scroll_blink") > 0:
		ItemSystem.remove_from_inventory("scroll_blink", 1)
	for u in [caster, blocker]:
		grid.remove_unit(u)
		CombatManager.all_units.erase(u)
		u.queue_free()
	CombatManager.turn_order = []


## A scroll is a cast: it fires the caster's `casts` trigger with the spell's
## schools (a building state that grows on fire casts grows on a scroll of
## Firebolt and not on one of Lesser Heal), and it resolves the whole of the
## spell, so a scroll of a summoning spell summons.
func _check_scroll_casts_fire_casts() -> void:
	var caster := _make_unit(Vector2i(5, 5), 0, 10)
	var foe := _make_unit(Vector2i(7, 5), 1)
	var name: String = "__scroll_casts_state"
	CombatManager._status_effects[name] = {"polarity": "positive", "duration": {"base": 9},
		"stacking": {"mode": "stack", "max": 5,
			"grow": {"on": "casts", "by": 1, "if": [{"spell_school": "fire"}]}}}
	caster.actions_remaining = 2
	CombatManager.turn_order = [caster]
	CombatManager.current_unit_index = 0
	CombatManager._apply_status_effect(caster, name, 9)
	var entry: Dictionary = {}
	for e in caster.status_effects:
		if str(e.get("status", "")) == name:
			entry = e
	if entry.is_empty():
		_fail("the test state did not land on the caster")
	else:
		var before: int = int(entry.get("stacks", 1))
		CombatManager._use_scroll(caster, {"spell_id": "lesser_heal"}, caster.grid_position)
		if int(entry.get("stacks", 1)) != before:
			_fail("a scroll of a white spell grew a state that wants fire")
		var result: Dictionary = CombatManager._use_scroll(caster,
			{"spell_id": "firebolt"}, foe.grid_position)
		if not bool(result.get("success", false)):
			_fail("the scroll of Firebolt failed: %s" % result.get("reason", "?"))
		if int(entry.get("stacks", 1)) != before + 1:
			_fail("a scroll of Firebolt did not fire `casts` (stacks %s, wanted %d)"
				% [entry.get("stacks"), before + 1])
		if caster.actions_remaining != 2:
			_fail("a scroll spent an action itself (%d left): using the item does"
				% caster.actions_remaining)

	# A summoning scroll aimed at the ground calls its creatures up.
	var units_before: int = CombatManager.all_units.size()
	var summoned: Dictionary = CombatManager._use_scroll(caster,
		{"spell_id": "mudling"}, Vector2i(5, 8))
	var made: Array = CombatManager.all_units.slice(units_before)
	if not bool(summoned.get("success", false)) or made.size() != 3:
		_fail("a scroll of Mudling summoned %d creatures, wanted 3" % made.size())
	for u in made:
		grid.remove_unit(u)
		CombatManager.all_units.erase(u)
		u.queue_free()

	CombatManager._status_effects.erase(name)
	CombatManager.turn_order = []
	_cleanup([caster, foe])
	_done()


## Every spell does exactly what it did before stage 3a moved the spells onto
## the effect language (tools/fixtures/spell_baseline.json, captured by
## tools/capture_spell_baseline.gd). Each entry is cast again the real way —
## cast_spell, _use_scroll or the overworld resolver — by the same reference
## caster (strong and normal) in measure mode, with the set-up the fixture
## stored, and the trace must match to the last point, rolls asked for
## included. Coverage fails too: a spell in spells.json without an entry for
## each caster, a spell with a map use that is neither measured on the map
## nor listed as map-only, or an entry for a spell that is gone. The baseline
## has to cover everything or it proves nothing.
func _check_spell_numbers_match_baseline() -> void:
	var f := FileAccess.open(SPELL_BASELINE_PATH, FileAccess.READ)
	if f == null:
		_fail("cannot open %s — run tools/capture_spell_baseline.tscn (once, "
			% SPELL_BASELINE_PATH + "before any spell changes)")
		_done()
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	# The fixture names statuses by their old names; read it through the
	# rename table (tools/fixtures/status_renames.json) of Task 8.
	parsed = StatusMeasure.rename_deep(parsed)
	var baseline: Dictionary = parsed if parsed is Dictionary else {}
	var entries: Dictionary = baseline.get("entries", {})
	if entries.is_empty():
		_fail("%s has no entries" % SPELL_BASELINE_PATH)

	# Coverage: every spell in the database, for each caster, and nothing that
	# is not; every spell with a map use, on the map or listed as map-only.
	var covered: Dictionary = {}
	var on_map: Dictionary = {}
	for key in entries:
		var spell: String = str(entries[key].get("spell", ""))
		var caster: String = str(entries[key].get("setup", {}).get("caster", ""))
		var bare: String = spell.trim_prefix(SpellMeasure.SCROLL_PREFIX) \
			.trim_prefix(SpellMeasure.OVERWORLD_PREFIX)
		if CombatManager.get_spell(bare).is_empty():
			_fail("baseline entry %s names %s, which is gone from spells.json" % [key, bare])
		if spell == bare:
			covered["%s|%s" % [spell, caster]] = true
		elif spell.begins_with(SpellMeasure.OVERWORLD_PREFIX):
			on_map["%s|%s" % [bare, caster]] = true
	var map_only: Array = baseline.get("map_only_unmeasured", [])
	for id in CombatManager.get_all_spell_ids():
		for caster in SpellMeasure.CASTERS:
			if not covered.has("%s|%s" % [id, caster]):
				_fail("spell %s (%s caster) is not in the baseline (added after it was captured?)"
					% [id, caster])
		if "out_of_combat" in CombatManager.get_spell(id).get("tags", []) \
				and not id in map_only:
			for caster in SpellMeasure.CASTERS:
				if not on_map.has("%s|%s" % [id, caster]):
					_fail("spell %s has a map use but no overworld: entry for the %s caster"
						% [id, caster])

	# The numbers.
	var keys: Array = entries.keys()
	keys.sort()
	var shown: int = 0
	var measured: int = 0
	for key in keys:
		var entry: Dictionary = entries[key]
		var got: Dictionary = SpellMeasure.measure(self, grid, str(entry.get("spell", "")),
			int(entry.get("branch", 0)), entry.get("setup", {}))
		var diffs: Array[String] = SpellMeasure.compare(
			_expected_trace(str(key), entry.get("trace", {})), got)
		# A zone spell's duration formula, asked directly at fixed bonuses,
		# because every cast is over the 12-turn ceiling (see zone_turns_for).
		var spell_id: String = str(entry.get("spell", ""))
		if not spell_id.contains(":"):
			for diff in SpellMeasure.compare(
					_expected_zone_turns(str(key), entry.get("zone_turns", {})),
					SpellMeasure.zone_turns_for(spell_id)):
				diffs.append("zone_turns." + diff)
		for diff in diffs:
			shown += 1
			if shown <= _diff_cap():
				_fail("%s: %s" % [key, diff])
		# Let the frame end now and then: each measurement frees its units
		# with queue_free, and hundreds of casts in one frame overflow the
		# engine's message queue.
		measured += 1
		if measured % 10 == 0:
			await get_tree().process_frame
	if shown > _diff_cap():
		_fail("... and %d more spell differences (pass -- --all-diffs to see them)"
			% (shown - _diff_cap()))
	_done()
