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

const EXPECTED_CHECKS: int = 6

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
	_check_buffs_and_debuffs()
	_check_attacks()
	_check_ground()
	_check_odd_ones()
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


# ── Task 3: what the buff and debuff techniques do beyond one use ───────────

func _unit(team: int, at: Vector2i, perks: Array, sheet: Dictionary = {}) -> CombatUnit:
	var c: Dictionary = sheet if not sheet.is_empty() else CharacterSystem.create_blank_character()
	c["perks"] = perks
	CharacterSystem.update_derived_stats(c)
	var u := CombatUnit.new()
	add_child(u)
	u.init_from_character(c, team)
	StatusMeasure._place(u, grid, at)
	u.max_hp = 1000
	u.current_hp = 1000
	u.current_stamina = 50
	SpellMeasure._set_pools(u, 1000, 400, 400)
	CombatManager.prepare_unit_for_combat(u)
	return u


## `user`'s turn, with these units on the field.
func _turn(user: CombatUnit, units: Array) -> void:
	CombatManager.all_units.assign(units)
	CombatManager.turn_order.assign(units)
	CombatManager.current_unit_index = units.find(user)
	user.actions_remaining = 2


func _use(user: CombatUnit, id: String, at: Vector2i) -> void:
	user.actions_remaining = maxi(user.actions_remaining, 2)
	var r: Dictionary = CombatManager.use_technique(user, id, at)
	if not r.get("success", false):
		_fail("%s: could not be used: %s" % [id, r.get("reason", "")])


func _has(u: CombatUnit, status: String) -> bool:
	for e in u.status_effects:
		if str(e.get("status", "")) == status:
			return true
	return false


