extends Node
## CharacterSystem - Manages character attributes, skills, upgrades, and party
##
## This singleton handles:
## - Player character and party members
## - Attribute and skill progression
## - Equipment and inventory
## - Upgrade/perk selection

# Signals for UI updates
signal character_updated(character_data: Dictionary)
signal skill_upgraded(character_data: Dictionary, skill_name: String, new_level: int)
signal attribute_increased(character_data: Dictionary, attribute_name: String, new_value: int)
signal upgrade_gained(character_data: Dictionary, upgrade_data: Dictionary)
signal spell_learned(character_data: Dictionary, spell_id: String)
signal perk_selection_requested(character_data: Dictionary, perks: Array)

# Party data - player is always index 0
var party: Array[Dictionary] = []

## Companions who died and were taken out of the party.
##
## They used to be deleted outright — `_cleanup_dead_companions` removed them
## and logged "lost forever", and that was the end of the record. Keeping them
## costs almost nothing and buys three things: resurrection has something to
## reach for, an event can name someone the party actually lost rather than a
## stranger, and the run ends with a list of the dead, which for this game is
## not a bookkeeping detail.
var fallen: Array[Dictionary] = []
## Companions you may travel with before Leadership enters into it. Asking the
## player to buy a skill for their first companion makes no sense; what
## Leadership buys is the party beyond the ones who would come anyway.
const BASE_COMPANIONS: int = 2

## The seven attribute names; anything else is a typo in data or code.
const ATTRIBUTE_NAMES: Array[String] = ["strength", "constitution", "finesse",
		"focus", "awareness", "charm", "luck"]

# Birth and background data loaded from JSON
var _birth_data: Dictionary = {}

# realm -> {weight: tier name}, built on first use from _birth_data
var _rarity_cache: Dictionary = {}
var _background_data: Dictionary = {}

# Spell database for random starting spell selection
var _spell_database: Dictionary = {}

# Attribute costs - tripled linear scaling (rank * 3 per step)
# 10→11 = 3 XP, 11→12 = 6 XP, ..., 19→20 = 30 XP, 29→30 = 60 XP
# 10→20 total = 165 XP, 10→30 total = 630 XP (endgame godlike, ≈ skill L10)

# Skill level costs — 10-level scale
# Index = level to reach, value = XP cost for that level
# Total to max a skill: 660 XP (vs 35 on the old 1-5 scale)
const SKILL_COSTS: Array[int] = [0, 5, 10, 18, 28, 42, 59, 80, 106, 137, 175]

# Maximum purchasable skill level (items/race can push effective level up to 15)
const SKILL_MAX_LEVEL: int = 10

# Penalties applied per negative skill level (from quirks/debuffs pushing skills below 0).
# Values are per level below 0; e.g. learning at -2 gives xp_gain_pct = -20.0.
const NEGATIVE_SKILL_PENALTIES: Dictionary = {
	"swords":       {"accuracy": -4, "damage": -2},
	"axes":         {"accuracy": -4, "damage": -2},
	"maces":        {"accuracy": -4, "damage": -2},
	"daggers":      {"accuracy": -4, "damage": -2},
	"spears":       {"accuracy": -4, "damage": -2},
	"ranged":       {"accuracy": -4, "damage": -2},
	"unarmed":      {"accuracy": -4, "damage": -2},
	"martial_arts": {"accuracy": -4, "damage": -2},
	"armor":        {"armor": -2, "damage_reduction_pct": -0.01},
	"space_magic":  {"spellpower": -3},
	"air_magic":    {"spellpower": -3},
	"fire_magic":   {"spellpower": -3},
	"water_magic":  {"spellpower": -3},
	"earth_magic":  {"spellpower": -3},
	"white_magic":  {"spellpower": -3},
	"black_magic":  {"spellpower": -3},
	"sorcery":      {"spellpower": -3},
	"enchantment":  {"spellpower": -3},
	"summoning":    {"spellpower": -3},
	"ritual":       {"spellpower": -2},
	"yoga":         {"spellpower": -2},
	"learning":     {"xp_gain_pct": -10.0},
	"medicine":     {"healing_pct": -5.0},
	"guile":        {"dodge": -2},
	"grace":        {"dodge": -2, "initiative": -1},
	"might":        {"damage": -3},
	"thievery":     {"dodge": -2},
}

# Base character template
const BASE_CHARACTER: Dictionary = {
	"name": "Unnamed",
	"birth": "human",
	"background": "wanderer",
	"xp": 50,  # Starting XP — enough to pick up two skills at level 2 or dabble in several
	"xp_earned": 50,  # Lifetime total XP earned (never decreases)
	
	# Core attributes (start at 10)
	"attributes": {
		"strength": 10,
		"finesse": 10,
		"constitution": 10,
		"focus": 10,
		"awareness": 10,
		"charm": 10,
		"luck": 10
	},
	
	# Derived stats (calculated from attributes and equipment)
	"derived": {
		"max_hp": 100,
		"current_hp": 100,
		"max_mana": 50,
		"current_mana": 50,
		"max_stamina": 50,
		"current_stamina": 50,
		"initiative": 20,
		"movement": 3,
		"dodge": 10,
		"spellpower": 10,
		"crit_chance": 5,
		"weight_limit": 100,
		"damage": 0,
		"armor": 0,
		"accuracy": 0,
		"armor_pierce": 0,
		"temp_hp": 0,            # Temporary HP from rest overheal; absorbed before real HP
		# Current resistances: racial base + equipment + permanent perk bonuses
		# In-combat spell/status bonuses are applied on top in CombatUnit.get_resistance()
		"resistances": {}
	},
	
	# Skills (level 0-10 purchasable; up to 15 with item/race bonuses)
	"skills": {},

	# Per-skill bonuses from items, race, or other sources
	# Format: {"skill_id": {"source_name": amount, ...}, ...}
	"skill_bonuses": {},

	# Innate elemental affinity from race (independent of skills)
	# Format: {"fire": 5, "water": 3, ...}
	"racial_affinity_bonuses": {},

	# Permanent racial resistances (set once at character creation from races.json)
	# Format: {"physical": 50, "fire": 25, ...}  values are percentages
	"base_resistances": {},

	# Elemental affinities (built up through skill usage)
	"elements": {
		"earth": 0,
		"water": 0,
		"fire": 0,
		"air": 0,
		"space": 0
	},

	# Elemental emotional pressure: -100 (deep klesha) to +100 (deep wisdom)
	"emotional_pressure": {
		"space": 0.0,
		"fire":  0.0,
		"water": 0.0,
		"earth": 0.0,
		"air":   0.0,
	},

	# Starting emotional baseline per element — copied from race data at creation.
	# PsychologySystem reads this as the resting point pressure drifts toward.
	# Future: yidam practice and karma will modify this at runtime.
	"emotional_baseline": {
		"space": 0.0,
		"fire":  0.0,
		"water": 0.0,
		"earth": 0.0,
		"air":   0.0,
	},

	# Tracks which elemental crisis events have already fired (prevents re-firing same crossing).
	# Format: {"fire_dark": true, "water_bright": true, ...}
	# Populated lazily by PsychologySystem — initialized here for save/load consistency.
	"emotional_crisis_fired": {},

	# Upgrades/perks gained
	"upgrades": [],

	# Perks from skill progression (perk IDs with names)
	"perks": [],

	# Known spells (spell IDs the character has learned)
	"known_spells": [],

	# Equipment slots (14-slot system with weapon sets; face/back universal from body system)
	"equipment": {
		"head": "",
		"face": "",
		"back": "",
		"chest": "",
		"hand_l": "",
		"hand_r": "",
		# A four-armed body's second pair of hands. Empty and unused on any
		# other body (ItemSystem.equip_item refuses them there).
		"hand_l2": "",
		"hand_r2": "",
		"legs": "",
		"feet": "",
		"weapon_set_1": {"main": "", "off": ""},
		"weapon_set_2": {"main": "", "off": ""},
		"ring1": "",
		"ring2": "",
		"amulet": "",
		"trinket1": "",
		"trinket2": ""
	},

	# Active weapon set (1 or 2)
	"active_weapon_set": 1,

	# Character traits — list of trait IDs (see traits.json / TraitSystem)
	# Racial traits are applied automatically from race starting_traits at creation.
	# Acquired traits are added/removed during the run via TraitSystem.add_trait/remove_trait.
	"traits": [],

	# Persistent wounds and diseases (survive between combats; healed by Medicine or facilities)
	# Each entry: {id, body_location, rests_untreated, source}
	"wounds": [],

	# Body plan runtime state. Species key looks up topology in BodySystem.BODY_PLANS.
	# Old characters without this field default to "human" via BodySystem.get_body_plan_def().
	"body_plan": {
		"species": "human",
		"missing_parts": [],   # part ids currently severed
		"prosthetics": {},     # {part_id: item_id} for attached prosthetics
	},

	# Lessons already bought from each trainer, {shop_id: count}. A trainer
	# teaches one character at most ShopSystem.TRAINING_PURCHASE_CAP times and
	# charges more each time, so the ledger has to be per character and has to
	# survive a save — it rides get_save_data's deep copy like everything else
	# on the character. Old saves without the field read as empty.
	"training_purchases": {},

	# Persistent progression data
	"affinities": [],  # Skills that have reached max level in previous lives
	"persistent_upgrades": []  # Rare upgrades that survive reincarnation
}

func _ready() -> void:
	_load_birth_data()
	_load_spell_database()
	print("CharacterSystem initialized with ", _birth_data.size(), " births, ",
		_background_data.size(), " backgrounds, ", _spell_database.size(), " spells")


## Load birth and background definitions from JSON
func _load_birth_data() -> void:
	var file_path = "res://resources/data/races.json"
	if not FileAccess.file_exists(file_path):
		push_warning("CharacterSystem: races.json not found")
		return

	var file = FileAccess.open(file_path, FileAccess.READ)
	if file == null:
		push_error("CharacterSystem: Failed to open races.json")
		return

	var json = JSON.new()
	var parse_result = json.parse(file.get_as_text())
	file.close()

	if parse_result != OK:
		push_error("CharacterSystem: Failed to parse races.json - ", json.get_error_message())
		return

	var data = json.get_data()
	_birth_data = data.get("races", {})
	_rarity_cache.clear()
	_background_data = data.get("backgrounds", {})


