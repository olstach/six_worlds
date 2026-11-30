class_name SpellInfo
extends RefCounted
## Questions about a spell, answered from its `effects` (spec §4.3).
##
## Before stage 3a a spell said what it did in named blocks (`damage`, `heal`,
## `statuses_caused`, `mana_cost` ...), and every screen that wanted to show or
## weigh a spell peeked at the block it cared about: the shop at `damage`, the
## enemy AI at `statuses_caused`, the spellbook at `mana_cost`. Those blocks are
## gone. A spell is now a list of effects, and these helpers are the one place
## that knows how to read the old questions out of it, so no screen has to
## walk the list itself.
##
## Every function is static and pure: it reads the spell dictionary (a
## spells.json entry, or CombatManager.get_spell's copy of one) and changes
## nothing.
##
## "Every target" below means an effect with no `if` and no `on_save`, the
## kind the old unconditional blocks became. An effect that only lands on a
## failed save, or only on one side, is not what the old `statuses_caused` or
## `heal` said, so the readers that used those blocks do not see it.


## The ops placed at a tile once per cast rather than done to each target
## (SpellPipeline.placed_effects): a summon, a zone, and the caster moving
## itself (a `move` with `to: caster`).
static func is_placed(effect) -> bool:
	if typeof(effect) != TYPE_DICTIONARY:
		return false
	var op: String = str(effect.get("op", ""))
	if op in EffectResolver.POSITION_OPS:
		return true
	return op == "move" and str(effect.get("to", "target")) == "caster"


## How the spell travels (EffectVocab.DELIVERY_KINDS): "instant" unless its
## `delivery` says otherwise.
static func delivery_kind(spell: Dictionary) -> String:
	var d = spell.get("delivery", {})
	return str(d.get("kind", "instant")) if typeof(d) == TYPE_DICTIONARY else "instant"


## The spell's effects, or [] when it has none.
static func effects_of(spell: Dictionary) -> Array:
	var list = spell.get("effects", [])
	return list if typeof(list) == TYPE_ARRAY else []


## True for an effect that lands on every target: no `if`, no `on_save`.
static func is_unconditional(effect: Dictionary) -> bool:
	return not effect.has("if") and not effect.has("on_save")


## The spell's first `damage` effect, or {}: its own hit, whatever gates it
## (a save branch, a condition), but not a `plain` amount such as Deathfog's
## passed-save share of health, which is not the spell's damage.
static func _first_damage(spell: Dictionary) -> Dictionary:
	for effect in effects_of(spell):
		if typeof(effect) == TYPE_DICTIONARY and str(effect.get("op", "")) == "damage" \
				and not bool(effect.get("plain", false)):
			return effect
	return {}


## The spell's base damage as a plain number: the amount of its first damage
## effect when that is written as a number, else 0 (a formula such as
## "a share of the target's health" has no single number to show). The cast
## adds the spellpower bonus on top (SpellPipeline.damage).
static func damage_of(spell: Dictionary) -> int:
	var amount = _first_damage(spell).get("amount", 0)
	if typeof(amount) == TYPE_INT or typeof(amount) == TYPE_FLOAT:
		return int(amount)
	return 0


## True when the spell deals damage at all, whether as a number or a formula.
static func deals_damage(spell: Dictionary) -> bool:
	return not _first_damage(spell).is_empty()


## The type of the spell's first damage effect ("fire", "fire_black" ...), or
## "" for a spell that deals none. A split {"fire": 0.5, ...} answers its
## largest part.
static func damage_type_of(spell: Dictionary) -> String:
	var effect: Dictionary = _first_damage(spell)
	if effect.is_empty():
		return ""
	return SpellPipeline.primary_type(effect.get("type", "physical"))


## The damage type an area spell's blast chips the ground with
## (CombatManager._create_ground_effects_from_damage): its damage type, or,
## for a spell whose only harm is a shove into a wall (Gust of Wind), the
## slam's physical, as the old `damage_type` of a 0-damage push spell said.
## "" when the spell harms nothing.
static func ground_damage_type(spell: Dictionary) -> String:
	var dtype: String = damage_type_of(spell)
	if dtype != "":
		return dtype
	for effect in effects_of(spell):
		if typeof(effect) == TYPE_DICTIONARY and str(effect.get("op", "")) == "move" \
				and str(effect.get("mode", "")) in ["push", "pull"] \
				and int(effect.get("blocked_damage", 0)) > 0:
			return "physical"
	return ""


