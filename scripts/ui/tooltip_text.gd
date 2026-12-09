class_name TooltipText
## TooltipText - builds the words that go inside hover tooltips.
##
## Every function here is static and returns a plain String, so the UI code
## only has to do `some_label.tooltip_text = TooltipText.status(...)` and the
## project-wide tooltip theme (resources/themes/global_theme.tres) does the
## drawing. Keeping the text-building in one place, away from the nodes, also
## means a headless verifier can build the same strings with real data and
## check them without ever opening a window — see tools/verify_tooltips.gd.
##
## Nothing here invents rules. Each line is read from data (statuses.json,
## equipment_tables.json, spells.json) or mirrors a rule the combat code
## actually applies, with a comment saying where that rule lives.


# ============================================
# STATUS EFFECTS
# ============================================

## A status says what it does as effects (spec §4.4): `while_active`
## modifies, `periodic` ticks, `triggers`, a `save`, a `spread`. Each line here
## is worded from those effects themselves (the describe_* functions below),
## so the tooltip can only say what the game does.

## Readable wording for a status's `flags` (the yes/no rules it switches on),
## one entry for EVERY name in EffectVocab.FLAGS (verify_tooltips'
## every_flag_has_words fails on a flag without one). `immune:<x>` is worded
## by describe_flags() itself. tools/content/sections/statuses.py reads this
## same dictionary for CONTENT.md, so a wording is changed here, once.
const FLAG_LABELS: Dictionary = {
	"disengages": "Moves without provoking reactions",
	"ranged_keeps_stealth": "Ranged attacks and spells do not break stealth unless spotted",
	"chain_redirects": "When an arm's blow kills, the rest strike a new foe",
	"chants_through_casting": "Casting does not break its chant",
	"stays_hidden": "Stays hidden when an invisibility runs out",
	"stands_fast": "Once a fight, stops at a quarter of its HP with its armour doubled",
	"treats_wounds": "Its medical items may also treat a wound",
	"attack_breaks_invisibility": "Breaks on attacking",
	"attack_damage_buff_when_ally_dies": "Hits harder when an ally dies",
	"attacks_closest_creature": "Attacks the closest creature",
	"attacks_have_miss_chance": "Its attacks may miss",
	"breaks_concentration": "Breaks concentration",
	"breaks_on_damage_from_source": "Ends if the one who caused it hurts it",
	"breaks_on_offensive_action": "Breaks on any offensive action",
	"can_move_through_enemies": "Can move through enemies",
	"cannot_act": "Cannot act",
	"cannot_attack": "Cannot attack",
	"cannot_be_targeted": "Cannot be targeted",
	"cannot_cast": "Cannot cast spells",
	"cannot_deal_physical": "Cannot deal physical damage",
	"cannot_die": "Cannot die",
	"cannot_flee": "Cannot flee the fight",
	"cannot_make_weapon_attacks": "Cannot make weapon attacks",
	"cannot_move": "Cannot move",
	"cannot_target_enemies": "Cannot target enemies",
	"cannot_target_spells": "Can aim spells only at touch range",
	"cannot_use_ranged": "Cannot use ranged attacks",
	"charm_chance_on_enemy_melee_approach": "May charm enemies that approach in melee",
	"copies_absorb_attacks": "Its copies absorb attacks",
	"counts_as_demoralized": "Counts as demoralized",
	"taunting": "Draws enemies to it first",
	"guarded": "A blow at it may strike whoever guards it instead",
	"spells_unresisted": "Its next spell answers to no resistance",
	"crit_vulnerability": "Vulnerable to critical hits",
	"damage_on_move_attempt": "Takes damage when it tries to move",
	"death_resistance": "Resists death",
	"enters_stealth": "Slips into stealth",
	"karma_sight": "Sees how choices weigh on karma",
	"see_through_smoke": "Sees through smoke",
	"conceals_party": "Hides the party from creatures on the map",
	"no_critical_fail": "A natural 1 is not an automatic failure on its saves",
	"statuses_unresistable": "The statuses it applies cannot be resisted",
	"buffs_undispellable": "Its buffs cannot be dispelled or removed",
	"debuffs_uncleansable": "Its debuffs cannot be cleansed or removed",
	"buffs_suppressed": "Its buffs do nothing",
	"commands_the_dead": "Its summons act at once; slain foes nearby may rise for it",
	"empowers_next_summon": "Its next summon spends this (the status ends)",
	"joins_caster_side": "Fights for whoever bound it",
	"knocked_back": "Knocked a tile back from whoever did it",
	"random_spells": "Casts its spells at random",
	"pierces_all_resistance": "Its damage ignores every resistance",
	"pierces_magic_resistance": "Its magic damage ignores magic resistance",
	"walks_on_water": "Walks on water as on dry ground",
	# Perks P3
	"ignores_difficult_terrain": "Crosses difficult ground as open ground",
	"cannot_be_flanked": "Cannot be flanked",
	"warms_relationships": "The party warms to it after the fight",
	"joins_party_after_combat": "Joins the party if it lives through the fight",
	"disengaged_from_combat": "Is out of the fight",
	"flee_from_source": "Flees from whoever caused it",
	"focus_save_on_damage": "Focus save on each hit, or lose actions",
	"forced_movement_toward_target": "Is drawn toward its target",
	"grants_extra_action": "Grants an extra action",
	"grants_flight": "Can fly",
	"grants_stealth": "Hidden from sight",
	"hp_cannot_drop_below_1": "HP cannot drop below 1",
	"hp_shield": "Damage is taken from a shield first",
	"ignores_allegiance": "Ignores who is friend or foe",
	"immune_to_ground_effects": "Immune to ground effects",
	"immune_to_melee_unless_flyer": "Immune to melee, except from flyers",
	"immune_to_ranged": "Immune to ranged attacks",
	"immune_to_terrain_hazards": "Immune to terrain hazards",
	"immune_to_water_terrain": "Immune to water terrain",
	"increase_burning_damage_dealt": "Burning damage it deals is increased",
	"lifesteals_on_hit": "Heals from the damage it deals",
	"loses_flight": "Cannot fly",
	"must_attack_taunter": "Must attack whoever taunted it",
	"next_attack_misses": "Its next attack misses",
	"next_ranged_guaranteed_hit": "Its next ranged attack always hits",
	"prevents_teleportation": "Cannot teleport",
	"prone_chance_on_movement": "May fall prone when moving",
	"random_movement": "Moves randomly",
	"random_target": "Attacks random targets",
	"ranged_damage_reduction": "Takes less damage from ranged attacks",
	"remove_all_debuffs": "Removes every debuff when applied",
	"return_on_death_next_turn": "Returns next turn if it dies",
	"riposte_next_sword_attack": "Ripostes its next sword attack",
	"rooted": "Rooted in place",
	"share_healing_75_percent": "Shares 75% of healing with its bond",
	"skip_next_action": "Loses 1 action",
	"skip_turn": "Skips next turn",
	"spell_damage_reduction": "Takes less damage from spells",
	"stealth_bonus": "Harder to spot",
	"reveals": "Pulled out of stealth",
	"see_through_stealth": "Sees through stealth and invisibility",
	"stun_chance_on_hit": "Its hits may stun",
	"treats_caster_as_ally": "Treats the caster as an ally",
	"will_not_attack": "Will not attack",
	"will_not_attack_caster": "Will not attack the caster",
}

## The word the header shows for each polarity.
const POLARITY_WORDS: Dictionary = {"positive": "buff", "negative": "debuff"}

## How a trigger's `on` reads, as the start of its line. A `struck` or
## `attacked_in_melee` with reach 1 reads "in melee" (see _when_words).
const TRIGGER_WORDS: Dictionary = {
	"expire": "When it runs out",
	"turn_start": "At the start of its turn",
	"turn_end": "At the end of its turn",
	"applied": "When it comes on",
	"struck": "When struck",
	"hit": "When it hits",
	"attacked_in_melee": "When attacked in melee",
	"incoming_attack": "When attacked",
	"incoming_spell": "When targeted by a spell",
	"enemy_enters_reach": "When an enemy comes within reach",
	"ally_threatened": "When an ally is threatened",
	"damaged": "When it takes damage",
	"enemy_damaged": "When an enemy takes damage",
	"dodged": "When a melee blow misses it",
	"misses": "When its attack misses",
	"enemy_leaves_reach": "When an enemy leaves its reach",
	"spell_lands": "When its spell lands",
	"casts": "When it casts a spell",
	"ally_downed": "When an ally falls",
}

## Who `to: "source"` is, by what set the trigger off.
const SOURCE_WORDS: Dictionary = {
	"struck": "the attacker", "attacked_in_melee": "the attacker",
	"incoming_attack": "the attacker", "incoming_spell": "the caster",
	"hit": "the unit it hit", "enemy_enters_reach": "the enemy that came close",
	"ally_threatened": "the threatening enemy", "damaged": "whoever hurt it",
	"enemy_damaged": "the enemy hurt", "dodged": "the attacker",
	"misses": "the unit it missed", "enemy_leaves_reach": "the enemy that left",
	"spell_lands": "the unit it landed on", "ally_downed": "the fallen ally",
}

## What a `periodic` effect's `when` reads as.
const PERIODIC_WORDS: Dictionary = {
	"turn_start": "at the start of each turn", "turn_end": "at the end of each turn",
}


## Full tooltip for ONE status on a unit.
##
## `status_name` is the statuses.json name ("Burning"). `entry` is the live
## entry from unit.status_effects — {status, duration, value, ...} — which is
## where the REMAINING duration lives; pass {} to describe the status in the
## abstract. `def` is the statuses.json definition; when it is left empty it
## is fetched from CombatManager, which holds the loaded table.
static func status(status_name: String, entry: Dictionary = {}, def: Dictionary = {}) -> String:
	if def.is_empty():
		def = CombatManager.get_status_definition(status_name)
	var lines: Array[String] = []

	# Header: the name, then whether it helps or hurts ("buff" / "debuff"),
	# from the status's polarity.
	var header: String = status_name.replace("_", " ")
	var kind: String = str(POLARITY_WORDS.get(str(def.get("polarity", "")), ""))
	if kind != "":
		header += " (%s)" % kind
	lines.append(header)

	# Description, where statuses.json has one (39 of 187 do).
	var description: String = str(def.get("description", ""))
	if description != "":
		lines.append(description)

	# Remaining duration.
	var duration_line: String = _status_duration_line(entry, def)
	if duration_line != "":
		lines.append(duration_line)

	# Stacks (stacking is the default): the bullets below are per stack.
	var stacks: int = int(entry.get("stacks", 1))
	if stacks > 1:
		lines.append("×%d stacks (the numbers below are for one)" % stacks)

	# What it does, one bullet per effect token.
	for bullet in _status_effect_bullets(entry, def):
		lines.append("  • " + bullet)

	# What it does to others: hitting back, a field around the bearer, and
	# jumping to neighbours. Each is structured data on the status.
	for trigger_line in _status_trigger_lines(entry, def):
		lines.append(trigger_line)
	for aura_line in _status_aura_lines(def):
		lines.append(aura_line)
	var cures: Array[String] = []
	for cure in def.get("cured_by", []):
		if cure.has("damage"):
			cures.append("%s damage" % DamageType.display_name(str(cure["damage"])).to_lower())
		elif cure.has("status"):
			cures.append(str(cure["status"]).replace("_", " "))
	if not cures.is_empty():
		lines.append("Ended by " + ", ".join(cures))
	var spread_line: String = _status_spread_line(def.get("spread", {}))
	if spread_line != "":
		lines.append(spread_line)

	# How to get rid of it. The save is rolled as the carrier's turn comes
	# round (`when: turn_start`), i.e. at the end of the turn it lost.
	var own_save: Dictionary = def.get("save", {})
	if not own_save.is_empty():
		var when: String = " at end of turn" if str(own_save.get("when", "")) == "turn_start" else ""
		lines.append("Save: %s%s" % [str(own_save.get("stat", "")).capitalize(), when])
	# The line says what the code does: a dispel takes every `magical` status,
	# and a cleanse takes every negative `magical` one (StatusOps selectors
	# `all_negative` / `negative`). `cleansable` is only the old design word
	# and is not read here.
	var cats: Array = def.get("categories", [])
	if not "magical" in cats:
		lines.append("Cannot be dispelled")
	else:
		var methods: Array[String] = ["dispel"]
		if str(def.get("polarity", "")) == "negative":
			methods.append("cleanse")
		lines.append("Removed by: " + ", ".join(methods))

	return "\n".join(lines)


## Several statuses at once — the little icon row over a unit's head shows
## all of them in one label, so its tooltip lists all of them.
static func status_list(entries: Array) -> String:
	var blocks: Array[String] = []
	for entry in entries:
		blocks.append(status(str(entry.get("status", "?")), entry))
	return "\n\n".join(blocks)


## "3 turns remaining", "Permanent", or "" when nothing useful can be said.
## The kind comes from the status's `duration`; the remaining count from the entry.
static func _status_duration_line(entry: Dictionary, def: Dictionary) -> String:
	var duration_type: String = str(def.get("duration", {}).get("kind", "turns"))
	match duration_type:
		"permanent":
			return "Permanent"
		"until_save":
			return "Lasts until saved against"
		"until_destroyed":
			return "Lasts until destroyed"
		"instant":
			return ""
	var remaining: int = int(entry.get("duration", 0))
	if remaining > 0:
		return "%d turn%s remaining" % [remaining, "" if remaining == 1 else "s"]
	# Describing the status with no live entry: fall back to its default.
	var default_turns: int = int(def.get("duration", {}).get("base", 0))
	if entry.is_empty() and default_turns > 0:
		return "Usually lasts %d turn%s" % [default_turns, "" if default_turns == 1 else "s"]
	return ""


## The bullets under a status's header, every one worded by a describe_*
## function from the status's own fields: what it holds while on, what it does
## each turn, and the yes/no rules it switches on. (What it does when
## something happens to it is _status_trigger_lines.)
static func _status_effect_bullets(entry: Dictionary, def: Dictionary) -> Array[String]:
	var bullets: Array[String] = []
	var groups: Array[PackedStringArray] = [
		describe_effects(def.get("while_active", []), entry),
		describe_periodic(def.get("periodic", {}), entry),
		describe_flags(def.get("flags", [])),
	]
	for group in groups:
		for line in group:
			if not line in bullets:
				bullets.append(line)
	return bullets