## Load spell definitions from spells.json for random starting spell selection
func _load_spell_database() -> void:
	var file_path = "res://resources/data/spells.json"
	if not FileAccess.file_exists(file_path):
		push_warning("CharacterSystem: spells.json not found, random starting spells unavailable")
		return
	var file = FileAccess.open(file_path, FileAccess.READ)
	var json = JSON.new()
	if json.parse(file.get_as_text()) != OK:
		push_error("CharacterSystem: Failed to parse spells.json: ", json.get_error_message())
		file.close()
		return
	file.close()
	_spell_database = json.get_data().get("spells", {})


## Pick a random spell matching any of the given schools at the given level.
## Excludes spells the character already knows to avoid duplicates.
## schools: Array of school name strings (e.g. ["Fire"] or ["Black", "Space"])
## Returns spell_id string, or "" if none found.
func _pick_random_spell(schools: Array, level: int, already_known: Array) -> String:
	var candidates: Array[String] = []
	for spell_id in _spell_database:
		if spell_id in already_known:
			continue
		var spell = _spell_database[spell_id]
		# A spell only enemies use (Burrow) is tagged so; nobody learns it.
		if "enemy_only" in spell.get("tags", []):
			continue
		if int(spell.get("level", 0)) != level:
			continue
		var spell_schools = spell.get("schools", [])
		for required in schools:
			for s in spell_schools:
				if s.to_lower() == required.to_lower():
					candidates.append(spell_id)
					break
	if candidates.is_empty():
		return ""
	candidates.shuffle()
	return candidates[0]


## Public accessor for the spell database (used by shop system and map rewards)
func get_spell_database() -> Dictionary:
	return _spell_database


## Pick a random spell of the given school and spell level for the whole party.
## Excludes spells already known by ALL party members (so there's always someone who benefits).
## Checks both the "schools" array and the "subschool" field, so Sorcery/Enchantment/etc. work.
## Returns spell_id or "" if every matching spell is already universal knowledge.
func pick_random_spell_for_party(school: String, level: int) -> String:
	var party = get_party()
	if party.is_empty():
		return ""

	# Build set of spells known by ALL party members — we won't offer those
	var known_by_all: Array = party[0].get("known_spells", []).duplicate()
	for i in range(1, party.size()):
		var member_spells = party[i].get("known_spells", [])
		known_by_all = known_by_all.filter(func(sid): return sid in member_spells)

	var school_lower = school.to_lower()
	var candidates: Array[String] = []

	for spell_id in _spell_database:
		if spell_id in known_by_all:
			continue
		var spell = _spell_database[spell_id]
		# A spell only enemies use (Burrow) is tagged so; nobody learns it.
		if "enemy_only" in spell.get("tags", []):
			continue
		if int(spell.get("level", 0)) != level:
			continue
		# Domain spells are only available through domain-specific trainers
		var tags = spell.get("tags", [])
		if "domain_spell" in tags:
			continue
		# Match against schools array or subschool field
		var matches = false
		for s in spell.get("schools", []):
			if s.to_lower() == school_lower:
				matches = true
				break
		if not matches and spell.get("subschool", "").to_lower() == school_lower:
			matches = true
		if matches:
			candidates.append(spell_id)

	if candidates.is_empty():
		return ""
	candidates.shuffle()
	return candidates[0]


## The party's combined lifetime XP. Used where the old EnemySystem
## get_party_power() gauged how far along the player is — companion pricing.
func get_party_xp_worth() -> int:
	var total: int = 0
	for member in get_party():
		total += int(member.get("xp_earned", 0))
	return total


## A character dict with baseline attributes and no birth or background applied.
## Enemy generation layers birth, then background, then archetype spending on top.
func create_blank_character() -> Dictionary:
	return BASE_CHARACTER.duplicate(true)


## Buy skill levels, cheapest next level first, within a budget. Returns spent.
func _buy_skills(character: Dictionary, priorities: Array, budget: int) -> int:
	if priorities.is_empty() or budget <= 0:
		return 0
	var spent: int = 0
	var buying := true
	while buying:
		buying = false
		var best_skill := ""
		var best_cost: int = -1
		for skill in priorities:
			var level: int = int(character.get("skills", {}).get(skill, 0))
			if level >= SKILL_MAX_LEVEL:
				continue
			var cost: int = SKILL_COSTS[level + 1]
			if cost <= budget - spent and (best_cost < 0 or cost < best_cost):
				best_cost = cost
				best_skill = String(skill)
		if best_skill != "":
			character["skills"][best_skill] = int(character.get("skills", {}).get(best_skill, 0)) + 1
			spent += best_cost
			buying = true
	return spent


## Buy attribute points, best weight-per-XP first, within a budget. Returns spent.
func _buy_attributes(character: Dictionary, weights: Dictionary, budget: int) -> int:
	if budget <= 0:
		return 0
	var weighted: Array[String] = []
	for attr in weights:
		if float(weights[attr]) > 0.0:
			weighted.append(String(attr))
	if weighted.is_empty():
		return 0
	weighted.sort()

	var spent: int = 0
	var buying := true
	while buying:
		buying = false
		var best_attr := ""
		var best_ratio: float = -1.0
		var best_cost: int = 0
		for attr in weighted:
			var value: int = int(character.get("attributes", {}).get(attr, 10))
			var cost: int = calculate_attribute_cost(value, 1)
			if cost > budget - spent:
				continue
			var ratio: float = float(weights[attr]) / float(maxi(cost, 1))
			if ratio > best_ratio:
				best_ratio = ratio
				best_attr = attr
				best_cost = cost
		if best_attr != "":
			character["attributes"][best_attr] = int(character["attributes"][best_attr]) + 1
			spent += best_cost
			buying = true
	return spent


## Spend an XP budget on a character, directed by weights and priorities.
##
## This is how an enemy is built: through the same cost curves the player pays,
## so an enemy's XP total means exactly what a player's does.
##
## `breadth` is the fraction spent OUTSIDE the plan — attributes the archetype
## does not weight, skills off its priority list. Without it a large budget
## produces three maxed skills and one enormous attribute, with awareness and
## luck still at 10. With it, a well-fed enemy is a rounder character who picked
## up something its build would never have chosen.
##
## Anything the focused pass cannot spend (skills capped, say) falls through to
## the breadth pass rather than being returned unspent. Returns the XP spent.
func spend_xp_budget(character: Dictionary, budget: int, attribute_weights: Dictionary,
		skill_priorities: Array, attr_share: float = 0.6, breadth: float = 0.0,
		breadth_skill_share: float = 0.5) -> int:
	if budget <= 0:
		return 0
	breadth = clampf(breadth, 0.0, 0.9)

	var breadth_budget: int = int(round(float(budget) * breadth))
	var focused_budget: int = budget - breadth_budget
	var spent: int = 0

	# ── the archetype's own plan ──
	var focus_skill_budget: int = int(round(float(focused_budget) * (1.0 - attr_share)))
	spent += _buy_skills(character, skill_priorities, focus_skill_budget)
	spent += _buy_attributes(character, attribute_weights, focused_budget - spent)

	# ── everything else: whatever is left, including what the plan could not use ──
	var remaining: int = budget - spent
	if remaining > 0:
		var off_plan_skill_budget: int = int(round(float(remaining) * breadth_skill_share)) \
			if breadth > 0.0 else 0

		if off_plan_skill_budget > 0 and PerkSystem:
			# Two or three skills the build would never have picked, chosen at
			# random so no two enemies of a type are alike.
			var pool: Array[String] = []
			for skill_id in PerkSystem.get_all_skill_ids():
				if not skill_id in skill_priorities:
					pool.append(skill_id)
			pool.shuffle()
			var picks: Array = pool.slice(0, 2 + (randi() % 2))
			spent += _buy_skills(character, picks, off_plan_skill_budget)

		# The rest into attributes: the weighted ones plus, at breadth, the
		# neglected ones at a lower weight so they rise without overtaking.
		var spread: Dictionary = attribute_weights.duplicate()
		if breadth > 0.0:
			for attr in character.get("attributes", {}):
				if not spread.has(attr) or float(spread.get(attr, 0)) <= 0.0:
					spread[attr] = 0.75
		spent += _buy_attributes(character, spread, budget - spent)

	update_derived_stats(character)
	return spent


## Get birth data dictionary for a given birth ID
func get_birth_data(birth_id: String) -> Dictionary:
	return _birth_data.get(birth_id, {})


## Every birth belonging to a realm, mapped to its reincarnation weight.
## The weight is how likely the player is to be reborn as that birth — it says
## nothing about how many of them exist in the world. A weight of 0 (or missing)
## means the birth cannot be rolled into at all.
func get_birth_weights_for_realm(realm: String) -> Dictionary:
	var out: Dictionary = {}
	for birth_id in _birth_data:
		if birth_id.begins_with("_"):
			continue
		var data: Dictionary = _birth_data[birth_id]
		if data.get("realm", "") != realm:
			continue
		var weight: int = int(data.get("reincarnation_weight", 0))
		if weight > 0:
			out[birth_id] = weight
	return out


## Every birth belonging to a realm, weighted or not. Used as the fallback for
## realms whose births have not been given weights yet.
func get_births_in_realm(realm: String) -> Array:
	var out: Array = []
	for birth_id in _birth_data:
		if birth_id.begins_with("_"):
			continue
		if _birth_data[birth_id].get("realm", "") == realm:
			out.append(birth_id)
	return out


