class_name ItemInfo
extends RefCounted
## Questions about an item, answered from its effect-language fields (stage 4):
## a consumable is `targeting` + `effects`; a bomb adds `area` and `range`; a
## lasting effect is the item's inline `status`, registered as "item:<id>".
## Everything that reads an item's effects asks here, so the shape is read in
## one place (as SpellInfo does for spells).


## The item's effects, or [] when it has none.
static func effects_of(item: Dictionary) -> Array:
	var effects = item.get("effects", [])
	return effects if typeof(effects) == TYPE_ARRAY else []


## Who a consumable is used on: "self" (the default), "ally", "enemy" (a
## bomb's blast catches only the thrower's foes) or "ground" (it catches
## everyone, as a smoke bomb does).
static func targeting_of(item: Dictionary) -> String:
	return str(item.get("targeting", "self"))


## The HP a consumable heals before any skill scales it; "full" counts as
## 1000, more than anyone has. 0 if it heals nothing.
static func heal_of(item: Dictionary) -> int:
	var total: int = 0
	for e in effects_of(item):
		if str(e.get("op", "")) != "heal":
			continue
		var amount = e.get("amount", 0)
		total += 1000 if str(amount) == "full" else int(amount)
	return total


## How much of `resource` ("mana", "stamina") a consumable restores.
static func restores(item: Dictionary, resource: String) -> int:
	var total: int = 0
	for e in effects_of(item):
		if str(e.get("op", "")) == "modify" and str(e.get("mode", "")) == "restore" \
				and str(e.get("value", "")) == "resource." + resource:
			total += int(e.get("amount", 0))
	return total


static func is_bomb(item: Dictionary) -> bool:
	return str(item.get("type", "")) == "bomb"


## How far a thrown item reaches, and how wide its blast is.
static func range_of(item: Dictionary) -> int:
	return int(item.get("range", 4))


static func radius_of(item: Dictionary) -> int:
	return int(item.get("area", {}).get("size", 1))


## The damage type of an item's first damage effect, or "" when it deals none.
static func damage_type_of(item: Dictionary) -> String:
	for e in effects_of(item):
		if str(e.get("op", "")) == "damage":
			return str(e.get("type", ""))
	return ""


## `effects` with every numeric amount of a heal, damage or resource restore
## multiplied by `mult` and rounded down: how a skill (Alchemy) strengthens
## what an item does without the data having to know about it.
static func scaled(effects: Array, mult: float) -> Array:
	var out: Array = []
	for e in effects:
		var copy: Dictionary = (e as Dictionary).duplicate(true)
		var op: String = str(copy.get("op", ""))
		var amount = copy.get("amount", null)
		var scales: bool = op in ["heal", "damage"] or (op == "modify" and str(copy.get("mode", "")) == "restore")
		if scales and typeof(amount) in [TYPE_INT, TYPE_FLOAT]:
			copy["amount"] = int(float(amount) * mult)
		out.append(copy)
	return out


## The school a charm serves: the `applies_to` school of its status's holds
## (lower case), or "" if it narrows to none.
static func charm_school(item: Dictionary) -> String:
	for e in item.get("status", {}).get("while_active", []):
		var school: String = str(e.get("applies_to", {}).get("school", ""))
		if school != "":
			return school
	return ""


## Register the item's inline `status` as "item:<id>" (once is enough; again
## replaces it with the same definition). Called before its effects resolve.
static func ensure_status(item_id: String, item: Dictionary) -> void:
	if item.has("status") and typeof(item["status"]) == TYPE_DICTIONARY:
		var id: String = "item:" + item_id
		if CombatManager.get_status_definition(id).is_empty():
			CombatManager.register_anonymous_status(id, item["status"])


# ── Worn equipment (stage 4 Task 6) ──────────────────────────────────────────