# ============================================
# THE EFFECT LANGUAGE IN WORDS
# ============================================
#
# describe_effects, describe_flags, describe_periodic and describe_triggers
# turn the shared effect language (scripts/effects/effect_vocab.gd) into
# sentences. A status's tooltip is built from nothing else, and a spell's will
# be too (stage 3). tools/content/sections/statuses.py is a Python port of the
# parts statuses.json uses, for the CONTENT.md context line: change a wording
# here and change it there.

## One sentence per effect, in the order given. `entry` is the live status
## entry (its `value` and `stacks` are what a borrowed magnitude reads); pass
## {} to describe in the abstract, which says where a number is a default.
## `on` is the trigger the effects answer, so `to: "source"` can be named
## ("the attacker") and event.damage read as damage taken or dealt.
##   {"op": "damage", "amount": 5, "type": "fire"}   ->  "5 fire damage"
##   a lasting modify                                ->  "+15 dodge"
static func describe_effects(effects: Array, entry: Dictionary = {}, on: String = "") -> PackedStringArray:
	var out := PackedStringArray()
	for effect in effects:
		if typeof(effect) != TYPE_DICTIONARY:
			continue
		var text: String = _effect_sentence(effect, entry, on, "")
		if text != "":
			out.append(text)
	return out


## What a perk's data does (perk normalization P1), one lower-case line each:
## its sheet modifies, its fight holds, triggers, flags and aura. Shown under
## the perk's hand-written description; tools/content/sections/perks.py words
## the same lines for CONTENT.md (tools/fixtures/perk_wording.json, a test).
static func perk_lines(perk: Dictionary) -> PackedStringArray:
	var out := PackedStringArray()
	for group in [describe_effects(CharacterSystem.perk_sheet_effects(perk)),
			describe_effects(perk.get("while_active", [])),
			describe_triggers(perk.get("triggers", [])),
			describe_flags(perk.get("flags", []))]:
		for line in group:
			out.append(lowercase_first(line))
	var auras = perk.get("aura", [])
	for aura_id in ([auras] if auras is String else auras):
		out.append("aura: " + str(AuraSystem.get_definition(str(aura_id)).get("name",
			str(aura_id).replace("_", " "))))
	# A technique (perks P2): worded as a spell is, then how it is used.
	var t: Dictionary = perk.get("technique", {})
	if not t.is_empty():
		for line in spell_body(technique_as_spell(t)):
			out.append(lowercase_first(line))
		out.append(technique_use_words(t))
	return out


## A technique's spell-shaped part, as perks.py builds it too: its target
## (reach 1 unless it says), area, save, effects and delivery.
static func technique_as_spell(t: Dictionary) -> Dictionary:
	var spell: Dictionary = {}
	for k in ["target", "area", "save", "effects", "delivery"]:
		if t.has(k):
			spell[k] = t[k]
	var target: Dictionary = (spell.get("target", {"type": "single", "eligible": "self"}) as Dictionary).duplicate()
	# A reach only where it is aimed: not at the user, the party or an area
	# round the user.
	if not target.has("range") and str(target.get("type", "single")) in ["single", "ground"] \
			and str(target.get("eligible", "")) != "self":
		target["range"] = 1
	spell["target"] = target
	# No spellpower reaches a technique: its damage reads as plain damage. Its
	# own statuses ("technique:<id>.<key>") read as what they do.
	spell["effects"] = _technique_words_ready(spell.get("effects", []), t.get("statuses", {}))
	return spell


## A technique's effects made ready to word (technique_as_spell), a `choose`'s
## options too.
static func _technique_words_ready(list: Array, own: Dictionary) -> Array:
	var effects: Array = []
	for e in list:
		var copy: Dictionary = (e as Dictionary).duplicate(true)
		if str(copy.get("op", "")) == "damage":
			copy["plain"] = true
		if str(copy.get("op", "")) == "choose":
			for option in copy.get("of", []):
				option["effects"] = _technique_words_ready(option.get("effects", []), own)
		var named: String = str(copy.get("status", ""))
		if str(copy.get("op", "")) == "status" and named.begins_with("technique:"):
			var key: String = named.get_slice(".", named.get_slice_count(".") - 1)
			if own.has(key):
				copy["status"] = inline_status_label(own[key])
				if str(own[key].get("duration", {}).get("kind", "")) == "casts":
					copy["duration"] = "next_spell"
		effects.append(copy)
	return effects


## An inline status (a technique's own) as what it does: "+25 accuracy,
## +20 damage".
static func inline_status_label(def: Dictionary) -> String:
	var parts: Array[String] = []
	for group in [describe_effects(def.get("while_active", [])), describe_flags(def.get("flags", []))]:
		for line in group:
			parts.append(lowercase_first(line))
	return ", ".join(parts) if not parts.is_empty() else "its own status"


## How a technique is used: "costs 3 stamina, cooldown 2 turns, a free action".
static func technique_use_words(t: Dictionary) -> String:
	var bits: Array[String] = []
	var cost: Dictionary = t.get("cost", {})
	var paid: Array[String] = []
	for k in ["stamina", "mana", "hp"]:
		if int(cost.get(k, 0)) > 0:
			paid.append("%d %s" % [int(cost[k]), "HP" if k == "hp" else k])
	bits.append("costs " + " and ".join(paid) if not paid.is_empty() else "costs nothing")
	var uses: Dictionary = t.get("uses", {})
	if bool(uses.get("once_per_combat", false)):
		bits.append("once a fight")
	elif bool(uses.get("once_per_turn", false)):
		bits.append("once a turn")
	elif int(uses.get("cooldown", 0)) > 0:
		var c: int = int(uses["cooldown"])
		bits.append("cooldown %d turn%s" % [c, "" if c == 1 else "s"])
	match str(t.get("action", "standard")):
		"free":
			bits.append("a free action")
		"ends_turn":
			bits.append("ends the turn")
	if bool(t.get("requires_weapon", false)):
		bits.append("needs its weapon in hand")
	for cond in t.get("requires", []):
		bits.append("only " + condition_words(cond))
	return ", ".join(bits)


## One line per flag, from FLAG_LABELS. `immune:<word>` reads "Immune to
## <word>". A flag with no entry reads as its id with underscores replaced
## (verify_tooltips fails on any such flag, so this is only a net).
static func describe_flags(flags: Array) -> PackedStringArray:
	var out := PackedStringArray()
	for flag in flags:
		var id: String = str(flag)
		var text: String
		if id.begins_with(EffectVocab.IMMUNE_FLAG_PREFIX):
			text = "Immune to " + id.trim_prefix(EffectVocab.IMMUNE_FLAG_PREFIX).replace("_", " ")
		else:
			text = str(FLAG_LABELS.get(id, id.replace("_", " ").capitalize()))
		if not text in out:
			out.append(text)
	return out


## A status's `periodic` {when, effects}: each effect with when it happens.
##   "5 fire damage at the start of each turn"
static func describe_periodic(periodic: Dictionary, entry: Dictionary = {}) -> PackedStringArray:
	var out := PackedStringArray()
	var when_words: String = str(PERIODIC_WORDS.get(str(periodic.get("when", "turn_start")),
		"at the start of each turn"))
	for effect in periodic.get("effects", []):
		if typeof(effect) != TYPE_DICTIONARY:
			continue
		var text: String = _effect_sentence(effect, entry, "", when_words)
		if text != "":
			out.append(text)
	return out


## A status's `triggers`, one line each: "When struck in melee: 10 lightning
## damage to the attacker, 30% chance of Stunned (1 turn) on the attacker".
## Limits, reach and chance sit in brackets after the "when".
static func describe_triggers(triggers: Array, entry: Dictionary = {}) -> PackedStringArray:
	var out := PackedStringArray()
	for trigger in triggers:
		if typeof(trigger) != TYPE_DICTIONARY:
			continue
		var on: String = str(trigger.get("on", ""))
		var parts := describe_effects(trigger.get("effects", []), entry, on)
		if bool(trigger.get("consume", false)):
			parts.append("it ends" if parts.is_empty() else "then it ends")
		if parts.is_empty():
			continue
		var line: String = _when_words(trigger) + _trigger_brackets(trigger) + ": " + ", ".join(parts)
		out.append(line)
	return out


## "When struck in melee": a `struck` with reach 1 only answers melee.
static func _when_words(trigger: Dictionary) -> String:
	var on: String = str(trigger.get("on", ""))
	if on == "struck" and typeof(trigger.get("reach", null)) in [TYPE_INT, TYPE_FLOAT] \
			and int(trigger["reach"]) == 1:
		return "When struck in melee"
	return str(TRIGGER_WORDS.get(on, on.replace("_", " ").capitalize()))


## " (50% chance, within 2 tiles, up to 3 times a turn, once per attacker)".
static func _trigger_brackets(trigger: Dictionary) -> String:
	var bits: Array[String] = []
	if trigger.has("chance"):
		bits.append("%d%% chance" % roundi(float(trigger["chance"])))
	var on: String = str(trigger.get("on", ""))
	var reach = trigger.get("reach", null)
	# Reach 1 on a `struck` is already said as "in melee".
	if reach != null and not (on == "struck" and typeof(reach) != TYPE_STRING and int(reach) == 1):
		if str(reach) == "weapon":
			bits.append("within weapon reach")
		else:
			bits.append("within %d tile%s" % [int(reach), "" if int(reach) == 1 else "s"])
	if trigger.has("radius"):
		bits.append("%s, within %d tiles" % ["around that unit" if str(trigger.get("around", "")) == "source"
			else "around it", int(trigger["radius"])])
	for cond in trigger.get("if", []):
		if typeof(cond) == TYPE_DICTIONARY and cond.has("stacks_at_least"):
			bits.append("at %d stacks" % int(cond["stacks_at_least"]))
		if typeof(cond) == TYPE_DICTIONARY and cond.has("every_n_turns"):
			var n: int = int(cond["every_n_turns"])
			bits.append("every turn" if n == 1 else "every %d turns" % n)
	var limit: Dictionary = trigger.get("limit", {})
	if not limit.is_empty():
		var count: int = int(limit.get("count", 1))
		var times: String = "once" if count == 1 else "up to %d times" % count
		var text: String = "%s a %s" % [times, "fight" if str(limit.get("per", "turn")) == "combat" else "turn"]
		if bool(limit.get("once_per_source", false)):
			text += ", once per attacker"
		bits.append(text)
	if bits.is_empty():
		return ""
	return " (" + ", ".join(bits) + ")"