## Overcast (Push the Words, Burn the Breath) and Too Fast to React work on
## the next spell and are spent by it, not by a technique; Stalwart Guardian
## redirects blows; Taunt marks its user for the AI; Masterwork doubles,
## Absolute Presence shares, Unraveling strips and curses, Rally the Banner
## cleanses; This Is the Moment gives its four nearest allies an action past
## their most; Call the Shot marks, as a free action once a turn.
func _check_buffs_and_debuffs() -> void:
	var held: Dictionary = SpellMeasure._hold_still(0)
	var caster_sheet: Dictionary = SpellMeasure.caster_sheet({"caster": "normal", "skill": "fire_magic", "level": 1})

	# Overcast: x1.5 mana, more damage, one cast only.
	SpellMeasure._clear_field(grid)
	var mage := _unit(0, Vector2i(5, 5), ["push_the_words", "burn_the_breath", "too_fast_to_react"],
		caster_sheet.duplicate(true))
	var foe := _unit(1, Vector2i(8, 5), [])
	_turn(mage, [mage, foe])
	var plain: Dictionary = CombatManager.cast_spell(mage, "firebolt", foe.grid_position)
	if not plain.get("success", false):
		_fail("firebolt: the reference spell was not cast: %s" % plain.get("reason", ""))
	var hurt0: int = 1000 - foe.current_hp
	foe.current_hp = 1000
	foe.status_effects.clear()
	_use(mage, "push_the_words", mage.grid_position)
	mage.actions_remaining = 2
	var over: Dictionary = CombatManager.cast_spell(mage, "firebolt", foe.grid_position)
	var hurt1: int = 1000 - foe.current_hp
	if int(over.get("mana_cost", 0)) != int(int(plain.get("mana_cost", 0)) * 1.5):
		_fail("push_the_words: the overcast spell cost %s mana, the plain one %s (wanted x1.5)"
			% [over.get("mana_cost"), plain.get("mana_cost")])
	if hurt1 <= hurt0:
		_fail("push_the_words: the overcast spell did %d damage, the plain one %d" % [hurt1, hurt0])
	if _has(mage, "technique:push_the_words.overcast"):
		_fail("push_the_words: still held after the spell it empowered")
	# Burn the Breath: the caster burns for 25% of the mana.
	mage.actions_remaining = 2
	_use(mage, "burn_the_breath", mage.grid_position)
	var hp_before: int = mage.current_hp
	mage.actions_remaining = 2
	var burnt: Dictionary = CombatManager.cast_spell(mage, "firebolt", foe.grid_position)
	if hp_before - mage.current_hp <= 0:
		_fail("burn_the_breath: the caster took no damage from a %s-mana spell" % burnt.get("mana_cost"))
	# Too Fast to React: a technique does not spend it; the next spell does,
	# and ignores the foe's fire resistance.
	CombatManager.register_anonymous_status("item:verify_fireproof", {"polarity": "positive",
		"categories": ["magical"], "scope": "combat", "duration": {"kind": "turns", "base": 9},
		"while_active": [{"op": "modify", "value": "resist.fire", "mode": "fortify", "amount": 100}]})
	foe.current_hp = 1000
	foe.status_effects.clear()
	CombatManager._apply_status_effect(foe, "item:verify_fireproof", 9)
	mage.actions_remaining = 2
	CombatManager.cast_spell(mage, "firebolt", foe.grid_position)
	var resisted: int = 1000 - foe.current_hp
	foe.current_hp = 1000
	mage.actions_remaining = 2
	_use(mage, "too_fast_to_react", mage.grid_position)
	mage.skill_cooldowns.clear()
	mage.actions_remaining = 2
	_use(mage, "push_the_words", mage.grid_position)
	if not StatusRules.has_flag(mage, "spells_unresisted"):
		_fail("too_fast_to_react: a technique used after it spent it")
	mage.actions_remaining = 2
	CombatManager.cast_spell(mage, "firebolt", foe.grid_position)
	var unresisted: int = 1000 - foe.current_hp
	if unresisted <= resisted:
		_fail("too_fast_to_react: %d damage through full fire resistance (resisted: %d)" % [unresisted, resisted])
	if StatusRules.has_flag(mage, "spells_unresisted"):
		_fail("too_fast_to_react: still held after the spell")

	# Stalwart Guardian: the ward's blows go to the guard about half the time.
	SpellMeasure._clear_field(grid)
	var guard := _unit(0, Vector2i(5, 5), ["stalwart_guardian", "taunt", "absolute_presence", "call_the_shot"])
	var ward := _unit(0, Vector2i(6, 5), ["masterwork", "bark_orders"])
	var brute := _unit(1, Vector2i(6, 6), [])
	_turn(guard, [guard, ward, brute])
	_use(guard, "stalwart_guardian", ward.grid_position)
	var taken: int = 0
	for i in 40:
		if CombatManager.redirect_target(ward, brute) == guard:
			taken += 1
	if taken == 0 or taken == 40:
		_fail("stalwart_guardian: the guard took %d of 40 blows (wanted some, not all)" % taken)
	if CombatManager.redirect_target(brute, guard) != null:
		_fail("stalwart_guardian: an unguarded unit's blow was redirected")
	# Taunt.
	_use(guard, "taunt", guard.grid_position)
	if not StatusRules.has_flag(guard, "taunting"):
		_fail("taunt: its user is not taunting")
	# Masterwork doubles what Bark Orders gave.
	_turn(ward, [guard, ward, brute])
	var acc0: int = ward.get_accuracy()
	_use(ward, "bark_orders", ward.grid_position)
	var acc1: int = ward.get_accuracy()
	_use(ward, "masterwork", ward.grid_position)
	if ward.get_accuracy() - acc0 != 2 * (acc1 - acc0) or acc1 == acc0:
		_fail("masterwork: accuracy %d -> %d -> %d (wanted the gain doubled)" % [acc0, acc1, ward.get_accuracy()])
	# Absolute Presence: the guard shares the ward's ... no: its own blessings.
	_turn(guard, [guard, ward, brute])
	ward.status_effects.clear()
	CombatManager._apply_status_effect(guard, "technique:bark_orders.buff", 5)
	_use(guard, "absolute_presence", guard.grid_position)
	var shared: Dictionary = {}
	for e in ward.status_effects:
		if str(e.get("status", "")) == "technique:bark_orders.buff":
			shared = e
	if shared.is_empty() or int(shared.get("duration", 0)) > 2:
		_fail("absolute_presence: the ally got %s (wanted Bark Orders for at most 2 turns)" % [shared])
	if _has(brute, "technique:bark_orders.buff"):
		_fail("absolute_presence: an enemy was given the blessing")
	# Call the Shot: marks, free, once a turn.
	guard.actions_remaining = 2
	var acts: int = guard.actions_remaining
	_use(guard, "call_the_shot", brute.grid_position)
	if guard.marked_target != brute or not brute.is_marked:
		_fail("call_the_shot: the foe is not marked")
	if guard.actions_remaining != acts:
		_fail("call_the_shot: a free action spent an action")
	if CombatManager.use_technique(guard, "call_the_shot", brute.grid_position).get("success", false):
		_fail("call_the_shot: used twice in one turn")

	# This Is the Moment: the four nearest allies, one past their most.
	SpellMeasure._clear_field(grid)
	var leader := _unit(0, Vector2i(10, 10), ["this_is_the_moment", "rally_the_banner"])
	var crowd: Array = []
	for i in 5:
		crowd.append(_unit(0, Vector2i(11 + i, 10), []))
	var stranger := _unit(1, Vector2i(10, 11), ["unraveling"])
	_turn(leader, [leader] + crowd + [stranger])
	for u in crowd:
		u.actions_remaining = u.max_actions
	_use(leader, "this_is_the_moment", leader.grid_position)
	var got: Array = crowd.map(func(u): return u.actions_remaining - u.max_actions)
	if got != [1, 1, 1, 1, 0]:
		_fail("this_is_the_moment: extra actions nearest to farthest %s (wanted [1, 1, 1, 1, 0])" % [got])
	# Rally the Banner: cleanses mental statuses, then the buff.
	CombatManager._apply_status_effect(crowd[0], "Feared", 3)
	CombatManager._apply_status_effect(crowd[0], "Stunned", 3)
	_use(leader, "rally_the_banner", leader.grid_position)
	if _has(crowd[0], "Feared") or _has(crowd[0], "Stunned"):
		_fail("rally_the_banner: Feared or Stunned left on an ally")
	if not _has(crowd[0], "technique:rally_the_banner.buff"):
		_fail("rally_the_banner: the ally was not rallied")
	# Unraveling: strips the blessings and curses; nothing to strip, no curse.
	_turn(stranger, [leader] + crowd + [stranger])
	_use(stranger, "unraveling", crowd[0].grid_position)
	if _has(crowd[0], "technique:rally_the_banner.buff") or not _has(crowd[0], "Cursed"):
		_fail("unraveling: blessing left or no curse (%s)" % [SpellMeasure.status_list(crowd[0].status_effects)])
	stranger.skill_cooldowns.clear()
	crowd[4].status_effects.clear()
	_use(stranger, "unraveling", crowd[4].grid_position)
	if _has(crowd[4], "Cursed"):
		_fail("unraveling: cursed an ally with nothing to strip")

	# A stance (action ends_turn) spends the turn through use_action, so
	# action_used reports 0 left and the arena ends the player's turn.
	SpellMeasure._clear_field(grid)
	var stander := _unit(0, Vector2i(5, 5), ["shield_wall"])
	_turn(stander, [stander])
	var reported: Array = [-1]
	var listen := func(_u, left): reported[0] = left
	CombatManager.action_used.connect(listen)
	var stance: Dictionary = CombatManager.use_technique(stander, "shield_wall", stander.grid_position)
	CombatManager.action_used.disconnect(listen)
	if not stance.get("success", false):
		_fail("shield_wall: could not be used: %s" % stance.get("reason", ""))
	elif int(reported[0]) != 0 or stander.actions_remaining != 0:
		_fail("shield_wall: the stance left the turn open (action_used said %d, %d left)"
			% [int(reported[0]), stander.actions_remaining])

	SpellMeasure._clear_field(grid)
	CombatManager.all_units = []
	SpellMeasure._let_go(held)
	_done()


