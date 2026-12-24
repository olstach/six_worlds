class_name Grants
extends RefCounted
## The `grant` op (stage 5): what an event, a quest or a shrine hands out (or,
## with `spend`, takes) that is not a number on a character sheet: XP, gold,
## items, spells, supplies, flags, karma, traits, wounds, a severed part, a
## bought skill or attribute, the return of the fallen, a quest. Each `what`
## is one handler here; they were the `rewards` / `cost` branches of
## EventManager.apply_outcome. EffectVocab.GRANT_FIELDS lists each one's
## fields, GRANT_ONCE the ones given to the party once rather than to each
## recipient.
##
## EffectResolver calls apply(); it returns the log entry. `unit` is the
## recipient (a SheetUnit off the battlefield, a unit in a fight) for the
## per-member grants, or the context's target for the once-only ones.

## Gold a word pays as a reward, and costs as a cost (EventManager's tables,
## moved here: "Rewards are more generous than the like-named costs", the
## reward words drawn from the 60 numeric gold rewards in the event files).
const GOLD_REWARD: Dictionary = {"small": 40, "moderate": 100, "large": 180}
const GOLD_COST: Dictionary = {"small": 10, "small_moderate": 20, "moderate": 35, "large": 60, "some": 15}
const FOOD_COST: Dictionary = {"small": 5, "moderate": 15, "large": 30}
const SUPPLY_COST: Dictionary = {"small": 3, "moderate": 8, "large": 18}
## A supply given (not spent) in words: the same as its cost.
const SUPPLY_GIVE: Dictionary = {"food": FOOD_COST, "herbs": SUPPLY_COST, "reagents": SUPPLY_COST,
	"scrap": SUPPLY_COST}