## One effect as a sentence. `when_words` ("at the start of each turn") goes
## right after what it does, ahead of any growth clause.
static func _effect_sentence(effect: Dictionary, entry: Dictionary, on: String, when_words: String) -> String:
	var op: String = str(effect.get("op", ""))
	var text: String = ""
	var note: String = _borrow_note(effect.get("amount", null), entry)
	var who: String = _source_words(effect, on)
	var scaled_already: bool = false
	# The `note` ("or the spell's value") goes after who it hits, so it reads
	# "10 lightning damage to the attacker (plus the spell's value)".
	match op:
		"damage":
			var amount = effect.get("amount", 0)
			var kind: String = _damage_kind_words(effect.get("type", "physical"))
			if typeof(amount) == TYPE_DICTIONARY and str(amount.get("from", "")) == "event.damage":
				var taken: String = "taken" if on in ["struck", "attacked_in_melee", "incoming_attack", "incoming_spell"] else "dealt"
				var share: String = "%d%% of the damage %s as %s damage" % [int(amount.get("pct", 100)), taken, kind]
				text = ("reflects " + share) if taken == "taken" else share
				if amount.has("min"):
					text += " (at least %d)" % int(amount["min"])
			elif typeof(amount) == TYPE_DICTIONARY and str(amount.get("pct_of", "")) == "target.max_hp" \
					and typeof(amount.get("value", 0)) == TYPE_DICTIONARY:
				text = "a share of max HP (%s) as %s damage" % [_borrowed_words(amount["value"], entry), kind]
			elif typeof(amount) == TYPE_DICTIONARY and str(amount.get("pct_of", "")) == "target.max_hp":
				text = "%d%% of max HP as %s damage" % [int(amount.get("value", 0)), kind]
				if float(amount.get("value", 0)) >= 100.0:
					text = "it dies (%s damage)" % kind
			elif _is_zero(amount) and str(effect.get("scale", {}).get("per", "")).begins_with("status_stack:"):
				# All of it grows with the stacks: "10% of max HP as fire
				# damage for each Burning stack on the target".
				var sc: Dictionary = effect["scale"]
				text = "%s as %s damage for each %s stack on the target" % [_scale_amount_words(sc.get("amount", 0)),
					kind, str(sc["per"]).trim_prefix("status_stack:").replace("_", " ")]
				scaled_already = true
			else:
				text = "%s %s damage" % [_amount_words(amount, entry), kind]
				if who == "":
					text += note
			if who != "":
				text += " to " + who
				if not (typeof(amount) == TYPE_DICTIONARY and str(amount.get("from", "")) == "event.damage"):
					text += note
		"heal":
			var amount = effect.get("amount", 0)
			if typeof(amount) == TYPE_STRING and str(amount) == "full":
				text = "heals to full HP"
			elif typeof(amount) == TYPE_DICTIONARY and str(amount.get("from", "")) == "trigger.damage_dealt":
				text = "heals %d%% of the damage it dealt" % int(amount.get("pct", 100))
			elif typeof(amount) == TYPE_DICTIONARY and str(amount.get("from", "")) == "event.damage":
				text = "heals %d%% of that damage" % int(amount.get("pct", 100))
			elif typeof(amount) == TYPE_DICTIONARY and amount.has("pct_of"):
				text = "heals %d%% of max HP" % int(amount.get("value", 0))
			else:
				text = "heals %s HP" % _amount_words(amount, entry)
				if who == "":
					text += note
			if who != "":
				text += " for " + who
				text += note
		"modify":
			text = _modify_sentence(effect, entry, note)
			# A hold's `if` (perks P1): when it counts.
			if typeof(effect.get("if", null)) == TYPE_ARRAY and not effect["if"].is_empty():
				text += " (" + ", ".join(PackedStringArray((effect["if"] as Array).map(
					func(c): return condition_words(c)))) + ")"
		"status":
			text = _status_sentence(effect, who)
		"attack":
			if str(effect.get("target", "")) == "target":
				who = "the target"
			text = "makes a free attack against " + (who if who != "" else "the other unit")
			if effect.has("power_pct"):
				text += " at %d%% power" % int(effect["power_pct"])
		"negate":
			text = "the attack misses"
		"reflect":
			text = "it is turned back on whoever sent it"
		"move":
			var tiles: int = int(effect.get("tiles", 1))
			var mover: String = "moves itself" if str(effect.get("to", "")) == "caster" \
				else "moves " + (who if who != "" else "the target")
			text = "%s %d tile%s (%s)" % [mover, tiles, "" if tiles == 1 else "s",
				str(effect.get("mode", "")).replace("_", " ")]
		"summon":
			var count: int = int(effect.get("count", 1))
			var what: String = str(effect.get("as", "")).replace("_", " ")
			text = ("a %s emerges" % what) if count == 1 else ("%d %s emerge" % [count, what])
			if effect.has("max_owned"):
				text += " (up to %d at once)" % int(effect["max_owned"])
			if bool(effect.get("acts_now", false)):
				text += ", acting at once"
		"kill":
			# A kill outside a spell's save still spares its `immune` tags.
			text = "it is destroyed" if str(effect.get("to", "")) == "caster" \
				else "kills it outright (immune: %s)" % ", ".join(PackedStringArray(effect.get("immune", ["boss"])))
		"zone":
			text = "lays a %s zone" % str(effect.get("zone", "")).replace("_", " ")
		"resurrect":
			text = "raises the fallen"
		"grant":
			text = grant_words(effect)
		"travel":
			text = str({"tile": "the party steps to a tile on the map", "refuge": "the party is pulled to the nearest refuge",
				"excursion": "the party slips into another plane for a while", "gate": "a gate opens onto another plane, for good",
				"sanctuary": "the party steps back to where it last healed"}.get(str(effect.get("how", "")), "the party travels"))
		"reveal":
			text = "reveals %s on the map" % str(effect.get("what", "")).replace("_", " ")
		"affect_mob":
			text = "a creature on the map: %s" % str(effect.get("what", ""))
		# Camp activities (loose ends Task 6), off the battlefield.
		"first_of":
			var branches: Array[String] = []
			for b in effect.get("of", []):
				if typeof(b) != TYPE_DICTIONARY:
					continue
				var does: Array[String] = []
				for inner in b.get("effects", []):
					if typeof(inner) == TYPE_DICTIONARY:
						var said: String = _effect_sentence(inner, entry, on, "")
						if said != "":
							does.append(said)
				var conds: Array = b.get("if", [])
				var when_b: String = "otherwise" if conds.is_empty() else "if " + ", ".join(PackedStringArray(
					conds.map(func(c): return condition_words(c))))
				branches.append("%s: %s" % [when_b, "; ".join(does)])
			text = "the first that applies of: " + " / ".join(branches)
		"calm":
			text = "eases emotional pressure by %s" % _amount_words(effect.get("amount", 0))
		"purify_karma":
			text = "purifies karma (tier %d, by %s)" % [int(effect.get("tier", 0)),
				str(effect.get("skill", "")).replace("_", " ")]
		"purge_trait":
			text = "may shed a trait (by %s)" % " or ".join(PackedStringArray(
				(effect.get("by", []) as Array).map(func(b): return str(b.get("skill", "")).replace("_", " "))))
		"count":
			text = ""
		"repair":
			text = "repairs everything worn"
		"teach_spell":
			text = "teaches a spell to a companion"
		"improve_item":
			text = "improves an equipped item by %d%%" % int(effect.get("pct", 10))
		"cure":
			text = ("heals wounds (by %s)" if str(effect.get("kind", "")) == "wounds" else "cures spiritual afflictions (by %s)") \
				% str(effect.get("skill", "")).replace("_", " ")
		"camp_event":
			text = "something may happen in the night"
		"forage":
			text = "forages what the ground offers (by %s)" % str(effect.get("skill", "")).replace("_", " ")
		"pick_one":
			var members: Array[String] = []
			for member in effect.get("of", []):
				if typeof(member) == TYPE_DICTIONARY:
					members.append(_effect_sentence(member, entry, on, ""))
			text = "one of " + ", ".join(members) + ", picked at random"
			var target: String = str(effect.get("to", ""))
			if target in ["caster", "allies_in_area", "enemies_in_area"]:
				text += " for " + {"caster": "itself", "allies_in_area": "each ally around it",
					"enemies_in_area": "each enemy around it"}[target]
	if text == "":
		return ""
	if when_words != "":
		text += " " + when_words
	# Growth: a scale per turn the status has lasted, or per something else.
	var scale: Dictionary = effect.get("scale", {})
	if not scale.is_empty() and not scaled_already:
		var per: String = str(scale.get("per", ""))
		var step: String = _scale_amount_words(scale.get("amount", 0))
		if per == "turn_active":
			text += ", %s more for each turn it has lasted" % step
		elif per.begins_with("status_stack:"):
			text += ", %s more for each %s stack on the target" % [
				step, per.trim_prefix("status_stack:").replace("_", " ")]
		elif per in ["debuff_on_target", "buff_on_target"]:
			text += ", %s more for each %s on the target" % [
				step, "debuff" if per == "debuff_on_target" else "buff"]
		elif per != "":
			text += ", more with %s" % per.replace("_", " ")
	# A chance on a non-status effect; a status words its own (see below).
	if effect.has("chance") and op != "status" and float(effect["chance"]) < 100.0:
		text += " (%d%% chance)" % roundi(float(effect["chance"]))
	# More against some: "x1.5 against undead, devil, demon".
	var bonus: Dictionary = effect.get("bonus_vs", {})
	if not bonus.is_empty():
		var by_mult: Dictionary = {}
		for tag in bonus:
			var key: String = _num(float(bonus[tag]))
			if not by_mult.has(key):
				by_mult[key] = []
			by_mult[key].append(str(tag))
		for key in by_mult:
			text += " (x%s against %s)" % [key, ", ".join(PackedStringArray(by_mult[key]))]
	# Who it is for: "50% of max HP as black damage if it is a boss".
	for condition in effect.get("if", []):
		if typeof(condition) == TYPE_DICTIONARY and condition.has("target_is"):
			text += " if it is a %s" % str(condition["target_is"]).replace("_", " ")
		if typeof(condition) == TYPE_DICTIONARY and condition.has("target_side"):
			text += " to %s" % ("allies" if str(condition["target_side"]) == "ally" else "enemies")
		if typeof(condition) == TYPE_DICTIONARY:
			text += _hp_line_words(condition)
			if condition.has("target_had_recently"):
				text += " if it has, or had in the last %d turns, %s" % [EffectVocab.RECENT_ROUNDS,
					str(condition["target_had_recently"]).replace("_", " ")]
			if condition.has("target_in_terrain"):
				text += " if it stands in %s" % str(condition["target_in_terrain"])
			if condition.has("target_within"):
				text += " within %d tiles" % int(condition["target_within"])
			if condition.has("caster_has_status"):
				text += " while it has %s" % str(condition["caster_has_status"]).replace("_", " ")
			if condition.has("target_attacked_recently"):
				text += " if it attacked this turn or the last" if bool(condition["target_attacked_recently"]) \
					else " if it has not attacked this turn or the last"
	if effect.has("splash"):
		var reach: int = int(effect["splash"])
		text += ", and its own side within %d tile%s" % [reach, "" if reach == 1 else "s"]
	text += _save_words(effect)
	return text


## " unless it passes a Focus save (DC 10, +2 a stack)": an effect's own save
## and which branch it takes (EffectVocab.ON_SAVE).
static func _save_words(effect: Dictionary) -> String:
	var save_spec = effect.get("save", null)
	if typeof(save_spec) != TYPE_DICTIONARY:
		return ""
	var what: String = "%s save" % str(save_spec.get("stat", "")).capitalize()
	var dc: String = "DC %d" % int(save_spec["dc"]) if save_spec.has("dc") \
		else "%s" % str(save_spec.get("tier", "medium")).replace("_", " ")
	if save_spec.has("dc_per_stack"):
		dc += ", +%d a stack" % int(save_spec["dc_per_stack"])
	match str(effect.get("on_save", "fail")):
		"pass":
			return " if it passes a %s (%s)" % [what, dc]
		"crit_fail":
			return " if it fails a %s (%s) by %d or more" % [what, dc, EffectVocab.CRIT_FAIL_MARGIN]
	return " unless it passes a %s (%s)" % [what, dc]


## A `grant` in words (stage 5): "+15 XP", "+60 gold", "costs 3 herbs", "a
## random item", "gains the trait Beauty Struck" ... A flag reads "" (world
## state, never shown); karma reads "karma: Hell +2" (outcome_lines hides it
## unless the party has karma sight).
static func grant_words(effect: Dictionary) -> String:
	var amount = effect.get("amount", 0)
	var spend: bool = bool(effect.get("spend", false))
	var shown: String = _amount_words(amount) if typeof(amount) != TYPE_STRING else "(%s)" % str(amount)
	var id: String = str(effect.get("id", "")).replace("_", " ")
	match str(effect.get("what", "")):
		"xp":
			return "+%s XP" % shown
		"gold":
			return ("costs %s gold" if spend else "+%s gold") % shown
		"charm":
			return "a charm of %s" % ", ".join(PackedStringArray((effect.get("schools", []) as Array).map(
				func(sc): return str(sc).replace("_magic", "").replace("_", " "))))
		"item":
			if effect.has("one_of"):
				return "%s of: %s" % [_amount_words(effect.get("count", 1)), ", ".join(PackedStringArray(
					(effect["one_of"] as Array).map(func(i): return str(i).replace("_", " "))))]
			match str(effect.get("id", "")):
				"item_random", "item_random_scaled":
					return "a random item"
				"spell_random", "spell_random_white", "spell_random_black":
					return "a random spell"
			return "an item: %s" % id.capitalize()
		"spell":
			var school: String = str(effect.get("school", "")).replace("_magic", "").replace("_", " ")
			return "a random spell" + (" of %s" % school.capitalize() if school != "" else "")
		"supply":
			var kind: String = str(effect.get("kind", "food"))
			if effect.has("pct"):
				return "costs %s%% of the %s" % [_num(float(effect["pct"])), kind]
			return ("costs %s %s" if spend else "+%s %s") % [shown, kind]
		"flag":
			return ""
		"karma":
			var k: int = int(effect.get("amount", 0))
			return "karma: %s %s%d" % [str(effect.get("realm", "")).replace("_", " ").capitalize(),
				"+" if k >= 0 else MINUS, absi(k)]
		"trait":
			return ("loses the trait %s" if bool(effect.get("remove", false)) else "gains the trait %s") % id.capitalize()
		"wound":
			return "a wound: %s" % id.capitalize()
		"sever":
			var part: String = str(effect.get("part", "")).replace("_", " ")
			return "loses " + ("the " + part if part != "" else "a limb")
		"skill":
			var cap: String = " (to %d at most)" % int(effect["cap"]) if effect.has("cap") else ""
			return "%+d %s%s" % [int(effect.get("amount", 1)), id.capitalize(), cap]
		"attribute":
			var what_attr: String = "a random attribute" if str(effect.get("id", "")) == "random" else id.capitalize()
			return ("%+d %s" % [int(amount), what_attr]).replace("-", MINUS)
		"resurrect":
			return "the fallen returns"
		"quest":
			return "a new quest: %s" % str(effect.get("quest", {}).get("name", "?"))
	return ""


## What an outcome does, a line each, for the player (an event's result, a
## quest's reward): a flag says nothing, karma only when `karma_sight`.
static func outcome_lines(effects: Array, karma_sight: bool = false) -> PackedStringArray:
	var out := PackedStringArray()
	for e in effects:
		if typeof(e) != TYPE_DICTIONARY:
			continue
		if str(e.get("op", "")) == "grant" and str(e.get("what", "")) == "karma" and not karma_sight:
			continue
		var line: String = _effect_sentence(e, {}, "", "")
		if line != "":
			out.append(_ucfirst(line))
	return out


## True when a magnitude is the number 0.
static func _is_zero(amount) -> bool:
	return typeof(amount) in [TYPE_INT, TYPE_FLOAT] and is_zero_approx(float(amount))


## How much one step of a `scale` adds: "2", or "10% of max HP".
static func _scale_amount_words(amount) -> String:
	if typeof(amount) == TYPE_DICTIONARY and amount.has("pct_of"):
		return "%s%% of %s" % [_num(float(amount.get("value", 0))),
			str(amount["pct_of"]).trim_prefix("target.").replace("max_hp", "max HP").replace("_", " ")]
	if typeof(amount) in [TYPE_INT, TYPE_FLOAT]:
		return _num(float(amount))
	return _amount_words(amount)


## " if it has 30 HP or less (+2 per spellpower)" for an HP-line condition.
static func _hp_line_words(condition: Dictionary) -> String:
	for key in ["target_hp_at_most", "target_hp_above"]:
		if not condition.has(key):
			continue
		var line = condition[key]
		var words: String = _num(float(line)) if typeof(line) in [TYPE_INT, TYPE_FLOAT] \
			else "%s (+%s per spellpower)" % [_num(float(line.get("base", 0))),
				_num(float(line.get("per_spellpower", 0)))]
		return (" if it has %s HP or less" if key == "target_hp_at_most" else " if it has more than %s HP") % words
	return ""


