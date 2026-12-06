extends RefCounted
## Measures what using each active perk does, for the technique baseline
## (tools/fixtures/technique_baseline.json, written once before perk
## normalization P2 turned `combat_data` into `technique`). Loaded with
## preload(); no class_name, as it is a test tool.
##
## A reference unit (SpellMeasure's caster on its standard field) owns the
## perk, its skill at the perk's level, a weapon of that skill's type and
## full pools, and uses it once, aimed at the first legal tile of: the
## enemy, the ally, the corpse, the empty ground tile, itself, else any.
## Recorded: success, each role's HP/mana/stamina change, statuses and move,
## terrain tiles laid, units added, the user's actions left and cooldown.

const SpellMeasure = preload("res://tools/spell_measure.gd")
const PerkMeasure = preload("res://tools/perk_measure.gd")
const SEED: int = 20261206
const ROLES: Array[String] = ["caster", "enemy", "enemy_2", "enemy_3", "ally", "corpse"]


## Every perk that is used in a fight: an old `combat_data` or a `technique`.
static func technique_ids() -> Array[String]:
	var out: Array[String] = []
	for id in PerkMeasure.perk_ids():
		var p: Dictionary = PerkSystem.get_perk_data(id)
		if p.has("combat_data") or p.has("technique"):
			out.append(id)
	return out


## The tiles `user` may aim the perk at, by whichever shape it has.
static func targets(user: CombatUnit, perk_id: String) -> Array:
	var p: Dictionary = PerkSystem.get_perk_data(perk_id)
	if p.has("technique"):
		return CombatManager.technique_targets(user, perk_id)
	return CombatManager.get_active_skill_targets(user, p.get("combat_data", {}))


## Use the perk, by whichever shape it has.
static func use(user: CombatUnit, perk_id: String, pos: Vector2i) -> Dictionary:
	var p: Dictionary = PerkSystem.get_perk_data(perk_id)
	if p.has("technique"):
		return CombatManager.use_technique(user, perk_id, pos)
	var skill_data: Dictionary = p.duplicate(true)
	skill_data["id"] = perk_id
	return CombatManager.use_active_skill(user, skill_data, pos)


static func measure(host: Node, grid: CombatGrid, perk_id: String) -> Dictionary:
	var saved: Dictionary = SpellMeasure._hold_still(0)
	SpellMeasure._clear_field(grid)
	var roles: Dictionary = SpellMeasure._build_field(host, grid,
		{"caster": "normal", "skill": "", "level": 1, "aim": "enemy", "layout": "standard"},
		SpellMeasure.STANDARD_LAYOUT)
	var u: CombatUnit = roles["caster"]
	var preloaded: Array = []
	for role in ROLES:
		if roles.has(role) and is_instance_valid(roles[role]):
			preloaded.append_array((roles[role] as CombatUnit).status_effects.duplicate())
	PerkMeasure._outfit(u, PerkMeasure.skills_for(perk_id), perk_id)
	for role in ROLES:
		if not roles.has(role) or not is_instance_valid(roles[role]):
			continue
		var x: CombatUnit = roles[role]
		for e in x.status_effects.duplicate():
			if e in preloaded:
				CombatManager._end_status(x, e, "removed")
		if role != "corpse":
			x.max_hp = 1000
			x.current_hp = 500
	u.max_mana = maxi(u.max_mana, 100)
	u.current_mana = u.max_mana
	u.current_stamina = 100
	seed(SEED)
	var before: Dictionary = {}
	for role in ROLES:
		if roles.has(role) and is_instance_valid(roles[role]):
			var x: CombatUnit = roles[role]
			before[role] = [x.current_hp, x.current_mana, x.current_stamina, x.grid_position, stats(x)]
	var units0: int = CombatManager.all_units.size()
	var tiles0: int = _terrain_tiles(grid)
	CombatManager.turn_order = [u]
	CombatManager.current_unit_index = 0
	u.actions_remaining = 2
	var legal: Array = targets(u, perk_id)
	var aim: Vector2i = u.grid_position
	var picked: bool = false
	for role in ["enemy", "ally", "corpse", "ground", "caster"]:
		var at: Vector2i = SpellMeasure.STANDARD_LAYOUT[role]
		if at in legal:
			aim = at
			picked = true
			break
	if not picked and not legal.is_empty():
		aim = legal[0]
	var r: Dictionary = use(u, perk_id, aim)
	var out: Dictionary = {"success": bool(r.get("success", false)),
		"aim": str(aim - u.grid_position) if before.has("caster") else str(aim),
		"actions_left": u.actions_remaining,
		"cooldown": int(u.skill_cooldowns.get(perk_id, 0)) if "skill_cooldowns" in u else 0,
		"units_added": CombatManager.all_units.size() - units0,
		"terrain_tiles": _terrain_tiles(grid) - tiles0}
	for role in before:
		var x: CombatUnit = roles[role]
		if not is_instance_valid(x):
			out[role + ".gone"] = true
			continue
		out[role + ".hp"] = x.current_hp - int(before[role][0])
		out[role + ".mana"] = x.current_mana - int(before[role][1])
		out[role + ".stamina"] = x.current_stamina - int(before[role][2])
		out[role + ".moved"] = str(x.grid_position - before[role][3])
		var now: Dictionary = stats(x)
		for stat in now:
			var gained: float = float(now[stat]) - float(before[role][4].get(stat, 0))
			if absf(gained) > 0.001:
				out[role + "." + stat] = snappedf(gained, 0.01)
		out[role + ".statuses"] = SpellMeasure.status_list(x.status_effects).map(func(s): return str(s[0])) \
			.filter(func(n): return not n.contains(":"))
	SpellMeasure._clear_field(grid)
	SpellMeasure._let_go(saved)
	return out


## What a buff or a debuff changes, read the way the fight reads it: the
## getters (which count both the old stat modifiers and status holds), the
## damage bonus and the save bonus in roll points.
static func stats(u: CombatUnit) -> Dictionary:
	return {
		"armor": u.get_armor(), "accuracy": u.get_accuracy(), "dodge": u.get_dodge(),
		"initiative": u.get_initiative(), "movement": u.get_movement(),
		"crit": u.get_crit_chance(), "spellpower": u.get_spellpower(),
		# The flat bonus on a blow (the old stat modifier, a hold's fortify):
		# the blow itself rolls dice.
		"damage": u._get_stat_modifier_bonus("damage") + ValuePaths.flat_sum(u, "stat.damage"),
		"save": SaveSystem._bonus_for(u, "constitution") + ValuePaths.apply_to(u, "stat.roll_bonus", 0.0),
	}


static func _terrain_tiles(grid: CombatGrid) -> int:
	var n: int = 0
	for x in range(10, 32):
		for y in range(6, 24):
			var fx = grid.get_terrain_effect(Vector2i(x, y))
			if fx is Dictionary and int(fx.get("effect", 0)) != 0:
				n += 1
	return n
