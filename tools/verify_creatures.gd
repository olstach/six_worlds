extends Node
## Stage 5a's checks (docs/superpowers/plans/2026-11-30-effect-normalization-stage5.md):
## a creature's unique features are innate statuses, whichever side it is on
## and however it came onto the field (an enemy from its archetype, a summon
## from its template, a party member given the same list).
##
##   godot --headless --path . tools/verify_creatures.tscn

const SpellMeasure = preload("res://tools/spell_measure.gd")
const StatusMeasure = preload("res://tools/status_measure.gd")

const EXPECTED_CHECKS: int = 9

var failures: int = 0
var checks_run: int = 0
var grid: CombatGrid


func _ready() -> void:
	seed(20261201)
	grid = CombatGrid.new()
	add_child(grid)
	CombatManager.combat_grid = grid

	_check_innate_statuses_land()
	_check_spawner_every_two_turns()
	_check_on_hit_is_a_trigger()
	_check_pack_bonus_is_an_aura()
	_check_mine()
	_check_innate_not_dispellable()
	_check_heal_allies_template()
	_check_terrain_hazards()
	_check_attack_propagation()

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


## A unit on the field from a sheet: an enemy's (EnemySystem), or any other.
func _unit_from(sheet: Dictionary, team: int, at: Vector2i) -> CombatUnit:
	var unit := CombatUnit.new()
	add_child(unit)
	unit.init_as_enemy(sheet)
	unit.team = team
	StatusMeasure._place(unit, grid, at)
	return unit


func _enemy(archetype_id: String, at: Vector2i) -> CombatUnit:
	var sheet: Dictionary = EnemySystem._build_enemy(archetype_id, 400, "hell")
	if sheet.is_empty():
		_fail("archetype %s built nothing" % archetype_id)
		return null
	var unit: CombatUnit = _unit_from(sheet, CombatManager.Team.ENEMY, at)
	CombatManager.prepare_unit_for_combat(unit)
	return unit


func _owner(at: Vector2i) -> CombatUnit:
	var sheet: Dictionary = CharacterSystem.create_blank_character()
	sheet["name"] = "Owner"
	sheet["perks"] = []
	CharacterSystem.update_derived_stats(sheet)
	var unit := CombatUnit.new()
	add_child(unit)
	unit.init_from_character(sheet, CombatManager.Team.PLAYER)
	StatusMeasure._place(unit, grid, at)
	return unit


func _summon(owner: CombatUnit, template: String, at: Vector2i) -> CombatUnit:
	var made: Dictionary = CombatManager._spawn_summoned_unit(owner, template, at, 3, 0)
	if not made.get("success", false) or made.get("unit", null) == null:
		_fail("summon %s was not made" % template)
		return null
	return made["unit"]


func _pushed(unit: CombatUnit, by: CombatUnit) -> bool:
	var at: Vector2i = unit.grid_position
	CombatManager.reposition(unit, {"mode": "push", "tiles": 1}, by, at)
	return unit.grid_position != at


func _start_turn(unit: CombatUnit) -> void:
	CombatManager._process_status_effects(unit)


func _count_owned(owner: Node, template: String) -> int:
	return CombatManager._get_owned_summons(owner).filter(
		func(s): return str(s.get_meta("summon_template", "")) == template).size()


## The Smoking Mirror, as an enemy and as a summon, and a party member given
## the same innate list: all three are immovable.
func _check_innate_statuses_land() -> void:
	var owner: CombatUnit = _owner(Vector2i(10, 10))
	var mirror_enemy: CombatUnit = _enemy("domain_smoking_mirror", Vector2i(14, 10))
	var mirror_summon: CombatUnit = _summon(owner, "Smoking_Mirror", Vector2i(10, 13))
	var member: CombatUnit = _owner(Vector2i(6, 10))
	member.character_data["innate"] = ["Immovable"]
	CombatManager.prepare_unit_for_combat(member)
	for u in [mirror_enemy, mirror_summon, member]:
		if u == null:
			continue
		if not u.has_status("Immovable"):
			_fail("%s does not carry Immovable" % u.unit_name)
		elif _pushed(u, owner):
			_fail("%s was pushed though Immovable" % u.unit_name)
	SpellMeasure._clear_field(grid)
	_done()