## "Stunned (1 turn)", "30% chance of Stunned (1 turn) on the attacker, unless
## already Stunned", "removes Burning".
static func _status_sentence(effect: Dictionary, who: String) -> String:
	var action: String = str(effect.get("action", ""))
	if action != "apply":
		var verbs: Dictionary = {"remove": "removes", "steal": "steals", "transfer": "transfers",
			"convert": "converts"}
		var names: Array = effect.get("select", {}).get("names", [])
		var what: String = ", ".join(PackedStringArray(names)).replace("_", " ") if not names.is_empty() else "statuses"
		return "%s %s" % [str(verbs.get(action, action)), what]
	var give: String = "the spell's statuses" if str(effect.get("status", "")) == "event.statuses" \
		else str(effect.get("status", "")).replace("_", " ")
	var duration = effect.get("duration", 1)
	var turns_text: String
	if typeof(duration) in [TYPE_INT, TYPE_FLOAT]:
		turns_text = "%d turn%s" % [int(duration), "" if int(duration) == 1 else "s"]
	elif str(duration) == "combat":
		turns_text = "the whole fight"
	elif str(duration) == "until_save":
		turns_text = "until it saves"
	elif str(duration) == "permanent":
		turns_text = "permanently"
	elif str(duration) == "until_destroyed":
		turns_text = "until destroyed"
	elif str(duration) == "next_spell":
		turns_text = "for its next spell"
	else:
		turns_text = "the spell's duration"
	var text: String = "%s (%s)" % [give, turns_text]
	if effect.has("chance") and float(effect["chance"]) < 100.0:
		text = "%d%% chance of %s" % [roundi(float(effect["chance"])), text]
	if who != "":
		text += " on " + who
	for condition in effect.get("if", []):
		if typeof(condition) == TYPE_DICTIONARY and condition.has("target_lacks"):
			text += ", unless already %s" % str(condition["target_lacks"]).replace("_", " ")
	return text


## "the attacker" for `to: "source"` in a trigger; "" when the effect names no
## other unit (it acts on the container's own carrier).
static func _source_words(effect: Dictionary, on: String) -> String:
	# An `attack` names its victim with `target`; every other op uses `to`.
	var other: String = str(effect.get("target", "")) if str(effect.get("op", "")) == "attack" \
		else str(effect.get("to", ""))
	if other != "source":
		return ""
	return str(SOURCE_WORDS.get(on, "the other unit"))


## "fire", or "fire and black" for a split.
static func _damage_kind_words(type) -> String:
	if typeof(type) == TYPE_DICTIONARY:
		var names: Array[String] = []
		for part in type:
			names.append(DamageType.display_name(str(part)).to_lower())
		return " and ".join(names)
	return DamageType.display_name(str(type)).to_lower()


## "5", "2.5".
static func _num(value: float) -> String:
	if is_equal_approx(value, roundf(value)):
		return str(int(roundf(value)))
	# Up to two places (x1.15 is not x1.1), no trailing zero.
	return ("%.2f" % value).rstrip("0")


## A magnitude in words. A number reads as itself; {min,max} as "3 to 5". A
## borrowed value ({from, pct?, default?, add?}) reads as the number it works
## out to for this entry (the entry's `value` when it has one, else the
## default, else just `add`), or as what it borrows from.
static func _amount_words(amount, entry: Dictionary = {}) -> String:
	match typeof(amount):
		TYPE_INT, TYPE_FLOAT:
			return _num(float(amount))
		TYPE_STRING:
			return str(amount)
		TYPE_DICTIONARY:
			if amount.has("min") and amount.has("max") and not amount.has("from"):
				return "%s to %s" % [_num(float(amount["min"])), _num(float(amount["max"]))]
			if amount.has("base"):
				var base: String = _num(float(amount["base"]))
				if amount.has("per_spellpower"):
					base += " (+%s per spellpower)" % _num(float(amount["per_spellpower"]))
				return base
			if amount.has("from"):
				return _borrowed_words(amount, entry)
			if amount.has("pct_of"):
				return _pct_of_words(amount)
	return "?"


## A share of a number ({pct_of, value}): "25% of its base damage" (the
## sheet's), "20% of its accuracy" (the getter's), "20% of the target's armor".
static func _pct_of_words(amount: Dictionary) -> String:
	var src: String = str(amount["pct_of"])
	var who: String = "its"
	if src.begins_with("target."):
		who = "the target's"
	var key: String = src.trim_prefix("caster.").trim_prefix("target.")
	var base: String = ""
	if key.begins_with("sheet."):
		base = "base "
		key = key.trim_prefix("sheet.")
	var v = amount.get("value", 0)
	var pct: String = _num(float(v)) if typeof(v) in [TYPE_INT, TYPE_FLOAT] else "a share"
	var text: String = "%s%% of %s %s%s" % [pct, who, base, key.get_slice(".", key.get_slice_count(".") - 1).replace("_", " ")]
	if amount.has("min"):
		text += " (at least %s)" % _num(float(amount["min"]))
	return text


## The number a borrowed magnitude works out to, or what it is borrowed from.
static func _borrowed_words(amount: Dictionary, entry: Dictionary) -> String:
	var from: String = str(amount["from"])
	if from == "status.value" or from == "status.stacks":
		# Worked out as the game works it out. In the abstract (no live entry)
		# the status's own default stands in for the spell's value.
		var ctx := EffectContext.new()
		ctx.status_entry = entry
		var spec: Dictionary = amount.duplicate()
		return _num(float(EffectResolver.magnitude(spec, ctx, null)))
	if from == "event.damage":
		return "%d%% of the damage" % int(amount.get("pct", 100))
	if from == "trigger.damage_dealt":
		return "%d%% of the damage it dealt" % int(amount.get("pct", 100))
	if from == "event.heal":
		return "%d%% of the healing" % int(amount.get("pct", 100))
	if from == "event.mana_cost":
		return "%d%% of the spell's mana cost" % int(amount.get("pct", 100))
	if from == "allies.hp_lost_pct":
		return "the allies' average share of HP lost"
	if from == "armor.pieces":
		return "%d%% of the armour pieces worn" % int(amount.get("pct", 100)) \
			+ (" (at most %s)" % _num(float(amount["cap"])) if amount.has("cap") else "")
	# caster.skill.leadership, target.attribute.focus ...: "50% of the caster's Leadership".
	var who: String = from.get_slice(".", 0)
	var path: String = from.substr(who.length() + 1)
	var shown: String = path.get_slice(".", path.get_slice_count(".") - 1).replace("_", " ").capitalize()
	# `or_from`: the biggest of several (Armor of Faith's highest affinity).
	if amount.has("or_from"):
		var names: Array[String] = [shown]
		for other in amount["or_from"]:
			names.append(str(other).get_slice(".", str(other).get_slice_count(".") - 1).replace("_", " ").capitalize())
		shown = "highest of " + ", ".join(names)
	var pct: int = int(amount.get("pct", 100))
	var text: String = "%d%% of the %s's %s" % [pct, who, shown]
	if amount.has("add"):
		text += " + " + _num(float(amount["add"]))
	if amount.has("cap"):
		text += " (at most %s)" % _num(float(amount["cap"]))
	return text


## A short note after a sentence, saying where its number comes from, when
## that is not already plain: "(or the spell's value)" for a default, "(plus
## the spell's value)" for an `add`. Empty with a live entry, which has its
## own number.
static func _borrow_note(amount, entry: Dictionary) -> String:
	if typeof(amount) != TYPE_DICTIONARY or str(amount.get("from", "")) != "status.value" \
			or not entry.is_empty():
		return ""
	if amount.has("default"):
		return " (or the spell's value)"
	if amount.has("add"):
		return " (plus the spell's value)"
	return " (the spell's value)"


## A real minus sign, for "−10 armor" (the hyphen reads as a dash).
const MINUS: String = "\u2212"

## Readable names for the `stat.` values a status may hold.
const STAT_WORDS: Dictionary = {
	"initiative": "initiative", "movement": "movement", "accuracy": "accuracy",
	"dodge": "dodge", "damage": "damage", "armor": "armor",
	"crit_chance": "crit chance", "spellpower": "spellpower",
	"max_hp": "max HP", "range": "ranged weapon range",
	"mana_cost_pct": "% mana cost", "spellpower_pct": "% spellpower",
	"cast_burn_pct": "% of a spell's mana cost burns its caster as fire",
	"summon_budget_pct": "% to the budget its summons are built from",
	"roll_bonus": "to every save", "healing_taken": "healing received",
	"damage_redirect_pct": "% of the damage it takes goes to its protector",
	"teleport_block": "% chance a teleport fails",
	"save_bonus": "% to every save",
	"status_turns_taken": "turns on the statuses put on it",
	"stamina_cost_pct": "% stamina cost",
	"cover_ignore_pct": "% of a target's cover ignored",
	"damage_soak": "damage taken off every hit",
	"spell_range": "tiles of spell range",
	"spell_area": "tiles of spell area",
	"spell_dc": "to its spells' save DC",
	"push_tiles": "tiles to every push",
	"spell_splash": "tiles its single-target spells spread to",
	"spell_splash_pct": "% strength where they spread",
}


## Readable names for the `world.` values (EffectVocab.WORLD_VALUES).
const WORLD_WORDS: Dictionary = {"food_use": "food eaten", "rest_recovery": "rest recovered",
	"travel_speed_pct": "% travel speed on the map",
	"shop_price_pct": "% off shop prices for the party",
	"restock_rate_pct": "% faster shop restocks",
	"mercenary_cost_pct": "% mercenary recruit cost",
	"investment_slots": "investments at once",
	"investment_return_pct": "% investment return",
	"daily_gold_pct": "% of the party's gold earned each day",
	"daily_gold_min": "gold a day at least",
	"wear_pct": "% weapon wear"}


## " (for White spells)", " (for bolts)": who a modify's `applies_to` narrows it to.
static func _applies_words(effect: Dictionary) -> String:
	var at: Dictionary = effect.get("applies_to", {})
	if at.has("school") and at.has("tag"):
		return " (for %s %s spells)" % [str(at["school"]).capitalize(), str(at["tag"]).replace("_", " ")]
	if at.has("school"):
		return " (for %s spells)" % str(at["school"]).capitalize()
	if at.has("tag"):
		return " (for %s spells)" % str(at["tag"]).replace("_", " ")
	if at.has("delivery"):
		return " (for %s spells)" % str(at["delivery"])
	if at.has("weapon_type"):
		return " (for %s blows)" % str(at["weapon_type"]).replace("_", " ")
	if bool(at.get("attack", false)):
		return " (for weapon blows)"
	if at.has("damage_type"):
		return " (for %s damage)" % str(at["damage_type"]).replace("_", " ")
	if at.has("status"):
		return " (for %s)" % str(at["status"]).replace("_", " ")
	if at.has("polarity"):
		return " (for buffs)" if str(at["polarity"]) == "positive" else " (for debuffs)"
	return ""


## A `modify` as a sentence. A lasting one reads as what it holds ("+10
## accuracy", "-2 Focus", "Movement halved", "Fire resistance +25%", "Immune
## to all damage"); an instant resource change as a verb ("restores 5 HP").
## How an `if` condition word reads under a hold (perks P1). An unlisted
## word reads as itself, underscores spaced; `on_terrain_<g>` reads "on <g>".
## tools/content/sections/_effects_words.py COND_WORDS is the same table.
const COND_WORDS: Dictionary = {
	"wielding_sword": "with a sword", "wielding_axe": "with an axe",
	"wielding_mace": "with a mace", "wielding_spear": "with a spear",
	"wielding_dagger": "with a dagger", "wielding_staff": "with a staff",
	"wielding_ranged": "with a ranged weapon", "unarmed": "unarmed",
	"not_flanked": "when not flanked", "did_not_move": "when it has not moved this turn",
	"moved_this_turn": "after moving this turn", "from_stealth": "from stealth",
	"below_half_hp": "below half HP", "above_half_hp": "above half HP",
	"wearing_heavy_armor": "in heavy armour", "unarmored_or_light": "unarmoured or in light armour",
	"unarmored": "unarmoured", "first_attack_combat": "on its first attack of the fight",
	"first_attack_turn": "on its first attack of a turn", "from_behind": "from behind",
	"from_flank": "from the flank", "target_bleeding": "against a bleeding foe",
	"target_debuffed": "against a debuffed foe", "target_moved": "against a foe that moved this turn",
	"first_hit_on_target": "on its first hit on each foe", "critical_blow": "on a critical hit",
	"chanting": "while chanting",
	"target_ranged": "against a foe with a ranged weapon",
	"reaction_blow": "on a reaction attack",
	"target_not_acted": "against a foe that has not acted yet",
	"on_high_ground": "on high ground",
	"wearing_full_set": "in a full set of armour (head, chest and legs)",
	"two_handed": "with a two-handed weapon",
	"against_area": "against area spells",
}


## One `if` condition in words (COND_WORDS for a word; an object one built
## from its numbers).
static func condition_words(cond) -> String:
	if typeof(cond) == TYPE_STRING:
		if COND_WORDS.has(cond):
			return str(COND_WORDS[cond])
		if str(cond).begins_with("on_terrain_"):
			return "on " + str(cond).trim_prefix("on_terrain_").replace("_", " ")
		return str(cond).replace("_", " ")
	if typeof(cond) != TYPE_DICTIONARY or cond.is_empty():
		return str(cond)
	var key: String = str(cond.keys()[0])
	var arg = cond[key]
	match key:
		"units_near":
			return _units_near_words(arg)
		"any_of":
			return " or ".join(PackedStringArray((arg as Array).map(func(c): return condition_words(c))))
		"none_of":
			return "unless " + " or ".join(PackedStringArray((arg as Array).map(func(c): return condition_words(c))))
		"against":
			return "against a foe " + ", ".join(PackedStringArray((arg as Array).map(func(c): return condition_words(c))))
		"target_has", "target_has_status":
			return "carrying " + str(arg).replace("_", " ")
		"skill_at_least", "supply_at_least", "flag_at_least", "count_at_least":
			var parts: Array[String] = []
			for name in arg:
				parts.append("%s %s" % [str(name).replace("_", " "), _num(float(arg[name]))])
			return {"skill_at_least": "with ", "supply_at_least": "with stores of ",
				"flag_at_least": "once ", "count_at_least": "after "}[key] + ", ".join(parts) + \
				("" if key != "count_at_least" else " times")
		"has_unlock":
			return "with " + str(arg).replace("_", " ").replace(":", " ")
		"target_lacks":
			return "not carrying " + str(arg).replace("_", " ")
		"target_is":
			return "that is " + str(arg).replace("_", " ")
		"target_status_count":
			if (arg.get("names", []) as Array).is_empty():
				var least: int = int(arg.get("at_least", 1))
				return "carrying %s" % ("a status" if least == 1 else "%d statuses" % least)
			return "carrying %d of %s" % [int(arg.get("at_least", 1)),
				"/".join(PackedStringArray((arg.get("names", []) as Array).map(func(n): return str(n).replace("_", " "))))]
		"target_hp_pct_at_most":
			return "at %d%% HP or less" % int(arg)
		"target_hp_pct_above":
			return "above %d%% HP" % int(arg)
		"target_within":
			return "within %d tile%s" % [int(arg), "" if int(arg) == 1 else "s"]
		"target_in_terrain":
			return "on " + str(arg).replace("_", " ")
		"offhand_wielding":
			return "with a %s in the off hand" % str(arg)
		"blow_landed":
			return "when the blow lands" if bool(arg) else "when the blow misses"
		"blow_killed":
			return "when the blow kills" if bool(arg) else "unless the blow kills"
		"removed_any":
			return "if it took anything off" if bool(arg) else "if it took nothing off"
		"target_is_self":
			return "on itself only" if bool(arg) else "not on itself"
		"target_has_flag":
			return "if it %s" % lowercase_first(str(FLAG_LABELS.get(str(arg), str(arg).replace("_", " "))))
		"damage_at_least_pct_of_hp":
			return "when the hit deals at least %d%% of the foe's max HP" % int(arg)
		"hits_on_target_at_least":
			return "after %d hits on the same foe" % int(arg)
		"spell_tag":
			return "with a %s spell" % str(arg).replace("_", " ")
		"summon_school":
			return "for %s summons" % str(arg).capitalize()
		"examined":
			return "examined by its side" if bool(arg) else "not yet examined"
		"round_at_most":
			return "in the first round" if int(arg) == 1 else "in the first %d rounds" % int(arg)
	return "%s %s" % [key.replace("_", " "), str(arg)]


