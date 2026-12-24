class_name EffectResolver
extends RefCounted
## Carries out a list of effects (the shared JSON effect language) against
## the units an EffectContext names.
##
## One effect is a dictionary like {"op": "damage", "amount": 20, "type": "fire"}
## (spec: docs/superpowers/specs/2026-11-25-effect-normalization-design.md §4).
## resolve() walks the list in order and, for each effect:
##   0. validates it with EffectVocab; an invalid effect is refused, loudly
##   1. `to`       picks the recipients (default "target")
## and then, separately for each recipient:
##   2. `if`       every condition must hold
##   3. `chance`   rolled, through CombatManager.effective_status_chance
##   4. `save`     rolled once per recipient and shared by every later effect
##                 of the container; `on_save` picks which branch runs
##   5. magnitude  the amount, then `scale`, then `bonus_vs`
##   6. the op itself: damage, heal or modify (this stage)
##
## Every effect-and-recipient pair adds one entry to the returned log:
##   {"op", "to": unit_name, "applied": bool, "reason": String, "amount": float}
## `reason` says why an entry did not apply ("chance", "save passed" ...), so a
## caller or a test can see what happened without re-deriving it. Some ops add
## a `detail` dictionary with what they did (a move's slam, the units a
## summon made, the count a status operation moved), which the spell cast
## turns into its report (CombatManager._spell_log_entries).
##
## Every op in EffectVocab.OPS is built. status, move, kill, summon, zone and
## resurrect only DELEGATE: each calls the CombatManager function that cast_spell
## already uses, so the old and new paths cannot drift apart. `attack` is a free
## weapon attack by the caster at the trigger's source. `negate` and `reflect`
## are never resolved here: they change an attack that is still on its way, so
## the hook that fired the intercepting trigger reads them (see
## CombatManager._run_status_trigger), and the vocabulary refuses them anywhere
## else.


## Ops placed at a ground tile rather than done to a unit.
static var POSITION_OPS: Array[String] = VocabData.list("EffectResolver", "POSITION_OPS")


# ── Public API ───────────────────────────────────────────────────────────────

## Resolve `effects` in order against the units `ctx` names. Returns the log,
## one entry per effect per recipient (one entry for a refused effect).
static func resolve(effects: Array, ctx: EffectContext) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	# A spell's save and push slam look at the whole list (see ctx.effects).
	if ctx.effects.is_empty():
		ctx.effects = effects
	# In a spell, the save is the spell's own (ctx.save_spec), so `on_save` is
	# valid only when there is one, and an effect may carry no `save` itself.
	var spell_ctx: int = EffectVocab.NOT_SPELL
	if ctx.is_cast():
		spell_ctx = EffectVocab.SPELL_NO_SAVE if ctx.save_spec.is_empty() else EffectVocab.SPELL_SAVE
	for i in effects.size():
		var effect = effects[i]
		var where: String = "%s %s effects[%d]" % [ctx.container_kind, ctx.container_id, i]
		if typeof(effect) != TYPE_DICTIONARY:
			push_error("EffectResolver: %s is not an effect object" % where)
			out.append(_entry("?", null, false, "invalid: %s is not an object" % where, 0.0))
			continue
		var op: String = str(effect.get("op", "?"))
		# Rule 0: an effect the vocabulary rejects never runs.
		var errs: Array[String] = EffectVocab.validate(effect, where, false, spell_ctx)
		if not errs.is_empty():
			push_error("EffectResolver: refusing an invalid effect: %s" % errs[0])
			out.append(_entry(op, null, false, "invalid: " + errs[0], 0.0))
			continue
		# Position ops (summon, zone) happen once per effect, at a tile, no
		# matter what `to` says; every other op runs once per recipient.
		if op in POSITION_OPS:
			out.append(_resolve_one(effect, ctx, ctx.target))
			continue
		# A grant that is the party's (XP, gold, an item, a flag ...) is given
		# once, whoever `to` names; a member's (a trait, a wound) to each.
		if op in ["travel", "reveal", "affect_mob"] or op in EffectVocab.ONCE_WORLD_OPS \
				or (op == "grant" and str(effect.get("what", "")) in EffectVocab.GRANT_ONCE):
			out.append(_resolve_one(effect, ctx, ctx.target if ctx.target != null else ctx.caster))
			continue
		# A free attack is made once, by the caster, at whoever set the
		# trigger off; `if` and `chance` are asked of that unit. With a `to`
		# (perks P1: Cleave's foe beside the fallen) it is made at whoever
		# that names, in the loop below.
		if op == "attack" and not effect.has("to") and str(effect.get("target", "source")) == "source":
			out.append(_resolve_one(effect, ctx, ctx.source))
			continue
		# A body to raise is dead, which every selector filters out: `raise`
		# takes its unit straight from the context (the slain, in a `kills`
		# trigger; the aimed body, in a spell).
		if op == "raise":
			var body: Node = ctx.source if str(effect.get("to", "target")) == "source" else ctx.target
			out.append(_resolve_one(effect, ctx, body))
			continue
		# A resurrect aimed at `source` reaches the fallen unit the selector
		# would skip as a corpse (perks P3: Spring of Life's ally_downed).
		if op == "resurrect" and str(effect.get("to", "target")) == "source" \
				and ctx.source != null and is_instance_valid(ctx.source):
			out.append(_resolve_one(effect, ctx, ctx.source))
			continue
		var who: Array = recipients(str(effect.get("to", "target")), ctx)
		# `nearest`: only the n closest to the caster that it lands on.
		var limit: int = int(effect.get("nearest", 0))
		if limit > 0 and ctx.caster != null and "grid_position" in ctx.caster:
			var from: Vector2i = ctx.caster.grid_position
			who = who.filter(func(u): return "grid_position" in u)
			who.sort_custom(func(a, b): return CombatManager._grid_distance(from, a.grid_position) \
				< CombatManager._grid_distance(from, b.grid_position))
		var landed_on: int = 0
		for unit in who:
			if limit > 0 and landed_on >= limit:
				break
			var one: Dictionary = _resolve_one(effect, ctx, unit)
			if bool(one.get("applied", false)):
				landed_on += 1
			out.append(one)
			if effect.has("splash") and bool(one.get("applied", false)):
				out.append_array(_splash(effect, ctx, unit))
	return out


## `splash`: the effect also lands on every living unit on `centre`'s side
## (judged against the caster) within that many tiles of it, `centre` left
## out (it had its share). The amount is worked out once, on the centre (ten
## per cent of a burning foe's max HP per stack is ITS fire), and the gates
## (if, chance, save) were the centre's: the splash is the centre bursting.
static func _splash(effect: Dictionary, ctx: EffectContext, centre: Node) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if centre == null or not "grid_position" in centre:
		return out
	var amount: float = _scaled_magnitude(effect, ctx, centre)
	var plain: Dictionary = effect.duplicate()
	for k in ["splash", "if", "chance", "save", "on_save", "scale", "bonus_vs"]:
		plain.erase(k)
	plain["amount"] = amount
	plain["_measured"] = true   # already holds the stacks: not multiplied again
	var hostile: bool = not _same_team(centre, ctx.caster)
	for unit in CombatManager.all_units:
		if unit == centre or not is_instance_valid(unit) or not _alive(unit) \
				or not "grid_position" in unit:
			continue
		if (not _same_team(unit, ctx.caster)) != hostile:
			continue
		if CombatManager.spell_distance(centre.grid_position, unit.grid_position) > int(effect["splash"]):
			continue
		var landed: Dictionary = _resolve_one(plain, ctx, unit)
		landed["splash_from"] = centre
		out.append(landed)
	return out


## Resolve `effects` off the battlefield (stage 5): an event's outcome, a
## shrine, a world spell, a camp boon. `caster` is the sheet whose doing it
## is (the leader, the one who chose, the spell's caster); it is wrapped as
## a SheetUnit, and so is every party sheet a selector names. `extra`:
##   id           what this is, for the log and holds ("event:<id>")
##   chooser      the sheet that enabled the choice (selector `chooser`)
##   target       the sheet a `target` effect lands on (default: the caster)
##   aim          the map tile a spell was aimed at (travel, affect_mob)
##   world        the world a caster chose (a Planar Gate)
## Nothing dies off the battlefield (SheetUnit.take_damage stops at 1 HP).
static func resolve_world(effects: Array, caster: Dictionary, extra: Dictionary = {}) -> Array[Dictionary]:
	var ctx := EffectContext.new()
	ctx.container_kind = "world"
	ctx.container_id = str(extra.get("id", "world"))
	ctx.hold_source = "world:" + ctx.container_id
	ctx.anonymous_damage = true
	ctx.caster = SheetUnit.of(caster) if not caster.is_empty() else null
	var on: Dictionary = extra.get("target", caster)
	ctx.target = SheetUnit.of(on) if not on.is_empty() else ctx.caster
	ctx.event = {"chooser": extra.get("chooser", {}), "world": str(extra.get("world", ""))}
	ctx.site_mult = float(extra.get("site_mult", 1.0))
	if extra.get("aim", null) is Vector2i:
		ctx.target_pos = extra["aim"]
	ctx.party = extra.get("party", CharacterSystem.get_party())
	for member in ctx.party:
		ctx.area_units.append(SheetUnit.of(member))
	return resolve(effects, ctx)


## The units on `ctx`'s caster's side for the party selectors: the party's
## sheets off the battlefield, the caster's team in a fight.
static func _party_units(ctx: EffectContext) -> Array:
	var out: Array = []
	if ctx.container_kind == "world":
		for member in (ctx.party if not ctx.party.is_empty() else CharacterSystem.get_party()):
			out.append(SheetUnit.of(member))
		return out
	for unit in CombatManager.all_units:
		if unit != null and is_instance_valid(unit) and _alive(unit) and _same_team(unit, ctx.caster):
			out.append(unit)
	return out


## How big `spec` is for `recipient`. `spec` is any magnitude shape:
##   20                                a plain number
##   "full"                            the recipient's max_hp (heal)
##   {"base": 10, "per_spellpower": 0.5}   base + 0.5 x ctx.power
##   {"min": 5, "max": 10}             rolled; whole numbers if both are
##   {"pct_of": "target.max_hp", "value": 25}   25% of that value (`round`
##                                     up / down, `min` a floor)
##   {"from": "caster.skill.leadership", "pct": 50}   a borrowed value: see
##                                     EffectVocab.BORROW_SOURCES and borrow()
## For pct_of, "target." means the recipient and "caster." the caster, each
## followed by a derived stat; a bare value path ("resource.mana") is read on
## the recipient.
static func magnitude(spec: Variant, ctx: EffectContext, recipient: Node) -> float:
	match typeof(spec):
		TYPE_INT, TYPE_FLOAT:
			return float(spec)
		TYPE_STRING:
			if spec == "full" and recipient != null and "max_hp" in recipient:
				return float(recipient.max_hp)
			push_error("EffectResolver.magnitude: unknown magnitude '%s'" % spec)
			return 0.0
		TYPE_DICTIONARY:
			if spec.has("base"):
				return float(spec["base"]) + float(spec.get("per_spellpower", 0)) * ctx.power
			if spec.has("min") and spec.has("max"):
				# Through CombatManager so measure mode can pin and record it
				return CombatManager.roll_range(spec["min"], spec["max"])
			if spec.has("pct_of"):
				var pct = spec.get("value", 0)
				var pct_n: float = borrow(pct, ctx, recipient) if typeof(pct) == TYPE_DICTIONARY \
					else float(pct)
				var share: float = _read_source(str(spec["pct_of"]), ctx, recipient) \
					* pct_n / 100.0
				match str(spec.get("round", "")):
					"up":
						share = ceilf(share)
					"down":
						share = floorf(share)
				# `min`: never less than this (Field Repair's 2 Armor at least).
				if spec.has("min"):
					share = maxf(share, float(spec["min"]))
				return share
			if spec.has("from"):
				return borrow(spec, ctx, recipient)
	push_error("EffectResolver.magnitude: cannot read magnitude %s" % [spec])
	return 0.0


