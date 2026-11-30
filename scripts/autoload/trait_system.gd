extends Node
## TraitSystem — loads trait definitions and manages adding/removing traits from characters.
##
## Traits are persistent character modifiers from any source: racial (innate to a species),
## habitat (where you're from), role (combat archetype), unique (species ability), physical,
## personality, behavioral, acquired (events, wounds, practice rewards, blessings, curses).
## Stored as a list of IDs in character["traits"].
##
## Effects (stage 4) → a list of modifies: attribute., skill. and resist. are summed by
##                     CharacterSystem.update_derived_stats() (sheet_sum, shared with
##                     upgrades); pressure. moves emotional_baseline when the trait is
##                     added and back when it is removed
## Event tags       → referenced by event requirements: {"trait": "curious"}
## Purge            → use remove_trait(); purgeable_by lists which skills can remove it
## Bond tags        → the vocabulary RelationshipSystem scores party rapport on
## Opposed traits   → symmetric pairs that grate; also scored by RelationshipSystem

## Emitted when an acquisition hook grants a trait for the first time. The
## overworld shows a toast; the combat arena appends to the log.
signal trait_gained(character_name: String, trait_id: String)

## Emitted when a trait is dropped by a hook (a limb regrown, an addiction cured).
signal trait_lost(character_name: String, trait_id: String)

## Emitted when one trait settles into another — grief becoming observance.
signal trait_replaced(character_name: String, old_id: String, new_id: String)

var _traits: Dictionary = {}


func _ready() -> void:
	_load_traits()
	print("TraitSystem initialized with %d traits" % _traits.size())


func _load_traits() -> void:
	var path := "res://resources/data/traits.json"
	if not FileAccess.file_exists(path):
		push_warning("TraitSystem: traits.json not found")
		return
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("TraitSystem: failed to open traits.json")
		return
	var json := JSON.new()
	if json.parse(file.get_as_text()) != OK:
		push_error("TraitSystem: failed to parse traits.json")
		file.close()
		return
	file.close()
	# Skip "_comment*" keys: they are notes for humans (plain strings), not
	# traits. Left in, they crash any loop that expects every entry to be a
	# trait dictionary — which is how New Game broke in get_inborn_traits().
	_traits = {}
	var data: Dictionary = json.get_data()
	for trait_id in data:
		if not str(trait_id).begins_with("_"):
			_traits[trait_id] = data[trait_id]


# ============================================
# QUERY HELPERS
# ============================================

## Returns the full trait definition dict, or {} if unknown.
func get_trait(trait_id: String) -> Dictionary:
	return _traits.get(trait_id, {})


## Returns all trait IDs of a given category that are marked inborn: true.
## Used by character creation to assign random starting traits.
func get_inborn_traits(category: String) -> Array[String]:
	var result: Array[String] = []
	for trait_id in _traits:
		var t: Dictionary = _traits[trait_id]
		if t.get("inborn", false) and t.get("category", "") == category:
			result.append(trait_id)
	return result


## Returns the display name for a trait ID.
func get_trait_name(trait_id: String) -> String:
	return _traits.get(trait_id, {}).get("name", trait_id.replace("_", " ").capitalize())


## Returns true if the character has the given trait.
func has_trait(character: Dictionary, trait_id: String) -> bool:
	return trait_id in character.get("traits", [])


## Returns the total attribute bonus dict from all of the character's traits.
## Keys are attribute names ("strength", "charm", etc.), values are summed ints.
## (Stage 4: the `attribute.` modifies of everything the sheet sums, traits
## and upgrades alike: CharacterSystem.sheet_sum.)
func get_attribute_bonus(character: Dictionary) -> Dictionary:
	return CharacterSystem.sheet_sum(character, "attribute")


## A trait's own modifies of one namespace ("attribute", "skill", "resist",
## "pressure") as {name: amount}: fortify adds, drain takes away.
func trait_mods(t: Dictionary, ns: String) -> Dictionary:
	return CharacterSystem.sum_modifies(t.get("effects", []), ns)


# ============================================
# ADD / REMOVE
# ============================================

## Add a trait to a character. Applies pressure baseline offset immediately.
## Calls CharacterSystem.update_derived_stats() to apply attribute/skill modifiers.
func add_trait(character: Dictionary, trait_id: String) -> void:
	if trait_id not in _traits:
		push_warning("TraitSystem.add_trait: unknown trait '%s'" % trait_id)
		return
	if not "traits" in character:
		character["traits"] = []
	if trait_id in character["traits"]:
		return  # Already has it
	character["traits"].append(trait_id)
	_apply_pressure_offset(character, trait_id, 1)
	if CharacterSystem:
		CharacterSystem.update_derived_stats(character)


