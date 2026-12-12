class_name StatusOps
## Reaching into a unit's list of statuses and changing what is on it.
##
## Dispel and cleanse are the obvious cases, but they are two points on a wider
## surface: a spell that strips an enemy's blessings and wears them itself, a
## fire mage who lifts the burning off her allies and hands it to the people who
## set it, a flash that spends every debuff on you as a bolt of light. Those are
## all the same operation — SELECT some statuses, then do something with them —
## and each had been written as its own unread `special` key.
##
## THE BUG THIS REPLACES. `statuses_removed` is a list of what to remove, and
## the combat reader used only its LENGTH:
##
##     var cleansed = _cleanse_status_effects(target, statuses_removed.size())
##
## So `cooling_mist: ["Burning"]` removed one arbitrary debuff rather than the
## burning, `freedom: ["Rooted","Slowed","Held",...]` removed four arbitrary
## debuffs, and — worst — `cleanse: ["all_negative"]` removed exactly
## ONE, because the list has one element in it. Four spells promising to remove
## everything removed one thing each.
##
## The overworld path in main_menu.gd read the same field correctly the whole
## time, matching names and honouring `all_negative`. So the same spell behaved
## one way on the map and another in a fight.

## What can be done with a selection.
## In vocab.json; notes kept from the old literal:
##   remove: take them off
##   steal: take them off one unit and put them on another
##   transfer: move them from one unit to another, keeping stack counts
##   convert: spend them for something else — damage, healing
##   share: copy the caster's onto the target (perks P2: Absolute Presence)
##   amplify: multiply their stacks (perks P2: Masterwork)
static var OPS: Array[String] = VocabData.list("StatusOps", "OPS")

## Named groups a selector may ask for, alongside or instead of literal names.
## In vocab.json; notes kept from the old literal:
##   all_negative: every magical negative status
##   negative: the same thing; both spellings appear in the data
##   positive: every magical positive status
##   mental_negative: the mind-affecting negative ones
##   any_negative: every negative status, magical or not (perks P1)
##   any_positive: every positive status, magical or not (perks P2)
##   any_mental: every status of category mental (perks P2)
##   magical: positive and negative alike, which is what a true dispel is
static var TAGS: Array[String] = VocabData.list("StatusOps", "TAGS")

static func is_op(op: String) -> bool:
	return op in OPS


static func is_tag(tag: String) -> bool:
	return tag in TAGS


static func explain_unknown_op(op: String) -> String:
	return ("'%s' is not in StatusOps.OPS, so nothing performs it; the spell "
		+ "would report success and change no statuses") % op


static func explain_unknown_tag(tag: String) -> String:
	return ("'%s' is neither a status name nor a StatusOps.TAGS group, so it "
		+ "selects nothing") % tag


## Does one status entry match this selector?
##
## `defs` is CombatManager's status definition table, which carries each
## status's `polarity` (positive / negative) and `categories`. A dispel takes
## what is `magical`. A selector with neither `names` nor `tag` matches
## nothing, deliberately — an empty selector that matched everything would make
## a typo catastrophic rather than inert.
static func matches(entry: Dictionary, selector: Dictionary, defs: Dictionary) -> bool:
	# `duration_at_most` (perks P1): only an entry with that many turns or
	# fewer left (Now You See Me sheds the nearly-gone).
	if selector.has("duration_at_most") and int(entry.get("duration", 0)) > int(selector["duration_at_most"]):
		return false
	var name: String = entry.get("status", "")
	if name == "":
		return false
	var def: Dictionary = defs.get(name, {})
	var polarity: String = str(def.get("polarity", ""))
	var magical: bool = "magical" in def.get("categories", [])

	for wanted in selector.get("names", []):
		if name.to_lower() == str(wanted).to_lower():
			return true

	var tag: String = selector.get("tag", "")
	match tag:
		"all_negative", "negative":
			return polarity == "negative" and magical
		"any_negative":
			# Every negative status, magical or not (perks P1).
			return polarity == "negative"
		"any_positive", "any_mental":
			# What the sheet owns (a perk's, an upgrade's) and a creature's
			# nature are not something to take, share or double (perks P2).
			if StatusRules.is_sheet_status(name) or "innate" in def.get("categories", []):
				return false
			if tag == "any_mental":
				return "mental" in def.get("categories", [])
			return polarity == "positive"
		"positive":
			return polarity == "positive" and magical
		"mental_negative":
			# The mind's statuses carry category `mental` (stage 4 leftovers,
			# tools/migrate_mantras_4.py MENTAL), the same group resist.mental
			# and immune:mental reach.
			return polarity == "negative" and magical and "mental" in def.get("categories", [])
		"magical":
			# A dispel does not care whose side an effect is on.
			return magical
		"disease":
			# A sickness, whatever magic is in it (Cauterize burns one out).
			return "disease" in def.get("categories", [])
	return false