## A borrowed magnitude {from, pct?, default?, add?, round?, min?}, worked out
## in that order (EffectVocab documents each key):
##   {"from": "status.value", "default": 5}       the spell's value, else 5
##   {"from": "status.value", "add": 5}           5 plus the spell's value
##   {"from": "event.damage", "pct": 20, "round": "up", "min": 1}
static func borrow(spec: Dictionary, ctx: EffectContext, recipient: Node) -> float:
	var raw: float = _borrowed_raw(str(spec["from"]), ctx, recipient)
	# or_from: the biggest of several sources (snares: Smithing or Thievery).
	for other in spec.get("or_from", []):
		raw = maxf(raw, _borrowed_raw(str(other), ctx, recipient))
	# per: whole divisions first; chance_rest: what is left over is a chance
	# of one more (a crafting yield of 150% is one extra, and half a chance).
	if spec.has("per"):
		var per: float = float(spec["per"])
		var whole: float = floorf(raw / per)
		if bool(spec.get("chance_rest", false)) \
				and CombatManager.roll_under(fmod(raw, per) / per * 100.0):
			whole += 1.0
		raw = whole
	var pct = spec.get("pct", 100)
	var pct_n: float = borrow(pct, ctx, recipient) if typeof(pct) == TYPE_DICTIONARY else float(pct)
	var v: float = raw * pct_n / 100.0
	if raw <= 0.0 and spec.has("default"):
		v = float(spec["default"])
	v += float(spec.get("add", 0))
	match str(spec.get("round", "")):
		"up":
			v = ceilf(v)
		"down":
			v = floorf(v)
	if spec.has("min"):
		v = maxf(v, float(spec["min"]))
	if spec.has("cap"):
		v = minf(v, float(spec["cap"]))
	return v


## The number a borrowed magnitude's `from` names, before pct and the rest.
static func _borrowed_raw(source: String, ctx: EffectContext, recipient: Node) -> float:
	match source:
		"status.value":
			return float(ctx.status_entry.get("value", 0))
		"status.stacks":
			return float(ctx.status_entry.get("stacks", 1))
		"event.damage":
			return float(ctx.event.get("damage", 0))
		"event.heal":
			return float(ctx.event.get("heal", 0))
		"event.resisted":
			# What the carrier's resistance stopped of the hit (`damaged`).
			return float(ctx.event.get("resisted", 0))
		"allies.count":
			# The recipient's living allies, itself left out.
			if recipient == null or not "team" in recipient:
				return 0.0
			var n: int = 0
			for other in CombatManager.all_units:
				if other != recipient and other != null and is_instance_valid(other) and _alive(other) \
						and _same_team(other, recipient):
					n += 1
			return float(n)
		"event.mana_cost":
			return float(ctx.event.get("mana_cost", 0))
		"armor.pieces":
			# Perks P3 (Wear It Well): armour pieces the recipient wears.
			if recipient == null or not "character_data" in recipient:
				return 0.0
			var worn: int = 0
			var equipment: Dictionary = recipient.character_data.get("equipment", {})
			for slot in equipment:
				if ItemSystem.is_armour_slot(str(slot)) \
						and ItemSystem.get_equipped_item(recipient.character_data, str(slot)) != "":
					worn += 1
			return float(worn)
		"trigger.damage_dealt":
			return ctx.damage_dealt
		"allies.hp_lost_pct":
			return allies_hp_lost_pct(ctx.caster)
		"kin_count":
			return float(kin_count(recipient))
		"tile.value":
			return float(ctx.event.get("tile_value", 0))
	var prefix: String = source.get_slice(".", 0)
	var path: String = source.substr(prefix.length() + 1)
	# A sheet's derived number (caster.derived.crafting_yield_pct).
	if path.begins_with("derived."):
		var who: Node = ctx.caster if prefix == "caster" else (recipient if prefix == "target" else ctx.source)
		if who == null or not "character_data" in who:
			return 0.0
		return float(who.character_data.get("derived", {}).get(path.get_slice(".", 1), 0.0))
	match prefix:
		"caster":
			return _read_value_path(path, ctx.caster)
		"target":
			return _read_value_path(path, recipient)
		"source":
			return _read_value_path(path, ctx.source)
	push_error("EffectResolver: cannot borrow from '%s'" % source)
	return 0.0


## The share of their max HP the living units on `unit`'s side have lost,
## averaged (0 to 100). 0 when there is nobody to ask.
static func allies_hp_lost_pct(unit: Node) -> float:
	if unit == null or not "team" in unit:
		return 0.0
	var total: float = 0.0
	var n: int = 0
	for other in CombatManager.all_units:
		if other == null or not is_instance_valid(other) or not _alive(other) \
				or not _same_team(other, unit) or int(other.max_hp) <= 0:
			continue
		total += 100.0 * float(other.max_hp - other.current_hp) / float(other.max_hp)
		n += 1
	return total / float(n) if n > 0 else 0.0


## How many living allies of `unit` are of its kind (the same archetype_id,
## or the same summon template), `unit` left out. 0 for a unit of no kind.
static func kin_count(unit: Node) -> int:
	var kind: String = kind_of(unit)
	if kind == "":
		return 0
	var n: int = 0
	for other in CombatManager.all_units:
		if other != unit and other != null and is_instance_valid(other) and _alive(other) \
				and _same_team(other, unit) and kind_of(other) == kind:
			n += 1
	return n


## A unit's kind: "archetype:<id>" or "summon:<template>", or "".
static func kind_of(unit: Node) -> String:
	if unit == null or not is_instance_valid(unit):
		return ""
	if "character_data" in unit and str(unit.character_data.get("archetype_id", "")) != "":
		return "archetype:" + str(unit.character_data["archetype_id"])
	if unit.has_meta("summon_template"):
		return "summon:" + str(unit.get_meta("summon_template"))
	return ""


## The units a `to` selector names. Area selectors read ctx.area_units and
## judge "ally" and "enemy" by the CASTER's team; `party` is every living unit
## on the caster's team in the fight.
static func recipients(selector: String, ctx: EffectContext) -> Array:
	var out: Array = []
	match selector:
		"target":
			if ctx.target != null:
				out.append(ctx.target)
		"caster":
			if ctx.caster != null:
				out.append(ctx.caster)
		"allies_in_area", "enemies_in_area", "all_in_area":
			for unit in ctx.area_units:
				if unit == null or not _alive(unit):
					continue
				var same: bool = _same_team(unit, ctx.caster)
				if selector == "all_in_area" \
						or (selector == "allies_in_area" and same) \
						or (selector == "enemies_in_area" and not same):
					out.append(unit)
		"party":
			out = _party_units(ctx)
		"leader":
			# The party's leader (its first sheet), wherever it stands.
			var party: Array = CharacterSystem.get_party()
			if not party.is_empty():
				var lead: Node = SheetUnit.of(party[0]) if ctx.container_kind == "world" \
					else ValuePaths.unit_of(party[0])
				if lead != null:
					out.append(lead)
		"random_member":
			var members: Array = _party_units(ctx)
			if not members.is_empty():
				out.append(members[CombatManager.pick_index(members.size())])
		"chooser":
			# Who enabled the choice (an event's blue option); the leader else.
			var chooser = ctx.event.get("chooser", {})
			if chooser is Dictionary and not chooser.is_empty():
				out.append(SheetUnit.of(chooser) if ctx.container_kind == "world" else ValuePaths.unit_of(chooser))
			else:
				out = recipients("leader", ctx)
			out = out.filter(func(u): return u != null)
		"weakest_ally":
			var weakest: Node = null
			var low: float = 2.0
			for unit in [ctx.caster] + ctx.area_units:
				if unit == null or not is_instance_valid(unit) or not _alive(unit) \
						or not _same_team(unit, ctx.caster) or int(unit.max_hp) <= 0:
					continue
				var share: float = float(unit.current_hp) / float(unit.max_hp)
				if share < low:
					low = share
					weakest = unit
			if weakest != null:
				out.append(weakest)
		"touched":
			for unit in ctx.area_units:
				if unit != null and is_instance_valid(unit) and _alive(unit):
					out.append(unit)
		"random_ally_in_area":
			var kin: Array = []
			for unit in ctx.area_units:
				if unit != null and is_instance_valid(unit) and _alive(unit) and unit != ctx.caster \
						and _same_team(unit, ctx.caster):
					kin.append(unit)
			if not kin.is_empty():
				out.append(kin[CombatManager.pick_index(kin.size())])
		"random_enemy_in_area":
			var pool: Array = []
			for unit in ctx.area_units:
				if unit != null and is_instance_valid(unit) and _alive(unit) and unit != ctx.source \
						and not _same_team(unit, ctx.caster):
					pool.append(unit)
			if not pool.is_empty():
				out.append(pool[CombatManager.pick_index(pool.size())])
		"enemy_beside_source":
			if ctx.source != null and is_instance_valid(ctx.source) and "grid_position" in ctx.source:
				var best: Node = null
				var best_d: int = 9999
				for unit in CombatManager.all_units:
					if unit == ctx.source or not _alive(unit) or _same_team(unit, ctx.caster):
						continue
					var d: int = CombatManager._grid_distance(ctx.source.grid_position, unit.grid_position)
					if d <= 1 and d < best_d:
						best_d = d
						best = unit
				if best != null:
					out.append(best)
		"source":
			# A dead source is nobody to answer: no slowing or burning a corpse.
			if ctx.source != null and is_instance_valid(ctx.source) and _alive(ctx.source):
				out.append(ctx.source)
		_:
			push_error("EffectResolver.recipients: unknown selector '%s'" % selector)
	return out


## The creature tags `unit` has, for `target_is` and `bonus_vs`: its data's
## `tags`, plus "boss" when its enemy archetype lists the boss role, plus
## "living" unless it is undead or a construct, plus "summon" when someone
## called it onto the field (Banishing Stake unmakes those).
static func unit_tags(unit: Node) -> Array[String]:
	var tags: Array[String] = []
	if unit == null:
		return tags
	var data: Dictionary = unit.character_data if "character_data" in unit else {}
	for tag in data.get("tags", []):
		tags.append(str(tag))
	if "boss" in _archetype_of(unit).get("roles", []) and not "boss" in tags:
		tags.append("boss")
	if not "undead" in tags and not "construct" in tags and not "living" in tags:
		tags.append("living")
	if "summoner_id" in unit and int(unit.summoner_id) != 0 and not "summon" in tags:
		tags.append("summon")
	return tags


# ── One effect on one recipient ──────────────────────────────────────────────

## Would `effect` get past its own `if`, `chance` and `save` on `unit`? For
## an effect that is not resolved here (an intercept's negate or reflect,
## which the hook acts on): the same three gates _resolve_one asks.
static func gate(effect: Dictionary, ctx: EffectContext, unit: Node) -> bool:
	if unit == null:
		return not (effect.has("if") or effect.has("save"))
	for cond in effect.get("if", []):
		if not _condition_met(cond, ctx, unit):
			return false
	if effect.has("chance") and not CombatManager.roll_under(float(effect["chance"])):
		return false
	if effect.has("save"):
		var roll: Dictionary = _save_roll(effect["save"], ctx, unit)
		if not save_outcome_wanted(str(effect.get("on_save", "fail")), roll):
			return false
	return true

static func _resolve_one(effect: Dictionary, ctx: EffectContext, unit: Node) -> Dictionary:
	var entry: Dictionary = _resolve_one_inner(effect, ctx, unit)
	# `needed` (camp activities): the caller reads it off the log entry.
	if bool(effect.get("needed", false)):
		entry["needed"] = true
	return entry


