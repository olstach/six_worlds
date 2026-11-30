extends RefCounted
## Measures what one item does, as a "trace", for the stage 4 item baseline
## (tools/fixtures/item_baseline.json, written once before stage 4 moved items
## onto the effect language, and compared by verify_items.gd ever after).
## Loaded with preload(); no class_name, as it is a test tool. It borrows
## SpellMeasure's scratch field, its held dice and its comparison.
##
## Three kinds of item are measured:
##   use    a consumable (potion, herb, medicine, bomb, oil, charm) is used
##          from the inventory through CombatManager.use_combat_item. An oil is
##          then put to work with two blows at the first enemy; a charm with a
##          cast of the cheapest single-target spell of its school.
##   wear   a piece of equipment with something it DOES (a passive, granted
##          status, aura, proc ...) is worn by the reference caster. The
##          caster is built through init_from_character, as in play; then the
##          first enemy strikes it once and it strikes back once.
##   a synthetic item: the shape ItemSystem's generation writes for a weapon
##          trait or a talisman perk, registered as a runtime item, worn as
##          above. Its chances are 100, so no die decides the trace.
##
## The trace, per reference unit: hp_delta, mana_delta, statuses afterwards
## (anonymous statuses, whose names hold a ":", left out: they are the shape,
## not the effect), and its stats as the getters read them. Plus the use's
## `success`.

const SpellMeasure = preload("res://tools/spell_measure.gd")

const SEED: int = 20261130
const CASTERS: Array[String] = ["normal", "strong"]

## Item types used from the inventory.
const USE_TYPES: Array[String] = ["potion", "herb", "medicine", "bomb", "oil", "charm"]
## Fields that make a piece of equipment DO something (not just stats).
## (Stage 4 Task 6 moved them onto the effect fields; the same items carry them.)
const WEAR_FIELDS: Array[String] = ["while_equipped", "flags", "triggers", "periodic",
	"grants_statuses", "aura"]

## The proc keys generation stores in a weapon's `passive`, and the
## resistance-ish keys of an armor trait.
const SYNTHETIC_WEAPON_KEYS: Array[String] = ["poison_chance", "bleed_chance", "stun_chance",
	"burn_chance", "freeze_chance", "silence_chance", "dispel_chance", "lifesteal", "manasteal"]
const SYNTHETIC_PREFIX: String = "synthetic:"

## The stats read from every unit, through the same getters combat uses.
const GETTERS: Array[String] = ["get_initiative", "get_dodge", "get_armor", "get_accuracy",
	"get_spellpower", "get_movement"]
## Statuses tried on the wearer after the exchange (talisman immunities).
const PROBE_STATUSES: Array[String] = ["Poisoned", "Bleeding", "Feared", "Charmed", "Stunned", "Confused"]

## Resistances read from the wearer.
const RESISTS: Array[String] = ["physical", "fire", "ice", "lightning", "poison", "space",
	"white", "black"]


## Every item key the baseline holds: consumables, equipment that does
## something, and the synthetic generated shapes.
static func item_keys() -> Array[String]:
	var out: Array[String] = []
	for id in ItemSystem.get_all_item_ids():
		if ItemSystem.is_runtime_item(id):
			continue   # a test's or a save's generated item, not the database
		var item: Dictionary = ItemSystem.get_item(id)
		if str(item.get("type", "")) in USE_TYPES:
			out.append(id)
			continue
		for f in WEAR_FIELDS:
			if item.has(f) and not (item[f] is Dictionary and item[f].is_empty()) \
					and str(item[f]) != "":
				out.append(id)
				break
	for key in SYNTHETIC_WEAPON_KEYS:
		out.append(SYNTHETIC_PREFIX + "weapon:" + key)
	out.append(SYNTHETIC_PREFIX + "weapon:elemental_damage")
	if ItemSystem._talisman_tables.is_empty():
		ItemSystem._load_talisman_tables()
	for perk in ItemSystem._talisman_tables.get("perks", []):
		out.append(SYNTHETIC_PREFIX + "talisman:" + str(perk.get("id", "")))
	out.sort()
	return out