## The proc keys generation writes in a weapon's `passive`, and the status each
## applies (3 turns, as they always did).
const PROC_STATUSES: Dictionary = {
	"poison_chance": "Poisoned", "bleed_chance": "Bleeding", "stun_chance": "Stunned",
	"burn_chance": "Burning", "freeze_chance": "Chilled", "silence_chance": "Silenced",
}


## Every [slot, item_id] the character wears, as calculate_equipment_stats
## counts them: the body slots (a mirrored glove pair once) and the active
## weapon set's main and off hand.
static func equipped(character: Dictionary) -> Array:
	var out: Array = []
	var equipment: Dictionary = character.get("equipment", {})
	var slots: Array = BodySystem.get_equipment_slots(character) if BodySystem else [
		"head", "chest", "hand_l", "hand_r", "legs", "feet",
		"ring1", "ring2", "amulet", "trinket1", "trinket2"]
	for slot in slots:
		var id: String = str(equipment.get(slot, ""))
		if id == "":
			continue
		if slot in ItemSystem.GLOVE_MIRROR_OF and equipment.get(ItemSystem.GLOVE_MIRROR_OF[slot], "") == id:
			continue
		out.append([str(slot), id])
	var weapon_set: Dictionary = equipment.get("weapon_set_%d" % int(character.get("active_weapon_set", 1)), {})
	for hand in ["main", "off"]:
		var id: String = str(weapon_set.get(hand, ""))
		if id != "":
			out.append(["weapon_" + hand, id])
	return out


## Is a resistance one the character sheet counts (a damage type, a damage
## group, an affliction), rather than a chance to shrug off a status, which is
## held in the fight?
static func is_sheet_resist(name: String) -> bool:
	return DamageType.exists(name) or name in EffectVocab.RESIST_GROUPS \
		or name in Resistance.AFFLICTIONS


## What wearing `item` does in a fight, as a status definition: its
## `while_equipped` (less the damage resistances the sheet already counts),
## `flags`, `triggers` and `periodic`. {} when it does nothing there. (Its
## `aura` is AuraSystem's equipment source, with the item's `aura_value`.)
static func worn_def(item: Dictionary) -> Dictionary:
	var held: Array = []
	for e in item.get("while_equipped", []):
		var value: String = str(e.get("value", ""))
		if value.begins_with("resist.") and is_sheet_resist(value.get_slice(".", 1)) \
				and str(e.get("mode", "")) == "fortify" and not e.has("if"):
			continue   # counted by the sheet (ItemSystem._add_item_stats)
		held.append(e)
	var def: Dictionary = {}
	if not held.is_empty():
		def["while_active"] = held
	for k in ["flags", "triggers", "periodic"]:
		if item.has(k) and not (item[k] is Array and item[k].is_empty()):
			def[k] = item[k]
	if def.is_empty():
		return {}
	def["polarity"] = "positive"
	def["categories"] = ["physical"]
	def["scope"] = "combat"
	def["duration"] = {"kind": "permanent"}
	return def