## Roll a birth for a realm, weighted by `reincarnation_weight`.
##
## This is the single place a birth gets chosen at random. The player's rebirth
## goes through it, and enemy generation will too once enemies are built as
## characters — birth and background first, archetype layered on top — so that
## the odds a player is reborn as a marjara and the odds an enemy turns out to
## be one are the same number in the same file.
##
## Births are visited in sorted order so a seeded run reproduces. Realms whose
## births carry no weights fall back to an even pick and warn.
func roll_birth_for_realm(realm: String) -> String:
	var weighted: Dictionary = get_birth_weights_for_realm(realm)

	if weighted.is_empty():
		var unweighted: Array = get_births_in_realm(realm)
		if unweighted.is_empty():
			push_warning("CharacterSystem: no births defined for realm '%s'" % realm)
			return "human"
		push_warning("CharacterSystem: realm '%s' has no reincarnation weights - picking evenly" % realm)
		return unweighted[randi() % unweighted.size()]

	var births: Array = weighted.keys()
	births.sort()

	var total_weight: int = 0
	for birth in births:
		total_weight += int(weighted[birth])

	var roll: int = randi() % total_weight
	var cumulative: int = 0
	for birth in births:
		cumulative += int(weighted[birth])
		if roll < cumulative:
			return birth

	return births[0]  # unreachable while total_weight > 0


## How rare a birth is, as a word: "common", "uncommon" or "rare".
##
## Rarity is not stored anywhere — it is a reading of `reincarnation_weight`,
## which is the one number that decides how often a birth comes up. Within a
## realm the distinct weights are ranked, heaviest first, and a birth's rank is
## its tier. Anything unweighted is "" — it cannot be rolled into at all.
func get_birth_rarity(birth_id: String) -> String:
	var data: Dictionary = get_birth_data(birth_id)
	var weight: int = int(data.get("reincarnation_weight", 0))
	if weight <= 0:
		return ""

	var realm: String = data.get("realm", "")
	if not _rarity_cache.has(realm):
		_rarity_cache[realm] = _build_rarity_ranks(realm)
	return _rarity_cache[realm].get(weight, "rare")


## Rank a realm's distinct weights into tier names, heaviest first.
func _build_rarity_ranks(realm: String) -> Dictionary:
	var names: Array = ["common", "uncommon", "rare"]
	var weights: Array = []
	for w in get_birth_weights_for_realm(realm).values():
		if not int(w) in weights:
			weights.append(int(w))
	weights.sort()
	weights.reverse()

	var ranks: Dictionary = {}
	for i in range(weights.size()):
		ranks[weights[i]] = names[i] if i < names.size() else "rare"
	return ranks


## Get background data dictionary for a given background ID
func get_background_data(background_id: String) -> Dictionary:
	return _background_data.get(background_id, {})

## Create the player character
func create_player_character(char_name: String, birth: String, background: String) -> void:
	var character = BASE_CHARACTER.duplicate(true)
	character.name = char_name
	character.birth = birth
	character.background = background

	# Apply birth modifiers
	apply_birth_modifiers(character, birth)
	
	# Apply background starting skills (will expand with background data)
	apply_background_skills(character, background)

	# Starting spells that follow from the skills just granted
	grant_skill_starting_spells(character)

	# Apply starting equipment from background (adds to inventory and equips)
	apply_background_equipment(character, background)

	# Calculate derived stats (equipment bonuses are now included)
	update_derived_stats(character)

	# Assign one inborn trait from each of the three layers a person comes with:
	# physical (the body), personality (the temperament), behavioral (the habits).
	# The behavioral roll matters more than it looks — most trait-gated event
	# choices key on habits rather than on temperament, and before this roll
	# existed nothing in the game granted a behavioral trait to anyone.
	# add_trait() applies pressure baseline offsets and re-derives stats internally.
	if TraitSystem:
		for category in ["physical", "personality", "behavioral"]:
			var pool: Array[String] = TraitSystem.get_inborn_traits(category)
			pool.shuffle()
			if not pool.is_empty():
				TraitSystem.add_trait(character, pool[0])

	# Apply birth-specific starting gold bonus
	var birth_data = get_birth_data(birth)
	var birth_gold: int = int(birth_data.get("starting_gold", 0))
	if birth_gold > 0 and GameState:
		GameState.add_gold(birth_gold)

	# Add to party at index 0 (player always first)
	if party.is_empty():
		party.append(character)
	else:
		party[0] = character

	character_updated.emit(character)


## Start a new life after reincarnation.
## Preserves persistent data (affinities, upgrades) from the old character.
## Clears party, inventory, gold and creates a fresh character.
func start_new_life(char_name: String, birth: String, background: String) -> void:
	# Save persistent data from old player before wiping
	var old_player = get_player()
	var old_affinities: Array = []
	var old_upgrades: Array = []
	if not old_player.is_empty():
		old_affinities = old_player.get("affinities", []).duplicate()
		old_upgrades = old_player.get("persistent_upgrades", []).duplicate()

	# Clear party and inventory. Relationships do not survive the death of the
	# body they were formed in — a new life starts owing nobody anything.
	party.clear()
	ItemSystem.clear_inventory()
	if RelationshipSystem:
		RelationshipSystem.reset()

	# Create the new character
	create_player_character(char_name, birth, background)

	# Restore persistent progression
	var new_player = get_player()
	new_player["affinities"] = old_affinities
	new_player["persistent_upgrades"] = old_upgrades



## Apply birth attribute modifiers from races.json data
func apply_birth_modifiers(character: Dictionary, birth: String) -> void:
	var data = get_birth_data(birth)
	if data.is_empty():
		return

	# Apply attribute modifiers
	var modifiers = data.get("attribute_modifiers", {})
	for attr_name in modifiers:
		if attr_name in character.attributes:
			character.attributes[attr_name] += int(modifiers[attr_name])

	# Apply innate elemental affinity bonuses (stored on character, added to affinity calculation)
	var affinity_bonuses = data.get("elemental_affinity_bonuses", {})
	if not affinity_bonuses.is_empty():
		character["racial_affinity_bonuses"] = affinity_bonuses.duplicate()

	# Store permanent racial resistances (merged into derived.resistances by update_derived_stats)
	var racial_resists = data.get("resistances", {})
	if not racial_resists.is_empty():
		character["base_resistances"] = racial_resists.duplicate()

	# Apply starting skills from race.
	# starting_skills may be a dict {skill_id: level} or legacy array [skill_id, ...].
	# Background skills are applied afterward and may override with higher levels.
	var race_skills = data.get("starting_skills", {})
	if race_skills is Dictionary:
		for skill_id in race_skills:
			var lvl = int(race_skills[skill_id])
			if character.skills.get(skill_id, 0) < lvl:
				set_skill_level(character, skill_id, lvl)
	else:
		# Legacy array format: give level 1 in each listed skill
		for skill_id in race_skills:
			if character.skills.get(skill_id, 0) < 1:
				set_skill_level(character, skill_id, 1)

	# Apply random starting spells from race definition.
	# Each entry: {school: "Fire", level: 1, count: 1}
	#          or {schools: ["Black","Space"], level: 1, count: 1} (picks from either school)
	var starting_spells = data.get("starting_spells", [])
	for spell_spec in starting_spells:
		var schools: Array = []
		if spell_spec.has("school"):
			schools = [spell_spec["school"]]
		elif spell_spec.has("schools"):
			schools = spell_spec["schools"]
		else:
			continue

		var level = int(spell_spec.get("level", 1))
		var count = int(spell_spec.get("count", 1))
		for _i in range(count):
			var spell_id = _pick_random_spell(schools, level, character.get("known_spells", []))
			if spell_id != "":
				learn_spell(character, spell_id)

	# Set body plan species from birth data (overrides BASE_CHARACTER "human" default)
	var body_species: String = data.get("body_plan_species", "")
	if body_species != "":
		character["body_plan"]["species"] = body_species

	# Apply starting traits from race (racial identity traits, habitat, etc.)
	var race_traits: Array = data.get("starting_traits", [])
	for trait_id in race_traits:
		if TraitSystem:
			TraitSystem.add_trait(character, trait_id)

	# Copy emotional baseline from race data
	if "emotional_baseline" in data:
		for element in data.emotional_baseline:
			if element in character.emotional_baseline:
				character.emotional_baseline[element] = float(data.emotional_baseline[element])


## Apply background starting skills and attribute tweaks from races.json backgrounds data
func apply_background_skills(character: Dictionary, background: String) -> void:
	var data = get_background_data(background)
	if data.is_empty():
		push_error("CharacterSystem: unknown background '%s' — no skills applied" % background)
		return

	# Apply small background attribute tweaks on top of race modifiers
	var bg_modifiers = data.get("attribute_modifiers", {})
	for attr_name in bg_modifiers:
		if attr_name in character.attributes:
			character.attributes[attr_name] += int(bg_modifiers[attr_name])

	# Apply starting skills — take the higher of race or background level
	var skills = data.get("starting_skills", {})
	for skill_id in skills:
		var level = int(skills[skill_id])
		if level > character.skills.get(skill_id, 0):
			set_skill_level(character, skill_id, level)

	# Learn starting spells from background data, or defaults if none specified.
	# Entries come in two shapes, the same two the birth path above accepts:
	# a plain spell id, or a {school|schools, level, count} spec to roll from.
	# This loop used to pass every entry straight to learn_spell(), which takes
	# a String — so the 10 spec-shaped entries in races.json raised a type error
	# that aborted the whole function, and seven backgrounds granted no spells
	# at all. Rolled specs go through _pick_random_spell() now.
	# No entry means no background spells. (This used to hand out firebolt and
	# lesser_heal to the 112 backgrounds without a list — spells nobody could
	# cast without the skills. Spells from skills come from
	# grant_skill_starting_spells() instead.)
	var starting_spells = data.get("starting_spells", [])
	for entry in starting_spells:
		if entry is String:
			learn_spell(character, entry)
			continue
		if not entry is Dictionary:
			push_error("CharacterSystem: background '%s' has an unreadable "
				% background + "starting_spells entry: %s" % [entry])
			continue
		var schools: Array = []
		if entry.has("school"):
			schools = [entry["school"]]
		elif entry.has("schools"):
			schools = entry["schools"]
		else:
			push_error("CharacterSystem: background '%s' starting_spells "
				% background + "spec names no school: %s" % [entry])
			continue
		var spell_level := int(entry.get("level", 1))
		for _i in range(int(entry.get("count", 1))):
			var rolled := _pick_random_spell(
				schools, spell_level, character.get("known_spells", []))
			if rolled != "":
				learn_spell(character, rolled)