static func apply(effect: Dictionary, ctx: EffectContext, unit: Node) -> Dictionary:
	var what: String = str(effect.get("what", ""))
	var character: Dictionary = unit.character_data if unit != null and "character_data" in unit else {}
	match what:
		"xp":
			var xp: int = int(EffectResolver.magnitude(effect.get("amount", 0), ctx, unit))
			# own: to the recipient alone (a night's study), not shared out.
			if bool(effect.get("own", false)):
				if character.is_empty():
					return _not(what, unit, "no sheet")
				CharacterSystem.grant_xp(character, xp)
			else:
				CompanionSystem.apply_party_xp(xp)
			var given_xp: Dictionary = _done(what, unit, float(xp))
			given_xp["detail"]["say"] = "%d XP" % xp
			return given_xp
		"gold":
			var spend: bool = bool(effect.get("spend", false))
			# Gold is the party's: a unit on the other side earns none (an
			# enemy wearing Golden Armor fills nobody's purse).
			if unit != null and "team" in unit and int(unit.get("team")) != CombatManager.Team.PLAYER:
				return _not(what, unit, "not the party's")
			var raw = effect.get("amount", 0)
			# A borrowed amount (Golden Armor: a share of the damage stopped).
			if typeof(raw) == TYPE_DICTIONARY:
				raw = int(EffectResolver.magnitude(raw, ctx, unit))
			var n: int = gold_amount(raw, spend)
			if n <= 0:
				return _not(what, unit, "nothing to give")
			if spend:
				GameState.spend_gold(n)
			else:
				GameState.add_gold(n)
			return _done(what, unit, float(n))
		"item":
			if effect.has("one_of"):
				# `count` picks of the list (a camp's brewing), each at random.
				var pool: Array = effect["one_of"]
				var n: int = maxi(0, int(EffectResolver.magnitude(effect.get("count", 1), ctx, unit)))
				var names: Array[String] = []
				for i in n:
					var id: String = str(pool[CombatManager.pick_index(pool.size())])
					if give_item(id):
						names.append(str(ItemSystem.get_item(id).get("name", id)))
				var given_items: Dictionary = _done(what, unit, float(names.size())) if not names.is_empty() \
					else _not(what, unit, "nothing made")
				given_items["detail"]["say"] = ", ".join(names)
				return given_items
			return _done(what, unit, 1.0) if give_item(str(effect.get("id", ""))) else _not(what, unit, "unknown item")
		"charm":
			return _charm(effect, ctx)
		"spell":
			# A named spell (a shrine's pick) every member learns who lacks it;
			# else a random one of the school.
			if effect.has("id"):
				for member in CharacterSystem.get_party():
					if not CharacterSystem.knows_spell(member, str(effect["id"])):
						CharacterSystem.learn_spell(member, str(effect["id"]))
				return _done(what, unit, 1.0)
			EventManager._give_random_spell_reward(str(effect.get("school", "")))
			return _done(what, unit, 1.0)
		"supply":
			var kind: String = str(effect.get("kind", "food"))
			var spend_s: bool = bool(effect.get("spend", false))
			var amount: int
			if effect.has("pct"):
				amount = maxi(1, int(GameState.get_supply(kind) * float(effect["pct"]) / 100.0))
			elif effect.has("up_to"):
				# Tops the stores up, never banks (A Vision of Plenty).
				var want: int = int(effect["up_to"]) * (maxi(1, CharacterSystem.get_party().size())
					if bool(effect.get("per_member", false)) else 1)
				amount = maxi(0, want - GameState.get_supply(kind))
			elif typeof(effect.get("amount", 0)) == TYPE_DICTIONARY:
				amount = int(EffectResolver.magnitude(effect["amount"], ctx, unit))
			else:
				amount = supply_amount(kind, effect.get("amount", 0))
			if amount <= 0:
				return _not(what, unit, "nothing")
			if spend_s:
				GameState.consume_supply(kind, amount)
			else:
				GameState.add_supply(kind, amount)
			var given: Dictionary = _done(what, unit, float(amount))
			given["detail"]["kind"] = kind
			given["detail"]["say"] = "%s%d %s" % ["-" if spend_s else "+", amount, kind]
			return given
		"flag":
			if effect.has("add"):
				var was: Variant = GameState.flags.get(str(effect.get("name", "")), 0)
				var base: float = float(was) if (was is int or was is float) else 0.0
				GameState.set_flag(str(effect.get("name", "")), int(base + float(effect["add"])))
				return _done(what, unit, float(effect["add"]))
			GameState.set_flag(str(effect.get("name", "")), effect.get("value", true))
			return _done(what, unit, 1.0)
		"karma":
			KarmaSystem.add_karma(str(effect.get("realm", "")), int(effect.get("amount", 0)), "Event choice")
			return _done(what, unit, float(effect.get("amount", 0)))
		"trait":
			if character.is_empty() or not TraitSystem:
				return _not(what, unit, "no sheet")
			if bool(effect.get("remove", false)):
				TraitSystem.remove_trait(character, str(effect.get("id", "")))
				return _done(what, unit, 1.0)
			# grant_trait: says so when it is new (the toast), nothing if held.
			if not TraitSystem.grant_trait(character, str(effect.get("id", ""))):
				return _not(what, unit, "already held")
			var gained: Dictionary = _done(what, unit, 1.0)
			gained["detail"]["say"] = "gains the trait '%s'" % TraitSystem.get_trait_name(str(effect.get("id", "")))
			return gained
		"wound":
			if character.is_empty() or not WoundSystem:
				return _not(what, unit, "no sheet")
			WoundSystem.apply_wound(character, str(effect.get("id", "")),
				str(effect.get("body_location", "")), "event")
			return _done(what, unit, 1.0)
		"sever":
			return _sever(character, str(effect.get("part", "")), unit)
		"skill":
			if character.is_empty():
				return _not(what, unit, "no sheet")
			var skill: String = str(effect.get("id", ""))
			var level: int = int(character.get("skills", {}).get(skill, 0))
			var cap: int = int(effect.get("cap", 10))
			if level >= cap:
				return _not(what, unit, "at its cap")
			CharacterSystem.set_skill_level(character, skill, mini(level + int(effect.get("amount", 1)), cap))
			return _done(what, unit, float(effect.get("amount", 1)))
		"attribute":
			if character.is_empty() or not character.has("attributes"):
				return _not(what, unit, "no sheet")
			var attr: String = str(effect.get("id", "random"))
			if attr == "random":
				var all: Array = character["attributes"].keys()
				attr = str(all[CombatManager.pick_index(all.size())])
			character["attributes"][attr] = maxi(1, int(character["attributes"].get(attr, 10)) + int(effect.get("amount", 0)))
			CharacterSystem.update_derived_stats(character)
			return _done(what, unit, float(effect.get("amount", 0)))
		"resurrect":
			var fallen: Array = CharacterSystem.get_fallen()
			var check: Dictionary = Resurrection.can_raise(fallen.size() - 1, fallen.size(),
				CharacterSystem.get_party().size(), CharacterSystem.get_max_party_size())
			if not check.ok:
				return _not(what, unit, str(check.reason))
			var raised: Dictionary = CharacterSystem.restore_fallen(fallen.size() - 1, int(effect.get("hp_pct", 100)))
			return _done(what, unit, 1.0) if not raised.is_empty() else _not(what, unit, "nobody returned")
		"quest":
			GameState.register_quest(effect.get("quest", {}))
			return _done(what, unit, 1.0)
	push_error("Grants: unknown grant '%s'" % what)
	return _not(what, unit, "unknown grant")