## The mirror calls two Smoke Imps at its 2nd and 4th turn starts only.
func _check_spawner_every_two_turns() -> void:
	var owner: CombatUnit = _owner(Vector2i(10, 10))
	var mirror: CombatUnit = _summon(owner, "Smoking_Mirror", Vector2i(12, 10))
	if mirror == null:
		_done()
		return
	var seen: Array[int] = []
	for turn in 4:
		_start_turn(mirror)
		seen.append(_count_owned(mirror, "Smoke_Imp"))
	if seen != [0, 2, 2, 4]:
		_fail("the Smoking Mirror's imps over four turns were %s, wanted [0, 2, 2, 4]" % [seen])
	var enemy_mirror: CombatUnit = _enemy("domain_smoking_mirror", Vector2i(20, 10))
	if enemy_mirror != null:
		_start_turn(enemy_mirror)
		_start_turn(enemy_mirror)
		if _count_owned(enemy_mirror, "Smoke_Imp") != 2:
			_fail("an enemy Smoking Mirror called %d imps by its 2nd turn, wanted 2"
				% _count_owned(enemy_mirror, "Smoke_Imp"))
		elif CombatManager._get_owned_summons(enemy_mirror)[0].team != CombatManager.Team.ENEMY:
			_fail("an enemy mirror's imps fight for the party")
	SpellMeasure._clear_field(grid)
	_done()


## A mudling's blow slows (50%; measure mode lands every chance).
func _check_on_hit_is_a_trigger() -> void:
	var held: Dictionary = SpellMeasure._hold_still(0)
	var target: CombatUnit = _owner(Vector2i(10, 10))
	var mud: CombatUnit = _enemy("domain_mudling", Vector2i(11, 10))
	if mud != null:
		var landed: bool = false
		for i in 6:
			mud.actions_remaining = 2
			var r: Dictionary = CombatManager.attack_unit(mud, target, true)
			if r.get("hit", false):
				landed = true
				break
		if not landed:
			_fail("the mudling never hit, so the check proves nothing")
		elif not target.has_status("Slowed"):
			_fail("a mudling's hit did not slow")
	var owner: CombatUnit = _owner(Vector2i(4, 4))
	var imp: CombatUnit = _summon(owner, "Smoke_Imp", Vector2i(4, 6))
	if imp != null and imp.character_data.get("innate", []).is_empty():
		_fail("a summoned Smoke Imp has no innate statuses (its on_hit Blinded)")
	SpellMeasure._clear_field(grid)
	SpellMeasure._let_go(held)
	_done()


## A pack of the same kind: +3 accuracy and dodge per packmate beyond the
## first, at most +12 (as get_pack_bonus gave).
func _check_pack_bonus_is_an_aura() -> void:
	var want: Dictionary = {2: 0, 3: 3, 5: 9, 8: 12}
	for n in want:
		var pack: Array = []
		for i in n:
			var wolf: CombatUnit = _enemy("animal_gana_runner", Vector2i(10 + i, 10))
			if wolf != null:
				pack.append(wolf)
		if pack.size() != n:
			_fail("a pack of %d was not built" % n)
			break
		var lead: CombatUnit = pack[0]
		var in_pack: Array = [lead.get_dodge(), lead.get_accuracy()]
		for i in range(1, n):
			StatusMeasure.remove_unit(pack[i], grid)
		var alone: Array = [lead.get_dodge(), lead.get_accuracy()]
		if in_pack[0] - alone[0] != want[n] or in_pack[1] - alone[1] != want[n]:
			_fail("a pack of %d gave %+d dodge and %+d accuracy each, wanted %+d"
				% [n, in_pack[0] - alone[0], in_pack[1] - alone[1], want[n]])
		SpellMeasure._clear_field(grid)
	_done()