## The old-shape item a synthetic key stands for, as generation writes it.
static func synthetic_item(key: String) -> Dictionary:
	var rest: String = key.trim_prefix(SYNTHETIC_PREFIX)
	if rest.begins_with("weapon:"):
		var what: String = rest.trim_prefix("weapon:")
		var passive: Dictionary = {}
		if what == "elemental_damage":
			passive["elemental_damage"] = {"space": 3}
		elif what in ["lifesteal", "manasteal"]:
			passive[what] = 20
		else:
			passive[what] = 100
		return {"name": "Measured blade", "type": "sword", "slot": "weapon_main",
			"two_handed": false, "weapon_class": "Straight sword", "element": "space",
			"requirements": {}, "stats": {"damage": 10, "accuracy": 50}, "abilities": [],
			"rarity": "common", "weight": 1, "value": 1, "description": "",
			"passive": passive}
	var perk: String = rest.trim_prefix("talisman:")
	return {"name": "Measured talisman", "type": "talisman", "slot": "trinket1",
		"two_handed": false, "element": "space", "requirements": {}, "stats": {},
		"abilities": [], "rarity": "common", "weight": 1, "value": 1, "description": "",
		"passive": {"perk": perk}}


## Measure one item for one reference caster.
static func measure(host: Node, grid: CombatGrid, key: String, caster_kind: String) -> Dictionary:
	var saved: Dictionary = SpellMeasure._hold_still(0)
	SpellMeasure._clear_field(grid)
	var item_id: String = key
	if key.begins_with(SYNTHETIC_PREFIX):
		item_id = ItemSystem.register_runtime_item(synthetic_item(key))
	var item: Dictionary = ItemSystem.get_item(item_id)
	var setup: Dictionary = {"caster": caster_kind, "skill": "", "level": 1,
		"aim": "enemy", "layout": "standard"}
	var school_spell: String = ""
	if str(item.get("type", "")) == "charm":
		school_spell = _charm_spell(item)
		var spell: Dictionary = CombatManager.get_spell(school_spell)
		setup = SpellMeasure.setup_for(spell, caster_kind)
	var roles: Dictionary = SpellMeasure._build_field(host, grid, setup, SpellMeasure.STANDARD_LAYOUT)
	var caster: CombatUnit = roles["caster"]
	var enemy: CombatUnit = roles["enemy"]
	var trace: Dictionary = {}

	seed(SEED)
	if str(item.get("type", "")) in USE_TYPES:
		var before: Dictionary = _snapshot(roles)
		ItemSystem.add_to_inventory(item_id, 1, true)
		var at: Vector2i = _aim(item, roles)
		var result: Dictionary = CombatManager.use_combat_item(caster, item_id, at)
		trace["success"] = bool(result.get("success", false))
		if str(item.get("type", "")) == "oil":
			for i in 2:
				_strike(caster, enemy)
		elif school_spell != "":
			caster.actions_remaining = 2
			CombatManager.turn_order = [caster]
			CombatManager.current_unit_index = 0
			var cast: Dictionary = CombatManager.cast_spell(caster, school_spell, enemy.grid_position)
			trace["cast_success"] = bool(cast.get("success", false))
		while ItemSystem.get_inventory_count(item_id) > 0:
			ItemSystem.remove_from_inventory(item_id, 1)
		trace["units"] = _deltas(roles, before)
	else:
		_wear(caster, item_id, item)
		var before: Dictionary = _snapshot(roles)
		trace["worn"] = _resists(caster)
		_strike(enemy, caster)
		_strike(caster, enemy)
		# What the wearer shrugs off: an immunity or a resistance shows here.
		CombatManager._remove_status_by_name(caster, "Poisoned")   # the field's preload
		for status in PROBE_STATUSES:
			CombatManager._apply_status_effect(caster, status, 2, 0, enemy)
		trace["units"] = _deltas(roles, before)

	SpellMeasure._clear_field(grid)
	if key.begins_with(SYNTHETIC_PREFIX):
		ItemSystem.remove_runtime_item(item_id)
	SpellMeasure._let_go(saved)
	return trace