static func _units_near_words(u: Dictionary) -> String:
	var r: int = int(u.get("range", 1))
	var where: String = " beside it" if r == 1 else (" on the field" if r >= 99 else " within %d tiles" % r)
	var side: String = str(u.get("side", "ally"))
	var tag: String = (str(u["tag"]) + " ") if u.has("tag") else ""
	var one: String = tag + side
	var many: String = tag + ("allies" if side == "ally" else "enemies")
	var lo: int = int(u.get("at_least", -1))
	var hi: int = int(u.get("at_most", -1))
	if hi == 0 and lo <= 0:
		return "with no %s%s" % [many, where]
	if lo >= 0 and hi >= 0 and lo == hi:
		return "with exactly %d %s%s" % [lo, one if lo == 1 else many, where]
	if lo >= 0 and hi >= 0:
		return "with %d to %d %s%s" % [lo, hi, many, where]
	if lo >= 0:
		return "with at least %d %s%s" % [lo, one if lo == 1 else many, where]
	return "with at most %d %s%s" % [hi, one if hi == 1 else many, where]


static func _modify_sentence(effect: Dictionary, entry: Dictionary, note: String) -> String:
	var value: String = str(effect.get("value", ""))
	# A hold for every summon its holder owns (loose ends): the change itself,
	# said of them.
	if value.begins_with(EffectVocab.SUMMONS_PREFIX):
		var lent: Dictionary = effect.duplicate()
		lent["value"] = value.substr(EffectVocab.SUMMONS_PREFIX.length())
		var inner: String = _modify_sentence(lent, entry, note)
		return "your summons: " + inner.substr(0, 1).to_lower() + inner.substr(1) if inner != "" else ""
	# Emotional pressure (perks P3: what the perk texts called morale): a push
	# toward wisdom (fortify) or toward klesha (drain).
	if value.begins_with("pressure.") and typeof(effect.get("amount", 0)) != TYPE_DICTIONARY:
		var toward: bool = str(effect.get("mode", "")) == "fortify"
		return "%s pressure %s%d (toward %s)" % [value.substr(9).capitalize(), "+" if toward else "−",
			int(effect.get("amount", 0)), "wisdom" if toward else "klesha"]
	var mode: String = str(effect.get("mode", ""))
	var amount_raw = effect.get("amount", 0)
	var ns: String = value.get_slice(".", 0)
	var name: String = value.get_slice(".", 1)
	var shown: String = _amount_words(amount_raw, entry)
	var is_number: bool = amount_raw is int or amount_raw is float
	var amount: float = float(amount_raw) if is_number else 0.0
	# Instant changes to a resource.
	if ns == "resource":
		var pool: String = {"hp": "HP", "mana": "mana", "stamina": "stamina",
			"temp_hp": "temporary HP"}.get(name, name)
		# A number borrowed from a unit ("50% of the caster's Spellpower")
		# reads better after the pool: "takes mana from the target equal to
		# 50% of the caster's Spellpower", not "takes 50% of ... mana".
		var from_unit: String = ""
		if typeof(amount_raw) == TYPE_DICTIONARY:
			from_unit = str(amount_raw.get("from", "")).get_slice(".", 0)
		var borrowed: bool = from_unit == "caster" or from_unit == "target"
		if typeof(amount_raw) == TYPE_DICTIONARY and amount_raw.has("pct_of"):
			# "drains 3% of max stamina" (a share of the recipient's pool)
			shown = "%s%% of max" % _num(float(amount_raw.get("value", 0)))
		match mode:
			"restore":
				if borrowed:
					return "restores %s equal to %s%s" % [pool, shown, note]
				return "restores %s %s%s" % [shown, pool, note]
			"drain":
				if borrowed:
					return "drains %s equal to %s%s" % [pool, shown, note]
				return "drains %s %s%s" % [shown, pool, note]
			"absorb":
				if borrowed:
					return "takes %s from the target equal to %s%s" % [pool, shown, note]
				return "takes %s %s from the target%s" % [shown, pool, note]
	var plus_minus: String = MINUS if mode == "drain" else "+"
	var signed_text: String = plus_minus + shown
	if is_number and is_equal_approx(amount, roundf(amount)):
		signed_text = ("%+d" % int(-amount if mode == "drain" else amount)).replace("-", MINUS)
	match ns:
		"resist":
			var what: String = _resist_name(name)
			if mode == "set" and is_number:
				if amount >= Resistance.DECLARED_IMMUNITY:
					return "Immune to %s" % what
				return "%s resistance set to %d%%" % [what.substr(0, 1).to_upper() + what.substr(1), int(amount)]
			if is_number and mode == "fortify" and amount >= Resistance.DECLARED_IMMUNITY:
				return "Immune to %s" % what
			return "%s resistance %s%%%s" % [what.substr(0, 1).to_upper() + what.substr(1), signed_text, note]
		"propagation":
			# propagation.chain.count: "+1 chain count (for lightning spells)".
			return "%s %s %s%s" % [signed_text, name, value.get_slice(".", 2), _applies_words(effect)]
		"stat":
			var word: String = str(STAT_WORDS.get(name, name.replace("_", " ")))
			match mode:
				"fortify", "drain":
					if word.begins_with("%"):
						return "%s%s%s%s" % [signed_text, word, note, _applies_words(effect)]
					return "%s %s%s%s" % [signed_text, word, note, _applies_words(effect)]
				"multiply":
					# physical_damage_taken x1.25: "Takes 25% more physical damage".
					if is_number and name.ends_with("_damage_taken"):
						var pct: int = roundi((amount - 1.0) * 100.0)
						return "Takes %d%% %s %s damage" % [absi(pct), "more" if pct >= 0 else "less",
							name.trim_suffix("_damage_taken")]
					if is_number and is_equal_approx(amount, 0.5):
						return "%s halved%s" % [_ucfirst(word), _applies_words(effect)]
					return "%s x%s%s" % [_ucfirst(word), shown, _applies_words(effect)]
				"set":
					return "%s set to %s" % [_ucfirst(word), shown]
		"skills", "attributes":
			if mode == "raise_to":
				var group: String = value.substr(ns.length() + 1).replace(".", " ").replace("_", " ")
				return "%s %s at least %s" % [group.capitalize(), ns, shown]
		"world":
			# Stage 5: life off the battlefield (world.food_use ...).
			var wword: String = str(WORLD_WORDS.get(name, name.replace("_", " ")))
			if mode == "multiply":
				return "%s x%s" % [_ucfirst(wword), shown]
			if wword.begins_with("%"):
				return "%s%s" % [signed_text, wword]
			return "%s %s" % [signed_text, wword]
		"attribute", "skill":
			var label: String = name.replace("_", " ").capitalize()
			if mode == "raise_to":
				return "%s at least %s" % [label, shown]
			match mode:
				"fortify", "drain":
					return "%s %s%s" % [signed_text, label, note]
				"damage":
					var until: String = describe_cleared_by(effect.get("cleared_by", []), value)
					return "%s%s %s (until %s)" % [MINUS, shown, label, until]
	return ""


## "fire", "all damage", "magic damage": what a `resist.<name>` covers.
static func _resist_name(key: String) -> String:
	match key:
		"all":
			return "all damage"
		"magic":
			return "magic damage"
	return DamageType.display_name(key).to_lower()


## What clears lasting damage, from a `cleared_by` list: "full rest or White
## magic 5". An empty list is the default, a full rest or a restore of the value.
static func describe_cleared_by(cleared_by: Array, value: String = "") -> String:
	var clauses: Array = cleared_by
	if clauses.is_empty():
		clauses = [{"rest": "full"}, {"restore": value}]
	var parts: Array[String] = []
	for clause in clauses:
		if typeof(clause) != TYPE_DICTIONARY:
			continue
		for kind in clause:
			var want = clause[kind]
			match str(kind):
				"rest":
					parts.append(("%s rest" % str(want)))
				"heal":
					var rule: Dictionary = want if typeof(want) == TYPE_DICTIONARY else {}
					var school: String = str(rule.get("school", "")).trim_suffix("_magic").capitalize()
					var text: String = (school + " magic") if school != "" else "healing"
					if int(rule.get("min_level", 0)) > 0:
						text += " %d" % int(rule["min_level"])
					parts.append(text)
				"restore":
					parts.append("a restore")
				"cleanse":
					var rule: Dictionary = want if typeof(want) == TYPE_DICTIONARY else {}
					parts.append("a cleanse of %s" % str(rule.get("category", "its cause")))
	return " or ".join(parts)


## The lines for a status's triggers, each with the unit-reaction wording of
## describe_triggers (kept as a function of its own for status()).
static func _status_trigger_lines(entry: Dictionary, def: Dictionary) -> Array[String]:
	var lines: Array[String] = []
	for line in describe_triggers(def.get("triggers", []), entry):
		lines.append(line)
	return lines


## One line per aura the status emits, read from auras.json through
## AuraSystem — "Aura: Soothing Presence (allies within 2): heals 5 each turn".
## Who an aura reaches, in words (AuraSystem.AFFECTS).
const AURA_WHO: Dictionary = {"self": "self", "all": "everyone", "allies": "allies",
	"enemies": "enemies", "own_summons": "own summons", "nearest_ally": "the nearest ally"}


static func _status_aura_lines(def: Dictionary) -> Array[String]:
	var lines: Array[String] = []
	for aura_id in AuraSystem._aura_ids_of(def):
		var adef: Dictionary = AuraSystem.get_definition(aura_id)
		if adef.is_empty():
			continue
		var radius: int = int(adef.get("radius", 2))
		var affects: String = str(adef.get("affects", "allies"))
		var who: String = str(AURA_WHO.get(affects, affects))
		if bool(adef.get("self_included", false)) and affects != "self":
			who += " and self"
		var reach: String = "the whole battlefield" if radius >= 20 else "within %d" % radius
		if bool(adef.get("line_of_sight", false)):
			reach += " in sight"
		var effects: Array[String] = []
		for effect in adef.get("while_inside", []):
			var text: String = _aura_effect_text(effect)
			if text != "":
				effects.append(text)
		var per_stack: String = " (per stack)" if bool(adef.get("scales_with_stacks", false)) else ""
		lines.append("Aura: %s (%s %s): %s%s" % [str(adef.get("name", aura_id)), who, reach,
			", ".join(effects) if not effects.is_empty() else "no effect", per_stack])
	return lines


## Words for one effect of an aura's `while_inside` list. A borrowed amount
## ({"from": "status.value", "default": 5}) is shown as its default, the number
## the aura gives when no spell set one.
static func _aura_effect_text(effect: Dictionary) -> String:
	var amount = effect.get("amount", 0)
	if amount is Dictionary and amount.has("from"):
		amount = amount.get("default", 0)
	match str(effect.get("op", "")):
		"status":
			var sname: String = str(effect.get("status", "")).replace("_", " ")
			var text: String = sname
			if effect.has("chance") and float(effect["chance"]) < 100.0:
				text = "%d%% chance of %s" % [roundi(float(effect["chance"])), sname]
			var save_spec: Dictionary = effect.get("save", {})
			if not save_spec.is_empty():
				text += " (%s save DC %d)" % [str(save_spec.get("stat", "focus")).capitalize(),
					int(save_spec.get("dc", 12))]
			return text + " each turn"
		"heal":
			if amount is Dictionary and amount.has("pct_of"):
				return "heals %d%% of max HP each turn" % int(amount.get("value", 0))
			return "heals %d each turn" % int(amount)
		"damage":
			if amount is Dictionary and amount.has("pct_of"):
				return "%d%% of max HP as %s damage each turn" % [int(amount.get("value", 0)),
					DamageType.display_name(str(effect.get("type", "physical"))).to_lower()]
			return "%d %s damage each turn" % [int(amount),
				DamageType.display_name(str(effect.get("type", "physical"))).to_lower()]
		"modify":
			var value: String = str(effect.get("value", ""))
			var name: String = value.get_slice(".", 1)
			var mode: String = str(effect.get("mode", "fortify"))
			if mode == "multiply":
				# stat.magic_damage_taken x0.75 reads "-25% magic damage taken".
				var pct: int = roundi((float(amount) - 1.0) * 100.0)
				return "%+d%% %s" % [pct, name.replace("_", " ")]
			var sign_mult: int = -1 if mode == "drain" else 1
			if amount is Dictionary and amount.has("pct_of"):
				return "%+d%% of own %s" % [sign_mult * int(amount.get("value", 0)),
					str(amount["pct_of"]).trim_prefix("target.").replace("_", " ")]
			var n: int = sign_mult * int(amount)
			if value.begins_with("resist."):
				return "%+d%% %s resistance" % [n, _resist_name(name)]
			if name == "max_hp":
				return "%+d max HP" % n
			var word: String = str(STAT_WORDS.get(name, name.replace("_", " ")))
			if word.begins_with("%"):
				return "%+d%s" % [n, word]
			return "%+d %s" % [n, word]
	return ""