## A Glass Mine hides; an enemy stepping beside it sets it off: 25 slashing
## and Bleeding within 2, and the mine is spent.
func _check_mine() -> void:
	var held: Dictionary = SpellMeasure._hold_still(0)
	var owner: CombatUnit = _owner(Vector2i(4, 10))
	var mine: CombatUnit = _summon(owner, "Glass_Mine", Vector2i(10, 10))
	if mine == null:
		SpellMeasure._let_go(held)
		_done()
		return
	if not StatusRules.has_flag(mine, "cannot_be_targeted"):
		_fail("a Glass Mine can be targeted")
	var foe: CombatUnit = _enemy("domain_mudling", Vector2i(13, 10))
	if foe != null:
		var hp: int = foe.current_hp
		var from := Vector2i(13, 10)
		CombatManager.combat_grid.move_unit(foe, Vector2i(11, 10))
		CombatManager._check_zoc_reactions(foe, from, Vector2i(11, 10))
		if hp - foe.current_hp <= 0:
			_fail("the mine did not hurt an enemy that stepped beside it")
		if not foe.has_status("Bleeding"):
			_fail("the mine did not make its victim bleed")
		if mine.is_alive():
			_fail("the mine outlived its explosion")
	SpellMeasure._clear_field(grid)
	SpellMeasure._let_go(held)
	_done()


## A dispel and a cleanse leave a creature's nature alone.
func _check_innate_not_dispellable() -> void:
	var mirror: CombatUnit = _enemy("domain_smoking_mirror", Vector2i(10, 10))
	if mirror != null:
		CombatManager._remove_selected_statuses(mirror, {"tag": "magical"})
		CombatManager._cleanse_status_effects(mirror, 99)
		if not mirror.has_status("Immovable"):
			_fail("a dispel took the mirror's Immovable")
	SpellMeasure._clear_field(grid)
	_done()


## A Guiding Light heals the allies beside it by 3 at its turn.
func _check_heal_allies_template() -> void:
	var owner: CombatUnit = _owner(Vector2i(10, 10))
	owner.current_hp = 5
	var light: CombatUnit = _summon(owner, "Guiding_Light", Vector2i(11, 10))
	if light != null:
		CombatManager._process_auras(light)
		if owner.current_hp != 8:
			_fail("a Guiding Light healed its owner to %d HP, wanted 8" % owner.current_hp)
	SpellMeasure._clear_field(grid)
	_done()


## Task 2: each ground effect does exactly what its old table said, at the
## tile's own value (here each hazard's default): damage, status, chance
## (measure mode lands it), and who is spared.
func _check_terrain_hazards() -> void:
	var held: Dictionary = SpellMeasure._hold_still(0)
	var T = CombatGrid.TerrainEffect
	# effect -> [value, hp change, statuses wanted]
	var want: Dictionary = {
		T.FIRE: [5, -5, ["Burning"]], T.POISON: [3, -3, ["Poisoned"]], T.ACID: [4, -4, []],
		T.CURSED: [2, -2, ["Cursed"]], T.BLESSED: [3, 3, []], T.ICE: [0, 0, ["Slowed"]],
		T.WET: [0, 0, ["Slowed", "Soaked"]], T.STORMY: [3, -3, ["Stunned"]], T.VOID: [5, -5, []],
		T.SMOKE: [0, 0, []],
	}
	var at := Vector2i(12, 12)
	for effect in want:
		var u: CombatUnit = _owner(at)
		u.current_hp = 50
		grid.add_terrain_effect(at, effect, 3, int(want[effect][0]))
		CombatManager._process_terrain_effects(u)
		var name: String = str(CombatGrid.TERRAIN_HAZARDS[effect]["name"])
		if u.current_hp - 50 != int(want[effect][1]):
			_fail("%s changed HP by %d, wanted %d" % [name, u.current_hp - 50, want[effect][1]])
		for st in want[effect][2]:
			if not u.has_status(st):
				_fail("%s did not give %s" % [name, st])
		# A second turn there gives no second copy of its status.
		CombatManager._process_terrain_effects(u)
		for st in want[effect][2]:
			var copies: int = 0
			for e in u.status_effects:
				if str(e.get("status", "")) == st:
					copies += int(e.get("stacks", 1))
			if copies > 1:
				_fail("%s stacked %s on a second turn" % [name, st])
		SpellMeasure._clear_field(grid)
	# A flyer is spared everything; a levitator only harm; Frozen keeps ice's Slowed off.
	var flyer: CombatUnit = _owner(at)
	CombatManager._apply_status_effect(flyer, "Flying", 9, 0, flyer)
	flyer.current_hp = 50
	grid.add_terrain_effect(at, T.FIRE, 3, 5)
	CombatManager._process_terrain_effects(flyer)
	if flyer.current_hp != 50 or flyer.has_status("Burning"):
		_fail("fire reached a flyer")
	SpellMeasure._clear_field(grid)
	var floater: CombatUnit = _owner(at)
	CombatManager._apply_status_effect(floater, "Levitating", 9, 0, floater)
	floater.current_hp = 50
	grid.add_terrain_effect(at, T.BLESSED, 3, 3)
	CombatManager._process_terrain_effects(floater)
	if floater.current_hp != 53:
		_fail("blessed ground did not heal a levitator (HP %d)" % floater.current_hp)
	SpellMeasure._clear_field(grid)
	var frozen: CombatUnit = _owner(at)
	CombatManager._apply_status_effect(frozen, "Frozen", 2, 0, null)
	grid.add_terrain_effect(at, T.ICE, 3, 0)
	CombatManager._process_terrain_effects(frozen)
	if frozen.has_status("Slowed"):
		_fail("ice slowed a Frozen unit")
	SpellMeasure._clear_field(grid)
	# The hazards are data now: terrain.json holds an effect list for each.
	if CombatGrid.hazard_effects(T.FIRE).is_empty():
		_fail("terrain.json has no effect list for fire")
	SpellMeasure._let_go(held)
	_done()