## Magic skill id for each spell school (lower-case school name -> skill id)
const SCHOOL_SKILLS: Dictionary = {
	"space": "space_magic", "air": "air_magic", "fire": "fire_magic",
	"water": "water_magic", "earth": "earth_magic", "white": "white_magic",
	"black": "black_magic", "sorcery": "sorcery", "enchantment": "enchantment",
	"summoning": "summoning",
}


## Give a new character one castable spell for each magic school they have
## skill in but no spell for. A character with Fire Magic 1 starts with one
## circle-1 Fire spell; a character with no magic skills starts with none.
## Spells granted by the birth or background (e.g. a Sorcerer's list) count,
## so this only fills schools those left empty.
func grant_skill_starting_spells(character: Dictionary) -> void:
	var skills: Dictionary = character.get("skills", {})
	for school in SCHOOL_SKILLS:
		if int(skills.get(SCHOOL_SKILLS[school], 0)) < 1:
			continue
		if _knows_spell_of_school(character, school):
			continue
		var spell_id := _pick_random_spell([school], 1, character.get("known_spells", []))
		if spell_id != "":
			learn_spell(character, spell_id)


## True if the character's skills let them cast this spell: at least one of
## the spell's schools at a skill level >= the spell's circle ("level").
## The one copy of this rule — combat casting, spell shops and guilds all ask
## here. It reads character["skills"], the BOUGHT level, so a shop never sells
## a spell on the strength of a temporary boost. Combat casting passes
## {"skills": get_effective_skills(character)} instead, so a boost does let
## you cast above your level (spec §10.1: cast above it, never buy above it).
func meets_spell_skill(character: Dictionary, spell: Dictionary) -> bool:
	var required_level: int = int(spell.get("level", 1))
	var skills: Dictionary = character.get("skills", {})
	for school in spell.get("schools", []):
		var school_lower := str(school).to_lower()
		var skill_id: String = SCHOOL_SKILLS.get(school_lower, school_lower)
		if int(skills.get(skill_id, 0)) >= required_level:
			return true
	return false


## True if the character already knows any spell tagged with this school.
func _knows_spell_of_school(character: Dictionary, school: String) -> bool:
	for spell_id in character.get("known_spells", []):
		var spell: Dictionary = _spell_database.get(spell_id, {})
		for s in spell.get("schools", []):
			if str(s).to_lower() == school:
				return true
	return false


## Apply starting equipment from the background definition to the player character.
## Items are added to the global inventory and immediately equipped.
## Called during create_player_character() before update_derived_stats().
func apply_background_equipment(character: Dictionary, background: String) -> void:
	if not ItemSystem:
		return
	var data = get_background_data(background)
	if data.is_empty():
		return
	var equip_data: Dictionary = data.get("starting_equipment", {})
	if equip_data.is_empty():
		return

	# Main weapon: may upgrade to a better version based on a chance roll.
	# better_starting_weapon racial trait guarantees the upgrade if one is defined.
	var main_weapon: String = equip_data.get("base_weapon", "")
	var upgrade_id: String = equip_data.get("weapon_upgrade", "")
	var has_better_weapon_trait: bool = "better_starting_weapon" in character.get("traits", [])
	var upgrade_chance: float = 1.0 if has_better_weapon_trait else float(equip_data.get("weapon_upgrade_chance", 0.0))
	if upgrade_id != "" and randf() < upgrade_chance:
		main_weapon = upgrade_id
	if main_weapon != "":
		_add_and_equip(character, main_weapon, "weapon_main")

	# Items list: each item goes to its natural equipment slot
	for item_id: String in equip_data.get("items", []):
		if item_id == "":
			continue
		var slot = _find_slot_for_item(character, item_id)
		_add_and_equip(character, item_id, slot)

	# Secondary weapon: equip to weapon set 2 (swap active set temporarily)
	var secondary: String = equip_data.get("secondary_weapon", "")
	if secondary != "":
		character.active_weapon_set = 2
		_add_and_equip(character, secondary, "weapon_main")
		character.active_weapon_set = 1

	# Random bonus: one item drawn from the list at the given probability
	var bonus_list: Array = equip_data.get("random_bonus", [])
	if not bonus_list.is_empty() and randf() < float(equip_data.get("bonus_chance", 0.0)):
		var bonus_id: String = bonus_list[randi() % bonus_list.size()]
		if bonus_id != "":
			var slot = _find_slot_for_item(character, bonus_id)
			_add_and_equip(character, bonus_id, slot)


## Add item_id to the global inventory then equip it to slot on character.
## If slot is empty the item is added to inventory only (player can equip manually).
func _add_and_equip(character: Dictionary, item_id: String, slot: String) -> void:
	if not ItemSystem.item_exists(item_id):
		push_warning("CharacterSystem: Unknown starting item '%s'" % item_id)
		return
	ItemSystem.add_to_inventory(item_id)
	if slot != "":
		ItemSystem.equip_item(character, item_id, slot)


## Return the first available equipment slot for item_id based on its type.
## Prefers empty slots; returns "" when no suitable slot is available.
func _find_slot_for_item(character: Dictionary, item_id: String) -> String:
	if not ItemSystem.item_exists(item_id):
		return ""
	var item_type: String = ItemSystem.get_item(item_id).get("type", "")
	var eq: Dictionary = character.get("equipment", {})
	match item_type:
		"sword", "dagger", "axe", "mace", "spear", "staff", \
		"bow", "crossbow", "javelin", "thrown", "club":
			return "weapon_main"
		"shield":
			return "weapon_off"
		"armor", "robe":
			return "chest" if eq.get("chest", "") == "" else ""
		"helmet", "hat", "circlet":
			return "head" if eq.get("head", "") == "" else ""
		"boots", "shoes", "sandals":
			return "feet" if eq.get("feet", "") == "" else ""
		"pants", "greaves", "leggings":
			return "legs" if eq.get("legs", "") == "" else ""
		"gloves", "gauntlets", "bracers":
			for arm_slot in BodySystem.get_arm_slots(character):
				if eq.get(arm_slot, "") == "": return arm_slot
			return ""
		"ring":
			if eq.get("ring1", "") == "": return "ring1"
			if eq.get("ring2", "") == "": return "ring2"
			return ""
		"amulet", "necklace", "trinket", "talisman":
			if eq.get("trinket1", "") == "": return "trinket1"
			if eq.get("trinket2", "") == "": return "trinket2"
			return ""
		"cape", "cloak", "mantle", "backpack":
			return "back" if eq.get("back", "") == "" else ""
		"eyewear", "face_cloth", "mask", "veil":
			return "face" if eq.get("face", "") == "" else ""
	return ""


## Increase an attribute (costs XP, exponential scaling)
func increase_attribute(character: Dictionary, attribute: String, amount: int = 1) -> bool:
	if attribute not in character.attributes:
		return false
	
	var current_value = character.attributes[attribute]
	var cost = calculate_attribute_cost(current_value, amount)
	
	if character.xp >= cost:
		character.xp -= cost
		character.attributes[attribute] += amount
		update_derived_stats(character)
		attribute_increased.emit(character, attribute, character.attributes[attribute])
		character_updated.emit(character)
		return true
	return false

## Calculate cost to increase attribute.
## Cost per step = rank * 3, where rank = current_value - 9.
## 10→11 costs 3, 11→12 costs 6, 20→21 costs 33, 29→30 costs 60.
## Cumulative from 10: value 20 = 165 XP (≈ skill L6), value 30 = 630 XP (≈ skill L10).
## Floor of 2 ensures attributes below 10 (racial penalties) still cost something.
func calculate_attribute_cost(current_value: int, increase_amount: int) -> int:
	var total_cost = 0
	for i in range(increase_amount):
		# rank * 3, minimum 2 (handles attributes below 10 from racial modifiers)
		total_cost += maxi((current_value + i - 9) * 3, 2)
	return total_cost

## Set skill level directly (for initialization)
func set_skill_level(character: Dictionary, skill: String, level: int) -> void:
	character.skills[skill] = level
	# A `party_` payout from this skill feeds every other member's derived
	# stats, so one member levelling up restates the whole party. Without this
	# the others keep yesterday's numbers and nothing anywhere goes red.
	update_party_derived_stats()


## Recompute derived stats for every party member.
##
## Needed because party-wide bonuses cross between characters: B levelling
## Medicine changes A's healing. Safe to call freely — party bonuses read raw
## skill levels, never another character's derived stats, so this cannot
## recurse.
func update_party_derived_stats() -> void:
	for member in party:
		update_derived_stats(member)

## Upgrade a skill (costs XP based on current level)
## Returns true if the skill was upgraded. Emits perk_selection_requested
## with 4 random eligible perks for the UI to display.
func upgrade_skill(character: Dictionary, skill: String) -> bool:
	var current_level = character.skills.get(skill, 0)

	if current_level >= SKILL_MAX_LEVEL:
		return false  # Max level

	var cost = SKILL_COSTS[current_level + 1]

	if character.xp >= cost:
		character.xp -= cost
		character.skills[skill] = current_level + 1

		# Update elemental affinity on the character dict
		_update_element_affinities(character)

		skill_upgraded.emit(character, skill, current_level + 1)

		# Offer perk selection (4 random eligible perks, weighted toward the upgraded skill)
		offer_perk_selection(character, skill)

		update_derived_stats(character)
		character_updated.emit(character)
		return true
	return false

