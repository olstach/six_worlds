extends RefCounted
## The before-snapshot for the normalization loose ends (plan
## docs/superpowers/plans/2026-12-07-normalization-loose-ends.md, Task 1).
##
## What today's code makes of the things that stage changes, so each later
## task can compare against it: every summon's numbers for a reference
## caster, every encounter's tier and how its budget is shared, the roll DC of
## every event roll word, and the save DC shift of every save tier.
## Loaded with preload() by tools/verify_loose_ends.gd (no class_name).

## The reference caster: SpellMeasure's "normal" caster with Summoning 5.
const SpellMeasure = preload("res://tools/spell_measure.gd")
const StatusMeasure = preload("res://tools/status_measure.gd")

const SUMMONING_LEVEL: int = 5


## Per summon template: what a spawn makes for the reference caster, cast by
## the first spell that summons it (its level and the cast's spell bonus), or
## with no spell (level 0, bonus 0) for a template only statuses, zones or
## raising reach. Since Task 3 a summon is built at a level (1 for those) and
## its natural weapon rolls, so `damage` is the mean of 30 seeded blows.
static func summons(host: Node, grid: CombatGrid) -> Dictionary:
	var by_template: Dictionary = _summoning_spells()
	var out: Dictionary = {}
	var caster := _caster(host, grid)
	var templates: Dictionary = CombatManager._summon_templates
	var ids: Array = templates.keys()
	ids.sort()
	for id in ids:
		if str(id).begins_with("_"):
			continue
		var spell_id: String = str(by_template.get(id, ""))
		var spell: Dictionary = CombatManager.get_spell(spell_id) if spell_id != "" else {}
		var bonus: int = CombatManager._calculate_spell_bonus(caster, spell) if not spell.is_empty() else 0
		var level: int = int(spell.get("level", 0))
		out[str(id)] = _spawn_row(caster, str(id), maxi(1, level), bonus, grid)
		out[str(id)].merge({"spell": spell_id, "level": level, "bonus": bonus}, true)
	_remove(caster, grid)
	return out


## One template spawned for `caster`: its numbers, or {"failed": reason}.
static func _spawn_row(caster: CombatUnit, id: String, level: int, bonus: int, grid: CombatGrid) -> Dictionary:
	var made: Dictionary = CombatManager._spawn_summoned_unit(caster, id, Vector2i(12, 10), level, bonus)
	if not made.get("success", false):
		return {"failed": str(made.get("reason", "?"))}
	var u: CombatUnit = made["unit"]
	seed(1)
	var total: int = 0
	for i in 30:
		total += u.get_attack_damage()
	var row: Dictionary = {"max_hp": u.max_hp, "damage": int(round(total / 30.0)), "armor": u.get_armor(),
		"dodge": u.get_dodge(), "accuracy": u.get_accuracy(), "initiative": u.get_initiative(),
		"movement": u.get_movement(), "max_mana": u.max_mana, "actions": u.max_actions}
	_remove(u, grid)
	return row


## Task 3's calibration: for each spell level, the summons.level_base that
## brings that level's summons (objects aside) nearest their baseline HP and
## damage on average — least squares on the two relative errors. Prints the
## table; the numbers go into encounter_budgets.json by hand.
static func fit_level_base(host: Node, grid: CombatGrid, baseline: Dictionary) -> void:
	var was: Dictionary = baseline.get("summons", {})
	var templates: Dictionary = CombatManager._summon_templates
	var caster := _caster(host, grid)
	var bases: Array = EnemySystem.budgets["summons"]["level_base"]
	var fitted: Array = [0]
	for lv in range(1, 10):
		var ids: Array = []
		for id in was:
			if int(was[id].get("level", 0)) == lv and templates.has(id) \
					and str(templates[id].get("ai_template", "")) != "inert":
				ids.append(id)
		if ids.is_empty():
			fitted.append(int(bases[lv]))
			continue
		var hp0: float = 0.0
		var dmg0: float = 0.0
		for id in ids:
			hp0 += float(was[id].max_hp)
			dmg0 += float(was[id].damage)
		hp0 /= ids.size()
		dmg0 /= ids.size()
		var best_b: float = 0.0
		var best_err: float = INF
		var best_means: Array = []
		var b: float = 20.0
		while b < 20000.0:
			bases[lv] = b
			var hp: float = 0.0
			var dmg: float = 0.0
			for id in ids:
				var row: Dictionary = _spawn_row(caster, id, lv, int(was[id].bonus), grid)
				hp += float(row.get("max_hp", 0))
				dmg += float(row.get("damage", 0))
			hp /= ids.size()
			dmg /= ids.size()
			var e: float = pow(hp / hp0 - 1.0, 2) + pow(dmg / dmg0 - 1.0, 2)
			if e < best_err:
				best_err = e
				best_b = b
				best_means = [hp, dmg]
			b *= 1.08
		bases[lv] = int(round(best_b))
		fitted.append(int(round(best_b)))
		print("  level %d (%d summons): base %d -> mean HP %.0f (was %.0f), damage %.0f (was %.0f)"
			% [lv, ids.size(), int(round(best_b)), best_means[0], hp0, best_means[1], dmg0])
	print("  level_base: %s" % str(fitted))
	_remove(caster, grid)