## Task 4: Final Cut ignores half of a resistance and gives its stamina back
## on a kill; Lunge runs up to its foe and strikes; Arcane Archer loads a
## known spell onto the next arrow and pays for it, and without a bow is
## refused and spends nothing.
func _check_attacks() -> void:
	var held: Dictionary = SpellMeasure._hold_still(0)
	SpellMeasure._clear_field(grid)
	var sword_sheet: Dictionary = CharacterSystem.create_blank_character()
	sword_sheet["skills"]["swords"] = 10
	ItemSystem._set_equipped_item(sword_sheet, "weapon_main", "iron_sword")
	var blade := _unit(0, Vector2i(5, 5), ["final_cut", "lunge"], sword_sheet)
	var wall := _unit(1, Vector2i(6, 5), [])
	_turn(blade, [blade, wall])
	CombatManager.register_anonymous_status("item:verify_stoneskin", {"polarity": "positive",
		"categories": ["magical"], "scope": "combat", "duration": {"kind": "turns", "base": 9},
		"while_active": [{"op": "modify", "value": "resist.physical", "mode": "fortify", "amount": 100}]})
	CombatManager._apply_status_effect(wall, "item:verify_stoneskin", 9)
	var through: int = 0
	for i in 6:
		blade.skill_cooldowns.clear()
		_use(blade, "final_cut", wall.grid_position)
		through = maxi(through, 1000 - wall.current_hp)
	if through <= 0:
		_fail("final_cut: no damage through full physical resistance (wanted half of it through)")
	# A killing cut gives back 4 stamina: it costs 8, so 4 less in all.
	wall.current_hp = 1
	wall.status_effects.clear()
	var before_cut: int = 0
	for i in 6:
		if not wall.is_alive():
			break
		blade.skill_cooldowns.clear()
		blade.current_stamina = 20
		before_cut = blade.current_stamina
		_use(blade, "final_cut", wall.grid_position)
	if wall.is_alive():
		_fail("final_cut: six cuts did not finish a 1-HP foe")
	elif blade.current_stamina != before_cut - 8 + 4:
		_fail("final_cut: %d stamina after the killing cut from %d (wanted 8 paid, 4 back)"
			% [blade.current_stamina, before_cut])

	# Lunge: three tiles off, runs in and strikes.
	SpellMeasure._clear_field(grid)
	var runner := _unit(0, Vector2i(5, 5), ["lunge"], sword_sheet.duplicate(true))
	var mark := _unit(1, Vector2i(8, 5), [])
	_turn(runner, [runner, mark])
	_use(runner, "lunge", mark.grid_position)
	if CombatManager._grid_distance(runner.grid_position, mark.grid_position) != 1:
		_fail("lunge: ended %d tiles from its foe (wanted beside it)"
			% CombatManager._grid_distance(runner.grid_position, mark.grid_position))

	# Arcane Archer.
	SpellMeasure._clear_field(grid)
	var bow_sheet: Dictionary = SpellMeasure.caster_sheet({"caster": "normal", "skill": "fire_magic", "level": 1})
	bow_sheet["known_spells"] = ["firebolt"]
	ItemSystem._set_equipped_item(bow_sheet, "weapon_main", "short_bow")
	var archer := _unit(0, Vector2i(5, 5), ["arcane_archer"], bow_sheet)
	_turn(archer, [archer])
	var mana0: int = archer.current_mana
	_use(archer, "arcane_archer", archer.grid_position)
	if str(archer.get_meta("imbued_spell", "")) != "firebolt" or archer.current_mana >= mana0:
		_fail("arcane_archer: imbued %s, mana %d -> %d (wanted firebolt, paid)"
			% [archer.get_meta("imbued_spell", ""), mana0, archer.current_mana])
	var plain_sheet: Dictionary = CharacterSystem.create_blank_character()
	plain_sheet["known_spells"] = ["firebolt"]
	var walker := _unit(0, Vector2i(9, 9), ["arcane_archer"], plain_sheet)
	_turn(walker, [walker])
	var st: int = walker.current_stamina
	var r: Dictionary = CombatManager.use_technique(walker, "arcane_archer", walker.grid_position)
	if r.get("success", false) or walker.current_stamina != st or walker.has_meta("imbued_spell"):
		_fail("arcane_archer: used without a bow (%s), or spent something" % [r])

	SpellMeasure._clear_field(grid)
	CombatManager.all_units = []
	SpellMeasure._let_go(held)
	_done()