## Remove a trait from a character. Reverses pressure baseline offset.
## Calls CharacterSystem.update_derived_stats() to recompute stats.
func remove_trait(character: Dictionary, trait_id: String) -> void:
	if not "traits" in character or trait_id not in character["traits"]:
		return
	character["traits"].erase(trait_id)
	_apply_pressure_offset(character, trait_id, -1)
	if CharacterSystem:
		CharacterSystem.update_derived_stats(character)


## Grant a trait once, announcing it, and report whether it was actually new.
## This is what the acquisition hooks (wounds, limb loss, practice, combat) call:
## they fire on events that can recur, and should stay silent after the first time.
func grant_trait(character: Dictionary, trait_id: String) -> bool:
	if trait_id not in _traits:
		push_warning("TraitSystem.grant_trait: unknown trait '%s'" % trait_id)
		return false
	if trait_id in character.get("traits", []):
		return false
	add_trait(character, trait_id)
	trait_gained.emit(character.get("name", "Someone"), trait_id)
	return true


## Swap one trait for another in a single step — grief settling into observance,
## devotion lapsing. Silent if the character never had the old trait.
func replace_trait(character: Dictionary, old_id: String, new_id: String) -> bool:
	if old_id not in character.get("traits", []):
		return false
	remove_trait(character, old_id)
	add_trait(character, new_id)
	trait_replaced.emit(character.get("name", "Someone"), old_id, new_id)
	return true


## Drop a trait and say so. Mirrors grant_trait for the losing side.
func lose_trait(character: Dictionary, trait_id: String) -> bool:
	if trait_id not in character.get("traits", []):
		return false
	remove_trait(character, trait_id)
	trait_lost.emit(character.get("name", "Someone"), trait_id)
	return true


## The bonding vocabulary this trait belongs to (shared tags draw characters
## together, see RelationshipSystem).
func get_bond_tags(trait_id: String) -> Array:
	return get_trait(trait_id).get("bond_tags", [])


## Traits that grate against this one. Always symmetric in the data.
func get_opposed_traits(trait_id: String) -> Array:
	return get_trait(trait_id).get("opposed_traits", [])


## Every bond tag carried by a character, with duplicates — two devotion traits
## should count for more than one.
func get_character_bond_tags(character: Dictionary) -> Array:
	var tags: Array = []
	for trait_id in character.get("traits", []):
		tags.append_array(get_bond_tags(trait_id))
	return tags


## Does the character have any of these traits?
func has_any_trait(character: Dictionary, trait_ids: Array) -> bool:
	for trait_id in trait_ids:
		if trait_id in character.get("traits", []):
			return true
	return false


## All trait ids on a character that carry the given bond tag.
func traits_with_bond_tag(character: Dictionary, bond_tag: String) -> Array:
	var found: Array = []
	for trait_id in character.get("traits", []):
		if bond_tag in get_bond_tags(trait_id):
			found.append(trait_id)
	return found


## Total resistances a character's traits confer, as {damage_type: percent}.
## Summed across traits, so two sources of poison resistance stack the way
## racial and equipment resistances already do.
##
## Read by CharacterSystem.update_derived_stats() into derived.resistances,
## which is what CombatUnit.get_resistance() consults — so this is the only
## place trait resistances need to exist.
## How much food this character eats, as a multiplier on one share.
##
## Insatiable's own description — "mouth like a gate, throat like a needle" —
## promised this in a `todo` key for months, alongside the rest penalty below,
## and nothing read either.
func food_multiplier(character: Dictionary) -> float:
	var mult := 1.0
	for trait_id in character.get("traits", []):
		mult *= float(_trait_field(str(trait_id), "food_multiplier", 1.0))
	return mult


## How much of a rest this character actually gets.
func rest_recovery_multiplier(character: Dictionary) -> float:
	var mult := 1.0
	for trait_id in character.get("traits", []):
		mult *= float(_trait_field(str(trait_id), "rest_recovery_multiplier", 1.0))
	return clampf(mult, 0.1, 2.0)


## One numeric field off a trait definition, or `fallback`.
func _trait_field(trait_id: String, field: String, fallback: float) -> float:
	var def: Dictionary = get_trait(trait_id)
	if def.is_empty() or not def.has(field):
		return fallback
	return float(def[field])


## (Stage 4: the `resist.` modifies of everything the sheet sums, traits and
## upgrades alike.)
## The standing resistances a character's sheet effects give: its traits AND
## its upgrades (stage 4: one sheet sum, CharacterSystem.sheet_sum), so a
## wound check reading this sees an Iron Will as it sees a trait. Intended:
## a resistance is a resistance wherever it came from.
func get_resistances(character: Dictionary) -> Dictionary:
	return CharacterSystem.sheet_sum(character, "resist")