## The cheapest single-target enemy spell of a charm's school, by level then id.
static func _charm_spell(item: Dictionary) -> String:
	var school: String = ItemInfo.charm_school(item) if item.has("status") \
		else str(item.get("effect", {}).get("school", "")).to_lower()
	var best: String = ""
	var best_level: int = 99
	var ids: Array = CombatManager.get_all_spell_ids()
	ids.sort()
	for id in ids:
		var spell: Dictionary = CombatManager.get_spell(id)
		var schools: Array = spell.get("schools", []).map(func(s): return str(s).to_lower())
		if schools.is_empty() or schools[0] != school:
			continue
		if str(spell.get("targeting", "")) != "single" \
				or str(spell.get("target", {}).get("eligible", "")) != "enemy":
			continue
		if int(spell.get("level", 1)) < best_level:
			best_level = int(spell.get("level", 1))
			best = str(id)
	return best


## Where a consumable is aimed: its own targeting, else self (a bomb: the enemy).
static func _aim(item: Dictionary, roles: Dictionary) -> Vector2i:
	var targeting: String = str(item.get("targeting", item.get("effect", {}).get("targeting", "self")))
	if str(item.get("type", "")) == "bomb":
		return roles["enemy"].grid_position
	if targeting in ["ally", "single_ally"]:
		return roles["ally"].grid_position
	return roles["caster"].grid_position


## Put the item on the caster, rebuild it from its sheet as play does, and
## run whatever a fight's start does for a unit (the worn containers of stage
## 4 Task 6, once they exist).
static func _wear(caster: CombatUnit, item_id: String, item: Dictionary) -> void:
	var c: Dictionary = caster.character_data
	# Through ItemSystem's own setter: a weapon goes in the active weapon set.
	ItemSystem._set_equipped_item(c, str(item.get("slot", "trinket1")), item_id)
	CharacterSystem.update_derived_stats(c)
	var hp: int = caster.current_hp
	var max_mana: int = caster.max_mana
	var mana: int = caster.current_mana
	caster.init_from_character(c, CombatManager.Team.PLAYER)
	SpellMeasure._set_pools(caster, hp, max_mana, mana)
	if CombatManager.has_method("prepare_unit_for_combat"):
		CombatManager.call("prepare_unit_for_combat", caster)


## One blow from `attacker` at `defender`, as its turn.
static func _strike(attacker: CombatUnit, defender: CombatUnit) -> void:
	attacker.actions_remaining = 2
	CombatManager.turn_order = [attacker]
	CombatManager.current_unit_index = 0
	CombatManager.attack_unit(attacker, defender)


static func _snapshot(roles: Dictionary) -> Dictionary:
	var snap: Dictionary = {}
	for role in SpellMeasure.ROLES:
		var u: CombatUnit = roles[role]
		snap[role] = {"hp": u.current_hp, "mana": u.current_mana}
	return snap


static func _deltas(roles: Dictionary, before: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for role in SpellMeasure.ROLES:
		var u: CombatUnit = roles[role]
		var stats: Dictionary = {}
		for getter in GETTERS:
			if u.has_method(getter):
				stats[getter] = float(u.call(getter))
		var statuses: Array = SpellMeasure.status_list(u.status_effects).filter(
			func(s): return not str(s[0]).contains(":"))
		out[role] = {"hp_delta": float(u.current_hp - int(before[role].hp)),
			"mana_delta": float(u.current_mana - int(before[role].mana)),
			"statuses": statuses, "stats": stats}
	return out


static func _resists(u: CombatUnit) -> Dictionary:
	var out: Dictionary = {}
	for t in RESISTS:
		out[t] = float(u.get_resistance(t))
	return out