## Per encounter: its tier (as today's code derives it), that tier's budget
## multiplier, and the shares a fixed or grouped encounter splits its budget
## by (a rolled role encounter's shares come from the party roll, not data).
static func encounters() -> Dictionary:
	var out: Dictionary = {}
	var tier_mults: Dictionary = EnemySystem.budgets.get("tier_multipliers", {})
	var ids: Array = EnemySystem.encounters.keys()
	ids.sort()
	for id in ids:
		var t: Dictionary = EnemySystem.encounters[id]
		var tier: String = EnemySystem.resolve_encounter_tier(t)
		var shares: Array = []
		if t.get("fixed", false):
			for entry in t.get("enemies", []):
				var a_tier: String = str(EnemySystem.archetypes.get(str(entry.get("archetype", "")), {}).get("tier", "devil"))
				shares.append({"archetype": str(entry.get("archetype", "")), "count": int(entry.get("count", 1)),
					"share": maxi(1, EnemySystem.TIER_ORDER.find(a_tier) + 1)})
		elif t.has("groups"):
			for group in t.get("groups", []):
				shares.append({"group_tier": str(group.get("tier", "devil")),
					"share": maxi(1, EnemySystem.TIER_ORDER.find(str(group.get("tier", "devil"))) + 1)})
		out[str(id)] = {"tier": tier, "tier_mult": float(tier_mults.get(tier, 1.0)), "shares": shares}
	return out


## The fight difficulty words and their multipliers as today's table has them.
static func fight_words() -> Dictionary:
	var out: Dictionary = {}
	var table: Dictionary = EnemySystem.budgets.get("difficulty", {})
	for word in table:
		if not str(word).begins_with("_"):
			out[str(word)] = table[word].duplicate(true)
	return out


## The roll DC of each event roll word at a best party value of 10.
static func rolls() -> Dictionary:
	var out: Dictionary = {}
	for word in EventManager.DC_TIER_MODIFIERS:
		out[str(word)] = EventManager._resolve_roll_dc(str(word), 10)
	return out


## The save DC shift of each save tier.
static func save_shifts() -> Dictionary:
	return SaveSystem.TIERS.duplicate()


## template id -> the first spell (by id order) whose effects summon it.
static func _summoning_spells() -> Dictionary:
	var out: Dictionary = {}
	var ids: Array = CombatManager.get_all_spell_ids()
	ids.sort()
	for sid in ids:
		for e in SpellInfo.effects_of(CombatManager.get_spell(str(sid))):
			if str(e.get("op", "")) == "summon" and e.has("as") and not out.has(str(e["as"])):
				out[str(e["as"])] = str(sid)
	return out


static func _caster(host: Node, grid: CombatGrid) -> CombatUnit:
	var u := CombatUnit.new()
	u.unit_name = "RefSummoner"
	u.team = CombatManager.Team.PLAYER
	u.character_data = SpellMeasure.caster_sheet({"caster": "normal", "skill": "summoning",
		"level": SUMMONING_LEVEL})
	host.add_child(u)
	u.init_from_character(u.character_data, CombatManager.Team.PLAYER)
	StatusMeasure._place(u, grid, Vector2i(10, 10))
	CombatManager.all_units.append(u)
	return u


static func _remove(u: CombatUnit, grid: CombatGrid) -> void:
	grid.remove_unit(u)
	CombatManager.all_units.erase(u)
	CombatManager.turn_order.erase(u)
	u.queue_free()