static func _resolve_one_inner(effect: Dictionary, ctx: EffectContext, unit: Node) -> Dictionary:
	var op: String = str(effect["op"])

	# A position op may have no unit at all (a ground-aimed cast); `if` and
	# `save` need one.
	if unit == null and (effect.has("if") or effect.has("save") or effect.has("on_save")):
		push_error("EffectResolver: %s has `if`/`save` but no target unit" % op)
		return _entry(op, null, false, "no target unit for if/save", 0.0)

	# 2. `if`: every condition must hold. A hold (a lasting fortify, drain,
	# set or multiply) keeps its conditions instead and is counted only while
	# they hold, where the value is read (ValuePaths._hold_counts).
	var is_hold: bool = op == "modify" and str(effect.get("mode", "")) in EffectVocab.HOLD_MODES \
		and not str(effect.get("value", "")).get_slice(".", 0) in EffectVocab.INSTANT_NAMESPACES
	if not is_hold:
		for cond in effect.get("if", []):
			if not _condition_met(cond, ctx, unit):
				return _entry(op, unit, false, "condition %s not met" % [cond], 0.0)

	# 3. `chance`, adjusted by the caster's status-chance bonus as every other
	# chance-to-apply roll is.
	if effect.has("chance"):
		var caster_data: Dictionary = {}
		if ctx.caster != null and "character_data" in ctx.caster:
			caster_data = ctx.caster.character_data
		var chance: float = CombatManager.effective_status_chance(caster_data, float(effect["chance"]))
		if not CombatManager.roll_under(chance):
			return _entry(op, unit, false, "chance", 0.0)

	# 4. `save`: rolled once per recipient, then reused. In a spell the save is
	# the spell's own, rolled by SpellPipeline.save on the first `on_save`.
	if ctx.is_cast() and effect.has("on_save"):
		var spell_roll: Dictionary = _unresisted(effect, ctx, SpellPipeline.save_roll(ctx, unit))
		var spell_wanted: String = str(effect["on_save"])
		if not save_outcome_wanted(spell_wanted, spell_roll):
			return _entry(op, unit, false, "save %s" % _save_word(spell_roll), 0.0)
	elif effect.has("save"):
		var roll: Dictionary = _unresisted(effect, ctx, _save_roll(effect["save"], ctx, unit))
		var wanted: String = str(effect.get("on_save", "fail"))
		if not save_outcome_wanted(wanted, roll):
			return _entry(op, unit, false, "save %s" % _save_word(roll), 0.0)

	# 5. How much: the magnitude, then scale, then bonus_vs.
	var m: float = _scaled_magnitude(effect, ctx, unit)

	# 6. The op.
	match op:
		"damage":
			return _do_damage(effect, ctx, unit, m * _falloff(ctx, unit))
		"heal":
			return _do_heal(ctx, unit, m)
		"modify":
			return _do_modify(effect, ctx, unit, m)
		"status":
			return _do_status(effect, ctx, unit)
		"move":
			return _do_move(effect, ctx, unit)
		"kill":
			return _do_kill(effect, unit)
		"summon":
			return _do_summon(effect, ctx)
		"zone":
			return _do_zone(effect, ctx)
		"resurrect":
			return _do_resurrect(effect, ctx, unit)
		"attack":
			return _do_attack(effect, ctx, unit)
		"pick_one":
			return _do_pick_one(effect, ctx, unit)
		"choose":
			return _do_choose(effect, ctx, unit)
		"examine":
			var seen: bool = ctx.caster != null and CombatManager.examine_unit(ctx.caster, unit)
			return _entry("examine", unit, seen, "" if seen else "nobody to study", 1.0 if seen else 0.0)
		"attune":
			var why: String = CombatManager.attune_charm(unit, str(effect.get("school", "")),
				effect.get("adds", []))
			return _entry("attune", unit, why == "", why, 1.0 if why == "" else 0.0)
		"recruit":
			var won: bool = ctx.caster != null and CombatManager.recruit_unit(ctx.caster, unit)
			return _entry("recruit", unit, won, "" if won else "cannot be won over", 1.0 if won else 0.0)
		"steal_item":
			var taken: String = CombatManager.steal_item_from(ctx.caster, unit) if ctx.caster != null else ""
			return _entry("steal_item", unit, taken != "", "" if taken != "" else "nothing to take",
				1.0 if taken != "" else 0.0)
		"terrain":
			return _do_terrain(effect, ctx)
		"corpse":
			return _do_corpse(effect, unit)
		"raise":
			return _do_raise(effect, ctx, unit)
		"unmark":
			# Nobody marks the recipient any more (Call the Shot's marks).
			if unit == null:
				return _entry("unmark", unit, false, "nobody", 0.0)
			if "is_marked" in unit:
				unit.is_marked = false
			for other in CombatManager.all_units:
				if "marked_target" in other and other.marked_target == unit:
					other.marked_target = null
			return _entry("unmark", unit, true, "", 1.0)
		"strike":
			# The caster's weapon blow (perks P2: the old deals_damage).
			if unit == null or ctx.caster == null:
				return _entry("strike", unit, false, "nobody", 0.0)
			var blow: Dictionary = CombatManager.technique_strike(ctx.caster, unit, effect,
				_falloff(ctx, unit))
			ctx.blows[unit.get_instance_id()] = bool(blow.get("hit", false))
			if bool(blow.get("killed", false)):
				ctx.blow_kills += 1
			if not bool(blow.get("hit", false)):
				return _entry("strike", unit, false, "missed", 0.0)
			ctx.damage_dealt += float(blow.get("damage", 0))
			return _entry("strike", unit, true, "", float(blow.get("damage", 0)))
		"imbue":
			if ctx.caster == null:
				return _entry("imbue", unit, false, "nobody", 0.0)
			var imbued: Dictionary = CombatManager.imbue_next_shot(ctx.caster, str(effect.get("spell", "")))
			return _entry("imbue", ctx.caster, bool(imbued.ok), str(imbued.reason), 1.0 if imbued.ok else 0.0)
		"mark":
			# The caster marks the recipient (Call the Shot): the first ally
			# to hit it gets the mark's bonus.
			if unit == null or ctx.caster == null or not "marked_target" in ctx.caster:
				return _entry("mark", unit, false, "cannot mark", 0.0)
			ctx.caster.marked_target = unit
			if "is_marked" in unit:
				unit.is_marked = true
			CombatManager.combat_log.emit("%s calls the shot on %s!" % [ctx.caster.unit_name, unit.unit_name])
			return _entry("mark", unit, true, "", 1.0)
		"stealth":
			if unit == null or not "is_stealthed" in unit:
				return _entry("stealth", unit, false, "cannot hide", 0.0)
			CombatManager._enter_stealth(unit)
			return _entry("stealth", unit, true, "", 1.0)
		"action":
			if unit == null or not "actions_remaining" in unit:
				return _entry("action", unit, false, "no actions", 0.0)
			var before: int = unit.actions_remaining
			# `beyond_max`: one more than a turn's actions (This Is the Moment).
			var most: int = unit.max_actions + (1 if bool(effect.get("beyond_max", false)) else 0)
			unit.actions_remaining = mini(unit.actions_remaining + int(effect.get("amount", 1)), most)
			return _entry("action", unit, unit.actions_remaining > before, "", float(unit.actions_remaining - before))
		"chant":
			if unit == null or not "active_mantras" in unit or unit.active_mantras.is_empty():
				return _entry("chant", unit, false, "not chanting", 0.0)
			CombatManager.advance_mantras(unit, int(effect.get("advance", 1)))
			return _entry("chant", unit, true, "", float(effect.get("advance", 1)))
		"grant":
			return Grants.apply(effect, ctx, unit)
		"travel":
			return WorldOps.travel(effect, ctx)
		"reveal":
			return WorldOps.reveal(effect, ctx)
		"affect_mob":
			return WorldOps.affect_mob(effect, ctx)
		"first_of":
			# The first branch whose `if` holds on the effect's target; its
			# effects resolve in this context, the rest are skipped.
			for branch in effect.get("of", []):
				var holds: bool = true
				for cond in branch.get("if", []):
					if not _condition_met(cond, ctx, unit):
						holds = false
						break
				if holds:
					var inner: Array[Dictionary] = resolve(branch.get("effects", []), ctx)
					var e: Dictionary = _entry(op, unit, true, "", 0.0)
					e["detail"] = {"effects": inner}
					return e
			return _entry(op, unit, false, "no branch held", 0.0)
		"calm", "purify_karma", "purge_trait", "count", "repair", "teach_spell", "improve_item", \
				"cure", "camp_event", "forage":
			return WorldOps.camp_op(op, effect, ctx, unit)
	push_error("EffectResolver: op '%s' is not built yet" % op)
	return _entry(op, unit, false, "op '%s' not built yet" % op, 0.0)


## What an area's `falloff` leaves of the damage at `unit`'s ring (1.0 when
## the cast's area has none).
static func _falloff(ctx: EffectContext, unit: Node) -> float:
	if unit == null or not ctx.is_cast() or not "grid_position" in unit:
		return 1.0
	var area: Dictionary = ctx.spell.get("area", {})
	if not area.has("falloff") or ctx.caster == null:
		return 1.0
	var aim: Vector2i = ctx.target_pos if ctx.target_pos != EffectContext.NO_POS else unit.grid_position
	return AoEResolver.falloff_at(area, ctx.caster.grid_position, aim, unit.grid_position)


## Does a save that came out as `roll` take the `on_save` branch `wanted`?
##   fail       the save failed (a critical failure is a failure too)
##   pass       it passed
##   crit_fail  it failed by EffectVocab.CRIT_FAIL_MARGIN or more, or the die
##              showed a natural 1
static func save_outcome_wanted(wanted: String, roll: Dictionary) -> bool:
	var passed: bool = bool(roll.get("success", false))
	# A save rolled more than once (`rolls`): fail is every roll failed, pass
	# every roll passed, mixed some of each.
	if roll.has("fails"):
		var fails: int = int(roll["fails"])
		match wanted:
			"fail":
				return fails >= int(roll.get("rolls", 1))
			"pass":
				return fails == 0
			"mixed":
				return fails > 0 and fails < int(roll.get("rolls", 1))
	if wanted == "mixed":
		return false
	match wanted:
		"pass":
			return passed
		"crit_fail":
			return not passed and (int(roll.get("roll", 0)) == 1
				or int(roll.get("margin", 0)) <= -EffectVocab.CRIT_FAIL_MARGIN)
	return not passed


static func _save_word(roll: Dictionary) -> String:
	return "passed" if bool(roll.get("success", false)) else "failed"


## A caster with `statuses_unresistable` lands its statuses through any save:
## for a status it applies, the save counts as failed (not critically).
static func _unresisted(effect: Dictionary, ctx: EffectContext, roll: Dictionary) -> Dictionary:
	if str(effect.get("op", "")) == "status" and str(effect.get("action", "apply")) == "apply" \
			and ctx.caster != null and is_instance_valid(ctx.caster) \
			and StatusRules.has_flag(ctx.caster, "statuses_unresistable"):
		var forced: Dictionary = roll.duplicate()
		forced["success"] = false
		forced["margin"] = mini(int(roll.get("margin", -1)), -1)
		# A save rolled several times (`rolls`) fails at least once: the
		# least failure, as a single save's margin is.
		if forced.has("fails"):
			forced["fails"] = maxi(int(forced["fails"]), 1)
		return forced
	return roll