## Task 5: Raise Wall stands three pillars across the aim with HP from
## spellpower; Crumbling Avalanche is offered only its user's own obstacle,
## brings it down and crushes the enemy beside it; Trap Maker's snare bites
## with 30% of its setter's Focus; Strategic Withdrawal falls back to the back
## line; Smoke and Mirrors makes 1-3 hard-to-hit images; Fog of War lays its
## smoke with nobody in it; Step Between Moments arrives with its buff.
func _check_ground() -> void:
	var held: Dictionary = SpellMeasure._hold_still(0)
	SpellMeasure._clear_field(grid)
	var sheet: Dictionary = SpellMeasure.caster_sheet({"caster": "normal", "skill": "earth_magic", "level": 6})
	var mason := _unit(0, Vector2i(3, 5), ["raise_wall", "crumbling_avalanche"], sheet)
	var foe := _unit(1, Vector2i(8, 5), [])
	_turn(mason, [mason, foe])
	_use(mason, "raise_wall", Vector2i(6, 5))
	var pillars: int = 0
	for y in [4, 5, 6]:
		var obs: Dictionary = grid.get_obstacle_at(Vector2i(6, y))
		if not obs.is_empty():
			pillars += 1
			if int(obs.get("hp", 0)) < 10:
				_fail("raise_wall: a pillar with %d HP (wanted spellpower x1.5, at least 10)" % int(obs.get("hp", 0)))
	if pillars != 3:
		_fail("raise_wall: %d pillars across (6, 4..6), wanted 3" % pillars)
	# A rock nobody built is not offered to the avalanche.
	CombatManager.leave_obstacle(Vector2i(7, 7), "rock")
	var offered: Array = CombatManager.spell_target_tiles(mason,
		CombatManager.technique_spell("crumbling_avalanche"))
	if not Vector2i(6, 5) in offered or Vector2i(7, 7) in offered:
		_fail("crumbling_avalanche: offered %s (wanted the user's pillars, not the rock)" % [offered])
	var hp0: int = foe.current_hp
	_use(mason, "crumbling_avalanche", Vector2i(6, 5))
	if not grid.get_obstacle_at(Vector2i(6, 5)).is_empty():
		_fail("crumbling_avalanche: the pillar still stands")
	if foe.current_hp >= hp0:
		_fail("crumbling_avalanche: the enemy two tiles off took nothing")

	# Trap Maker: 30% of the setter's Focus when stepped on.
	SpellMeasure._clear_field(grid)
	var trapper_sheet: Dictionary = CharacterSystem.create_blank_character()
	trapper_sheet["attributes"]["focus"] = 20
	var trapper := _unit(0, Vector2i(3, 5), ["trap_maker"], trapper_sheet)
	var walker := _unit(1, Vector2i(6, 5), [])
	_turn(trapper, [trapper, walker])
	_use(trapper, "trap_maker", Vector2i(4, 5))
	var before: int = walker.current_hp
	grid.move_unit(walker, Vector2i(4, 5))
	CombatManager._zones_check_entry(walker)
	var focus: int = CombatManager.unit_attribute(trapper, "focus")
	var bite: int = before - walker.current_hp
	var want: int = maxi(1, int(focus * 0.3))
	if bite <= 0 or absi(bite - want) > 1:
		_fail("trap_maker: the snare bit for %d (setter's Focus %d, wanted about 30%% of it)" % [bite, focus])

	# Strategic Withdrawal: to the back line.
	SpellMeasure._clear_field(grid)
	var runner := _unit(0, Vector2i(9, 5), ["strategic_withdrawal"])
	_turn(runner, [runner])
	_use(runner, "strategic_withdrawal", runner.grid_position)
	if not runner.grid_position in grid.get_player_deployment_zones().get("back", []):
		_fail("strategic_withdrawal: ended at %s, not on the back line" % runner.grid_position)

	# Smoke and Mirrors: 1-3 images, 60 Dodge.
	SpellMeasure._clear_field(grid)
	var trickster := _unit(0, Vector2i(5, 5), ["smoke_and_mirrors"])
	_turn(trickster, [trickster])
	_use(trickster, "smoke_and_mirrors", trickster.grid_position)
	var images: Array = CombatManager._get_owned_summons(trickster)
	if images.size() < 1 or images.size() > 3:
		_fail("smoke_and_mirrors: %d images (wanted 1-3)" % images.size())
	for image in images:
		if image.get_dodge() < 60:
			_fail("smoke_and_mirrors: an image with %d dodge (wanted 60)" % image.get_dodge())

	# Fog of War over empty ground: the zone and the smoke both.
	SpellMeasure._clear_field(grid)
	var fogger := _unit(0, Vector2i(2, 5), ["fog_of_war"])
	_turn(fogger, [fogger])
	_use(fogger, "fog_of_war", Vector2i(6, 5))
	if grid.tiles[Vector2i(6, 5)].effect != CombatGrid.TerrainEffect.SMOKE:
		_fail("fog_of_war: no smoke at the aimed tile")
	if CombatManager.zones_at(Vector2i(6, 5)).is_empty():
		_fail("fog_of_war: no zone at the aimed tile")

	# Step Between Moments: arrives, and with its buff.
	SpellMeasure._clear_field(grid)
	var stepper := _unit(0, Vector2i(5, 5), ["step_between_moments"])
	_turn(stepper, [stepper])
	_use(stepper, "step_between_moments", Vector2i(7, 5))
	if stepper.grid_position != Vector2i(7, 5) or not _has(stepper, "technique:step_between_moments.after"):
		_fail("step_between_moments: at %s, buff %s" % [stepper.grid_position,
			_has(stepper, "technique:step_between_moments.after")])

	SpellMeasure._clear_field(grid)
	CombatManager.all_units = []
	SpellMeasure._let_go(held)
	_done()