## The spell's heal: the amount of its first heal effect (a number, or
## "full"), or null for a spell that heals nobody.
static func heal_of(spell: Dictionary) -> Variant:
	for effect in effects_of(spell):
		if typeof(effect) == TYPE_DICTIONARY and str(effect.get("op", "")) == "heal" \
				and is_unconditional(effect):
			return effect.get("amount", null)
	return null


## The statuses the spell applies to every target, in order: what the old
## `statuses_caused` listed. `with_party` also counts those sent `to: party`,
## for the map, where every target is a party member (Death Rites).
static func statuses_applied(spell: Dictionary, with_party: bool = false) -> Array[String]:
	var out: Array[String] = []
	var aimed: Array[String] = ["target"]
	if with_party:
		aimed.append("party")
	for effect in effects_of(spell):
		if typeof(effect) == TYPE_DICTIONARY and str(effect.get("op", "")) == "status" \
				and str(effect.get("action", "")) == "apply" and is_unconditional(effect) \
				and str(effect.get("to", "target")) in aimed:
			out.append(str(effect.get("status", "")))
	return out


## The selectors of the spell's status removals that land on every target
## ({"names": [...]} or {"tag": "all_negative", "count": 1}), in order: what
## the old `statuses_removed` and the `remove` status ops said.
static func removals(spell: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for effect in effects_of(spell):
		if typeof(effect) == TYPE_DICTIONARY and str(effect.get("op", "")) == "status" \
				and str(effect.get("action", "")) == "remove" and is_unconditional(effect):
			out.append(effect.get("select", {}))
	return out


## The spell's resurrect effect ({tier, hp_pct, scope, cleanse}), or {}.
static func resurrection_of(spell: Dictionary) -> Dictionary:
	for effect in effects_of(spell):
		if typeof(effect) == TYPE_DICTIONARY and str(effect.get("op", "")) == "resurrect":
			return effect
	return {}


## The summon template the spell calls up, or "" (its first summon effect).
static func summon_of(spell: Dictionary) -> String:
	for effect in effects_of(spell):
		if typeof(effect) == TYPE_DICTIONARY and str(effect.get("op", "")) == "summon":
			return str(effect.get("as", ""))
	return ""


## True when the caster moves itself (Blink, Jump, Teleport): a placed move.
static func moves_caster(spell: Dictionary) -> bool:
	for effect in effects_of(spell):
		if typeof(effect) == TYPE_DICTIONARY and str(effect.get("op", "")) == "move" \
				and is_placed(effect):
			return true
	return false


## What the spell costs in mana, before any discount (`cost.mana`).
static func mana_cost(spell: Dictionary) -> int:
	var cost = spell.get("cost", {})
	if typeof(cost) != TYPE_DICTIONARY:
		return 0
	return int(cost.get("mana", 0))


## Is the spell aimed at enemies? What `target.eligible` says comes first
## ("enemy", "living_enemy" ... yes; "ally", "self", "corpse" ... no). A spell
## that does not say is offensive when it deals damage, has a failed-save
## branch, or is tagged damage, debuff or cc. Read by the reflection checks
## (a mirror only turns back what is hostile) and by the AI.
static func is_offensive(spell: Dictionary) -> bool:
	var eligible: String = str(spell.get("target", {}).get("eligible", ""))
	if eligible != "":
		if "enemy" in eligible:
			return true
		if eligible in ["ally", "ally_or_self", "self", "corpse", "dead_ally",
				"others", "party"]:
			return false
	if deals_damage(spell):
		return true
	for effect in effects_of(spell):
		if typeof(effect) == TYPE_DICTIONARY and str(effect.get("on_save", "")) == "fail":
			return true
	for tag in spell.get("tags", []):
		if str(tag) in ["damage", "debuff", "cc"]:
			return true
	return false