## Plain-language lines describing everything a trait actually does.
##
## The flavour text is not meant to restate the mechanics — the tooltip shows
## these first, then a rule, then the flavour — so a description that says
## "+1 Finesse" is duplicating this and should be rewritten.
func describe_effects(trait_id: String) -> Array[String]:
	var t := get_trait(trait_id)
	var lines: Array[String] = []
	if t.is_empty():
		return lines

	var attrs: Dictionary = trait_mods(t, "attribute")
	for attr in attrs:
		lines.append("%+d %s" % [int(attrs[attr]), attr.capitalize()])
	var skills: Dictionary = trait_mods(t, "skill")
	for skill in skills:
		lines.append("%+d %s" % [int(skills[skill]), skill.replace("_", " ").capitalize()])
	var resists: Dictionary = trait_mods(t, "resist")
	for r in resists:
		lines.append("%+d%% %s resistance" % [int(resists[r]), r.replace("_", " ").capitalize()])

	# Pressure shifts the baseline that emotional decay pulls toward, which is
	# opaque as a bare number — name the pole it leans to instead.
	var pressure: Dictionary = trait_mods(t, "pressure")
	for element in pressure:
		var amount: float = float(pressure[element])
		if is_zero_approx(amount):
			continue
		lines.append("Rests nearer %s (%s %+d)" % [
			_pole_name(element, amount > 0.0), element.capitalize(), int(amount)])

	var bonds: Array = t.get("bond_tags", [])
	if not bonds.is_empty():
		lines.append("Bonds over: " + ", ".join(bonds))

	var opposed: Array = t.get("opposed_traits", [])
	if not opposed.is_empty():
		var names: Array[String] = []
		for other in opposed:
			names.append(get_trait_name(other))
		lines.append("Grates against: " + ", ".join(names))

	var purge: Array = t.get("purgeable_by", [])
	if not purge.is_empty():
		var ways: Array[String] = []
		for skill in purge:
			ways.append("%s %d" % [str(skill).capitalize(), int(t.get("purge_difficulty", 1))])
		lines.append("Can be shed through " + " or ".join(ways))

	return lines


## The five poisons and their answering wisdoms, for readable pressure lines.
func _pole_name(element: String, bright: bool) -> String:
	match element:
		"space": return "clarity" if bright else "delusion"
		"fire":  return "warmth" if bright else "craving"
		"water": return "compassion" if bright else "aversion"
		"earth": return "equanimity" if bright else "pride"
		"air":   return "appreciation" if bright else "envy"
	return "balance" if bright else "affliction"


## Full tooltip body: what it does, a rule, then what it is.
func get_tooltip(trait_id: String) -> String:
	var t := get_trait(trait_id)
	if t.is_empty():
		return ""
	var effects := describe_effects(trait_id)
	var flavour: String = str(t.get("description", "")).strip_edges()
	if effects.is_empty():
		return flavour
	if flavour.is_empty():
		return "\n".join(effects)
	return "\n".join(effects) + "\n──────────\n" + flavour


## Attempt to purge a trait via a skill-based practice (yoga, ritual).
## difficulty_modifier reduces the effective required level (e.g. Mandala Offering gives -2).
## Returns true if the purge succeeds (character has the required skill at required level).
func try_purge(character: Dictionary, trait_id: String, skill_used: String, difficulty_modifier: int = 0) -> bool:
	var t := get_trait(trait_id)
	if skill_used not in t.get("purgeable_by", []):
		return false
	var required_level: int = maxi(1, t.get("purge_difficulty", 1) - difficulty_modifier)
	# The one effective-level accessor (base + equipment/race/trait holds,
	# uncapped above). A purge never reads a negative level, hence the floor.
	var skill_level: int = maxi(0, CharacterSystem.get_effective_skill_level(character, skill_used))
	if skill_level < required_level:
		return false
	remove_trait(character, trait_id)
	return true


# ============================================
# INTERNAL
# ============================================

## Apply (sign = +1) or undo (sign = -1) a trait's pressure_modifiers on the character's
## emotional_baseline. The baseline is what all pressure decay moves toward.
func _apply_pressure_offset(character: Dictionary, trait_id: String, sign: int) -> void:
	var t := get_trait(trait_id)
	var baseline: Dictionary = character.get("emotional_baseline", {})
	var pressure: Dictionary = trait_mods(t, "pressure")
	for element in pressure:
		if element in baseline:
			baseline[element] = clamp(
				baseline[element] + sign * float(pressure[element]),
				-100.0, 100.0
			)
