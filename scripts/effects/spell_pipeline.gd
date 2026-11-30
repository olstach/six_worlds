class_name SpellPipeline
extends RefCounted
## What a SPELL's damage, heal and save go through, beyond what the shared
## effect language does for every container.
##
## A spell is not a status tick. When a spell hurts someone, the caster's
## perks (Chains of Suffering, Elementalist), the ±15% variance, the target's
## spell shields (Magic_Shield, Golden_Defense) and Lord of Death all have a
## say. When a spell heals, Healing Waters, Karmic Bond, Lingering Warmth and
## Purifying Stream do. Those hooks used to live inside
## CombatManager._apply_spell_effects, so only the old spell blocks could reach
## them. They live here now, and EffectResolver calls them whenever
## ctx.container_kind == "spell", so every spell effect meets them.
##
## Perks are NOT migrated to the effect language (spec §4.6); they are simply
## called from one place.
##
## Every roll here goes through CombatManager.variance / SaveSystem, so the
## spell baseline (tools/fixtures/spell_baseline.json) records it.


## Deal a spell's damage to `target`. `amount` is the spell's BARE BASE damage:
## the spellpower bonus (ctx.power) is added here, as it always was, so a
## spell's `damage` effect must not carry `per_spellpower` in its amount (the
## validator refuses it, EffectVocab.validate_spell) or spellpower would count
## twice. `type` is a damage type
## name ("fire", or a compound like "fire_black") or a split
## {"fire": 0.5, "black": 0.5}. Returns the damage handed to apply_damage
## (before the target's resistance), which is what the old code logged.
##
## The order is today's, step for step:
##   amount + power -> Chains of Suffering -> Elementalist -> variance
##   -> spell shields -> Lord of Death -> apply_damage
## (A detonation that spends the statuses it counted, Spontaneous Combustion,
## says so with its own `status remove` effect after the damage.)
## For a split, the perks look at the part with the largest share (the first
## listed on a tie), and the total is shared out by largest remainder.
static func damage(ctx: EffectContext, target: Node, amount: float, type) -> int:
	var caster: Node = ctx.caster
	var element: String = primary_type(type)
	var total_damage: int = int(amount) + ctx.power

	# Chains of Suffering: +15% Black spell damage vs targets with any debuff
	var caster_char: Dictionary = caster.character_data if caster != null and "character_data" in caster else {}
	if element == "black" and PerkSystem.has_perk(caster_char, "chains_of_suffering"):
		if target.status_effects.size() > 0:
			total_damage = int(total_damage * 1.15)

	# Elementalist: +25% damage when targeting an elemental weakness (negative resistance)
	if PerkSystem.has_perk(caster_char, "elementalist"):
		if target.get_resistance(element) < 0:
			total_damage = int(total_damage * 1.25)

	# Variance ±15% (exactly 1.0 in measure mode)
	total_damage = int(total_damage * CombatManager.variance(0.15))

	# A chain's later jumps are weaker (delivery.propagation.chain.falloff).
	if ctx.damage_mult != 1.0:
		total_damage = int(total_damage * ctx.damage_mult)

	# Magic_Shield / Golden_Defense: 25% spell damage reduction
	if StatusRules.has_flag(target, "spell_damage_reduction"):
		total_damage = int(total_damage * 0.75)

	# Lord of Death DY: empowered summons deal 30% bonus spell damage
	if caster != null and "lord_of_death_empowered" in caster and caster.lord_of_death_empowered:
		total_damage = int(total_damage * 1.3)

	if typeof(type) == TYPE_DICTIONARY:
		var parts: Dictionary = EffectResolver.split_amount(total_damage, type)
		for part in parts:
			CombatManager.apply_damage(target, int(parts[part]), str(part), caster)
	else:
		CombatManager.apply_damage(target, total_damage, str(type), caster)
	return total_damage