static func _scaled_magnitude(effect: Dictionary, ctx: EffectContext, unit: Node) -> float:
	var m: float = magnitude(effect.get("amount", 0), ctx, unit)
	if effect.has("scale"):
		var scale: Dictionary = effect["scale"]
		# The amount per step is any magnitude, read for this recipient.
		var step: float = magnitude(scale.get("amount", 0), ctx, unit)
		var grow: float = step * _scale_count(str(scale.get("per", "")), ctx, unit)
		if scale.has("cap"):
			grow = minf(grow, float(scale["cap"]))
		m += grow
	if effect.has("bonus_vs"):
		var tags: Array[String] = unit_tags(unit)
		for tag in effect["bonus_vs"]:
			if str(tag) in tags:
				m *= float(effect["bonus_vs"][tag])
	# A stacking status (stacking.mode "stack") keeps one entry with a
	# `stacks` count; its magnitudes multiply by that count (spec §4.4). A
	# `multiply` compounds instead (Slowed ×0.5 twice is ×0.25, where ×1.0
	# would speed you up), and a `set` is the same number however many times
	# it lands.
	# A measured amount (what a blow or this very list dealt) already holds
	# the stacks that made it, so it is not multiplied again.
	var spec = effect.get("amount", 0)
	var measured: bool = bool(effect.get("_measured", false)) or (typeof(spec) == TYPE_DICTIONARY \
		and str(spec.get("from", "")) in ["event.damage", "trigger.damage_dealt"])
	if ctx.status_entry.has("stacks") and not measured:
		var n: float = float(ctx.status_entry["stacks"])
		match str(effect.get("mode", "")):
			"multiply":
				m = pow(m, n)
			"set", "raise_to":
				pass
			_:
				m *= n
	return m


## The containers that keep a status up by re-applying it each round.
const MAINTAINING_KINDS: Array[String] = ["aura", "zone"]


# ── Ops ──────────────────────────────────────────────────────────────────────

## The containers whose damage below 1 does nothing at all: a status (its
## periodic ticks and its triggers, such as the reflection of a blow that did
## no damage), an aura or a zone. A spell's damage always reaches apply_damage,
## even 0, as it did in stage 1.
const NO_ZERO_DAMAGE_KINDS: Array[String] = ["status", "aura", "zone", "terrain"]


## Typed damage through CombatManager.apply_damage (resistance, absorption and
## on-hit reactions all live there). A split type hits once per part, the
## points shared out by largest remainder (split_amount), so none is lost.
## A SPELL's damage goes through SpellPipeline.damage instead: the spellpower
## bonus, the caster's perks, variance and spell shields (see that file).
## In a NO_ZERO_DAMAGE_KINDS container nothing at all happens for an amount
## below 1, as no status ever dealt zero damage on purpose.
## A status's own damage names no dealer (ctx.anonymous_damage), and a status
## tick gets its applier's damage-over-time bonuses (ctx.dot_tick).
## `plain: true` is damage as written, with none of a spell's additions (no
## spellpower bonus, variance, caster perks or spell shields) and no dealer:
## Deathfog's passed save costs a quarter of the victim's health, no more.
static func _do_damage(effect: Dictionary, ctx: EffectContext, unit: Node, m: float) -> Dictionary:
	var type = effect["type"]
	if unit is SheetUnit:
		return _world_damage(effect, ctx, unit, m)
	# What really comes off is measured, for trigger.damage_dealt.
	var hp_before: int = int(unit.current_hp) if "current_hp" in unit else 0
	if bool(effect.get("plain", false)):
		# At least 1 when anything is owed, as the old passed-save share was
		# (maxi(1, max_hp * pct / 100)).
		if m > 0.0:
			m = maxf(1.0, floorf(m))
		if typeof(type) == TYPE_DICTIONARY:
			var shares: Dictionary = split_amount(int(m), type)
			for part in shares:
				CombatManager.apply_damage(unit, int(shares[part]), str(part))
		else:
			CombatManager.apply_damage(unit, int(m), str(type))
		if "current_hp" in unit:
			ctx.damage_dealt += float(maxi(0, hp_before - int(unit.current_hp)))
		return _entry("damage", unit, true, "", float(int(m)))
	if ctx.container_kind == "spell":
		# `resist_ignore_pct`: that % of what resistance would take off is not
		# taken (Vaporize), the same rule as a strike's (CombatManager.apply_damage).
		CombatManager._resist_pierce_pct = float(effect.get("resist_ignore_pct", 0))
		var dealt: int = SpellPipeline.damage(ctx, unit, m, type)
		CombatManager._resist_pierce_pct = 0.0
		ctx.damage_dealt += float(maxi(0, dealt))
		# `drain`: the caster regains that % of what landed (Life Drain).
		if effect.has("drain") and dealt > 0 and ctx.caster != null and _alive(ctx.caster):
			var back: int = _resource_restore(ctx.caster, "hp",
				int(float(dealt) * float(effect["drain"]) / 100.0))
			if back > 0:
				CombatManager.combat_log.emit("%s drinks %d HP from %s."
					% [ctx.caster.unit_name, back, unit.unit_name])
		return _entry("damage", unit, true, "", float(dealt))
	var dealer: Node = null if ctx.anonymous_damage else ctx.caster
	if ctx.dot_tick and typeof(type) == TYPE_STRING:
		m = float(CombatManager.status_tick_damage(ctx.caster, str(type), int(m)))
	if int(m) <= 0 and ctx.container_kind in NO_ZERO_DAMAGE_KINDS:
		return _entry("damage", unit, false, "no damage", 0.0)
	if typeof(type) == TYPE_DICTIONARY:
		var parts: Dictionary = split_amount(int(m), type)
		for part in parts:
			CombatManager.apply_damage(unit, int(parts[part]), str(part), dealer)
	else:
		CombatManager.apply_damage(unit, int(m), str(type), dealer)
	# What really came off (after resistance, armour and shields).
	if "current_hp" in unit:
		ctx.damage_dealt += float(maxi(0, hp_before - int(unit.current_hp)))
	return _entry("damage", unit, true, "", m)


## Damage to a sheet off the battlefield: its resistances answer it (not a
## `plain` one), then SheetUnit.take_damage, which stops at 1 HP.
static func _world_damage(effect: Dictionary, ctx: EffectContext, unit: SheetUnit, m: float) -> Dictionary:
	var type = effect["type"]
	if int(m) <= 0:
		return _entry("damage", unit, false, "no damage", 0.0)
	var parts: Dictionary = split_amount(int(m), type) if typeof(type) == TYPE_DICTIONARY else {str(type): int(m)}
	var before: int = unit.current_hp
	for part in parts:
		var dmg: int = int(parts[part])
		if not bool(effect.get("plain", false)):
			var resisted: Dictionary = Resistance.resolve(unit, dmg, str(part))
			if int(resisted.get("healed", 0)) > 0:
				unit.heal(int(resisted.healed))
			dmg = int(resisted.get("damage", dmg))
		unit.take_damage(dmg)
	var dealt: int = maxi(0, before - unit.current_hp)
	ctx.damage_dealt += float(dealt)
	return _entry("damage", unit, true, "", float(dealt))