## "Can spread to an adjacent unit (15% chance each turn)", from the status's
## `spread` {to, reach?, chance, when}, as _process_status_spread() reads it.
static func _status_spread_line(spread: Dictionary) -> String:
	if spread.is_empty():
		return ""
	var chance: float = float(spread.get("chance", 0))
	if chance <= 0.0:
		return ""
	var who: String = "ally of its carrier" if str(spread.get("to", "")) == "adjacent_allies" else "unit"
	var where: String = "an adjacent " + who
	if int(spread.get("reach", 1)) > 1:
		where = "%s %s within %d tiles" % ["an" if who.begins_with("a") else "a", who, int(spread.get("reach", 1))]
	if spread.has("needs"):
		where += " that already suffers"
	return "Can spread to %s (%d%% chance each turn)" % [where, roundi(chance)]


# ============================================
# LASTING DAMAGE (party screen)
# ============================================

## One line listing a character's lasting damage (`damaged_values`) and what
## clears it: "Focus −2 (until full rest or White magic 5)". Entries on the
## same value with the same cure are added together. Returns "" when the
## character has none, so the party screen shows no line at all.
static func lasting_damage_line(character: Dictionary) -> String:
	var parts: Array[String] = []
	var totals: Dictionary = {}   # "label|until" -> amount, in first-seen order
	for entry in character.get("damaged_values", []):
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var value: String = str(entry.get("value", ""))
		var label: String = value.get_slice(".", 1).replace("_", " ").capitalize()
		var until: String = describe_cleared_by(entry.get("cleared_by", []), value)
		var key: String = "%s|%s" % [label, until]
		totals[key] = float(totals.get(key, 0.0)) + float(entry.get("amount", 0))
	for key in totals:
		parts.append("%s %s%s (until %s)" % [str(key).get_slice("|", 0), MINUS,
			_num(float(totals[key])), str(key).get_slice("|", 1)])
	return "; ".join(parts)


# ============================================
# TURN ORDER
# ============================================

## Tooltip for a name in the turn-order list: who it is, how hurt, and why
## they sit where they do in the order (initiative).
static func turn_order_unit(unit: Node) -> String:
	var lines: Array[String] = []
	lines.append(str(unit.unit_name))
	if "unit_archetype" in unit and str(unit.unit_archetype) != "":
		lines.append(str(unit.unit_archetype))
	lines.append("HP: %d/%d" % [unit.current_hp, unit.max_hp])
	if unit.max_mana > 0:
		lines.append("Mana: %d/%d" % [unit.current_mana, unit.max_mana])
	lines.append("Actions: %d/%d" % [unit.actions_remaining, unit.max_actions])
	if unit.has_method("get_initiative"):
		lines.append("Initiative: %d" % unit.get_initiative())
	if unit.is_bleeding_out:
		lines.append("Bleeding out: %d turn%s left"
			% [unit.bleed_out_turns, "" if unit.bleed_out_turns == 1 else "s"])

	# Short status list — name and turns left. The full wording is one hover
	# away on the unit itself; repeating it here would make a wall of text.
	if not unit.status_effects.is_empty():
		lines.append("")
		for entry in unit.status_effects:
			if StatusRules.is_sheet_status(str(entry.get("status", ""))):
				continue
			var sname: String = str(entry.get("status", "?")).replace("_", " ")
			var turns: int = int(entry.get("duration", 0))
			if turns > 0:
				sname += " (%d turn%s)" % [turns, "" if turns == 1 else "s"]
			lines.append(sname)
	return "\n".join(lines)


# ============================================
# BATTLE GRID TILES
# ============================================

## What standing on a terrain effect does at the start of your turn, built
## from CombatGrid.TERRAIN_HAZARDS — the same table
## CombatManager._process_terrain_effects() applies, so the words cannot drift
## from the rule. `value` is the tile's effect_value (its damage or healing).
## Examples: "5 fire damage and Burning at turn start",
##           "2 black damage at turn start, 30% chance of Cursed".
static func terrain_hazard_text(effect: int, value: int) -> String:
	var hazard: Dictionary = CombatGrid.hazard(effect)
	if hazard.is_empty():
		return ""
	if bool(hazard.get("blocks_sight", false)):
		return "Blocks line of sight"
	# The tile's own number in place of the borrow, so it reads "7 fire damage".
	var effects: Array = []
	for e in hazard.get("turn_start_inside", []):
		var shown: Dictionary = e.duplicate()
		if typeof(shown.get("amount", null)) == TYPE_DICTIONARY \
				and str(shown["amount"].get("from", "")) == "tile.value":
			shown["amount"] = value
		effects.append(shown)
	var parts: PackedStringArray = describe_effects(effects)
	if parts.is_empty():
		return ""
	var text: String = "At turn start: " + ", ".join(parts)
	if bool(hazard.get("water", false)):
		text += "; Water Walking ignores it"
	return text


## Which spell school draws +25% spellpower from casting while standing on
## each effect — CombatManager's terrain affinity block in the spellpower
## calculation. Blessed and cursed ground also weaken the opposed school.
const TERRAIN_EFFECT_SCHOOL: Dictionary = {
	CombatGrid.TerrainEffect.FIRE: "Fire",
	CombatGrid.TerrainEffect.ICE: "Water",
	CombatGrid.TerrainEffect.WET: "Water",
	CombatGrid.TerrainEffect.STORMY: "Air",
	CombatGrid.TerrainEffect.POISON: "Earth",
	CombatGrid.TerrainEffect.ACID: "Earth",
	CombatGrid.TerrainEffect.VOID: "Space",
	CombatGrid.TerrainEffect.BLESSED: "White",
	CombatGrid.TerrainEffect.CURSED: "Black",
}

## "The spirits of the living water answer readily here: +25% spellpower" —
## or "" when this spell gets no summoning terrain bonus on this ground.
## The rule is CombatManager.summon_terrain_affinity_for(), the same one the
## cast applies.
static func summon_terrain_line(spell: Dictionary, overworld_terrain: int) -> String:
	var affinity: Dictionary = CombatManager.summon_terrain_affinity_for(spell, overworld_terrain)
	if affinity.is_empty():
		return ""
	return "The spirits of %s answer readily here: +%d%% spellpower" % [
		str(affinity.get("label", "this place")),
		roundi(CombatManager.SUMMON_TERRAIN_BONUS_PCT * 100.0)]


const TILE_TYPE_TEXT: Dictionary = {
	CombatGrid.TileType.WALL: "Wall — impassable, blocks line of sight",
	CombatGrid.TileType.PIT: "Pit — impassable",
	CombatGrid.TileType.WATER: "Water",
	CombatGrid.TileType.DIFFICULT: "Difficult ground",
}


## Everything worth knowing about one tile of the battle grid, one fact per
## line: the ground it is, how it walks, what lies on it, how high it is, any
## hazard burning on it, and any zone laid over it. `zones` is the result of
## CombatManager.zones_at(pos), passed in so this stays testable without a
## running fight. Returns "" for a tile with nothing to say.
static func tile(grid: CombatGrid, pos: Vector2i, zones: Array = []) -> String:
	var t = grid.tiles.get(pos)
	if t == null:
		return ""
	var lines: Array[String] = []

	# Ground and passability. Plain floor on plains is the default and says
	# nothing, so it is left out to keep the common case quiet.
	var ground_name: String = Ground.name_of(t.ground) if not Ground.by_id(t.ground).is_empty() else ""
	var type_text: String = str(TILE_TYPE_TEXT.get(t.type, ""))
	var walk: String = ""
	if t.walkable and t.movement_cost > 1:
		walk = "costs %d movement" % t.movement_cost
	var ground_parts: Array[String] = []
	if ground_name != "" and (t.ground != 0 or type_text != "" or walk != ""):
		ground_parts.append(ground_name)
	if type_text != "":
		ground_parts.append(type_text)
	if walk != "":
		ground_parts.append(walk)
	if not ground_parts.is_empty():
		lines.append(" — ".join(ground_parts))

	# Obstacle (tree, rock...) and the cover it gives.
	var obs: Dictionary = grid.get_obstacle_at(pos)
	if not obs.is_empty():
		var obs_text: String = str(obs.name)
		if int(obs.hp) > 0:
			obs_text += " (HP: %d)" % int(obs.hp)
		if int(obs.cover_bonus) > 0:
			obs_text += " — +%d%% cover" % int(obs.cover_bonus)
		lines.append(obs_text)

	# Height. The bonus is RELATIVE — CombatGrid.get_height_advantage() is
	# attacker height minus target height — so it is stated per level above
	# the target rather than as a flat number for this tile.
	if t.height > 0:
		lines.append("Height %d — each level above a target: +5%% accuracy, +1 range, +damage" % t.height)

	# Terrain effect / hazard.
	if t.effect != CombatGrid.TerrainEffect.NONE:
		var eff_line: String = grid.get_effect_name(t.effect)
		if t.effect_duration > 0:
			eff_line += " (%d turn%s)" % [t.effect_duration, "" if t.effect_duration == 1 else "s"]
		elif t.effect_duration == -1:
			eff_line += " (lasting)"
		lines.append(eff_line)
		var what: String = terrain_hazard_text(t.effect, t.effect_value)
		if what != "":
			lines.append("  " + what)
		var school: String = str(TERRAIN_EFFECT_SCHOOL.get(t.effect, ""))
		if school != "":
			lines.append("  %s spells cast from here: +25%% spellpower" % school)
		# Who is spared — the same immunity rules _process_terrain_effects()
		# checks: flyers ignore everything, levitators only the harmful ones.
		var hazard: Dictionary = CombatGrid.hazard(t.effect)
		if bool(hazard.get("benign", false)):
			lines.append("  Flyers are untouched")
		elif not bool(hazard.get("blocks_sight", false)):
			lines.append("  Flyers and levitators are untouched")

	# Zones (mandalas, clouds, mud...). Traps are hidden by design and are
	# never named here — finding them is Thievery's job.
	for zone in zones:
		var zdef: Dictionary = zone.get("def", {})
		if bool(zdef.get("trap", false)):
			continue
		var ztext: String = str(zone.get("name", "Zone"))
		var turns: int = int(zone.get("turns_left", 0))
		if turns > 0:
			ztext += " (%d turn%s)" % [turns, "" if turns == 1 else "s"]
		lines.append(ztext)

	return "\n".join(lines)


## The tile tooltip while choosing where to move: the cover this tile would
## give (from CombatGrid.get_cover_info_at — pass {} when there is none or
## the tile is not a move destination) on top of everything tile() says.
## One label, so hazards still show while moving.
static func move_tile(grid: CombatGrid, pos: Vector2i, zones: Array = [],
		cover_info: Dictionary = {}) -> String:
	var lines: Array[String] = []
	if bool(cover_info.get("has_cover", false)):
		lines.append("+%d%% dodge vs ranged (cover: %s)"
			% [int(cover_info.get("dodge_bonus", 0)), str(cover_info.get("obstacle_name", ""))])
	var tile_text: String = tile(grid, pos, zones)
	if tile_text != "":
		lines.append(tile_text)
	return "\n".join(lines)


# ============================================
# ITEM SETS
# ============================================

## Readable names for the stat keys a set bonus may carry.
const _SET_STAT_NAMES: Dictionary = {
	"spellpower": "Spellpower", "max_mana": "Mana", "initiative": "Initiative",
	"max_hp": "HP", "damage": "Damage", "armor": "Armor", "dodge": "Dodge",
	"accuracy": "Accuracy", "crit_chance": "Crit Chance",
}


## "Set: Vajra & Bell — +3 Spellpower, +3 Mana, +2 Initiative when paired",
## built from ItemSystem.SET_BONUSES — the same table
## ItemSystem.calculate_equipment_stats() adds from. "" for an unknown set.
static func set_bonus(set_id: String) -> String:
	var set_def: Dictionary = ItemSystem.SET_BONUSES.get(set_id, {})
	if set_def.is_empty():
		return ""
	var parts: Array[String] = []
	var stats: Dictionary = set_def.get("stats", {})
	for key in stats:
		var label: String = str(_SET_STAT_NAMES.get(key, str(key).replace("_", " ").capitalize()))
		parts.append("%+d %s" % [int(stats[key]), label])
	return "Set: %s — %s when paired" % [str(set_def.get("name", set_id)), ", ".join(parts)]


# ============================================
# RITUAL IMPLEMENTS
# ============================================

## Skill id -> the school name spells.json uses. Same mapping as
## EnemySystem.SKILL_TO_SCHOOL.
const _SKILL_TO_SCHOOL: Dictionary = {
	"fire_magic": "Fire", "water_magic": "Water", "earth_magic": "Earth",
	"air_magic": "Air", "space_magic": "Space", "sorcery": "Sorcery",
	"enchantment": "Enchantment", "summoning": "Summoning",
	"white_magic": "White", "black_magic": "Black",
}