## Heal `target` with a spell. `amount` is the spell's base heal; half the
## spellpower bonus is added, as always. Returns the heal handed to
## target.heal() (before the target's own healing_pct).
##
##   Healing Waters (Water 1)     Water heals +15%
##   Karmic Bond                  75% flows to every other bonded unit
##   Lingering Warmth (White 3)   White heals add Regenerating (15% over 3 turns)
##   Purifying Stream (Water 2)   Water heals remove one negative status
static func heal(ctx: EffectContext, target: Node, amount) -> int:
	var caster: Node = ctx.caster
	var total_heal: int = int(amount) + int(ctx.power * 0.5)
	var caster_char: Dictionary = caster.character_data if caster != null and "character_data" in caster else {}
	var schools: Array[String] = ctx.all_schools()
	var is_water_heal: bool = "water" in schools
	var is_white_heal: bool = "white" in schools

	# Healing Waters (Water 1): Water healing spells are 15% more effective
	if is_water_heal and PerkSystem.has_perk(caster_char, "healing_waters"):
		total_heal = int(total_heal * 1.15)
	target.heal(total_heal)
	CombatManager.unit_healed.emit(target, total_heal)

	# Karmic_Bond: healing one bonded unit flows at 75% to the unit it is
	# bonded with: the other carrier of a bond made by the same cast's caster
	# (the status's `source`). Two separate bonds do not share with each other.
	if StatusRules.has_flag(target, "share_healing_75_percent"):
		var shared_heal: int = int(total_heal * 0.75)
		var bond_source = StatusRules.entry_with_flag(target, "share_healing_75_percent").get("source", null)
		if shared_heal > 0:
			for other in CombatManager.all_units:
				if other == target or not other.is_alive():
					continue
				var other_bond: Dictionary = StatusRules.entry_with_flag(other, "share_healing_75_percent")
				if not other_bond.is_empty() and other_bond.get("source", null) == bond_source:
					other.heal(shared_heal)
					CombatManager.unit_healed.emit(other, shared_heal)
					CombatManager.combat_log.emit("The karmic bond carries %d healing to %s."
						% [shared_heal, other.unit_name])

	# Lingering Warmth (White 3): healing spells also apply regeneration (15% of heal over 3 turns)
	if is_white_heal and PerkSystem.has_perk(caster_char, "lingering_warmth"):
		var regen_per_turn: int = maxi(1, int(total_heal * 0.15 / 3))
		CombatManager._apply_status_effect(target, "Regenerating", 3, regen_per_turn, caster)

	# Purifying Stream (Water 2): Water healing spells also remove 1 negative status effect
	if is_water_heal and PerkSystem.has_perk(caster_char, "purifying_stream"):
		CombatManager._cleanse_status_effects(target, 1)
	return total_heal


## True when `target` passes the spell's save. See save_roll().
static func save(ctx: EffectContext, target: Node) -> bool:
	return bool(save_roll(ctx, target).get("success", false))


## The spell's save against `target`, rolled the first time it is needed and
## kept in ctx.save_result (one roll per target), so every effect with an
## `on_save` reads the same roll: a two-branch spell lands exactly one branch.
##
## The save is ctx.save_spec, the spell's own `save`:
##   stat      the target's attribute that resists ("constitution")
##   tier      easy / normal / hard / brutal (default normal)
##   dc_stat   the CASTER's attribute the DC is built on (default "focus")
## plus the spell's `save_dc_modifier`, if it has one, and the caster's Ritual
## (CombatManager.status_save_dc_bonus) when a status rides on the save
## (save_gates_status). A save that only stands between the target and an
## instant kill or some damage is not a status landing, so Ritual stays out.
##
## A target a fail-branch `kill` cannot touch (a boss, by default) is not
## rolled for at all: it passes, so it takes the pass branch instead (spec §7).
## The result is SaveSystem.roll()'s dictionary, plus "spared": true then.
static func save_roll(ctx: EffectContext, target: Node) -> Dictionary:
	var key: int = target.get_instance_id()
	if ctx.save_result.has(key):
		return ctx.save_result[key]
	var roll: Dictionary
	var spared_by: String = kill_immunity(ctx, target)
	if spared_by != "":
		CombatManager.combat_log.emit("%s cannot be undone outright." % target.unit_name)
		roll = {"success": true, "roll": 0, "total": 0, "dc": 0, "margin": 0,
			"spared": true}
	else:
		var spec: Dictionary = ctx.save_spec
		var modifier: int = int(ctx.spell.get("save_dc_modifier", 0))
		if save_gates_status(ctx):
			modifier += CombatManager.status_save_dc_bonus(ctx.caster)
		var dc: int = SaveSystem.dc_for(
			ctx.caster,
			String(spec.get("dc_stat", "focus")).to_lower(),
			String(spec.get("tier", "normal")),
			modifier)
		roll = SaveSystem.roll(target, String(spec.get("stat", "constitution")).to_lower(), dc)
	ctx.save_result[key] = roll
	return roll