## Task 6: Magnetism recruits a foe who fails both Charm saves and leaves one
## who passes both alone; Miraculous Recovery raises a bleeding ally at 30%,
## cleansed; The Invisible Hand takes a potion; Attune Charm puts on the
## charm the user picked the option for; Observe Carefully tells the arena;
## a Kangling's offering pays mana then HP and stacks spellpower; a Phurba
## costs 15 mana and hits for its base plus 2 per Sorcery.
func _check_odd_ones() -> void:
	var held: Dictionary = SpellMeasure._hold_still(0)   # every save fails
	SpellMeasure._clear_field(grid)
	var talker := _unit(0, Vector2i(5, 5), ["magnetism", "miraculous_recovery", "the_invisible_hand",
		"attune_charm", "observe_carefully"])
	var foe := _unit(1, Vector2i(7, 5), [])
	_turn(talker, [talker, foe])
	_use(talker, "magnetism", foe.grid_position)
	if foe.team != talker.team:
		_fail("magnetism: a foe who failed both saves stayed on its side")
	SpellMeasure._clear_field(grid)
	CombatManager.forced_save = 1                         # every save passes
	var stubborn := _unit(1, Vector2i(7, 5), [])
	_turn(talker, [talker, stubborn])
	talker.skill_cooldowns.clear()
	_use(talker, "magnetism", stubborn.grid_position)
	if stubborn.team == talker.team or _has(stubborn, "Pacified"):
		_fail("magnetism: a foe who passed both saves was moved")
	CombatManager.forced_save = 0

	# Miraculous Recovery.
	SpellMeasure._clear_field(grid)
	var fallen := _unit(0, Vector2i(6, 5), [])
	_turn(talker, [talker, fallen])
	fallen.current_hp = 0
	fallen.is_bleeding_out = true
	CombatManager._apply_status_effect(fallen, "Burning", 3)
	_use(talker, "miraculous_recovery", fallen.grid_position)
	if fallen.is_bleeding_out or fallen.current_hp != int(fallen.max_hp * 0.3) or _has(fallen, "Burning"):
		_fail("miraculous_recovery: bleeding %s, %d HP of %d, burning %s (wanted up at 30%%, cleansed)"
			% [fallen.is_bleeding_out, fallen.current_hp, fallen.max_hp, _has(fallen, "Burning")])

	# The Invisible Hand: a potion off an enemy, into the party's pack.
	SpellMeasure._clear_field(grid)
	var mark := _unit(1, Vector2i(6, 5), [])
	mark.character_data["inventory"] = ["iron_sword", "health_potion"]
	_turn(talker, [talker, mark])
	var potions: int = ItemSystem.get_inventory_count("health_potion")
	_use(talker, "the_invisible_hand", mark.grid_position)
	if ItemSystem.get_inventory_count("health_potion") != potions + 1 or "health_potion" in mark.character_data["inventory"]:
		_fail("the_invisible_hand: the potion did not change hands")
	ItemSystem.remove_from_inventory("health_potion", 1)

	# Attune Charm, the duration option.
	SpellMeasure._clear_field(grid)
	_turn(talker, [talker])
	ItemSystem.add_to_inventory("fire_charm_common", 1)
	var r: Dictionary = CombatManager.use_technique(talker, "attune_charm", talker.grid_position, {}, 1)
	var holds_turns: bool = ValuePaths.flat_sum(talker, "stat.status_turns", CombatManager.get_spell("firebolt")) >= 1.0
	if not r.get("success", false) or not _has(talker, "item:fire_charm_common_attuned") or not holds_turns:
		_fail("attune_charm (duration): %s, attuned %s, +turns for fire %s" % [r.get("reason", "ok"),
			_has(talker, "item:fire_charm_common_attuned"), holds_turns])
	if ItemSystem.get_inventory_count("fire_charm_common") > 0:
		ItemSystem.remove_from_inventory("fire_charm_common", ItemSystem.get_inventory_count("fire_charm_common"))
		_fail("attune_charm: the charm was not spent")

	# Observe Carefully: the arena hears of it.
	SpellMeasure._clear_field(grid)
	var watched := _unit(1, Vector2i(9, 5), [])
	_turn(talker, [talker, watched])
	var heard: Array = []
	var listen := func(_who, whom): heard.append(whom)
	CombatManager.unit_examined.connect(listen)
	_use(talker, "observe_carefully", watched.grid_position)
	CombatManager.unit_examined.disconnect(listen)
	if heard != [watched]:
		_fail("observe_carefully: unit_examined heard %s" % [heard])

	# A Kangling: 25% of max mana, then from HP once mana runs dry.
	SpellMeasure._clear_field(grid)
	var bone := ItemSystem.get_item("plain_bone_kangling")
	var monk := _unit(0, Vector2i(5, 5), [])
	_turn(monk, [monk])
	SpellMeasure._set_pools(monk, 1000, 40, 40)
	var sp0: int = monk.get_spellpower()
	var r1: Dictionary = CombatManager.use_technique(monk, "plain_bone_kangling", monk.grid_position, bone)
	if not r1.get("success", false) or monk.current_mana != 30 or monk.get_spellpower() != sp0 + 5:
		_fail("kangling: mana %d (wanted 30), spellpower +%d (wanted +5): %s"
			% [monk.current_mana, monk.get_spellpower() - sp0, r1.get("reason", "ok")])
	monk.current_mana = 3
	var hp0: int = monk.current_hp
	monk.actions_remaining = 2
	CombatManager.use_technique(monk, "plain_bone_kangling", monk.grid_position, bone)
	if monk.current_mana != 0 or hp0 - monk.current_hp != 7 or monk.get_spellpower() != sp0 + 10:
		_fail("kangling, mana dry: mana %d, HP paid %d (wanted 7), spellpower +%d (wanted +10)"
			% [monk.current_mana, hp0 - monk.current_hp, monk.get_spellpower() - sp0])

	# A Phurba: 15 mana, base + 2 per Sorcery, from across the field.
	SpellMeasure._clear_field(grid)
	var pin := ItemSystem.get_item("plain_bone_phurba")
	var thrower_sheet: Dictionary = CharacterSystem.create_blank_character()
	thrower_sheet["skills"]["sorcery"] = 3
	var thrower := _unit(0, Vector2i(1, 1), [], thrower_sheet)
	var far_foe := _unit(1, Vector2i(14, 8), [])
	_turn(thrower, [thrower, far_foe])
	var mana0: int = thrower.current_mana
	var foe_hp: int = far_foe.current_hp
	var r2: Dictionary = CombatManager.use_technique(thrower, "plain_bone_phurba", far_foe.grid_position, pin)
	var want: int = int(pin["technique"]["effects"][0]["amount"]["add"]) + 2 * CombatManager.unit_skill(thrower, "sorcery")
	if not r2.get("success", false) or mana0 - thrower.current_mana != 15 or foe_hp - far_foe.current_hp != want \
			or not _has(far_foe, "Subjugated"):
		_fail("phurba: %s, mana paid %d, damage %d (wanted %d), subjugated %s" % [r2.get("reason", "ok"),
			mana0 - thrower.current_mana, foe_hp - far_foe.current_hp, want, _has(far_foe, "Subjugated")])

	SpellMeasure._clear_field(grid)
	CombatManager.all_units = []
	SpellMeasure._let_go(held)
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
