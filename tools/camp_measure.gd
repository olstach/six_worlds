extends RefCounted
## What each camp activity does, measured the same way before and after camp
## activities became data (normalization loose ends, Task 6): a fixed party,
## fixed stores and a fixed random seed per activity, then everything the
## activity changed — its message, the stores, the inventory, the flags, the
## karma, the revealed map and each member's sheet.
##
## Used by tools/verify_loose_ends.gd (--write-camp-baseline captures
## tools/fixtures/camp_baseline.json; the check compares against it).

## The activities measured with the location's 1.5x as well.
const ENHANCED: Array[String] = ["sadhana", "mantra_recitation", "campfire_story", "night_music"]
## The sheet keys a camp activity can change.
const SHEET_KEYS: Array[String] = ["xp_earned", "xp", "traits", "known_spells", "emotional_pressure",
	"mantra_count", "sadhana_count", "equipment", "statuses", "wounds", "emotions"]


## The old table's requirements and costs, by id (what Task 6 must keep).
const TABLE_KEYS: Array[String] = ["name", "category", "skill_req", "skill_req_any",
	"skill_req_any_weapon", "unlock_req", "min_tier", "costs"]

static func table() -> Dictionary:
	var out: Dictionary = {}
	for activity in CampSystem.all_activities():
		var row: Dictionary = {}
		for key in TABLE_KEYS:
			if activity.has(key):
				row[key] = activity[key]
		out[str(activity.get("id", ""))] = row
	return out


## Every activity's outcome, by "<id>" and "<id>|enhanced".
static func camp() -> Dictionary:
	var out: Dictionary = {}
	var i: int = 0
	for activity in CampSystem.all_activities():
		var id: String = str(activity.get("id", ""))
		i += 1
		out[id] = run(id, false, 4242 + i)
		if id in ENHANCED:
			out[id + "|enhanced"] = run(id, true, 4242 + i)
	return out


## One activity on the fixed party: {ok, message, changes}.
static func run(id: String, enhanced: bool, rng_seed: int) -> Dictionary:
	var party: Array = make_party()
	CharacterSystem.party.clear()
	for c in party:
		CharacterSystem.party.append(c)
	GameState.food = 20
	GameState.herbs = 10
	GameState.reagents = 10
	GameState.scrap = 10
	GameState.flags = {}
	ItemSystem._inventory.clear()
	MapManager.visited_tiles.clear()
	for realm in KarmaSystem.karma_scores:
		KarmaSystem.karma_scores[realm] = 100
	var before: Dictionary = snapshot(party)
	seed(rng_seed)
	var result: Dictionary = CampSystem.execute_activity(id, party[0], party, enhanced)
	var after: Dictionary = snapshot(party)
	var changes: Dictionary = {}
	for key in after:
		if JSON.stringify(after[key]) != JSON.stringify(before.get(key)):
			changes[key] = after[key]
	return {"ok": bool(result.get("ok", false)), "message": str(result.get("message", "")),
		"event": result.has("camp_event_id"), "changes": changes}


## Three members, each strong at what some activity asks, wearing a sword and
## a breastplate, knowing a spell to teach, carrying traits to purge and a
## spiritual affliction to cure.
static func make_party() -> Array:
	var party: Array = []
	var skills_of: Array = [
		{"yoga": 7, "ritual": 7, "medicine": 6, "alchemy": 7, "smithing": 6, "learning": 5,
			"fire_magic": 6, "performance": 7, "logistics": 6, "guile": 5, "leadership": 5,
			"persuasion": 5, "swords": 4, "thievery": 3, "comedy": 4},
		{"fire_magic": 6, "yoga": 2, "swords": 3},
		{"medicine": 2, "armor": 3},
	]
	for n in 3:
		var c: Dictionary = CharacterSystem.create_blank_character()
		c["name"] = ["Tenzin", "Pema", "Dorje"][n]
		c["skills"] = skills_of[n]
		c["known_spells"] = ["firebolt"] if n == 0 else []
		c["traits"] = ["hot_tempered", "chronic_pain"] if n == 0 else []
		c["perks"] = []
		party.append(c)
		ItemSystem._set_equipped_item(c, "weapon_main", "iron_sword")
		ItemSystem._set_equipped_item(c, "chest", "leather_vest")
		CharacterSystem.update_derived_stats(c)
		# Tension to ease (every element well off its baseline) and, on the
		# third, a wound to treat and a spiritual affliction to purify.
		var pressure: Dictionary = {}
		var baseline: Dictionary = {}
		for element in PsychologySystem.ELEMENTS:
			pressure[element] = 300.0
			baseline[element] = 0.0
		c["emotional_pressure"] = pressure
		c["emotional_baseline"] = baseline
		if n == 2:
			WoundSystem.apply_wound(c, "deep_cut", "torso", "camp_measure")
			WoundSystem.apply_wound(c, "psychic_miasma", "torso", "camp_measure")
	return party


## Everything a camp activity could touch.
static func snapshot(party: Array) -> Dictionary:
	var snap: Dictionary = {
		"supplies": {"food": GameState.food, "herbs": GameState.herbs,
			"reagents": GameState.reagents, "scrap": GameState.scrap},
		"flags": GameState.flags.duplicate(true),
		"inventory": _inventory_counts(),
		"karma": KarmaSystem.karma_scores.duplicate(true),
		"revealed": MapManager.visited_tiles.size(),
	}
	for c in party:
		var sheet: Dictionary = {}
		for key in SHEET_KEYS:
			if c.has(key):
				sheet[key] = _plain(c[key])
		# A status by what it is, not by its run-numbered id or its source.
		# (An empty list is no statuses: wrapping a sheet as a SheetUnit adds one.)
		sheet.erase("statuses")
		if not c.get("statuses", []).is_empty():
			sheet["statuses"] = (c["statuses"] as Array).map(func(e): return {
				"status": e.get("status", ""), "duration": e.get("duration", 0),
				"value": e.get("value", 0), "stacks": e.get("stacks", 1)})
		# What the equipped weapon is now (a reinforced copy is a new item).
		var weapon: Dictionary = ItemSystem.get_item(ItemSystem.get_equipped_item(c, "weapon_main"))
		sheet["weapon"] = {"name": weapon.get("name", ""), "stats": weapon.get("stats", {})}
		snap["member:" + str(c.get("name", "?"))] = sheet
	return snap


static func _inventory_counts() -> Dictionary:
	var out: Dictionary = {}
	for entry in ItemSystem._inventory:
		var id: String = str(entry.get("item_id", ""))
		out[id] = int(out.get(id, 0)) + int(entry.get("quantity", 1))
	return out


## A value as JSON would keep it (runtime item ids made by a reinforce differ
## run to run, so equipment is reduced to its slots' presence).
static func _plain(v: Variant) -> Variant:
	if v is Dictionary:
		var d: Dictionary = {}
		for k in v:
			var val: Variant = v[k]
			if str(val).begins_with("runtime_") or str(val).begins_with("rt_") \
					or str(val).begins_with("gen_"):
				val = "<runtime item>"
			d[str(k)] = _plain(val)
		return d
	if v is Array:
		return (v as Array).map(func(x): return _plain(x))
	return v