## Every status entry on `unit` this selector picks, newest first so that
## `count` takes the most recently applied — a shield you just raised goes
## before the one that has been ticking for three turns.
##
## Returns the entries themselves, which are the live dictionaries inside
## `unit.status_effects`, so a caller can read a stolen buff's remaining
## duration before removing it.
static func select(unit: Node, selector: Dictionary, defs: Dictionary) -> Array:
	if unit == null or not "status_effects" in unit:
		return []
	return select_from(unit.status_effects, selector, defs)


## The same selection against a bare list of status entries.
##
## A combat unit keeps its statuses on `status_effects`; a character walking the
## map keeps them in `overworld_statuses` on a plain Dictionary, with the same
## `{"status": name, "duration": n}` shape. Selecting is identical either way,
## and it was writing the map's second copy of "which of these do I remove" that
## first showed the two halves had drifted apart.
static func select_from(entries: Array, selector: Dictionary, defs: Dictionary) -> Array:
	var picked: Array = []
	for i in range(entries.size() - 1, -1, -1):
		var entry: Dictionary = entries[i]
		if matches(entry, selector, defs):
			picked.append(entry)
	var cap: int = int(selector.get("count", 0))
	if cap > 0 and picked.size() > cap:
		picked = picked.slice(0, cap)
	return picked


# ── The overworld tick ───────────────────────────────────────────────────────

## Advance every party member's overworld statuses by one step.
##
## Lives here rather than in the overworld scene because it mutates party data
## and has a rule worth testing: ONLY A DAMAGE-OVER-TIME DAMAGES. The scene's
## version assumed every entry in the list was a poison, because for a long
## time every entry was — so the first buff to land there would have cost the
## party health once a step and announced itself as "Blessed -3 HP".
##
## Returns one line per thing that happened, for the caller to show however it
## shows things.
static func tick_overworld(party: Array, defs: Dictionary) -> Array[String]:
	var log_lines: Array[String] = []
	for character in party:
		if character.get("statuses", []).is_empty():
			continue
		# The sheet as a unit (stage 5): each status's own `periodic` and
		# turn_start triggers run as they would at a turn start in a fight;
		# off the battlefield nothing dies (SheetUnit stops at 1 HP).
		var sheet: SheetUnit = SheetUnit.of(character)
		var hp_before: int = sheet.current_hp
		var hurting: Array[String] = []
		for entry in sheet.status_effects:
			if is_damage_over_time(entry, defs.get(entry.get("status", ""), {})):
				hurting.append(str(entry.get("status", "")).replace("_", " "))
		CombatManager._tick_status_effects_at(sheet, "turn_start")
		if sheet.current_hp < hp_before:
			log_lines.append("%s: %s -%d HP" % [sheet.unit_name, ", ".join(hurting),
				hp_before - sheet.current_hp])
		# One step off each turn-counted duration; a count of fights, or a
		# status that only a save or nothing ends, waits.
		for entry in sheet.status_effects.duplicate():
			var kind: String = str(defs.get(entry.get("status", ""), {}).get("duration", {}).get("kind", "turns"))
			if kind in ["permanent", "combats", "until_save", "until_destroyed", "attacks", "casts"]:
				continue
			entry["duration"] = int(entry.get("duration", 1)) - 1
			if int(entry["duration"]) <= 0:
				CombatManager._end_status(sheet, entry, "expired")

	# A spell that lets the party cross water stops doing so the moment it runs
	# out, and the only way to notice is to recompute. Doing it here means no
	# caller has to remember.
	if MapManager:
		MapManager.refresh_movement_abilities(party, defs)
	return log_lines


## Does this status hurt you a little each step?
##
## A positive status never does, whatever else it carries, and a negative one
## only does if it actually names a per-tick figure somewhere.
static func is_damage_over_time(entry: Dictionary, def: Dictionary) -> bool:
	if def.get("polarity", "negative") != "negative":
		return false
	return entry.has("damage_per_step") or not StatusRules.periodic_damage(def).is_empty()