## Share `total` points out over a damage-type split {"fire": 0.5, "black": 0.5}
## so that no point is lost: each part gets the whole points of its share, and
## the points left over go one each to the parts with the largest fractions
## (the first listed on a tie). This is the "largest remainder" method:
##   10 split 0.5/0.5 -> 5 + 5;   7 split 0.5/0.5 -> 4 + 3 (was 3 + 3).
## Returns part -> points, in the split's own order.
static func split_amount(total: int, split: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	var fractions: Array = []           # [fraction, order, part]
	var given: int = 0
	var order: int = 0
	for part in split:
		var exact: float = float(total) * float(split[part])
		var whole: int = int(floor(exact))
		out[part] = whole
		given += whole
		fractions.append([exact - whole, order, part])
		order += 1
	# Largest fraction first; on a tie, the part listed first.
	fractions.sort_custom(func(a, b): return a[0] > b[0] or (a[0] == b[0] and a[1] < b[1]))
	var left: int = total - given
	var i: int = 0
	while left > 0 and not fractions.is_empty():
		out[fractions[i % fractions.size()][2]] += 1
		left -= 1
		i += 1
	return out


## Heal HP (CombatUnit.heal applies healing_pct), then let the heal clear any
## persistent damage whose cleared_by accepts this school and level. A
## status's heal over time, or an aura's or zone's heal, is not a spell's
## heal, so it clears nothing.
## A SPELL's heal goes through SpellPipeline.heal: half the spellpower bonus,
## Healing Waters, Karmic Bond, Lingering Warmth and Purifying Stream.
static func _do_heal(ctx: EffectContext, unit: Node, m: float) -> Dictionary:
	if not unit.has_method("heal"):
		push_error("EffectResolver: %s cannot be healed" % unit)
		return _entry("heal", unit, false, "cannot be healed", 0.0)
	if ctx.container_kind == "spell":
		m = float(SpellPipeline.heal(ctx, unit, m))
	else:
		unit.heal(int(m))
	if ValuePaths.is_party_unit(unit) and not ctx.container_kind in ["status", "aura", "zone"]:
		_clear_damage(unit, "heal", {"school": ctx.all_schools(), "level": ctx.level})
	return _entry("heal", unit, true, "", m)


## The Morrowind effect: change `value` by `mode`. See the table in spec §4.2.
static func _do_modify(effect: Dictionary, ctx: EffectContext, unit: Node, m: float) -> Dictionary:
	var value: String = str(effect["value"])
	var mode: String = str(effect["mode"])
	var ns: String = value.get_slice(".", 0)
	var name: String = value.get_slice(".", 1)

	# Pressure is instant and has no hold: it goes straight to PsychologySystem.
	if ns == "pressure":
		return _do_pressure(unit, name, mode, m)

	# `raise_to`: at least `m`, as a fortify of each member by what it lacks
	# when this lands (a group is its members, each lifted on its own).
	if mode == "raise_to":
		if ctx.hold_source.is_empty() or not "character_data" in unit:
			return _entry("modify", unit, false, "raise_to needs a hold_source and a sheet", 0.0)
		var lifted: float = 0.0
		var members: Array[String] = ValuePaths.expand(value) if ns in ["skills", "attributes"] \
			else [value] as Array[String]
		for member in members:
			var what: String = member.get_slice(".", 1)
			var now: float = float(CharacterSystem.get_effective_skill_level(unit.character_data, what)) \
				if member.begins_with("skill.") \
				else float(CharacterSystem.get_effective_attribute(unit.character_data, what))
			var lack: float = floorf(m) - now
			if lack > 0.0:
				ValuePaths.add_hold(unit, member, "fortify", lack, ctx.hold_source)
				lifted += lack
		return _entry("modify", unit, true, "", lifted)

	# A group target is its members, one after another, with the same effect.
	# The entry reports the members' total.
	if ns in ["skills", "attributes"]:
		if mode in ["fortify", "drain"]:
			# One hold call: add_hold itself expands the group under one source.
			if ctx.hold_source.is_empty():
				push_error("EffectResolver: '%s' %s needs ctx.hold_source (who releases the hold?)"
					% [mode, value])
				return _entry("modify", unit, false, "no hold_source for %s" % mode, 0.0)
			ValuePaths.add_hold(unit, value, mode, m, ctx.hold_source)
			return _entry("modify", unit, true, "", m)
		var members: Array[String] = ValuePaths.expand(value)
		var total: float = 0.0
		var any_applied: bool = false
		var reason: String = ""
		for member in members:
			var each: Dictionary = effect.duplicate()
			each["value"] = member
			var one: Dictionary = _do_modify(each, ctx, unit, m)
			if bool(one.get("applied", false)):
				any_applied = true
				total += float(one.get("amount", 0.0))
			else:
				reason = str(one.get("reason", ""))
		return _entry("modify", unit, any_applied, "" if any_applied else reason, total)

	# Resources move at once and keep no hold.
	if ns == "resource":
		match mode:
			"restore":
				return _entry("modify", unit, true, "", float(_resource_restore(unit, name, int(m))))
			"drain":
				var drained: int = _resource_drain(unit, name, int(m))
				# `overflow_to`: what the pool lacked comes out of another
				# (hp as damage nothing reduces: the Chöd offering's flesh).
				var short: int = int(m) - drained
				if short > 0 and effect.has("overflow_to"):
					var other: String = str(effect["overflow_to"])
					if other == "hp":
						CombatManager.apply_damage(unit, short, "sacrifice")
						CombatManager.combat_log.emit("%s has no more %s to give — %d HP instead."
							% [unit.unit_name, name, short])
					else:
						_resource_drain(unit, other, short)
					drained += short
				return _entry("modify", unit, true, "", float(drained))
			"absorb":
				if ctx.caster == null:
					push_error("EffectResolver: absorb on %s has no caster to give it to" % value)
					return _entry("modify", unit, false, "absorb needs a caster", 0.0)
				var taken: int = _resource_drain(unit, name, int(m))
				_resource_restore(ctx.caster, name, taken)
				if taken > 0:
					CombatManager.combat_log.emit("%s draws %d %s from %s."
						% [ctx.caster.unit_name, taken, name, unit.unit_name])
				return _entry("modify", unit, true, "", float(taken))

	# Persistent harm, and what undoes it.
	if mode == "damage":
		ValuePaths.apply_damage_mode(unit, value, m, effect.get("cleared_by", []),
			"%s:%s" % [ctx.container_kind, ctx.container_id], ctx.source_categories)
		return _entry("modify", unit, true, "", m)
	if mode == "restore":
		if ValuePaths.is_party_unit(unit):
			_clear_damage(unit, "restore", {"value": value, "amount": m})
			return _entry("modify", unit, true, "", m)
		return _entry("modify", unit, true, "", ValuePaths.reduce_damage_holds(unit, value, m))

	# fortify / drain / set / multiply: a hold someone must own.
	if ctx.hold_source.is_empty():
		push_error("EffectResolver: '%s' %s needs ctx.hold_source (who releases the hold?)"
			% [mode, value])
		return _entry("modify", unit, false, "no hold_source for %s" % mode, 0.0)
	# A `live` amount (perks P1) is worked out again each time the value is
	# read (Parry's share of the accuracy it has right now), not once here.
	var live: Dictionary = effect["amount"] if typeof(effect.get("amount", null)) == TYPE_DICTIONARY \
		and bool(effect["amount"].get("live", false)) else {}
	ValuePaths.add_hold(unit, value, mode, m, ctx.hold_source, effect.get("applies_to", {}),
		effect.get("if", []), live)
	return _entry("modify", unit, true, "", m)


## `pressure.<element>`: fortify adds emotional pressure, drain relieves it
## (PsychologySystem.apply_pressure scales it by the character's affinity).
## Only a sheet PsychologySystem keeps state for takes it: one with no
## `emotional_pressure` is refused, and so is an enemy's (the sheet is the same
## shape, so the state exists, but nothing ever runs psychology for it: no
## drift, no crisis UI). Refusal is a reason in the log entry, never an error.
static func _do_pressure(unit: Node, element: String, mode: String, m: float) -> Dictionary:
	var sheet: Dictionary = unit.character_data if "character_data" in unit else {}
	if not sheet.get("emotional_pressure", {}).has(element):
		return _entry("modify", unit, false, "no psychology", 0.0)
	var signed: float = m if mode == "fortify" else -m
	PsychologySystem.apply_pressure(sheet, element, signed)
	return _entry("modify", unit, true, "", signed)


## Apply a status (through CombatManager._apply_status_effect, which holds every
## immunity and resistance check) or run a status operation (remove, steal,
## transfer, convert ... through CombatManager._apply_status_op).
##   {"op":"status","action":"apply","status":"Burning","duration":3}
##   {"op":"status","action":"remove","select":{"names":["Burning"]}}
## `duration` is a number or a word ("spellpower", "combat", "permanent",
## "until_save", "until_destroyed"), the words worked out by
## _calculate_status_duration like a spell's. `stacks` repeats the apply.
static func _do_status(effect: Dictionary, ctx: EffectContext, unit: Node) -> Dictionary:
	var action: String = str(effect["action"])
	if action == "apply":
		var duration: int
		if typeof(effect.get("duration", null)) in [TYPE_INT, TYPE_FLOAT]:
			duration = int(effect["duration"])
		else:
			duration = CombatManager._calculate_status_duration(ctx.caster,
				{"duration": effect.get("duration", "spellpower")}, ctx.power)
		# _apply_status_effect answers false when the status was resisted (an
		# immunity, a talisman, gear, an affliction resistance). The log must
		# say so, or a spell's report claims a status that never landed.
		var landed: bool = false
		# An aura or zone re-applies its status every round to keep it up; it
		# names itself so the status refreshes instead of stacking again
		# (CombatManager._apply_status_effect, `maintainer`). Each of an
		# effect's own `stacks` counts as its own keeper.
		# `value`: put on the entry (a shield's pool), worked out for this unit.
		var value: int = int(magnitude(effect["value"], ctx, unit)) if effect.has("value") else 0
		var keeper: String = ""
		if ctx.container_kind in MAINTAINING_KINDS:
			keeper = "%s:%s" % [ctx.container_kind, ctx.container_id]
		# "event.statuses": each status the triggering spell put on (perks P1).
		var names: Array = ctx.event.get("statuses", []) if str(effect["status"]) == "event.statuses" \
			else [str(effect["status"])]
		for name in names:
			for i in maxi(1, int(effect.get("stacks", 1))):
				var mine: String = keeper if keeper == "" or i == 0 else "%s#%d" % [keeper, i]
				if CombatManager._apply_status_effect(unit, str(name), duration, value, ctx.caster, mine):
					landed = true
		var applied_entry: Dictionary = _entry("status", unit, true, "", float(duration)) if landed \
			else _entry("status", unit, false, "resisted", 0.0)
		applied_entry["detail"] = {"action": "apply", "status": str(effect["status"])}
		return applied_entry
	# Any other action is a status operation (CombatManager._apply_status_op,
	# whose spec is {op, select, on, from, to, ...}). The recipient plays
	# "target": a remove or convert acts on it (`on`), a steal or transfer
	# takes from it unless `from` says otherwise, and `onto` names who
	# receives (a steal's default is the caster).
	var op_spec: Dictionary = effect.duplicate(true)
	op_spec["op"] = action
	for shared in ["action", "to", "if", "chance", "save", "on_save", "onto"]:
		op_spec.erase(shared)
	op_spec["on"] = "target"
	if not op_spec.has("from"):
		op_spec["from"] = "target"
	if effect.has("onto"):
		op_spec["to"] = effect["onto"]
	var result: Dictionary = {"effects_applied": []}
	CombatManager._apply_status_op(ctx.caster, unit, op_spec, result)
	# Each op reports how much it did: `removed` for a remove, `count` for the
	# rest. Nothing done means nothing matched, which the log must not call applied.
	var done: int = 0
	for logged in result.effects_applied:
		done += int(logged.get("removed", logged.get("count", 0)))
	var out: Dictionary
	if done <= 0:
		out = _entry("status", unit, false, "nothing to remove", 0.0)
	else:
		out = _entry("status", unit, true, "", float(done))
	out["detail"] = {"action": action, "count": done}
	if action == "remove":
		ctx.removed += maxi(0, done)
	return out


## Forced movement through CombatManager: push and pull via _apply_push (as a
## spell's `push` block), every other mode via reposition() aimed at the
## context's target tile. A blocked push slams the unit for its blocked_damage,
## in the spell's own damage type (its first damage effect; physical when it
## has none, or outside a spell: SpellPipeline.slam_type).
## A placed mode (scatter, teleport ...) reads how far it may go from `range`,
## which a `move` effect has no field for, so its `tiles` is passed on as the
## range (Heavenly Counterflow's scatter of 2 tiles).
##
## Who moves, and where to:
##   push, pull, scatter   the recipient. A unit that is down (dead or
##                         bleeding out) is not moved: there is nobody left
##                         standing to shove, as a spell's push always said.
##   behind, adjacent, swap   the CASTER, placed relative to the recipient
##                         (Behind You, Burrow, Space Swap): the recipient is
##                         who the caster steps behind, beside, or trades with.
##   teleport              the recipient, to the tile the container was aimed
##                         at (ctx.position()): Blink is `to: caster`.
## A spell's slam names no dealer, as the old push block's never did.
## The entry's `detail` says what happened: {mode, ok, slam, slam_type, lost}.
static func _do_move(effect: Dictionary, ctx: EffectContext, unit: Node) -> Dictionary:
	var spec: Dictionary = effect.duplicate()
	for shared in ["op", "to", "if", "chance", "save", "on_save"]:
		spec.erase(shared)
	var mode: String = str(spec["mode"])
	if spec.has("tiles") and not spec.has("range") and not Repositioning.is_travelled(mode):
		spec["range"] = spec["tiles"]
	var detail: Dictionary = {"mode": mode, "ok": false, "slam": 0, "slam_type": "", "lost": 0}
	if mode in ["push", "pull", "scatter"] and not _alive(unit):
		var down: Dictionary = _entry("move", unit, false, "down", 0.0)
		down["detail"] = detail
		return down
	var moved: Dictionary
	if mode in ["push", "pull"]:
		moved = CombatManager._apply_push(ctx.caster, unit, spec)
		var slam: int = int(moved.get("blocked_damage", 0))
		if slam > 0:
			var slam_type: String = SpellPipeline.slam_type(ctx)
			var dealer: Node = null if ctx.container_kind == "spell" else ctx.caster
			CombatManager.apply_damage(unit, slam, slam_type, dealer)
			CombatManager.combat_log.emit("%s is slammed into an obstacle!" % unit.unit_name)
			detail["slam"] = slam
			detail["slam_type"] = slam_type
		detail["lost"] = int(moved.get("lost", 0))
	elif mode == "dash":
		if ctx.caster == null:
			return _entry("move", unit, false, "no caster to move", 0.0)
		moved = CombatManager.dash_toward(ctx.caster, unit, int(spec.get("tiles", 2)))
	elif mode in CASTER_MOVES:
		if ctx.caster == null:
			return _entry("move", unit, false, "no caster to move", 0.0)
		moved = CombatManager.reposition(ctx.caster, spec, ctx.caster, unit.grid_position)
	elif mode == "teleport":
		var at: Vector2i = ctx.position()
		if at == EffectContext.NO_POS:
			at = unit.grid_position
		moved = CombatManager.reposition(unit, spec, ctx.caster, at)
	else:
		var aim: Vector2i = ctx.target.grid_position if ctx.target != null else unit.grid_position
		moved = CombatManager.reposition(unit, spec, ctx.caster, aim)
	detail["ok"] = bool(moved.get("ok", false))
	var out: Dictionary = _entry("move", unit, bool(moved.get("ok", false)),
		str(moved.get("reason", "")), float(moved.get("moved", 0)))
	out["detail"] = detail
	return out


## Placed modes in which the caster moves, relative to the effect's recipient.
const CASTER_MOVES: Array[String] = ["behind", "adjacent", "swap"]


## Outright death, the same two lines _apply_save_gated uses for instant_kill
## (lethal true damage: the unit starts bleeding out, then dies, as ever).
## `immune` (default ["boss"]) lists creature tags that refuse it: a refused
## kill does nothing at all, says so in the combat log and records "immune".
## (In a spell, a fail-branch kill never gets this far against an immune unit:
## SpellPipeline.save passes it, so it takes the pass branch instead.)
## A unit already bleeding out is finished: it dies at once.
static func _do_kill(effect: Dictionary, unit: Node) -> Dictionary:
	var immune: Array = effect.get("immune", ["boss"])
	var tags: Array[String] = unit_tags(unit)
	for tag in immune:
		if str(tag) in tags:
			CombatManager.combat_log.emit("%s cannot be undone outright." % unit.unit_name)
			return _entry("kill", unit, false, "immune", 0.0)
	if "is_dead" in unit and unit.is_dead:
		return _entry("kill", unit, false, "already dead", 0.0)
	if "is_bleeding_out" in unit and unit.is_bleeding_out:
		CombatManager.combat_log.emit("%s is undone." % unit.unit_name)
		CombatManager._kill_unit(unit)
		return _entry("kill", unit, true, "", 0.0)
	CombatManager.combat_log.emit("%s is undone." % unit.unit_name)
	CombatManager.apply_damage(unit, unit.current_hp + unit.max_hp, "true")
	return _entry("kill", unit, true, "", 0.0)


## A position op's log entry: `to` names what was placed, not a unit.
static func _placed_entry(op: String, what: String, applied: bool, reason: String,
		amount: float) -> Dictionary:
	return {"op": op, "to": what, "applied": applied, "reason": reason, "amount": amount}


## Refuse a position op that has no tile, loudly.
static func _no_position(op: String, what: String) -> Dictionary:
	push_error("EffectResolver: %s '%s' has no position (set ctx.target_pos or ctx.target)" % [op, what])
	return _placed_entry(op, what, false, "no position", 0.0)


## Summon `count` of template `as` for the caster at the context's position
## (the spawner finds the nearest free tile when it is taken). Built from
## CombatManager.summon_budget: in a spell, the spell's level and ctx.power;
## anywhere else, the effect's own `level` and its owner's spell bonus
## without a school term. `budget_pct` (default 100) scales the budget.
## `from: corpse` stands it on the tile of the unit the effect is aimed at
## (ctx.target), which must be dead: Grave Soil raising what fell on it.
static func _do_summon(effect: Dictionary, ctx: EffectContext) -> Dictionary:
	var what: String = str(effect["as"])
	var at: Vector2i = ctx.position()
	if str(effect.get("from", "")) == "corpse":
		if ctx.target == null or _alive(ctx.target):
			return _placed_entry("summon", what, false, "no corpse to raise", 0.0)
		at = ctx.target.grid_position
	if at == EffectContext.NO_POS:
		return _no_position("summon", what)
	# Whose side it fights on, and whose Summoning scales it.
	var owner: Node = ctx.target if str(effect.get("owner", "caster")) == "target" else ctx.caster
	if owner == null:
		push_error("EffectResolver: summon '%s' has no %s to fight for" % [what, effect.get("owner", "caster")])
		return _placed_entry("summon", what, false, "no owner", 0.0)
	var level: int = int(effect.get("level", ctx.level if ctx.is_cast() else 0))
	if level <= 0:
		push_warning("EffectResolver: summon '%s' outside a spell names no level, using 1" % what)
		level = 1
	var bonus: int = ctx.power if ctx.container_kind == "spell" \
		else CombatManager._calculate_spell_bonus(owner, {})
	var budget_pct: float = float(effect.get("budget_pct", 100.0))
	var made: int = 0
	var results: Array = []
	if str(effect.get("from", "")) == "corpses_in_area":
		var area: Array = [at]
		if ctx.is_cast() and ctx.spell.has("area"):
			area = CombatManager.zone_footprint(ctx.spell, ctx.caster, at)
		for body in CombatManager.all_units:
			if not is_instance_valid(body) or _alive(body) or not body.grid_position in area:
				continue
			if "corpse_destroyed" in body and body.corpse_destroyed:
				continue
			var risen: Dictionary = CombatManager._spawn_summoned_unit(owner, what, body.grid_position,
				level, bonus, budget_pct, _spell_schools(ctx))
			results.append(risen)
			if risen.get("success", false):
				made += 1
				body.corpse_destroyed = true
		var raised_out: Dictionary = _placed_entry("summon", what, made > 0,
			"" if made > 0 else "no bodies in the area", float(made))
		raised_out["detail"] = {"spawned": results}
		return raised_out
	# No cap on the count (content editor spec 5.9): earned power stays in.
	# The battlefield's free tiles are the only limit.
	var count: int = maxi(int(magnitude(effect.get("count", 1), ctx, null)), 1)
	if effect.has("max_owned"):
		var serving: int = 0
		for u in CombatManager._get_owned_summons(owner):
			if str(u.get_meta("summon_template", "")) == what:
				serving += 1
		count = mini(count, int(effect["max_owned"]) - serving)
		if count <= 0:
			return _placed_entry("summon", what, false, "already %d serving" % serving, 0.0)
	for i in count:
		var spawned: Dictionary = CombatManager._spawn_summoned_unit(
			owner, what, at, level, bonus, budget_pct, _spell_schools(ctx))
		results.append(spawned)
		if not spawned.get("success", false) and str(spawned.get("reason", "")) == "No space for summon":
			break   # the field is full; the rest would find no tile either
		if spawned.get("success", false):
			made += 1
			var creature: Node = spawned.get("unit", null)
			if creature != null:
				# A lifetime, counted down at each round's end (_tick_decoys).
				if effect.has("duration"):
					creature.set_meta("summon_turns_left", CombatManager.zone_turns(effect, ctx.power))
				# A moving summon strikes with the spell that made it.
				if creature.has_meta("mover"):
					creature.set_meta("mover_spell", ctx.spell)
					creature.set_meta("mover_spell_id", ctx.container_id)
				# `acts_now`: it takes a turn at once (the Roaring One's Rudras).
				if bool(effect.get("acts_now", false)):
					CombatManager.grant_bonus_turn(creature)
	var out: Dictionary = _placed_entry("summon", what, made > 0,
		"" if made > 0 else "no space for summon", float(made))
	# What _spawn_summoned_unit answered for each, for the cast's report.
	out["detail"] = {"spawned": results}
	return out


## The schools of the spell in `ctx`, lower case (a summon's summon_schools).
static func _spell_schools(ctx: EffectContext) -> Array:
	var out: Array = []
	if typeof(ctx.spell) == TYPE_DICTIONARY:
		for school in ctx.spell.get("schools", []):
			out.append(str(school).to_lower())
	return out


## Lay a zone on the ground with CombatManager.place_zone. Footprint and turns
## come from CombatManager.zone_footprint / zone_turns, reading the effect's
## `aoe` and `duration`. In a spell, an effect with no `aoe` of its own covers
## the spell's `area` (Miasma's cloud is the size of its blast).
static func _do_zone(effect: Dictionary, ctx: EffectContext) -> Dictionary:
	var what: String = str(effect["zone"])
	var at: Vector2i = ctx.position()
	if at == EffectContext.NO_POS:
		return _no_position("zone", what)
	var shape_from: Dictionary = effect
	if not effect.has("aoe") and ctx.is_cast() and ctx.spell.has("area"):
		shape_from = ctx.spell
	var tiles: Array = CombatManager.zone_footprint(shape_from, ctx.caster, at)
	if bool(effect.get("sinks", false)):
		tiles = CombatManager.sink_to_low_ground(tiles, at)
	var turns: int = CombatManager.zone_turns(effect, ctx.power)
	# `gate: true`: two linked ends instead of one area, one on the caster's
	# tile and one on the aimed tile (a zone with `pair: gate` puts whoever
	# steps on one end out of the other).
	if bool(effect.get("gate", false)):
		tiles = [at]
		var opened: bool = ctx.caster != null and CombatManager.place_gate(what,
			[ctx.caster.grid_position], [at], ctx.caster, turns)
		var gate_out: Dictionary = _placed_entry("zone", what, opened,
			"" if opened else "the ground will not hold it", 2.0)
		gate_out["detail"] = {"tiles": 2}
		return gate_out
	var placed: bool = CombatManager.place_zone(what, tiles, ctx.caster, turns)
	var out: Dictionary = _placed_entry("zone", what, placed,
		"" if placed else "the ground will not hold it", float(tiles.size()))
	out["detail"] = {"tiles": tiles.size()}
	return out


## Change the ground of the cast's area (the spell's `area`, or the aimed tile
## alone): lay `place` for the zone's rounds, or lift `clear` (and the cloud
## zones, with `clouds`). Placed once per cast, like a zone.
static func _do_terrain(effect: Dictionary, ctx: EffectContext) -> Dictionary:
	var at: Vector2i = ctx.position()
	var what: String = str(effect.get("place", "clear"))
	if at == EffectContext.NO_POS:
		return _no_position("terrain", what)
	# `aoe`: the effect's own footprint (an obstacle otherwise stands on the
	# aimed tile alone; a laid terrain covers the cast's area).
	var own_tiles: Array = []
	if effect.has("aoe") and ctx.caster != null:
		own_tiles = CombatManager.zone_footprint({"aoe": effect["aoe"]}, ctx.caster, at)
	if effect.has("obstacle"):
		# `turns`: it falls down again (and its builder may topple it sooner);
		# `hp`: what it takes to break.
		var hp: int = -1
		if effect.has("hp"):
			hp = maxi(1, int(magnitude(effect["hp"], ctx, null)))
		var built: int = 0
		for tile in (own_tiles if not own_tiles.is_empty() else [at]):
			if CombatManager.leave_obstacle(tile, str(effect["obstacle"]), hp,
					int(effect.get("turns", 0)), ctx.caster):
				built += 1
		return _placed_entry("terrain", str(effect["obstacle"]), built > 0,
			"" if built > 0 else "the tile is taken", float(built))
	if effect.has("topple"):
		var fell: bool = CombatManager.topple_obstacle(at)
		if fell and ctx.caster != null:
			CombatManager.combat_log.emit("%s brings it down." % ctx.caster.unit_name)
		return _placed_entry("terrain", "topple", fell, "" if fell else "nothing standing there",
			1.0 if fell else 0.0)
	if effect.has("break_obstacles"):
		var broke: int = CombatManager.break_obstacles(int(effect["break_obstacles"]))
		return _placed_entry("terrain", "break", broke > 0,
			"" if broke > 0 else "no obstacles to break", float(broke))
	var tiles: Array = [at]
	if not own_tiles.is_empty():
		tiles = own_tiles
	elif ctx.is_cast() and ctx.spell.has("area"):
		tiles = CombatManager.zone_footprint(ctx.spell, ctx.caster, at)
	if effect.has("place"):
		var turns: int = int(effect["turns"]) if effect.has("turns") else CombatManager.zone_turns(ctx.spell, ctx.power)
		var laid: int = CombatManager.lay_terrain(tiles, what, turns, int(effect.get("value", 0)))
		if laid > 0 and ctx.caster != null:
			CombatManager.combat_log.emit("%s fills the ground with %s for %d turns."
				% [ctx.caster.unit_name, what, turns])
		var out: Dictionary = _placed_entry("terrain", what, laid > 0,
			"" if laid > 0 else "no ground to lay it on", float(laid))
		out["detail"] = {"tiles": laid, "turns": turns}
		return out
	var done: Dictionary = CombatManager.clear_terrain(tiles, effect.get("clear", []),
		bool(effect.get("clouds", false)))
	if ctx.caster != null:
		CombatManager.combat_log.emit("%s clears the air." % ctx.caster.unit_name)
	var cleared: Dictionary = _placed_entry("terrain", what, true, "",
		float(int(done.tiles) + int(done.zones)))
	cleared["detail"] = done
	return cleared


## `corpse` with `action: destroy`: the body is gone, so nothing raises it
## (CombatManager's resurrection and every raise read `corpse_destroyed`). Set
## on a living target as well, it takes effect when that target falls: a
## Balefire victim leaves no corpse.
## `raise`: the dead recipient gets up on the caster's side, a copy of itself
## at `hp_pct` (default 50) of its max HP (CombatManager.raise_body).
static func _do_raise(effect: Dictionary, ctx: EffectContext, unit: Node) -> Dictionary:
	if unit == null or ctx.caster == null or _alive(unit):
		return _entry("raise", unit, false, "no body to raise", 0.0)
	var risen: Node = CombatManager.raise_body(ctx.caster, unit, float(effect.get("hp_pct", 50)))
	return _entry("raise", unit, risen != null, "" if risen != null else "no room", 1.0 if risen != null else 0.0)


static func _do_corpse(effect: Dictionary, unit: Node) -> Dictionary:
	if unit == null or not "corpse_destroyed" in unit:
		return _entry("corpse", unit, false, "no body", 0.0)
	match str(effect.get("action", "")):
		"destroy":
			unit.corpse_destroyed = true
			return _entry("corpse", unit, true, "", 1.0)
	return _entry("corpse", unit, false, "unknown action", 0.0)


## Raise the dead through CombatManager._apply_resurrection (tier, hp_pct and
## scope as a spell's `resurrection` block). Applied only if someone rose.
static func _do_resurrect(effect: Dictionary, ctx: EffectContext, unit: Node) -> Dictionary:
	var spec: Dictionary = {"tier": effect["tier"]}
	for key in ["hp_pct", "scope", "cleanse"]:
		if effect.has(key):
			spec[key] = effect[key]
	var result: Dictionary = {"effects_applied": []}
	CombatManager._apply_resurrection(ctx.caster, unit, spec, result)
	var raised: int = 0
	var why: String = ""
	for item in result.effects_applied:
		if item.get("type", "") == "resurrect":
			raised += 1
		else:
			why = str(item.get("reason", ""))
	var out: Dictionary = _entry("resurrect", unit, raised > 0, why, float(raised))
	# _apply_resurrection's own report, one entry per unit raised (or why not).
	out["detail"] = {"reported": result.effects_applied}
	return out


## A `pick_one` group: one of its `of` effects, picked with
## CombatManager.pick_index (so measure mode can pin it), resolved on this
## recipient. The group's `if`, `chance` and save were already asked.
static func _do_pick_one(effect: Dictionary, ctx: EffectContext, unit: Node) -> Dictionary:
	var members: Array = effect["of"]
	var chosen: Dictionary = members[CombatManager.pick_index(members.size())]
	return _resolve_one(chosen, ctx, unit)


## A `choose` group: the option its user picked (the cast's `chosen`, set by
## CombatManager.use_technique), else its `default` (0), resolved on this
## recipient. The AI, and a user who picks nothing, take the default.
static func _do_choose(effect: Dictionary, ctx: EffectContext, unit: Node) -> Dictionary:
	var options: Array = effect["of"]
	var index: int = int(effect.get("default", 0))
	if typeof(ctx.spell) == TYPE_DICTIONARY and ctx.spell.has("chosen"):
		index = int(ctx.spell["chosen"])
	var option: Dictionary = options[clampi(index, 0, options.size() - 1)]
	var any: bool = false
	var total: float = 0.0
	for e in option.get("effects", []):
		var done: Dictionary = _resolve_one(e, ctx, unit)
		if bool(done.get("applied", false)):
			any = true
			total += float(done.get("amount", 0.0))
	return _entry("choose", unit, any, "" if any else "the choice did nothing", total)


## A free weapon attack by the caster at `victim` (the trigger's source), at
## `power_pct` percent damage. It needs the victim alive and within the
## caster's own attack range; out of reach it does nothing and reports so,
## which keeps a stance's per-turn allowance unspent.
static func _do_attack(effect: Dictionary, ctx: EffectContext, victim: Node) -> Dictionary:
	if ctx.caster == null or victim == null:
		return _entry("attack", victim, false, "nobody to attack", 0.0)
	var struck: bool = CombatManager.free_reaction_attack(ctx.caster, victim,
		float(effect.get("power_pct", 100)), ctx.container_id)
	return _entry("attack", victim, struck, "" if struck else "out of reach", 1.0 if struck else 0.0)


## clear_damage on a party unit's character, passing the unit so held entries
## lift at once; if anything changed, recompute the character's derived stats.
static func _clear_damage(unit: Node, kind: String, detail: Dictionary) -> void:
	var character: Dictionary = unit.character_data
	var before: float = _damage_sum(character)
	ValuePaths.clear_damage(character, kind, detail, unit)
	if _damage_sum(character) != before:
		CharacterSystem.update_derived_stats(character)


static func _damage_sum(character: Dictionary) -> float:
	var total: float = 0.0
	for entry in character.get("damaged_values", []):
		total += float(entry.get("amount", 0))
	return total


## temp_hp has no maximum and is not one of ResourceOps' pools, so it is
## handled here; hp / mana / stamina go through ResourceOps.
static func _resource_restore(unit: Node, resource: String, amount: int) -> int:
	if resource == "temp_hp":
		var given: int = maxi(0, amount)
		unit.temp_hp = int(unit.temp_hp) + given
		return given
	return ResourceOps.restore(unit, resource, amount)


static func _resource_drain(unit: Node, resource: String, amount: int) -> int:
	if resource == "temp_hp":
		var taken: int = mini(maxi(0, amount), int(unit.temp_hp))
		unit.temp_hp = int(unit.temp_hp) - taken
		return taken
	return ResourceOps.drain(unit, resource, amount)


# ── Shared-field helpers ─────────────────────────────────────────────────────

## One `if` entry. A string goes to the caster's perk-condition test (with the
## recipient as its target); {"target_has": status or status tag} and
## {"target_is": creature tag} are checked on the recipient.
## A `units_near` condition: the living units of `spec.side` (relative to
## `unit`) within `spec.range` tiles of it, itself left out, optionally only
## those whose sheet carries `spec.tag`, counted against at_least / at_most.
static func _units_near_met(spec: Dictionary, unit: Node) -> bool:
	if unit == null or not "grid_position" in unit or not "team" in unit:
		return false
	var near: Array[Node] = []
	# side "any": both sides (Oiled catches from a burning friend or foe).
	if str(spec["side"]) in ["ally", "any"]:
		near.append_array(CombatManager._get_allies_in_range(unit, int(spec["range"])))
	if str(spec["side"]) in ["enemy", "any"]:
		near.append_array(CombatManager._get_enemies_in_range(unit, int(spec["range"])))
	var n: int = 0
	for other in near:
		if spec.has("tag") and not str(spec["tag"]) in other.character_data.get("tags", []):
			continue
		if spec.has("status") and not (other.has_method("has_status") and other.has_status(str(spec["status"]))):
			continue
		n += 1
	if spec.has("at_least") and n < int(spec["at_least"]):
		return false
	if spec.has("at_most") and n > int(spec["at_most"]):
		return false
	return true


static func _condition_met(cond, ctx: EffectContext, unit: Node) -> bool:
	if typeof(cond) == TYPE_STRING:
		if ctx.caster == null or not ctx.caster.has_method("_perk_condition_met"):
			return false
		# A word about "the target" judged on the carrier itself (a hold's,
		# or inside any_of) means the other unit of the attack in progress.
		return ctx.caster._perk_condition_met(cond, null if unit == ctx.caster else unit)
	var key: String = str(cond.keys()[0])
	var arg: String = str(cond[key])
	match key:
		"target_hp_at_most", "target_hp_above":
			if not "current_hp" in unit:
				return false
			var line: float = magnitude(cond[key], ctx, unit)
			return float(unit.current_hp) <= line if key == "target_hp_at_most" \
				else float(unit.current_hp) > line
		"stacks_at_least":
			return int(ctx.status_entry.get("stacks", 1)) >= int(cond[key])
		"skill_at_least":
			if unit == null or not "character_data" in unit:
				return false
			for skill in cond[key]:
				if CharacterSystem.get_effective_skill_level(unit.character_data, str(skill)) < int(cond[key][skill]):
					return false
			return true
		"supply_at_least":
			for kind in cond[key]:
				if GameState.get_supply(str(kind)) < int(cond[key][kind]):
					return false
			return true
		"flag_at_least":
			for flag in cond[key]:
				var v: Variant = GameState.flags.get(str(flag), 0)
				if not (v is int or v is float) or float(v) < float(cond[key][flag]):
					return false
			return true
		"count_at_least":
			if unit == null or not "character_data" in unit:
				return false
			for counter in cond[key]:
				if int(unit.character_data.get(str(counter), 0)) < int(cond[key][counter]):
					return false
			return true
		"has_unlock":
			return unit != null and "character_data" in unit \
				and CharacterSystem.has_unlock(unit.character_data, arg)
		"caster_has_status":
			return ctx.caster != null and is_instance_valid(ctx.caster) \
				and ctx.caster.has_method("has_status") and ctx.caster.has_status(arg)
		"target_within":
			if ctx.caster == null or not "grid_position" in unit or not "grid_position" in ctx.caster:
				return false
			return CombatManager.spell_distance(ctx.caster.grid_position, unit.grid_position) \
				<= int(cond[key])
		"every_n_turns":
			# turns_active is 0 at a status's first turn start.
			return (int(ctx.status_entry.get("turns_active", 0)) + 1) % maxi(1, int(cond[key])) == 0
		"target_attacked_recently":
			# CombatManager stamps the round of a unit's last attack on it.
			var last: int = int(unit.get_meta("last_attack_round", -99)) if unit.has_meta("last_attack_round") else -99
			var recent: bool = CombatManager.combat_round - last <= 1
			return recent == bool(cond[key])
		"target_summoned_by_caster":
			var owned: bool = ctx.caster != null and "summoner_id" in unit \
				and int(unit.summoner_id) == ctx.caster.get_instance_id()
			return owned == bool(cond[key])
		"target_hp_pct_at_most", "target_hp_pct_above":
			if not "current_hp" in unit or not "max_hp" in unit or int(unit.max_hp) <= 0:
				return false
			var pct: float = 100.0 * float(unit.current_hp) / float(unit.max_hp)
			return pct <= float(cond[key]) if key == "target_hp_pct_at_most" else pct > float(cond[key])
		"target_had_recently":
			if unit.has_method("has_status") and unit.has_status(arg):
				return true
			var ended: Dictionary = unit.get_meta("ended_statuses", {}) if unit.has_meta("ended_statuses") else {}
			return ended.has(arg) and CombatManager.combat_round - int(ended[arg]) <= EffectVocab.RECENT_ROUNDS
		"units_near":
			return _units_near_met(cond[key], unit)
		"any_of":
			for c in cond[key]:
				if _condition_met(c, ctx, unit):
					return true
			return false
		"none_of":
			for c in cond[key]:
				if _condition_met(c, ctx, unit):
					return false
			return true
		"blow_landed":
			# This list's `strike` at the one judged hit (perks P2); judged on
			# somebody it did not strike (the user's own reward), any blow.
			var landed: bool = bool(ctx.blows.get(unit.get_instance_id(), false)) \
				if ctx.blows.has(unit.get_instance_id()) else ctx.blows.values().has(true)
			return landed == bool(cond[key])
		"blow_killed":
			return (ctx.blow_kills > 0) == bool(cond[key])
		"removed_any":
			return (ctx.removed > 0) == bool(cond[key])
		"target_is_self":
			return (unit == ctx.caster) == bool(cond[key])
		"target_has_flag":
			return StatusRules.has_flag(unit, arg)
		"source_fell":
			var fell: bool = ctx.source != null and is_instance_valid(ctx.source) \
				and ctx.source.has_method("is_alive") and not ctx.source.is_alive()
			return fell == bool(cond[key])
		"stat_at_most":
			var stat_name: String = str(cond[key].keys()[0])
			return unit != null and unit.has_method("get_" + stat_name) \
				and float(unit.call("get_" + stat_name)) <= float(cond[key].values()[0])
		"spell_did":
			return arg in ctx.event.get("did", [])
		"spell_damage_type":
			return str(ctx.event.get("damage_type", "")) == arg
		"spell_area":
			return bool(ctx.event.get("area", false)) == bool(cond[key])
		"examined":
			# Perks P3 Task 5: the one judged was examined this fight by the
			# side of the effect's caster (Know the Pattern).
			var seen: bool = unit != null and is_instance_valid(unit) and ctx.caster != null \
				and "team" in ctx.caster and ctx.caster.team in (unit.get_meta("examined_by_teams", []) as Array)
			return seen == bool(cond[key])
		"summon_school":
			# Perks P3 Task 4: the one judged is a summon called by a spell of
			# this school (a summons. hold lent to it: "Black summons gain").
			return unit != null and is_instance_valid(unit) \
				and arg.to_lower() in (unit.get_meta("summon_schools", []) as Array)
		"spell_tag":
			# Perks P3: the spell in the event (spell_lands, casts) carries the tag.
			return arg in (ctx.event.get("spell", {}) as Dictionary).get("tags", [])
		"damage_at_least_pct_of_hp":
			# Perks P3 (Breaking Point): the event's damage against the max HP
			# of the unit it struck (a hit trigger's source).
			var struck: Node = ctx.source if ctx.source != null and is_instance_valid(ctx.source) else unit
			if struck == null or not "max_hp" in struck or int(struck.max_hp) <= 0:
				return false
			return float(ctx.event.get("damage", 0)) * 100.0 >= float(cond[key]) * float(struck.max_hp)
		"hits_on_target_at_least":
			# Perks P3 (Perfect Pressure): the carrier's landed hits on the
			# judged unit (the other unit of the attack, in a hold) this fight.
			var judged: Node = unit
			if ctx.caster != null and unit == ctx.caster and "perk_attack_target" in ctx.caster:
				judged = ctx.caster.perk_attack_target
			if judged == null or not is_instance_valid(judged) or ctx.caster == null \
					or not "hits_on_target" in ctx.caster:
				return false
			return int(ctx.caster.hits_on_target.get(judged.get_instance_id(), 0)) >= int(cond[key])
		"round_at_most":
			return CombatManager.combat_round <= int(cond[key])
		"source_has":
			return ctx.source != null and is_instance_valid(ctx.source) and ctx.source.has_method("has_status") \
				and ctx.source.has_status(arg)
		"has_resource":
			var res: String = str(cond[key].keys()[0])
			var have: float = float(unit.current_hp) if res == "hp" else float(ResourceOps.current(unit, res))
			return have >= float(cond[key].values()[0])
		"against":
			# The other unit of the attack in progress, as the one judged.
			var other: Node = ctx.caster.perk_attack_target \
				if ctx.caster != null and "perk_attack_target" in ctx.caster else null
			if other == null or not is_instance_valid(other):
				return false
			for c in cond[key]:
				if not _condition_met(c, ctx, other):
					return false
			return true
		"offhand_wielding":
			if not "character_data" in unit:
				return false
			var off_id: String = ItemSystem.get_equipped_item(unit.character_data, "weapon_off")
			return off_id != "" and str(ItemSystem.get_item(off_id).get("type", "")) == arg
		"target_status_count":
			var count: int = 0
			if not cond[key].has("names") and "status_effects" in unit:
				# Any status — not what the sheet owns (a perk's, an upgrade's).
				for e in unit.status_effects:
					if not StatusRules.is_sheet_status(str(e.get("status", ""))):
						count += 1
			for n in cond[key].get("names", []):
				if unit.has_method("has_status") and unit.has_status(str(n)):
					count += 1
			return count >= int(cond[key].get("at_least", 1))
		"target_in_terrain":
			if CombatManager.combat_grid == null or not "grid_position" in unit:
				return false
			var fx: Dictionary = CombatManager.combat_grid.get_terrain_effect(unit.grid_position)
			return int(fx.get("effect", 0)) == int(CombatGrid.TerrainEffect.get(arg.to_upper(), -1))
		"target_has":
			if StatusOps.is_tag(arg):
				return not StatusOps.select(unit, {"tag": arg},
					CombatManager.get_all_status_definitions()).is_empty()
			return unit.has_method("has_status") and unit.has_status(arg)
		"target_is":
			return arg in unit_tags(unit)
		"target_lacks":
			return not _condition_met({"target_has": arg}, ctx, unit)
		"target_has_status":
			return unit.has_method("has_status") and unit.has_status(arg)
		"target_side":
			# Judged against the caster's team, as the *_in_area selectors are.
			var ally: bool = _same_team(unit, ctx.caster)
			return ally if arg == "ally" else not ally
		"spell_school":
			# The spell that set a `casts` trigger off carries its schools in
			# the event ("fire", "sorcery"...), lower case.
			return arg.to_lower() in ctx.event.get("schools", [])
	push_error("EffectResolver: unknown condition %s" % [cond])
	return false


## The save against `unit` for this container, rolling it the first time.
## A tier save's DC is built on the caster's `dc_stat` (Focus by default, as
## spell saves are). The caster's Ritual (CombatManager.status_save_dc_bonus)
## raises it when a status rides on the save (_tier_save_gates_status), the
## same rule a spell's own save follows (SpellPipeline.save_gates_status).
##
## A save with a fixed `dc` (an aura's or zone's) uses that number plus the
## caster's status-chance bonus (CombatManager.status_save_dc_bonus), minus
## `dc_drop_per_pass` for every time this recipient has passed this container's
## save before. The passes are remembered on the recipient, in
## `aura_save_passes` keyed by the container id, so Shining Mirage wears out
## against whoever keeps their head and against nobody else.
static func _save_roll(save: Dictionary, ctx: EffectContext, unit: Node) -> Dictionary:
	var key: int = unit.get_instance_id()
	if not ctx.save_result.has(key):
		var stat: String = str(save.get("stat", ""))
		if save.has("dc"):
			var passes: int = int(unit.aura_save_passes.get(ctx.container_id, 0)) \
				if "aura_save_passes" in unit else 0
			var dc: int = int(save["dc"]) - passes * int(save.get("dc_drop_per_pass", 0)) \
				+ CombatManager.status_save_dc_bonus(ctx.caster) \
				+ int(save.get("dc_per_stack", 0)) * int(ctx.status_entry.get("stacks", 0))
			var roll: Dictionary = SaveSystem.roll(unit, stat, maxi(1, dc))
			if roll.success and "aura_save_passes" in unit:
				unit.aura_save_passes[ctx.container_id] = passes + 1
			ctx.save_result[key] = roll
		else:
			var ritual: int = CombatManager.status_save_dc_bonus(ctx.caster) \
				if _tier_save_gates_status(ctx) else 0
			var dc: int = SaveSystem.dc_for(ctx.caster, str(save.get("dc_stat", "focus")).to_lower(),
				str(save.get("tier", "medium")), ritual)
			ctx.save_result[key] = SaveSystem.roll(unit, stat, dc)
	return ctx.save_result[key]


## True when one of the container's effects with its own `save` applies a
## status on a failed save (on_save "fail", the default): then Ritual, which
## makes statuses land more often, raises the DC.
static func _tier_save_gates_status(ctx: EffectContext) -> bool:
	for effect in ctx.effects:
		if typeof(effect) == TYPE_DICTIONARY and effect.has("save") \
				and str(effect.get("op", "")) == "status" \
				and str(effect.get("action", "")) == "apply" \
				and str(effect.get("on_save", "fail")) == "fail":
			return true
	return false


## How many times a `scale` applies ("per" in EffectVocab.SCALE_PER).
static func _scale_count(per: String, ctx: EffectContext, unit: Node) -> float:
	if per.begins_with(EffectVocab.SCALE_STATUS_STACK_PREFIX):
		var wanted: String = per.trim_prefix(EffectVocab.SCALE_STATUS_STACK_PREFIX).to_lower()
		var stacks: int = 0
		for entry in unit.status_effects:
			if str(entry.get("status", "")).to_lower() == wanted:
				# One entry per stack (the old `stackable`), or one entry
				# carrying a `stacks` count (stacking.mode "stack").
				stacks += int(entry.get("stacks", 1))
		return float(stacks)
	match per:
		"spellpower":
			return float(ctx.power)
		"turn_active":
			# Turns the status running this effect has been on: 0 on its
			# first tick. Only a status's own effects have an entry to read.
			if ctx.status_entry.is_empty():
				push_error("EffectResolver: scale per 'turn_active' outside a status")
				return 0.0
			return float(ctx.status_entry.get("turns_active", 0))
		"debuff_on_target", "buff_on_target":
			var polarity: String = "negative" if per == "debuff_on_target" else "positive"
			var defs: Dictionary = CombatManager.get_all_status_definitions()
			var n: int = 0
			for entry in unit.status_effects:
				if defs.get(str(entry.get("status", "")), {}).get("polarity", "") == polarity:
					n += 1
			return float(n)
		"ally_in_area":
			var n: int = 0
			for other in ctx.area_units:
				if other != null and other != ctx.caster and _alive(other) \
						and _same_team(other, ctx.caster):
					n += 1
			return float(n)
	push_error("EffectResolver: unknown scale per '%s'" % per)
	return 0.0


## The number a pct_of names. "target.<derived>" reads the recipient,
## "caster.<derived>" the caster; anything else is a value path on the recipient.
static func _read_source(source: String, ctx: EffectContext, recipient: Node) -> float:
	var unit: Node = recipient
	var key: String = source
	if source.begins_with("target."):
		key = source.trim_prefix("target.")
	elif source.begins_with("caster."):
		unit = ctx.caster
		key = source.trim_prefix("caster.")
	else:
		return _read_value_path(source, unit)
	if unit == null:
		return 0.0
	# `<unit>.sheet.<stat>` (perks P1): the character sheet's number, never
	# the getter's, so a hold on a stat can be a share of that stat.
	if key.begins_with("sheet."):
		if not "character_data" in unit:
			return 0.0
		return float(unit.character_data.get("derived", {}).get(key.trim_prefix("sheet."), 0))
	if key in unit:                         # max_hp, max_mana ... live on the unit
		return float(unit.get(key))
	if unit.has_method("get_" + key):       # get_dodge(), get_spellpower() ...
		return float(unit.call("get_" + key))
	return float(unit.character_data.get("derived", {}).get(key, 0))


static func _read_value_path(path: String, unit: Node) -> float:
	if unit == null:
		return 0.0
	var name: String = path.get_slice(".", 1)
	match path.get_slice(".", 0):
		"resource":
			if name == "temp_hp":
				return float(unit.temp_hp)
			return float(ResourceOps.current(unit, name))
		"stat":
			return float(unit.call("get_" + name)) if unit.has_method("get_" + name) else 0.0
		"attribute":
			# Effective, like "skill." below: an amount that scales with
			# attribute.focus sees a Focus hold.
			return float(CharacterSystem.get_effective_attribute(unit.character_data, name))
		"skill":
			return float(CharacterSystem.get_effective_skill_level(unit.character_data, name))
		"resist":
			return Resistance.total(unit, name)
		"affinity":
			return float(PerkSystem.calculate_element_affinity(unit.character_data, name))
	push_error("EffectResolver: cannot read value path '%s'" % path)
	return 0.0


# ── Small helpers ────────────────────────────────────────────────────────────

## The enemy archetype `unit` was built from, or {}. Read by id; the name kept
## in unit_archetype is only a fallback, since several archetypes could share it.
static func _archetype_of(unit: Node) -> Dictionary:
	if EnemySystem == null:
		return {}
	var data: Dictionary = unit.character_data if "character_data" in unit else {}
	var id: String = str(data.get("archetype_id", ""))
	if id != "" and EnemySystem.archetypes.has(id):
		return EnemySystem.archetypes[id]
	if "unit_archetype" in unit and str(unit.unit_archetype) != "":
		for arch in EnemySystem.archetypes.values():
			if str(arch.get("name", "")) == str(unit.unit_archetype):
				return arch
	return {}


static func _same_team(a: Node, b: Node) -> bool:
	return b != null and "team" in a and "team" in b and a.team == b.team


static func _alive(unit: Node) -> bool:
	if unit.has_method("is_alive"):
		return unit.is_alive()
	return not ("is_dead" in unit and unit.is_dead)


static func _entry(op: String, unit: Node, applied: bool, reason: String, amount: float) -> Dictionary:
	var who: String = ""
	if unit != null:
		who = str(unit.unit_name) if "unit_name" in unit else str(unit)
	return {"op": op, "to": who, "applied": applied, "reason": reason, "amount": amount}