## Get effective skill level including item/race bonuses.
## Returns the effective skill level for a character including all bonuses
## from quirks, equipment, and race. Floored at -5; there is no upper cap.
## Negative values (from quirks like Forgetful) apply penalties in update_derived_stats.
## skill_bonuses format: {"skill_id": {"source_name": amount, ...}, ...}
func get_effective_skill_level(character: Dictionary, skill_id: String) -> int:
	var base = character.get("skills", {}).get(skill_id, 0)
	var bonus_sources = character.get("skill_bonuses", {}).get(skill_id, {})
	var bonus = 0
	for source in bonus_sources:
		bonus += int(bonus_sources[source])
	var level: int = maxi(base + bonus, -5)
	# Persistent `damage` (ValuePaths.apply_damage_mode) lowers the level but
	# never below 0; a level already negative is left as it is.
	var hurt: int = int(ValuePaths.damaged_total(character, "skill." + skill_id))
	if hurt > 0:
		level = mini(level, maxi(0, level - hurt))
	return level


## Every skill the character has, as {skill_id: effective level}.
## This is the "skills map" for code that wants a whole dictionary rather than
## one level at a time — combat casting passes it to _can_cast_spell, so a
## temporary +2 Fire magic hold lets a Fire-3 caster cast a level-5 spell.
## Covers every id in `skills` and in `skill_bonuses` (a bonus can name a
## skill the character never bought). Each value is get_effective_skill_level.
##
## Do NOT use this for buying or learning: perks, XP purchases and spell shops
## read the bought level in character["skills"] (see meets_spell_skill).
func get_effective_skills(character: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	for skill_id in character.get("skills", {}):
		result[skill_id] = get_effective_skill_level(character, str(skill_id))
	for skill_id in character.get("skill_bonuses", {}):
		if not skill_id in result:
			result[skill_id] = get_effective_skill_level(character, str(skill_id))
	return result


## Update the character's element affinity totals from their skill levels.
func _update_element_affinities(character: Dictionary) -> void:
	if not PerkSystem:
		return
	var affinities = PerkSystem.calculate_all_affinities(character)
	for element in affinities:
		character.elements[element] = affinities[element]

## Offer player choice of perks after a skill level-up.
## Gets 4 random eligible perks from PerkSystem and emits a signal for the UI.
## last_skill: the skill just upgraded — perks for it appear with higher weight.
func offer_perk_selection(character: Dictionary, last_skill: String = "") -> void:
	if not PerkSystem:
		push_warning("CharacterSystem: PerkSystem not available")
		return

	var selection = PerkSystem.get_perk_selection(character, PerkSystem.PERKS_OFFERED, last_skill)
	if selection.is_empty():
		return

	perk_selection_requested.emit(character, selection)

## Add upgrade/perk to character
func add_upgrade(character: Dictionary, upgrade: Dictionary) -> void:
	character.upgrades.append(upgrade)
	upgrade_gained.emit(character, upgrade)
	character_updated.emit(character)

## Grant XP to character
func grant_xp(character: Dictionary, amount: int) -> void:
	character.xp += amount
	character.xp_earned = character.get("xp_earned", 0) + amount
	character_updated.emit(character)


# ============================================
# SPELLBOOK MANAGEMENT
# ============================================

## Learn a spell (add to known_spells)
func learn_spell(character: Dictionary, spell_id: String) -> bool:
	if not "known_spells" in character:
		character["known_spells"] = []

	# Check if already known
	if spell_id in character.known_spells:
		return false

	character.known_spells.append(spell_id)
	spell_learned.emit(character, spell_id)
	character_updated.emit(character)
	return true


## Forget a spell (remove from known_spells)
func forget_spell(character: Dictionary, spell_id: String) -> bool:
	if not "known_spells" in character:
		return false

	var idx = character.known_spells.find(spell_id)
	if idx == -1:
		return false

	character.known_spells.remove_at(idx)
	character_updated.emit(character)
	return true


## Check if character knows a spell
func knows_spell(character: Dictionary, spell_id: String) -> bool:
	if not "known_spells" in character:
		return false
	return spell_id in character.known_spells


## Get all known spells for a character
func get_known_spells(character: Dictionary) -> Array:
	if not "known_spells" in character:
		return []
	return character.known_spells


## The attribute `attr` as everything else in the game should see it:
## base + equipment + traits + attribute_bonuses - persistent damage, never
## below 1. This is the same number update_derived_stats() feeds the formulas.
##
## attribute_bonuses has the same shape as skill_bonuses:
##   {"finesse": {"effects": 4, ...}, ...}
## ValuePaths writes the "effects" key from a unit's `attribute.` holds during
## a fight and erases it when the fight ends.
func get_effective_attribute(character: Dictionary, attr: String) -> int:
	var equip_bonus: Dictionary = ItemSystem.calculate_equipment_stats(character) if ItemSystem else {}
	var trait_bonus: Dictionary = TraitSystem.get_attribute_bonus(character) if TraitSystem else {}
	return _attribute_value(character, attr, equip_bonus, trait_bonus)


## How far a temporary effect has moved `value` ("attribute.finesse",
## "skill.fire_magic") away from the character's lasting number: boosts and
## drains held by statuses in a fight (the "effects" source ValuePaths writes)
## minus lasting damage that has not healed yet. Gear, birth and traits are
## not temporary and do not count. Positive is boosted, negative drained; the
## character sheet colours the number green or red by it.
func get_temporary_change(character: Dictionary, value: String) -> int:
	var parts: PackedStringArray = value.split(".", true, 1)
	if parts.size() != 2:
		return 0
	var table: String = "attribute_bonuses" if parts[0] == "attribute" else \
		("skill_bonuses" if parts[0] == "skill" else "")
	if table == "":
		return 0
	var held: int = int(character.get(table, {}).get(parts[1], {}).get(ValuePaths.SKILL_EFFECTS_KEY, 0))
	return held - int(ValuePaths.damaged_total(character, value))


## Sum of every source in character["attribute_bonuses"][attr] (0 if none).
func get_attribute_bonus_total(character: Dictionary, attr: String) -> int:
	var sources: Dictionary = character.get("attribute_bonuses", {}).get(attr, {})
	var total: int = 0
	for source in sources:
		total += int(sources[source])
	return total


## The one definition behind get_effective_attribute(). Takes the equipment
## and trait bonus dictionaries already worked out, so update_derived_stats()
## does not recompute them once per attribute.
func _attribute_value(character: Dictionary, attr: String,
		equip_bonus: Dictionary, trait_bonus: Dictionary) -> int:
	# Not one of the 7 attributes: fail loudly and read 0 (as event checks did
	# before stage 2a), instead of quietly reading 10.
	if not attr in ATTRIBUTE_NAMES:
		push_error("CharacterSystem: '%s' is not an attribute" % attr)
		return 0
	var value: int = int(character.get("attributes", {}).get(attr, 10)) \
		+ int(equip_bonus.get(attr, 0)) + int(trait_bonus.get(attr, 0)) \
		+ get_attribute_bonus_total(character, attr)
	# Persistent damage (damaged_values) lowers it. Entries whose loss a combat
	# hold is carrying ("held") are skipped by damaged_total, so a loss that is
	# already in attribute_bonuses is not counted a second time.
	var hurt: int = int(ValuePaths.damaged_total(character, "attribute." + attr))
	# Nothing takes an attribute below 1: not damage, not a drain.
	return maxi(1, value - hurt)


## Update all derived stats based on attributes, equipment, and affinity bonuses
func update_derived_stats(character: Dictionary) -> void:
	var attrs = character.attributes
	var derived = character.derived
	# The pools as the last call left them. The maxima are worked out from
	# scratch below (base, then the sheet's modifies, then wounds), and only
	# the FINAL maximum is compared with the last one, once, at the end: a
	# current value follows a real rise of its maximum and is clamped to it,
	# and a recompute that changes nothing changes nothing. (Comparing each
	# step's maximum with the one before gave a free heal on every call to a
	# wounded character or one with an HP upgrade.)
	var prev_pools: Dictionary = {}
	for pool in ["hp", "mana", "stamina"]:
		if derived.has("max_" + pool):
			prev_pools[pool] = [int(derived["max_" + pool]),
				int(derived.get("current_" + pool, derived["max_" + pool]))]

	# Get equipment bonuses from ItemSystem
	var equip_bonus: Dictionary = {}
	if ItemSystem:
		equip_bonus = ItemSystem.calculate_equipment_stats(character)

	# Get elemental affinity bonuses from PerkSystem
	var affinity_bonus: Dictionary = {}
	if PerkSystem:
		affinity_bonus = PerkSystem.get_affinity_bonuses(character)

	# Collect trait attribute bonuses
	var trait_attr_bonus: Dictionary = {}
	if TraitSystem:
		trait_attr_bonus = TraitSystem.get_attribute_bonus(character)

	# Effective attributes: base + equipment + traits + attribute_bonuses
	# (combat holds) - persistent damage. _attribute_value is the one
	# definition, shared with get_effective_attribute().
	var effective_attrs = {}
	for attr_key in attrs:
		effective_attrs[attr_key] = _attribute_value(character, str(attr_key),
			equip_bonus, trait_attr_bonus)

	# Refresh trait skill bonuses (clear old pass first, then re-add from current traits)
	if not "skill_bonuses" in character:
		character["skill_bonuses"] = {}
	for skill_id in character["skill_bonuses"]:
		character["skill_bonuses"][skill_id].erase("traits")
	# (Stage 4: every `skill.` modify the sheet sums, traits and upgrades; the
	# source key stays "traits".)
	var sheet_skills: Dictionary = sheet_sum(character, "skill")
	for skill_id in sheet_skills:
		if not skill_id in character["skill_bonuses"]:
			character["skill_bonuses"][skill_id] = {}
		character["skill_bonuses"][skill_id]["traits"] = int(sheet_skills[skill_id])

	# Attribute-driven terms come from the one shared formula.
	var terms: Dictionary = CombatStats.attribute_terms(effective_attrs)

	# HP from Constitution + equipment + earth affinity
	# (Current values are settled at the end: see prev_pools.)
	derived.max_hp = terms.max_hp + equip_bonus.get("max_hp", 0) + affinity_bonus.get("max_hp", 0)

	# Mana from Awareness + equipment
	derived.max_mana = terms.max_mana + equip_bonus.get("max_mana", 0)

	# Stamina from Constitution + Finesse + equipment
	derived.max_stamina = terms.max_stamina + equip_bonus.get("max_stamina", 0)

	# Initiative from Finesse + Awareness + equipment + air affinity
	derived.initiative = terms.initiative + equip_bonus.get("initiative", 0) + affinity_bonus.get("initiative", 0)

	# Movement from Finesse + equipment + air affinity
	derived.movement = terms.movement + equip_bonus.get("movement", 0) + affinity_bonus.get("movement", 0)

	# Dodge from Finesse + equipment + water affinity
	derived.dodge = terms.dodge + equip_bonus.get("dodge", 0) + affinity_bonus.get("dodge", 0)

	# Extra leg pairs: each pair beyond the first gives +2 movement, +10 dodge, +20 weight_limit
	if BodySystem:
		var extra_pairs: int = BodySystem.get_extra_leg_pairs(character)
		if extra_pairs > 0:
			derived.movement += extra_pairs * 2
			derived.dodge += extra_pairs * 10
			derived.weight_limit += extra_pairs * 20

	# Spellpower from Focus + equipment + space affinity
	derived.spellpower = terms.spellpower + equip_bonus.get("spellpower", 0) + affinity_bonus.get("spellpower", 0)

	# Crit chance from Awareness + Finesse + Luck + equipment + fire affinity
	derived.crit_chance = terms.crit_chance + equip_bonus.get("crit_chance", 0) + affinity_bonus.get("crit_chance", 0)

	# Weight limit from Strength + equipment (e.g. backpack)
	derived.weight_limit = 100 + (effective_attrs.strength - 10) * 10 + equip_bonus.get("weight_limit", 0)

	# Effective Luck: the attribute plus gear and traits (a Luck map buff adds
	# to it further down). Luck has no single derived stat the way Focus has
	# spellpower, so the number itself is kept — the loot rolls after a fight
	# read THIS, not attributes.luck, so a talisman "of Fortune" or a shrine's
	# blessing actually changes what you find (CombatManager.best_party_luck).
	derived["luck"] = effective_attrs.luck

	# Combat stats from equipment + earth affinity
	derived.damage = equip_bonus.get("damage", 0)
	derived.armor = equip_bonus.get("armor", 0) + affinity_bonus.get("armor", 0)
	derived.accuracy = equip_bonus.get("accuracy", 0)
	derived.armor_pierce = equip_bonus.get("armor_pierce", 0)

	# Build current resistances: permanent racial base, then traits, then equipment.
	# Traits sit here rather than in combat because this is already the single
	# place a character's standing resistances are assembled — CombatUnit reads
	# derived.resistances, so a trait-granted resistance behaves exactly like a
	# racial or equipment one, including for a trait gained mid-run.
	var new_resists: Dictionary = character.get("base_resistances", {}).duplicate()
	if TraitSystem:
		var trait_resists: Dictionary = TraitSystem.get_resistances(character)
		for r in trait_resists:
			new_resists[r] = new_resists.get(r, 0) + trait_resists[r]
	var equip_resists = equip_bonus.get("resistances", {})
	for r in equip_resists:
		new_resists[r] = new_resists.get(r, 0) + equip_resists[r]
	derived["resistances"] = new_resists

	# Zero every stat that is accumulated in place below, because this function
	# recomputes a character from scratch and must be safe to call repeatedly.
	#
	# Stats assigned fresh (`derived.max_hp = 100 + ...`) were always fine. These
	# are the ones written as `derived[k] = derived.get(k, 0) + ...`, which reads
	# back the PREVIOUS call's total and adds to it. Nothing reset them, so they
	# grew by their full value every time — mana_cost_reduction reached -500
	# after five calls, and since this runs on level-up, equip, rest and party
	# change, spells were getting monotonically cheaper until they were free.
	for accumulated in ["damage_reduction_pct", "mana_cost_reduction",
			"mental_resistance_pct", "healing_pct", "damage_pct",
			"magic_resistance_pct", "movement_pct", "summon_budget_pct",
			"xp_gain_pct", "loot_chance_pct", "spellpower_fire",
			"consumable_power_pct", "repair_efficiency_pct",
			"effect_duration_turns", "burning_damage_pct", "poison_damage_pct",
			"status_effect_chance_pct", "stun_chance_pct",
			"crafting_yield_pct", "loot_quality_pct", "trap_detection_pct"]:
		derived[accumulated] = 0.0

	# Apply base skill bonuses from PerkSystem (data-driven curve formulas)
	# Each skill contributes its cumulative bonuses at the character's effective level.
	if PerkSystem:
		# Every skill at its effective level, including one that exists only
		# in skill_bonuses (a hold on a school never bought still pays).
		var all_skills: Dictionary = get_effective_skills(character)
		for skill_id in all_skills:
			var effective_level: int = all_skills[skill_id]
			if effective_level == 0:
				continue
			var bonus = PerkSystem.get_base_skill_bonuses_at_level(skill_id, effective_level)
			if bonus.is_empty():
				continue
			# Combat skill bonuses
			derived["accuracy"] = derived.get("accuracy", 0) + bonus.get("accuracy", 0)
			derived["damage"] = derived.get("damage", 0) + bonus.get("damage", 0)
			derived["damage"] = derived.get("damage", 0) + bonus.get("weapon_damage_from_strength", 0)
			derived["crit_chance"] = derived.get("crit_chance", 0.0) + bonus.get("crit_chance", 0.0)
			derived["armor"] = derived.get("armor", 0) + bonus.get("armor", 0)
			derived["armor_pierce"] = derived.get("armor_pierce", 0) + bonus.get("armor_pierce", 0)
			# Armor skill: HP and damage reduction
			derived["max_hp"] = derived.get("max_hp", 100) + int(bonus.get("max_hp", 0))
			if bonus.has("damage_reduction_pct"):
				derived["damage_reduction_pct"] = derived.get("damage_reduction_pct", 0.0) + bonus.get("damage_reduction_pct", 0.0)
			# Magic school bonuses
			if bonus.has("spellpower"):
				derived["spellpower"] = derived.get("spellpower", 0) + int(bonus.get("spellpower", 0))
			# Negative values in the table mean the cast gets cheaper.
			derived["mana_cost_reduction"] = derived.get("mana_cost_reduction", 0) + int(bonus.get("mana_cost_reduction", 0))
			# From here the data key and the derived key are the same word, which
			# is the point of the naming convention — see base_bonuses._comment.
			derived["dodge"] = derived.get("dodge", 0) + int(bonus.get("dodge", 0))
			derived["max_stamina"] = derived.get("max_stamina", 50) + int(bonus.get("max_stamina", 0))
			derived["initiative"] = derived.get("initiative", 0) + int(bonus.get("initiative", 0))
			# Percentage stats, read one by one rather than through a loop over
			# key names. A loop hides the read from validate_data.py's data->code
			# check, which looks for `bonus.get("<key>"` precisely because the
			# looser search for a bare literal produced false negatives. Spelling
			# each out keeps every payout greppable from its stat name.
			derived["mental_resistance_pct"] = derived.get("mental_resistance_pct", 0.0) \
				+ float(bonus.get("mental_resistance_pct", 0.0))
			derived["magic_resistance_pct"] = derived.get("magic_resistance_pct", 0.0) \
				+ float(bonus.get("magic_resistance_pct", 0.0))
			derived["movement_pct"] = derived.get("movement_pct", 0.0) \
				+ float(bonus.get("movement_pct", 0.0))
			derived["summon_budget_pct"] = derived.get("summon_budget_pct", 0.0) \
				+ float(bonus.get("summon_budget_pct", 0.0))
			derived["consumable_power_pct"] = derived.get("consumable_power_pct", 0.0) \
				+ float(bonus.get("consumable_power_pct", 0.0))
			derived["repair_efficiency_pct"] = derived.get("repair_efficiency_pct", 0.0) \
				+ float(bonus.get("repair_efficiency_pct", 0.0))
			derived["effect_duration_turns"] = derived.get("effect_duration_turns", 0) \
				+ int(bonus.get("effect_duration_turns", 0))
			derived["burning_damage_pct"] = derived.get("burning_damage_pct", 0.0) \
				+ float(bonus.get("burning_damage_pct", 0.0))
			derived["poison_damage_pct"] = derived.get("poison_damage_pct", 0.0) \
				+ float(bonus.get("poison_damage_pct", 0.0))
			# The last three skill-table keys that nothing read: Alchemy's
			# crafting yield (Brew Coatings), and Thievery's loot quality
			# (the drop fraction) and trap detection (stepping around a snare).
			derived["crafting_yield_pct"] = derived.get("crafting_yield_pct", 0.0) \
				+ float(bonus.get("crafting_yield_pct", 0.0))
			derived["loot_quality_pct"] = derived.get("loot_quality_pct", 0.0) \
				+ float(bonus.get("loot_quality_pct", 0.0))
			derived["trap_detection_pct"] = derived.get("trap_detection_pct", 0.0) \
				+ float(bonus.get("trap_detection_pct", 0.0))
			derived["status_effect_chance_pct"] = derived.get("status_effect_chance_pct", 0.0) \
				+ float(bonus.get("status_effect_chance_pct", 0.0))
			derived["stun_chance_pct"] = derived.get("stun_chance_pct", 0.0) \
				+ float(bonus.get("stun_chance_pct", 0.0))
			# Comedy's luck feeds the two things Luck actually drives, rather
			# than existing as a number with no outcome of its own:
			#   - crit_chance, as flat points. A map "luck" buff already pays
			#     one crit point per Luck point, and a percentage of Luck's own
			#     crit term (Luck / 6, about 1.7 at Luck 10) would round to
			#     nothing — so "luck" here is read the way the buff reads it.
			#   - loot_chance_pct, a percentage boost on the Luck jackpot roll
			#     (CombatManager.luck_jackpot_chance). That one IS a percentage
			#     of an existing Luck contribution.
			var luck_bonus: float = float(bonus.get("luck_pct", 0.0))
			if luck_bonus != 0.0:
				derived["crit_chance"] = derived.get("crit_chance", 0.0) + luck_bonus
				derived["loot_chance_pct"] = derived.get("loot_chance_pct", 0.0) + luck_bonus

	# Apply penalties for negative skill levels (quirks/debuffs pushing skills below 0).
	for skill_id in NEGATIVE_SKILL_PENALTIES:
		var eff := get_effective_skill_level(character, skill_id)
		if eff >= 0:
			continue
		var penalty_per_level: Dictionary = NEGATIVE_SKILL_PENALTIES[skill_id]
		var levels_negative: int = -eff  # e.g. eff=-2 → 2 levels of penalty
		for stat in penalty_per_level:
			# Guard the spelling. This table wrote "healing_bonus_pct" while
			# CombatUnit.heal() read "healing_pct", so negative Medicine did
			# nothing at all — the third spelling of that one concept.
			if not CombatStats.is_derived(stat):
				push_error("CharacterSystem: NEGATIVE_SKILL_PENALTIES['%s'] targets '%s', %s"
					% [skill_id, stat, CombatStats.explain_unknown(stat)])
				continue
			var total_penalty = penalty_per_level[stat] * levels_negative
			derived[stat] = derived.get(stat, 0) + total_penalty

	# Percentage bonuses from elemental affinity. The flat ones above are read
	# key by key; these three were computed by get_affinity_bonuses() and then
	# never folded in, so space/water/fire affinity silently paid out nothing
	# for mental resistance, healing and damage.
	for pct_stat in ["mental_resistance_pct", "healing_pct", "damage_pct"]:
		if affinity_bonus.has(pct_stat):
			derived[pct_stat] = derived.get(pct_stat, 0.0) + affinity_bonus[pct_stat]

	# Party-wide skill payouts. One member's training pays the whole party, best
	# member only — see PartyBonuses. These read raw skill levels, never another
	# character's derived stats, so there is no ordering problem and nothing
	# waits on anything.
	#
	# INTERIM GUARD, until stage 5 of effect normalization moves map buffs onto
	# persistent statuses carried by the characters themselves (which removes
	# this branch). Map buffs and these payouts are party-sourced effects held
	# in global state, not on any sheet, while every character now runs
	# through this one function, enemies included. So the formula asks whose
	# side a sheet is on: every character the player owns (party, companions
	# off the roster, the fallen, a character still being created or loaded)
	# reads as the player's and gets them exactly as before; an enemy sheet
	# says `allegiance: "enemy"` and does not, so the player's shrine buff and
	# medic do not strengthen the people they are fighting.
	var in_party: bool = receives_party_effects(character)
	if in_party:
		derived["healing_pct"] = derived.get("healing_pct", 0.0) \
			+ PartyBonuses.best("party_healing_pct")
	var party_resist: float = PartyBonuses.best("party_poison_disease_resistance_pct") \
		if in_party else 0.0
	if party_resist > 0.0:
		for damage_type in ["poison", "disease"]:
			new_resists[damage_type] = new_resists.get(damage_type, 0) + int(party_resist)
		derived["resistances"] = new_resists

	# Movement is in tiles, so its percentage applies to the finished total
	# rather than being added to it. This is the distinction that made
	# `movement_speed` look like a rename of `movement` when it was not.
	var movement_pct: float = derived.get("movement_pct", 0.0)
	if movement_pct != 0.0:
		derived["movement"] = int(derived.get("movement", 0) * (1.0 + movement_pct / 100.0))

	# The sheet's own lasting modifies (stage 4): an upgrade's or a trait's
	# `effects` on a derived stat (attributes, skills and resistances were
	# summed above, through sheet_sum). Fortify and drain first, then multiplies,
	# so "+10% max HP" counts what the flat gains brought. A rise in max HP or
	# mana raises the current value with it, as a stronger body does.
	var sheet_mods: Array = static_modifies(character)
	# Stats only the sheet's modifies write start from zero on every recompute,
	# or each recompute would add to the last one's total.
	for k in SHEET_ONLY_STATS:
		derived[k] = 0
	for pass_mode in [["fortify", "drain"], ["multiply"]]:
		for m in sheet_mods:
			var mode: String = str(m.get("mode", ""))
			if not mode in pass_mode:
				continue
			var value: String = str(m.get("value", ""))
			var key: String = value.get_slice(".", 1)
			var amount: float = float(m.get("amount", 0))
			match value.get_slice(".", 0):
				"stat":
					match mode:
						"fortify": derived[key] = derived.get(key, 0) + amount
						"drain": derived[key] = derived.get(key, 0) - amount
						"multiply": derived[key] = int(float(derived.get(key, 0)) * amount)
					if typeof(derived[key]) == TYPE_FLOAT and is_equal_approx(derived[key], roundf(derived[key])):
						derived[key] = int(derived[key])

	# Apply persistent wound/disease stat penalties (percentage-based, multiplicative).
	# get_stat_penalties returns e.g. {"dodge": -25, "max_hp": -20} meaning -25%, -20%.
	if WoundSystem and not character.get("wounds", []).is_empty():
		var wound_penalties := WoundSystem.get_stat_penalties(character)
		for stat in wound_penalties:
			var base_val: float = float(derived.get(stat, 0))
			derived[stat] = int(base_val * (1.0 + float(wound_penalties[stat]) / 100.0))

	# Apply flat stat penalties from missing body parts (severed limbs etc.).
	# These are additive reductions (not %-based), clamped to 0 to avoid negatives.
	if BodySystem and not character.get("body_plan", {}).get("missing_parts", []).is_empty():
		var limb_penalties := BodySystem.get_missing_part_penalties(character)
		for stat in limb_penalties:
			if stat in derived:
				derived[stat] = maxi(0, derived[stat] + limb_penalties[stat])

	# `fixed_hp` on the sheet: the maximum HP is that, whatever else would
	# say (an image or a trinket summon dies to the first blow that lands).
	if character.has("fixed_hp"):
		derived["max_hp"] = maxi(1, int(character["fixed_hp"]))

	# The pools: a current value rises with a real rise of its maximum since
	# the last call, and never exceeds it. A new sheet starts full.
	for pool in ["hp", "mana", "stamina"]:
		var max_now: int = int(derived.get("max_" + pool, 0))
		var cur: int = max_now
		if prev_pools.has(pool):
			cur = int(prev_pools[pool][1])
			if max_now > int(prev_pools[pool][0]):
				cur += max_now - int(prev_pools[pool][0])
		elif derived.has("current_" + pool):
			cur = int(derived["current_" + pool])
		derived["current_" + pool] = clampi(cur, 0, max_now) if pool != "hp" else mini(cur, max_now)

# ── Off the battlefield (stage 5) ───────────────────────────────────────────

## The unit that carries `character`'s statuses and holds right now: its
## combat unit in a fight, else its SheetUnit (the sheet off the battlefield).
func holder_of(character: Dictionary) -> Node:
	var unit: Node = ValuePaths.unit_of(character)
	return unit if unit != null else SheetUnit.of(character)


## A `world.<name>` value for `character` (EffectVocab.WORLD_VALUES): `base`,
## plus its sheet's own modifies (a trait's `effects`) and whatever its
## statuses hold. A multiplier (food_use, rest_recovery) has base 1.
func world_value(character: Dictionary, name: String, base: float) -> float:
	var path: String = "world." + name
	var flat: float = 0.0
	var mult: float = 1.0
	for m in static_modifies(character):
		if str(m.get("value", "")) != path:
			continue
		match str(m.get("mode", "")):
			"fortify": flat += float(m.get("amount", 0))
			"drain": flat -= float(m.get("amount", 0))
			"multiply": mult *= float(m.get("amount", 1))
	return ValuePaths.apply_to(holder_of(character), path, base + flat) * mult


## A world value for the whole party (perks P3 Task 6: shop prices, restock,
## mercenary cost, investments, daily gold, wear): the best member's, as every
## party bonus is — the highest, or with `lowest` the lowest (a cost cut held
## as a negative %). `base` with nobody in the party.
func party_world_value(name: String, base: float, lowest: bool = false) -> float:
	var best: float = base
	var first: bool = true
	for member in get_party():
		var v: float = world_value(member, name, base)
		if first or (v < best if lowest else v > best):
			best = v
			first = false
	return best


## A map buff's stat -> the boon status that holds it (tools/migrate_world_5.py).
const BOON_STATUS: Dictionary = {
	"strength": "Map_Boon_Strength", "constitution": "Map_Boon_Constitution",
	"finesse": "Map_Boon_Finesse", "focus": "Map_Boon_Focus", "awareness": "Map_Boon_Awareness",
	"charm": "Map_Boon_Charm", "luck": "Map_Boon_Luck", "spellpower": "Map_Boon_Spellpower",
	"initiative": "Map_Boon_Initiative", "armor": "Map_Boon_Armor", "dodge": "Map_Boon_Dodge",
	"accuracy": "Map_Boon_Accuracy", "damage": "Map_Boon_Damage",
	"fire_resistance": "Map_Boon_Fire_Resistance", "xp_gain_pct": "Map_Boon_Xp_Gain",
	"loot_chance_pct": "Map_Boon_Loot_Chance", "spellpower_fire": "Map_Boon_Fire_Spellpower",
}


## The effect that gives a boon: +`amount` `stat` for `combats` fights (-1:
## for good), on whoever `to` names (the whole party by default).
func boon_effect(stat: String, amount: int, combats: int, to: String = "party") -> Dictionary:
	var status: String = str(BOON_STATUS.get(stat, ""))
	if status == "":
		push_error("CharacterSystem: no boon status for map buff stat '%s'" % stat)
		return {}
	return {"op": "status", "action": "apply", "status": status,
		"duration": 999 if combats < 0 else combats, "value": amount, "to": to}


## Give the whole party a boon (a camp activity, a rest, a shrine).
func give_party_boon(stat: String, amount: int, combats: int, source_id: String = "boon") -> void:
	var fx: Dictionary = boon_effect(stat, amount, combats)
	if fx.is_empty() or party.is_empty():
		return
	EffectResolver.resolve_world([fx], party[0], {"id": source_id})


# ── Upgrades and the sheet's own modifies (stage 4) ─────────────────────────

var _upgrades: Dictionary = {}


## An upgrade's definition (upgrades.json), or {}.
func get_upgrade(upgrade_id: String) -> Dictionary:
	if _upgrades.is_empty():
		var f := FileAccess.open("res://resources/data/upgrades.json", FileAccess.READ)
		if f != null:
			var parsed = JSON.parse_string(f.get_as_text())
			if parsed is Dictionary:
				_upgrades = parsed.get("upgrades", {})
	return _upgrades.get(upgrade_id, {})


## The ids of the upgrades `character` owns: its `upgrades` (each an id, or
## {"id": ...}) and its `persistent_upgrades`.
func upgrade_ids(character: Dictionary) -> Array[String]:
	var out: Array[String] = []
	for entry in character.get("upgrades", []) + character.get("persistent_upgrades", []):
		var id: String = str(entry.get("id", "")) if entry is Dictionary else str(entry)
		if id != "" and not id in out:
			out.append(id)
	return out


## Does anything `character` owns unlock `what` (EffectVocab.UNLOCKS)?
func has_unlock(character: Dictionary, what: String) -> bool:
	return what in unlocks_of(character)


## Everything `character`'s upgrades and perks unlock (EffectVocab.is_unlock).
func unlocks_of(character: Dictionary) -> Array[String]:
	var out: Array[String] = []
	var sources: Array = []
	for id in upgrade_ids(character):
		sources.append(get_upgrade(id))
	for id in PerkSystem.get_owned_perk_ids(character):
		sources.append(PerkSystem.get_perk_data(id))
	for src in sources:
		for u in src.get("unlocks", []):
			if not str(u) in out:
				out.append(str(u))
	return out


## The lasting modifies the sheet sums for `character`: its traits', its
## upgrades' and its perks' `effects` (validated by EffectVocab.validate_sheet_modifies).
## (A trait's `pressure.` modifies are not summed: they move the emotional
## baseline once, when the trait is gained, and back when it is lost.)
func static_modifies(character: Dictionary) -> Array:
	var out: Array = []
	if TraitSystem:
		for trait_id in character.get("traits", []):
			out.append_array(TraitSystem.get_trait(trait_id).get("effects", []))
	for id in upgrade_ids(character):
		out.append_array(get_upgrade(id).get("effects", []))
	# A perk's `effects` are sheet modifies too (perk normalization P1).
	for id in PerkSystem.get_owned_perk_ids(character):
		out.append_array(perk_sheet_effects(PerkSystem.get_perk_data(id)))
	# A modify with a sheet `if` counts only while it holds (what is worn).
	return out.filter(func(m): return _sheet_conditions_met(character, m.get("if", [])))


## Derived stats nothing but a sheet modify writes (perks P1: Akimbo's
## arm_chance, Iron Cortex's sure_arms); update_derived_stats zeroes them
## before summing.
const SHEET_ONLY_STATS: Array[String] = ["arm_chance", "sure_arms", "wound_delay", "wound_downgrade"]


## A perk's sheet modifies: its `effects`.
static func perk_sheet_effects(perk: Dictionary) -> Array:
	return perk.get("effects", [])


## Is every condition of a sheet modify's `if` true of `character`? Only
## EffectVocab.SHEET_CONDITIONS may be there (the validators refuse others).
static func _sheet_conditions_met(character: Dictionary, conditions: Array) -> bool:
	for c in conditions:
		if not sheet_condition_met(character, str(c)):
			return false
	return true


static func sheet_condition_met(character: Dictionary, condition: String) -> bool:
	match condition:
		"wearing_heavy_armor":
			return ItemSystem.wears_heavy_armor(character.get("equipment", {}))
	push_error("CharacterSystem: '%s' is not a sheet condition (EffectVocab.SHEET_CONDITIONS)" % condition)
	return false


## {name: amount} of every `<namespace>.` modify the sheet sums for
## `character` (attribute, skill, resist): fortify adds, drain takes away.
func sheet_sum(character: Dictionary, ns: String) -> Dictionary:
	return sum_modifies(static_modifies(character), ns)


## {name: amount} of the `<namespace>.` fortify and drain modifies in `list`.
static func sum_modifies(list: Array, ns: String) -> Dictionary:
	var out: Dictionary = {}
	for m in list:
		var value: String = str(m.get("value", ""))
		if value.get_slice(".", 0) != ns or not str(m.get("mode", "")) in ["fortify", "drain"]:
			continue
		var name: String = value.get_slice(".", 1)
		var amount: int = int(m.get("amount", 0))
		out[name] = int(out.get(name, 0)) + (-amount if str(m.get("mode", "")) == "drain" else amount)
	return out


## Get player character
func get_player() -> Dictionary:
	if party.is_empty():
		return {}
	return party[0]

## How many characters the party may hold, the leader included.
##
## Two companions come free; Leadership adds one at 3, 6 and 9, so a
## Leadership-9 leader fields six in total.
##
## Leadership is uncapped by the formula, and gear can add levels, so the
## number is bounded twice: the stat carries a `limit` in perks.json
## (base_bonuses.leadership) and the result is clamped here to
## CombatGrid.PLAYER_DEPLOY_SLOTS, the number of units the combat arena has
## start tiles for. A bigger party would have members silently left out of
## the fight. Party size is also the strongest stat in the game (the party-check
## rule opens a choice when ANY member qualifies), which is why it stays bounded.
func get_max_party_size() -> int:
	if not PartyBonuses:
		return mini(CombatGrid.PLAYER_DEPLOY_SLOTS, 1 + BASE_COMPANIONS)
	var companions: int = maxi(BASE_COMPANIONS, int(PartyBonuses.best("party_max_companions")))
	return mini(CombatGrid.PLAYER_DEPLOY_SLOTS, 1 + companions)


## Add companion to party
func add_companion(character: Dictionary) -> bool:
	if party.size() >= get_max_party_size():
		return false
	party.append(character)
	update_party_derived_stats()
	print("Added companion: ", character.name)
	return true

## Remove companion from party
func remove_companion(index: int) -> bool:
	if index <= 0 or index >= party.size():
		return false
	# Clear how the rest of the party felt about them, so re-recruiting later
	# starts from the trait baseline rather than an inherited grudge.
	if RelationshipSystem:
		RelationshipSystem.forget_character(party[index])
	party.remove_at(index)
	update_party_derived_stats()
	return true


## Move a companion out of the party and into the record of the dead.
##
## Death is the only exit that remembers. Dismissing someone uses
## remove_companion and they are simply gone; dying puts them here, where
## Resurrection can still reach them.
func record_fallen(index: int, cause: String = "") -> bool:
	if index <= 0 or index >= party.size():
		return false
	var who: Dictionary = party[index]
	who["died_of"] = cause
	who["died_on_day"] = GameState.current_day if GameState else 0
	fallen.append(who)
	return remove_companion(index)


## Bring one of the fallen back into the party, at `hp_pct` of their maximum.
##
## Returns the restored character, or an empty dictionary if the index is bad or
## the party is full — a resurrection into a party with no room would otherwise
## delete the person a second time.
func restore_fallen(index: int, hp_pct: int = 100) -> Dictionary:
	if index < 0 or index >= fallen.size():
		return {}
	if party.size() >= get_max_party_size():
		return {}
	var who: Dictionary = fallen[index]
	fallen.remove_at(index)
	who.erase("died_of")
	who.erase("died_on_day")
	update_derived_stats(who)
	var max_hp: int = int(who.get("derived", {}).get("max_hp", 1))
	who["derived"]["current_hp"] = maxi(1, int(max_hp * hp_pct / 100.0))
	party.append(who)
	update_party_derived_stats()
	return who


## Everyone this run has lost, most recent last.
func get_fallen() -> Array[Dictionary]:
	return fallen

## Get all party members
func get_party() -> Array[Dictionary]:
	return party


## The sheet's side when it names none: every character the player owns.
const PLAYER_ALLEGIANCE: String = "player"


## True when `character` is on the player's side, so the party-sourced effects
## in update_derived_stats (map buffs, party-wide skill payouts) reach it.
## A sheet with no `allegiance` key is the player's — party members,
## companions off the roster, the fallen, and old saves all read that way.
## EnemySystem marks the sheets it builds `allegiance: "enemy"`.
## Interim until stage 5 moves map buffs onto persistent statuses.
func receives_party_effects(character: Dictionary) -> bool:
	return str(character.get("allegiance", PLAYER_ALLEGIANCE)) == PLAYER_ALLEGIANCE


# ============================================
# SAVE / LOAD
# ============================================

## Collect saveable state into a dictionary
func get_save_data() -> Dictionary:
	# Deep copy party data so we don't reference live objects.
	# duplicate(true) copies the entire character dict, including any fields that
	# are not part of BASE_CHARACTER — companion-specific fields (companion_id,
	# flavor_text, portrait, build_weights, autodevelop, free_xp,
	# overflow_investments, overflow_popup_shown) are therefore preserved
	# automatically with no extra handling needed here.
	var party_copy: Array = []
	for character in party:
		party_copy.append(character.duplicate(true))
	return {
		"party": party_copy,
		"fallen": fallen.duplicate(true),
	}


## Restore state from a save dictionary
func load_save_data(data: Dictionary) -> void:
	party.clear()
	var saved_party = data.get("party", [])
	for char_data in saved_party:
		# Ensure it's a proper Dictionary (JSON parse gives untyped).
		# We copy every key rather than reconstructing via create_character(),
		# so companion-specific fields (companion_id, flavor_text, portrait,
		# build_weights, autodevelop, free_xp, overflow_investments,
		# overflow_popup_shown) come back intact.  No whitelist is used.
		var character: Dictionary = {}
		for key in char_data:
			character[key] = char_data[key]
		# Recalculate derived stats to pick up any formula changes
		update_derived_stats(character)
		party.append(character)
	# The companions who fell earlier in this life, so they can still be
	# raised after a load.
	fallen.clear()
	for f in data.get("fallen", []):
		fallen.append((f as Dictionary).duplicate(true))
