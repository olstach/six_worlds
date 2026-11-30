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