## Whether the caster's Ritual raises this save's DC: true when one of the
## spell's fail-branch effects applies a status.
## A `pick_one` group on the failed save counts when one of its members
## applies a status (Rain of Mud's blind / slow / disarm).
static func save_gates_status(ctx: EffectContext) -> bool:
	for effect in ctx.effects:
		if typeof(effect) != TYPE_DICTIONARY or str(effect.get("on_save", "")) != "fail":
			continue
		var members: Array = effect.get("of", []) if str(effect.get("op", "")) == "pick_one" \
			else [effect]
		for member in members:
			if typeof(member) == TYPE_DICTIONARY and str(member.get("op", "")) == "status" \
					and str(member.get("action", "")) == "apply":
				return true
	return false


## A spell took `removed` statuses off `target` (a status `remove` effect).
##   Gentle Removal (White 1)   a White spell that cleanses also heals the
##                              target for 20% of the caster's Spellpower
static func cleansed(ctx: EffectContext, target: Node, removed: int) -> void:
	var caster: Node = ctx.caster
	if removed <= 0 or caster == null or target == null:
		return
	var caster_char: Dictionary = caster.character_data if "character_data" in caster else {}
	if "white" in ctx.all_schools() and PerkSystem.has_perk(caster_char, "gentle_removal"):
		var cleanse_heal: int = maxi(1, int(caster.get_spellpower() * 0.20))
		target.heal(cleanse_heal)
		CombatManager.unit_healed.emit(target, cleanse_heal)


## The creature tag of `target` that a fail-branch `kill` in this spell is
## refused by ("boss" by default; see the kill op's `immune`), or "" when
## there is none, or no such kill.
static func kill_immunity(ctx: EffectContext, target: Node) -> String:
	var tags: Array[String] = EffectResolver.unit_tags(target)
	for effect in ctx.effects:
		if typeof(effect) != TYPE_DICTIONARY or str(effect.get("op", "")) != "kill" \
				or str(effect.get("on_save", "")) != "fail":
			continue
		for tag in effect.get("immune", ["boss"]):
			if str(tag) in tags:
				return str(tag)
	return ""


## The damage type a forced-movement slam deals in this container: the type
## of the spell's first `damage` effect (the largest part of a split), or
## "physical" when the spell has none, or the container is not a spell.
static func slam_type(ctx: EffectContext) -> String:
	if ctx.container_kind != "spell":
		return "physical"
	for effect in ctx.effects:
		if typeof(effect) == TYPE_DICTIONARY and str(effect.get("op", "")) == "damage" \
				and effect.has("type"):
			return primary_type(effect["type"])
	return "physical"


## A spell's effects that happen once, at the aimed tile, rather than once per
## target (SpellInfo.is_placed): a summon, a zone (EffectResolver.POSITION_OPS)
## and the caster moving itself (a `move` with `to: caster`, Blink).
static func placed_effects(spell: Dictionary) -> Array:
	var out: Array = []
	for effect in spell.get("effects", []):
		if SpellInfo.is_placed(effect):
			out.append(effect)
	return out


## A spell's effects in the shared language that land on each target in turn:
## those aimed at `to: "target"` (the default), not placed at a tile.
static func target_effects(spell: Dictionary) -> Array:
	var out: Array = []
	for effect in spell.get("effects", []):
		if _is_unplaced_op(effect) and str(effect.get("to", "target")) == "target":
			out.append(effect)
	return out


## A spell's effects in the shared language that resolve ONCE per cast: those
## whose `to` names its own recipients (enemies_in_area, caster, party ...),
## not placed at a tile. Resolved per target, they would land once for every
## target the cast has.
static func cast_effects(spell: Dictionary) -> Array:
	var out: Array = []
	for effect in spell.get("effects", []):
		# `touched` belongs to a moving summon's strikes, never to the cast.
		if _is_unplaced_op(effect) and not str(effect.get("to", "target")) in ["target", "touched"]:
			out.append(effect)
	return out


static func _is_unplaced_op(effect) -> bool:
	return typeof(effect) == TYPE_DICTIONARY and effect.has("op") \
		and not SpellInfo.is_placed(effect)


## The single type that stands for `type`: itself for a name, the part with
## the largest share for a split (the first listed on a tie).
static func primary_type(type) -> String:
	if typeof(type) != TYPE_DICTIONARY:
		return str(type)
	var best: String = "physical"
	var best_share: float = -1.0
	for part in type:
		if float(type[part]) > best_share:
			best_share = float(type[part])
			best = str(part)
	return best