## A charm of the maker's best school of `schools` (at least `min`, and as
## much of its `skill`): middling when school and skill make `middling_at`,
## else common; the common one where no middling exists.
static func _charm(effect: Dictionary, ctx: EffectContext) -> Dictionary:
	var maker: Dictionary = ctx.caster.character_data if ctx.caster != null and "character_data" in ctx.caster else {}
	var best_school: String = ""
	var best_level: int = 0
	for school in effect.get("schools", []):
		var lvl: int = CharacterSystem.get_effective_skill_level(maker, str(school))
		if lvl > best_level:
			best_level = lvl
			best_school = str(school)
	var skill_level: int = CharacterSystem.get_effective_skill_level(maker, str(effect.get("skill", "")))
	var at_least: int = int(effect.get("min", 1))
	if best_school == "" or best_level < at_least or skill_level < at_least:
		return _not("charm", ctx.caster, "no one has the knowledge to bind a charm")
	var tier: String = "middling" if skill_level + best_level >= int(effect.get("middling_at", 10)) else "common"
	var element: String = best_school.replace("_magic", "")
	var charm_id: String = "%s_charm_%s" % [element, tier]
	if not ItemSystem.item_exists(charm_id):
		charm_id = "%s_charm_common" % element
	if not give_item(charm_id):
		return _not("charm", ctx.caster, "no such charm")
	var given: Dictionary = _done("charm", ctx.caster, 1.0)
	given["detail"]["say"] = str(ItemSystem.get_item(charm_id).get("name", charm_id))
	return given


## The effects that pay a choice's `cost` ({gold, food, food_percent,
## herbs, reagents}: numbers or GRANT_TOKENS words): spending grants.
static func cost_effects(cost: Dictionary) -> Array:
	var out: Array = []
	if cost.has("gold"):
		out.append({"op": "grant", "what": "gold", "amount": cost.gold, "spend": true})
	for kind in ["food", "herbs", "reagents"]:
		if cost.has(kind):
			out.append({"op": "grant", "what": "supply", "kind": kind, "amount": cost[kind], "spend": true})
	if cost.has("food_percent"):
		out.append({"op": "grant", "what": "supply", "kind": "food", "pct": float(cost.food_percent),
			"spend": true})
	return out


## Gold a number or a word is worth, as a reward or (spend) as a cost.
static func gold_amount(amount, spend: bool) -> int:
	if amount is int or amount is float:
		return int(amount)
	var table: Dictionary = GOLD_COST if spend else GOLD_REWARD
	if not table.has(str(amount)):
		push_warning("Grants: unrecognised gold word '%s' — nothing" % str(amount))
	return int(table.get(str(amount), 0))


## A supply a number or a word is worth (the same for giving and spending).
static func supply_amount(kind: String, amount) -> int:
	if amount is int or amount is float:
		return int(amount)
	return int(SUPPLY_GIVE.get(kind, SUPPLY_COST).get(str(amount), 0))


## An item by id, or a random token: spell_random(_white/_black) teaches a
## spell, item_random(_scaled) makes a piece of equipment for the party, a
## template id is resolved. False when nothing could be given.
static func give_item(item_id: String) -> bool:
	match item_id:
		"spell_random":
			EventManager._give_random_spell_reward("")
			return true
		"spell_random_white":
			EventManager._give_random_spell_reward("White")
			return true
		"spell_random_black":
			EventManager._give_random_spell_reward("Black")
			return true
		"item_random", "item_random_scaled":
			EventManager._give_random_item_reward()
			return true
	var resolved: String = item_id
	if ItemSystem.is_template_item(item_id):
		var gen_id: String = ItemSystem.resolve_random_generate(item_id)
		if gen_id != "":
			resolved = gen_id
	if not ItemSystem.item_exists(resolved):
		push_warning("Grants: unknown item '%s'" % item_id)
		return false
	ItemSystem.add_to_inventory(resolved)
	return true


## A body part lost: `part`, or a random arm, leg or foot still there.
static func _sever(character: Dictionary, part: String, unit: Node) -> Dictionary:
	if character.is_empty() or not BodySystem:
		return _not("sever", unit, "no sheet")
	var chosen: String = part
	if chosen == "":
		var plan := BodySystem.get_body_plan_def(character)
		var missing: Array = character.get("body_plan", {}).get("missing_parts", [])
		var severable: Array[String] = []
		for p in plan.parts:
			if p.get("category") in ["arm", "leg", "foot"] and not p.id in missing:
				severable.append(p.id)
		if severable.is_empty():
			return _not("sever", unit, "nothing left to lose")
		chosen = severable[CombatManager.pick_index(severable.size())]
	BodySystem.sever_part(character, chosen)
	return _done("sever", unit, 1.0)


static func _done(what: String, unit: Node, amount: float) -> Dictionary:
	var e: Dictionary = EffectResolver._entry("grant", unit, true, "", amount)
	e["detail"] = {"what": what}
	return e


static func _not(what: String, unit: Node, why: String) -> Dictionary:
	var e: Dictionary = EffectResolver._entry("grant", unit, false, why, 0.0)
	e["detail"] = {"what": what}
	return e