## A hit with the attacker's blow until one lands (measure mode decides).
func _land_blow(attacker: CombatUnit, defender: CombatUnit) -> Dictionary:
	for i in 8:
		attacker.actions_remaining = 2
		var r: Dictionary = CombatManager.attack_unit(attacker, defender, true)
		if r.get("hit", false):
			return r
	return {}


## Task 3: a propagation hold narrowed to attacks reaches weapon blows: a
## chain jumps on, a pierce passes through (only with the weapon it names), a
## cleave hits beside the target; a spell's hold does not reach a blow.
func _check_attack_propagation() -> void:
	var held: Dictionary = SpellMeasure._hold_still(0)
	var cases: Array = [
		# [value, amount, applies_to, unit that should be hit (role), label]
		["propagation.chain.count", 1, {"attack": true}, "any", "a chain"],
		["propagation.pierce.count", 1, {"weapon_type": "@mine"}, "behind", "a pierce"],
		["propagation.cleave.count", 2, {"attack": true}, "beside", "a cleave"],
	]
	for c in cases:
		for narrowed in [true, false]:
			var att: CombatUnit = _owner(Vector2i(10, 10))
			var foe: CombatUnit = _enemy("domain_mudling", Vector2i(11, 10))
			var units: Dictionary = {
				"far": _enemy("domain_mudling", Vector2i(13, 11)),
				"behind": _enemy("domain_mudling", Vector2i(12, 10)),
				"beside": _enemy("domain_mudling", Vector2i(11, 11)),
			}
			if foe == null:
				break
			var at: Dictionary = (c[2] as Dictionary).duplicate()
			if at.get("weapon_type", "") == "@mine":
				at["weapon_type"] = str(att.get_equipped_weapon().get("type", "unarmed")) if narrowed else "spear_of_nobody"
			elif not narrowed:
				at = {"school": "fire"}
			ValuePaths.add_hold(att, c[0], "fortify", float(c[1]), "test:prop", at)
			var watched: Array = units.values() if c[3] == "any" else [units[c[3]]]
			var hp: int = 0
			for w in watched:
				hp += w.current_hp
			var landed: bool = not _land_blow(att, foe).is_empty()
			var now: int = 0
			for w in watched:
				now += w.current_hp
			if not landed:
				_fail("no blow landed, so the %s check proves nothing" % c[4])
			elif narrowed and now >= hp:
				_fail("%s held for attacks did not reach the %s unit" % [c[4], c[3]])
			elif not narrowed and now < hp:
				_fail("%s held for something else reached a weapon blow" % c[4])
			SpellMeasure._clear_field(grid)
	SpellMeasure._let_go(held)
	_done()