## The ritual meaning of a focus item, read from `ritual_metals` and
## `ritual_implements` in equipment_tables.json. A copper phurba serves fire
## through its metal and sorcery through its form, so it is the instrument for
## spells that are both. Returns "" for anything that is not a ritual
## implement, so callers can show the section only when it has something to say.
##
## A metal line is only shown when the item really carries that metal's skill
## bonus — the melong, for instance, is bronze but its bronze grants nothing,
## and saying otherwise would be a lie in a tooltip.
static func ritual_coding(item: Dictionary) -> String:
	if str(item.get("type", "")) != "focus":
		return ""
	var tables: Dictionary = ItemSystem.get_equipment_tables()
	var metals: Dictionary = tables.get("ritual_metals", {})
	var implements: Dictionary = tables.get("ritual_implements", {})
	var item_id: String = str(item.get("id", ""))
	var bonuses: Dictionary = item.get("skill_bonuses", {})
	var lines: Array[String] = []

	# --- The metal: which element it serves ---
	var metal_skill: String = ""
	var material: String = str(item.get("material", ""))
	if metals.has(material):
		var coding: Dictionary = metals[material]
		var grants: String = str(coding.get("grants", ""))
		if bonuses.has(grants):
			metal_skill = grants
			var element: String = str(coding.get("element", "")).capitalize()
			var skill_name: String = _skill_name(grants)
			var metal_name: String = material.replace("_", " ").capitalize()
			if element != "" and not skill_name.begins_with(element):
				# Conch, bone, turquoise: an element, but a rite rather than
				# that element's school.
				lines.append("%s belongs to %s, and serves %s." % [metal_name, element, skill_name])
			else:
				lines.append("%s serves %s." % [metal_name, skill_name])

	# --- The implement: which practice it is an instrument of ---
	# Matched on the id or name the same way verify_item_materials.gd does.
	var implement_key: String = ""
	var haystack: String = (item_id + " " + str(item.get("name", ""))).to_lower()
	for key in implements:
		if str(key).begins_with("_"):
			continue
		if str(key) in haystack:
			implement_key = str(key)
			break
	var implement_skill: String = ""
	if implement_key != "":
		var icoding: Dictionary = implements[implement_key]
		var article: String = "The " + implement_key
		if icoding.has("grants_skill"):
			implement_skill = str(icoding["grants_skill"])
			lines.append("%s is an instrument of %s." % [article, _skill_name(implement_skill)])
		elif icoding.has("grants_attribute"):
			lines.append("%s sharpens %s." % [article, str(icoding["grants_attribute"]).capitalize()])
		elif icoding.has("grants_stat"):
			# Only the melong today: magic_resistance_pct.
			lines.append("%s turns magic aside." % article)

	if lines.is_empty():
		return ""

	# --- Where the two meet: spells that draw on both ---
	var school_a: String = str(_SKILL_TO_SCHOOL.get(metal_skill, ""))
	var school_b: String = str(_SKILL_TO_SCHOOL.get(implement_skill, ""))
	if school_a != "" and school_b != "" and school_a != school_b:
		var both: Array[String] = _spells_of_both(school_a, school_b)
		if not both.is_empty():
			# "such as Ember and Firebolt" or "such as Ember, Firebolt and 18 more"
			var shown: Array[String] = []
			shown.assign(both.slice(0, 2))
			var named: String = " and ".join(shown)
			if both.size() > shown.size():
				named = "%s and %d more" % [", ".join(shown), both.size() - shown.size()]
			lines.append("Spells of both, such as %s, draw on each." % named)

	# --- Consecration grade (the id's prefix: plain .. legendary) ---
	# Malas run no consecration ladder — their material is their grade.
	if implement_key != "mala":
		var levels: Dictionary = tables.get("consecration_levels", {})
		for grade in levels:
			if item_id.begins_with(str(grade) + "_"):
				lines.append("Consecration: %s (%d of %d)"
					% [str(grade).capitalize(), int(levels[grade].get("magnitude", 0)), levels.size()])
				break

	return "\n".join(lines)


## "fire_magic" -> "Fire magic", "sorcery" -> "Sorcery".
static func _skill_name(skill_id: String) -> String:
	var words: String = skill_id.replace("_", " ")
	return words.substr(0, 1).to_upper() + words.substr(1)


## Spell names tagged with BOTH schools, lowest level first. Spells with
## exactly those two schools come before ones that carry a third, because
## they are the plainest example of the pairing.
static func _spells_of_both(school_a: String, school_b: String) -> Array[String]:
	var found: Array = []
	var spells: Dictionary = CharacterSystem.get_spell_database()
	for spell_id in spells:
		var spell = spells[spell_id]
		if typeof(spell) != TYPE_DICTIONARY:
			continue
		var schools: Array = spell.get("schools", [])
		if school_a in schools and school_b in schools:
			var extra: int = 0 if schools.size() == 2 else 1
			found.append([extra, int(spell.get("level", 99)), str(spell.get("name", spell_id))])
	# Sort by [extra schools, level, name] — plainest, lowest first.
	found.sort_custom(func(a, b):
		if a[0] != b[0]:
			return a[0] < b[0]
		if a[1] != b[1]:
			return a[1] < b[1]
		return a[2] < b[2])
	var names: Array[String] = []
	for f in found:
		names.append(f[2])
	return names


# ── Spells ──────────────────────────────────────────────────────────────────
# A spell is a list of effects (spec 4.3), so what it does is worded by the same
# describe_effects machinery a status uses, plus a few spell-only things: who
# it aims at, its area, its saving throw, and the spellpower a cast adds.
# tools/content/sections/_effects_words.py is the Python port that words the
# CONTENT.md context line; tools/fixtures/spell_wording.json is this side of
# exactly that list (see verify_tooltips). Change a wording here, then there.

## Who a spell aims at, by `target.type` then `target.eligible` (the "" key is
## the answer when `eligible` is absent or not listed).
const SPELL_TARGET_WORDS: Dictionary = {
	"single": {"enemy": "one enemy", "ally": "one ally", "self": "yourself",
		"ally_or_self": "one ally or yourself", "corpse": "a fallen ally",
		"all": "any one unit", "any": "any one unit", "": "one unit"},
	"aoe": {"enemy": "enemies in the area", "ally": "allies in the area",
		"all": "everyone in the area", "undead_enemy": "undead enemies in the area",
		"": "any tile"},
	"ground": {"": "a chosen tile"},
	"self": {"": "yourself"},
	"party": {"": "your whole party"},
	"global": {"enemy": "all enemies", "living_enemy": "all living enemies",
		"dead_ally": "all fallen allies", "others": "every other unit",
		"all": "every unit", "": "everyone"},
	"battlefield": {"others": "every other unit on the battlefield",
		"": "the whole battlefield"},
	"corpse": {"": "a body on the field"},
	"multi_target": {"enemy": "2 to 5 strikes at enemies (more with spellpower)", "": "2 to 5 strikes (more with spellpower)"},
	"two_allies": {"": "an ally and yourself"},
	"special": {"": "special (see the description)"},
}

## What a `status` selector's tag reads as ("all_negative" -> "negative effects").
const SELECT_TAG_WORDS: Dictionary = {
	"all_negative": "negative effects", "negative": "negative effects",
	"mental_negative": "mental negative effects", "magical": "magical effects",
	"positive": "positive effects", "any_positive": "positive effects",
	"any_negative": "negative effects", "any_mental": "mental effects",
}


## The whole tooltip of a spell: name, level, cost, then what it does
## (spell_body), then its written description. `caster` is the casting unit
## (a Node) when there is one: spell damage and healing then show the
## spellpower that unit would add; without one they say "(plus spellpower)".
## `header: false` leaves out the name and level lines for a screen that
## already shows them (the shop), but keeps the cost.
static func spell(spell: Dictionary, caster = null, header: bool = true) -> String:
	var lines: Array[String] = []
	if header:
		lines.append(str(spell.get("name", "Unknown Spell")))
		lines.append("Level %d, %s" % [int(spell.get("level", 1)), CombatManager.get_spell_tier_display(spell)])
		var reqs: String = CombatManager.get_spell_skill_reqs(spell)
		if reqs != "":
			lines.append(reqs)
	lines.append("Cost: %d mana" % SpellInfo.mana_cost(spell))
	for line in spell_body(spell, caster):
		lines.append(line)
	var desc: String = str(spell.get("description", ""))
	if desc != "":
		lines.append("")
		lines.append(desc)
	return "\n".join(lines)


## What a spell does, one line each: who it aims at, its area, the effects
## that always land, then the save and what each side of it does. Every line
## starts with a capital. A spell whose `save` has no `on_save` effects (the
## 23 whose save nothing rolls yet) gets NO save line: its effects always
## land, and the tooltip must not say otherwise.
static func spell_body(spell: Dictionary, caster = null) -> PackedStringArray:
	var out := PackedStringArray()
	var target_line: String = "Target: " + _spell_target_words(spell.get("target", {}))
	match SpellInfo.delivery_kind(spell):
		"touch":
			target_line += " in melee reach"
		"bolt":
			target_line += " (a bolt: the first unit or wall in its way stops it)"
		"beam":
			target_line += " (a beam: it stops at the first wall)"
	out.append(target_line)
	var area = spell.get("area", null)
	if typeof(area) == TYPE_DICTIONARY and not area.is_empty():
		out.append("Area: " + AoEResolver.describe(area))
	var fail_parts: Array[String] = []
	var pass_parts: Array[String] = []
	var mixed_parts: Array[String] = []
	for effect in SpellInfo.effects_of(spell):
		if typeof(effect) != TYPE_DICTIONARY:
			continue
		var text: String = _spell_effect_text(effect, spell, caster)
		if text == "":
			continue
		match str(effect.get("on_save", "")):
			"fail":
				fail_parts.append(text)
			"pass":
				pass_parts.append(text)
			"mixed":
				mixed_parts.append(text)
			_:
				out.append(_ucfirst(text))
	if not fail_parts.is_empty() or not pass_parts.is_empty() or not mixed_parts.is_empty():
		var save: Dictionary = spell.get("save", {})
		var rolls: int = int(save.get("rolls", 1))
		var line: String = "Save (%s, %s%s): " % [str(save.get("stat", "?")).capitalize(),
			"DC %d" % int(save["dc"]) if save.has("dc") else str(save.get("tier", "medium")).replace("_", " "),
			(", rolled %d times" % rolls) if rolls > 1 else ""]
		var branches: Array[String] = []
		if not fail_parts.is_empty():
			branches.append(("if every roll fails " if rolls > 1 else "on a fail ") + ", ".join(fail_parts))
		if not mixed_parts.is_empty():
			branches.append("if some fail " + ", ".join(mixed_parts))
		if not pass_parts.is_empty():
			branches.append(("if every roll passes " if rolls > 1 else "on a pass ") + ", ".join(pass_parts))
		out.append(line + "; ".join(branches))
	var on_kill: Dictionary = spell.get("on_kill", {})
	if on_kill.has("raise"):
		out.append("If it kills: the body rises as a %s on your side" % str(on_kill["raise"]).replace("_", " "))
	var prop: Dictionary = spell.get("delivery", {}).get("propagation", {})
	if prop.has("chain"):
		var chain: Dictionary = prop["chain"]
		out.append("Chains to %s more enemies within %d tiles, %d%% weaker each jump" % [
			_grows_words(chain.get("count", 0)), int(chain.get("range", 3)),
			roundi(float(chain.get("falloff", 0)) * 100.0)])
	if prop.has("cascade"):
		var cascade: Dictionary = prop["cascade"]
		out.append("If it kills, it strikes on at the nearest enemy within %d tiles (up to %d times)"
			% [int(cascade.get("range", 3)), int(cascade.get("max", 1))])
	if prop.has("pierce"):
		var through: String = _grows_words(prop["pierce"].get("count", 0))
		out.append("Pierces %s more unit%s on its line" % [through, "" if through == "1" else "s"])
	if prop.has("bounce"):
		out.append("Ricochets %s times to the nearest unit within %d tiles, friend or foe" % [
			_grows_words(prop["bounce"].get("count", 0)), int(prop["bounce"].get("range", 3))])
	if prop.has("split"):
		out.append("Splits into %s shards on enemies within %d tiles, at %d%% power" % [
			_grows_words(prop["split"].get("count", 0)), int(prop["split"].get("spread", 1)),
			roundi(float(prop["split"].get("power", 0.5)) * 100.0)])
	if prop.has("linger"):
		out.append("Leaves a %s zone where it lands for %d turns" % [
			str(prop["linger"].get("zone", "")).replace("_", " "), int(prop["linger"].get("turns", 3))])
	if bool(prop.get("return", false)):
		out.append("Comes back to you, striking everyone on the way")
	return out


## A number that may grow with the cast: "3", or "2 (+1 per 40 spellpower)".
static func _grows_words(n) -> String:
	if typeof(n) != TYPE_DICTIONARY:
		return _num(float(n))
	var per: float = float(n.get("per_spellpower", 0))
	var growth: String = ("+1 per %d spellpower" % roundi(1.0 / per)) if per > 0.0 and per < 1.0 \
		else "+%s per spellpower" % _num(per)
	return "%s (%s)" % [_num(float(n.get("base", 0))), growth]


## Lower-case the first letter of a line ("Cannot move" -> "cannot move"),
## but never inside a status name: "Fire Resistance (..)" starts with the
## status Fire_Resistance and keeps its capitals. The Python side is `_lc` in
## tools/content/sections/_effects_words.py; keep them the same.
static func lowercase_first(text: String) -> String:
	for sname in CombatManager._status_effects:
		var shown: String = str(CombatManager._status_effects[sname].get("name", sname)).replace("_", " ")
		if shown != "" and text.begins_with(shown):
			var rest: String = text.substr(shown.length())
			if rest == "" or rest.begins_with(" (") or rest.begins_with(",") or rest.begins_with(";"):
				return text
	return text.substr(0, 1).to_lower() + text.substr(1)


static func _ucfirst(text: String) -> String:
	return text.substr(0, 1).to_upper() + text.substr(1)


## "one enemy", "enemies in the area", "a chosen tile within 4 tiles".
static func _spell_target_words(target) -> String:
	if typeof(target) != TYPE_DICTIONARY:
		return "?"
	var type: String = str(target.get("type", ""))
	var eligible: String = str(target.get("eligible", ""))
	var by_type: Dictionary = SPELL_TARGET_WORDS.get(type, {})
	var text: String
	if by_type.is_empty():
		text = type.replace("_", " ")
	else:
		text = str(by_type.get(eligible, by_type.get("", type.replace("_", " "))))
	var reach = target.get("range", null)
	if typeof(reach) in [TYPE_INT, TYPE_FLOAT]:
		text += " within %d tile%s" % [int(reach), "" if int(reach) == 1 else "s"]
	match str(target.get("aim_holds", "")):
		"obstacle":
			text += ", aimed at an obstacle"
		"own_obstacle":
			text += ", aimed at an obstacle it put up"
	return text


## The article for `word`: "an inscribed circle", "a pillar".
static func _a(word: String) -> String:
	return "an" if word.left(1).to_lower() in ["a", "e", "i", "o", "u"] else "a"


## What an item's `effects` do, one capitalised line each (a potion, a bomb):
## worded as a status's effects are, a removal as a spell's. Item amounts get
## no spellpower, so nothing says "plus spellpower".
static func item_effect_lines(effects: Array) -> Array[String]:
	var out: Array[String] = []
	for e in effects:
		if typeof(e) != TYPE_DICTIONARY:
			continue
		var text: String
		if str(e.get("op", "")) == "status" and str(e.get("action", "")) != "apply":
			text = _spell_status_action(e)
		else:
			text = _effect_sentence(e, {}, "", "")
		if text != "":
			out.append(text.substr(0, 1).to_upper() + text.substr(1))
	return out