## The damage resistances worn `item` gives the character sheet:
## {type: points}, from its `while_equipped` resist fortifies.
static func sheet_resistances(item: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for e in item.get("while_equipped", []):
		var value: String = str(e.get("value", ""))
		if value.begins_with("resist.") and str(e.get("mode", "")) == "fortify" and not e.has("if"):
			var name: String = value.get_slice(".", 1)
			if is_sheet_resist(name):
				out[name] = int(out.get(name, 0)) + int(e.get("amount", 0))
	return out


## Does anything `character` wears carry `flag` (Karma Sight, read outside a
## fight)? The worn `flags` of each equipped item.
static func worn_has_flag(character: Dictionary, flag: String) -> bool:
	for pair in equipped(character):
		if flag in ItemSystem.get_item(str(pair[1])).get("flags", []):
			return true
	return false


## An item in the shape stage 4 retired (a save's generated item, or one
## generation still builds that way) in the effect language: `passive` (a
## weapon trait's procs and steals, a resistance, a talisman's perk),
## `resistances`, `grants_status`, `on_crit_status` and `passive_aura` become
## `while_equipped`, `flags`, `triggers`, `periodic`, `grants_statuses` and
## `aura`. An item already in the new shape comes back unchanged.
static func migrate_old_shape(item: Dictionary) -> Dictionary:
	var keys: Array = ["passive", "resistances", "grants_status", "on_crit_status", "passive_aura"]
	if not keys.any(func(k): return item.has(k)):
		return item
	var out: Dictionary = item.duplicate(true)
	var held: Array = out.get("while_equipped", [])
	var flags: Array = out.get("flags", [])
	var triggers: Array = out.get("triggers", [])
	var on_hit: Array = []
	var resist := func(name: String, amount) -> void:
		held.append({"op": "modify", "value": "resist." + name, "mode": "fortify", "amount": amount})
	var passive: Dictionary = out.get("passive", {})
	for key in passive:
		var v = passive[key]
		if key == "perk":
			var worn: Dictionary = _talisman_perk_worn(str(v))
			held.append_array(worn.get("while_equipped", []))
			flags.append_array(worn.get("flags", []))
			triggers.append_array(worn.get("triggers", []))
			if worn.has("periodic"):
				out["periodic"] = worn["periodic"]
		elif key == "status_immunity":
			for s in v:
				flags.append("immune:" + str(s))
		elif key == "elemental_damage":
			for el in v:
				on_hit.append({"op": "damage", "amount": int(v[el]), "type": str(el), "to": "source"})
		elif key == "lifesteal":
			held.append({"op": "modify", "value": "stat.lifesteal_pct", "mode": "fortify", "amount": v})
		elif key == "manasteal":
			on_hit.append({"op": "modify", "value": "resource.mana", "mode": "absorb", "to": "source",
				"amount": {"from": "event.damage", "pct": v, "round": "down"}})
		elif key == "dispel_chance":
			on_hit.append({"op": "status", "action": "remove", "to": "source", "chance": v,
				"select": {"tag": "positive", "count": 1}})
		elif PROC_STATUSES.has(key):
			on_hit.append({"op": "status", "action": "apply", "status": PROC_STATUSES[key],
				"duration": 3, "to": "source", "chance": v})
		elif str(key).ends_with("_resistance"):
			var name: String = str(key).trim_suffix("_resistance")
			resist.call("debuffs" if name == "debuff" else name, v)
	for name in out.get("resistances", {}):
		resist.call(str(name), out["resistances"][name])
	if out.has("grants_status") and str(out["grants_status"]) != "":
		out["grants_statuses"] = [str(out["grants_status"])]
	if out.has("on_crit_status") and str(out["on_crit_status"]) != "":
		triggers.append({"on": "crit", "effects": [{"op": "status", "action": "apply",
			"status": str(out["on_crit_status"]), "duration": int(out.get("on_crit_duration", 1)),
			"to": "source"}]})
	if out.has("passive_aura") and str(out["passive_aura"]) != "":
		out["aura"] = str(out["passive_aura"])
	if not on_hit.is_empty():
		triggers.append({"on": "hit", "effects": on_hit})
	for k in keys + ["on_crit_duration"]:
		out.erase(k)
	if not held.is_empty():
		out["while_equipped"] = held
	if not flags.is_empty():
		out["flags"] = flags
	if not triggers.is_empty():
		out["triggers"] = triggers
	return out


## A talisman perk's `worn` definition (talisman_tables.json perks).
static func _talisman_perk_worn(perk_id: String) -> Dictionary:
	if ItemSystem._talisman_tables.is_empty():
		ItemSystem._load_talisman_tables()
	for perk in ItemSystem._talisman_tables.get("perks", []):
		if str(perk.get("id", "")) == perk_id:
			return perk.get("worn", {})
	push_warning("ItemInfo: no talisman perk '%s'" % perk_id)
	return {}