## One spell effect as a lower-case phrase, saves aside (spell_body groups
## those). Falls back to the shared effect sentence for everything a status
## words too.
static func _spell_effect_text(effect: Dictionary, spell: Dictionary, caster) -> String:
	var op: String = str(effect.get("op", ""))
	var text: String = ""
	match op:
		"damage":
			text = _effect_sentence(effect, {}, "", "")
			# Every damage that is not `plain` gets spellpower, a percentage or a
			# borrowed amount (Liberate, Implosion) included
			if not bool(effect.get("plain", false)):
				if caster is Node:
					text += " (plus %d spellpower)" % CombatManager._calculate_spell_bonus(caster, spell)
				else:
					text += " (plus spellpower)"
			if effect.has("drain"):
				text += ", and the caster regains %d%% of it as HP" % int(effect["drain"])
		"heal":
			text = _effect_sentence(effect, {}, "", "")
			var amount = effect.get("amount", 0)
			if typeof(amount) in [TYPE_INT, TYPE_FLOAT]:
				if caster is Node:
					text += " (plus %d spellpower)" % int(CombatManager._calculate_spell_bonus(caster, spell) * 0.5)
				else:
					text += " (plus half of spellpower)"
		"status":
			var shown: Dictionary = effect.duplicate()
			if str(effect.get("action", "")) == "apply":
				# A status with no duration lasts as long as the spell does.
				if not shown.has("duration"):
					shown["duration"] = "spellpower"
				text = _effect_sentence(shown, {}, "", "")
			else:
				text = _spell_status_action(effect)
		"pick_one":
			var members: Array[String] = []
			for member in effect.get("of", []):
				if typeof(member) == TYPE_DICTIONARY:
					members.append(_spell_effect_text(member, spell, caster))
			text = "one of " + ", ".join(members) + ", picked at random"
		"move":
			text = _spell_move_text(effect)
		"summon":
			var what: String = str(effect.get("as", "")).replace("_", " ")
			var count_spec = effect.get("count", 1)
			if typeof(count_spec) == TYPE_DICTIONARY and count_spec.has("min"):
				text = "summons %s x%d-%d" % [what, int(count_spec["min"]), int(count_spec["max"])]
			elif typeof(count_spec) == TYPE_DICTIONARY:
				var per: float = float(count_spec.get("per_spellpower", 0))
				var growth: String = ("+1 per %d spellpower" % roundi(1.0 / per)) if per > 0.0 and per < 1.0 \
					else "+%s per spellpower" % _num(per)
				text = "summons %s x%s (%s, at most %d)" % [what,
					_num(float(count_spec.get("base", 1))), growth, EffectVocab.MAX_SUMMON_COUNT]
			else:
				var count: int = int(count_spec)
				text = ("summons a " + what) if count == 1 else "summons %s x%d" % [what, count]
			var lasts = effect.get("duration", null)
			if typeof(lasts) in [TYPE_INT, TYPE_FLOAT]:
				text += " for %d turns" % int(lasts)
			elif lasts != null:
				text += " for the spell's duration"
			if str(effect.get("from", "")) == "corpses_in_area":
				text = "every body in the area rises as a " + what
		"zone":
			var zone_name: String = str(effect.get("zone", "")).replace("_", " ")
			text = ("opens %s %s gate between its tile and the aimed one" % [_a(zone_name), zone_name]) \
				if bool(effect.get("gate", false)) else "lays %s %s zone" % [_a(zone_name), zone_name]
			var length = effect.get("duration", null)
			if typeof(length) in [TYPE_INT, TYPE_FLOAT]:
				text += " for %d turn%s" % [int(length), "" if int(length) == 1 else "s"]
			elif length != null:
				text += " for the spell's duration"
			if bool(effect.get("sinks", false)):
				text += ", sinking to low ground"
		"kill":
			text = "kills it outright"
			if str(effect.get("on_save", "")) == "fail":
				text += " (immune: %s)" % ", ".join(PackedStringArray(effect.get("immune", ["boss"])))
		"resurrect":
			text = "raises %s with %d%% HP" % [
				"every fallen ally" if str(effect.get("scope", "")) == "all_allies" else "the fallen ally",
				int(effect.get("hp_pct", 100))]
			if bool(effect.get("cleanse", false)):
				text += " and cleanses them"
		"modify":
			var amount = effect.get("amount", 0)
			if typeof(amount) == TYPE_DICTIONARY and amount.has("pct_of"):
				text = "%s %d%% of the target's %s" % [
					"restores" if str(effect.get("mode", "")) == "restore" else "takes",
					int(amount.get("value", 0)),
					str(amount["pct_of"]).get_slice(".", 1).replace("_", " ")]
			else:
				text = _effect_sentence(effect, {}, "", "")
		"terrain":
			if effect.has("obstacle"):
				var ob: String = str(effect["obstacle"]).replace("_", " ")
				text = ("raises a %s on each tile of: %s" % [ob, AoEResolver.describe(effect["aoe"])]) \
					if effect.has("aoe") else "leaves %s %s where it struck" % [_a(ob), ob]
				if effect.has("turns"):
					text += " for %d turns" % int(effect["turns"])
				var hp = effect.get("hp", null)
				if typeof(hp) == TYPE_DICTIONARY:
					text += " (HP %s%s)" % [_borrowed_words(hp, {}),
						(", at least %s" % _num(float(hp["min"]))) if hp.has("min") else ""]
				elif hp != null:
					text += " (%s HP)" % _num(float(hp))
			elif effect.has("topple"):
				text = "brings down the obstacle there"
			elif effect.has("break_obstacles"):
				text = "breaks %d obstacles on the field" % int(effect["break_obstacles"])
			elif effect.has("place"):
				var where: String = ("the area (%s)" % AoEResolver.describe(effect["aoe"])) \
					if effect.has("aoe") else "the area"
				text = "fills %s with %s" % [where, str(effect["place"])]
				text += (" for %d turns" % int(effect["turns"])) if effect.has("turns") \
					else " for the spell's duration"
				if effect.has("value"):
					text += ", strength %s" % _num(float(effect["value"]))
			else:
				text = "clears %s from the area" % " and ".join(PackedStringArray(effect.get("clear", [])))
				if bool(effect.get("clouds", false)):
					text += ", and disperses clouds"
		"corpse":
			text = "leaves no body to raise"
		"strike":
			text = strike_words(effect)
		"imbue":
			text = "loads its next arrow with " + (str(effect["spell"]).replace("_", " ") \
				if effect.has("spell") else "the best single-target spell it knows")
			text += " (paid now)"
		"mark":
			text = "marks the target"
		"examine":
			text = "studies the target (you see its stats)"
		"recruit":
			text = "wins it over to the user's side"
		"steal_item":
			text = "takes one thing it carries (a consumable first)"
		"attune":
			text = "puts on a charm it carries" + ((" (%s)" % str(effect["school"])) if effect.has("school") else "")
			var also: Array[String] = []
			for add in effect.get("adds", []):
				also.append(lowercase_first(_effect_sentence(add, {}, "", "")))
			if not also.is_empty():
				text += ", with %s for that charm's school" % ", ".join(also)
		"choose":
			var options: Array[String] = []
			for option in effect.get("of", []):
				var said: Array[String] = []
				for member in option.get("effects", []):
					var words: String = _spell_effect_text(member, spell, caster)
					if words == "":
						continue
					match str(member.get("on_save", "")):
						"fail":
							words += " (on a failed save)"
						"pass":
							words += " (on a passed save)"
					said.append(words)
				options.append("%s: %s" % [str(option.get("label", "?")), ", ".join(said)])
			text = "one of, as its user picks — " + "; ".join(options)
		"action":
			var n: int = int(effect.get("amount", 1))
			text = "gives %d extra action%s" % [n, "" if n == 1 else "s"]
			if bool(effect.get("beyond_max", false)):
				text += ", even past its most"
		_:
			text = _effect_sentence(effect, {}, "", "")
	if text == "":
		return ""
	if effect.has("nearest"):
		var side: String = {"allies_in_area": "allies", "enemies_in_area": "enemies"}.get(
			str(effect.get("to", "")), "units")
		var n: int = int(effect["nearest"])
		var one: String = "ally" if side == "allies" else side.trim_suffix("s")
		text += (" to the nearest %s" % one) if n == 1 else " to the %d nearest %s" % [n, side]
	if str(effect.get("to", "")) == "touched":
		text += " to whatever it touches"
	for condition in effect.get("if", []):
		if typeof(condition) == TYPE_DICTIONARY and condition.has("target_has_status"):
			text += " if the target has %s" % str(condition["target_has_status"]).replace("_", " ")
		# A kill is worded here, not by _effect_sentence, so its HP line too.
		if typeof(condition) == TYPE_DICTIONARY and op == "kill":
			text += _hp_line_words(condition)
			if condition.has("target_is"):
				text += " if it is a %s" % str(condition["target_is"]).replace("_", " ")
		# A removal is worded here, not by _effect_sentence, so its side too.
		if typeof(condition) == TYPE_DICTIONARY and condition.has("target_side") \
				and op == "status" and str(effect.get("action", "")) != "apply":
			text += " from %s" % ("allies" if str(condition["target_side"]) == "ally" else "enemies")
		# What a technique's effect waits on (perks P2).
		# (A modify words its own `if`.)
		if typeof(condition) == TYPE_DICTIONARY and op != "modify" and (condition.has("blow_landed") or condition.has("blow_killed") \
				or condition.has("removed_any") or condition.has("target_is_self") \
				or condition.has("target_has_flag")):
			text += ", " + condition_words(condition)
		if typeof(condition) == TYPE_DICTIONARY and condition.has("target_is") and op in ["action", "strike", "mark"]:
			text += ", if it is a %s" % str(condition["target_is"]).replace("_", " ")
	return text


## A technique's weapon blow (op `strike`) in words: "strikes with its weapon
## at 130% damage, ignores 15% of armor".
static func strike_words(effect: Dictionary) -> String:
	var power: float = float(effect.get("power_pct", 100))
	if power <= 0.0:
		return "grabs at the target (a hit roll, no damage)"
	var text: String = "strikes with its weapon"
	if power != 100.0:
		text += " at %s%% damage" % _num(power)
	var bits: Array[String] = []
	if effect.has("accuracy"):
		bits.append("+%s to hit" % _num(float(effect["accuracy"])))
	match str(effect.get("hit", "roll")):
		"sure":
			bits.append("a sure hit (95%)")
		"always":
			bits.append("no roll to hit")
	if effect.has("armor_ignore_pct"):
		bits.append("ignores %s%% of armor" % _num(float(effect["armor_ignore_pct"])))
	if effect.has("resist_ignore_pct"):
		bits.append("ignores %s%% of resistance" % _num(float(effect["resist_ignore_pct"])))
	var push = effect.get("push", null)
	if typeof(push) == TYPE_DICTIONARY:
		var t: int = int(push.get("tiles", 1))
		var p: String = "pushes it %d tile%s first" % [t, "" if t == 1 else "s"]
		if push.has("blocked_damage_bonus_pct"):
			p += " (+%s%% damage if it has nowhere to go)" % _num(float(push["blocked_damage_bonus_pct"]))
		bits.append(p)
	if not bits.is_empty():
		text += ", " + ", ".join(bits)
	return text


## The words for a status selector: "Bleeding, Poisoned", "all negative
## effects", "one negative effect".
static func _select_words(select: Dictionary) -> String:
	var names: Array = select.get("names", [])
	if not names.is_empty():
		return ", ".join(PackedStringArray(names)).replace("_", " ")
	var tag: String = str(select.get("tag", ""))
	var what: String = str(SELECT_TAG_WORDS.get(tag, tag.replace("_", " ") + " effects"))
	if select.has("count") and int(select["count"]) == 1:
		return "one " + what.trim_suffix("s")
	return "all " + what


## A spell's status remove / steal / transfer / convert, in words.
static func _spell_status_action(effect: Dictionary) -> String:
	var what: String = _select_words(effect.get("select", {}))
	match str(effect.get("action", "")):
		"remove":
			return "removes " + what
		"steal":
			return "steals " + what
		"transfer":
			return "moves %s from %s onto %s" % [what,
				str(effect.get("from", "the target")).replace("_", " "),
				str(effect.get("onto", "the target")).replace("_", " ")]
		"share":
			var lasting: String = ""
			if effect.has("max_duration"):
				var most: int = int(effect["max_duration"])
				lasting = " (at most %d turn%s)" % [most, "" if most == 1 else "s"]
			return "shares the caster's %s%s" % [what.trim_prefix("all "), lasting]
		"amplify":
			var factor: int = int(effect.get("factor", 2))
			return ("doubles %s" % what) if factor == 2 else "multiplies %s by %d" % [what, factor]
		"convert":
			return "converts %s into %s %s damage each (within %d tiles)" % [what,
				_num(float(effect.get("per_status", 0))),
				DamageType.display_name(str(effect.get("damage_type", "physical"))).to_lower(),
				int(effect.get("radius", 1))]
	return str(effect.get("action", ""))


## A spell's forced movement: "pushes the target 2 tiles in a random
## direction (give or take 1), further with spellpower, and 25 damage if it
## hits something", "teleports the caster up to 4 tiles".
static func _spell_move_text(effect: Dictionary) -> String:
	var mode: String = str(effect.get("mode", ""))
	var tiles: int = int(effect.get("tiles", 1))
	var tile_text: String = "%d tile%s" % [tiles, "" if tiles == 1 else "s"]
	match mode:
		"teleport":
			return "teleports the caster up to " + tile_text
		"scatter":
			return "scatters the target up to " + tile_text
		"swap":
			return "swaps places with the target"
		"behind":
			return "teleports behind the target"
		"adjacent":
			return "surfaces beside the target"
		"dash":
			return "runs up to " + tile_text + " to the target"
		"withdraw":
			return "falls back to its own side's back line"
	var text: String = "%s the target %s" % ["pulls" if mode == "pull" else "pushes", tile_text]
	if str(effect.get("direction", "")) == "random":
		text += " in a random direction"
	if effect.has("variance"):
		text += " (give or take %d)" % int(effect["variance"])
	if effect.has("per_spellpower"):
		text += ", further with spellpower"
	if int(effect.get("blocked_damage", 0)) > 0:
		text += ", and %d damage if it hits something" % int(effect["blocked_damage"])
	return text
